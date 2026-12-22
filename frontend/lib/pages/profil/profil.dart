import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../constants/api_constants.dart';
import '../../constants/employee_constants.dart';
import '../../services/connectivity_service.dart';
import '../../services/sync_service.dart';
import '../../widgets/logout_button.dart';
import '../../widgets/profil/profile_identity_card.dart';
import '../../widgets/profil/profile_info_section.dart';
import 'edit_profil_page.dart';
import 'settings_page.dart';

import '../../services/token_storage_service.dart';
class ProfilPage extends StatefulWidget {
  const ProfilPage({super.key});

  static void clearStaticCache() {
    _ProfilPageState._cachedProfile = null;
  }

  @override
  State<ProfilPage> createState() => _ProfilPageState();
}

class _ProfilPageState extends State<ProfilPage> {
  // Cache sesi di memori agar saat berpindah tab tidak pernah berkedip atau menampilkan data dummy
  static Map<String, String>? _cachedProfile;

  // Identitas & Data Kepegawaian (Tanpa Data Dummy)
  bool _isLoadingProfile = _cachedProfile == null;
  String _nama = _cachedProfile?['nama'] ?? '';
  String _email = _cachedProfile?['email'] ?? '';
  String _nip = _cachedProfile?['nip'] ?? '';
  String _employmentStatus = _cachedProfile?['employment_status'] ?? 'Non-ASN';
  String _jabatan = _cachedProfile?['jabatan'] ?? 'Penyuluh Kehutanan';
  String _pangkat = _cachedProfile?['rank_grade'] ?? '';
  final String _instansi = EmployeeConstants.parentAgency;
  final String _unitKerja = EmployeeConstants.agencyName;
  String _wilayah = _cachedProfile?['wilayah'] ?? 'CDK Wilayah Garut';
  String _whatsapp = _cachedProfile?['whatsapp'] ?? '';
  String _address = _cachedProfile?['address'] ?? '';
  String _avatar = _cachedProfile?['avatar'] ?? '';
  String _role = _cachedProfile?['role'] ?? 'user';
  String _status = 'Aktif';
  String _token = _cachedProfile?['token'] ?? '';
  String _loginMethod = _cachedProfile?['loginMethod'] ?? 'email';

  // Koneksi & Sinkronisasi
  bool _isSyncing = false;
  String _lastSyncTime = '';

  @override
  void initState() {
    super.initState();
    _loadProfileData();
  }

  // ===========================================================================
  // 1. Inisialisasi & Pengambilan Data
  // ===========================================================================

  bool _isDummyString(String? value) {
    if (value == null) return true;
    final v = value.trim().toLowerCase();
    return v.isEmpty ||
        v == 'rizky pratama, s.hut.' ||
        v == 'rizky pratama' ||
        v == 'rizky@kehutanan.go.id' ||
        v == '19940812 202012 1 004' ||
        v == '0812-3456-7890';
  }

  String _formatNameFromEmail(String email) {
    final trimmed = email.trim();
    if (trimmed.isEmpty || !trimmed.contains('@')) return 'Pegawai Kehutanan';
    final localPart = trimmed.split('@').first;
    final words = localPart
        .replaceAll(RegExp(r'[._-]+'), ' ')
        .split(' ')
        .where((w) => w.trim().isNotEmpty)
        .map((w) => w[0].toUpperCase() + (w.length > 1 ? w.substring(1) : ''))
        .toList();
    return words.isEmpty ? localPart : words.join(' ');
  }

  void _syncMemoryCache() {
    _cachedProfile = {
      'token': _token,
      'email': _email,
      'nama': _nama,
      'nip': _nip,
      'employment_status': _employmentStatus,
      'jabatan': _jabatan,
      'rank_grade': _pangkat,
      'wilayah': _wilayah,
      'whatsapp': _whatsapp,
      'address': _address,
      'avatar': _avatar,
      'role': _role,
      'loginMethod': _loginMethod,
    };
  }

  Future<void> _loadProfileData() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    final token = await TokenStorageService.getToken();

