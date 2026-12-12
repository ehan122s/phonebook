<?php

namespace Tests\Feature;

use App\Models\AppUpdate;
use App\Models\User;
use App\Services\DiscordAppUpdateService;
use Carbon\Carbon;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class AppUpdateTest extends TestCase
{
    protected function tearDown(): void
    {
        AppUpdate::where('version', 'like', '99.%')->delete();
        parent::tearDown();
    }

    public function test_latest_endpoint_returns_success()
    {
        $response = $this->getJson('/api/app-update/latest');

        $response->assertStatus(200)
            ->assertJsonStructure([
                'success',
                'data',
                'message',
            ]);
    }

    public function test_check_endpoint_detects_newer_version()
    {
        // Buat dummy update versi 99.1.0
        $update = AppUpdate::create([
            'version' => '99.1.0',
            'title' => 'Test Pembaruan Phonebook',
            'description' => 'Fitur uji coba otomatis',
            'apk_url' => 'https://phonebook-five-umber.vercel.app/test.apk',
            'type' => 'optional',
            'is_published' => true,
            'published_at' => Carbon::now('Asia/Jakarta'),
        ]);

        // Klien versi 99.0.0 harus terdeteksi ada update
        $res = $this->postJson('/api/app-update/check', ['version' => '99.0.0']);
        $res->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => [
                    'has_update' => true,
                    'is_mandatory' => false,
                    'latest_version' => '99.1.0',
                ],
            ]);

        // Klien versi 99.1.0 tidak boleh terdeteksi ada update
        $resCurrent = $this->postJson('/api/app-update/check', ['version' => '99.1.0']);
        $resCurrent->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => [
                    'has_update' => false,
                    'is_mandatory' => false,
                ],
            ]);

        // Klien versi 99.2.0 (lebih tinggi) tidak boleh terdeteksi ada update
        $resNewer = $this->postJson('/api/app-update/check', ['version' => '99.2.0']);
        $resNewer->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => [
                    'has_update' => false,
                ],
            ]);

        $update->delete();
    }

    public function test_check_endpoint_detects_mandatory_update()
    {
        $update = AppUpdate::create([
            'version' => '99.2.0',
            'title' => 'Test Pembaruan Wajib',
            'description' => 'Pembaruan keamanan wajib',
            'apk_url' => 'https://phonebook-five-umber.vercel.app/mandatory.apk',
            'type' => 'mandatory',
            'is_published' => true,
            'published_at' => Carbon::now('Asia/Jakarta'),
        ]);

        $res = $this->postJson('/api/app-update/check', ['version' => '99.0.0']);
        $res->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => [
                    'has_update' => true,
                    'is_mandatory' => true,
                ],
            ]);

        $update->delete();
    }

    public function test_management_endpoints_require_admin_authentication()
    {
        $this->getJson('/api/app-update/history')->assertUnauthorized();
        $this->postJson('/api/app-update', [])->assertUnauthorized();

        Sanctum::actingAs(User::factory()->create([
            'role' => 'user',
            'status' => 'Aktif',
        ]));

        $this->getJson('/api/app-update/history')->assertForbidden();
        $this->postJson('/api/app-update', [])->assertForbidden();
    }

    public function test_store_endpoint_validates_https_and_semver()
    {
        Sanctum::actingAs(User::factory()->create([
            'role' => 'admin',
            'status' => 'Aktif',
        ]));

        // 1. URL bukan HTTPS
        $res = $this->postJson('/api/app-update', [
            'version' => '99.3.0',
            'title' => 'Update Test',
            'description' => 'Deskripsi update',
            'apk_url' => 'http://insecure-site.com/phonebook.apk',
            'type' => 'optional',
        ]);
        $res->assertStatus(422)
            ->assertJsonValidationErrors(['apk_url']);

        // 2. Format semver salah
        $resSemver = $this->postJson('/api/app-update', [
            'version' => 'version-abc',
            'title' => 'Update Test',
            'description' => 'Deskripsi update',
            'apk_url' => 'https://phonebook-five-umber.vercel.app/app.apk',
            'type' => 'optional',
        ]);
        $resSemver->assertStatus(422)
            ->assertJsonValidationErrors(['version']);
    }

    public function test_store_creates_and_publishes_update()
    {
        Sanctum::actingAs(User::factory()->create([
            'role' => 'admin',
            'status' => 'Aktif',
        ]));

        $res = $this->postJson('/api/app-update', [
            'version' => '99.4.0',
            'title' => 'Pembaruan Sukses',
            'description' => 'Changelog lengkap',
            'apk_url' => 'https://phonebook-five-umber.vercel.app/releases/phonebook-v99.4.0.apk',
            'type' => 'optional',
            'is_published' => false,
        ]);

        $res->assertStatus(201)
            ->assertJson(['success' => true]);

        $id = $res->json('data.id');

        // Publikasikan
        $publishRes = $this->postJson("/api/app-update/{$id}/publish");
        $publishRes->assertStatus(200)
            ->assertJson([
                'success' => true,
                'data' => [
                    'is_published' => true,
                ],
            ]);

        // Hapus
        $delRes = $this->deleteJson("/api/app-update/{$id}");
        $delRes->assertStatus(200);
    }

    public function test_discord_service_builds_valid_modal_and_embeds()
    {
        $modal = DiscordAppUpdateService::buildUpdateModal();
        $this->assertEquals(9, $modal['type']);
        $this->assertEquals('modal_app_update', $modal['data']['custom_id']);
        $this->assertCount(5, $modal['data']['components']);

        $update = new AppUpdate([
            'id' => 9999,
            'version' => '99.5.0',
            'title' => 'Test Discord Update',
            'description' => 'Fitur Discord Baru',
            'apk_url' => 'https://phonebook-five-umber.vercel.app/app.apk',
            'type' => 'mandatory',
            'is_published' => false,
        ]);

        $draftEmbed = DiscordAppUpdateService::buildDraftEmbed($update, '@Admin (123)');
        $this->assertStringContainsString('DRAFT', $draftEmbed['title']);

        $publishedEmbed = DiscordAppUpdateService::buildPublishedEmbed($update, '@Admin (123)');
        $this->assertStringContainsString('RESMI DIPUBLIKASIKAN', $publishedEmbed['title']);

        $canceledEmbed = DiscordAppUpdateService::buildCanceledEmbed($update, '@Admin (123)');
        $this->assertStringContainsString('DIBATALKAN', $canceledEmbed['title']);
    }

    public function test_store_validates_sha256_file_size_and_check_supports_version_code()
    {
        Sanctum::actingAs(User::factory()->create([
            'role' => 'admin',
            'status' => 'Aktif',
        ]));

        // Tolak checksum tidak valid
        $this->postJson('/api/app-update', [
            'version' => '99.6.0',
            'title' => 'Update Invalid Checksum',
            'description' => 'Test',
            'apk_url' => 'https://github.com/ehan122s/phonebook/releases/download/v99.6.0/app.apk',
            'sha256_checksum' => 'not-a-valid-sha256',
        ])->assertStatus(422)
            ->assertJsonValidationErrors(['sha256_checksum']);

        $validSha = str_repeat('a1', 32);
        $created = $this->postJson('/api/app-update', [
            'version' => '99.6.0',
            'version_code' => 25,
            'title' => 'Update Checksum Valid',
            'description' => 'Dengan metadata lengkap',
            'apk_url' => 'https://github.com/ehan122s/phonebook/releases/download/v99.6.0/app.apk',
            'file_size' => 31457280,
            'sha256_checksum' => strtoupper($validSha),
            'is_published' => true,
        ]);

        $created->assertStatus(201)
            ->assertJsonPath('data.version_code', 25)
            ->assertJsonPath('data.file_size', 31457280)
            ->assertJsonPath('data.sha256_checksum', $validSha);

        // Versi SemVer sama (99.6.0), tapi version_code client lebih kecil -> has_update = true
        $this->postJson('/api/app-update/check', [
            'version' => '99.6.0',
            'version_code' => 24,
        ])->assertStatus(200)
            ->assertJsonPath('data.has_update', true);

        // Versi SemVer sama & version_code sama -> has_update = false
        $this->postJson('/api/app-update/check', [
            'version' => '99.6.0',
            'version_code' => 25,
        ])->assertStatus(200)
            ->assertJsonPath('data.has_update', false);
    }
}
