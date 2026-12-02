<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Tambahkan relasi report_template_id dan kolom dynamic_data (JSON/JSONB)
     * ke tabel reports pada koneksi db_laporan agar formulir dinamis tersimpan terstruktur.
     */
    public function up(): void
    {
        $conn = 'db_laporan';
        $schema = Schema::connection($conn);

        if (!$schema->hasTable('reports')) {
            return;
        }

        $existingColumns = array_flip(array_map('strtolower', $schema->getColumnListing('reports')));
        $hasTplIndex = method_exists($schema, 'hasIndex')
            ? $schema->hasIndex('reports', 'idx_reports_template_id')
            : false;

        $schema->table('reports', function (Blueprint $table) use ($existingColumns, $hasTplIndex, $conn) {
            if (!isset($existingColumns['report_template_id'])) {
                $table->unsignedBigInteger('report_template_id')->nullable();
                if (!$hasTplIndex) {
                    $table->index('report_template_id', 'idx_reports_template_id');
                }
            }

            if (!isset($existingColumns['dynamic_data'])) {
                $driver = config("database.connections.{$conn}.driver");
                if ($driver === 'pgsql') {
                    $table->jsonb('dynamic_data')->nullable();
                } else {
                    $table->json('dynamic_data')->nullable();
                }
            }
        });
    }

    public function down(): void
    {
        $conn = 'db_laporan';
        $schema = Schema::connection($conn);

        if (!$schema->hasTable('reports')) {
            return;
        }

        $existingColumns = array_flip(array_map('strtolower', $schema->getColumnListing('reports')));

        $schema->table('reports', function (Blueprint $table) use ($existingColumns) {
            if (isset($existingColumns['report_template_id'])) {
                $table->dropColumn('report_template_id');
            }
            if (isset($existingColumns['dynamic_data'])) {
                $table->dropColumn('dynamic_data');
            }
        });
    }
};
