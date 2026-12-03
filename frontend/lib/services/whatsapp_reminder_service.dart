import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';
import '../constants/jadwal_constants.dart';

class WhatsappReminderService {
  WhatsappReminderService._internal();
  static final WhatsappReminderService instance =
      WhatsappReminderService._internal();

  /// Membersihkan & menormalkan nomor telepon ke format internasional (misal: 628123456789)
  static String normalizePhoneNumber(String raw) {
    String clean = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.startsWith('0')) {
      clean = '62${clean.substring(1)}';
    } else if (clean.startsWith('8')) {
      clean = '62$clean';
    }
    return clean;
  }

  /// Memvalidasi panjang dan format nomor WhatsApp setelah dinormalisasi.
  static bool isValidPhoneNumber(String raw) {
    final clean = normalizePhoneNumber(raw);
    return clean.length >= 10 && clean.length <= 15 && RegExp(r'^[0-9]+$').hasMatch(clean);
  }

  /// Format teks pengingat resmi CDK Wilayah V Garut
  static String formatScheduleMessage(Map<String, dynamic> schedule) {
    final title = (schedule['judul'] ?? schedule['title'] ?? 'Kegiatan Dinas')
        .toString();
    final category =
        (schedule['kategori'] ?? schedule['category'] ?? 'Kegiatan Kehutanan')
            .toString();
    final dateStr = (schedule['tanggalIso'] ?? schedule['date'] ?? '')
        .toString();
    final timeStr =
        (schedule['waktu'] ?? schedule['start_time'] ?? schedule['time'] ?? '08:00')
            .toString();
    final location =
        (schedule['lokasi'] ?? schedule['location'] ?? 'Wilayah Kerja')
            .toString();
    final notes =
        (schedule['catatan'] ?? schedule['description'] ?? '').toString();
    final reminderMin =
        (schedule['reminderMinutes'] ?? schedule['reminder_minutes'] ?? 30)
            .toString();

    String formattedDate = dateStr;
    try {
      final dt = JadwalDateUtils.parseIsoDate(dateStr);
      formattedDate = JadwalDateUtils.formatHariTanggal(dt);
    } catch (_) {}

    final buffer = StringBuffer();
    buffer.writeln('*PENGINGAT JADWAL KEGIATAN CDK WILAYAH V GARUT*');
    buffer.writeln('--------------------------------------------------');
    buffer.writeln('Halo Rekan Kehutanan, ini adalah pengingat untuk kegiatan Anda:');
    buffer.writeln();
    buffer.writeln('📌 *Kegiatan:* $title');
    buffer.writeln('🏷️ *Kategori:* $category');
    buffer.writeln('📅 *Tanggal :* $formattedDate');
    buffer.writeln('⏰ *Waktu   :* $timeStr WIB (Pengingat $reminderMin menit sebelumnya)');
    buffer.writeln('📍 *Lokasi  :* $location');
    if (notes.trim().isNotEmpty) {
      buffer.writeln('📝 *Catatan :* $notes');
    }
    buffer.writeln();
    buffer.writeln('Mohon persiapkan perlengkapan dan dokumen terkait.');
    buffer.write('_Aplikasi Phonebook CDK Wilayah V - Dinas Kehutanan Jabar_');

    return buffer.toString();
  }

  /// Format teks konfirmasi pembuatan jadwal baru
  static String formatScheduleCreatedMessage(Map<String, dynamic> schedule) {
    final title = (schedule['judul'] ?? schedule['title'] ?? 'Kegiatan Dinas').toString();
    final category = (schedule['kategori'] ?? schedule['category'] ?? 'Kegiatan Kehutanan').toString();
    final dateStr = (schedule['tanggalIso'] ?? schedule['date'] ?? '').toString();
    final timeStr = (schedule['waktu'] ?? schedule['start_time'] ?? schedule['time'] ?? '08:00').toString();
    final location = (schedule['lokasi'] ?? schedule['location'] ?? 'Wilayah Kerja').toString();
    final notes = (schedule['catatan'] ?? schedule['description'] ?? '').toString();
    final reminderMin = (schedule['reminderMinutes'] ?? schedule['reminder_minutes'] ?? 30).toString();

    String formattedDate = dateStr;
    try {
      final dt = JadwalDateUtils.parseIsoDate(dateStr);
      formattedDate = JadwalDateUtils.formatHariTanggal(dt);
    } catch (_) {}

    final buffer = StringBuffer();
    buffer.writeln('*JADWAL KEGIATAN BERHASIL DITAMBAHKAN*');
    buffer.writeln('--------------------------------------------------');
    buffer.writeln('Halo Rekan Kehutanan, jadwal kegiatan baru Anda telah tersimpan:');
    buffer.writeln();
    buffer.writeln('📌 *Kegiatan:* $title');
    buffer.writeln('🏷️ *Kategori:* $category');
    buffer.writeln('📅 *Tanggal :* $formattedDate');
    buffer.writeln('⏰ *Waktu   :* $timeStr WIB (Pengingat $reminderMin menit sebelumnya)');
    buffer.writeln('📍 *Lokasi  :* $location');
    if (notes.trim().isNotEmpty) {
      buffer.writeln('📝 *Catatan :* $notes');
    }
    buffer.writeln();
    buffer.writeln('Sistem Phonebook akan otomatis mengirimkan pengingat WhatsApp ini sebelum jadwal dimulai.');
    buffer.write('_Aplikasi Phonebook CDK Wilayah V - Dinas Kehutanan Jabar_');

    return buffer.toString();
  }

  /// Mengambil nomor WhatsApp prioritas:
  /// 1. Nomor eksplisit yang dipassing
  /// 2. Nomor yang tersimpan di jadwal (`waPhone` / `wa_phone`)
  /// 3. Nomor profil user dari SharedPreferences
  static Future<String> resolveTargetPhone({
    String? explicitPhone,
    Map<String, dynamic>? schedule,
  }) async {
    if (explicitPhone != null && explicitPhone.trim().isNotEmpty) {
      final norm = normalizePhoneNumber(explicitPhone);
      if (isValidPhoneNumber(norm)) return norm;
    }

    final schedulePhone =
        schedule?['waPhone'] ?? schedule?['wa_phone'];
    if (schedulePhone != null && schedulePhone.toString().trim().isNotEmpty) {
      final norm = normalizePhoneNumber(schedulePhone.toString());
      if (isValidPhoneNumber(norm)) return norm;
    }

    final prefs = await SharedPreferences.getInstance();
    final userPhone = prefs.getString('profil_whatsapp') ??
        prefs.getString('whatsapp_number') ??
        prefs.getString('telepon') ??
        prefs.getString('phone') ??
        prefs.getString('user_phone') ??
        '';

    if (userPhone.trim().isNotEmpty) {
      final norm = normalizePhoneNumber(userPhone);
      if (isValidPhoneNumber(norm)) return norm;
    }

    try {
      final userRaw = prefs.getString('user');
      if (userRaw != null && userRaw.isNotEmpty) {
        final decoded = jsonDecode(userRaw);
        if (decoded is Map) {
          final uPhone = decoded['whatsapp_number'] ?? decoded['phone'] ?? decoded['telepon'];
          if (uPhone != null && uPhone.toString().trim().isNotEmpty) {
            final norm = normalizePhoneNumber(uPhone.toString());
            if (isValidPhoneNumber(norm)) return norm;
          }
        }
      }
    } catch (_) {}

    return '';
  }

  static Future<Map<String, dynamic>> _sendViaBackend({
    required String phone,
    required String message,
    dynamic scheduleId,
    bool forceResend = false,
  }) async {
    final cleanPhone = normalizePhoneNumber(phone);
    if (!isValidPhoneNumber(cleanPhone)) {
      return {
        'success': false,
        'gateway': 'server',
        'reason': 'Nomor WhatsApp tidak valid',
      };
    }

    final prefs = await SharedPreferences.getInstance();
    final token = (prefs.getString('token') ?? '').trim();
    if (token.isEmpty ||
        token.startsWith('offline_') ||
        token.startsWith('google_session_')) {
      return {
        'success': false,
        'gateway': 'server',
        'reason': 'Sesi login tidak valid untuk mengirim WhatsApp.',
        'target': cleanPhone,
      };
    }

    try {
      final isServerSchedule = scheduleId != null &&
          int.tryParse(scheduleId.toString()) != null;
      final uri = isServerSchedule
          ? Uri.parse('${ApiConstants.baseUrl}/api/schedules/$scheduleId/send-whatsapp')
          : Uri.parse('${ApiConstants.baseUrl}/api/whatsapp/send-reminder');

      final response = await http.post(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'target_phone': cleanPhone,
          if (isServerSchedule) 'force_resend': forceResend,
          if (!isServerSchedule) 'message': message,
        }),
      ).timeout(const Duration(seconds: 12));

      final decoded = jsonDecode(response.body);
      final result = decoded is Map ? decoded : <String, dynamic>{};
      final gatewayResult = result['gateway_result'];
      final succeeded = response.statusCode == 200 &&
          result['server_delivered'] == true;

      return {
        'success': succeeded,
        'gateway': 'server',
        'reason': succeeded
            ? null
            : (gatewayResult is Map
                ? (gatewayResult['reason'] ?? result['message'])
                : result['message']) ??
                'Pengiriman WhatsApp melalui server gagal.',
        'target': cleanPhone,
        'response': result,
      };
    } catch (e) {
      return {
        'success': false,
        'gateway': 'server',
        'reason': e.toString(),
        'target': cleanPhone,
      };
    }
  }

  /// Mengirim notifikasi konfirmasi pembuatan jadwal baru otomatis ke WhatsApp pengguna melalui server
  Future<Map<String, dynamic>> sendScheduleCreatedNotification(
    Map<String, dynamic> schedule, {
    String? targetPhone,
  }) async {
    final phone = await resolveTargetPhone(
      explicitPhone: targetPhone,
      schedule: schedule,
    );
    if (phone.isEmpty || !isValidPhoneNumber(phone)) {
      return {
        'success': false,
        'gateway': 'server',
        'reason': 'Nomor WhatsApp user belum tersedia atau tidak valid',
      };
    }

    final message = formatScheduleCreatedMessage(schedule);
    return await _sendViaBackend(phone: phone, message: message);
  }

  /// Mengirim pengingat WhatsApp melalui server backend (Fonnte) ke nomor WhatsApp user.
  Future<Map<String, dynamic>> sendOrLaunchReminder(
    Map<String, dynamic> schedule, {
    String? targetPhone,
    BuildContext? context,
    bool showFeedback = true,
    bool forceResend = true,
  }) async {
    final phone = await resolveTargetPhone(
      explicitPhone: targetPhone,
      schedule: schedule,
    );

    if (phone.isEmpty || !isValidPhoneNumber(phone)) {
      const errorMsg =
          'Nomor WhatsApp user belum tersedia atau tidak valid. Silakan lengkapi nomor WhatsApp di Profil.';
      if (showFeedback && context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(errorMsg),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return {
        'success': false,
        'gateway': 'server',
        'reason': errorMsg,
      };
    }

    final message = formatScheduleMessage(schedule);
    final scheduleId = schedule['id'];
    final serverResult = await _sendViaBackend(
      phone: phone,
      message: message,
      scheduleId: scheduleId,
      forceResend: forceResend,
    );

    if (serverResult['success'] == true) {
      if (showFeedback && context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pengingat WhatsApp berhasil dikirim ke +$phone melalui server!',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF245C3A),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return {
        'success': true,
        'gateway': 'server',
        'target': phone,
      };
    }

    final reason = (serverResult['reason'] ??
            'Gagal mengirim pengingat WhatsApp melalui server.')
        .toString();

    if (showFeedback && context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Gagal mengirim WhatsApp ke +$phone: $reason',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    return {
      'success': false,
      'gateway': 'server',
      'reason': reason,
      'target': phone,
    };
  }
}
