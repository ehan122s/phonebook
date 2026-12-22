<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\BugReport;
use App\Models\BugReportHistory;
use App\Services\DiscordTicketService;
use App\Services\ImageKitService;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Storage;

class BugReportController extends Controller
{
    private function isAdmin($user): bool
    {
        return $user !== null &&
            strtolower(trim((string) ($user->role ?? 'user'))) === 'admin';
    }

    private function ownsTicket($ticket, $user): bool
    {
        if (!$user) {
            return false;
        }

        if ($ticket->user_id !== null) {
            return (int) $ticket->user_id === (int) $user->id;
        }

        $userEmail = strtolower(trim((string) ($user->email ?? '')));
        $ticketEmail = strtolower(trim((string) ($ticket->reporter_email ?? '')));
        if ($userEmail !== '' && $userEmail === $ticketEmail) {
            return true;
        }

        $userPhone = preg_replace('/[^0-9]/', '', (string) ($user->whatsapp_number ?? $user->phone ?? ''));
        if ($userPhone === '') {
            return false;
        }

        foreach ([$ticket->reporter_phone ?? null, $ticket->whatsapp ?? null] as $ticketPhone) {
            if ($ticketPhone !== null && $userPhone === preg_replace('/[^0-9]/', '', (string) $ticketPhone)) {
                return true;
            }
        }

        return false;
    }

    private function ensureTicketAccess(Request $request, $ticket)
    {
        $user = $request->user();
        if ($this->isAdmin($user) || $this->ownsTicket($ticket, $user)) {
            return null;
        }

        return response()->json([
            'success' => false,
            'message' => 'Akses ditolak. Tiket ini bukan milik Anda.',
        ], 403);
    }

