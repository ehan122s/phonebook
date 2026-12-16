<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Mail\EmailVerificationCodeMail;
use App\Models\User;
use Illuminate\Database\QueryException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

class AuthController extends Controller
{
    private const VERIFICATION_CODE_TTL_MINUTES = 10;
    private const VERIFICATION_MAX_ATTEMPTS = 5;
    private const VERIFICATION_RESEND_COOLDOWN_SECONDS = 60;

    private function issueAndSendVerificationCode(string $email, string $name): void
    {
        $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
        $now = now();

        DB::table('email_verification_codes')
            ->where('email', $email)
            ->whereNull('verified_at')
            ->delete();

        $recordId = DB::table('email_verification_codes')->insertGetId([
            'email' => $email,
            'code_hash' => Hash::make($code),
            'attempts' => 0,
            'expires_at' => $now->copy()->addMinutes(self::VERIFICATION_CODE_TTL_MINUTES),
            'verified_at' => null,
            'created_at' => $now,
            'updated_at' => $now,
        ]);

        try {
            $isMailFake = Mail::getFacadeRoot() instanceof \Illuminate\Support\Testing\Fakes\MailFake;
            $brevoKey = trim((string) config('services.brevo.key', ''));
            $resendKey = trim((string) config('services.resend.key', ''));

            if (!$isMailFake && ($brevoKey !== '' || $resendKey !== '')) {
                $html = view('emails.verification-code', [
                    'recipientName' => $name,
                    'code' => $code,
                    'expiresInMinutes' => self::VERIFICATION_CODE_TTL_MINUTES,
                ])->render();

                $text = view('emails.verification-code-text', [
                    'recipientName' => $name,
                    'code' => $code,
                    'expiresInMinutes' => self::VERIFICATION_CODE_TTL_MINUTES,
                ])->render();

                if ($brevoKey !== '') {
                    $senderEmail = trim((string) config('services.brevo.sender_email', ''));
                    if ($senderEmail === '' || $senderEmail === 'hello@example.com') {
                        $senderEmail = 'noreply@phonebook.id';
                    }
                    $senderName = trim((string) config('services.brevo.sender_name', 'Phonebook Kehutanan'));
                    if ($senderName === '' || $senderName === 'Example') {
                        $senderName = 'Phonebook Kehutanan';
                    }

                    $brevoResponse = Http::withHeaders([
                        'api-key' => $brevoKey,
                        'accept' => 'application/json',
                    ])
                        ->timeout(12)
                        ->post('https://api.brevo.com/v3/smtp/email', [
                            'sender' => [
                                'name' => $senderName,
                                'email' => $senderEmail,
                            ],
                            'to' => [
                                [
                                    'email' => $email,
                                    'name' => $name,
                                ],
                            ],
                            'subject' => 'Kode Verifikasi Email - Phonebook Kehutanan',
                            'htmlContent' => $html,
                            'textContent' => $text,
                        ]);

                    if (!$brevoResponse->successful()) {
                        $detail = $brevoResponse->json('message') ?? $brevoResponse->body();
                        throw new \RuntimeException('Brevo API gagal: ' . $detail);
                    }
                } else {
                    $from = trim((string) config('services.resend.from', ''));
                    if ($from === '') {
                        $from = 'Phonebook Kehutanan <onboarding@resend.dev>';
                    }

                    $resendResponse = Http::withToken($resendKey)
                        ->timeout(12)
                        ->post('https://api.resend.com/emails', [
                            'from' => $from,
                            'to' => [$email],
                            'subject' => 'Kode Verifikasi Email - Phonebook Kehutanan',
                            'html' => $html,
                            'text' => $text,
                        ]);

                    if (!$resendResponse->successful()) {
                        $detail = $resendResponse->json('message') ?? $resendResponse->body();
                        throw new \RuntimeException('Resend API gagal: ' . $detail);
                    }
                }
            } else {
                Mail::to($email)->send(new EmailVerificationCodeMail(
                    recipientName: $name,
                    code: $code,
                    expiresInMinutes: self::VERIFICATION_CODE_TTL_MINUTES,
                ));
            }
        } catch (\Throwable $e) {
            DB::table('email_verification_codes')->where('id', $recordId)->delete();
            Log::error('Gagal mengirim email verifikasi', [
                'email' => $email,
                'error' => $e->getMessage(),
            ]);
            throw $e;
        }
    }

