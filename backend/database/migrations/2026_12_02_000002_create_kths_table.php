<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('kths')) {
            return;
        }

        Schema::create('kths', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();

            // A. Identitas KTH
            $table->string('nama_kth', 255);
            $table->string('kode_kth', 100)->nullable();
            $table->integer('tahun_pembentukan')->nullable();
            $table->string('status_kth', 50)->default('aktif');
            $table->string('kategori_kelompok', 150)->nullable();

            // B. Informasi Pengurus
            $table->string('ketua', 255)->nullable();
            $table->string('sekretaris', 255)->nullable();
            $table->string('bendahara', 255)->nullable();
            $table->integer('jumlah_anggota')->nullable();
            if (config('database.connections.' . config('database.default') . '.driver') === 'pgsql') {
                $table->jsonb('daftar_anggota')->nullable();
            } else {
                $table->json('daftar_anggota')->nullable();
            }

            // C. Informasi Wilayah
            $table->string('provinsi', 150)->nullable();
            $table->string('kabupaten_kota', 150)->nullable();
            $table->string('kecamatan', 150)->nullable();
            $table->string('desa_kelurahan', 150)->nullable();
            $table->text('alamat_lengkap')->nullable();
            $table->decimal('latitude', 10, 7)->nullable();
            $table->decimal('longitude', 10, 7)->nullable();

            // D. Informasi Kegiatan
            $table->string('bidang_kegiatan', 255)->nullable();
            $table->string('jenis_usaha', 255)->nullable();
            $table->text('potensi_kelompok')->nullable();
            $table->decimal('luas_wilayah', 12, 2)->nullable();
            $table->string('satuan_luas', 50)->default('Ha');
            $table->text('deskripsi_kegiatan')->nullable();
            $table->text('catatan_tambahan')->nullable();

            // E. Informasi Administrasi Ringkas
            $table->string('nomor_legalitas', 150)->nullable();
            $table->date('tanggal_penerbitan')->nullable();
            $table->string('instansi_penerbit', 255)->nullable();
            $table->string('status_legalitas', 50)->default('belum_lengkap');

            $table->timestamps();

            $table->index(['user_id', 'nama_kth']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('kths');
    }
};
