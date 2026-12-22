<?php

namespace App\Services;

use App\Models\BugReport;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class DiscordTicketService
{
    /**
     * Membangun payload Discord Embed sesuai spesifikasi resmi Phonebook.
     */
    public static function normalizeStatusLabel(?string $status): string
    {
        $upper = strtoupper(trim((string) $status));
        return match ($upper) {
            'DITERIMA', 'ACCEPTED' => 'Diterima',
            'SEDANG DIKERJAKAN', 'SEDANG DIPROSES', 'IN_PROGRESS' => 'Sedang Dikerjakan',
            'DITOLAK', 'REJECTED' => 'Ditolak',
            'SELESAI', 'RESOLVED' => 'Selesai',
            default => 'Pending',
        };
    }

    public static function buildEmbed(BugReport $ticket): array
    {
        $statusLabel = self::normalizeStatusLabel($ticket->status);

        $color = match ($statusLabel) {
            'Diterima' => 2450411,           // #2563EB (Biru)
            'Sedang Dikerjakan' => 14251782, // #D97706 (Kuning/Amber)
            'Ditolak' => 14427686,           // #DC2626 (Merah)
            'Selesai' => 1483594,            // #16A34A (Hijau)
            default => 7040896,              // #6B7280 (Abu-abu - Pending)
        };

        $createdAtWib = $ticket->created_at
            ? Carbon::parse($ticket->created_at)->setTimezone('Asia/Jakarta')->format('d/m/Y H:i:s') . ' WIB'
            : Carbon::now('Asia/Jakarta')->format('d/m/Y H:i:s') . ' WIB';

        $code = $ticket->ticket_code ?: ($ticket->ticket_number ?: "BUG-2026-{$ticket->id}");
        $reporterDisplay = trim(($ticket->reporter_name ?: 'Pengguna') . ($ticket->user_id ? " (ID: {$ticket->user_id})" : ''));

        $fields = [
            ['name' => 'Report ID', 'value' => $code, 'inline' => true],
            ['name' => 'Reporter', 'value' => $reporterDisplay, 'inline' => true],
            ['name' => 'Priority', 'value' => $ticket->priority ?: 'Sedang', 'inline' => true],
            ['name' => 'Title', 'value' => $ticket->title ?: 'Laporan Bug', 'inline' => true],
            ['name' => 'Category', 'value' => $ticket->category ?: 'Lainnya', 'inline' => true],
            ['name' => 'Status', 'value' => "**{$statusLabel}**", 'inline' => true],
        ];

        if (!empty($ticket->feature_page)) {
            $fields[] = ['name' => 'Feature / Page', 'value' => $ticket->feature_page, 'inline' => true];
        }

        $fields[] = ['name' => 'App Version', 'value' => $ticket->app_version ?: '1.0.0', 'inline' => true];
        $fields[] = ['name' => 'Platform', 'value' => $ticket->platform ?: ($ticket->device_info ?: 'Flutter'), 'inline' => true];
        $fields[] = ['name' => 'Created At', 'value' => $createdAtWib, 'inline' => true];
        $fields[] = [
            'name' => 'Description',
            'value' => mb_strlen($ticket->description ?: '') > 1000
                ? mb_substr($ticket->description, 0, 995) . ' ...'
                : ($ticket->description ?: 'Tidak ada deskripsi.'),
            'inline' => false,
        ];

        if (!empty($ticket->steps_to_reproduce)) {
            $fields[] = [
                'name' => 'Steps to Reproduce',
                'value' => mb_strlen($ticket->steps_to_reproduce) > 1000
                    ? mb_substr($ticket->steps_to_reproduce, 0, 995) . ' ...'
                    : $ticket->steps_to_reproduce,
                'inline' => false,
            ];
        }

        if (!empty($ticket->handled_by)) {
            $fields[] = ['name' => 'Developer', 'value' => $ticket->handled_by, 'inline' => true];
        }

        $latestReason = $ticket->developer_reason ?: ($ticket->resolution_reason ?: $ticket->rejection_reason);
        if (!empty($latestReason)) {
            $fields[] = [
                'name' => 'Reason Developer',
                'value' => mb_strlen($latestReason) > 1000
                    ? mb_substr($latestReason, 0, 995) . ' ...'
                    : $latestReason,
                'inline' => false,
            ];
        }

        $actionTime = $ticket->resolved_at ?: ($ticket->rejected_at ?: ($ticket->in_progress_at ?: ($ticket->accepted_at ?: $ticket->approved_at)));
        if ($actionTime) {
            $fields[] = [
                'name' => 'Updated At',
                'value' => Carbon::parse($actionTime)->setTimezone('Asia/Jakarta')->format('d/m/Y H:i:s') . ' WIB',
                'inline' => true,
            ];
        }

        if ($ticket->relationLoaded('histories') && $ticket->histories->isNotEmpty()) {
            $historyLines = $ticket->histories->take(-5)->map(function ($h) {
                $t = $h->created_at
                    ? Carbon::parse($h->created_at)->setTimezone('Asia/Jakarta')->format('d/m H:i')
                    : '-';
                $to = self::normalizeStatusLabel($h->to_status);
                $by = $h->developer_name ? " ({$h->developer_name})" : '';
                return "• `{$t}` **{$to}**{$by}";
            })->implode("\n");

            if ($historyLines !== '') {
                $fields[] = [
                    'name' => 'Riwayat Status',
                    'value' => mb_strlen($historyLines) > 1000
                        ? mb_substr($historyLines, 0, 995) . ' ...'
                        : $historyLines,
                    'inline' => false,
                ];
            }
        }

        $embed = [
            'title' => $statusLabel === 'Pending' ? '🐞 NEW BUG REPORT' : "🐞 BUG REPORT • {$statusLabel}",
            'description' => "**" . ($ticket->title ?: 'Laporan Bug') . "**\nKategori: " . ($ticket->category ?: 'Lainnya'),
            'color' => $color,
            'fields' => $fields,
            'footer' => [
                'text' => 'Phonebook Bug Report & Developer Support System',
            ],
            'timestamp' => Carbon::now('Asia/Jakarta')->toIso8601String(),
        ];

        if (!empty($ticket->screenshot_url) && filter_var($ticket->screenshot_url, FILTER_VALIDATE_URL)) {
            $embed['image'] = ['url' => $ticket->screenshot_url];
        }

        return $embed;
    }

    /**
     * Membangun komponen Action Row tombol Discord interaktif.
     */
    public static function buildComponents(BugReport $ticket): array
    {
        $statusLabel = self::normalizeStatusLabel($ticket->status);
        $id = $ticket->id;

        $isClosed = in_array($statusLabel, ['Ditolak', 'Selesai'], true);
        $isAcceptedOrBeyond = in_array($statusLabel, ['Diterima', 'Sedang Dikerjakan', 'Ditolak', 'Selesai'], true);
        $isInProgress = $statusLabel === 'Sedang Dikerjakan';

        return [
            [
                'type' => 1, // ACTION_ROW
                'components' => [
                    [
                        'type' => 2, // BUTTON
                        'style' => 3, // SUCCESS
                        'label' => 'Terima Laporan',
                        'custom_id' => "ticket_acc_{$id}",
                        'disabled' => $isAcceptedOrBeyond,
                    ],
                    [
                        'type' => 2, // BUTTON
                        'style' => 4, // DANGER
                        'label' => 'Tolak Laporan',
                        'custom_id' => "ticket_tolak_{$id}",
                        'disabled' => $isClosed,
                    ],
                    [
                        'type' => 2, // BUTTON
                        'style' => 1, // PRIMARY
                        'label' => 'Sedang Dikerjakan',
                        'custom_id' => "ticket_progress_{$id}",
                        'disabled' => $isClosed || $isInProgress,
                    ],
                    [
                        'type' => 2, // BUTTON
                        'style' => 3, // SUCCESS
                        'label' => 'Selesaikan Laporan',
                        'custom_id' => "ticket_selesai_{$id}",
                        'disabled' => $isClosed,
                    ],
                ],
            ],
        ];
    }

    /**
     * Resolusi otomatis Text Channel ID:
     * Menangani kasus jika konfigurasi channel_id diisi dengan Guild/Server ID (misal: 1572092848747192350).
     */
    public static function resolveChannelId(?string $configuredChannelId, ?string $botToken): string
    {
        $knownGuildId = '1572092848747192350';
        $defaultChannelId = '1572092849330065472'; // #general

        // Jika channel_id sama dengan server ID atau kosong, gunakan text channel yang benar
        if (empty($configuredChannelId) || $configuredChannelId === $knownGuildId) {
            return $defaultChannelId;
        }

        return $configuredChannelId;
    }

    /**
     * Mengirimkan tiket ke Discord via Bot API (jika token ada) atau Webhook URL.
     */
    public static function sendTicketToDiscord(BugReport $ticket): array
    {
        $botToken = config('services.discord.bot_token');
        $rawChannelId = config('services.discord.channel_id');
        $webhookUrl = config('services.discord.report_webhook_url');

        $channelId = self::resolveChannelId($rawChannelId, $botToken);

        $embed = self::buildEmbed($ticket);
        $components = self::buildComponents($ticket);

        Log::info("DiscordTicket [DISPATCH]: Mengirim tiket #{$ticket->ticket_code} (ID: {$ticket->id}) ke Discord", [
            'ticket_code' => $ticket->ticket_code,
            'title' => $ticket->title,
            'has_bot_token' => !empty($botToken),
            'channel_id' => $channelId,
            'has_webhook' => !empty($webhookUrl),
        ]);

        // 1. Kirim via Discord Bot REST API resmi
        if (!empty($botToken) && !empty($channelId)) {
            try {
                $response = Http::withHeaders([
                    'Authorization' => "Bot {$botToken}",
                    'Content-Type' => 'application/json',
                ])->timeout(8)->post("https://discord.com/api/v10/channels/{$channelId}/messages", [
                    'embeds' => [$embed],
                    'components' => $components,
                ]);

                if ($response->successful()) {
                    $json = $response->json();
                    $ticket->discord_sent = true;
                    $ticket->discord_message_id = $json['id'] ?? null;
                    $ticket->discord_channel_id = $channelId;
                    $ticket->discord_error = null;
                    $ticket->save();

                    Log::info("DiscordTicket [SUCCESS_BOT]: Tiket #{$ticket->ticket_code} berhasil diposting via Bot API. Message ID={$json['id']}");

                    return ['success' => true, 'method' => 'bot', 'message_id' => $json['id'] ?? null];
                }

                // Jika error 404 Unknown Channel, coba fallback ke text channel default
                if ($response->status() === 404 && $channelId !== '1572092849330065472') {
                    Log::warning("DiscordTicket [RETRY_CHANNEL]: Channel {$channelId} tidak ditemukan (404). Mencoba fallback channel 1572092849330065472...");
                    $retryRes = Http::withHeaders([
                        'Authorization' => "Bot {$botToken}",
                        'Content-Type' => 'application/json',
                    ])->timeout(8)->post("https://discord.com/api/v10/channels/1572092849330065472/messages", [
                        'embeds' => [$embed],
                        'components' => $components,
                    ]);

                    if ($retryRes->successful()) {
                        $json = $retryRes->json();
                        $ticket->discord_sent = true;
                        $ticket->discord_message_id = $json['id'] ?? null;
                        $ticket->discord_channel_id = '1572092849330065472';
                        $ticket->discord_error = null;
                        $ticket->save();

                        Log::info("DiscordTicket [SUCCESS_BOT_FALLBACK]: Tiket #{$ticket->ticket_code} berhasil diposting ke fallback channel. Message ID={$json['id']}");

                        return ['success' => true, 'method' => 'bot_fallback', 'message_id' => $json['id'] ?? null];
                    }
                }

                Log::warning("DiscordTicket [FAIL_BOT]: Bot API gagal dengan status HTTP {$response->status()}: " . mb_substr($response->body(), 0, 150));
            } catch (\Throwable $e) {
                Log::warning('DiscordTicket [EXCEPTION_BOT]: ' . $e->getMessage());
            }
        }

        // 2. Fallback: Kirim via Webhook URL
        if (!empty($webhookUrl)) {
            try {
                $trimmedUrl = trim($webhookUrl);
                $queryUrl = str_contains($trimmedUrl, '?') ? "{$trimmedUrl}&wait=true" : "{$trimmedUrl}?wait=true";

                $response = Http::timeout(8)->post($queryUrl, [
                    'username' => 'Phonebook Sistem Tiket',
                    'embeds' => [$embed],
                    'components' => $components,
                ]);

                if ($response->successful()) {
                    $json = $response->json();
                    $ticket->discord_sent = true;
                    $ticket->discord_message_id = $json['id'] ?? null;
                    $ticket->discord_channel_id = $json['channel_id'] ?? $channelId;
                    $ticket->discord_error = null;
                    $ticket->save();

                    Log::info("DiscordTicket [SUCCESS_WEBHOOK]: Tiket #{$ticket->ticket_code} berhasil diposting via Webhook. Message ID={$json['id']}");

                    return ['success' => true, 'method' => 'webhook', 'message_id' => $json['id'] ?? null];
                } else {
                    $err = 'Webhook HTTP ' . $response->status() . ' - ' . mb_substr($response->body(), 0, 150);
                    $ticket->discord_sent = false;
                    $ticket->discord_error = $err;
                    $ticket->save();

                    Log::error("DiscordTicket [FAIL_WEBHOOK]: {$err}");
                    return ['success' => false, 'error' => $err];
                }
            } catch (\Throwable $e) {
                $err = 'Webhook Exception: ' . mb_substr($e->getMessage(), 0, 150);
                $ticket->discord_sent = false;
                $ticket->discord_error = $err;
                $ticket->save();

                Log::error("DiscordTicket [FAIL_WEBHOOK_EXCEPTION]: {$err}");
                return ['success' => false, 'error' => $err];
            }
        }

        $err = 'Konfigurasi Discord (Bot Token / Channel ID / Webhook URL) belum tersedia pada server.';
        $ticket->discord_sent = false;
        $ticket->discord_error = $err;
        $ticket->save();

        Log::error("DiscordTicket [FAIL_NO_CONFIG]: {$err}");
        return ['success' => false, 'error' => $err];
    }

    /**
     * Memperbarui pesan Discord setelah status tiket berubah.
     */
    public static function updateDiscordMessage(BugReport $ticket): bool
    {
        $messageId = $ticket->discord_message_id;
        if (empty($messageId)) {
            Log::info("DiscordTicket [UPDATE_SKIP]: Tidak ada discord_message_id pada tiket #{$ticket->ticket_code}");
            return false;
        }

        $botToken = config('services.discord.bot_token');
        $rawChannelId = $ticket->discord_channel_id ?: config('services.discord.channel_id');
        $channelId = self::resolveChannelId($rawChannelId, $botToken);
        $webhookUrl = config('services.discord.report_webhook_url');

        $embed = self::buildEmbed($ticket);
        $components = self::buildComponents($ticket);

        // 1. Update via Bot API
        if (!empty($botToken) && !empty($channelId)) {
            try {
                $res = Http::withHeaders([
                    'Authorization' => "Bot {$botToken}",
                    'Content-Type' => 'application/json',
                ])->timeout(8)->patch("https://discord.com/api/v10/channels/{$channelId}/messages/{$messageId}", [
                    'embeds' => [$embed],
                    'components' => $components,
                ]);
                if ($res->successful()) {
                    Log::info("DiscordTicket [UPDATE_SUCCESS_BOT]: Pesan {$messageId} berhasil diperbarui via Bot API.");
                    return true;
                }
            } catch (\Throwable $e) {
                Log::warning('DiscordTicket [UPDATE_FAIL_BOT]: ' . $e->getMessage());
            }
        }

        // 2. Update via Webhook message endpoint
        if (!empty($webhookUrl)) {
            try {
                $trimmedUrl = rtrim($webhookUrl, '/');
                $res = Http::timeout(8)->patch("{$trimmedUrl}/messages/{$messageId}", [
                    'embeds' => [$embed],
                    'components' => $components,
                ]);
                if ($res->successful()) {
                    Log::info("DiscordTicket [UPDATE_SUCCESS_WEBHOOK]: Pesan {$messageId} berhasil diperbarui via Webhook.");
                    return true;
                }
            } catch (\Throwable $e) {
                Log::warning('DiscordTicket [UPDATE_FAIL_WEBHOOK]: ' . $e->getMessage());
            }
        }

        return false;
    }

    /**
     * Membuat URL aksi tiket bertanda tangan HMAC agar tautan Discord tidak dapat dipalsukan.
     */
    public static function buildSignedActionUrl(string $ticketCode, string $action = 'acc', ?string $baseUrl = null): string
    {
        $resolvedBase = rtrim($baseUrl ?: (config('app.url') ?: 'https://phonebook-five-umber.vercel.app'), '/');
        $expiresAt = time() + (30 * 86400);
        $sig = self::generateActionSignature($ticketCode, $expiresAt);

        return "{$resolvedBase}/api/tickets/" . rawurlencode($ticketCode)
            . "/action?action=" . rawurlencode($action)
            . "&exp={$expiresAt}&sig={$sig}";
    }

    public static function generateActionSignature(string $ticketCode, int $expiresAt): string
    {
        $secret = (string) (config('app.key') ?: config('services.discord.public_key') ?: 'phonebook-ticket-secret');
        return hash_hmac('sha256', "ticket-action|{$ticketCode}|{$expiresAt}", $secret);
    }

    public static function verifyActionSignature(string $ticketCode, int $expiresAt, string $signature): bool
    {
        if ($ticketCode === '' || $expiresAt <= time() || $signature === '') {
            return false;
        }
        $expected = self::generateActionSignature($ticketCode, $expiresAt);
        return hash_equals($expected, $signature);
    }

    /**
     * Memeriksa apakah Developer ID Discord diizinkan melakukan approval.
     */
    /**
     * Memeriksa apakah pengguna Discord memiliki Role Developer (via Role ID)
     * atau terdaftar pada DISCORD_ALLOWED_DEVELOPER_IDS.
     */
    public static function isDeveloperAuthorized(?string $developerId, array $memberRoles = []): bool
    {
        $devRoleId = trim((string) config('services.discord.developer_role_id', ''));
        if ($devRoleId !== '') {
            $normalizedRoles = array_map(static fn ($r) => trim((string) $r), $memberRoles);
            if (in_array($devRoleId, $normalizedRoles, true)) {
                return true;
            }

            $botToken = trim((string) config('services.discord.bot_token', ''));
            $guildId = trim((string) config('services.discord.guild_id', ''));
            if ($botToken !== '' && $guildId !== '' && !empty($developerId)) {
                try {
                    $res = Http::withHeaders([
                        'Authorization' => "Bot {$botToken}",
                    ])->timeout(5)->get("https://discord.com/api/v10/guilds/{$guildId}/members/{$developerId}");

                    if ($res->successful()) {
                        $roles = array_map(static fn ($r) => trim((string) $r), $res->json('roles', []));
                        if (in_array($devRoleId, $roles, true)) {
                            return true;
                        }
                    }
                } catch (\Throwable $e) {
                    Log::warning('DiscordTicket [ROLE_CHECK_FAIL]: ' . $e->getMessage());
                }
            }
        }

        $allowedIds = config('services.discord.allowed_developer_ids', []);
        if (!empty($allowedIds) && !empty($developerId)) {
            return in_array(trim($developerId), $allowedIds, true);
        }

        return false;
    }

    /**
     * Verifikasi signature Discord Interaction (Ed25519) dari header permintaan.
     * Wajib mengembalikan 401 Unauthorized jika signature tidak valid sesuai protokol Discord.
     */
    public static function verifySignature(Request $request): bool
    {
        $publicKey = config('services.discord.public_key') ?: 'd4424969314dc8ae0685801c163cf6e99650d4206312c9a859b7f7ae0546fe7f';

        $signature = $request->header('X-Signature-Ed25519');
        $timestamp = $request->header('X-Signature-Timestamp');

        if (empty($signature) || empty($timestamp) || strlen($signature) !== 128) {
            return false;
        }

        $rawBody = $request->getContent();
        if (!ctype_digit((string) $timestamp) || abs(time() - (int) $timestamp) > 300) {
            return false;
        }
        $message = $timestamp . $rawBody;

        if (function_exists('sodium_crypto_sign_verify_detached')) {
            try {
                $binarySig = @hex2bin($signature);
                $binaryKey = @hex2bin($publicKey);
                if ($binarySig === false || $binaryKey === false) {
                    return false;
                }
                return sodium_crypto_sign_verify_detached($binarySig, $message, $binaryKey);
            } catch (\Throwable $e) {
                return false;
            }
        }

        return false;
    }
}
