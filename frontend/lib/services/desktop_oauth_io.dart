import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;
import 'package:url_launcher/url_launcher.dart';

/// Melakukan alur otentikasi resmi Google OAuth 2.0 Loopback di Desktop
/// melalui Supabase Auth PKCE, sehingga tidak membutuhkan client_secret di klien
/// dan terhindar dari error `redirect_uri_mismatch` di Google Cloud Console.
Future<Map<String, dynamic>?> performDesktopGoogleOAuth(
  BuildContext context,
) async {
  HttpServer? server;
  try {
    supa.SupabaseClient client;
    try {
      client = supa.Supabase.instance.client;
    } catch (_) {
      throw Exception('Layanan autentikasi belum siap. Silakan coba lagi.');
    }

    if (client.auth.currentSession != null) {
      try {
        await client.auth.signOut();
      } catch (_) {}
    }

    // 1. Jalankan server lokal loopback untuk menerima callback redirect dari Supabase Auth
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8085);
    } catch (_) {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }

    final port = server.port;
    final redirectUri = 'http://localhost:$port';

    // 2. Minta URL Google OAuth PKCE resmi dari Supabase Auth
    final oauthResponse = await client.auth.getOAuthSignInUrl(
      provider: supa.OAuthProvider.google,
      redirectTo: redirectUri,
      queryParams: const {'prompt': 'select_account'},
    );
    final authUri = Uri.parse(oauthResponse.url);

    // 3. Buka browser default sistem (gunakan url_launcher agar karakter '&' aman di Windows cmd)
    bool opened = false;
    try {
      opened = await launchUrl(authUri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('launchUrl error: $e');
    }

    if (!opened && Platform.isLinux) {
      try {
        final res = await Process.run('xdg-open', [oauthResponse.url]);
        if (res.exitCode == 0) opened = true;
      } catch (_) {}
    } else if (!opened && Platform.isMacOS) {
      try {
        final res = await Process.run('open', [oauthResponse.url]);
        if (res.exitCode == 0) opened = true;
      } catch (_) {}
    }

    if (!opened) {
      throw Exception(
        'Tidak dapat membuka browser sistem untuk otentikasi Google.',
      );
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Membuka browser untuk login dengan Akun Google...'),
          duration: Duration(seconds: 4),
          backgroundColor: Color(0xFF1E88E5),
        ),
      );
    }

    // 4. Tunggu callback dari Supabase Auth ke localhost:<port>
    Uri? callbackUri;
    String? error;

    await Future(() async {
      await for (final request in server!) {
        if (request.uri.path == '/favicon.ico') {
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
          continue;
        }

        final params = request.uri.queryParameters;
        final code = params['code'];
        error = params['error_description'] ?? params['error'];

        final isSuccess = code != null && code.isNotEmpty && error == null;
        if (isSuccess) {
          callbackUri = Uri.parse('$redirectUri${request.uri}');
        }

        request.response.headers.contentType = ContentType.html;
        if (isSuccess) {
          request.response.write('''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Login Berhasil - Phonebook Kehutanan</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; background: #f0fdf4; }
    .card { background: white; padding: 36px 48px; border-radius: 16px; box-shadow: 0 10px 25px rgba(0,0,0,0.06); text-align: center; border: 1px solid #dcfce7; max-width: 420px; }
    h2 { color: #15803d; margin: 0 0 10px 0; font-size: 22px; }
    p { color: #4b5563; font-size: 14.5px; line-height: 1.5; margin: 0; }
  </style>
</head>
<body>
  <div class="card">
    <h2>✓ Berhasil Masuk</h2>
    <p>Akun Google berhasil terhubung. Anda dapat menutup tab ini dan kembali ke aplikasi <strong>Phonebook Kehutanan</strong>.</p>
  </div>
</body>
</html>
''');
        } else {
          final safeError = const HtmlEscape().convert(error ?? 'Dibatalkan');
          request.response.write('''
<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><title>Login Gagal</title></head>
<body style="font-family: sans-serif; padding: 30px;">
  <h3 style="color: #b91c1c;">Gagal Login: $safeError</h3>
  <p>Silakan kembali ke aplikasi.</p>
</body>
</html>
''');
        }
        await request.response.close();
        break;
      }
    }).timeout(
      const Duration(minutes: 2),
      onTimeout: () => throw Exception('Waktu login habis atau dibatalkan.'),
    );

    if (callbackUri == null) {
      throw Exception(error ?? 'Otorisasi Google dibatalkan atau kode tidak ditemukan.');
    }

    // 5. Tukar kode PKCE menjadi Session resmi via Supabase Auth
    final sessionResponse = await client.auth.getSessionFromUrl(callbackUri!);
    final session = sessionResponse.session;

    if (session.accessToken.isEmpty) {
      throw Exception('Gagal memperoleh sesi login dari server.');
    }

    return {
      'supabase_session': session,
    };
  } catch (e) {
    debugPrint('Desktop Google OAuth error: $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Login Google Desktop gagal: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
    return null;
  } finally {
    await server?.close(force: true);
  }
}
