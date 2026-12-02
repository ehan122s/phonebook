<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('kth_members')) {
            return;
        }

        Schema::create('kth_members', function (Blueprint $table) {
            $table->id();
            $table->foreignId('kth_id')->constrained('kths')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('nama_lengkap', 255);
            $table->string('nomor_anggota', 100)->nullable();
            $table->string('jabatan', 100)->nullable();
            $table->string('no_telepon', 50)->nullable();
            $table->text('alamat')->nullable();
            $table->boolean('is_active')->default(true);
            $table->timestamps();

            $table->index(['kth_id', 'is_active']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('kth_members');
    }
};
