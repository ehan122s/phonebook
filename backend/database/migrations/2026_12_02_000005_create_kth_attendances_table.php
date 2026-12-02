<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('kth_attendances')) {
            return;
        }

        Schema::create('kth_attendances', function (Blueprint $table) {
            $table->id();
            $table->foreignId('kth_id')->constrained('kths')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('nama_kegiatan', 255);
            $table->date('tanggal_kegiatan');
            $table->string('waktu_kegiatan', 30)->nullable();
            $table->string('lokasi_kegiatan', 255)->nullable();
            $table->text('keterangan')->nullable();
            $table->string('status_absensi', 30)->default('draft');
            $table->timestamps();

            $table->index(['kth_id', 'tanggal_kegiatan']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('kth_attendances');
    }
};