    private function normalizePhoneInput(Request $request): void
    {
        $rawPhone = $request->input('phone', $request->input('whatsapp', $request->input('whatsapp_number')));
        if ($rawPhone !== null) {
            $cleaned = preg_replace('/[\s\-\(\)\.]+/', '', trim((string) $rawPhone));
            if (str_starts_with($cleaned, '+62')) {
                $cleaned = '62' . substr($cleaned, 3);
            }
            $request->merge([
                'phone_normalized' => $cleaned,
            ]);
        }

        $position = $request->input('position', $request->input('jabatan'));
        if ($position !== null && !$request->filled('position')) {
            $request->merge(['position' => trim((string) $position)]);
        }

        $workUnit = $request->input('work_unit', $request->input('wilayah'));
        if ($workUnit !== null && !$request->filled('work_unit')) {
            $request->merge(['work_unit' => trim((string) $workUnit)]);
        }

        $rawNip = $request->input('nip');
        if ($rawNip !== null) {
            $cleanNip = preg_replace('/\s+/', '', trim((string) $rawNip));
            $request->merge(['nip' => $cleanNip !== '' ? $cleanNip : null]);
        }

        $avatarUrl = $request->input('avatar_url', $request->input('avatar'));
        if ($avatarUrl !== null && !$request->has('avatar')) {
            $request->merge(['avatar' => $avatarUrl]);
        }
    }

    public function register(Request $request)
    {
        $this->normalizePhoneInput($request);

        $employmentStatus = trim((string) $request->input('employment_status', ''));
        $requiresNip = in_array($employmentStatus, ['PNS', 'PPPK'], true);

        $validated = $request->validate([
            'name' => 'required|string|max:255',
            'email' => 'required|email|max:255',
            'phone_normalized' => ['required', 'string', 'regex:/^(08|628)[0-9]{7,13}$/'],
            'password' => 'required|string|min:8|confirmed',
            'employment_status' => ['required', Rule::in(['PNS', 'PPPK', 'Non-ASN'])],
            'nip' => $requiresNip
                ? ['required', 'digits:18']
                : ['nullable', 'digits:18'],
            'position' => 'required|string|max:150',
            'work_unit' => 'required|string|max:150',
            'rank_grade' => 'nullable|string|max:100',
            'avatar' => 'nullable|url:https|max:2000',
            'address' => 'nullable|string|max:1000',
        ], [
            'name.required' => 'Nama lengkap beserta gelar wajib diisi.',
            'email.required' => 'Email aktif wajib diisi.',
            'email.email' => 'Format email tidak valid.',
            'phone_normalized.required' => 'Nomor WhatsApp aktif wajib diisi.',
            'phone_normalized.regex' => 'Format nomor WhatsApp harus diawali 08 atau 628 (contoh: 081234567890).',
            'password.required' => 'Password wajib diisi.',
            'password.min' => 'Password minimal 8 karakter.',
            'password.confirmed' => 'Konfirmasi password tidak cocok.',
            'employment_status.required' => 'Status kepegawaian wajib dipilih.',
            'employment_status.in' => 'Status kepegawaian harus PNS, PPPK, atau Non-ASN.',
            'nip.required' => 'NIP / NI PPPK wajib diisi 18 digit angka untuk PNS/PPPK.',
            'nip.digits' => 'NIP / NI PPPK harus terdiri dari tepat 18 digit angka.',
            'position.required' => 'Jabatan wajib diisi.',
            'work_unit.required' => 'Unit kerja / wilayah tugas wajib diisi.',
            'avatar.url' => 'URL foto profil harus menggunakan protokol HTTPS yang valid.',
        ]);

        $email = strtolower(trim($validated['email']));
        $existingUser = User::whereRaw('LOWER(email) = ?', [$email])->first();
        if ($existingUser && ($existingUser->email_verified_at !== null || strtolower((string) $existingUser->status) !== 'menunggu verifikasi')) {
            return response()->json([
                'success' => false,
                'message' => 'Email sudah terdaftar. Silakan gunakan email lain atau masuk ke akun Anda.',
                'errors' => [
                    'email' => ['Email sudah terdaftar. Silakan gunakan email lain atau masuk ke akun Anda.'],
                ],
            ], 422);
        }

        $name = trim($validated['name']);
        $jabatan = trim($validated['position']);
        $wilayah = trim($validated['work_unit']);
        $nip = trim((string) ($validated['nip'] ?? ''));
        $whatsapp = trim($validated['phone_normalized']);
        $rankGrade = trim((string) ($validated['rank_grade'] ?? ''));
        $address = trim((string) ($validated['address'] ?? ''));
        $avatar = trim((string) ($validated['avatar'] ?? ''));

        $attributes = [
            'name' => $name,
            'email' => $email,
            'password' => Hash::make($validated['password']),
            'role' => 'user',
            'status' => 'Menunggu Verifikasi',
            'employment_status' => $validated['employment_status'],
            'nip' => $nip !== '' ? $nip : null,
            'jabatan' => $jabatan,
            'wilayah' => $wilayah,
            'rank_grade' => $rankGrade !== '' ? $rankGrade : null,
            'whatsapp_number' => $whatsapp,
            'avatar' => $avatar !== '' ? $avatar : null,
            'address' => $address !== '' ? $address : null,
        ];

        try {
            $user = DB::transaction(function () use ($existingUser, $attributes, $email, $name) {
                if ($existingUser) {
                    $existingUser->fill($attributes);
                    $existingUser->email_verified_at = null;
                    $existingUser->save();
                    $targetUser = $existingUser;
                } else {
                    $targetUser = User::create($attributes);
                }

                $this->issueAndSendVerificationCode($email, $name);

                return $targetUser;
            });
        } catch (\Throwable $e) {
            $errMsg = $e->getMessage();
            $friendlyMessage = str_contains(strtolower($errMsg), 'only send testing emails')
                ? 'Layanan Resend masih dalam mode uji coba (onboarding@resend.dev). Silakan verifikasi domain di Resend atau gunakan email akun Resend Anda.'
                : 'Gagal mengirim kode verifikasi ke email. Pastikan alamat email benar dan layanan email server aktif.';

            return response()->json([
                'success' => false,
                'message' => $friendlyMessage,
            ], 500);
        }

        return response()->json([
            'success' => true,
            'requires_verification' => true,
            'message' => 'Kode verifikasi 6 digit telah dikirim ke email Anda. Silakan cek kotak masuk atau folder spam.',
            'data' => [
                'user' => $user,
                'email' => $email,
                'expires_in_minutes' => self::VERIFICATION_CODE_TTL_MINUTES,
            ],
        ], 201);
    }

