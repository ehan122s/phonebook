<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Material;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class MaterialVisibilityTest extends TestCase
{
    use RefreshDatabase;

    private User $penyuluh;
    private User $koordinator;
    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();

        $this->penyuluh = User::create([
            'name' => 'Penyuluh Kehutanan 1',
            'email' => 'penyuluh1@kehutanan.go.id',
            'password' => Hash::make('password123'),
            'role' => 'user',
            'status' => 'Aktif',
            'jabatan' => 'Penyuluh Kehutanan',
        ]);

        $this->koordinator = User::create([
            'name' => 'Koordinator Wilayah 2',
            'email' => 'koordinator2@kehutanan.go.id',
            'password' => Hash::make('password123'),
            'role' => 'user',
            'status' => 'Aktif',
            'jabatan' => 'Koordinator Penyuluh',
        ]);

        $this->admin = User::create([
            'name' => 'Administrator CDK',
            'email' => 'admin@kehutanan.go.id',
            'password' => Hash::make('admin12345'),
            'role' => 'admin',
            'status' => 'Aktif',
            'jabatan' => 'Administrator',
        ]);
    }

    public function test_materials_uploaded_by_admin_penyuluh_koordinator_are_visible_and_downloadable_by_all_active_users(): void
    {
        Storage::fake('public');
        $category = Category::create(['name' => 'Penyuluhan', 'description' => 'Materi penyuluhan']);

        // 0. Legacy/existing material remains visible
        Material::create([
            'user_id' => $this->admin->id,
            'category_id' => $category->id,
            'category_name' => 'Penyuluhan',
            'title' => 'Materi Lama Sebelum Perbaikan',
            'description' => 'Data lama di database',
            'file_path' => 'https://drive.google.com/file/d/legacy123/view',
            'file_name' => 'Materi_Lama.pdf',
            'file_type' => 'PDF',
            'uploader_name' => $this->admin->name,
            'uploader_role' => 'admin',
        ]);

        // 1. Admin unggah materi via file <= 20MB
        Sanctum::actingAs($this->admin);
        $adminRes = $this->postJson('/api/materials', [
            'title' => 'Panduan RHL Admin',
            'category_id' => $category->id,
            'category_name' => 'Penyuluhan',
            'description' => 'Materi resmi dari admin',
            'file_type' => 'PDF',
            'file' => UploadedFile::fake()->createWithContent('panduan_rhl.pdf', '%PDF-1.4 panduan rhl admin'),
        ]);
        $adminRes->assertStatus(201);
        $adminMaterialId = $adminRes->json('data.id');

        // 2. Penyuluh (Akun A) unggah materi via Google Drive URL
        Sanctum::actingAs($this->penyuluh);
        $penyuluhRes = $this->postJson('/api/materials', [
            'title' => 'Teknik Agroforestri Penyuluh',
            'category_name' => 'Konservasi & Ekosistem',
            'description' => 'Materi dari penyuluh lapangan',
            'file_type' => 'PDF',
            'drive_url' => 'https://drive.google.com/file/d/abc123/view',
        ]);
        $penyuluhRes->assertStatus(201);
        $penyuluhMaterialId = $penyuluhRes->json('data.id');

        // 3. Koordinator (Akun B) unggah materi
        Sanctum::actingAs($this->koordinator);
        $koordRes = $this->postJson('/api/materials', [
            'title' => 'SOP Patroli Karhutla Koordinator',
            'category_name' => 'Kebakaran Hutan',
            'description' => 'Materi koordinasi karhutla',
            'file_type' => 'DOCX',
            'drive_url' => 'https://drive.google.com/file/d/xyz789/view',
        ]);
        $koordRes->assertStatus(201);
        $koordMaterialId = $koordRes->json('data.id');

        // 4. Verifikasi SEMUA akun aktif melihat seluruh materi (termasuk materi lama & antar-akun) tanpa cache CDN
        foreach ([$this->penyuluh, $this->koordinator, $this->admin] as $viewer) {
            Sanctum::actingAs($viewer);
            $listRes = $this->getJson('/api/materials');
            $listRes->assertStatus(200)->assertJson(['success' => true]);

            $cacheControl = strtolower((string) $listRes->headers->get('Cache-Control'));
            $this->assertStringContainsString('no-store', $cacheControl);
            $this->assertStringContainsString('no-cache', $cacheControl);

            $titles = collect($listRes->json('data'))->pluck('title')->all();
            $this->assertContains('Materi Lama Sebelum Perbaikan', $titles);
            $this->assertContains('Panduan RHL Admin', $titles);
            $this->assertContains('Teknik Agroforestri Penyuluh', $titles);
            $this->assertContains('SOP Patroli Karhutla Koordinator', $titles);

            // Verifikasi bisa membuka detail & download materi milik akun lain
            $this->getJson("/api/materials/{$adminMaterialId}")->assertStatus(200);
            $this->getJson("/api/materials/{$penyuluhMaterialId}")->assertStatus(200);
            $this->getJson("/api/materials/{$koordMaterialId}")->assertStatus(200);

            $this->get("/api/materials/{$adminMaterialId}/download")->assertStatus(200);
            $this->get("/api/materials/{$penyuluhMaterialId}/download")->assertStatus(302);
        }
    }

    public function test_material_rbac_edit_delete_and_public_routes_removed(): void
    {
        // Tanpa login tidak boleh membuat materi
        $this->postJson('/api/materials', [
            'title' => 'Anonim',
            'drive_url' => 'https://drive.google.com/file/d/anon/view',
        ])->assertStatus(401);

        // Rute /materials/public sudah dihapus
        $this->postJson('/api/materials/public', [
            'title' => 'Anonim Public',
            'drive_url' => 'https://drive.google.com/file/d/anon/view',
        ])->assertStatus(404);

        Sanctum::actingAs($this->penyuluh);
        $createRes = $this->postJson('/api/materials', [
            'title' => 'Materi Milik Penyuluh',
            'category_name' => 'Penyuluhan',
            'drive_url' => 'https://drive.google.com/file/d/own123/view',
        ]);
        $createRes->assertStatus(201);
        $materialId = $createRes->json('data.id');
        $this->assertEquals($this->penyuluh->id, $createRes->json('data.user_id'));

        // Akun 2 (Koordinator) TIDAK boleh mengedit atau menghapus materi milik Akun 1 (Penyuluh)
        Sanctum::actingAs($this->koordinator);
        $this->putJson("/api/materials/{$materialId}", ['title' => 'Dibajak Koordinator'])
            ->assertStatus(403);
        $this->deleteJson("/api/materials/{$materialId}")
            ->assertStatus(403);

        // Akun 1 (Penyuluh pemilik) BOLEH mengedit materinya sendiri
        Sanctum::actingAs($this->penyuluh);
        $this->putJson("/api/materials/{$materialId}", ['title' => 'Materi Penyuluh Revisi'])
            ->assertStatus(200)
            ->assertJsonPath('data.title', 'Materi Penyuluh Revisi');

        // Admin BOLEH mengedit & menghapus materi milik siapa saja
        Sanctum::actingAs($this->admin);
        $this->putJson("/api/materials/{$materialId}", ['title' => 'Materi Diedit Admin'])
            ->assertStatus(200)
            ->assertJsonPath('data.title', 'Materi Diedit Admin');
        $this->deleteJson("/api/materials/{$materialId}")
            ->assertStatus(200);

        $this->assertDatabaseMissing('materials', ['id' => $materialId]);
    }

    public function test_material_upload_aborts_db_insert_on_supabase_failure_and_rejects_bad_extensions(): void
    {
        Config::set('services.supabase', [
            'url' => 'https://example.supabase.co',
            'service_role_key' => 'test-service-role-key',
            'anon_key' => 'test-anon-key',
            'storage_bucket' => 'reports',
            'storage_public' => false,
            'signed_url_expires' => 300,
        ]);

        // 1. Upload gagal di Supabase Storage -> DB record TIDAK boleh dibuat
        Http::fake([
            'https://example.supabase.co/storage/v1/object/*' => Http::response(['error' => 'Storage error'], 500),
        ]);

        Sanctum::actingAs($this->penyuluh);
        $failRes = $this->post('/api/materials', [
            'title' => 'Materi Gagal Upload',
            'category_name' => 'Penyuluhan',
            'file_type' => 'PDF',
            'file' => UploadedFile::fake()->createWithContent('gagal.pdf', '%PDF-1.4 gagal upload'),
        ], ['Accept' => 'application/json']);

        $failRes->assertStatus(502);
        $this->assertDatabaseMissing('materials', ['title' => 'Materi Gagal Upload']);

        // 2. Ekstensi berbahaya ditolak dengan 422
        $badExtRes = $this->post('/api/materials', [
            'title' => 'Script Berbahaya',
            'file' => UploadedFile::fake()->createWithContent('malware.php', '<?php echo 1; ?>'),
        ], ['Accept' => 'application/json']);
        $badExtRes->assertStatus(422);
    }

    public function test_material_upload_and_download_succeeds_via_supabase_storage_across_accounts(): void
    {
        Config::set('services.supabase', [
            'url' => 'https://example.supabase.co',
            'service_role_key' => 'test-service-role-key',
            'anon_key' => 'test-anon-key',
            'storage_bucket' => 'reports',
            'storage_public' => false,
            'signed_url_expires' => 300,
        ]);

        Http::fake([
            'https://example.supabase.co/storage/v1/object/*' => Http::sequence()
                ->push(['Key' => 'reports/materials/test.pdf'], 200)
                ->push('%PDF-1.4 sample content', 200, ['Content-Type' => 'application/pdf'])
                ->push([], 200),
        ]);

        Sanctum::actingAs($this->penyuluh);
        $okRes = $this->post('/api/materials', [
            'title' => 'Materi Supabase Valid',
            'category_name' => 'Penyuluhan',
            'file_type' => 'PDF',
            'file' => UploadedFile::fake()->createWithContent('materi_valid.pdf', '%PDF-1.4 valid content'),
        ], ['Accept' => 'application/json']);

        $okRes->assertStatus(201);
        $materialId = $okRes->json('data.id');

        Sanctum::actingAs($this->koordinator);
        $dlRes = $this->get("/api/materials/{$materialId}/download");
        $dlRes->assertStatus(200);
        $this->assertSame('%PDF-1.4 sample content', $dlRes->getContent());
    }
}
