<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Kth;
use App\Models\KthMember;
use Illuminate\Http\Request;

class KthMemberController extends Controller
{
    private function isAdmin($user): bool
    {
        return $user && strtolower((string) ($user->role ?? 'user')) === 'admin';
    }

    private function findAuthorizedKth($user, $kthId): ?Kth
    {
        $query = Kth::query();
        if (!$this->isAdmin($user)) {
            $query->where('user_id', $user->id);
        }

        return $query->find($kthId);
    }

    private function findAuthorizedMember($user, $memberId): ?KthMember
    {
        $member = KthMember::with('kth')->find($memberId);
        if (!$member || !$member->kth) {
            return null;
        }
        if (!$this->isAdmin($user) && (int) $member->kth->user_id !== (int) $user->id) {
            return null;
        }

        return $member;
    }

    public function index(Request $request, $kthId)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $kth = $this->findAuthorizedKth($user, $kthId);
        if (!$kth) {
            return response()->json(['success' => false, 'message' => 'Data KTH tidak ditemukan.'], 404);
        }

        // Jika KTH sudah punya pengurus/daftar_anggota di profil KTH namun tabel kth_members masih kosong,
        // sinkronkan otomatis sekali agar langsung muncul di daftar anggota & absensi.
        if (!KthMember::where('kth_id', $kth->id)->exists()) {
            $this->bootstrapMembersFromKth($kth);
        }

        $query = KthMember::where('kth_id', $kth->id);
        if ($request->boolean('active_only')) {
            $query->where('is_active', true);
        }

        $search = trim((string) $request->query('search', ''));
        if ($search !== '') {
            $term = '%' . strtolower($search) . '%';
            $query->where(function ($q) use ($term) {
                $q->whereRaw('LOWER(nama_lengkap) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(nomor_anggota, \'\')) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(jabatan, \'\')) LIKE ?', [$term]);
            });
        }

        $members = $query->orderByDesc('is_active')->orderBy('nama_lengkap')->get();

        return response()->json([
            'success' => true,
            'message' => 'Daftar anggota KTH berhasil diambil.',
            'data' => $members,
        ]);
    }

    public function store(Request $request, $kthId)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $kth = $this->findAuthorizedKth($user, $kthId);
        if (!$kth) {
            return response()->json(['success' => false, 'message' => 'Data KTH tidak ditemukan.'], 404);
        }

        $validated = $request->validate([
            'nama_lengkap' => 'required|string|max:255',
            'nomor_anggota' => 'nullable|string|max:100',
            'jabatan' => 'nullable|string|max:100',
            'no_telepon' => 'nullable|string|max:50',
            'alamat' => 'nullable|string',
            'is_active' => 'nullable|boolean',
        ], [
            'nama_lengkap.required' => 'Nama lengkap anggota wajib diisi.',
        ]);

        $member = KthMember::create([
            'kth_id' => $kth->id,
            'user_id' => $user->id,
            'nama_lengkap' => $validated['nama_lengkap'],
            'nomor_anggota' => $validated['nomor_anggota'] ?? null,
            'jabatan' => $validated['jabatan'] ?? 'Anggota',
            'no_telepon' => $validated['no_telepon'] ?? null,
            'alamat' => $validated['alamat'] ?? null,
            'is_active' => array_key_exists('is_active', $validated) ? (bool) $validated['is_active'] : true,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Anggota KTH berhasil ditambahkan.',
            'data' => $member,
        ], 201);
    }

    public function update(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $member = $this->findAuthorizedMember($user, $id);
        if (!$member) {
            return response()->json(['success' => false, 'message' => 'Anggota KTH tidak ditemukan.'], 404);
        }

        $validated = $request->validate([
            'nama_lengkap' => 'sometimes|required|string|max:255',
            'nomor_anggota' => 'nullable|string|max:100',
            'jabatan' => 'nullable|string|max:100',
            'no_telepon' => 'nullable|string|max:50',
            'alamat' => 'nullable|string',
            'is_active' => 'nullable|boolean',
        ]);

        if (array_key_exists('is_active', $validated)) {
            $validated['is_active'] = (bool) $validated['is_active'];
        }

        $member->update($validated);

        return response()->json([
            'success' => true,
            'message' => 'Data anggota KTH berhasil diperbarui.',
            'data' => $member->fresh(),
        ]);
    }

    public function destroy(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $member = $this->findAuthorizedMember($user, $id);
        if (!$member) {
            return response()->json(['success' => false, 'message' => 'Anggota KTH tidak ditemukan.'], 404);
        }

        // Riwayat absensi lama tetap aman karena foreign key member_id memakai nullOnDelete
        // dan menyimpan snapshot nama/nomor/jabatan anggota.
        $member->delete();

        return response()->json([
            'success' => true,
            'message' => 'Anggota KTH berhasil dihapus.',
        ]);
    }

    private function bootstrapMembersFromKth(Kth $kth): void
    {
        $candidates = [];
        if (!empty($kth->ketua)) {
            $candidates[] = ['nama' => trim((string) $kth->ketua), 'jabatan' => 'Ketua'];
        }
        if (!empty($kth->sekretaris)) {
            $candidates[] = ['nama' => trim((string) $kth->sekretaris), 'jabatan' => 'Sekretaris'];
        }
        if (!empty($kth->bendahara)) {
            $candidates[] = ['nama' => trim((string) $kth->bendahara), 'jabatan' => 'Bendahara'];
        }
        if (is_array($kth->daftar_anggota)) {
            foreach ($kth->daftar_anggota as $rawName) {
                $name = trim((string) $rawName);
                if ($name !== '') {
                    $candidates[] = ['nama' => $name, 'jabatan' => 'Anggota'];
                }
            }
        }

        $seen = [];
        foreach ($candidates as $c) {
            $lower = strtolower($c['nama']);
            if ($lower === '' || isset($seen[$lower])) {
                continue;
            }
            $seen[$lower] = true;
            KthMember::create([
                'kth_id' => $kth->id,
                'user_id' => $kth->user_id,
                'nama_lengkap' => $c['nama'],
                'jabatan' => $c['jabatan'],
                'is_active' => true,
            ]);
        }
    }
}
