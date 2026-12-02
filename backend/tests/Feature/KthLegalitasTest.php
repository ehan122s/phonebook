<?php

namespace Tests\Feature;

use App\Models\Kth;
use App\Models\KthLegalitasDocument;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class KthLegalitasTest extends TestCase
{
    use RefreshDatabase;

    private User $userA;
    private User $userB;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        Config::set('services.supabase.url', '');
        Config::set('services.supabase.service_role_key', '');

        $this->userA = User::create([
            'name' => 'Penyuluh A',
            'email' => 'penyuluh.a@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);

        $this->userB = User::create([
            'name' => 'Penyuluh B',
            'email' => 'penyuluh.b@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);
    }

    public function test_user_can_crud_kth_and_search_by_name(): void
    {
        Sanctum::actingAs($this->userA);

        $createRes = $this->postJson('/api/kths', [
            'user_id' => $this->userB->id, // spoofing harus diabaikan
            'nama_kth' => 'KTH Bina Mandiri',
            'kode_kth' => 'KTH-001',
            'tahun_pembentukan' => 2021,
            'status_kth' => 'aktif',
            'ketua' => 'Budi Santoso',
            'jumlah_anggota' => 35,
            'kabupaten_kota' => 'Garut',
            'kecamatan' => 'Cisurupan',
            'desa_kelurahan' => 'Karanganyar',
            'bidang_kegiatan' => 'Agroforestri Kopi',
        ]);

        $createRes->assertStatus(201)
            ->assertJsonPath('data.nama_kth', 'KTH Bina Mandiri')
            ->assertJsonPath('data.user_id', $this->userA->id);

        $kthId = (int) $createRes->json('data.id');

        // Search
        $searchRes = $this->getJson('/api/kths?search=mandiri');
        $searchRes->assertStatus(200);
        $this->assertCount(1, $searchRes->json('data'));

        // Detail
        $this->getJson("/api/kths/{$kthId}")
            ->assertStatus(200)
            ->assertJsonPath('data.ketua', 'Budi Santoso');

        // Update
        $this->putJson("/api/kths/{$kthId}", [
            'jumlah_anggota' => 42,
            'catatan_tambahan' => 'Aktif pembibitan',
        ])->assertStatus(200)->assertJsonPath('data.jumlah_anggota', 42);

        // User B tidak boleh akses
        Sanctum::actingAs($this->userB);
        $this->getJson('/api/kths')->assertStatus(200)->assertJsonCount(0, 'data');
        $this->getJson("/api/kths/{$kthId}")->assertStatus(404);
        $this->putJson("/api/kths/{$kthId}", ['nama_kth' => 'Hack'])->assertStatus(404);
        $this->deleteJson("/api/kths/{$kthId}")->assertStatus(404);

        // User A hapus
        Sanctum::actingAs($this->userA);
        $this->deleteJson("/api/kths/{$kthId}")->assertStatus(200);
        $this->assertNull(Kth::find($kthId));
    }

    public function test_kth_legalitas_scan_folder_isolation_replace_download_and_delete(): void
    {
        Sanctum::actingAs($this->userA);

        $kthA = Kth::create(['user_id' => $this->userA->id, 'nama_kth' => 'KTH Rimba Jaya']);
        $kthB = Kth::create(['user_id' => $this->userA->id, 'nama_kth' => 'KTH Hijau Lestari']);

        // Upload scan PDF ke KTH A
        $fileA = UploadedFile::fake()->createWithContent('sertifikat_kth.pdf', '%PDF-1.4 fake pdf content');
        $uploadRes = $this->post("/api/kths/{$kthA->id}/legalitas", [
            'nama_dokumen' => 'Sertifikat Pengukuhan KTH',
            'jenis_legalitas' => 'Sertifikat KTH',
            'nomor_dokumen' => 'SK-123/2026',
            'tanggal_penerbitan' => '2026-05-01',
            'instansi_penerbit' => 'Dinas Kehutanan Jabar',
            'page_count' => 2,
            'file' => $fileA,
        ], ['Accept' => 'application/json']);

        $uploadRes->assertStatus(201)
            ->assertJsonPath('data.kth_id', $kthA->id)
            ->assertJsonPath('data.page_count', 2);

        $docId = (int) $uploadRes->json('data.id');
        $storagePath = (string) $uploadRes->json('data.storage_path');
        $this->assertStringStartsWith("kth/{$kthA->id}/legalitas/{$docId}/", $storagePath);
        Storage::disk('local')->assertExists($storagePath);

        // KTH B tidak boleh menampilkan dokumen KTH A
        $listB = $this->getJson("/api/kths/{$kthB->id}/legalitas");
        $listB->assertStatus(200)
            ->assertJsonPath('folder_path', "kth/{$kthB->id}/legalitas/")
            ->assertJsonCount(0, 'data');

        // Edit metadata
        $this->putJson("/api/kth-legalitas/{$docId}", [
            'nama_dokumen' => 'Sertifikat Pengukuhan KTH (Revisi)',
            'keterangan' => 'Halaman lengkap',
        ])->assertStatus(200)
            ->assertJsonPath('data.nama_dokumen', 'Sertifikat Pengukuhan KTH (Revisi)');

        // Ganti file (scan ulang -> ganti dokumen lama)
        $newScan = UploadedFile::fake()->createWithContent('scan_baru.jpg', "\xFF\xD8\xFF\xE0fake jpeg content");
        $replaceRes = $this->post("/api/kth-legalitas/{$docId}/replace-file", [
            'file' => $newScan,
            'page_count' => 1,
        ], ['Accept' => 'application/json']);

        $replaceRes->assertStatus(200);
        $newPath = (string) $replaceRes->json('data.storage_path');
        $this->assertStringStartsWith("kth/{$kthA->id}/legalitas/{$docId}/", $newPath);
        Storage::disk('local')->assertExists($newPath);
        Storage::disk('local')->assertMissing($storagePath);

        // Download / preview
        $this->get("/api/kth-legalitas/{$docId}/download")->assertStatus(200);

        // User B tidak boleh akses legalitas milik User A
        Sanctum::actingAs($this->userB);
        $this->getJson("/api/kths/{$kthA->id}/legalitas")->assertStatus(404);
        $this->postJson("/api/kths/{$kthA->id}/legalitas", [])->assertStatus(404);
        $this->getJson("/api/kth-legalitas/{$docId}")->assertStatus(404);
        $this->get("/api/kth-legalitas/{$docId}/download")->assertStatus(404);
        $this->deleteJson("/api/kth-legalitas/{$docId}")->assertStatus(404);

        // User A hapus dokumen
        Sanctum::actingAs($this->userA);
        $this->deleteJson("/api/kth-legalitas/{$docId}")->assertStatus(200);
        Storage::disk('local')->assertMissing($newPath);
        $this->assertNull(KthLegalitasDocument::find($docId));
    }

    public function test_kth_members_and_attendance_crud_summary_isolation_and_snapshot(): void
    {
        Sanctum::actingAs($this->userA);

        $kthA = Kth::create(['user_id' => $this->userA->id, 'nama_kth' => 'KTH A']);
        $kthB = Kth::create(['user_id' => $this->userA->id, 'nama_kth' => 'KTH B']);

        // 1. Tambah anggota pada KTH A dan KTH B
        $m1 = $this->postJson("/api/kths/{$kthA->id}/members", [
            'nama_lengkap' => 'Asep Sunandar',
            'nomor_anggota' => 'ANG-01',
            'jabatan' => 'Ketua',
            'is_active' => true,
        ])->assertStatus(201)->json('data');

        $m2 = $this->postJson("/api/kths/{$kthA->id}/members", [
            'nama_lengkap' => 'Budi Hartono',
            'nomor_anggota' => 'ANG-02',
            'jabatan' => 'Sekretaris',
            'is_active' => true,
        ])->assertStatus(201)->json('data');

        $mB = $this->postJson("/api/kths/{$kthB->id}/members", [
            'nama_lengkap' => 'Candra Wijaya',
            'jabatan' => 'Anggota',
        ])->assertStatus(201)->json('data');

        // Pencarian anggota
        $this->getJson("/api/kths/{$kthA->id}/members?search=asep")
            ->assertStatus(200)
            ->assertJsonCount(1, 'data');

        // 2. Tolak spoofing anggota KTH B saat membuat absensi KTH A
        $this->postJson("/api/kths/{$kthA->id}/attendances", [
            'nama_kegiatan' => 'Rapat Cross KTH',
            'tanggal_kegiatan' => '2026-12-02',
            'details' => [
                ['member_id' => $mB['id'], 'status_kehadiran' => 'hadir'],
            ],
        ])->assertStatus(422);

        // 3. Buat absensi KTH A sebagai draft (1 anggota belum diabsen -> is_complete=false)
        $attRes = $this->postJson("/api/kths/{$kthA->id}/attendances", [
            'nama_kegiatan' => 'Rapat Bulanan KTH A',
            'tanggal_kegiatan' => '2026-12-02',
            'waktu_kegiatan' => '09:00',
            'lokasi_kegiatan' => 'Balai Desa',
            'status_absensi' => 'draft',
            'details' => [
                ['member_id' => $m1['id'], 'status_kehadiran' => 'hadir'],
                ['member_id' => $m2['id'], 'status_kehadiran' => null],
            ],
        ]);
        $attRes->assertStatus(201)
            ->assertJsonPath('data.summary.total_anggota', 2)
            ->assertJsonPath('data.summary.hadir', 1)
            ->assertJsonPath('data.summary.belum_diabsen', 1)
            ->assertJsonPath('data.summary.is_complete', false);

        $attId = (int) $attRes->json('data.id');

        // KTH B tidak boleh melihat absensi KTH A
        $this->getJson("/api/kths/{$kthB->id}/attendances")
            ->assertStatus(200)
            ->assertJsonCount(0, 'data');

        // 4. Edit absensi dan finalisasi
        $this->putJson("/api/kth-attendances/{$attId}", [
            'status_absensi' => 'final',
            'details' => [
                ['member_id' => $m1['id'], 'status_kehadiran' => 'hadir'],
                ['member_id' => $m2['id'], 'status_kehadiran' => 'izin', 'catatan' => 'Acara keluarga'],
            ],
        ])->assertStatus(200)
            ->assertJsonPath('data.summary.hadir', 1)
            ->assertJsonPath('data.summary.izin', 1)
            ->assertJsonPath('data.summary.belum_diabsen', 0)
            ->assertJsonPath('data.summary.is_complete', true);

        // Setelah final tidak bisa diedit lagi
        $this->putJson("/api/kth-attendances/{$attId}", [
            'nama_kegiatan' => 'Diubah setelah final',
        ])->assertStatus(422);

        // 5. Nonaktifkan / hapus anggota -> riwayat absensi lama tetap dapat dibaca
        $this->putJson("/api/kth-members/{$m2['id']}", ['is_active' => false])->assertStatus(200);
        $this->deleteJson("/api/kth-members/{$m1['id']}")->assertStatus(200);

        $detailAfterMemberDelete = $this->getJson("/api/kth-attendances/{$attId}");
        $detailAfterMemberDelete->assertStatus(200)
            ->assertJsonCount(2, 'data.details')
            ->assertJsonPath('data.summary.hadir', 1)
            ->assertJsonPath('data.summary.izin', 1);

        // 6. User B tidak boleh akses anggota & absensi KTH A
        Sanctum::actingAs($this->userB);
        $this->getJson("/api/kths/{$kthA->id}/members")->assertStatus(404);
        $this->getJson("/api/kths/{$kthA->id}/attendances")->assertStatus(404);
        $this->getJson("/api/kth-attendances/{$attId}")->assertStatus(404);
    }
}
