<?php

namespace App\Services;

use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * Mengelola penyimpanan dokumen legalitas KTH secara terstruktur per folder KTH:
 * kth/{kth_id}/legalitas/{document_id}/{filename}
 * Memprioritaskan Supabase Storage privat dan fallback ke disk lokal privat saat testing.
 */
class KthLegalitasStorageService
{
    public function __construct(
        private readonly SupabaseStorageService $supabase
    ) {}

    public function buildStoragePath(int $kthId, int $documentId, string $originalName, string $fallbackExt = 'pdf'): string
    {
        $ext = strtolower(pathinfo($originalName, PATHINFO_EXTENSION) ?: $fallbackExt);
        $base = pathinfo($originalName, PATHINFO_FILENAME) ?: 'legalitas';
        $safeBase = Str::slug($base, '_') ?: 'legalitas';
        $safeExt = preg_replace('/[^a-z0-9]/', '', $ext) ?: $fallbackExt;

        return "kth/{$kthId}/legalitas/{$documentId}/{$safeBase}.{$safeExt}";
    }

    /**
     * @return array{bucket: string, path: string, original_name: string, mime_type: string, file_type: string, file_size: int}
     */
    public function storeFile(int $kthId, int $documentId, UploadedFile $file): array
    {
        $originalName = $file->getClientOriginalName() ?: ('legalitas_' . $documentId . '.pdf');
        $mimeType = $file->getMimeType() ?: 'application/octet-stream';
        $ext = strtolower($file->getClientOriginalExtension() ?: pathinfo($originalName, PATHINFO_EXTENSION) ?: 'pdf');
        $fileType = $ext === 'pdf' ? 'pdf' : 'image';
        $binary = file_get_contents($file->getRealPath());

        if ($binary === false || $binary === '') {
            throw new RuntimeException('Berkas dokumen tidak dapat dibaca atau kosong.');
        }

        $bucket = (string) config('services.supabase.storage_bucket', 'reports');
        $path = $this->buildStoragePath($kthId, $documentId, $originalName, $ext);

        if ($this->supabase->isConfigured()) {
            $uploaded = $this->supabase->upload($bucket, $path, $binary, $mimeType, true);
            $bucket = $uploaded['bucket'];
            $path = $uploaded['path'];
        } else {
            Storage::disk('local')->put($path, $binary);
            $bucket = 'local';
        }

        return [
            'bucket' => $bucket,
            'path' => $path,
            'original_name' => Str::limit($originalName, 250, ''),
            'mime_type' => Str::limit($mimeType, 120, ''),
            'file_type' => $fileType,
            'file_size' => (int) ($file->getSize() ?: strlen($binary)),
        ];
    }

    public function getSignedPreviewUrl(string $bucket, string $path, int $expiresIn = 300): ?string
    {
        if ($bucket === 'local') {
            return null;
        }
        if (!$this->supabase->isConfigured()) {
            return null;
        }

        return $this->supabase->createSignedUrl($bucket, $path, $expiresIn);
    }

    /**
     * @return array{content: string, content_type: string}
     */
    public function downloadFile(string $bucket, string $path, ?string $fallbackMime = null): array
    {
        if ($bucket === 'local' || !$this->supabase->isConfigured()) {
            if (!Storage::disk('local')->exists($path)) {
                throw new RuntimeException('Berkas dokumen tidak ditemukan di penyimpanan.');
            }
            return [
                'content' => Storage::disk('local')->get($path),
                'content_type' => $fallbackMime ?: 'application/octet-stream',
            ];
        }

        return $this->supabase->download($bucket, $path);
    }

    public function deleteFile(string $bucket, string $path): void
    {
        if ($path === '') {
            return;
        }

        if ($bucket === 'local' || !$this->supabase->isConfigured()) {
            Storage::disk('local')->delete($path);
            return;
        }

        $this->supabase->delete($bucket, $path);
    }
}
