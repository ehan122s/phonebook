<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AppUpdate;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Validator;

class AppUpdateController extends Controller
{
    private function ensureAdmin(Request $request)
    {
        $user = $request->user();
        if (!$user || strtolower(trim((string) ($user->role ?? ''))) !== 'admin') {
            return response()->json([
                'success' => false,
                'message' => 'Akses ditolak. Fitur ini khusus untuk Administrator.',
            ], 403);
        }

        return null;
    }

    /**
     * Mengambil informasi update aplikasi terbaru yang sudah dipublikasikan.
     */
    public function latest(Request $request)
    {
        $latest = AppUpdate::getLatestPublished();

        $response = response()->json([
            'success' => true,
            'data' => $latest,
            'message' => $latest ? 'Informasi update aplikasi berhasil diambil.' : 'Belum ada data update yang dipublikasikan.',
        ]);

        // Optimasi Edge & Browser Caching
        return $response->header('Cache-Control', 'public, max-age=60, s-maxage=180, stale-while-revalidate=300');
    }

    /**
     * Memeriksa apakah versi aplikasi pengguna membutuhkan pembaruan.
     */
    public function check(Request $request)
    {
        $clientVersion = (string) ($request->input('version') ?: $request->query('version') ?: '1.0.0');
        $rawCode = $request->input('version_code') ?? $request->query('version_code');
        $clientVersionCode = is_numeric($rawCode) ? (int) $rawCode : null;
        $result = AppUpdate::checkUpdate($clientVersion, $clientVersionCode);

        return response()->json([
            'success' => true,
            'data' => $result,
            'message' => $result['has_update']
                ? ($result['is_mandatory'] ? 'Pembaruan aplikasi wajib tersedia!' : 'Pembaruan aplikasi opsional tersedia.')
                : 'Aplikasi Anda sudah menggunakan versi terbaru.',
        ]);
    }

    /**
     * Mengambil riwayat pembaruan aplikasi yang telah dipublikasikan.
     */
    public function history(Request $request)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $limit = min((int) ($request->query('limit', 15)), 50);
        $updates = AppUpdate::published()
            ->orderByDesc('published_at')
            ->orderByDesc('id')
            ->limit($limit)
            ->get();

