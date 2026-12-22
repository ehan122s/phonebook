import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/connectivity_service.dart';
import '../../services/kth_service.dart';
import '../../widgets/motion_ui.dart';
import '../profil/profil.dart';
import 'kth_detail_page.dart';
import 'kth_form_page.dart';

class KthPage extends StatefulWidget {
  final bool isEmbedded;
  final bool hasBottomNav;

  const KthPage({
    super.key,
    this.isEmbedded = false,
    this.hasBottomNav = false,
  });

  @override
  State<KthPage> createState() => _KthPageState();
}

class _KthPageState extends State<KthPage> {
  static const Color _primary = Color(0xFF245C3A);
  static const Color _secondary = Color(0xFF4F8A5B);
  static const Color _lightBackground = Color(0xFFF7F9F6);

  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  StreamSubscription<bool>? _connectivitySub;

  List<Map<String, dynamic>> _items = [];
  bool _isLoading = true;
  bool _isSyncing = false;
  int _pendingCount = 0;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _loadData();
    _connectivitySub = ConnectivityService.instance.onConnectivityChanged
        .listen((online) {
          if (online) {
            _syncOffline();
          }
        });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _connectivitySub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({String? query}) async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });
    try {
      final list = await KthService.fetchKths(
        search: query ?? _searchCtrl.text,
      );
      final pending = await KthService.getPendingOfflineCount();
      if (!mounted) return;
      setState(() {
        _items = list;
        _pendingCount = pending;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Future<void> _syncOffline() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    try {
      final synced = await KthService.syncPendingForCurrentUser();
      if (synced > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$synced data KTH/legalitas berhasil disinkronkan.'),
          ),
        );
      }
      await _loadData();
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _loadData(query: val);
    });
  }

  Future<void> _openCreateKth() async {
    final created = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const KthFormPage()),
    );
    if (created != null && mounted) {
      await _loadData();
    }
  }

  Future<void> _openDetail(Map<String, dynamic> kth) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => KthDetailPage(initialKth: kth)),
    );
    if (mounted) await _loadData();
  }

  String _formatLocation(Map<String, dynamic> kth) {
    final parts =
        [kth['desa_kelurahan'], kth['kecamatan'], kth['kabupaten_kota']]
            .map((e) => (e ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
    if (parts.isNotEmpty) return parts.join(', ');
    final alamat = (kth['alamat_lengkap'] ?? '').toString().trim();
    return alamat.isNotEmpty ? alamat : 'Lokasi belum diisi';
  }

  Widget _buildContent(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? const Color(0xFF121814) : _lightBackground;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : const Color(0xFFE1EAE0);
    final primaryText = isDark ? Colors.white : const Color(0xFF24352A);
    final secondaryText = isDark ? Colors.white70 : const Color(0xFF66766A);
    final horizontalPadding = MediaQuery.sizeOf(context).width >= 800
        ? 32.0
        : 18.0;
    final hasBottomNav = widget.isEmbedded && widget.hasBottomNav;

    return ColoredBox(
      color: background,
      child: SafeArea(
        top: hasBottomNav,
        bottom: !widget.isEmbedded,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: RefreshIndicator(
              onRefresh: () => _loadData(),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  20,
                  horizontalPadding,
                  hasBottomNav ? 120 : 90,
                ),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDark
                            ? const [Color(0xFF1D472D), Color(0xFF245C3A)]
                            : const [_primary, _secondary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.groups_rounded,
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
                                'Kelompok Tani Hutan (KTH)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Pendataan kelompok, pengurus, & scan dokumen legalitas per KTH.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (hasBottomNav) ...[
                          const SizedBox(width: 10),
                          IconButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ProfilPage(),
                              ),
                            ),
                            tooltip: 'Profil',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.18,
                              ),
                              foregroundColor: Colors.white,
                              shape: const CircleBorder(),
                            ),
                            icon: const Icon(Icons.person_rounded),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final searchField = TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText:
                              'Cari nama KTH, kode, ketua, atau desa...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _loadData(query: '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: cardBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderCol),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderCol),
                          ),
                          isDense: true,
                        ),
                      );
                      final addButton = MotionPressable(
                        child: ElevatedButton.icon(
                          onPressed: _openCreateKth,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          label: const Text('Tambah'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      );

                      if (constraints.maxWidth < 340) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            searchField,
                            const SizedBox(height: 8),
                            addButton,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: searchField),
                          const SizedBox(width: 10),
                          addButton,
                        ],
                      );
                    },
                  ),
                  if (_pendingCount > 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.amber.shade700.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.cloud_upload_outlined,
                            color: Colors.amber,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '$_pendingCount data KTH/legalitas menunggu sinkronisasi.',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _isSyncing ? null : _syncOffline,
                            child: Text(
                              _isSyncing ? 'Menyinkronkan...' : 'Sinkronkan',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  MotionSearchSwitcher(
                    child: _isLoading
                        ? const MotionSkeletonList(
                            key: ValueKey('kth_loading'),
                            itemCount: 4,
                          )
                        : _errorMsg != null
                        ? Padding(
                            key: const ValueKey('kth_error'),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                Text(
                                  _errorMsg!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                                const SizedBox(height: 10),
                                MotionPressable(
                                  child: ElevatedButton(
                                    onPressed: _loadData,
                                    child: const Text('Coba Lagi'),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : _items.isEmpty
                        ? Container(
                            key: ValueKey('kth_empty_${_searchCtrl.text.trim()}'),
                            padding: const EdgeInsets.all(28),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: borderCol),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.groups_outlined,
                                  size: 48,
                                  color: _primary.withValues(alpha: 0.6),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Belum ada data KTH',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: primaryText,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Tekan tombol "Tambah" untuk mencatat Kelompok Tani Hutan baru dan memindai dokumen legalitasnya.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            key: ValueKey('kth_list_${_searchCtrl.text.trim()}'),
                            children: _items.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final kth = entry.value;
                              final statusLeg =
                                  (kth['status_legalitas'] ?? 'belum_lengkap')
                                      .toString();
                              final isLengkap = statusLeg == 'lengkap';
                              final docCount =
                                  int.tryParse(
                                    (kth['legalitas_documents_count'] ?? 0)
                                        .toString(),
                                  ) ??
                                  0;
                              final isOffline = kth['is_offline'] == true;
                              final itemKey = ValueKey(
                                'kth_item_${kth['id'] ?? kth['kode_kth'] ?? kth['nama_kth'] ?? idx}',
                              );

                              return MotionFadeSlideIn(
                                key: itemKey,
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
                                      onTap: () => _openDetail(kth),
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    (kth['nama_kth'] ?? 'KTH')
                                                        .toString(),
                                                    style: TextStyle(
                                                      fontSize: 16,
                                                      fontWeight: FontWeight.w800,
                                                      color: primaryText,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 4,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: isLengkap
                                                        ? Colors.green
                                                              .withValues(
                                                                alpha: 0.14,
                                                              )
                                                        : Colors.orange
                                                              .withValues(
                                                                alpha: 0.14,
                                                              ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    isLengkap
                                                        ? 'Legalitas Lengkap'
                                                        : 'Belum Lengkap',
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: isLengkap
                                                          ? (isDark
                                                                ? const Color(
                                                                    0xFFA5D6A7,
                                                                  )
                                                                : Colors
                                                                      .green
                                                                      .shade800)
                                                          : (isDark
                                                                ? const Color(
                                                                    0xFFFFCC80,
                                                                  )
                                                                : Colors
                                                                      .orange
                                                                      .shade800),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            Row(
                                              children: [
                                                Icon(
                                                  Icons.location_on_outlined,
                                                  size: 16,
                                                  color: secondaryText,
                                                ),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                  child: Text(
                                                    _formatLocation(kth),
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: secondaryText,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 14,
                                              runSpacing: 4,
                                              children: [
                                                if ((kth['ketua'] ?? '')
                                                    .toString()
                                                    .trim()
                                                    .isNotEmpty)
                                                  Text(
                                                    'Ketua: ${kth['ketua']}',
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      color: secondaryText,
                                                    ),
                                                  ),
                                                if (kth['jumlah_anggota'] !=
                                                    null)
                                                  Text(
                                                    'Anggota: ${kth['jumlah_anggota']}',
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      color: secondaryText,
                                                    ),
                                                  ),
                                                Text(
                                                  'Legalitas: $docCount berkas',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: _primary,
                                                  ),
                                                ),
                                                if (isOffline)
                                                  const Text(
                                                    'Draft Offline',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.amber,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (widget.isEmbedded) return _buildContent(context);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : _lightBackground,
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: const Text(
          'Kelompok Tani Hutan (KTH)',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: _buildContent(context),
    );
  }
}
