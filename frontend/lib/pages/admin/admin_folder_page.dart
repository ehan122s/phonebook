import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../../services/laporan_service.dart';
import '../../widgets/laporan/report_dialogs.dart';
import 'services/admin_service.dart';

class AdminFolderPage extends StatefulWidget {
  final Map<String, String>? initialUser;

  const AdminFolderPage({super.key, this.initialUser});

  static const Color kPrimary = Color(0xFF245C3A);
  static const Color kSecondary = Color(0xFF4F8A5B);
  static const Color kLightGreen = Color(0xFFE8F2E8);
  static const Color kSoftGreen = Color(0xFFF2F7F0);
  static const Color kBackground = Color(0xFFF7F9F6);
  static const Color kCard = Color(0xFFFFFFFF);
  static const Color kTextPrimary = Color(0xFF24352A);
  static const Color kTextSecondary = Color(0xFF758278);
  static const Color kBorder = Color(0xFFE1EAE0);

  @override
  State<AdminFolderPage> createState() => _AdminFolderPageState();
}

class _AdminFolderPageState extends State<AdminFolderPage> {
  static const String _archiveStorageKey = 'phonebook_folder_archives_v1';
  static const String _usersStorageKey = 'phonebook_admin_users_v1';
  static const String _jadwalStorageKey = 'phonebook_jadwal_items_v1';
  static const String _laporanDraftKey = 'phonebook_laporan_drafts_v1';
  static const String _materialsStorageKey = 'phonebook_shared_materials_v2';

  String _searchQuery = '';
  String _selectedTypeFilter = 'Semua';

  /// 0 = Folder Seluruh User, 1 = Folder per Kategori, 2 = Semua Berkas
  int _viewMode = 0;

  /// Folder yang sedang dibuka oleh Admin (null = tampilan daftar folder utama)
  Map<String, dynamic>? _openedFolder;

  final List<Map<String, String>> _usersList = [];
  final List<Map<String, dynamic>> _allItems = [];
  bool _isLoading = false;
  String? _loadErrorMessage;
  final List<String> _categories = [
    'Penyuluhan',
    'Monitoring & Patroli',
    'Rehabilitasi Hutan',
    'Ekosistem & Konservasi',
    'Kelembagaan KTH',
  ];

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _bg => _isDark ? const Color(0xFF121814) : AdminFolderPage.kBackground;
  Color get _cardBg => _isDark ? const Color(0xFF1E2822) : AdminFolderPage.kCard;
  Color get _borderCol => _isDark ? const Color(0xFF2E3D34) : AdminFolderPage.kBorder;
  Color get _textPrimaryCol => _isDark ? Colors.white : AdminFolderPage.kTextPrimary;
  Color get _textSecondaryCol => _isDark ? Colors.white70 : AdminFolderPage.kTextSecondary;
  Color get _softGreenCol => _isDark ? const Color(0xFF26352B) : AdminFolderPage.kSoftGreen;
  Color get _lightGreenCol => _isDark ? const Color(0xFF1B3B22) : AdminFolderPage.kLightGreen;
  Color get _primaryCol => _isDark ? const Color(0xFF81C784) : AdminFolderPage.kPrimary;

  @override
  void initState() {
    super.initState();
    _loadAllUsersAndArchives();
  }

  @override
  void didUpdateWidget(covariant AdminFolderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = _initialUserKey(oldWidget.initialUser);
    final newKey = _initialUserKey(widget.initialUser);
    if (oldKey != newKey) {
      if (widget.initialUser == null) {
        if (_openedFolder != null && _openedFolder!['folderType'] == 'user') {
          setState(() => _openedFolder = null);
        }
      } else {
        _applyInitialUserIfNeeded();
      }
    }
  }

  String _initialUserKey(Map<String, String>? user) {
    if (user == null) return '';
    return '${user['id'] ?? ''}|${(user['email'] ?? '').toLowerCase()}|${user['name'] ?? ''}';
  }

  void _openUserFolder(Map<String, String> user) {
    final userName = (user['name'] ?? 'Penyuluh').trim();
    final userNip = (user['nip'] ?? '').trim();
    final userWilayah = (user['wilayah'] ?? 'CDK Wilayah Garut').trim();
    setState(() {
      _viewMode = 0;
      _openedFolder = {
        'folderType': 'user',
        'title': 'Folder $userName',
        'subtitle':
            'NIP: ${userNip.isEmpty ? '-' : userNip} • Wilayah: ${userWilayah.isEmpty ? '-' : userWilayah}',
        'filterKey': userName,
        'userId': (user['id'] ?? '').trim(),
        'userEmail': (user['email'] ?? '').trim().toLowerCase(),
      };
    });
  }

