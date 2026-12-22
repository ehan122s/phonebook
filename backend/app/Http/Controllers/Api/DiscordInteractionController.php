<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AppUpdate;
use App\Models\BugReport;
use App\Models\BugReportHistory;
use App\Services\DiscordAppUpdateService;
use App\Services\DiscordTicketService;
use App\Services\TicketNotificationService;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schema;

class DiscordInteractionController extends Controller
{
    /**
     * Pencarian aman entitas BugReport yang kompatibel dengan PostgreSQL:
     * Menghindari cast string non-numerik langsung ke kolom bigint id.
     */
    public static function findTicket($idOrCode, bool $lock = false): ?BugReport
    {
        $query = BugReport::query();
        if ($lock) {
            $query->lockForUpdate();
        }

        if (is_numeric($idOrCode)) {
            $ticket = (clone $query)->find((int) $idOrCode);
            if ($ticket) return $ticket;
        }

        return (clone $query)->where('ticket_code', $idOrCode)
            ->orWhere('ticket_number', $idOrCode)
            ->first();
    }

    /**
     * Endpoint utama untuk menerima payload Discord Interactions API.
     * Menerima PING, Komponen Tombol (ACC, TOLAK, SELESAI), dan Modal Submit Penolakan.
     */
    public function handle(Request $request)
    {
        // 1. Verifikasi Signature Ed25519
        if (!DiscordTicketService::verifySignature($request)) {
            Log::warning('Discord Interaction: Signature verification failed.');
            return response()->json(['error' => 'Invalid request signature'], 401);
        }

        $payload = $request->json()->all() ?: $request->all();
        $type = (int) ($payload['type'] ?? 0);

        // TYPE 1: Discord PING (Health check dari Discord Developer Portal)
        if ($type === 1) {
            return response()->json(['type' => 1]);
        }

        // Identifikasi Pengguna / Developer Discord (bisa di payload.user atau payload.member.user)
        $user = $payload['user'] ?? ($payload['member']['user'] ?? []);
        $member = $payload['member'] ?? [];
        $memberRoles = is_array($member['roles'] ?? null) ? $member['roles'] : [];
        $devId = (string) ($user['id'] ?? ($member['user']['id'] ?? ''));
        $devUsername = $user['global_name'] ?? ($user['username'] ?? ($member['nick'] ?? 'Developer'));
        $devTag = "@{$devUsername} ({$devId})";

        // Periksa izin Role Developer berdasarkan Discord Role ID
        if (!DiscordTicketService::isDeveloperAuthorized($devId, $memberRoles)) {
            Log::warning("DiscordInteraction [UNAUTHORIZED]: User {$devTag} tanpa role Developer mencoba interaksi.");
            return response()->json([
                'type' => 4, // CHANNEL_MESSAGE_WITH_SOURCE
                'data' => [
                    'content' => '⚠️ Akses ditolak. Hanya anggota dengan Role Developer yang dapat mengelola laporan bug.',
                    'flags' => 64, // EPHEMERAL
                ],
            ]);
        }

        // TYPE 2: APPLICATION_COMMAND (Slash command: /update, /app-update, /update-app, /publish-update)
        if ($type === 2) {
            $commandName = strtolower($payload['data']['name'] ?? '');
            if (in_array($commandName, ['update', 'app-update', 'update-app', 'publish-update', 'update-aplikasi'])) {
                return response()->json(DiscordAppUpdateService::buildUpdateModal());
            }

            if (in_array($commandName, ['panel-update', 'update-panel'])) {
                $res = DiscordAppUpdateService::sendControlPanelToChannel();
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => $res['success'] ? '✅ Panel kontrol pembaruan aplikasi telah dikirim ke channel.' : '❌ Gagal: ' . $res['message'],
                        'flags' => 64,
                    ],
                ]);
            }
        }

        // TYPE 3: MESSAGE_COMPONENT (Klik Tombol Terima, Tolak, Sedang Dikerjakan, Selesai, atau Tombol Update)
        if ($type === 3) {
            $customId = $payload['data']['custom_id'] ?? '';
            return $this->handleComponentInteraction($customId, $devTag, $devId);
        }

        // TYPE 5: MODAL_SUBMIT (Submit Reason Developer atau Pengumuman Update)
        if ($type === 5) {
            $customId = $payload['data']['custom_id'] ?? '';
            return $this->handleModalSubmitInteraction($customId, $payload['data'] ?? [], $devTag, $devId);
        }

        return response()->json([
            'type' => 4,
            'data' => [
                'content' => 'Interaction type tidak dikenali.',
                'flags' => 64,
            ],
        ]);
    }

    /**
     * Menangani interaksi klik tombol Discord (Terima, Tolak, Sedang Dikerjakan, Selesaikan).
     * Setiap tombol membuka Discord Modal yang mewajibkan developer mengisi reason.
     */
    private function handleComponentInteraction(string $customId, string $devTag, string $devId = '')
    {
        // 1. TERIMA LAPORAN -> Buka Modal dengan Reason Wajib
        if (str_starts_with($customId, 'ticket_acc_')) {
            $ticketId = substr($customId, strlen('ticket_acc_'));

            return response()->json([
                'type' => 9, // MODAL
                'data' => [
                    'custom_id' => "modal_acc_{$ticketId}",
                    'title' => 'Terima Laporan Bug',
                    'components' => [
                        [
                            'type' => 1,
                            'components' => [
                                [
                                    'type' => 4,
                                    'custom_id' => 'accept_reason',
                                    'label' => 'Reason (Alasan Menerima Laporan):',
                                    'style' => 2,
                                    'min_length' => 5,
                                    'max_length' => 1000,
                                    'required' => true,
                                    'placeholder' => 'Contoh: Laporan valid, bug berhasil ditemukan dan akan segera diperbaiki.',
                                ],
                            ],
                        ],
                    ],
                ],
            ]);
        }

        // 2. SEDANG DIKERJAKAN -> Buka Modal dengan Reason Wajib
        if (str_starts_with($customId, 'ticket_progress_')) {
            $ticketId = substr($customId, strlen('ticket_progress_'));

            return response()->json([
                'type' => 9, // MODAL
                'data' => [
                    'custom_id' => "modal_progress_{$ticketId}",
                    'title' => 'Proses Perbaikan Bug',
                    'components' => [
                        [
                            'type' => 1,
                            'components' => [
                                [
                                    'type' => 4,
                                    'custom_id' => 'progress_reason',
                                    'label' => 'Catatan Pengerjaan (Wajib):',
                                    'style' => 2,
                                    'min_length' => 5,
                                    'max_length' => 1000,
                                    'required' => true,
                                    'placeholder' => 'Contoh: Sedang memperbaiki proses penyimpanan kontak.',
                                ],
                            ],
                        ],
                    ],
                ],
            ]);
        }

        // 3. TOLAK LAPORAN -> Buka Modal dengan Reason Wajib
        if (str_starts_with($customId, 'ticket_tolak_')) {
            $ticketId = substr($customId, strlen('ticket_tolak_'));

            return response()->json([
                'type' => 9, // MODAL
                'data' => [
                    'custom_id' => "modal_tolak_{$ticketId}",
                    'title' => 'Tolak Laporan Bug',
                    'components' => [
                        [
                            'type' => 1,
                            'components' => [
                                [
                                    'type' => 4,
                                    'custom_id' => 'rejection_reason',
                                    'label' => 'Reason (Alasan Penolakan Wajib):',
                                    'style' => 2,
                                    'min_length' => 5,
                                    'max_length' => 1000,
                                    'required' => true,
                                    'placeholder' => 'Contoh: Masalah tidak dapat direproduksi. Mohon kirim langkah yang lebih lengkap.',
                                ],
                            ],
                        ],
                    ],
                ],
            ]);
        }

        // 4. SELESAIKAN LAPORAN -> Buka Modal dengan Catatan Penyelesaian Wajib
        if (str_starts_with($customId, 'ticket_selesai_')) {
            $ticketId = substr($customId, strlen('ticket_selesai_'));

            return response()->json([
                'type' => 9, // MODAL
                'data' => [
                    'custom_id' => "modal_selesai_{$ticketId}",
                    'title' => 'Catatan Penyelesaian Bug',
                    'components' => [
                        [
                            'type' => 1,
                            'components' => [
                                [
                                    'type' => 4,
                                    'custom_id' => 'resolution_reason',
                                    'label' => 'Catatan Penyelesaian (Hasil Perbaikan):',
                                    'style' => 2,
                                    'min_length' => 5,
                                    'max_length' => 1000,
                                    'required' => true,
                                    'placeholder' => 'Contoh: Bug berhasil diperbaiki pada versi aplikasi terbaru.',
                                ],
                            ],
                        ],
                    ],
                ],
            ]);
        }

        // 4. BUKA MODAL FORM PENGUMUMAN UPDATE APLIKASI (0ms)
        if ($customId === 'btn_app_update_open') {
            return response()->json(DiscordAppUpdateService::buildUpdateModal());
        }

        // 5. PUBLIKASIKAN UPDATE APLIKASI
        if (str_starts_with($customId, 'app_update_publish_')) {
            $updateId = substr($customId, strlen('app_update_publish_'));
            $update = AppUpdate::find($updateId);

            if (!$update) {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Draft pembaruan aplikasi tidak ditemukan atau telah dihapus.',
                        'flags' => 64,
                    ],
                ]);
            }

            $update->is_published = true;
            $update->published_at = Carbon::now('Asia/Jakarta');
            $update->save();

            // Siarkan ke channel khusus update (1572971111266910289)
            DiscordAppUpdateService::broadcastPublishedUpdate($update, $devTag);

            Log::info("AppUpdate [PUBLISHED]: Versi {$update->version} dipublikasikan oleh {$devTag}");

            return response()->json([
                'type' => 7, // UPDATE_MESSAGE
                'data' => [
                    'embeds' => [DiscordAppUpdateService::buildPublishedEmbed($update, $devTag)],
                    'components' => DiscordAppUpdateService::buildPublishedComponents($update),
                ],
            ]);
        }

        // 6. BATALKAN PENGUMUMAN UPDATE APLIKASI
        if (str_starts_with($customId, 'app_update_cancel_')) {
            $updateId = substr($customId, strlen('app_update_cancel_'));
            $update = AppUpdate::find($updateId);

            if ($update) {
                $canceledUpdate = clone $update;
                $update->delete();
                return response()->json([
                    'type' => 7, // UPDATE_MESSAGE
                    'data' => [
                        'embeds' => [DiscordAppUpdateService::buildCanceledEmbed($canceledUpdate, $devTag)],
                        'components' => [],
                    ],
                ]);
            }

            return response()->json([
                'type' => 4,
                'data' => [
                    'content' => 'ℹ️ Draft pengumuman update sudah dibatalkan sebelumnya.',
                    'flags' => 64,
                ],
            ]);
        }

        return response()->json([
            'type' => 4,
            'data' => [
                'content' => 'Tombol tidak dikenali.',
                'flags' => 64,
            ],
        ]);
    }

    private function extractModalField(array $data, string $fieldId): string
    {
        foreach ($data['components'] ?? [] as $row) {
            foreach ($row['components'] ?? [] as $field) {
                if (($field['custom_id'] ?? '') === $fieldId) {
                    return trim((string) ($field['value'] ?? ''));
                }
            }
        }
        return '';
    }

    /**
     * Menangani modal submit reason developer (Terima, Sedang Dikerjakan, Tolak, Selesai) dan update aplikasi.
     */
    private function handleModalSubmitInteraction(string $customId, array $data, string $devTag, string $devId = '')
    {
        if (str_starts_with($customId, 'modal_acc_')) {
            $ticketId = substr($customId, strlen('modal_acc_'));
            $reason = $this->extractModalField($data, 'accept_reason');
            if ($reason === '') {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Reason penerimaan laporan wajib diisi.',
                        'flags' => 64,
                    ],
                ]);
            }
            return $this->processTicketAction($ticketId, 'acc', $reason, $devTag, $devId);
        }

        if (str_starts_with($customId, 'modal_progress_')) {
            $ticketId = substr($customId, strlen('modal_progress_'));
            $reason = $this->extractModalField($data, 'progress_reason');
            if ($reason === '') {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Catatan pengerjaan wajib diisi.',
                        'flags' => 64,
                    ],
                ]);
            }
            return $this->processTicketAction($ticketId, 'progress', $reason, $devTag, $devId);
        }

        if (str_starts_with($customId, 'modal_tolak_')) {
            $ticketId = substr($customId, strlen('modal_tolak_'));
            $reason = $this->extractModalField($data, 'rejection_reason');
            if ($reason === '') {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Alasan penolakan wajib diisi.',
                        'flags' => 64,
                    ],
                ]);
            }
            return $this->processTicketAction($ticketId, 'tolak', $reason, $devTag, $devId);
        }

        if (str_starts_with($customId, 'modal_selesai_')) {
            $ticketId = substr($customId, strlen('modal_selesai_'));
            $reason = $this->extractModalField($data, 'resolution_reason');
            if ($reason === '') {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Catatan penyelesaian wajib diisi.',
                        'flags' => 64,
                    ],
                ]);
            }
            return $this->processTicketAction($ticketId, 'selesai', $reason, $devTag, $devId);
        }

        // 3. SUBMIT PENGUMUMAN UPDATE APLIKASI
        if ($customId === 'modal_app_update') {
            $version = '';
            $title = '';
            $description = '';
            $apkUrl = '';
            $type = 'optional';

            foreach ($data['components'] ?? [] as $row) {
                foreach ($row['components'] ?? [] as $field) {
                    $cId = $field['custom_id'] ?? '';
                    $val = trim($field['value'] ?? '');
                    if ($cId === 'update_version') $version = $val;
                    elseif ($cId === 'update_title') $title = $val;
                    elseif ($cId === 'update_description') $description = $val;
                    elseif ($cId === 'update_apk_url') $apkUrl = $val;
                    elseif ($cId === 'update_type') $type = strtolower($val) === 'mandatory' ? 'mandatory' : 'optional';
                }
            }

            // Validasi format versi semver
            if (!preg_match('/^[0-9]+(\.[0-9]+)*(\+[0-9]+)?$/', $version)) {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Format versi tidak valid! Gunakan format semantic versioning seperti `1.2.0`.',
                        'flags' => 64,
                    ],
                ]);
            }

            // Validasi APK URL wajib HTTPS
            if (!filter_var($apkUrl, FILTER_VALIDATE_URL) || !str_starts_with(strtolower($apkUrl), 'https://')) {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Link download APK harus berupa URL valid dengan protokol aman HTTPS (`https://...`).',
                        'flags' => 64,
                    ],
                ]);
            }

            if (empty($title) || empty($description)) {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => '⚠️ Judul pembaruan dan deskripsi / catatan perubahan wajib diisi.',
                        'flags' => 64,
                    ],
                ]);
            }

            // Simpan data draft pembaruan ke PostgreSQL Supabase
            $update = AppUpdate::create([
                'version' => $version,
                'title' => $title,
                'description' => $description,
                'apk_url' => $apkUrl,
                'type' => $type,
                'is_published' => false,
                'discord_user_id' => $devTag,
                'discord_user_name' => $devTag,
            ]);

            return response()->json([
                'type' => 4, // CHANNEL_MESSAGE_WITH_SOURCE
                'data' => [
                    'embeds' => [DiscordAppUpdateService::buildDraftEmbed($update, $devTag)],
                    'components' => DiscordAppUpdateService::buildDraftComponents($update->id),
                ],
            ]);
        }

        return response()->json([
            'type' => 4,
            'data' => ['content' => 'Modal submit tidak dikenali.', 'flags' => 64],
        ]);
    }

    /**
     * Memproses perubahan status tiket secara atomik (DB::transaction + lockForUpdate),
     * mencatat riwayat status, audit log, memperbarui embed Discord, dan mengirim notifikasi ke pelapor.
     */
    public function processTicketAction($ticketId, string $action, ?string $reason = null, ?string $developerName = null, ?string $developerId = null)
    {
        $startedAt = microtime(true);
        $devTag = $developerName ?: 'Developer Phonebook';
        $devId = trim((string) ($developerId ?? ''));
        $cleanReason = trim((string) ($reason ?? ''));

        $txResult = DB::transaction(function () use ($ticketId, $action, $cleanReason, $devTag, $devId) {
            $ticket = self::findTicket($ticketId, true);
            if (!$ticket) {
                return ['error' => 'not_found'];
            }

            $prevStatus = (string) ($ticket->status ?: 'PENDING');
            $statusUpper = strtoupper($prevStatus);
            $now = Carbon::now('Asia/Jakarta');

            // Cegah developer lain mengambil laporan yang sudah ditangani secara aktif
            if (
                $devId !== '' &&
                !empty($ticket->developer_id) &&
                trim((string) $ticket->developer_id) !== $devId &&
                in_array($statusUpper, ['DITERIMA', 'SEDANG DIKERJAKAN', 'SEDANG DIPROSES'], true)
            ) {
                return [
                    'error' => 'locked_by_other',
                    'handled_by' => $ticket->handled_by ?: $ticket->developer_id,
                    'ticket' => $ticket,
                ];
            }

            if (in_array($statusUpper, ['DITOLAK', 'SELESAI'], true)) {
                return [
                    'error' => 'already_closed',
                    'ticket' => $ticket,
                ];
            }

            $newStatus = match ($action) {
                'acc' => 'DITERIMA',
                'progress' => 'SEDANG DIKERJAKAN',
                'tolak' => 'DITOLAK',
                'selesai' => 'SELESAI',
                default => null,
            };

            if ($newStatus === null) {
                return ['error' => 'unknown_action', 'ticket' => $ticket];
            }

            if ($statusUpper === $newStatus) {
                return ['error' => 'duplicate_status', 'ticket' => $ticket];
            }

            $ticket->status = $newStatus;
            $ticket->handled_by = $devTag;
            if ($devId !== '') {
                $ticket->developer_id = $devId;
            }
            $hasExtendedCols = Schema::hasColumn('bug_reports', 'developer_reason');
            if ($cleanReason !== '' && $hasExtendedCols) {
                $ticket->developer_reason = $cleanReason;
            }

            if ($action === 'acc') {
                $ticket->approved_at = $now;
                $ticket->accepted_at = $now;
            } elseif ($action === 'progress' && $hasExtendedCols) {
                $ticket->in_progress_at = $now;
            } elseif ($action === 'tolak') {
                $ticket->rejection_reason = $cleanReason ?: 'Laporan ditolak oleh developer.';
                if ($hasExtendedCols) {
                    $ticket->rejected_at = $now;
                }
            } elseif ($action === 'selesai') {
                $ticket->resolution_reason = $cleanReason ?: 'Bug berhasil diperbaiki.';
                $ticket->resolved_at = $now;
            }

            $ticket->save();

            if (Schema::hasTable('bug_report_history')) {
                BugReportHistory::create([
                    'bug_report_id' => $ticket->id,
                    'from_status' => $prevStatus,
                    'to_status' => $newStatus,
                    'action' => $action,
                    'reason' => $cleanReason !== '' ? $cleanReason : ($ticket->developer_reason ?? null),
                    'developer_id' => $devId !== '' ? $devId : ($ticket->developer_id ?: null),
                    'developer_name' => $devTag,
                    'created_at' => $now,
                ]);
                $ticket->load('histories');
            }

            Log::info("BugReport [AUDIT]: Tiket #{$ticket->ticket_code} diubah {$prevStatus} -> {$newStatus} oleh {$devTag}");

            return ['ticket' => $ticket];
        });

        if (!empty($txResult['error'])) {
            $err = $txResult['error'];
            if ($err === 'not_found') {
                return response()->json([
                    'type' => 4,
                    'data' => [
                        'content' => "⚠️ Tiket laporan ID {$ticketId} tidak ditemukan di sistem database.",
                        'flags' => 64,
                    ],
                ], 404);
            }
            $t = $txResult['ticket'] ?? null;
            $code = $t?->ticket_code ?? $ticketId;
            $msg = match ($err) {
                'locked_by_other' => "⚠️ Tiket {$code} sedang ditangani oleh {$txResult['handled_by']}.",
                'already_closed' => "ℹ️ Tiket {$code} sudah ditutup dengan status {$t?->status}.",
                'duplicate_status' => "ℹ️ Tiket {$code} sudah berstatus {$t?->status}.",
                default => 'Aksi tiket tidak dikenali.',
            };
            return response()->json([
                'type' => 4,
                'data' => ['content' => $msg, 'flags' => 64],
            ]);
        }

        /** @var BugReport $ticket */
        $ticket = $txResult['ticket'];

        TicketNotificationService::createAppNotification($ticket, $action, $cleanReason ?: null);

        // Hanya kirim WhatsApp jika pelapor punya nomor WA dan waktu eksekusi masih di bawah 1.6 detik
        // agar Discord Interaction tidak melewati batas timeout 3 detik.
        $elapsed = microtime(true) - $startedAt;
        if (!empty($ticket->reporter_phone) && $elapsed < 1.6) {
            TicketNotificationService::sendWhatsAppUpdate($ticket, $action, $cleanReason ?: null);
        }

        return response()->json([
            'type' => 7, // UPDATE_MESSAGE
            'data' => [
                'embeds' => [DiscordTicketService::buildEmbed($ticket)],
                'components' => DiscordTicketService::buildComponents($ticket),
            ],
        ]);
    }

    /**
     * Endpoint REST API untuk trigger aksi ACC, TOLAK, atau SELESAI
     * dengan otorisasi Admin atau HMAC signed link dari embed Discord.
     */
    public function triggerAction(Request $request, $id)
    {
        $ticket = self::findTicket($id);

        if (!$ticket) {
            if ($request->wantsJson()) {
                return response()->json([
                    'success' => false,
                    'message' => 'Tiket laporan tidak ditemukan.',
                ], 404);
            }
            return response('<h2>⚠️ Tiket laporan tidak ditemukan.</h2>', 404, ['Content-Type' => 'text/html; charset=UTF-8']);
        }

        $ticketCode = (string) ($ticket->ticket_code ?: ($ticket->ticket_number ?: "PB-2026-{$ticket->id}"));
        $exp = (int) ($request->input('exp') ?? $request->query('exp') ?? 0);
        $sig = (string) ($request->input('sig') ?? $request->query('sig') ?? '');

        $authUser = \App\Http\Middleware\SupabaseOrSanctumAuth::resolveUserFromRequest($request);
        $isAdmin = $authUser && strtolower(trim((string) ($authUser->role ?? ''))) === 'admin';
        $hasValidSig = DiscordTicketService::verifyActionSignature($ticketCode, $exp, $sig)
            || DiscordTicketService::verifyActionSignature((string) $id, $exp, $sig);

        if (!$isAdmin && !$hasValidSig) {
            if ($request->wantsJson() || $request->expectsJson()) {
                return response()->json([
                    'success' => false,
                    'message' => 'Tanda tangan aksi tiket tidak valid atau sudah kedaluwarsa.',
                ], 403);
            }
            return response(
                '<h2>⛔ Tautan aksi tiket tidak valid atau sudah kedaluwarsa.</h2>',
                403,
                ['Content-Type' => 'text/html; charset=UTF-8']
            );
        }

        $action = strtolower(trim((string) ($request->input('action') ?: ($request->query('action') ?: 'acc'))));
        if (!in_array($action, ['acc', 'tolak', 'selesai'], true)) {
            return response()->json([
                'success' => false,
                'message' => 'Aksi tiket tidak valid.',
            ], 422);
        }

        $reason = trim((string) ($request->input('reason') ?: $request->query('reason') ?: ''));
        $dev = trim((string) ($request->input('developer') ?: ($request->query('developer') ?: ($isAdmin ? ($authUser->name ?? 'Administrator') : 'Tim Developer Phonebook'))));

        $esc = fn (?string $val) => htmlspecialchars((string) ($val ?? ''), ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
        $safeCode = $esc($ticketCode);
        $safeReporter = $esc($ticket->reporter_name);
        $safeTitle = $esc($ticket->title);
        $safeStatus = $esc($ticket->status);
        $safeExp = $esc((string) $exp);
        $safeSig = $esc($sig);

        // Jika dibuka dari browser via GET dan aksi adalah selesai tanpa reason, tampilkan form input reason
        if ($request->isMethod('GET') && !$request->wantsJson()) {
            if ($action === 'selesai' && $reason === '') {
                $html = <<<HTML
<!DOCTYPE html>
<html lang="id">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Selesaikan Tiket {$safeCode}</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #F0F5F1; margin: 0; padding: 24px; display: flex; justify-content: center; align-items: center; min-height: 100vh; }
        .card { background: #fff; border-radius: 16px; padding: 28px; max-width: 480px; width: 100%; box-shadow: 0 4px 20px rgba(0,0,0,0.08); border-top: 6px solid #245C3A; }
        h2 { color: #245C3A; margin-top: 0; font-size: 20px; }
        .info { background: #EBF3ED; padding: 12px 16px; border-radius: 8px; margin-bottom: 20px; font-size: 14px; color: #1E2923; }
        label { display: block; font-weight: 600; font-size: 13px; color: #2D3748; margin-bottom: 8px; }
        textarea { width: 100%; box-sizing: border-box; padding: 12px; border: 1px solid #CBD5E0; border-radius: 8px; font-size: 14px; min-height: 100px; resize: vertical; }
        button { background: #245C3A; color: #fff; border: none; padding: 12px 20px; border-radius: 8px; font-size: 15px; font-weight: 600; width: 100%; margin-top: 18px; cursor: pointer; transition: background 0.2s; }
        button:hover { background: #1B452B; }
    </style>
</head>
<body>
    <div class="card">
        <h2>Selesaikan Tiket #{$safeCode}</h2>
        <div class="info">
            <strong>Pelapor:</strong> {$safeReporter}<br>
            <strong>Judul:</strong> {$safeTitle}<br>
            <strong>Status Saat Ini:</strong> {$safeStatus}
        </div>
        <form method="POST">
            <input type="hidden" name="action" value="selesai">
            <input type="hidden" name="exp" value="{$safeExp}">
            <input type="hidden" name="sig" value="{$safeSig}">
            <label for="reason">Alasan / Penjelasan Penyelesaian (Wajib):</label>
            <textarea name="reason" id="reason" required minlength="5" placeholder="Contoh: Masalah gagal mengunduh laporan telah diperbaiki. Silakan perbarui aplikasi dan coba kembali."></textarea>
            <button type="submit">✅ Simpan & Selesaikan Tiket</button>
        </form>
    </div>
</body>
</html>
HTML;
                return response($html, 200, ['Content-Type' => 'text/html; charset=UTF-8']);
            }
        }

        $statusUpper = strtoupper((string) ($ticket->status ?? ''));
        if (in_array($statusUpper, ['SELESAI', 'DITOLAK', 'RESOLVED', 'REJECTED'], true)) {
            return response()->json([
                'success' => false,
                'message' => "Tiket {$ticketCode} sudah ditutup dengan status {$ticket->status}.",
            ], 409);
        }

        if (in_array($action, ['tolak', 'selesai'], true) && mb_strlen($reason) < 5) {
            return response()->json([
                'success' => false,
                'message' => 'Alasan penolakan/penyelesaian wajib diisi minimal 5 karakter.',
            ], 422);
        }

        if ($action === 'acc') {
            if ($statusUpper === 'DITERIMA') {
                return response()->json([
                    'success' => false,
                    'message' => "Tiket {$ticketCode} sudah berstatus DITERIMA.",
                ], 409);
            }
            $ticket->status = 'DITERIMA';
            $ticket->handled_by = $dev;
            $ticket->approved_at = Carbon::now('Asia/Jakarta');
            $ticket->accepted_at = Carbon::now('Asia/Jakarta');
            $ticket->save();
            TicketNotificationService::createAppNotification($ticket, 'acc');
        } elseif ($action === 'tolak') {
            $ticket->status = 'DITOLAK';
            $ticket->handled_by = $dev;
            $ticket->rejection_reason = $reason;
            $ticket->save();
            TicketNotificationService::createAppNotification($ticket, 'tolak', $reason);
        } elseif ($action === 'selesai') {
            $ticket->status = 'SELESAI';
            $ticket->handled_by = $dev;
            $ticket->resolution_reason = $reason;
            $ticket->resolved_at = Carbon::now('Asia/Jakarta');
            $ticket->save();
            TicketNotificationService::createAppNotification($ticket, 'selesai', $reason);
        }

        // Kirim WhatsApp notifikasi via Fonnte
        $waResult = TicketNotificationService::sendWhatsAppUpdate($ticket, $action, $reason ?: null);

        // Update pesan Discord jika ada message_id
        DiscordTicketService::updateDiscordMessage($ticket);

        if (!$request->wantsJson() && !$request->ajax()) {
            $statusLabel = $esc($ticket->status);
            $html = <<<HTML
<!DOCTYPE html>
<html lang="id">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Tiket {$safeCode} Berhasil Diperbarui</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #F0F5F1; margin: 0; padding: 24px; display: flex; justify-content: center; align-items: center; min-height: 100vh; }
        .card { background: #fff; border-radius: 16px; padding: 32px; max-width: 440px; width: 100%; text-align: center; box-shadow: 0 4px 20px rgba(0,0,0,0.08); border-top: 6px solid #245C3A; }
        .icon { font-size: 48px; margin-bottom: 12px; }
        h2 { color: #245C3A; margin: 0 0 10px; font-size: 22px; }
        p { color: #4A5568; font-size: 14px; line-height: 1.6; }
        .badge { display: inline-block; background: #EBF3ED; color: #245C3A; font-weight: 700; padding: 6px 14px; border-radius: 20px; font-size: 13px; margin: 8px 0; }
    </style>
</head>
<body>
    <div class="card">
        <div class="icon">✅</div>
        <h2>Aksi Berhasil!</h2>
        <div class="badge">Tiket #{$safeCode}</div>
        <p>Status berhasil diperbarui menjadi <strong>{$statusLabel}</strong>.<br>Notifikasi WhatsApp dan aplikasi pengguna telah otomatis dikirimkan.</p>
    </div>
</body>
</html>
HTML;
            return response($html, 200, ['Content-Type' => 'text/html; charset=UTF-8']);
        }

        return response()->json([
            'success' => true,
            'message' => "Tiket {$ticket->ticket_code} berhasil diubah statusnya menjadi {$ticket->status}.",
            'ticket' => [
                'id' => $ticket->id,
                'ticket_code' => $ticket->ticket_code,
                'status' => $ticket->status,
                'resolution_reason' => $ticket->resolution_reason,
                'rejection_reason' => $ticket->rejection_reason,
                'handled_by' => $ticket->handled_by,
                'approved_at' => $ticket->approved_at?->toIso8601String(),
                'resolved_at' => $ticket->resolved_at?->toIso8601String(),
                'wa_sent' => $ticket->wa_sent,
                'wa_status' => $ticket->wa_status,
            ],
            'whatsapp' => $waResult,
        ]);
    }
}
