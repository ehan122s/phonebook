<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('kth_attendance_details')) {
            return;
        }

        Schema::create('kth_attendance_details', function (Blueprint $table) {
            $table->id();
            $table->foreignId('attendance_id')->constrained('kth_attendances')->cascadeOnDelete();
            $table->foreignId('member_id')->nullable()->constrained('kth_members')->nullOnDelete();
            $table->string('member_name', 255);
            $table->string('member_nomor', 100)->nullable();
            $table->string('member_jabatan', 100)->nullable();
            $table->string('status_kehadiran', 30)->nullable();
            $table->string('catatan', 255)->nullable();
            $table->timestamps();

            $table->unique(['attendance_id', 'member_id'], 'uniq_kth_attendance_member');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('kth_attendance_details');
    }
};
