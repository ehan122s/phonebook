import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/kth_service.dart';
import 'kth_attendance_page.dart';
import 'kth_document_scanner_page.dart';
import 'kth_form_page.dart';

class KthDetailPage extends StatefulWidget {
  final Map<String, dynamic> initialKth;

  const KthDetailPage({super.key, required this.initialKth});

  @override
  State<KthDetailPage> createState() => _KthDetailPageState();
}

class _KthDetailPageState extends State<KthDetailPage> {
  static const Color _primary = Color(0xFF245C3A);

  late Map<String, dynamic> _kth;
  List<Map<String, dynamic>> _legalitasDocs = [];
  List<Map<String, dynamic>> _members = [];
  final TextEditingController _memberSearchCtrl = TextEditingController();
  bool _isLoadingDetail = true;
  bool _isUploading = false;
  String? _errorMsg;

  int? get _kthId =>
      _kth['id'] != null ? int.tryParse(_kth['id'].toString()) : null;

  @override
  void initState() {
    super.initState();
    _kth = Map<String, dynamic>.from(widget.initialKth);
    if (_kth['legalitas_documents'] is List) {
      _legalitasDocs = (_kth['legalitas_documents'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    _refreshDetail();
  }

  @override
  void dispose() {
    _memberSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshDetail() async {
    final id = _kthId;
    if (id == null) {
      setState(() => _isLoadingDetail = false);
      return;
    }

    setState(() {
      _isLoadingDetail = true;
      _errorMsg = null;
    });

    try {
      final results = await Future.wait([
        KthService.fetchKthDetail(id),
        KthService.fetchLegalitasDocuments(id),
        KthService.fetchMembers(id),
      ]);
      if (!mounted) return;
      setState(() {
        _kth = results[0] as Map<String, dynamic>;
        _legalitasDocs = results[1] as List<Map<String, dynamic>>;
        _members = results[2] as List<Map<String, dynamic>>;
        _isLoadingDetail = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = e.toString().replaceFirst('Exception: ', '');
        _isLoadingDetail = false;
      });
    }
  }

  Future<void> _editKth() async {
    final updated = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => KthFormPage(existing: _kth)),
    );
    if (updated != null && mounted) {
      setState(() => _kth = updated);
      _refreshDetail();
    }
  }

  Future<void> _deleteKth() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Data KTH?'),
        content: Text(
          'Hapus "${_kth['nama_kth']}" beserta seluruh dokumen legalitas di foldernya?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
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
      await KthService.deleteKth(
        _kth['id'],
        localId: _kth['local_id'] as int?,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _startScanLegalitas({Map<String, dynamic>? targetDocToReplace}) async {
    final kthId = _kthId;
    if (kthId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sinkronkan KTH ke server terlebih dahulu sebelum mengunggah legalitas.'),
        ),
      );
      return;
    }

    final scanResult = await Navigator.push<KthScanResult>(
      context,
      MaterialPageRoute(builder: (_) => const KthDocumentScannerPage()),
    );
    if (scanResult == null || !mounted) return;

    // Jika scan ulang dari dokumen yang sudah ada, tanya: simpan baru atau ganti file lama
    if (targetDocToReplace != null) {
      final mode = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Simpan Hasil Scan Ulang'),
          content: Text(
            'Pilih cara menyimpan hasil scan baru untuk "${targetDocToReplace['nama_dokumen']}":',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'new'),
              child: const Text('Simpan sebagai Dokumen Baru'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'replace'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Ganti Dokumen Lama'),
            ),
          ],
        ),
      );
      if (!mounted || mode == null) return;

      if (mode == 'replace') {
        await _executeReplaceFile(
          int.parse(targetDocToReplace['id'].toString()),
          scanResult.bytes,
          scanResult.filename,
          scanResult.pageCount,
        );
        return;
      }
    }

