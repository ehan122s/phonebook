import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ProfileInfoSection extends StatelessWidget {
  final String nama;
  final String nip;
  final String employmentStatus;
  final String jabatan;
  final String pangkat;
  final String instansi;
  final String unitKerja;
  final String wilayah;
  final String email;
  final String whatsapp;
  final String address;

  const ProfileInfoSection({
    super.key,
    required this.nama,
    required this.nip,
    this.employmentStatus = 'Non-ASN',
    required this.jabatan,
    this.pangkat = '',
    this.instansi = 'Dinas Kehutanan Provinsi Jawa Barat',
    this.unitKerja = 'Cabang Dinas Kehutanan Wilayah V Garut',
    required this.wilayah,
    required this.email,
    required this.whatsapp,
    this.address = '',
  });

  void _copyToClipboard(BuildContext context, String text, String label) {
    if (text.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: text.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label berhasil disalin.'),
        backgroundColor: const Color(0xFF285C2E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildCard({
    required BuildContext context,
    required IconData headerIcon,
    required String title,
    required List<Widget> children,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final cardBorder = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE0E7E1);
    final headerBg = isDark ? const Color(0xFF26352B) : const Color(0xFFE8F5E9);
    final headerIconColor = isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);
    final titleColor = isDark ? Colors.white : const Color(0xFF1E2923);
    final dividerColor = isDark ? const Color(0xFF2E3D34) : const Color(0xFFEDF2EE);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: headerBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(headerIcon, size: 22, color: headerIconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                    color: titleColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: dividerColor),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoTile(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
    Widget? trailing,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconBg = isDark ? const Color(0xFF26352B) : const Color(0xFFF1F8E9);
    final iconColor = isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);
    final valColor = isDark ? Colors.white : const Color(0xFF1E2923);
    final labelColor = isDark ? Colors.white60 : Colors.grey.shade600;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: labelColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: valColor,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final copyColor = isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);

    final hasNip = nip.trim().isNotEmpty;
    final displayStatus = employmentStatus.trim().isNotEmpty ? employmentStatus.trim() : 'Non-ASN';
    final displayRank = pangkat.trim().isNotEmpty ? pangkat.trim() : 'Belum diisi';
    final displayAddress = address.trim().isNotEmpty ? address.trim() : 'Belum diisi';
    final displayUnit = wilayah.trim().isNotEmpty ? wilayah.trim() : unitKerja;

    return Column(
      children: [
        // KARTU 1: IDENTITAS KEPEGAWAIAN
        _buildCard(
          context: context,
          headerIcon: Icons.badge_rounded,
          title: 'Identitas Kepegawaian',
          children: [
            _buildInfoTile(
              context,
              label: 'NIP / NI PPPK',
              value: hasNip ? nip.trim() : '-',
              icon: Icons.pin_outlined,
              trailing: hasNip
                  ? IconButton(
                      onPressed: () => _copyToClipboard(context, nip, 'NIP / NI PPPK'),
                      tooltip: 'Salin NIP',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      icon: Icon(Icons.copy_rounded, size: 20, color: copyColor),
                    )
                  : null,
            ),
            _buildInfoTile(
              context,
              label: 'Status Pegawai',
              value: displayStatus,
              icon: Icons.assignment_ind_outlined,
            ),
            _buildInfoTile(
              context,
              label: 'Pangkat / Golongan',
              value: displayRank,
              icon: Icons.military_tech_outlined,
            ),
            _buildInfoTile(
              context,
              label: 'Jabatan',
              value: jabatan.trim().isNotEmpty ? jabatan.trim() : 'Penyuluh Kehutanan',
              icon: Icons.work_outline_rounded,
            ),
            _buildInfoTile(
              context,
              label: 'Unit / Wilayah Kerja',
              value: displayUnit,
              icon: Icons.location_city_outlined,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // KARTU 2: KONTAK & AKUN
        _buildCard(
          context: context,
          headerIcon: Icons.contact_mail_rounded,
          title: 'Kontak & Akun',
          children: [
            _buildInfoTile(
              context,
              label: 'Email',
              value: email.trim().isNotEmpty ? email.trim() : '-',
              icon: Icons.alternate_email_rounded,
            ),
            _buildInfoTile(
              context,
              label: 'Nomor WhatsApp',
              value: whatsapp.trim().isNotEmpty ? whatsapp.trim() : '-',
              icon: Icons.phone_android_rounded,
            ),
            _buildInfoTile(
              context,
              label: 'Alamat Domisili',
              value: displayAddress,
              icon: Icons.home_outlined,
            ),
          ],
        ),
      ],
    );
  }
}
