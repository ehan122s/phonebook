import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../../constants/employee_constants.dart';
import '../../services/token_storage_service.dart';
import '../../widgets/motion_ui.dart';

class BugReportPage extends StatefulWidget {
  final int initialTab;
  final String? initialReportId;
  final String? initialReportCode;

  const BugReportPage({
    super.key,
    this.initialTab = 0,
    this.initialReportId,
    this.initialReportCode,
  });

  @override
  State<BugReportPage> createState() => _BugReportPageState();
}

class _BugReportPageState extends State<BugReportPage>
    with SingleTickerProviderStateMixin {
  static const Color _primaryGreen = Color(0xFF285C2E);

  static const List<String> _categories = [
    'Bug Tampilan',
    'Bug Login',
    'Bug Database',
    'Bug Navigasi',
    'Bug Phonebook',
    'Bug Laporan',
    'Bug Notifikasi',
    'Bug Performa',
    'Lainnya',
  ];

  static const List<String> _priorities = [
    'Rendah',
    'Sedang',
    'Tinggi',
    'Kritis',
  ];

  late final TabController _tabController;
  final _formKey = GlobalKey<FormState>();

  final _titleCtrl = TextEditingController();
  final _featureCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _stepsCtrl = TextEditingController();

  String _selectedCategory = _categories.first;
  String _selectedPriority = 'Sedang';
  Uint8List? _screenshotBytes;
  String? _screenshotName;

  String _userId = '-';
  String _userName = 'Pengguna Phonebook';
  String _appVersion = EmployeeConstants.appVersion;
  String _platformLabel = 'Android';

  bool _isSubmitting = false;
  bool _isLoadingList = true;
  String? _listError;
  List<Map<String, dynamic>> _reports = [];
  bool _didOpenInitialReport = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    _platformLabel = _detectPlatform();
    _loadContextInfo();
    _loadMyReports();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleCtrl.dispose();
    _featureCtrl.dispose();
    _descCtrl.dispose();
    _stepsCtrl.dispose();
    super.dispose();
  }

  String _detectPlatform() {
    if (kIsWeb) return 'Web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }

  Future<void> _loadContextInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = (prefs.get('user_id') ?? '').toString().trim();
    final nama = (prefs.getString('profil_nama') ??
            prefs.getString('name') ??
            '')
        .trim();

    String resolvedVersion = EmployeeConstants.appVersion;
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) {
        resolvedVersion = '${info.version}+${info.buildNumber}';
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _userId = uid.isNotEmpty ? uid : '-';
      _userName = nama.isNotEmpty ? nama : 'Pengguna Phonebook';
      _appVersion = resolvedVersion;
    });
  }

  Future<Map<String, String>> _authHeaders() async {
    final token = await TokenStorageService.getToken();
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_')) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<void> _loadMyReports() async {
    if (mounted) {
      setState(() {
        _isLoadingList = true;
        _listError = null;
      });
    }

    try {
      final headers = await _authHeaders();
      final res = await http
          .get(Uri.parse(ApiConstants.bugReportsUrl), headers: headers)
          .timeout(const Duration(seconds: 15));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final rawData = decoded['data'];
        List<dynamic> list = [];
        if (rawData is Map && rawData['data'] is List) {
          list = rawData['data'] as List;
        } else if (rawData is List) {
          list = rawData;
        }
        final items = list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

        if (!mounted) return;
        setState(() {
          _reports = items;
          _isLoadingList = false;
        });

        _maybeOpenInitialDetail();
      } else {
        if (!mounted) return;
        setState(() {
          _listError = 'Gagal memuat riwayat (${res.statusCode}).';
          _isLoadingList = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _listError = 'Tidak dapat terhubung ke server.';
        _isLoadingList = false;
      });
    }
  }

  void _maybeOpenInitialDetail() {
    if (_didOpenInitialReport) return;
    final targetId = widget.initialReportId?.trim() ?? '';
    final targetCode = widget.initialReportCode?.trim() ?? '';
    if (targetId.isEmpty && targetCode.isEmpty) return;

    final match = _reports.where((item) {
      final idStr = (item['id'] ?? '').toString().trim();
      final codeStr = (item['ticket_code'] ?? '').toString().trim();
      return (targetId.isNotEmpty && idStr == targetId) ||
          (targetCode.isNotEmpty && codeStr == targetCode);
    }).toList();

    if (match.isNotEmpty) {
      _didOpenInitialReport = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showBugReportDetail(match.first);
      });
    }
  }

  Future<void> _pickScreenshot() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ukuran screenshot maksimal 5 MB.'),
            backgroundColor: Color(0xFFC62828),
          ),
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _screenshotBytes = bytes;
        _screenshotName = picked.name;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memilih gambar: $e')),
      );
    }
  }

  Future<void> _submitReport() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSubmitting = true);

    try {
      final headers = await _authHeaders();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(ApiConstants.bugReportsUrl),
      );
      request.headers.addAll(headers);
      request.fields['title'] = _titleCtrl.text.trim();
      request.fields['category'] = _selectedCategory;
      request.fields['feature_page'] = _featureCtrl.text.trim();
      request.fields['priority'] = _selectedPriority;
      request.fields['description'] = _descCtrl.text.trim();
      request.fields['steps_to_reproduce'] = _stepsCtrl.text.trim();
      request.fields['app_version'] = _appVersion;
      request.fields['platform'] = _platformLabel;
      request.fields['device_info'] = '$_platformLabel • v$_appVersion';

      if (_screenshotBytes != null) {
        request.files.add(
          http.MultipartFile.fromBytes(
            'screenshot',
            _screenshotBytes!,
            filename: _screenshotName ?? 'screenshot.jpg',
          ),
        );
      }

      final streamed =
          await request.send().timeout(const Duration(seconds: 25));
      final body = await streamed.stream.bytesToString();
      final decoded = jsonDecode(body);

      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        final code = decoded['data']?['ticket_code']?.toString() ?? '';
        _titleCtrl.clear();
        _featureCtrl.clear();
        _descCtrl.clear();
        _stepsCtrl.clear();
        if (mounted) {
          setState(() {
            _screenshotBytes = null;
            _screenshotName = null;
            _selectedCategory = _categories.first;
            _selectedPriority = 'Sedang';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                code.isNotEmpty
                    ? 'Laporan $code berhasil dikirim ke developer.'
                    : 'Laporan bug berhasil dikirim ke developer.',
              ),
              backgroundColor: _primaryGreen,
            ),
          );
          _tabController.animateTo(1);
          await _loadMyReports();
        }
      } else {
        final msg = decoded['message']?.toString() ??
            'Gagal mengirim laporan (${streamed.statusCode}).';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: const Color(0xFFC62828),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengirim laporan: $e'),
            backgroundColor: const Color(0xFFC62828),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _retryDiscord(Map<String, dynamic> report) async {
    final id = report['id']?.toString() ?? '';
    if (id.isEmpty) return;

    try {
      final headers = await _authHeaders();
      final res = await http
          .post(
            Uri.parse('${ApiConstants.bugReportsUrl}/$id/retry-discord'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(res.body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(decoded['message']?.toString() ?? 'Selesai.'),
          backgroundColor: res.statusCode < 300
              ? _primaryGreen
              : const Color(0xFFC62828),
        ),
      );
      await _loadMyReports();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengirim ulang: $e')),
      );
    }
  }

  String _normalizeStatus(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    return switch (upper) {
      'DITERIMA' || 'ACCEPTED' => 'Diterima',
      'SEDANG DIKERJAKAN' || 'SEDANG DIPROSES' || 'IN_PROGRESS' => 'Sedang Dikerjakan',
      'DITOLAK' || 'REJECTED' => 'Ditolak',
      'SELESAI' || 'RESOLVED' => 'Selesai',
      _ => 'Pending',
    };
  }

  (Color fg, Color bg) _statusColors(String statusLabel, bool isDark) {
    return switch (statusLabel) {
      'Diterima' => (
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
        isDark ? const Color(0xFF1E3A5F) : const Color(0xFFDBEAFE),
      ),
      'Sedang Dikerjakan' => (
        isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
        isDark ? const Color(0xFF422F10) : const Color(0xFFFEF3C7),
      ),
      'Ditolak' => (
        isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
        isDark ? const Color(0xFF451A1A) : const Color(0xFFFEE2E2),
      ),
      'Selesai' => (
        isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D),
        isDark ? const Color(0xFF173A24) : const Color(0xFFDCFCE7),
      ),
      _ => (
        isDark ? Colors.white70 : const Color(0xFF4B5563),
        isDark ? const Color(0xFF2B342E) : const Color(0xFFE5E7EB),
      ),
    };
  }

  String _formatDateTime(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = months[(dt.month - 1).clamp(0, 11)];
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd $mm ${dt.year}, $hh:$min';
  }

  String _formatDate(String? iso) {
    if (iso == null || iso.trim().isEmpty) return '-';
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return iso;
    return _formatDateTime(parsed);
  }

  void _showBugReportDetail(Map<String, dynamic> report) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final textCol = isDark ? Colors.white : const Color(0xFF1E2923);
    final subCol = isDark ? Colors.white70 : Colors.grey.shade600;

    final statusLabel = _normalizeStatus(report['status']?.toString());
    final (statusFg, statusBg) = _statusColors(statusLabel, isDark);
    final code = (report['ticket_code'] ?? '-').toString();
    final reason = (report['developer_reason'] ??
            report['resolution_reason'] ??
            report['rejection_reason'] ??
            '')
        .toString()
        .trim();
    final screenshotUrl = (report['screenshot_url'] ?? '').toString().trim();
    final histories = (report['histories'] is List)
        ? (report['histories'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    showMotionBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      isDismissible: true,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            code,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? const Color(0xFF81C784)
                                  : _primaryGreen,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: statusBg,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusFg,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Tutup',
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: subCol,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
            const SizedBox(height: 8),
            Text(
              (report['title'] ?? '-').toString(),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: textCol,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${report['category'] ?? '-'} • Prioritas ${report['priority'] ?? 'Sedang'} • ${_formatDate(report['created_at']?.toString())}',
              style: TextStyle(fontSize: 12.5, color: subCol),
            ),
            if ((report['feature_page'] ?? '').toString().trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Halaman/Fitur: ${report['feature_page']}',
                style: TextStyle(fontSize: 12.5, color: subCol),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Deskripsi Masalah',
              style: TextStyle(fontWeight: FontWeight.bold, color: textCol),
            ),
            const SizedBox(height: 4),
            Text(
              (report['description'] ?? '-').toString(),
              style: TextStyle(fontSize: 13.5, height: 1.45, color: subCol),
            ),
            if ((report['steps_to_reproduce'] ?? '')
                .toString()
                .trim()
                .isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Kronologi / Langkah Terjadinya Bug',
                style: TextStyle(fontWeight: FontWeight.bold, color: textCol),
              ),
              const SizedBox(height: 4),
              Text(
                report['steps_to_reproduce'].toString(),
                style: TextStyle(fontSize: 13.5, height: 1.45, color: subCol),
              ),
            ],
            if (reason.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: statusBg.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Catatan / Reason Developer',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: statusFg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      reason,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: textCol,
                      ),
                    ),
                    if ((report['handled_by'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Ditangani oleh: ${report['handled_by']}',
                        style: TextStyle(fontSize: 12, color: subCol),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (screenshotUrl.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Screenshot Lampiran',
                style: TextStyle(fontWeight: FontWeight.bold, color: textCol),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.network(
                  screenshotUrl,
                  height: 200,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    padding: const EdgeInsets.all(14),
                    color: isDark ? Colors.white10 : Colors.grey.shade100,
                    child: const Text('Screenshot tidak dapat dimuat.'),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'Timeline Perubahan Status',
              style: TextStyle(fontWeight: FontWeight.bold, color: textCol),
            ),
            const SizedBox(height: 12),
            if (histories.isEmpty)
              _TimelineStep(
                label: 'Laporan dikirim ($statusLabel)',
                time: _formatDate(report['created_at']?.toString()),
                reason: reason.isNotEmpty ? reason : null,
                color: statusFg,
                isLast: true,
                isDark: isDark,
              )
            else
              ...histories.asMap().entries.map((entry) {
                final idx = entry.key;
                final h = entry.value;
                final stepStatus = _normalizeStatus(h['to_status']?.toString());
                final (stepColor, _) = _statusColors(stepStatus, isDark);
                final stepTitle = switch (stepStatus) {
                  'Diterima' => 'Diterima developer',
                  'Sedang Dikerjakan' => 'Sedang dikerjakan',
                  'Ditolak' => 'Ditolak developer',
                  'Selesai' => 'Selesai diperbaiki',
                  _ => 'Laporan dikirim',
                };
                return _TimelineStep(
                  label: stepTitle,
                  time: _formatDate(h['created_at']?.toString()),
                  reason: h['reason']?.toString(),
                  developer: h['developer_name']?.toString(),
                  color: stepColor,
                  isLast: idx == histories.length - 1,
                  isDark: isDark,
                );
              }),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121814) : const Color(0xFFF4F7F4);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: _primaryGreen,
        foregroundColor: Colors.white,
        title: const Text(
          'Laporkan Bug & Support',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          tabs: const [
            Tab(icon: Icon(Icons.bug_report_outlined, size: 19), text: 'Laporkan Bug'),
            Tab(icon: Icon(Icons.history_rounded, size: 19), text: 'Laporan Saya'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildFormTab(isDark),
          _buildHistoryTab(isDark),
        ],
      ),
    );
  }

  Widget _buildFormTab(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE4EBE4);
    final textCol = isDark ? Colors.white : const Color(0xFF1E2923);
    final subCol = isDark ? Colors.white70 : Colors.grey.shade600;
    final accentGreen = isDark ? const Color(0xFF81C784) : _primaryGreen;

    InputDecoration fieldDecoration(String label, String hint) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: isDark ? const Color(0xFF253229) : const Color(0xFFF7FAF7),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderCol),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderCol),
        ),
      );
    }

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
        children: [
          MotionFadeSlideIn(
            index: 0,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Detail Masalah',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: accentGreen,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _titleCtrl,
                    decoration: fieldDecoration(
                      'Judul Laporan *',
                      'Contoh: Gagal menyimpan kontak',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Judul laporan wajib diisi'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategory,
                    decoration: fieldDecoration('Kategori Bug *', ''),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedCategory = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _featureCtrl,
                    decoration: fieldDecoration(
                      'Halaman atau Fitur yang Bermasalah',
                      'Contoh: Halaman KTH / Form Laporan',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Tingkat Prioritas',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: textCol,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _priorities.map((p) {
                      final selected = _selectedPriority == p;
                      return MotionPressable(
                        onTap: () => setState(() => _selectedPriority = p),
                        child: AnimatedContainer(
                          duration: MotionSpec.fast,
                          curve: MotionSpec.easeOut,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? _primaryGreen
                                : (isDark
                                    ? const Color(0xFF253229)
                                    : const Color(0xFFF0F4F0)),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: selected ? _primaryGreen : borderCol,
                            ),
                          ),
                          child: Text(
                            p,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: selected ? Colors.white : textCol,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _descCtrl,
                    maxLines: 4,
                    decoration: fieldDecoration(
                      'Deskripsi Masalah *',
                      'Jelaskan masalah yang terjadi secara jelas...',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Deskripsi masalah wajib diisi'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _stepsCtrl,
                    maxLines: 3,
                    decoration: fieldDecoration(
                      'Kronologi / Langkah Terjadinya Bug',
                      '1. Buka halaman ...\n2. Tekan tombol ...',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: MotionPressable(
                          child: OutlinedButton.icon(
                            onPressed: _pickScreenshot,
                            icon: const Icon(Icons.add_photo_alternate_outlined),
                            label: Text(
                              _screenshotBytes == null
                                  ? 'Upload Screenshot (Opsional)'
                                  : 'Ganti Screenshot',
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_screenshotBytes != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Hapus Screenshot',
                          onPressed: () => setState(() {
                            _screenshotBytes = null;
                            _screenshotName = null;
                          }),
                          icon: const Icon(Icons.close_rounded, color: Colors.red),
                        ),
                      ],
                    ],
                  ),
                  if (_screenshotBytes != null) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _screenshotBytes!,
                        height: 160,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          MotionFadeSlideIn(
            index: 1,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Informasi Otomatis Perangkat',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: textCol,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'User: $_userName (ID: $_userId)\n'
                    'Versi: $_appVersion • Platform: $_platformLabel\n'
                    'Waktu: ${_formatDateTime(DateTime.now())}',
                    style: TextStyle(fontSize: 12, height: 1.45, color: subCol),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          MotionPressable(
            child: SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _submitReport,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
                label: Text(
                  _isSubmitting ? 'Mengirim Laporan...' : 'Kirim Laporan',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE4EBE4);
    final textCol = isDark ? Colors.white : const Color(0xFF1E2923);
    final subCol = isDark ? Colors.white70 : Colors.grey.shade600;

    return RefreshIndicator(
      color: _primaryGreen,
      onRefresh: _loadMyReports,
      child: _isLoadingList
          ? const SingleChildScrollView(
              padding: EdgeInsets.all(18),
              child: MotionSkeletonList(itemCount: 4),
            )
          : _listError != null
          ? ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(_listError!, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
                MotionPressable(
                  child: ElevatedButton(
                    onPressed: _loadMyReports,
                    child: const Text('Coba Lagi'),
                  ),
                ),
              ],
            )
          : _reports.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderCol),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.bug_report_outlined,
                        size: 48,
                        color: subCol,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Belum Ada Laporan Bug',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: textCol,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Laporan bug yang Anda kirim akan muncul di sini beserta status dan catatan developer.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: subCol),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
              itemCount: _reports.length,
              itemBuilder: (context, idx) {
                final item = _reports[idx];
                final statusLabel = _normalizeStatus(item['status']?.toString());
                final (statusFg, statusBg) = _statusColors(statusLabel, isDark);
                final code = (item['ticket_code'] ?? '-').toString();
                final reason = (item['developer_reason'] ??
                        item['resolution_reason'] ??
                        item['rejection_reason'] ??
                        '')
                    .toString()
                    .trim();
                final discordSent = item['discord_sent'] == true;

                return MotionFadeSlideIn(
                  key: ValueKey('bug_report_${item['id'] ?? code}_$idx'),
                  index: idx,
                  child: MotionPressable(
                    child: Card(
                      elevation: 0,
                      color: cardBg,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: borderCol),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _showBugReportDetail(item),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      code,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: isDark
                                            ? const Color(0xFF81C784)
                                            : _primaryGreen,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusBg,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      statusLabel,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: statusFg,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                (item['title'] ?? '-').toString(),
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.bold,
                                  color: textCol,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_formatDate(item['created_at']?.toString())} • Prioritas: ${item['priority'] ?? 'Sedang'}',
                                style: TextStyle(fontSize: 12, color: subCol),
                              ),
                              if (reason.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: statusBg.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    'Reason Developer: $reason',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: textCol,
                                    ),
                                  ),
                                ),
                              ],
                              if (!discordSent) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () => _retryDiscord(item),
                                    icon: const Icon(Icons.refresh_rounded, size: 16),
                                    label: const Text('Kirim Ulang ke Discord'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _TimelineStep extends StatelessWidget {
  final String label;
  final String time;
  final String? reason;
  final String? developer;
  final Color color;
  final bool isLast;
  final bool isDark;

  const _TimelineStep({
    required this.label,
    required this.time,
    this.reason,
    this.developer,
    required this.color,
    required this.isLast,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final textCol = isDark ? Colors.white : const Color(0xFF1E2923);
    final subCol = isDark ? Colors.white70 : Colors.grey.shade600;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: isDark ? Colors.white24 : Colors.grey.shade300,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 4 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: textCol,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    developer != null && developer!.isNotEmpty
                        ? '$time • $developer'
                        : time,
                    style: TextStyle(fontSize: 11.5, color: subCol),
                  ),
                  if (reason != null && reason!.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      reason!,
                      style: TextStyle(fontSize: 12.5, color: subCol),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