    final rawEmail = (prefs.getString('email') ?? '').trim();
    final rawProfilEmail = (prefs.getString('profil_email') ?? '').trim();
    final email = !_isDummyString(rawEmail)
        ? rawEmail
        : (!_isDummyString(rawProfilEmail) ? rawProfilEmail : '');

    final rawSessionName = (prefs.getString('name') ?? '').trim();
    final rawProfilName = (prefs.getString('profil_nama') ?? '').trim();
    if (_isDummyString(rawProfilName) && rawProfilName.isNotEmpty) {
      await prefs.remove('profil_nama');
    }

    String name = '';
    if (!_isDummyString(rawSessionName)) {
      name = rawSessionName;
    } else if (!_isDummyString(rawProfilName)) {
      name = rawProfilName;
    } else if (email.isNotEmpty) {
      name = _formatNameFromEmail(email);
    } else {
      name = 'Pegawai Kehutanan';
    }

    final rawNip =
        (prefs.getString('profil_nip') ?? prefs.getString('nip') ?? '').trim();
    final nip = _isDummyString(rawNip) ? '' : rawNip;
    if (_isDummyString(rawNip) && rawNip.isNotEmpty) {
      await prefs.remove('profil_nip');
    }

    final rawJabatan = (prefs.getString('profil_jabatan') ??
            prefs.getString('jabatan') ??
            '')
        .trim();
    final role = (prefs.getString('role') ?? 'user').trim();
    final jabatan = rawJabatan.isNotEmpty
        ? rawJabatan
        : (role.toLowerCase() == 'admin'
            ? 'Administrator CDK V'
            : 'Penyuluh Kehutanan');

    final rawWilayah = (prefs.getString('profil_wilayah') ??
            prefs.getString('wilayah') ??
            '')
        .trim();
    final wilayah = rawWilayah.isNotEmpty ? rawWilayah : 'CDK Wilayah Garut';

    final rawWhatsapp = (prefs.getString('profil_whatsapp') ??
            prefs.getString('whatsapp_number') ??
            '')
        .trim();
    final whatsapp = _isDummyString(rawWhatsapp) ? '' : rawWhatsapp;
    if (_isDummyString(rawWhatsapp) && rawWhatsapp.isNotEmpty) {
      await prefs.remove('profil_whatsapp');
    }

    final rawEmploymentStatus = (prefs.getString('profil_employment_status') ??
            prefs.getString('employment_status') ??
            '')
        .trim();
    final employmentStatus =
        rawEmploymentStatus.isNotEmpty ? rawEmploymentStatus : 'Non-ASN';

    final rawPangkat = (prefs.getString('profil_rank_grade') ??
            prefs.getString('rank_grade') ??
            '')
        .trim();

    final rawAddress = (prefs.getString('profil_address') ??
            prefs.getString('address') ??
            '')
        .trim();

    final avatar =
        (prefs.getString('profil_avatar') ?? prefs.getString('avatar') ?? '')
            .trim();
    final loginMethod = (prefs.getString('login_method') ?? 'email').trim();
    final lastSync = (prefs.getString('last_sync_time') ?? '').trim();

    setState(() {
      _token = token;
      _email = email;
      _nama = name;
      _nip = nip;
      _employmentStatus = employmentStatus;
      _pangkat = rawPangkat;
      _jabatan = jabatan;
      _wilayah = wilayah;
      _whatsapp = whatsapp;
      _address = rawAddress;
      _avatar = avatar;
      _role = role;
      _loginMethod = loginMethod;
      _lastSyncTime = lastSync;
      _status = 'Aktif';
      _isLoadingProfile = false;
    });
    _syncMemoryCache();

