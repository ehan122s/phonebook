import 'package:flutter/material.dart';

import '../../services/kth_service.dart';

class KthAttendanceFormPage extends StatefulWidget {
  final int kthId;
  final String kthName;
  final int? attendanceId;

  const KthAttendanceFormPage({
    super.key,
    required this.kthId,
    required this.kthName,
    this.attendanceId,
  });

  @override
  State<KthAttendanceFormPage> createState() => _KthAttendanceFormPageState();
}

class _AttendanceRow {
  final int? memberId;
  final String name;
  final String? nomor;
  final String? jabatan;
  String? status; // 'hadir' | 'izin' | 'sakit' | 'tidak_hadir' | null
  String catatan;

  _AttendanceRow({
    required this.memberId,
    required this.name,
    this.nomor,
    this.jabatan,
    this.status,
    this.catatan = '',
  });
}

class _KthAttendanceFormPageState extends State<KthAttendanceFormPage> {
  static const Color _primary = Color(0xFF245C3A);
  final _formKey = GlobalKey<FormState>();

  final _namaKegiatanCtrl = TextEditingController();
  final _tanggalCtrl = TextEditingController();
  final _waktuCtrl = TextEditingController();
  final _lokasiCtrl = TextEditingController();
  final _keteranganCtrl = TextEditingController();

