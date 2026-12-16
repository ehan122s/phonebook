<?php

namespace Tests\Feature;

use App\Mail\EmailVerificationCodeMail;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Mail;
use Tests\TestCase;

class EmailVerificationTest extends TestCase
{
    use RefreshDatabase;

    public function test_register_sends_verification_code_and_blocks_login_until_verified(): void
    {
        Mail::fake();

        $registerRes = $this->postJson('/api/register', [
            'name' => 'Budi Santoso, S.Hut',
            'email' => 'Budi.Santoso@Example.com',
            'whatsapp_number' => '081234567890',
            'employment_status' => 'PNS',
            'nip' => '198801012015031001',
            'jabatan' => 'Penyuluh Kehutanan',
            'wilayah' => 'CDK Wilayah Garut',
            'password' => 'password123',
            'password_confirmation' => 'password123',
            'role' => 'admin',
        ]);

        $registerRes->assertStatus(201)
            ->assertJson([
                'success' => true,
                'requires_verification' => true,
            ]);

        $this->assertDatabaseHas('users', [
            'email' => 'budi.santoso@example.com',
            'role' => 'user',
            'status' => 'Menunggu Verifikasi',
            'email_verified_at' => null,
        ]);

        $sentCode = null;
        Mail::assertSent(EmailVerificationCodeMail::class, function (EmailVerificationCodeMail $mail) use (&$sentCode) {
            $sentCode = $mail->code;
            return $mail->hasTo('budi.santoso@example.com') && strlen($mail->code) === 6;
        });
        $this->assertNotNull($sentCode);

        // Login before verification must fail with 403 + requires_verification
        $loginBefore = $this->postJson('/api/login', [
            'email' => 'budi.santoso@example.com',
            'password' => 'password123',
        ]);
        $loginBefore->assertStatus(403)
            ->assertJson([
                'success' => false,
                'requires_verification' => true,
                'email' => 'budi.santoso@example.com',
            ]);

        // Wrong code must fail with 422
        $wrongCode = $sentCode === '000000' ? '111111' : '000000';
        $wrongRes = $this->postJson('/api/email/verify-code', [
            'email' => 'budi.santoso@example.com',
            'code' => $wrongCode,
        ]);
        $wrongRes->assertStatus(422)
            ->assertJson(['success' => false]);

        // Valid code verifies email, activates account, and returns token
        $verifyRes = $this->postJson('/api/email/verify-code', [
            'email' => 'budi.santoso@example.com',
            'code' => $sentCode,
        ]);
        $verifyRes->assertStatus(200)
            ->assertJson([
                'success' => true,
            ])
            ->assertJsonStructure([
                'data' => ['user', 'token'],
            ]);

        $user = User::where('email', 'budi.santoso@example.com')->first();
        $this->assertNotNull($user);
        $this->assertNotNull($user->email_verified_at);
        $this->assertSame('Aktif', $user->status);

        // Login after verification succeeds
        $loginAfter = $this->postJson('/api/login', [
            'email' => 'budi.santoso@example.com',
            'password' => 'password123',
        ]);
        $loginAfter->assertStatus(200)
            ->assertJson(['success' => true]);

        // Verified email cannot be registered again (case-insensitive)
        $dupRes = $this->postJson('/api/register', [
            'name' => 'Duplikat',
            'email' => 'BUDI.SANTOSO@example.com',
            'whatsapp_number' => '081234567899',
            'employment_status' => 'Non-ASN',
            'jabatan' => 'Staf Administrasi',
            'wilayah' => 'CDK Wilayah Garut',
            'password' => 'password123',
            'password_confirmation' => 'password123',
        ]);
        $dupRes->assertStatus(422)
            ->assertJsonValidationErrors(['email']);
    }

    public function test_resend_verification_code_respects_cooldown_and_issues_new_code(): void
    {
        Mail::fake();

        $this->postJson('/api/register', [
            'name' => 'Siti Aminah',
            'email' => 'siti@example.com',
            'whatsapp_number' => '081234567891',
            'employment_status' => 'Non-ASN',
            'jabatan' => 'Staf Administrasi',
            'wilayah' => 'CDK Wilayah Garut',
            'password' => 'password123',
            'password_confirmation' => 'password123',
        ])->assertStatus(201);

        // Immediate resend hits 60s cooldown
        $tooSoon = $this->postJson('/api/email/resend-code', [
            'email' => 'siti@example.com',
        ]);
        $tooSoon->assertStatus(429)
            ->assertJson(['success' => false]);

        // Simulate cooldown passed by updating created_at
        \Illuminate\Support\Facades\DB::table('email_verification_codes')
            ->where('email', 'siti@example.com')
            ->update(['created_at' => now()->subSeconds(65)]);

        $resend = $this->postJson('/api/email/resend-code', [
            'email' => 'siti@example.com',
        ]);
        $resend->assertStatus(200)
            ->assertJson(['success' => true]);
    }

    public function test_register_sends_email_via_brevo_api_when_mail_not_faked(): void
    {
        config()->set('services.brevo.key', 'test-brevo-api-key');
        config()->set('services.brevo.sender_email', 'noreply@example.com');

        \Illuminate\Support\Facades\Http::fake([
            'https://api.brevo.com/v3/smtp/email' => \Illuminate\Support\Facades\Http::response([
                'messageId' => '<msg_123456@smtp-relay.mailin.fr>',
            ], 201),
        ]);

        $res = $this->postJson('/api/register', [
            'name' => 'Andi Wijaya',
            'email' => 'andi@example.com',
            'whatsapp_number' => '081234567892',
            'employment_status' => 'PPPK',
            'nip' => '199001012023211001',
            'jabatan' => 'Pengelola Ekosistem Hutan (PEH)',
            'wilayah' => 'CDK Wilayah Garut',
            'password' => 'password123',
            'password_confirmation' => 'password123',
        ]);

        $res->assertStatus(201)
            ->assertJson([
                'success' => true,
                'requires_verification' => true,
            ]);

        \Illuminate\Support\Facades\Http::assertSent(function ($request) {
            return $request->url() === 'https://api.brevo.com/v3/smtp/email'
                && $request->hasHeader('api-key')
                && ($request['to'][0]['email'] ?? null) === 'andi@example.com'
                && str_contains($request['htmlContent'] ?? '', 'PHONEBOOK KEHUTANAN');
        });
    }
}