    final online = await ConnectivityService.instance.isOnline();
    if (online && (token.isNotEmpty || email.isNotEmpty)) {
      await _fetchProfileFromBackend(token, email);
    }
  }

  Future<void> _applyBackendUserMap(Map<String, dynamic> u) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    setState(() {
      if (u['name'] != null && !_isDummyString(u['name'].toString())) {
        _nama = u['name'].toString().trim();
        prefs.setString('name', _nama);
        prefs.setString('profil_nama', _nama);
      }
      if (u['email'] != null && !_isDummyString(u['email'].toString())) {
        _email = u['email'].toString().trim();
        prefs.setString('email', _email);
        prefs.setString('profil_email', _email);
      }
      if (u['nip'] != null && !_isDummyString(u['nip'].toString())) {
        _nip = u['nip'].toString().trim();
        prefs.setString('nip', _nip);
        prefs.setString('profil_nip', _nip);
      }
      if (u['jabatan'] != null && u['jabatan'].toString().trim().isNotEmpty) {
        _jabatan = u['jabatan'].toString().trim();
        prefs.setString('jabatan', _jabatan);
        prefs.setString('profil_jabatan', _jabatan);
      }
      if (u['wilayah'] != null && u['wilayah'].toString().trim().isNotEmpty) {
        _wilayah = u['wilayah'].toString().trim();
        prefs.setString('wilayah', _wilayah);
        prefs.setString('profil_wilayah', _wilayah);
      }
      if (u['whatsapp_number'] != null &&
          !_isDummyString(u['whatsapp_number'].toString())) {
        _whatsapp = u['whatsapp_number'].toString().trim();
        prefs.setString('whatsapp_number', _whatsapp);
        prefs.setString('profil_whatsapp', _whatsapp);
      }
      if (u['avatar'] != null && u['avatar'].toString().trim().isNotEmpty) {
        _avatar = u['avatar'].toString().trim();
        prefs.setString('avatar', _avatar);
        prefs.setString('profil_avatar', _avatar);
      }
      if (u['employment_status'] != null &&
          u['employment_status'].toString().trim().isNotEmpty) {
        _employmentStatus = u['employment_status'].toString().trim();
        prefs.setString('employment_status', _employmentStatus);
        prefs.setString('profil_employment_status', _employmentStatus);
      }
      if (u['rank_grade'] != null) {
        _pangkat = u['rank_grade'].toString().trim();
        prefs.setString('rank_grade', _pangkat);
        prefs.setString('profil_rank_grade', _pangkat);
      }
      if (u['address'] != null) {
        _address = u['address'].toString().trim();
        prefs.setString('address', _address);
        prefs.setString('profil_address', _address);
      }
      if (u['role'] != null && u['role'].toString().trim().isNotEmpty) {
        _role = u['role'].toString().trim();
        prefs.setString('role', _role);
      }
    });
    _syncMemoryCache();
  }

  Future<void> _fetchProfileFromBackend(String token, String email) async {
    if (token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_') &&
        !token.startsWith('google_reg_')) {
      try {
        final res = await http
            .get(
              Uri.parse('${ApiConstants.baseUrl}/api/user'),
              headers: {
                'Accept': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 5));

        if (res.statusCode == 200) {
          final body = jsonDecode(res.body);
          if (body['success'] == true && body['data'] is Map) {
            await _applyBackendUserMap(
              Map<String, dynamic>.from(body['data'] as Map),
            );
            return;
          }
        }
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 2. Aksi Sinkronisasi
  // ===========================================================================

  Future<void> _handleSyncNow() async {
    if (_isSyncing) return;

    final isConnected = await ConnectivityService.instance.isOnline();
    if (!isConnected) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Koneksi internet tidak tersedia. Data tersimpan aman di HP dan akan disinkronkan saat online.',
          ),
          backgroundColor: Color(0xFFE65100),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _isSyncing = true;
    });

    try {
      final token = _token.isNotEmpty ? _token : 'phonebook_guest_sync';
      final result = await SyncService.syncAll(token);

      final now = DateTime.now();
      final months = [
        '',
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'Mei',
        'Jun',
        'Jul',
        'Agu',
        'Sep',
        'Okt',
        'Nov',
        'Des',
      ];
      final formattedTime =
          '${now.day} ${months[now.month]} ${now.year}, ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} WIB';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_sync_time', formattedTime);

      if (!mounted) return;
      setState(() {
        _lastSyncTime = formattedTime;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.total == 0
                ? 'Semua laporan sudah tersinkronisasi dengan server pusat CDK V.'
                : 'Sinkronisasi selesai: ${result.synced} laporan terunggah, ${result.failed} gagal.',
          ),
          backgroundColor: result.failed == 0
              ? const Color(0xFF285C2E)
              : const Color(0xFFE65100),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Kendala saat sinkronisasi: $e'),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
        });
      }
    }
  }

  // ===========================================================================
  // 3. Dialog & Aksi Pengaturan Akun (Adaptif Light & Dark Mode)
  // ===========================================================================

  InputDecoration _adaptiveInputDecoration({
    required BuildContext context,
    required String label,
    String? hint,
    IconData? prefixIcon,
    Widget? suffixIcon,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fillColor = isDark ? const Color(0xFF162019) : const Color(0xFFF7FAF7);
    final borderColor =
        isDark ? const Color(0xFF2E3D34) : const Color(0xFFD5E2D6);
    final primaryColor =
        isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);
    final labelColor = isDark ? Colors.white70 : const Color(0xFF4A584E);

    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: labelColor, fontSize: 13.5),
      floatingLabelStyle: TextStyle(
        color: primaryColor,
        fontWeight: FontWeight.w700,
      ),
      hintStyle: TextStyle(
        color: isDark ? Colors.white38 : Colors.grey.shade500,
        fontSize: 13,
      ),
      prefixIcon:
          prefixIcon != null ? Icon(prefixIcon, color: primaryColor) : null,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: fillColor,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: primaryColor, width: 1.6),
      ),
    );
  }

  Future<void> _openEditProfilePage() async {
    final result = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => EditProfilPage(
          nama: _nama,
          email: _email,
          nip: _nip,
          employmentStatus: _employmentStatus,
          jabatan: _jabatan,
          wilayah: _wilayah,
          rankGrade: _pangkat,
          whatsapp: _whatsapp,
          address: _address,
          avatar: _avatar,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _nama = result['nama'] ?? _nama;
        _whatsapp = result['whatsapp'] ?? _whatsapp;
        _employmentStatus = result['employment_status'] ?? _employmentStatus;
        _nip = result['nip'] ?? _nip;
        _jabatan = result['jabatan'] ?? _jabatan;
        _wilayah = result['wilayah'] ?? _wilayah;
        _pangkat = result['rank_grade'] ?? _pangkat;
        _address = result['address'] ?? _address;
        _avatar = result['avatar'] ?? _avatar;
      });
      _syncMemoryCache();
    }
  }

  void _showChangePasswordDialog() {
    final isGoogle = _loginMethod.toLowerCase() == 'google';
    if (isGoogle) {
      showDialog(
        context: context,
        builder: (ctx) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
          final subColor = isDark ? Colors.white70 : const Color(0xFF4A584E);

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E2822) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: isDark
                      ? const Color(0xFF64B5F6)
                      : const Color(0xFF1565C0),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Otentikasi Akun Google',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              'Akun Anda terhubung langsung dengan Akun Google resmi. Pengelolaan kata sandi dikendalikan melalui keamanan Akun Google Anda.',
              style: TextStyle(fontSize: 13, height: 1.4, color: subColor),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF285C2E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Mengerti'),
              ),
            ],
          );
        },
      );
      return;
    }

    final oldPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final confirmPassCtrl = TextEditingController();
    bool obscureOld = true;
    bool obscureNew = true;
    bool obscureConfirm = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
          final subColor = isDark ? Colors.white70 : Colors.grey.shade600;
          final primaryGreen =
              isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E2822) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Icon(Icons.lock_reset_rounded, color: primaryGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ubah Kata Sandi',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                      color: textColor,
                    ),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: oldPassCtrl,
                    obscureText: obscureOld,
                    style: TextStyle(color: textColor),
                    decoration: _adaptiveInputDecoration(
                      context: ctx,
                      label: 'Kata Sandi Saat Ini',
                      prefixIcon: Icons.lock_outline,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscureOld ? Icons.visibility_off : Icons.visibility,
                          color: subColor,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscureOld = !obscureOld),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: newPassCtrl,
                    obscureText: obscureNew,
                    style: TextStyle(color: textColor),
                    decoration: _adaptiveInputDecoration(
                      context: ctx,
                      label: 'Kata Sandi Baru (Min. 8 Karakter)',
                      prefixIcon: Icons.vpn_key_outlined,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscureNew ? Icons.visibility_off : Icons.visibility,
                          color: subColor,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscureNew = !obscureNew),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmPassCtrl,
                    obscureText: obscureConfirm,
                    style: TextStyle(color: textColor),
                    decoration: _adaptiveInputDecoration(
                      context: ctx,
                      label: 'Konfirmasi Kata Sandi Baru',
                      prefixIcon: Icons.verified_user_outlined,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscureConfirm
                              ? Icons.visibility_off
                              : Icons.visibility,
                          color: subColor,
                        ),
                        onPressed: () => setDialogState(
                          () => obscureConfirm = !obscureConfirm,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Batal', style: TextStyle(color: subColor)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF285C2E),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () async {
                  final oldP = oldPassCtrl.text;
                  final newP = newPassCtrl.text;
                  final confP = confirmPassCtrl.text;

                  if (oldP.isEmpty || newP.isEmpty || confP.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Semua kolom kata sandi wajib diisi.'),
                      ),
                    );
                    return;
                  }
                  if (newP.length < 8) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Kata sandi baru minimal 8 karakter.'),
                      ),
                    );
                    return;
                  }
                  if (newP != confP) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Konfirmasi kata sandi tidak cocok.'),
                      ),
                    );
                    return;
                  }

                  Navigator.pop(ctx);

                  final isOnline = await ConnectivityService.instance.isOnline();
                  if (!isOnline ||
                      _token.isEmpty ||
                      _token.startsWith('offline_') ||
                      _token.startsWith('google_session_') ||
                      _token.startsWith('google_reg_')) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Mengubah kata sandi memerlukan koneksi internet dan sesi login aktif.'),
                          backgroundColor: Color(0xFFC62828),
                        ),
                      );
                    }
                    return;
                  }

                  String errorMsg = 'Gagal memperbarui kata sandi. Coba lagi nanti.';
                  try {
                    final res = await http
                        .post(
                          Uri.parse(
                            '${ApiConstants.baseUrl}/api/user/change-password',
                          ),
                          headers: {
                            'Accept': 'application/json',
                            'Content-Type': 'application/json',
                            'Authorization': 'Bearer $_token',
                          },
                          body: jsonEncode({
                            'current_password': oldP,
                            'new_password': newP,
                            'new_password_confirmation': confP,
                          }),
                        )
                        .timeout(const Duration(seconds: 10));

                    if (res.statusCode == 200) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Kata sandi berhasil diperbarui.'),
                            backgroundColor: Color(0xFF285C2E),
                          ),
                        );
                      }
                      return;
                    }

                    try {
                      final body = jsonDecode(res.body);
                      if (body is Map && body['message'] != null) {
                        errorMsg = body['message'].toString();
                      }
                    } catch (_) {}
                  } catch (_) {
                    errorMsg = 'Gagal terhubung ke server untuk mengubah kata sandi.';
                  }

                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(errorMsg),
                        backgroundColor: const Color(0xFFC62828),
                      ),
                    );
                  }
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _contactAdmin() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
        final subColor = isDark ? Colors.white70 : Colors.grey.shade600;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hubungi Administrator CDK V',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Pilih kanal komunikasi resmi untuk bantuan teknis dan administrasi kepegawaian:',
                style: TextStyle(fontSize: 12.5, color: subColor),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF26352B)
                        : const Color(0xFFE8F5E9),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chat_outlined,
                    color: isDark
                        ? const Color(0xFF81C784)
                        : const Color(0xFF2E7D32),
                  ),
                ),
                title: Text(
                  'WhatsApp Helpdesk CDK V',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: textColor,
                  ),
                ),
                subtitle: Text(
                  '0812-2345-6789 (Senin–Jumat, 08.00–16.00 WIB)',
                  style: TextStyle(color: subColor),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uri = Uri.parse(
                    'https://wa.me/6281223456789?text=Halo%20Admin%20CDK%20V,%20saya%20butuh%20bantuan%20Phonebook',
                  );
                  try {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  } catch (_) {}
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF162534)
                        : const Color(0xFFE3F2FD),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.email_outlined,
                    color: isDark
                        ? const Color(0xFF64B5F6)
                        : const Color(0xFF1565C0),
                  ),
                ),
                title: Text(
                  'Email Layanan Kehutanan',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: textColor,
                  ),
                ),
                subtitle: Text(
                  'admin@cdkv-kehutanan.jabarprov.go.id',
                  style: TextStyle(color: subColor),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uri = Uri.parse(
                    'mailto:admin@cdkv-kehutanan.jabarprov.go.id?subject=Bantuan%20Aplikasi%20Phonebook',
                  );
                  try {
                    await launchUrl(uri);
                  } catch (_) {}
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _openSettingsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          loginMethod: _loginMethod,
          lastSyncTime: _lastSyncTime,
          isSyncing: _isSyncing,
          onEditProfile: () {
            Navigator.of(context).pop();
            _openEditProfilePage();
          },
          onChangePassword: _showChangePasswordDialog,
          onSyncNow: _handleSyncNow,
          onClearCache: _showClearCacheDialog,
          onContactAdmin: _contactAdmin,
          onAboutApp: _showAboutApp,
          onLogout: _handleLogout,
        ),
      ),
    );
  }

  // ===========================================================================
  // 4. Aksi Pengaturan Aplikasi (Tema & Skala Teks Konsisten)
  // ===========================================================================

  void _showClearCacheDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
        final subColor = isDark ? Colors.white70 : const Color(0xFF4A584E);

        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E2822) : Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            'Bersihkan Cache Sementara',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 17,
              color: textColor,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Membersihkan cache hanya akan menghapus berkas sementara antarmuka dan memori gambar thumbnail.',
                style: TextStyle(fontSize: 13, height: 1.4, color: subColor),
              ),
              const SizedBox(height: 10),
              Text(
                '✓ Draft laporan offline Anda TETAP AMAN dan TIDAK AKAN TERHAPUS.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? const Color(0xFF81C784)
                      : const Color(0xFF2E7D32),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Batal', style: TextStyle(color: subColor)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF285C2E),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Cache sementara berhasil dibersihkan.'),
                      backgroundColor: Color(0xFF285C2E),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: const Text('Bersihkan'),
            ),
          ],
        );
      },
    );
  }

  // ===========================================================================
  // 5. Bantuan, Laporan Bug ke Tim IT (DC) & Pusat Informasi
  // ===========================================================================

  void _showAboutApp() {
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryGreen =
            isDark ? const Color(0xFF81C784) : const Color(0xFF285C2E);
        final subColor = isDark ? Colors.white60 : Colors.grey.shade600;

        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E2822) : Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  'assets/images/logo_phonebook.jpeg',
                  width: 72,
                  height: 72,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => Container(
                    width: 72,
                    height: 72,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF26352B)
                          : const Color(0xFFE8F5E9),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.forest_rounded,
                      size: 44,
                      color: primaryGreen,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'PHONEBOOK CDK V',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: primaryGreen,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Aplikasi Pelaporan & Kepegawaian Kehutanan',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: subColor),
              ),
              const SizedBox(height: 12),
              Divider(
                color:
                    isDark ? const Color(0xFF2E3D34) : const Color(0xFFEDF2EE),
              ),
              const SizedBox(height: 8),
              _buildAboutRow(ctx, 'Versi Aplikasi', '1.0.0 (Build 1)'),
              _buildAboutRow(ctx, 'Instansi', 'CDK Wilayah V Garut'),
              _buildAboutRow(ctx, 'Pemerintah', 'Provinsi Jawa Barat'),
              _buildAboutRow(ctx, 'Tahun Rilis', '2026'),
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF285C2E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Tutup'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAboutRow(BuildContext context, String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.white60 : Colors.grey.shade600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : const Color(0xFF1E2923),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 6. Logout Aman
  // ===========================================================================

  Future<void> _handleLogout() async {
    _cachedProfile = null;
    await const LogoutButton().logout(context);
  }

  // ===========================================================================
  // 7. BUILD UTAMA (TANPA MENU PENGINGAT & ADAPTIF LIGHT/DARK MODE)
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: canPop ? 40 : 115),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // =================================================================
            // LAYER HEADER LENGKUNG (Khas Phonebook CDK V)
            // =================================================================
            ClipPath(
              clipper: _ProfileHeaderClipper(),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(
                  22,
                  MediaQuery.paddingOf(context).top + 16,
                  22,
                  54,
                ),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFF285C2E),
                      Color(0xFF3B7A42),
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (canPop)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              tooltip: 'Kembali',
                              style: IconButton.styleFrom(
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.18),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                          ),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Profil Pegawai',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Pusat informasi kepegawaian & pengaturan',
                                style: TextStyle(
                                  color: Color(0xFFD4E7D5),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: _openSettingsPage,
                          tooltip: 'Pengaturan',
                          style: IconButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.18),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.settings_outlined, size: 22),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Konten Berkelanjutan
            Transform.translate(
              offset: const Offset(0, -28),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  children: [
                    // 1. KARTU IDENTITAS PENGGUNA
                    if (_isLoadingProfile)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF1E2822) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF285C2E),
                          ),
                        ),
                      )
                    else
                      ProfileIdentityCard(
                        nama: _nama,
                        jabatan: _jabatan,
                        nip: _nip,
                        employmentStatus: _employmentStatus,
                        wilayah: _wilayah,
                        avatar: _avatar,
                        role: _role,
                        status: _status,
                        onEditProfile: _openEditProfilePage,
                      ),
                    const SizedBox(height: 16),

                    // 2. DUA KARTU DETAIL: IDENTITAS KEPEGAWAIAN & KONTAK AKUN
                    ProfileInfoSection(
                      nama: _nama,
                      nip: _nip,
                      employmentStatus: _employmentStatus,
                      jabatan: _jabatan,
                      pangkat: _pangkat,
                      instansi: _instansi,
                      unitKerja: _unitKerja,
                      wilayah: _wilayah,
                      email: _email,
                      whatsapp: _whatsapp,
                      address: _address,
                    ),
                    const SizedBox(height: 16),

                    // 3. TOMBOL MENU PENGATURAN
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: OutlinedButton.icon(
                        onPressed: _openSettingsPage,
                        icon: Icon(
                          Icons.settings_outlined,
                          size: 22,
                          color: isDark
                              ? const Color(0xFF81C784)
                              : const Color(0xFF285C2E),
                        ),
                        label: Text(
                          'Buka Pengaturan Akun & Aplikasi',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? const Color(0xFF81C784)
                                : const Color(0xFF285C2E),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: isDark
                              ? const Color(0xFF1E2822)
                              : Colors.white,
                          side: BorderSide(
                            color: isDark
                                ? const Color(0xFF2E3D34)
                                : const Color(0xFFC8DEC9),
                            width: 1.4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 4. TOMBOL LOGOUT (Minta konfirmasi sebelum keluar)
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: _handleLogout,
                        icon: const Icon(Icons.logout_rounded, size: 22),
                        label: const Text(
                          'Keluar dari Akun',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.3,
                          ),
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
                    const SizedBox(height: 24),

                    // 5. FOOTER APLIKASI
                    Column(
                      children: [
                        Text(
                          EmployeeConstants.appName,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? const Color(0xFF81C784)
                                : const Color(0xFF285C2E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${EmployeeConstants.parentAgency} • Versi ${EmployeeConstants.appVersion}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color:
                                isDark ? Colors.white60 : Colors.grey.shade600,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// CustomClipper untuk lengkungan khas Phonebook (layer Figma "Prof")
// -----------------------------------------------------------------------------
class _ProfileHeaderClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 40);

    path.quadraticBezierTo(
      size.width / 2,
      size.height + 20,
      size.width,
      size.height - 40,
    );

    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
