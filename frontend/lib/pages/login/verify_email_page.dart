// ============================================================================
// [HALAMAN VERIFIKASI EMAIL - REDESIGN UI "MODERN SOFT GREEN"]
// File: lib/pages/login/verify_email_page.dart
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../home/home.dart';
import 'login.dart';

class VerifyEmailPage extends StatefulWidget {
  final String email;
  final int expiresInMinutes;

  const VerifyEmailPage({
    super.key,
    required this.email,
    this.expiresInMinutes = 10,
  });

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();

  bool _isVerifying = false;
  bool _isResending = false;
  int _cooldownSeconds = 60;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    _startCooldown(60);
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    if (seconds <= 0) {
      if (mounted) setState(() => _cooldownSeconds = 0);
      return;
    }
    setState(() {
      _cooldownSeconds = seconds;
    });
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() {
          _cooldownSeconds = 0;
        });
      } else {
        setState(() {
          _cooldownSeconds--;
        });
      }
    });
  }

  Future<void> _verifyCode() async {
    if (_isVerifying || _isResending) return;
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isVerifying = true;
    });

    final code = _codeController.text.trim();
    final email = widget.email.trim().toLowerCase();

    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.verifyEmailCodeUrl),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'email': email,
              'code': code,
            }),
          )
          .timeout(const Duration(seconds: 25));

      final dynamic decoded = jsonDecode(response.body);
      final Map<String, dynamic> data =
          decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

      if (!mounted) return;

      if (response.statusCode == 200 &&
          data['success'] == true &&
          data['data']?['token'] != null) {
        final prefs = await SharedPreferences.getInstance();
        final Map<String, dynamic> userMap =
            data['data']['user'] is Map<String, dynamic>
                ? data['data']['user'] as Map<String, dynamic>
                : <String, dynamic>{};

        await saveAuthenticatedUserSession(
          prefs,
          token: data['data']['token'].toString(),
          userMap: userMap,
          fallbackEmail: email,
        );

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Email berhasil diverifikasi! Selamat datang di Phonebook.'),
            backgroundColor: kPrimaryGreen,
          ),
        );

        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const HomePage()),
          (route) => false,
        );
        return;
      }

      final message = _extractErrorMessage(
        data,
        fallback: 'Kode verifikasi tidak valid atau kedaluwarsa.',
      );
      _showSnackBar(message, isError: true);
    } on TimeoutException {
      if (!mounted) return;
      _showSnackBar(
        'Waktu koneksi ke server habis. Periksa koneksi internet Anda.',
        isError: true,
      );
    } on SocketException {
      if (!mounted) return;
      _showSnackBar(
        'Tidak dapat terhubung ke server. Pastikan perangkat terhubung ke internet.',
        isError: true,
      );
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Terjadi kesalahan saat verifikasi: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isVerifying = false;
        });
      }
    }
  }

  Future<void> _resendCode() async {
    if (_isVerifying || _isResending || _cooldownSeconds > 0) return;

    setState(() {
      _isResending = true;
    });

    final email = widget.email.trim().toLowerCase();

    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.resendVerificationCodeUrl),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'email': email}),
          )
          .timeout(const Duration(seconds: 25));

      final dynamic decoded = jsonDecode(response.body);
      final Map<String, dynamic> data =
          decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

      if (!mounted) return;

      if (response.statusCode == 200 && data['success'] == true) {
        _startCooldown(60);
        _showSnackBar(
          (data['message'] ?? 'Kode verifikasi baru telah dikirim ke email Anda.').toString(),
          isError: false,
        );
        return;
      }

      if (response.statusCode == 429 && data['retry_after'] != null) {
        final retryAfter = int.tryParse(data['retry_after'].toString()) ?? 60;
        _startCooldown(retryAfter);
      }

      _showSnackBar(
        _extractErrorMessage(
          data,
          fallback: 'Gagal mengirim ulang kode verifikasi.',
        ),
        isError: true,
      );
    } on TimeoutException {
      if (!mounted) return;
      _showSnackBar(
        'Waktu koneksi habis saat mengirim ulang kode.',
        isError: true,
      );
    } on SocketException {
      if (!mounted) return;
      _showSnackBar(
        'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.',
        isError: true,
      );
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Terjadi kesalahan: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isResending = false;
        });
      }
    }
  }

  String _extractErrorMessage(
    Map<String, dynamic> data, {
    required String fallback,
  }) {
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
    return msg.isNotEmpty ? msg : fallback;
  }

  void _showSnackBar(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 14.5)),
        backgroundColor: isError ? Colors.red.shade700 : kPrimaryGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121814) : kBackground;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : kLightGreen.withValues(alpha: 0.6);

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
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: kPrimaryGreen.withValues(
                            alpha: isDark ? 0.22 : 0.10,
                          ),
                          blurRadius: 32,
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
                          Align(
                            alignment: Alignment.centerLeft,
                            child: IconButton(
                              tooltip: 'Kembali',
                              onPressed: _isVerifying
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              style: IconButton.styleFrom(
                                backgroundColor: isDark
                                    ? const Color(0xFF243329)
                                    : kLightGreen.withValues(alpha: 0.45),
                                foregroundColor: isDark
                                    ? const Color(0xFF81C784)
                                    : kDarkGreen,
                              ),
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Center(
                            child: Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF243329)
                                    : kLightGreen.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.mark_email_read_outlined,
                                size: 44,
                                color: isDark
                                    ? const Color(0xFF81C784)
                                    : kPrimaryGreen,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'VERIFIKASI EMAIL',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.8,
                              color: isDark ? Colors.white : kDarkGreen,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Masukkan 6 digit kode verifikasi yang telah dikirim ke:',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.45,
                              color: isDark ? Colors.white70 : kTextSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF26352B)
                                  : kLightGreen.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              widget.email,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? const Color(0xFF81C784)
                                    : kDarkGreen,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Kode berlaku selama ${widget.expiresInMinutes} menit. Cek juga folder Spam jika belum terlihat.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: isDark ? Colors.white60 : kTextSecondary,
                            ),
                          ),
                          const SizedBox(height: 24),
                          TextFormField(
                            controller: _codeController,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            textInputAction: TextInputAction.done,
                            maxLength: 6,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 10,
                              color: isDark ? Colors.white : kTextMain,
                            ),
                            onFieldSubmitted: (_) {
                              if (!_isVerifying && !_isResending) {
                                _verifyCode();
                              }
                            },
                            decoration: buildSoftGreenInputDecoration(
                              label: 'Kode Verifikasi (6 Digit)',
                              hintText: '000000',
                              icon: Icons.verified_user_outlined,
                              isDark: isDark,
                            ).copyWith(
                              counterText: '',
                            ),
                            validator: (val) {
                              final cleaned = (val ?? '').trim();
                              if (cleaned.isEmpty) {
                                return 'Kode verifikasi wajib diisi';
                              }
                              if (cleaned.length != 6) {
                                return 'Masukkan tepat 6 digit angka';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kPrimaryGreen,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                    kPrimaryGreen.withValues(alpha: 0.6),
                                disabledForegroundColor: Colors.white70,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                elevation: 2,
                                shadowColor:
                                    kPrimaryGreen.withValues(alpha: 0.35),
                              ),
                              onPressed: (_isVerifying || _isResending)
                                  ? null
                                  : _verifyCode,
                              child: _isVerifying
                                  ? const SizedBox(
                                      width: 26,
                                      height: 26,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.4,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'VERIFIKASI & MASUK',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Center(
                            child: TextButton.icon(
                              onPressed: (_isVerifying ||
                                      _isResending ||
                                      _cooldownSeconds > 0)
                                  ? null
                                  : _resendCode,
                              icon: _isResending
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: isDark
                                            ? const Color(0xFF81C784)
                                            : kPrimaryGreen,
                                      ),
                                    )
                                  : const Icon(Icons.refresh_rounded, size: 20),
                              label: Text(
                                _cooldownSeconds > 0
                                    ? 'Kirim Ulang Kode ($_cooldownSeconds dtk)'
                                    : 'Kirim Ulang Kode',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: _cooldownSeconds > 0
                                      ? (isDark
                                          ? Colors.white38
                                          : kTextSecondary)
                                      : (isDark
                                          ? const Color(0xFF81C784)
                                          : kPrimaryGreen),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
