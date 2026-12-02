import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/pages/kth/kth_document_scanner_page.dart';
import 'package:frontend/pages/kth/kth_page.dart';

void main() {
  test('buildPdfFromJpegPages menghasilkan PDF multi-halaman yang valid', () {
    final p1 = img.Image(width: 200, height: 300);
    final p2 = img.Image(width: 300, height: 200);
    final j1 = Uint8List.fromList(img.encodeJpg(p1));
    final j2 = Uint8List.fromList(img.encodeJpg(p2));

    final pdfBytes = KthDocumentScannerPage.buildPdfFromJpegPages([j1, j2]);
    final header = ascii.decode(pdfBytes.sublist(0, 8));
    final fullStr = latin1.decode(pdfBytes);

    expect(header, startsWith('%PDF-1.4'));
    expect(fullStr, contains('/Count 2'));
    expect(fullStr, endsWith('%%EOF'));
  });

  testWidgets('KthPage menampilkan judul, kolom pencarian, dan tombol Tambah', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'token': 'offline_test'});

    await tester.pumpWidget(
      const MaterialApp(home: KthPage()),
    );
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('Kelompok Tani Hutan (KTH)'), findsWidgets);
    expect(find.text('Tambah'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.hintText?.contains('Cari nama KTH') ?? false),
      ),
      findsOneWidget,
    );
  });
}
