# Panduan Setup Discord Bot & Bug Report System (Phonebook)

Panduan ini menjelaskan langkah konfigurasi lengkap untuk mengaktifkan fitur **Bug Report & Developer Support System** antara aplikasi Flutter, backend Laravel (Vercel/Server), Supabase PostgreSQL, dan Discord Bot.

---

## 1. Membuat Discord Bot di Discord Developer Portal
1. Buka [Discord Developer Portal](https://discord.com/developers/applications) dan klik **New Application** (misal: `Phonebook Support Bot`).
2. Di menu **General Information**:
   - Salin **Application ID** dan **Public Key** -> simpan sebagai `DISCORD_PUBLIC_KEY` di `.env` backend.
3. Di menu **Bot**:
   - Klik **Reset Token** / **Add Bot**, lalu salin token-nya -> simpan sebagai `DISCORD_BOT_TOKEN`.
   - Aktifkan **Server Members Intent** (opsional, untuk fallback pengecekan role member via API).
4. Di menu **OAuth2 -> URL Generator**:
   - Centang scope: `bot` dan `applications.commands`.
   - Centang Bot Permissions: `View Channels`, `Send Messages`, `Embed Links`, `Attach Files`, `Read Message History`.
   - Buka URL yang dihasilkan untuk mengundang bot ke server Discord Anda.
5. Di menu **General Information -> Interactions Endpoint URL**:
   - Isi dengan endpoint backend Anda:
     `https://<domain-backend-anda>/api/discord/interactions`
   - Klik **Save Changes** (Discord akan mengirim `PING` Type 1 dan backend membalas `{"type": 1}` setelah verifikasi Ed25519).

---

## 2. Mengatur Role Developer & Mengambil ID (Guild, Channel, Role)
1. Di aplikasi Discord (Desktop/Web), buka **User Settings -> Advanced** dan aktifkan **Developer Mode**.
2. **Mengambil Guild ID (`DISCORD_GUILD_ID`)**:
   - Klik kanan nama server Discord Anda -> **Copy Server ID**.
3. **Mengambil Channel ID (`DISCORD_BUG_CHANNEL_ID`)**:
   - Buat channel khusus (misal `#bug-report`), klik kanan channel -> **Copy Channel ID**.
   - Pastikan bot memiliki izin mengirim pesan & embed di channel tersebut.
4. **Membuat Role Developer & Mengambil Role ID (`DISCORD_DEVELOPER_ROLE_ID`)**:
   - Buka **Server Settings -> Roles -> Create Role**, beri nama `Developer`.
   - Assign role `Developer` ke akun Discord para developer.
   - Klik kanan role `Developer` (atau klik ikon `...`) -> **Copy Role ID**.
   - Backend memvalidasi aksi developer berdasarkan **Role ID** (`DISCORD_DEVELOPER_ROLE_ID`), bukan nama role.

---

## 3. Konfigurasi Environment Variables Backend
Tambahkan variabel berikut di `backend/.env` (atau **Vercel Environment Variables**):

```env
DISCORD_BOT_TOKEN=your_discord_bot_token
DISCORD_PUBLIC_KEY=your_discord_application_public_key
DISCORD_GUILD_ID=your_server_guild_id
DISCORD_BUG_CHANNEL_ID=your_bug_report_channel_id
DISCORD_CHANNEL_ID=your_bug_report_channel_id
DISCORD_DEVELOPER_ROLE_ID=your_developer_role_id
# Opsional tambahan whitelist ID user Discord:
DISCORD_ALLOWED_DEVELOPER_IDS=
```

> **Keamanan:** Jangan pernah menaruh `DISCORD_BOT_TOKEN`, `SUPABASE_SERVICE_ROLE_KEY`, atau secret backend lainnya di kode Flutter (`frontend/`).

---

## 4. Menjalankan Migrasi Database
Jalankan migrasi Laravel pada database Supabase/PostgreSQL Anda:
```bash
cd backend
php artisan migrate
```
Migrasi `2026_12_22_000001_upgrade_bug_reports_and_create_history_table.php` akan:
- Menambahkan kolom `steps_to_reproduce`, `feature_page`, `platform`, `screenshot_url`, `screenshot_path`, `developer_reason`, `in_progress_at`, `rejected_at` ke tabel `bug_reports`.
- Membuat tabel `bug_report_history` dengan foreign key ke `bug_reports`.
- Mengaktifkan Row Level Security (RLS) pada `bug_reports`, `bug_report_history`, dan `app_notifications` saat berjalan di PostgreSQL/Supabase.

---

## 5. Pengujian End-to-End
1. **User Mengirim Laporan**:
   - Login di aplikasi Flutter -> buka **Pengaturan** -> **Laporkan Bug**.
   - Isi form, lampirkan screenshot (opsional), lalu tekan **Kirim Laporan**.
   - Pastikan laporan tersimpan di database dengan status `PENDING` dan kode `BUG-YYYY-00001`, lalu muncul sebagai embed `🐞 NEW BUG REPORT` di channel `#bug-report` Discord.
2. **Validasi Role Developer**:
   - Coba klik tombol pada embed menggunakan akun Discord **tanpa** role `Developer` -> Bot membalas pesan ephemeral penolakan dan status tidak berubah.
3. **Alur Penanganan Developer**:
   - Klik **[Terima Laporan]** -> isi reason pada modal -> status berubah menjadi `Diterima`, embed Discord diperbarui (biru), riwayat tersimpan, dan notifikasi `"Laporan bug kamu telah diterima oleh developer."` masuk ke akun pelapor.
   - Klik **[Sedang Dikerjakan]** -> isi catatan pengerjaan -> status berubah menjadi `Sedang Dikerjakan` (kuning), embed diperbarui, notifikasi masuk ke pelapor.
   - Klik **[Selesaikan Laporan]** -> isi catatan penyelesaian -> status berubah menjadi `Selesai` (hijau), tombol aksi dinonaktifkan, notifikasi masuk ke pelapor.
   - Atau klik **[Tolak Laporan]** -> isi alasan penolakan -> status berubah menjadi `Ditolak` (merah), tombol aksi dinonaktifkan, notifikasi masuk ke pelapor.
4. **Riwayat & Notifikasi di Flutter**:
   - Buka **Notifikasi** -> klik notifikasi bug -> langsung diarahkan ke tab **Laporan Saya** & detail timeline status.
