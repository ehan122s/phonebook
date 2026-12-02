<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Kth;
use App\Models\KthAttendance;
use App\Models\KthAttendanceDetail;
use App\Models\KthMember;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class KthAttendanceController extends Controller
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

    private function findAuthorizedAttendance($user, $id): ?KthAttendance
    {
        $att = KthAttendance::with(['kth', 'details'])->find($id);
        if (!$att || !$att->kth) {
            return null;
        }
        if (!$this->isAdmin($user) && (int) $att->kth->user_id !== (int) $user->id) {
            return null;
        }

        return $att;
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

        $query = KthAttendance::with('details')
            ->where('kth_id', $kth->id);

        $search = trim((string) $request->query('search', ''));
        if ($search !== '') {
            $term = '%' . strtolower($search) . '%';
            $query->where(function ($q) use ($term) {
                $q->whereRaw('LOWER(nama_kegiatan) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(lokasi_kegiatan, \'\')) LIKE ?', [$term]);
            });
        }

        if ($request->filled('tanggal')) {
            $query->whereDate('tanggal_kegiatan', $request->query('tanggal'));
        }

        $items = $query->orderByDesc('tanggal_kegiatan')
            ->orderByDesc('id')
            ->get()
            ->map(fn (KthAttendance $a) => $this->serializeAttendance($a, includeDetails: false));

        return response()->json([
            'success' => true,
            'message' => 'Riwayat absensi KTH berhasil diambil.',
            'data' => $items,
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
            'nama_kegiatan' => 'required|string|max:255',
            'tanggal_kegiatan' => 'required|date',
            'waktu_kegiatan' => 'nullable|string|max:30',
            'lokasi_kegiatan' => 'nullable|string|max:255',
            'keterangan' => 'nullable|string',
            'status_absensi' => 'nullable|in:draft,final',
            'details' => 'nullable|array',
            'details.*.member_id' => 'required|integer',
            'details.*.status_kehadiran' => 'nullable|in:hadir,izin,sakit,tidak_hadir',
            'details.*.catatan' => 'nullable|string|max:255',
        ], [
            'nama_kegiatan.required' => 'Nama kegiatan absensi wajib diisi.',
            'tanggal_kegiatan.required' => 'Tanggal kegiatan wajib diisi.',
        ]);

        $rawDetails = $validated['details'] ?? [];
        $memberMap = $this->validateMembersBelongToKth($kth->id, $rawDetails);

        $attendance = DB::transaction(function () use ($kth, $user, $validated, $rawDetails, $memberMap) {
            $att = KthAttendance::create([
                'kth_id' => $kth->id,
                'user_id' => $user->id,
                'nama_kegiatan' => $validated['nama_kegiatan'],
                'tanggal_kegiatan' => $validated['tanggal_kegiatan'],
                'waktu_kegiatan' => $validated['waktu_kegiatan'] ?? null,
                'lokasi_kegiatan' => $validated['lokasi_kegiatan'] ?? null,
                'keterangan' => $validated['keterangan'] ?? null,
                'status_absensi' => $validated['status_absensi'] ?? 'draft',
            ]);

            if (!empty($rawDetails)) {
                $this->syncAttendanceDetails($att, $rawDetails, $memberMap);
            } else {
                // Otomatis daftarkan seluruh anggota aktif KTH bila details belum dikirim
                $activeMembers = KthMember::where('kth_id', $kth->id)
                    ->where('is_active', true)
                    ->orderBy('nama_lengkap')
                    ->get();
                foreach ($activeMembers as $member) {
                    KthAttendanceDetail::create([
                        'attendance_id' => $att->id,
                        'member_id' => $member->id,
                        'member_name' => $member->nama_lengkap,
                        'member_nomor' => $member->nomor_anggota,
                        'member_jabatan' => $member->jabatan,
                        'status_kehadiran' => null,
                    ]);
                }
            }

            return $att->load('details');
        });

        return response()->json([
            'success' => true,
            'message' => 'Absensi kegiatan KTH berhasil disimpan.',
            'data' => $this->serializeAttendance($attendance, includeDetails: true),
        ], 201);
    }

    public function show(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $att = $this->findAuthorizedAttendance($user, $id);
        if (!$att) {
            return response()->json(['success' => false, 'message' => 'Data absensi tidak ditemukan.'], 404);
        }

        return response()->json([
            'success' => true,
            'data' => $this->serializeAttendance($att, includeDetails: true),
        ]);
    }

    public function update(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $att = $this->findAuthorizedAttendance($user, $id);
        if (!$att) {
            return response()->json(['success' => false, 'message' => 'Data absensi tidak ditemukan.'], 404);
        }

        if ($att->status_absensi === 'final') {
            return response()->json([
                'success' => false,
                'message' => 'Absensi sudah berstatus final dan tidak dapat diubah lagi.',
            ], 422);
        }

        $validated = $request->validate([
            'nama_kegiatan' => 'sometimes|required|string|max:255',
            'tanggal_kegiatan' => 'sometimes|required|date',
            'waktu_kegiatan' => 'nullable|string|max:30',
            'lokasi_kegiatan' => 'nullable|string|max:255',
            'keterangan' => 'nullable|string',
            'status_absensi' => 'nullable|in:draft,final',
            'details' => 'nullable|array',
            'details.*.member_id' => 'required|integer',
            'details.*.status_kehadiran' => 'nullable|in:hadir,izin,sakit,tidak_hadir',
            'details.*.catatan' => 'nullable|string|max:255',
        ]);

        $rawDetails = $validated['details'] ?? null;
        $memberMap = is_array($rawDetails)
            ? $this->validateMembersBelongToKth($att->kth_id, $rawDetails)
            : collect();

        DB::transaction(function () use ($att, $validated, $rawDetails, $memberMap) {
            $attData = collect($validated)->except(['details'])->all();
            if (!empty($attData)) {
                $att->update($attData);
            }
            if (is_array($rawDetails)) {
                $this->syncAttendanceDetails($att, $rawDetails, $memberMap);
            }
        });

        $att->load('details');

        return response()->json([
            'success' => true,
            'message' => 'Absensi kegiatan KTH berhasil diperbarui.',
            'data' => $this->serializeAttendance($att, includeDetails: true),
        ]);
    }

    public function destroy(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $att = $this->findAuthorizedAttendance($user, $id);
        if (!$att) {
            return response()->json(['success' => false, 'message' => 'Data absensi tidak ditemukan.'], 404);
        }

        $att->delete();

        return response()->json([
            'success' => true,
            'message' => 'Riwayat absensi berhasil dihapus.',
        ]);
    }

    /**
     * Memastikan seluruh member_id yang dikirim benar-benar milik KTH ini (mencegah spoofing lintas KTH).
     *
     * @param  array<int, array<string, mixed>>  $rawDetails
     * @return \Illuminate\Support\Collection<int, KthMember>
     */
    private function validateMembersBelongToKth(int $kthId, array $rawDetails)
    {
        if (empty($rawDetails)) {
            return collect();
        }

        $memberIds = collect($rawDetails)->pluck('member_id')->map(fn ($v) => (int) $v)->unique()->values();
        $members = KthMember::where('kth_id', $kthId)
            ->whereIn('id', $memberIds)
            ->get()
            ->keyBy('id');

        foreach ($memberIds as $mid) {
            if (!$members->has($mid)) {
                throw ValidationException::withMessages([
                    'details' => ["Anggota dengan ID {$mid} tidak terdaftar pada KTH ini."],
                ]);
            }
        }

        return $members;
    }

    /**
     * Menyimpan/memperbarui status kehadiran per anggota tanpa duplikasi (1 anggota = 1 baris per absensi).
     *
     * @param  array<int, array<string, mixed>>  $rawDetails
     * @param  \Illuminate\Support\Collection<int, KthMember>  $memberMap
     */
    private function syncAttendanceDetails(KthAttendance $att, array $rawDetails, $memberMap): void
    {
        $seen = [];
        foreach ($rawDetails as $item) {
            $memberId = (int) $item['member_id'];
            if (isset($seen[$memberId])) {
                continue;
            }
            $seen[$memberId] = true;

            /** @var KthMember $member */
            $member = $memberMap->get($memberId);
            KthAttendanceDetail::updateOrCreate(
                [
                    'attendance_id' => $att->id,
                    'member_id' => $memberId,
                ],
                [
                    'member_name' => $member->nama_lengkap,
                    'member_nomor' => $member->nomor_anggota,
                    'member_jabatan' => $member->jabatan,
                    'status_kehadiran' => $item['status_kehadiran'] ?? null,
                    'catatan' => $item['catatan'] ?? null,
                ]
            );
        }
    }

    /**
     * @return array<string, mixed>
     */
    private function serializeAttendance(KthAttendance $att, bool $includeDetails): array
    {
        $summary = $att->computeSummary();
        $payload = [
            'id' => $att->id,
            'kth_id' => $att->kth_id,
            'user_id' => $att->user_id,
            'nama_kegiatan' => $att->nama_kegiatan,
            'tanggal_kegiatan' => $att->tanggal_kegiatan?->format('Y-m-d'),
            'waktu_kegiatan' => $att->waktu_kegiatan,
            'lokasi_kegiatan' => $att->lokasi_kegiatan,
            'keterangan' => $att->keterangan,
            'status_absensi' => $att->status_absensi,
            'summary' => $summary,
            'created_at' => $att->created_at?->toIso8601String(),
            'updated_at' => $att->updated_at?->toIso8601String(),
        ];

        if ($includeDetails) {
            $payload['details'] = $att->details->map(fn (KthAttendanceDetail $d) => [
                'id' => $d->id,
                'attendance_id' => $d->attendance_id,
                'member_id' => $d->member_id,
                'member_name' => $d->member_name,
                'member_nomor' => $d->member_nomor,
                'member_jabatan' => $d->member_jabatan,
                'status_kehadiran' => $d->status_kehadiran,
                'catatan' => $d->catatan,
            ])->values()->all();
        }

        return $payload;
    }
}
