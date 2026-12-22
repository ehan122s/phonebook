import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';

import '../../constants/api_constants.dart';
import '../../services/material_download_service.dart';
import '../../services/notification_service.dart';
import '../profil/profil.dart';
import 'material_preview_page.dart';

import '../../services/token_storage_service.dart';
import '../../widgets/motion_ui.dart';
class MateriPage extends StatefulWidget {
  final String? initialMaterialId;
  final String? initialMaterialTitle;
  final bool? hasBottomNav;

  const MateriPage({
    super.key,
    this.initialMaterialId,
    this.initialMaterialTitle,
    this.hasBottomNav,
  });

  @override
  State<MateriPage> createState() => _MateriPageState();
}

class _MateriPageState extends State<MateriPage> {
  static const String _storageKey = 'phonebook_shared_materials_v2';
  static const String _storageOwnerKey = 'phonebook_materials_owner_v2';
  static const Set<String> _legacyDummyMaterialIds = {
    'MAT-001',
    'MAT-002',
    'MAT-003',
    'MAT-004',
    'MAT-005',
  };

  List<Map<String, dynamic>> _materials = [];
  final Set<String> _downloadingIds = {};
  bool _isLoading = true;
  bool _isFetching = false;
  String? _errorMessage;
  bool _didOpenInitialMaterial = false;
  String _searchQuery = '';
  String _selectedCategory = 'Semua';

  String _currentUserId = '';
  String _currentUserName = 'Penyuluh Kehutanan';
  String _currentUserRole = 'user';
  String _currentUserEmail = '';

  final List<String> _categories = [
    'Semua',
    'Penyuluhan',
    'Konservasi & Ekosistem',
    'Kebakaran Hutan',
    'Rehabilitasi Hutan',
    'Kelembagaan KTH',
  ];

  static bool _isDummyMaterial(Map<String, dynamic> item) {
    final id = (item['id'] ?? '').toString().trim().toUpperCase();
    final uploader =
        (item['uploader_name'] ?? '').toString().trim().toLowerCase();
    return _legacyDummyMaterialIds.contains(id) ||
        uploader == 'andi wijaya, s.hut.';
  }

  static bool _isValidAuthToken(String? token) {
    if (token == null) return false;
    final trimmed = token.trim();
    return trimmed.isNotEmpty &&
        !trimmed.startsWith('offline_') &&
        !trimmed.startsWith('google_session_') &&
        !trimmed.startsWith('google_reg_');
  }

  String _buildOwnerScopeKey(String userId, String email) {
    if (userId.trim().isNotEmpty) {
      return 'uid_${userId.trim()}';
    }
    if (email.trim().isNotEmpty) {
      return 'email_${email.trim().toLowerCase()}';
    }
    return 'guest';
  }

  @override
  void initState() {
    super.initState();
    _loadUserAndMaterials();
  }