  void _applyInitialUserIfNeeded() {
    final target = widget.initialUser;
    if (target == null || !mounted) return;

    final targetId = (target['id'] ?? '').trim();
    final targetEmail = (target['email'] ?? '').trim().toLowerCase();
    final targetName = (target['name'] ?? '').trim().toLowerCase();

    Map<String, String>? matched;
    if (targetId.isNotEmpty) {
      for (final u in _usersList) {
        if ((u['id'] ?? '').trim() == targetId) {
          matched = u;
          break;
        }
      }
    }
    if (matched == null && targetEmail.isNotEmpty) {
      for (final u in _usersList) {
        if ((u['email'] ?? '').trim().toLowerCase() == targetEmail) {
          matched = u;
          break;
        }
      }
    }
    if (matched == null && targetName.isNotEmpty) {
      for (final u in _usersList) {
        if ((u['name'] ?? '').trim().toLowerCase() == targetName) {
          matched = u;
          break;
        }
      }
    }

    _openUserFolder(matched ?? target);
  }

  bool _itemBelongsToUser(
    Map<String, dynamic> item, {
    required String userName,
    String userId = '',
  }) {
    final itemUserId = (item['userId'] ?? '').toString().trim();
    if (userId.isNotEmpty && itemUserId.isNotEmpty) {
      return itemUserId == userId;
    }
    final itemUserName = (item['userName'] ?? '').toString().trim().toLowerCase();
    return itemUserName.isNotEmpty &&
        itemUserName == userName.trim().toLowerCase();
  }

  static bool _isDummyUser(String email, String id) {
    final lower = email.toLowerCase().trim();
    final lowerId = id.toLowerCase().trim();
    return lower == 'rizky@kehutanan.go.id' ||
        lower == 'siti.nur@kehutanan.go.id' ||
        lower == 'budi.santoso@kehutanan.go.id' ||
        lower == 'andi.wijaya@kehutanan.go.id' ||
        lower == 'atmin@gmail.com' ||
        lower == 'ehan@gmail.com' ||
        lower == 'petugas@kehutanan.go.id' ||
        lower == 'r4yy73@gmailcom' ||
        lower == 'test@example.com' ||
        lowerId == 'usr-001' ||
        lowerId == 'usr-002' ||
        lowerId == 'usr-003' ||
        lowerId == 'usr-004';
  }

  Future<void> _loadAllUsersAndArchives() async {
    if (mounted) setState(() => _isLoading = true);
    final prefs = await SharedPreferences.getInstance();

    final defaultUsers = <Map<String, String>>[];

    List<Map<String, String>> loadedUsers = defaultUsers;
    final rawUsers = prefs.getString(_usersStorageKey);
    if (rawUsers != null && rawUsers.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(rawUsers);
        loadedUsers = decoded
            .map(
              (e) => Map<String, String>.from(
                (e as Map).map((k, v) => MapEntry(k.toString(), '$v')),
              ),
            )
            .where((u) => !_isDummyUser(u['email'] ?? '', u['id'] ?? ''))
            .toList();
      } catch (_) {}
    }

