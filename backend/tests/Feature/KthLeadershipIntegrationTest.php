<?php

namespace Tests\Feature;

use App\Models\Kth;
use App\Models\KthMember;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class KthLeadershipIntegrationTest extends TestCase
{
    use RefreshDatabase;

    private User $userA;
    private User $userB;

    protected function setUp(): void
    {
        parent::setUp();

        $this->userA = User::create([
            'name' => 'Penyuluh A',
            'email' => 'penyuluh.kth.a@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);

        $this->userB = User::create([
            'name' => 'Penyuluh B',
            'email' => 'penyuluh.kth.b@kehutanan.go.id',
            'password' => bcrypt('secret123'),
            'role' => 'user',
            'status' => 'active',
        ]);
    }

    public function test_creating_kth_with_bendahara_registers_member_and_shows_in_detail(): void
    {
        Sanctum::actingAs($this->userA);

        $createRes = $this->postJson('/api/kths', [
            'nama_kth' => 'KTH Lestari Alam',
            'ketua' => 'Asep Sunandar',
            'sekretaris' => 'Budi Santoso',
            'bendahara' => 'Siti Aminah',
            'daftar_anggota' => ['Dedi Kusuma', 'Siti Aminah'],
        ]);

        $createRes->assertStatus(201)
            ->assertJsonPath('data.ketua', 'Asep Sunandar')
            ->assertJsonPath('data.sekretaris', 'Budi Santoso')
            ->assertJsonPath('data.bendahara', 'Siti Aminah');

        $kthId = (int) $createRes->json('data.id');

        // Informasi Detail KTH langsung memuat Bendahara dan daftar anggota tanpa duplikasi
        $detailRes = $this->getJson("/api/kths/{$kthId}");
        $detailRes->assertStatus(200)
            ->assertJsonPath('data.bendahara', 'Siti Aminah')
            ->assertJsonCount(4, 'data.members');

        $membersRes = $this->getJson("/api/kths/{$kthId}/members");
        $membersRes->assertStatus(200)->assertJsonCount(4, 'data');

        $bendaharaMember = KthMember::where('kth_id', $kthId)
            ->where('nama_lengkap', 'Siti Aminah')
            ->first();
        $this->assertNotNull($bendaharaMember);
        $this->assertSame('Bendahara', $bendaharaMember->jabatan);
    }

    public function test_managing_bendahara_in_kth_members_enforces_single_holder_and_syncs_kth_info(): void
    {
        Sanctum::actingAs($this->userA);

        $kthRes = $this->postJson('/api/kths', [
            'nama_kth' => 'KTH Rimba Makmur',
            'ketua' => 'Andi Wijaya',
            'sekretaris' => 'Rina Kartika',
            'bendahara' => 'Siti Aminah',
            'daftar_anggota' => ['Dewi Lestari'],
        ])->assertStatus(201);

        $kthId = (int) $kthRes->json('data.id');

        $siti = KthMember::where('kth_id', $kthId)->where('nama_lengkap', 'Siti Aminah')->firstOrFail();
        $dewi = KthMember::where('kth_id', $kthId)->where('nama_lengkap', 'Dewi Lestari')->firstOrFail();

        // 1. Edit nama Bendahara lewat Anggota KTH -> Informasi KTH otomatis berubah
        $this->putJson("/api/kth-members/{$siti->id}", [
            'nama_lengkap' => 'Siti Aminah, S.Hut',
            'no_telepon' => '081234567890',
        ])->assertStatus(200)
            ->assertJsonPath('data.jabatan', 'Bendahara');

        $this->getJson("/api/kths/{$kthId}")
            ->assertStatus(200)
            ->assertJsonPath('data.bendahara', 'Siti Aminah, S.Hut');

        // 2. Promosikan anggota lain ('Dewi Lestari') menjadi Bendahara -> Siti otomatis turun jadi Anggota
        $this->putJson("/api/kth-members/{$dewi->id}", [
            'jabatan' => 'bendahara', // case-insensitive check
            'is_active' => true,
        ])->assertStatus(200)
            ->assertJsonPath('data.jabatan', 'Bendahara');

        $this->assertSame('Anggota', $siti->fresh()->jabatan);
        $this->assertSame('Bendahara', $dewi->fresh()->jabatan);
        $this->assertCount(1, KthMember::where('kth_id', $kthId)->where('jabatan', 'Bendahara')->where('is_active', true)->get());

        $this->getJson("/api/kths/{$kthId}")
            ->assertStatus(200)
            ->assertJsonPath('data.bendahara', 'Dewi Lestari');

        // 3. Tambah anggota baru langsung sebagai Bendahara -> Dewi otomatis jadi Anggota
        $newBendahara = $this->postJson("/api/kths/{$kthId}/members", [
            'nama_lengkap' => 'Rudi Hartono',
            'jabatan' => 'Bendahara',
            'is_active' => true,
        ])->assertStatus(201)->json('data');

        $this->assertSame('Anggota', $dewi->fresh()->jabatan);
        $this->getJson("/api/kths/{$kthId}")
            ->assertStatus(200)
            ->assertJsonPath('data.bendahara', 'Rudi Hartono');

        // 4. Hapus Bendahara -> Informasi Data KTH tidak menyimpan nama lama dan tidak membangkitkan ulang data terhapus
        $this->deleteJson("/api/kth-members/{$newBendahara['id']}")->assertStatus(200);

        $this->getJson("/api/kths/{$kthId}")
            ->assertStatus(200)
            ->assertJsonPath('data.bendahara', null);

        $this->getJson("/api/kths/{$kthId}/members")
            ->assertStatus(200);
        $this->assertNull(Kth::find($kthId)->bendahara);
    }

    public function test_kth_form_update_syncs_new_bendahara_and_demotes_old_one_with_idor_protection(): void
    {
        Sanctum::actingAs($this->userA);

        $kth = Kth::create([
            'user_id' => $this->userA->id,
            'nama_kth' => 'KTH Harapan',
            'bendahara' => 'Lama Bendahara',
        ]);

        // Simulasikan data KTH lama yg baru memiliki kolom kths.bendahara -> heal saat buka detail
        $this->getJson("/api/kths/{$kth->id}")
            ->assertStatus(200)
            ->assertJsonPath('data.bendahara', 'Lama Bendahara');

        $this->assertDatabaseHas('kth_members', [
            'kth_id' => $kth->id,
            'nama_lengkap' => 'Lama Bendahara',
            'jabatan' => 'Bendahara',
        ]);

        // Edit via KthForm mengubah bendahara -> anggota lama turun jadi Anggota, anggota baru dibuat
        $this->putJson("/api/kths/{$kth->id}", [
            'bendahara' => 'Baru Bendahara',
        ])->assertStatus(200)
            ->assertJsonPath('data.bendahara', 'Baru Bendahara');

        $this->assertDatabaseHas('kth_members', [
            'kth_id' => $kth->id,
            'nama_lengkap' => 'Lama Bendahara',
            'jabatan' => 'Anggota',
        ]);
        $this->assertDatabaseHas('kth_members', [
            'kth_id' => $kth->id,
            'nama_lengkap' => 'Baru Bendahara',
            'jabatan' => 'Bendahara',
        ]);

        // User B ditolak mengakses/memodifikasi anggota milik User A
        $targetMember = KthMember::where('kth_id', $kth->id)->firstOrFail();
        Sanctum::actingAs($this->userB);
        $this->getJson("/api/kths/{$kth->id}/members")->assertStatus(404);
        $this->postJson("/api/kths/{$kth->id}/members", [
            'nama_lengkap' => 'Penyusup',
            'jabatan' => 'Bendahara',
        ])->assertStatus(404);
        $this->putJson("/api/kth-members/{$targetMember->id}", [
            'jabatan' => 'Ketua',
        ])->assertStatus(404);
        $this->deleteJson("/api/kth-members/{$targetMember->id}")->assertStatus(404);
    }
}
