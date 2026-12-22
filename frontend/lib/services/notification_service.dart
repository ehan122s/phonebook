import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../constants/api_constants.dart';
import '../constants/jadwal_constants.dart';
import 'connectivity_service.dart';
import 'jadwal_service.dart';
import 'whatsapp_reminder_service.dart';

import '../services/token_storage_service.dart';
/// Service terpusat untuk:
/// 1. Mengelola daftar Notifikasi aplikasi (Laporan baru, Jadwal baru, Reminder jadwal, Materi, Sinkronisasi).
/// 2. Menyimpan status Belum Dibaca / Sudah Dibaca secara persisten (SharedPreferences + API Backend)
///    serta fitur Tandai Semua Sudah Dibaca (`markAllAsRead`).
/// 3. Menghapus notifikasi satu per satu (`deleteNotification`) dan hapus semua (`deleteAllNotifications`)
///    secara persisten (SharedPreferences + API Backend) tanpa menghapus data Laporan/Jadwal asli.
/// 4. Menjadwalkan Reminder Jadwal otomatis menggunakan timezone Asia/Jakarta (WIB / UTC+7).
class NotificationService extends ChangeNotifier with WidgetsBindingObserver {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const MethodChannel _nativeChannel =
      MethodChannel('com.cdkv.phonebook/notifications');

  static const String _storagePrefix = 'phonebook_notifications_v2';
  static const String _deletedIdsPrefix = 'phonebook_deleted_notif_ids_v2';
  static const String _readIdsPrefix = 'phonebook_read_notif_ids_v2';
  static const String _clearedAtPrefix = 'phonebook_notif_cleared_at_v2';
  static const String _triggeredRemindersKey =
      'phonebook_triggered_reminders_v3';
  static const String _jadwalStorageKey = 'phonebook_jadwal_items_v1';

  /// Global key agar banner/snackbar reminder tetap dapat muncul meskipun pengguna berpindah halaman
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  final List<Map<String, dynamic>> _notifications = [];
  final Set<String> _deletedNotificationIds = {};
  final Set<String> _readNotificationIds = {};
  final Set<String> _triggeredReminderSignatures = {};
  final Map<String, Timer> _exactReminderTimers = {};
  final Map<String, String> _scheduledSignaturesById = {};

  Timer? _periodicCheckTimer;
  RealtimeChannel? _realtimeChannel;
  bool _initialized = false;
  DateTime? _lastClearedAt;

  List<Map<String, dynamic>> get notifications =>
      List.unmodifiable(_notifications);

  int get totalCount => _notifications.length;

  int get unreadCount =>
      _notifications.where((n) => n['isRead'] != true).length;

  /// Inisialisasi NotificationService saat aplikasi dimulai
  Future<void> init() async {
    if (_initialized) {
      await loadNotifications();
      await syncScheduledRemindersFromStorage();
      return;
    }
    _initialized = true;

    WidgetsBinding.instance.addObserver(this);

    await _loadTriggeredSignatures();
    await loadNotifications();
    await _subscribeRealtimeNotifications();
    await requestAndroidPermission();
    await syncScheduledRemindersFromStorage();

    _periodicCheckTimer?.cancel();
    _periodicCheckTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => checkDueRemindersNow(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkDueRemindersNow();
    }
  }

  Future<String> _getUserScopeKey() async {
    final prefs = await SharedPreferences.getInstance();
    final email = (prefs.getString('email') ?? '').trim().toLowerCase();
    final userId = (prefs.getString('user_id') ?? '').trim();
    if (email.isNotEmpty) return email.replaceAll(RegExp(r'[^a-z0-9]'), '_');
    if (userId.isNotEmpty) return 'uid_$userId';
    return 'default_user';
  }

