import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:frontend/widgets/laporan/report_templates.dart';

ReportProcessedPhoto _makeTestPhoto({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgba8(r, g, b, 255));
  final jpgBytes = Uint8List.fromList(img.encodeJpg(image, quality: 85));
  return ReportProcessedPhoto(
    jpegBytes: jpgBytes,
    width: width,
    height: height,
  );
}

Map<String, dynamic> _sampleReport() => {
      'judul': 'Laporan Penyuluhan Khusus Garut',
      'jenis': 'Laporan Penyuluhan',
      'pelapor': 'r4yy73',
      'tanggal': '26 November 2026',
      'lokasi': 'Pakuwon, Garut, Jawa Barat',
      'status': 'Selesai',
      'latitude': '-7.214475',
      'longitude': '107.901318',
      'isi':
          'Kegiatan Penyuluhan:\n1. Kelompok Sasaran : KTH Mekar\n2. Hasil : Lancar',
    };

/// Extracts decoded ASCII content streams for each page in order from PDF bytes.
List<String> _extractPdfPageStreams(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  final pageRegex = RegExp(
    r'(\d+) 0 obj\s*<< /Type /Page /Parent 2 0 R [\s\S]*?/Contents (\d+) 0 R >>\s*endobj',
  );
  final streams = <String>[];
  for (final m in pageRegex.allMatches(raw)) {
    final streamObjId = m.group(2)!;
    final streamMatch = RegExp(
      '$streamObjId 0 obj\\s*<< /Length \\d+ >>\\s*stream\\n([\\s\\S]*?)\\nendstream',
    ).firstMatch(raw);
    expect(streamMatch, isNotNull, reason: 'Missing stream for obj $streamObjId');
    streams.add(streamMatch!.group(1)!);
  }
  return streams;
}

/// Verifies xref byte offsets match the exact `N 0 obj` locations in PDF bytes.
void _assertValidPdfXref(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  expect(raw.startsWith('%PDF-1.4\n'), isTrue);
  final startXrefMatch = RegExp(r'startxref\n(\d+)\n%%EOF').firstMatch(raw);
  expect(startXrefMatch, isNotNull);
  final xrefOffset = int.parse(startXrefMatch!.group(1)!);
  expect(raw.substring(xrefOffset, xrefOffset + 4), 'xref');

  final xrefSection = raw.substring(xrefOffset);
  final entryMatches = RegExp(r'^(\d{10}) 00000 n $', multiLine: true)
      .allMatches(xrefSection)
      .toList();
  expect(entryMatches, isNotEmpty);

  for (int i = 0; i < entryMatches.length; i++) {
    final objNum = i + 1;
    final offset = int.parse(entryMatches[i].group(1)!);
    expect(
      raw.startsWith('$objNum 0 obj\n', offset),
      isTrue,
      reason: 'Object $objNum not found at xref offset $offset',
    );
  }
}

