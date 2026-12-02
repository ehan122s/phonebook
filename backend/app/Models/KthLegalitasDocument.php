<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class KthLegalitasDocument extends Model
{
    use HasFactory;

    protected $table = 'kth_legalitas_documents';

    protected $fillable = [
        'kth_id',
        'user_id',
        'nama_dokumen',
        'jenis_legalitas',
        'nomor_dokumen',
        'tanggal_penerbitan',
        'tanggal_berlaku',
        'instansi_penerbit',
        'keterangan',
        'storage_bucket',
        'storage_path',
        'original_name',
        'mime_type',
        'file_type',
        'file_size',
        'page_count',
    ];

    protected $casts = [
        'kth_id' => 'integer',
        'user_id' => 'integer',
        'file_size' => 'integer',
        'page_count' => 'integer',
        'tanggal_penerbitan' => 'date:Y-m-d',
        'tanggal_berlaku' => 'date:Y-m-d',
    ];

    public function kth()
    {
        return $this->belongsTo(Kth::class, 'kth_id');
    }

    public function user()
    {
        return $this->belongsTo(User::class);
    }
}
