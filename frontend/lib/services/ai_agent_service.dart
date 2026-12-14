import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';

import '../services/token_storage_service.dart';
/// Lampiran foto atau dokumen yang dikirim pengguna ke AI Agent.
class AiAttachment {
  final String type; // 'image' | 'document'
  final String name;
  final String mimeType;
  final String? imageBase64;
  final String? textContent;
  final int sizeBytes;

  const AiAttachment({
    required this.type,
    required this.name,
    required this.mimeType,
    this.imageBase64,
    this.textContent,
    this.sizeBytes = 0,
  });

  bool get isImage => type == 'image';

  Map<String, dynamic> toJson() => {
    'type': type,
    'name': name,
    'mime_type': mimeType,
    if (imageBase64 != null && imageBase64!.isNotEmpty)
      'image_base64': imageBase64,
    if (textContent != null && textContent!.isNotEmpty)
      'text_content': textContent,
  };
}

/// Model satu pesan percakapan pada fitur AI Agent Phonebook.
class AiChatMessage {
  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime createdAt;
  final bool isError;
  final List<String> usedTools;
  final String? attachmentName;
  final String? attachmentType;

  const AiChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.isError = false,
    this.usedTools = const [],
    this.attachmentName,
    this.attachmentType,
  });

  bool get isUser => role == 'user';

  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role,
    'content': content,
    'created_at': createdAt.toIso8601String(),
    'is_error': isError,
    'used_tools': usedTools,
    if (attachmentName != null) 'attachment_name': attachmentName,
    if (attachmentType != null) 'attachment_type': attachmentType,
  };

  factory AiChatMessage.fromJson(Map<String, dynamic> json) {
    return AiChatMessage(
      id: (json['id'] ?? '').toString(),
      role: (json['role'] ?? 'assistant').toString(),
      content: (json['content'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      isError: json['is_error'] == true,
      usedTools: (json['used_tools'] is List)
          ? (json['used_tools'] as List).map((e) => e.toString()).toList()
          : const [],
      attachmentName: json['attachment_name']?.toString(),
      attachmentType: json['attachment_type']?.toString(),
    );
  }
}

class AiUsageInfo {
  final int dailyLimit;
  final int usedToday;
  final int remainingToday;
  final String usageDate;
  final DateTime? resetsAt;

  const AiUsageInfo({
    required this.dailyLimit,
    required this.usedToday,
    required this.remainingToday,
    this.usageDate = '',
    this.resetsAt,
  });

  bool get isExhausted => remainingToday <= 0;
  bool get isLow => dailyLimit > 0 && remainingToday > 0 && remainingToday <= (dailyLimit * 0.2).ceil();
  double get remainingRatio =>
      dailyLimit <= 0 ? 0.0 : (remainingToday / dailyLimit).clamp(0.0, 1.0);

  factory AiUsageInfo.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v, int fallback) {
      if (v is int) return v;
      return int.tryParse((v ?? '').toString()) ?? fallback;
    }

    final limit = parseInt(json['daily_limit'], 30).clamp(1, 10000);
    final used = parseInt(json['used_today'], 0).clamp(0, limit * 10);
    final remaining = parseInt(
      json['remaining_today'],
      (limit - used).clamp(0, limit),
    ).clamp(0, limit);

    return AiUsageInfo(
      dailyLimit: limit,
      usedToday: used,
      remainingToday: remaining,
      usageDate: (json['usage_date'] ?? '').toString(),
      resetsAt: DateTime.tryParse((json['resets_at'] ?? '').toString()),
    );
  }
}

class AiRateLimitException implements Exception {
  final String message;
  final AiUsageInfo? usage;

  const AiRateLimitException(this.message, {this.usage});

  @override
  String toString() => message;
}

class AiAgentReply {
  final String reply;
  final List<String> usedTools;
  final String model;
  final AiUsageInfo? usage;

  const AiAgentReply({
    required this.reply,
    this.usedTools = const [],
    this.model = '',
    this.usage,
  });
}

/// Service komunikasi dengan endpoint AI Agent Laravel (Groq API berada aman di backend).
class AiAgentService {
  AiAgentService._();
  static final AiAgentService instance = AiAgentService._();

  static const int _maxStoredMessages = 40;
  static const int _maxContextMessages = 12;