void main() {
  group('ReportDocumentExporter PDF & Word Generation Tests', () {
    test('1. PDF & Word with single photo: clean "Dokumentasi Kegiatan" without metadata', () {
      final photo1 = _makeTestPhoto(width: 400, height: 200, r: 36, g: 92, b: 58);
      final report = _sampleReport();
      const waktuUnduh = '26 November 2026, Pukul 14:56:26 WIB';

      // --- PDF ---
      final pdfBytes = ReportDocumentExporter.generatePdfBytes(
        report,
        photo: photo1,
        waktuUnduh: waktuUnduh,
      );
      _assertValidPdfXref(pdfBytes);

      final pageStreams = _extractPdfPageStreams(pdfBytes);
      expect(pageStreams.length, 2);

      // Page 1 retains main report info
      expect(pageStreams[0], contains('r4yy73'));
      expect(pageStreams[0], contains('Pakuwon, Garut, Jawa Barat'));
      expect(pageStreams[0], contains('26 November 2026'));
      expect(pageStreams[0], contains('Laporan Penyuluhan Khusus Garut'));

      // Page 2 is purely Dokumentasi Kegiatan + photo
      final docPage = pageStreams[1];
      expect(docPage, contains('(Dokumentasi Kegiatan)'));
      expect(docPage, contains('/Im1 Do'));
      expect(docPage, isNot(contains('LAMPIRAN DOKUMENTASI')));
      expect(docPage, isNot(contains('Laporan Penyuluhan Khusus Garut')));
      expect(docPage, isNot(contains('r4yy73')));
      expect(docPage, isNot(contains('26 November 2026')));
      expect(docPage, isNot(contains('Pakuwon')));
      expect(docPage, isNot(contains('-7.214475')));
      expect(docPage, isNot(contains('Waktu Diunduh')));
      expect(docPage, isNot(contains('Petugas Pelaksana')));

      // Aspect ratio check (400x200 => 2:1)
      final cmMatch = RegExp(
        r'q (\d+\.\d+) 0 0 (\d+\.\d+) \d+\.\d+ \d+\.\d+ cm /Im1 Do Q',
      ).firstMatch(docPage);
      expect(cmMatch, isNotNull);
      final drawW = double.parse(cmMatch!.group(1)!);
      final drawH = double.parse(cmMatch.group(2)!);
      expect(drawW / drawH, closeTo(2.0, 0.02));

      // --- Word ---
      final wordBytes = ReportDocumentExporter.generateWordDocBytes(
        report,
        photo: photo1,
        waktuUnduh: waktuUnduh,
      );
      final html = utf8.decode(wordBytes);
      expect(html, contains('Dokumentasi Kegiatan'));
      expect(html, contains('data:image/jpeg;base64,${base64Encode(photo1.jpegBytes)}'));
      expect(html, contains('width="500" height="250"'));

      final docSection = html.split('Dokumentasi Kegiatan').last;
      expect(docSection, isNot(contains('Laporan Penyuluhan Khusus Garut')));
      expect(docSection, isNot(contains('r4yy73')));
      expect(docSection, isNot(contains('26 November 2026')));
      expect(docSection, isNot(contains('Pakuwon')));
      expect(docSection, isNot(contains('-7.214475')));
      expect(docSection, isNot(contains('Waktu Diunduh')));
      expect(docSection, isNot(contains('Penyuluh / Petugas Pelaksana')));
    });

    test('2. PDF & Word with multiple photos: all photos embedded sequentially & proportionally', () {
      final landscape = _makeTestPhoto(width: 640, height: 360, r: 20, g: 100, b: 60);
      final square = _makeTestPhoto(width: 300, height: 300, r: 80, g: 120, b: 40);
      final portrait = _makeTestPhoto(width: 300, height: 400, r: 10, g: 60, b: 140);
      final report = _sampleReport();

      // --- PDF ---
      final pdfBytes = ReportDocumentExporter.generatePdfBytes(
        report,
        photo: landscape, // Also pass first as `photo` to verify deduplication
        photos: [landscape, square, portrait],
        waktuUnduh: '26 November 2026, Pukul 14:56:26 WIB',
      );
      _assertValidPdfXref(pdfBytes);

      final pageStreams = _extractPdfPageStreams(pdfBytes);
      // Page 1 (text), Page 2 (photo 1 + photo 2), Page 3 (photo 3)
      expect(pageStreams.length, 3);
      expect(pageStreams[1], contains('(Dokumentasi Kegiatan)'));
      expect(pageStreams[1], contains('/Im1 Do'));
      expect(pageStreams[1], contains('/Im2 Do'));
      expect(pageStreams[2], contains('/Im3 Do'));

      for (final docStream in pageStreams.sublist(1)) {
        expect(docStream, isNot(contains('Laporan Penyuluhan Khusus Garut')));
        expect(docStream, isNot(contains('r4yy73')));
        expect(docStream, isNot(contains('Pakuwon')));
        expect(docStream, isNot(contains('26 November 2026')));
        expect(docStream, isNot(contains('-7.214475')));
      }

      // Check preserved aspect ratios for all 3 images
      final allDocStreams = pageStreams.sublist(1).join('\n');
      final cmMatches = RegExp(
        r'q (\d+\.\d+) 0 0 (\d+\.\d+) \d+\.\d+ \d+\.\d+ cm /Im(\d+) Do Q',
      ).allMatches(allDocStreams).toList();
      expect(cmMatches.length, 3);

      final ratios = cmMatches
          .map((m) => double.parse(m.group(1)!) / double.parse(m.group(2)!))
          .toList();
      expect(ratios[0], closeTo(640 / 360, 0.02));
      expect(ratios[1], closeTo(1.0, 0.02));
      expect(ratios[2], closeTo(300 / 400, 0.02));

      // --- Word ---
      final wordBytes = ReportDocumentExporter.generateWordDocBytes(
        report,
        photos: [landscape, square, portrait],
        waktuUnduh: '26 November 2026, Pukul 14:56:26 WIB',
      );
      final html = utf8.decode(wordBytes);
      expect(html, contains('Tersedia (3 foto terlampir pada bagian Dokumentasi Kegiatan)'));

      final docSection = html.split('Dokumentasi Kegiatan').last;
      expect(docSection, contains(base64Encode(landscape.jpegBytes)));
      expect(docSection, contains(base64Encode(square.jpegBytes)));
      expect(docSection, contains(base64Encode(portrait.jpegBytes)));
      expect(docSection, contains('width="500" height="281"'));
      expect(docSection, contains('width="380" height="380"'));
      expect(docSection, contains('width="285" height="380"'));
      expect(docSection, isNot(contains('r4yy73')));
      expect(docSection, isNot(contains('Pakuwon')));
      expect(docSection, isNot(contains('26 November 2026')));
    });

    test('3. PDF & Word without photos: no documentation section or placeholder', () {
      final report = _sampleReport();

      final pdfBytes = ReportDocumentExporter.generatePdfBytes(
        report,
        waktuUnduh: '26 November 2026, Pukul 14:56:26 WIB',
      );
      _assertValidPdfXref(pdfBytes);

      final pageStreams = _extractPdfPageStreams(pdfBytes);
      expect(pageStreams.length, 1);
      expect(pageStreams[0], isNot(contains('Dokumentasi Kegiatan')));
      expect(pageStreams[0], isNot(contains('/Im1')));

      final wordBytes = ReportDocumentExporter.generateWordDocBytes(
        report,
        waktuUnduh: '26 November 2026, Pukul 14:56:26 WIB',
      );
      final html = utf8.decode(wordBytes);
      expect(html, contains('Tidak terlampir'));
      expect(html, isNot(contains('Dokumentasi Kegiatan')));
      expect(html, isNot(contains('<img')));
    });

    test('4. PDF handles non-ASCII characters without latin1 crash', () {
      final photo = _makeTestPhoto(width: 200, height: 150, r: 36, g: 92, b: 58);
      final pdfBytes = ReportDocumentExporter.generatePdfBytes(
        {
          'judul': 'Laporan Penyuluhan • “Garut” — KTH Mekar 🌱',
          'jenis': 'Laporan Penyuluhan',
          'pelapor': 'r4yy73',
          'tanggal': '26 November 2026',
          'lokasi': 'Pakuwon, Garut, Jawa Barat',
          'status': 'Selesai',
          'latitude': '-7.214475',
          'longitude': '107.901318',
          'isi': 'Kegiatan • Rincian:\n1. Kelompok Sasaran : KTH\n2. Hasil — Lancar ✅',
        },
        photo: photo,
        waktuUnduh: '26 November 2026, Pukul 14:56:26 WIB',
      );

      _assertValidPdfXref(pdfBytes);
    });

    test('5. resolveAllPhotoBytes does not duplicate when photos + localPhotoPath/photo_base64 have different byte sizes', () async {
      // Simulasi foto lokal sebelum kompresi ulang (ukuran berbeda) + foto di relasi photos
      final localVariant = _makeTestPhoto(width: 300, height: 200, r: 36, g: 92, b: 58);
      final serverVariant = _makeTestPhoto(width: 240, height: 160, r: 36, g: 92, b: 58);

      final localDataUri = 'data:image/jpeg;base64,${base64Encode(localVariant.jpegBytes)}';
      final serverDataUri = 'data:image/jpeg;base64,${base64Encode(serverVariant.jpegBytes)}';

      final report = {
        ..._sampleReport(),
        'localPhotoPath': localDataUri,
        'photo_base64': localDataUri,
        'foto': serverDataUri,
        'photos': [
          {
            'id': 101,
            'url': serverDataUri,
            'photo': serverDataUri,
          },
        ],
      };

      final resolved = await ReportDocumentExporter.resolveAllPhotoBytes(report);
      expect(resolved.length, 1);
      expect(resolved.first, serverVariant.jpegBytes);
    });

    test('6. resolveAllPhotoBytes keeps 2 distinct photos in photos list and ignores fallback duplicates', () async {
      final photoA = _makeTestPhoto(width: 200, height: 150, r: 10, g: 20, b: 30);
      final photoB = _makeTestPhoto(width: 220, height: 160, r: 200, g: 100, b: 50);
      final localCopyOfA = _makeTestPhoto(width: 320, height: 240, r: 10, g: 20, b: 30);

      final uriA = 'data:image/jpeg;base64,${base64Encode(photoA.jpegBytes)}';
      final uriB = 'data:image/jpeg;base64,${base64Encode(photoB.jpegBytes)}';
      final localUriA = 'data:image/jpeg;base64,${base64Encode(localCopyOfA.jpegBytes)}';

      final report = {
        ..._sampleReport(),
        'localPhotoPath': localUriA,
        'photo_base64': localUriA,
        'foto': uriA,
        'photos': [
          {'id': 1, 'url': uriA},
          {'id': 2, 'url': uriB},
          {'id': 1, 'url': uriA}, // duplikat id yang sama
        ],
      };

      final resolved = await ReportDocumentExporter.resolveAllPhotoBytes(report);
      expect(resolved.length, 2);
    });

    test('7. resolveAllPhotoBytes falls back to offline fields when photos list is empty without duplicating', () async {
      final offlinePhoto = _makeTestPhoto(width: 250, height: 180, r: 50, g: 120, b: 80);
      final offlineUri = 'data:image/jpeg;base64,${base64Encode(offlinePhoto.jpegBytes)}';

      final report = {
        ..._sampleReport(),
        'localPhotoPath': offlineUri,
        'photo_base64': offlineUri,
        'foto': offlineUri,
        'photos': <dynamic>[],
      };

      final resolved = await ReportDocumentExporter.resolveAllPhotoBytes(report);
      expect(resolved.length, 1);
      expect(resolved.first, offlinePhoto.jpegBytes);
    });
  });
}