    /**
     * Menyimpan tiket laporan masalah baru dari pengguna Phonebook
     * dan meneruskannya ke Discord via Bot API / Webhook dengan embed & tombol interaktif.
     */
    public function store(Request $request)
    {
        Log::info("BugReport [RECEIVE]: Permintaan laporan masalah baru dari IP {$request->ip()}", [
            'title' => $request->input('title'),
            'category' => $request->input('category'),
            'phone' => $request->input('reporter_phone') ? 'PROVIDED' : 'EMPTY',
        ]);

        $validated = $request->validate([
            'title' => 'required|string|max:255',
            'category' => 'required|string|max:100',
            'feature_page' => 'nullable|string|max:150',
            'description' => 'required|string|max:5000',
            'steps_to_reproduce' => 'nullable|string|max:5000',
            'priority' => 'nullable|string|in:Rendah,Sedang,Tinggi,Kritis',
            'reporter_name' => 'nullable|string|max:255',
            'reporter_email' => 'nullable|string|max:255',
            'reporter_phone' => 'nullable|string|max:32',
            'app_version' => 'nullable|string|max:50',
            'platform' => 'nullable|string|max:80',
            'device_info' => 'nullable|string|max:500',
            'screenshot' => 'nullable|file|image|mimes:jpg,jpeg,png,webp|max:5120',
        ]);

        $user = $request->user() ?: auth('sanctum')->user();

        // Nama, email, dan nomor WhatsApp (tanpa mengirim password/token ke Discord)
        $userName = $user ? ($user->name ?: 'Pengguna') : ($validated['reporter_name'] ?? 'Pengguna');
        $userEmail = $user ? ($user->email ?: '-') : ($validated['reporter_email'] ?? '-');
        $userPhone = !empty($validated['reporter_phone'])
            ? $validated['reporter_phone']
            : ($user?->whatsapp_number ?: ($user?->phone ?: null));

        $appVersion = $validated['app_version'] ?? '1.0.0';
        $platform = $validated['platform'] ?? ($request->header('User-Agent') ?: 'Flutter');
        $category = $validated['category'];
        $featurePage = $validated['feature_page'] ?? null;
        $priority = $validated['priority'] ?? 'Sedang';
        $title = $validated['title'];
        $description = $validated['description'];
        $stepsToReproduce = $validated['steps_to_reproduce'] ?? null;
        $deviceInfo = $validated['device_info'] ?? $platform;

        Log::info("BugReport [VALIDATE]: Validasi input berhasil.", [
            'user' => $userName,
            'category' => $category,
            'priority' => $priority,
        ]);

        // Pencegahan Duplikasi: Jika tiket dengan judul, deskripsi, dan pelapor yang sama
        // baru saja dibuat dalam 45 detik terakhir (misal user menekan Kirim berulang kali)
        $duplicateQuery = BugReport::where('title', $title)
            ->where('created_at', '>=', Carbon::now()->subSeconds(45));

        if ($user) {
            $duplicateQuery->where('user_id', $user->id);
        } elseif (!empty($userPhone)) {
            $duplicateQuery->where('reporter_phone', $userPhone);
        }

        $existingRecent = $duplicateQuery->first();
        if ($existingRecent) {
            Log::info("BugReport [DEDUPLICATION]: Mendeteksi tiket kembar baru saja dibuat (#{$existingRecent->ticket_code}). Menggunakan tiket yang sudah ada.");
            
            // Jika tiket sebelumnya belum terkirim ke Discord, coba kirim ulang sekarang
            if (!$existingRecent->discord_sent) {
                Log::info("BugReport [DEDUPLICATION_RETRY]: Tiket sebelumnya belum terkirim ke Discord. Melakukan pengiriman ulang...");
                DiscordTicketService::sendTicketToDiscord($existingRecent);
            }

            return response()->json([
                'success' => true,
                'message' => 'Laporan masalah sudah terdaftar sebelumnya.',
                'data' => [
                    'id' => $existingRecent->id,
                    'ticket_code' => $existingRecent->ticket_code,
                    'title' => $existingRecent->title,
                    'category' => $existingRecent->category,
                    'status' => $existingRecent->status,
                    'reporter_name' => $existingRecent->reporter_name,
                    'reporter_phone' => $existingRecent->reporter_phone,
                    'discord_sent' => $existingRecent->discord_sent,
                    'created_at' => $existingRecent->created_at?->toIso8601String(),
                ],
            ], 200);
        }

        // Upload screenshot opsional (ImageKit jika dikonfigurasi, fallback ke public storage)
        $screenshotUrl = null;
        $screenshotPath = null;
        if ($request->hasFile('screenshot')) {
            $file = $request->file('screenshot');
            try {
                if (ImageKitService::isConfigured()) {
                    $ikRes = ImageKitService::uploadUploadedFile($file, '/phonebook/bug-reports');
                    if (!empty($ikRes['url'])) {
                        $screenshotUrl = $ikRes['url'];
                        $screenshotPath = $ikRes['file_id'] ?? null;
                    }
                }
            } catch (\Throwable $e) {
                Log::warning('BugReport [SCREENSHOT_IMAGEKIT_WARN]: ' . $e->getMessage());
            }

            if (!$screenshotUrl) {
                $stored = Storage::disk('public')->putFile('bug-screenshots', $file);
                if ($stored) {
                    $screenshotPath = $stored;
                    $baseUrl = rtrim((string) config('app.url'), '/');
                    $screenshotUrl = $baseUrl !== ''
                        ? "{$baseUrl}/storage/{$stored}"
                        : asset("storage/{$stored}");
                }
            }
        }

        // Buat Kode Tiket Resmi Phonebook (e.g. BUG-2026-00001)
        $ticketCode = BugReport::generateTicketCode();

        // Status awal tiket
        $initialStatus = 'PENDING';

        // Simpan terlebih dahulu ke Database sebelum dikirim ke Discord
        $payload = [
            'ticket_code' => $ticketCode,
            'ticket_number' => $ticketCode,
            'user_id' => $user ? $user->id : null,
            'reporter_name' => $userName,
            'reporter_email' => $userEmail !== '-' ? $userEmail : null,
            'reporter_phone' => $userPhone,
            'whatsapp' => $userPhone,
            'category' => $category,
            'priority' => $priority,
            'title' => $title,
            'description' => $description,
            'app_version' => $appVersion,
            'device_info' => $deviceInfo,
            'discord_sent' => false,
            'status' => $initialStatus,
        ];

        if (Schema::hasColumn('bug_reports', 'feature_page')) {
            $payload['feature_page'] = $featurePage;
            $payload['steps_to_reproduce'] = $stepsToReproduce;
            $payload['platform'] = $platform;
            $payload['screenshot_url'] = $screenshotUrl;
            $payload['screenshot_path'] = $screenshotPath;
        }

        $bugReport = BugReport::create($payload);

        if (Schema::hasTable('bug_report_history')) {
            BugReportHistory::create([
                'bug_report_id' => $bugReport->id,
                'from_status' => null,
                'to_status' => $initialStatus,
                'action' => 'created',
                'reason' => 'Laporan bug dikirim oleh pengguna.',
                'developer_id' => null,
                'developer_name' => $userName,
                'created_at' => Carbon::now('Asia/Jakarta'),
            ]);
            $bugReport->load('histories');
        }

        Log::info("BugReport [DATABASE]: Tiket baru tersimpan di PostgreSQL Supabase dengan ID={$bugReport->id}, Kode={$bugReport->ticket_code}");

        // Kirim ke Discord dengan Embed lengkap & Komponen Tombol ACC/TOLAK/SELESAI
        $discordRes = DiscordTicketService::sendTicketToDiscord($bugReport);

        Log::info("BugReport [RESULT]: Hasil pengiriman ke Discord: " . ($discordRes['success'] ? 'SUKSES' : 'GAGAL'), [
            'method' => $discordRes['method'] ?? 'none',
            'error' => $discordRes['error'] ?? null,
        ]);

        return response()->json([
            'success' => true,
            'message' => $discordRes['success']
                ? 'Laporan masalah berhasil dikirim dan didaftarkan ke saluran Discord developer.'
                : 'Laporan masalah berhasil disimpan ke sistem Phonebook (antrean pengiriman Discord aktif).',
            'data' => [
                'id' => $bugReport->id,
                'ticket_code' => $bugReport->ticket_code,
                'title' => $bugReport->title,
                'category' => $bugReport->category,
                'feature_page' => $bugReport->feature_page,
                'priority' => $bugReport->priority,
                'status' => $bugReport->status,
                'reporter_name' => $bugReport->reporter_name,
                'reporter_phone' => $bugReport->reporter_phone,
                'screenshot_url' => $bugReport->screenshot_url,
                'discord_sent' => $bugReport->discord_sent,
                'discord_error' => $bugReport->discord_error,
                'histories' => $bugReport->relationLoaded('histories') ? $bugReport->histories : [],
                'created_at' => $bugReport->created_at?->toIso8601String(),
            ],
        ], 201);
    }

