<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('report_templates')) {
            return;
        }

        $fieldsConfig = [
            [
                'id' => 'activity_name',
                'label' => 'Nama Kegiatan yang Dimonitor',
                'type' => 'text',
                'placeholder' => 'Contoh: Pembinaan Kelompok Tani Hutan / Monitoring Bibit',
                'description' => 'Nama program atau kegiatan lapangan yang dievaluasi',
                'required' => true,
                'options' => [],
            ],
            [
                'id' => 'monitoring_period',
                'label' => 'Periode Monitoring',
                'type' => 'text',
                'placeholder' => 'Contoh: 2 bulan (Oktober - November 2026)',
                'description' => 'Rentang waktu pelaksanaan monitoring',
                'required' => true,
                'options' => [],
            ],
            [
                'id' => 'target_summary',
                'label' => 'Target Direncanakan & Satuan',
                'type' => 'text',
                'placeholder' => 'Contoh: 5 kelompok dalam 2 bulan',
                'description' => 'Target terukur beserta satuannya (kelompok, kegiatan, peserta, lokasi, dokumen, dll.)',
                'required' => true,
                'options' => [],
            ],
            [
                'id' => 'actual_summary',
                'label' => 'Hasil Aktual Dicapai',
                'type' => 'text',
                'placeholder' => 'Contoh: 3 kelompok berhasil dibina (60%, sisa 2 kelompok)',
                'description' => 'Capaian nyata berdasarkan input hasil aktual',
                'required' => true,
                'options' => [],
            ],
            [
                'id' => 'field_facts',
                'label' => 'Fakta & Kondisi Lapangan',
                'type' => 'textarea',
                'placeholder' => 'Uraikan fakta nyata yang ditemukan di lapangan...',
                'description' => 'Temuan objektif di lokasi kegiatan',
                'required' => true,
                'options' => [],
            ],
            [
                'id' => 'obstacles',
                'label' => 'Kendala & Penyebab Belum Tercapai',
                'type' => 'textarea',
                'placeholder' => 'Jelaskan hambatan teknis atau non-teknis di lapangan...',
                'description' => 'Kendala dan faktor penyebab apabila target belum tercapai',
                'required' => false,
                'options' => [],
            ],
            [
                'id' => 'recommendations',
                'label' => 'Rekomendasi & Rencana Tindak Lanjut',
                'type' => 'textarea',
                'placeholder' => 'Saran perbaikan, tindak lanjut, dan target penyelesaian berikutnya...',
                'description' => 'Langkah penyelesaian sisa target berikutnya',
                'required' => true,
                'options' => [],
            ],
        ];

        $placeholders = [
            'Nama Kegiatan yang Dimonitor',
            'Periode Monitoring',
            'Target Direncanakan & Satuan',
            'Hasil Aktual Dicapai',
            'Fakta & Kondisi Lapangan',
            'Kendala & Penyebab Belum Tercapai',
            'Rekomendasi & Rencana Tindak Lanjut',
        ];

        $templateBody = "LAPORAN MONITORING KEGIATAN\nCabang Dinas Kehutanan Wilayah V\n\n1. Nama Kegiatan          : {{Nama Kegiatan yang Dimonitor}}\n2. Periode Monitoring     : {{Periode Monitoring}}\n3. Target Direncanakan    : {{Target Direncanakan & Satuan}}\n4. Hasil Aktual           : {{Hasil Aktual Dicapai}}\n5. Fakta Lapangan         :\n{{Fakta & Kondisi Lapangan}}\n6. Kendala & Penyebab     :\n{{Kendala & Penyebab Belum Tercapai}}\n7. Rekomendasi & Tindak Lanjut:\n{{Rekomendasi & Rencana Tindak Lanjut}}";

        DB::table('report_templates')
            ->where('name', 'Laporan Monitoring')
            ->update([
                'fields_config' => json_encode($fieldsConfig),
                'placeholders' => json_encode($placeholders),
                'template_body' => $templateBody,
                'updated_at' => now(),
            ]);
    }

    public function down(): void
    {
        // Tidak mengembalikan schema template usang.
    }
};
