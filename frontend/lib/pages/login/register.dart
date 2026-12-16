// ============================================================================
// [HALAMAN REGISTER 2 LANGKAH - RAMAH PENGGUNA USIA 40-60 TAHUN]
// File: lib/pages/login/register.dart
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../../constants/employee_constants.dart';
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
  final _step1FormKey = GlobalKey<FormState>();
  final _step2FormKey = GlobalKey<FormState>();

  int _currentStep = 0; // 0 = Data Akun & Kontak, 1 = Data Kepegawaian

  // Langkah 1: Akun & Kontak
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // Langkah 2: Kepegawaian
  String _employmentStatus = 'PNS';
  final _nipController = TextEditingController();
  String _selectedPosition = EmployeeConstants.positions.first;
  final _customPositionController = TextEditingController();
  final _workUnitController =
      TextEditingController(text: EmployeeConstants.workUnits.first);
  final _rankGradeController = TextEditingController();

  bool _isLoading = false;
  bool _isGoogleLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _whatsappController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _nipController.dispose();
    _customPositionController.dispose();
    _workUnitController.dispose();
    _rankGradeController.dispose();
    super.dispose();
  }

  String get _resolvedPosition => _selectedPosition == 'Lainnya'
      ? _customPositionController.text.trim()
      : _selectedPosition;

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading || _isGoogleLoading) return;
    setState(() => _isGoogleLoading = true);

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
        setState(() => _isGoogleLoading = false);
      }
    }
  }

  void _goToStep2() {
    FocusScope.of(context).unfocus();
    if (_step1FormKey.currentState?.validate() ?? false) {
      setState(() => _currentStep = 1);
    }
  }

  void _backToStep1() {
    FocusScope.of(context).unfocus();
    setState(() => _currentStep = 0);
  }

  Future<void> _register() async {
    if (_isLoading || _isGoogleLoading) return;
    if (!(_step2FormKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);

    final inputName = _nameController.text.trim();
    final inputEmail = _emailController.text.trim().toLowerCase();
    final inputWhatsapp =
        EmployeeConstants.normalizeIndonesianPhone(_whatsappController.text);
    final inputNip = _nipController.text.replaceAll(RegExp(r'\s+'), '').trim();
    final inputPosition = _resolvedPosition;
    final inputWorkUnit = _workUnitController.text.trim();
    final inputRankGrade = _rankGradeController.text.trim();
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
              'phone': inputWhatsapp,
              'whatsapp_number': inputWhatsapp,
              'employment_status': _employmentStatus,
              'nip': inputNip.isNotEmpty ? inputNip : null,
              'position': inputPosition,
              'jabatan': inputPosition,
              'work_unit': inputWorkUnit,
              'wilayah': inputWorkUnit,
              'rank_grade': inputRankGrade.isNotEmpty ? inputRankGrade : null,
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
          final targetEmail = (data['data']?['email'] ?? inputEmail)
              .toString()
              .trim()
              .toLowerCase();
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
          fallbackEmploymentStatus: _employmentStatus,
          fallbackJabatan: inputPosition,
          fallbackWilayah: inputWorkUnit,
          fallbackRankGrade: inputRankGrade,
          fallbackWhatsapp: inputWhatsapp,
        );

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pendaftaran berhasil! Selamat datang di SIMPUL.'),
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
    } catch (_) {
      if (!mounted) return;
      _showErrorSnackBar('Gagal mendaftar ke server. Silakan coba lagi.');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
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
    return msg.isNotEmpty
        ? msg
        : 'Data pendaftaran tidak valid. Mohon periksa kembali isian Anda.';
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 15)),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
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
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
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

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: kPrimaryGreen.withValues(alpha: isDark ? 0.22 : 0.10),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
        ],
        border: Border.all(color: borderCol, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(isDark),
          const SizedBox(height: 20),
          _buildStepIndicator(isDark),
          const SizedBox(height: 22),
          if (_currentStep == 0) _buildStep1Form(isDark) else _buildStep2Form(isDark),
          if (_currentStep == 0) ...[
            const SizedBox(height: 22),
            _buildOrDivider(isDark),
            const SizedBox(height: 18),
            _buildGoogleButton(isDark),
          ],
          const SizedBox(height: 20),
          _buildLoginLink(isDark),
        ],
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
            onPressed: _isLoading
                ? null
                : () {
                    if (_currentStep == 1) {
                      _backToStep1();
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              backgroundColor: isDark
                  ? const Color(0xFF243329)
                  : kLightGreen.withValues(alpha: 0.45),
              foregroundColor: isDark ? const Color(0xFF81C784) : kDarkGreen,
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 24),
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.asset(
            'assets/images/logo_phonebook.jpeg',
            width: 72,
            height: 72,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: kLightGreen.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.forest_outlined, size: 40, color: kPrimaryGreen),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'DAFTAR AKUN PEGAWAI',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
            color: isDark ? Colors.white : kDarkGreen,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'SIMPUL • Cabang Dinas Kehutanan Wilayah V Garut',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: isDark ? const Color(0xFF81C784) : kSecondaryGreen,
          ),
        ),
      ],
    );
  }

  Widget _buildStepIndicator(bool isDark) {
    final activeColor = isDark ? const Color(0xFF81C784) : kPrimaryGreen;
    final inactiveBg = isDark ? const Color(0xFF26352B) : const Color(0xFFEAF2EC);
    final lineColor = _currentStep == 1 ? activeColor : (isDark ? const Color(0xFF2E3D34) : Colors.grey.shade300);

    Widget stepCircle(int stepIndex, String label) {
      final isActive = _currentStep == stepIndex;
      final isCompleted = _currentStep > stepIndex;
      return Expanded(
        child: Column(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: (isActive || isCompleted) ? activeColor : inactiveBg,
              ),
              child: isCompleted
                  ? const Icon(Icons.check_rounded, size: 20, color: Colors.white)
                  : Text(
                      '${stepIndex + 1}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isActive
                            ? (isDark ? const Color(0xFF121814) : Colors.white)
                            : (isDark ? Colors.white60 : Colors.grey.shade700),
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                color: isActive
                    ? (isDark ? Colors.white : kDarkGreen)
                    : (isDark ? Colors.white60 : kTextSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF17211B) : const Color(0xFFF3F8F4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFD5E6D9),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          stepCircle(0, 'Langkah 1\nData Akun & Kontak'),
          Padding(
            padding: const EdgeInsets.only(top: 17),
            child: Container(
              width: 36,
              height: 3,
              decoration: BoxDecoration(
                color: lineColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          stepCircle(1, 'Langkah 2\nData Kepegawaian'),
        ],
      ),
    );
  }

  Widget _buildFieldLabel(
    String label, {
    required bool isRequired,
    required bool isDark,
    String? helperBadge,
  }) {
    final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ),
          if (isRequired)
            const Text(
              ' *',
              style: TextStyle(
                color: Colors.red,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                helperBadge ?? '(Opsional)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white60 : Colors.grey.shade600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStep1Form(bool isDark) {
    final inputStyle = TextStyle(
      fontSize: 16,
      color: isDark ? Colors.white : kTextMain,
    );

    return Form(
      key: _step1FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tanda bintang merah (*) wajib diisi.',
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.white70 : Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Nama Lengkap + Gelar', isRequired: true, isDark: isDark),
          TextFormField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: 'Contoh: Budi Santoso, S.Hut.',
              icon: Icons.badge_outlined,
              isDark: isDark,
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            validator: (val) {
              if (val == null || val.trim().isEmpty) {
                return 'Nama lengkap beserta gelar wajib diisi.';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Email Aktif', isRequired: true, isDark: isDark),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: 'Contoh: nama@gmail.com',
              icon: Icons.email_outlined,
              isDark: isDark,
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            validator: EmployeeConstants.validateEmail,
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Nomor WhatsApp Aktif', isRequired: true, isDark: isDark),
          TextFormField(
            controller: _whatsappController,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: '081234567890 atau 6281234567890',
              icon: Icons.phone_outlined,
              isDark: isDark,
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            validator: (val) => EmployeeConstants.validateIndonesianPhone(val),
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Password (Minimal 8 Karakter)', isRequired: true, isDark: isDark),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.next,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: 'Masukkan minimal 8 karakter',
              icon: Icons.lock_outline,
              isDark: isDark,
              suffix: IconButton(
                tooltip: _obscurePassword ? 'Tampilkan password' : 'Sembunyikan password',
                icon: Icon(
                  _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: isDark ? const Color(0xFF81C784) : kSecondaryGreen,
                  size: 24,
                ),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            validator: (val) {
              if (val == null || val.isEmpty) {
                return 'Password wajib diisi.';
              }
              if (val.length < 8) {
                return 'Password minimal harus 8 karakter.';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Konfirmasi Password', isRequired: true, isDark: isDark),
          TextFormField(
            controller: _confirmPasswordController,
            obscureText: _obscureConfirmPassword,
            textInputAction: TextInputAction.done,
            style: inputStyle,
            onFieldSubmitted: (_) => _goToStep2(),
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: 'Ketik ulang password yang sama',
              icon: Icons.lock_reset_outlined,
              isDark: isDark,
              suffix: IconButton(
                tooltip: _obscureConfirmPassword ? 'Tampilkan password' : 'Sembunyikan password',
                icon: Icon(
                  _obscureConfirmPassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: isDark ? const Color(0xFF81C784) : kSecondaryGreen,
                  size: 24,
                ),
                onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
              ),
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            validator: (val) {
              if (val == null || val.isEmpty) {
                return 'Konfirmasi password wajib diisi.';
              }
              if (val != _passwordController.text) {
                return 'Konfirmasi password tidak cocok dengan password di atas.';
              }
              return null;
            },
          ),
          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimaryGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 2,
              ),
              onPressed: (_isLoading || _isGoogleLoading) ? null : _goToStep2,
              icon: const Icon(Icons.arrow_forward_rounded, size: 22),
              label: const Text(
                'Lanjut ke Data Kepegawaian',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Form(bool isDark) {
    final inputStyle = TextStyle(
      fontSize: 16,
      color: isDark ? Colors.white : kTextMain,
    );
    final requiresNip = EmployeeConstants.requiresNip(_employmentStatus);
    final dropdownBg = isDark ? const Color(0xFF243329) : Colors.white;

    return Form(
      key: _step2FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildFieldLabel('Status Kepegawaian', isRequired: true, isDark: isDark),
          DropdownButtonFormField<String>(
            initialValue: _employmentStatus,
            dropdownColor: dropdownBg,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              icon: Icons.assignment_ind_outlined,
              isDark: isDark,
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            items: EmployeeConstants.employmentStatuses
                .map((status) => DropdownMenuItem(value: status, child: Text(status)))
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _employmentStatus = value;
                });
              }
            },
          ),
          const SizedBox(height: 16),

          _buildFieldLabel(
            'NIP / NI PPPK (18 Digit Angka)',
            isRequired: requiresNip,
            isDark: isDark,
          ),
          TextFormField(
            controller: _nipController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            maxLength: 18,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(18),
            ],
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: requiresNip
                  ? 'Contoh: 198501012010011001'
                  : 'Kosongkan jika belum memiliki NIP',
              icon: Icons.pin_outlined,
              isDark: isDark,
            ).copyWith(
              floatingLabelBehavior: FloatingLabelBehavior.never,
              helperText: requiresNip
                  ? 'Wajib 18 digit angka tanpa spasi untuk $_employmentStatus.'
                  : 'Opsional untuk pegawai Non-ASN.',
              helperStyle: TextStyle(
                fontSize: 12.5,
                color: isDark ? Colors.white60 : Colors.grey.shade600,
              ),
            ),
            validator: (val) => EmployeeConstants.validateNip(
              val,
              employmentStatus: _employmentStatus,
            ),
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Jabatan', isRequired: true, isDark: isDark),
          DropdownButtonFormField<String>(
            initialValue: _selectedPosition,
            isExpanded: true,
            dropdownColor: dropdownBg,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              icon: Icons.work_outline_rounded,
              isDark: isDark,
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            items: EmployeeConstants.positions
                .map(
                  (pos) => DropdownMenuItem(
                    value: pos,
                    child: Text(pos, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() => _selectedPosition = value);
              }
            },
          ),
          if (_selectedPosition == 'Lainnya') ...[
            const SizedBox(height: 12),
            _buildFieldLabel('Sebutkan Nama Jabatan', isRequired: true, isDark: isDark),
            TextFormField(
              controller: _customPositionController,
              textCapitalization: TextCapitalization.words,
              style: inputStyle,
              decoration: buildSoftGreenInputDecoration(
                label: '',
                hintText: 'Contoh: Pengendali Ekosistem Hutan',
                icon: Icons.edit_note_rounded,
                isDark: isDark,
              ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
              validator: (val) {
                if (_selectedPosition == 'Lainnya' &&
                    (val == null || val.trim().isEmpty)) {
                  return 'Mohon tuliskan nama jabatan Anda.';
                }
                return null;
              },
            ),
          ],
          const SizedBox(height: 16),

          _buildFieldLabel('Unit Kerja / Wilayah Tugas', isRequired: true, isDark: isDark),
          TextFormField(
            controller: _workUnitController,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: inputStyle,
            decoration: buildSoftGreenInputDecoration(
              label: '',
              hintText: 'Contoh: CDK Wilayah Garut',
              icon: Icons.location_city_outlined,
              isDark: isDark,
            ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
            validator: (val) {
              if (val == null || val.trim().isEmpty) {
                return 'Unit kerja / wilayah tugas wajib diisi.';
              }
              return null;
            },
          ),
          const SizedBox(height: 20),

          // Bagian kecil Data Pelengkap (Opsional)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF17211B) : const Color(0xFFF6FAF7),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFDDEADF),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Data Pelengkap (Opsional)',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFF81C784) : kDarkGreen,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Boleh dikosongkan sekarang dan dilengkapi nanti di halaman Profil.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? Colors.white60 : Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 12),
                _buildFieldLabel('Pangkat / Golongan', isRequired: false, isDark: isDark),
                TextFormField(
                  controller: _rankGradeController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  style: inputStyle,
                  onFieldSubmitted: (_) {
                    if (!_isLoading && !_isGoogleLoading) _register();
                  },
                  decoration: buildSoftGreenInputDecoration(
                    label: '',
                    hintText: 'Contoh: Penata Muda / III/a',
                    icon: Icons.military_tech_outlined,
                    isDark: isDark,
                  ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.never),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          Row(
            children: [
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 54,
                  child: OutlinedButton.icon(
                    onPressed: _isLoading ? null : _backToStep1,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
                      side: BorderSide(
                        color: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    label: const Text(
                      'Kembali',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: SizedBox(
                  height: 54,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryGreen,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: kPrimaryGreen.withValues(alpha: 0.6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 2,
                    ),
                    onPressed: (_isLoading || _isGoogleLoading) ? null : _register,
                    icon: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline_rounded, size: 22),
                    label: Text(
                      _isLoading ? 'Mendaftar...' : 'Daftar Akun',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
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
      height: 52,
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
                    'Menghubungkan Google...',
                    style: TextStyle(
                      color: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const GoogleLogoWidget(size: 22),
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
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(
            'Masuk',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.bold,
              color: isDark ? const Color(0xFF81C784) : kPrimaryGreen,
            ),
          ),
        ),
      ],
    );
  }
}
