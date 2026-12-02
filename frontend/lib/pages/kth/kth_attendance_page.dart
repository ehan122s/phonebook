import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/kth_service.dart';
import 'kth_attendance_form_page.dart';

class KthAttendancePage extends StatefulWidget {
  final int kthId;
  final String kthName;

  const KthAttendancePage({
    super.key,
    required this.kthId,
    required this.kthName,
  });

  @override
  State<KthAttendancePage> createState() => _KthAttendancePageState();
}

class _KthAttendancePageState extends State<KthAttendancePage> {
  static const Color _primary = Color(0xFF245C3A);

  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _filterDate = '';
  bool _isLoading = true;
  String? _errorMsg;
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _attendances = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });
    try {
      final results = await Future.wait([
        KthService.fetchMembers(widget.kthId, activeOnly: true),
        KthService.fetchAttendances(
          widget.kthId,
          search: _searchCtrl.text,
          tanggal: _filterDate,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _members = results[0];
        _attendances = results[1];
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

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _loadData);
  }

  Future<void> _pickFilterDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_filterDate) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _filterDate =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
      _loadData();
    }
  }

  Future<void> _openCreateAttendance() async {
    final saved = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => KthAttendanceFormPage(
          kthId: widget.kthId,
          kthName: widget.kthName,
        ),
      ),
    );
    if (saved != null && mounted) _loadData();
  }

  Future<void> _openDetailAttendance(int attendanceId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => KthAttendanceFormPage(
          kthId: widget.kthId,
          kthName: widget.kthName,
          attendanceId: attendanceId,
        ),
      ),
    );
    if (mounted) _loadData();
  }

  Future<void> _deleteAttendance(Map<String, dynamic> att) async {
    final id = int.tryParse((att['id'] ?? '').toString());
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Riwayat Absensi?'),
        content: Text('Hapus absensi "${att['nama_kegiatan']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Hapus', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await KthService.deleteAttendance(id);
      _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : const Color(0xFFF7F9F6),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: Text(
          'Absensi Anggota • ${widget.kthName}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateAttendance,
        backgroundColor: _primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.fact_check_outlined),
        label: const Text('Buat Absensi Baru'),
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            Card(
              elevation: 0,
              color: cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: borderCol),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.groups_rounded, color: _primary, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Anggota Aktif Terdaftar: ${_members.length} orang',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Total Riwayat Absensi: ${_attendances.length} kegiatan',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      hintText: 'Cari nama kegiatan atau lokasi...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: cardBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _pickFilterDate,
                  icon: const Icon(Icons.calendar_today_outlined, size: 17),
                  label: Text(_filterDate.isEmpty ? 'Tanggal' : _filterDate),
                ),
                if (_filterDate.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      setState(() => _filterDate = '');
                      _loadData();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (_isLoading)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (_errorMsg != null)
              Center(child: Text(_errorMsg!, style: const TextStyle(color: Colors.red)))
            else if (_attendances.isEmpty)
              Card(
                elevation: 0,
                color: cardBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: borderCol),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Belum ada riwayat absensi untuk KTH ini. Tekan "Buat Absensi Baru" untuk mencatat kehadiran.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              ..._attendances.map((att) {
                final summary = (att['summary'] is Map)
                    ? Map<String, dynamic>.from(att['summary'] as Map)
                    : <String, dynamic>{};
                final isFinal = (att['status_absensi'] ?? 'draft') == 'final';
                return Card(
                  elevation: 0,
                  color: cardBg,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: borderCol),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _openDetailAttendance(int.parse(att['id'].toString())),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  (att['nama_kegiatan'] ?? 'Kegiatan').toString(),
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isFinal
                                      ? Colors.green.withValues(alpha: 0.14)
                                      : Colors.amber.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  isFinal ? 'Final' : 'Draft',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: isFinal ? Colors.green.shade800 : Colors.amber.shade900,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 19, color: Colors.red),
                                onPressed: () => _deleteAttendance(att),
                              ),
                            ],
                          ),
                          Text(
                            '${att['tanggal_kegiatan'] ?? '-'}'
                            '${(att['waktu_kegiatan'] ?? '').toString().isNotEmpty ? ' • ${att['waktu_kegiatan']} WIB' : ''}'
                            '${(att['lokasi_kegiatan'] ?? '').toString().isNotEmpty ? ' • ${att['lokasi_kegiatan']}' : ''}',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Total: ${summary['total_anggota'] ?? 0} • '
                            'Hadir: ${summary['hadir'] ?? 0} • '
                            'Izin: ${summary['izin'] ?? 0} • '
                            'Sakit: ${summary['sakit'] ?? 0} • '
                            'Tidak Hadir: ${summary['tidak_hadir'] ?? 0}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
