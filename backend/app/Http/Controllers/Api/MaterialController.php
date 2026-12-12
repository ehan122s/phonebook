<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Middleware\SupabaseOrSanctumAuth;
use App\Models\AppNotification;
use App\Models\Material;
use App\Models\User;
use App\Services\SupabaseStorageService;
use Illuminate\Http\Request;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\ValidationException;

class MaterialController extends Controller
{
    private const ALLOWED_EXTENSIONS = [
        'pdf',
        'doc',
        'docx',
        'ppt',
        'pptx',
        'xls',
        'xlsx',
        'txt',
        'jpg',
        'jpeg',
        'png',
        'mp4',
    ];

    private const ALLOWED_MIMES = [
        'application/pdf',
        'application/msword',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'application/vnd.ms-powerpoint',
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'application/vnd.ms-excel',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'text/plain',
        'image/jpeg',
        'image/png',
        'video/mp4',
        'application/mp4',
    ];

    public function __construct(
        private readonly SupabaseStorageService $supabaseStorage
    ) {}

    private function isAdmin($user): bool
    {
        return $user && strtolower((string) $user->role) === 'admin';
    }

    private function resolveBucket(): string
    {
        return (string) (config('services.supabase.materials_bucket') ?: config('services.supabase.storage_bucket', 'reports'));
    }

    private function isExternalUrl(?string $path): bool
    {
        return is_string($path) && preg_match('/^https?:\/\//i', trim($path)) === 1;
    }

    private function isAllowedDriveUrl(?string $url): bool
    {
        if (!is_string($url)) {
            return false;
        }
        $trimmed = trim($url);
        if (!filter_var($trimmed, FILTER_VALIDATE_URL)) {
            return false;
        }
        $parts = parse_url($trimmed);
        $scheme = strtolower((string) ($parts['scheme'] ?? ''));
        $host = strtolower((string) ($parts['host'] ?? ''));
        if (!in_array($scheme, ['http', 'https'], true) || $host === '') {
            return false;
        }

        return $host === 'drive.google.com' ||
            str_ends_with($host, '.drive.google.com') ||
            $host === 'docs.google.com' ||
            str_ends_with($host, '.docs.google.com');
    }

    private function isSafeMaterialStoragePath(string $path): bool
    {
        $normalized = ltrim(str_replace('\\', '/', trim($path)), '/');
        if ($normalized === '' || str_contains($normalized, '..')) {
            return false;
        }
        return str_starts_with($normalized, 'materials/');
    }

    private function authorizeMaterialAccess(Request $request): ?\Illuminate\Http\JsonResponse
    {
        if ($request->hasValidSignature()) {
            return null;
        }

        $user = SupabaseOrSanctumAuth::resolveUserFromRequest($request);
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        if (in_array(strtolower(trim((string) ($user->status ?? 'aktif'))), ['nonaktif', 'inactive'], true)) {
            return response()->json([
                'success' => false,
                'message' => 'Akun Anda dinonaktifkan.',
            ], 403);
        }

        return null;
    }

