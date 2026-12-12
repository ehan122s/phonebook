<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class SupabaseAuthTest extends TestCase
{
    use RefreshDatabase;

    private function makeJwt(array $payload, string $secret): string
    {
        $b64 = fn (string $s) => rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
        $header = $b64(json_encode(['alg' => 'HS256', 'typ' => 'JWT']));
        $body = $b64(json_encode($payload));
        $sig = $b64(hash_hmac('sha256', "{$header}.{$body}", $secret, true));

        return "{$header}.{$body}.{$sig}";
    }

    public function test_supabase_hs256_jwt_authenticates_and_auto_creates_user(): void
    {
        $secret = 'test-supabase-jwt-secret-32-chars!!';
        Config::set('services.supabase.jwt_secret', $secret);

        $jwt = $this->makeJwt([
            'sub' => 'supa-uuid-123',
            'email' => 'penyuluh.baru@kehutanan.go.id',
            'exp' => time() + 3600,
            'user_metadata' => [
                'full_name' => 'Penyuluh Supabase',
                'avatar_url' => 'https://example.com/avatar.png',
            ],
        ], $secret);

        $res = $this->withHeader('Authorization', "Bearer {$jwt}")
            ->getJson('/api/user');

        $res->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => [
                    'email' => 'penyuluh.baru@kehutanan.go.id',
                    'name' => 'Penyuluh Supabase',
                    'role' => 'user',
                ],
            ]);

        $this->assertDatabaseHas('users', [
            'email' => 'penyuluh.baru@kehutanan.go.id',
            'google_id' => 'supa-uuid-123',
        ]);
    }

    public function test_supabase_auth_api_fallback_authenticates_existing_user(): void
    {
        Config::set('services.supabase.jwt_secret', '');
        Config::set('services.supabase.url', 'https://demo.supabase.co');
        Config::set('services.supabase.anon_key', 'anon-test-key');

        User::create([
            'name' => 'Pegawai Aktif',
            'email' => 'aktif@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);

        Http::fake([
            'demo.supabase.co/auth/v1/user' => Http::response([
                'id' => 'supa-uuid-456',
                'email' => 'aktif@kehutanan.go.id',
                'user_metadata' => ['full_name' => 'Pegawai Aktif'],
            ], 200),
        ]);

        $res = $this->withHeader('Authorization', 'Bearer header.payload.signature')
            ->getJson('/api/user');

        $res->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => ['email' => 'aktif@kehutanan.go.id'],
            ]);
    }

    public function test_supabase_auth_upstream_failure_returns_service_unavailable(): void
    {
        Config::set('services.supabase.jwt_secret', '');
        Config::set('services.supabase.url', 'https://demo.supabase.co');
        Config::set('services.supabase.anon_key', 'anon-test-key');

        Http::fake([
            'demo.supabase.co/auth/v1/user' => Http::response([], 503),
        ]);

        $this->withHeader('Authorization', 'Bearer header.payload.signature')
            ->getJson('/api/user')
            ->assertStatus(503)
            ->assertJson([
                'success' => false,
                'message' => 'Layanan autentikasi sedang tidak tersedia. Silakan coba kembali beberapa saat lagi.',
            ]);
    }

    public function test_inactive_user_is_rejected_even_with_valid_supabase_jwt(): void
    {
        $secret = 'test-supabase-jwt-secret-32-chars!!';
        Config::set('services.supabase.jwt_secret', $secret);

        User::create([
            'name' => 'Pegawai Nonaktif',
            'email' => 'nonaktif@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'inactive',
        ]);

        $jwt = $this->makeJwt([
            'sub' => 'supa-uuid-999',
            'email' => 'nonaktif@kehutanan.go.id',
            'exp' => time() + 3600,
        ], $secret);

        $res = $this->withHeader('Authorization', "Bearer {$jwt}")
            ->getJson('/api/user');

        $res->assertStatus(403)
            ->assertJson(['success' => false]);
    }

    public function test_expired_supabase_jwt_returns_401(): void
    {
        $secret = 'test-supabase-jwt-secret-32-chars!!';
        Config::set('services.supabase.jwt_secret', $secret);

        $jwt = $this->makeJwt([
            'sub' => 'supa-uuid-expired',
            'email' => 'expired@kehutanan.go.id',
            'exp' => time() - 60,
        ], $secret);

        $res = $this->withHeader('Authorization', "Bearer {$jwt}")
            ->getJson('/api/user');

        $res->assertStatus(401)
            ->assertJson(['success' => false]);
    }
}
