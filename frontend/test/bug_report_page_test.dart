import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/pages/profil/bug_report_page.dart';
import 'package:frontend/pages/profil/settings_page.dart';

void main() {
  testWidgets('SettingsPage renders Laporkan Bug menu item', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          loginMethod: 'email',
          lastSyncTime: '',
          isSyncing: false,
          onEditProfile: () {},
          onChangePassword: () {},
          onSyncNow: () async {},
          onClearCache: () {},
          onContactAdmin: () {},
          onAboutApp: () {},
          onLogout: () {},
        ),
      ),
    );

    expect(find.text('Laporkan Bug'), findsOneWidget);
    expect(
      find.text('Laporkan masalah kepada developer aplikasi'),
      findsOneWidget,
    );
  });

  testWidgets('BugReportPage renders form and Laporan Saya tab', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BugReportPage(),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Laporkan Bug'), findsOneWidget);
    expect(find.text('Laporan Saya'), findsOneWidget);

    final listScrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    ).first;

    // Scroll ke tombol Kirim Laporan lalu uji validasi wajib saat kirim kosong
    await tester.scrollUntilVisible(
      find.text('Kirim Laporan'),
      200,
      scrollable: listScrollable,
    );
    await tester.ensureVisible(find.text('Kirim Laporan'));
    await tester.pumpAndSettle();
    expect(find.text('Kirim Laporan'), findsOneWidget);

    await tester.tap(find.text('Kirim Laporan'));
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('Judul laporan wajib diisi'),
      -200,
      scrollable: listScrollable,
    );
    expect(find.text('Judul laporan wajib diisi'), findsOneWidget);
    expect(find.text('Deskripsi masalah wajib diisi'), findsOneWidget);

    // Pindah ke tab Laporan Saya
    await tester.tap(find.text('Laporan Saya'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Laporan Saya'), findsOneWidget);
  });
}