    await _showLegalitasMetadataDialog(
      kthId: kthId,
      fileBytes: scanResult.bytes,
      filename: scanResult.filename,
      pageCount: scanResult.pageCount,
    );
  }

  Future<void> _pickDocumentFile() async {
    final kthId = _kthId;
    if (kthId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Simpan KTH online terlebih dahulu.')),
      );
      return;
    }

    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      withData: kIsWeb,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;

    final pf = picked.files.first;
    Uint8List? bytes = pf.bytes;
    if (bytes == null && !kIsWeb && pf.path != null) {
      bytes = await File(pf.path!).readAsBytes();
    }
    if (bytes == null || !mounted) return;

    await _showLegalitasMetadataDialog(
      kthId: kthId,
      fileBytes: bytes,
      filename: pf.name,
      pageCount: 1,
    );
  }

  Future<void> _executeReplaceFile(
    int docId,
    Uint8List bytes,
    String filename,
    int pageCount,
  ) async {
    setState(() => _isUploading = true);
    try {
      await KthService.replaceLegalitasFile(
        docId: docId,
        fileBytes: bytes,
        filename: filename,
        pageCount: pageCount,
      );
      await _refreshDetail();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Berkas legalitas berhasil diperbarui.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _showLegalitasMetadataDialog({
    required int kthId,
    Uint8List? fileBytes,
    String? filename,
    int pageCount = 1,
    Map<String, dynamic>? existingDoc,
  }) async {
    final isEdit = existingDoc != null;
    final namaCtrl = TextEditingController(
      text: (existingDoc?['nama_dokumen'] ?? '').toString(),
    );
    final nomorCtrl = TextEditingController(
      text: (existingDoc?['nomor_dokumen'] ?? '').toString(),
    );
    final tglTerbitCtrl = TextEditingController(
      text: (existingDoc?['tanggal_penerbitan'] ?? '').toString(),
    );
    final tglBerlakuCtrl = TextEditingController(
      text: (existingDoc?['tanggal_berlaku'] ?? '').toString(),
    );
    final instansiCtrl = TextEditingController(
      text: (existingDoc?['instansi_penerbit'] ?? '').toString(),
    );
    final ketCtrl = TextEditingController(
      text: (existingDoc?['keterangan'] ?? '').toString(),
    );

    const jenisOptions = [
      'Sertifikat KTH',
      'SK Pembentukan Kelompok',
      'Legalitas Usaha KTH',
      'Dokumen Pengesahan Kelompok',
      'Dokumen Legalitas Lainnya',
    ];
    String selectedJenis = jenisOptions.contains(existingDoc?['jenis_legalitas'])
        ? existingDoc!['jenis_legalitas'].toString()
        : jenisOptions.first;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(isEdit ? 'Edit Info Dokumen Legalitas' : 'Informasi Dokumen Legalitas'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isEdit && filename != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F2E8),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Berkas: $filename ($pageCount halaman)\nFolder: kth/$kthId/legalitas/',
                      style: const TextStyle(fontSize: 12, color: _primary, fontWeight: FontWeight.w600),
                    ),
                  ),
                TextField(
                  controller: namaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Dokumen *',
                    hintText: 'Contoh: Sertifikat Pengukuhan KTH',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedJenis,
                  decoration: const InputDecoration(
                    labelText: 'Jenis Legalitas',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: jenisOptions
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedJenis = v ?? jenisOptions.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nomorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nomor Dokumen (opsional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tglTerbitCtrl,
                  readOnly: true,
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: DateTime.tryParse(tglTerbitCtrl.text) ?? DateTime.now(),
                      firstDate: DateTime(1990),
                      lastDate: DateTime(2035),
                    );
                    if (picked != null) {
                      tglTerbitCtrl.text =
                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Tanggal Penerbitan (opsional)',
                    hintText: 'YYYY-MM-DD',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tglBerlakuCtrl,
                  readOnly: true,
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: DateTime.tryParse(tglBerlakuCtrl.text) ?? DateTime.now(),
                      firstDate: DateTime(1990),
                      lastDate: DateTime(2050),
                    );
                    if (picked != null) {
                      tglBerlakuCtrl.text =
                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Tanggal Berlaku (opsional)',
                    hintText: 'YYYY-MM-DD',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: instansiCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Instansi Penerbit (opsional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ketCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Tambahan (opsional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                if (namaCtrl.text.trim().isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Nama dokumen wajib diisi.')),
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (saved != true || !mounted) return;

    setState(() => _isUploading = true);
    try {
      if (isEdit) {
        await KthService.updateLegalitasMetadata(
          int.parse(existingDoc['id'].toString()),
          {
            'nama_dokumen': namaCtrl.text.trim(),
            'jenis_legalitas': selectedJenis,
            'nomor_dokumen': nomorCtrl.text.trim().isEmpty ? null : nomorCtrl.text.trim(),
            'tanggal_penerbitan': tglTerbitCtrl.text.trim().isEmpty ? null : tglTerbitCtrl.text.trim(),
            'tanggal_berlaku': tglBerlakuCtrl.text.trim().isEmpty ? null : tglBerlakuCtrl.text.trim(),
            'instansi_penerbit': instansiCtrl.text.trim().isEmpty ? null : instansiCtrl.text.trim(),
            'keterangan': ketCtrl.text.trim().isEmpty ? null : ketCtrl.text.trim(),
          },
        );
      } else if (fileBytes != null && filename != null) {
        final fields = <String, String>{
          'nama_dokumen': namaCtrl.text.trim(),
          'jenis_legalitas': selectedJenis,
          if (nomorCtrl.text.trim().isNotEmpty) 'nomor_dokumen': nomorCtrl.text.trim(),
          if (tglTerbitCtrl.text.trim().isNotEmpty) 'tanggal_penerbitan': tglTerbitCtrl.text.trim(),
          if (tglBerlakuCtrl.text.trim().isNotEmpty) 'tanggal_berlaku': tglBerlakuCtrl.text.trim(),
          if (instansiCtrl.text.trim().isNotEmpty) 'instansi_penerbit': instansiCtrl.text.trim(),
          if (ketCtrl.text.trim().isNotEmpty) 'keterangan': ketCtrl.text.trim(),
        };
        await KthService.uploadLegalitas(
          kthId: kthId,
          fields: fields,
          fileBytes: fileBytes,
          filename: filename,
          pageCount: pageCount,
        );
      }
      await _refreshDetail();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEdit
                ? 'Informasi dokumen legalitas diperbarui.'
                : 'Dokumen legalitas tersimpan di folder KTH.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _previewOrOpenDoc(Map<String, dynamic> doc) async {
    final docId = int.tryParse((doc['id'] ?? '').toString());
    if (docId == null) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final downloaded = await KthService.downloadLegalitasBytes(docId);
      if (!mounted) return;
      Navigator.pop(context); // close loader

      final isImage = (doc['file_type'] ?? '').toString() == 'image' ||
          downloaded.contentType.startsWith('image/');

      if (isImage) {
        await showDialog(
          context: context,
          builder: (ctx) => Dialog(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppBar(
                  title: Text((doc['nama_dokumen'] ?? 'Preview').toString()),
                  automaticallyImplyLeading: false,
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Flexible(
                  child: InteractiveViewer(
                    child: Image.memory(downloaded.bytes, fit: BoxFit.contain),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (!kIsWeb) {
        final tempDir = await getTemporaryDirectory();
        final fname = (doc['original_name'] ?? 'legalitas_$docId.pdf').toString();
        final file = File('${tempDir.path}/$fname');
        await file.writeAsBytes(downloaded.bytes, flush: true);
        await OpenFilex.open(file.path);
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _deleteDoc(Map<String, dynamic> doc) async {
    final docId = int.tryParse((doc['id'] ?? '').toString());
    if (docId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Dokumen Legalitas?'),
        content: Text('Hapus "${doc['nama_dokumen']}" dari folder KTH ini?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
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
      await KthService.deleteLegalitas(docId);
      await _refreshDetail();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _showMemberDialog({Map<String, dynamic>? existingMember}) async {
    final kthId = _kthId;
    if (kthId == null) return;
    final isEdit = existingMember != null;

    final namaCtrl = TextEditingController(
      text: (existingMember?['nama_lengkap'] ?? '').toString(),
    );
    final nomorCtrl = TextEditingController(
      text: (existingMember?['nomor_anggota'] ?? '').toString(),
    );
    final telpCtrl = TextEditingController(
      text: (existingMember?['no_telepon'] ?? '').toString(),
    );
    final alamatCtrl = TextEditingController(
      text: (existingMember?['alamat'] ?? '').toString(),
    );

    const jabatanOpts = ['Ketua', 'Sekretaris', 'Bendahara', 'Anggota'];
    String normalizeJabatan(dynamic raw) {
      final lower = (raw ?? '').toString().trim().toLowerCase();
      for (final opt in jabatanOpts) {
        if (opt.toLowerCase() == lower) return opt;
      }
      return 'Anggota';
    }

    String jabatan = normalizeJabatan(existingMember?['jabatan']);
    bool isActive = existingMember?['is_active'] != false;
    final currentMemberId = existingMember?['id']?.toString();

    String? findOtherActiveOfficerName(String role) {
      if (role == 'Anggota') return null;
      for (final m in _members) {
        if (m['is_active'] == false) continue;
        if (currentMemberId != null && m['id']?.toString() == currentMemberId) {
          continue;
        }
        if (normalizeJabatan(m['jabatan']) == role) {
          final nama = (m['nama_lengkap'] ?? '').toString().trim();
          if (nama.isNotEmpty) return nama;
        }
      }
      return null;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final replacedOfficer = isActive
              ? findOtherActiveOfficerName(jabatan)
              : null;

          return AlertDialog(
            title: Text(isEdit ? 'Edit Anggota KTH' : 'Tambah Anggota KTH'),
            content: SingleChildScrollView(
              child: Column(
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
                      labelText: 'Jabatan dalam Kelompok',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: jabatanOpts
                        .map((j) => DropdownMenuItem(value: j, child: Text(j)))
                        .toList(),
                    onChanged: (v) => setDlg(() => jabatan = v ?? 'Anggota'),
                  ),
                  if (replacedOfficer != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.amber.shade700.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        '$replacedOfficer saat ini menjabat sebagai $jabatan dan akan otomatis beralih menjadi Anggota.',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: telpCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Nomor Telepon (opsional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: alamatCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Alamat (opsional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Anggota Aktif'),
                    value: isActive,
                    activeThumbColor: _primary,
                    onChanged: (v) => setDlg(() => isActive = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () {
                  if (namaCtrl.text.trim().isEmpty) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text('Nama lengkap anggota wajib diisi.'),
                      ),
                    );
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primary,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );

    if (ok != true || !mounted) return;
    try {
      await KthService.saveMember(
        kthId,
        {
          'nama_lengkap': namaCtrl.text.trim(),
          'nomor_anggota': nomorCtrl.text.trim().isEmpty ? null : nomorCtrl.text.trim(),
          'jabatan': jabatan,
          'no_telepon': telpCtrl.text.trim().isEmpty ? null : telpCtrl.text.trim(),
          'alamat': alamatCtrl.text.trim().isEmpty ? null : alamatCtrl.text.trim(),
          'is_active': isActive,
        },
        memberId: isEdit ? int.parse(existingMember['id'].toString()) : null,
      );
      await _refreshDetail();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEdit
                  ? 'Data anggota & pengurus KTH berhasil diperbarui.'
                  : 'Anggota KTH berhasil ditambahkan.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _deleteMember(Map<String, dynamic> member) async {
    final id = int.tryParse((member['id'] ?? '').toString());
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Anggota KTH?'),
        content: Text(
          'Hapus "${member['nama_lengkap']}" dari daftar anggota? Riwayat absensi lama tetap tersimpan.',
        ),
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
      await KthService.deleteMember(id);
      await _refreshDetail();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Anggota KTH berhasil dihapus.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  String _resolvePengurusDisplay(String roleName, dynamic kthColumnValue) {
    final targetRole = roleName.toLowerCase();
    for (final m in _members) {
      if (m['is_active'] == false) continue;
      final j = (m['jabatan'] ?? '').toString().trim().toLowerCase();
      if (j == targetRole) {
        final nama = (m['nama_lengkap'] ?? '').toString().trim();
        if (nama.isNotEmpty) return nama;
      }
    }
    final fallback = (kthColumnValue ?? '').toString().trim();
    if (fallback.isNotEmpty && fallback != 'null') {
      return fallback;
    }
    return 'Belum ditentukan';
  }

  Widget _infoRow(String label, dynamic value, {bool mutedPlaceholder = false}) {
    final str = (value ?? '').toString().trim();
    if (str.isEmpty || str == 'null') return const SizedBox.shrink();
    final isPlaceholder = mutedPlaceholder && str == 'Belum ditentukan';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(label, style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
          ),
          Expanded(
            child: Text(
              str,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isPlaceholder ? FontWeight.w500 : FontWeight.w600,
                color: isPlaceholder ? Colors.grey.shade600 : null,
                fontStyle: isPlaceholder ? FontStyle.italic : FontStyle.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionBox(String title, IconData icon, List<Widget> children) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 0,
      color: isDark ? const Color(0xFF1E2822) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFE1EAE0),
        ),
      ),
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: _primary, size: 20),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : const Color(0xFFF7F9F6),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: Text(
          (_kth['nama_kth'] ?? 'Detail KTH').toString(),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Edit KTH',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _editKth,
          ),
          IconButton(
            tooltip: 'Hapus KTH',
            icon: const Icon(Icons.delete_outline),
            onPressed: _deleteKth,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshDetail,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_errorMsg != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_errorMsg!, style: const TextStyle(color: Colors.orange)),
              ),

            // 1. Informasi KTH
            _sectionBox('1. Informasi KTH', Icons.groups_rounded, [
              _infoRow('Nama KTH', _kth['nama_kth']),
              _infoRow('Kode KTH', _kth['kode_kth']),
              _infoRow('Tahun Pembentukan', _kth['tahun_pembentukan']),
              _infoRow('Status KTH', _kth['status_kth']),
              _infoRow('Jenis / Kelas', _kth['kategori_kelompok']),
              _infoRow('Status Legalitas', _kth['status_legalitas']),
              _infoRow(
                'Ketua KTH',
                _resolvePengurusDisplay('Ketua', _kth['ketua']),
                mutedPlaceholder: true,
              ),
              _infoRow(
                'Sekretaris',
                _resolvePengurusDisplay('Sekretaris', _kth['sekretaris']),
                mutedPlaceholder: true,
              ),
              _infoRow(
                'Bendahara',
                _resolvePengurusDisplay('Bendahara', _kth['bendahara']),
                mutedPlaceholder: true,
              ),
              _infoRow('Desa / Kecamatan', [
                _kth['desa_kelurahan'],
                _kth['kecamatan'],
                _kth['kabupaten_kota'],
              ].where((e) => e != null && e.toString().trim().isNotEmpty).join(', ')),
              _infoRow('Alamat', _kth['alamat_lengkap']),
              _infoRow('Bidang Kegiatan', _kth['bidang_kegiatan']),
              _infoRow('Jenis Usaha', _kth['jenis_usaha']),
              _infoRow(
                'Luas Wilayah',
                _kth['luas_wilayah'] != null
                    ? '${_kth['luas_wilayah']} ${_kth['satuan_luas'] ?? 'Ha'}'
                    : null,
              ),
            ]),

            // 2. Anggota KTH (CRUD & Pencarian)
            _sectionBox('2. Anggota KTH (${_members.length})', Icons.people_outline_rounded, [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _memberSearchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Cari nama anggota...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _kthId == null ? null : () => _showMemberDialog(),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Tambah'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (_) {
                  final q = _memberSearchCtrl.text.trim().toLowerCase();
                  final filteredMembers = q.isEmpty
                      ? _members
                      : _members.where((m) {
                          final n = (m['nama_lengkap'] ?? '').toString().toLowerCase();
                          final j = (m['jabatan'] ?? '').toString().toLowerCase();
                          return n.contains(q) || j.contains(q);
                        }).toList();

                  if (filteredMembers.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Belum ada anggota KTH terdaftar. Tekan "Tambah" untuk mendaftarkan pengurus & anggota.',
                        style: TextStyle(fontSize: 13),
                      ),
                    );
                  }

                  return Column(
                    children: filteredMembers.map((m) {
                      final active = m['is_active'] != false;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF162019) : const Color(0xFFF6FAF6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? const Color(0xFF2B3B30) : const Color(0xFFD9E5D8),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          (m['nama_lengkap'] ?? '').toString(),
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      if (!active)
                                        const Text(
                                          '(Nonaktif)',
                                          style: TextStyle(fontSize: 11, color: Colors.red),
                                        ),
                                    ],
                                  ),
                                  Text(
                                    '${m['jabatan'] ?? 'Anggota'}'
                                    '${(m['nomor_anggota'] ?? '').toString().isNotEmpty ? ' • No: ${m['nomor_anggota']}' : ''}',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Edit Anggota',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _showMemberDialog(existingMember: m),
                            ),
                            IconButton(
                              tooltip: 'Hapus Anggota',
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              onPressed: () => _deleteMember(m),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ]),

            // 3. Absensi Anggota KTH
            _sectionBox('3. Absensi Anggota', Icons.fact_check_outlined, [
              Text(
                'Catat kehadiran rapat, penyuluhan, atau kegiatan kelompok berdasarkan daftar anggota aktif (${_kth['attendances_count'] ?? 0} riwayat).',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _kthId == null
                      ? null
                      : () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => KthAttendancePage(
                                kthId: _kthId!,
                                kthName: (_kth['nama_kth'] ?? 'KTH').toString(),
                              ),
                            ),
                          );
                          if (mounted) _refreshDetail();
                        },
                  icon: const Icon(Icons.fact_check_rounded, size: 20),
                  label: const Text(
                    'Absensi Anggota',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ]),

            // 4. Folder Legalitas KTH & Scan Legalitas
            _sectionBox('4. Legalitas', Icons.folder_special_outlined, [
              if (_kthId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Folder: kth/$_kthId/legalitas/ (${_legalitasDocs.length} dokumen)',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isUploading ? null : () => _startScanLegalitas(),
                      icon: const Icon(Icons.document_scanner_rounded, size: 18),
                      label: const Text('Scan Legalitas'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUploading ? null : _pickDocumentFile,
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: const Text('Tambah Dokumen'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              if (_isUploading)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: LinearProgressIndicator(),
                ),
              const SizedBox(height: 12),
              if (_isLoadingDetail && _legalitasDocs.isEmpty)
                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
              else if (_legalitasDocs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Belum ada dokumen legalitas di folder KTH ini. Tekan "Scan Legalitas" untuk memindai sertifikat atau SK.',
                    style: TextStyle(fontSize: 13),
                  ),
                )
              else
                ..._legalitasDocs.map((doc) {
                  final isPdf = (doc['file_type'] ?? '') == 'pdf';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF162019) : const Color(0xFFF6FAF6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark ? const Color(0xFF2B3B30) : const Color(0xFFD9E5D8),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isPdf ? Icons.picture_as_pdf_rounded : Icons.image_outlined,
                              color: isPdf ? Colors.red.shade600 : _primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (doc['nama_dokumen'] ?? 'Dokumen Legalitas').toString(),
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                  ),
                                  Text(
                                    '${doc['jenis_legalitas'] ?? '-'} • ${doc['page_count'] ?? 1} hal',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Preview / Unduh',
                              icon: const Icon(Icons.visibility_outlined),
                              onPressed: () => _previewOrOpenDoc(doc),
                            ),
                          ],
                        ),
                        if ((doc['nomor_dokumen'] ?? '').toString().isNotEmpty ||
                            (doc['tanggal_penerbitan'] ?? '').toString().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'No: ${doc['nomor_dokumen'] ?? '-'} • Terbit: ${doc['tanggal_penerbitan'] ?? '-'}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () => _showLegalitasMetadataDialog(
                                kthId: _kthId!,
                                existingDoc: doc,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Edit Info'),
                            ),
                            TextButton.icon(
                              onPressed: () => _startScanLegalitas(targetDocToReplace: doc),
                              icon: const Icon(Icons.document_scanner_outlined, size: 16),
                              label: const Text('Scan Ulang'),
                            ),
                            TextButton.icon(
                              onPressed: () => _deleteDoc(doc),
                              icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                              label: const Text('Hapus', style: TextStyle(color: Colors.red)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
            ]),

            // 5. Catatan Tambahan
            _sectionBox('5. Catatan Tambahan', Icons.notes_rounded, [
              _infoRow('Nomor Legalitas', _kth['nomor_legalitas']),
              _infoRow('Instansi Penerbit', _kth['instansi_penerbit']),
              _infoRow('Tanggal Penerbitan', _kth['tanggal_penerbitan']),
              _infoRow('Catatan', _kth['catatan_tambahan']),
              if ((_kth['catatan_tambahan'] ?? '').toString().trim().isEmpty &&
                  (_kth['nomor_legalitas'] ?? '').toString().trim().isEmpty)
                const Text('Tidak ada catatan tambahan.', style: TextStyle(fontSize: 13)),
            ]),
          ],
        ),
      ),
    );
  }
}