  /// Meminta permission notifikasi pada Android 13+ (POST_NOTIFICATIONS)
  Future<void> requestAndroidPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod('requestPermission');
    } catch (_) {}
  }

  /// Menampilkan notifikasi sistem Android (status bar / heads-up notification)
  Future<void> showSystemNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod('showNotification', {
        'id': id,
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  // ===========================================================================
  // MANAJEMEN DATA NOTIFIKASI (LOAD, ADD, READ, DELETE ONE, DELETE ALL)
  // ===========================================================================

  Future<void> loadNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final scope = await _getUserScopeKey();

    final deletedRaw = prefs.getStringList('${_deletedIdsPrefix}_$scope') ?? [];
    _deletedNotificationIds
      ..clear()
      ..addAll(deletedRaw);

    final readRaw = prefs.getStringList('${_readIdsPrefix}_$scope') ?? [];
    _readNotificationIds
      ..clear()
      ..addAll(readRaw);

    final clearedAtRaw = prefs.getString('${_clearedAtPrefix}_$scope');
    _lastClearedAt =
        clearedAtRaw != null ? DateTime.tryParse(clearedAtRaw) : null;

    final rawList = prefs.getString('${_storagePrefix}_$scope');
    final List<Map<String, dynamic>> loaded = [];

    if (rawList != null && rawList.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(rawList);
        for (final item in decoded) {
          final map = _normalizeNotification(Map<String, dynamic>.from(item));
          final id = map['id'].toString();
          final refId = (map['referenceId'] ?? '').toString();
          if (!_deletedNotificationIds.contains(id) &&
              (refId.isEmpty || !_deletedNotificationIds.contains(refId))) {
            if (_readNotificationIds.contains(id) ||
                (refId.isNotEmpty && _readNotificationIds.contains(refId))) {
              map['isRead'] = true;
            }
            if (map['isRead'] == true) {
              _readNotificationIds.add(id);
              if (refId.isNotEmpty) _readNotificationIds.add(refId);
            }
            loaded.add(map);
          }
        }
      } catch (_) {}
    }

    // Sinkronisasi dari server jika online & memiliki token valid
    final token = await TokenStorageService.getToken();
    final isOnline = await ConnectivityService.instance.isOnline();
    final isValidServerToken = token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_');

    if (isValidServerToken && isOnline) {
      try {
        final response = await http.get(
          Uri.parse(ApiConstants.notificationsUrl),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body);
          if (body['data'] is List) {
            for (final srv in body['data']) {
              final map = _normalizeNotification(Map<String, dynamic>.from(srv));
              final id = map['id'].toString();
              final refId = (map['referenceId'] ?? '').toString();
              final srvIdStr = (map['serverId'] ?? '').toString();

              if (_deletedNotificationIds.contains(id) ||
                  (refId.isNotEmpty &&
                      _deletedNotificationIds.contains(refId)) ||
                  (srvIdStr.isNotEmpty &&
                      _deletedNotificationIds.contains(srvIdStr))) {
                continue;
              }

              if (_lastClearedAt != null) {
                final createdAt = DateTime.tryParse(
                  (map['createdAt'] ?? '').toString(),
                );
                if (createdAt != null &&
                    !createdAt.isAfter(_lastClearedAt!)) {
                  continue;
                }
              }

              if (_readNotificationIds.contains(id) ||
                  (refId.isNotEmpty && _readNotificationIds.contains(refId)) ||
                  (srvIdStr.isNotEmpty &&
                      _readNotificationIds.contains(srvIdStr))) {
                map['isRead'] = true;
              }
              if (map['isRead'] == true) {
                _readNotificationIds.add(id);
                if (refId.isNotEmpty) _readNotificationIds.add(refId);
                if (srvIdStr.isNotEmpty) _readNotificationIds.add(srvIdStr);
              }

              final existingIdx = loaded.indexWhere(
                (e) =>
                    e['id'].toString() == id ||
                    (refId.isNotEmpty &&
                        e['referenceId']?.toString() == refId),
              );
              if (existingIdx >= 0) {
                final wasRead = loaded[existingIdx]['isRead'] == true ||
                    map['isRead'] == true;
                loaded[existingIdx] = {
                  ...loaded[existingIdx],
                  ...map,
                  'isRead': wasRead,
                };
              } else {
                loaded.add(map);
              }
            }
          }
        }
      } catch (_) {}
    }

    loaded.sort((a, b) {
      final dateA = DateTime.tryParse((a['createdAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final dateB = DateTime.tryParse((b['createdAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return dateB.compareTo(dateA);
    });

    _notifications
      ..clear()
      ..addAll(loaded);

    await _saveLocalNotifications();
    notifyListeners();
  }

  Map<String, dynamic> _normalizeNotification(Map<String, dynamic> raw) {
    final nowWib = DateTime.now();
    final id = (raw['id'] ??
            raw['reference_id'] ??
            'notif_${nowWib.millisecondsSinceEpoch}')
        .toString();
    final type = (raw['type'] ?? raw['tipe'] ?? 'umum').toString();
    final title = (raw['title'] ?? raw['judul'] ?? 'Notifikasi').toString();
    final message = (raw['message'] ?? raw['pesan'] ?? '').toString();
    final referenceId =
        (raw['referenceId'] ?? raw['reference_id'] ?? id).toString();
    final createdAt = (raw['createdAt'] ??
            raw['created_at'] ??
            nowWib.toIso8601String())
        .toString();
    final isRead = raw['isRead'] == true ||
        raw['is_read'] == true ||
        _readNotificationIds.contains(id) ||
        _readNotificationIds.contains(referenceId);

    Map<String, dynamic> metadata = {};
    if (raw['metadata'] is Map) {
      metadata = Map<String, dynamic>.from(raw['metadata']);
    } else if (raw['metadata'] is String &&
        raw['metadata'].toString().trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw['metadata'].toString());
        if (decoded is Map) {
          metadata = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    return {
      'id': id,
      'serverId': raw['serverId'] ?? (raw['id'] is int ? raw['id'] : null),
      'type': type,
      'title': title,
      'message': message,
      'referenceId': referenceId,
      'createdAt': createdAt,
      'isRead': isRead,
      'metadata': metadata,
    };
  }

  Future<void> _saveLocalNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final scope = await _getUserScopeKey();
    await prefs.setString(
      '${_storagePrefix}_$scope',
      jsonEncode(_notifications),
    );
    await prefs.setStringList(
      '${_deletedIdsPrefix}_$scope',
      _deletedNotificationIds.toList(),
    );
    await prefs.setStringList(
      '${_readIdsPrefix}_$scope',
      _readNotificationIds.toList(),
    );
  }

  /// Menambahkan notifikasi baru ke penyimpanan lokal & backend API
  Future<Map<String, dynamic>> addNotification({
    required String type,
    required String title,
    required String message,
    String? referenceId,
    Map<String, dynamic>? metadata,
    bool triggerSystemNotification = false,
  }) async {
    final now = DateTime.now();
    final id = referenceId ?? 'notif_${now.microsecondsSinceEpoch}';

    _deletedNotificationIds.remove(id);
    _readNotificationIds.remove(id);

    final newItem = _normalizeNotification({
      'id': id,
      'type': type,
      'title': title,
      'message': message,
      'referenceId': id,
      'createdAt': now.toIso8601String(),
      'isRead': false,
      'metadata': metadata ?? <String, dynamic>{},
    });
    newItem['isRead'] = false;

    _notifications.removeWhere(
      (e) =>
          e['id'].toString() == id ||
          (referenceId != null && e['referenceId']?.toString() == referenceId),
    );
    _notifications.insert(0, newItem);

    await _saveLocalNotifications();
    notifyListeners();

    if (triggerSystemNotification) {
      await showSystemNotification(
        id: id.hashCode.abs() % 100000,
        title: title,
        body: message,
      );
    }

    // Kirim ke backend jika online
    final token = await TokenStorageService.getToken();
    final isOnline = await ConnectivityService.instance.isOnline();
    final isValidServerToken = token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_');

    if (isValidServerToken && isOnline) {
      try {
        final response = await http
            .post(
              Uri.parse(ApiConstants.notificationsUrl),
              headers: {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({
                'type': type,
                'title': title,
                'message': message,
                'reference_id': id,
                'metadata': metadata ?? {},
                'is_read': false,
              }),
            )
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200 || response.statusCode == 201) {
          final body = jsonDecode(response.body);
          final serverId = body['data']?['id'];
          if (serverId != null) {
            final idx = _notifications.indexWhere((e) => e['id'] == id);
            if (idx >= 0) {
              _notifications[idx]['serverId'] = serverId;
              await _saveLocalNotifications();
            }
          }
        }
      } catch (_) {}
    }

    return newItem;
  }

  /// Helper ketika pengguna membuat laporan baru
  Future<void> addReportCreatedNotification({
    required String title,
    required String jenisLaporan,
    required String location,
    required String status,
    dynamic reportId,
  }) async {
    final now = DateTime.now();
    final statusLabel =
        status.toLowerCase() == 'draft' ? 'Draft Disimpan' : 'Berhasil Dikirim';
    final ref = reportId != null
        ? 'report_${reportId}_${now.millisecondsSinceEpoch}'
        : 'report_${now.millisecondsSinceEpoch}';

    await addNotification(
      type: 'laporan',
      title: 'Laporan Baru ($statusLabel)',
      message:
          '$jenisLaporan "$title" di $location telah tercatat pada ${JadwalDateUtils.formatTanggal(now)}.',
      referenceId: ref,
      metadata: {
        'reportId': reportId?.toString(),
        'report_id': reportId?.toString(),
        'judul': title,
        'jenis': jenisLaporan,
        'lokasi': location,
        'status': status,
      },
      triggerSystemNotification: true,
    );
  }

  /// Helper ketika pengguna mengunggah materi edukasi baru
  Future<void> addMaterialCreatedNotification({
    required String title,
    required String category,
    required String fileType,
    dynamic materialId,
  }) async {
    final now = DateTime.now();
    final ref = materialId != null
        ? 'material_${materialId}_${now.millisecondsSinceEpoch}'
        : 'material_${now.millisecondsSinceEpoch}';

    await addNotification(
      type: 'materi',
      title: 'Materi Baru: $title',
      message:
          'Materi edukasi "$title" ($fileType • Kategori $category) telah dipublikasikan.',
      referenceId: ref,
      metadata: {
        'materialId': materialId?.toString(),
        'material_id': materialId?.toString(),
        'title': title,
        'category': category,
        'file_type': fileType,
      },
      triggerSystemNotification: false,
    );
  }

  /// Helper ketika pengguna membuat jadwal baru
  Future<void> addScheduleCreatedNotification(Map<String, dynamic> item) async {
    final now = DateTime.now();
    final judul = (item['judul'] ?? item['title'] ?? 'Kegiatan').toString();
    final tanggalIso = (item['tanggalIso'] ?? '').toString();
    final tanggalFormatted =
        JadwalDateUtils.formatTanggal(JadwalDateUtils.parseIsoDate(tanggalIso));
    final waktu = (item['waktu'] ?? item['time'] ?? '08:00').toString();
    final lokasi = (item['lokasi'] ?? item['location'] ?? '-').toString();
    final reminderMinutes =
        int.tryParse((item['reminderMinutes'] ?? 10).toString()) ?? 10;
    final reminderClock =
        JadwalDateUtils.calculateReminderTimeStr(waktu, reminderMinutes);

    final ref =
        'schedule_created_${item['id']}_${now.millisecondsSinceEpoch}';

    await addNotification(
      type: 'jadwal',
      title: 'Jadwal Baru: $judul',
      message:
          'Dijadwalkan pada $tanggalFormatted pukul $waktu WIB di $lokasi. Pengingat otomatis akan muncul $reminderMinutes menit sebelumnya (pukul $reminderClock WIB).',
      referenceId: ref,
      metadata: {
        'scheduleId': item['id']?.toString(),
        'schedule_id': item['id']?.toString(),
        'judul': judul,
        'tanggalIso': tanggalIso,
        'waktu': waktu,
        'reminderMinutes': reminderMinutes,
        'reminderTime': reminderClock,
        'lokasi': lokasi,
      },
      triggerSystemNotification: false,
    );
  }

  /// Menandai satu notifikasi sudah dibaca secara persisten
  Future<void> markAsRead(String id) async {
    final index =
        _notifications.indexWhere((e) => e['id'].toString() == id.toString());
    if (index < 0) return;

    _notifications[index]['isRead'] = true;
    _readNotificationIds.add(id.toString());
    final refId = _notifications[index]['referenceId']?.toString();
    if (refId != null && refId.isNotEmpty) {
      _readNotificationIds.add(refId);
    }
    final srvId = _notifications[index]['serverId']?.toString();
    if (srvId != null && srvId.isNotEmpty) {
      _readNotificationIds.add(srvId);
    }

    await _saveLocalNotifications();
    notifyListeners();

    final serverTarget =
        _notifications[index]['serverId'] ?? _notifications[index]['referenceId'] ?? id;
    final token = await TokenStorageService.getToken();
    final isOnline = await ConnectivityService.instance.isOnline();
    if (token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_') &&
        isOnline) {
      try {
        await http.patch(
          Uri.parse('${ApiConstants.notificationsUrl}/$serverTarget/read'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  /// Menandai seluruh notifikasi sudah dibaca secara persisten
  Future<void> markAllAsRead() async {
    for (final item in _notifications) {
      item['isRead'] = true;
      final id = item['id']?.toString();
      final refId = item['referenceId']?.toString();
      final srvId = item['serverId']?.toString();
      if (id != null && id.isNotEmpty) _readNotificationIds.add(id);
      if (refId != null && refId.isNotEmpty) _readNotificationIds.add(refId);
      if (srvId != null && srvId.isNotEmpty) _readNotificationIds.add(srvId);
    }
    await _saveLocalNotifications();
    notifyListeners();

    final token = await TokenStorageService.getToken();
    final isOnline = await ConnectivityService.instance.isOnline();
    if (token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_') &&
        isOnline) {
      try {
        await http.patch(
          Uri.parse('${ApiConstants.notificationsUrl}/read-all'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
  }

  /// B. Fitur Hapus Notifikasi Satu per Satu
  Future<void> deleteNotification(String id) async {
    final index =
        _notifications.indexWhere((e) => e['id'].toString() == id.toString());
    Map<String, dynamic>? removed;
    if (index >= 0) {
      removed = _notifications.removeAt(index);
    }

    _deletedNotificationIds.add(id.toString());
    if (removed != null) {
      if (removed['referenceId'] != null) {
        _deletedNotificationIds.add(removed['referenceId'].toString());
      }
      if (removed['serverId'] != null) {
        _deletedNotificationIds.add(removed['serverId'].toString());
      }
    }

    await _saveLocalNotifications();
    notifyListeners();

    final serverTarget = removed?['serverId'] ?? removed?['referenceId'] ?? id;
    final token = await TokenStorageService.getToken();
    final isOnline = await ConnectivityService.instance.isOnline();
    final isValidServerToken = token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_');

    if (isValidServerToken && isOnline) {
      try {
        await http.delete(
          Uri.parse(ApiConstants.notificationDetailUrl(serverTarget)),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  /// A. Fitur Hapus Semua Notifikasi
  Future<void> deleteAllNotifications() async {
    for (final item in _notifications) {
      _deletedNotificationIds.add(item['id'].toString());
      if (item['referenceId'] != null) {
        _deletedNotificationIds.add(item['referenceId'].toString());
      }
      if (item['serverId'] != null) {
        _deletedNotificationIds.add(item['serverId'].toString());
      }
    }

    _notifications.clear();
    _lastClearedAt = DateTime.now();

    final prefs = await SharedPreferences.getInstance();
    final scope = await _getUserScopeKey();
    await prefs.setString(
      '${_clearedAtPrefix}_$scope',
      _lastClearedAt!.toIso8601String(),
    );
    await _saveLocalNotifications();
    notifyListeners();

    final token = await TokenStorageService.getToken();
    final isOnline = await ConnectivityService.instance.isOnline();
    final isValidServerToken = token.isNotEmpty &&
        !token.startsWith('offline_') &&
        !token.startsWith('google_session_');

    if (isValidServerToken && isOnline) {
      try {
        await http.delete(
          Uri.parse(ApiConstants.clearAllNotificationsUrl),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  // ===========================================================================
  // PENJADWALAN REMINDER OTOMATIS (TIMEZONE LOKAL PERANGKAT / ASIA/JAKARTA)
  // ===========================================================================

  /// Membersihkan seluruh cache notifikasi & timer pengingat saat logout/ganti akun
  Future<void> resetForAccountSwitch() async {
    for (final timer in _exactReminderTimers.values) {
      timer.cancel();
    }
    _exactReminderTimers.clear();
    _scheduledSignaturesById.clear();
    _notifications.clear();
    _deletedNotificationIds.clear();
    _readNotificationIds.clear();
    _triggeredReminderSignatures.clear();
    _lastClearedAt = null;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _nativeChannel.invokeMethod('cancelAllReminders');
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<String> _getTriggeredRemindersStorageKey() async {
    final scope = await _getUserScopeKey();
    return '${_triggeredRemindersKey}_$scope';
  }

  Future<void> _loadTriggeredSignatures() async {
    final prefs = await SharedPreferences.getInstance();
    final scopedKey = await _getTriggeredRemindersStorageKey();
    final list = prefs.getStringList(scopedKey) ?? [];
    _triggeredReminderSignatures
      ..clear()
      ..addAll(list);
  }

  Future<void> _saveTriggeredSignatures() async {
    final prefs = await SharedPreferences.getInstance();
    final scopedKey = await _getTriggeredRemindersStorageKey();
    await prefs.setStringList(
      scopedKey,
      _triggeredReminderSignatures.toList(),
    );
  }

  String buildReminderSignature(Map<String, dynamic> item) {
    final id = (item['id'] ?? '').toString();
    final tanggalIso = (item['tanggalIso'] ?? '').toString();
    final waktu = (item['waktu'] ?? item['time'] ?? '08:00').toString();
    final reminderMinutes =
        int.tryParse((item['reminderMinutes'] ?? 10).toString()) ?? 10;
    return '${id}_${tanggalIso}_${waktu}_$reminderMinutes';
  }

  bool isReminderTriggered(Map<String, dynamic> item) {
    if (item['reminderTriggered'] == true) return true;
    final sig = buildReminderSignature(item);
    return _triggeredReminderSignatures.contains(sig);
  }

  Future<void> syncScheduledRemindersFromStorage() async {
    final items = await JadwalService.getLocalCachedSchedules();
    if (items.isEmpty) return;

    try {
      await rescheduleAllFromList(items);
    } catch (_) {}
  }

  Future<void> rescheduleAllFromList(List<Map<String, dynamic>> items) async {
    final activeIds = <String>{};

    for (final item in items) {
      final id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;
      activeIds.add(id);

      if (item['isCompleted'] == true || item['reminderEnabled'] == false) {
        await cancelReminderForScheduleId(id, removeTriggeredHistory: false);
      } else {
        final sig = buildReminderSignature(item);
        if (_scheduledSignaturesById[id] == sig &&
            (_exactReminderTimers[id]?.isActive ?? false)) {
          continue;
        }
        await scheduleReminderForItem(item);
      }
    }

    final removedIds = _exactReminderTimers.keys
        .where((k) => !activeIds.contains(k))
        .toList();
    for (final remId in removedIds) {
      _exactReminderTimers[remId]?.cancel();
      _exactReminderTimers.remove(remId);
      _scheduledSignaturesById.remove(remId);
    }
  }

  Future<void> scheduleReminderForItem(Map<String, dynamic> item) async {
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) return;

    _exactReminderTimers[id]?.cancel();
    _exactReminderTimers.remove(id);
    _scheduledSignaturesById.remove(id);

    if (item['isCompleted'] == true || item['reminderEnabled'] == false) {
      await cancelReminderForScheduleId(id, removeTriggeredHistory: false);
      return;
    }

    final signature = buildReminderSignature(item);
    if (_triggeredReminderSignatures.contains(signature)) {
      return;
    }

    final tanggalIso = (item['tanggalIso'] ?? '').toString();
    final date = JadwalDateUtils.parseIsoDate(tanggalIso);
    final timeStr = (item['waktu'] ?? item['time'] ?? '08:00').toString();
    final parts = timeStr.split(':');
    final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8) : 8;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

    final reminderMinutes =
        int.tryParse((item['reminderMinutes'] ?? 10).toString()) ?? 10;

    final scheduleWib = DateTime(
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    );
    final reminderTriggerWib =
        scheduleWib.subtract(Duration(minutes: reminderMinutes));
    final nowWib = JadwalDateUtils.nowWib();

    if (nowWib.isAfter(scheduleWib.add(const Duration(minutes: 2)))) {
      return;
    }

    _scheduledSignaturesById[id] = signature;

    final title = (item['judul'] ?? item['title'] ?? 'Kegiatan').toString();
    final location = (item['lokasi'] ?? item['location'] ?? '-').toString();
    final reminderTimeStr =
        JadwalDateUtils.calculateReminderTimeStr(timeStr, reminderMinutes);

    final notifTitle = 'Pengingat Jadwal: $title';
    final notifBody =
        'Kegiatan "$title" akan dimulai pukul $timeStr WIB ($reminderMinutes menit lagi) di $location.';

    final triggerEpochMillis = JadwalDateUtils.wibToEpochMillis(
      reminderTriggerWib.year,
      reminderTriggerWib.month,
      reminderTriggerWib.day,
      reminderTriggerWib.hour,
      reminderTriggerWib.minute,
    );
    final nowEpochMillis = DateTime.now().toUtc().millisecondsSinceEpoch;

    final delay = reminderTriggerWib.difference(nowWib);

    if (delay > Duration.zero) {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await _nativeChannel.invokeMethod('scheduleReminder', {
            'scheduleKey': id,
            'notificationId': (id.hashCode.abs() % 90000) + 10000,
            'triggerAtMillis': triggerEpochMillis,
            'title': notifTitle,
            'body': notifBody,
            'signature': signature,
          });
        } catch (_) {}
      }

      _exactReminderTimers[id] = Timer(
        delay,
        () => _triggerReminderNow(
          item,
          reminderTimeStr,
          triggeredByNativeAlready: false,
        ),
      );
    } else {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await _nativeChannel.invokeMethod('scheduleReminder', {
            'scheduleKey': id,
            'notificationId': (id.hashCode.abs() % 90000) + 10000,
            'triggerAtMillis': nowEpochMillis + 1500,
            'title': notifTitle,
            'body': notifBody,
            'signature': signature,
          });
        } catch (_) {}
      }

      _exactReminderTimers[id] = Timer(
        const Duration(milliseconds: 1500),
        () => _triggerReminderNow(
          item,
          reminderTimeStr,
          triggeredByNativeAlready: false,
        ),
      );
    }
  }

  Future<void> checkDueRemindersNow() async {
    Set<String> nativeTriggeredSigs = {};
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final result = await _nativeChannel
            .invokeMethod<List<dynamic>>('getTriggeredReminders');
        if (result != null) {
          nativeTriggeredSigs =
              result.map((e) => e?.toString() ?? '').where((s) => s.isNotEmpty).toSet();
        }
      } catch (_) {}
    }

    final prefs = await SharedPreferences.getInstance();
    final scopedJadwalKey = await JadwalService.getScopedStorageKey();
    final raw = prefs.getString(scopedJadwalKey) ?? prefs.getString(_jadwalStorageKey);
    if (raw == null || raw.isEmpty) return;

    List<Map<String, dynamic>> items = [];
    try {
      final List<dynamic> decoded = jsonDecode(raw);
      items = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return;
    }

    final nowWib = JadwalDateUtils.nowWib();
    bool storageUpdated = false;

    for (final item in items) {
      if (item['isCompleted'] == true || item['reminderEnabled'] == false) {
        continue;
      }

      final sig = buildReminderSignature(item);
      if (_triggeredReminderSignatures.contains(sig)) {
        if (item['reminderTriggered'] != true) {
          item['reminderTriggered'] = true;
          storageUpdated = true;
        }
        continue;
      }

      final tanggalIso = (item['tanggalIso'] ?? '').toString();
      final date = JadwalDateUtils.parseIsoDate(tanggalIso);
      final timeStr = (item['waktu'] ?? item['time'] ?? '08:00').toString();
      final parts = timeStr.split(':');
      final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8) : 8;
      final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
      final reminderMinutes =
          int.tryParse((item['reminderMinutes'] ?? 10).toString()) ?? 10;

      final scheduleWib =
          DateTime(date.year, date.month, date.day, hour, minute);
      final reminderTriggerWib =
          scheduleWib.subtract(Duration(minutes: reminderMinutes));

      final bool firedInNative = nativeTriggeredSigs.contains(sig);
      final bool isTimeReached = !nowWib.isBefore(reminderTriggerWib) &&
          !nowWib.isAfter(scheduleWib.add(const Duration(minutes: 5)));

      if (firedInNative || isTimeReached) {
        final reminderTimeStr =
            JadwalDateUtils.calculateReminderTimeStr(timeStr, reminderMinutes);
        await _triggerReminderNow(
          item,
          reminderTimeStr,
          triggeredByNativeAlready: firedInNative,
        );
        item['reminderTriggered'] = true;
        item['reminderTriggeredAt'] = nowWib.toIso8601String();
        storageUpdated = true;
      } else {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty &&
            nowWib.isBefore(reminderTriggerWib) &&
            !(_exactReminderTimers[id]?.isActive ?? false)) {
          await scheduleReminderForItem(item);
        }
      }
    }

    if (storageUpdated) {
      await prefs.setString(scopedJadwalKey, jsonEncode(items));
      notifyListeners();
    }
  }

  Future<void> _triggerReminderNow(
    Map<String, dynamic> item,
    String reminderTimeStr, {
    required bool triggeredByNativeAlready,
  }) async {
    final sig = buildReminderSignature(item);
    if (_triggeredReminderSignatures.contains(sig)) return;

    _triggeredReminderSignatures.add(sig);
    await _saveTriggeredSignatures();

    final id = (item['id'] ?? '').toString();
    _exactReminderTimers[id]?.cancel();
    _exactReminderTimers.remove(id);
    _scheduledSignaturesById.remove(id);

    final title = (item['judul'] ?? item['title'] ?? 'Kegiatan').toString();
    final timeStr = (item['waktu'] ?? item['time'] ?? '08:00').toString();
    final location = (item['lokasi'] ?? item['location'] ?? '-').toString();
    final reminderMinutes =
        int.tryParse((item['reminderMinutes'] ?? 10).toString()) ?? 10;
    final nowWib = JadwalDateUtils.nowWib();

    try {
      final prefs = await SharedPreferences.getInstance();
      final scopedJadwalKey = await JadwalService.getScopedStorageKey();
      final raw = prefs.getString(scopedJadwalKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(raw);
        final list =
            decoded.map((e) => Map<String, dynamic>.from(e)).toList();
        final idx = list.indexWhere((e) => e['id'].toString() == id);
        if (idx >= 0) {
          list[idx]['reminderTriggered'] = true;
          list[idx]['reminderTriggeredAt'] = nowWib.toIso8601String();
          await prefs.setString(scopedJadwalKey, jsonEncode(list));
        }
      }
    } catch (_) {}

    await addNotification(
      type: 'reminder',
      title: 'Pengingat Jadwal: $title',
      message:
          'Kegiatan "$title" dijadwalkan pukul $timeStr WIB ($reminderMinutes menit lagi, pengingat pukul $reminderTimeStr WIB) di $location.',
      referenceId: 'reminder_trig_$sig',
      metadata: {
        'scheduleId': id,
        'schedule_id': id,
        'judul': title,
        'waktu': timeStr,
        'reminderMinutes': reminderMinutes,
        'reminderTime': reminderTimeStr,
        'lokasi': location,
      },
      triggerSystemNotification: !triggeredByNativeAlready,
    );

    final dynamic rawWa = item['enableWaNotification'] ?? item['enable_wa_notification'];
    final bool enableWa = rawWa == null ||
        rawWa == true ||
        rawWa == 1 ||
        rawWa == '1' ||
        rawWa.toString().toLowerCase() == 'true';
    final bool alreadySentWa = item['whatsappSent'] == true ||
        item['whatsapp_sent'] == true ||
        item['whatsappStatus'] == 'sent' ||
        item['whatsapp_status'] == 'sent';
    final bool scheduledOnServer = (item['whatsappMessageId'] ?? item['whatsapp_message_id']) != null &&
        (item['whatsappMessageId'] ?? item['whatsapp_message_id']).toString().trim().isNotEmpty;
    if (enableWa && !alreadySentWa && !scheduledOnServer) {
      WhatsappReminderService.instance.sendOrLaunchReminder(
        item,
        showFeedback: false,
        forceResend: false,
      ).catchError((_) => <String, dynamic>{});
    }

    final messenger = scaffoldMessengerKey.currentState;
    if (messenger != null) {
      messenger.clearMaterialBanners();
      messenger.showMaterialBanner(
        MaterialBanner(
          backgroundColor: const Color(0xFFE8F2E8),
          leading: const CircleAvatar(
            backgroundColor: Color(0xFF245C3A),
            child: Icon(
              Icons.notifications_active_rounded,
              color: Colors.white,
            ),
          ),
          content: Text(
            'Pengingat Jadwal ($reminderTimeStr WIB): "$title" akan dimulai pukul $timeStr WIB ($reminderMinutes menit lagi) di $location.',
            style: const TextStyle(
              color: Color(0xFF24352A),
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => messenger.hideCurrentMaterialBanner(),
              child: const Text(
                'Tutup',
                style: TextStyle(
                  color: Color(0xFF245C3A),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );

      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          backgroundColor: const Color(0xFF245C3A),
          behavior: SnackBarBehavior.floating,
          action: enableWa
              ? SnackBarAction(
                  label: 'Kirim WA',
                  textColor: const Color(0xFF81C784),
                  onPressed: () {
                    WhatsappReminderService.instance.sendOrLaunchReminder(
                      item,
                      showFeedback: true,
                    );
                  },
                )
              : null,
          content: Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                color: Colors.white,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Pengingat Jadwal ($reminderTimeStr WIB): "$title" dimulai pukul $timeStr WIB ($reminderMinutes menit lagi) di $location.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    notifyListeners();
  }

  Future<void> cancelReminderForScheduleId(
    dynamic scheduleId, {
    bool removeTriggeredHistory = true,
  }) async {
    final id = (scheduleId ?? '').toString();
    if (id.isEmpty) return;

    _exactReminderTimers[id]?.cancel();
    _exactReminderTimers.remove(id);
    _scheduledSignaturesById.remove(id);

    if (removeTriggeredHistory) {
      _triggeredReminderSignatures.removeWhere((sig) => sig.startsWith('${id}_'));
      await _saveTriggeredSignatures();
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _nativeChannel.invokeMethod('cancelReminder', {
          'scheduleKey': id,
          'notificationId': (id.hashCode.abs() % 90000) + 10000,
        });
      } catch (_) {}
    }
  }

  /// Mendengarkan perubahan realtime pada tabel `app_notifications` via Supabase Realtime
  /// agar notifikasi perubahan status bug report dari developer langsung masuk.
  Future<void> _subscribeRealtimeNotifications() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = (prefs.get('user_id') ?? '').toString().trim();
      if (userId.isEmpty) return;

      final client = Supabase.instance.client;
      if (_realtimeChannel != null) {
        await client.removeChannel(_realtimeChannel!);
        _realtimeChannel = null;
      }

      _realtimeChannel = client
          .channel('app_notifications_user_$userId')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'app_notifications',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: userId,
            ),
            callback: (payload) {
              loadNotifications();
            },
          )
          .subscribe();
    } catch (_) {
      // Abaikan jika Supabase belum terinisialisasi (mis. mode test / offline)
    }
  }
}