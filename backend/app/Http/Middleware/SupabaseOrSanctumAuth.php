<?php

namespace App\Http\Middleware;

use App\Models\User;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Symfony\Component\HttpFoundation\Response;

/**
 * Middleware autentikasi ganda untuk API Phonebook:
 * 1. Mendukung JWT resmi dari Supabase Auth (Google OAuth / Supabase Session)
 *    dengan verifikasi HS256 lokal (jika SUPABASE_JWT_SECRET tersedia) atau
 *    verifikasi via Supabase Auth API (/auth/v1/user) + cache singkat.
 * 2. Tetap mendukung token Laravel Sanctum (login email/password & unit test).
 */
class SupabaseOrSanctumAuth
{
    private bool $supabaseAuthUnavailable = false;

    public static function resolveUserFromRequest(Request $request): ?User
    {
        $sanctumUser = Auth::guard('sanctum')->user();
        if ($sanctumUser instanceof User) {
            return $sanctumUser;
        }

        $token = trim((string) $request->bearerToken());
        if ($token === '' || substr_count($token, '.') !== 2 || str_contains($token, '|')) {
            return null;
        }

        $instance = new self();
        $claims = $instance->verifySupabaseJwt($token);
        if ($claims === null) {
            return null;
        }

        $email = strtolower(trim((string) ($claims['email'] ?? '')));
        if ($email === '') {
            return null;
        }

        return $instance->resolveOrCreateLocalUser($email, $claims);
    }

    public function handle(Request $request, Closure $next): Response
    {
        // 1. Cek sesi/guard Sanctum terlebih dahulu (termasuk Sanctum::actingAs pada test)
        $sanctumUser = Auth::guard('sanctum')->user();
        if ($sanctumUser instanceof User) {
            if (in_array(strtolower(trim((string) ($sanctumUser->status ?? 'aktif'))), ['nonaktif', 'inactive'], true)) {
                return response()->json([
                    'success' => false,
                    'message' => 'Akun Anda dinonaktifkan. Hubungi administrator.',
                ], 403);
            }

            Auth::setUser($sanctumUser);
            $request->setUserResolver(fn () => $sanctumUser);

            return $next($request);
        }

        // 2. Cek Bearer JWT Supabase Auth
        $token = trim((string) $request->bearerToken());
        if ($token === '' || substr_count($token, '.') !== 2 || str_contains($token, '|')) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        $claims = $this->verifySupabaseJwt($token);
        if ($claims === null) {
            if ($this->supabaseAuthUnavailable) {
                return response()->json([
                    'success' => false,
                    'message' => 'Layanan autentikasi sedang tidak tersedia. Silakan coba kembali beberapa saat lagi.',
                ], 503);
            }

            return response()->json([
                'success' => false,
                'message' => 'Token Supabase tidak valid atau sudah kedaluwarsa. Silakan login ulang.',
            ], 401);
        }

        $email = strtolower(trim((string) ($claims['email'] ?? '')));
        if ($email === '') {
            return response()->json([
                'success' => false,
                'message' => 'Akun Supabase tidak memiliki alamat email yang valid.',
            ], 401);
        }

        $user = $this->resolveOrCreateLocalUser($email, $claims);
        if (in_array(strtolower(trim((string) ($user->status ?? 'aktif'))), ['nonaktif', 'inactive'], true)) {
            return response()->json([
                'success' => false,
                'message' => 'Akun Anda dinonaktifkan. Hubungi administrator.',
            ], 403);
        }

        Auth::setUser($user);
        $request->setUserResolver(fn () => $user);

        return $next($request);
    }

    public static function forgetCachedToken(?string $token): void
    {
        $clean = trim((string) $token);
        if ($clean !== '') {
            Cache::forget('supabase_jwt_user_' . hash('sha256', $clean));
        }
    }

