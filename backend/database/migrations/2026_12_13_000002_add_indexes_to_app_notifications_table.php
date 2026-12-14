<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('app_notifications')) {
            return;
        }

        Schema::table('app_notifications', function (Blueprint $table) {
            try {
                $table->index(['user_id', 'is_read', 'created_at'], 'app_notifications_user_read_created_idx');
            } catch (\Throwable $e) {
                // Abaikan bila index sudah tersedia
            }
        });
    }

    public function down(): void
    {
        if (!Schema::hasTable('app_notifications')) {
            return;
        }

        Schema::table('app_notifications', function (Blueprint $table) {
            try {
                $table->dropIndex('app_notifications_user_read_created_idx');
            } catch (\Throwable $e) {
            }
        });
    }
};