  List<_AttendanceRow> _rows = [];
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isFinal = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _tanggalCtrl.text =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    _waktuCtrl.text =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    _loadInitialData();
  }

  @override
  void dispose() {
    _namaKegiatanCtrl.dispose();
    _tanggalCtrl.dispose();
    _waktuCtrl.dispose();
    _lokasiCtrl.dispose();
    _keteranganCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      if (widget.attendanceId != null) {
        final detail = await KthService.fetchAttendanceDetail(widget.attendanceId!);
        _namaKegiatanCtrl.text = (detail['nama_kegiatan'] ?? '').toString();
        _tanggalCtrl.text = (detail['tanggal_kegiatan'] ?? _tanggalCtrl.text).toString();
        _waktuCtrl.text = (detail['waktu_kegiatan'] ?? '').toString();
        _lokasiCtrl.text = (detail['lokasi_kegiatan'] ?? '').toString();
        _keteranganCtrl.text = (detail['keterangan'] ?? '').toString();
        _isFinal = (detail['status_absensi'] ?? 'draft') == 'final';

        final rawDetails = (detail['details'] as List? ?? []).whereType<Map>();
        _rows = rawDetails.map((d) {
          return _AttendanceRow(
            memberId: d['member_id'] != null ? int.tryParse(d['member_id'].toString()) : null,
            name: (d['member_name'] ?? 'Anggota').toString(),
            nomor: d['member_nomor']?.toString(),
            jabatan: d['member_jabatan']?.toString(),
            status: d['status_kehadiran']?.toString(),
            catatan: (d['catatan'] ?? '').toString(),
          );
        }).toList();

        // Jika masih draft, gabungkan anggota aktif yang belum masuk ke daftar absensi
        if (!_isFinal) {
          final activeMembers = await KthService.fetchMembers(
            widget.kthId,
            activeOnly: true,
          );
          final existingMemberIds = _rows
              .where((r) => r.memberId != null)
              .map((r) => r.memberId!)
              .toSet();
          for (final m in activeMembers) {
            final mid = int.tryParse(m['id'].toString());
            if (mid != null && !existingMemberIds.contains(mid)) {
              _rows.add(_AttendanceRow(
                memberId: mid,
                name: (m['nama_lengkap'] ?? 'Anggota').toString(),
                nomor: m['nomor_anggota']?.toString(),
                jabatan: m['jabatan']?.toString(),
              ));
            }
          }
        }
      } else {
        final activeMembers = await KthService.fetchMembers(
          widget.kthId,
          activeOnly: true,
        );
        _rows = activeMembers.map((m) {
          return _AttendanceRow(
            memberId: int.tryParse(m['id'].toString()),
            name: (m['nama_lengkap'] ?? 'Anggota').toString(),
            nomor: m['nomor_anggota']?.toString(),
            jabatan: m['jabatan']?.toString(),
          );
        }).toList();
      }

      if (!mounted) return;
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Map<String, int> _computeSummary() {
    int hadir = 0, izin = 0, sakit = 0, tidakHadir = 0, belum = 0;
    for (final r in _rows) {
      switch (r.status) {
        case 'hadir':
          hadir++;
          break;
        case 'izin':
          izin++;
          break;
        case 'sakit':
          sakit++;
          break;
        case 'tidak_hadir':
          tidakHadir++;
          break;
        default:
          belum++;
      }
    }
    return {
      'total': _rows.length,
      'hadir': hadir,
      'izin': izin,
      'sakit': sakit,
      'tidak_hadir': tidakHadir,
      'belum': belum,
    };
  }

  void _markAllHadir() {
    if (_isFinal) return;
    setState(() {
      for (final r in _rows) {
        r.status = 'hadir';
      }
    });
  }

  Future<void> _quickAddMember() async {
    if (_isFinal) return;
    final namaCtrl = TextEditingController();
    final nomorCtrl = TextEditingController();
    const jabatanOpts = ['Ketua', 'Sekretaris', 'Bendahara', 'Anggota'];
    String jabatan = 'Anggota';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Tambah Anggota KTH'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: namaCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Lengkap *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nomorCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nomor Anggota (opsional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: jabatan,
                decoration: const InputDecoration(
                  labelText: 'Jabatan',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: jabatanOpts
                    .map((j) => DropdownMenuItem(value: j, child: Text(j)))
                    .toList(),
                onChanged: (v) => setDlg(() => jabatan = v ?? 'Anggota'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () {
                if (namaCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              style: ElevatedButton.styleFrom(backgroundColor: _primary, foregroundColor: Colors.white),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    try {
      final created = await KthService.saveMember(widget.kthId, {
        'nama_lengkap': namaCtrl.text.trim(),
        'nomor_anggota': nomorCtrl.text.trim().isEmpty ? null : nomorCtrl.text.trim(),
        'jabatan': jabatan,
        'is_active': true,
      });
      if (!mounted) return;
      setState(() {
        _rows.add(_AttendanceRow(
          memberId: int.tryParse(created['id'].toString()),
          name: (created['nama_lengkap'] ?? '').toString(),
          nomor: created['nomor_anggota']?.toString(),
          jabatan: created['jabatan']?.toString(),
        ));
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _pickDate() async {
    if (_isFinal) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_tanggalCtrl.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _tanggalCtrl.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _pickTime() async {
    if (_isFinal) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (picked != null) {
      setState(() {
        _waktuCtrl.text =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _save({required bool finalize}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final summary = _computeSummary();
    if (finalize && (summary['belum'] ?? 0) > 0) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Absensi Belum Lengkap'),
          content: Text(
            'Masih terdapat ${summary['belum']} anggota yang belum diberi status kehadiran. '
            'Apakah Anda yakin ingin menyimpan sebagai Final (tidak dapat diubah lagi)?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Periksa Lagi'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: _primary, foregroundColor: Colors.white),
              child: const Text('Tetap Finalkan'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _isSaving = true);
    try {
      final detailsPayload = _rows
          .where((r) => r.memberId != null)
          .map((r) => {
                'member_id': r.memberId,
                'status_kehadiran': r.status,
                if (r.catatan.trim().isNotEmpty) 'catatan': r.catatan.trim(),
              })
          .toList();

      final payload = <String, dynamic>{
        'nama_kegiatan': _namaKegiatanCtrl.text.trim(),
        'tanggal_kegiatan': _tanggalCtrl.text.trim(),
        'waktu_kegiatan': _waktuCtrl.text.trim().isEmpty ? null : _waktuCtrl.text.trim(),
        'lokasi_kegiatan': _lokasiCtrl.text.trim().isEmpty ? null : _lokasiCtrl.text.trim(),
        'keterangan': _keteranganCtrl.text.trim().isEmpty ? null : _keteranganCtrl.text.trim(),
        'status_absensi': finalize ? 'final' : 'draft',
        'details': detailsPayload,
      };

      final saved = await KthService.saveAttendance(
        widget.kthId,
        payload,
        attendanceId: widget.attendanceId,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            finalize
                ? 'Absensi kegiatan disimpan sebagai Final.'
                : 'Draft absensi kegiatan berhasil disimpan.',
          ),
          backgroundColor: _primary,
        ),
      );
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _summaryPill(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$label: $count',
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  Widget _checklistCell(_AttendanceRow row, String value, Color color) {
    final selected = row.status == value;
    return SizedBox(
      width: 56,
      child: InkWell(
        onTap: _isFinal
            ? null
            : () => setState(() => row.status = selected ? null : value),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Icon(
            selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
            color: selected ? color : Colors.grey.shade500,
            size: 24,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final summary = _computeSummary();

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : const Color(0xFFF7F9F6),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: Text(
          widget.attendanceId == null
              ? 'Buat Absensi KTH'
              : (_isFinal ? 'Detail Absensi (Final)' : 'Edit Absensi KTH'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMsg != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_errorMsg!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 12),
                    ElevatedButton(onPressed: _loadInitialData, child: const Text('Coba Lagi')),
                  ],
                ),
              ),
            )
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    elevation: 0,
                    color: isDark ? const Color(0xFF1E2822) : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.kthName,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: _primary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _namaKegiatanCtrl,
                            readOnly: _isFinal,
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Nama kegiatan wajib diisi' : null,
                            decoration: InputDecoration(
                              labelText: 'Nama Kegiatan *',
                              hintText: 'Mis. Rapat Koordinasi / Penyuluhan',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: _pickDate,
                                  child: IgnorePointer(
                                    child: TextFormField(
                                      controller: _tanggalCtrl,
                                      validator: (v) =>
                                          (v == null || v.trim().isEmpty) ? 'Tanggal wajib diisi' : null,
                                      decoration: InputDecoration(
                                        labelText: 'Tanggal *',
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: InkWell(
                                  onTap: _pickTime,
                                  child: IgnorePointer(
                                    child: TextFormField(
                                      controller: _waktuCtrl,
                                      decoration: InputDecoration(
                                        labelText: 'Waktu (WIB)',
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _lokasiCtrl,
                            readOnly: _isFinal,
                            decoration: InputDecoration(
                              labelText: 'Lokasi Kegiatan',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _keteranganCtrl,
                            readOnly: _isFinal,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText: 'Keterangan (opsional)',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Ringkasan Kehadiran
                  Card(
                    elevation: 0,
                    color: isDark ? const Color(0xFF1E2822) : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Ringkasan Kehadiran',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _summaryPill('Total Anggota', summary['total']!, Colors.blueGrey),
                              _summaryPill('Hadir', summary['hadir']!, Colors.green.shade700),
                              _summaryPill('Izin', summary['izin']!, Colors.blue.shade700),
                              _summaryPill('Sakit', summary['sakit']!, Colors.orange.shade800),
                              _summaryPill('Tidak Hadir', summary['tidak_hadir']!, Colors.red.shade700),
                            ],
                          ),
                          if ((summary['belum'] ?? 0) > 0) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.4)),
                              ),
                              child: Text(
                                'Peringatan: masih terdapat ${summary['belum']} anggota yang belum diberi status kehadiran.',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Header Daftar Anggota + Tambah Anggota + Tandai Semua Hadir
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        'Daftar Anggota (${_rows.length})',
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                      if (!_isFinal)
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _quickAddMember,
                              icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                              label: const Text('Tambah Anggota'),
                            ),
                            if (_rows.isNotEmpty)
                              ElevatedButton.icon(
                                onPressed: _markAllHadir,
                                icon: const Icon(Icons.done_all_rounded, size: 18),
                                label: const Text('Tandai Semua Hadir'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _primary,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (_rows.isEmpty)
                    Card(
                      elevation: 0,
                      color: isDark ? const Color(0xFF1E2822) : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Belum ada anggota aktif pada KTH ini.',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Tambahkan anggota KTH terlebih dahulu agar daftar hadir & kolom ceklis tampil di sini.',
                              style: TextStyle(fontSize: 13),
                            ),
                            if (!_isFinal) ...[
                              const SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: _quickAddMember,
                                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                                label: const Text('Tambah Anggota Sekarang'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _primary,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    Card(
                      elevation: 0,
                      color: isDark ? const Color(0xFF1E2822) : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0),
                        ),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: (MediaQuery.sizeOf(context).width - 36)
                              .clamp(430.0, 960.0),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: _primary.withValues(alpha: 0.08),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                                ),
                                child: const Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Nama Anggota',
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 56,
                                      child: Text('Hadir', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                    ),
                                    SizedBox(
                                      width: 56,
                                      child: Text('Izin', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                    ),
                                    SizedBox(
                                      width: 56,
                                      child: Text('Sakit', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                    ),
                                    SizedBox(
                                      width: 66,
                                      child: Text('Tidak Hadir', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5)),
                                    ),
                                  ],
                                ),
                              ),
                              ..._rows.asMap().entries.map((entry) {
                                final idx = entry.key;
                                final row = entry.value;
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(
                                        color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE8EFE7),
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${idx + 1}. ${row.name}',
                                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                            ),
                                            if ((row.jabatan ?? '').isNotEmpty || (row.nomor ?? '').isNotEmpty)
                                              Text(
                                                [
                                                  if ((row.jabatan ?? '').isNotEmpty) row.jabatan,
                                                  if ((row.nomor ?? '').isNotEmpty) 'No: ${row.nomor}',
                                                ].join(' • '),
                                                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                                              ),
                                          ],
                                        ),
                                      ),
                                      _checklistCell(row, 'hadir', Colors.green.shade700),
                                      _checklistCell(row, 'izin', Colors.blue.shade700),
                                      _checklistCell(row, 'sakit', Colors.orange.shade800),
                                      SizedBox(
                                        width: 66,
                                        child: Center(
                                          child: _checklistCell(row, 'tidak_hadir', Colors.red.shade700),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                    ),

                  if (!_isFinal) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isSaving ? null : () => _save(finalize: false),
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('Simpan Draft'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isSaving ? null : () => _save(finalize: true),
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('Simpan Final'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }
}
