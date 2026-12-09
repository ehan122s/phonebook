import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend/pages/dashboard/dashboard.dart';
import 'package:frontend/pages/home/home.dart';
import 'package:frontend/pages/kth/kth_detail_page.dart';
import 'package:frontend/widgets/bottom_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    DashboardPage.clearStaticCache();
  });

  tearDown(() {
    DashboardPage.clearStaticCache();
  });

  group('Dashboard & HomePage navigation stability', () {
    testWidgets(
      'Switching Materi -> Dashboard 12 times keeps greeting non-overlapping and error-free',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'token': 'offline_test_token',
          'user_id': '101',
          'email': 'budi.penyuluh@kehutanan.go.id',
          'name': 'Budi Santoso',
          'profil_nama': 'Budi Santoso',
        });

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(home: HomePage()),
        );
        // Beri waktu async I/O (SharedPreferences & init cache) selesai lalu rebuild frame
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.textContaining('Halo, Budi Santoso'), findsOneWidget);
        final timeFinder = find.byWidgetPredicate((w) {
          if (w is! Text) return false;
          final data = w.data ?? '';
          return data == 'Selamat Pagi' ||
              data == 'Selamat Siang' ||
              data == 'Selamat Sore' ||
              data == 'Selamat Malam';
        });
        expect(timeFinder, findsOneWidget);

        // Pastikan sapaan waktu dan nama tidak bertabrakan / saling menimpa secara geometris
        final timeRect = tester.getRect(timeFinder);
        final haloRect = tester.getRect(find.textContaining('Halo, Budi Santoso'));
        expect(timeRect.bottom, lessThanOrEqualTo(haloRect.top));

        // Ulangi perpindahan Dashboard <-> Materi sebanyak 12 kali (normal 350ms & cepat 60ms mid-transisi)
        for (int i = 0; i < 12; i++) {
          await tester.tap(find.descendant(
            of: find.byType(BottomNav),
            matching: find.text('Materi'),
          ));
          await tester.pump();
          await tester.pump(
            Duration(milliseconds: i.isEven ? 350 : 60),
          );

          await tester.tap(find.descendant(
            of: find.byType(BottomNav),
            matching: find.text('Beranda'),
          ));
          await tester.pump();

          // Verifikasi saat mid-transisi Materi -> Dashboard: slot Dashboard ('home_tab_slot_0')
          // berada SETELAH (di atas) slot Materi ('home_tab_slot_3') di Stack.
          await tester.pump(const Duration(milliseconds: 60));
          final slotsFinder = find.byWidgetPredicate(
            (w) => w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('home_tab_slot_'),
          );
          final slotKeys = tester
              .widgetList(slotsFinder)
              .map((w) => (w.key as ValueKey<String>).value)
              .toList();
          if (slotKeys.contains('home_tab_slot_3')) {
            expect(
              slotKeys.indexOf('home_tab_slot_0'),
              greaterThan(slotKeys.indexOf('home_tab_slot_3')),
            );
          }

          if (i.isEven) {
            await tester.pump(const Duration(milliseconds: 300));
          }
        }

        // Pastikan transisi terakhir selesai penuh (280ms+)
        await tester.pump(const Duration(milliseconds: 350));

        // Verifikasi hanya 1 tab yang visible setelah animasi selesai, nol exception, sapaan tidak bertabrakan
        expect(tester.takeException(), isNull);
        final visibleTabs = tester.widgetList<Offstage>(
          find.byWidgetPredicate(
            (w) =>
                w is Offstage &&
                !w.offstage &&
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('home_tab_slot_'),
          ),
        );
        expect(visibleTabs.length, 1);
        expect(find.textContaining('Halo, Budi Santoso'), findsOneWidget);
        expect(timeFinder, findsOneWidget);
        final finalTimeRect = tester.getRect(timeFinder);
        final finalHaloRect = tester.getRect(
          find.textContaining('Halo, Budi Santoso'),
        );
        expect(finalTimeRect.bottom, lessThanOrEqualTo(finalHaloRect.top));
      },
    );

    testWidgets(
      'Dashboard handles long username and empty initial name without overflow or collision',
      (tester) async {
        const longName =
            'Dr. Ir. H. Muhammad Abdurrahman Kusuma Wijaya, M.Hut., Ph.D';
        SharedPreferences.setMockInitialValues({
          'token': 'offline_test_token',
          'user_id': '202',
          'email': 'panjang@kehutanan.go.id',
          'name': longName,
          'profil_nama': longName,
        });

        await tester.binding.setSurfaceSize(const Size(360, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: DashboardPage())),
        );
        // Frame awal sebelum SharedPreferences resolve menampilkan Selamat Datang tanpa exception
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Halo, $longName'), findsOneWidget);
      },
    );
  });

  group('KTH Detail Bendahara & Informasi KTH integration', () {
    testWidgets(
      'Displays Bendahara from KTH data and falls back cleanly when unset',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'token': 'offline_test_token',
          'user_id': '101',
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: KthDetailPage(
              key: ValueKey('kth_with_bendahara'),
              initialKth: {
                'nama_kth': 'KTH Wana Lestari',
                'ketua': 'Asep Sunandar',
                'sekretaris': 'Budi Santoso',
                'bendahara': 'Siti Aminah',
                'status_kth': 'aktif',
                'status_legalitas': 'belum_lengkap',
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Asep Sunandar'), findsOneWidget);
        expect(find.text('Budi Santoso'), findsOneWidget);
        expect(find.text('Siti Aminah'), findsOneWidget);

        // Uji ketika Bendahara belum ditentukan
        await tester.pumpWidget(
          const MaterialApp(
            home: KthDetailPage(
              key: ValueKey('kth_without_bendahara'),
              initialKth: {
                'nama_kth': 'KTH Baru Tanpa Pengurus',
                'status_kth': 'aktif',
                'status_legalitas': 'belum_lengkap',
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Bendahara'), findsOneWidget);
        expect(find.text('Belum ditentukan'), findsNWidgets(3));
      },
    );
  });
}