    private function resolveMaterialMime(UploadedFile $file, string $binary, string $ext): string
    {
        $finfoMime = null;
        if (function_exists('finfo_open')) {
            $finfo = @finfo_open(FILEINFO_MIME_TYPE);
            if ($finfo !== false) {
                $detected = @finfo_buffer($finfo, $binary);
                @finfo_close($finfo);
                if (is_string($detected) && $detected !== '') {
                    $finfoMime = strtolower($detected);
                }
            }
        }

        $clientMime = strtolower((string) ($file->getMimeType() ?: $finfoMime ?: ''));

        if ($ext === 'docx' && in_array($finfoMime, ['application/zip', 'application/octet-stream', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'], true)) {
            return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
        }
        if ($ext === 'pptx' && in_array($finfoMime, ['application/zip', 'application/octet-stream', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'], true)) {
            return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
        }
        if ($ext === 'xlsx' && in_array($finfoMime, ['application/zip', 'application/octet-stream', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'], true)) {
            return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
        }
        if ($ext === 'doc' && in_array($finfoMime, ['application/msword', 'application/x-ole-storage', 'application/octet-stream'], true)) {
            return 'application/msword';
        }
        if ($ext === 'ppt' && in_array($finfoMime, ['application/vnd.ms-powerpoint', 'application/x-ole-storage', 'application/octet-stream'], true)) {
            return 'application/vnd.ms-powerpoint';
        }
        if ($ext === 'xls' && in_array($finfoMime, ['application/vnd.ms-excel', 'application/x-ole-storage', 'application/octet-stream'], true)) {
            return 'application/vnd.ms-excel';
        }
        if ($ext === 'mp4' && in_array($finfoMime, ['video/mp4', 'application/mp4', 'application/octet-stream', 'video/quicktime'], true)) {
            return 'video/mp4';
        }

        return $finfoMime ?: ($clientMime ?: 'application/octet-stream');
    }

    /**
     * Validasi dan simpan file materi ke Supabase Storage (atau disk lokal pada non-produksi).
     *
     * @return array{file_path: string, file_name: string, file_type: string}
     */
    private function uploadMaterialFile(UploadedFile $file, int $userId): array
    {
        $ext = strtolower((string) $file->getClientOriginalExtension());
        if (!in_array($ext, self::ALLOWED_EXTENSIONS, true)) {
            throw ValidationException::withMessages([
                'file' => ['Ekstensi file tidak didukung. Gunakan PDF, DOC, DOCX, PPT, PPTX, XLS, XLSX, TXT, JPG, PNG, atau MP4.'],
            ]);
        }

        $size = (int) $file->getSize();
        if ($size <= 0 || $size > (20480 * 1024)) {
            throw ValidationException::withMessages([
                'file' => ['Ukuran file materi maksimal 20 MB dan tidak boleh kosong.'],
            ]);
        }

        $realPath = $file->getRealPath();
        $binary = $realPath && file_exists($realPath) ? file_get_contents($realPath) : false;
        if ($binary === false || $binary === '') {
            throw ValidationException::withMessages([
                'file' => ['Berkas materi tidak dapat dibaca.'],
            ]);
        }

        $detectedMime = $this->resolveMaterialMime($file, $binary, $ext);
        if (!in_array($detectedMime, self::ALLOWED_MIMES, true)) {
            throw ValidationException::withMessages([
                'file' => ['Tipe MIME berkas tidak diizinkan untuk materi edukasi.'],
            ]);
        }

        $originalName = $file->getClientOriginalName() ?: "materi.{$ext}";
        $cleanBase = pathinfo(preg_replace('/[^A-Za-z0-9._-]/', '_', $originalName), PATHINFO_FILENAME);
        $cleanBase = trim((string) $cleanBase, '._-') ?: 'materi';
        $uniqueName = "{$cleanBase}_" . date('YmdHis') . '_' . substr(uniqid('', false), -5) . ".{$ext}";
        $storagePath = "materials/{$userId}/{$uniqueName}";

        if ($this->supabaseStorage->isConfigured()) {
            $uploaded = $this->supabaseStorage->upload(
                $this->resolveBucket(),
                $storagePath,
                $binary,
                $detectedMime
            );
            $storagePath = $uploaded['path'];
        } elseif (app()->environment('production')) {
            throw new \RuntimeException('Layanan penyimpanan file Supabase Storage belum dikonfigurasi pada server produksi.');
        } else {
            $stored = $file->storeAs("materials/{$userId}", $uniqueName, 'public');
            if (!$stored) {
                throw new \RuntimeException('Gagal menyimpan file materi ke penyimpanan lokal.');
            }
            $storagePath = $stored;
        }

        return [
            'file_path' => $storagePath,
            'file_name' => $originalName,
            'file_type' => strtoupper($ext),
        ];
    }

    private function deleteMaterialFile(?string $filePath): void
    {
        if (empty($filePath) || $this->isExternalUrl($filePath)) {
            return;
        }

        if ($this->supabaseStorage->isConfigured()) {
            $this->supabaseStorage->delete($this->resolveBucket(), $filePath);
            return;
        }

        try {
            if (Storage::disk('public')->exists($filePath)) {
                Storage::disk('public')->delete($filePath);
            }
        } catch (\Throwable $e) {
            Log::warning('Material local file delete warning', ['path' => $filePath, 'error' => $e->getMessage()]);
        }
    }

    /**
     * Display a listing of educational materials.
     * Accessible by ALL users (publicly or authenticated).
     */
    public function index()
    {
        $materials = Material::with([
            'user:id,name,email,role,nip,jabatan,wilayah',
            'category:id,name',
        ])->latest()->get();

        return response()->json([
            'success' => true,
            'message' => 'Data materi edukasi berhasil diambil',
            'data' => $materials,
        ])->header('Cache-Control', 'no-store, no-cache, must-revalidate')
          ->header('Pragma', 'no-cache');
    }

    /**
     * Display a specific material.
     */
    public function show($id)
    {
        $material = Material::with(['user:id,name,email,role,nip,jabatan,wilayah', 'category'])
            ->find($id);

        if (!$material) {
            return response()->json([
                'success' => false,
                'message' => 'Materi edukasi tidak ditemukan',
            ], 404);
        }

        return response()->json([
            'success' => true,
            'data' => $material,
        ])->header('Cache-Control', 'no-store, no-cache, must-revalidate');
    }

    private function mimeFromExtension(string $ext): string
    {
        return match (strtolower($ext)) {
            'pdf' => 'application/pdf',
            'jpg', 'jpeg' => 'image/jpeg',
            'png' => 'image/png',
            'webp' => 'image/webp',
            'doc' => 'application/msword',
            'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'xls' => 'application/vnd.ms-excel',
            'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'ppt' => 'application/vnd.ms-powerpoint',
            'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            'txt' => 'text/plain; charset=utf-8',
            'mp4' => 'video/mp4',
            default => 'application/octet-stream',
        };
    }

    /**
     * Serve material file either inline for preview or as attachment download.
     */
    private function serveMaterialFile(Material $material, bool $inline)
    {
        $filePath = trim((string) ($material->file_path ?? ''));
        $ext = strtolower(pathinfo($material->file_name ?: $filePath, PATHINFO_EXTENSION) ?: ($material->file_type ?: 'pdf'));
        $fileName = $material->file_name ?: ($material->title . '.' . $ext);
        $safeName = str_replace(['"', "\r", "\n"], '', $fileName);
        $disposition = ($inline ? 'inline' : 'attachment') . '; filename="' . $safeName . '"';
        $fallbackMime = $this->mimeFromExtension($ext);

        if ($this->isExternalUrl($filePath)) {
            return redirect($filePath);
        }

        if (!$this->isSafeMaterialStoragePath($filePath)) {
            return response()->json([
                'success' => false,
                'message' => 'Path berkas materi tidak valid.',
            ], 403);
        }

        if ($filePath !== '' && $this->supabaseStorage->isConfigured()) {
            try {
                $downloaded = $this->supabaseStorage->download($this->resolveBucket(), $filePath);
                $contentType = $downloaded['content_type'] ?: $fallbackMime;
                if (strtolower($contentType) === 'application/octet-stream' && $fallbackMime !== 'application/octet-stream') {
                    $contentType = $fallbackMime;
                }
                return response($downloaded['content'], 200, [
                    'Content-Type' => $contentType,
                    'Content-Disposition' => $disposition,
                    'X-Content-Type-Options' => 'nosniff',
                    'Cache-Control' => $inline ? 'private, max-age=300' : 'private, no-store',
                ]);
            } catch (\Throwable $e) {
                Log::warning('Material Supabase download failed', [
                    'material_id' => $material->id,
                    'path' => $filePath,
                    'error' => $e->getMessage(),
                ]);
            }
        }

        // Non-production / legacy local storage fallback
        try {
            if ($filePath !== '' && Storage::disk('public')->exists($filePath)) {
                if ($inline) {
                    return response()->file(Storage::disk('public')->path($filePath), [
                        'Content-Type' => $fallbackMime,
                        'Content-Disposition' => $disposition,
                    ]);
                }
                return Storage::disk('public')->download($filePath, $safeName);
            }

            if ($filePath !== '' && Storage::exists($filePath)) {
                if ($inline) {
                    return response()->file(Storage::path($filePath), [
                        'Content-Type' => $fallbackMime,
                        'Content-Disposition' => $disposition,
                    ]);
                }
                return Storage::download($filePath, $safeName);
            }
        } catch (\Throwable $e) {
            Log::warning('Material local download failed', [
                'material_id' => $material->id,
                'path' => $filePath,
                'error' => $e->getMessage(),
            ]);
        }

        return response()->json([
            'success' => false,
            'message' => 'Berkas materi tidak ditemukan di penyimpanan.',
        ], 404);
    }

    /**
     * Serve material inline for browser/app preview.
     */
    public function preview(Request $request, $id)
    {
        if ($denied = $this->authorizeMaterialAccess($request)) {
            return $denied;
        }

        $material = Material::find($id);

        if (!$material) {
            return response()->json([
                'success' => false,
                'message' => 'Materi tidak ditemukan',
            ], 404);
        }

        return $this->serveMaterialFile($material, true);
    }

    /**
     * Download or serve an educational material file (supports ?inline=1 for preview).
     */
    public function download(Request $request, $id)
    {
        if ($denied = $this->authorizeMaterialAccess($request)) {
            return $denied;
        }

        $material = Material::find($id);

        if (!$material) {
            return response()->json([
                'success' => false,
                'message' => 'Materi tidak ditemukan',
            ], 404);
        }

        return $this->serveMaterialFile($material, $request->boolean('inline'));
    }

    /**
     * Store a newly created educational material.
     * Records uploader details and creates notification with material_id reference.
     */
    public function store(Request $request)
    {
        $user = $request->user() ?? $request->user('sanctum');
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        $validated = $request->validate([
            'title' => 'required|string|max:255',
            'category_id' => 'nullable|exists:categories,id',
            'category_name' => 'nullable|string|max:100',
            'description' => 'nullable|string',
            'file_type' => 'nullable|string|max:50',
            'file_name' => 'nullable|string|max:255',
            'drive_url' => 'nullable|string|max:2000',
            'file' => 'nullable|file|max:20480',
        ]);

        if (
            !$request->hasFile('file') &&
            !$request->filled('drive_url')
        ) {
            throw ValidationException::withMessages([
                'file' => ['Silakan unggah berkas materi atau masukkan tautan Google Drive.'],
            ]);
        }

        // Gunakan identitas resmi akun yang sedang login (cegah spoofing)
        $uploaderName = $user->name ?: 'Penyuluh Kehutanan';
        $uploaderRole = $user->role ?: 'user';

        $filePath = '';
        $fileName = $validated['file_name'] ?? ($validated['title'] . '.pdf');
        $fileType = strtoupper($validated['file_type'] ?? 'PDF');

        if ($request->hasFile('file')) {
            try {
                $uploaded = $this->uploadMaterialFile($request->file('file'), (int) $user->id);
                $filePath = $uploaded['file_path'];
                $fileName = $uploaded['file_name'];
                $fileType = $uploaded['file_type'] ?: $fileType;
            } catch (ValidationException $e) {
                throw $e;
            } catch (\Throwable $e) {
                return response()->json([
                    'success' => false,
                    'message' => 'Gagal mengunggah berkas materi ke penyimpanan.',
                ], 502);
            }
        } elseif ($request->filled('drive_url')) {
            $driveUrl = trim((string) $request->input('drive_url'));
            if (!$this->isAllowedDriveUrl($driveUrl)) {
                throw ValidationException::withMessages([
                    'drive_url' => ['Tautan harus berupa URL resmi Google Drive (drive.google.com / docs.google.com).'],
                ]);
            }
            $filePath = $driveUrl;
        }

        $material = Material::create([
            'user_id' => $user->id,
            'category_id' => $validated['category_id'] ?? null,
            'category_name' => $validated['category_name'] ?? 'Penyuluhan',
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'file_path' => $filePath,
            'file_name' => $fileName,
            'file_type' => $fileType,
            'uploader_name' => $uploaderName,
            'uploader_role' => $uploaderRole,
        ]);

        // Catat notifikasi materi baru ke tabel app_notifications
        try {
            if (Schema::hasTable('app_notifications')) {
                $targetUserId = $user->id ?: User::query()->value('id');
                if ($targetUserId) {
                    AppNotification::create([
                        'user_id' => $targetUserId,
                        'type' => 'materi',
                        'title' => 'Materi Baru: ' . $material->title,
                        'message' => "Materi edukasi \"{$material->title}\" ({$material->category_name}) telah diunggah oleh {$uploaderName}.",
                        'reference_id' => 'material_' . $material->id,
                        'metadata' => [
                            'material_id' => $material->id,
                            'materialId' => (string) $material->id,
                            'title' => $material->title,
                            'category' => $material->category_name,
                            'file_type' => $material->file_type,
                            'uploader_name' => $uploaderName,
                        ],
                        'is_read' => false,
                    ]);
                }
            }
        } catch (\Throwable $e) {}

        $material->load(['user:id,name,email,role,nip,jabatan,wilayah', 'category']);

        return response()->json([
            'success' => true,
            'message' => 'Materi edukasi berhasil diupload oleh ' . $uploaderName,
            'data' => $material,
        ], 201);
    }

    /**
     * Update an educational material.
     */
    public function update(Request $request, $id)
    {
        $user = $request->user() ?? $request->user('sanctum');
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        $material = Material::find($id);

        if (!$material) {
            return response()->json([
                'success' => false,
                'message' => 'Materi tidak ditemukan',
            ], 404);
        }

        // Authorization check: Admin or creator can edit
        if (!$this->isAdmin($user) && (int) $material->user_id !== (int) $user->id) {
            return response()->json([
                'success' => false,
                'message' => 'Anda tidak memiliki hak akses untuk mengedit materi ini',
            ], 403);
        }

        $validated = $request->validate([
            'category_id' => 'nullable|exists:categories,id',
            'category_name' => 'nullable|string|max:100',
            'title' => 'required|string|max:255',
            'description' => 'nullable|string',
            'file_type' => 'nullable|string|max:50',
            'file' => 'nullable|file|max:20480',
        ]);

        $oldFilePath = $material->file_path;

        if ($request->hasFile('file')) {
            try {
                $uploaded = $this->uploadMaterialFile(
                    $request->file('file'),
                    (int) ($material->user_id ?: $user->id)
                );
                $material->file_path = $uploaded['file_path'];
                $material->file_name = $uploaded['file_name'];
                $material->file_type = $uploaded['file_type'];
            } catch (ValidationException $e) {
                throw $e;
            } catch (\Throwable $e) {
                \Illuminate\Support\Facades\Log::warning('Material file replace failed', ['type' => get_class($e)]);
                return response()->json([
                    'success' => false,
                    'message' => 'Gagal mengunggah berkas pengganti materi.',
                ], 502);
            }
        } elseif (isset($validated['file_type'])) {
            $material->file_type = strtoupper($validated['file_type']);
        }

        $material->title = $validated['title'];
        $material->category_id = $validated['category_id'] ?? $material->category_id;
        if (isset($validated['category_name'])) {
            $material->category_name = $validated['category_name'];
        }
        $material->description = $validated['description'] ?? $material->description;

        $material->save();

        if ($request->hasFile('file') && $oldFilePath && $oldFilePath !== $material->file_path) {
            $this->deleteMaterialFile($oldFilePath);
        }

        $material->load(['user:id,name,email,role,nip,jabatan,wilayah', 'category']);

        return response()->json([
            'success' => true,
            'message' => 'Materi edukasi berhasil diperbarui',
            'data' => $material,
        ]);
    }

    /**
     * Delete an educational material.
     */
    public function destroy(Request $request, $id)
    {
        $user = $request->user() ?? $request->user('sanctum');
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        $material = Material::find($id);

        if (!$material) {
            return response()->json([
                'success' => false,
                'message' => 'Materi tidak ditemukan',
            ], 404);
        }

        // Authorization check: Admin or creator can delete
        if (!$this->isAdmin($user) && (int) $material->user_id !== (int) $user->id) {
            return response()->json([
                'success' => false,
                'message' => 'Anda tidak memiliki hak untuk menghapus materi ini',
            ], 403);
        }

        $this->deleteMaterialFile($material->file_path);

        $material->delete();

        return response()->json([
            'success' => true,
            'message' => 'Materi edukasi berhasil dihapus',
        ]);
    }
}