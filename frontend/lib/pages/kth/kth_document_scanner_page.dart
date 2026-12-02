import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class KthScanResult {
  final Uint8List bytes;
  final String filename;
  final int pageCount;
  final bool isPdf;

  const KthScanResult({
    required this.bytes,
    required this.filename,
    required this.pageCount,
    required this.isPdf,
  });
}

enum _ScanFilter { original, enhanced, grayscale }

class _ScannedPage {
  Uint8List originalBytes;
  Uint8List processedBytes;
  int rotationQuarter;
  int cropMarginPercent;
  _ScanFilter filter;

  _ScannedPage({
    required this.originalBytes,
    required this.processedBytes,
  }) : rotationQuarter = 0,
       cropMarginPercent = 0,
       filter = _ScanFilter.enhanced;
}

class KthDocumentScannerPage extends StatefulWidget {
  const KthDocumentScannerPage({super.key});

  /// Menggabungkan daftar gambar JPEG menjadi satu file PDF multi-halaman yang valid.
  static Uint8List buildPdfFromJpegPages(List<Uint8List> jpegPages) {
    final buffer = BytesBuilder();
    final offsets = <int>[];

    void writeStr(String s) => buffer.add(ascii.encode(s));

    writeStr('%PDF-1.4\n');

    final pageCount = jpegPages.length;
    final pageObjIds = <int>[];
    final contentObjIds = <int>[];
    final imageObjIds = <int>[];

    int nextId = 3;
    for (int i = 0; i < pageCount; i++) {
      pageObjIds.add(nextId++);
      contentObjIds.add(nextId++);
      imageObjIds.add(nextId++);
    }

    // 1: Catalog
    offsets.add(buffer.length);
    writeStr('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    // 2: Pages
    offsets.add(buffer.length);
    final kids = pageObjIds.map((id) => '$id 0 R').join(' ');
    writeStr('2 0 obj\n<< /Type /Pages /Kids [ $kids ] /Count $pageCount >>\nendobj\n');

    for (int i = 0; i < pageCount; i++) {
      final jpegBytes = jpegPages[i];
      final decoded = img.decodeJpg(jpegBytes);
      final wPx = decoded?.width ?? 1240;
      final hPx = decoded?.height ?? 1754;

      // Ukuran halaman A4 (595 x 842 pt) menyesuaikan orientasi gambar
      final bool landscape = wPx > hPx;
      final double pageW = landscape ? 842.0 : 595.0;
      final double pageH = landscape ? 595.0 : 842.0;

      final double scale = (pageW / wPx < pageH / hPx) ? (pageW / wPx) : (pageH / hPx);
      final double drawW = wPx * scale;
      final double drawH = hPx * scale;
      final double x = (pageW - drawW) / 2.0;
      final double y = (pageH - drawH) / 2.0;

      final pageId = pageObjIds[i];
      final contentId = contentObjIds[i];
      final imageId = imageObjIds[i];

      // Page object
      offsets.add(buffer.length);
      writeStr(
        '$pageId 0 obj\n'
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageW.toStringAsFixed(1)} ${pageH.toStringAsFixed(1)}] '
        '/Resources << /XObject << /Im0 $imageId 0 R >> >> /Contents $contentId 0 R >>\n'
        'endobj\n',
      );

      // Content stream
      final stream = 'q\n${drawW.toStringAsFixed(2)} 0 0 ${drawH.toStringAsFixed(2)} ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} cm\n/Im0 Do\nQ\n';
      offsets.add(buffer.length);
      writeStr(
        '$contentId 0 obj\n<< /Length ${stream.length} >>\nstream\n${stream}endstream\nendobj\n',
      );

      // Image XObject (DCTDecode JPEG)
      offsets.add(buffer.length);
      writeStr(
        '$imageId 0 obj\n'
        '<< /Type /XObject /Subtype /Image /Width $wPx /Height $hPx '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${jpegBytes.length} >>\n'
        'stream\n',
      );
      buffer.add(jpegBytes);
      writeStr('\nendstream\nendobj\n');
    }

    final xrefOffset = buffer.length;
    final totalObjects = offsets.length + 1;
    writeStr('xref\n0 $totalObjects\n');
    writeStr('0000000000 65535 f \n');
    for (final off in offsets) {
      writeStr('${off.toString().padLeft(10, '0')} 00000 n \n');
    }
    writeStr('trailer\n<< /Size $totalObjects /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF');

    return buffer.toBytes();
  }

  @override
  State<KthDocumentScannerPage> createState() => _KthDocumentScannerPageState();
}

