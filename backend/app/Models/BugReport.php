<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class BugReport extends Model
{
    protected $fillable = [
        'ticket_code',
        'ticket_number',
        'user_id',
        'reporter_name',
        'reporter_email',
        'reporter_phone',
        'whatsapp',
        'category',
        'feature_page',
        'priority',
        'title',
        'description',
        'steps_to_reproduce',
        'rejection_reason',
        'resolution_reason',
        'developer_reason',
        'handled_by',
        'developer_id',
        'app_version',
        'platform',
        'device_info',
        'screenshot_url',
        'screenshot_path',
        'discord_sent',
        'discord_error',
        'discord_message_id',
        'discord_channel_id',
        'status',
        'approved_at',
        'accepted_at',
        'in_progress_at',
        'rejected_at',
        'resolved_at',
        'wa_sent',
        'wa_status',
        'whatsapp_delivery_status',
        'wa_history',
    ];

    protected $casts = [
        'discord_sent' => 'boolean',
        'wa_sent' => 'boolean',
        'wa_history' => 'array',
        'approved_at' => 'datetime',
        'accepted_at' => 'datetime',
        'in_progress_at' => 'datetime',
        'rejected_at' => 'datetime',
        'resolved_at' => 'datetime',
    ];

    protected static function booted()
    {
        static::saving(function ($model) {
            if (empty($model->ticket_number) && !empty($model->ticket_code)) {
                $model->ticket_number = $model->ticket_code;
            } elseif (empty($model->ticket_code) && !empty($model->ticket_number)) {
                $model->ticket_code = $model->ticket_number;
            }
            if (empty($model->whatsapp) && !empty($model->reporter_phone)) {
                $model->whatsapp = $model->reporter_phone;
            } elseif (empty($model->reporter_phone) && !empty($model->whatsapp)) {
                $model->reporter_phone = $model->whatsapp;
            }
            if (empty($model->accepted_at) && !empty($model->approved_at)) {
                $model->accepted_at = $model->approved_at;
            } elseif (empty($model->approved_at) && !empty($model->accepted_at)) {
                $model->approved_at = $model->accepted_at;
            }
            if (empty($model->whatsapp_delivery_status) && !empty($model->wa_status)) {
                $model->whatsapp_delivery_status = $model->wa_status;
            } elseif (empty($model->wa_status) && !empty($model->whatsapp_delivery_status)) {
                $model->wa_status = $model->whatsapp_delivery_status;
            }
        });
    }

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    public function histories()
    {
        return $this->hasMany(BugReportHistory::class)
            ->orderBy('created_at', 'asc')
            ->orderBy('id', 'asc');
    }

    /**
     * Generate unique ticket code with format BUG-YYYY-00001.
     */
    public static function generateTicketCode(): string
    {
        $year = date('Y');
        $prefix = "BUG-{$year}-";

        $latest = self::where('ticket_code', 'LIKE', "{$prefix}%")
            ->orderBy('id', 'desc')
            ->first();

        $nextSeq = 1;
        if ($latest && preg_match('/BUG-\d{4}-(\d+)/', $latest->ticket_code, $matches)) {
            $nextSeq = ((int) $matches[1]) + 1;
        }

        // Hindari tabrakan kode tiket saat permintaan bersamaan
        do {
            $candidate = sprintf('%s%05d', $prefix, $nextSeq);
            $exists = self::where('ticket_code', $candidate)->exists();
            $nextSeq++;
        } while ($exists);

        return $candidate;
    }
}
