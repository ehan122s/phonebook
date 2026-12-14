<?php

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

use App\Http\Controllers\Api\ReportController;
use App\Http\Controllers\Api\ReportFileController;
use App\Http\Controllers\Api\ReportPhotoController;
use App\Http\Controllers\Api\CategoryController;
use App\Http\Controllers\Api\MaterialController;
use App\Http\Controllers\Api\ScheduleController;
use App\Http\Controllers\Api\NotificationController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\UserController;
use App\Http\Controllers\Api\BugReportController;
use App\Http\Controllers\Api\DiscordInteractionController;
use App\Http\Controllers\Api\ReportTemplateController;
use App\Http\Controllers\Api\AppUpdateController;
use App\Http\Controllers\Api\AiAgentController;
use App\Http\Controllers\Api\KthController;
use App\Http\Controllers\Api\KthLegalitasController;
use App\Http\Controllers\Api\KthMemberController;
use App\Http\Controllers\Api\KthAttendanceController;

Route::get('/test', function () {
    return response()->json([
        'success' => true,
        'message' => 'API Phonebook berhasil terhubung',
    ]);
});

Route::get('/health', function () {
    $dbOk = false;
    $latencyMs = null;
    $start = microtime(true);
    try {
        \Illuminate\Support\Facades\DB::select('SELECT 1');
        $dbOk = true;
        $latencyMs = (int) round((microtime(true) - $start) * 1000);
    } catch (\Throwable $e) {
        $dbOk = false;
    }

    return response()->json([
        'success' => $dbOk,
        'status' => $dbOk ? 'ok' : 'degraded',
        'database' => $dbOk ? 'connected' : 'unavailable',
        'latency_ms' => $latencyMs,
        'timestamp' => now()->toIso8601String(),
    ], $dbOk ? 200 : 503);
});

/*
|--------------------------------------------------------------------------
| Report Templates (Supabase PostgreSQL Form Configuration & Fields)
|--------------------------------------------------------------------------
*/

Route::get('/report-templates', [ReportTemplateController::class, 'index']);
Route::get('/report-templates/{id}', [ReportTemplateController::class, 'show']);

Route::middleware('auth.api')->group(function () {
    Route::get('/admin/report-templates', [ReportTemplateController::class, 'index']);
    Route::post('/report-templates', [ReportTemplateController::class, 'store']);
    Route::put('/report-templates/{id}', [ReportTemplateController::class, 'update']);
    Route::post('/report-templates/{id}', [ReportTemplateController::class, 'update']);
    Route::delete('/report-templates/{id}', [ReportTemplateController::class, 'destroy']);
});

/*
|--------------------------------------------------------------------------
| Reports
|--------------------------------------------------------------------------
*/

Route::middleware('auth.api')->group(function () {

    Route::get('/reports', [ReportController::class, 'index']);
    Route::post('/reports', [ReportController::class, 'store']);
    Route::get('/reports/{id}', [ReportController::class, 'show'])->whereNumber('id');
    Route::put('/reports/{id}', [ReportController::class, 'update'])->whereNumber('id');
    Route::delete('/reports/{id}', [ReportController::class, 'destroy'])->whereNumber('id');

    Route::post('/reports/{reportId}/photos', [ReportPhotoController::class, 'store'])->whereNumber('reportId');
    Route::delete('/report-photos/{id}', [ReportPhotoController::class, 'destroy'])->whereNumber('id');

    Route::get('/reports/{reportId}/files', [ReportFileController::class, 'index'])->whereNumber('reportId');
    Route::post('/reports/{reportId}/files', [ReportFileController::class, 'store'])->whereNumber('reportId');
    Route::get('/report-files/{id}/download', [ReportFileController::class, 'download'])->whereNumber('id');
    Route::delete('/report-files/{id}', [ReportFileController::class, 'destroy'])->whereNumber('id');
});

// Penyajian foto lampiran laporan (wajib signature URL valid atau Bearer token pemilik/admin)
Route::get('/report-photos/{id}/file', [ReportPhotoController::class, 'file'])
    ->whereNumber('id')
    ->name('report-photos.file');
Route::get('/reports/{reportId}/photos/{photoId}/file', [ReportPhotoController::class, 'file'])
    ->whereNumber(['reportId', 'photoId']);


/*
|--------------------------------------------------------------------------
| Categories
|--------------------------------------------------------------------------
*/

Route::get('/categories', [CategoryController::class, 'index']);
Route::get('/categories/{id}', [CategoryController::class, 'show'])->whereNumber('id');
Route::middleware('auth.api')->group(function () {
    Route::post('/categories', [CategoryController::class, 'store']);
    Route::put('/categories/{id}', [CategoryController::class, 'update'])->whereNumber('id');
    Route::delete('/categories/{id}', [CategoryController::class, 'destroy'])->whereNumber('id');
});