    List<Map<String, dynamic>> items = [];
    final rawArchives = prefs.getString(_archiveStorageKey);
    if (rawArchives != null && rawArchives.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(rawArchives);
        items = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
      } catch (_) {}
    }

    // Sinkronkan juga jadwal & laporan yang dibuat di perangkat ini tanpa menimpa pemilik asli dengan user terakhir
    final rawJadwal = prefs.getString(_jadwalStorageKey);
    if (rawJadwal != null && rawJadwal.isNotEmpty) {
      try {
        final List<dynamic> jadwalList = jsonDecode(rawJadwal);
        for (final j in jadwalList) {
          final map = Map<String, dynamic>.from(j);
          final rawId = (map['id'] ?? '').toString().trim().toLowerCase();
          if ({'jadwal_1', 'jadwal_2', 'jadwal_3', 'jadwal_4', 'jadwal_5', 'jadwal_6'}.contains(rawId)) continue;
          final id = 'sync_jadwal_${map['id']}';
          if (!items.any((e) => e['id'] == id)) {
            items.insert(0, {
              'id': id,
              'judul': map['judul'] ?? 'Kegiatan Terjadwal',
              'tipe': 'Arsip Jadwal',
              'kategori': _normalizeCategory(
                (map['kategori'] ?? 'Penyuluhan').toString(),
              ),
              'userName': (map['pelapor'] ?? map['userName'] ?? 'Arsip Lokal').toString(),
              'wilayah': map['lokasi'] ?? 'Kecamatan Garut',
              'tanggal': map['tanggalIso'] ?? '20 Oktober 2026',
              'waktu': map['waktu'] ?? '08:00',
              'status': (map['isCompleted'] ?? false) ? 'Selesai' : 'Terjadwal',
              'deskripsi': map['catatan'] ??
                  'Arsip pelaksanaan jadwal kegiatan lapangan.',
            });
          }
        }
      } catch (_) {}
    }

    final rawLaporan = prefs.getString(_laporanDraftKey);
    if (rawLaporan != null && rawLaporan.isNotEmpty) {
      try {
        final List<dynamic> laporanList = jsonDecode(rawLaporan);
        for (final l in laporanList) {
          final map = Map<String, dynamic>.from(l);
          final id = 'sync_laporan_${map['id']}';
          if (!items.any((e) => e['id'] == id)) {
            items.insert(0, {
              'id': id,
              'judul': map['judul'] ?? 'Laporan Kegiatan',
              'tipe': 'Laporan',
              'kategori': _normalizeCategory(
                (map['jenis'] ?? 'Penyuluhan').toString(),
              ),
              'userName': (map['pelapor'] ?? map['userName'] ?? 'Arsip Lokal').toString(),
              'wilayah': map['lokasi'] ?? 'Garut',
              'tanggal': map['tanggal'] ?? '20 Oktober 2026',
              'waktu': '09:00',
              'status': map['status'] ?? 'Draft',
              'deskripsi':
                  map['isi'] ?? 'Dokumen laporan hasil kegiatan lapangan.',
            });
          }
        }
      } catch (_) {}
    }

    final rawMaterials = prefs.getString(_materialsStorageKey);
    if (rawMaterials != null && rawMaterials.isNotEmpty) {
      try {
        final List<dynamic> materials = jsonDecode(rawMaterials);
        for (final rawMaterial in materials) {
          if (rawMaterial is! Map) continue;
          final item = _mapMaterialToArchive(
            Map<String, dynamic>.from(rawMaterial),
          );
          if (!_hasArchiveItem(items, item)) items.add(item);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _usersList
        ..clear()
        ..addAll(AdminService.deduplicateUsers(loadedUsers));
      _allItems
        ..clear()
        ..addAll(items);
    });
    _applyInitialUserIfNeeded();
    await _refreshServerData(prefs: prefs);
  }

  bool _hasArchiveItem(
    List<Map<String, dynamic>> items,
    Map<String, dynamic> item,
  ) {
    return items.any(
      (existing) =>
          existing['tipe'] == item['tipe'] &&
          existing['serverId'] == item['serverId'],
    );
  }

  Map<String, dynamic> _mapReportToArchive(Map<String, dynamic> report) {
    final serverId = report['id'];
    return {
      'id': 'report_$serverId',
      'serverId': serverId,
      'userId': (report['user_id'] ?? report['user']?['id'] ?? '').toString(),
      'judul': report['judul'] ?? report['title'] ?? 'Laporan Kegiatan',
      'tipe': 'Laporan',
      'kategori': _normalizeCategory(
        (report['category_name'] ?? report['jenis'] ?? 'Penyuluhan')
            .toString(),
      ),
      'jenis': report['jenis'] ?? report['category_name'] ?? 'Laporan Kegiatan',
      'userName': report['pelapor'] ?? report['user']?['name'] ?? 'Pengguna',
      'wilayah': report['lokasi'] ?? report['location'] ?? '-',
      'tanggal': report['tanggal'] ?? report['activity_date'] ?? '-',
      'waktu': '-',
      'status': report['status'] ?? 'Draft',
      'statusApi': report['statusApi'] ?? report['status'],
      'deskripsi': report['isi'] ?? report['description'] ?? '',
      'foto': report['foto'] ?? report['photo_url'],
      'photos': report['photos'],
      'latitude': report['latitude'],
      'longitude': report['longitude'],
      'alamatGeolokasi': report['alamatGeolokasi'] ?? report['alamat_geolokasi'],
      'report_type': report['report_type'],
      'monitoring_data': report['monitoring_data'],
      'dynamic_data': report['dynamic_data'],
      'activity_name': report['activity_name'],
      'monitoring_period': report['monitoring_period'],
      'officer_name': report['officer_name'],
      'target_value': report['target_value'],
      'target_unit': report['target_unit'],
      'target_period': report['target_period'],
      'actual_value': report['actual_value'],
      'achievement_percentage': report['achievement_percentage'],
      'remaining_target': report['remaining_target'],
      'achievement_status': report['achievement_status'],
      'field_facts': report['field_facts'],
      'obstacles': report['obstacles'],
      'failure_causes': report['failure_causes'],
      'recommendations': report['recommendations'],
      'follow_up_plan': report['follow_up_plan'],
      'next_target_date': report['next_target_date'],
    };
  }

  Map<String, dynamic> _mapMaterialToArchive(Map<String, dynamic> material) {
    final category = material['category'] is Map
        ? Map<String, dynamic>.from(material['category'])
        : <String, dynamic>{};
    final serverId = material['id'];
    return {
      'id': 'material_$serverId',
      'serverId': serverId,
      'userId': (material['user_id'] ?? material['user']?['id'] ?? '').toString(),
      'judul': material['title'] ?? 'Materi Penyuluhan',
      'tipe': 'Materi',
      'kategori': _normalizeCategory(
        (material['category_name'] ??
                category['name'] ??
                material['category'] ??
                'Penyuluhan')
            .toString(),
      ),
      'userName': material['uploader_name'] ??
          material['uploader'] ??
          material['user']?['name'] ??
          'Administrator Kehutanan',
      'wilayah': material['user'] is Map
          ? (material['user']['wilayah'] ?? '-')
          : '-',
      'tanggal': material['uploaded_at'] ??
          material['created_at']?.toString().split('T').first ??
          '-',
      'waktu': '-',
      'status': 'Tersedia',
      'deskripsi': material['description'] ?? '',
      'file_name': material['file_name'] ?? '',
      'download_url': material['download_url'] ??
          material['drive_url'] ??
          material['file_path'] ??
          '',
    };
  }

  Future<void> _refreshServerData({
    SharedPreferences? prefs,
    bool showFeedback = false,
  }) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadErrorMessage = null;
      });
    }
    final preferences = prefs ?? await SharedPreferences.getInstance();
    final token = (preferences.getString('token') ?? '').trim();
    if (token.isEmpty ||
        token.startsWith('offline_') ||
        token.startsWith('google_session_')) {
      if (mounted) {
        setState(() {
          _loadErrorMessage =
              'Sesi Admin tidak valid untuk memuat data online. Data cache ditampilkan.';
          _isLoading = false;
        });
        if (showFeedback) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_loadErrorMessage!)),
          );
        }
      }
      return;
    }

    final errors = <String>[];
    Future<List<Map<String, dynamic>>?> fetchReports() async {
      try {
        final reports = await LaporanService.fetchReports(
          token,
          forceRefresh: true,
        );
        return reports.map(_mapReportToArchive).toList();
      } catch (error) {
        errors.add(LaporanService.friendlyErrorMessage(error));
        return null;
      }
    }

    Future<List<Map<String, dynamic>>?> fetchMaterials() async {
      try {
        final response = await http
            .get(
              Uri.parse(ApiConstants.materialsUrl),
              headers: {
                'Accept': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          errors.add(
            'Gagal memuat materi dari server (HTTP ${response.statusCode}).',
          );
          return null;
        }

        final decoded = jsonDecode(response.body);
        if (decoded is! Map ||
            decoded['success'] != true ||
            decoded['data'] is! List) {
          errors.add('Format data materi dari server tidak valid.');
          return null;
        }
        return (decoded['data'] as List)
            .whereType<Map>()
            .map(
              (material) => _mapMaterialToArchive(
                Map<String, dynamic>.from(material),
              ),
            )
            .toList();
      } catch (error) {
        errors.add('Gagal memuat materi: $error');
        return null;
      }
    }

    Future<List<Map<String, String>>?> fetchUsers() async {
      final result = await AdminService.fetchUsers();
      if (!result.success || result.data == null) {
        errors.add(result.message);
        return null;
      }
      return result.data!
          .where((user) => !_isDummyUser(user['email'] ?? '', user['id'] ?? ''))
          .toList();
    }

    final results = await Future.wait<Object?>([
      fetchReports(),
      fetchMaterials(),
      fetchUsers(),
    ]);
    final reports = results[0] as List<Map<String, dynamic>>?;
    final materials = results[1] as List<Map<String, dynamic>>?;
    final users = results[2] as List<Map<String, String>>?;

    final cachedItems = List<Map<String, dynamic>>.from(_allItems);
    final refreshedItems = <Map<String, dynamic>>[];
    refreshedItems.addAll(
      reports ??
          cachedItems.where((item) => item['tipe'] == 'Laporan'),
    );
    refreshedItems.addAll(
      materials ??
          cachedItems.where((item) => item['tipe'] == 'Materi'),
    );
    if (errors.isNotEmpty) {
      refreshedItems.addAll(
        cachedItems.where((item) => item['tipe'] == 'Arsip Jadwal'),
      );
      refreshedItems.addAll(
        cachedItems.where(
          (item) =>
              item['tipe'] != 'Laporan' &&
              item['tipe'] != 'Materi' &&
              item['tipe'] != 'Arsip Jadwal',
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _allItems
        ..clear()
        ..addAll(refreshedItems);
      if (users != null) {
        _usersList
          ..clear()
          ..addAll(AdminService.deduplicateUsers(users));
      }
      _loadErrorMessage = errors.isEmpty
          ? null
          : 'Sebagian data gagal dimuat dari server; data cache digunakan untuk bagian yang gagal. ${errors.join(' ')}';
      _isLoading = false;
    });
    _applyInitialUserIfNeeded();

    await _persistArchives();
    if (users != null) {
      await preferences.setString(_usersStorageKey, jsonEncode(users));
    }
    if (showFeedback && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            errors.isEmpty
                ? 'Folder berhasil dimuat ulang dari server.'
                : _loadErrorMessage!,
          ),
        ),
      );
    }
  }

  Future<void> _persistArchives() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_archiveStorageKey, jsonEncode(_allItems));
  }

  String _normalizeCategory(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('monitor') || lower.contains('patroli')) {
      return 'Monitoring & Patroli';
    }
    if (lower.contains('rehab') || lower.contains('tanam')) {
      return 'Rehabilitasi Hutan';
    }
    if (lower.contains('ekosistem') || lower.contains('konservasi')) {
      return 'Ekosistem & Konservasi';
    }
    if (lower.contains('kth') || lower.contains('kelembagaan')) {
      return 'Kelembagaan KTH';
    }
    return 'Penyuluhan';
  }

  IconData _categoryIcon(String category) {
    return switch (category) {
      'Penyuluhan' => Icons.campaign_outlined,
      'Monitoring & Patroli' => Icons.travel_explore_outlined,
      'Rehabilitasi Hutan' => Icons.park_outlined,
      'Ekosistem & Konservasi' => Icons.eco_outlined,
      'Kelembagaan KTH' => Icons.groups_outlined,
      _ => Icons.folder_outlined,
    };
  }

  void _showAdminArchiveDetail(Map<String, dynamic> item) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        final isLaporan = item['tipe'] == 'Laporan';
        final isMateri = item['tipe'] == 'Materi';
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: isLaporan || isMateri
                          ? _lightGreenCol
                          : _softGreenCol,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      isLaporan
                          ? Icons.description_outlined
                          : isMateri
                          ? Icons.menu_book_outlined
                          : Icons.event_available_rounded,
                      color: _primaryCol,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (item['judul'] ?? '-').toString(),
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.bold,
                            color: _textPrimaryCol,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${item['tipe']} • Kategori ${item['kategori']}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: _textSecondaryCol,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _StatusBadge(
                    status: (item['status'] ?? 'Selesai').toString(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: _borderCol),
              const SizedBox(height: 14),
              _DetailRow(
                icon: Icons.folder_shared_outlined,
                label: 'Folder Milik User',
                value: (item['userName'] ?? '-').toString(),
                textColor: _textPrimaryCol,
                subColor: _textSecondaryCol,
                iconColor: _primaryCol,
              ),
              const SizedBox(height: 8),
              _DetailRow(
                icon: Icons.location_on_outlined,
                label: 'Wilayah / Lokasi',
                value: (item['wilayah'] ?? '-').toString(),
                textColor: _textPrimaryCol,
                subColor: _textSecondaryCol,
                iconColor: _primaryCol,
              ),
              const SizedBox(height: 8),
              _DetailRow(
                icon: Icons.calendar_today_outlined,
                label: isMateri ? 'Tanggal Unggah' : 'Tanggal & Waktu',
                value: '${item['tanggal']} • ${item['waktu'] ?? '08:00'} WIB',
                textColor: _textPrimaryCol,
                subColor: _textSecondaryCol,
                iconColor: _primaryCol,
              ),
              const SizedBox(height: 14),
              Text(
                isMateri
                    ? 'Ringkasan Materi:'
                    : 'Ringkasan Laporan / Arsip:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: _textSecondaryCol,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                (item['deskripsi'] ?? '-').toString(),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: _textPrimaryCol,
                ),
              ),
              const SizedBox(height: 18),
              if (isLaporan) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      showReportDownloadSheet(
                        context,
                        laporan: {
                          ...item,
                          'id': item['serverId'] ?? item['id'],
                          'judul': item['judul'],
                          'jenis': item['jenis'] ?? 'Laporan ${item['kategori'] ?? 'Penyuluhan'}',
                          'pelapor': item['userName'] ?? 'Penyuluh Kehutanan',
                          'userName': item['userName'] ?? 'Penyuluh Kehutanan',
                          'tanggal': item['tanggal'] ?? '-',
                          'lokasi': item['wilayah'] ?? '-',
                          'isi': item['deskripsi'] ?? '',
                          'status': item['status'] ?? 'Selesai',
                        },
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _primaryCol,
                      side: BorderSide(color: _primaryCol),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                    label: const Text(
                      'Unduh & Cetak Laporan (PDF / Word)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  if (item['serverId'] == null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetCtx);
                        setState(() {
                          _allItems.removeWhere((e) => e['id'] == item['id']);
                        });
                        _persistArchives();
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: Colors.red.withValues(alpha: 0.4),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: Colors.red,
                      ),
                      label: const Text(
                        'Hapus Berkas',
                        style: TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (item['serverId'] == null)
                    const SizedBox(width: 10),
                  if (item['serverId'] == null &&
                      !isMateri &&
                      item['status'] != 'Selesai')
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AdminFolderPage.kPrimary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          setState(() {
                            final idx = _allItems.indexWhere(
                              (e) => e['id'] == item['id'],
                            );
                            if (idx >= 0) {
                              _allItems[idx]['status'] = 'Selesai';
                            }
                          });
                          _persistArchives();
                        },
                        icon: const Icon(Icons.verified_outlined, size: 18),
                        label: const Text(
                          'Verifikasi Selesai',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AdminFolderPage.kPrimary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => Navigator.pop(sheetCtx),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text(
                          'Tutup',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: _openedFolder != null
          ? AppBar(
              backgroundColor: _cardBg,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                onPressed: () => setState(() => _openedFolder = null),
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: _primaryCol,
                ),
              ),
              title: Text(
                (_openedFolder!['title'] ?? 'Folder User').toString(),
                style: TextStyle(
                  color: _textPrimaryCol,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              actions: [
                IconButton(
                  tooltip: 'Muat ulang dari server',
                  onPressed: _isLoading
                      ? null
                      : () => _refreshServerData(showFeedback: true),
                  icon: _isLoading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _primaryCol,
                          ),
                        )
                      : Icon(Icons.refresh_rounded, color: _primaryCol),
                ),
              ],
            )
          : null,
      body: SafeArea(
        child: _openedFolder != null
            ? _buildOpenedUserFolderView(_openedFolder!)
            : _buildAllUserFoldersRoot(),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tampilan Utama Admin: Direktori Seluruh Folder User
  // ---------------------------------------------------------------------------

  Widget _buildAllUserFoldersRoot() {
    final totalLaporan =
        _allItems.where((e) => e['tipe'] == 'Laporan').length;
    final totalJadwal =
        _allItems.where((e) => e['tipe'] == 'Arsip Jadwal').length;
    final totalMateri = _allItems.where((e) => e['tipe'] == 'Materi').length;
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPad = screenWidth >= 760 ? 28.0 : 18.0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 60),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Banner Direktori Seluruh Folder User (Selaras dengan KategoriPage & LaporanHeader)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF1B462B),
                  AdminFolderPage.kPrimary,
                  AdminFolderPage.kSecondary,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: AdminFolderPage.kPrimary.withValues(alpha: 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.folder_shared_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Direktori Folder Seluruh User',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Pantau laporan, materi penyuluhan, dan arsip kegiatan dari seluruh user.',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Muat ulang dari server',
                      onPressed: _isLoading
                          ? null
                          : () => _refreshServerData(showFeedback: true),
                      icon: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.refresh_rounded,
                              color: Colors.white,
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _PillStat(
                      icon: Icons.people_alt_outlined,
                      label: '${_usersList.length} Folder User',
                    ),
                    _PillStat(
                      icon: Icons.description_outlined,
                      label: '$totalLaporan Total Laporan Masuk',
                    ),
                    _PillStat(
                      icon: Icons.event_available_outlined,
                      label: '$totalJadwal Total Arsip Jadwal',
                    ),
                    _PillStat(
                      icon: Icons.menu_book_outlined,
                      label: '$totalMateri Materi Penyuluhan',
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_loadErrorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _isDark
                    ? const Color(0xFF3A3020)
                    : const Color(0xFFFFF4E5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isDark
                      ? const Color(0xFF6D542A)
                      : const Color(0xFFFFD591),
                ),
              ),
              child: Text(
                _loadErrorMessage!,
                style: TextStyle(color: _textPrimaryCol, fontSize: 12.5),
              ),
            ),
          ],

          const SizedBox(height: 18),

          // Pencarian Folder User / Laporan
          TextField(
            onChanged: (val) => setState(() => _searchQuery = val),
            style: TextStyle(color: _textPrimaryCol, fontSize: 13.5),
            decoration: InputDecoration(
              hintText:
                  'Cari nama folder user, NIP, wilayah, atau judul laporan...',
              hintStyle: TextStyle(fontSize: 13, color: _textSecondaryCol),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: _primaryCol,
              ),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      onPressed: () => setState(() => _searchQuery = ''),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: _textSecondaryCol,
                      ),
                    )
                  : null,
              filled: true,
              fillColor: _cardBg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _borderCol),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _borderCol),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _primaryCol, width: 1.5),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Switcher Tampilan Admin
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: _softGreenCol,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _borderCol),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _TabSwitchButton(
                    label: 'Per User',
                    icon: Icons.folder_shared_outlined,
                    isSelected: _viewMode == 0,
                    onTap: () => setState(() => _viewMode = 0),
                  ),
                ),
                Expanded(
                  child: _TabSwitchButton(
                    label: 'Per Kategori',
                    icon: Icons.folder_outlined,
                    isSelected: _viewMode == 1,
                    onTap: () => setState(() => _viewMode = 1),
                  ),
                ),
                Expanded(
                  child: _TabSwitchButton(
                    label: 'Semua Berkas',
                    icon: Icons.list_alt_rounded,
                    isSelected: _viewMode == 2,
                    onTap: () => setState(() => _viewMode = 2),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          if (_viewMode == 0) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Daftar Folder Milik Setiap User',
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      color: _textPrimaryCol,
                    ),
                  ),
                ),
                Text(
                  '${_usersList.length} Penyuluh',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _textSecondaryCol,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ..._buildUserFolderList(),
          ] else if (_viewMode == 1) ...[
            Text(
              'Folder Kategori (Gabungan Seluruh User)',
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: _textPrimaryCol,
              ),
            ),
            const SizedBox(height: 12),
            ..._buildCategoryFolderList(),
          ] else ...[
            Text(
              'Laporan, Materi & Arsip Kegiatan Semua User',
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: _textPrimaryCol,
              ),
            ),
            const SizedBox(height: 10),
            _buildFilterChips(),
            const SizedBox(height: 12),
            ..._buildArchiveCards(_allItems),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildUserFolderList() {
    final q = _searchQuery.trim().toLowerCase();
    final users = _usersList.where((u) {
      if (q.isEmpty) return true;
      final matchUser = (u['name'] ?? '').toLowerCase().contains(q) ||
          (u['nip'] ?? '').toLowerCase().contains(q) ||
          (u['wilayah'] ?? '').toLowerCase().contains(q);
      final matchDoc = _allItems.any(
        (item) =>
            item['userName'] == u['name'] &&
            (item['judul'] ?? '').toString().toLowerCase().contains(q),
      );
      return matchUser || matchDoc;
    }).toList();

    return users.map((user) {
      final userName = user['name'] ?? 'Penyuluh';
      final userId = user['id'] ?? '';
      final userDocs = _allItems
          .where((e) => _itemBelongsToUser(e, userName: userName, userId: userId))
          .toList();
      final countLaporan =
          userDocs.where((e) => e['tipe'] == 'Laporan').length;
      final countJadwal =
          userDocs.where((e) => e['tipe'] == 'Arsip Jadwal').length;
      final countMateri = userDocs.where((e) => e['tipe'] == 'Materi').length;

      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: _cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _borderCol),
          boxShadow: [
            BoxShadow(
              color: AdminFolderPage.kPrimary.withValues(
                alpha: _isDark ? 0.18 : 0.04,
              ),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openUserFolder(user),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: _lightGreenCol,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    Icons.folder_shared_rounded,
                    color: _primaryCol,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Folder $userName',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: _textPrimaryCol,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'NIP: ${user['nip'] ?? '-'} • ${user['wilayah'] ?? '-'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _textSecondaryCol,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _CountTag(
                            label: '$countLaporan Laporan Kegiatan',
                            bg: _lightGreenCol,
                            fg: _primaryCol,
                          ),
                          _CountTag(
                            label: '$countJadwal Arsip Jadwal',
                            bg: _softGreenCol,
                            fg: AdminFolderPage.kSecondary,
                          ),
                          _CountTag(
                            label: '$countMateri Materi',
                            bg: _lightGreenCol,
                            fg: _primaryCol,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: _textSecondaryCol,
                ),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildCategoryFolderList() {
    return _categories.map((cat) {
      final docs = _allItems.where((e) => e['kategori'] == cat).toList();
      final countLaporan = docs.where((e) => e['tipe'] == 'Laporan').length;
      final countJadwal =
          docs.where((e) => e['tipe'] == 'Arsip Jadwal').length;
      final countMateri = docs.where((e) => e['tipe'] == 'Materi').length;

      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: _cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _borderCol),
        ),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          onTap: () {
            setState(() {
              _openedFolder = {
                'folderType': 'category',
                'title': 'Folder Kategori: $cat',
                'subtitle':
                    'Menampilkan laporan, materi & arsip kategori $cat dari seluruh user',
                'filterKey': cat,
              };
            });
          },
          leading: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: _lightGreenCol,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              _categoryIcon(cat),
              color: _primaryCol,
              size: 25,
            ),
          ),
          title: Text(
            'Folder $cat',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: _textPrimaryCol,
            ),
          ),
          subtitle: Text(
            '$countLaporan Laporan • $countMateri Materi • $countJadwal Arsip Jadwal (Seluruh User)',
            style: TextStyle(fontSize: 12, color: _textSecondaryCol),
          ),
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: _textSecondaryCol,
          ),
        ),
      );
    }).toList();
  }

  Widget _buildOpenedUserFolderView(Map<String, dynamic> folder) {
    final isUserFolder = folder['folderType'] == 'user';
    final filterKey = (folder['filterKey'] ?? '').toString();
    final filterUserId = (folder['userId'] ?? '').toString();
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPad = screenWidth >= 760 ? 28.0 : 18.0;

    final docs = _allItems.where((item) {
      return isUserFolder
          ? _itemBelongsToUser(
              item,
              userName: filterKey,
              userId: filterUserId,
            )
          : item['kategori'] == filterKey;
    }).toList();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 60),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: _softGreenCol,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _borderCol),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AdminFolderPage.kPrimary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    isUserFolder
                        ? Icons.folder_shared_rounded
                        : Icons.folder_special_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (folder['title'] ?? '').toString(),
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold,
                          color: _textPrimaryCol,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        (folder['subtitle'] ?? '').toString(),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: _textSecondaryCol,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildFilterChips(),
          const SizedBox(height: 14),
          ..._buildArchiveCards(docs),
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
    final filters = ['Semua', 'Laporan', 'Materi', 'Arsip Jadwal'];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: filters.map((f) {
        final selected = _selectedTypeFilter == f;
        return ChoiceChip(
          label: Text(f),
          selected: selected,
          showCheckmark: false,
          selectedColor: AdminFolderPage.kPrimary,
          backgroundColor: _cardBg,
          side: BorderSide(
            color: selected ? AdminFolderPage.kPrimary : _borderCol,
          ),
          labelStyle: TextStyle(
            color: selected ? Colors.white : _textPrimaryCol,
            fontWeight: FontWeight.w600,
            fontSize: 12.5,
          ),
          onSelected: (_) => setState(() => _selectedTypeFilter = f),
        );
      }).toList(),
    );
  }

  List<Widget> _buildArchiveCards(List<Map<String, dynamic>> source) {
    final q = _searchQuery.trim().toLowerCase();

    final filtered = source.where((item) {
      if (_selectedTypeFilter != 'Semua' &&
          item['tipe'] != _selectedTypeFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return (item['judul'] ?? '').toString().toLowerCase().contains(q) ||
          (item['userName'] ?? '').toString().toLowerCase().contains(q) ||
          (item['kategori'] ?? '').toString().toLowerCase().contains(q) ||
          (item['wilayah'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    if (filtered.isEmpty) {
      return [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _borderCol),
          ),
          alignment: Alignment.center,
          child: Text(
            'Belum ada laporan, materi, atau arsip pada folder ini.',
            style: TextStyle(color: _textSecondaryCol),
          ),
        ),
      ];
    }

    return filtered.map((item) {
      final isLaporan = item['tipe'] == 'Laporan';
      final isMateri = item['tipe'] == 'Materi';
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: _cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _borderCol),
          boxShadow: [
            BoxShadow(
              color: AdminFolderPage.kPrimary.withValues(
                alpha: _isDark ? 0.16 : 0.03,
              ),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _showAdminArchiveDetail(item),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isLaporan ? _lightGreenCol : _softGreenCol,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    isLaporan
                        ? Icons.description_outlined
                        : isMateri
                        ? Icons.menu_book_outlined
                        : Icons.event_available_rounded,
                    color: _primaryCol,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              (item['judul'] ?? '-').toString(),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: _textPrimaryCol,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StatusBadge(
                            status: (item['status'] ?? 'Selesai').toString(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Folder: ${item['userName']} • ${item['kategori']}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _primaryCol,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item['tipe']} • ${item['tanggal']} • ${item['wilayah']}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _textSecondaryCol,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }
}

class _PillStat extends StatelessWidget {
  final IconData icon;
  final String label;

  const _PillStat({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabSwitchButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _TabSwitchButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = isDark ? AdminFolderPage.kPrimary : Colors.white;
    final activeFg = isDark ? Colors.white : AdminFolderPage.kPrimary;
    final inactiveFg = isDark ? Colors.white70 : AdminFolderPage.kTextSecondary;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? activeFg : inactiveFg,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? activeFg : inactiveFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountTag extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _CountTag({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg) = switch (status) {
      'Selesai' => (AdminFolderPage.kLightGreen, AdminFolderPage.kPrimary),
      'Tersedia' => (
        const Color(0xFFE8F2E8),
        AdminFolderPage.kPrimary,
      ),
      'Diproses' || 'Terjadwal' => (
        const Color(0xFFFFF4E5),
        const Color(0xFFB26A00),
      ),
      _ => (const Color(0xFFECEFF1), const Color(0xFF546E7A)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color textColor;
  final Color subColor;
  final Color iconColor;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.textColor,
    required this.subColor,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: iconColor),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: TextStyle(fontSize: 13, color: subColor),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ),
      ],
    );
  }
}