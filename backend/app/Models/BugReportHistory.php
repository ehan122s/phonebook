<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class BugReportHistory extends Model
{
    protected $table = 'bug_report_history';

    public $timestamps = false;

    protected $fillable = [
        'bug_report_id',
        'from_status',
        'to_status',
        'action',
        'reason',
        'developer_id',
        'developer_name',
        'metadata',
        'created_at',
    ];

    protected $casts = [
        'metadata' => 'array',
        'created_at' => 'datetime',
    ];

    public function bugReport()
    {
        return $this->belongsTo(BugReport::class);
    }
}