    public function verifyEmailCode(Request $request)
    {
        $validated = $request->validate([
            'email' => 'required|email|max:255',
            'code' => 'required|digits:6',
        ]);

        $email = strtolower(trim($validated['email']));
        $code = trim($validated['code']);

        $user = User::whereRaw('LOWER(email) = ?', [$email])->first();
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Akun dengan email tersebut tidak ditemukan.',
            ], 404);
        }

        if (isset($user->status) && in_array(strtolower((string) $user->status), ['nonaktif', 'inactive'], true)) {
            return response()->json([
                'success' => false,
                'message' => 'Akun Anda berstatus Nonaktif. Silakan hubungi Administrator CDK V.',
            ], 403);
        }

        if ($user->email_verified_at !== null && strtolower((string) $user->status) !== 'menunggu verifikasi') {
            return response()->json([
                'success' => false,
                'already_verified' => true,
                'message' => 'Email sudah terverifikasi sebelumnya. Silakan login menggunakan email dan kata sandi Anda.',
            ], 409);
        }

        $record = DB::table('email_verification_codes')
            ->where('email', $email)
            ->whereNull('verified_at')
            ->orderByDesc('id')
            ->first();

        if (!$record) {
            return response()->json([
                'success' => false,
                'message' => 'Kode verifikasi tidak ditemukan. Silakan kirim ulang kode verifikasi.',
            ], 422);
        }

        if (now()->greaterThan($record->expires_at)) {
            return response()->json([
                'success' => false,
                'message' => 'Kode verifikasi sudah kedaluwarsa. Silakan minta kode baru.',
            ], 422);
        }

        if ((int) $record->attempts >= self::VERIFICATION_MAX_ATTEMPTS) {
            return response()->json([
                'success' => false,
                'message' => 'Batas percobaan verifikasi terlampaui. Silakan kirim ulang kode verifikasi baru.',
            ], 429);
        }

        if (!Hash::check($code, $record->code_hash)) {
            $newAttempts = (int) $record->attempts + 1;
            DB::table('email_verification_codes')
                ->where('id', $record->id)
                ->update([
                    'attempts' => $newAttempts,
                    'updated_at' => now(),
                ]);

            $remaining = max(0, self::VERIFICATION_MAX_ATTEMPTS - $newAttempts);
            return response()->json([
                'success' => false,
                'message' => $remaining > 0
                    ? "Kode verifikasi salah. Sisa percobaan: {$remaining} kali."
                    : 'Kode verifikasi salah. Batas percobaan habis, silakan minta kode baru.',
            ], 422);
        }

        DB::transaction(function () use ($record, $user) {
            $now = now();
            DB::table('email_verification_codes')
                ->where('id', $record->id)
                ->update([
                    'verified_at' => $now,
                    'updated_at' => $now,
                ]);

            $user->email_verified_at = $now;
            $user->status = 'Aktif';
            $user->save();
        });

        $token = $user->createToken('phonebook-token')->plainTextToken;

        return response()->json([
            'success' => true,
            'message' => 'Email berhasil diverifikasi! Akun Anda kini aktif.',
            'data' => [
                'user' => $user->fresh(),
                'token' => $token,
            ],
        ]);
    }

    public function resendVerificationCode(Request $request)
    {
        $validated = $request->validate([
            'email' => 'required|email|max:255',
        ]);

        $email = strtolower(trim($validated['email']));
        $user = User::whereRaw('LOWER(email) = ?', [$email])->first();

        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Akun dengan email tersebut tidak ditemukan.',
            ], 404);
        }

        if ($user->email_verified_at !== null && strtolower((string) $user->status) !== 'menunggu verifikasi') {
            return response()->json([
                'success' => false,
                'message' => 'Email Anda sudah terverifikasi. Silakan langsung masuk.',
            ], 422);
        }

        $latest = DB::table('email_verification_codes')
            ->where('email', $email)
            ->whereNull('verified_at')
            ->orderByDesc('id')
            ->first();

        if ($latest && $latest->created_at) {
            $secondsSinceLast = now()->diffInSeconds(\Illuminate\Support\Carbon::parse($latest->created_at), true);
            if ($secondsSinceLast < self::VERIFICATION_RESEND_COOLDOWN_SECONDS) {
                $waitSeconds = (int) ceil(self::VERIFICATION_RESEND_COOLDOWN_SECONDS - $secondsSinceLast);
                return response()->json([
                    'success' => false,
                    'message' => "Mohon tunggu {$waitSeconds} detik sebelum mengirim ulang kode.",
                    'retry_after' => $waitSeconds,
                ], 429);
            }
        }

        try {
            $this->issueAndSendVerificationCode($email, $user->name ?: $email);
        } catch (\Throwable $e) {
            return response()->json([
                'success' => false,
                'message' => 'Gagal mengirim ulang kode verifikasi ke email. Silakan coba lagi beberapa saat lagi.',
            ], 500);
        }

        return response()->json([
            'success' => true,
            'message' => 'Kode verifikasi baru telah dikirim ke email Anda.',
            'data' => [
                'email' => $email,
                'expires_in_minutes' => self::VERIFICATION_CODE_TTL_MINUTES,
            ],
        ]);
    }

    public function login(Request $request)
    {
        $validated = $request->validate([
            'email' => 'required|email',
            'password' => 'required|string',
        ]);

        $email = strtolower(trim($validated['email']));
        try {
            $user = User::whereRaw('LOWER(email) = ?', [$email])->first();

            if (!$user || !Hash::check($validated['password'], $user->password)) {
                throw ValidationException::withMessages([
                    'email' => ['Email atau password salah.'],
                ]);
            }

            $statusLower = isset($user->status) ? strtolower(trim((string) $user->status)) : '';
            if (in_array($statusLower, ['nonaktif', 'inactive'], true)) {
                return response()->json([
                    'success' => false,
                    'message' => 'Akun Anda berstatus Nonaktif. Silakan hubungi Administrator CDK V.',
                ], 403);
            }

            if ($statusLower === 'menunggu verifikasi') {
                return response()->json([
                    'success' => false,
                    'requires_verification' => true,
                    'email' => $user->email,
                    'message' => 'Email belum diverifikasi. Silakan masukkan kode verifikasi yang dikirim ke email Anda.',
                ], 403);
            }

            $token = $user->createToken('phonebook-token')->plainTextToken;
        } catch (QueryException $e) {
            Log::error('Database operation failed during password login', [
                'exception' => get_class($e),
                'sqlstate' => $e->getCode(),
            ]);

            return response()->json([
                'success' => false,
                'message' => 'Layanan login sedang tidak tersedia. Silakan coba kembali.',
            ], 503);
        }

        return response()->json([
            'success' => true,
            'message' => 'Login berhasil',
            'data' => [
                'user' => $user,
                'token' => $token,
            ],
        ]);
    }

    /**
     * Otentikasi resmi Google OAuth 2.0 via Google ID Token.
     * Menerima id_token dari client Flutter, memverifikasi tanda tangan kriptografis,
     * issuer, audience, masa berlaku, dan status email_verified langsung ke Google API.
     */
    public function googleAuth(Request $request)
    {
        $validated = $request->validate([
            'id_token' => 'required|string',
            'nip' => 'nullable|string|max:50',
            'jabatan' => 'nullable|string|max:100',
            'wilayah' => 'nullable|string|max:150',
            'whatsapp_number' => 'nullable|string|max:25',
        ]);

        $idToken = trim($validated['id_token']);

        // 1. Verifikasi tanda tangan dan keaslian ID Token langsung ke server resmi Google
        try {
            $googleResponse = Http::connectTimeout(3)->timeout(8)->get('https://oauth2.googleapis.com/tokeninfo', [
                'id_token' => $idToken,
            ]);
        } catch (\Throwable $e) {
            Log::warning('Google tokeninfo request failed', ['type' => get_class($e)]);
            return response()->json([
                'success' => false,
                'message' => 'Layanan verifikasi Google sedang tidak tersedia. Silakan coba kembali.',
            ], 503);
        }

        if (!$googleResponse->successful()) {
            return response()->json([
                'success' => false,
                'message' => 'Token Google ID tidak valid atau telah kedaluwarsa.',
            ], 401);
        }

        $payload = $googleResponse->json();
        if (!is_array($payload)) {
            Log::warning('Google tokeninfo returned an invalid response');

            return response()->json([
                'success' => false,
                'message' => 'Layanan verifikasi Google sedang tidak tersedia. Silakan coba kembali.',
            ], 503);
        }

        // 2. Verifikasi Issuer (harus accounts.google.com atau https://accounts.google.com)
        $issuer = $payload['iss'] ?? '';
        if ($issuer !== 'accounts.google.com' && $issuer !== 'https://accounts.google.com') {
            return response()->json([
                'success' => false,
                'message' => 'Issuer token tidak valid.',
            ], 401);
        }

        // 3. Verifikasi Audience (harus cocok dengan salah satu Client ID aplikasi Phonebook)
        $audience = $payload['aud'] ?? '';
        $allowedClientIds = config('services.google.allowed_client_ids', []);
        $primaryClientId = config('services.google.client_id');
        if ($primaryClientId && !in_array($primaryClientId, $allowedClientIds, true)) {
            $allowedClientIds[] = $primaryClientId;
        }

        if (empty($allowedClientIds)) {
            return response()->json([
                'success' => false,
                'message' => 'Konfigurasi Google Client ID belum diatur di server.',
            ], 503);
        }

        if (!in_array($audience, $allowedClientIds, true)) {
            return response()->json([
                'success' => false,
                'message' => 'Audience token tidak dikenali oleh sistem Phonebook CDK V.',
            ], 401);
        }

        // 4. Verifikasi Masa Berlaku (exp)
        $exp = isset($payload['exp']) ? (int) $payload['exp'] : 0;
        if ($exp <= time()) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi token Google telah kedaluwarsa.',
            ], 401);
        }

        // 5. Verifikasi email_verified
        $emailVerified = ($payload['email_verified'] ?? '') === 'true' || ($payload['email_verified'] ?? false) === true;
        if (!$emailVerified) {
            return response()->json([
                'success' => false,
                'message' => 'Email Akun Google Anda belum diverifikasi oleh Google.',
            ], 403);
        }

        // 6. Ambil data terverifikasi dari Google payload
        $email = strtolower(trim($payload['email'] ?? ''));
        $name = trim($payload['name'] ?? ($payload['given_name'] ?? explode('@', $email)[0]));
        $googleId = (string) ($payload['sub'] ?? '');
        $avatar = $payload['picture'] ?? null;

        if (!filter_var($email, FILTER_VALIDATE_EMAIL) || $googleId === '') {
            return response()->json([
                'success' => false,
                'message' => 'Klaim identitas akun Google tidak valid.',
            ], 422);
        }

        try {
            // 7. Evaluasi hak akses dan status pengguna di database Phonebook
            $user = User::whereRaw('LOWER(email) = ?', [$email])->first();
            $isNewUser = false;

            if (!$user) {
                $userData = [
                    'name' => $name,
                    'email' => $email,
                    'password' => Hash::make(Str::random(32)),
                    'role' => 'user',
                    'status' => 'Aktif',
                    'email_verified_at' => now(),
                    'google_id' => $googleId,
                    'avatar' => $avatar,
                    'nip' => $validated['nip'] ?? '',
                    'jabatan' => $validated['jabatan'] ?? 'Penyuluh Kehutanan',
                    'wilayah' => $validated['wilayah'] ?? 'CDK Wilayah Garut',
                    'whatsapp_number' => $validated['whatsapp_number'] ?? '',
                ];
                $user = User::firstOrCreate(['email' => $email], $userData);
                $isNewUser = $user->wasRecentlyCreated;
                if ($isNewUser) {
                    $user->forceFill(['email_verified_at' => now()])->save();
                }
            }

        if ($user) {
            // Cek status akun
            $googleStatusLower = isset($user->status) ? strtolower(trim((string) $user->status)) : '';
            if (in_array($googleStatusLower, ['nonaktif', 'inactive'], true)) {
                return response()->json([
                    'success' => false,
                    'message' => 'Akun Anda berstatus Nonaktif. Silakan hubungi Administrator CDK V.',
                ], 403);
            }

            // Perbarui data Google jika belum tersimpan
            $updates = [];
            if (empty($user->google_id) && !empty($googleId)) {
                $updates['google_id'] = $googleId;
            }
            if (empty($user->avatar) && !empty($avatar)) {
                $updates['avatar'] = $avatar;
            }
            if (!empty($validated['nip']) && empty($user->nip)) {
                $updates['nip'] = trim($validated['nip']);
            }
            if (!empty($validated['jabatan'])) {
                $updates['jabatan'] = trim($validated['jabatan']);
            }
            if (!empty($validated['wilayah'])) {
                $updates['wilayah'] = trim($validated['wilayah']);
            }
            if (!empty($validated['whatsapp_number']) && empty($user->whatsapp_number)) {
                $updates['whatsapp_number'] = trim($validated['whatsapp_number']);
            }

            if (!empty($updates)) {
                $user->update($updates);
            }

            $token = $user->createToken('phonebook-google-token')->plainTextToken;
        }
        } catch (QueryException $e) {
            Log::error('Database operation failed during Google authentication', [
                'exception' => get_class($e),
                'sqlstate' => $e->getCode(),
            ]);

            return response()->json([
                'success' => false,
                'message' => 'Layanan login sedang tidak tersedia. Silakan coba kembali.',
            ], 503);
        }

        return response()->json([
            'success' => true,
            'is_registered' => true,
            'message' => $isNewUser
                ? 'Pendaftaran akun Google berhasil dan telah diverifikasi.'
                : 'Login Google berhasil.',
            'data' => [
                'user' => $user,
                'token' => $token,
            ],
        ], $isNewUser ? 201 : 200);
    }

    public function logout(Request $request)
    {
        $user = $request->user();
        $token = $user?->currentAccessToken();
        if ($token && method_exists($token, 'delete')) {
            $token->delete();
        }
        \App\Http\Middleware\SupabaseOrSanctumAuth::forgetCachedToken($request->bearerToken());

        return response()->json([
            'success' => true,
            'message' => 'Logout berhasil',
        ]);
    }

    public function user(Request $request)
    {
        return response()->json([
            'success' => true,
            'data' => $request->user(),
        ]);
    }

    public function updateProfile(Request $request)
    {
        $user = $request->user();
        $this->normalizePhoneInput($request);

        $targetEmploymentStatus = $request->has('employment_status')
            ? trim((string) $request->input('employment_status'))
            : (string) ($user->employment_status ?? 'Non-ASN');
        $requiresNip = in_array($targetEmploymentStatus, ['PNS', 'PPPK'], true) && $request->has('employment_status');

        $validated = $request->validate([
            'name' => 'required|string|max:255',
            'phone_normalized' => ['nullable', 'string', 'regex:/^(08|628)[0-9]{7,13}$/'],
            'employment_status' => ['nullable', Rule::in(['PNS', 'PPPK', 'Non-ASN'])],
            'nip' => $requiresNip
                ? ['required', 'digits:18']
                : ['nullable', 'digits:18'],
            'position' => 'nullable|string|max:150',
            'work_unit' => 'nullable|string|max:150',
            'rank_grade' => 'nullable|string|max:100',
            'avatar' => 'nullable|url:https|max:2000',
            'address' => 'nullable|string|max:1000',
        ], [
            'name.required' => 'Nama lengkap beserta gelar wajib diisi.',
            'phone_normalized.regex' => 'Format nomor WhatsApp harus diawali 08 atau 628 (contoh: 081234567890).',
            'employment_status.in' => 'Status kepegawaian harus PNS, PPPK, atau Non-ASN.',
            'nip.required' => 'NIP / NI PPPK wajib diisi 18 digit angka untuk PNS/PPPK.',
            'nip.digits' => 'NIP / NI PPPK harus terdiri dari tepat 18 digit angka.',
            'avatar.url' => 'URL foto profil harus menggunakan protokol HTTPS yang valid.',
        ]);

        $user->name = trim($validated['name']);
        if (array_key_exists('phone_normalized', $validated)) {
            $user->whatsapp_number = $validated['phone_normalized'] ?? '';
        }
        if (array_key_exists('employment_status', $validated) && $validated['employment_status'] !== null) {
            $user->employment_status = $validated['employment_status'];
        }
        if ($request->has('nip')) {
            $user->nip = $validated['nip'] ?? null;
        }
        if (array_key_exists('position', $validated) && $validated['position'] !== null && trim($validated['position']) !== '') {
            $user->jabatan = trim($validated['position']);
        }
        if (array_key_exists('work_unit', $validated) && $validated['work_unit'] !== null && trim($validated['work_unit']) !== '') {
            $user->wilayah = trim($validated['work_unit']);
        }
        if ($request->has('rank_grade')) {
            $rank = trim((string) ($validated['rank_grade'] ?? ''));
            $user->rank_grade = $rank !== '' ? $rank : null;
        }
        if (array_key_exists('avatar', $validated)) {
            $user->avatar = $validated['avatar'] ?? '';
        }
        if ($request->has('address')) {
            $addr = trim((string) ($validated['address'] ?? ''));
            $user->address = $addr !== '' ? $addr : null;
        }

        $user->save();

        return response()->json([
            'success' => true,
            'message' => 'Profil berhasil diperbarui',
            'data' => $user->fresh(),
        ]);
    }

    public function changePassword(Request $request)
    {
        $user = $request->user();

        $validated = $request->validate([
            'current_password' => 'required|string',
            'new_password' => 'required|string|min:8|confirmed',
        ]);

        if (!Hash::check($validated['current_password'], $user->password)) {
            throw ValidationException::withMessages([
                'current_password' => ['Password saat ini tidak sesuai.'],
            ]);
        }

        $user->password = Hash::make($validated['new_password']);
        $user->save();

        // Cabut token lain agar sesi lama di perangkat lain tidak dapat digunakan lagi
        $currentToken = $user->currentAccessToken();
        $currentTokenId = ($currentToken && method_exists($currentToken, 'getKey')) ? $currentToken->getKey() : null;
        $user->tokens()
            ->when($currentTokenId !== null, fn ($q) => $q->where('id', '!=', $currentTokenId))
            ->delete();

        return response()->json([
            'success' => true,
            'message' => 'Password berhasil diubah',
        ]);
    }
}