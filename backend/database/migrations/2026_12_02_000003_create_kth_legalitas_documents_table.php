<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('kth_legalitas_documents')) {
            return;
        }

        Schema::create('kth_legalitas_documents', function (Blueprint $table) {
            $table->id();
            $table->foreignId('kth_id')->constrained('kths')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();

            $table->string('nama_dokumen', 255);
            $table->string('jenis_legalitas', 150);
            $table->string('nomor_dokumen', 150)->nullable();
            $table->date('tanggal_penerbitan')->nullable();
            $table->date('tanggal_berlaku')->nullable();
            $table->string('instansi_penerbit', 255)->nullable();
            $table->text('keterangan')->nullable();

            // Storage metadata (Supabase Storage / private disk; NO base64 in database)
            $table->string('storage_bucket', 100)->default('reports');
            $table->string('storage_path', 500);
            $table->string('original_name', 255)->nullable();
            $table->string('mime_type', 120)->nullable();
            $table->string('file_type', 50)->default('pdf');
            $table->unsignedBigInteger('file_size')->default(0);
            $table->unsignedInteger('page_count')->default(1);

            $table->timestamps();

            $table->index(['kth_id', 'created_at']);
            $table->index('user_id');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('kth_legalitas_documents');
    }
};
