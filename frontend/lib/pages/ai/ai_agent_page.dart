import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../../services/ai_agent_service.dart';
import '../../services/image_compression_service.dart';

class AiAgentPage extends StatefulWidget {
  const AiAgentPage({super.key});

  @override
  State<AiAgentPage> createState() => _AiAgentPageState();
}

class _AiAgentPageState extends State<AiAgentPage> {
  static const Color kPrimary = Color(0xFF245C3A);
  static const Color kSecondary = Color(0xFF4F8A5B);

  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final stt.SpeechToText _speech = stt.SpeechToText();

  List<AiChatMessage> _messages = [];
  bool _isLoadingHistory = true;
  bool _isThinking = false;
  bool _isListening = false;
  bool _speechAvailable = false;
  String _baseTextBeforeSpeech = '';
  String? _lastFailedPrompt;
  AiUsageInfo? _usage;
  bool _isLoadingUsage = true;
  bool _isComposerMenuOpen = false;
  AiAttachment? _pendingAttachment;
  final ImagePicker _imagePicker = ImagePicker();
  final FocusNode _inputFocusNode = FocusNode();

  static const List<String> _starterPrompts = [
    'Rangkum laporan terbaru saya',
    'Ringkas data KTH dan status legalitas saya',
    'Bantu susun laporan penyuluhan kehutanan',
    'Cek jadwal kegiatan saya minggu ini',
    'Bandingkan target 30 peserta & hasil 24 peserta',
    'Jelaskan fitur-fitur aplikasi Phonebook',
  ];

  @override
  void initState() {
    super.initState();
    _loadChatHistory();
    _loadDailyUsage();
  }

  Future<void> _loadDailyUsage() async {
    if (mounted) {
      setState(() => _isLoadingUsage = true);
    }
    final usage = await AiAgentService.instance.fetchUsage();
    if (!mounted) return;
    setState(() {
      if (usage != null) {
        _usage = usage;
      }
      _isLoadingUsage = false;
    });
  }

  @override
  void dispose() {
    if (_isListening) {
      _speech.stop();
    }
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleListening() async {
    if (_isThinking) return;

    if (_isListening) {
      try {
        await _speech.stop();
      } catch (_) {}
      if (mounted) {
        setState(() => _isListening = false);
      }
      return;
    }

    try {
      if (!_speechAvailable) {
        _speechAvailable = await _speech.initialize(
          onStatus: (status) {
            if (!mounted) return;
            if (status == 'done' || status == 'notListening') {
              setState(() => _isListening = false);
            }
          },
          onError: (error) {
            if (!mounted) return;
            setState(() => _isListening = false);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Pengenalan suara terhenti: ${error.errorMsg}',
                ),
              ),
            );
          },
        );
      }

