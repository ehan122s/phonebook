import 'package:flutter/material.dart';

import '../../constants/employee_constants.dart';
import '../../services/app_settings_service.dart';
import '../../widgets/motion_ui.dart';
import 'bug_report_page.dart';


class SettingsPage extends StatefulWidget {
  final String loginMethod;
  final String lastSyncTime;
  final bool isSyncing;
  final VoidCallback onEditProfile;
  final VoidCallback onChangePassword;
  final Future<void> Function() onSyncNow;
  final VoidCallback onClearCache;
  final VoidCallback onContactAdmin;
  final VoidCallback onAboutApp;
  final VoidCallback onLogout;

  const SettingsPage({
    super.key,
    required this.loginMethod,
    required this.lastSyncTime,
    required this.isSyncing,
    required this.onEditProfile,
    required this.onChangePassword,
    required this.onSyncNow,
    required this.onClearCache,
    required this.onContactAdmin,
    required this.onAboutApp,
    required this.onLogout,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const Color _primaryGreen = Color(0xFF285C2E);
  late bool _isDarkSelected;
  bool _syncingLocal = false;

  @override
  void initState() {
    super.initState();
    _isDarkSelected = AppSettingsService.instance.themeMode == ThemeMode.dark;
  }

  Future<void> _toggleTheme(bool darkMode) async {
    setState(() => _isDarkSelected = darkMode);
    await AppSettingsService.instance.setTheme(darkMode ? 'Gelap' : 'Terang');
  }

  Future<void> _handleSync() async {
    if (_syncingLocal || widget.isSyncing) return;
    setState(() => _syncingLocal = true);
    try {
      await widget.onSyncNow();
    } finally {
      if (mounted) setState(() => _syncingLocal = false);
    }
  }

  void _confirmLogout() {
    showMotionDialog(
      context: context,
      originContext: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E2822) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.logout_rounded, color: Color(0xFFD32F2F), size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Konfirmasi Keluar',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF1E2923),
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Apakah Anda yakin ingin keluar dari akun SIMPUL / Phonebook CDK V?',
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              color: isDark ? Colors.white70 : const Color(0xFF4A584E),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              child: Text(
                'Batal',
                style: TextStyle(
                  fontSize: 15,
                  color: isDark ? Colors.white70 : Colors.grey.shade700,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onLogout();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD32F2F),
                foregroundColor: Colors.white,
                minimumSize: const Size(110, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Ya, Keluar',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGroupCard({
    required bool isDark,
    required String title,
    required List<Widget> children,
  }) {
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE0E7E1);
    final headerColor = isDark ? const Color(0xFF81C784) : _primaryGreen;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: headerColor,
              ),
            ),
          ),
          ...children,
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _buildSettingTile({
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    final iconBg = isDark ? const Color(0xFF26352B) : const Color(0xFFEAF4EC);
    final iconColor = isDark ? const Color(0xFF81C784) : _primaryGreen;
    final titleColor = isDark ? Colors.white : const Color(0xFF1E2923);
    final subColor = isDark ? Colors.white60 : Colors.grey.shade700;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: subColor),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              trailing
            else
              Icon(
                Icons.chevron_right_rounded,
                size: 24,
                color: isDark ? Colors.white38 : Colors.grey,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121814) : const Color(0xFFF4F7F4);
    final dividerCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFEDF2EE);
    final isGoogle = widget.loginMethod.toLowerCase() == 'google';
    final syncing = _syncingLocal || widget.isSyncing;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: _primaryGreen,
        foregroundColor: Colors.white,
        title: const Text(
          'Pengaturan',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            // GRUP 1 — AKUN & KEAMANAN
            _buildGroupCard(
              isDark: isDark,
              title: 'Akun & Keamanan',
              children: [
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.badge_outlined,
                  title: 'Edit Data Profil & Kepegawaian',
                  subtitle: 'Perbarui foto, nama, jabatan, NIP, dan kontak',
                  onTap: widget.onEditProfile,
                ),
                Divider(height: 1, indent: 72, color: dividerCol),
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.lock_outline_rounded,
                  title: 'Ubah Password',
                  subtitle: isGoogle
                      ? 'Login menggunakan Akun Google resmi'
                      : 'Ganti password lama dengan yang baru',
                  onTap: widget.onChangePassword,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // GRUP 2 — TAMPILAN & SINKRONISASI DATA
            _buildGroupCard(
              isDark: isDark,
              title: 'Tampilan & Sinkronisasi Data',
              children: [
                _buildSettingTile(
                  isDark: isDark,
                  icon: _isDarkSelected
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                  title: 'Tema Tampilan',
                  subtitle: _isDarkSelected ? 'Mode Gelap aktif' : 'Mode Terang aktif',
                  onTap: () => _toggleTheme(!_isDarkSelected),
                  trailing: Switch.adaptive(
                    value: _isDarkSelected,
                    activeTrackColor: const Color(0xFF81C784),
                    onChanged: _toggleTheme,
                  ),
                ),
                Divider(height: 1, indent: 72, color: dividerCol),
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.sync_rounded,
                  title: 'Sinkronkan Data Sekarang',
                  subtitle: widget.lastSyncTime.isNotEmpty
                      ? 'Terakhir: ${widget.lastSyncTime}'
                      : 'Belum pernah disinkronkan secara manual',
                  onTap: syncing ? null : _handleSync,
                  trailing: syncing
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        )
                      : null,
                ),
                Divider(height: 1, indent: 72, color: dividerCol),
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.cleaning_services_outlined,
                  title: 'Bersihkan Cache Lokal',
                  subtitle: 'Hapus data sementara tanpa keluar dari akun',
                  onTap: widget.onClearCache,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // GRUP 3 — BANTUAN & INFORMASI
            _buildGroupCard(
              isDark: isDark,
              title: 'Bantuan & Informasi',
              children: [
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.bug_report_outlined,
                  title: 'Laporkan Bug',
                  subtitle: 'Laporkan masalah kepada developer aplikasi',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const BugReportPage(),
                      ),
                    );
                  },
                ),
                Divider(height: 1, indent: 72, color: dividerCol),
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.support_agent_rounded,
                  title: 'Hubungi Admin / Bantuan Teknis CDK V',
                  subtitle: 'Bantuan melalui WhatsApp atau kontak dinas',
                  onTap: widget.onContactAdmin,
                ),
                Divider(height: 1, indent: 72, color: dividerCol),
                _buildSettingTile(
                  isDark: isDark,
                  icon: Icons.info_outline_rounded,
                  title: 'Tentang & Versi Aplikasi',
                  subtitle: '${EmployeeConstants.appName} • v${EmployeeConstants.appVersion}',
                  onTap: widget.onAboutApp,
                ),
              ],
            ),
            const SizedBox(height: 26),

            // TOMBOL KELUAR (LOGOUT)
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _confirmLogout,
                icon: const Icon(Icons.logout_rounded, size: 22),
                label: const Text(
                  'Keluar dari Akun',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD32F2F),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
