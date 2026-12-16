import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../constants/api_constants.dart';

class ProfileIdentityCard extends StatelessWidget {
  final String nama;
  final String jabatan;
  final String nip;
  final String employmentStatus;
  final String wilayah;
  final String avatar;
  final String role;
  final String status;
  final VoidCallback onEditProfile;
  final VoidCallback? onChangeAvatar;

  const ProfileIdentityCard({
    super.key,
    required this.nama,
    required this.jabatan,
    required this.nip,
    this.employmentStatus = 'Non-ASN',
    required this.wilayah,
    required this.avatar,
    required this.role,
    this.status = 'Aktif',
    required this.onEditProfile,
    this.onChangeAvatar,
  });

  Widget _buildAvatar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final avatarOuterBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final avatarInnerBg = isDark ? const Color(0xFF26352B) : const Color(0xFFE8F5E9);
    final textInitialColor = isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);

    ImageProvider? imageProvider;
    if (avatar.isNotEmpty) {
      if (avatar.startsWith('http://') ||
          avatar.startsWith('https://') ||
          avatar.startsWith('blob:')) {
        imageProvider = NetworkImage(avatar);
      } else if (avatar.startsWith('data:image')) {
        try {
          final base64Data = avatar.split(',').last;
          imageProvider = MemoryImage(base64Decode(base64Data));
        } catch (_) {}
      } else if (avatar.startsWith('storage/') || avatar.startsWith('avatars/')) {
        imageProvider = NetworkImage('${ApiConstants.baseUrl}/$avatar');
      } else if (!kIsWeb) {
        try {
          final file = io.File(avatar);
          if (file.existsSync()) {
            imageProvider = FileImage(file);
          }
        } catch (_) {}
      }
    }

    String initials = 'P';
    final parts = nama.trim().split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      initials = '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    } else if (parts.isNotEmpty && parts[0].isNotEmpty) {
      initials = parts[0][0].toUpperCase();
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: avatarOuterBg,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.12),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CircleAvatar(
        radius: 48,
        backgroundColor: avatarInnerBg,
        backgroundImage: imageProvider,
        onBackgroundImageError:
            imageProvider != null ? (exception, stackTrace) {} : null,
        child: imageProvider == null
            ? Text(
                initials,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: textInitialColor,
                  letterSpacing: 1.0,
                ),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final cardBorder = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE0E7E1);
    final titleColor = isDark ? Colors.white : const Color(0xFF1E2923);
    final jabatanColor = isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);
    final btnBg = isDark ? const Color(0xFF2E7D32) : const Color(0xFF285C2E);

    final badgeStatus = employmentStatus.trim().isNotEmpty ? employmentStatus.trim() : 'Non-ASN';
    final isAsn = badgeStatus.toUpperCase() == 'PNS' || badgeStatus.toUpperCase() == 'PPPK';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildAvatar(context),
          const SizedBox(height: 14),
          Text(
            nama.isNotEmpty ? nama : 'Pegawai Kehutanan',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: titleColor,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            jabatan.isNotEmpty ? jabatan : 'Penyuluh Kehutanan',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: jabatanColor,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: isAsn
                  ? (isDark ? const Color(0xFF26352B) : const Color(0xFFE8F5E9))
                  : (isDark ? const Color(0xFF1B2B3A) : const Color(0xFFE3F2FD)),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isAsn
                    ? (isDark ? const Color(0xFF3E6147) : const Color(0xFFA5D6A7))
                    : (isDark ? const Color(0xFF2B4B6B) : const Color(0xFF90CAF9)),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: isAsn
                      ? (isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32))
                      : (isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0)),
                ),
                const SizedBox(width: 6),
                Text(
                  badgeStatus,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: isAsn
                        ? (isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32))
                        : (isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: onEditProfile,
              icon: const Icon(Icons.edit_outlined, size: 20),
              label: const Text(
                'Edit Profil',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: btnBg,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
