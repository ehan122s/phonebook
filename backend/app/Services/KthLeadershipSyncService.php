<?php

namespace App\Services;

use App\Models\Kth;
use App\Models\KthMember;
use Illuminate\Support\Facades\DB;

class KthLeadershipSyncService
{
    /**
     * Pemetaan kolom pengurus pada tabel kths ke jabatan standar pada tabel kth_members.
     *
     * @var array<string, string>
     */
    public const LEADERSHIP_ROLE_MAP = [
        'ketua' => 'Ketua',
        'sekretaris' => 'Sekretaris',
        'bendahara' => 'Bendahara',
    ];

    public static function normalizeJabatan(?string $jabatan): string
    {
        $trimmed = trim((string) $jabatan);
        $lower = strtolower($trimmed);

        foreach (self::LEADERSHIP_ROLE_MAP as $canonical) {
            if ($lower === strtolower($canonical)) {
                return $canonical;
            }
        }

        if ($lower === '' || $lower === 'anggota') {
            return 'Anggota';
        }

        return $trimmed;
    }

    public static function isUniqueLeadershipRole(?string $jabatan): bool
    {
        $normalized = self::normalizeJabatan($jabatan);
        return in_array($normalized, self::LEADERSHIP_ROLE_MAP, true);
    }

    /**
     * Menyinkronkan perubahan pengurus & daftar anggota dari form KTH (store/update) ke tabel kth_members,
     * memastikan setiap jabatan pengurus unik (Ketua, Sekretaris, Bendahara) hanya dimiliki satu anggota aktif.
     *
     * @param  array<int, string>  $touchedFields
     */
    public function syncFromKthForm(
        Kth $kth,
        int $actorUserId,
        array $touchedFields = [],
        bool $isCreate = false
    ): void {
        DB::transaction(function () use ($kth, $actorUserId, $touchedFields, $isCreate) {
            $ownerUserId = (int) ($kth->user_id ?: $actorUserId);

            foreach (self::LEADERSHIP_ROLE_MAP as $column => $roleLabel) {
                if (!$isCreate && !in_array($column, $touchedFields, true)) {
                    continue;
                }

                $name = trim((string) ($kth->{$column} ?? ''));
                if ($isCreate && $name === '') {
                    continue;
                }

                if ($name === '') {
                    // Pengurus dikosongkan pada edit KTH -> turunkan pemegang jabatan lama menjadi Anggota
                    $this->demoteRoleHolders($kth->id, $roleLabel);
                    continue;
                }

                $targetMember = $this->findMemberByName($kth->id, $name);
                if ($targetMember) {
                    $targetMember->update([
                        'nama_lengkap' => $name,
                        'jabatan' => $roleLabel,
                        'is_active' => true,
                    ]);
                } else {
                    $targetMember = KthMember::create([
                        'kth_id' => $kth->id,
                        'user_id' => $ownerUserId,
                        'nama_lengkap' => $name,
                        'jabatan' => $roleLabel,
                        'is_active' => true,
                    ]);
                }

                $this->demoteRoleHolders($kth->id, $roleLabel, $targetMember->id);
            }

            if (($isCreate || in_array('daftar_anggota', $touchedFields, true)) && is_array($kth->daftar_anggota)) {
                foreach ($kth->daftar_anggota as $rawName) {
                    $memberName = trim((string) $rawName);
                    if ($memberName === '') {
                        continue;
                    }
                    if (!$this->findMemberByName($kth->id, $memberName)) {
                        KthMember::create([
                            'kth_id' => $kth->id,
                            'user_id' => $ownerUserId,
                            'nama_lengkap' => $memberName,
                            'jabatan' => 'Anggota',
                            'is_active' => true,
                        ]);
                    }
                }
            }

            $this->syncKthColumnsFromMembers($kth);
        });
    }