/*
|--------------------------------------------------------------------------
| Materials (Materi Edukasi - Terlihat oleh Semua User Terautentikasi)
|--------------------------------------------------------------------------
*/

Route::get('/materials/{id}/preview', [MaterialController::class, 'preview'])
    ->whereNumber('id')
    ->name('materials.preview');
Route::get('/materials/{id}/download', [MaterialController::class, 'download'])
    ->whereNumber('id')
    ->name('materials.download');

Route::middleware('auth.api')->group(function () {
    Route::get('/materials', [MaterialController::class, 'index']);
    Route::get('/materials/{id}', [MaterialController::class, 'show'])->whereNumber('id');
    Route::post('/materials', [MaterialController::class, 'store']);
    Route::post('/materials/{id}', [MaterialController::class, 'update'])->whereNumber('id');
    Route::put('/materials/{id}', [MaterialController::class, 'update'])->whereNumber('id');
    Route::delete('/materials/{id}', [MaterialController::class, 'destroy'])->whereNumber('id');
});

/*
|--------------------------------------------------------------------------
| Schedules & WhatsApp Reminders
|--------------------------------------------------------------------------
*/

Route::middleware('auth.api')->group(function () {
    Route::post('/whatsapp/send-reminder', [ScheduleController::class, 'directSend'])->middleware('throttle:10,1');
    Route::get('/schedules', [ScheduleController::class, 'index']);
    Route::get('/schedules/{id}', [ScheduleController::class, 'show'])->whereNumber('id');
    Route::post('/schedules', [ScheduleController::class, 'store']);
    Route::put('/schedules/{id}', [ScheduleController::class, 'update'])->whereNumber('id');
    Route::patch('/schedules/{id}', [ScheduleController::class, 'update'])->whereNumber('id');
    Route::delete('/schedules/{id}', [ScheduleController::class, 'destroy'])->whereNumber('id');
    Route::post('/schedules/{id}/send-whatsapp', [ScheduleController::class, 'sendWhatsapp'])
        ->whereNumber('id')
        ->middleware('throttle:10,1');
});

/*
|--------------------------------------------------------------------------
| Notifications (Pengelolaan Notifikasi Pengguna)
|--------------------------------------------------------------------------
*/

Route::middleware('auth.api')->group(function () {
    Route::get('/notifications', [NotificationController::class, 'index']);
    Route::post('/notifications', [NotificationController::class, 'store']);
    Route::patch('/notifications/read-all', [NotificationController::class, 'markAllAsRead']);
    Route::patch('/notifications/{id}/read', [NotificationController::class, 'markAsRead'])->whereNumber('id');
    Route::delete('/notifications/clear-all', [NotificationController::class, 'destroyAll']);
    Route::delete('/notifications', [NotificationController::class, 'destroyAll']);
    Route::delete('/notifications/{id}', [NotificationController::class, 'destroy'])->whereNumber('id');
});

/*
|--------------------------------------------------------------------------
| Bug Reports / Laporan Masalah (Sistem Tiket & Discord Approval)
|--------------------------------------------------------------------------
*/

Route::middleware(['auth.api', 'throttle:30,1'])->group(function () {
    Route::post('/bug-reports', [BugReportController::class, 'store']);
    Route::get('/bug-reports', [BugReportController::class, 'index']);
    Route::get('/bug-reports/{id}', [BugReportController::class, 'show']);
    Route::post('/bug-reports/{id}/retry-discord', [BugReportController::class, 'retryDiscord']);
});

Route::middleware(['throttle:30,1'])->group(function () {
    Route::match(['GET', 'POST'], '/bug-reports/{id}/action', [DiscordInteractionController::class, 'triggerAction']);
    Route::match(['GET', 'POST'], '/tickets/{ticketCode}/action', [DiscordInteractionController::class, 'triggerAction']);
    Route::post('/discord/interactions', [DiscordInteractionController::class, 'handle']);
});

/*
|--------------------------------------------------------------------------
| App Updates (Sistem Pembaruan Aplikasi Phonebook)
|--------------------------------------------------------------------------
*/
Route::get('/app-update/latest', [AppUpdateController::class, 'latest']);
Route::get('/app-update/check', [AppUpdateController::class, 'check']);
Route::post('/app-update/check', [AppUpdateController::class, 'check']);
Route::middleware(['auth.api', 'throttle:120,1'])->group(function () {
    Route::get('/app-update/history', [AppUpdateController::class, 'history']);
    Route::post('/app-update', [AppUpdateController::class, 'store']);
    Route::post('/app-update/{id}/publish', [AppUpdateController::class, 'publish'])->whereNumber('id');
    Route::post('/app-update/{id}/unpublish', [AppUpdateController::class, 'unpublish'])->whereNumber('id');
    Route::delete('/app-update/{id}', [AppUpdateController::class, 'destroy'])->whereNumber('id');
    Route::post('/discord/send-update-panel', function (Request $request) {
        $user = $request->user();
        if (!$user || strtolower(trim((string) ($user->role ?? ''))) !== 'admin') {
            return response()->json([
                'success' => false,
                'message' => 'Akses ditolak. Fitur ini khusus untuk Administrator.',
            ], 403);
        }

        $res = \App\Services\DiscordAppUpdateService::sendControlPanelToChannel();
        return response()->json($res, $res['success'] ? 200 : 500);
    });
});

