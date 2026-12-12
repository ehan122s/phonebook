import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:frontend/services/app_update_service.dart';
import 'package:frontend/widgets/app_update_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppUpdateService version comparison & security checks', () {
    test('detects newer version and version_code accurately', () {
      const update = AppUpdateInfo(
        id: 1,
        version: '1.1.0',
        versionCode: 12,
        title: 'Pembaruan Phonebook',
        description: 'Perbaikan bug',
        apkUrl: 'https://github.com/ehan122s/phonebook/releases/download/v1.1.0/phonebook.apk',
        fileSize: 2048,
        type: 'optional',
        isPublished: true,
      );

      expect(AppUpdateService.hasUpdateForClient(update, '1.0.9'), isTrue);
      expect(AppUpdateService.hasUpdateForClient(update, '1.1.0', currentBuildNumber: 12), isFalse);
      expect(AppUpdateService.hasUpdateForClient(update, '1.1.0', currentBuildNumber: 11), isTrue);
      expect(AppUpdateService.hasUpdateForClient(update, '1.2.0', currentBuildNumber: 10), isFalse);
    });

    test('enforces HTTPS and rejects untrusted local/insecure URLs', () {
      expect(
        AppUpdateService.isTrustedApkUri(
          Uri.parse('https://github.com/ehan122s/phonebook/releases/download/v1.0.0/app.apk'),
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isTrustedApkUri(
          Uri.parse('http://github.com/ehan122s/phonebook/releases/download/v1.0.0/app.apk'),
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isTrustedApkUri(Uri.parse('https://localhost/app.apk')),
        isFalse,
      );
      expect(
        AppUpdateService.isTrustedApkUri(Uri.parse('https://127.0.0.1/app.apk')),
        isFalse,
      );
    });
  });

  group('AppUpdateService streaming download & SHA-256 verification', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('phonebook_update_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('downloads valid APK, reports progress, and passes SHA-256 check', () async {
      // Header ZIP/APK valid ('PK\x03\x04') + payload simulasi
      final fakeApkBytes = <int>[0x50, 0x4B, 0x03, 0x04, ...List.filled(256, 7)];
      final expectedSha = sha256.convert(fakeApkBytes).toString();

      final mockClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.fromIterable([
            fakeApkBytes.sublist(0, 100),
            fakeApkBytes.sublist(100),
          ]),
          200,
          contentLength: fakeApkBytes.length,
        );
      });

      final info = AppUpdateInfo(
        id: 2,
        version: '1.2.0',
        title: 'Update v1.2.0',
        description: 'Stabilisasi',
        apkUrl: 'https://github.com/ehan122s/phonebook/releases/download/v1.2.0/app.apk',
        fileSize: fakeApkBytes.length,
        sha256Checksum: expectedSha,
        type: 'optional',
        isPublished: true,
      );

      final progressSteps = <double>[];
      final file = await AppUpdateService.instance.downloadAndVerifyApk(
        updateInfo: info,
        client: mockClient,
        targetDirectory: tempDir,
        onProgress: (received, total, progress) {
          progressSteps.add(progress);
        },
      );

      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), fakeApkBytes.length);
      expect(progressSteps.isNotEmpty, isTrue);
      expect(progressSteps.last, 1.0);
    });

    test('rejects and deletes APK when SHA-256 checksum does not match', () async {
      final fakeApkBytes = <int>[0x50, 0x4B, 0x03, 0x04, ...List.filled(128, 3)];
      const wrongSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

      final mockClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(fakeApkBytes),
          200,
          contentLength: fakeApkBytes.length,
        );
      });

      final info = AppUpdateInfo(
        id: 3,
        version: '1.2.1',
        title: 'Update Rusak',
        description: 'Test checksum',
        apkUrl: 'https://github.com/ehan122s/phonebook/releases/download/v1.2.1/app.apk',
        fileSize: fakeApkBytes.length,
        sha256Checksum: wrongSha,
        type: 'optional',
        isPublished: true,
      );

      await expectLater(
        () => AppUpdateService.instance.downloadAndVerifyApk(
          updateInfo: info,
          client: mockClient,
          targetDirectory: tempDir,
        ),
        throwsA(
          isA<AppUpdateException>().having((e) => e.isChecksumMismatch, 'isChecksumMismatch', isTrue),
        ),
      );

      final leftoverApk = File('${tempDir.path}/phonebook_updates/phonebook_1.2.1.apk');
      final leftoverPart = File('${tempDir.path}/phonebook_updates/phonebook_1.2.1.apk.part');
      expect(leftoverApk.existsSync(), isFalse);
      expect(leftoverPart.existsSync(), isFalse);
    });

    test('handles disconnected network during APK download cleanly', () async {
      final mockClient = MockClient.streaming((request, bodyStream) async {
        throw const SocketException('Network disconnected');
      });

      const info = AppUpdateInfo(
        id: 4,
        version: '1.2.2',
        title: 'Update Offline',
        description: 'Test offline',
        apkUrl: 'https://github.com/ehan122s/phonebook/releases/download/v1.2.2/app.apk',
        type: 'optional',
        isPublished: true,
      );

      await expectLater(
        () => AppUpdateService.instance.downloadAndVerifyApk(
          updateInfo: info,
          client: mockClient,
          targetDirectory: tempDir,
        ),
        throwsA(
          isA<AppUpdateException>().having((e) => e.isNetworkError, 'isNetworkError', isTrue),
        ),
      );
    });
  });

  group('AppUpdateDialog UI & Mandatory enforcement', () {
    testWidgets('optional update shows Nanti Saja and file size', (tester) async {
      const info = AppUpdateInfo(
        id: 5,
        version: '1.3.0',
        title: 'Pembaruan Phonebook Tersedia!',
        description: 'Perbaikan in-app update',
        apkUrl: 'https://github.com/ehan122s/phonebook/releases/download/v1.3.0/app.apk',
        fileSize: 25 * 1024 * 1024,
        type: 'optional',
        isPublished: true,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(
              updateInfo: info,
              currentVersion: '1.0.9',
            ),
          ),
        ),
      );

      expect(find.text('Pembaruan Phonebook Tersedia!'), findsOneWidget);
      expect(find.text('Versi saat ini: v1.0.9'), findsOneWidget);
      expect(find.text('Terbaru: v1.3.0'), findsOneWidget);
      expect(find.text('(25.0 MB)'), findsOneWidget);
      expect(find.text('Update Sekarang'), findsOneWidget);
      expect(find.text('Nanti Saja'), findsOneWidget);
    });

    testWidgets('mandatory update hides Nanti Saja and blocks back navigation', (tester) async {
      const info = AppUpdateInfo(
        id: 6,
        version: '2.0.0',
        title: 'Pembaruan Keamanan Wajib',
        description: 'Update wajib',
        apkUrl: 'https://github.com/ehan122s/phonebook/releases/download/v2.0.0/app.apk',
        type: 'mandatory',
        isPublished: true,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(
              updateInfo: info,
              currentVersion: '1.0.9',
            ),
          ),
        ),
      );

      expect(find.text('Nanti Saja'), findsNothing);
      expect(find.text('Update Sekarang'), findsOneWidget);
      final popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isFalse);
    });
  });
}
