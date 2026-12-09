<?php

namespace App\Services;

use App\Models\User;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Mengelola kuota penggunaan AI harian per pengguna (reset pukul 00:00 WIB).
 */
class AiDailyUsageService
{
    public const TIMEZONE = 'Asia/Jakarta';

    public function getDailyLimit(): int
    {
        return max(1, (int) config('services.groq.daily_limit', 30));
    }

    public function todayDate(): string
    {
        return Carbon::now(self::TIMEZONE)->toDateString();
    }

    public function resetsAtIso(): string
    {
        return Carbon::now(self::TIMEZONE)
            ->addDay()
            ->startOfDay()
            ->toIso8601String();
    }

    /**
     * Mengambil ringkasan kuota AI harian pengguna saat ini.
     *
     * @return array{
     *   daily_limit: int,
     *   used_today: int,
     *   remaining_today: int,
     *   usage_date: string,
     *   resets_at: string,
     *   timezone: string
     * }
     */
    public function getUsageSummary(User $user): array
    {
        $limit = $this->getDailyLimit();
        $today = $this->todayDate();
        $used = 0;

        if (Schema::hasTable('ai_daily_usages')) {
            $used = (int) (DB::table('ai_daily_usages')
                ->where('user_id', $user->id)
                ->where('usage_date', $today)
                ->value('used_count') ?? 0);
        }

        $used = max(0, $used);

        return [
            'daily_limit' => $limit,
            'used_today' => $used,
            'remaining_today' => max(0, $limit - $used),
            'usage_date' => $today,
            'resets_at' => $this->resetsAtIso(),
            'timezone' => self::TIMEZONE,
        ];
    }

    public function hasRemainingQuota(User $user): bool
    {
        $summary = $this->getUsageSummary($user);
        return $summary['remaining_today'] > 0;
    }

    /**
     * Memesan 1 kuota AI harian secara atomik sebelum memanggil LLM untuk mencegah race condition.
     * Mengembalikan ringkasan kuota terbaru jika berhasil, atau null jika kuota harian sudah habis.
     *
     * @return array{
     *   daily_limit: int,
     *   used_today: int,
     *   remaining_today: int,
     *   usage_date: string,
     *   resets_at: string,
     *   timezone: string
     * }|null
     */
    public function reserveUsage(User $user): ?array
    {
        if (!Schema::hasTable('ai_daily_usages')) {
            $summary = $this->getUsageSummary($user);
            return $summary['remaining_today'] > 0 ? $summary : null;
        }

        $limit = $this->getDailyLimit();
        $today = $this->todayDate();
        $now = Carbon::now();

        $reserved = DB::transaction(function () use ($user, $limit, $today, $now): bool {
            $updated = DB::table('ai_daily_usages')
                ->where('user_id', $user->id)
                ->where('usage_date', $today)
                ->where('used_count', '<', $limit)
                ->increment('used_count', 1, ['updated_at' => $now]);

            if ($updated > 0) {
                return true;
            }

            $exists = DB::table('ai_daily_usages')
                ->where('user_id', $user->id)
                ->where('usage_date', $today)
                ->exists();

            if ($exists) {
                return false;
            }

            $inserted = DB::table('ai_daily_usages')->insertOrIgnore([
                'user_id' => $user->id,
                'usage_date' => $today,
                'used_count' => 1,
                'created_at' => $now,
                'updated_at' => $now,
            ]);

            if ($inserted > 0) {
                return true;
            }

            return DB::table('ai_daily_usages')
                ->where('user_id', $user->id)
                ->where('usage_date', $today)
                ->where('used_count', '<', $limit)
                ->increment('used_count', 1, ['updated_at' => $now]) > 0;
        });

        return $reserved ? $this->getUsageSummary($user) : null;
    }

    /**
     * Mengembalikan 1 kuota harian bila pemanggilan LLM gagal sebelum menghasilkan respons.
     */
    public function releaseUsage(User $user): void
    {
        if (!Schema::hasTable('ai_daily_usages')) {
            return;
        }

        $today = $this->todayDate();
        DB::table('ai_daily_usages')
            ->where('user_id', $user->id)
            ->where('usage_date', $today)
            ->where('used_count', '>', 0)
            ->decrement('used_count', 1, ['updated_at' => Carbon::now()]);
    }

    /**
     * Menambah hitungan penggunaan AI harian sebanyak 1 dan mengembalikan ringkasan terbaru.
     *
     * @return array{
     *   daily_limit: int,
     *   used_today: int,
     *   remaining_today: int,
     *   usage_date: string,
     *   resets_at: string,
     *   timezone: string
     * }
     */
    public function incrementUsage(User $user): array
    {
        if (!Schema::hasTable('ai_daily_usages')) {
            return $this->getUsageSummary($user);
        }

        $today = $this->todayDate();
        $now = Carbon::now();

        DB::transaction(function () use ($user, $today, $now): void {
            $updated = DB::table('ai_daily_usages')
                ->where('user_id', $user->id)
                ->where('usage_date', $today)
                ->increment('used_count', 1, ['updated_at' => $now]);

            if ($updated === 0) {
                $inserted = DB::table('ai_daily_usages')->insertOrIgnore([
                    'user_id' => $user->id,
                    'usage_date' => $today,
                    'used_count' => 1,
                    'created_at' => $now,
                    'updated_at' => $now,
                ]);

                if ($inserted === 0) {
                    DB::table('ai_daily_usages')
                        ->where('user_id', $user->id)
                        ->where('usage_date', $today)
                        ->increment('used_count', 1, ['updated_at' => $now]);
                }
            }
        });

        return $this->getUsageSummary($user);
    }
}
