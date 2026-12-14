import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';
import '../widgets/app_update_dialog.dart';

/// Exception khusus untuk kegagalan proses unduhan/verifikasi pembaruan aplikasi.
class AppUpdateException implements Exception {
  final String message;
  final bool isChecksumMismatch;
  final bool isNetworkError;

  const AppUpdateException(
    this.message, {
    this.isChecksumMismatch = false,
    this.isNetworkError = false,
  });

  @override
  String toString() => message;
}

enum AppUpdateInstallStatus {
  launched,
  permissionRequired,
  signatureMismatch,
  unsupportedPlatform,
  error,
}

class AppUpdateInstallResult {
  final AppUpdateInstallStatus status;
  final String? message;

  const AppUpdateInstallResult({required this.status, this.message});
}

/// Model representasi data pembaruan aplikasi Phonebook
class AppUpdateInfo {
  final int id;
  final String version;
  final int? versionCode;
  final String title;
  final String description;
  final String apkUrl;
  final int? fileSize;
  final String? sha256Checksum;
  final String type; // 'optional' atau 'mandatory'
  final bool isPublished;
  final DateTime? publishedAt;
  final String? minSupportedVersion;

  const AppUpdateInfo({
    required this.id,
    required this.version,
    this.versionCode,
    required this.title,
    required this.description,
    required this.apkUrl,
    this.fileSize,
    this.sha256Checksum,
    required this.type,
    required this.isPublished,
    this.publishedAt,
    this.minSupportedVersion,
  });

  bool get isMandatory => type.toLowerCase() == 'mandatory';

  bool isMandatoryFor(String currentVersion) {
    if (isMandatory) return true;
    final minVer = (minSupportedVersion ?? '').trim();
    if (minVer.isNotEmpty) {
      return AppUpdateService.isNewerVersion(minVer, currentVersion);
    }
    return false;
  }

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    final rawCode = json['version_code'];
    final parsedCode = rawCode is int
        ? rawCode
        : int.tryParse(rawCode?.toString() ?? '');
    final rawSize = json['file_size'];
    final parsedSize = rawSize is int
        ? rawSize
        : int.tryParse(rawSize?.toString() ?? '');
    final rawChecksum = (json['sha256_checksum'] ?? '').toString().trim();

    return AppUpdateInfo(
      id: json['id'] is int
          ? json['id'] as int
          : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      version: (json['version'] ?? json['version_name'] ?? '').toString().trim(),
      versionCode: parsedCode,
      title: (json['title'] ?? 'Pembaruan Phonebook').toString().trim(),
      description:
          (json['description'] ?? json['release_notes'] ?? '').toString().trim(),
      apkUrl: (json['apk_url'] ?? '').toString().trim(),
      fileSize: parsedSize,
      sha256Checksum: rawChecksum.isEmpty ? null : rawChecksum.toLowerCase(),
      type: (json['type'] ?? 'optional').toString().trim().toLowerCase(),
      isPublished: json['is_published'] == true ||
          json['is_published'] == 1 ||
          json['is_published'] == '1',
      publishedAt: json['published_at'] != null
          ? DateTime.tryParse(json['published_at'].toString())
          : null,
      minSupportedVersion:
          (json['min_supported_version'] ?? json['minimum_supported_version'])
              ?.toString(),
    );
  }
}

