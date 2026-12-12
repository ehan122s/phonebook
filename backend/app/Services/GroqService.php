<?php

namespace App\Services;

use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use RuntimeException;

/**
 * Service komunikasi dengan Groq API (OpenAI-compatible Chat Completions).
 * API Key hanya dibaca dari backend config/env dan tidak pernah diekspos ke log atau client.
 */
class GroqService
{
    public function isConfigured(): bool
    {
        $hasGroq = !empty(config('services.groq.api_key')) && !empty(config('services.groq.base_url'));
        $hasGemini = !empty(config('services.groq.gemini_api_key'));
        $hasSecondary = !empty(config('services.groq.secondary_api_key'))
            && !empty(config('services.groq.secondary_base_url'))
            && !empty(config('services.groq.secondary_model'));

        return $hasGroq || $hasGemini || $hasSecondary;
    }

    public function getModel(): string
    {
        return (string) (config('services.groq.model') ?: 'openai/gpt-oss-120b');
    }

    public function getFallbackModel(): string
    {
        return (string) (config('services.groq.fallback_model') ?: 'llama-3.1-8b-instant');
    }

    /**
     * Daftar kandidat endpoint+model berurutan (Groq multi-model -> Gemini Free -> Secondary OpenAI-compatible).
     *
     * @return array<int, array{provider: string, api_key: string, base_url: string, model: string}>
     */
    private function buildProviderCandidates(): array
    {
        $candidates = [];
        $groqKey = (string) config('services.groq.api_key', '');
        $groqBase = rtrim((string) config('services.groq.base_url', 'https://api.groq.com/openai/v1'), '/');

        if ($groqKey !== '' && $groqBase !== '') {
            $models = [$this->getModel()];
            $fallbackSingle = $this->getFallbackModel();
            if ($fallbackSingle !== '') {
                $models[] = $fallbackSingle;
            }
            $fallbackCsv = (string) config('services.groq.fallback_models', '');
            if ($fallbackCsv !== '') {
                foreach (explode(',', $fallbackCsv) as $m) {
                    $clean = trim($m);
                    if ($clean !== '') {
                        $models[] = $clean;
                    }
                }
            }
            foreach (array_values(array_unique($models)) as $modelName) {
                $candidates[] = [
                    'provider' => 'groq',
                    'api_key' => $groqKey,
                    'base_url' => $groqBase,
                    'model' => $modelName,
                ];
            }
        }

        $geminiKey = (string) config('services.groq.gemini_api_key', '');
        if ($geminiKey !== '') {
            $candidates[] = [
                'provider' => 'gemini',
                'api_key' => $geminiKey,
                'base_url' => rtrim((string) config('services.groq.gemini_base_url', 'https://generativelanguage.googleapis.com/v1beta/openai'), '/'),
                'model' => (string) (config('services.groq.gemini_model') ?: 'gemini-3.8-flash'),
            ];
        }

        $secKey = (string) config('services.groq.secondary_api_key', '');
        $secBase = rtrim((string) config('services.groq.secondary_base_url', ''), '/');
        $secModel = (string) config('services.groq.secondary_model', '');
        if ($secKey !== '' && $secBase !== '' && $secModel !== '') {
            $candidates[] = [
                'provider' => 'secondary',
                'api_key' => $secKey,
                'base_url' => $secBase,
                'model' => $secModel,
            ];
        }

        $healthy = [];
        $cooledDown = [];
        foreach ($candidates as $candidate) {
            if ($this->isInCooldown($candidate['provider'], $candidate['model'])) {
                $cooledDown[] = $candidate;
            } else {
                $healthy[] = $candidate;
            }
        }

        return [...$healthy, ...$cooledDown];
    }

    private function cooldownCacheKey(string $provider, string $model): string
    {
        return 'ai_provider_cooldown_' . md5($provider . '|' . $model);
    }

    private function isInCooldown(string $provider, string $model): bool
    {
        try {
            return (bool) Cache::get($this->cooldownCacheKey($provider, $model), false);
        } catch (\Throwable $e) {
            return false;
        }
    }

    private function markCooldown(string $provider, string $model, int $seconds): void
    {
        try {
            Cache::put(
                $this->cooldownCacheKey($provider, $model),
                true,
                now()->addSeconds(max(15, $seconds))
            );
        } catch (\Throwable $e) {
            // Abaikan bila cache driver tidak tersedia
        }
    }

    private function hasVisionContent(array $messages): bool
    {
        foreach ($messages as $msg) {
            if (!is_array($msg) || !is_array($msg['content'] ?? null)) {
                continue;
            }
            foreach ($msg['content'] as $part) {
                if (is_array($part) && ($part['type'] ?? '') === 'image_url') {
                    return true;
                }
            }
        }
        return false;
    }

    private function isVisionCapableModel(string $model): bool
    {
        $lower = strtolower($model);
        return str_contains($lower, 'llama-4')
            || str_contains($lower, 'vision')
            || str_contains($lower, 'gemini');
    }

