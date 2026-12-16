import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../../constants/employee_constants.dart';
import '../../services/connectivity_service.dart';
import '../../services/token_storage_service.dart';

class EditProfilPage extends StatefulWidget {
  final String nama;
  final String email;
  final String nip;
  final String employmentStatus;
  final String jabatan;
  final String wilayah;
  final String rankGrade;
  final String whatsapp;
  final String address;
  final String avatar;

  const EditProfilPage({
    super.key,
    required this.nama,
    required this.email,
    required this.nip,
    required this.employmentStatus,
    required this.jabatan,
    required this.wilayah,
    required this.rankGrade,
    required this.whatsapp,
    required this.address,
    required this.avatar,
  });

  @override
  State<EditProfilPage> createState() => _EditProfilPageState();
}

class _EditProfilPageState extends State<EditProfilPage> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _nipCtrl;
  late final TextEditingController _customPositionCtrl;
  late final TextEditingController _workUnitCtrl;
  late final TextEditingController _rankGradeCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;

  late String _employmentStatus;
  late String _selectedPosition;
  late String _avatarPath;
  bool _isSaving = false;

  static const Color _primaryGreen = Color(0xFF285C2E);

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.nama);
    _nipCtrl = TextEditingController(text: widget.nip);
    _workUnitCtrl = TextEditingController(
      text: widget.wilayah.isNotEmpty
          ? widget.wilayah
          : EmployeeConstants.workUnits.first,
    );
    _rankGradeCtrl = TextEditingController(text: widget.rankGrade);
    _phoneCtrl = TextEditingController(text: widget.whatsapp);
    _addressCtrl = TextEditingController(text: widget.address);
    _avatarPath = widget.avatar;

    _employmentStatus = EmployeeConstants.employmentStatuses.contains(widget.employmentStatus)
        ? widget.employmentStatus
        : 'Non-ASN';

    if (EmployeeConstants.positions.contains(widget.jabatan)) {
      _selectedPosition = widget.jabatan;
      _customPositionCtrl = TextEditingController();
    } else if (widget.jabatan.trim().isNotEmpty) {
      _selectedPosition = 'Lainnya';
      _customPositionCtrl = TextEditingController(text: widget.jabatan);
    } else {
      _selectedPosition = EmployeeConstants.positions.first;
      _customPositionCtrl = TextEditingController();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nipCtrl.dispose();
    _customPositionCtrl.dispose();
    _workUnitCtrl.dispose();
    _rankGradeCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  String get _resolvedPosition => _selectedPosition == 'Lainnya'
      ? _customPositionCtrl.text.trim()
      : _selectedPosition;

  Future<void> _showPickAvatarSheet() async {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
        final iconColor = isDark ? const Color(0xFF81C784) : _primaryGreen;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ubah Foto Profil',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  minVerticalPadding: 12,
                  leading: Icon(Icons.camera_alt_outlined, color: iconColor, size: 26),
                  title: Text(
                    'Ambil Foto dari Kamera',
                    style: TextStyle(fontSize: 15.5, color: textColor),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final picked = await ImagePicker().pickImage(
                      source: ImageSource.camera,
                      maxWidth: 600,
                      imageQuality: 85,
                    );
                    if (picked != null && mounted) {
                      setState(() => _avatarPath = picked.path);
                    }
                  },
                ),
                ListTile(
                  minVerticalPadding: 12,
                  leading: Icon(Icons.photo_library_outlined, color: iconColor, size: 26),
                  title: Text(
                    'Pilih dari Galeri Foto',
                    style: TextStyle(fontSize: 15.5, color: textColor),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final picked = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 600,
                      imageQuality: 85,
                    );
                    if (picked != null && mounted) {
                      setState(() => _avatarPath = picked.path);
                    }
                  },
                ),
                if (_avatarPath.isNotEmpty)
                  ListTile(
                    minVerticalPadding: 12,
                    leading: const Icon(Icons.delete_outline, color: Colors.red, size: 26),
                    title: const Text(
                      'Hapus Foto Profil',
                      style: TextStyle(fontSize: 15.5, color: Colors.red),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() => _avatarPath = '');
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  ImageProvider? _resolveAvatarImage() {
    if (_avatarPath.isEmpty) return null;
    if (_avatarPath.startsWith('http://') ||
        _avatarPath.startsWith('https://') ||
        _avatarPath.startsWith('blob:')) {
      return NetworkImage(_avatarPath);
    }
    if (_avatarPath.startsWith('data:image')) {
      try {
        return MemoryImage(base64Decode(_avatarPath.split(',').last));
      } catch (_) {
        return null;
      }
    }
    if (_avatarPath.startsWith('storage/') || _avatarPath.startsWith('avatars/')) {
      return NetworkImage('${ApiConstants.baseUrl}/$_avatarPath');
    }
    if (!kIsWeb) {
      try {
        final file = io.File(_avatarPath);
        if (file.existsSync()) return FileImage(file);
      } catch (_) {}
    }
    return null;
  }

  Future<void> _saveProfile() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    final newName = _nameCtrl.text.trim();
    final newPhone = EmployeeConstants.normalizeIndonesianPhone(_phoneCtrl.text);
    final newNip = _nipCtrl.text.replaceAll(RegExp(r'\s+'), '').trim();
    final newPosition = _resolvedPosition;
    final newWorkUnit = _workUnitCtrl.text.trim();
    final newRankGrade = _rankGradeCtrl.text.trim();
    final newAddress = _addressCtrl.text.trim();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('name', newName);
      await prefs.setString('profil_nama', newName);
      await prefs.setString('whatsapp_number', newPhone);
      await prefs.setString('profil_whatsapp', newPhone);
      await prefs.setString('employment_status', _employmentStatus);
      await prefs.setString('profil_employment_status', _employmentStatus);
      await prefs.setString('nip', newNip);
      await prefs.setString('profil_nip', newNip);
      await prefs.setString('jabatan', newPosition);
      await prefs.setString('profil_jabatan', newPosition);
      await prefs.setString('wilayah', newWorkUnit);
      await prefs.setString('profil_wilayah', newWorkUnit);
      await prefs.setString('rank_grade', newRankGrade);
      await prefs.setString('profil_rank_grade', newRankGrade);
      await prefs.setString('address', newAddress);
      await prefs.setString('profil_address', newAddress);
      await prefs.setString('avatar', _avatarPath);
      await prefs.setString('profil_avatar', _avatarPath);

      final isOnline = await ConnectivityService.instance.isOnline();
      final token = await TokenStorageService.getToken();

      bool syncedServer = false;
      String message = 'Perubahan profil berhasil disimpan.';

      if (isOnline &&
          token.isNotEmpty &&
          !token.startsWith('offline_') &&
          !token.startsWith('google_session_') &&
          !token.startsWith('google_reg_')) {
        try {
          final payload = <String, dynamic>{
            'name': newName,
            'phone': newPhone,
            'whatsapp_number': newPhone,
            'employment_status': _employmentStatus,
            'nip': newNip.isNotEmpty ? newNip : null,
            'position': newPosition,
            'jabatan': newPosition,
            'work_unit': newWorkUnit,
            'wilayah': newWorkUnit,
            'rank_grade': newRankGrade.isNotEmpty ? newRankGrade : null,
            'address': newAddress.isNotEmpty ? newAddress : null,
          };

          // Hanya kirim URL HTTPS ke server agar validasi url:https tetap aman
          if (_avatarPath.isEmpty || _avatarPath.startsWith('https://')) {
            payload['avatar'] = _avatarPath.isNotEmpty ? _avatarPath : null;
          }

          final res = await http
              .post(
                Uri.parse('${ApiConstants.baseUrl}/api/user/profile'),
                headers: {
                  'Accept': 'application/json',
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 12));

          if (res.statusCode == 200) {
            syncedServer = true;
          } else {
            try {
              final body = jsonDecode(res.body);
              message = (body['message'] ??
                      'Disimpan lokal, gagal sinkron ke server (HTTP ${res.statusCode}).')
                  .toString();
            } catch (_) {
              message = 'Disimpan lokal, gagal sinkron ke server (HTTP ${res.statusCode}).';
            }
          }
        } catch (_) {
          message = 'Data disimpan di HP, namun gagal terhubung ke server.';
        }
      } else {
        syncedServer = true;
        if (!isOnline) {
          message = 'Data disimpan di HP (mode offline).';
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message, style: const TextStyle(fontSize: 14.5)),
          backgroundColor: syncedServer ? _primaryGreen : const Color(0xFFE65100),
          behavior: SnackBarBehavior.floating,
        ),
      );

      Navigator.of(context).pop(<String, String>{
        'nama': newName,
        'whatsapp': newPhone,
        'employment_status': _employmentStatus,
        'nip': newNip,
        'jabatan': newPosition,
        'wilayah': newWorkUnit,
        'rank_grade': newRankGrade,
        'address': newAddress,
        'avatar': _avatarPath,
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Widget _buildLabel(String text, {required bool isRequired, required bool isDark}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF1E2923),
              ),
            ),
          ),
          if (isRequired)
            const Text(
              ' *',
              style: TextStyle(color: Colors.red, fontSize: 16, fontWeight: FontWeight.bold),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                '(Opsional)',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white60 : Colors.grey.shade600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
    required bool isDark,
  }) {
    final borderCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFCFDCD1);
    final focusCol = isDark ? const Color(0xFF81C784) : _primaryGreen;
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 14.5,
        color: isDark ? Colors.white38 : Colors.grey.shade500,
      ),
      prefixIcon: Icon(icon, color: focusCol, size: 22),
      filled: true,
      fillColor: isDark ? const Color(0xFF17211B) : const Color(0xFFF8FBF8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: borderCol),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: borderCol),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: focusCol, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121814) : const Color(0xFFF4F7F4);
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE0E7E1);
    final textColor = isDark ? Colors.white : const Color(0xFF1E2923);
    final accentGreen = isDark ? const Color(0xFF81C784) : _primaryGreen;
    final requiresNip = EmployeeConstants.requiresNip(_employmentStatus);
    final avatarImage = _resolveAvatarImage();

    String initials = 'P';
    final parts = _nameCtrl.text.trim().split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      initials = '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    } else if (parts.isNotEmpty) {
      initials = parts[0][0].toUpperCase();
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: _primaryGreen,
        foregroundColor: Colors.white,
        title: const Text(
          'Edit Profil Pegawai',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              // Foto Profil Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: isDark ? const Color(0xFF26352B) : const Color(0xFFE8F5E9),
                      backgroundImage: avatarImage,
                      onBackgroundImageError:
                          avatarImage != null ? (error, stackTrace) {} : null,
                      child: avatarImage == null
                          ? Text(
                              initials,
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: accentGreen,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _showPickAvatarSheet,
                        icon: Icon(Icons.camera_alt_outlined, color: accentGreen),
                        label: Text(
                          'Upload / Ubah Foto Profil',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: accentGreen,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: accentGreen, width: 1.4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Identitas Kepegawaian
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Identitas Kepegawaian',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('Nama Lengkap + Gelar', isRequired: true, isDark: isDark),
                    TextFormField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: 'Masukkan nama lengkap beserta gelar',
                        icon: Icons.person_outline,
                        isDark: isDark,
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Nama lengkap wajib diisi.' : null,
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('Status Kepegawaian', isRequired: true, isDark: isDark),
                    DropdownButtonFormField<String>(
                      initialValue: _employmentStatus,
                      dropdownColor: cardBg,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: 'Pilih status pegawai',
                        icon: Icons.assignment_ind_outlined,
                        isDark: isDark,
                      ),
                      items: EmployeeConstants.employmentStatuses
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _employmentStatus = v);
                      },
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('NIP / NI PPPK (18 Digit)', isRequired: requiresNip, isDark: isDark),
                    TextFormField(
                      controller: _nipCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 18,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(18),
                      ],
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: requiresNip
                            ? 'Contoh: 198501012010011001'
                            : 'Kosongkan jika belum memiliki NIP',
                        icon: Icons.pin_outlined,
                        isDark: isDark,
                      ),
                      validator: (v) => EmployeeConstants.validateNip(
                        v,
                        employmentStatus: _employmentStatus,
                      ),
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('Pangkat / Golongan', isRequired: false, isDark: isDark),
                    TextFormField(
                      controller: _rankGradeCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: 'Contoh: Penata Muda / III/a',
                        icon: Icons.military_tech_outlined,
                        isDark: isDark,
                      ),
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('Jabatan', isRequired: true, isDark: isDark),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedPosition,
                      isExpanded: true,
                      dropdownColor: cardBg,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: 'Pilih jabatan',
                        icon: Icons.work_outline_rounded,
                        isDark: isDark,
                      ),
                      items: EmployeeConstants.positions
                          .map((p) => DropdownMenuItem(
                                value: p,
                                child: Text(p, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedPosition = v);
                      },
                    ),
                    if (_selectedPosition == 'Lainnya') ...[
                      const SizedBox(height: 12),
                      _buildLabel('Sebutkan Jabatan', isRequired: true, isDark: isDark),
                      TextFormField(
                        controller: _customPositionCtrl,
                        style: TextStyle(color: textColor, fontSize: 15.5),
                        decoration: _inputDecoration(
                          hint: 'Tuliskan jabatan Anda',
                          icon: Icons.edit_note_rounded,
                          isDark: isDark,
                        ),
                        validator: (v) {
                          if (_selectedPosition == 'Lainnya' &&
                              (v == null || v.trim().isEmpty)) {
                            return 'Nama jabatan wajib diisi.';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 16),

                    _buildLabel('Unit Kerja / Wilayah Tugas', isRequired: true, isDark: isDark),
                    TextFormField(
                      controller: _workUnitCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: 'Contoh: CDK Wilayah Garut',
                        icon: Icons.location_city_outlined,
                        isDark: isDark,
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Unit kerja / wilayah tugas wajib diisi.'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Kontak & Domisili
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kontak & Alamat Domisili',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('Nomor WhatsApp Aktif', isRequired: true, isDark: isDark),
                    TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: '081234567890 atau 6281234567890',
                        icon: Icons.phone_android_outlined,
                        isDark: isDark,
                      ),
                      validator: (v) => EmployeeConstants.validateIndonesianPhone(v),
                    ),
                    const SizedBox(height: 16),

                    _buildLabel('Alamat Domisili', isRequired: false, isDark: isDark),
                    TextFormField(
                      controller: _addressCtrl,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(color: textColor, fontSize: 15.5),
                      decoration: _inputDecoration(
                        hint: 'Masukkan alamat tempat tinggal saat ini',
                        icon: Icons.home_outlined,
                        isDark: isDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _isSaving ? null : _saveProfile,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _isSaving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded, size: 22),
                  label: Text(
                    _isSaving ? 'Menyimpan...' : 'Simpan Perubahan Profil',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