/// Service untuk memeriksa, mengunduh, memverifikasi, dan memasang pembaruan aplikasi.
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const String _dismissedUpdateKey = 'phonebook_dismissed_update_version';
  static const MethodChannel _androidUpdateChannel =
      MethodChannel('com.cdkv.phonebook/app_update');

  String? _cachedAppVersion;
  int? _cachedBuildNumber;
  bool _isChecking = false;

  /// Mengambil nomor versi aplikasi yang sedang terpasang (dari package_info_plus)
  Future<String> getCurrentVersion() async {
    if (_cachedAppVersion != null && _cachedAppVersion!.isNotEmpty) {
      return _cachedAppVersion!;
    }

    try {
      final info = await PackageInfo.fromPlatform();
      final ver = info.version.trim();
      final build = int.tryParse(info.buildNumber.trim());
      if (build != null) {
        _cachedBuildNumber = build;
      }
      if (ver.isNotEmpty) {
        _cachedAppVersion = ver;
        return ver;
      }
    } catch (e) {
      debugPrint('[AppUpdateService] Gagal membaca versi dari platform: $e');
    }

    _cachedAppVersion = '1.0.0';
    return _cachedAppVersion!;
  }

  Future<int?> getCurrentBuildNumber() async {
    if (_cachedBuildNumber != null) return _cachedBuildNumber;
    await getCurrentVersion();
    return _cachedBuildNumber;
  }

  /// Membandingkan dua nomor versi secara semantik (SemVer)
  /// Mengembalikan true jika [serverVersion] lebih baru daripada [currentVersion]
  static bool isNewerVersion(String serverVersion, String currentVersion) {
    try {
      final cleanServer = serverVersion
          .split('+')
          .first
          .replaceAll(RegExp(r'[^0-9.]'), '')
          .split('.');
      final cleanCurrent = currentVersion
          .split('+')
          .first
          .replaceAll(RegExp(r'[^0-9.]'), '')
          .split('.');

      final maxLen = cleanServer.length > cleanCurrent.length
          ? cleanServer.length
          : cleanCurrent.length;

      for (int i = 0; i < maxLen; i++) {
        final serverPart =
            i < cleanServer.length ? (int.tryParse(cleanServer[i]) ?? 0) : 0;
        final currentPart =
            i < cleanCurrent.length ? (int.tryParse(cleanCurrent[i]) ?? 0) : 0;

        if (serverPart > currentPart) return true;
        if (serverPart < currentPart) return false;
      }

      return false;
    } catch (_) {
      return false;
    }
  }

  /// Memeriksa apakah pembaruan lebih baru dari aplikasi terpasang (SemVer atau version_code).
  static bool hasUpdateForClient(
    AppUpdateInfo update,
    String currentVersion, {
    int? currentBuildNumber,
  }) {
    if (isNewerVersion(update.version, currentVersion)) {
      return true;
    }
    final cleanServer =
        update.version.split('+').first.replaceAll(RegExp(r'[^0-9.]'), '');
    final cleanCurrent =
        currentVersion.split('+').first.replaceAll(RegExp(r'[^0-9.]'), '');
    if (cleanServer == cleanCurrent &&
        update.versionCode != null &&
        currentBuildNumber != null) {
      return update.versionCode! > currentBuildNumber;
    }
    return false;
  }

  /// Validasi keamanan URL APK: wajib HTTPS dengan host publik yang valid.
  static bool isTrustedApkUri(Uri? uri) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty ||
        host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host.endsWith('.local')) {
      return false;
    }
    return true;
  }

  /// Format ukuran file ke teks ramah pengguna (mis. `24.5 MB`).
  static String formatFileSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    const kb = 1024;
    const mb = kb * 1024;
    if (bytes >= mb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    }
    if (bytes >= kb) {
      return '${(bytes / kb).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  /// Mengambil informasi update aplikasi terbaru dari backend Laravel
  Future<AppUpdateInfo?> fetchLatestUpdate() async {
    for (int attempt = 1; attempt <= 2; attempt++) {
      try {
        final response = await http
            .get(
              Uri.parse(ApiConstants.latestAppUpdateUrl),
              headers: {'Accept': 'application/json'},
            )
            .timeout(const Duration(seconds: 20));

        if (response.statusCode == 200) {
          final Map<String, dynamic> data = jsonDecode(response.body);
          if (data['success'] == true && data['data'] != null) {
            final updateInfo =
                AppUpdateInfo.fromJson(Map<String, dynamic>.from(data['data']));
            if (updateInfo.isPublished) {
              return updateInfo;
            }
          }
        }
        return null;
      } on TimeoutException {
        if (attempt < 2) {
          await Future.delayed(const Duration(milliseconds: 1200));
          continue;
        }
        debugPrint(
          '[AppUpdateService] Timeout saat mengecek pembaruan aplikasi (silent).',
        );
      } on SocketException {
        debugPrint(
          '[AppUpdateService] Perangkat offline, lewati pengecekan pembaruan.',
        );
        return null;
      } catch (e) {
        debugPrint('[AppUpdateService] Pengecekan pembaruan dilewati: $e');
        return null;
      }
    }

    return null;
  }

  /// Mengunduh APK secara streaming dengan laporan progres serta memvalidasi
  /// format APK, ukuran file, dan checksum SHA-256 sebelum instalasi.
  Future<File> downloadAndVerifyApk({
    required AppUpdateInfo updateInfo,
    void Function(int receivedBytes, int totalBytes, double progress)? onProgress,
    http.Client? client,
    Directory? targetDirectory,
  }) async {
    final uri = Uri.tryParse(updateInfo.apkUrl.trim());
    if (!isTrustedApkUri(uri)) {
      throw const AppUpdateException(
        'URL unduhan APK tidak valid atau tidak menggunakan HTTPS resmi.',
      );
    }

    final baseDir = targetDirectory ?? await getTemporaryDirectory();
    final updateDir = Directory('${baseDir.path}/phonebook_updates');
    if (!updateDir.existsSync()) {
      updateDir.createSync(recursive: true);
    }

    final safeVersion =
        updateInfo.version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final finalFile = File('${updateDir.path}/phonebook_$safeVersion.apk');
    final partFile = File('${updateDir.path}/phonebook_$safeVersion.apk.part');

    if (partFile.existsSync()) {
      try {
        partFile.deleteSync();
      } catch (_) {}
    }

    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    IOSink? sink;

    try {
      final request = http.Request('GET', uri!);
      request.headers['Accept'] =
          'application/vnd.android.package-archive, application/octet-stream, */*';

      final streamedResponse =
          await httpClient.send(request).timeout(const Duration(seconds: 30));

      if (streamedResponse.statusCode < 200 ||
          streamedResponse.statusCode >= 300) {
        throw AppUpdateException(
          'Server unduhan mengembalikan HTTP ${streamedResponse.statusCode}. Silakan coba lagi.',
          isNetworkError: true,
        );
      }

      final totalBytes = (streamedResponse.contentLength ?? 0) > 0
          ? streamedResponse.contentLength!
          : (updateInfo.fileSize ?? 0);

      sink = partFile.openWrite();
      int received = 0;

      await for (final chunk in streamedResponse.stream
          .timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        received += chunk.length;
        final progress = totalBytes > 0
            ? (received / totalBytes).clamp(0.0, 1.0)
            : 0.0;
        onProgress?.call(received, totalBytes, progress);
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (!partFile.existsSync() || partFile.lengthSync() <= 4) {
        throw const AppUpdateException(
          'File APK yang diunduh kosong atau tidak lengkap.',
        );
      }

      // Pastikan header file adalah ZIP/APK ('PK\x03\x04'), bukan halaman HTML error
      final raf = await partFile.open();
      final header = await raf.read(2);
      await raf.close();
      if (header.length < 2 || header[0] != 0x50 || header[1] != 0x4B) {
        throw const AppUpdateException(
          'Berkas yang diunduh bukan paket APK Android yang valid.',
        );
      }

      if (updateInfo.fileSize != null &&
          updateInfo.fileSize! > 0 &&
          partFile.lengthSync() != updateInfo.fileSize!) {
        throw const AppUpdateException(
          'Ukuran file APK tidak sesuai dengan informasi server. Unduhan dibatalkan.',
        );
      }

      // Validasi SHA-256 Checksum secara streaming
      final expectedSha = (updateInfo.sha256Checksum ?? '').trim().toLowerCase();
      if (expectedSha.isNotEmpty) {
        final actualDigest = await sha256.bind(partFile.openRead()).first;
        if (actualDigest.toString().toLowerCase() != expectedSha) {
          throw const AppUpdateException(
            'Checksum SHA-256 APK tidak cocok. Demi keamanan, instalasi dibatalkan.',
            isChecksumMismatch: true,
          );
        }
      }

      if (finalFile.existsSync()) {
        finalFile.deleteSync();
      }
      await partFile.rename(finalFile.path);
      return finalFile;
    } on TimeoutException {
      throw const AppUpdateException(
        'Koneksi terputus atau timeout saat mengunduh APK. Periksa internet Anda lalu coba lagi.',
        isNetworkError: true,
      );
    } on SocketException {
      throw const AppUpdateException(
        'Koneksi internet terputus saat mengunduh APK. Periksa jaringan Anda lalu coba lagi.',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw const AppUpdateException(
        'Unduhan terganggu oleh koneksi jaringan. Silakan coba lagi.',
        isNetworkError: true,
      );
    } catch (e) {
      if (e is AppUpdateException) rethrow;
      throw AppUpdateException('Gagal mengunduh APK: $e');
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      if (partFile.existsSync()) {
        try {
          partFile.deleteSync();
        } catch (_) {}
      }
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  /// Memeriksa apakah aplikasi memiliki izin untuk memasang APK pembaruan (Android 8.0+).
  Future<bool> canRequestInstallPackages() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final allowed = await _androidUpdateChannel
          .invokeMethod<bool>('canRequestPackageInstalls');
      return allowed ?? false;
    } catch (_) {
      return true;
    }
  }

  /// Membuka halaman pengaturan "Install Unknown Apps" khusus aplikasi Phonebook.
  Future<bool> openUnknownAppsSettings() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final opened = await _androidUpdateChannel
          .invokeMethod<bool>('openUnknownAppSourcesSettings');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Memverifikasi kecocokan signature sertifikat APK lalu menjalankan pemasang Android.
  Future<AppUpdateInstallResult> installApk(String filePath) async {
    if (kIsWeb || !Platform.isAndroid) {
      return const AppUpdateInstallResult(
        status: AppUpdateInstallStatus.unsupportedPlatform,
        message: 'Instalasi APK langsung hanya didukung pada perangkat Android.',
      );
    }

    try {
      final raw = await _androidUpdateChannel.invokeMethod<dynamic>(
        'verifyAndInstallApk',
        {'filePath': filePath},
      );
      final map = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      final status = (map['status'] ?? '').toString();
      final msg = map['message']?.toString();

      return switch (status) {
        'launched' => const AppUpdateInstallResult(
            status: AppUpdateInstallStatus.launched,
          ),
        'permission_required' => AppUpdateInstallResult(
            status: AppUpdateInstallStatus.permissionRequired,
            message: msg,
          ),
        'signature_mismatch' => AppUpdateInstallResult(
            status: AppUpdateInstallStatus.signatureMismatch,
            message: msg,
          ),
        _ => AppUpdateInstallResult(
            status: AppUpdateInstallStatus.error,
            message: msg ?? 'Gagal menjalankan pemasang aplikasi Android.',
          ),
      };
    } on PlatformException catch (e) {
      return AppUpdateInstallResult(
        status: AppUpdateInstallStatus.error,
        message: e.message ?? 'Gagal membuka installer APK.',
      );
    } catch (e) {
      return AppUpdateInstallResult(
        status: AppUpdateInstallStatus.error,
        message: 'Gagal memproses instalasi APK: $e',
      );
    }
  }

  /// Menyimpan status bahwa pengguna telah memilih "Nanti Saja" untuk versi tertentu
  Future<void> dismissUpdate(String version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dismissedUpdateKey, version);
    } catch (_) {}
  }

  /// Memeriksa apakah ada update baru dan menampilkan pop-up dialog jika tersedia
  /// [isManualCheck] bernilai true jika dipicu dari tombol pengaturan oleh user
  Future<void> checkAndShowUpdateDialog(
    BuildContext context, {
    bool isManualCheck = false,
  }) async {
    if (_isChecking) return;
    _isChecking = true;

    try {
      final currentVersion = await getCurrentVersion();
      final currentBuildNumber = await getCurrentBuildNumber();
      final latestUpdate = await fetchLatestUpdate();

      if (!context.mounted) return;

      if (latestUpdate != null) {
        final hasUpdate = hasUpdateForClient(
          latestUpdate,
          currentVersion,
          currentBuildNumber: currentBuildNumber,
        );

        if (hasUpdate) {
          final isMandatory = latestUpdate.isMandatoryFor(currentVersion);
          // Jika update opsional dan bukan pengecekan manual, periksa apakah sudah pernah ditolak
          if (!isManualCheck && !isMandatory) {
            final prefs = await SharedPreferences.getInstance();
            final dismissedVersion = prefs.getString(_dismissedUpdateKey);
            if (dismissedVersion == latestUpdate.version) {
              // Pengguna sudah memilih "Nanti Saja" untuk versi ini
              return;
            }
          }

          if (context.mounted) {
            await showDialog(
              context: context,
              barrierDismissible: !isMandatory,
              builder: (ctx) => AppUpdateDialog(
                updateInfo: latestUpdate,
                currentVersion: currentVersion,
                isMandatoryOverride: isMandatory,
              ),
            );
          }
          return;
        }
      }

      // Jika pengecekan manual dan tidak ada update, tampilkan pesan informatif
      if (isManualCheck && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF245C3A),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            content: Row(
              children: [
                const Icon(
                  Icons.check_circle_outline,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Aplikasi Phonebook sudah menggunakan versi terbaru (v$currentVersion).',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('[AppUpdateService] Error saat checkAndShowUpdateDialog: $e');
    } finally {
      _isChecking = false;
    }
  }
}
