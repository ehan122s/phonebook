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
import 'auth_api_client.dart';
import 'desktop_oauth.dart';
import 'laporan_service.dart';
import 'notification_service.dart';
import 'token_storage_service.dart';

class GoogleAuthService {
  static String get baseUrl => ApiConstants.baseUrl;

  /// Instance GoogleSignIn dari package google_sign_in.
  /// - scopes: 'email', 'profile', 'openid' untuk otentikasi standar Google OAuth 2.0.
  /// - serverClientId: Menggunakan Web Client ID agar Google Play Services di Android
  ///   menerbitkan ID Token resmi yang dapat diverifikasi oleh backend Laravel.
  /// - clientId: Diisi untuk Web dan iOS sesuai rekomendasi package google_sign_in.
  static final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile', 'openid'],
    serverClientId: kIsWeb ? null : ApiConstants.googleClientIdWeb,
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
      await TokenStorageService.clearToken();
    } catch (e) {
      debugPrint('TokenStorageService clearToken warning: $e');
    }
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

    if (kIsWeb) {
      if (_isSupabaseReady) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('pending_web_google_oauth', true);
        if (!context.mounted) return;
        final completed = await signInWithSupabaseOAuth(context);
        if (completed || !context.mounted) return;
        await prefs.remove('pending_web_google_oauth');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Login Google di browser tidak selesai atau dibatalkan. Silakan coba lagi atau gunakan Email & Kata Sandi.',
              ),
              backgroundColor: Color(0xFFC62828),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
    }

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

    final desktopSession = googleProfile['supabase_session'];
    if (desktopSession is supa.Session &&
        desktopSession.accessToken.isNotEmpty &&
        context.mounted) {
      final completed = await _completeSupabaseSession(context, desktopSession);
      if (completed) return;
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal menyinkronkan profil akun Google dengan server.'),
            backgroundColor: Color(0xFFC62828),
          ),
        );
      }
      return;
    }

    if (!context.mounted) return;
    // Native Google ID tokens are verified by Laravel, which issues the Sanctum token.
    await _handleGoogleProfileSelected(context, googleProfile);
  }

  /// Flow OAuth browser penuh via Supabase Auth (In-App Browser / Chrome Custom Tab).
  static Future<bool> signInWithSupabaseOAuth(BuildContext context) async {
    if (!_isSupabaseReady) return false;

    StreamSubscription<supa.AuthState>? sub;
    try {
      // Pastikan sesi Supabase lama dibersihkan sebelum memulai sesi OAuth baru.
      if (supa.Supabase.instance.client.auth.currentSession != null) {
        try {
          await supa.Supabase.instance.client.auth.signOut();
        } catch (_) {}
      }

      final completer = Completer<supa.Session?>();
      sub = supa.Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (data.session != null &&
            (data.event == supa.AuthChangeEvent.signedIn ||
                data.event == supa.AuthChangeEvent.tokenRefreshed ||
                data.event == supa.AuthChangeEvent.userUpdated) &&
            !completer.isCompleted) {
          completer.complete(data.session);
        }
      });

      final launched = await supa.Supabase.instance.client.auth.signInWithOAuth(
        supa.OAuthProvider.google,
        redirectTo: kIsWeb ? Uri.base.origin : ApiConstants.supabaseRedirectUrl,
        authScreenLaunchMode: kIsWeb
            ? supa.LaunchMode.platformDefault
            : supa.LaunchMode.inAppBrowserView,
      );
      if (!launched) {
        return false;
      }

      final session = await completer.future.timeout(
        const Duration(seconds: 90),
        onTimeout: () => null,
      );
      if (session != null && context.mounted) {
        return await _completeSupabaseSession(context, session);
      }
      return false;
    } catch (e) {
      debugPrint('Supabase OAuth error: $e');
      return false;
    } finally {
      await sub?.cancel();
    }
  }

  /// Menyelesaikan sesi OAuth Google di Flutter Web setelah browser redirect kembali.
  static Future<bool> completePendingWebOAuth(BuildContext context) async {
    if (!kIsWeb || !_isSupabaseReady) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final isPending = prefs.getBool('pending_web_google_oauth') ?? false;
      final session = supa.Supabase.instance.client.auth.currentSession;
      if (!isPending && session == null) return false;
      await prefs.remove('pending_web_google_oauth');
      if (session == null || session.accessToken.isEmpty || !context.mounted) {
        return false;
      }
      return await _completeSupabaseSession(context, session);
    } catch (e) {
      debugPrint('completePendingWebOAuth error: $e');
      return false;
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
          .timeout(const Duration(seconds: 28));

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
        await _fallbackToInAppGoogleOAuth(context);
      }
      return null;
    } catch (e) {
      debugPrint('Google Sign-In unexpected error: $e');
      if (context.mounted) {
        await _fallbackToInAppGoogleOAuth(context);
      }
      return null;
    }
  }

  /// Jika Google Play Services native di Android gagal (misalnya Error 10 / belum ada Play Services),
  /// alihkan ke login Google resmi melalui In-App Browser (Supabase OAuth + deep link APK).
  static Future<void> _fallbackToInAppGoogleOAuth(BuildContext context) async {
    if (_isSupabaseReady) {
      final completed = await signInWithSupabaseOAuth(context);
      if (completed || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Login Google tidak selesai atau dibatalkan. Silakan coba lagi atau gunakan Email & Kata Sandi.',
          ),
          backgroundColor: Color(0xFFC62828),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Login Google gagal dimuat di perangkat ini. Silakan gunakan login Email & Kata Sandi.',
        ),
        backgroundColor: Color(0xFFC62828),
        behavior: SnackBarBehavior.floating,
      ),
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
      final authResponse = await AuthApiClient.instance.postJson(
        Uri.parse('$baseUrl/api/auth/google'),
        body: {'id_token': idToken},
        timeout: const Duration(seconds: 28),
      );

      if (authResponse.statusCode >= 500) {
        safelyCloseDialog();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Server sedang mengalami gangguan saat memverifikasi Google. Silakan coba lagi.',
              ),
              backgroundColor: Color(0xFFC62828),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      Map<String, dynamic> authBody = {};
      try {
        final decodedBody = jsonDecode(authResponse.body);
        if (decodedBody is Map<String, dynamic>) {
          authBody = decodedBody;
        }
      } on FormatException {
        safelyCloseDialog();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Respons server tidak valid (HTTP ${authResponse.statusCode}). Silakan coba lagi.',
              ),
              backgroundColor: const Color(0xFFC62828),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      final authData = authBody['data'] is Map<String, dynamic>
          ? authBody['data'] as Map<String, dynamic>
          : <String, dynamic>{};
      if ((authResponse.statusCode != 200 && authResponse.statusCode != 201) ||
          authBody['success'] != true ||
          (authData['token'] ?? '').toString().trim().isEmpty) {
        safelyCloseDialog();
        final msg = authResponse.statusCode >= 500
            ? 'Server sedang mengalami gangguan saat memverifikasi Google. Silakan coba lagi.'
            : (authBody['message']?.toString() ??
                  'Otentikasi Google ditolak oleh server.');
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

      final userRecord = authData['user'] is Map<String, dynamic>
          ? authData['user'] as Map<String, dynamic>
          : <String, dynamic>{};
      final token = authData['token'].toString();
      if (userRecord['email'] == null || userRecord['id'] == null) {
        throw const FormatException('Google login response omitted user data');
      }
      final userRole = (userRecord['role'] ?? 'user').toString();
      final resolvedUserId = (userRecord['id'] ?? '').toString();
      final resolvedName = (userRecord['name'] ?? name).toString();
      final resolvedEmail = (userRecord['email'] ?? email)
          .toString()
          .trim()
          .toLowerCase();
      final resolvedNip = (userRecord['nip'] ?? '').toString();
      final resolvedJabatan = (userRecord['jabatan'] ?? 'Penyuluh Kehutanan')
          .toString();
      final resolvedWilayah = (userRecord['wilayah'] ?? 'CDK Wilayah Garut')
          .toString();
      final resolvedWa = (userRecord['whatsapp_number'] ?? '').toString();
      final resolvedAvatar = (userRecord['avatar'] ?? avatar).toString();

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
        final message = e is TimeoutException
            ? 'Server terlalu lama memverifikasi akun Google. Silakan coba lagi.'
            : e is http.ClientException &&
                  AuthApiClient.isNetworkUnavailable(e.message)
            ? 'Jaringan atau DNS sedang tidak tersedia. Periksa koneksi lalu coba lagi.'
            : e is http.ClientException
            ? 'Server tidak dapat dijangkau saat memverifikasi Google.'
            : e is FormatException
            ? 'Server mengirim respons yang tidak valid. Silakan coba lagi.'
            : 'Terjadi kendala saat memverifikasi akun Google.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: const Color(0xFFC62828),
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
      final response = await AuthApiClient.instance.postJson(
        Uri.parse('$baseUrl/api/auth/google'),
        body: {
          'id_token': idToken,
          'nip': nip,
          'jabatan': jabatan,
          'wilayah': wilayah,
          'whatsapp_number': wa,
        },
        timeout: const Duration(seconds: 28),
      );

      if (response.statusCode >= 500) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Server sedang mengalami gangguan saat memverifikasi Google.',
              ),
              backgroundColor: Color(0xFFC62828),
            ),
          );
        }
        return;
      }

      final decodedData = jsonDecode(response.body);
      final resData = decodedData is Map<String, dynamic>
          ? decodedData
          : <String, dynamic>{};
      final responseData = resData['data'] is Map<String, dynamic>
          ? resData['data'] as Map<String, dynamic>
          : <String, dynamic>{};
      if ((response.statusCode != 200 && response.statusCode != 201) ||
          resData['success'] != true ||
          (responseData['token'] ?? '').toString().trim().isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                response.statusCode >= 500
                    ? 'Server sedang mengalami gangguan saat memverifikasi Google.'
                    : (resData['message']?.toString() ??
                          'Pendaftaran Google gagal diverifikasi.'),
              ),
              backgroundColor: const Color(0xFFC62828),
            ),
          );
        }
        return;
      }

      final token = responseData['token'].toString();
      final user = responseData['user'] is Map<String, dynamic>
          ? responseData['user'] as Map<String, dynamic>
          : <String, dynamic>{};
      if (user['email'] == null || user['id'] == null) {
        throw const FormatException('Google registration response omitted user data');
      }
      final userRole = (user['role'] ?? 'user').toString();
      final userId = (user['id'] ?? '').toString();

      final prefs = await SharedPreferences.getInstance();
      await _persistSession(
        prefs: prefs,
        token: token,
        userId: userId,
        name: (user['name'] ?? name).toString(),
        email: (user['email'] ?? email).toString().trim().toLowerCase(),
        role: userRole,
        nip: (user['nip'] ?? nip).toString(),
        jabatan: (user['jabatan'] ?? jabatan).toString(),
        wilayah: (user['wilayah'] ?? wilayah).toString(),
        whatsapp: (user['whatsapp_number'] ?? wa).toString(),
        avatar: (user['avatar'] ?? avatar).toString(),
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
        final message = e is TimeoutException
            ? 'Server terlalu lama memverifikasi pendaftaran Google.'
            : e is http.ClientException &&
                  AuthApiClient.isNetworkUnavailable(e.message)
            ? 'Jaringan atau DNS sedang tidak tersedia. Periksa koneksi lalu coba lagi.'
            : e is http.ClientException
            ? 'Server tidak dapat dijangkau saat mendaftarkan akun Google.'
            : 'Terjadi kendala saat mendaftarkan akun Google.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: Color(0xFFC62828)),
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

    await NotificationService.instance.resetForAccountSwitch();
    await TokenStorageService.setToken(token);
    if (userId.isNotEmpty) {
      await prefs.setString('user_id', userId);
    } else {
      await prefs.remove('user_id');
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