class _KthDocumentScannerPageState extends State<KthDocumentScannerPage> {
  static const Color _primary = Color(0xFF245C3A);
  final ImagePicker _picker = ImagePicker();
  final List<_ScannedPage> _pages = [];
  int _activeIndex = 0;
  bool _isProcessing = false;
  bool _saveAsPdf = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pages.isEmpty) {
        _capturePage(ImageSource.camera);
      }
    });
  }

  Uint8List _processImageBytes(
    Uint8List raw, {
    required int rotationQuarter,
    required int cropMarginPercent,
    required _ScanFilter filter,
  }) {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;

    img.Image working = img.bakeOrientation(decoded);

    if (rotationQuarter % 4 != 0) {
      working = img.copyRotate(working, angle: (rotationQuarter % 4) * 90);
    }

    if (cropMarginPercent > 0 && working.width > 120 && working.height > 120) {
      final dx = (working.width * cropMarginPercent / 100).round();
      final dy = (working.height * cropMarginPercent / 100).round();
      working = img.copyCrop(
        working,
        x: dx,
        y: dy,
        width: (working.width - dx * 2).clamp(60, working.width),
        height: (working.height - dy * 2).clamp(60, working.height),
      );
    }

    if (working.width > 1600) {
      working = img.copyResize(working, width: 1600);
    }

    switch (filter) {
      case _ScanFilter.enhanced:
        working = img.adjustColor(working, contrast: 1.22, brightness: 1.05);
        break;
      case _ScanFilter.grayscale:
        working = img.grayscale(working);
        working = img.adjustColor(working, contrast: 1.35, brightness: 1.06);
        break;
      case _ScanFilter.original:
        break;
    }

    return Uint8List.fromList(img.encodeJpg(working, quality: 88));
  }

  Future<void> _capturePage(ImageSource source, {int? replaceIndex}) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 92,
        maxWidth: 2200,
      );
      if (picked == null) return;

      setState(() => _isProcessing = true);
      final rawBytes = await picked.readAsBytes();
      final processed = _processImageBytes(
        rawBytes,
        rotationQuarter: 0,
        cropMarginPercent: 0,
        filter: _ScanFilter.enhanced,
      );

      if (!mounted) return;
      setState(() {
        final page = _ScannedPage(
          originalBytes: rawBytes,
          processedBytes: processed,
        );
        if (replaceIndex != null && replaceIndex < _pages.length) {
          _pages[replaceIndex] = page;
          _activeIndex = replaceIndex;
        } else {
          _pages.add(page);
          _activeIndex = _pages.length - 1;
        }
        _isProcessing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengambil gambar dokumen: $e')),
      );
    }
  }

  void _updateActivePage({
    int? rotationQuarter,
    int? cropMarginPercent,
    _ScanFilter? filter,
  }) {
    if (_pages.isEmpty) return;
    final current = _pages[_activeIndex];
    final nextRot = rotationQuarter ?? current.rotationQuarter;
    final nextCrop = cropMarginPercent ?? current.cropMarginPercent;
    final nextFilter = filter ?? current.filter;

    setState(() => _isProcessing = true);
    final updatedBytes = _processImageBytes(
      current.originalBytes,
      rotationQuarter: nextRot,
      cropMarginPercent: nextCrop,
      filter: nextFilter,
    );
    setState(() {
      current.rotationQuarter = nextRot;
      current.cropMarginPercent = nextCrop;
      current.filter = nextFilter;
      current.processedBytes = updatedBytes;
      _isProcessing = false;
    });
  }

  void _finishScan() {
    if (_pages.isEmpty) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final usePdf = _saveAsPdf || _pages.length > 1;

    if (usePdf) {
      final pdfBytes = KthDocumentScannerPage.buildPdfFromJpegPages(
        _pages.map((p) => p.processedBytes).toList(),
      );
      Navigator.pop(
        context,
        KthScanResult(
          bytes: pdfBytes,
          filename: 'scan_legalitas_$ts.pdf',
          pageCount: _pages.length,
          isPdf: true,
        ),
      );
    } else {
      Navigator.pop(
        context,
        KthScanResult(
          bytes: _pages.first.processedBytes,
          filename: 'scan_legalitas_$ts.jpg',
          pageCount: 1,
          isPdf: false,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF101612) : const Color(0xFFF3F6F3);
    final activePage = _pages.isNotEmpty ? _pages[_activeIndex] : null;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: Text(
          _pages.isEmpty
              ? 'Scan Legalitas KTH'
              : 'Hasil Scan (${_activeIndex + 1}/${_pages.length})',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_pages.isNotEmpty)
            TextButton.icon(
              onPressed: _isProcessing ? null : _finishScan,
              icon: const Icon(Icons.check_circle_outline, color: Colors.white),
              label: const Text(
                'Gunakan',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _isProcessing
                ? const Center(child: CircularProgressIndicator())
                : activePage == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.document_scanner_outlined,
                            size: 64,
                            color: _primary.withValues(alpha: 0.7),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Pindai Dokumen Legalitas KTH',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Ambil foto sertifikat, SK, atau dokumen legalitas usaha KTH. Mendukung multi-halaman dan penggabungan otomatis ke PDF.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              ElevatedButton.icon(
                                onPressed: () => _capturePage(ImageSource.camera),
                                icon: const Icon(Icons.camera_alt_rounded),
                                label: const Text('Buka Kamera'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _primary,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _capturePage(ImageSource.gallery),
                                icon: const Icon(Icons.photo_library_outlined),
                                label: const Text('Pilih dari Galeri'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            activePage.processedBytes,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          if (_pages.isNotEmpty) ...[
            if (_pages.length > 1)
              SizedBox(
                height: 68,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  scrollDirection: Axis.horizontal,
                  itemCount: _pages.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final selected = idx == _activeIndex;
                    return GestureDetector(
                      onTap: () => setState(() => _activeIndex = idx),
                      child: Container(
                        width: 52,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? _primary : Colors.grey.shade400,
                            width: selected ? 2.5 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(_pages[idx].processedBytes, fit: BoxFit.cover),
                        ),
                      ),
                    );
                  },
                ),
              ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1A241E) : Colors.white,
                border: Border(
                  top: BorderSide(
                    color: isDark ? const Color(0xFF2D3C32) : const Color(0xFFE0E8DF),
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.rotate_right_rounded, size: 18),
                            label: const Text('Putar 90°'),
                            onPressed: () => _updateActivePage(
                              rotationQuarter: (activePage!.rotationQuarter + 1) % 4,
                            ),
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            avatar: const Icon(Icons.crop_rounded, size: 18),
                            label: Text(
                              activePage!.cropMarginPercent == 0
                                  ? 'Potong Tepi'
                                  : 'Potong ${activePage.cropMarginPercent}%',
                            ),
                            onPressed: () {
                              final next = switch (activePage.cropMarginPercent) {
                                0 => 5,
                                5 => 10,
                                _ => 0,
                              };
                              _updateActivePage(cropMarginPercent: next);
                            },
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            avatar: const Icon(Icons.auto_fix_high_rounded, size: 18),
                            label: Text(switch (activePage.filter) {
                              _ScanFilter.enhanced => 'Filter: Jelas',
                              _ScanFilter.grayscale => 'Filter: Hitam Putih',
                              _ScanFilter.original => 'Filter: Asli',
                            }),
                            onPressed: () {
                              final next = switch (activePage.filter) {
                                _ScanFilter.enhanced => _ScanFilter.grayscale,
                                _ScanFilter.grayscale => _ScanFilter.original,
                                _ScanFilter.original => _ScanFilter.enhanced,
                              };
                              _updateActivePage(filter: next);
                            },
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            avatar: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Ulangi'),
                            onPressed: () => _capturePage(
                              ImageSource.camera,
                              replaceIndex: _activeIndex,
                            ),
                          ),
                          if (_pages.length > 1) ...[
                            const SizedBox(width: 8),
                            ActionChip(
                              avatar: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              label: const Text('Hapus Hal'),
                              onPressed: () {
                                setState(() {
                                  _pages.removeAt(_activeIndex);
                                  if (_activeIndex >= _pages.length) {
                                    _activeIndex = _pages.length - 1;
                                  }
                                });
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _capturePage(ImageSource.camera),
                            icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                            label: const Text('+ Halaman'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_pages.length == 1)
                          ChoiceChip(
                            label: Text(_saveAsPdf ? 'PDF' : 'JPG'),
                            selected: _saveAsPdf,
                            onSelected: (v) => setState(() => _saveAsPdf = v),
                          ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: _finishScan,
                            icon: const Icon(Icons.save_alt_rounded, size: 18),
                            label: Text(
                              'Simpan (${_pages.length} Hal ${_saveAsPdf || _pages.length > 1 ? "PDF" : "JPG"})',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _primary,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