    /**
     * Memverifikasi JWT Supabase (lokal HS256 bila secret tersedia, atau via /auth/v1/user).
     *
     * @return array<string, mixed>|null
     */
    private function verifySupabaseJwt(string $token): ?array
    {
        $jwtSecret = (string) config('services.supabase.jwt_secret', '');
        if ($jwtSecret !== '') {
            $parts = explode('.', $token);
            $headerJson = count($parts) === 3 ? $this->base64UrlDecode($parts[0]) : null;
            $header = is_string($headerJson) ? json_decode($headerJson, true) : null;
            $alg = is_array($header) ? strtoupper((string) ($header['alg'] ?? '')) : '';

            if ($alg === 'HS256') {
                return $this->verifyHs256Jwt($token, $jwtSecret);
            }
        }

        $supabaseUrl = rtrim((string) config('services.supabase.url', ''), '/');
        $anonKey = (string) (config('services.supabase.anon_key') ?: config('services.supabase.service_role_key', ''));
        if ($supabaseUrl === '' || $anonKey === '') {
            $this->supabaseAuthUnavailable = true;

            return null;
        }

        $cacheKey = 'supabase_jwt_user_' . hash('sha256', $token);
        $cached = Cache::get($cacheKey);
        if (is_array($cached) && !empty($cached['email'])) {
            return $cached;
        }

        try {
            $response = Http::connectTimeout(3)
                ->timeout(8)
                ->withHeaders([
                    'apikey' => $anonKey,
                    'Authorization' => "Bearer {$token}",
                ])
                ->get("{$supabaseUrl}/auth/v1/user");

            if (!$response->successful()) {
                if ($response->serverError() || in_array($response->status(), [408, 429], true)) {
                    $this->supabaseAuthUnavailable = true;
                    Log::warning('Supabase Auth user verification returned a temporary failure', [
                        'status' => $response->status(),
                    ]);
                }

                return null;
            }

            $data = $response->json();
            if (!is_array($data) || empty($data['email'])) {
                return null;
            }

            $claims = [
                'sub' => $data['id'] ?? null,
                'email' => $data['email'],
                'user_metadata' => is_array($data['user_metadata'] ?? null) ? $data['user_metadata'] : [],
            ];

            Cache::put($cacheKey, $claims, now()->addSeconds(60));

            return $claims;
        } catch (\Throwable $e) {
            $this->supabaseAuthUnavailable = true;
            Log::warning('Supabase Auth user verification failed', [
                'type' => get_class($e),
            ]);
            return null;
        }
    }

    /**
     * Verifikasi signature & masa berlaku JWT HS256 Supabase secara lokal.
     *
     * @return array<string, mixed>|null
     */
    private function verifyHs256Jwt(string $token, string $secret): ?array
    {
        $parts = explode('.', $token);
        if (count($parts) !== 3) {
            return null;
        }

        [$headerB64, $payloadB64, $sigB64] = $parts;
        $headerJson = $this->base64UrlDecode($headerB64);
        $payloadJson = $this->base64UrlDecode($payloadB64);
        $signature = $this->base64UrlDecode($sigB64);

        if ($headerJson === null || $payloadJson === null || $signature === null) {
            return null;
        }

        $header = json_decode($headerJson, true);
        $payload = json_decode($payloadJson, true);
        if (!is_array($header) || !is_array($payload)) {
            return null;
        }

        if (($header['alg'] ?? '') !== 'HS256') {
            return null;
        }

        $expected = hash_hmac('sha256', "{$headerB64}.{$payloadB64}", $secret, true);
        if (!hash_equals($expected, $signature)) {
            return null;
        }

        $exp = isset($payload['exp']) ? (int) $payload['exp'] : 0;
        if ($exp <= 0 || $exp < time()) {
            return null;
        }

        return $payload;
    }

    private function base64UrlDecode(string $data): ?string
    {
        $padded = strtr($data, '-_', '+/');
        $mod = strlen($padded) % 4;
        if ($mod > 0) {
            $padded .= str_repeat('=', 4 - $mod);
        }
        $decoded = base64_decode($padded, true);

        return $decoded === false ? null : $decoded;
    }

    /**
     * Mencocokkan atau membuat akun lokal Phonebook dari klaim user Supabase Auth.
     *
     * @param array<string, mixed> $claims
     */
    private function resolveOrCreateLocalUser(string $email, array $claims): User
    {
        $metadata = is_array($claims['user_metadata'] ?? null) ? $claims['user_metadata'] : [];
        $name = trim((string) ($metadata['full_name'] ?? $metadata['name'] ?? explode('@', $email)[0]));
        $avatar = trim((string) ($metadata['avatar_url'] ?? $metadata['picture'] ?? ''));
        $sub = trim((string) ($claims['sub'] ?? ''));

        $user = User::whereRaw('LOWER(email) = ?', [$email])->first();
        if ($user) {
            $updates = [];
            if ($avatar !== '' && empty($user->avatar)) {
                $updates['avatar'] = $avatar;
            }
            if ($sub !== '' && empty($user->google_id)) {
                $updates['google_id'] = $sub;
            }
            if (!empty($updates)) {
                $user->update($updates);
            }

            return $user;
        }

        return User::create([
            'name' => $name !== '' ? Str::limit($name, 250, '') : explode('@', $email)[0],
            'email' => $email,
            'password' => Hash::make(Str::random(32)),
            'role' => 'user',
            'status' => 'Aktif',
            'avatar' => $avatar !== '' ? $avatar : null,
            'google_id' => $sub !== '' ? $sub : null,
        ]);
    }
}
