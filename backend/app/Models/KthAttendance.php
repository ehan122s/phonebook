<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class KthAttendance extends Model
{
    use HasFactory;

    protected $table = 'kth_attendances';

    protected $fillable = [
        'kth_id',
        'user_id',
        'nama_kegiatan',
        'tanggal_kegiatan',
        'waktu_kegiatan',
        'lokasi_kegiatan',
        'keterangan',
        'status_absensi',
    ];

    protected $casts = [
        'kth_id' => 'integer',
        'user_id' => 'integer',
        'tanggal_kegiatan' => 'date:Y-m-d',
    ];

    public function kth()
    {
        return $this->belongsTo(Kth::class, 'kth_id');
    }

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    public function details()
    {
        return $this->hasMany(KthAttendanceDetail::class, 'attendance_id');
    }

    /**
     * Menghitung ringkasan status kehadiran dari relasi details.
     *
     * @return array<string, int|bool>
     */
    public function computeSummary(): array
    {
        $details = $this->relationLoaded('details')
            ? $this->details
            : $this->details()->get();

        $hadir = $details->where('status_kehadiran', 'hadir')->count();
        $izin = $details->where('status_kehadiran', 'izin')->count();
        $sakit = $details->where('status_kehadiran', 'sakit')->count();
        $tidakHadir = $details->where('status_kehadiran', 'tidak_hadir')->count();
        $total = $details->count();
        $belum = max(0, $total - ($hadir + $izin + $sakit + $tidakHadir));

        return [
            'total_anggota' => $total,
            'hadir' => $hadir,
            'izin' => $izin,
            'sakit' => $sakit,
            'tidak_hadir' => $tidakHadir,
            'belum_diabsen' => $belum,
            'is_complete' => $total > 0 && $belum === 0,
        ];
    }
}
