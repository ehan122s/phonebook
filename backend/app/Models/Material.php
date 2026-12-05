<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\URL;

class Material extends Model
{
    use HasFactory;

    protected $fillable = [
        'user_id',
        'category_id',
        'category_name',
        'title',
        'description',
        'file_path',
        'file_name',
        'file_type',
        'uploader_name',
        'uploader_role',
    ];

    protected $connection = 'db_materi';

    protected $appends = [
        'uploader',
        'download_url',
        'preview_url',
    ];

    /**
     * Relasi cross-database: users ada di database utama (mysql).
     * Laravel otomatis menggunakan connection dari model User.
     */
    public function user()
    {
        return $this->belongsTo(User::class);
    }

    /**
     * Relasi cross-database: categories ada di database utama (mysql).
     * Laravel otomatis menggunakan connection dari model Category.
     */
    public function category()
    {
        return $this->belongsTo(Category::class);
    }

    public function getUploaderAttribute(): string
    {
        if (!empty($this->uploader_name)) {
            return $this->uploader_name;
        }

        if ($this->user && !empty($this->user->name)) {
            return $this->user->name;
        }

        return 'Administrator Kehutanan';
    }

    public function getDownloadUrlAttribute(): string
    {
        if (is_string($this->file_path) && preg_match('/^https?:\/\//i', trim($this->file_path))) {
            return trim($this->file_path);
        }

        try {
            return URL::temporarySignedRoute('materials.download', now()->addHours(2), ['id' => $this->id]);
        } catch (\Throwable $e) {
            return '/api/materials/' . $this->id . '/download';
        }
    }

    public function getPreviewUrlAttribute(): string
    {
        if (is_string($this->file_path) && preg_match('/^https?:\/\//i', trim($this->file_path))) {
            return trim($this->file_path);
        }

        try {
            return URL::temporarySignedRoute('materials.preview', now()->addHours(2), ['id' => $this->id]);
        } catch (\Throwable $e) {
            return '/api/materials/' . $this->id . '/preview';
        }
    }
}
