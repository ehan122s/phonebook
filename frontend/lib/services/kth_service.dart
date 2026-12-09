import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../constants/api_constants.dart';
import 'offline_database.dart';

import '../services/token_storage_service.dart';
class KthService {
  const KthService._();

  static const Duration _timeout = Duration(seconds: 25);

  static Future<({String token, String accountKey})> _authContext() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await TokenStorageService.getToken();
    final email = (prefs.getString('email') ?? '').trim().toLowerCase();
    final uid = (prefs.get('user_id') ?? '').toString().trim();
    final accountKey = email.isNotEmpty
        ? email
        : (uid.isNotEmpty ? 'uid_$uid' : 'guest');
    return (token: token, accountKey: accountKey);
  }

  static bool _isOfflineToken(String token) =>
      token.isEmpty ||
      token.startsWith('offline_') ||
      token.startsWith('google_session_');

  static String _extractError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        if (decoded['errors'] is Map && (decoded['errors'] as Map).isNotEmpty) {
          final first = (decoded['errors'] as Map).values.first;
          if (first is List && first.isNotEmpty) return first.first.toString();
          return first.toString();
        }
        final msg = (decoded['message'] ?? '').toString().trim();
        if (msg.isNotEmpty) return msg;
      }
    } catch (_) {}
    return fallback;
  }

  static MediaType _mediaTypeFor(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.pdf')) return MediaType('application', 'pdf');
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    return MediaType('image', 'jpeg');
  }

  static Future<Database?> _tryGetDb() async {
    if (kIsWeb) return null;
    try {
      return await OfflineDatabase.instance.database;
    } catch (_) {
      return null;
    }
  }

  /// Mengambil daftar KTH dari server (primary) atau SQLite per akun saat offline.
  static Future<List<Map<String, dynamic>>> fetchKths({
    String search = '',
  }) async {
    final auth = await _authContext();
    final db = await _tryGetDb();

    if (!_isOfflineToken(auth.token)) {
      try {
        final uri = Uri.parse(ApiConstants.kthsUrl).replace(
          queryParameters: search.trim().isNotEmpty
              ? {'search': search.trim()}
              : null,
        );
        final res = await http
            .get(
              uri,
              headers: {
                'Accept': 'application/json',
                'Authorization': 'Bearer ${auth.token}',
              },
            )
            .timeout(_timeout);

        if (res.statusCode == 200) {
          final body = jsonDecode(res.body);
          final list = (body['data'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

          if (db != null) {
            try {
              // Cache ke SQLite per akun jika bukan query pencarian terfilter
              if (search.trim().isEmpty) {
                await db.delete(
                  'offline_kths',
                  where: "account_key = ? AND sync_status = 'synced'",
                  whereArgs: [auth.accountKey],
                );
                for (final item in list) {
                  await db.insert('offline_kths', {
                    'account_key': auth.accountKey,
                    'server_id': item['id'],
                    'nama_kth': (item['nama_kth'] ?? '').toString(),
                    'payload_json': jsonEncode(item),
                    'sync_status': 'synced',
                    'updated_at': DateTime.now().toIso8601String(),
                  });
                }
              }

              // Gabungkan draf KTH offline yang belum tersinkronkan
              final pendingRows = await db.query(
                'offline_kths',
                where: "account_key = ? AND sync_status != 'synced'",
                whereArgs: [auth.accountKey],
                orderBy: 'updated_at DESC',
              );
              final pendingList = pendingRows.map((row) {
                final map = Map<String, dynamic>.from(
                  jsonDecode((row['payload_json'] ?? '{}').toString()) as Map,
                );
                map['local_id'] = row['id'];
                map['is_offline'] = true;
                return map;
              }).toList();

              return [...pendingList, ...list];
            } catch (_) {}
          }

          return list;
        }
        throw Exception(_extractError(res, 'Gagal memuat data KTH.'));
      } on TimeoutException {
        if (db == null) {
          throw Exception('Koneksi ke server timeout saat memuat data KTH.');
        }
      } on SocketException {
        if (db == null) {
          throw Exception('Tidak ada koneksi internet untuk memuat data KTH.');
        }
      }
    }

    if (db == null) return [];

    final rows = await db.query(
      'offline_kths',
      where: 'account_key = ?',
      whereArgs: [auth.accountKey],
      orderBy: 'updated_at DESC',
    );

    final items = rows.map((row) {
      final map = Map<String, dynamic>.from(
        jsonDecode((row['payload_json'] ?? '{}').toString()) as Map,
      );
      map['local_id'] = row['id'];
      map['is_offline'] = row['sync_status'] != 'synced';
      return map;
    }).toList();

    if (search.trim().isEmpty) return items;
    final q = search.trim().toLowerCase();
    return items.where((e) {
      final nama = (e['nama_kth'] ?? '').toString().toLowerCase();
      final kode = (e['kode_kth'] ?? '').toString().toLowerCase();
      final ketua = (e['ketua'] ?? '').toString().toLowerCase();
      return nama.contains(q) || kode.contains(q) || ketua.contains(q);
    }).toList();
  }

  static Future<Map<String, dynamic>> fetchKthDetail(int id) async {
    final auth = await _authContext();
    final res = await http
        .get(
          Uri.parse(ApiConstants.kthDetailUrl(id)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal memuat detail KTH.'));
    }
    final decoded = jsonDecode(res.body);
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  static Future<Map<String, dynamic>> saveKth(
    Map<String, dynamic> payload, {
    int? id,
    int? localId,
  }) async {
    final auth = await _authContext();
    if (!_isOfflineToken(auth.token)) {
      try {
        final uri = id != null
            ? Uri.parse(ApiConstants.kthDetailUrl(id))
            : Uri.parse(ApiConstants.kthsUrl);
        final headers = {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${auth.token}',
        };
        final res = id != null
            ? await http
                .put(uri, headers: headers, body: jsonEncode(payload))
                .timeout(_timeout)
            : await http
                .post(uri, headers: headers, body: jsonEncode(payload))
                .timeout(_timeout);

        if (res.statusCode == 200 || res.statusCode == 201) {
          final decoded = jsonDecode(res.body);
          return Map<String, dynamic>.from(decoded['data'] as Map);
        }
        throw Exception(_extractError(res, 'Gagal menyimpan data KTH.'));
      } on SocketException {
        if (id != null) {
          throw Exception('Tidak ada koneksi internet untuk mengedit KTH.');
        }
      } on TimeoutException {
        if (id != null) {
          throw Exception('Koneksi timeout saat memperbarui KTH.');
        }
      }
    }

    // Simpan atau perbarui draft offline per akun jika belum ada internet
    final db = await _tryGetDb();
    if (db == null) {
      throw Exception('Tidak dapat menyimpan data KTH tanpa koneksi internet pada perangkat ini.');
    }
    int resolvedLocalId;
    if (localId != null) {
      await db.update(
        'offline_kths',
        {
          'server_id': id,
          'nama_kth': (payload['nama_kth'] ?? 'KTH Baru').toString(),
          'payload_json': jsonEncode(payload),
          'sync_status': 'pending',
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ? AND account_key = ?',
        whereArgs: [localId, auth.accountKey],
      );
      resolvedLocalId = localId;
    } else {
      resolvedLocalId = await db.insert('offline_kths', {
        'account_key': auth.accountKey,
        'server_id': id,
        'nama_kth': (payload['nama_kth'] ?? 'KTH Baru').toString(),
        'payload_json': jsonEncode(payload),
        'sync_status': 'pending',
        'updated_at': DateTime.now().toIso8601String(),
      });
    }

    return {
      ...payload,
      'local_id': resolvedLocalId,
      'is_offline': true,
      'legalitas_documents_count': 0,
    };
  }

  static Future<void> deleteKth(dynamic id, {int? localId}) async {
    final auth = await _authContext();
    final db = await _tryGetDb();
    if (localId != null && db != null) {
      await db.delete(
        'offline_kths',
        where: 'id = ? AND account_key = ?',
        whereArgs: [localId, auth.accountKey],
      );
      if (id == null) return;
    }

    final res = await http
        .delete(
          Uri.parse(ApiConstants.kthDetailUrl(id)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal menghapus data KTH.'));
    }

    if (db != null) {
      await db.delete(
        'offline_kths',
        where: 'server_id = ? AND account_key = ?',
        whereArgs: [id, auth.accountKey],
      );
    }
  }

  // ==================== LEGALITAS DOKUMEN KTH ====================

  static Future<List<Map<String, dynamic>>> fetchLegalitasDocuments(
    int kthId,
  ) async {
    final auth = await _authContext();
    final res = await http
        .get(
          Uri.parse(ApiConstants.kthLegalitasUrl(kthId)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal memuat dokumen legalitas.'));
    }

    final decoded = jsonDecode(res.body);
    return (decoded['data'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<Map<String, dynamic>> uploadLegalitas({
    required int kthId,
    required Map<String, String> fields,
    required Uint8List fileBytes,
    required String filename,
    int pageCount = 1,
  }) async {
    final auth = await _authContext();
    if (!_isOfflineToken(auth.token)) {
      try {
        final req = http.MultipartRequest(
          'POST',
          Uri.parse(ApiConstants.kthLegalitasUrl(kthId)),
        );
        req.headers['Accept'] = 'application/json';
        req.headers['Authorization'] = 'Bearer ${auth.token}';
        req.fields.addAll(fields);
        req.fields['page_count'] = pageCount.toString();
        req.files.add(
          http.MultipartFile.fromBytes(
            'file',
            fileBytes,
            filename: filename,
            contentType: _mediaTypeFor(filename),
          ),
        );

        final streamed = await req.send().timeout(const Duration(seconds: 45));
        final res = await http.Response.fromStream(streamed);
        if (res.statusCode == 200 || res.statusCode == 201) {
          final decoded = jsonDecode(res.body);
          return Map<String, dynamic>.from(decoded['data'] as Map);
        }
        throw Exception(
          _extractError(res, 'Gagal mengunggah dokumen legalitas.'),
        );
      } on SocketException {
        // Antrekan upload offline jika tidak ada internet
      } on TimeoutException {
        // Antrekan upload offline jika koneksi timeout
      }
    }

    // Simpan sementara ke file lokal + antrean SQLite agar bisa disinkronkan saat online
    String? savedPath;
    if (!kIsWeb) {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/kth_${kthId}_legalitas_queue');
      if (!folder.existsSync()) folder.createSync(recursive: true);
      final file = File(
        '${folder.path}/${DateTime.now().millisecondsSinceEpoch}_$filename',
      );
      await file.writeAsBytes(fileBytes, flush: true);
      savedPath = file.path;
    }

    final db = await _tryGetDb();
    if (db == null) {
      throw Exception('Gagal mengunggah dokumen legalitas. Periksa koneksi internet Anda.');
    }
    final queueId = await db.insert('offline_kth_legalitas', {
      'account_key': auth.accountKey,
      'kth_id': kthId,
      'nama_dokumen': fields['nama_dokumen'] ?? 'Dokumen Legalitas',
      'jenis_legalitas': fields['jenis_legalitas'] ?? 'Lainnya',
      'metadata_json': jsonEncode(fields),
      'local_file_path': savedPath,
      'filename': filename,
      'page_count': pageCount,
      'sync_status': 'pending',
      'created_at': DateTime.now().toIso8601String(),
    });

    return {
      'local_queue_id': queueId,
      'kth_id': kthId,
      'nama_dokumen': fields['nama_dokumen'] ?? 'Dokumen Legalitas',
      'jenis_legalitas': fields['jenis_legalitas'] ?? 'Lainnya',
      'is_offline': true,
    };
  }

  static Future<Map<String, dynamic>> updateLegalitasMetadata(
    int docId,
    Map<String, dynamic> fields,
  ) async {
    final auth = await _authContext();
    final res = await http
        .put(
          Uri.parse(ApiConstants.kthLegalitasDetailUrl(docId)),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
          body: jsonEncode(fields),
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(
        _extractError(res, 'Gagal memperbarui informasi dokumen legalitas.'),
      );
    }

    final decoded = jsonDecode(res.body);
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  static Future<Map<String, dynamic>> replaceLegalitasFile({
    required int docId,
    required Uint8List fileBytes,
    required String filename,
    int pageCount = 1,
  }) async {
    final auth = await _authContext();
    final req = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConstants.kthLegalitasReplaceFileUrl(docId)),
    );
    req.headers['Accept'] = 'application/json';
    req.headers['Authorization'] = 'Bearer ${auth.token}';
    req.fields['page_count'] = pageCount.toString();
    req.files.add(
      http.MultipartFile.fromBytes(
        'file',
        fileBytes,
        filename: filename,
        contentType: _mediaTypeFor(filename),
      ),
    );

    final streamed = await req.send().timeout(const Duration(seconds: 45));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal mengganti berkas legalitas.'));
    }

    final decoded = jsonDecode(res.body);
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  static Future<({Uint8List bytes, String contentType})> downloadLegalitasBytes(
    int docId,
  ) async {
    final auth = await _authContext();
    final res = await http
        .get(
          Uri.parse(ApiConstants.kthLegalitasDownloadUrl(docId)),
          headers: {'Authorization': 'Bearer ${auth.token}'},
        )
        .timeout(const Duration(seconds: 45));

    if (res.statusCode != 200) {
      throw Exception('Gagal mengunduh berkas dokumen legalitas.');
    }

    return (
      bytes: res.bodyBytes,
      contentType: res.headers['content-type'] ?? 'application/octet-stream',
    );
  }

  static Future<void> deleteLegalitas(int docId) async {
    final auth = await _authContext();
    final res = await http
        .delete(
          Uri.parse(ApiConstants.kthLegalitasDetailUrl(docId)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal menghapus dokumen legalitas.'));
    }
  }

  /// Sinkronkan data KTH dan antrean upload legalitas offline milik akun aktif.
  static Future<int> syncPendingForCurrentUser() async {
    final auth = await _authContext();
    if (_isOfflineToken(auth.token)) return 0;

    final db = await _tryGetDb();
    if (db == null) return 0;
    int syncedCount = 0;

    // 1. Sinkronkan KTH baru yang dibuat saat offline
    final pendingKths = await db.query(
      'offline_kths',
      where: "account_key = ? AND sync_status = 'pending' AND server_id IS NULL",
      whereArgs: [auth.accountKey],
    );

    for (final row in pendingKths) {
      try {
        final payload = Map<String, dynamic>.from(
          jsonDecode((row['payload_json'] ?? '{}').toString()) as Map,
        );
        final res = await http
            .post(
              Uri.parse(ApiConstants.kthsUrl),
              headers: {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${auth.token}',
              },
              body: jsonEncode(payload),
            )
            .timeout(_timeout);
        if (res.statusCode == 200 || res.statusCode == 201) {
          final decoded = jsonDecode(res.body);
          final serverId = decoded['data']?['id'];
          await db.update(
            'offline_kths',
            {'sync_status': 'synced', 'server_id': serverId},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          syncedCount++;
        }
      } catch (_) {}
    }

    // 2. Sinkronkan antrean upload dokumen legalitas offline
    final pendingDocs = await db.query(
      'offline_kth_legalitas',
      where: "account_key = ? AND sync_status = 'pending'",
      whereArgs: [auth.accountKey],
    );

    for (final doc in pendingDocs) {
      try {
        if (kIsWeb) continue;
        final kthId = doc['kth_id'] as int;
        final filePath = (doc['local_file_path'] ?? '').toString();
        if (filePath.isEmpty || !File(filePath).existsSync()) {
          await db.update(
            'offline_kth_legalitas',
            {'sync_status': 'error'},
            where: 'local_id = ?',
            whereArgs: [doc['local_id']],
          );
          continue;
        }
        final bytes = await File(filePath).readAsBytes();
        final metaRaw = jsonDecode((doc['metadata_json'] ?? '{}').toString()) as Map;
        final fields = metaRaw.map((k, v) => MapEntry(k.toString(), v.toString()));

        final req = http.MultipartRequest(
          'POST',
          Uri.parse(ApiConstants.kthLegalitasUrl(kthId)),
        );
        req.headers['Accept'] = 'application/json';
        req.headers['Authorization'] = 'Bearer ${auth.token}';
        req.fields.addAll(fields);
        req.fields['page_count'] = (doc['page_count'] ?? 1).toString();
        final fname = (doc['filename'] ?? 'legalitas.pdf').toString();
        req.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: fname,
            contentType: _mediaTypeFor(fname),
          ),
        );

        final streamed = await req.send().timeout(const Duration(seconds: 45));
        final res = await http.Response.fromStream(streamed);
        if (res.statusCode == 200 || res.statusCode == 201) {
          await db.delete(
            'offline_kth_legalitas',
            where: 'id = ?',
            whereArgs: [doc['id']],
          );
          try {
            File(filePath).deleteSync();
          } catch (_) {}
          syncedCount++;
        }
      } catch (_) {}
    }

    return syncedCount;
  }

  static Future<int> getPendingOfflineCount() async {
    final auth = await _authContext();
    final db = await _tryGetDb();
    if (db == null) return 0;
    final r1 = Sqflite.firstIntValue(
          await db.rawQuery(
            "SELECT COUNT(*) FROM offline_kths WHERE account_key = ? AND sync_status = 'pending'",
            [auth.accountKey],
          ),
        ) ??
        0;
    final r2 = Sqflite.firstIntValue(
          await db.rawQuery(
            "SELECT COUNT(*) FROM offline_kth_legalitas WHERE account_key = ? AND sync_status = 'pending'",
            [auth.accountKey],
          ),
        ) ??
        0;
    return r1 + r2;
  }

  // ==================== ANGGOTA KTH ====================

  static Future<List<Map<String, dynamic>>> fetchMembers(
    int kthId, {
    String search = '',
    bool activeOnly = false,
  }) async {
    final auth = await _authContext();
    final qp = <String, String>{};
    if (search.trim().isNotEmpty) qp['search'] = search.trim();
    if (activeOnly) qp['active_only'] = '1';

    final uri = Uri.parse(ApiConstants.kthMembersUrl(kthId)).replace(
      queryParameters: qp.isNotEmpty ? qp : null,
    );
    final res = await http
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal memuat daftar anggota KTH.'));
    }
    final decoded = jsonDecode(res.body);
    return (decoded['data'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<Map<String, dynamic>> saveMember(
    int kthId,
    Map<String, dynamic> payload, {
    int? memberId,
  }) async {
    final auth = await _authContext();
    final uri = memberId != null
        ? Uri.parse(ApiConstants.kthMemberDetailUrl(memberId))
        : Uri.parse(ApiConstants.kthMembersUrl(kthId));
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${auth.token}',
    };
    final res = memberId != null
        ? await http.put(uri, headers: headers, body: jsonEncode(payload)).timeout(_timeout)
        : await http.post(uri, headers: headers, body: jsonEncode(payload)).timeout(_timeout);

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw Exception(_extractError(res, 'Gagal menyimpan data anggota KTH.'));
    }
    final decoded = jsonDecode(res.body);
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  static Future<void> deleteMember(int memberId) async {
    final auth = await _authContext();
    final res = await http
        .delete(
          Uri.parse(ApiConstants.kthMemberDetailUrl(memberId)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal menghapus anggota KTH.'));
    }
  }

  // ==================== ABSENSI ANGGOTA KTH ====================

  static Future<List<Map<String, dynamic>>> fetchAttendances(
    int kthId, {
    String search = '',
    String tanggal = '',
  }) async {
    final auth = await _authContext();
    final qp = <String, String>{};
    if (search.trim().isNotEmpty) qp['search'] = search.trim();
    if (tanggal.trim().isNotEmpty) qp['tanggal'] = tanggal.trim();

    final uri = Uri.parse(ApiConstants.kthAttendancesUrl(kthId)).replace(
      queryParameters: qp.isNotEmpty ? qp : null,
    );
    final res = await http
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal memuat riwayat absensi KTH.'));
    }
    final decoded = jsonDecode(res.body);
    return (decoded['data'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<Map<String, dynamic>> fetchAttendanceDetail(int attendanceId) async {
    final auth = await _authContext();
    final res = await http
        .get(
          Uri.parse(ApiConstants.kthAttendanceDetailUrl(attendanceId)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);

    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal memuat detail absensi.'));
    }
    final decoded = jsonDecode(res.body);
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  static Future<Map<String, dynamic>> saveAttendance(
    int kthId,
    Map<String, dynamic> payload, {
    int? attendanceId,
  }) async {
    final auth = await _authContext();
    final uri = attendanceId != null
        ? Uri.parse(ApiConstants.kthAttendanceDetailUrl(attendanceId))
        : Uri.parse(ApiConstants.kthAttendancesUrl(kthId));
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${auth.token}',
    };
    final res = attendanceId != null
        ? await http.put(uri, headers: headers, body: jsonEncode(payload)).timeout(_timeout)
        : await http.post(uri, headers: headers, body: jsonEncode(payload)).timeout(_timeout);

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw Exception(_extractError(res, 'Gagal menyimpan absensi kegiatan KTH.'));
    }
    final decoded = jsonDecode(res.body);
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  static Future<void> deleteAttendance(int attendanceId) async {
    final auth = await _authContext();
    final res = await http
        .delete(
          Uri.parse(ApiConstants.kthAttendanceDetailUrl(attendanceId)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${auth.token}',
          },
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Gagal menghapus riwayat absensi.'));
    }
  }
}