      if (!_speechAvailable) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Mikrofon atau layanan suara tidak tersedia / izin ditolak di perangkat ini.',
            ),
          ),
        );
        return;
      }

      _baseTextBeforeSpeech = _inputCtrl.text.trim();
      setState(() => _isListening = true);

      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: 'id_ID',
          partialResults: true,
          cancelOnError: true,
        ),
        onResult: (result) {
          if (!mounted) return;
          final spoken = result.recognizedWords.trim();
          final combined = _baseTextBeforeSpeech.isEmpty
              ? spoken
              : (spoken.isEmpty
                  ? _baseTextBeforeSpeech
                  : '$_baseTextBeforeSpeech $spoken');
          _inputCtrl.value = TextEditingValue(
            text: combined,
            selection: TextSelection.collapsed(offset: combined.length),
          );
          if (result.finalResult) {
            setState(() => _isListening = false);
          }
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Fitur mikrofon tidak didukung pada perangkat ini. Silakan ketik pesan secara manual.',
          ),
        ),
      );
    }
  }

  Future<void> _loadChatHistory() async {
    final loaded = await AiAgentService.instance.loadHistory();
    if (!mounted) return;
    setState(() {
      _messages = loaded;
      _isLoadingHistory = false;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(source: source);
      if (picked == null || !mounted) return;
      final rawBytes = await picked.readAsBytes();
      final compressed = await ImageCompressionService.compressReportPhoto(rawBytes);
      final compressedBytes = compressed.bytes;
      if (compressedBytes.length > 1800 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ukuran foto terlalu besar (> 1.8 MB).')),
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _pendingAttachment = AiAttachment(
          type: 'image',
          name: picked.name,
          mimeType: 'image/jpeg',
          imageBase64: base64Encode(compressedBytes),
          sizeBytes: compressedBytes.length,
        );
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memilih foto: $e')),
        );
      }
    }
  }

  Future<void> _pickDocumentFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'txt', 'csv', 'json', 'md', 'log',
          'pdf', 'doc', 'docx', 'xls', 'xlsx',
          'jpg', 'jpeg', 'png', 'webp',
        ],
        withData: true,
      );
      if (result == null || result.files.isEmpty || !mounted) return;
      final pf = result.files.first;
      Uint8List? bytes = pf.bytes;
      if (bytes == null && !kIsWeb && pf.path != null) {
        bytes = await File(pf.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty || !mounted) return;

      final lowerName = pf.name.toLowerCase();
      final isImg = lowerName.endsWith('.jpg') ||
          lowerName.endsWith('.jpeg') ||
          lowerName.endsWith('.png') ||
          lowerName.endsWith('.webp');

      if (isImg) {
        final compressed = await ImageCompressionService.compressReportPhoto(bytes);
        final compressedBytes = compressed.bytes;
        if (!mounted) return;
        setState(() {
          _pendingAttachment = AiAttachment(
            type: 'image',
            name: pf.name,
            mimeType: 'image/jpeg',
            imageBase64: base64Encode(compressedBytes),
            sizeBytes: compressedBytes.length,
          );
        });
        return;
      }

      if (bytes.length > 5 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ukuran dokumen maksimal 5 MB.')),
          );
        }
        return;
      }

      final isPlainText = lowerName.endsWith('.txt') ||
          lowerName.endsWith('.csv') ||
          lowerName.endsWith('.json') ||
          lowerName.endsWith('.md') ||
          lowerName.endsWith('.log');

      String extractedText = '';
      if (isPlainText) {
        extractedText = utf8.decode(bytes, allowMalformed: true);
      } else {
        // Ekstrak teks ASCII/UTF-8 yang terbaca (bermanfaat untuk PDF teks / metadata)
        final rawDecoded = latin1.decode(bytes, allowInvalid: true);
        final readable = RegExp(r'[A-Za-z0-9À-ÿ.,;:!?()\-\/\s]{6,}')
            .allMatches(rawDecoded)
            .map((m) => m.group(0)!.trim())
            .where((s) => s.length >= 6)
            .take(120)
            .join(' ');
        extractedText = readable;
      }

      if (extractedText.length > 10000) {
        extractedText = extractedText.substring(0, 10000);
      }

      if (!mounted) return;
      setState(() {
        _pendingAttachment = AiAttachment(
          type: 'document',
          name: pf.name,
          mimeType: lowerName.endsWith('.pdf')
              ? 'application/pdf'
              : 'application/octet-stream',
          textContent: extractedText,
          sizeBytes: bytes!.length,
        );
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memilih file: $e')),
        );
      }
    }
  }

  Future<void> _sendMessage([String? overrideText]) async {
    if (_isListening) {
      try {
        await _speech.stop();
      } catch (_) {}
      if (mounted) {
        setState(() => _isListening = false);
      }
    }
    final sentAttachment = overrideText == null ? _pendingAttachment : null;
    final rawText = (overrideText ?? _inputCtrl.text).trim();
    final text = rawText.isNotEmpty
        ? rawText
        : (sentAttachment != null
            ? 'Tolong analisis ${sentAttachment.isImage ? "foto" : "file"} yang saya lampirkan ini.'
            : '');
    if (text.isEmpty || _isThinking) return;

    if (_usage != null && _usage!.isExhausted) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Kuota AI harian Anda (${_usage!.dailyLimit} pesan/hari) telah habis. Kuota direset pukul 00:00 WIB.',
          ),
          backgroundColor: const Color(0xFFC62828),
        ),
      );
      return;
    }

    if (overrideText == null) {
      _inputCtrl.clear();
      _pendingAttachment = null;
      _isComposerMenuOpen = false;
    }

    // Jika mengulang prompt yang gagal, hapus pesan error terakhir agar rapi
    final cleanedList = List<AiChatMessage>.from(_messages);
    if (cleanedList.isNotEmpty && cleanedList.last.isError) {
      cleanedList.removeLast();
    }

    // Jika ini bukan retry dari pesan user yang sudah ada di akhir, tambahkan bubble user
    final isRetrySameUserMsg = overrideText != null &&
        cleanedList.isNotEmpty &&
        cleanedList.last.isUser &&
        cleanedList.last.content == text;

    final contextHistory = List<AiChatMessage>.from(cleanedList);
    if (!isRetrySameUserMsg) {
      cleanedList.add(
        AiChatMessage(
          id: 'u_${DateTime.now().millisecondsSinceEpoch}',
          role: 'user',
          content: text,
          createdAt: DateTime.now(),
          attachmentName: sentAttachment?.name,
          attachmentType: sentAttachment?.type,
        ),
      );
    }

    setState(() {
      _messages = cleanedList;
      _isThinking = true;
      _lastFailedPrompt = null;
    });
    _scrollToBottom();
    await AiAgentService.instance.saveHistory(_messages);

    try {
      final result = await AiAgentService.instance.sendMessage(
        message: text,
        history: isRetrySameUserMsg && contextHistory.isNotEmpty
            ? contextHistory.sublist(0, contextHistory.length - 1)
            : contextHistory,
        attachment: sentAttachment,
      );

      if (!mounted) return;
      setState(() {
        _messages = [
          ..._messages,
          AiChatMessage(
            id: 'a_${DateTime.now().millisecondsSinceEpoch}',
            role: 'assistant',
            content: result.reply,
            createdAt: DateTime.now(),
            usedTools: result.usedTools,
          ),
        ];
        if (result.usage != null) {
          _usage = result.usage;
        }
        _isThinking = false;
      });
      await AiAgentService.instance.saveHistory(_messages);
      _scrollToBottom();
    } catch (e) {
      final friendlyErr = e.toString().replaceFirst('Exception: ', '').trim();
      if (!mounted) return;
      setState(() {
        if (e is AiRateLimitException && e.usage != null) {
          _usage = e.usage;
        }
        _lastFailedPrompt = text;
        _messages = [
          ..._messages,
          AiChatMessage(
            id: 'e_${DateTime.now().millisecondsSinceEpoch}',
            role: 'assistant',
            content: friendlyErr.isNotEmpty
                ? friendlyErr
                : 'Gagal menghubungi Asisten AI. Silakan coba lagi.',
            createdAt: DateTime.now(),
            isError: true,
          ),
        ];
        _isThinking = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _confirmNewConversation() async {
    if (_messages.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mulai Percakapan Baru?'),
        content: const Text(
          'Riwayat percakapan saat ini akan dihapus agar Anda bisa memulai topik baru dengan bersih.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kPrimary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Percakapan Baru'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await AiAgentService.instance.clearHistory();
      if (!mounted) return;
      setState(() {
        _messages = [];
        _lastFailedPrompt = null;
      });
    }
  }

  String _formatToolBadge(List<String> tools) {
    final labels = tools.map((t) {
      switch (t) {
        case 'manage_reports':
          return 'Laporan & Monitoring';
        case 'manage_schedules':
          return 'Jadwal';
        case 'manage_materials':
          return 'Materi Edukasi';
        case 'manage_categories':
          return 'Kategori';
        case 'manage_notifications':
          return 'Notifikasi';
        case 'manage_profile':
          return 'Profil Saya';
        case 'manage_bug_reports':
          return 'Tiket Kendala';
        case 'get_app_info':
          return 'Info Aplikasi';
        case 'get_user_reports':
          return 'Data Laporan';
        case 'get_report_detail':
          return 'Detail Laporan';
        case 'create_report':
          return 'Simpan Laporan';
        case 'update_report':
          return 'Edit Laporan';
        case 'delete_report':
          return 'Hapus Laporan';
        case 'get_report_templates':
          return 'Template Laporan';
        case 'get_user_schedules':
          return 'Data Jadwal';
        case 'create_schedule':
          return 'Simpan Jadwal';
        case 'update_schedule':
          return 'Edit Jadwal';
        case 'delete_schedule':
          return 'Hapus Jadwal';
        case 'get_materials':
          return 'Data Materi';
        case 'create_material':
          return 'Simpan Materi';
        case 'update_material':
          return 'Edit Materi';
        case 'delete_material':
          return 'Hapus Materi';
        case 'get_categories':
          return 'Kategori';
        case 'create_category':
          return 'Tambah Kategori';
        case 'update_category':
          return 'Edit Kategori';
        case 'delete_category':
          return 'Hapus Kategori';
        case 'get_notifications':
          return 'Notifikasi';
        case 'mark_notification_read':
          return 'Baca Notifikasi';
        case 'delete_notification':
          return 'Hapus Notifikasi';
        case 'get_my_profile':
          return 'Profil Saya';
        case 'update_my_profile':
          return 'Edit Profil';
        case 'get_bug_reports':
          return 'Tiket Kendala';
        case 'create_bug_report':
          return 'Kirim Kendala';
        case 'get_app_update_info':
          return 'Info Update';
        case 'get_app_features_guide':
          return 'Panduan Phonebook';
        default:
          return t;
      }
    }).toSet();
    return labels.join(' • ');
  }

  Future<void> _handleMarkdownLink(String? href) async {
    if (href == null || href.trim().isEmpty) return;
    final uri = Uri.tryParse(href.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _buildAiMarkdownBody({
    required BuildContext context,
    required AiChatMessage msg,
    required bool isDark,
    required Color borderColor,
    required Color contentColor,
    required Color textSecondary,
  }) {
    final accentColor = isDark ? const Color(0xFF81C784) : kPrimary;
    final strongColor = msg.isError
        ? contentColor
        : (isDark ? Colors.white : const Color(0xFF132219));
    final headingColor = msg.isError ? contentColor : accentColor;
    final baseTextStyle = TextStyle(
      fontSize: 14.5,
      height: 1.5,
      color: contentColor,
    );

    final styleSheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: baseTextStyle,
      pPadding: EdgeInsets.zero,
      tableHead: baseTextStyle.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: strongColor,
      ),
      tableBody: baseTextStyle.copyWith(fontSize: 13.5, height: 1.4),
      tableBorder: TableBorder.all(color: borderColor, width: 1),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 8,
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      strong: baseTextStyle.copyWith(
        fontWeight: FontWeight.w700,
        color: strongColor,
      ),
      em: baseTextStyle.copyWith(fontStyle: FontStyle.italic),
      h1: TextStyle(
        fontSize: 17.5,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: headingColor,
      ),
      h2: TextStyle(
        fontSize: 16.5,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: headingColor,
      ),
      h3: TextStyle(
        fontSize: 15.5,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: headingColor,
      ),
      h4: TextStyle(
        fontSize: 14.5,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: headingColor,
      ),
      h1Padding: const EdgeInsets.only(top: 4, bottom: 2),
      h2Padding: const EdgeInsets.only(top: 4, bottom: 2),
      h3Padding: const EdgeInsets.only(top: 2, bottom: 2),
      h4Padding: const EdgeInsets.only(top: 2, bottom: 2),
      blockSpacing: 8,
      listIndent: 18,
      listBullet: baseTextStyle.copyWith(
        fontWeight: FontWeight.w600,
        color: msg.isError ? contentColor : accentColor,
      ),
      listBulletPadding: const EdgeInsets.only(right: 6),
      a: baseTextStyle.copyWith(
        color: accentColor,
        decoration: TextDecoration.underline,
        fontWeight: FontWeight.w600,
      ),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        color: isDark ? const Color(0xFFA5D6A7) : const Color(0xFF1B4D2E),
        backgroundColor:
            isDark ? const Color(0xFF131B16) : const Color(0xFFEEF3EF),
      ),
      codeblockPadding: const EdgeInsets.all(10),
      codeblockDecoration: BoxDecoration(
        color: isDark ? const Color(0xFF131B16) : const Color(0xFFF3F6F3),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      blockquote: TextStyle(
        fontSize: 14,
        height: 1.45,
        fontStyle: FontStyle.italic,
        color: textSecondary,
      ),
      blockquotePadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      blockquoteDecoration: BoxDecoration(
        color: isDark ? const Color(0xFF16201A) : const Color(0xFFF1F6F2),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: accentColor, width: 3)),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: borderColor)),
      ),
    );

    final segments = _splitMarkdownTables(msg.content);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: segments.map((segment) {
        if (segment.isTable) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF17211A)
                  : const Color(0xFFF8FBF8),
              border: Border.all(color: borderColor),
              borderRadius: BorderRadius.circular(10),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: IntrinsicWidth(
                child: MarkdownBody(
                  data: segment.content,
                  selectable: true,
                  shrinkWrap: true,
                  fitContent: true,
                  softLineBreak: true,
                  styleSheet: styleSheet,
                  onTapLink: (_, href, _) => _handleMarkdownLink(href),
                ),
              ),
            ),
          );
        }

        return MarkdownBody(
          data: segment.content,
          selectable: true,
          shrinkWrap: true,
          fitContent: true,
          softLineBreak: true,
          styleSheet: styleSheet,
          onTapLink: (_, href, _) => _handleMarkdownLink(href),
        );
      }).toList(),
    );
  }

  List<({String content, bool isTable})> _splitMarkdownTables(String content) {
    final lines = content.split('\n');
    final segments = <({String content, bool isTable})>[];
    final textLines = <String>[];
    var index = 0;

    void flushText() {
      if (textLines.isEmpty) return;
      final text = textLines.join('\n').trim();
      if (text.isNotEmpty) segments.add((content: text, isTable: false));
      textLines.clear();
    }

    while (index < lines.length) {
      if (index + 1 < lines.length &&
          lines[index].contains('|') &&
          _markdownTableColumnCount(lines[index]) >= 2 &&
          _markdownTableColumnCount(lines[index]) ==
              _markdownTableColumnCount(lines[index + 1]) &&
          _isMarkdownTableSeparator(lines[index + 1])) {
        flushText();
        final tableLines = <String>[lines[index], lines[index + 1]];
        index += 2;
        while (index < lines.length &&
            lines[index].contains('|') &&
            lines[index].trim().isNotEmpty) {
          tableLines.add(lines[index]);
          index++;
        }
        segments.add((content: tableLines.join('\n'), isTable: true));
        continue;
      }

      textLines.add(lines[index]);
      index++;
    }

    flushText();
    if (segments.isEmpty) {
      return [(content: content, isTable: false)];
    }
    return segments;
  }

  bool _isMarkdownTableSeparator(String line) {
    final cells = _markdownTableCells(line);
    return cells.length >= 2 &&
        cells.every(
          (cell) => RegExp(r'^\s*:?-{3,}:?\s*$').hasMatch(cell),
        );
  }

  int _markdownTableColumnCount(String line) => _markdownTableCells(line).length;

  List<String> _markdownTableCells(String line) {
    return line.trim().replaceFirst(RegExp(r'^\|'), '').replaceFirst(
          RegExp(r'\|$'),
          '',
        ).split('|');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF111814) : const Color(0xFFF6F8F6);
    final surfaceColor = isDark ? const Color(0xFF1C2620) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF2D3C32) : const Color(0xFFE0EAE1);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1D2B22);
    final textSecondary =
        isDark ? const Color(0xFFB5C4B9) : const Color(0xFF5E6D63);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF16201A) : Colors.white,
        foregroundColor: textPrimary,
        elevation: 0.5,
        titleSpacing: 4,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: kPrimary.withValues(alpha: isDark ? 0.35 : 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: isDark ? const Color(0xFF81C784) : kPrimary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Asisten AI Phonebook',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  Text(
                    'Asisten Laporan & Tugas Kehutanan',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_messages.isNotEmpty)
            IconButton(
              onPressed: _isThinking ? null : _confirmNewConversation,
              tooltip: 'Percakapan Baru',
              icon: const Icon(Icons.add_comment_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildDailyUsageBanner(
              isDark: isDark,
              surfaceColor: surfaceColor,
              borderColor: borderColor,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
            Expanded(
              child: Stack(
                children: [
                  _isLoadingHistory
                      ? const Center(
                          child: CircularProgressIndicator(color: kPrimary),
                        )
                      : _messages.isEmpty
                          ? _buildEmptyState(
                              isDark: isDark,
                              surfaceColor: surfaceColor,
                              borderColor: borderColor,
                              textPrimary: textPrimary,
                              textSecondary: textSecondary,
                            )
                          : ListView.builder(
                              controller: _scrollCtrl,
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                              itemCount: _messages.length + (_isThinking ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (_isThinking && index == _messages.length) {
                                  return _buildThinkingBubble(
                                    isDark: isDark,
                                    surfaceColor: surfaceColor,
                                    borderColor: borderColor,
                                    textSecondary: textSecondary,
                                  );
                                }
                                final msg = _messages[index];
                                return _buildMessageBubble(
                                  msg,
                                  isDark: isDark,
                                  surfaceColor: surfaceColor,
                                  borderColor: borderColor,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                );
                              },
                            ),
                  if (_isComposerMenuOpen) ...[
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => setState(() => _isComposerMenuOpen = false),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      bottom: 8,
                      child: _buildFloatingComposerMenu(
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        textPrimary: textPrimary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _buildInputBar(
              isDark: isDark,
              surfaceColor: surfaceColor,
              borderColor: borderColor,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showUsageDetailDialog() async {
    final usage = _usage;
    if (usage == null) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final ratioText = '${usage.usedToday} / ${usage.dailyLimit} pesan';
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.bolt_rounded, color: kPrimary),
              SizedBox(width: 8),
              Expanded(child: Text('Kuota Penggunaan AI Harian')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _usageDetailRow('Terpakai Hari Ini', ratioText),
              const SizedBox(height: 8),
              _usageDetailRow(
                'Sisa Kuota',
                '${usage.remainingToday} pesan',
                highlightColor: usage.isExhausted
                    ? const Color(0xFFC62828)
                    : (usage.isLow ? const Color(0xFFE65100) : kPrimary),
              ),
              const SizedBox(height: 8),
              _usageDetailRow('Batas Maksimal Harian', '${usage.dailyLimit} pesan/hari'),
              const SizedBox(height: 8),
              _usageDetailRow('Reset Otomatis', 'Setiap pukul 00:00 WIB'),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: usage.remainingRatio,
                  minHeight: 8,
                  backgroundColor: Colors.grey.withValues(alpha: 0.2),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    usage.isExhausted
                        ? const Color(0xFFC62828)
                        : (usage.isLow ? const Color(0xFFEF6C00) : kPrimary),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _loadDailyUsage();
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Segarkan'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kPrimary),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  Widget _usageDetailRow(String label, String value, {Color? highlightColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: highlightColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDailyUsageBanner({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final usage = _usage;
    if (usage == null && !_isLoadingUsage) {
      return const SizedBox.shrink();
    }

    final Color accentColor;
    if (usage == null) {
      accentColor = kPrimary;
    } else if (usage.isExhausted) {
      accentColor = isDark ? const Color(0xFFFF8A80) : const Color(0xFFC62828);
    } else if (usage.isLow) {
      accentColor = isDark ? const Color(0xFFFFB74D) : const Color(0xFFE65100);
    } else {
      accentColor = isDark ? const Color(0xFF81C784) : kPrimary;
    }

    return InkWell(
      onTap: usage == null ? null : _showUsageDetailDialog,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: usage?.isExhausted == true
              ? Colors.red.withValues(alpha: isDark ? 0.16 : 0.06)
              : surfaceColor,
          border: Border(bottom: BorderSide(color: borderColor)),
        ),
        child: usage == null
            ? Row(
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Memuat batas penggunaan AI harian...',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        usage.isExhausted
                            ? Icons.hourglass_empty_rounded
                            : Icons.bolt_rounded,
                        size: 16,
                        color: accentColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          usage.isExhausted
                              ? 'Kuota AI hari ini habis (${usage.usedToday}/${usage.dailyLimit}) • Reset 00:00 WIB'
                              : 'Limit AI Harian: ${usage.remainingToday}/${usage.dailyLimit} tersisa',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: usage.isExhausted ? accentColor : textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        'Terpakai ${usage.usedToday}',
                        style: TextStyle(fontSize: 11.5, color: textSecondary),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.info_outline_rounded,
                        size: 15,
                        color: textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: usage.remainingRatio,
                      minHeight: 4,
                      backgroundColor: borderColor,
                      valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildEmptyState({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [kSecondary, kPrimary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 36,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Halo! Saya Asisten AI Phonebook',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Saya siap membantu menyusun laporan kegiatan kehutanan, merangkum laporan Anda, membandingkan target & hasil, serta menjelaskan fitur aplikasi.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Coba tanyakan:',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: _starterPrompts.map((prompt) {
              return ActionChip(
                backgroundColor: surfaceColor,
                side: BorderSide(color: borderColor),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                avatar: Icon(
                  Icons.bolt_rounded,
                  size: 18,
                  color: isDark ? const Color(0xFF81C784) : kPrimary,
                ),
                label: Text(
                  prompt,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: textPrimary,
                  ),
                ),
                onPressed: _isThinking ? null : () => _sendMessage(prompt),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(
    AiChatMessage msg, {
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final isUser = msg.isUser;
    final bubbleColor = isUser
        ? kPrimary
        : (msg.isError
            ? (isDark ? const Color(0xFF3A1E1E) : const Color(0xFFFFF1F1))
            : surfaceColor);
    final bubbleBorder = isUser
        ? Colors.transparent
        : (msg.isError
            ? Colors.red.withValues(alpha: 0.45)
            : borderColor);
    final contentColor = isUser
        ? Colors.white
        : (msg.isError
            ? (isDark ? const Color(0xFFFFB4B4) : Colors.red.shade900)
            : textPrimary);

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.84,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 18),
          ),
          border: isUser ? null : Border.all(color: bubbleBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isUser && msg.usedTools.isNotEmpty && !msg.isError) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: isDark ? 0.30 : 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fact_check_outlined,
                      size: 13,
                      color: isDark ? const Color(0xFF81C784) : kPrimary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Menggunakan: ${_formatToolBadge(msg.usedTools)}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFF81C784) : kPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isUser && msg.attachmentName != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      msg.attachmentType == 'image'
                          ? Icons.image_rounded
                          : Icons.description_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        msg.attachmentName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isUser)
              Text(
                msg.content,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.42,
                  color: contentColor,
                ),
              )
            else
              _buildAiMarkdownBody(
                context: context,
                msg: msg,
                isDark: isDark,
                borderColor: borderColor,
                contentColor: contentColor,
                textSecondary: textSecondary,
              ),
            if (msg.isError && _lastFailedPrompt != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isThinking
                    ? null
                    : () => _sendMessage(_lastFailedPrompt),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Coba Lagi'),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      isDark ? const Color(0xFFFFB4B4) : Colors.red.shade800,
                  side: BorderSide(
                    color: Colors.red.withValues(alpha: 0.5),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildThinkingBubble({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textSecondary,
  }) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(18),
          ),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: isDark ? const Color(0xFF81C784) : kPrimary,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'AI sedang berpikir...',
              style: TextStyle(
                fontSize: 14,
                fontStyle: FontStyle.italic,
                color: textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingComposerMenu({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
  }) {
    final menuBg = isDark ? const Color(0xFF1F2722) : surfaceColor;

    Widget menuItem({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool showDot = false,
    }) {
      return InkWell(
        onTap: () {
          setState(() => _isComposerMenuOpen = false);
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: isDark ? Colors.white.withValues(alpha: 0.9) : kPrimary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                ),
              ),
              if (showDot)
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFF4285F4),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    void prefillPrompt(String prefix) {
      _inputCtrl.text = prefix;
      _inputCtrl.selection = TextSelection.fromPosition(
        TextPosition(offset: prefix.length),
      );
      _inputFocusNode.requestFocus();
    }

    return Material(
      color: Colors.transparent,
      elevation: 10,
      borderRadius: BorderRadius.circular(20),
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.5 : 0.18),
      child: Container(
        width: 248,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: menuBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF2F3D34) : borderColor,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            menuItem(
              icon: Icons.attach_file_rounded,
              label: 'Upload file',
              onTap: _pickDocumentFile,
            ),
            menuItem(
              icon: Icons.photo_library_outlined,
              label: 'Pilih foto galeri',
              onTap: () => _pickPhoto(ImageSource.gallery),
            ),
            menuItem(
              icon: Icons.camera_alt_outlined,
              label: 'Ambil foto kamera',
              onTap: () => _pickPhoto(ImageSource.camera),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Divider(
                height: 1,
                color: isDark ? Colors.white12 : borderColor,
              ),
            ),
            menuItem(
              icon: Icons.description_outlined,
              label: 'Buat laporan',
              showDot: true,
              onTap: () => prefillPrompt('Buatkan laporan kegiatan '),
            ),
            menuItem(
              icon: Icons.event_note_outlined,
              label: 'Buat jadwal',
              onTap: () => prefillPrompt('Buatkan jadwal kegiatan '),
            ),
            menuItem(
              icon: Icons.groups_outlined,
              label: 'Ringkas data KTH',
              onTap: () => _sendMessage('Ringkas data KTH dan status legalitas saya'),
            ),
            menuItem(
              icon: Icons.analytics_outlined,
              label: 'Rangkum laporan',
              onTap: () => _sendMessage('Rangkum laporan dan capaian monitoring saya'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final isQuotaExhausted = _usage?.isExhausted == true;
    final inputDisabled = _isThinking || isQuotaExhausted;
    final pillColor = isDark ? const Color(0xFF1A221D) : const Color(0xFFF3F6F3);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: surfaceColor,
        border: Border(top: BorderSide(color: borderColor.withValues(alpha: 0.6))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isListening)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: isDark ? 0.22 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.red.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.graphic_eq_rounded,
                    size: 18,
                    color: Colors.red,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Mendengarkan suara Anda... Bicara sekarang.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFFFB4B4) : Colors.red.shade800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _toggleListening,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Selesai',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? const Color(0xFFFFB4B4) : Colors.red.shade800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_pendingAttachment != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF233329) : const Color(0xFFE8F2E8),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: kPrimary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _pendingAttachment!.isImage
                        ? Icons.image_rounded
                        : Icons.description_rounded,
                    size: 18,
                    color: isDark ? const Color(0xFF81C784) : kPrimary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _pendingAttachment!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Hapus lampiran',
                    onPressed: () => setState(() => _pendingAttachment = null),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: pillColor,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: isDark ? const Color(0xFF2C3A31) : borderColor,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  onPressed: inputDisabled
                      ? null
                      : () => setState(
                            () => _isComposerMenuOpen = !_isComposerMenuOpen,
                          ),
                  tooltip: _isComposerMenuOpen
                      ? 'Tutup Menu'
                      : 'Upload Foto, File & Aksi Cepat',
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      _isComposerMenuOpen
                          ? Icons.close_rounded
                          : Icons.add_rounded,
                      key: ValueKey(_isComposerMenuOpen),
                      size: 24,
                      color: isDark ? Colors.white.withValues(alpha: 0.9) : kPrimary,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    focusNode: _inputFocusNode,
                    enabled: !inputDisabled,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    onTap: () {
                      if (_isComposerMenuOpen) {
                        setState(() => _isComposerMenuOpen = false);
                      }
                    },
                    style: TextStyle(fontSize: 15, color: textPrimary),
                    decoration: InputDecoration(
                      hintText: isQuotaExhausted
                          ? 'Kuota AI hari ini habis (reset 00:00 WIB)'
                          : (_isListening
                              ? 'Mendengarkan...'
                              : 'Tanya Asisten AI...'),
                      hintStyle: TextStyle(fontSize: 14.5, color: textSecondary),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: inputDisabled ? null : _toggleListening,
                  tooltip: _isListening ? 'Hentikan Mikrofon' : 'Bicara dengan AI',
                  icon: Icon(
                    _isListening ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
                    size: 22,
                    color: _isListening
                        ? Colors.red.shade500
                        : (isDark ? Colors.white70 : textSecondary),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 2, bottom: 2),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: FilledButton(
                      onPressed: inputDisabled ? null : () => _sendMessage(),
                      style: FilledButton.styleFrom(
                        backgroundColor: kPrimary,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: const Icon(Icons.arrow_upward_rounded, size: 20),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