  Future<String> _historyKey() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = (prefs.getString('user_id') ?? '').trim();
    if (userId.isNotEmpty) {
      return 'phonebook_ai_chat_history_u$userId';
    }
    final email = (prefs.getString('email') ?? 'guest').trim().toLowerCase();
    return 'phonebook_ai_chat_history_$email';
  }

  /// Memuat riwayat percakapan lokal milik pengguna saat ini.
  Future<List<AiChatMessage>> loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = await _historyKey();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return [];

      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => AiChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .where((m) => m.content.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Menyimpan riwayat percakapan secara terbatas (maksimal 40 pesan terakhir).
  Future<void> saveHistory(List<AiChatMessage> messages) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = await _historyKey();
      final trimmed = messages.length > _maxStoredMessages
          ? messages.sublist(messages.length - _maxStoredMessages)
          : messages;
      await prefs.setString(
        key,
        jsonEncode(trimmed.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Menghapus riwayat percakapan (memulai percakapan baru).
  Future<void> clearHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = await _historyKey();
      await prefs.remove(key);
    } catch (_) {}
  }

  /// Mengirim pesan ke backend Laravel (`POST /api/ai/chat`).
  Future<AiAgentReply> sendMessage({
    required String message,
    required List<AiChatMessage> history,
    AiAttachment? attachment,
  }) async {
    final token = await TokenStorageService.getToken();

    if (token.isEmpty ||
        token.startsWith('offline_') ||
        token.startsWith('google_session_')) {
      throw Exception(
        'Fitur Asisten AI memerlukan koneksi internet dan sesi login aktif.',
      );
    }

    final cleanHistory = history
        .where(
          (m) =>
              !m.isError &&
              (m.role == 'user' || m.role == 'assistant') &&
              m.content.trim().isNotEmpty,
        )
        .toList();

    final boundedContext = cleanHistory.length > _maxContextMessages
        ? cleanHistory.sublist(cleanHistory.length - _maxContextMessages)
        : cleanHistory;

    final payload = {
      'message': message.trim(),
      'history': boundedContext
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
      if (attachment != null) 'attachment': attachment.toJson(),
    };

    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.aiChatUrl),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 35));

      Map<String, dynamic> decoded = {};
      try {
        final rawJson = jsonDecode(response.body);
        if (rawJson is Map<String, dynamic>) {
          decoded = rawJson;
        }
      } catch (_) {}

      if (response.statusCode == 200 && decoded['success'] == true) {
        final data = decoded['data'] is Map<String, dynamic>
            ? decoded['data'] as Map<String, dynamic>
            : <String, dynamic>{};
        final reply = (data['reply'] ?? '').toString().trim();
        final usedTools = (data['used_tools'] is List)
            ? (data['used_tools'] as List).map((e) => e.toString()).toList()
            : <String>[];
        final model = (data['model'] ?? '').toString();
        final usageMap = data['usage'] is Map<String, dynamic>
            ? data['usage'] as Map<String, dynamic>
            : null;

        return AiAgentReply(
          reply: reply.isNotEmpty
              ? reply
              : 'Maaf, AI belum memberikan jawaban. Silakan coba lagi.',
          usedTools: usedTools,
          model: model,
          usage: usageMap != null ? AiUsageInfo.fromJson(usageMap) : null,
        );
      }

      if (response.statusCode == 401) {
        throw Exception('Sesi login telah berakhir. Silakan login kembali.');
      }

      if (response.statusCode == 429) {
        final data = decoded['data'] is Map<String, dynamic>
            ? decoded['data'] as Map<String, dynamic>
            : null;
        final usageMap = data != null && data['usage'] is Map<String, dynamic>
            ? data['usage'] as Map<String, dynamic>
            : null;
        throw AiRateLimitException(
          decoded['message']?.toString() ??
              'Permintaan AI terlalu banyak. Tunggu sebentar lalu coba lagi.',
          usage: usageMap != null ? AiUsageInfo.fromJson(usageMap) : null,
        );
      }

      throw Exception(
        decoded['message']?.toString() ??
            'Gagal mendapatkan jawaban AI (HTTP ${response.statusCode}).',
      );
    } on TimeoutException {
      throw Exception(
        'Asisten AI membutuhkan waktu terlalu lama untuk merespons. Silakan coba lagi.',
      );
    } on SocketException {
      throw Exception(
        'Tidak ada koneksi internet. Periksa jaringan Anda lalu coba lagi.',
      );
    } on http.ClientException {
      throw Exception(
        'Koneksi ke server terganggu. Silakan coba lagi.',
      );
    }
  }

  /// Mengambil informasi sisa & batas penggunaan AI harian dari server (`GET /api/ai/usage`).
  Future<AiUsageInfo?> fetchUsage() async {
    try {
      final token = await TokenStorageService.getToken();
      if (token.isEmpty ||
          token.startsWith('offline_') ||
          token.startsWith('google_session_')) {
        return null;
      }

      final response = await http
          .get(
            Uri.parse(ApiConstants.aiUsageUrl),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
        return null;
      }
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) return null;
      return AiUsageInfo.fromJson(data);
    } catch (_) {
      return null;
    }
  }
}
