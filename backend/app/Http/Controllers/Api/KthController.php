<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Kth;
use App\Models\KthMember;
use App\Services\KthLegalitasStorageService;
use Illuminate\Http\Request;

class KthController extends Controller
{
    public function __construct(
        private readonly KthLegalitasStorageService $storageService
    ) {}

    private function isAdmin($user): bool
    {
        return $user && strtolower((string) ($user->role ?? 'user')) === 'admin';
    }

    public function index(Request $request)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $query = Kth::query()->withCount(['legalitasDocuments', 'members', 'attendances']);
        if (!$this->isAdmin($user)) {
            $query->where('user_id', $user->id);
        }

        $search = trim((string) $request->query('search', ''));
        if ($search !== '') {
            $term = '%' . strtolower($search) . '%';
            $query->where(function ($q) use ($term) {
                $q->whereRaw('LOWER(nama_kth) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(kode_kth, \'\')) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(ketua, \'\')) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(desa_kelurahan, \'\')) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(kecamatan, \'\')) LIKE ?', [$term])
                    ->orWhereRaw('LOWER(COALESCE(kabupaten_kota, \'\')) LIKE ?', [$term]);
            });
        }

        $items = $query->orderByDesc('updated_at')->orderByDesc('id')->get();

        return response()->json([
            'success' => true,
            'message' => 'Daftar data KTH berhasil diambil.',
            'data' => $items,
        ]);
    }

    public function store(Request $request)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $validated = $this->validateKthPayload($request, isCreate: true);
        $validated['user_id'] = $user->id;
        $validated['status_kth'] = $validated['status_kth'] ?? 'aktif';
        $validated['satuan_luas'] = $validated['satuan_luas'] ?? 'Ha';
        $validated['status_legalitas'] = $validated['status_legalitas'] ?? 'belum_lengkap';

        $kth = Kth::create($validated);
        $this->syncLeadershipAndMembers($kth, $user->id);
        $kth->loadCount(['legalitasDocuments', 'members', 'attendances']);

        return response()->json([
            'success' => true,
            'message' => 'Data KTH berhasil ditambahkan.',
            'data' => $kth,
        ], 201);
    }

    public function show(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $query = Kth::with([
            'legalitasDocuments' => fn ($q) => $q->orderByDesc('created_at'),
            'members' => fn ($q) => $q->orderByDesc('is_active')->orderBy('nama_lengkap'),
        ])->withCount(['legalitasDocuments', 'members', 'attendances']);

        if (!$this->isAdmin($user)) {
            $query->where('user_id', $user->id);
        }

        $kth = $query->find($id);
        if (!$kth) {
            return response()->json([
                'success' => false,
                'message' => 'Data KTH tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        return response()->json([
            'success' => true,
            'message' => 'Detail KTH berhasil diambil.',
            'data' => $kth,
        ]);
    }

    public function update(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $query = Kth::query();
        if (!$this->isAdmin($user)) {
            $query->where('user_id', $user->id);
        }

        $kth = $query->find($id);
        if (!$kth) {
            return response()->json([
                'success' => false,
                'message' => 'Data KTH tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        $validated = $this->validateKthPayload($request, isCreate: false);
        unset($validated['user_id']);

        $kth->update($validated);
        $this->syncLeadershipAndMembers($kth, $user->id);
        $kth->loadCount(['legalitasDocuments', 'members', 'attendances']);

        return response()->json([
            'success' => true,
            'message' => 'Data KTH berhasil diperbarui.',
            'data' => $kth,
        ]);
    }

    public function destroy(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $query = Kth::with('legalitasDocuments');
        if (!$this->isAdmin($user)) {
            $query->where('user_id', $user->id);
        }

        $kth = $query->find($id);
        if (!$kth) {
            return response()->json([
                'success' => false,
                'message' => 'Data KTH tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        foreach ($kth->legalitasDocuments as $doc) {
            try {
                $this->storageService->deleteFile($doc->storage_bucket, $doc->storage_path);
            } catch (\Throwable $e) {
                // Lanjutkan penghapusan record lain
            }
        }

        $kth->delete();

        return response()->json([
            'success' => true,
            'message' => 'Data KTH dan seluruh dokumen legalitasnya berhasil dihapus.',
        ]);
    }

    /**
     * @return array<string, mixed>
     */
    private function validateKthPayload(Request $request, bool $isCreate): array
    {
        return $request->validate([
            'nama_kth' => ($isCreate ? 'required' : 'sometimes|required') . '|string|max:255',
            'kode_kth' => 'nullable|string|max:100',
            'tahun_pembentukan' => 'nullable|integer|min:1900|max:2100',
            'status_kth' => 'nullable|string|max:50',
            'kategori_kelompok' => 'nullable|string|max:150',
            'ketua' => 'nullable|string|max:255',
            'sekretaris' => 'nullable|string|max:255',
            'bendahara' => 'nullable|string|max:255',
            'jumlah_anggota' => 'nullable|integer|min:0',
            'daftar_anggota' => 'nullable|array',
            'provinsi' => 'nullable|string|max:150',
            'kabupaten_kota' => 'nullable|string|max:150',
            'kecamatan' => 'nullable|string|max:150',
            'desa_kelurahan' => 'nullable|string|max:150',
            'alamat_lengkap' => 'nullable|string',
            'latitude' => 'nullable|numeric',
            'longitude' => 'nullable|numeric',
            'bidang_kegiatan' => 'nullable|string|max:255',
            'jenis_usaha' => 'nullable|string|max:255',
            'potensi_kelompok' => 'nullable|string',
            'luas_wilayah' => 'nullable|numeric|min:0',
            'satuan_luas' => 'nullable|string|max:50',
            'deskripsi_kegiatan' => 'nullable|string',
            'catatan_tambahan' => 'nullable|string',
            'nomor_legalitas' => 'nullable|string|max:150',
            'tanggal_penerbitan' => 'nullable|date',
            'instansi_penerbit' => 'nullable|string|max:255',
            'status_legalitas' => 'nullable|string|max:50',
        ], [
            'nama_kth.required' => 'Nama Kelompok Tani Hutan (KTH) wajib diisi.',
        ]);
    }

    /**
     * Otomatis mendaftarkan Ketua, Sekretaris, Bendahara, dan daftar_anggota ke tabel kth_members
     * bila belum ada di daftar anggota KTH.
     */
    private function syncLeadershipAndMembers(Kth $kth, int $userId): void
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

        if (empty($candidates)) {
            return;
        }

        $existingNames = KthMember::where('kth_id', $kth->id)
            ->pluck('nama_lengkap')
            ->map(fn ($n) => strtolower(trim((string) $n)))
            ->flip();

        foreach ($candidates as $c) {
            $lower = strtolower($c['nama']);
            if ($lower === '' || $existingNames->has($lower)) {
                continue;
            }
            KthMember::create([
                'kth_id' => $kth->id,
                'user_id' => $userId,
                'nama_lengkap' => $c['nama'],
                'jabatan' => $c['jabatan'],
                'is_active' => true,
            ]);
            $existingNames->put($lower, true);
        }
    }
}
