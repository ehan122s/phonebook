import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/pages/materi/materi.dart';
import 'package:frontend/services/notification_service.dart';
import 'package:frontend/widgets/bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMaterialServer {
  final List<Map<String, dynamic>> serverMaterials = [
    {
      'id': 1,
      'user_id': 99,
      'title': 'Materi Lama Server',
      'category_name': 'Penyuluhan',
      'description': 'Materi awal sebelum upload baru.',
      'file_type': 'PDF',
      'file_name': 'materi_lama.pdf',
      'file_path': 'https://drive.google.com/file/d/old123/view',
      'download_url': 'https://drive.google.com/file/d/old123/view',
      'uploader_name': 'Admin Kehutanan',
      'uploader_role': 'admin',
      'created_at': '2026-11-20T08:00:00Z',
    },
  ];

  bool failNextUpload = false;
  int uploadStatusCode = 500;
  String uploadErrorMessage = 'Gagal mengunggah berkas materi ke penyimpanan.';
  int nextId = 2;

  void reset() {
    serverMaterials
      ..clear()
      ..add({
        'id': 1,
        'user_id': 99,
        'title': 'Materi Lama Server',
        'category_name': 'Penyuluhan',
        'description': 'Materi awal sebelum upload baru.',
        'file_type': 'PDF',
        'file_name': 'materi_lama.pdf',
        'file_path': 'https://drive.google.com/file/d/old123/view',
        'download_url': 'https://drive.google.com/file/d/old123/view',
        'uploader_name': 'Admin Kehutanan',
        'uploader_role': 'admin',
        'created_at': '2026-11-20T08:00:00Z',
      });
    failNextUpload = false;
    uploadStatusCode = 500;
    nextId = 2;
  }
}

class _FakeHttpOverrides extends HttpOverrides {
  final _FakeMaterialServer server;

  _FakeHttpOverrides(this.server);

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _FakeHttpClient(server);
  }
}

class _FakeHttpClient implements HttpClient {
  final _FakeMaterialServer server;

  _FakeHttpClient(this.server);

  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return _FakeHttpClientRequest(method, url, server);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  final String _method;
  final Uri _uri;
  final _FakeMaterialServer _server;
  final List<int> _bodyBytes = [];

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  int contentLength = -1;
  @override
  Encoding encoding = utf8;

  _FakeHttpClientRequest(this._method, this._uri, this._server);

