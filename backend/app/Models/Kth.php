<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class Kth extends Model
{
    use HasFactory;

    protected $fillable = [
        'user_id',
        'nama_kth',
        'kode_kth',
        'tahun_pembentukan',
        'status_kth',
        'kategori_kelompok',
        'ketua',
        'sekretaris',
        'bendahara',
        'jumlah_anggota',
        'daftar_anggota',
        'provinsi',
        'kabupaten_kota',
        'kecamatan',
        'desa_kelurahan',
        'alamat_lengkap',
        'latitude',
        'longitude',
        'bidang_kegiatan',
        'jenis_usaha',
        'potensi_kelompok',
        'luas_wilayah',
        'satuan_luas',
        'deskripsi_kegiatan',
        'catatan_tambahan',
        'nomor_legalitas',
        'tanggal_penerbitan',
        'instansi_penerbit',
        'status_legalitas',
    ];

    protected $casts = [
        'tahun_pembentukan' => 'integer',
        'jumlah_anggota' => 'integer',
        'daftar_anggota' => 'array',
        'latitude' => 'decimal:7',
        'longitude' => 'decimal:7',
        'luas_wilayah' => 'float',
        'tanggal_penerbitan' => 'date:Y-m-d',
    ];

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    public function legalitasDocuments()
    {
        return $this->hasMany(KthLegalitasDocument::class, 'kth_id');
    }

    public function members()
    {
        return $this->hasMany(KthMember::class, 'kth_id');
    }

    public function attendances()
    {
        return $this->hasMany(KthAttendance::class, 'kth_id');
    }
}