/*
|--------------------------------------------------------------------------
| Users (Manajemen Pengguna - Database User)
|--------------------------------------------------------------------------
*/
Route::middleware(['auth.api', 'throttle:120,1'])->group(function () {
    Route::get('/users', [UserController::class, 'index']);
    Route::post('/users', [UserController::class, 'store']);
    Route::put('/users/{id}', [UserController::class, 'update'])->whereNumber('id');
    Route::delete('/users/{id}', [UserController::class, 'destroy'])->whereNumber('id');
    Route::get('/admin/monitoring', [UserController::class, 'monitoring']);
});

/*
|--------------------------------------------------------------------------
| Authentication
|--------------------------------------------------------------------------
*/

Route::post('/register', [AuthController::class, 'register'])->middleware('throttle:10,1');
Route::post('/email/verify-code', [AuthController::class, 'verifyEmailCode'])->middleware('throttle:10,1');
Route::post('/email/resend-code', [AuthController::class, 'resendVerificationCode'])->middleware('throttle:6,1');
Route::post('/login', [AuthController::class, 'login'])->middleware('throttle:10,1');
Route::post('/auth/google', [AuthController::class, 'googleAuth'])->middleware('throttle:10,1');

Route::middleware('auth.api')->group(function () {
    Route::get('/user', [AuthController::class, 'user']);
    Route::post('/user/profile', [AuthController::class, 'updateProfile']);
    Route::post('/user/change-password', [AuthController::class, 'changePassword']);
    Route::post('/logout', [AuthController::class, 'logout']);
});

/*
|--------------------------------------------------------------------------
| AI Agent (Groq API Assistant)
|--------------------------------------------------------------------------
*/
Route::middleware(['auth.api', 'throttle:60,1'])->group(function () {
    Route::get('/ai/usage', [AiAgentController::class, 'usage']);
});

Route::middleware(['auth.api', 'throttle:20,1'])->group(function () {
    Route::post('/ai/chat', [AiAgentController::class, 'chat']);
});

/*
|--------------------------------------------------------------------------
| Kelompok Tani Hutan (KTH) & Scan Dokumen Legalitas
|--------------------------------------------------------------------------
*/
Route::middleware(['auth.api', 'throttle:120,1'])->group(function () {
    Route::get('/kths', [KthController::class, 'index']);
    Route::post('/kths', [KthController::class, 'store']);
    Route::get('/kths/{id}', [KthController::class, 'show'])->whereNumber('id');
    Route::put('/kths/{id}', [KthController::class, 'update'])->whereNumber('id');
    Route::delete('/kths/{id}', [KthController::class, 'destroy'])->whereNumber('id');

    Route::get('/kths/{kthId}/legalitas', [KthLegalitasController::class, 'index'])->whereNumber('kthId');
    Route::post('/kths/{kthId}/legalitas', [KthLegalitasController::class, 'store'])->whereNumber('kthId');
    Route::get('/kth-legalitas/{id}', [KthLegalitasController::class, 'show'])->whereNumber('id');
    Route::put('/kth-legalitas/{id}', [KthLegalitasController::class, 'update'])->whereNumber('id');
    Route::post('/kth-legalitas/{id}/replace-file', [KthLegalitasController::class, 'replaceFile'])->whereNumber('id');
    Route::get('/kth-legalitas/{id}/download', [KthLegalitasController::class, 'download'])->whereNumber('id');
    Route::delete('/kth-legalitas/{id}', [KthLegalitasController::class, 'destroy'])->whereNumber('id');

    Route::get('/kths/{kthId}/members', [KthMemberController::class, 'index'])->whereNumber('kthId');
    Route::post('/kths/{kthId}/members', [KthMemberController::class, 'store'])->whereNumber('kthId');
    Route::put('/kth-members/{id}', [KthMemberController::class, 'update'])->whereNumber('id');
    Route::delete('/kth-members/{id}', [KthMemberController::class, 'destroy'])->whereNumber('id');

    Route::get('/kths/{kthId}/attendances', [KthAttendanceController::class, 'index'])->whereNumber('kthId');
    Route::post('/kths/{kthId}/attendances', [KthAttendanceController::class, 'store'])->whereNumber('kthId');
    Route::get('/kth-attendances/{id}', [KthAttendanceController::class, 'show'])->whereNumber('id');
    Route::put('/kth-attendances/{id}', [KthAttendanceController::class, 'update'])->whereNumber('id');
    Route::delete('/kth-attendances/{id}', [KthAttendanceController::class, 'destroy'])->whereNumber('id');
});