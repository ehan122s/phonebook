<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class KthMember extends Model
{
    use HasFactory;

    protected $table = 'kth_members';

    protected $fillable = [
        'kth_id',
        'user_id',
        'nama_lengkap',
        'nomor_anggota',
        'jabatan',
        'no_telepon',
        'alamat',
        'is_active',
    ];

    protected $casts = [
        'kth_id' => 'integer',
        'user_id' => 'integer',
        'is_active' => 'boolean',
    ];

    public function kth()
    {
        return $this->belongsTo(Kth::class, 'kth_id');
    }

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    public function attendanceDetails()
    {
        return $this->hasMany(KthAttendanceDetail::class, 'member_id');
    }
}
