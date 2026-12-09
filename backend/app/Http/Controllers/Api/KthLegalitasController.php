<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Kth;
use App\Models\KthLegalitasDocument;
use App\Services\KthLegalitasStorageService;
use Illuminate\Http\Request;

class KthLegalitasController extends Controller
{
    public function __construct(
        private readonly KthLegalitasStorageService $storageService
    ) {}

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

    private function findAuthorizedDocument($user, $docId): ?KthLegalitasDocument
    {
        $doc = KthLegalitasDocument::with('kth')->find($docId);
        if (!$doc || !$doc->kth) {
            return null;
        }
        if (!$this->isAdmin($user) && (int) $doc->kth->user_id !== (int) $user->id) {
            return null;
        }

        return $doc;
    }

    public function index(Request $request, $kthId)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $kth = $this->findAuthorizedKth($user, $kthId);
        if (!$kth) {
            return response()->json([
                'success' => false,
                'message' => 'Data KTH tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        $docs = KthLegalitasDocument::where('kth_id', $kth->id)
            ->orderByDesc('created_at')
            ->get()
            ->map(fn (KthLegalitasDocument $d) => $this->serializeDocument($d));

        return response()->json([
            'success' => true,
            'message' => 'Daftar dokumen legalitas KTH berhasil diambil.',
            'folder_path' => "kth/{$kth->id}/legalitas/",
            'data' => $docs,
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
            return response()->json([
                'success' => false,
                'message' => 'Data KTH tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        $validated = $request->validate([
            'nama_dokumen' => 'required|string|max:255',
            'jenis_legalitas' => 'required|string|max:150',
            'nomor_dokumen' => 'nullable|string|max:150',
            'tanggal_penerbitan' => 'nullable|date',
            'tanggal_berlaku' => 'nullable|date',
            'instansi_penerbit' => 'nullable|string|max:255',
            'keterangan' => 'nullable|string',
            'page_count' => 'nullable|integer|min:1|max:100',
            'file' => 'required|file|mimes:pdf,jpg,jpeg,png,webp|max:20480',
        ], [
            'nama_dokumen.required' => 'Nama dokumen legalitas wajib diisi.',
            'jenis_legalitas.required' => 'Jenis legalitas wajib dipilih.',
            'file.required' => 'Berkas hasil scan atau dokumen legalitas wajib dilampirkan.',
            'file.mimes' => 'Format dokumen harus berupa PDF, JPG, JPEG, PNG, atau WEBP.',
            'file.max' => 'Ukuran dokumen maksimal 20 MB.',
        ]);

        $doc = KthLegalitasDocument::create([
            'kth_id' => $kth->id,
            'user_id' => $user->id,
            'nama_dokumen' => $validated['nama_dokumen'],
            'jenis_legalitas' => $validated['jenis_legalitas'],
            'nomor_dokumen' => $validated['nomor_dokumen'] ?? null,
            'tanggal_penerbitan' => $validated['tanggal_penerbitan'] ?? null,
            'tanggal_berlaku' => $validated['tanggal_berlaku'] ?? null,
            'instansi_penerbit' => $validated['instansi_penerbit'] ?? null,
            'keterangan' => $validated['keterangan'] ?? null,
            'storage_bucket' => 'pending',
            'storage_path' => 'pending',
            'page_count' => $validated['page_count'] ?? 1,
        ]);

        try {
            $stored = $this->storageService->storeFile($kth->id, $doc->id, $request->file('file'));
            $doc->update([
                'storage_bucket' => $stored['bucket'],
                'storage_path' => $stored['path'],
                'original_name' => $stored['original_name'],
                'mime_type' => $stored['mime_type'],
                'file_type' => $stored['file_type'],
                'file_size' => $stored['file_size'],
            ]);
        } catch (\Throwable $e) {
            $doc->delete();
            return response()->json([
                'success' => false,
                'message' => $e->getMessage() ?: 'Gagal mengunggah dokumen legalitas ke penyimpanan.',
            ], 502);
        }

        if (empty($kth->status_legalitas) || $kth->status_legalitas === 'belum_lengkap') {
            $kth->update(['status_legalitas' => 'lengkap']);
        }

        return response()->json([
            'success' => true,
            'message' => 'Dokumen legalitas KTH berhasil diunggah.',
            'data' => $this->serializeDocument($doc->fresh()),
        ], 201);
    }

    public function show(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $doc = $this->findAuthorizedDocument($user, $id);
        if (!$doc) {
            return response()->json([
                'success' => false,
                'message' => 'Dokumen legalitas tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        $payload = $this->serializeDocument($doc);
        try {
            $payload['signed_url'] = $this->storageService->getSignedPreviewUrl(
                $doc->storage_bucket,
                $doc->storage_path,
                300
            );
        } catch (\Throwable $e) {
            $payload['signed_url'] = null;
        }

        return response()->json([
            'success' => true,
            'data' => $payload,
        ]);
    }

    public function update(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $doc = $this->findAuthorizedDocument($user, $id);
        if (!$doc) {
            return response()->json([
                'success' => false,
                'message' => 'Dokumen legalitas tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        $validated = $request->validate([
            'nama_dokumen' => 'sometimes|required|string|max:255',
            'jenis_legalitas' => 'sometimes|required|string|max:150',
            'nomor_dokumen' => 'nullable|string|max:150',
            'tanggal_penerbitan' => 'nullable|date',
            'tanggal_berlaku' => 'nullable|date',
            'instansi_penerbit' => 'nullable|string|max:255',
            'keterangan' => 'nullable|string',
        ]);

        $doc->update($validated);

        return response()->json([
            'success' => true,
            'message' => 'Informasi dokumen legalitas berhasil diperbarui.',
            'data' => $this->serializeDocument($doc->fresh()),
        ]);
    }

    public function replaceFile(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $doc = $this->findAuthorizedDocument($user, $id);
        if (!$doc) {
            return response()->json([
                'success' => false,
                'message' => 'Dokumen legalitas tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        $validated = $request->validate([
            'file' => 'required|file|mimes:pdf,jpg,jpeg,png,webp|max:20480',
            'page_count' => 'nullable|integer|min:1|max:100',
        ]);

        $oldBucket = $doc->storage_bucket;
        $oldPath = $doc->storage_path;

        try {
            $stored = $this->storageService->storeFile($doc->kth_id, $doc->id, $request->file('file'));
        } catch (\Throwable $e) {
            return response()->json([
                'success' => false,
                'message' => $e->getMessage() ?: 'Gagal mengganti berkas dokumen legalitas.',
            ], 502);
        }

        $doc->update([
            'storage_bucket' => $stored['bucket'],
            'storage_path' => $stored['path'],
            'original_name' => $stored['original_name'],
            'mime_type' => $stored['mime_type'],
            'file_type' => $stored['file_type'],
            'file_size' => $stored['file_size'],
            'page_count' => $validated['page_count'] ?? $doc->page_count,
        ]);

        if ($oldPath !== '' && $oldPath !== $stored['path']) {
            try {
                $this->storageService->deleteFile($oldBucket, $oldPath);
            } catch (\Throwable $e) {
                // Abaikan jika berkas lama sudah tidak ada
            }
        }

        return response()->json([
            'success' => true,
            'message' => 'Berkas dokumen legalitas berhasil diganti.',
            'data' => $this->serializeDocument($doc->fresh()),
        ]);
    }

    public function download(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $doc = $this->findAuthorizedDocument($user, $id);
        if (!$doc) {
            return response()->json([
                'success' => false,
                'message' => 'Dokumen legalitas tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        try {
            $downloaded = $this->storageService->downloadFile(
                $doc->storage_bucket,
                $doc->storage_path,
                $doc->mime_type
            );
        } catch (\Throwable $e) {
            return response()->json([
                'success' => false,
                'message' => $e->getMessage() ?: 'Berkas legalitas tidak tersedia.',
            ], 404);
        }

        $filename = preg_replace('/[^\w.\- ]+/', '_', $doc->original_name ?: ('legalitas_' . $doc->id . '.' . ($doc->file_type === 'pdf' ? 'pdf' : 'jpg')));

        return response($downloaded['content'], 200, [
            'Content-Type' => $downloaded['content_type'],
            'Content-Disposition' => 'inline; filename="' . addslashes((string) $filename) . '"',
            'X-Content-Type-Options' => 'nosniff',
            'Cache-Control' => 'private, max-age=60',
        ]);
    }

    public function destroy(Request $request, $id)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Sesi login tidak valid.'], 401);
        }

        $doc = $this->findAuthorizedDocument($user, $id);
        if (!$doc) {
            return response()->json([
                'success' => false,
                'message' => 'Dokumen legalitas tidak ditemukan atau Anda tidak memiliki akses.',
            ], 404);
        }

        try {
            $this->storageService->deleteFile($doc->storage_bucket, $doc->storage_path);
        } catch (\Throwable $e) {
            // Lanjutkan penghapusan metadata
        }

        $kth = $doc->kth;
        $doc->delete();

        if ($kth && !$kth->legalitasDocuments()->exists()) {
            $kth->update(['status_legalitas' => 'belum_lengkap']);
        }

        return response()->json([
            'success' => true,
            'message' => 'Dokumen legalitas berhasil dihapus.',
        ]);
    }

    /**
     * @return array<string, mixed>
     */
    private function serializeDocument(KthLegalitasDocument $doc): array
    {
        return [
            'id' => $doc->id,
            'kth_id' => $doc->kth_id,
            'user_id' => $doc->user_id,
            'nama_dokumen' => $doc->nama_dokumen,
            'jenis_legalitas' => $doc->jenis_legalitas,
            'nomor_dokumen' => $doc->nomor_dokumen,
            'tanggal_penerbitan' => $doc->tanggal_penerbitan?->format('Y-m-d'),
            'tanggal_berlaku' => $doc->tanggal_berlaku?->format('Y-m-d'),
            'instansi_penerbit' => $doc->instansi_penerbit,
            'keterangan' => $doc->keterangan,
            'storage_bucket' => $doc->storage_bucket,
            'storage_path' => $doc->storage_path,
            'original_name' => $doc->original_name,
            'mime_type' => $doc->mime_type,
            'file_type' => $doc->file_type,
            'file_size' => (int) $doc->file_size,
            'page_count' => (int) $doc->page_count,
            'download_url' => url("/api/kth-legalitas/{$doc->id}/download"),
            'created_at' => $doc->created_at?->toIso8601String(),
            'updated_at' => $doc->updated_at?->toIso8601String(),
        ];
    }
}
