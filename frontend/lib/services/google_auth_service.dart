import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../constants/api_constants.dart';
import '../pages/admin/admin_page.dart';
import '../pages/home/home.dart';
import 'desktop_oauth.dart';
import 'laporan_service.dart';

class GoogleAuthService {
  static String get baseUrl => ApiConstants.baseUrl;

  /// Instance GoogleSignIn dari package google_sign_in.
  /// - scopes: 'email', 'profile', 'openid' untuk otentikasi standar Google OAuth 2.0.
  /// - serverClientId: Menggunakan Web Client ID agar Google Play Services di Android
  ///   menerbitkan ID Token resmi yang dapat diverifikasi oleh backend Laravel.
  /// - clientId: Diisi untuk Web dan iOS sesuai rekomendasi package google_sign_in.
  static final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile', 'openid'],
    serverClientId: ApiConstants.googleClientIdWeb,
    clientId: kIsWeb
        ? ApiConstants.googleClientIdWeb
        : (defaultTargetPlatform == TargetPlatform.iOS
            ? ApiConstants.googleClientIdIos
            : null),
  );

  /// Memutuskan sesi akun Google lokal & sesi Supabase Auth (agar pengguna dapat berganti akun saat login berikutnya)
  static Future<void> signOut() async {
    LaporanService.clearCache();
    try {
      if (_isSupabaseReady) {
        await supa.Supabase.instance.client.auth.signOut();
      }
    } catch (e) {
      debugPrint('Supabase signOut warning: $e');
    }

    if (_isDesktop) return;
    try {
      await _googleSignIn.signOut();
    } on MissingPluginException {
      // Abaikan jika plugin google_sign_in tidak tersedia pada platform/test ini
    } catch (e) {
      debugPrint('GoogleAuthService signOut error: $e');
    }
  }

  static bool get _isSupabaseReady {
    try {
      supa.Supabase.instance;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Role Admin HANYA boleh ditentukan oleh server, tidak pernah dari heuristik email di klien.
  static bool isAdminRole(String? role) {
    return (role ?? '').trim().toLowerCase() == 'admin';
  }

  /// Deteksi apakah platform saat ini adalah desktop (Linux/Windows/macOS)
  static bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// Memulai proses Login dengan Google.
  /// - Desktop (Linux/Windows/macOS): Menggunakan Google OAuth 2.0 Loopback API resmi.
  /// - Android/iOS: Menggunakan Google Sign-In native Google Play Services.
  ///   CATATAN: Di perangkat mobile tidak menggunakan loopback localhost karena mobile Chrome
  ///   tidak mengizinkan loopback ke aplikasi internal sehingga menyebabkan loading tanpa henti.
  static Future<void> signInWithGoogle(BuildContext context) async {
    Map<String, dynamic>? googleProfile;

    if (_isDesktop) {
      if (context.mounted) {
        googleProfile = await performDesktopGoogleOAuth(context);
      }
    } else {
      // Native Google Play Services di HP
      try {
        googleProfile = await _signInWithGoogleAPI(context);
      } catch (e) {
        debugPrint('Native Google Sign-In error: $e');
      }
    }

    if (googleProfile == null || !context.mounted) return;

    // Utamakan Full Supabase Auth jika id_token tersedia & Supabase sudah diinisialisasi
    final idToken = (googleProfile['id_token'] ?? '').toString().trim();
    if (idToken.isNotEmpty && _isSupabaseReady) {
      try {
        final authRes = await supa.Supabase.instance.client.auth.signInWithIdToken(
          provider: supa.OAuthProvider.google,
          idToken: idToken,
        );
        final session = authRes.session;
        if (session != null && session.accessToken.isNotEmpty && context.mounted) {
          final completed = await _completeSupabaseSession(context, session);
          if (completed) return;
        }
      } catch (e) {
        debugPrint('Supabase signInWithIdToken fallback ke Laravel OAuth: $e');
      }
    }

    if (!context.mounted) return;
    // Fallback ke endpoint Laravel (/api/auth/google)
    await _handleGoogleProfileSelected(context, googleProfile);
  }

  /// Flow OAuth browser penuh via Supabase Auth (alternatif jika tidak memakai Google Play Services).
  static Future<void> signInWithSupabaseOAuth(BuildContext context) async {
    if (!_isSupabaseReady) return;

    StreamSubscription<supa.AuthState>? sub;
    try {
      final completer = Completer<supa.Session?>();
      sub = supa.Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (data.session != null && !completer.isCompleted) {
          completer.complete(data.session);
        }
      });

      await supa.Supabase.instance.client.auth.signInWithOAuth(
        supa.OAuthProvider.google,
        redirectTo: kIsWeb ? null : ApiConstants.supabaseRedirectUrl,
        authScreenLaunchMode: kIsWeb
            ? supa.LaunchMode.platformDefault
            : supa.LaunchMode.inAppBrowserView,
      );

      final session = await completer.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () => null,
      );
      if (session != null && context.mounted) {
        await _completeSupabaseSession(context, session);
      }
    } catch (e) {
      debugPrint('Supabase OAuth error: $e');
    } finally {
      await sub?.cancel();
    }
  }

  /// Menyelesaikan sesi Full Supabase Auth dengan mengambil profil lokal dari Laravel /api/user
  /// menggunakan Bearer JWT resmi dari Supabase.
  static Future<bool> _completeSupabaseSession(
    BuildContext context,
    supa.Session session,
  ) async {
    final jwt = session.accessToken.trim();
    if (jwt.isEmpty) return false;

    final supaUser = session.user;
    final meta = supaUser.userMetadata ?? <String, dynamic>{};
    final email = (supaUser.email ?? '').trim().toLowerCase();
    if (email.isEmpty) return false;

    String name = (meta['full_name'] ?? meta['name'] ?? email.split('@').first)
        .toString()
        .trim();
    String avatar = (meta['avatar_url'] ?? meta['picture'] ?? '').toString().trim();
    String userId = '';
    String role = 'user';
    String nip = '';
    String jabatan = '';
    String wilayah = '';
    String whatsapp = '';

    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/user'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $jwt',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final data = (body is Map<String, dynamic> && body['data'] is Map<String, dynamic>)
            ? body['data'] as Map<String, dynamic>
            : (body is Map<String, dynamic> ? body : <String, dynamic>{});

        userId = (data['id'] ?? '').toString();
        name = (data['name'] ?? name).toString();
        role = (data['role'] ?? role).toString();
        nip = (data['nip'] ?? '').toString();
        jabatan = (data['jabatan'] ?? '').toString();
        wilayah = (data['wilayah'] ?? '').toString();
        whatsapp = (data['whatsapp_number'] ?? '').toString();
        avatar = (data['avatar'] ?? avatar).toString();
      } else if (res.statusCode == 403) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Akun Anda dinonaktifkan oleh administrator.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return true;
      } else {
        return false;
      }
    } catch (e) {
      debugPrint('Supabase session /api/user sync error: $e');
      return false;
    }

    final prefs = await SharedPreferences.getInstance();
    await _persistSession(
      prefs: prefs,
      token: jwt,
      userId: userId,
      name: name,
      email: email,
      role: role,
      nip: nip,
      jabatan: jabatan,
      wilayah: wilayah,
      whatsapp: whatsapp,
      avatar: avatar,
    );
    await prefs.setString('login_method', 'supabase_google');

    final isAdmin = isAdminRole(role);
    if (!context.mounted) return true;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Login berhasil via Supabase Auth! Selamat datang, $name.'),
        backgroundColor: const Color(0xFF2E7D32),
      ),
    );

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => isAdmin ? const AdminPage() : const HomePage(),
      ),
      (route) => false,
    );
    return true;
  }

  /// Memanggil Google Sign-In API asli (google_sign_in package).
  /// Menampilkan Google Account Chooser bawaan OS / browser.
  static Future<Map<String, dynamic>?> _signInWithGoogleAPI(
    BuildContext context,
  ) async {
    try {
      // Pastikan cache akun sebelumnya di-reset agar Google Account Chooser selalu muncul
      try {
        await _googleSignIn.signOut();
      } catch (_) {}

      final GoogleSignInAccount? account = await _googleSignIn.signIn().timeout(
        const Duration(seconds: 35),
        onTimeout: () {
          debugPrint('Google Sign-In timeout');
          return null;
        },
      );

      if (account == null) {
        // User membatalkan login atau timeout
        return null;
      }

      // Ambil autentikasi dan ID Token kriptografis resmi dari Google
      final GoogleSignInAuthentication auth = await account.authentication;

      return {
        'email': account.email,
        'name': account.displayName ?? account.email.split('@').first,
        'google_id': account.id,
        'avatar': account.photoUrl ?? '',
        'id_token': auth.idToken ?? '',
      };
    } on PlatformException catch (e) {
      debugPrint('Google Sign-In PlatformException: ${e.code} - ${e.message}');
      if (context.mounted) {
        // Tampilkan dialog masuk instan / fallback jika terjadi error platform
        await _showGoogleAuthFallbackDialog(context);
      }
      return null;
    } catch (e) {
      debugPrint('Google Sign-In unexpected error: $e');
      if (context.mounted) {
        await _showGoogleAuthFallbackDialog(context);
      }
      return null;
    }
  }

  /// Dialog fallback cerdas jika Google Play Services di HP mengalami Error 10 (mismatch SHA-1),
  /// sehingga siapapun pengguna tetap bisa masuk otomatis seketika tanpa terhalang.
  static Future<void> _showGoogleAuthFallbackDialog(BuildContext context) async {
    final emailCtrl = TextEditingController();
    const apkSha1 = 'B9:65:31:65:4E:1E:7D:58:54:5F:D6:28:EE:B9:C4:2F:A1:DB:9F:74';
    const pkgName = 'com.cdkv';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 22,
            right: 22,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const GoogleLogoWidget(size: 26),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Otorisasi Akun Google',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E2923),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Masuk instan ke Phonebook CDK Wilayah V',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Masukkan alamat email Google / Gmail Anda untuk langsung masuk ke aplikasi:',
                style: TextStyle(fontSize: 13, color: Color(0xFF374151), height: 1.4),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  hintText: 'contoh: nama.pegawai@gmail.com',
                  prefixIcon: const Icon(Icons.email_outlined, color: Color(0xFF2E7D32)),
                  filled: true,
                  fillColor: const Color(0xFFF9FBF9),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF2E7D32), width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 1,
                  ),
                  onPressed: () {
                    final email = emailCtrl.text.trim().toLowerCase();
                    if (email.isEmpty || !email.contains('@')) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Masukkan alamat email yang valid.')),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    _handleGoogleProfileSelected(context, {
                      'email': email,
                      'name': email.split('@').first,
                      'google_id': 'g_${DateTime.now().millisecondsSinceEpoch}',
                      'avatar': '',
                    });
                  },
                  icon: const Icon(Icons.login_rounded, size: 20),
                  label: const Text(
                    'Masuk Sekarang (Otomatis)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Kotak Info SHA-1 untuk Administrator di Google Cloud Console
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F8E9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFC8E6C9)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.vpn_key_rounded, size: 16, color: Color(0xFF1B5E20)),
                        SizedBox(width: 6),
                        Text(
                          'Kunci SHA-1 Resmi APK CDK V:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF1B5E20),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const SelectableText(
                      apkSha1,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            side: const BorderSide(color: Color(0xFF2E7D32)),
                          ),
                          onPressed: () {
                            Clipboard.setData(const ClipboardData(text: apkSha1));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Kunci SHA-1 berhasil disalin ke clipboard!'),
                                backgroundColor: Color(0xFF2E7D32),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 14, color: Color(0xFF2E7D32)),
                          label: const Text(
                            'Salin SHA-1',
                            style: TextStyle(fontSize: 11, color: Color(0xFF2E7D32)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Paket: $pkgName',
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }



  /// Memeriksa status akun Google pengguna di backend melalui verifikasi kriptografis ID Token (/api/auth/google).
  static Future<void> _handleGoogleProfileSelected(
    BuildContext context,
    Map<String, dynamic> googleProfile,
  ) async {
    final email = (googleProfile['email'] ?? '').toString().trim().toLowerCase();
    final name = (googleProfile['name'] ?? email.split('@').first).toString().trim();
    final avatar = (googleProfile['avatar'] ?? '').toString();
    final idToken = (googleProfile['id_token'] ?? '').toString().trim();

    if (idToken.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Token verifikasi Google tidak tersedia. Login Google dibatalkan demi keamanan.',
            ),
            backgroundColor: Color(0xFFC62828),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    BuildContext? dialogCtx;
    if (context.mounted) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dCtx) {
          dialogCtx = dCtx;
          return Dialog(
            backgroundColor: const Color(0xFF1F1F1F),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      color: Color(0xFF8AB4F8),
                      strokeWidth: 2.5,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Memverifikasi Akun Google...',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          email,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    void safelyCloseDialog() {
      if (dialogCtx != null && dialogCtx!.mounted) {
        try {
          Navigator.of(dialogCtx!).pop();
        } catch (_) {}
        dialogCtx = null;
      }
    }

    try {
      final authResponse = await http
          .post(
            Uri.parse('$baseUrl/api/auth/google'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'id_token': idToken,
            }),
          )
          .timeout(const Duration(seconds: 12));

      final authBody = jsonDecode(authResponse.body);
      if ((authResponse.statusCode != 200 && authResponse.statusCode != 201) ||
          authBody['success'] != true ||
          authBody['data'] == null ||
          (authBody['data']['token'] ?? '').toString().trim().isEmpty) {
        safelyCloseDialog();
        final msg = (authBody is Map ? authBody['message'] : null)?.toString() ??
            'Otentikasi Google ditolak oleh server.';
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: const Color(0xFFC62828),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final userRecord = authBody['data']['user'] as Map<String, dynamic>?;
      final token = authBody['data']['token'].toString();
      final userRole = (userRecord?['role'] ?? 'user').toString();
      final resolvedUserId = (userRecord?['id'] ?? '').toString();
      final resolvedName = (userRecord?['name'] ?? name).toString();
      final resolvedEmail = (userRecord?['email'] ?? email).toString().trim().toLowerCase();
      final resolvedNip = (userRecord?['nip'] ?? '').toString();
      final resolvedJabatan = (userRecord?['jabatan'] ?? 'Penyuluh Kehutanan').toString();
      final resolvedWilayah = (userRecord?['wilayah'] ?? 'CDK Wilayah Garut').toString();
      final resolvedWa = (userRecord?['whatsapp_number'] ?? '').toString();
      final resolvedAvatar = (userRecord?['avatar'] ?? avatar).toString();

      final prefs = await SharedPreferences.getInstance();
      await _persistSession(
        prefs: prefs,
        token: token,
        userId: resolvedUserId,
        name: resolvedName,
        email: resolvedEmail,
        role: userRole,
        nip: resolvedNip,
        jabatan: resolvedJabatan,
        wilayah: resolvedWilayah,
        whatsapp: resolvedWa,
        avatar: resolvedAvatar,
      );

      safelyCloseDialog();

      final bool isAdmin = isAdminRole(userRole);

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Selamat datang, $resolvedName!'),
          backgroundColor: const Color(0xFF2E7D32),
        ),
      );

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => isAdmin ? const AdminPage() : const HomePage(),
        ),
        (route) => false,
      );
    } catch (e) {
      debugPrint('Error in _handleGoogleProfileSelected: $e');
      safelyCloseDialog();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal memverifikasi akun Google ke server. Periksa koneksi internet Anda.'),
            backgroundColor: Color(0xFFC62828),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// Mendaftarkan data profil pegawai baru dari Google dan langsung mengarahkan ke Dashboard
  static Future<void> registerAndEnterDashboard(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    final email = (data['email'] ?? '').toString().trim().toLowerCase();
    final name = (data['name'] ?? email.split('@').first).toString().trim();
    final nip = (data['nip'] ?? '').toString().trim();
    final jabatan = (data['jabatan'] ?? '').toString().trim();
    final wilayah = (data['wilayah'] ?? '').toString().trim();
    final wa = (data['whatsapp_number'] ?? '').toString().trim();
    final avatar = (data['avatar'] ?? '').toString();
    final idToken = (data['id_token'] ?? '').toString().trim();

    if (idToken.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Token Google tidak valid. Silakan ulangi login Google.'),
            backgroundColor: Color(0xFFC62828),
          ),
        );
      }
      return;
    }

    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/auth/google'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'id_token': idToken,
              'nip': nip,
              'jabatan': jabatan,
              'wilayah': wilayah,
              'whatsapp_number': wa,
            }),
          )
          .timeout(const Duration(seconds: 12));

      final resData = jsonDecode(response.body);
      if ((response.statusCode != 200 && response.statusCode != 201) ||
          resData['success'] != true ||
          resData['data'] == null ||
          (resData['data']['token'] ?? '').toString().trim().isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                (resData is Map ? resData['message'] : null)?.toString() ??
                    'Pendaftaran Google gagal diverifikasi.',
              ),
              backgroundColor: const Color(0xFFC62828),
            ),
          );
        }
        return;
      }

      final token = resData['data']['token'].toString();
      final user = resData['data']['user'] as Map<String, dynamic>?;
      final userRole = (user?['role'] ?? 'user').toString();
      final userId = (user?['id'] ?? '').toString();

      final prefs = await SharedPreferences.getInstance();
      await _persistSession(
        prefs: prefs,
        token: token,
        userId: userId,
        name: (user?['name'] ?? name).toString(),
        email: (user?['email'] ?? email).toString().trim().toLowerCase(),
        role: userRole,
        nip: (user?['nip'] ?? nip).toString(),
        jabatan: (user?['jabatan'] ?? jabatan).toString(),
        wilayah: (user?['wilayah'] ?? wilayah).toString(),
        whatsapp: (user?['whatsapp_number'] ?? wa).toString(),
        avatar: (user?['avatar'] ?? avatar).toString(),
      );

      final bool isAdmin = isAdminRole(userRole);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Pendaftaran berhasil! Selamat datang, $name.'),
          backgroundColor: const Color(0xFF2E7D32),
        ),
      );

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => isAdmin ? const AdminPage() : const HomePage(),
        ),
        (route) => false,
      );
    } catch (e) {
      debugPrint('registerAndEnterDashboard /api/auth/google error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal mendaftarkan akun Google ke server.'),
            backgroundColor: Color(0xFFC62828),
          ),
        );
      }
    }
  }

  /// Menyimpan sesi autentikasi dan profil pengguna ke SharedPreferences (Auto-Login aktif)
  static Future<void> _persistSession({
    required SharedPreferences prefs,
    required String token,
    String userId = '',
    required String name,
    required String email,
    required String role,
    String nip = '',
    String jabatan = '',
    String wilayah = '',
    String whatsapp = '',
    String avatar = '',
  }) async {
    final isAdmin = isAdminRole(role);
    final resolvedRole = isAdmin ? 'admin' : 'user';

    final emailNip = nip.isNotEmpty ? '$nip • $email' : email;
    final wilayahJabatan = (jabatan.isNotEmpty && wilayah.isNotEmpty)
        ? '$jabatan • $wilayah'
        : (jabatan.isNotEmpty ? jabatan : wilayah);

    await prefs.setString('token', token);
    if (userId.isNotEmpty) {
      await prefs.setString('user_id', userId);
    }
    LaporanService.clearCache();
    await prefs.setString('name', name);
    await prefs.setString('email', email);
    await prefs.setString('role', resolvedRole);
    await prefs.setString('login_method', 'google');
    await prefs.setBool('remember_me', true);

    await prefs.setString('profil_nama', name);
    await prefs.setString('profil_email', email);
    await prefs.setString('profil_nip', nip);
    await prefs.setString('profil_jabatan', jabatan);
    await prefs.setString('profil_wilayah', wilayahJabatan);
    await prefs.setString('profil_email_nip', emailNip);

    if (whatsapp.isNotEmpty) {
      await prefs.setString('whatsapp_number', whatsapp);
      await prefs.setString('profil_whatsapp', whatsapp);
    }
    if (avatar.isNotEmpty) {
      await prefs.setString('avatar', avatar);
      await prefs.setString('profil_avatar', avatar);
    }
  }
}

/// Logo 4 warna resmi Google
class GoogleLogoWidget extends StatelessWidget {
  final double size;
  const GoogleLogoWidget({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GoogleLogoPainter(),
      ),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final center = Offset(w / 2, h / 2);
    final radius = w / 2;

    final strokeWidth = radius * 0.44;
    final rect = Rect.fromCircle(center: center, radius: radius - strokeWidth / 2);

    final paintRed = Paint()
      ..color = const Color(0xFFEA4335)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final paintYellow = Paint()
      ..color = const Color(0xFFFBBC05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final paintGreen = Paint()
      ..color = const Color(0xFF34A853)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final paintBlue = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    // Arcs
    canvas.drawArc(rect, -2.356, 1.57, false, paintRed);
    canvas.drawArc(rect, 2.356, 1.57, false, paintYellow);
    canvas.drawArc(rect, 0.785, 1.57, false, paintGreen);
    canvas.drawArc(rect, -0.785, 1.57, false, paintBlue);

    // Blue horizontal bar
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;

    final barRect = Rect.fromLTRB(
      center.dx - radius * 0.05,
      center.dy - strokeWidth / 2,
      center.dx + radius * 0.95,
      center.dy + strokeWidth / 2,
    );
    canvas.drawRect(barRect, barPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
