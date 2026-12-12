// ============================================================================
// [HALAMAN REGISTER - REDESIGN UI "MODERN SOFT GREEN"]
// File: lib/pages/login/register.dart
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../../services/google_auth_service.dart';
import '../../services/laporan_service.dart';
import '../home/home.dart';
import 'login.dart';
import 'verify_email_page.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _nipController = TextEditingController();
  final _jabatanController = TextEditingController(text: 'Penyuluh Kehutanan');
  final _wilayahController = TextEditingController(text: 'CDK Wilayah Garut');
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLoading = false;
  bool _isGoogleLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _whatsappController.dispose();
    _nipController.dispose();
    _jabatanController.dispose();
    _wilayahController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading || _isGoogleLoading) return;
    setState(() {
      _isGoogleLoading = true;
    });

    try {
      LaporanService.clearCache();
      await GoogleAuthService.signInWithGoogle(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kendala daftar dengan Google: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isGoogleLoading = false;
        });
      }
    }
  }

  Future<void> _register() async {
    if (_isLoading || _isGoogleLoading) return;
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
    });

    final inputName = _nameController.text.trim();
    final inputEmail = _emailController.text.trim().toLowerCase();
    final inputWhatsapp = _whatsappController.text.trim();
    final inputNip = _nipController.text.trim();
    final inputJabatan = _jabatanController.text.trim();
    final inputWilayah = _wilayahController.text.trim();
    final inputPassword = _passwordController.text;
    final inputConfirmPassword = _confirmPasswordController.text;

    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.registerUrl),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'name': inputName,
              'email': inputEmail,
              'whatsapp_number': inputWhatsapp,
              'nip': inputNip,
              'jabatan': inputJabatan,
              'wilayah': inputWilayah,
              'password': inputPassword,
              'password_confirmation': inputConfirmPassword,
            }),
          )
          .timeout(const Duration(seconds: 25));

      Map<String, dynamic> data = {};
      try {
        final dynamic decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          data = decoded;
        }
      } on FormatException {
        if (!mounted) return;
        _showErrorSnackBar(
          'Respons server tidak valid (HTTP ${response.statusCode}). Silakan coba beberapa saat lagi.',
        );
        return;
      }

      if (!mounted) return;

      if ((response.statusCode == 200 || response.statusCode == 201) &&
          data['success'] == true) {
        if (data['requires_verification'] == true ||
            data['data']?['token'] == null) {
          final targetEmail =
              (data['data']?['email'] ?? inputEmail).toString().trim().toLowerCase();
          final expiresMinutes = int.tryParse(
                (data['data']?['expires_in_minutes'] ?? 10).toString(),
              ) ??
              10;

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                (data['message'] ??
                        'Kode verifikasi 6 digit telah dikirim ke $targetEmail.')
                    .toString(),
              ),
              backgroundColor: kPrimaryGreen,
            ),
          );

          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => VerifyEmailPage(
                email: targetEmail,
                expiresInMinutes: expiresMinutes,
              ),
            ),
          );
          return;
        }

        final prefs = await SharedPreferences.getInstance();
        final Map<String, dynamic> userMap =
            data['data']['user'] is Map<String, dynamic>
                ? data['data']['user'] as Map<String, dynamic>
                : <String, dynamic>{};

        await saveAuthenticatedUserSession(
          prefs,
          token: data['data']['token'].toString(),
          userMap: userMap,
          fallbackEmail: inputEmail,
          fallbackName: inputName,
          fallbackNip: inputNip,
          fallbackJabatan: inputJabatan,
          fallbackWilayah: inputWilayah,
          fallbackWhatsapp: inputWhatsapp,
        );

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pendaftaran berhasil! Selamat datang di Phonebook.'),
            backgroundColor: kPrimaryGreen,
          ),
        );

        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const HomePage()),
          (route) => false,
        );
        return;
      }

      if (response.statusCode == 422) {
        final errorMsg = _extractValidationError(data);
        _showErrorSnackBar(errorMsg);
        return;
      }

      final message = (data['message'] ?? '').toString().trim();
      _showErrorSnackBar(
        message.isNotEmpty
            ? message
            : 'Pendaftaran gagal (kode ${response.statusCode}). Silakan coba lagi.',
      );
    } on TimeoutException {
      if (!mounted) return;
      _showErrorSnackBar(
        'Waktu koneksi ke server habis. Periksa koneksi internet Anda lalu coba lagi.',
      );
    } on SocketException {
      if (!mounted) return;
      _showErrorSnackBar(
        'Tidak dapat terhubung ke server. Pastikan perangkat terhubung ke internet.',
      );
    } on HandshakeException {
      if (!mounted) return;
      _showErrorSnackBar(
        'Koneksi aman (SSL/TLS) gagal. Periksa tanggal & waktu perangkat Anda.',
      );
    } catch (e) {
      if (!mounted) return;
      _showErrorSnackBar('Gagal mendaftar ke server. Silakan coba lagi.');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  String _extractValidationError(Map<String, dynamic> data) {
    final errors = data['errors'];
    if (errors is Map) {
      for (final value in errors.values) {
        if (value is List && value.isNotEmpty) {
          return value.first.toString();
        }
        if (value != null && value.toString().trim().isNotEmpty) {
          return value.toString().trim();
        }
      }
    }
    final msg = (data['message'] ?? '').toString().trim();
    return msg.isNotEmpty ? msg : 'Data pendaftaran tidak valid. Periksa kembali isian Anda.';
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 14.5)),
        backgroundColor: Colors.red.shade700,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121814) : kBackground;

    return Scaffold(
      backgroundColor: bgColor,
      body: Stack(
        children: [
          const SoftGreenDecoration(),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: _buildRegisterCard(isDark),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterCard(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : kLightGreen.withValues(alpha: 0.6);
    final inputStyle = TextStyle(
      fontSize: 16,
      color: isDark ? Colors.white : kTextMain,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: kPrimaryGreen.withValues(alpha: isDark ? 0.22 : 0.10),
            blurRadius: 32,
            spreadRadius: 0,
            offset: const Offset(0, 14),
          ),
        ],
        border: Border.all(color: borderCol, width: 1),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(isDark),
            const SizedBox(height: 26),
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'Nama Lengkap & Gelar',
                icon: Icons.badge_outlined,
                isDark: isDark,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Nama lengkap wajib diisi';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'Email',
                icon: Icons.email_outlined,
                isDark: isDark,
              ),
              validator: (val) {
                final text = (val ?? '').trim();
                if (text.isEmpty) return 'Email wajib diisi';
                final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
                if (!emailRegex.hasMatch(text)) {
                  return 'Format email tidak valid';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _whatsappController,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'Nomor WhatsApp / HP Aktif',
                hintText: '08xxxxxxxxxx',
                icon: Icons.phone_outlined,
                isDark: isDark,
              ),
              validator: (val) {
                final text = (val ?? '').trim();
                if (text.isEmpty) {
                  return 'Nomor WhatsApp / HP aktif wajib diisi';
                }
                if (text.length < 9) {
                  return 'Nomor WhatsApp terlalu pendek';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nipController,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'NIP (Opsional)',
                hintText: 'Kosongkan jika non-ASN',
                icon: Icons.pin_outlined,
                isDark: isDark,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _jabatanController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'Jabatan',
                icon: Icons.work_outline_rounded,
                isDark: isDark,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Jabatan wajib diisi';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _wilayahController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'Wilayah Kerja / Instansi',
                icon: Icons.location_city_outlined,
                isDark: isDark,
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Wilayah kerja wajib diisi';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.next,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: 'Password',
                icon: Icons.lock_outline,
                isDark: isDark,
                suffix: IconButton(
                  tooltip: _obscurePassword
                      ? 'Tampilkan password'
                      : 'Sembunyikan password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: isDark ? const Color(0xFF81C784) : kSecondaryGreen,
                    size: 24,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
              validator: (val) {
                if (val == null || val.isEmpty) {
                  return 'Password wajib diisi';
                }
                if (val.length < 8) {
                  return 'Password minimal 8 karakter';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _confirmPasswordController,
              obscureText: _obscureConfirmPassword,
              textInputAction: TextInputAction.done,
              style: inputStyle,
              onFieldSubmitted: (_) {
                if (!_isLoading && !_isGoogleLoading) _register();
              },
              decoration: buildSoftGreenInputDecoration(
                label: 'Konfirmasi Password',
                icon: Icons.lock_reset_outlined,
                isDark: isDark,
                suffix: IconButton(
                  tooltip: _obscureConfirmPassword
                      ? 'Tampilkan password'
                      : 'Sembunyikan password',
                  icon: Icon(
                    _obscureConfirmPassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: isDark ? const Color(0xFF81C784) : kSecondaryGreen,
                    size: 24,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscureConfirmPassword = !_obscureConfirmPassword;
                    });
                  },
                ),
              ),
              validator: (val) {
                if (val == null || val.isEmpty) {
                  return 'Konfirmasi password wajib diisi';
                }
                if (val != _passwordController.text) {
                  return 'Konfirmasi password tidak cocok';
                }
                return null;
              },
            ),
            const SizedBox(height: 26),
            _buildRegisterButton(),
            const SizedBox(height: 22),
            _buildOrDivider(isDark),
            const SizedBox(height: 22),
            _buildGoogleButton(isDark),
            const SizedBox(height: 20),
            _buildLoginLink(isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: 'Kembali ke Login',
            onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
            style: IconButton.styleFrom(
              backgroundColor: isDark
                  ? const Color(0xFF243329)
                  : kLightGreen.withValues(alpha: 0.45),
              foregroundColor: isDark ? const Color(0xFF81C784) : kDarkGreen,
            ),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.asset(
            'assets/images/logo_phonebook.jpeg',
            width: 88,
            height: 88,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) {
              return Container(
                width: 88,
                height: 88,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: kLightGreen.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.forest_outlined,
                  size: 48,
                  color: kPrimaryGreen,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'DAFTAR AKUN',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w800,
            letterSpacing: 2.2,
            color: isDark ? Colors.white : kDarkGreen,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF26352B)
                : kLightGreen.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'Aplikasi Pelaporan Kehutanan',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: isDark ? const Color(0xFF81C784) : kSecondaryGreen,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRegisterButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: kPrimaryGreen,
          foregroundColor: Colors.white,
          disabledBackgroundColor: kPrimaryGreen.withValues(alpha: 0.6),
          disabledForegroundColor: Colors.white70,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 2,
          shadowColor: kPrimaryGreen.withValues(alpha: 0.35),
        ),
        onPressed: (_isLoading || _isGoogleLoading) ? null : _register,
        child: _isLoading
            ? const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: Colors.white,
                ),
              )
            : const Text(
                'DAFTAR',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16.5,
                  letterSpacing: 1.2,
                ),
              ),
      ),
    );
  }

  Widget _buildOrDivider(bool isDark) {
    final divColor = isDark ? const Color(0xFF2E3D34) : kLightGreen;
    return Row(
      children: [
        Expanded(child: Divider(color: divColor, thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'ATAU',
            style: TextStyle(
              color: isDark ? Colors.white60 : kTextSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
            ),
          ),
        ),
        Expanded(child: Divider(color: divColor, thickness: 1)),
      ],
    );
  }

  Widget _buildGoogleButton(bool isDark) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: OutlinedButton(
        onPressed: (_isLoading || _isGoogleLoading) ? null : _handleGoogleSignIn,
        style: OutlinedButton.styleFrom(
          backgroundColor: isDark ? const Color(0xFF243329) : Colors.white,
          foregroundColor: isDark ? Colors.white : kTextMain,
          side: BorderSide(
            color: _isGoogleLoading
                ? kPrimaryGreen
                : (isDark ? const Color(0xFF2E3D34) : kLightGreen),
            width: 1.2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: _isGoogleLoading
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Menghubungkan Akun Google...',
                    style: TextStyle(
                      color: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                ],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const GoogleLogoWidget(size: 24),
                  const SizedBox(width: 12),
                  Text(
                    'Daftar dengan Google',
                    style: TextStyle(
                      color: isDark ? Colors.white : kTextMain,
                      fontWeight: FontWeight.bold,
                      fontSize: 15.5,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildLoginLink(bool isDark) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Sudah punya akun? ',
          style: TextStyle(
            fontSize: 15,
            color: isDark ? Colors.white70 : kTextSecondary,
          ),
        ),
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            'Masuk',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
            ),
          ),
        ),
      ],
    );
  }
}
