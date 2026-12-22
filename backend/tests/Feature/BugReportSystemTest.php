<?php

namespace Tests\Feature;

use App\Http\Controllers\Api\DiscordInteractionController;
use App\Models\AppNotification;
use App\Models\BugReport;
use App\Models\BugReportHistory;
use App\Models\User;
use App\Services\DiscordTicketService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class BugReportSystemTest extends TestCase
{
    use RefreshDatabase;

    private User $reporter;
    private User $otherUser;

    protected function setUp(): void
    {
        parent::setUp();

        $this->reporter = User::create([
            'name' => 'Penyuluh Satu',
            'email' => 'penyuluh1@kehutanan.go.id',
            'password' => Hash::make('secret12345'),
            'role' => 'user',
            'status' => 'Aktif',
            'email_verified_at' => now(),
        ]);

        $this->otherUser = User::create([
            'name' => 'Penyuluh Dua',
            'email' => 'penyuluh2@kehutanan.go.id',
            'password' => Hash::make('secret12345'),
            'role' => 'user',
            'status' => 'Aktif',
            'email_verified_at' => now(),
        ]);

        Config::set('services.discord.bot_token', 'test_bot_token');
        Config::set('services.discord.guild_id', '111111111111111111');
        Config::set('services.discord.channel_id', '222222222222222222');
        Config::set('services.discord.bug_channel_id', '222222222222222222');
        Config::set('services.discord.developer_role_id', '999999999999999999');
    }

    public function test_user_can_submit_bug_report_with_screenshot_and_send_to_discord(): void
    {
        Storage::fake('public');
        Http::fake([
            'https://discord.com/api/v10/channels/*/messages' => Http::response([
                'id' => 'discord_msg_1001',
                'channel_id' => '222222222222222222',
            ], 200),
        ]);

        Sanctum::actingAs($this->reporter);

        $res = $this->post('/api/bug-reports', [
            'title' => 'Gagal menyimpan kontak',
            'category' => 'Bug Phonebook',
            'feature_page' => 'Halaman Phonebook',
            'priority' => 'Tinggi',
            'description' => 'Kontak gagal disimpan ketika menekan tombol simpan.',
            'steps_to_reproduce' => "1. Buka halaman Phonebook.\n2. Tekan simpan.",
            'app_version' => '1.0.13',
            'platform' => 'Android',
            'screenshot' => UploadedFile::fake()->image('bug.png', 400, 300),
        ], ['Accept' => 'application/json']);

        $res->assertStatus(201)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.status', 'PENDING')
            ->assertJsonPath('data.discord_sent', true);

        $ticketCode = $res->json('data.ticket_code');
        $this->assertMatchesRegularExpression('/^BUG-\d{4}-\d{5}$/', $ticketCode);

        $report = BugReport::where('ticket_code', $ticketCode)->firstOrFail();
        $this->assertSame('PENDING', $report->status);
        $this->assertSame('discord_msg_1001', $report->discord_message_id);
        $this->assertDatabaseHas('bug_report_history', [
            'bug_report_id' => $report->id,
            'to_status' => 'PENDING',
            'action' => 'created',
        ]);

        // Pastikan tidak ada password/token terkirim ke Discord
        Http::assertSent(function ($request) {
            $body = json_encode($request->data());
            return !str_contains($body, 'secret12345') && str_contains($body, 'BUG-');
        });
    }

    public function test_discord_failure_keeps_report_in_db_and_allows_retry_without_duplication(): void
    {
        Http::fake([
            'https://discord.com/api/v10/channels/*/messages' => Http::sequence()
                ->push(['message' => 'Discord down'], 500)
                ->push(['id' => 'discord_msg_retry_1'], 200),
        ]);

        Sanctum::actingAs($this->reporter);

        $res = $this->postJson('/api/bug-reports', [
            'title' => 'Tombol simpan tidak merespons',
            'category' => 'Bug Navigasi',
            'priority' => 'Sedang',
            'description' => 'Tidak ada respon saat klik simpan.',
        ]);

        $res->assertStatus(201)
            ->assertJsonPath('data.discord_sent', false);

        $id = $res->json('data.id');
        $retry = $this->postJson("/api/bug-reports/{$id}/retry-discord");
        $retry->assertStatus(200)
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.discord_sent', true);

        $this->assertSame(1, BugReport::count());
    }

    public function test_discord_role_validation_rejects_non_developer_and_allows_developer_lifecycle(): void
    {
        $report = BugReport::create([
            'ticket_code' => 'BUG-2026-00001',
            'ticket_number' => 'BUG-2026-00001',
            'user_id' => $this->reporter->id,
            'reporter_name' => $this->reporter->name,
            'category' => 'Bug Phonebook',
            'priority' => 'Tinggi',
            'title' => 'Gagal menyimpan kontak',
            'description' => 'Deskripsi test',
            'status' => 'PENDING',
        ]);

        // 1. Member tanpa role Developer ditolak
        $this->assertFalse(
            DiscordTicketService::isDeveloperAuthorized('user_1', ['123456789'])
        );

        // 2. Member dengan Role Developer ID diterima
        $this->assertTrue(
            DiscordTicketService::isDeveloperAuthorized('dev_1', ['999999999999999999'])
        );

        Http::fake();
        $controller = new DiscordInteractionController();

        // 3. Developer menerima laporan (wajib reason)
        $accRes = $controller->processTicketAction(
            $report->id,
            'acc',
            'Laporan valid, bug berhasil ditemukan dan akan segera diperbaiki.',
            '@dev_satu (dev_1)',
            'dev_1'
        );
        $this->assertSame(200, $accRes->getStatusCode());
        $report->refresh();
        $this->assertSame('DITERIMA', $report->status);
        $this->assertSame('dev_1', $report->developer_id);

        // 4. Developer lain tidak bisa mengambil laporan aktif yang sedang ditangani dev_1
        $hijackRes = $controller->processTicketAction(
            $report->id,
            'progress',
            'Coba ambil alih.',
            '@dev_dua (dev_2)',
            'dev_2'
        );
        $hijackPayload = json_decode($hijackRes->getContent(), true);
        $this->assertSame(4, $hijackPayload['type']);
        $this->assertSame('DITERIMA', $report->fresh()->status);

        // 5. Developer mengubah status menjadi Sedang Dikerjakan
        $controller->processTicketAction(
            $report->id,
            'progress',
            'Sedang memperbaiki proses penyimpanan kontak.',
            '@dev_satu (dev_1)',
            'dev_1'
        );
        $this->assertSame('SEDANG DIKERJAKAN', $report->fresh()->status);

        // 6. Developer menyelesaikan laporan
        $controller->processTicketAction(
            $report->id,
            'selesai',
            'Bug berhasil diperbaiki pada versi aplikasi terbaru.',
            '@dev_satu (dev_1)',
            'dev_1'
        );
        $this->assertSame('SELESAI', $report->fresh()->status);

        // 7. Riwayat & Notifikasi tersimpan lengkap untuk akun pelapor
        $this->assertSame(3, BugReportHistory::where('bug_report_id', $report->id)->count());
        $this->assertSame(3, AppNotification::where('user_id', $this->reporter->id)->count());
        $this->assertDatabaseHas('app_notifications', [
            'user_id' => $this->reporter->id,
            'reference_id' => "ticket_selesai_{$report->id}",
        ]);
    }

    public function test_developer_can_reject_report_with_reason_and_user_isolation_is_enforced(): void
    {
        $report = BugReport::create([
            'ticket_code' => 'BUG-2026-00002',
            'ticket_number' => 'BUG-2026-00002',
            'user_id' => $this->reporter->id,
            'reporter_name' => $this->reporter->name,
            'category' => 'Bug Tampilan',
            'priority' => 'Rendah',
            'title' => 'Teks terpotong',
            'description' => 'Teks terpotong.',
            'status' => 'PENDING',
        ]);

        Http::fake();
        $controller = new DiscordInteractionController();
        $controller->processTicketAction(
            $report->id,
            'tolak',
            'Masalah tidak dapat direproduksi. Mohon kirim langkah yang lebih lengkap.',
            '@dev_satu (dev_1)',
            'dev_1'
        );

        $report->refresh();
        $this->assertSame('DITOLAK', $report->status);
        $this->assertSame(
            'Masalah tidak dapat direproduksi. Mohon kirim langkah yang lebih lengkap.',
            $report->rejection_reason
        );

        // User lain tidak dapat mengakses laporan milik reporter
        Sanctum::actingAs($this->otherUser);
        $this->getJson("/api/bug-reports/{$report->id}")->assertStatus(403);

        // Reporter sendiri dapat membaca detail & riwayatnya
        Sanctum::actingAs($this->reporter);
        $this->getJson("/api/bug-reports/{$report->id}")
            ->assertStatus(200)
            ->assertJsonPath('data.status', 'DITOLAK');
    }
}
