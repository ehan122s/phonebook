<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\AiAgentService;
use App\Services\AiDailyUsageService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use RuntimeException;

class AiAgentController extends Controller
{
    public function __construct(
        private readonly AiAgentService $agent,
        private readonly AiDailyUsageService $dailyUsage
    ) {}

    /**
     * Mengembalikan informasi batas penggunaan AI harian pengguna saat ini.
     */
    public function usage(Request $request)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        return response()->json([
            'success' => true,
            'message' => 'Informasi kuota AI harian berhasil dimuat.',
            'data' => $this->dailyUsage->getUsageSummary($user),
        ]);
    }

    /**
     * Endpoint chat AI Agent Phonebook (memerlukan autentikasi Sanctum).
     */
    public function chat(Request $request)
    {
        $user = $request->user();
        if (!$user) {
            return response()->json([
                'success' => false,
                'message' => 'Sesi login tidak valid. Silakan login kembali.',
            ], 401);
        }

        $validated = $request->validate([
            'message' => ['nullable', 'string', 'max:2000'],
            'history' => ['nullable', 'array', 'max:20'],
            'history.*.role' => ['required_with:history', 'string', 'in:user,assistant'],
            'history.*.content' => ['required_with:history', 'string', 'max:4000'],
            'attachment' => ['nullable', 'array'],
            'attachment.type' => ['required_with:attachment', 'string', 'in:image,document'],
            'attachment.name' => ['required_with:attachment', 'string', 'max:255'],
            'attachment.mime_type' => ['nullable', 'string', 'max:100'],
            'attachment.image_base64' => ['nullable', 'string', 'max:2800000'],
            'attachment.text_content' => ['nullable', 'string', 'max:12000'],
        ], [
            'message.max' => 'Pesan maksimal terdiri dari 2000 karakter.',
            'history.max' => 'Riwayat percakapan melebihi batas maksimal.',
            'attachment.image_base64.max' => 'Ukuran foto lampiran terlalu besar. Gunakan foto yang lebih kecil.',
        ]);

        $messageText = trim((string) ($validated['message'] ?? ''));
        $attachment = $validated['attachment'] ?? null;
        if ($messageText === '' && empty($attachment)) {
            return response()->json([
                'success' => false,
                'message' => 'Pesan atau lampiran file/foto tidak boleh kosong.',
            ], 422);
        }
        if ($messageText === '') {
            $messageText = 'Tolong analisis file atau foto yang saya lampirkan ini.';
        }

        $reservedUsage = $this->dailyUsage->reserveUsage($user);
        if ($reservedUsage === null) {
            $usageBefore = $this->dailyUsage->getUsageSummary($user);
            return response()->json([
                'success' => false,
                'message' => "Batas penggunaan AI harian Anda ({$usageBefore['daily_limit']} pesan/hari) telah habis. Kuota akan direset pukul 00:00 WIB.",
                'data' => [
                    'usage' => $usageBefore,
                ],
            ], 429);
        }

        try {
            $result = $this->agent->chat(
                $user,
                $messageText,
                $validated['history'] ?? [],
                is_array($attachment) ? $attachment : null
            );

            return response()->json([
                'success' => true,
                'message' => 'Respons AI berhasil dihasilkan.',
                'data' => [
                    'reply' => $result['reply'],
                    'used_tools' => $result['used_tools'],
                    'model' => $result['model'],
                    'usage' => $reservedUsage,
                ],
            ]);
        } catch (RuntimeException $e) {
            $this->dailyUsage->releaseUsage($user);
            $msg = $e->getMessage();
            $statusCode = str_contains(strtolower($msg), 'batas permintaan') ? 429 : 503;

            return response()->json([
                'success' => false,
                'message' => $msg,
            ], $statusCode);
        } catch (\Throwable $e) {
            $this->dailyUsage->releaseUsage($user);
            Log::error('AiAgentController unexpected error', [
                'user_id' => $user->id,
                'type' => get_class($e),
            ]);

            return response()->json([
                'success' => false,
                'message' => 'Terjadi kendala saat memproses permintaan AI. Silakan coba lagi.',
            ], 500);
        }
    }
}
