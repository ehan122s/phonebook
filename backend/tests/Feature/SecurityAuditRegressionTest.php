<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Material;
use App\Models\Report;
use App\Models\ReportPhoto;
use App\Models\ReportTemplate;
use App\Models\Schedule;
use App\Models\User;
use App\Models\BugReport;
use App\Services\AiAgentToolService;
use App\Services\DiscordTicketService;
use Carbon\Carbon;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class SecurityAuditRegressionTest extends TestCase
{
    use RefreshDatabase;

    private User $userA;
    private User $userB;
    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();

        $this->userA = User::create([
            'name' => 'Pegawai A',
            'email' => 'pegawai.a@kehutanan.go.id',
            'password' => Hash::make('password123'),
            'role' => 'user',
            'status' => 'Aktif',
            'email_verified_at' => now(),
            'whatsapp_number' => '081234567890',
        ]);

        $this->userB = User::create([
            'name' => 'Pegawai B',
            'email' => 'pegawai.b@kehutanan.go.id',
            'password' => Hash::make('password123'),
            'role' => 'user',
            'status' => 'Aktif',
            'email_verified_at' => now(),
        ]);

        $this->admin = User::create([
            'name' => 'Admin Kehutanan',
            'email' => 'admin.resmi@kehutanan.go.id',
            'password' => Hash::make('admin12345'),
            'role' => 'admin',
            'status' => 'Aktif',
            'email_verified_at' => now(),
        ]);
    }

    public function test_verify_email_code_never_issues_token_when_already_verified(): void
    {
        $this->admin->forceFill(['email_verified_at' => now()])->save();

        $res = $this->postJson('/api/email/verify-code', [
            'email' => $this->admin->email,
            'code' => '000000',
        ]);

        $res->assertStatus(409)
            ->assertJson([
                'success' => false,
                'already_verified' => true,
            ]);
        $this->assertNull($res->json('data.token'));
    }

    public function test_legacy_google_endpoints_removed_and_google_auth_never_auto_promotes_admin(): void
    {
        $this->postJson('/api/google-check', ['email' => $this->admin->email])->assertStatus(404);
        $this->postJson('/api/google-register', ['email' => 'admin@attacker.com', 'name' => 'X'])->assertStatus(404);
        $this->postJson('/api/google-login', ['email' => $this->admin->email, 'name' => 'Admin'])->assertStatus(404);

        Http::fake([
            'https://oauth2.googleapis.com/tokeninfo*' => Http::response([
                'iss' => 'https://accounts.google.com',
                'aud' => '52603373586-iv996p86tugj1e4nnldh994p3cec4j7n.apps.googleusercontent.com',
                'sub' => 'attacker_sub_1',
                'email' => 'admin@attacker.example',
                'email_verified' => 'true',
                'name' => 'Fake Admin',
                'exp' => time() + 3600,
            ], 200),
        ]);

        $res = $this->postJson('/api/auth/google', ['id_token' => 'valid_google_token']);
        $res->assertStatus(201)
            ->assertJsonPath('data.user.role', 'user');
    }

    public function test_ticket_action_requires_signature_or_admin_and_escapes_html_xss(): void
    {
        $ticket = BugReport::create([
            'ticket_code' => 'PB-2026-9001',
            'ticket_number' => 'PB-2026-9001',
            'user_id' => $this->userA->id,
            'reporter_name' => '<script>alert("xss")</script>',
            'reporter_email' => $this->userA->email,
            'category' => 'Bug',
            'title' => '<img src=x onerror=alert(1)>',
            'description' => 'Kendala test',
            'status' => 'MENUNGGU PERSETUJUAN',
        ]);

        // Tanpa signature / token -> 403
        $this->get("/api/tickets/{$ticket->ticket_code}/action?action=acc")
            ->assertStatus(403);

        // Dengan signed URL & aksi selesai -> form HTML ter-escape
        $signedFinishUrl = DiscordTicketService::buildSignedActionUrl($ticket->ticket_code, 'selesai', '');
        $formRes = $this->get($signedFinishUrl);
        $formRes->assertStatus(200);
        $html = $formRes->getContent();
        $this->assertStringNotContainsString('<script>alert("xss")</script>', $html);
        $this->assertStringContainsString('&lt;script&gt;alert(&quot;xss&quot;)&lt;/script&gt;', $html);
        $this->assertStringNotContainsString('<img src=x onerror=alert(1)>', $html);

        // Signed ACC JSON berhasil
        $signedAccUrl = DiscordTicketService::buildSignedActionUrl($ticket->ticket_code, 'acc', '');
        Http::fake();
        $accRes = $this->getJson($signedAccUrl);
        $accRes->assertStatus(200)
            ->assertJsonPath('ticket.status', 'DITERIMA');
    }

    public function test_materials_require_auth_or_signature_and_reject_arbitrary_file_path_or_non_drive_url(): void
    {
        Storage::fake('public');

        $material = Material::create([
            'user_id' => $this->userA->id,
            'category_name' => 'Penyuluhan',
            'title' => 'Materi Privat Auth',
            'file_path' => 'materials/sample.pdf',
            'file_name' => 'sample.pdf',
            'file_type' => 'PDF',
            'uploader_name' => $this->userA->name,
            'uploader_role' => 'user',
        ]);
        Storage::disk('public')->put('materials/sample.pdf', '%PDF-1.4 sample');

        // Unauthenticated requests are blocked
        $this->getJson('/api/materials')->assertStatus(401);
        $this->getJson("/api/materials/{$material->id}")->assertStatus(401);
        $this->get("/api/materials/{$material->id}/download")->assertStatus(401);
        $this->get("/api/materials/{$material->id}/preview")->assertStatus(401);

        // Signed preview URL succeeds
        $previewPath = parse_url($material->preview_url, PHP_URL_PATH) . '?' . parse_url($material->preview_url, PHP_URL_QUERY);
        $this->get($previewPath)->assertStatus(200);

        // Reject arbitrary file_path spoofing & non-Drive external redirect URL
        Sanctum::actingAs($this->userB);
        $this->postJson('/api/materials', [
            'title' => 'Steal Report File',
            'file_path' => 'reports/1/private.pdf',
        ])->assertStatus(422);

        $this->postJson('/api/materials', [
            'title' => 'Open Redirect Evil',
            'drive_url' => 'https://evil.example/phishing',
        ])->assertStatus(422);

        $okUpload = $this->post('/api/materials', [
            'title' => 'Valid Upload',
            'file' => UploadedFile::fake()->createWithContent('valid.pdf', '%PDF-1.4 ok'),
        ], ['Accept' => 'application/json']);
        $okUpload->assertStatus(201);
    }

    public function test_report_photos_require_signed_url_or_owner_auth(): void
    {
        $report = Report::create([
            'user_id' => $this->userA->id,
            'title' => 'Laporan A',
            'activity_date' => '2026-12-05',
            'location' => 'Garut',
            'status' => 'terkirim',
        ]);

        $photo = ReportPhoto::create([
            'report_id' => $report->id,
            'photo' => 'https://ik.imagekit.io/demo/sample.jpg',
            'imagekit_url' => 'https://ik.imagekit.io/demo/sample.jpg',
        ]);

        $this->get("/api/report-photos/{$photo->id}/file")->assertStatus(401);

        Sanctum::actingAs($this->userB);
        $this->get("/api/report-photos/{$photo->id}/file")->assertStatus(403);

        Sanctum::actingAs($this->userA);
        $this->get("/api/report-photos/{$photo->id}/file")->assertStatus(302);
    }

    public function test_non_admin_cannot_self_approve_report_or_manage_ai_categories_and_monitoring_survives_extreme_ratio(): void
    {
        Sanctum::actingAs($this->userA);

        $this->postJson('/api/reports', [
            'title' => 'Self Approved Hack',
            'activity_date' => '2026-12-05',
            'location' => 'Garut',
            'status' => 'disetujui',
        ])->assertStatus(403);

        $reportRes = $this->postJson('/api/reports', [
            'report_type' => 'monitoring',
            'title' => 'Monitoring Extreme Ratio',
            'activity_date' => '2026-12-05',
            'location' => 'Garut',
            'status' => 'terkirim',
            'activity_name' => 'Penanaman',
            'monitoring_period' => 'Desember 2026',
            'officer_name' => 'Pegawai A',
            'target_value' => 0.01,
            'target_unit' => 'ha',
            'actual_value' => 200,
            'field_facts' => 'Realisasi penuh.',
            'monitoring_data' => [
                'achievement_percentage' => 100,
                'achievement_status' => 'Manipulated',
            ],
        ]);
        $reportRes->assertStatus(201);
        $this->assertEquals(9999.99, (float) $reportRes->json('data.achievement_percentage'));
        $this->assertSame('Tercapai', $reportRes->json('data.achievement_status'));
        $this->assertSame('Tercapai', $reportRes->json('data.monitoring_data.achievement_status'));

        $this->putJson('/api/reports/' . $reportRes->json('data.id'), [
            'status' => 'disetujui',
        ])->assertStatus(403);

        $toolService = app(AiAgentToolService::class);
        $catResult = $toolService->executeTool('manage_categories', [
            'action' => 'create',
            'name' => 'Kategori Ilegal',
            'confirmed' => true,
        ], $this->userA);
        $this->assertFalse($catResult['ok']);
    }

    public function test_schedule_completion_update_does_not_resend_whatsapp_and_cron_skips_scheduled(): void
    {
        Config::set('services.fonnte.token', 'test-fonnte-token');
        Http::fake([
            'https://api.fonnte.com/send' => Http::response([
                'status' => true,
                'id' => ['msg_1001'],
                'process' => 'scheduled',
                'detail' => 'scheduled',
            ], 200),
        ]);

        Sanctum::actingAs($this->userA);
        $futureDate = Carbon::now('Asia/Jakarta')->addDays(2)->format('Y-m-d');

        $createRes = $this->postJson('/api/schedules', [
            'title' => 'Patroli Rutin',
            'date' => $futureDate,
            'start_time' => '09:00',
            'reminder_enabled' => true,
            'reminder_minutes' => 30,
            'enable_wa_notification' => true,
            'wa_phone' => '081234567890',
        ]);
        $createRes->assertStatus(201)
            ->assertJsonPath('data.whatsapp_status', 'scheduled');

        $scheduleId = (int) $createRes->json('data.id');
        Http::assertSentCount(1);

        // Tandai selesai tidak boleh mengirim WA ulang
        $this->patchJson("/api/schedules/{$scheduleId}", [
            'is_completed' => true,
        ])->assertStatus(200);
        Http::assertSentCount(1);

        // Cron tidak boleh kirim ganda bila whatsapp_message_id sudah terjadwal
        Schedule::where('id', $scheduleId)->update([
            'reminder_at' => Carbon::now('Asia/Jakarta')->subMinute(),
            'is_completed' => false,
        ]);
        Artisan::call('schedules:send-reminders');
        Http::assertSentCount(1);
    }

    public function test_logout_with_supabase_jwt_does_not_throw_500(): void
    {
        $secret = 'test-supabase-jwt-secret-32-chars!!';
        Config::set('services.supabase.jwt_secret', $secret);
        $b64 = fn (string $s) => rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
        $header = $b64(json_encode(['alg' => 'HS256', 'typ' => 'JWT']));
        $body = $b64(json_encode([
            'sub' => 'supa-logout-1',
            'email' => $this->userA->email,
            'exp' => time() + 3600,
        ]));
        $sig = $b64(hash_hmac('sha256', "{$header}.{$body}", $secret, true));
        $jwt = "{$header}.{$body}.{$sig}";

        $this->withHeader('Authorization', "Bearer {$jwt}")
            ->postJson('/api/logout')
            ->assertStatus(200)
            ->assertJson(['success' => true]);
    }

    public function test_non_admin_cannot_view_inactive_report_template(): void
    {
        $inactive = ReportTemplate::create([
            'name' => 'Template Rahasia Nonaktif',
            'category' => 'Internal',
            'is_active' => false,
        ]);

        $this->getJson("/api/report-templates/{$inactive->id}")->assertStatus(404);

        Sanctum::actingAs($this->userA);
        $this->getJson("/api/report-templates/{$inactive->id}")->assertStatus(404);

        Sanctum::actingAs($this->admin);
        $this->getJson("/api/report-templates/{$inactive->id}")->assertStatus(200);
    }

    public function test_non_admin_cannot_relay_whatsapp_to_arbitrary_phone_number(): void
    {
        $this->userA->update(['whatsapp_number' => '081234567890']);
        Sanctum::actingAs($this->userA);

        $this->postJson('/api/whatsapp/send-reminder', [
            'target_phone' => '089999999999',
            'message' => 'Pesan spam eksternal',
        ])->assertStatus(403);

        $schedule = Schedule::create([
            'user_id' => $this->userA->id,
            'title' => 'Agenda Uji',
            'date' => Carbon::now('Asia/Jakarta')->addDay()->format('Y-m-d'),
            'wa_phone' => '081234567890',
        ]);

        $this->postJson("/api/schedules/{$schedule->id}/send-whatsapp", [
            'target_phone' => '089999999999',
        ])->assertStatus(403);
    }

    public function test_google_auth_rejects_when_allowed_client_ids_empty(): void
    {
        Config::set('services.google.client_id', '');
        Config::set('services.google.allowed_client_ids', []);

        Http::fake([
            'https://oauth2.googleapis.com/tokeninfo*' => Http::response([
                'iss' => 'https://accounts.google.com',
                'aud' => 'arbitrary-third-party-client-id',
                'exp' => time() + 3600,
                'email' => 'attacker@gmail.com',
                'email_verified' => 'true',
                'sub' => 'sub-123',
            ], 200),
        ]);

        $this->postJson('/api/auth/google', ['id_token' => 'fake-token'])
            ->assertStatus(503);
    }

    public function test_non_draft_report_enforces_required_dynamic_fields_even_when_empty(): void
    {
        $tpl = ReportTemplate::create([
            'name' => 'Template Wajib Isi',
            'category' => 'Kegiatan',
            'is_active' => true,
            'fields_config' => [
                ['id' => 'lokasi_desa', 'label' => 'Desa', 'type' => 'text', 'required' => true, 'is_active' => true],
            ],
        ]);

        Sanctum::actingAs($this->userA);

        $this->postJson('/api/reports', [
            'title' => 'Laporan Tanpa Dynamic Data',
            'description' => 'Isi laporan',
            'activity_date' => '2026-12-08',
            'location' => 'Desa Uji',
            'report_template_id' => $tpl->id,
            'status' => 'terkirim',
        ])->assertStatus(422)
          ->assertJsonValidationErrors(['dynamic_data.lokasi_desa']);
    }
}