    /**
     * Mengirim permintaan chat completions ke Groq API dengan multi-model & multi-provider fallback.
     *
     * @param array<int, array<string, mixed>> $messages
     * @param array<int, array<string, mixed>> $tools
     * @return array<string, mixed>
     */
    public function chatCompletions(
        array $messages,
        array $tools = [],
        float $temperature = 0.4,
        int $maxTokens = 1024
    ): array {
        $candidates = $this->buildProviderCandidates();
        if ($this->hasVisionContent($messages)) {
            $visionCandidates = array_values(array_filter(
                $candidates,
                fn (array $c) => $this->isVisionCapableModel($c['model'])
            ));
            if (!empty($visionCandidates)) {
                $candidates = $visionCandidates;
            }
        }
        $timeout = max(5, (int) config('services.groq.timeout', 25));

        if (empty($candidates)) {
            throw new RuntimeException('Layanan AI belum dikonfigurasi oleh administrator.');
        }

        $lastStatus = 500;
        $lastModel = $candidates[0]['model'];
        $hadConnectionError = false;

        foreach ($candidates as $idx => $candidate) {
            $lastModel = $candidate['model'];
            try {
                $response = $this->sendRequest(
                    $candidate['api_key'],
                    $candidate['base_url'],
                    $candidate['model'],
                    $timeout,
                    $messages,
                    $tools,
                    $temperature,
                    $maxTokens
                );
            } catch (RuntimeException $e) {
                $hadConnectionError = true;
                $this->markCooldown($candidate['provider'], $candidate['model'], 60);
                if ($idx < count($candidates) - 1) {
                    continue;
                }
                throw $e;
            }

            $lastStatus = $response->status();

            if ($lastStatus === 429) {
                $retryAfter = (int) ($response->header('Retry-After') ?? 0);
                if ($idx === 0 && $retryAfter > 0 && $retryAfter <= 2) {
                    sleep($retryAfter);
                    $response = $this->sendRequest(
                        $candidate['api_key'],
                        $candidate['base_url'],
                        $candidate['model'],
                        $timeout,
                        $messages,
                        $tools,
                        $temperature,
                        $maxTokens
                    );
                    $lastStatus = $response->status();
                }
                if ($lastStatus === 429) {
                    $cooldownSec = $retryAfter > 2 ? min(900, $retryAfter) : 180;
                    $this->markCooldown($candidate['provider'], $candidate['model'], $cooldownSec);
                    if ($idx < count($candidates) - 1) {
                        Log::info('AI switching to fallback model/provider after 429', [
                            'failed_provider' => $candidate['provider'],
                            'failed_model' => $candidate['model'],
                            'next_model' => $candidates[$idx + 1]['model'],
                            'cooldown_seconds' => $cooldownSec,
                        ]);
                        continue;
                    }
                }
            }

            if ($response->successful()) {
                $json = $response->json();
                if (is_array($json) && !empty($json['choices'][0]['message'])) {
                    return $json;
                }
                Log::warning('AI API malformed response', ['model' => $candidate['model']]);
                if ($idx < count($candidates) - 1) {
                    continue;
                }
                throw new RuntimeException('Format balasan layanan AI tidak valid. Silakan coba lagi.');
            }

            // Jika model/provider gagal 5xx/404 dan masih ada cadangan, tandai cooldown singkat & lanjutkan
            if (($lastStatus >= 500 || $lastStatus === 404) && $idx < count($candidates) - 1) {
                $this->markCooldown($candidate['provider'], $candidate['model'], 60);
                continue;
            }

            break;
        }

        if ($hadConnectionError && $lastStatus === 500) {
            throw new RuntimeException('Koneksi ke layanan AI memakan waktu terlalu lama. Silakan coba lagi.');
        }

        if ($lastStatus === 429) {
            Log::warning('AI rate limit reached across all providers', ['last_model' => $lastModel]);
            throw new RuntimeException('Layanan AI sedang sibuk (batas permintaan tercapai). Tunggu sebentar lalu coba lagi.');
        }

        if ($lastStatus === 401 || $lastStatus === 403) {
            Log::error('AI authentication failure', ['status' => $lastStatus, 'model' => $lastModel]);
            throw new RuntimeException('Otorisasi layanan AI gagal. Hubungi administrator sistem.');
        }

        Log::warning('AI non-200 response', [
            'status' => $lastStatus,
            'model' => $lastModel,
        ]);
        throw new RuntimeException('Layanan AI gagal memproses permintaan saat ini. Silakan coba lagi.');
    }

    /**
     * @param array<int, array<string, mixed>> $messages
     * @param array<int, array<string, mixed>> $tools
     */
    private function sendRequest(
        string $apiKey,
        string $baseUrl,
        string $model,
        int $timeout,
        array $messages,
        array $tools,
        float $temperature,
        int $maxTokens
    ): \Illuminate\Http\Client\Response {
        $payload = [
            'model' => $model,
            'messages' => $messages,
            'temperature' => $temperature,
            'max_tokens' => $maxTokens,
        ];

        if (!empty($tools)) {
            $payload['tools'] = $tools;
            $payload['tool_choice'] = 'auto';
        }

        try {
            return Http::withToken($apiKey)
                ->acceptJson()
                ->timeout($timeout)
                ->post("{$baseUrl}/chat/completions", $payload);
        } catch (ConnectionException $e) {
            Log::warning('Groq API connection timeout/failure', [
                'model' => $model,
                'type' => 'connection_exception',
            ]);
            throw new RuntimeException('Koneksi ke layanan AI memakan waktu terlalu lama. Silakan coba lagi.');
        } catch (\Throwable $e) {
            Log::error('Groq API unexpected client error', [
                'model' => $model,
                'type' => get_class($e),
            ]);
            throw new RuntimeException('Terjadi gangguan koneksi ke layanan AI. Silakan coba beberapa saat lagi.');
        }
    }
}
