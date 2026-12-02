<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class KthAttendanceDetail extends Model
{
    use HasFactory;

    protected $table = 'kth_attendance_details';

    protected $fillable = [
        'attendance_id',
        'member_id',
        'member_name',
        'member_nomor',
        'member_jabatan',
        'status_kehadiran',
        'catatan',
    ];

    protected $casts = [
        'attendance_id' => 'integer',
        'member_id' => 'integer',
    ];

    public function attendance()
    {
        return $this->belongsTo(KthAttendance::class, 'attendance_id');
    }

    public function member()
    {
        return $this->belongsTo(KthMember::class, 'member_id');
    }
}