  @override
  void add(List<int> data) {
    _bodyBytes.addAll(data);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _bodyBytes.addAll(chunk);
    }
  }

  @override
  Future<HttpClientResponse> close() async {
    final path = _uri.path;
    final auth = headers.value('authorization') ?? '';

    if (_method == 'GET' && path == '/api/materials') {
      final payload = jsonEncode({
        'success': true,
        'data': _server.serverMaterials,
      });
      return _FakeHttpClientResponse(200, payload);
    }

    if (_method == 'GET' && path == '/api/user') {
      final uid = auth.contains('tokenB') ? 20 : 10;
      final name = auth.contains('tokenB') ? 'Akun B' : 'Akun A';
      final payload = jsonEncode({
        'success': true,
        'data': {'id': uid, 'name': name, 'role': 'user'},
      });
      return _FakeHttpClientResponse(200, payload);
    }

    if (_method == 'POST' && path == '/api/materials') {
      if (!auth.startsWith('Bearer ')) {
        return _FakeHttpClientResponse(
          401,
          jsonEncode({'success': false, 'message': 'Unauthorized'}),
        );
      }

      if (_server.failNextUpload) {
        _server.failNextUpload = false;
        return _FakeHttpClientResponse(
          _server.uploadStatusCode,
          jsonEncode({
            'success': false,
            'message': _server.uploadErrorMessage,
          }),
        );
      }

      final bodyText = utf8.decode(_bodyBytes, allowMalformed: true);
      final Map<String, dynamic> bodyJson = jsonDecode(bodyText);
      final int creatorId = auth.contains('tokenB') ? 20 : 10;
      final String creatorName = auth.contains('tokenB') ? 'Akun B' : 'Akun A';

      final created = {
        'id': _server.nextId++,
        'user_id': creatorId,
        'title': bodyJson['title'] ?? 'Materi Baru',
        'category_name': bodyJson['category_name'] ?? 'Penyuluhan',
        'description': bodyJson['description'] ?? '',
        'file_type': bodyJson['file_type'] ?? 'PDF',
        'file_name': bodyJson['file_name'] ?? 'materi.pdf',
        'file_path': bodyJson['drive_url'] ?? 'https://drive.google.com/file/d/new/view',
        'download_url': bodyJson['drive_url'] ?? 'https://drive.google.com/file/d/new/view',
        'uploader_name': bodyJson['uploader_name'] ?? creatorName,
        'uploader_role': bodyJson['uploader_role'] ?? 'Penyuluh Kehutanan',
        'created_at': '2026-12-01T09:00:00Z',
      };
      _server.serverMaterials.insert(0, created);

      return _FakeHttpClientResponse(
        201,
        jsonEncode({'success': true, 'data': created}),
      );
    }

    return _FakeHttpClientResponse(
      404,
      jsonEncode({'success': false, 'message': 'Not found'}),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final int _statusCode;
  final List<int> _bytes;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  _FakeHttpClientResponse(this._statusCode, String body)
      : _bytes = utf8.encode(body);

  @override
  int get statusCode => _statusCode;

  @override
  int get contentLength => _bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => '';

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.first;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fakeServer = _FakeMaterialServer();

  setUpAll(() {
    HttpOverrides.global = _FakeHttpOverrides(fakeServer);
    const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      if (methodCall.method == 'check') {
        return ['wifi'];
      }
      return null;
    });
  });

  tearDownAll(() {
    HttpOverrides.global = null;
  });

  setUp(() async {
    fakeServer.reset();
    SharedPreferences.setMockInitialValues({});
    await NotificationService.instance.init();
  });

  testWidgets(
      'Upload failure does not create fake local material; cross-account login shows server truth without stale cache leak',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // Simulasi sisa cache akun lama (MAT-999 lokal palsu) saat Akun A login
    SharedPreferences.setMockInitialValues({
      'token': '1|tokenA',
      'user_id': '10',
      'name': 'Akun A',
      'email': 'akuna@kehutanan.go.id',
      'role': 'user',
      'phonebook_materials_owner_v2': 'uid_999',
      'phonebook_shared_materials_v2': jsonEncode([
        {
          'id': 'MAT-999',
          'title': 'Materi Palsu Akun Lama',
          'category': 'Penyuluhan',
          'type': 'PDF',
        },
      ]),
    });

    await tester.pumpWidget(const MaterialApp(home: MateriPage(hasBottomNav: false)));
    await tester.pumpAndSettle();

    // 1. Sisa cache palsu akun lama tidak boleh tampil; data lama server tampil
    expect(find.text('Materi Palsu Akun Lama'), findsNothing);
    expect(find.text('Materi Lama Server'), findsOneWidget);

    // 2. Akun A coba upload tapi server mengembalikan error 500 -> tidak boleh muncul di daftar!
    fakeServer.failNextUpload = true;
    fakeServer.uploadStatusCode = 500;
    fakeServer.uploadErrorMessage = 'Upload ke storage gagal';

    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();

    // Pilih mode Google Drive agar bisa test form tanpa FilePicker native
    await tester.tap(find.text('Google Drive').last);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Materi Gagal A1');
    await tester.enterText(fields.at(1), 'https://drive.google.com/file/d/fail1/view');
    await tester.enterText(fields.at(2), 'Deskripsi gagal');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Upload & Publikasikan Materi'));
    await tester.tap(find.text('Upload & Publikasikan Materi'));
    await tester.pumpAndSettle();

    expect(find.text('Upload ke storage gagal'), findsOneWidget);
    // Tutup modal yang tetap terbuka agar tidak hilang input user
    await tester.ensureVisible(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Materi Gagal A1'), findsNothing);

    // 3. Akun A upload sukses -> muncul di Akun A
    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Google Drive').last);
    await tester.pumpAndSettle();

    final fieldsOk = find.byType(TextFormField);
    await tester.enterText(fieldsOk.at(0), 'Materi A1 Sukses');
    await tester.enterText(fieldsOk.at(1), 'https://drive.google.com/file/d/a1ok/view');
    await tester.enterText(fieldsOk.at(2), 'Deskripsi materi A1');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Upload & Publikasikan Materi'));
    await tester.tap(find.text('Upload & Publikasikan Materi'));
    await tester.pumpAndSettle();

    expect(find.text('Materi A1 Sukses'), findsOneWidget);

    // 4. Ganti ke Akun B (login baru) -> Materi A1 Sukses muncul di Akun B!
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', '2|tokenB');
    await prefs.setString('user_id', '20');
    await prefs.setString('name', 'Akun B');
    await prefs.setString('email', 'akunb@kehutanan.go.id');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: MateriPage(hasBottomNav: false)));
    await tester.pumpAndSettle();

    expect(find.text('Materi A1 Sukses'), findsOneWidget);
    expect(find.text('Materi Lama Server'), findsOneWidget);

    // 5. Akun B upload materi B1 -> muncul di Akun B
    await tester.tap(find.text('Upload'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Google Drive').last);
    await tester.pumpAndSettle();

    final fieldsB = find.byType(TextFormField);
    await tester.enterText(fieldsB.at(0), 'Materi B1 Sukses');
    await tester.enterText(fieldsB.at(1), 'https://drive.google.com/file/d/b1ok/view');
    await tester.enterText(fieldsB.at(2), 'Deskripsi materi B1');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Upload & Publikasikan Materi'));
    await tester.tap(find.text('Upload & Publikasikan Materi'));
    await tester.pumpAndSettle();

    expect(find.text('Materi B1 Sukses'), findsOneWidget);

    // 6. Akun B buka detail Materi A1 Sukses -> tombol edit & hapus milik Akun A tidak ditampilkan
    await tester.tap(find.text('Materi A1 Sukses'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    // Tutup bottom sheet
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // 7. Akun A login kembali & refresh -> melihat Materi B1 Sukses tanpa duplikasi
    await prefs.setString('token', '1|tokenA');
    await prefs.setString('user_id', '10');
    await prefs.setString('name', 'Akun A');
    await prefs.setString('email', 'akuna@kehutanan.go.id');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: MateriPage(hasBottomNav: false)));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Materi B1 Sukses'), findsOneWidget);
    expect(find.text('Materi A1 Sukses'), findsOneWidget);
    expect(find.text('Materi Lama Server'), findsOneWidget);
  });

  testWidgets(
      'Upload Materi FAB selalu melayang 12-16px di atas BottomNav pada layar pendek & panjang dengan system bottom padding',
      (tester) async {
    Future<void> verifyScreen(Size size, double bottomPadding) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: EdgeInsets.only(bottom: bottomPadding),
            viewPadding: EdgeInsets.only(bottom: bottomPadding),
          ),
          child: MaterialApp(
            home: Scaffold(
              extendBody: true,
              body: const MateriPage(hasBottomNav: true),
              bottomNavigationBar: BottomNav(
                selectedIndex: 3,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fabFinder = find.byType(FloatingActionButton);
      final bottomNavFinder = find.byType(BottomNav);
      expect(fabFinder, findsOneWidget);
      expect(bottomNavFinder, findsOneWidget);

      final fabRect = tester.getRect(fabFinder);
      final bottomNavRect = tester.getRect(bottomNavFinder);
      final double gapAboveBottomNav = bottomNavRect.top - fabRect.bottom;

      expect(gapAboveBottomNav, greaterThanOrEqualTo(12.0));
      expect(gapAboveBottomNav, lessThanOrEqualTo(16.0));
    }

    await verifyScreen(const Size(360, 640), 48.0);
    await verifyScreen(const Size(412, 915), 24.0);
    await verifyScreen(const Size(390, 844), 0.0);
  });
}