  Future<void> _syncCurrentUserIdIfMissing(SharedPreferences prefs) async {
    final token = await TokenStorageService.getToken();
    if (!_isValidAuthToken(token)) return;
    if ((prefs.getString('user_id') ?? '').trim().isNotEmpty) return;

    try {
      final res = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/api/user'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer ${token.trim()}',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final userData = (decoded is Map<String, dynamic> &&
                decoded['data'] is Map<String, dynamic>)
            ? decoded['data'] as Map<String, dynamic>
            : (decoded is Map<String, dynamic> ? decoded : <String, dynamic>{});
        final resolvedId = (userData['id'] ?? '').toString().trim();
        final resolvedName = (userData['name'] ?? '').toString().trim();
        final resolvedRole =
            (userData['role'] ?? '').toString().trim().toLowerCase();
        final resolvedEmail =
            (userData['email'] ?? '').toString().trim().toLowerCase();

        if (resolvedId.isNotEmpty) {
          await prefs.setString('user_id', resolvedId);
        }
        if (resolvedName.isNotEmpty) {
          await prefs.setString('name', resolvedName);
        }
        if (resolvedRole.isNotEmpty) {
          await prefs.setString('role', resolvedRole);
        }
        if (resolvedEmail.isNotEmpty) {
          await prefs.setString('email', resolvedEmail);
        }

        if (mounted) {
          setState(() {
            if (resolvedId.isNotEmpty) _currentUserId = resolvedId;
            if (resolvedName.isNotEmpty) _currentUserName = resolvedName;
            if (resolvedRole.isNotEmpty) _currentUserRole = resolvedRole;
            if (resolvedEmail.isNotEmpty) _currentUserEmail = resolvedEmail;
          });
        }
      }
    } catch (e) {
      debugPrint('Sync current user id warning: $e');
    }
  }

  Future<void> _loadUserAndMaterials() async {
    final prefs = await SharedPreferences.getInstance();

    var userId = (prefs.getString('user_id') ?? '').trim();
    var name = prefs.getString('profil_nama') ??
        prefs.getString('name') ??
        'Penyuluh Kehutanan';
    var role = (prefs.getString('role') ?? 'user').toLowerCase();
    var email = prefs.getString('email') ?? '';

    if (mounted) {
      setState(() {
        _currentUserId = userId;
        _currentUserName = name;
        _currentUserRole = role;
        _currentUserEmail = email;
        _errorMessage = null;
      });
    }

    if (userId.isEmpty) {
      await _syncCurrentUserIdIfMissing(prefs);
      userId = (prefs.getString('user_id') ?? '').trim();
      email = prefs.getString('email') ?? email;
    }

    final currentScope = _buildOwnerScopeKey(userId, email);
    final previousScope = prefs.getString(_storageOwnerKey) ?? '';
    final bool accountChanged =
        previousScope.isNotEmpty && previousScope != currentScope;

    if (accountChanged) {
      await prefs.remove(_storageKey);
      if (mounted) {
        setState(() {
          _materials = [];
          _isLoading = true;
        });
      }
    }
    await prefs.setString(_storageOwnerKey, currentScope);

    // 1. Muat cache lokal hanya jika milik akun aktif yang sama (untuk tampilan cepat saat offline)
    List<Map<String, dynamic>> loadedList = [];
    if (!accountChanged) {
      final rawStored = prefs.getString(_storageKey);
      if (rawStored != null && rawStored.isNotEmpty) {
        try {
          final List<dynamic> decoded = jsonDecode(rawStored);
          loadedList = decoded
              .map((e) => Map<String, dynamic>.from(e))
              .where((m) =>
                  !_isDummyMaterial(m) &&
                  !(m['id'] ?? '').toString().startsWith('MAT-'))
              .toList();
        } catch (e) {
          debugPrint('Error decoding cached materials: $e');
          await prefs.remove(_storageKey);
        }
      }
    }

    if (mounted) {
      setState(() {
        _materials = loadedList;
        _isLoading = loadedList.isEmpty;
      });
    }

    // 2. Fetch live data dari server backend sebagai sumber kebenaran tunggal
    await _fetchLiveMaterialsFromServer(prefs);

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
      _checkAndOpenInitialMaterial();
    }
  }

  void _checkAndOpenInitialMaterial() {
    if (_didOpenInitialMaterial) return;
    final targetId = widget.initialMaterialId?.trim();
    final targetTitle = widget.initialMaterialTitle?.trim().toLowerCase();
    if ((targetId == null || targetId.isEmpty) &&
        (targetTitle == null || targetTitle.isEmpty)) {
      return;
    }

    Map<String, dynamic>? matched;
    if (targetId != null && targetId.isNotEmpty) {
      for (final m in _materials) {
        if ((m['id'] ?? '').toString().trim() == targetId) {
          matched = m;
          break;
        }
      }
    }
    if (matched == null && targetTitle != null && targetTitle.isNotEmpty) {
      for (final m in _materials) {
        final t = (m['title'] ?? '').toString().trim().toLowerCase();
        if (t == targetTitle || t.contains(targetTitle)) {
          matched = m;
          break;
        }
      }
    }

    if (matched != null) {
      _didOpenInitialMaterial = true;
      final itemToOpen = matched;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showMaterialDetail(itemToOpen);
        }
      });
    }
  }

  String _extractServerError(http.Response response, {String? fallback}) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        if (decoded['errors'] is Map) {
          final errorsMap = decoded['errors'] as Map;
          for (final entry in errorsMap.values) {
            if (entry is List && entry.isNotEmpty) {
              return entry.first.toString();
            }
          }
        }
        if (decoded['message'] != null &&
            decoded['message'].toString().trim().isNotEmpty) {
          return decoded['message'].toString();
        }
      }
    } catch (_) {}
    if (response.statusCode == 401) {
      return 'Sesi login Anda telah berakhir. Silakan login kembali.';
    }
    if (response.statusCode == 403) {
      return 'Anda tidak memiliki hak akses untuk tindakan ini.';
    }
    if (response.statusCode == 413) {
      return 'Ukuran file terlalu besar dan ditolak oleh server. Gunakan file lebih kecil atau tautan Google Drive.';
    }
    if (response.statusCode == 422) {
      return 'Data materi tidak valid. Periksa kembali isian formulir dan format file.';
    }
    if (response.statusCode >= 500) {
      return 'Terjadi gangguan pada server (HTTP ${response.statusCode}). Silakan coba lagi.';
    }
    return fallback ??
        'Gagal memproses permintaan server (HTTP ${response.statusCode}).';
  }

  Future<String?> _fetchLiveMaterialsFromServer(SharedPreferences prefs) async {
    if (_isFetching) return null;
    _isFetching = true;

    try {
      final token = await TokenStorageService.getToken();
      final headers = <String, String>{
        'Accept': 'application/json',
        'Cache-Control': 'no-cache',
      };
      if (_isValidAuthToken(token)) {
        headers['Authorization'] = 'Bearer ${token.trim()}';
      }

      http.Response? response;
      String? networkError;

      for (int attempt = 1; attempt <= 3; attempt++) {
        try {
          response = await http
              .get(Uri.parse(ApiConstants.materialsUrl), headers: headers)
              .timeout(const Duration(seconds: 30));
          networkError = null;
          break;
        } on TimeoutException catch (e) {
          debugPrint('Fetch materials timeout (attempt $attempt): $e');
          if (attempt < 3) {
            await Future.delayed(Duration(milliseconds: 600 * attempt));
            continue;
          }
          networkError =
              'Koneksi ke server memakan waktu terlalu lama. Pastikan internet stabil lalu ketuk Coba Lagi.';
        } on SocketException catch (e) {
          debugPrint('Fetch materials socket error: $e');
          networkError =
              'Tidak ada koneksi internet. Periksa jaringan Anda lalu coba lagi.';
          break;
        } on http.ClientException catch (e) {
          debugPrint('Fetch materials client error: $e');
          networkError =
              'Koneksi ke server terganggu. Periksa jaringan Anda lalu coba lagi.';
          break;
        } catch (e) {
          debugPrint('Fetch materials unexpected error: $e');
          networkError = 'Terjadi kendala saat memuat materi. Coba lagi.';
          break;
        }
      }

      if (response == null) {
        if (_materials.isEmpty && mounted && networkError != null) {
          setState(() {
            _errorMessage = networkError;
          });
        }
        return networkError;
      }

      if (response.statusCode == 200) {
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['success'] == true && data['data'] is List) {
            final List<dynamic> serverList = data['data'] as List<dynamic>;
            final List<Map<String, dynamic>> synced = [];
            final Set<String> seenIds = {};

            for (final item in serverList) {
              if (item is! Map) continue;
              final mapItem = Map<String, dynamic>.from(item);
              if (_isDummyMaterial(mapItem)) continue;

              final id = (mapItem['id'] ?? '').toString().trim();
              if (id.isEmpty || seenIds.contains(id)) continue;
              seenIds.add(id);

              final userObj = mapItem['user'] is Map
                  ? Map<String, dynamic>.from(mapItem['user'] as Map)
                  : null;
              final categoryObj = mapItem['category'] is Map
                  ? Map<String, dynamic>.from(mapItem['category'] as Map)
                  : null;

              final uploaderName = (mapItem['uploader_name'] ??
                      mapItem['uploader'] ??
                      userObj?['name'] ??
                      'Penyuluh Kehutanan')
                  .toString();
              final uploaderRole = (mapItem['uploader_role'] ??
                      userObj?['role'] ??
                      'user')
                  .toString();
              final rawFilePath = (mapItem['file_path'] ?? '').toString();
              final rawDriveUrl = (mapItem['drive_url'] ?? '').toString();
              final rawDownloadUrl =
                  (mapItem['download_url'] ?? '').toString();

              synced.add({
                'id': id,
                'user_id':
                    (mapItem['user_id'] ?? userObj?['id'] ?? '').toString(),
                'title': mapItem['title'] ?? 'Materi Kehutanan',
                'type': (mapItem['file_type'] ?? 'PDF').toString().toUpperCase(),
                'category': mapItem['category_name'] ??
                    categoryObj?['name'] ??
                    'Penyuluhan',
                'description': mapItem['description'] ?? '',
                'uploader_name': uploaderName,
                'uploader_role': uploaderRole,
                'file_name': mapItem['file_name'] ?? 'Dokumen_Materi.pdf',
                'file_size': (mapItem['file_size'] ?? '').toString(),
                'file_path': rawFilePath,
                'drive_url': rawDriveUrl.isNotEmpty ? rawDriveUrl : rawFilePath,
                'download_url': rawDownloadUrl,
                'uploaded_at': _formatServerDate(mapItem['created_at']),
              });
            }

            if (mounted) {
              setState(() {
                _materials = synced;
                _errorMessage = null;
              });
            }
            final scope =
                _buildOwnerScopeKey(_currentUserId, _currentUserEmail);
            await prefs.setString(_storageOwnerKey, scope);
            await prefs.setString(_storageKey, jsonEncode(synced));
            return null;
          }
          const parseErr = 'Format data materi dari server tidak valid.';
          if (_materials.isEmpty && mounted) {
            setState(() {
              _errorMessage = parseErr;
            });
          }
          return parseErr;
        } catch (e) {
          debugPrint('Error parsing materials JSON: $e');
          const parseErr = 'Format data materi dari server tidak valid.';
          if (_materials.isEmpty && mounted) {
            setState(() {
              _errorMessage = parseErr;
            });
          }
          return parseErr;
        }
      }

      debugPrint(
        'Fetch materials HTTP ${response.statusCode}: '
        '${response.body.length > 300 ? response.body.substring(0, 300) : response.body}',
      );
      final serverErr = _extractServerError(
        response,
        fallback:
            'Gagal memuat materi dari server (HTTP ${response.statusCode}).',
      );
      if (_materials.isEmpty && mounted) {
        setState(() {
          _errorMessage = serverErr;
        });
      }
      return serverErr;
    } finally {
      _isFetching = false;
    }
  }

  String _formatServerDate(dynamic dateVal) {
    if (dateVal == null) return 'Baru saja';
    try {
      final dt = DateTime.parse(dateVal.toString()).toLocal();
      const months = [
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
        'Des'
      ];
      final hour = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      return '${dt.day} ${months[dt.month]} ${dt.year}, $hour:$min';
    } catch (_) {
      return dateVal.toString();
    }
  }

  List<Map<String, dynamic>> get _filteredMaterials {
    return _materials.where((material) {
      final title = (material['title'] ?? '').toString().toLowerCase();
      final desc = (material['description'] ?? '').toString().toLowerCase();
      final uploader =
          (material['uploader_name'] ?? '').toString().toLowerCase();
      final category = (material['category'] ?? '').toString();

      final matchesSearch = _searchQuery.isEmpty ||
          title.contains(_searchQuery.toLowerCase()) ||
          desc.contains(_searchQuery.toLowerCase()) ||
          uploader.contains(_searchQuery.toLowerCase());

      final matchesCategory =
          _selectedCategory == 'Semua' || category == _selectedCategory;

      return matchesSearch && matchesCategory;
    }).toList();
  }

  String _safeFilePath(PlatformFile? file) {
    if (file == null || kIsWeb) return '';
    try {
      return file.path ?? '';
    } catch (_) {
      return '';
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  Future<PlatformFile?> _pickLocalFileSafe() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        withData: true,
        allowedExtensions: [
          'pdf',
          'ppt',
          'pptx',
          'doc',
          'docx',
          'xls',
          'xlsx',
          'mp4',
          'txt',
          'jpg',
          'jpeg',
          'png',
        ],
      );
      if (result != null && result.files.isNotEmpty) {
        return result.files.first;
      }
      return null;
    } catch (filePickerErr) {
      debugPrint(
        'FilePicker.platform belum terinisialisasi ($filePickerErr), beralih ke pemilih berkas bawaan...',
      );
    }

    try {
      final picker = ImagePicker();
      XFile? xfile;
      try {
        xfile = await picker.pickMedia();
      } catch (_) {
        xfile = await picker.pickImage(source: ImageSource.gallery);
      }

      if (xfile == null) return null;

      final bytes = await xfile.readAsBytes();
      final fileName = xfile.name.isNotEmpty
          ? xfile.name
          : 'Dokumen_${DateTime.now().millisecondsSinceEpoch}';

      return PlatformFile(
        name: fileName,
        size: bytes.length,
        bytes: bytes,
        path: kIsWeb ? null : xfile.path,
      );
    } catch (fallbackErr) {
      debugPrint('Fallback picker error: $fallbackErr');
      rethrow;
    }
  }

  /// Membuka form modal upload materi baru dengan File Picker & Google Drive (Mendukung Dark & Light Mode)
  void _showUploadMaterialModal() {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final fileNameCtrl = TextEditingController();
    final driveUrlCtrl = TextEditingController();
    String selectedCat = 'Penyuluhan';
    String selectedType = 'PDF';
    bool isGoogleDriveSource = false;
    bool isUploading = false;
    PlatformFile? selectedFile;
    final formKey = GlobalKey<FormState>();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final labelColor =
                isDark ? Colors.white : const Color(0xFF1E2923);
            final subLabelColor =
                isDark ? Colors.white70 : Colors.grey.shade600;

            Future<void> pickFileFromDevice() async {
              try {
                final file = await _pickLocalFileSafe();

                if (file != null) {
                  selectedFile = file;
                  fileNameCtrl.text = file.name;

                  final ext = file.name.contains('.')
                      ? file.name.split('.').last.toLowerCase()
                      : (file.extension ?? '').toLowerCase();
                  if (ext == 'pdf') {
                    selectedType = 'PDF';
                  } else if (ext == 'ppt' || ext == 'pptx') {
                    selectedType = 'PPT';
                  } else if (ext == 'doc' || ext == 'docx') {
                    selectedType = 'DOC';
                  } else if (ext == 'xls' || ext == 'xlsx') {
                    selectedType = 'XLS';
                  } else if (ext == 'mp4' || ext == 'mov' || ext == 'avi') {
                    selectedType = 'VIDEO';
                  }

                  if (titleCtrl.text.trim().isEmpty) {
                    final nameNoExt = file.name.contains('.')
                        ? file.name.substring(0, file.name.lastIndexOf('.'))
                        : file.name;
                    titleCtrl.text = nameNoExt
                        .replaceAll('_', ' ')
                        .replaceAll('-', ' ');
                  }

                  setModalState(() {});
                }
              } catch (e) {
                debugPrint('Error memilih file: $e');
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Gagal memilih file: $e'),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                }
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Modal
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isGoogleDriveSource
                                  ? (isDark
                                      ? const Color(0xFF152C44)
                                      : const Color(0xFFE8F0FE))
                                  : (isDark
                                      ? const Color(0xFF3A2714)
                                      : const Color(0xFFFFF3E0)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              isGoogleDriveSource
                                  ? Icons.add_to_drive_rounded
                                  : Icons.cloud_upload_outlined,
                              color: isGoogleDriveSource
                                  ? const Color(0xFF4285F4)
                                  : const Color(0xFFF57C00),
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Upload Materi Edukasi Baru',
                                  style: TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.bold,
                                    color: labelColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Materi akan terlihat oleh seluruh user & penyuluh.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: subLabelColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: labelColor),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Divider(),
                      const SizedBox(height: 10),

                      // Info Uploader Banner
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1B3224)
                              : const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF2E5239)
                                : const Color(0xFFC8E6C9),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.account_circle_outlined,
                              color: isDark
                                  ? const Color(0xFF81C784)
                                  : const Color(0xFF2E7D32),
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: RichText(
                                text: TextSpan(
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF1E3F24),
                                    fontSize: 12.5,
                                  ),
                                  children: [
                                    const TextSpan(text: 'Diupload oleh: '),
                                    TextSpan(
                                      text: _currentUserName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    TextSpan(
                                      text: _currentUserRole == 'admin'
                                          ? ' (Admin)'
                                          : ' (Akun Anda)',
                                      style: TextStyle(
                                        color: subLabelColor,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Judul Materi
                      Text(
                        'Judul Materi Edukasi *',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: labelColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: titleCtrl,
                        style: TextStyle(color: labelColor),
                        decoration: _inputDecoration(
                          hint: 'Contoh: Panduan Teknis Budidaya Madu Hutan',
                          icon: Icons.title_rounded,
                          isDark: isDark,
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Judul materi wajib diisi';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),

                      // Kategori & Format File Baris
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Kategori *',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: labelColor,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  initialValue: selectedCat,
                                  isExpanded: true,
                                  dropdownColor: Theme.of(context).cardColor,
                                  style: TextStyle(
                                    color: labelColor,
                                    fontSize: 12.5,
                                  ),
                                  decoration: _inputDecoration(
                                    hint: 'Kategori',
                                    icon: Icons.category_outlined,
                                    isDark: isDark,
                                  ),
                                  items: _categories
                                      .where((c) => c != 'Semua')
                                      .map(
                                        (cat) => DropdownMenuItem(
                                          value: cat,
                                          child: Text(
                                            cat,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: labelColor,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setModalState(() => selectedCat = val);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Format File *',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: labelColor,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  initialValue: selectedType,
                                  isExpanded: true,
                                  dropdownColor: Theme.of(context).cardColor,
                                  style: TextStyle(
                                    color: labelColor,
                                    fontSize: 12.5,
                                  ),
                                  decoration: _inputDecoration(
                                    hint: 'Format',
                                    icon: Icons.insert_drive_file_outlined,
                                    isDark: isDark,
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: 'PDF',
                                      child: Text(
                                        'PDF',
                                        style: TextStyle(color: labelColor),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'PPT',
                                      child: Text(
                                        'PPT Slides',
                                        style: TextStyle(color: labelColor),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'DOC',
                                      child: Text(
                                        'Word (DOC)',
                                        style: TextStyle(color: labelColor),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'XLS',
                                      child: Text(
                                        'Excel (XLS)',
                                        style: TextStyle(color: labelColor),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'VIDEO',
                                      child: Text(
                                        'Video',
                                        style: TextStyle(color: labelColor),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'PANDUAN',
                                      child: Text(
                                        'Panduan Link',
                                        style: TextStyle(color: labelColor),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                  onChanged: (val) {
                                    if (val != null) {
                                      setModalState(() => selectedType = val);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // BAGIAN PILIH FILE MATERI (FILE PICKER LOKAL / GOOGLE DRIVE)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'File / Dokumen Materi *',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: labelColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF243329)
                                  : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF2E3D34)
                                    : Colors.grey.shade300,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GestureDetector(
                                  onTap: () => setModalState(
                                    () => isGoogleDriveSource = false,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: !isGoogleDriveSource
                                          ? const Color(0xFF2E7D32)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.folder_open_rounded,
                                          size: 14,
                                          color: !isGoogleDriveSource
                                              ? Colors.white
                                              : subLabelColor,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Folder Lokal',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: !isGoogleDriveSource
                                                ? Colors.white
                                                : subLabelColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => setModalState(
                                    () => isGoogleDriveSource = true,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isGoogleDriveSource
                                          ? const Color(0xFF1A73E8)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.add_to_drive_rounded,
                                          size: 14,
                                          color: isGoogleDriveSource
                                              ? Colors.white
                                              : Colors.blue.shade400,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Google Drive',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: isGoogleDriveSource
                                                ? Colors.white
                                                : subLabelColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      if (!isGoogleDriveSource) ...[
                        InkWell(
                          onTap: pickFileFromDevice,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: selectedFile != null
                                  ? (isDark
                                      ? const Color(0xFF1B3224)
                                      : const Color(0xFFE8F5E9))
                                  : (isDark
                                      ? const Color(0xFF243329)
                                      : const Color(0xFFF9FBF9)),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selectedFile != null
                                    ? const Color(0xFF2E7D32)
                                    : (isDark
                                        ? const Color(0xFF2E3D34)
                                        : Colors.grey.shade300),
                                width: selectedFile != null ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: selectedFile != null
                                        ? const Color(0xFF2E7D32)
                                        : (isDark
                                            ? const Color(0xFF1B3224)
                                            : const Color(0xFFE8F5E9)),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    selectedFile != null
                                        ? Icons.insert_drive_file_rounded
                                        : Icons.attach_file_rounded,
                                    color: selectedFile != null
                                        ? Colors.white
                                        : (isDark
                                            ? const Color(0xFF81C784)
                                            : const Color(0xFF2E7D32)),
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        selectedFile != null
                                            ? selectedFile!.name
                                            : 'Klik untuk Pilih File dari Folder Lokal...',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: selectedFile != null
                                              ? (isDark
                                                  ? const Color(0xFF81C784)
                                                  : const Color(0xFF1B5E20))
                                              : labelColor,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        selectedFile != null
                                            ? '${_formatFileSize(selectedFile!.size)} • Siap diupload ($selectedType)'
                                            : 'Pilih PDF, Word, PPT, Excel, Video, atau Gambar',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: subLabelColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: pickFileFromDevice,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: selectedFile != null
                                        ? (isDark
                                            ? const Color(0xFF1E2822)
                                            : Colors.white)
                                        : const Color(0xFF2E7D32),
                                    foregroundColor: selectedFile != null
                                        ? (isDark
                                            ? const Color(0xFF81C784)
                                            : const Color(0xFF2E7D32))
                                        : Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    side: selectedFile != null
                                        ? const BorderSide(
                                            color: Color(0xFF2E7D32),
                                          )
                                        : null,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: Icon(
                                    selectedFile != null
                                        ? Icons.sync_rounded
                                        : Icons.folder_open_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    selectedFile != null
                                        ? 'Ganti'
                                        : 'Pilih File',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else ...[
                        TextFormField(
                          controller: driveUrlCtrl,
                          style: TextStyle(color: labelColor),
                          onChanged: (val) {
                            final lower = val.toLowerCase();
                            if (lower.contains('.pdf')) {
                              selectedType = 'PDF';
                            } else if (lower.contains('.ppt') ||
                                lower.contains('presentation')) {
                              selectedType = 'PPT';
                            } else if (lower.contains('.doc') ||
                                lower.contains('document')) {
                              selectedType = 'DOC';
                            } else if (lower.contains('.xls') ||
                                lower.contains('spreadsheet')) {
                              selectedType = 'XLS';
                            } else if (lower.contains('.mp4') ||
                                lower.contains('video')) {
                              selectedType = 'VIDEO';
                            }
                            setModalState(() {});
                          },
                          decoration: _inputDecoration(
                            hint:
                                'https://drive.google.com/file/d/.../view?usp=sharing',
                            icon: Icons.link_rounded,
                            isDark: isDark,
                          ).copyWith(
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Tempel Link dari Clipboard',
                                  icon: Icon(
                                    Icons.content_paste_rounded,
                                    color: isDark
                                        ? const Color(0xFF81C784)
                                        : const Color(0xFF2E7D32),
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    final data = await Clipboard.getData(
                                      Clipboard.kTextPlain,
                                    );
                                    final text = data?.text?.trim() ?? '';
                                    if (text.isNotEmpty) {
                                      driveUrlCtrl.text = text;
                                      setModalState(() {});
                                    }
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Buka Google Drive',
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    color: Color(0xFF1A73E8),
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    try {
                                      await launchUrl(
                                        Uri.parse('https://drive.google.com'),
                                        mode: LaunchMode.externalApplication,
                                      );
                                    } catch (_) {}
                                  },
                                ),
                              ],
                            ),
                          ),
                          validator: (val) {
                            if (isGoogleDriveSource) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Tautan Google Drive wajib diisi';
                              }
                              final lower = val.trim().toLowerCase();
                              if (!lower.startsWith('http://') &&
                                  !lower.startsWith('https://')) {
                                return 'Awali tautan dengan https://';
                              }
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Pastikan akses file Google Drive disetel ke "Siapa saja yang memiliki link" agar dapat dibuka semua user.',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF90CAF9)
                                : Colors.blue.shade800,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // Deskripsi Materi
                      Text(
                        'Deskripsi & Rangkuman Materi *',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: labelColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: descCtrl,
                        maxLines: 3,
                        style: TextStyle(color: labelColor),
                        decoration: _inputDecoration(
                          hint:
                              'Jelaskan tujuan edukasi, sasaran penyuluhan, dan isi materi...',
                          icon: Icons.description_outlined,
                          isDark: isDark,
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Deskripsi materi wajib diisi';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 22),

                      // Tombol Submit
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isGoogleDriveSource
                                ? const Color(0xFF1A73E8)
                                : const Color(0xFFF57C00),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 2,
                          ),
                          onPressed: isUploading
                              ? null
                              : () async {
                            if (!formKey.currentState!.validate()) return;

                            if (!isGoogleDriveSource && selectedFile == null) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Silakan klik "Pilih File" untuk memilih dokumen dari folder lokal terlebih dahulu.',
                                  ),
                                  backgroundColor: Colors.red,
                                ),
                              );
                              return;
                            }

                            final driveUrl = isGoogleDriveSource
                                ? driveUrlCtrl.text.trim()
                                : '';

                            final fallbackName =
                                '${titleCtrl.text.trim().replaceAll(' ', '_')}.${selectedType.toLowerCase()}';

                            final resolvedFileName = selectedFile != null
                                ? selectedFile!.name
                                : (fileNameCtrl.text.trim().isNotEmpty
                                    ? fileNameCtrl.text.trim()
                                    : fallbackName);

                            final safeLocalPath = _safeFilePath(selectedFile);

                            final newMaterial = <String, dynamic>{
                              'title': titleCtrl.text.trim(),
                              'category': selectedCat,
                              'type': selectedType,
                              'drive_url': driveUrl,
                              'file_path': driveUrl.isNotEmpty
                                  ? driveUrl
                                  : (safeLocalPath.isNotEmpty
                                      ? safeLocalPath
                                      : 'materials/$resolvedFileName'),
                              'file_name': resolvedFileName,
                              'file_size': selectedFile != null
                                  ? _formatFileSize(selectedFile!.size)
                                  : '',
                              'description': descCtrl.text.trim(),
                              'uploader_name': _currentUserName,
                              'uploader_role': _currentUserRole == 'admin'
                                  ? 'Administrator Kehutanan'
                                  : 'Penyuluh Kehutanan',
                            };

                            final pickedFile = selectedFile;
                            setModalState(() => isUploading = true);
                            final errorMsg = await _saveNewMaterial(
                              newMaterial,
                              pickedFile: pickedFile,
                            );

                            if (!mounted) return;
                            if (errorMsg == null) {
                              if (ctx.mounted) {
                                Navigator.pop(ctx);
                              }
                            } else {
                              if (ctx.mounted) {
                                setModalState(() => isUploading = false);
                              }
                              ScaffoldMessenger.of(this.context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(errorMsg),
                                    backgroundColor: Colors.red.shade700,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                            }
                          },
                          icon: isUploading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_circle_outline_rounded),
                          label: Text(
                            isUploading
                                ? 'Mengunggah Materi...'
                                : 'Upload & Publikasikan Materi',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<String?> _saveNewMaterial(
    Map<String, dynamic> newMaterial, {
    PlatformFile? pickedFile,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = await TokenStorageService.getToken();

    if (!_isValidAuthToken(token)) {
      return 'Sesi login Anda tidak valid untuk mengunggah materi. Silakan login kembali.';
    }

    final uri = Uri.parse(ApiConstants.materialsUrl);
    final authToken = token.trim();

    try {
      late final http.Response response;

      if (pickedFile != null) {
        final bytes = pickedFile.bytes ??
            (pickedFile.path != null && pickedFile.path!.isNotEmpty
                ? await File(pickedFile.path!).readAsBytes()
                : null);

        if (bytes == null || bytes.isEmpty) {
          return 'Berkas yang dipilih kosong atau tidak dapat dibaca.';
        }

        final request = http.MultipartRequest('POST', uri);
        request.headers['Accept'] = 'application/json';
        request.headers['Authorization'] = 'Bearer $authToken';

        request.fields['title'] = (newMaterial['title'] ?? '').toString();
        request.fields['category_name'] =
            (newMaterial['category'] ?? 'Penyuluhan').toString();
        request.fields['file_type'] =
            (newMaterial['type'] ?? 'PDF').toString();
        request.fields['file_name'] =
            (newMaterial['file_name'] ?? pickedFile.name).toString();
        request.fields['description'] =
            (newMaterial['description'] ?? '').toString();
        request.fields['uploader_name'] =
            (newMaterial['uploader_name'] ?? _currentUserName).toString();
        request.fields['uploader_role'] =
            (newMaterial['uploader_role'] ?? 'Penyuluh Kehutanan').toString();

        request.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: pickedFile.name,
          ),
        );

        final streamed =
            await request.send().timeout(const Duration(seconds: 45));
        response = await http.Response.fromStream(streamed);
      } else {
        final headers = {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $authToken',
        };

        response = await http
            .post(
              uri,
              headers: headers,
              body: jsonEncode({
                'title': newMaterial['title'],
                'category_name': newMaterial['category'],
                'file_type': newMaterial['type'],
                'file_name': newMaterial['file_name'],
                'drive_url': newMaterial['drive_url'],
                'description': newMaterial['description'],
                'uploader_name': newMaterial['uploader_name'],
                'uploader_role': newMaterial['uploader_role'],
              }),
            )
            .timeout(const Duration(seconds: 30));
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        dynamic createdId;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map && decoded['success'] == false) {
            return (decoded['message'] ?? 'Gagal mengunggah materi.')
                .toString();
          }
          if (decoded is Map && decoded['data'] is Map) {
            createdId = (decoded['data'] as Map)['id'];
          }
        } catch (_) {}

        await _fetchLiveMaterialsFromServer(prefs);

        await NotificationService.instance.addMaterialCreatedNotification(
          title: (newMaterial['title'] ?? 'Materi Edukasi').toString(),
          category: (newMaterial['category'] ?? 'Penyuluhan').toString(),
          fileType: (newMaterial['type'] ?? 'PDF').toString(),
          materialId: createdId ?? '',
        );

        if (mounted) {
          setState(() {
            _errorMessage = null;
          });
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  'Materi "${newMaterial['title']}" (${newMaterial['file_name']}) berhasil diupload.',
                ),
                backgroundColor: const Color(0xFF2E7D32),
              ),
            );
        }
        return null;
      }

      return _extractServerError(
        response,
        fallback: 'Gagal mengunggah materi (HTTP ${response.statusCode}).',
      );
    } on TimeoutException {
      return 'Upload materi melebihi batas waktu (timeout). Periksa koneksi internet lalu coba lagi.';
    } on SocketException {
      return 'Tidak ada koneksi internet. Pastikan jaringan aktif sebelum mengunggah materi.';
    } on http.ClientException catch (e) {
      return 'Koneksi ke server terputus saat upload: ${e.message}';
    } catch (e) {
      debugPrint('Upload material error: $e');
      return 'Terjadi kesalahan saat mengunggah materi: $e';
    }
  }

  String _resolveMaterialExtension(Map<String, dynamic> material) {
    final fileName = (material['file_name'] ?? '').toString().trim().toLowerCase();
    if (fileName.contains('.')) {
      return fileName.split('.').last.trim();
    }
    return (material['type'] ?? material['file_type'] ?? 'pdf')
        .toString()
        .trim()
        .toLowerCase();
  }

  String _resolvePreviewUrl(Map<String, dynamic> material) {
    final rawDrive = (material['drive_url'] ?? '').toString().trim();
    final rawSignedPreview = (material['preview_url'] ?? '').toString().trim();
    final rawPath = (material['file_path'] ?? '').toString().trim();
    final rawDownload = (material['download_url'] ?? '').toString().trim();
    final id = (material['id'] ?? '').toString().trim();

    if (rawDrive.startsWith('http')) return rawDrive;
    if (rawSignedPreview.startsWith('http')) return rawSignedPreview;
    if (rawPath.startsWith('http')) return rawPath;

    if (id.isNotEmpty && !id.startsWith('MAT-') && int.tryParse(id) != null) {
      return ApiConstants.materialPreviewUrl(id);
    }

    if (rawDownload.startsWith('http')) {
      final uri = Uri.tryParse(rawDownload);
      if (uri != null) {
        final mergedParams = Map<String, String>.from(uri.queryParameters)
          ..['inline'] = '1';
        return uri.replace(queryParameters: mergedParams).toString();
      }
      return rawDownload;
    }

    if (rawPath.isNotEmpty && !rawPath.startsWith('/')) {
      return '${ApiConstants.baseUrl}/storage/$rawPath';
    }
    return '';
  }

  Future<void> _launchPreviewUri(Uri uri) async {
    final mode = kIsWeb
        ? LaunchMode.platformDefault
        : LaunchMode.inAppBrowserView;
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: mode);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    if (!launched) {
      await launchUrl(uri);
    }
  }

  /// Membuka mode preview langsung tanpa memaksa download ke penyimpanan perangkat.
  /// Di APK Mobile/Desktop: membuka halaman viewer in-app (`MaterialPreviewPage`).
  /// Di Web: menggunakan tab browser inline yang ringan untuk PDF & Office.
  Future<void> _handlePreviewMaterial(Map<String, dynamic> material) async {
    final ext = _resolveMaterialExtension(material);
    final previewUrl = _resolvePreviewUrl(material);
    final dataUri = (material['file_data_uri'] ?? '').toString().trim();

    if (!kIsWeb &&
        (previewUrl.isNotEmpty ||
            dataUri.isNotEmpty ||
            {'jpg', 'jpeg', 'png', 'webp', 'gif', 'pdf', 'txt', 'md', 'csv', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'}
                .contains(ext))) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MaterialPreviewPage(
            material: material,
            ext: ext,
            previewUrl: previewUrl,
            onDownload: () => _handleDownloadMaterial(material),
          ),
        ),
      );
      return;
    }

    if ({'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(ext)) {
      if (!mounted) return;
      _showImagePreviewDialog(material, previewUrl);
      return;
    }

    if (ext == 'pdf') {
      if (previewUrl.isNotEmpty) {
        try {
          await _launchPreviewUri(Uri.parse(previewUrl));
          return;
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Gagal membuka pratinjau PDF: $e')),
            );
          }
        }
      } else if (dataUri.isNotEmpty) {
        try {
          await _launchPreviewUri(Uri.parse(dataUri));
          return;
        } catch (_) {}
      }
      if (mounted) _showDocumentReaderDialog(material);
      return;
    }

    if ({'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'}.contains(ext)) {
      if (!mounted) return;
      _showOfficePreviewDialog(material, previewUrl);
      return;
    }

    if (previewUrl.isNotEmpty && previewUrl.startsWith('http')) {
      try {
        await _launchPreviewUri(Uri.parse(previewUrl));
        return;
      } catch (_) {}
    }

    if (mounted) {
      _showDocumentReaderDialog(material);
    }
  }

  void _showImagePreviewDialog(
    Map<String, dynamic> material,
    String previewUrl,
  ) {
    final title = (material['title'] ?? 'Pratinjau Gambar').toString();
    final dataUri = (material['file_data_uri'] ?? '').toString();
    Uint8List? memoryBytes;
    if (dataUri.startsWith('data:image/') && dataUri.contains(',')) {
      try {
        memoryBytes = base64Decode(dataUri.split(',').last);
      } catch (_) {}
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Theme.of(context).cardColor,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
                child: Row(
                  children: [
                    const Icon(
                      Icons.image_outlined,
                      color: Color(0xFF2E7D32),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF1E2923),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Unduh File',
                      onPressed: () {
                        Navigator.pop(ctx);
                        _handleDownloadMaterial(material);
                      },
                      icon: const Icon(Icons.download_rounded),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: Container(
                  width: double.infinity,
                  color: isDark
                      ? const Color(0xFF121814)
                      : const Color(0xFFF6F8F5),
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Center(
                      child: memoryBytes != null
                          ? Image.memory(memoryBytes, fit: BoxFit.contain)
                          : previewUrl.isNotEmpty
                          ? Image.network(
                              previewUrl,
                              fit: BoxFit.contain,
                              loadingBuilder: (context, child, progress) {
                                if (progress == null) return child;
                                return const Padding(
                                  padding: EdgeInsets.all(40),
                                  child: CircularProgressIndicator(
                                    color: Color(0xFF2E7D32),
                                  ),
                                );
                              },
                              errorBuilder: (_, _, _) => const Padding(
                                padding: EdgeInsets.all(32),
                                child: Text(
                                  'Gagal memuat pratinjau gambar dari server.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : const Padding(
                              padding: EdgeInsets.all(32),
                              child: Text('Gambar pratinjau tidak tersedia.'),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showOfficePreviewDialog(
    Map<String, dynamic> material,
    String previewUrl,
  ) {
    final title = (material['title'] ?? 'Pratinjau Dokumen').toString();
    final fileName = (material['file_name'] ?? 'Dokumen').toString();
    final type = (material['type'] ?? 'DOCX').toString().toUpperCase();
    final desc = (material['description'] ?? '').toString().trim();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasPublicHttpUrl = previewUrl.startsWith('http');
    final viewerUrl = hasPublicHttpUrl
        ? (previewUrl.contains('drive.google.com') ||
                  previewUrl.contains('docs.google.com')
              ? previewUrl
              : 'https://docs.google.com/gview?embedded=true&url=${Uri.encodeComponent(previewUrl)}')
        : '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(_getTypeIcon(type), color: _getTypeColor(type)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF1E2923),
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Berkas: $fileName ($type)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
                ),
              ),
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                hasPublicHttpUrl
                    ? 'Anda dapat membuka dokumen ini langsung di penampil dokumen online tanpa mengunduhnya ke perangkat, atau pilih Unduh File untuk menyimpan salinan offline.'
                    : 'Dokumen ini tersedia di cache lokal. Gunakan Unduh File untuk membukanya dengan aplikasi dokumen di perangkat.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white60 : Colors.grey.shade700,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (viewerUrl.isNotEmpty)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await _launchPreviewUri(Uri.parse(viewerUrl));
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Gagal membuka pratinjau: $e')),
                    );
                  }
                }
              },
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('Buka Pratinjau'),
            ),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _handleDownloadMaterial(material);
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Unduh File'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  /// Mengunduh materi dan menyimpannya ke penyimpanan HP user
  Future<void> _handleDownloadMaterial(Map<String, dynamic> material) async {
    final id = (material['id'] ??
            material['title'] ??
            'MAT-${DateTime.now().millisecondsSinceEpoch}')
        .toString();
    if (_downloadingIds.contains(id)) return;

    setState(() {
      _downloadingIds.add(id);
    });

    final fileName =
        (material['file_name'] ?? material['title'] ?? 'Materi Kehutanan')
            .toString();

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Mengunduh $fileName...',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );

    try {
      final result =
          await MaterialDownloadService.instance.downloadMaterial(material);

      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      if (result.success && result.filePath != null) {
        final filePath = result.filePath!;
        final dirName = result.displayPath ??
            (filePath.contains('Phonebook_Materi')
                ? 'Download/Phonebook_Materi'
                : 'Download');

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1E3F24),
            duration: const Duration(seconds: 8),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFF81C784),
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Berhasil Diunduh!',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${result.fileName}${result.formattedSize.isNotEmpty ? ' (${result.formattedSize})' : ''}\nTersimpan di: $dirName',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            action: SnackBarAction(
              label: 'Buka Berkas',
              textColor: const Color(0xFF81C784),
              onPressed: () async {
                final openResult =
                    await MaterialDownloadService.instance.openFile(filePath);
                if (openResult.type != ResultType.done && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Tidak dapat membuka berkas: ${openResult.message}. Berkas tersimpan di folder Download HP.',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text(result.message),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text('Gagal mengunduh: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloadingIds.remove(id);
        });
      }
    }
  }

  void _showMaterialDetail(Map<String, dynamic> material) {
    final type = (material['type'] ?? 'PDF').toString().toUpperCase();
    final uploaderName =
        (material['uploader_name'] ?? 'Penyuluh Kehutanan').toString();
    final uploaderRole = (material['uploader_role'] ?? 'Penyuluh').toString();
    final uploadedAt = (material['uploaded_at'] ?? 'Baru saja').toString();
    final title = (material['title'] ?? '').toString();
    final desc = (material['description'] ?? '').toString();
    final category = (material['category'] ?? 'Penyuluhan').toString();
    final fileName =
        (material['file_name'] ?? 'Dokumen_Materi.pdf').toString();
    final fileSize = (material['file_size'] ?? '').toString();
    final rawUrl =
        (material['drive_url'] ?? material['file_path'] ?? '').toString();
    final bool isGoogleDrive = rawUrl.contains('drive.google.com') ||
        rawUrl.contains('docs.google.com') ||
        (rawUrl.startsWith('http') && rawUrl.contains('drive'));

    final materialUserId = (material['user_id'] ?? '').toString().trim();
    final isUploader = _currentUserRole == 'admin' ||
        (materialUserId.isNotEmpty && _currentUserId.isNotEmpty
            ? materialUserId == _currentUserId
            : (uploaderName.toLowerCase() == _currentUserName.toLowerCase() ||
                (_currentUserEmail.isNotEmpty &&
                    uploaderName.toLowerCase() ==
                        _currentUserEmail.toLowerCase())));

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDownloading = _downloadingIds.contains(
      (material['id'] ?? material['title'] ?? '').toString(),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 30),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Materi
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: _getTypeColor(type)
                            .withValues(alpha: isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        _getTypeIcon(type),
                        color: _getTypeColor(type),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF1E2923),
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1B3B22)
                                      : const Color(0xFF2E7D32)
                                          .withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  category,
                                  style: TextStyle(
                                    color: isDark
                                        ? const Color(0xFF81C784)
                                        : const Color(0xFF2E7D32),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF2D3530)
                                      : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  type,
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.grey.shade800,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),
                const Divider(),
                const SizedBox(height: 12),

                // KARTU INFORMASI PENGUNGGAH (UPLOADED BY)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E2822)
                        : const Color(0xFFF9FBF9),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF2E3D34)
                          : Colors.grey.shade200,
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: const Color(0xFF2E7D32)
                            .withValues(alpha: isDark ? 0.25 : 0.12),
                        child: Text(
                          uploaderName.isNotEmpty
                              ? uploaderName[0].toUpperCase()
                              : 'U',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFF81C784)
                                : const Color(0xFF2E7D32),
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Diupload oleh',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.white60
                                        : Colors.grey.shade600,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: uploaderRole
                                            .toLowerCase()
                                            .contains('admin')
                                        ? (isDark
                                            ? const Color(0xFF351D4A)
                                            : Colors.deepPurple.shade50)
                                        : (isDark
                                            ? const Color(0xFF1B3B22)
                                            : Colors.green.shade50),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    uploaderRole.toLowerCase().contains('admin')
                                        ? 'Admin'
                                        : 'Penyuluh',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: uploaderRole
                                              .toLowerCase()
                                              .contains('admin')
                                          ? (isDark
                                              ? const Color(0xFFCE93D8)
                                              : Colors.deepPurple.shade800)
                                          : (isDark
                                              ? const Color(0xFF81C784)
                                              : Colors.green.shade800),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              uploaderName,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF1E2923),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              uploadedAt,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? Colors.white60
                                    : Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Deskripsi
                Text(
                  'Deskripsi Materi:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF1E2923),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: isDark ? Colors.white70 : const Color(0xFF374151),
                  ),
                ),

                const SizedBox(height: 14),

                // File attachment / Google Drive row
                if (isGoogleDrive) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F2537)
                          : const Color(0xFFE8F0FE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF1E496D)
                            : const Color(0xFFBDD7FB),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.add_to_drive_rounded,
                          color: Color(0xFF1A73E8),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Dokumen Tersedia di Google Drive',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: isDark
                                      ? const Color(0xFF90CAF9)
                                      : const Color(0xFF174EA6),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                rawUrl,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark
                                      ? Colors.white70
                                      : Colors.blue.shade900,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 18,
                            color: Color(0xFF1A73E8),
                          ),
                          tooltip: 'Salin Tautan Drive',
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: rawUrl));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Tautan Google Drive berhasil disalin ke clipboard.',
                                ),
                                backgroundColor: Color(0xFF1A73E8),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E2822)
                          : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF2E3D34)
                            : Colors.grey.shade200,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.attach_file,
                          size: 18,
                          color:
                              isDark ? Colors.white60 : Colors.grey.shade600,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            fileSize.isNotEmpty
                                ? '$fileName ($fileSize)'
                                : fileName,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? Colors.white70
                                  : Colors.grey.shade800,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 22),

                // ACTION BUTTONS: UNDUH KE HP & BUKA MATERI
                Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2E7D32),
                          foregroundColor: Colors.white,
                          elevation: 1,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: isDownloading
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                _handleDownloadMaterial(material);
                              },
                        icon: isDownloading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.download_rounded, size: 22),
                        label: Text(
                          isDownloading
                              ? 'Sedang Mengunduh...'
                              : (fileSize.isNotEmpty
                                  ? 'Unduh ke Penyimpanan HP ($fileSize)'
                                  : 'Unduh ke Penyimpanan HP'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark
                                    ? const Color(0xFF81C784)
                                    : const Color(0xFF2E7D32),
                                side: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF2E3D34)
                                      : const Color(0xFFC8E6C9),
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _handlePreviewMaterial(material);
                              },
                              icon: Icon(
                                isGoogleDrive
                                    ? Icons.open_in_browser_rounded
                                    : Icons.visibility_outlined,
                                size: 19,
                              ),
                              label: Text(
                                isGoogleDrive
                                    ? 'Buka di Google Drive'
                                    : 'Preview Langsung',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                        if (isUploader) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF245C3A).withValues(alpha: 0.2)
                                  : const Color(0xFFE8F5E9),
                              foregroundColor: isDark
                                  ? const Color(0xFF81C784)
                                  : const Color(0xFF2E7D32),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.edit_outlined),
                            tooltip: 'Edit Materi Ini',
                            onPressed: () {
                              Navigator.pop(ctx);
                              _showEditMaterialModal(material);
                            },
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? Colors.red.withValues(alpha: 0.15)
                                  : Colors.red.shade50,
                              foregroundColor: isDark
                                  ? Colors.red.shade300
                                  : Colors.red.shade700,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.delete_outline_rounded),
                            tooltip: 'Hapus Materi Ini',
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmDeleteMaterial(material);
                            },
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Menampilkan pratinjau isi materi jika file dibuka di dalam aplikasi
  void _showDocumentReaderDialog(Map<String, dynamic> material) {
    final title = (material['title'] ?? 'Materi Edukasi').toString();
    final fileName = (material['file_name'] ?? 'Dokumen').toString();
    final fileSize = (material['file_size'] ?? '').toString();
    final desc = (material['description'] ?? '').toString();
    final category = (material['category'] ?? 'Penyuluhan').toString();
    final uploader = (material['uploader_name'] ?? 'Penyuluh').toString();
    final type = (material['type'] ?? 'PDF').toString();
    final dataUri = (material['file_data_uri'] ?? '').toString();

    Uint8List? imageBytes;
    if (dataUri.startsWith('data:image/') && dataUri.contains(',')) {
      try {
        imageBytes = base64Decode(dataUri.split(',').last);
      } catch (_) {}
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF1E2923);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(_getTypeIcon(type), color: _getTypeColor(type)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1B3224)
                      : const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.insert_drive_file_outlined,
                      size: 18,
                      color: isDark
                          ? const Color(0xFF81C784)
                          : const Color(0xFF2E7D32),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        fileSize.isNotEmpty
                            ? '$fileName ($fileSize • $category • Oleh $uploader)'
                            : '$fileName ($category • Oleh $uploader)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFF81C784)
                              : const Color(0xFF1B5E20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (imageBytes != null) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    imageBytes,
                    fit: BoxFit.contain,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                'Isi / Ringkasan Materi:',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: isDark ? Colors.white70 : Colors.black87,
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2E7D32),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _handleDownloadMaterial(material);
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Unduh ke HP'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Tutup',
              style: TextStyle(
                color: isDark ? Colors.white70 : const Color(0xFF2E7D32),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showEditMaterialModal(Map<String, dynamic> material) {
    final titleCtrl = TextEditingController(text: (material['title'] ?? '').toString());
    final descCtrl = TextEditingController(text: (material['description'] ?? '').toString());
    final fileNameCtrl = TextEditingController(text: (material['file_name'] ?? '').toString());
    String selectedCat = (material['category'] ?? 'Penyuluhan').toString();
    String selectedType = (material['type'] ?? 'PDF').toString().toUpperCase();
    PlatformFile? replacementFile;
    bool isSaving = false;
    final formKey = GlobalKey<FormState>();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final labelColor = isDark ? Colors.white : const Color(0xFF1E2923);
            final subLabelColor = isDark ? Colors.white70 : Colors.grey.shade600;
            const primaryGreen = Color(0xFF245C3A);

            Future<void> pickReplacementFile() async {
              try {
                final file = await _pickLocalFileSafe();
                if (file != null) {
                  replacementFile = file;
                  fileNameCtrl.text = file.name;
                  final ext = file.name.contains('.')
                      ? file.name.split('.').last.toLowerCase()
                      : (file.extension ?? '').toLowerCase();
                  if (ext == 'pdf') {
                    selectedType = 'PDF';
                  } else if (ext == 'ppt' || ext == 'pptx') {
                    selectedType = 'PPT';
                  } else if (ext == 'doc' || ext == 'docx') {
                    selectedType = 'DOC';
                  } else if (ext == 'xls' || ext == 'xlsx') {
                    selectedType = 'XLS';
                  } else if (ext == 'mp4' || ext == 'mov' || ext == 'avi') {
                    selectedType = 'VIDEO';
                  }
                  setModalState(() {});
                }
              } catch (e) {
                debugPrint('Gagal memilih file pengganti: $e');
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1B3224) : const Color(0xFFE8F5E9),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.edit_note_rounded,
                              color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Edit Materi Edukasi',
                                  style: TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.bold,
                                    color: labelColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Perubahan akan langsung diperbarui ke database Supabase.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: subLabelColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: labelColor),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: titleCtrl,
                        style: TextStyle(color: labelColor),
                        decoration: InputDecoration(
                          labelText: 'Judul Materi *',
                          hintText: 'Misal: Modul Pembibitan Pohon Kopi',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          prefixIcon: const Icon(Icons.title_rounded),
                        ),
                        validator: (val) => val == null || val.trim().isEmpty ? 'Judul materi wajib diisi' : null,
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        value: _categories.contains(selectedCat) && selectedCat != 'Semua' ? selectedCat : 'Penyuluhan',
                        style: TextStyle(color: labelColor, fontSize: 14),
                        dropdownColor: Theme.of(context).cardColor,
                        decoration: InputDecoration(
                          labelText: 'Kategori Materi',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          prefixIcon: const Icon(Icons.category_outlined),
                        ),
                        items: _categories.where((c) => c != 'Semua').map((cat) {
                          return DropdownMenuItem(value: cat, child: Text(cat));
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) setModalState(() => selectedCat = val);
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: descCtrl,
                        maxLines: 3,
                        style: TextStyle(color: labelColor),
                        decoration: InputDecoration(
                          labelText: 'Deskripsi / Ringkasan Materi',
                          hintText: 'Tuliskan poin penting modul atau bimbingan teknis...',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          prefixIcon: const Icon(Icons.description_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF18221B) : const Color(0xFFF7FAF7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFDCE6DC)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(_getTypeIcon(selectedType), color: _getTypeColor(selectedType), size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    fileNameCtrl.text.isNotEmpty ? fileNameCtrl.text : 'Berkas belum dipilih',
                                    style: TextStyle(fontWeight: FontWeight.w600, color: labelColor, fontSize: 13),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: pickReplacementFile,
                                icon: const Icon(Icons.folder_open_rounded, size: 18),
                                label: Text(replacementFile == null ? 'Ganti File Berkas (Opsional)' : 'Pilih File Lain'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primaryGreen,
                                  side: const BorderSide(color: primaryGreen),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: isSaving ? null : () async {
                            if (!formKey.currentState!.validate()) return;
                            final messenger = ScaffoldMessenger.of(this.context);
                            final prefs = await SharedPreferences.getInstance();
                            final token = await TokenStorageService.getToken();
                            final idStr = (material['id'] ?? '').toString();

                            if (!_isValidAuthToken(token)) {
                              messenger
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: const Text(
                                      'Sesi login tidak valid untuk mengedit materi. Silakan login kembali.',
                                    ),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                );
                              return;
                            }

                            setModalState(() => isSaving = true);
                            final authToken = token.trim();
                            final uri = Uri.parse(
                              '${ApiConstants.baseUrl}/api/materials/$idStr',
                            );

                            try {
                              late final http.Response response;
                              if (replacementFile != null) {
                                final bytes = replacementFile!.bytes ??
                                    (replacementFile!.path != null &&
                                            replacementFile!.path!.isNotEmpty
                                        ? await File(replacementFile!.path!)
                                            .readAsBytes()
                                        : null);
                                if (bytes == null || bytes.isEmpty) {
                                  if (ctx.mounted) {
                                    setModalState(() => isSaving = false);
                                  }
                                  messenger
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: const Text(
                                          'Berkas pengganti kosong atau tidak dapat dibaca.',
                                        ),
                                        backgroundColor: Colors.red.shade700,
                                      ),
                                    );
                                  return;
                                }
                                final req = http.MultipartRequest('POST', uri);
                                req.headers['Accept'] = 'application/json';
                                req.headers['Authorization'] =
                                    'Bearer $authToken';
                                req.fields['title'] = titleCtrl.text.trim();
                                req.fields['category_name'] = selectedCat;
                                req.fields['description'] =
                                    descCtrl.text.trim();
                                req.fields['file_type'] = selectedType;
                                req.files.add(
                                  http.MultipartFile.fromBytes(
                                    'file',
                                    bytes,
                                    filename: replacementFile!.name,
                                  ),
                                );
                                final streamed = await req
                                    .send()
                                    .timeout(const Duration(seconds: 45));
                                response =
                                    await http.Response.fromStream(streamed);
                              } else {
                                final headers = {
                                  'Accept': 'application/json',
                                  'Content-Type': 'application/json',
                                  'Authorization': 'Bearer $authToken',
                                };
                                response = await http
                                    .post(
                                      uri,
                                      headers: headers,
                                      body: jsonEncode({
                                        'title': titleCtrl.text.trim(),
                                        'category_name': selectedCat,
                                        'description': descCtrl.text.trim(),
                                        'file_type': selectedType,
                                      }),
                                    )
                                    .timeout(const Duration(seconds: 30));
                              }

                              if (response.statusCode == 200) {
                                if (ctx.mounted) {
                                  Navigator.pop(ctx);
                                }
                                if (mounted) {
                                  await _fetchLiveMaterialsFromServer(prefs);
                                  messenger
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Materi "${titleCtrl.text.trim()}" berhasil diperbarui.',
                                        ),
                                        backgroundColor:
                                            const Color(0xFF2E7D32),
                                      ),
                                    );
                                }
                              } else {
                                if (ctx.mounted) {
                                  setModalState(() => isSaving = false);
                                }
                                messenger
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        _extractServerError(
                                          response,
                                          fallback:
                                              'Gagal memperbarui materi (HTTP ${response.statusCode}).',
                                        ),
                                      ),
                                      backgroundColor: Colors.red.shade700,
                                    ),
                                  );
                              }
                            } on TimeoutException {
                              if (ctx.mounted) {
                                setModalState(() => isSaving = false);
                              }
                              messenger
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: const Text(
                                      'Waktu pembaruan materi habis. Silakan coba lagi.',
                                    ),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                );
                            } on SocketException {
                              if (ctx.mounted) {
                                setModalState(() => isSaving = false);
                              }
                              messenger
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: const Text(
                                      'Tidak ada koneksi internet.',
                                    ),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                );
                            } catch (e) {
                              if (ctx.mounted) {
                                setModalState(() => isSaving = false);
                              }
                              debugPrint('Sync edit material error: $e');
                              messenger
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Gagal memperbarui materi: $e',
                                    ),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                );
                            }
                          },
                          icon: isSaving
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.check_circle_outline_rounded),
                          label: Text(isSaving ? 'Menyimpan...' : 'Simpan Perubahan'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF245C3A),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      titleCtrl.dispose();
      descCtrl.dispose();
      fileNameCtrl.dispose();
    });
  }

  void _confirmDeleteMaterial(Map<String, dynamic> material) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).cardColor,
        title: Text(
          'Hapus Materi?',
          style: TextStyle(color: isDark ? Colors.white : Colors.black87),
        ),
        content: Text(
          'Materi "${material['title']}" akan dihapus dari server.',
          style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final messenger = ScaffoldMessenger.of(context);
              final prefs = await SharedPreferences.getInstance();
              final idStr = (material['id'] ?? '').toString();
              final token = await TokenStorageService.getToken();

              if (!_isValidAuthToken(token)) {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text(
                        'Sesi login tidak valid untuk menghapus materi. Silakan login kembali.',
                      ),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                return;
              }

              try {
                final res = await http
                    .delete(
                      Uri.parse('${ApiConstants.baseUrl}/api/materials/$idStr'),
                      headers: {
                        'Accept': 'application/json',
                        'Authorization': 'Bearer ${token.trim()}',
                      },
                    )
                    .timeout(const Duration(seconds: 30));

                if (res.statusCode == 200) {
                  if (mounted) {
                    await _fetchLiveMaterialsFromServer(prefs);
                    messenger
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text('Materi berhasil dihapus.'),
                          backgroundColor: Color(0xFF2E7D32),
                        ),
                      );
                  }
                } else {
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          _extractServerError(
                            res,
                            fallback:
                                'Gagal menghapus materi (HTTP ${res.statusCode}).',
                          ),
                        ),
                        backgroundColor: Colors.red.shade700,
                      ),
                    );
                }
              } on TimeoutException {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text(
                        'Waktu penghapusan materi habis. Silakan coba lagi.',
                      ),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
              } on SocketException {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text('Tidak ada koneksi internet.'),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
              } catch (e) {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text('Gagal menghapus materi: $e'),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
              }
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }

  Color _getTypeColor(String type) {
    switch (type.toUpperCase()) {
      case 'PDF':
        return const Color(0xFFE65100);
      case 'DOC':
      case 'WORD':
        return const Color(0xFF1565C0);
      case 'PPT':
      case 'SLIDES':
        return const Color(0xFFD84315);
      case 'XLS':
      case 'EXCEL':
        return const Color(0xFF2E7D32);
      case 'VIDEO':
        return const Color(0xFF6A1B9A);
      default:
        return const Color(0xFF00897B);
    }
  }

  IconData _getTypeIcon(String type) {
    switch (type.toUpperCase()) {
      case 'PDF':
        return Icons.picture_as_pdf_rounded;
      case 'DOC':
      case 'WORD':
        return Icons.description_rounded;
      case 'PPT':
      case 'SLIDES':
        return Icons.slideshow_rounded;
      case 'XLS':
      case 'EXCEL':
        return Icons.table_chart_rounded;
      case 'VIDEO':
        return Icons.play_circle_fill_rounded;
      default:
        return Icons.menu_book_rounded;
    }
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
    bool isDark = false,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: isDark ? Colors.white38 : Colors.grey.shade400,
        fontSize: 13,
      ),
      prefixIcon: Icon(
        icon,
        color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
        size: 20,
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      filled: true,
      fillColor: isDark ? const Color(0xFF243329) : const Color(0xFFF9FBF9),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF2E3D34) : Colors.grey.shade300,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF2E3D34) : Colors.grey.shade300,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
          width: 1.8,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredMaterials;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mediaQuery = MediaQuery.of(context);
    final isCompactWidth = mediaQuery.size.width < 360;

    // Deteksi apakah halaman berada di dalam tab dengan Bottom Navigation Bar
    final bool hasBottomNav =
        widget.hasBottomNav ?? !(ModalRoute.of(context)?.canPop ?? false);
    // Hitung jarak aman dinamis terhadap BottomNavigationBar (88 px) + safe area sistem
    final double systemBottom = mediaQuery.viewPadding.bottom;
    final double effectiveBottomOverlay = hasBottomNav
        ? math.max(mediaQuery.padding.bottom, 88.0 + systemBottom)
        : systemBottom;
    // Spacing konsisten 14 px di atas garis atas BottomNavigationBar / batas bawah aman
    final double fabBottomMargin = effectiveBottomOverlay + 14.0;
    // Jarak aman scrolling di bagian bawah agar konten paling bawah tidak tertutup FAB/BottomNav
    final double bottomScrollPadding = fabBottomMargin + 72.0;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'Materi Edukasi Kehutanan',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: isDark ? Colors.white : const Color(0xFF1E2923),
          ),
        ),
        backgroundColor: isDark ? const Color(0xFF18221B) : Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              onPressed: _showUploadMaterialModal,
              style: TextButton.styleFrom(
                backgroundColor:
                    const Color(0xFFF57C00).withValues(alpha: 0.14),
                foregroundColor: const Color(0xFFF57C00),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.cloud_upload_outlined, size: 17),
              label: const Text(
                'Upload',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.refresh_rounded,
              color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
            ),
            tooltip: 'Segarkan Materi',
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              setState(() => _isLoading = true);
              final prefs = await SharedPreferences.getInstance();
              final err = await _fetchLiveMaterialsFromServer(prefs);
              if (mounted) {
                setState(() => _isLoading = false);
                if (err != null && _materials.isNotEmpty) {
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(err),
                        backgroundColor: Colors.red.shade700,
                      ),
                    );
                }
              }
            },
          ),
          if (hasBottomNav)
            IconButton(
              icon: Icon(
                Icons.person_outline_rounded,
                color: isDark
                    ? const Color(0xFF81C784)
                    : const Color(0xFF2E7D32),
              ),
              tooltip: 'Profil',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ProfilPage()),
              ),
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: const Color(0xFF2E7D32),
          onRefresh: () async {
            final messenger = ScaffoldMessenger.of(context);
            final prefs = await SharedPreferences.getInstance();
            final err = await _fetchLiveMaterialsFromServer(prefs);
            if (mounted && err != null && _materials.isNotEmpty) {
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(err),
                    backgroundColor: Colors.red.shade700,
                  ),
                );
            }
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              bottomScrollPadding,
            ),
            children: [
              // Banner Edukasi Publik
              Container(
                padding: EdgeInsets.all(isCompactWidth ? 14 : 18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF285C2E), Color(0xFF388E3C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF285C2E).withValues(alpha: 0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.menu_book_rounded,
                        size: 34,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Materi Edukasi Bersama',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Dapat diakses oleh seluruh user & penyuluh. Lengkapi referensi dan panduan lapangan Anda.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Kolom Pencarian
              TextField(
                onChanged: (val) {
                  setState(() => _searchQuery = val);
                },
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  hintText: 'Cari materi, kategori, atau nama pengunggah...',
                  hintStyle: TextStyle(
                    color: isDark ? Colors.white38 : Colors.grey.shade400,
                    fontSize: 13,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: isDark
                        ? const Color(0xFF81C784)
                        : const Color(0xFF2E7D32),
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _searchQuery = ''),
                        )
                      : null,
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E2822) : Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF2E3D34)
                          : Colors.grey.shade200,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF2E3D34)
                          : Colors.grey.shade200,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF81C784)
                          : const Color(0xFF2E7D32),
                      width: 1.5,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Kategori Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _categories.map((cat) {
                    final isSelected = _selectedCategory == cat;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(cat),
                        selected: isSelected,
                        onSelected: (selected) {
                          setState(() {
                            _selectedCategory = cat;
                          });
                        },
                        selectedColor: isDark
                            ? const Color(0xFF26352B)
                            : const Color(0xFF2E7D32),
                        backgroundColor:
                            isDark ? const Color(0xFF1E2822) : Colors.white,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected
                              ? (isDark
                                  ? const Color(0xFF81C784)
                                  : Colors.white)
                              : (isDark
                                  ? Colors.white70
                                  : Colors.grey.shade800),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(
                            color: isSelected
                                ? (isDark
                                    ? const Color(0xFF81C784)
                                    : const Color(0xFF2E7D32))
                                : (isDark
                                    ? const Color(0xFF2E3D34)
                                    : Colors.grey.shade300),
                          ),
                        ),
                        showCheckmark: false,
                      ),
                    );
                  }).toList(),
                ),
              ),

              const SizedBox(height: 18),

              // Header Daftar & Jumlah
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Daftar Materi Edukasi',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF1E2923),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1B3224)
                          : const Color(0xFF2E7D32).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${filtered.length} Materi',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? const Color(0xFF81C784)
                            : const Color(0xFF2E7D32),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              if (_isLoading)
                const MotionSkeletonList(itemCount: 4)
              else if (_errorMessage != null && _materials.isEmpty)
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E2822) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF2E3D34)
                          : Colors.grey.shade200,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 48,
                        color: Colors.orange.shade400,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Gagal Memuat Materi',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color:
                              isDark ? Colors.white : const Color(0xFF1E2923),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color:
                              isDark ? Colors.white70 : Colors.grey.shade600,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2E7D32),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _loadUserAndMaterials,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                )
              else if (filtered.isEmpty)
                MotionSearchSwitcher(
                  child: Container(
                    key: ValueKey('materi_empty_${_searchQuery.trim()}_$_selectedCategory'),
                    padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E2822) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF2E3D34)
                          : Colors.grey.shade200,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      Icon(
                        Icons.menu_book_outlined,
                        size: 56,
                        color: isDark
                            ? const Color(0xFF81C784)
                            : Colors.grey.shade400,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _materials.isEmpty
                            ? 'Belum Ada Materi Edukasi'
                            : 'Tidak ada materi yang sesuai filter',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                          color:
                              isDark ? Colors.white : const Color(0xFF1E2923),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _materials.isEmpty
                            ? 'Materi edukasi dari database akan tampil di sini. Anda juga dapat mengunggah dokumen PDF, Word, PPT, atau tautan Google Drive.'
                            : 'Coba ubah kata kunci pencarian atau kategori filter di atas.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color:
                              isDark ? Colors.white70 : Colors.grey.shade600,
                        ),
                      ),
                      if (_materials.isEmpty) ...[
                        const SizedBox(height: 16),
                        MotionPressable(
                          child: ElevatedButton.icon(
                            onPressed: _showUploadMaterialModal,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFF57C00),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(
                              Icons.cloud_upload_outlined,
                              size: 18,
                            ),
                            label: const Text(
                              'Upload Materi Pertama',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                )
              else
                MotionSearchSwitcher(
                  child: Column(
                    key: ValueKey('materi_list_${_searchQuery.trim()}_$_selectedCategory'),
                    children: filtered.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final material = entry.value;
                      final itemKey = ValueKey(
                        'materi_card_${material['id'] ?? material['title'] ?? idx}',
                      );
                      return MotionFadeSlideIn(
                        key: itemKey,
                        index: idx,
                        child: MotionPressable(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _MaterialCard(
                              material: material,
                              isDownloading: _downloadingIds.contains(
                                (material['id'] ?? material['title'] ?? '').toString(),
                              ),
                              onPreview: () => _handlePreviewMaterial(material),
                              onDownload: () => _handleDownloadMaterial(material),
                              typeColor: _getTypeColor(
                                (material['type'] ?? 'PDF').toString(),
                              ),
                              typeIcon: _getTypeIcon(
                                (material['type'] ?? 'PDF').toString(),
                              ),
                              onTap: () => _showMaterialDetail(material),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
      floatingActionButtonLocation:
          _MateriFabLocation(bottomMargin: fabBottomMargin),
      floatingActionButton: MotionPressable(
        child: FloatingActionButton.extended(
          onPressed: _showUploadMaterialModal,
          backgroundColor: const Color(0xFFF57C00),
          foregroundColor: Colors.white,
          elevation: 4,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(
            isCompactWidth ? 'Upload' : 'Upload Materi',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );
  }
}

class _MateriFabLocation extends FloatingActionButtonLocation {
  final double bottomMargin;

  const _MateriFabLocation({required this.bottomMargin});

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final double fabX = math.max(
      16.0,
      scaffoldGeometry.scaffoldSize.width -
          scaffoldGeometry.floatingActionButtonSize.width -
          16.0,
    );

    final double safeBottom = math.max(
      bottomMargin,
      scaffoldGeometry.minInsets.bottom + 14.0,
    );

    final double fabY = math.max(
      0.0,
      scaffoldGeometry.scaffoldSize.height -
          scaffoldGeometry.floatingActionButtonSize.height -
          safeBottom,
    );

    return Offset(fabX, fabY);
  }
}

class _MaterialCard extends StatelessWidget {
  final Map<String, dynamic> material;
  final Color typeColor;
  final IconData typeIcon;
  final bool isDownloading;
  final VoidCallback onPreview;
  final VoidCallback onDownload;
  final VoidCallback onTap;

  const _MaterialCard({
    required this.material,
    required this.typeColor,
    required this.typeIcon,
    required this.isDownloading,
    required this.onPreview,
    required this.onDownload,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final title = (material['title'] ?? '').toString();
    final type = (material['type'] ?? 'PDF').toString();
    final category = (material['category'] ?? 'Penyuluhan').toString();
    final uploaderName =
        (material['uploader_name'] ?? 'Penyuluh Kehutanan').toString();
    final uploaderRole = (material['uploader_role'] ?? 'Penyuluh').toString();
    final uploadedAt = (material['uploaded_at'] ?? 'Baru saja').toString();
    final description = (material['description'] ?? '').toString();
    final driveUrl =
        (material['drive_url'] ?? material['file_path'] ?? '').toString();
    final bool isGoogleDrive = driveUrl.contains('drive.google.com') ||
        driveUrl.contains('docs.google.com') ||
        (driveUrl.startsWith('http') && driveUrl.contains('drive'));

    final isAdmin = uploaderRole.toLowerCase().contains('admin');
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E2822) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? const Color(0xFF2E3D34) : Colors.grey.shade200,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(typeIcon, color: typeColor, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF1E2923),
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1B3B22)
                                  : const Color(0xFF2E7D32)
                                      .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              category,
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF81C784)
                                    : const Color(0xFF2E7D32),
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF2D3530)
                                  : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              type,
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white70
                                    : Colors.grey.shade700,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (isGoogleDrive)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF0F2537)
                                    : const Color(0xFFE8F0FE),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF1E496D)
                                      : const Color(0xFFBDD7FB),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.cloud_done_rounded,
                                    size: 11,
                                    color: isDark
                                        ? const Color(0xFF64B5F6)
                                        : const Color(0xFF1A73E8),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Google Drive',
                                    style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFF64B5F6)
                                          : const Color(0xFF1A73E8),
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white70 : Colors.grey.shade600,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: isAdmin
                      ? (isDark
                          ? const Color(0xFF351D4A)
                          : Colors.deepPurple.shade100)
                      : const Color(0xFF2E7D32).withValues(alpha: 0.15),
                  child: Text(
                    uploaderName.isNotEmpty
                        ? uploaderName[0].toUpperCase()
                        : 'U',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isAdmin
                          ? (isDark
                              ? const Color(0xFFCE93D8)
                              : Colors.deepPurple.shade800)
                          : (isDark
                              ? const Color(0xFF81C784)
                              : const Color(0xFF2E7D32)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RichText(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        text: TextSpan(
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                isDark ? Colors.white60 : Colors.grey.shade700,
                          ),
                          children: [
                            const TextSpan(text: 'Diupload oleh: '),
                            TextSpan(
                              text: uploaderName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF1E2923),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (uploadedAt.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          uploadedAt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white54 : Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Preview Langsung',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 34, minHeight: 34),
                  icon: Icon(
                    Icons.visibility_outlined,
                    size: 20,
                    color: isDark
                        ? const Color(0xFF81C784)
                        : const Color(0xFF2E7D32),
                  ),
                  onPressed: onPreview,
                ),
                IconButton(
                  tooltip: 'Unduh File',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 34, minHeight: 34),
                  icon: isDownloading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: isDark
                                ? const Color(0xFF81C784)
                                : const Color(0xFF2E7D32),
                          ),
                        )
                      : Icon(
                          Icons.download_rounded,
                          size: 20,
                          color: isDark
                              ? const Color(0xFF81C784)
                              : const Color(0xFF2E7D32),
                        ),
                  onPressed: isDownloading ? null : onDownload,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}