<?php

namespace App\Services;

use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class WhatsappService
{
    /**
     * Send WhatsApp reminder via Fonnte API Gateway.
     * Supports $scheduleTimestamp to natively queue reminders on Fonnte's server
     * so they are automatically delivered at the exact reminder time without touching the app!
     */
    public static function sendReminder(string $targetPhone, string $message, ?int $scheduleTimestamp = null): array
    {
        $cleanPhone = self::normalizePhone($targetPhone);
        $token = config('services.fonnte.token');

        if (!self::isValidPhone($cleanPhone)) {
            Log::warning("WhatsappService: Nomor WhatsApp tujuan tidak valid ({$cleanPhone}).");
            return [
                'success' => false,
                'gateway' => 'fonnte',
                'reason' => 'Nomor WhatsApp tujuan tidak valid.',
                'target' => $cleanPhone,
            ];
        }

        if (empty($token)) {
            Log::warning("WhatsappService: FONNTE_TOKEN belum dikonfigurasi.");
            return [
                'success' => false,
                'gateway' => 'fonnte',
                'reason' => 'FONNTE_TOKEN belum diatur di server .env',
                'target' => $cleanPhone,
            ];
        }

        try {
            $payload = [
                'target' => $cleanPhone,
                'message' => $message,
                'countryCode' => '62',
            ];

            if ($scheduleTimestamp !== null && $scheduleTimestamp > (time() + 30)) {
                $payload['schedule'] = (string) $scheduleTimestamp;
            }

            $response = Http::withHeaders([
                'Authorization' => $token,
            ])->timeout(10)->asForm()->post('https://api.fonnte.com/send', $payload);

            $json = $response->json() ?? [];
            $status = $response->successful() && ($json['status'] ?? false) === true;
            $msgId = is_array($json['id'] ?? null) ? ($json['id'][0] ?? null) : ($json['id'] ?? null);
            $process = $json['process'] ?? null;

            if ($status) {
                Log::info("WhatsappService: Berhasil mengirim/menjadwalkan WhatsApp ke {$cleanPhone} via Fonnte. ID: {$msgId}, Proses: {$process}");
                return [
                    'success' => true,
                    'gateway' => 'fonnte',
                    'message' => 'Pengingat WhatsApp berhasil dikirim ke nomor penerima',
                    'message_id' => $msgId ? (string) $msgId : null,
                    'process' => $process,
                    'is_scheduled' => $process === 'scheduled' || $process === 'waiting' || str_contains(strtolower($json['detail'] ?? ''), 'scheduled'),
                    'target' => $cleanPhone,
                    'response' => $json,
                ];
            } else {
                $reason = $json['reason'] ?? ($json['message'] ?? 'Fonnte device disconnect atau tidak aktif');
                Log::warning("WhatsappService: Gagal via Fonnte ke {$cleanPhone}: {$reason}");
                return [
                    'success' => false,
                    'gateway' => 'fonnte',
                    'reason' => $reason,
                    'target' => $cleanPhone,
                ];
            }
        } catch (\Throwable $e) {
            Log::error("WhatsappService exception: " . $e->getMessage());
            return [
                'success' => false,
                'gateway' => 'fonnte',
                'reason' => $e->getMessage(),
                'target' => $cleanPhone,
            ];
        }
    }

    /**
     * Validates normalized phone number length and digits.
     */
    public static function isValidPhone(string $phone): bool
    {
        $clean = self::normalizePhone($phone);
        return strlen($clean) >= 10 && strlen($clean) <= 15 && preg_match('/^[0-9]+$/', $clean) === 1;
    }

    /**
     * Normalizes phone number into international format without leading '+' or '0' (e.g. 6281234567890).
     */
    public static function normalizePhone(string $phone): string
    {
        $clean = preg_replace('/[^0-9]/', '', $phone);
        if (str_starts_with($clean, '0')) {
            $clean = '62' . substr($clean, 1);
        } elseif (str_starts_with($clean, '8')) {
            $clean = '62' . $clean;
        }
        return $clean;
    }

    /**
     * Format official reminder message.
     */
    public static function formatReminderMessage(string $title, string $category, string $date, string $time, string $location, int $reminderMinutes, ?string $notes = null): string
    {
        $msg = "*PENGINGAT JADWAL KEGIATAN CDK WILAYAH V GARUT*\n";
        $msg .= "--------------------------------------------------\n";
        $msg .= "Halo Rekan Kehutanan, ini adalah pengingat untuk kegiatan Anda:\n\n";
        $msg .= "📌 *Kegiatan:* {$title}\n";
        $msg .= "🏷️ *Kategori:* {$category}\n";
        $msg .= "📅 *Tanggal :* {$date}\n";
        $msg .= "⏰ *Waktu   :* {$time} WIB (Pengingat {$reminderMinutes} menit sebelumnya)\n";
        $msg .= "📍 *Lokasi  :* {$location}\n";
        if (!empty($notes)) {
            $msg .= "📝 *Catatan :* {$notes}\n";
        }
        $msg .= "\nMohon persiapkan perlengkapan lapangan Anda.\n";
        $msg .= "_Aplikasi Phonebook CDK Wilayah V - Dinas Kehutanan Jabar_";

        return $msg;
    }
}
