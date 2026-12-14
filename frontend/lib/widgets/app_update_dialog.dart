import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_update_service.dart';

enum _UpdatePhase {
  idle,
  downloading,
  verifying,
  needsPermission,
  installing,
  error,
}

/// Dialog pop-up pembaruan aplikasi modern, elegan, dan adaptif tema (Light/Dark)
/// dengan unduhan APK dalam aplikasi, validasi SHA-256 & signature, serta instalasi Android.
class AppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo updateInfo;
  final String currentVersion;
  final bool? isMandatoryOverride;

  const AppUpdateDialog({
    super.key,
    required this.updateInfo,
    required this.currentVersion,
    this.isMandatoryOverride,
  });

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.idle;
  double _progress = 0.0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  File? _verifiedApkFile;

  bool get _isMandatory =>
      widget.isMandatoryOverride ??
      widget.updateInfo.isMandatoryFor(widget.currentVersion);

  bool get _isBusy =>
      _phase == _UpdatePhase.downloading ||
      _phase == _UpdatePhase.verifying ||
      _phase == _UpdatePhase.installing;

  Future<void> _handleUpdate() async {
    if (_isBusy) return;

    final apkUrl = widget.updateInfo.apkUrl.trim();
    final uri = Uri.tryParse(apkUrl);
    if (!AppUpdateService.isTrustedApkUri(uri)) {
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage =
            'Tautan unduhan APK tidak valid atau tidak menggunakan protokol HTTPS resmi.';
      });
      return;
    }

    setState(() {
      _phase = _UpdatePhase.downloading;
      _progress = 0.0;
      _receivedBytes = 0;
      _totalBytes = widget.updateInfo.fileSize ?? 0;
      _errorMessage = null;
    });

    try {
      final downloadedFile = await AppUpdateService.instance.downloadAndVerifyApk(
        updateInfo: widget.updateInfo,
        onProgress: (received, total, progress) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
            _progress = progress;
            if (total > 0 && received >= total) {
              _phase = _UpdatePhase.verifying;
            }
          });
        },
      );

      if (!mounted) return;
      _verifiedApkFile = downloadedFile;
      await _launchInstaller(downloadedFile);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = e.toString().replaceFirst('Exception: ', '').trim();
      });
    }
  }

  Future<void> _launchInstaller(File apkFile) async {
    setState(() {
      _phase = _UpdatePhase.installing;
      _errorMessage = null;
    });

    final result = await AppUpdateService.instance.installApk(apkFile.path);
    if (!mounted) return;

    switch (result.status) {
      case AppUpdateInstallStatus.launched:
        setState(() => _phase = _UpdatePhase.idle);
        if (mounted && !_isMandatory) {
          Navigator.of(context).pop();
        }
        break;
      case AppUpdateInstallStatus.permissionRequired:
        setState(() {
          _phase = _UpdatePhase.needsPermission;
          _errorMessage = null;
        });
        break;
      case AppUpdateInstallStatus.signatureMismatch:
        try {
          if (apkFile.existsSync()) apkFile.deleteSync();
        } catch (_) {}
        _verifiedApkFile = null;
        setState(() {
          _phase = _UpdatePhase.error;
          _errorMessage = result.message ??
              'Sertifikat APK tidak cocok dengan aplikasi yang terpasang. Instalasi dibatalkan.';
        });
        break;
      case AppUpdateInstallStatus.unsupportedPlatform:
      case AppUpdateInstallStatus.error:
        setState(() {
          _phase = _UpdatePhase.error;
          _errorMessage =
              result.message ?? 'Gagal memulai pemasangan APK pembaruan.';
        });
        break;
    }
  }

  Future<void> _handleOpenPermissionSettings() async {
    await AppUpdateService.instance.openUnknownAppsSettings();
  }

  Future<void> _handleRetryInstallAfterPermission() async {
    final file = _verifiedApkFile;
    if (file != null && file.existsSync()) {
      await _launchInstaller(file);
    } else {
      await _handleUpdate();
    }
  }

  void _handleDismiss() {
    AppUpdateService.instance.dismissUpdate(widget.updateInfo.version);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMandatory = _isMandatory;

    const primaryColor = Color(0xFF245C3A);
    const accentGreen = Color(0xFF2E7D32);
    final bgColor = isDark ? const Color(0xFF1E2822) : Colors.white;
    final cardBg = isDark ? const Color(0xFF27362C) : const Color(0xFFF3F7F4);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1F2E23);
    final textSecondary =
        isDark ? const Color(0xFFBAC7BD) : const Color(0xFF5D6B60);

    final sizeLabel =
        AppUpdateService.formatFileSize(widget.updateInfo.fileSize);

    final content = Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      elevation: 16,
      backgroundColor: bgColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Icon
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: isMandatory
                        ? [const Color(0xFFE53935), const Color(0xFFC62828)]
                        : [accentGreen, primaryColor],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (isMandatory
                              ? const Color(0xFFE53935)
                              : primaryColor)
                          .withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Icon(
                  isMandatory
                      ? Icons.warning_rounded
                      : Icons.system_update_rounded,
                  color: Colors.white,
                  size: 36,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Badge Tipe Update
            Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: isMandatory
                      ? const Color(0xFFFFEBEE)
                      : (isDark
                          ? const Color(0xFF2A4232)
                          : const Color(0xFFE8F5E9)),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isMandatory
                        ? const Color(0xFFEF5350).withValues(alpha: 0.5)
                        : primaryColor.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isMandatory
                          ? Icons.error_outline_rounded
                          : Icons.new_releases_outlined,
                      size: 14,
                      color: isMandatory
                          ? const Color(0xFFC62828)
                          : (isDark ? const Color(0xFF81C784) : primaryColor),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isMandatory ? 'Pembaruan Wajib' : 'Pembaruan Tersedia',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isMandatory
                            ? const Color(0xFFC62828)
                            : (isDark ? const Color(0xFF81C784) : primaryColor),
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Judul Pembaruan
            Text(
              widget.updateInfo.title.isNotEmpty
                  ? widget.updateInfo.title
                  : 'Pembaruan Phonebook Tersedia!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18.5,
                fontWeight: FontWeight.bold,
                color: textPrimary,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 8),

            // Indikator Versi + Ukuran File
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'Versi saat ini: v${widget.currentVersion}',
                    style: TextStyle(
                      fontSize: 12,
                      color: textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: textSecondary,
                  ),
                  Text(
                    'Terbaru: v${widget.updateInfo.version}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? const Color(0xFF81C784) : primaryColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (sizeLabel.isNotEmpty)
                    Text(
                      '($sizeLabel)',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Catatan Pembaruan
            Flexible(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark
                        ? Colors.white10
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.format_list_bulleted_rounded,
                          size: 16,
                          color:
                              isDark ? const Color(0xFF81C784) : primaryColor,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Catatan Pembaruan:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 140),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: Text(
                          widget.updateInfo.description.isNotEmpty
                              ? widget.updateInfo.description
                              : 'Peningkatan performa, perbaikan bug sistem, dan kestabilan aplikasi.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Progress Download / Verifikasi / Error / Izin Instalasi
            if (_phase == _UpdatePhase.downloading ||
                _phase == _UpdatePhase.verifying ||
                _phase == _UpdatePhase.installing) ...[
              const SizedBox(height: 14),
              _buildProgressSection(
                isDark: isDark,
                primaryColor: primaryColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
            ],

            if (_phase == _UpdatePhase.needsPermission) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.amber.shade700.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Izin Pemasangan Diperlukan',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Aktifkan "Izinkan dari sumber ini" untuk Phonebook pada Pengaturan Android, lalu kembali dan tekan Lanjutkan Pemasangan.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_phase == _UpdatePhase.error && _errorMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.red.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Color(0xFFC62828),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: isDark
                              ? const Color(0xFFEF9A9A)
                              : const Color(0xFFB71C1C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (isMandatory && _phase == _UpdatePhase.idle) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: Color(0xFFC62828),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Pembaruan ini wajib dilakukan untuk melanjutkan penggunaan aplikasi Phonebook.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark
                            ? const Color(0xFFEF9A9A)
                            : const Color(0xFFC62828),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 18),

            // Tombol Aksi
            _buildActionButtons(
              isDark: isDark,
              isMandatory: isMandatory,
              primaryColor: primaryColor,
              textSecondary: textSecondary,
            ),
          ],
        ),
      ),
    );

    if (isMandatory || _isBusy) {
      return PopScope(
        canPop: false,
        child: content,
      );
    }

    return content;
  }

  Widget _buildProgressSection({
    required bool isDark,
    required Color primaryColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final pct = (_progress * 100).round().clamp(0, 100);
    final downloadedStr = AppUpdateService.formatFileSize(_receivedBytes);
    final totalStr = AppUpdateService.formatFileSize(_totalBytes);

    final statusLabel = switch (_phase) {
      _UpdatePhase.downloading => 'Mengunduh pembaruan... ($pct%)',
      _UpdatePhase.verifying => 'Memverifikasi integritas & checksum APK...',
      _UpdatePhase.installing => 'Membuka pemasang Android...',
      _ => '',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: textPrimary,
                ),
              ),
            ),
            if (downloadedStr.isNotEmpty)
              Text(
                totalStr.isNotEmpty
                    ? '$downloadedStr / $totalStr'
                    : downloadedStr,
                style: TextStyle(
                  fontSize: 11.5,
                  color: textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: _phase == _UpdatePhase.downloading && _totalBytes > 0
                ? _progress
                : null,
            minHeight: 8,
            backgroundColor:
                isDark ? const Color(0xFF2E3D34) : const Color(0xFFDCEFE2),
            valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons({
    required bool isDark,
    required bool isMandatory,
    required Color primaryColor,
    required Color textSecondary,
  }) {
    if (_phase == _UpdatePhase.needsPermission) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            onPressed: _handleOpenPermissionSettings,
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: const Text(
              'Buka Pengaturan Izin',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _handleRetryInstallAfterPermission,
            icon: const Icon(Icons.install_mobile_rounded, size: 18),
            label: const Text('Lanjutkan Pemasangan'),
            style: OutlinedButton.styleFrom(
              foregroundColor:
                  isDark ? const Color(0xFF81C784) : primaryColor,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        if (!isMandatory) ...[
          Expanded(
            child: OutlinedButton(
              onPressed: _isBusy ? null : _handleDismiss,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                side: BorderSide(
                  color: isDark ? Colors.white24 : Colors.grey.shade400,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'Nanti Saja',
                style: TextStyle(
                  color: textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          flex: isMandatory ? 2 : 1,
          child: ElevatedButton(
            onPressed: _isBusy ? null : _handleUpdate,
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              elevation: 2,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: _isBusy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _phase == _UpdatePhase.error
                            ? Icons.refresh_rounded
                            : Icons.download_rounded,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _phase == _UpdatePhase.error
                              ? 'Coba Lagi'
                              : 'Update Sekarang',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
