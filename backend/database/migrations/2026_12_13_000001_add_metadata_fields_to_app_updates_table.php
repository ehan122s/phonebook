<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('app_updates')) {
            return;
        }

        Schema::table('app_updates', function (Blueprint $table) {
            if (!Schema::hasColumn('app_updates', 'version_code')) {
                $table->unsignedInteger('version_code')->nullable()->after('version');
            }
            if (!Schema::hasColumn('app_updates', 'file_size')) {
                $table->unsignedBigInteger('file_size')->nullable()->after('apk_url');
            }
            if (!Schema::hasColumn('app_updates', 'sha256_checksum')) {
                $table->string('sha256_checksum', 64)->nullable()->after('file_size');
            }
        });
    }

    public function down(): void
    {
        if (!Schema::hasTable('app_updates')) {
            return;
        }

        Schema::table('app_updates', function (Blueprint $table) {
            $dropCols = [];
            foreach (['version_code', 'file_size', 'sha256_checksum'] as $col) {
                if (Schema::hasColumn('app_updates', $col)) {
                    $dropCols[] = $col;
                }
            }
            if (!empty($dropCols)) {
                $table->dropColumn($dropCols);
            }
        });
    }
};
