<?php

namespace Tests\Feature;

use App\Models\Report;
use App\Models\ReportTemplate;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class DynamicReportSystemTest extends TestCase
{
    use RefreshDatabase;

    private User $admin;
    private User $userA;
    private User $userB;

    protected function setUp(): void
    {
        parent::setUp();

        $this->admin = User::create([
            'name' => 'Admin CDK-V',
            'email' => 'admin.dynamic@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'admin',
            'status' => 'active',
        ]);

        $this->userA = User::create([
            'name' => 'User A',
            'email' => 'usera.dynamic@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);

        $this->userB = User::create([
            'name' => 'User B',
            'email' => 'userb.dynamic@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);
    }

    public function test_non_admin_cannot_manage_report_templates(): void
    {
        Sanctum::actingAs($this->userA);

        $this->postJson('/api/report-templates', [
            'name' => 'Jenis Ilegal',
            'category' => 'Umum',
        ])->assertStatus(403);

        $this->getJson('/api/admin/report-templates?include_inactive=1')
            ->assertStatus(403);
    }

    public function test_admin_can_create_reorder_and_smart_delete_dynamic_templates(): void
    {
        Sanctum::actingAs($this->admin);

        // 1. Admin membuat jenis laporan baru dengan berbagai tipe field & urutan
        $createRes = $this->postJson('/api/report-templates', [
            'name' => 'Laporan Patroli Dinamis',
            'category' => 'Pengawasan',
            'description' => 'Formulir patroli kawasan hutan',
            'fields_config' => [
                ['id' => 'catatan', 'label' => 'Catatan Tambahan', 'type' => 'textarea', 'required' => false, 'order' => 3],
                ['id' => 'kondisi', 'label' => 'Kondisi Lapangan', 'type' => 'dropdown', 'options' => ['Aman', 'Rawan'], 'required' => true, 'order' => 1],
                ['id' => 'waktu_patroli', 'label' => 'Waktu Patroli', 'type' => 'time', 'required' => true, 'order' => 2],
                ['id' => 'terverifikasi', 'label' => 'Sudah Koordinasi RT', 'type' => 'checkbox', 'required' => false, 'order' => 4, 'is_active' => true],
            ],
        ]);

        $createRes->assertStatus(201)
            ->assertJsonPath('data.name', 'Laporan Patroli Dinamis');

        $tplId = (int) $createRes->json('data.id');
        $fields = $createRes->json('data.fields_config');
        $this->assertEquals('kondisi', $fields[0]['id']);
        $this->assertEquals('waktu_patroli', $fields[1]['id']);
        $this->assertEquals('catatan', $fields[2]['id']);

        // 2. Hapus template yang belum dipakai -> terhapus permanen
        $unused = ReportTemplate::create([
            'name' => 'Template Kosong',
            'category' => 'Umum',
            'is_active' => true,
        ]);
        $delUnused = $this->deleteJson("/api/report-templates/{$unused->id}");
        $delUnused->assertStatus(200)->assertJsonPath('action', 'deleted');
        $this->assertNull(ReportTemplate::find($unused->id));

        // 3. User A membuat laporan memakai template tersebut (dan mencoba memalsukan user_id)
        Sanctum::actingAs($this->userA);

        // Gagal jika field wajib kosong saat status=terkirim
        $this->postJson('/api/reports', [
            'report_template_id' => $tplId,
            'title' => 'Patroli Blok A',
            'activity_date' => '2026-12-02',
            'location' => 'Garut',
            'status' => 'terkirim',
            'dynamic_data' => [
                'kondisi' => '',
                'waktu_patroli' => '09:00',
            ],
        ])->assertStatus(422);

        // Simpan sebagai draft berhasil walau field dinamis belum lengkap
        $draftRes = $this->postJson('/api/reports', [
            'user_id' => $this->userB->id, // spoofing harus diabaikan
            'report_template_id' => $tplId,
            'report_type' => 'Laporan Patroli Dinamis',
            'title' => 'Patroli Blok A',
            'activity_date' => '2026-12-02',
            'location' => 'Garut',
            'status' => 'draft',
            'dynamic_data' => [
                'waktu_patroli' => '09:00',
            ],
        ]);

        $draftRes->assertStatus(201);
        $reportId = (int) $draftRes->json('data.id');
        $this->assertDatabaseHas('reports', [
            'id' => $reportId,
            'user_id' => $this->userA->id, // tetap milik User A, bukan User B
            'report_template_id' => $tplId,
            'status' => 'draft',
        ], 'db_laporan');

        // 4. User A mengedit draft & mengirimkannya
        $updateRes = $this->putJson("/api/reports/{$reportId}", [
            'user_id' => $this->userB->id, // spoofing tetap diabaikan
            'status' => 'terkirim',
            'dynamic_data' => [
                'kondisi' => 'Aman',
                'waktu_patroli' => '09:00',
                'catatan' => 'Tidak ada pelanggaran',
                'terverifikasi' => true,
            ],
        ]);
        $updateRes->assertStatus(200)
            ->assertJsonPath('data.status', 'terkirim')
            ->assertJsonPath('data.user_id', $this->userA->id);

        // 5. User B tidak boleh melihat, mengedit, atau menghapus laporan milik User A
        Sanctum::actingAs($this->userB);
        $listB = $this->getJson('/api/reports');
        $listB->assertStatus(200);
        $this->assertCount(0, $listB->json('data'));

        $this->getJson("/api/reports/{$reportId}")->assertStatus(404);
        $this->putJson("/api/reports/{$reportId}", ['title' => 'Dibajak'])->assertStatus(404);
        $this->deleteJson("/api/reports/{$reportId}")->assertStatus(404);

        // 6. Admin menghapus template yang sudah dipakai -> dinonaktifkan (bukan dihapus)
        Sanctum::actingAs($this->admin);
        $delUsed = $this->deleteJson("/api/report-templates/{$tplId}");
        $delUsed->assertStatus(200)->assertJsonPath('action', 'deactivated');

        $tpl = ReportTemplate::find($tplId);
        $this->assertNotNull($tpl);
        $this->assertFalse($tpl->is_active);
    }
}