    /**
     * Endpoint untuk mencoba ulang (retry) pengiriman tiket ke Discord tanpa membuat record duplikat.
     */
    public function retryDiscord(Request $request, $id)
    {
        $ticket = DiscordInteractionController::findTicket($id);
        if (!$ticket) {
            return response()->json([
                'success' => false,
                'message' => "Tiket #{$id} tidak ditemukan.",
            ], 404);
        }

        if ($denied = $this->ensureTicketAccess($request, $ticket)) {
            return $denied;
        }

        if ($ticket->discord_sent && !empty($ticket->discord_message_id)) {
            return response()->json([
                'success' => true,
                'message' => "Tiket #{$ticket->ticket_code} sudah berhasil terkirim ke Discord sebelumnya.",
                'data' => [
                    'ticket_code' => $ticket->ticket_code,
                    'discord_sent' => true,
                    'discord_message_id' => $ticket->discord_message_id,
                ],
            ]);
        }

        Log::info("BugReport [MANUAL_RETRY]: Meminta pengiriman ulang tiket #{$ticket->ticket_code} ke Discord...");
        $discordRes = DiscordTicketService::sendTicketToDiscord($ticket);

        return response()->json([
            'success' => $discordRes['success'],
            'message' => $discordRes['success']
                ? "Tiket #{$ticket->ticket_code} berhasil diteruskan ke Discord developer."
                : "Pengiriman ulang gagal: " . ($discordRes['error'] ?? 'Koneksi error'),
            'data' => [
                'ticket_code' => $ticket->ticket_code,
                'discord_sent' => $ticket->discord_sent,
                'discord_message_id' => $ticket->discord_message_id,
                'discord_error' => $ticket->discord_error,
            ],
        ], $discordRes['success'] ? 200 : 502);
    }

    /**
     * Melihat riwayat laporan kendala (untuk pengguna terautentikasi / admin).
     */
    public function index(Request $request)
    {
        $user = $request->user() ?: auth('sanctum')->user();

        $query = BugReport::query()->latest();
        if (Schema::hasTable('bug_report_history')) {
            $query->with('histories');
        }

        if (!$this->isAdmin($user)) {
            $query->where(function ($q) use ($user) {
                $q->where('user_id', $user->id)
                    ->orWhere(function ($legacy) use ($user) {
                        $legacy->whereNull('user_id')
                            ->where(function ($identity) use ($user) {
                                $hasIdentity = false;
                                if (!empty($user->email)) {
                                    $identity->orWhere('reporter_email', $user->email);
                                    $hasIdentity = true;
                                }
                                if (!empty($user->whatsapp_number)) {
                                    $identity->orWhere('reporter_phone', $user->whatsapp_number)
                                        ->orWhere('whatsapp', $user->whatsapp_number);
                                    $hasIdentity = true;
                                }
                                if (!$hasIdentity) {
                                    $identity->whereRaw('1 = 0');
                                }
                            });
                    });
            });
        }

        $perPage = min((int) ($request->query('per_page', 30)), 100);
        $reports = $query->paginate($perPage);

        return response()->json([
            'success' => true,
            'data' => $reports,
        ]);
    }

    /**
     * Detail satu tiket laporan masalah.
     */
    public function show(Request $request, $id)
    {
        $ticket = DiscordInteractionController::findTicket($id);
        if (!$ticket) {
            return response()->json([
                'success' => false,
                'message' => 'Tiket tidak ditemukan',
            ], 404);
        }

        if ($denied = $this->ensureTicketAccess($request, $ticket)) {
            return $denied;
        }

        if (Schema::hasTable('bug_report_history')) {
            $ticket->load('histories');
        }

        return response()->json([
            'success' => true,
            'data' => $ticket,
        ]);
    }
}