    /**
     * Memastikan data pengurus lama pada KTH tetap tersinkron dengan tabel kth_members tanpa menggandakan data.
     */
    public function ensureBootstrapped(Kth $kth): void
    {
        DB::transaction(function () use ($kth) {
            $ownerUserId = (int) $kth->user_id;
            $hasAnyMembers = KthMember::where('kth_id', $kth->id)->exists();

            foreach (self::LEADERSHIP_ROLE_MAP as $column => $roleLabel) {
                $existingActiveRole = $this->findActiveRoleHolder($kth->id, $roleLabel);
                $kthValue = trim((string) ($kth->{$column} ?? ''));

                if (!$existingActiveRole && $kthValue !== '') {
                    $matched = $this->findMemberByName($kth->id, $kthValue);
                    if ($matched) {
                        $matched->update([
                            'jabatan' => $roleLabel,
                            'is_active' => true,
                        ]);
                        $this->demoteRoleHolders($kth->id, $roleLabel, $matched->id);
                    } else {
                        $created = KthMember::create([
                            'kth_id' => $kth->id,
                            'user_id' => $ownerUserId,
                            'nama_lengkap' => $kthValue,
                            'jabatan' => $roleLabel,
                            'is_active' => true,
                        ]);
                        $this->demoteRoleHolders($kth->id, $roleLabel, $created->id);
                    }
                }
            }

            if (!$hasAnyMembers && is_array($kth->daftar_anggota)) {
                foreach ($kth->daftar_anggota as $rawName) {
                    $memberName = trim((string) $rawName);
                    if ($memberName === '') {
                        continue;
                    }
                    if (!$this->findMemberByName($kth->id, $memberName)) {
                        KthMember::create([
                            'kth_id' => $kth->id,
                            'user_id' => $ownerUserId,
                            'nama_lengkap' => $memberName,
                            'jabatan' => 'Anggota',
                            'is_active' => true,
                        ]);
                    }
                }
            }

            $this->syncKthColumnsFromMembers($kth);
        });
    }

    /**
     * Menjaga konsistensi jabatan unik dan kolom pengurus pada KTH setelah anggota ditambah/diubah.
     */
    public function syncAfterMemberSave(Kth $kth, KthMember $member): KthMember
    {
        return DB::transaction(function () use ($kth, $member) {
            $normalizedJabatan = self::normalizeJabatan($member->jabatan);
            if ($member->jabatan !== $normalizedJabatan) {
                $member->jabatan = $normalizedJabatan;
                $member->save();
            }

            if ($member->is_active && self::isUniqueLeadershipRole($normalizedJabatan)) {
                $this->demoteRoleHolders($kth->id, $normalizedJabatan, $member->id);
            }

            $this->syncKthColumnsFromMembers($kth);

            return $member->fresh();
        });
    }

    /**
     * Memperbarui kolom pengurus KTH setelah anggota dihapus.
     */
    public function syncAfterMemberDelete(Kth $kth): void
    {
        DB::transaction(function () use ($kth) {
            $this->syncKthColumnsFromMembers($kth);
        });
    }

    /**
     * Mengisi kolom ketua, sekretaris, dan bendahara pada tabel kths dari pemegang jabatan aktif di kth_members.
     */
    public function syncKthColumnsFromMembers(Kth $kth): void
    {
        $updates = [];

        foreach (self::LEADERSHIP_ROLE_MAP as $column => $roleLabel) {
            $holder = $this->findActiveRoleHolder($kth->id, $roleLabel);
            $nextValue = $holder ? trim((string) $holder->nama_lengkap) : null;
            if ($nextValue === '') {
                $nextValue = null;
            }
            if ($kth->{$column} !== $nextValue) {
                $updates[$column] = $nextValue;
            }
        }

        if (!empty($updates)) {
            $kth->forceFill($updates)->save();
        }
    }

    private function findMemberByName(int $kthId, string $name): ?KthMember
    {
        $target = strtolower(trim($name));
        if ($target === '') {
            return null;
        }

        return KthMember::where('kth_id', $kthId)
            ->orderByDesc('is_active')
            ->orderBy('id')
            ->get()
            ->first(fn (KthMember $m) => strtolower(trim((string) $m->nama_lengkap)) === $target);
    }

    private function findActiveRoleHolder(int $kthId, string $roleLabel): ?KthMember
    {
        $targetRole = strtolower(trim($roleLabel));

        return KthMember::where('kth_id', $kthId)
            ->where('is_active', true)
            ->orderByDesc('updated_at')
            ->orderByDesc('id')
            ->get()
            ->first(fn (KthMember $m) => strtolower(trim((string) $m->jabatan)) === $targetRole);
    }

    private function demoteRoleHolders(int $kthId, string $roleLabel, ?int $exceptMemberId = null): void
    {
        $targetRole = strtolower(trim($roleLabel));

        $holders = KthMember::where('kth_id', $kthId)
            ->get()
            ->filter(function (KthMember $m) use ($targetRole, $exceptMemberId) {
                if ($exceptMemberId !== null && (int) $m->id === $exceptMemberId) {
                    return false;
                }
                return strtolower(trim((string) $m->jabatan)) === $targetRole;
            });

        foreach ($holders as $oldHolder) {
            $oldHolder->update(['jabatan' => 'Anggota']);
        }
    }
}