        return response()->json([
            'success' => true,
            'data' => $updates,
        ]);
    }

    /**
     * Membuat data pembaruan aplikasi baru (draft atau langsung dipublikasikan).
     */
    public function store(Request $request)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $normalizedInput = $request->all();
        if (empty($normalizedInput['version']) && !empty($normalizedInput['version_name'])) {
            $normalizedInput['version'] = $normalizedInput['version_name'];
        }
        if (empty($normalizedInput['description']) && !empty($normalizedInput['release_notes'])) {
            $normalizedInput['description'] = $normalizedInput['release_notes'];
        }
        if (empty($normalizedInput['min_supported_version']) && !empty($normalizedInput['minimum_supported_version'])) {
            $normalizedInput['min_supported_version'] = $normalizedInput['minimum_supported_version'];
        }
        if (empty($normalizedInput['type']) && array_key_exists('is_force_update', $normalizedInput)) {
            $normalizedInput['type'] = filter_var($normalizedInput['is_force_update'], FILTER_VALIDATE_BOOLEAN)
                ? 'mandatory'
                : 'optional';
        }
        if (!array_key_exists('is_published', $normalizedInput) && array_key_exists('is_active', $normalizedInput)) {
            $normalizedInput['is_published'] = $normalizedInput['is_active'];
        }

        $validator = Validator::make($normalizedInput, [
            'version' => ['required', 'string', 'max:32', 'regex:/^[0-9]+(\.[0-9]+)*(\+[0-9]+)?$/'],
            'version_code' => ['nullable', 'integer', 'min:1'],
            'title' => ['required', 'string', 'max:255'],
            'description' => ['required', 'string'],
            'apk_url' => ['required', 'url', 'regex:/^https:\/\//i'],
            'file_size' => ['nullable', 'integer', 'min:1'],
            'sha256_checksum' => ['nullable', 'string', 'size:64', 'regex:/^[a-fA-F0-9]{64}$/'],
            'type' => ['nullable', 'in:optional,mandatory,OPTIONAL,MANDATORY'],
            'is_published' => ['nullable', 'boolean'],
            'min_supported_version' => ['nullable', 'string', 'max:32'],
            'discord_user_id' => ['nullable', 'string', 'max:64'],
            'discord_user_name' => ['nullable', 'string', 'max:128'],
        ], [
            'apk_url.regex' => 'Link download APK wajib menggunakan protokol aman HTTPS (https://).',
            'version.regex' => 'Format versi harus sesuai standar semantic versioning (contoh: 1.2.0).',
            'sha256_checksum.size' => 'Checksum SHA-256 harus terdiri dari tepat 64 karakter heksadesimal.',
            'sha256_checksum.regex' => 'Format checksum SHA-256 tidak valid (harus heksadesimal 64 karakter).',
        ]);

        if ($validator->fails()) {
            return response()->json([
                'success' => false,
                'message' => 'Validasi gagal.',
                'errors' => $validator->errors(),
            ], 422);
        }

        $type = strtolower((string) ($normalizedInput['type'] ?? 'optional')) === 'mandatory' ? 'mandatory' : 'optional';
        $isPublished = filter_var($normalizedInput['is_published'] ?? false, FILTER_VALIDATE_BOOLEAN);
        $checksum = isset($normalizedInput['sha256_checksum']) && trim((string) $normalizedInput['sha256_checksum']) !== ''
            ? strtolower(trim((string) $normalizedInput['sha256_checksum']))
            : null;

        $update = AppUpdate::create([
            'version' => trim((string) $normalizedInput['version']),
            'version_code' => isset($normalizedInput['version_code']) && $normalizedInput['version_code'] !== ''
                ? (int) $normalizedInput['version_code']
                : null,
            'title' => trim((string) $normalizedInput['title']),
            'description' => trim((string) $normalizedInput['description']),
            'apk_url' => trim((string) $normalizedInput['apk_url']),
            'file_size' => isset($normalizedInput['file_size']) && $normalizedInput['file_size'] !== ''
                ? (int) $normalizedInput['file_size']
                : null,
            'sha256_checksum' => $checksum,
            'type' => $type,
            'is_published' => $isPublished,
            'published_at' => $isPublished ? Carbon::now('Asia/Jakarta') : null,
            'min_supported_version' => !empty($normalizedInput['min_supported_version'])
                ? trim((string) $normalizedInput['min_supported_version'])
                : null,
            'discord_user_id' => !empty($normalizedInput['discord_user_id'])
                ? trim((string) $normalizedInput['discord_user_id'])
                : null,
            'discord_user_name' => !empty($normalizedInput['discord_user_name'])
                ? trim((string) $normalizedInput['discord_user_name'])
                : null,
        ]);

        return response()->json([
            'success' => true,
            'message' => $isPublished ? 'Pembaruan aplikasi berhasil dipublikasikan.' : 'Draft pembaruan aplikasi berhasil disimpan.',
            'data' => $update,
        ], 201);
    }

    /**
     * Mempublikasikan draft pembaruan aplikasi.
     */
    public function publish(Request $request, $id)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $update = AppUpdate::find($id);
        if (!$update) {
            return response()->json([
                'success' => false,
                'message' => 'Data pembaruan tidak ditemukan.',
            ], 404);
        }

        $update->is_published = true;
        $update->published_at = Carbon::now('Asia/Jakarta');
        $update->save();

        // Siarkan pengumuman ke channel khusus update (1572971111266910289)
        \App\Services\DiscordAppUpdateService::broadcastPublishedUpdate($update, 'Administrator');

        return response()->json([
            'success' => true,
            'message' => "Pembaruan versi {$update->version} berhasil dipublikasikan.",
            'data' => $update,
        ]);
    }

    /**
     * Membatalkan publikasi pembaruan aplikasi.
     */
    public function unpublish(Request $request, $id)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $update = AppUpdate::find($id);
        if (!$update) {
            return response()->json([
                'success' => false,
                'message' => 'Data pembaruan tidak ditemukan.',
            ], 404);
        }

        $update->is_published = false;
        $update->save();

        return response()->json([
            'success' => true,
            'message' => "Publikasi pembaruan versi {$update->version} telah dinonaktifkan.",
            'data' => $update,
        ]);
    }

    /**
     * Menghapus record pembaruan aplikasi.
     */
    public function destroy(Request $request, $id)
    {
        if ($denied = $this->ensureAdmin($request)) {
            return $denied;
        }

        $update = AppUpdate::find($id);
        if (!$update) {
            return response()->json([
                'success' => false,
                'message' => 'Data pembaruan tidak ditemukan.',
            ], 404);
        }

        $version = $update->version;
        $update->delete();

        return response()->json([
            'success' => true,
            'message' => "Pembaruan versi {$version} berhasil dihapus.",
        ]);
    }
}
