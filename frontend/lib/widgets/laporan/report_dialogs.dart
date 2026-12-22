import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/api_constants.dart';
import '../../constants/laporan_constants.dart';
import '../../services/connectivity_service.dart';
import '../../services/device_file_storage_service.dart';
import '../../services/image_compression_service.dart';
import '../../services/laporan_service.dart';
import '../../services/location_service.dart';
import '../../services/monitoring_calculator.dart';
import '../../services/notification_service.dart';
import 'monitoring_report_widgets.dart';
import 'report_templates.dart';

import '../../services/token_storage_service.dart';
import '../motion_ui.dart';
// ---------------------------------------------------------------------------
// 0. Notifikasi Overlay di Bagian Depan (Tampil di Atas Modal Bottom Sheet)
// ---------------------------------------------------------------------------

OverlayEntry? _activeTopNotificationEntry;

void showTopFrontNotification(
  BuildContext context, {
  required String message,
  bool isError = false,
  Duration duration = const Duration(seconds: 3),
}) {
  try {
    _activeTopNotificationEntry?.remove();
    _activeTopNotificationEntry = null;
  } catch (_) {}

  final overlay =
      Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
  if (overlay == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? Colors.red.shade700
            : const Color(0xFF245C3A),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _TopFrontNotificationBanner(
      message: message,
      isError: isError,
      duration: duration,
      onDismissed: () {
        if (_activeTopNotificationEntry == entry) {
          try {
            entry.remove();
          } catch (_) {}
          _activeTopNotificationEntry = null;
        }
      },
    ),
  );

  _activeTopNotificationEntry = entry;
  overlay.insert(entry);
}

class _TopFrontNotificationBanner extends StatefulWidget {
  final String message;
  final bool isError;
  final Duration duration;
  final VoidCallback onDismissed;

  const _TopFrontNotificationBanner({
    required this.message,
    required this.isError,
    required this.duration,
    required this.onDismissed,
  });

  @override
  State<_TopFrontNotificationBanner> createState() =>
      _TopFrontNotificationBannerState();
}

class _TopFrontNotificationBannerState
    extends State<_TopFrontNotificationBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      reverseDuration: const Duration(milliseconds: 260),
    );
    _slideAnim = Tween<Offset>(begin: const Offset(0, -1.1), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _controller,
            curve: Curves.easeOutBack,
            reverseCurve: Curves.easeInCubic,
          ),
        );
    _fadeAnim = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _scaleAnim = Tween<double>(
      begin: 0.94,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    _controller.forward();
    Future.delayed(widget.duration, _dismiss);
  }

  Future<void> _dismiss() async {
    if (_closing || !mounted) return;
    _closing = true;
    try {
      await _controller.reverse();
    } catch (_) {}
    widget.onDismissed();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top + 14;
    final bgColor = widget.isError
        ? const Color(0xFFC62828)
        : const Color(0xFF1E5631);

    return Positioned(
      top: topPad,
      left: 16,
      right: 16,
      child: Material(
        color: Colors.transparent,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SlideTransition(
              position: _slideAnim,
              child: FadeTransition(
                opacity: _fadeAnim,
                child: ScaleTransition(
                  scale: _scaleAnim,
                  child: Dismissible(
                    key: const ValueKey('top_front_notif'),
                    direction: DismissDirection.up,
                    onDismissed: (_) => widget.onDismissed(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              widget.isError
                                  ? Icons.error_outline_rounded
                                  : Icons.check_circle_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              widget.message,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                height: 1.35,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: _dismiss,
                            borderRadius: BorderRadius.circular(20),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                Icons.close_rounded,
                                color: Colors.white70,
                                size: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Bottom Sheet Pemilihan Jenis Laporan
// ---------------------------------------------------------------------------

Future<void> showReportTypeDialog(
  BuildContext context, {
  required void Function(String jenisLaporan, {Map<String, dynamic>? existing})
  onSelectType,
}) async {
  final templates = await ReportTemplateManager.loadTemplates();
  if (!context.mounted) return;

  showMotionBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final textColor = isDark ? Colors.white : const Color(0xFF24352A);
      final subColor = isDark ? Colors.white70 : Colors.grey.shade600;

      return SafeArea(
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 26),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _DragHandle(),
                    const SizedBox(height: 18),
                    Text(
                      'Pilih Jenis Laporan',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pilih template laporan yang telah disiapkan sesuai kegiatan Anda.',
                      style: TextStyle(color: subColor, fontSize: 13.5),
                    ),
                    const SizedBox(height: 18),
                    _TypeOption(
                      icon: Icons.description_outlined,
                      title: 'Laporan Kegiatan',
                      subtitle: 'Pilih template laporan kegiatan biasa.',
                      onTap: () {
                        Navigator.pop(ctx);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _ActivityTemplatePicker(
                            templates: templates
                                .where((tpl) =>
                                    !(tpl['title'] ?? '')
                                        .toString()
                                        .toLowerCase()
                                        .contains('monitoring'))
                                .toList(),
                            onSelect: onSelectType,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    _TypeOption(
                      icon: Icons.analytics_outlined,
                      title: 'Laporan Monitoring',
                      subtitle: 'Isi target, hasil aktual, fakta lapangan, kendala, dan tindak lanjut.',
                      onTap: () {
                        Navigator.pop(ctx);
                        onSelectType('Laporan Monitoring');
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Template Laporan Kegiatan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: subColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...templates
                        .where((tpl) =>
                            !(tpl['title'] ?? '')
                                .toString()
                                .toLowerCase()
                                .contains('monitoring'))
                        .map((tpl) {
                      final title = (tpl['title'] ?? 'Laporan Kegiatan')
                          .toString();
                      final desc = (tpl['description'] ?? '').toString();
                      final icon = ReportTemplateManager.iconFromKey(
                        tpl['iconKey']?.toString(),
                      );
                      return _TypeOption(
                        icon: icon,
                        title: title,
                        subtitle: desc,
                        onTap: () {
                          Navigator.pop(ctx);
                          onSelectType(title);
                        },
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// 2. Formulir Pengisian Laporan (Integrasi Kamera, GPS, Reverse Geocoding & Foto Lokasi)
// ---------------------------------------------------------------------------

Future<void> showReportForm(
  BuildContext context, {
  required String jenisLaporan,
  Map<String, dynamic>? existing,
  required Future<void> Function() onReportSaved,
  bool isPreviewOnly = false,
}) async {
  final template = await ReportTemplateManager.findByTitle(jenisLaporan);
  if (!context.mounted) return;

  final List<Map<String, dynamic>> configuredFields =
      (template['fields_config'] is List)
      ? (template['fields_config'] as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .where((m) => m['is_active'] != false)
            .toList()
      : <Map<String, dynamic>>[];

  configuredFields.sort((a, b) {
    final oa = int.tryParse((a['order'] ?? 999).toString()) ?? 999;
    final ob = int.tryParse((b['order'] ?? 999).toString()) ?? 999;
    return oa.compareTo(ob);
  });

  final List<String> templateFields = configuredFields.isNotEmpty
      ? configuredFields
            .map((e) => (e['label'] ?? '').toString())
            .where((s) => s.isNotEmpty)
            .toList()
      : ((template['fields'] as List?)?.map((e) => e.toString()).toList() ??
            []);
  final String defaultTitle = (template['defaultTitle'] ?? '').toString();
  final String templateDescription =
      (template['description'] ??
              'Lengkapi bagian-bagian laporan sesuai kegiatan di lapangan.')
          .toString();

  final now = DateTime.now();
  final initialDateIso =
      (existing?['tanggalApi']?.toString().isNotEmpty ?? false)
      ? existing!['tanggalApi'].toString()
      : '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

  DateTime selectedDate = DateTime.tryParse(initialDateIso) ?? now;

  final judulCtrl = TextEditingController(
    text:
        existing?['judul']?.toString() ??
        (defaultTitle.isNotEmpty ? defaultTitle : ''),
  );
  final lokasiCtrl = TextEditingController(
    text: existing?['lokasi']?.toString() ?? '',
  );
  final latCtrl = TextEditingController(
    text: existing?['latitude']?.toString() ?? '',
  );
  final lngCtrl = TextEditingController(
    text: existing?['longitude']?.toString() ?? '',
  );
  String reverseGeocodedAddress = (existing?['alamatGeolokasi'] ?? '')
      .toString();

  final Map<String, dynamic> existingDynData = (existing?['dynamic_data'] is Map)
      ? Map<String, dynamic>.from(existing!['dynamic_data'] as Map)
      : <String, dynamic>{};

  final Map<String, TextEditingController> fieldControllers = {
    for (final field in templateFields)
      field: TextEditingController(
        text: () {
          final cfg = configuredFields.firstWhere(
            (c) => c['label'] == field,
            orElse: () => const <String, dynamic>{},
          );
          final fid = (cfg['id'] ?? '').toString();
          final val = existingDynData[fid] ?? existingDynData[field];
          if (val == null) return '';
          if (val is bool) return val ? 'Ya' : 'Tidak';
          return val.toString();
        }(),
      ),
  };

  Map<String, dynamic> buildDynamicDataMap() {
    final result = <String, dynamic>{};
    for (final fieldLabel in templateFields) {
      final cfg = configuredFields.firstWhere(
        (c) => c['label'] == fieldLabel,
        orElse: () => <String, dynamic>{'id': fieldLabel, 'type': 'text'},
      );
      final key = (cfg['id'] ?? fieldLabel).toString();
      final fType = (cfg['type'] ?? 'text').toString();
      final raw = fieldControllers[fieldLabel]?.text.trim() ?? '';
      if (fType == 'checkbox') {
        result[key] = raw.toLowerCase() == 'ya' || raw.toLowerCase() == 'true';
      } else {
        result[key] = raw;
      }
    }
    return result;
  }

  final int? resolvedTemplateId = int.tryParse((template['id'] ?? '').toString());

  final rawExistingIsi = existing?['isi']?.toString() ?? '';
  final existingIsi =
      ReportTemplateManager.isCorruptedBinaryText(rawExistingIsi)
      ? ''
      : rawExistingIsi;
  final isiCtrl = TextEditingController(
    text: existingIsi.isNotEmpty
        ? existingIsi
        : ReportTemplateManager.buildFormattedBody(
            template: template,
            fieldValues: const {},
          ),
  );

  void syncTemplateFieldsToIsi() {
    final values = <String, String>{
      for (final entry in fieldControllers.entries) entry.key: entry.value.text,
    };
    isiCtrl.text = ReportTemplateManager.buildFormattedBody(
      template: template,
      fieldValues: values,
    );
  }

  final bool isMonitoringReport = MonitoringCalculator.isMonitoringReportType(
    jenisLaporan,
    existing?['report_type']?.toString(),
  );
  final Map<String, dynamic> existingMonitoring = existing != null
      ? MonitoringCalculator.extractMonitoringMap(existing)
      : <String, dynamic>{};

  String pickMon(String key, [String fallback = '']) {
    final val = existing?[key] ?? existingMonitoring[key];
    if (val != null && val.toString().trim().isNotEmpty) {
      return val.toString().trim();
    }
    return fallback;
  }

  final activityNameCtrl = TextEditingController(
    text: pickMon('activity_name', existing?['judul']?.toString() ?? ''),
  );
  final monitoringPeriodCtrl = TextEditingController(
    text: pickMon('monitoring_period'),
  );
  final officerNameCtrl = TextEditingController(
    text: pickMon('officer_name', existing?['pelapor']?.toString() ?? ''),
  );
  final categoryNameCtrl = TextEditingController(
    text: pickMon(
      'category_name',
      existing?['category_name']?.toString() ?? '',
    ),
  );
  final targetNameCtrl = TextEditingController(text: pickMon('target_name'));
  final targetNotesCtrl = TextEditingController(text: pickMon('target_notes'));
  final actualNotesCtrl = TextEditingController(text: pickMon('actual_notes'));
  final existingTargetNum = MonitoringCalculator.parseNumber(
    existing?['target_value'] ?? existingMonitoring['target_value'],
  );
  final targetValueCtrl = TextEditingController(
    text: existingTargetNum != null
        ? MonitoringCalculator.formatNumber(existingTargetNum)
        : '',
  );
  final targetPeriodCtrl = TextEditingController(
    text: pickMon('target_period'),
  );
  // Hasil aktual harus berasal dari input pengguna (hanya diisi saat mengedit data tersimpan).
  final existingActualNum = existing != null
      ? MonitoringCalculator.parseNumber(
          existing['actual_value'] ?? existingMonitoring['actual_value'],
        )
      : null;
  final actualValueCtrl = TextEditingController(
    text: existingActualNum != null
        ? MonitoringCalculator.formatNumber(existingActualNum)
        : '',
  );
  final fieldFactsCtrl = TextEditingController(text: pickMon('field_facts'));
  final obstaclesCtrl = TextEditingController(text: pickMon('obstacles'));
  final failureCausesCtrl = TextEditingController(
    text: pickMon('failure_causes'),
  );
  final recommendationsCtrl = TextEditingController(
    text: pickMon('recommendations'),
  );
  final followUpPlanCtrl = TextEditingController(
    text: pickMon('follow_up_plan'),
  );

  final rawExistingUnit = pickMon('target_unit');
  final presetUnits = MonitoringCalculator.defaultUnits
      .where((u) => u != 'Lainnya')
      .toList();
  String selectedTargetUnit;
  final TextEditingController customUnitCtrl;
  if (rawExistingUnit.isEmpty) {
    selectedTargetUnit = 'kelompok';
    customUnitCtrl = TextEditingController();
  } else if (presetUnits.any(
    (u) => u.toLowerCase() == rawExistingUnit.toLowerCase(),
  )) {
    selectedTargetUnit = presetUnits.firstWhere(
      (u) => u.toLowerCase() == rawExistingUnit.toLowerCase(),
    );
    customUnitCtrl = TextEditingController();
  } else {
    selectedTargetUnit = 'Lainnya';
    customUnitCtrl = TextEditingController(text: rawExistingUnit);
  }

  final rawActualUnit = pickMon(
    'actual_unit',
    rawExistingUnit.isNotEmpty ? rawExistingUnit : 'kelompok',
  );
  final actualUnitCtrl = TextEditingController(text: rawActualUnit);

  DateTime? nextTargetDate = DateTime.tryParse(pickMon('next_target_date'));

  Map<String, dynamic> buildMonitoringPayloadMap() {
    final unit = selectedTargetUnit == 'Lainnya'
        ? (customUnitCtrl.text.trim().isEmpty
              ? 'satuan'
              : customUnitCtrl.text.trim())
        : selectedTargetUnit;
    final calc = MonitoringCalculator.calculate(
      target: targetValueCtrl.text,
      actual: actualValueCtrl.text,
      unit: unit,
    );
    return <String, dynamic>{
      'report_type': 'monitoring',
      'activity_name': activityNameCtrl.text.trim(),
      'monitoring_period': monitoringPeriodCtrl.text.trim(),
      'officer_name': officerNameCtrl.text.trim(),
      'category_id': existing?['category_id'],
      'category_name': categoryNameCtrl.text.trim(),
      'target_name': targetNameCtrl.text.trim(),
      'target_value': calc.targetValue,
      'target_unit': unit,
      'target_period': targetPeriodCtrl.text.trim(),
      'target_notes': targetNotesCtrl.text.trim(),
      'actual_value': calc.actualValue,
      'actual_unit': actualUnitCtrl.text.trim().isEmpty ? unit : actualUnitCtrl.text.trim(),
      'actual_notes': actualNotesCtrl.text.trim(),
      'achievement_percentage': calc.achievementPercentage,
      'remaining_target': calc.remainingTarget,
      'achievement_status': calc.status,
      'field_facts': fieldFactsCtrl.text.trim(),
      'obstacles': obstaclesCtrl.text.trim(),
      'failure_causes': failureCausesCtrl.text.trim(),
      'recommendations': recommendationsCtrl.text.trim(),
      'follow_up_plan': followUpPlanCtrl.text.trim(),
      'next_target_date': nextTargetDate == null
          ? null
          : '${nextTargetDate!.year}-${nextTargetDate!.month.toString().padLeft(2, '0')}-${nextTargetDate!.day.toString().padLeft(2, '0')}',
    };
  }

  void syncMonitoringToIsi(String activityDateIso) {
    final monMap = buildMonitoringPayloadMap();
    isiCtrl.text = MonitoringCalculator.buildFormattedMonitoringBody({
      ...monMap,
      'title': judulCtrl.text.trim(),
      'location': lokasiCtrl.text.trim(),
      'activity_date': activityDateIso,
    });
  }

  String? pickedPhotoFilename;
  Uint8List? pickedPhotoBytes;
  Uint8List? rawPickedPhotoBytes;
  String? rawPickedPhotoOriginalName;
  bool usePhotoGeolocation = false;
  bool isGettingPhotoGeo = false;
  String? photoGeoLat;
  String? photoGeoLng;
  String photoGeoAddress = '';
  String? photoGeoError;
  Uint8List? pickedDocBytes;
  String? pickedDocName;
  String? existingPhotoUrl;
  if (existing != null) {
    if (existing['photos'] is List && (existing['photos'] as List).isNotEmpty) {
      final first = (existing['photos'] as List).first;
      if (first is Map) {
        final resolved = LaporanService.resolvePhotoUrl(first);
        if (resolved.isNotEmpty) {
          existingPhotoUrl = resolved;
        } else if (first['local_path'] != null &&
            first['local_path'].toString().trim().isNotEmpty) {
          existingPhotoUrl = first['local_path'].toString().trim();
        }
      }
    }

    if (existingPhotoUrl == null || existingPhotoUrl.isEmpty) {
      final rawFoto = (existing['foto'] ?? existing['photo_base64'] ?? '')
          .toString()
          .trim();
      if (rawFoto.isNotEmpty) {
        existingPhotoUrl =
            rawFoto.startsWith('http') ||
                rawFoto.startsWith('data:') ||
                rawFoto.startsWith('/')
            ? rawFoto
            : '${ApiConstants.baseUrl}/storage/$rawFoto';
      } else if (existing['localPhotoPath'] != null &&
          existing['localPhotoPath'].toString().trim().isNotEmpty) {
        existingPhotoUrl = existing['localPhotoPath'].toString().trim();
      }
    }
  }

  bool isGettingLocation = false;
  bool isProcessingPhoto = false;
  bool isSubmittingForm = false;
  double? uploadProgress;
  String? uploadProgressLabel;
  int? pendingRetryReportId;
  bool retryPhotoPending = false;
  bool retryDocPending = false;
  String? locationWarningMessage;
  bool showCoordinateInputs =
      latCtrl.text.isNotEmpty || lngCtrl.text.isNotEmpty;
  final ScrollController formScrollCtrl = ScrollController();
  String? inlineStatusMessage;
  bool inlineStatusIsError = false;

  final trackedControllers = <TextEditingController>[
    judulCtrl,
    lokasiCtrl,
    latCtrl,
    lngCtrl,
    ...fieldControllers.values,
    isiCtrl,
    activityNameCtrl,
    monitoringPeriodCtrl,
    officerNameCtrl,
    categoryNameCtrl,
    targetNameCtrl,
    targetNotesCtrl,
    actualNotesCtrl,
    targetValueCtrl,
    targetPeriodCtrl,
    actualValueCtrl,
    fieldFactsCtrl,
    obstaclesCtrl,
    failureCausesCtrl,
    recommendationsCtrl,
    followUpPlanCtrl,
    customUnitCtrl,
    actualUnitCtrl,
  ];
  final initialControllerTexts = {
    for (final controller in trackedControllers) controller: controller.text,
  };
  final initialSelectedDate = selectedDate;
  final initialNextTargetDate = nextTargetDate;
  final initialTargetUnit = selectedTargetUnit;
  final initialCustomUnit = customUnitCtrl.text;
  final initialPhotoUrl = existingPhotoUrl;
  bool allowFormPop = false;
  final formChangeListeners = <TextEditingController, VoidCallback>{};

  bool hasUnsavedFormChanges() {
    return trackedControllers.any(
          (controller) =>
              controller.text != initialControllerTexts[controller],
        ) ||
        selectedDate != initialSelectedDate ||
        nextTargetDate != initialNextTargetDate ||
        selectedTargetUnit != initialTargetUnit ||
        customUnitCtrl.text != initialCustomUnit ||
        existingPhotoUrl != initialPhotoUrl ||
        pickedPhotoBytes != null ||
        pickedDocBytes != null;
  }

  void scrollFormToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (formScrollCtrl.hasClients) {
        formScrollCtrl.animateTo(
          formScrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  await showMotionBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (sheetContext, setModalState) {
          for (final controller in trackedControllers) {
            if (!formChangeListeners.containsKey(controller)) {
              void onControllerChanged() {
                if (sheetContext.mounted) setModalState(() {});
              }

              controller.addListener(onControllerChanged);
              formChangeListeners[controller] = onControllerChanged;
            }
          }
          final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
          final sheetBg = isDark
              ? const Color(0xFF141C17)
              : const Color(0xFFF6F8F5);
          final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
          final borderCol = isDark
              ? const Color(0xFF2E3D34)
              : const Color(0xFFE2EAE3);
          final primaryGreen = isDark
              ? const Color(0xFF81C784)
              : const Color(0xFF245C3A);
          final textPrimary = isDark ? Colors.white : const Color(0xFF24352A);
          final textSecondary = isDark
              ? Colors.white70
              : const Color(0xFF6E7A72);

          Future<void> pickReportDate() async {
            final picked = await showDatePicker(
              context: sheetContext,
              initialDate: selectedDate,
              firstDate: DateTime(2020),
              lastDate: DateTime(2035),
            );
            if (picked != null) {
              setModalState(() => selectedDate = picked);
            }
          }

          Future<void> pickNextTargetDate() async {
            final initial =
                nextTargetDate ?? DateTime.now().add(const Duration(days: 14));
            final picked = await showDatePicker(
              context: sheetContext,
              initialDate: initial,
              firstDate: DateTime(2020),
              lastDate: DateTime(2040),
            );
            if (picked != null) {
              setModalState(() => nextTargetDate = picked);
            }
          }

          /// Mengambil titik koordinat GPS perangkat secara nyata + reverse geocoding alamat
          /// tanpa menggunakan koordinat dummy atau statis.
          Future<UserLocationData?> fetchRealGpsLocation({
            bool showSnackBar = true,
          }) async {
            setModalState(() {
              isGettingLocation = true;
              locationWarningMessage = null;
              showCoordinateInputs = true;
            });

            try {
              final loc = await LocationService.instance.refreshLocation();
              if (!sheetContext.mounted) return null;

              if (loc == null) {
                final err =
                    LocationService.instance.errorMessage ??
                    'Layanan lokasi GPS atau izin lokasi belum tersedia di perangkat Anda.';
                setModalState(() {
                  isGettingLocation = false;
                  locationWarningMessage = err;
                });

                if (showSnackBar) {
                  ScaffoldMessenger.of(sheetContext).showSnackBar(
                    SnackBar(
                      content: Text(err),
                      backgroundColor: Colors.orange.shade800,
                      action:
                          (LocationService.instance.status ==
                                  LocationStatus.permissionDeniedForever ||
                              LocationService.instance.status ==
                                  LocationStatus.serviceDisabled)
                          ? SnackBarAction(
                              label: 'Pengaturan',
                              textColor: Colors.white,
                              onPressed: () {
                                if (LocationService.instance.status ==
                                    LocationStatus.serviceDisabled) {
                                  LocationService.instance
                                      .openLocationSettings();
                                } else {
                                  LocationService.instance.openAppSettings();
                                }
                              },
                            )
                          : null,
                    ),
                  );
                }
                return null;
              }

              setModalState(() {
                latCtrl.text = loc.latitude.toStringAsFixed(6);
                lngCtrl.text = loc.longitude.toStringAsFixed(6);
                reverseGeocodedAddress = loc.fullAddress;
                if (lokasiCtrl.text.trim().isEmpty) {
                  lokasiCtrl.text = loc.shortLocationName;
                }
              });

              if (showSnackBar) {
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Titik GPS berhasil diperoleh: ${loc.shortLocationName} (${loc.coordinatesText})',
                    ),
                    backgroundColor: const Color(0xFF245C3A),
                  ),
                );
              }
              return loc;
            } catch (e) {
              if (sheetContext.mounted) {
                final message = 'Gagal mendapatkan lokasi GPS: $e';
                setModalState(() {
                  locationWarningMessage = message;
                });
                if (showSnackBar) {
                  ScaffoldMessenger.of(sheetContext).showSnackBar(
                    SnackBar(
                      content: Text(message),
                      backgroundColor: Colors.orange.shade800,
                    ),
                  );
                }
              }
              return null;
            } finally {
              if (sheetContext.mounted) {
                setModalState(() => isGettingLocation = false);
              }
            }
          }

          /// Mengaktifkan atau menonaktifkan geolokasi khusus untuk lampiran foto
          /// secara opsional tanpa mengubah lokasi kegiatan utama.
          Future<void> applyPhotoGeolocation(bool enable) async {
            if (!enable) {
              setModalState(() {
                usePhotoGeolocation = false;
                isGettingPhotoGeo = false;
                photoGeoLat = null;
                photoGeoLng = null;
                photoGeoAddress = '';
                photoGeoError = null;
              });
              if (rawPickedPhotoBytes != null) {
                final cleanCompressed =
                    await ImageCompressionService.compressReportPhoto(
                      rawPickedPhotoBytes!,
                    );
                if (!sheetContext.mounted) return;
                setModalState(() {
                  pickedPhotoBytes = cleanCompressed.bytes;
                  pickedPhotoFilename =
                      ImageCompressionService.filenameForResult(
                        rawPickedPhotoOriginalName ??
                            pickedPhotoFilename ??
                            'foto_laporan.jpg',
                        isJpeg: cleanCompressed.isJpeg,
                      );
                });
              }
              return;
            }

            setModalState(() {
              usePhotoGeolocation = true;
              isGettingPhotoGeo = true;
              photoGeoError = null;
            });

            UserLocationData? gpsData;
            try {
              gpsData = await LocationService.instance.refreshLocation();
            } catch (_) {
              gpsData = null;
            }

            if (!sheetContext.mounted) return;

            if (gpsData == null) {
              final err =
                  LocationService.instance.errorMessage ??
                  'Lokasi GPS tidak tersedia. Foto tetap dapat disimpan tanpa geolokasi.';
              setModalState(() {
                isGettingPhotoGeo = false;
                photoGeoLat = null;
                photoGeoLng = null;
                photoGeoAddress = '';
                photoGeoError = err;
              });
              return;
            }

            final latStr = gpsData.latitude.toStringAsFixed(6);
            final lngStr = gpsData.longitude.toStringAsFixed(6);
            final addr = gpsData.fullAddress;

            Uint8List? updatedBytes;
            String? updatedName;
            if (rawPickedPhotoBytes != null) {
              final stamped = LocationService.stampPhotoWithGeolocation(
                rawPickedPhotoBytes!,
                latitude: gpsData.latitude,
                longitude: gpsData.longitude,
                locationName: lokasiCtrl.text.trim().isNotEmpty
                    ? lokasiCtrl.text.trim()
                    : gpsData.shortLocationName,
                address: addr.isNotEmpty ? addr : null,
              );
              final compressed =
                  await ImageCompressionService.compressReportPhoto(stamped);
              updatedBytes = compressed.bytes;
              updatedName = ImageCompressionService.filenameForResult(
                rawPickedPhotoOriginalName ??
                    pickedPhotoFilename ??
                    'foto_laporan.jpg',
                isJpeg: compressed.isJpeg,
              );
            }

            if (!sheetContext.mounted) return;
            setModalState(() {
              isGettingPhotoGeo = false;
              photoGeoLat = latStr;
              photoGeoLng = lngStr;
              photoGeoAddress = addr;
              photoGeoError = null;
              if (updatedBytes != null) {
                pickedPhotoBytes = updatedBytes;
              }
              if (updatedName != null) {
                pickedPhotoFilename = updatedName;
              }
            });
          }

          /// Mengambil foto langsung dari Kamera atau Galeri.
          /// Geolokasi hanya diambil apabila pengguna mengaktifkan pilihan lokasi GPS.
          Future<void> captureOrPickPhotoWithGeolocation({
            ImageSource? explicitSource,
          }) async {
            ImageSource? source = explicitSource;
            source ??= await showModalBottomSheet<ImageSource>(
              context: sheetContext,
              backgroundColor: cardBg,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
              builder: (pickerCtx) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 20,
                    horizontal: 18,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _DragHandle(),
                      const SizedBox(height: 18),
                      Text(
                        'Tambah Foto Lampiran',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Pilih foto dokumentasi dari kamera atau galeri perangkat Anda.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: textSecondary, fontSize: 13),
                      ),
                      const SizedBox(height: 18),
                      ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        leading: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: LaporanColors.primary.withValues(
                              alpha: 0.14,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.camera_alt_rounded,
                            color: primaryGreen,
                          ),
                        ),
                        title: Text(
                          'Ambil Foto dari Kamera',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Ambil foto dokumentasi langsung di lapangan',
                          style: TextStyle(color: textSecondary, fontSize: 12),
                        ),
                        onTap: () =>
                            Navigator.pop(pickerCtx, ImageSource.camera),
                      ),
                      const SizedBox(height: 8),
                      ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        leading: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.photo_library_rounded,
                            color: Colors.blue,
                          ),
                        ),
                        title: Text(
                          'Pilih Foto dari Galeri',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Pilih foto dokumentasi yang tersimpan di galeri',
                          style: TextStyle(color: textSecondary, fontSize: 12),
                        ),
                        onTap: () =>
                            Navigator.pop(pickerCtx, ImageSource.gallery),
                      ),
                    ],
                  ),
                ),
              ),
            );

            if (source == null) return;

            try {
              final picker = ImagePicker();
              XFile? picked;

              if (!kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.linux &&
                  source == ImageSource.camera) {
                picked = await picker.pickImage(
                  source: ImageSource.gallery,
                  imageQuality: 85,
                  maxWidth: 1600,
                );
              } else {
                try {
                  picked = await picker.pickImage(
                    source: source,
                    imageQuality: 85,
                    maxWidth: 1600,
                  );
                } on PlatformException {
                  if (source == ImageSource.camera) {
                    picked = await picker.pickImage(
                      source: ImageSource.gallery,
                      imageQuality: 85,
                      maxWidth: 1600,
                    );
                  } else {
                    rethrow;
                  }
                }
              }

              if (picked == null) return;
              final selectedPhoto = picked;

              setModalState(() => isProcessingPhoto = true);

              final rawBytes = await picked.readAsBytes();
              rawPickedPhotoBytes = rawBytes;
              rawPickedPhotoOriginalName = selectedPhoto.name;

              final compressedPhoto =
                  await ImageCompressionService.compressReportPhoto(rawBytes);
              final photoFilename =
                  ImageCompressionService.filenameForResult(
                    selectedPhoto.name,
                    isJpeg: compressedPhoto.isJpeg,
                  );

              if (!sheetContext.mounted) return;
              setModalState(() {
                pickedPhotoFilename = photoFilename;
                pickedPhotoBytes = compressedPhoto.bytes;
                isProcessingPhoto = false;
                inlineStatusMessage =
                    'Foto dokumentasi "${selectedPhoto.name}" berhasil dilampirkan '
                    '(ukuran ${compressedPhoto.formattedSize}). '
                    'Silakan simpan atau selesaikan laporan di bawah.';
                inlineStatusIsError = false;
              });

              if (usePhotoGeolocation) {
                await applyPhotoGeolocation(true);
              } else {
                photoGeoLat = null;
                photoGeoLng = null;
                photoGeoAddress = '';
                photoGeoError = null;
              }

              if (!sheetContext.mounted) return;
              scrollFormToBottom();

              final hasPhotoCoords =
                  usePhotoGeolocation &&
                  photoGeoLat != null &&
                  photoGeoLng != null;

              ScaffoldMessenger.of(sheetContext).showSnackBar(
                SnackBar(
                  backgroundColor: const Color(0xFF245C3A),
                  content: Text(
                    hasPhotoCoords
                        ? 'Foto dokumentasi beserta titik geolokasi ($photoGeoLat, $photoGeoLng) berhasil dilampirkan!'
                        : 'Foto dokumentasi berhasil dilampirkan.',
                  ),
                ),
              );
              showTopFrontNotification(
                sheetContext,
                message: hasPhotoCoords
                    ? 'Foto dokumentasi dan koordinat berhasil dilampirkan.'
                    : 'Foto dokumentasi berhasil dilampirkan.',
              );
            } catch (e) {
              if (sheetContext.mounted) {
                setModalState(() => isProcessingPhoto = false);
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(content: Text('Gagal mengambil foto: $e')),
                );
              }
            }
          }

          final formattedDateDisplay =
              '${selectedDate.day} ${LaporanDateUtils.monthName(selectedDate.month)} ${selectedDate.year}';
          final formattedDateApi =
              '${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}';

          return PopScope<void>(
            canPop: isPreviewOnly ||
                isSubmittingForm ||
                allowFormPop ||
                !hasUnsavedFormChanges(),
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop ||
                  isPreviewOnly ||
                  isSubmittingForm ||
                  !hasUnsavedFormChanges()) {
                return;
              }

              final shouldClose = await showDialog<bool>(
                context: sheetContext,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Keluar dari Form Laporan?'),
                  content: const Text(
                    'Data yang sudah Anda ketik belum disimpan. '
                    'Apakah Anda yakin ingin menutup form ini?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Lanjut Mengisi'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Tutup Form'),
                    ),
                  ],
                ),
              );
              if (shouldClose != true || !sheetContext.mounted) return;

              setModalState(() => allowFormPop = true);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop();
                }
              });
            },
            child: Center(
              heightFactor: 1.0,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 700,
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.92,
                ),
                child: Container(
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ── HEADER MODAL TETAP ──
                    Container(
                      padding: const EdgeInsets.fromLTRB(22, 14, 16, 16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                        border: Border(bottom: BorderSide(color: borderCol)),
                      ),
                      child: Column(
                        children: [
                          const _DragHandle(),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF26352B)
                                      : LaporanColors.greenBackground,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  ReportTemplateManager.iconFromKey(
                                    template['iconKey']?.toString(),
                                  ),
                                  color: primaryGreen,
                                  size: 25,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      jenisLaporan,
                                      style: TextStyle(
                                        fontSize: 18.5,
                                        fontWeight: FontWeight.w800,
                                        color: textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isPreviewOnly
                                          ? 'Pratinjau Form Pengisian Pegawai'
                                          : templateDescription,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.pop(sheetContext),
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // ── ISI FORM DALAM KARTU SEKSI YANG LEGA & RESPONSIF ──
                    Flexible(
                      child: SingleChildScrollView(
                        controller: formScrollCtrl,
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth >= 500;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // KARTU SEKSI 1: INFORMASI UTAMA & GEOLOKASI GPS
                                _SectionContainerCard(
                                  stepNumber: '1',
                                  title: 'Informasi Utama & Geolokasi',
                                  subtitle: 'Isi judul dan tanggal pelaksanaan. Lokasi & titik GPS bersifat opsional.',
                                  cardBg: cardBg,
                                  borderCol: borderCol,
                                  primaryGreen: primaryGreen,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (isWide)
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              flex: 3,
                                              child: _SpaciousLabeledField(
                                                controller: judulCtrl,
                                                label: 'Judul Laporan',
                                                hint: defaultTitle.isNotEmpty
                                                    ? defaultTitle
                                                    : 'Contoh: Penyuluhan KTH',
                                                icon: Icons.title_rounded,
                                              ),
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              flex: 2,
                                              child: _DateSelectorField(
                                                label: 'Tanggal Laporan',
                                                valueText: formattedDateDisplay,
                                                onTap: pickReportDate,
                                              ),
                                            ),
                                          ],
                                        )
                                      else ...[
                                        _SpaciousLabeledField(
                                          controller: judulCtrl,
                                          label: 'Judul Laporan',
                                          hint: defaultTitle.isNotEmpty
                                              ? defaultTitle
                                              : 'Contoh: Penyuluhan KTH',
                                          icon: Icons.title_rounded,
                                        ),
                                        const SizedBox(height: 14),
                                        _DateSelectorField(
                                          label: 'Tanggal Laporan',
                                          valueText: formattedDateDisplay,
                                          onTap: pickReportDate,
                                        ),
                                      ],
                                      const SizedBox(height: 14),
                                      _SpaciousLabeledField(
                                        controller: lokasiCtrl,
                                        label: 'Nama Lokasi / Wilayah Kegiatan (Opsional)',
                                        hint: 'Opsional — ketuk "Ambil GPS" atau ketik nama lokasi...',
                                        icon: Icons.location_on_outlined,
                                        suffixWidget: TextButton.icon(
                                          onPressed: isGettingLocation
                                              ? null
                                              : () => fetchRealGpsLocation(
                                                  showSnackBar: true,
                                                ),
                                          icon: isGettingLocation
                                              ? SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: primaryGreen,
                                                      ),
                                                )
                                              : const Icon(
                                                  Icons.my_location_rounded,
                                                  size: 16,
                                                ),
                                          label: Text(
                                            isGettingLocation
                                                ? 'Mencari GPS...'
                                                : 'Ambil GPS',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          style: TextButton.styleFrom(
                                            foregroundColor: primaryGreen,
                                          ),
                                        ),
                                      ),
                                      if (locationWarningMessage != null) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF332005)
                                                : Colors.orange.shade50,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: isDark
                                                  ? const Color(0xFF66440A)
                                                  : Colors.orange.shade200,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.location_disabled_rounded,
                                                size: 18,
                                                color: Colors.orange.shade700,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  locationWarningMessage!,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFFFFCC80,
                                                          )
                                                        : Colors
                                                              .orange
                                                              .shade900,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      if (reverseGeocodedAddress
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF18221B)
                                                : const Color(0xFFF2F7F0),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: borderCol,
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Icon(
                                                Icons.place_rounded,
                                                size: 16,
                                                color: primaryGreen,
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  'Alamat GPS: $reverseGeocodedAddress',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: textPrimary,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 8),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          if (latCtrl.text.isNotEmpty &&
                                              lngCtrl.text.isNotEmpty)
                                            Flexible(
                                              child: Text(
                                                'Koordinat GPS: ${latCtrl.text}, ${lngCtrl.text}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: primaryGreen,
                                                ),
                                              ),
                                            )
                                          else
                                            Text(
                                              'Koordinat GPS otomatis terisi saat Ambil GPS / Ambil Foto',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: textSecondary,
                                              ),
                                            ),
                                          TextButton(
                                            onPressed: () {
                                              setModalState(() {
                                                showCoordinateInputs =
                                                    !showCoordinateInputs;
                                              });
                                            },
                                            style: TextButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            child: Text(
                                              showCoordinateInputs
                                                  ? 'Sembunyikan Koordinat'
                                                  : 'Detail Koordinat',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: primaryGreen,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (showCoordinateInputs) ...[
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: _SpaciousLabeledField(
                                                controller: latCtrl,
                                                label: 'Latitude',
                                                hint: 'Otomatis dari GPS',
                                                icon:
                                                    Icons.my_location_outlined,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: _SpaciousLabeledField(
                                                controller: lngCtrl,
                                                label: 'Longitude',
                                                hint: 'Otomatis dari GPS',
                                                icon: Icons.explore_outlined,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 16),

                                // KARTU SEKSI 2: BAGIAN ISIAN KEGIATAN SESUAI TEMPLATE ADMIN / MONITORING
                                _SectionContainerCard(
                                  stepNumber: '2',
                                  title: isMonitoringReport
                                      ? 'Data & Evaluasi Monitoring'
                                      : 'Isian Kegiatan ($jenisLaporan)',
                                  subtitle: isMonitoringReport
                                      ? 'Isi target kegiatan, hasil aktual lapangan, fakta, kendala, dan rencana tindak lanjut.'
                                      : 'Bagian ini otomatis disusun sesuai template yang diatur oleh Admin.',
                                  cardBg: cardBg,
                                  borderCol: borderCol,
                                  primaryGreen: primaryGreen,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (isMonitoringReport)
                                        MonitoringReportFormSections(
                                          activityNameController:
                                              activityNameCtrl,
                                          monitoringPeriodController:
                                              monitoringPeriodCtrl,
                                          officerNameController:
                                              officerNameCtrl,
                                          categoryNameController:
                                              categoryNameCtrl,
                                          targetNameController:
                                              targetNameCtrl,
                                          targetValueController:
                                              targetValueCtrl,
                                          targetPeriodController:
                                              targetPeriodCtrl,
                                          targetNotesController:
                                              targetNotesCtrl,
                                          customUnitController: customUnitCtrl,
                                          actualValueController:
                                              actualValueCtrl,
                                          actualUnitController:
                                              actualUnitCtrl,
                                          actualNotesController:
                                              actualNotesCtrl,
                                          fieldFactsController: fieldFactsCtrl,
                                          obstaclesController: obstaclesCtrl,
                                          failureCausesController:
                                              failureCausesCtrl,
                                          recommendationsController:
                                              recommendationsCtrl,
                                          followUpPlanController:
                                              followUpPlanCtrl,
                                          selectedUnit: selectedTargetUnit,
                                          nextTargetDate: nextTargetDate,
                                          onUnitChanged: (unit) {
                                            setModalState(() {
                                              selectedTargetUnit = unit;
                                              if (unit != 'Lainnya') {
                                                actualUnitCtrl.text = unit;
                                              }
                                            });
                                          },
                                          onPickNextTargetDate:
                                              pickNextTargetDate,
                                          onClearNextTargetDate: () {
                                            setModalState(() {
                                              nextTargetDate = null;
                                            });
                                          },
                                          onValuesChanged: () {
                                            setModalState(() {});
                                          },
                                          fieldBuilder: ({
                                            required TextEditingController
                                            controller,
                                            required String label,
                                            required String hint,
                                            IconData? icon,
                                            int maxLines = 1,
                                            TextInputType? keyboardType,
                                            String? Function(String?)?
                                            validator,
                                            ValueChanged<String>? onChanged,
                                          }) {
                                            return _SpaciousLabeledField(
                                              controller: controller,
                                              label: label,
                                              hint: hint,
                                              icon:
                                                  icon ??
                                                  Icons.edit_note_outlined,
                                              maxLines: maxLines,
                                              keyboardType: keyboardType,
                                              validator: validator,
                                              onChanged: onChanged,
                                            );
                                          },
                                        )
                                      else if (templateFields.isNotEmpty) ...[
                                        ...List.generate(templateFields.length, (
                                          index,
                                        ) {
                                          final fieldLabel =
                                              templateFields[index];
                                          final ctrl =
                                              fieldControllers[fieldLabel]!;
                                          final cfg = configuredFields.firstWhere(
                                            (c) => c['label'] == fieldLabel,
                                            orElse: () => {
                                              'type': 'text',
                                              'placeholder':
                                                  'Tuliskan ${fieldLabel.toLowerCase()}...',
                                              'required': true,
                                              'description': '',
                                              'options': <String>[],
                                            },
                                          );
                                          final fType =
                                              cfg['type']?.toString() ?? 'text';
                                          final placeholder =
                                              (cfg['placeholder']
                                                      ?.toString()
                                                      .isNotEmpty ??
                                                  false)
                                              ? cfg['placeholder'].toString()
                                              : 'Tuliskan ${fieldLabel.toLowerCase()}...';
                                          final isReq =
                                              cfg['required'] != false;
                                          final desc =
                                              (cfg['description'] ?? '')
                                                  .toString();
                                          final options =
                                              (cfg['options'] is List)
                                              ? (cfg['options'] as List)
                                                    .map((o) => o.toString())
                                                    .toList()
                                              : <String>[];

                                          final displayLabel =
                                              '${index + 1}. $fieldLabel${isReq ? ' *' : ''}';

                                          Widget fieldWidget;
                                          if (fType == 'dropdown' &&
                                              options.isNotEmpty) {
                                            fieldWidget = Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  displayLabel,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: isDark
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF24352A,
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(height: 7),
                                                DropdownButtonFormField<String>(
                                                  value:
                                                      ctrl.text.isNotEmpty &&
                                                          options.contains(
                                                            ctrl.text,
                                                          )
                                                      ? ctrl.text
                                                      : null,
                                                  dropdownColor: isDark
                                                      ? const Color(0xFF1E2822)
                                                      : Colors.white,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    color: isDark
                                                        ? Colors.white
                                                        : Colors.black87,
                                                  ),
                                                  decoration: InputDecoration(
                                                    hintText:
                                                        placeholder.isNotEmpty
                                                        ? placeholder
                                                        : 'Pilih opsi...',
                                                    helperText: desc.isNotEmpty
                                                        ? desc
                                                        : null,
                                                    helperMaxLines: 2,
                                                    filled: true,
                                                    fillColor: isDark
                                                        ? const Color(
                                                            0xFF18221B,
                                                          )
                                                        : const Color(
                                                            0xFFF7FAF7,
                                                          ),
                                                    prefixIcon: Icon(
                                                      Icons
                                                          .arrow_drop_down_circle_outlined,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF81C784,
                                                            )
                                                          : const Color(
                                                              0xFF245C3A,
                                                            ),
                                                      size: 20,
                                                    ),
                                                    border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            13,
                                                          ),
                                                      borderSide: BorderSide(
                                                        color: borderCol,
                                                      ),
                                                    ),
                                                    enabledBorder:
                                                        OutlineInputBorder(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                13,
                                                              ),
                                                          borderSide:
                                                              BorderSide(
                                                                color:
                                                                    borderCol,
                                                              ),
                                                        ),
                                                  ),
                                                  items: options.map((opt) {
                                                    return DropdownMenuItem<
                                                      String
                                                    >(
                                                      value: opt,
                                                      child: Text(opt),
                                                    );
                                                  }).toList(),
                                                  onChanged: (val) {
                                                    if (val != null) {
                                                      ctrl.text = val;
                                                      syncTemplateFieldsToIsi();
                                                    }
                                                  },
                                                ),
                                              ],
                                            );
                                          } else if (fType == 'date') {
                                            fieldWidget = InkWell(
                                              onTap: () async {
                                                final picked =
                                                    await showDatePicker(
                                                      context: sheetContext,
                                                      initialDate:
                                                          DateTime.now(),
                                                      firstDate: DateTime(2020),
                                                      lastDate: DateTime(2035),
                                                    );
                                                if (picked != null) {
                                                  ctrl.text =
                                                      '${picked.day.toString().padLeft(2, "0")}-${picked.month.toString().padLeft(2, "0")}-${picked.year}';
                                                  syncTemplateFieldsToIsi();
                                                }
                                              },
                                              child: IgnorePointer(
                                                child: _SpaciousLabeledField(
                                                  controller: ctrl,
                                                  label: displayLabel,
                                                  hint: placeholder.isNotEmpty
                                                      ? placeholder
                                                      : 'Pilih tanggal...',
                                                  icon: Icons
                                                      .calendar_today_rounded,
                                                  helperText: desc.isNotEmpty
                                                      ? desc
                                                      : null,
                                                  maxLines: 1,
                                                ),
                                              ),
                                            );
                                          } else if (fType == 'time') {
                                            fieldWidget = InkWell(
                                              onTap: () async {
                                                final picked =
                                                    await showTimePicker(
                                                      context: sheetContext,
                                                      initialTime:
                                                          TimeOfDay.now(),
                                                    );
                                                if (picked != null) {
                                                  ctrl.text =
                                                      '${picked.hour.toString().padLeft(2, "0")}:${picked.minute.toString().padLeft(2, "0")}';
                                                  syncTemplateFieldsToIsi();
                                                  setModalState(() {});
                                                }
                                              },
                                              child: IgnorePointer(
                                                child: _SpaciousLabeledField(
                                                  controller: ctrl,
                                                  label: displayLabel,
                                                  hint: placeholder.isNotEmpty
                                                      ? placeholder
                                                      : 'Pilih waktu (HH:MM)...',
                                                  icon: Icons.access_time_rounded,
                                                  helperText: desc.isNotEmpty
                                                      ? desc
                                                      : null,
                                                  maxLines: 1,
                                                ),
                                              ),
                                            );
                                          } else if (fType == 'checkbox') {
                                            final bool isChecked =
                                                ctrl.text.toLowerCase() == 'ya' ||
                                                ctrl.text.toLowerCase() == 'true';
                                            fieldWidget = CheckboxListTile(
                                              contentPadding: EdgeInsets.zero,
                                              value: isChecked,
                                              activeColor: const Color(0xFF245C3A),
                                              title: Text(
                                                displayLabel,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark
                                                      ? Colors.white
                                                      : const Color(0xFF24352A),
                                                ),
                                              ),
                                              subtitle: desc.isNotEmpty
                                                  ? Text(desc, style: const TextStyle(fontSize: 11.5))
                                                  : null,
                                              onChanged: (v) {
                                                setModalState(() {
                                                  ctrl.text = (v == true) ? 'Ya' : 'Tidak';
                                                  syncTemplateFieldsToIsi();
                                                });
                                              },
                                            );
                                          } else if (fType == 'location' ||
                                              fType == 'photo' ||
                                              fType == 'file') {
                                            final hintMap = {
                                              'location': 'Gunakan bagian Lokasi & GPS di atas/bawah form.',
                                              'photo': 'Unggah foto pada bagian Foto Dokumentasi di bawah.',
                                              'file': 'Unggah dokumen pada bagian Lampiran Dokumen di bawah.',
                                            };
                                            fieldWidget = _SpaciousLabeledField(
                                              controller: ctrl,
                                              label: displayLabel,
                                              hint: placeholder.isNotEmpty
                                                  ? placeholder
                                                  : (hintMap[fType] ?? ''),
                                              icon: fType == 'location'
                                                  ? Icons.location_on_outlined
                                                  : (fType == 'photo'
                                                      ? Icons.photo_camera_outlined
                                                      : Icons.attach_file_rounded),
                                              helperText: desc.isNotEmpty ? desc : hintMap[fType],
                                              maxLines: 1,
                                              onChanged: (_) => syncTemplateFieldsToIsi(),
                                            );
                                          } else if (fType == 'number') {
                                            fieldWidget = _SpaciousLabeledField(
                                              controller: ctrl,
                                              label: displayLabel,
                                              hint: placeholder,
                                              icon: Icons.pin_outlined,
                                              keyboardType:
                                                  TextInputType.number,
                                              helperText: desc.isNotEmpty
                                                  ? desc
                                                  : null,
                                              maxLines: 1,
                                              onChanged: (_) =>
                                                  syncTemplateFieldsToIsi(),
                                            );
                                          } else if (fType == 'textarea') {
                                            fieldWidget = _SpaciousLabeledField(
                                              controller: ctrl,
                                              label: displayLabel,
                                              hint: placeholder,
                                              icon: Icons.notes_rounded,
                                              helperText: desc.isNotEmpty
                                                  ? desc
                                                  : null,
                                              maxLines: 4,
                                              onChanged: (_) =>
                                                  syncTemplateFieldsToIsi(),
                                            );
                                          } else {
                                            fieldWidget = _SpaciousLabeledField(
                                              controller: ctrl,
                                              label: displayLabel,
                                              hint: placeholder,
                                              icon: Icons.edit_note_rounded,
                                              helperText: desc.isNotEmpty
                                                  ? desc
                                                  : null,
                                              maxLines: 1,
                                              onChanged: (_) =>
                                                  syncTemplateFieldsToIsi(),
                                            );
                                          }

                                          return Padding(
                                            padding: EdgeInsets.only(
                                              bottom:
                                                  index ==
                                                      templateFields.length - 1
                                                  ? 8
                                                  : 14,
                                            ),
                                            child: fieldWidget,
                                          );
                                        }),
                                        Theme(
                                          data: Theme.of(sheetContext).copyWith(
                                            dividerColor: Colors.transparent,
                                          ),
                                          child: ExpansionTile(
                                            tilePadding: EdgeInsets.zero,
                                            childrenPadding:
                                                const EdgeInsets.only(top: 8),
                                            title: Text(
                                              'Lihat / Sesuaikan Naskah Lengkap Laporan',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: primaryGreen,
                                              ),
                                            ),
                                            children: [
                                              _SpaciousLabeledField(
                                                controller: isiCtrl,
                                                label:
                                                    'Naskah Laporan Terformat',
                                                hint: 'Naskah laporan otomatis terisi dari bagian di atas...',
                                                icon: Icons.article_outlined,
                                                maxLines: 6,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ] else
                                        _SpaciousLabeledField(
                                          controller: isiCtrl,
                                          label: 'Isi / Uraian Laporan',
                                          hint: 'Tuliskan hasil kegiatan lapangan...',
                                          icon: Icons.notes_rounded,
                                          maxLines: 6,
                                        ),
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 16),

                                // KARTU SEKSI 3: LAMPIRAN FOTO (GEOLOKASI OPSIONAL)
                                _SectionContainerCard(
                                  stepNumber: '3',
                                  title: 'Lampiran Foto',
                                  subtitle: 'Opsional — tambahkan foto dokumentasi kegiatan.',
                                  cardBg: cardBg,
                                  borderCol: borderCol,
                                  primaryGreen: primaryGreen,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (isProcessingPhoto)
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 28,
                                            horizontal: 16,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF18221B)
                                                : LaporanColors.fieldFill,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: borderCol,
                                            ),
                                          ),
                                          child: Column(
                                            children: [
                                              CircularProgressIndicator(
                                                color: primaryGreen,
                                              ),
                                              const SizedBox(height: 12),
                                              Text(
                                                'Mengambil titik koordinat GPS & menyematkan informasi lokasi pada foto...',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      else if (pickedPhotoBytes != null)
                                        Container(
                                          width: double.infinity,
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF18221B)
                                                : LaporanColors.fieldFill,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: borderCol,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              ClipRRect(
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(14),
                                                    ),
                                                child: Image.memory(
                                                  pickedPhotoBytes!,
                                                  height: 220,
                                                  width: double.infinity,
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                              // Pilihan opsional lokasi GPS khusus foto
                                              if (usePhotoGeolocation)
                                                Container(
                                                  width: double.infinity,
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                        14,
                                                        10,
                                                        14,
                                                        8,
                                                      ),
                                                  color: isDark
                                                      ? const Color(0xFF1E2D23)
                                                      : const Color(0xFFE8F5E9),
                                                  child: isGettingPhotoGeo
                                                      ? Row(
                                                          children: [
                                                            SizedBox(
                                                              width: 14,
                                                              height: 14,
                                                              child:
                                                                  CircularProgressIndicator(
                                                                    strokeWidth:
                                                                        2,
                                                                    color:
                                                                        primaryGreen,
                                                                  ),
                                                            ),
                                                            const SizedBox(
                                                              width: 8,
                                                            ),
                                                            Expanded(
                                                              child: Text(
                                                                'Mengambil koordinat GPS foto...',
                                                                style: TextStyle(
                                                                  fontSize: 12,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  color:
                                                                      primaryGreen,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        )
                                                      : (photoGeoLat != null &&
                                                            photoGeoLng != null)
                                                      ? Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            Row(
                                                              children: [
                                                                Icon(
                                                                  Icons
                                                                      .gps_fixed_rounded,
                                                                  size: 15,
                                                                  color:
                                                                      primaryGreen,
                                                                ),
                                                                const SizedBox(
                                                                  width: 6,
                                                                ),
                                                                Expanded(
                                                                  child: Text(
                                                                    'Koordinat Foto: $photoGeoLat, $photoGeoLng',
                                                                    style: TextStyle(
                                                                      fontSize:
                                                                          12,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w700,
                                                                      color:
                                                                          primaryGreen,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                            if (photoGeoAddress
                                                                .isNotEmpty) ...[
                                                              const SizedBox(
                                                                height: 3,
                                                              ),
                                                              Text(
                                                                photoGeoAddress,
                                                                maxLines: 2,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: TextStyle(
                                                                  fontSize:
                                                                      11.5,
                                                                  color:
                                                                      textPrimary,
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        )
                                                      : Row(
                                                          children: [
                                                            Icon(
                                                              Icons
                                                                  .info_outline_rounded,
                                                              size: 16,
                                                              color: Colors
                                                                  .orange
                                                                  .shade700,
                                                            ),
                                                            const SizedBox(
                                                              width: 6,
                                                            ),
                                                            Expanded(
                                                              child: Text(
                                                                photoGeoError ??
                                                                    'Lokasi GPS tidak tersedia. Foto tetap dapat disimpan tanpa geolokasi.',
                                                                style: TextStyle(
                                                                  fontSize:
                                                                      11.5,
                                                                  color:
                                                                      textPrimary,
                                                                ),
                                                              ),
                                                            ),
                                                            TextButton(
                                                              onPressed: () =>
                                                                  applyPhotoGeolocation(
                                                                    true,
                                                                  ),
                                                              child: const Text(
                                                                'Coba Lagi',
                                                                style:
                                                                    TextStyle(
                                                                      fontSize:
                                                                          11.5,
                                                                    ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                ),
                                              Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 8,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        pickedPhotoFilename ??
                                                            'Foto_Dokumentasi.jpg',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontSize: 12.5,
                                                          color: textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                    TextButton.icon(
                                                      onPressed: () =>
                                                          captureOrPickPhotoWithGeolocation(),
                                                      icon: const Icon(
                                                        Icons.refresh_rounded,
                                                        size: 16,
                                                      ),
                                                      label: const Text(
                                                        'Ganti',
                                                      ),
                                                      style:
                                                          TextButton.styleFrom(
                                                            foregroundColor:
                                                                primaryGreen,
                                                          ),
                                                    ),
                                                    TextButton.icon(
                                                      onPressed: () {
                                                        setModalState(() {
                                                          pickedPhotoBytes =
                                                              null;
                                                          pickedPhotoFilename =
                                                              null;
                                                          rawPickedPhotoBytes =
                                                              null;
                                                          rawPickedPhotoOriginalName =
                                                              null;
                                                          photoGeoLat = null;
                                                          photoGeoLng = null;
                                                          photoGeoAddress = '';
                                                          photoGeoError = null;
                                                        });
                                                      },
                                                      icon: const Icon(
                                                        Icons
                                                            .delete_outline_rounded,
                                                        size: 16,
                                                        color: Colors.red,
                                                      ),
                                                      label: const Text(
                                                        'Hapus',
                                                        style: TextStyle(
                                                          color: Colors.red,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      else if (existingPhotoUrl != null &&
                                          existingPhotoUrl!.isNotEmpty)
                                        Container(
                                          width: double.infinity,
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF18221B)
                                                : LaporanColors.fieldFill,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: borderCol,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              ClipRRect(
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(14),
                                                    ),
                                                child: _buildPhotoImageWidget(
                                                  existingPhotoUrl!,
                                                  height: 200,
                                                  isDark: isDark,
                                                ),
                                              ),
                                              Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 10,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        'Foto Lampiran Tersimpan',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontSize: 13,
                                                          color: textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                    TextButton.icon(
                                                      onPressed: () =>
                                                          captureOrPickPhotoWithGeolocation(),
                                                      icon: const Icon(
                                                        Icons.refresh_rounded,
                                                        size: 16,
                                                      ),
                                                      label: const Text(
                                                        'Ganti',
                                                      ),
                                                      style:
                                                          TextButton.styleFrom(
                                                            foregroundColor:
                                                                primaryGreen,
                                                          ),
                                                    ),
                                                    TextButton.icon(
                                                      onPressed: () {
                                                        setModalState(() {
                                                          existingPhotoUrl =
                                                              null;
                                                        });
                                                      },
                                                      icon: const Icon(
                                                        Icons
                                                            .delete_outline_rounded,
                                                        size: 16,
                                                        color: Colors.red,
                                                      ),
                                                      label: const Text(
                                                        'Hapus',
                                                        style: TextStyle(
                                                          color: Colors.red,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      else
                                        Column(
                                          children: [
                                            _PhotoButton(
                                              onTap: () =>
                                                  captureOrPickPhotoWithGeolocation(),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    onPressed: () =>
                                                        captureOrPickPhotoWithGeolocation(
                                                          explicitSource:
                                                              ImageSource
                                                                  .camera,
                                                        ),
                                                    icon: const Icon(
                                                      Icons.camera_alt_rounded,
                                                      size: 17,
                                                    ),
                                                    label: const Text(
                                                      'Kamera',
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor:
                                                          primaryGreen,
                                                      side: BorderSide(
                                                        color: primaryGreen,
                                                      ),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            vertical: 11,
                                                          ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              12,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    onPressed: () =>
                                                        captureOrPickPhotoWithGeolocation(
                                                          explicitSource:
                                                              ImageSource
                                                                  .gallery,
                                                        ),
                                                    icon: const Icon(
                                                      Icons
                                                          .photo_library_outlined,
                                                      size: 17,
                                                    ),
                                                    label: const Text(
                                                      'Pilih Galeri',
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor:
                                                          primaryGreen,
                                                      side: BorderSide(
                                                        color: borderCol,
                                                      ),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            vertical: 11,
                                                          ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              12,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),

                                      const SizedBox(height: 12),
                                      Container(
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF18221B)
                                              : LaporanColors.fieldFill,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(color: borderCol),
                                        ),
                                        child: SwitchListTile.adaptive(
                                          dense: true,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 2,
                                              ),
                                          activeThumbColor: primaryGreen,
                                          secondary: Icon(
                                            Icons.location_on_outlined,
                                            color: usePhotoGeolocation
                                                ? primaryGreen
                                                : textSecondary,
                                            size: 20,
                                          ),
                                          title: Text(
                                            'Tambahkan Lokasi GPS (Opsional)',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: textPrimary,
                                            ),
                                          ),
                                          subtitle: Text(
                                            'Sertakan koordinat GPS & alamat pada foto jika diperlukan',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: textSecondary,
                                            ),
                                          ),
                                          value: usePhotoGeolocation,
                                          onChanged: isGettingPhotoGeo
                                              ? null
                                              : (val) =>
                                                    applyPhotoGeolocation(val),
                                        ),
                                      ),

                                      // Lampiran Dokumen Pendukung (Opsional - Supabase Storage)
                                      const SizedBox(height: 16),
                                      Divider(height: 1, color: borderCol),
                                      const SizedBox(height: 14),
                                      Text(
                                        'Dokumen Pendukung Laporan (Opsional)',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Lampirkan berkas PDF, Word (.doc/.docx), Excel (.xls/.xlsx), atau CSV/TXT (maks. 20 MB).',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      if (pickedDocBytes != null &&
                                          pickedDocName != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF18221B)
                                                : const Color(0xFFF2F7F0),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            border: Border.all(
                                              color: borderCol,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.description_outlined,
                                                color: primaryGreen,
                                                size: 20,
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      pickedDocName!,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: textPrimary,
                                                      ),
                                                    ),
                                                    Text(
                                                      '${(pickedDocBytes!.length / 1024).toStringAsFixed(1)} KB',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              IconButton(
                                                onPressed: isSubmittingForm
                                                    ? null
                                                    : () {
                                                        setModalState(() {
                                                          pickedDocBytes = null;
                                                          pickedDocName = null;
                                                        });
                                                      },
                                                icon: const Icon(
                                                  Icons.close_rounded,
                                                  color: Colors.red,
                                                  size: 18,
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      else
                                        SizedBox(
                                          width: double.infinity,
                                          child: OutlinedButton.icon(
                                            onPressed: isSubmittingForm
                                                ? null
                                                : () async {
                                                    try {
                                                      final res =
                                                          await FilePicker
                                                              .platform
                                                              .pickFiles(
                                                                type: FileType
                                                                    .custom,
                                                                allowedExtensions:
                                                                    const [
                                                                      'pdf',
                                                                      'doc',
                                                                      'docx',
                                                                      'xls',
                                                                      'xlsx',
                                                                      'csv',
                                                                      'txt',
                                                                    ],
                                                                withData: true,
                                                              );
                                                      if (res == null ||
                                                          res.files.isEmpty) {
                                                        return;
                                                      }
                                                      final picked =
                                                          res.files.single;
                                                      Uint8List? bytes =
                                                          picked.bytes;
                                                      if (bytes == null &&
                                                          !kIsWeb &&
                                                          picked.path != null &&
                                                          picked
                                                              .path!
                                                              .isNotEmpty) {
                                                        bytes = await File(
                                                          picked.path!,
                                                        ).readAsBytes();
                                                      }
                                                      if (bytes == null ||
                                                          bytes.isEmpty) {
                                                        return;
                                                      }
                                                      if (bytes.length >
                                                          20 * 1024 * 1024) {
                                                        if (sheetContext
                                                            .mounted) {
                                                          showTopFrontNotification(
                                                            sheetContext,
                                                            message:
                                                                'Ukuran dokumen maksimal 20 MB.',
                                                            isError: true,
                                                          );
                                                        }
                                                        return;
                                                      }
                                                      if (!sheetContext
                                                          .mounted) {
                                                        return;
                                                      }
                                                      setModalState(() {
                                                        pickedDocBytes = bytes;
                                                        pickedDocName =
                                                            picked.name;
                                                      });
                                                    } catch (e) {
                                                      if (sheetContext
                                                          .mounted) {
                                                        showTopFrontNotification(
                                                          sheetContext,
                                                          message:
                                                              'Gagal memilih dokumen: $e',
                                                          isError: true,
                                                        );
                                                      }
                                                    }
                                                  },
                                            icon: const Icon(
                                              Icons.attach_file_rounded,
                                              size: 17,
                                            ),
                                            label: const Text(
                                              'Lampirkan Dokumen (PDF / Word / Excel)',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: primaryGreen,
                                              side: BorderSide(
                                                color: borderCol,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 11,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),

                                if (uploadProgress != null) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: borderCol),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                uploadProgressLabel ??
                                                    'Mengunggah lampiran...',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: textPrimary,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              '${(uploadProgress! * 100).round()}%',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                                color: primaryGreen,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: uploadProgress,
                                            minHeight: 6,
                                            color: primaryGreen,
                                            backgroundColor: borderCol,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],

                                // Banner Status / Notifikasi Transisi di Bawah Kartu Form
                                AnimatedSize(
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutCubic,
                                  child: inlineStatusMessage == null
                                      ? const SizedBox.shrink()
                                      : Padding(
                                          padding: const EdgeInsets.only(
                                            top: 14,
                                          ),
                                          child: TweenAnimationBuilder<double>(
                                            key: ValueKey(inlineStatusMessage),
                                            tween: Tween(begin: 0.0, end: 1.0),
                                            duration: const Duration(
                                              milliseconds: 320,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            builder: (context, value, child) {
                                              return Opacity(
                                                opacity: value,
                                                child: Transform.translate(
                                                  offset: Offset(
                                                    0,
                                                    12 * (1 - value),
                                                  ),
                                                  child: child,
                                                ),
                                              );
                                            },
                                            child: Container(
                                              width: double.infinity,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 14,
                                                    vertical: 12,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: inlineStatusIsError
                                                    ? Colors.red.withValues(
                                                        alpha: 0.12,
                                                      )
                                                    : LaporanColors.primary
                                                          .withValues(
                                                            alpha: 0.12,
                                                          ),
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                border: Border.all(
                                                  color: inlineStatusIsError
                                                      ? Colors.red.withValues(
                                                          alpha: 0.45,
                                                        )
                                                      : LaporanColors.primary
                                                            .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Icon(
                                                        inlineStatusIsError
                                                            ? Icons
                                                                  .error_outline_rounded
                                                            : Icons
                                                                  .check_circle_rounded,
                                                        color:
                                                            inlineStatusIsError
                                                            ? Colors
                                                                  .red
                                                                  .shade700
                                                            : primaryGreen,
                                                        size: 20,
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: Text(
                                                          inlineStatusMessage!,
                                                          style: TextStyle(
                                                            fontSize: 12.8,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color:
                                                                inlineStatusIsError
                                                                ? Colors
                                                                      .red
                                                                      .shade700
                                                                : primaryGreen,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  if (pendingRetryReportId !=
                                                          null &&
                                                      (retryPhotoPending ||
                                                          retryDocPending)) ...[
                                                    const SizedBox(height: 10),
                                                    SizedBox(
                                                      width: double.infinity,
                                                      child: OutlinedButton.icon(
                                                        onPressed:
                                                            isSubmittingForm
                                                            ? null
                                                            : () async {
                                                                final prefs =
                                                                    await SharedPreferences.getInstance();
                                                                final token =
                                                                    prefs.getString(
                                                                      'token',
                                                                    ) ??
                                                                    '';
                                                                if (token
                                                                    .isEmpty) {
                                                                  return;
                                                                }
                                                                setModalState(() {
                                                                  isSubmittingForm =
                                                                      true;
                                                                  uploadProgress =
                                                                      0.05;
                                                                  uploadProgressLabel =
                                                                      'Mengunggah ulang lampiran...';
                                                                });
                                                                bool ok = true;
                                                                String errText =
                                                                    '';
                                                                if (retryPhotoPending &&
                                                                    pickedPhotoBytes !=
                                                                        null) {
                                                                  try {
                                                                    final pRes = await LaporanService.uploadReportPhoto(
                                                                      token:
                                                                          token,
                                                                      reportId:
                                                                          pendingRetryReportId!,
                                                                      photoBytes:
                                                                          pickedPhotoBytes!,
                                                                      filename:
                                                                          pickedPhotoFilename ??
                                                                          'foto_laporan.jpg',
                                                                      latitude:
                                                                          double.tryParse(
                                                                            latCtrl.text.trim(),
                                                                          ),
                                                                      longitude:
                                                                          double.tryParse(
                                                                            lngCtrl.text.trim(),
                                                                          ),
                                                                      address: reverseGeocodedAddress.isNotEmpty
                                                                          ? reverseGeocodedAddress
                                                                          : lokasiCtrl.text.trim(),
                                                                      onProgress:
                                                                          (p) {
                                                                            if (sheetContext.mounted) {
                                                                              setModalState(() {
                                                                                uploadProgress = p;
                                                                                uploadProgressLabel = 'Mengunggah ulang foto...';
                                                                              });
                                                                            }
                                                                          },
                                                                    );
                                                                    if (pRes.statusCode ==
                                                                            200 ||
                                                                        pRes.statusCode ==
                                                                            201) {
                                                                      retryPhotoPending =
                                                                          false;
                                                                    } else {
                                                                      ok = false;
                                                                      errText = LaporanService.extractErrorMessage(
                                                                        pRes,
                                                                      );
                                                                    }
                                                                  } catch (e) {
                                                                    ok = false;
                                                                    errText = LaporanService.friendlyErrorMessage(
                                                                      e,
                                                                    );
                                                                  }
                                                                }
                                                                if (retryDocPending &&
                                                                    pickedDocBytes !=
                                                                        null &&
                                                                    pickedDocName !=
                                                                        null) {
                                                                  try {
                                                                    final dRes = await LaporanService.uploadReportFile(
                                                                      token:
                                                                          token,
                                                                      reportId:
                                                                          pendingRetryReportId!,
                                                                      fileBytes:
                                                                          pickedDocBytes!,
                                                                      filename:
                                                                          pickedDocName!,
                                                                      onProgress:
                                                                          (p) {
                                                                            if (sheetContext.mounted) {
                                                                              setModalState(() {
                                                                                uploadProgress = p;
                                                                                uploadProgressLabel = 'Mengunggah ulang dokumen...';
                                                                              });
                                                                            }
                                                                          },
                                                                    );
                                                                    if (dRes.statusCode ==
                                                                            200 ||
                                                                        dRes.statusCode ==
                                                                            201) {
                                                                      retryDocPending =
                                                                          false;
                                                                    } else {
                                                                      ok = false;
                                                                      errText = LaporanService.extractErrorMessage(
                                                                        dRes,
                                                                      );
                                                                    }
                                                                  } catch (e) {
                                                                    ok = false;
                                                                    errText = LaporanService.friendlyErrorMessage(
                                                                      e,
                                                                    );
                                                                  }
                                                                }
                                                                await onReportSaved();
                                                                if (!sheetContext
                                                                    .mounted) {
                                                                  return;
                                                                }
                                                                setModalState(() {
                                                                  isSubmittingForm =
                                                                      false;
                                                                  uploadProgress =
                                                                      null;
                                                                  uploadProgressLabel =
                                                                      null;
                                                                  if (ok) {
                                                                    pendingRetryReportId =
                                                                        null;
                                                                    inlineStatusIsError =
                                                                        false;
                                                                    inlineStatusMessage =
                                                                        'Lampiran berhasil diunggah ulang!';
                                                                  } else {
                                                                    inlineStatusIsError =
                                                                        true;
                                                                    inlineStatusMessage =
                                                                        'Upload ulang masih gagal: $errText';
                                                                  }
                                                                });
                                                                if (ok &&
                                                                    sheetContext
                                                                        .mounted) {
                                                                  Navigator.pop(
                                                                    sheetContext,
                                                                  );
                                                                  if (context
                                                                      .mounted) {
                                                                    showTopFrontNotification(
                                                                      context,
                                                                      message:
                                                                          'Lampiran laporan berhasil diunggah ulang.',
                                                                    );
                                                                  }
                                                                }
                                                              },
                                                        icon: const Icon(
                                                          Icons.refresh_rounded,
                                                          size: 17,
                                                        ),
                                                        label: const Text(
                                                          'Coba Upload Ulang Lampiran',
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                        style: OutlinedButton.styleFrom(
                                                          foregroundColor:
                                                              Colors
                                                                  .red
                                                                  .shade700,
                                                          side: BorderSide(
                                                            color: Colors
                                                                .red
                                                                .shade400,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),

                    // ── FOOTER TOMBOL AKSI TETAP DI BAWAH ──
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        14,
                        20,
                        MediaQuery.of(sheetContext).viewInsets.bottom + 18,
                      ),
                      decoration: BoxDecoration(
                        color: cardBg,
                        border: Border(top: BorderSide(color: borderCol)),
                      ),
                      child: isPreviewOnly
                          ? SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => Navigator.pop(sheetContext),
                                icon: const Icon(Icons.check_rounded),
                                label: const Text('Tutup Pratinjau Form User'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF245C3A),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                              ),
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: isSubmittingForm
                                        ? null
                                        : () async {
                                            if (isMonitoringReport) {
                                              syncMonitoringToIsi(
                                                formattedDateApi,
                                              );
                                            } else if (existing == null &&
                                                templateFields.isNotEmpty) {
                                              syncTemplateFieldsToIsi();
                                            }
                                            if (judulCtrl.text.trim().isEmpty) {
                                              const msg =
                                                  'Judul kegiatan wajib diisi terlebih dahulu.';
                                              setModalState(() {
                                                inlineStatusMessage = msg;
                                                inlineStatusIsError = true;
                                              });
                                              scrollFormToBottom();
                                              showTopFrontNotification(
                                                sheetContext,
                                                message: msg,
                                                isError: true,
                                              );
                                              return;
                                            }
                                            setModalState(() {
                                              isSubmittingForm = true;
                                              inlineStatusMessage =
                                                  'Menyimpan draft laporan...';
                                              inlineStatusIsError = false;
                                            });
                                            scrollFormToBottom();
                                            try {
                                              await _handleSubmit(
                                                context: sheetContext,
                                                parentContext: context,
                                                jenisLaporan: jenisLaporan,
                                                existing: existing,
                                                judulCtrl: judulCtrl,
                                                isiCtrl: isiCtrl,
                                                lokasiCtrl: lokasiCtrl,
                                                latCtrl: latCtrl,
                                                lngCtrl: lngCtrl,
                                                addressGeolokasi:
                                                    reverseGeocodedAddress,
                                                customActivityDate:
                                                    formattedDateApi,
                                                status: 'Draft',
                                                monitoringData:
                                                    isMonitoringReport
                                                    ? buildMonitoringPayloadMap()
                                                    : null,
                                                reportTemplateId:
                                                    resolvedTemplateId,
                                                dynamicData: isMonitoringReport
                                                    ? null
                                                    : buildDynamicDataMap(),
                                                onReportSaved: onReportSaved,
                                                closeOnSuccess: true,
                                                photoBytes: pickedPhotoBytes,
                                                photoFilename:
                                                    pickedPhotoFilename,
                                                existingPhotoUrl:
                                                    existingPhotoUrl,
                                                photoLatitude:
                                                    usePhotoGeolocation
                                                    ? double.tryParse(
                                                        photoGeoLat ?? '',
                                                      )
                                                    : null,
                                                photoLongitude:
                                                    usePhotoGeolocation
                                                    ? double.tryParse(
                                                        photoGeoLng ?? '',
                                                      )
                                                    : null,
                                                photoAddress:
                                                    usePhotoGeolocation &&
                                                        photoGeoAddress
                                                            .isNotEmpty
                                                    ? photoGeoAddress
                                                    : null,
                                                documentBytes: pickedDocBytes,
                                                documentFilename: pickedDocName,
                                                onProgress: (prog, label) {
                                                  if (sheetContext.mounted) {
                                                    setModalState(() {
                                                      uploadProgress = prog;
                                                      uploadProgressLabel =
                                                          label;
                                                    });
                                                  }
                                                },
                                                onUploadRetryRequired:
                                                    (repId, pPend, dPend) {
                                                      if (sheetContext
                                                          .mounted) {
                                                        setModalState(() {
                                                          pendingRetryReportId =
                                                              repId;
                                                          retryPhotoPending =
                                                              pPend;
                                                          retryDocPending =
                                                              dPend;
                                                        });
                                                      }
                                                    },
                                                onStatusFeedback: (msg, isErr) {
                                                  if (sheetContext.mounted) {
                                                    setModalState(() {
                                                      inlineStatusMessage = msg;
                                                      inlineStatusIsError =
                                                          isErr;
                                                      if (!isErr) {
                                                        allowFormPop = true;
                                                      }
                                                      uploadProgress = null;
                                                      uploadProgressLabel =
                                                          null;
                                                    });
                                                    scrollFormToBottom();
                                                  }
                                                },
                                              );
                                            } finally {
                                              if (sheetContext.mounted) {
                                                setModalState(() {
                                                  isSubmittingForm = false;
                                                });
                                              }
                                            }
                                          },
                                    icon: const Icon(
                                      Icons.save_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Simpan Draft'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: primaryGreen,
                                      side: BorderSide(color: primaryGreen),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                        horizontal: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 2,
                                  child: ElevatedButton.icon(
                                    onPressed: isSubmittingForm
                                        ? null
                                        : () async {
                                            if (isMonitoringReport) {
                                              String? validationErr;
                                              final parsedTarget =
                                                  MonitoringCalculator.parseNumber(
                                                    targetValueCtrl.text,
                                                  );
                                              final parsedActual =
                                                  MonitoringCalculator.parseNumber(
                                                    actualValueCtrl.text,
                                                  );
                                              if (judulCtrl.text.trim().isEmpty) {
                                                validationErr =
                                                    'Judul monitoring wajib diisi.';
                                              } else if (activityNameCtrl.text
                                                      .trim()
                                                      .isEmpty ||
                                                  monitoringPeriodCtrl.text
                                                      .trim()
                                                      .isEmpty ||
                                                  officerNameCtrl.text
                                                      .trim()
                                                      .isEmpty) {
                                                validationErr =
                                                    'Nama kegiatan, periode monitoring, dan petugas pelaksana wajib diisi.';
                                              } else if (parsedTarget == null ||
                                                  parsedTarget <= 0 ||
                                                  targetPeriodCtrl.text
                                                      .trim()
                                                      .isEmpty) {
                                                validationErr =
                                                    'Target kegiatan (> 0) dan periode target wajib diisi.';
                                              } else if (selectedTargetUnit ==
                                                      'Lainnya' &&
                                                  customUnitCtrl.text
                                                      .trim()
                                                      .isEmpty) {
                                                validationErr =
                                                    'Masukkan satuan target kustom terlebih dahulu.';
                                              } else if (parsedActual == null ||
                                                  parsedActual < 0) {
                                                validationErr =
                                                    'Hasil aktual wajib diisi angka >= 0 secara manual.';
                                              } else if (fieldFactsCtrl.text
                                                      .trim()
                                                      .isEmpty ||
                                                  obstaclesCtrl.text
                                                      .trim()
                                                      .isEmpty ||
                                                  recommendationsCtrl.text
                                                      .trim()
                                                      .isEmpty ||
                                                  followUpPlanCtrl.text
                                                      .trim()
                                                      .isEmpty) {
                                                validationErr =
                                                    'Lengkapi fakta lapangan, kendala, rekomendasi, dan rencana tindak lanjut.';
                                              }
                                              if (validationErr != null) {
                                                setModalState(() {
                                                  inlineStatusMessage =
                                                      validationErr;
                                                  inlineStatusIsError = true;
                                                });
                                                scrollFormToBottom();
                                                showTopFrontNotification(
                                                  sheetContext,
                                                  message: validationErr,
                                                  isError: true,
                                                );
                                                return;
                                              }
                                              syncMonitoringToIsi(
                                                formattedDateApi,
                                              );
                                            } else {
                                              if (existing == null &&
                                                  templateFields.isNotEmpty) {
                                                syncTemplateFieldsToIsi();
                                              }
                                              if (judulCtrl.text.trim().isEmpty ||
                                                  isiCtrl.text.trim().isEmpty) {
                                                const msg =
                                                    'Lengkapi judul dan isi laporan sebelum menyelesaikan laporan.';
                                                setModalState(() {
                                                  inlineStatusMessage = msg;
                                                  inlineStatusIsError = true;
                                                });
                                                scrollFormToBottom();
                                                showTopFrontNotification(
                                                  sheetContext,
                                                  message: msg,
                                                  isError: true,
                                                );
                                                return;
                                              }
                                            }
                                            setModalState(() {
                                              isSubmittingForm = true;
                                              inlineStatusMessage = 'Mengirim dan menyelesaikan laporan...';
                                              inlineStatusIsError = false;
                                            });
                                            scrollFormToBottom();
                                            await _handleSubmit(
                                              context: sheetContext,
                                              parentContext: context,
                                              jenisLaporan: jenisLaporan,
                                              existing: existing,
                                              judulCtrl: judulCtrl,
                                              isiCtrl: isiCtrl,
                                              lokasiCtrl: lokasiCtrl,
                                              latCtrl: latCtrl,
                                              lngCtrl: lngCtrl,
                                              addressGeolokasi:
                                                  reverseGeocodedAddress,
                                              customActivityDate:
                                                  formattedDateApi,
                                              status: 'Selesai',
                                              monitoringData: isMonitoringReport
                                                  ? buildMonitoringPayloadMap()
                                                  : null,
                                              reportTemplateId:
                                                  resolvedTemplateId,
                                              dynamicData: isMonitoringReport
                                                  ? null
                                                  : buildDynamicDataMap(),
                                              onReportSaved: onReportSaved,
                                              closeOnSuccess: true,
                                              photoBytes: pickedPhotoBytes,
                                              photoFilename:
                                                  pickedPhotoFilename,
                                              existingPhotoUrl:
                                                  existingPhotoUrl,
                                              photoLatitude: usePhotoGeolocation
                                                  ? double.tryParse(
                                                      photoGeoLat ?? '',
                                                    )
                                                  : null,
                                              photoLongitude:
                                                  usePhotoGeolocation
                                                  ? double.tryParse(
                                                      photoGeoLng ?? '',
                                                    )
                                                  : null,
                                              photoAddress:
                                                  usePhotoGeolocation &&
                                                      photoGeoAddress.isNotEmpty
                                                  ? photoGeoAddress
                                                  : null,
                                              documentBytes: pickedDocBytes,
                                              documentFilename: pickedDocName,
                                              onProgress: (prog, label) {
                                                if (sheetContext.mounted) {
                                                  setModalState(() {
                                                    uploadProgress = prog;
                                                    uploadProgressLabel = label;
                                                  });
                                                }
                                              },
                                              onUploadRetryRequired:
                                                  (repId, pPend, dPend) {
                                                    if (sheetContext.mounted) {
                                                      setModalState(() {
                                                        pendingRetryReportId =
                                                            repId;
                                                        retryPhotoPending =
                                                            pPend;
                                                        retryDocPending = dPend;
                                                      });
                                                    }
                                                  },
                                              onStatusFeedback: (msg, isErr) {
                                                if (sheetContext.mounted) {
                                                  setModalState(() {
                                                    inlineStatusMessage = msg;
                                                    inlineStatusIsError = isErr;
                                                    isSubmittingForm = false;
                                                    if (!isErr) {
                                                      allowFormPop = true;
                                                    }
                                                    uploadProgress = null;
                                                    uploadProgressLabel = null;
                                                  });
                                                  scrollFormToBottom();
                                                }
                                              },
                                            );
                                          },
                                    icon: isSubmittingForm
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.check_circle_outline,
                                            size: 18,
                                          ),
                                    label: Text(
                                      isSubmittingForm
                                          ? 'Memproses...'
                                          : 'Selesaikan Laporan',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF245C3A),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                        horizontal: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          );
        },
      );
    },
  );
  for (final entry in formChangeListeners.entries) {
    entry.key.removeListener(entry.value);
  }
}

// ---------------------------------------------------------------------------
// 3. Editor Template Laporan Admin (3 Tab Rapi + Drag-and-Drop Fields + Supabase Sync)
// ---------------------------------------------------------------------------

Future<void> _showFieldConfigModal(
  BuildContext context, {
  Map<String, dynamic>? initialConfig,
  required void Function(Map<String, dynamic> config) onSave,
}) async {
  final isEdit = initialConfig != null;
  final labelCtrl = TextEditingController(
    text: initialConfig?['label']?.toString() ?? '',
  );
  final placeholderCtrl = TextEditingController(
    text: initialConfig?['placeholder']?.toString() ?? '',
  );
  final descCtrl = TextEditingController(
    text: initialConfig?['description']?.toString() ?? '',
  );
  final newOptionCtrl = TextEditingController();

  String selectedType = initialConfig?['type']?.toString() ?? 'text';
  bool isRequired = initialConfig?['required'] != false;
  final List<String> options = (initialConfig?['options'] is List)
      ? (initialConfig!['options'] as List).map((e) => e.toString()).toList()
      : <String>[];

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
          final primaryGreen = isDark
              ? const Color(0xFF81C784)
              : const Color(0xFF245C3A);
          final textPrimary = isDark ? Colors.white : const Color(0xFF24352A);
          final textSecondary = isDark
              ? Colors.white70
              : const Color(0xFF6E7A72);
          final softBg = isDark
              ? const Color(0xFF18221B)
              : const Color(0xFFF2F7F0);
          final borderCol = isDark
              ? const Color(0xFF2E3D34)
              : const Color(0xFFE2EAE3);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              18,
              22,
              MediaQuery.of(modalCtx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(child: _DragHandle()),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: primaryGreen.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          isEdit
                              ? Icons.edit_note_rounded
                              : Icons.add_circle_outline_rounded,
                          color: primaryGreen,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          isEdit
                              ? 'Ubah Kolom Isian'
                              : 'Tambah Kolom Isian Baru',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(modalCtx),
                        icon: Icon(Icons.close_rounded, color: textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: labelCtrl,
                    style: TextStyle(color: textPrimary, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: 'Nama / Label Kolom *',
                      hintText: 'Misal: Luas Area Tanam (Ha)',
                      filled: true,
                      fillColor: softBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedType,
                    dropdownColor: isDark
                        ? const Color(0xFF1E2822)
                        : Colors.white,
                    style: TextStyle(color: textPrimary, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: 'Tipe Input',
                      filled: true,
                      fillColor: softBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'text',
                        child: Text('Teks Singkat (1 baris)'),
                      ),
                      DropdownMenuItem(
                        value: 'textarea',
                        child: Text('Area Teks / Paragraf (Multi-baris)'),
                      ),
                      DropdownMenuItem(
                        value: 'number',
                        child: Text('Angka / Numerik (Jumlah / Luas)'),
                      ),
                      DropdownMenuItem(
                        value: 'date',
                        child: Text('Tanggal (Pilihan Kalender)'),
                      ),
                      DropdownMenuItem(
                        value: 'time',
                        child: Text('Waktu (Pilihan Jam)'),
                      ),
                      DropdownMenuItem(
                        value: 'dropdown',
                        child: Text('Pilihan Dropdown (Daftar Opsi)'),
                      ),
                      DropdownMenuItem(
                        value: 'checkbox',
                        child: Text('Checkbox (Ya / Tidak)'),
                      ),
                      DropdownMenuItem(
                        value: 'location',
                        child: Text('Lokasi / Koordinat'),
                      ),
                      DropdownMenuItem(
                        value: 'photo',
                        child: Text('Foto Dokumentasi'),
                      ),
                      DropdownMenuItem(
                        value: 'file',
                        child: Text('File Dokumen'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedType = val);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: placeholderCtrl,
                    style: TextStyle(color: textPrimary, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: 'Placeholder / Contoh Isian',
                      hintText: 'Misal: Contoh: 2.5 Ha / Blok Pasir Angin',
                      filled: true,
                      fillColor: softBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    style: TextStyle(color: textPrimary, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: 'Deskripsi / Petunjuk untuk Pegawai',
                      hintText:
                          'Misal: Tuliskan nama blok lokasi penanaman bibit',
                      filled: true,
                      fillColor: softBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: const Color(0xFF245C3A),
                    title: Text(
                      'Wajib Diisi (Required)',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Pegawai harus mengisi kolom ini sebelum dapat mengirim laporan',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    value: isRequired,
                    onChanged: (val) => setModalState(() => isRequired = val),
                  ),
                  if (selectedType == 'dropdown') ...[
                    const Divider(),
                    Text(
                      'Daftar Pilihan Opsi Dropdown:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: newOptionCtrl,
                            style: TextStyle(color: textPrimary, fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Ketik nama opsi pilihan...',
                              filled: true,
                              fillColor: softBg,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: borderCol),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: borderCol),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF245C3A),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () {
                            final opt = newOptionCtrl.text.trim();
                            if (opt.isNotEmpty && !options.contains(opt)) {
                              setModalState(() {
                                options.add(opt);
                                newOptionCtrl.clear();
                              });
                            }
                          },
                          child: const Text('Tambah'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: options.map((opt) {
                        return Chip(
                          label: Text(
                            opt,
                            style: TextStyle(fontSize: 12, color: textPrimary),
                          ),
                          backgroundColor: softBg,
                          deleteIcon: const Icon(Icons.close_rounded, size: 16),
                          onDeleted: () {
                            setModalState(() => options.remove(opt));
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(modalCtx),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF245C3A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            final label = labelCtrl.text.trim();
                            if (label.isEmpty) {
                              ScaffoldMessenger.of(modalCtx).showSnackBar(
                                const SnackBar(
                                  content: Text('Nama kolom wajib diisi.'),
                                ),
                              );
                              return;
                            }
                            final config = {
                              'id':
                                  initialConfig?['id'] ??
                                  'f_${DateTime.now().microsecondsSinceEpoch}',
                              'label': label,
                              'type': selectedType,
                              'placeholder': placeholderCtrl.text.trim(),
                              'description': descCtrl.text.trim(),
                              'required': isRequired,
                              'options': options,
                            };
                            Navigator.pop(modalCtx);
                            onSave(config);
                          },
                          child: const Text('Simpan Kolom'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> showAdminTemplateEditor(
  BuildContext context, {
  Map<String, dynamic>? existingTemplate,
  required Future<void> Function(Map<String, dynamic> savedTemplate) onSaved,
}) async {
  final isEditing = existingTemplate != null;

  final titleCtrl = TextEditingController(
    text: existingTemplate?['title']?.toString() ?? '',
  );
  final categoryCtrl = TextEditingController(
    text: existingTemplate?['category']?.toString() ?? 'Penyuluhan',
  );
  final descCtrl = TextEditingController(
    text: existingTemplate?['description']?.toString() ?? '',
  );
  final defaultTitleCtrl = TextEditingController(
    text: existingTemplate?['defaultTitle']?.toString() ?? '',
  );
  final bodyCtrl = TextEditingController(
    text: existingTemplate?['templateBody']?.toString() ?? '',
  );

  String selectedIconKey = existingTemplate?['iconKey']?.toString() ?? 'groups';
  String sampleFileName = existingTemplate?['sampleFileName']?.toString() ?? '';
  bool requirePhoto = existingTemplate?['requirePhoto'] == true;
  bool requireLocation = existingTemplate?['requireLocation'] == true;
  bool isExtractingFile = false;

  int activeStepTab = 0;

  final List<Map<String, dynamic>> fieldsConfig = [];
  if (existingTemplate?['fields_config'] is List) {
    for (final item in (existingTemplate!['fields_config'] as List)) {
      if (item is Map) {
        fieldsConfig.add({
          'id': (item['id'] ?? 'f_${DateTime.now().microsecondsSinceEpoch}')
              .toString(),
          'label': (item['label'] ?? item['name'] ?? '').toString(),
          'type': (item['type'] ?? 'text').toString(),
          'placeholder': (item['placeholder'] ?? '').toString(),
          'description': (item['description'] ?? '').toString(),
          'required': item['required'] != false,
          'options': (item['options'] is List)
              ? (item['options'] as List).map((o) => o.toString()).toList()
              : <String>[],
        });
      }
    }
  }

  if (fieldsConfig.isEmpty) {
    final rawFields =
        (existingTemplate?['fields'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>[
          'Kelompok Tani Hutan (KTH) / Sasaran',
          'Materi / Pokok Kegiatan',
          'Jumlah Peserta (Orang)',
          'Hasil & Tindak Lanjut',
        ];
    for (final f in rawFields) {
      final isLong =
          f.toLowerCase().contains('hasil') ||
          f.toLowerCase().contains('uraian') ||
          f.toLowerCase().contains('kondisi') ||
          f.toLowerCase().contains('tindak');
      final isNum =
          f.toLowerCase().contains('jumlah') ||
          f.toLowerCase().contains('luas');
      fieldsConfig.add({
        'id': 'f_${f.replaceAll(RegExp(r'\W+'), '_').toLowerCase()}',
        'label': f,
        'type': isLong ? 'textarea' : (isNum ? 'number' : 'text'),
        'placeholder': 'Isi $f...',
        'description': '',
        'required': true,
        'options': <String>[],
      });
    }
  }

  void regenerateTemplateBodyFromFields() {
    final titleText = titleCtrl.text.trim().isEmpty
        ? 'LAPORAN KEGIATAN LAPANGAN'
        : titleCtrl.text.trim().toUpperCase();
    final buffer = StringBuffer();
    buffer.writeln(titleText);
    buffer.writeln('Cabang Dinas Kehutanan Wilayah V\n');
    for (int i = 0; i < fieldsConfig.length; i++) {
      final f = fieldsConfig[i]['label'] ?? '';
      buffer.writeln('${i + 1}. $f : {{$f}}');
    }
    bodyCtrl.text = buffer.toString().trim();
  }

  if (!isEditing && bodyCtrl.text.trim().isEmpty) {
    regenerateTemplateBodyFromFields();
  }

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (sheetCtx, setModalState) {
          final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
          final sheetBg = isDark
              ? const Color(0xFF141C17)
              : const Color(0xFFF6F8F5);
          final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
          final softBg = isDark
              ? const Color(0xFF18221B)
              : const Color(0xFFF2F7F0);
          final borderCol = isDark
              ? const Color(0xFF2E3D34)
              : const Color(0xFFE2EAE3);
          final primaryGreen = isDark
              ? const Color(0xFF81C784)
              : const Color(0xFF245C3A);
          final textPrimary = isDark ? Colors.white : const Color(0xFF24352A);
          final textSecondary = isDark
              ? Colors.white70
              : const Color(0xFF6E7A72);

          Future<void> pickAndExtractSampleFile() async {
            setModalState(() => isExtractingFile = true);
            try {
              final result = await FilePicker.platform.pickFiles(
                type: FileType.custom,
                allowedExtensions: ['docx', 'doc', 'pdf', 'txt'],
                withData: true,
              );

              if (result != null && result.files.isNotEmpty) {
                final picked = result.files.single;
                Uint8List? fileBytes = picked.bytes;

                if (fileBytes == null &&
                    !kIsWeb &&
                    picked.path != null &&
                    picked.path!.isNotEmpty) {
                  try {
                    fileBytes = await File(picked.path!).readAsBytes();
                  } catch (_) {}
                }

                final extracted =
                    ReportTemplateManager.extractTemplateFromSampleFile(
                      fileName: picked.name,
                      bytes: fileBytes,
                    );

                setModalState(() {
                  sampleFileName = picked.name;
                  if (titleCtrl.text.trim().isEmpty || !isEditing) {
                    titleCtrl.text = (extracted['title'] ?? '').toString();
                  }
                  categoryCtrl.text = (extracted['category'] ?? 'Penyuluhan')
                      .toString();
                  selectedIconKey = (extracted['iconKey'] ?? 'groups')
                      .toString();
                  defaultTitleCtrl.text = (extracted['defaultTitle'] ?? '')
                      .toString();
                  descCtrl.text = (extracted['description'] ?? '').toString();

                  final extFields =
                      (extracted['fields'] as List?)
                          ?.map((e) => e.toString())
                          .toList() ??
                      [];
                  if (extFields.isNotEmpty) {
                    fieldsConfig
                      ..clear()
                      ..addAll(
                        extFields.map(
                          (f) => {
                            'id':
                                'f_${f.replaceAll(RegExp(r'\W+'), '_').toLowerCase()}',
                            'label': f,
                            'type': 'text',
                            'placeholder': 'Isi $f...',
                            'description': '',
                            'required': true,
                            'options': <String>[],
                          },
                        ),
                      );
                  }
                  bodyCtrl.text = (extracted['templateBody'] ?? '').toString();
                });

                if (sheetCtx.mounted) {
                  ScaffoldMessenger.of(sheetCtx).showSnackBar(
                    SnackBar(
                      content: Text(
                        'File contoh "${picked.name}" berhasil dikonversi menjadi template (${fieldsConfig.length} bagian isian).',
                      ),
                      backgroundColor: const Color(0xFF245C3A),
                    ),
                  );
                }
              }
            } catch (e) {
              if (sheetCtx.mounted) {
                ScaffoldMessenger.of(sheetCtx).showSnackBar(
                  SnackBar(content: Text('Gagal membaca file contoh: $e')),
                );
              }
            } finally {
              if (sheetCtx.mounted) {
                setModalState(() => isExtractingFile = false);
              }
            }
          }

          final iconOptions = [
            ('groups', Icons.groups_outlined, 'Penyuluhan'),
            ('park', Icons.park_outlined, 'TRK / Rehab'),
            ('forest', Icons.forest_outlined, 'Monitoring'),
            ('event_note', Icons.event_note_outlined, 'Kegiatan'),
            ('warning', Icons.warning_amber_rounded, 'Kejadian'),
            ('eco', Icons.eco_outlined, 'Konservasi'),
          ];

          return Center(
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 720,
                maxHeight: MediaQuery.of(sheetCtx).size.height * 0.92,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(22, 14, 16, 14),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                        border: Border(bottom: BorderSide(color: borderCol)),
                      ),
                      child: Column(
                        children: [
                          const _DragHandle(),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF26352B)
                                      : const Color(0xFFE8F2E8),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  Icons.edit_document,
                                  color: primaryGreen,
                                  size: 25,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isEditing
                                          ? 'Atur Template: ${existingTemplate['title']}'
                                          : 'Buat Template Jenis Laporan Baru',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Unggah file contoh laporan atau sesuaikan bagian form yang wajib diisi pegawai.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.pop(sheetCtx),
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: softBg,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(color: borderCol),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _StepTabButton(
                                    label: '1. Contoh & Info',
                                    icon: Icons.upload_file_rounded,
                                    isSelected: activeStepTab == 0,
                                    onTap: () =>
                                        setModalState(() => activeStepTab = 0),
                                  ),
                                ),
                                Expanded(
                                  child: _StepTabButton(
                                    label:
                                        '2. Form User (${fieldsConfig.length})',
                                    icon: Icons.fact_check_outlined,
                                    isSelected: activeStepTab == 1,
                                    onTap: () =>
                                        setModalState(() => activeStepTab = 1),
                                  ),
                                ),
                                Expanded(
                                  child: _StepTabButton(
                                    label: '3. Naskah Template',
                                    icon: Icons.article_outlined,
                                    isSelected: activeStepTab == 2,
                                    onTap: () =>
                                        setModalState(() => activeStepTab = 2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth >= 500;

                            if (activeStepTab == 0) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(18),
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: primaryGreen.withValues(
                                          alpha: 0.4,
                                        ),
                                        width: 1.3,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 44,
                                              height: 44,
                                              decoration: BoxDecoration(
                                                color: primaryGreen.withValues(
                                                  alpha: 0.14,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                              ),
                                              child: Icon(
                                                Icons.auto_fix_high_rounded,
                                                color: primaryGreen,
                                                size: 22,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Konversi dari File Contoh Laporan',
                                                    style: TextStyle(
                                                      fontSize: 15.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    'Unggah file contoh (.docx, .doc, .pdf, atau .txt) untuk diekstrak otomatis menjadi template & form user.',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 14),
                                        if (sampleFileName.isNotEmpty)
                                          Container(
                                            margin: const EdgeInsets.only(
                                              bottom: 12,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            decoration: BoxDecoration(
                                              color: softBg,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: borderCol,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons
                                                      .check_circle_outline_rounded,
                                                  size: 18,
                                                  color: primaryGreen,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    'File Contoh Terpasang: $sampleFileName',
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: textPrimary,
                                                    ),
                                                  ),
                                                ),
                                                TextButton(
                                                  onPressed: () =>
                                                      setModalState(
                                                        () => activeStepTab = 1,
                                                      ),
                                                  child: const Text(
                                                    'Lihat Hasil Form →',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        SizedBox(
                                          width: double.infinity,
                                          child: OutlinedButton.icon(
                                            onPressed: isExtractingFile
                                                ? null
                                                : pickAndExtractSampleFile,
                                            icon: isExtractingFile
                                                ? SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: primaryGreen,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.upload_file_rounded,
                                                    size: 19,
                                                  ),
                                            label: Text(
                                              sampleFileName.isEmpty
                                                  ? 'Pilih File Contoh Laporan (.docx / .pdf / .txt)'
                                                  : 'Ganti File Contoh Laporan',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: primaryGreen,
                                              side: BorderSide(
                                                color: primaryGreen,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 13,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(18),
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: borderCol),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Identitas Jenis Laporan',
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w800,
                                            color: textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        if (isWide)
                                          Row(
                                            children: [
                                              Expanded(
                                                child: _SpaciousLabeledField(
                                                  controller: titleCtrl,
                                                  label: 'Nama Jenis Laporan',
                                                  hint: 'Contoh: Laporan Penyuluhan / Laporan TRK',
                                                  icon: Icons.badge_outlined,
                                                ),
                                              ),
                                              const SizedBox(width: 14),
                                              Expanded(
                                                child: _SpaciousLabeledField(
                                                  controller: categoryCtrl,
                                                  label: 'Kategori Laporan',
                                                  hint: 'Contoh: TRK & Rehabilitasi',
                                                  icon: Icons.category_outlined,
                                                ),
                                              ),
                                            ],
                                          )
                                        else ...[
                                          _SpaciousLabeledField(
                                            controller: titleCtrl,
                                            label: 'Nama Jenis Laporan',
                                            hint: 'Contoh: Laporan Penyuluhan / Laporan TRK',
                                            icon: Icons.badge_outlined,
                                          ),
                                          const SizedBox(height: 14),
                                          _SpaciousLabeledField(
                                            controller: categoryCtrl,
                                            label: 'Kategori Laporan',
                                            hint: 'Contoh: TRK & Rehabilitasi',
                                            icon: Icons.category_outlined,
                                          ),
                                        ],
                                        const SizedBox(height: 14),
                                        _SpaciousLabeledField(
                                          controller: defaultTitleCtrl,
                                          label: 'Judul Default pada Form User',
                                          hint: 'Contoh: Pelaksanaan Kegiatan TRK & Rehabilitasi Lahan',
                                          icon: Icons.title_rounded,
                                        ),
                                        const SizedBox(height: 14),
                                        _SpaciousLabeledField(
                                          controller: descCtrl,
                                          label: 'Deskripsi / Petunjuk Singkat untuk Pegawai',
                                          hint: 'Jelaskan kegunaan jenis laporan ini...',
                                          icon: Icons.info_outline_rounded,
                                          maxLines: 2,
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          'Pilih Ikon Template',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: iconOptions.map((opt) {
                                            final selected =
                                                selectedIconKey == opt.$1;
                                            return ChoiceChip(
                                              avatar: Icon(
                                                opt.$2,
                                                size: 16,
                                                color: selected
                                                    ? Colors.white
                                                    : primaryGreen,
                                              ),
                                              label: Text(opt.$3),
                                              selected: selected,
                                              showCheckmark: false,
                                              selectedColor: const Color(
                                                0xFF245C3A,
                                              ),
                                              labelStyle: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: selected
                                                    ? Colors.white
                                                    : textPrimary,
                                              ),
                                              onSelected: (_) => setModalState(
                                                () => selectedIconKey = opt.$1,
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }

                            if (activeStepTab == 1) {
                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Atur Kolom Isian untuk Pegawai',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                'Drag & drop untuk mengubah urutan. Klik icon edit untuk mengubah tipe, placeholder, atau opsi pilihan.',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        ElevatedButton.icon(
                                          onPressed: () {
                                            _showFieldConfigModal(
                                              sheetCtx,
                                              onSave: (newCol) {
                                                setModalState(() {
                                                  fieldsConfig.add(newCol);
                                                  regenerateTemplateBodyFromFields();
                                                });
                                              },
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Tambah'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF245C3A,
                                            ),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    ReorderableListView.builder(
                                      shrinkWrap: true,
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      itemCount: fieldsConfig.length,
                                      onReorder: (oldIdx, newIdx) {
                                        setModalState(() {
                                          if (newIdx > oldIdx) newIdx -= 1;
                                          final item = fieldsConfig.removeAt(
                                            oldIdx,
                                          );
                                          fieldsConfig.insert(newIdx, item);
                                          regenerateTemplateBodyFromFields();
                                        });
                                      },
                                      itemBuilder: (context, idx) {
                                        final f = fieldsConfig[idx];
                                        final fId = f['id'] ?? 'col_$idx';
                                        final fLabel =
                                            f['label']?.toString() ?? 'Kolom';
                                        final fType =
                                            f['type']?.toString() ?? 'text';
                                        final fReq = f['required'] != false;
                                        final fDesc = (f['description'] ?? '')
                                            .toString();
                                        final fOpts = (f['options'] is List)
                                            ? (f['options'] as List)
                                            : [];

                                        final typeLabel = switch (fType) {
                                          'textarea' => 'Paragraf',
                                          'number' => 'Angka',
                                          'date' => 'Tanggal',
                                          'time' => 'Waktu',
                                          'checkbox' => 'Checkbox',
                                          'location' => 'Lokasi',
                                          'photo' => 'Foto',
                                          'file' => 'Dokumen',
                                          'dropdown' =>
                                            'Pilihan (${fOpts.length})',
                                          _ => 'Teks',
                                        };

                                        return Container(
                                          key: ValueKey(fId),
                                          margin: const EdgeInsets.only(
                                            bottom: 8,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: softBg,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            border: Border.all(
                                              color: borderCol,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              ReorderableDragStartListener(
                                                index: idx,
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 6,
                                                      ),
                                                  child: Icon(
                                                    Icons
                                                        .drag_indicator_rounded,
                                                    color: textSecondary,
                                                    size: 20,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                width: 24,
                                                height: 24,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: primaryGreen
                                                      .withValues(alpha: 0.15),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Text(
                                                  '${idx + 1}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: primaryGreen,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      fLabel,
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: textPrimary,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Row(
                                                      children: [
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 5,
                                                                vertical: 1.5,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: primaryGreen
                                                                .withValues(
                                                                  alpha: 0.12,
                                                                ),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  5,
                                                                ),
                                                          ),
                                                          child: Text(
                                                            typeLabel,
                                                            style: TextStyle(
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color:
                                                                  primaryGreen,
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 5,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 5,
                                                                vertical: 1.5,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: fReq
                                                                ? Colors.red
                                                                      .withValues(
                                                                        alpha:
                                                                            0.12,
                                                                      )
                                                                : textSecondary
                                                                      .withValues(
                                                                        alpha:
                                                                            0.12,
                                                                      ),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  5,
                                                                ),
                                                          ),
                                                          child: Text(
                                                            fReq
                                                                ? 'Wajib'
                                                                : 'Opsional',
                                                            style: TextStyle(
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: fReq
                                                                  ? Colors.red
                                                                  : textSecondary,
                                                            ),
                                                          ),
                                                        ),
                                                        if (fDesc
                                                            .isNotEmpty) ...[
                                                          const SizedBox(
                                                            width: 6,
                                                          ),
                                                          Expanded(
                                                            child: Text(
                                                              fDesc,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 10.5,
                                                                color:
                                                                    textSecondary,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              IconButton(
                                                tooltip:
                                                    'Ubah Pengaturan Kolom',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: () {
                                                  _showFieldConfigModal(
                                                    sheetCtx,
                                                    initialConfig: f,
                                                    onSave: (updated) {
                                                      setModalState(() {
                                                        fieldsConfig[idx] =
                                                            updated;
                                                        regenerateTemplateBodyFromFields();
                                                      });
                                                    },
                                                  );
                                                },
                                                icon: Icon(
                                                  Icons.edit_outlined,
                                                  size: 18,
                                                  color: primaryGreen,
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Hapus Kolom',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: () {
                                                  setModalState(() {
                                                    fieldsConfig.removeAt(idx);
                                                    regenerateTemplateBodyFromFields();
                                                  });
                                                },
                                                icon: const Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 18,
                                                  color: Colors.red,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 10),
                                    Divider(color: borderCol),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeTrackColor: const Color(0xFF245C3A),
                                      title: Text(
                                        'Sarankan Lampiran Foto Dokumentasi',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: textPrimary,
                                        ),
                                      ),
                                      subtitle: Text(
                                        'Menampilkan penanda lampiran foto bukti kegiatan pada form pegawai',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: textSecondary,
                                        ),
                                      ),
                                      value: requirePhoto,
                                      onChanged: (val) => setModalState(
                                        () => requirePhoto = val,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }

                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: borderCol),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Kerangka Naskah Template Laporan',
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w800,
                                            color: textPrimary,
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () {
                                          setModalState(
                                            regenerateTemplateBodyFromFields,
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.refresh_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'Susun Ulang Otomatis',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: primaryGreen,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Klik chip di bawah untuk menyisipkan placeholder bagian ke dalam naskah:',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: fieldsConfig.map((item) {
                                      final f = (item['label'] ?? '')
                                          .toString();
                                      return ActionChip(
                                        label: Text(
                                          '+ {{$f}}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: primaryGreen,
                                          ),
                                        ),
                                        backgroundColor: softBg,
                                        side: BorderSide(color: borderCol),
                                        onPressed: () {
                                          bodyCtrl.text =
                                              '${bodyCtrl.text}\n$f : {{$f}}'
                                                  .trim();
                                        },
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 14),
                                  _SpaciousLabeledField(
                                    controller: bodyCtrl,
                                    label: 'Format Naskah Laporan',
                                    hint: 'Tulis kerangka laporan baku di sini...',
                                    icon: Icons.article_outlined,
                                    maxLines: 9,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        14,
                        20,
                        MediaQuery.of(sheetCtx).viewInsets.bottom + 18,
                      ),
                      decoration: BoxDecoration(
                        color: cardBg,
                        border: Border(top: BorderSide(color: borderCol)),
                      ),
                      child: Row(
                        children: [
                          if (activeStepTab > 0)
                            OutlinedButton.icon(
                              onPressed: () =>
                                  setModalState(() => activeStepTab--),
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 17,
                              ),
                              label: const Text('Sebelumnya'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                            )
                          else
                            OutlinedButton(
                              onPressed: () => Navigator.pop(sheetCtx),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              child: const Text('Batal'),
                            ),
                          const SizedBox(width: 10),
                          if (activeStepTab < 2)
                            OutlinedButton.icon(
                              onPressed: () =>
                                  setModalState(() => activeStepTab++),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('Lanjut'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: primaryGreen,
                                side: BorderSide(color: primaryGreen),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                            ),
                          if (activeStepTab < 2) const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                if (titleCtrl.text.trim().isEmpty) {
                                  setModalState(() => activeStepTab = 0);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Nama jenis laporan wajib diisi.',
                                      ),
                                    ),
                                  );
                                  return;
                                }

                                if (bodyCtrl.text.trim().isEmpty) {
                                  regenerateTemplateBodyFromFields();
                                }

                                final saved = ReportTemplateManager.normalizeTemplate({
                                  'id':
                                      existingTemplate?['id'] ??
                                      'tpl_${DateTime.now().millisecondsSinceEpoch}',
                                  'title': titleCtrl.text.trim(),
                                  'category': categoryCtrl.text.trim().isEmpty
                                      ? 'Penyuluhan'
                                      : categoryCtrl.text.trim(),
                                  'iconKey': selectedIconKey,
                                  'description': descCtrl.text.trim().isEmpty
                                      ? 'Template laporan kegiatan ${titleCtrl.text.trim()}.'
                                      : descCtrl.text.trim(),
                                  'defaultTitle': defaultTitleCtrl.text.trim(),
                                  'requirePhoto': requirePhoto,
                                  'requireLocation': requireLocation,
                                  'sampleFileName': sampleFileName,
                                  'fields': fieldsConfig
                                      .map((f) => f['label']?.toString() ?? '')
                                      .where((s) => s.isNotEmpty)
                                      .toList(),
                                  'fields_config': fieldsConfig,
                                  'templateBody': bodyCtrl.text.trim(),
                                  'updatedBy': 'Administrator',
                                });

                                Navigator.pop(sheetCtx);
                                await onSaved(saved);
                              },
                              icon: const Icon(Icons.save_outlined, size: 18),
                              label: const Text(
                                'Simpan Template',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF245C3A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

// ---------------------------------------------------------------------------
// 4. Bottom Sheet Unduh Laporan (PDF Siap Print / Word untuk Dikirim ke Atasan)
// ---------------------------------------------------------------------------

Future<void> showReportDownloadSheet(
  BuildContext context, {
  required Map<String, dynamic> laporan,
}) async {
  bool isExportingPdf = false;
  bool isExportingWord = false;
  bool isExportingPhoto = false;
  String? progressStatus;
  ReportExportResult? lastResult;

  final bool hasPhoto =
      (laporan['foto'] != null &&
          laporan['foto'].toString().trim().isNotEmpty) ||
      (laporan['photo_base64'] != null &&
          laporan['photo_base64'].toString().trim().isNotEmpty) ||
      (laporan['localPhotoPath'] != null &&
          laporan['localPhotoPath'].toString().trim().isNotEmpty) ||
      (laporan['photos'] is List && (laporan['photos'] as List).isNotEmpty);

  await showMotionBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
          final primaryGreen = isDark
              ? const Color(0xFF81C784)
              : const Color(0xFF245C3A);
          final softBg = isDark
              ? const Color(0xFF18221B)
              : const Color(0xFFF2F7F0);
          final borderCol = isDark
              ? const Color(0xFF2E3D34)
              : const Color(0xFFE0E8E0);
          final textColor = isDark ? Colors.white : const Color(0xFF24352A);

          Future<void> triggerExport(
            String format, {
            bool openInNewTab = false,
          }) async {
            setSheetState(() {
              if (format == 'pdf') {
                isExportingPdf = true;
              } else {
                isExportingWord = true;
              }
              progressStatus = 'Menyiapkan berkas ${format.toUpperCase()}...';
            });

            ReportExportResult res;
            try {
              res =
                  await ReportDocumentExporter.exportReport(
                    laporan,
                    format: format,
                    openInNewTabOnWeb: openInNewTab,
                    onProgress: (status) {
                      if (sheetCtx.mounted) {
                        setSheetState(() {
                          progressStatus = status;
                        });
                      }
                    },
                  ).timeout(
                    const Duration(seconds: 18),
                    onTimeout: () => const ReportExportResult(
                      success: false,
                      fileName: '',
                      message: 'Proses unduh dokumen melebihi batas waktu (timeout). Silakan periksa koneksi dan coba lagi.',
                    ),
                  );
            } catch (e) {
              res = ReportExportResult(
                success: false,
                fileName: '',
                message: 'Gagal mengunduh dokumen: $e',
              );
            }

            if (!sheetCtx.mounted) return;
            setSheetState(() {
              isExportingPdf = false;
              isExportingWord = false;
              progressStatus = null;
              lastResult = res;
            });

            ScaffoldMessenger.of(sheetCtx).showSnackBar(
              SnackBar(
                content: Text(res.message),
                backgroundColor: res.success
                    ? const Color(0xFF245C3A)
                    : Colors.red.shade700,
              ),
            );
          }

          Future<void> triggerExportPhoto() async {
            setSheetState(() {
              isExportingPhoto = true;
            });

            final res = await ReportDocumentExporter.exportPhotoOnly(laporan);

            if (!sheetCtx.mounted) return;
            setSheetState(() {
              isExportingPhoto = false;
              lastResult = res;
            });

            ScaffoldMessenger.of(sheetCtx).showSnackBar(
              SnackBar(
                content: Text(res.message),
                backgroundColor: res.success
                    ? const Color(0xFF245C3A)
                    : Colors.red.shade700,
              ),
            );
          }

          return SafeArea(
            child: Center(
              heightFactor: 1.0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _DragHandle(),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF26352B)
                                  : const Color(0xFFE8F2E8),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.picture_as_pdf_rounded,
                              color: primaryGreen,
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Unduh & Cetak Laporan Resmi',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: textColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Siap di-print langsung atau dikirimkan ke atasan.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: softBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'KOP SURAT: CABANG DINAS KEHUTANAN WILAYAH V GARUT',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: primaryGreen,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              (laporan['judul'] ?? 'Laporan Kegiatan')
                                  .toString(),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${laporan['jenis'] ?? 'Laporan Penyuluhan'} • ${laporan['tanggal'] ?? '-'} • ${laporan['lokasi'] ?? '-'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? Colors.white70
                                    : Colors.grey.shade700,
                              ),
                            ),
                            if (hasPhoto) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: primaryGreen.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.photo_camera_rounded,
                                      size: 15,
                                      color: primaryGreen,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Foto geolokasi tersedia & otomatis dilampirkan dalam dokumen',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: primaryGreen,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (lastResult != null && lastResult!.success) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF245C3A)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                color: primaryGreen,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Tersimpan: ${lastResult!.fileName}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                              ),
                              if (lastResult!.filePath != null ||
                                  lastResult!.webBlobUrl != null)
                                TextButton.icon(
                                  onPressed: () {
                                    ReportDocumentExporter.openExportedFile(
                                      lastResult!,
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Buka / Print'),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (progressStatus != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: primaryGreen.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: primaryGreen.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: primaryGreen,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  progressStatus!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: primaryGreen,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: isExportingPdf
                              ? null
                              : () => triggerExport('pdf'),
                          icon: isExportingPdf
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.picture_as_pdf_rounded),
                          label: const Text(
                            'Unduh Laporan PDF Siap Print (.pdf)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF245C3A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: isExportingPdf
                              ? null
                              : () => triggerExport('pdf', openInNewTab: true),
                          icon: const Icon(Icons.print_outlined),
                          label: const Text(
                            'Buka & Print PDF di Tab Baru',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primaryGreen,
                            side: BorderSide(color: primaryGreen),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: isExportingWord
                              ? null
                              : () => triggerExport('doc'),
                          icon: isExportingWord
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: primaryGreen,
                                  ),
                                )
                              : const Icon(Icons.description_outlined),
                          label: const Text(
                            'Unduh Format Word (.doc)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primaryGreen,
                            side: BorderSide(color: primaryGreen),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      if (hasPhoto) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: isExportingPhoto
                                ? null
                                : triggerExportPhoto,
                            icon: isExportingPhoto
                                ? SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: primaryGreen,
                                    ),
                                  )
                                : const Icon(Icons.photo_library_outlined),
                            label: const Text(
                              'Unduh Berkas Foto Lampiran Saja (.jpg)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: primaryGreen,
                              side: BorderSide(color: primaryGreen),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

// ---------------------------------------------------------------------------
// 5. Bottom Sheet Detail Laporan (Menampilkan Foto + Koordinat + Alamat Lokasi)
// ---------------------------------------------------------------------------

void showReportDetail(
  BuildContext context, {
  required Map<String, dynamic> laporan,
  void Function(String jenisLaporan, {Map<String, dynamic>? existing})?
  onEdit,
  required void Function(Map<String, dynamic> laporan) onDownload,
  bool isAdmin = false,
  void Function(Map<String, dynamic> laporan, String newStatus)? onUpdateStatus,
}) {
  showMotionBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
    ),
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final textColor = isDark ? Colors.white : const Color(0xFF24352A);
      final primaryGreen = isDark
          ? const Color(0xFF81C784)
          : LaporanColors.primary;
      final pelapor =
          (laporan['pelapor'] ?? laporan['userName'] ?? 'Penyuluh Kehutanan')
              .toString();
      final currentStatus = (laporan['status'] ?? 'Draft').toString();
      final alamatGeolokasi = (laporan['alamatGeolokasi'] ?? '')
          .toString()
          .trim();
      final latitude = (laporan['latitude'] ?? '').toString().trim();
      final longitude = (laporan['longitude'] ?? '').toString().trim();
      final coordinates = latitude.isNotEmpty && longitude.isNotEmpty
          ? '$latitude, $longitude'
          : latitude.isNotEmpty
          ? 'Lat: $latitude'
          : longitude.isNotEmpty
          ? 'Lng: $longitude'
          : 'Belum tersedia';

      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 30),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _DragHandle(),
                  const SizedBox(height: 20),
                  Text(
                    (laporan['judul'] ?? '-').toString(),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    (laporan['jenis'] ?? 'Laporan Kegiatan').toString(),
                    style: TextStyle(
                      color: primaryGreen,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (isAdmin ||
                      laporan['pelapor'] != null ||
                      laporan['userName'] != null)
                    _DetailRow(
                      icon: Icons.person_outline_rounded,
                      title: 'Pegawai',
                      value: pelapor,
                    ),
                  _DetailRow(
                    icon: Icons.calendar_today_outlined,
                    title: 'Tanggal',
                    value: (laporan['tanggal'] ?? '-').toString(),
                  ),
                  _DetailRow(
                    icon: Icons.location_on_outlined,
                    title: 'Lokasi',
                    value: (laporan['lokasi'] ?? '-').toString(),
                  ),
                  if (alamatGeolokasi.isNotEmpty &&
                      alamatGeolokasi !=
                          (laporan['lokasi'] ?? '').toString().trim())
                    _DetailRow(
                      icon: Icons.map_outlined,
                      title: 'Alamat',
                      value: alamatGeolokasi,
                    ),
                  _DetailRow(
                    icon: Icons.info_outline,
                    title: 'Status',
                    value: currentStatus,
                  ),
                  const SizedBox(height: 8),
                  if (MonitoringCalculator.isMonitoringReportType(
                    laporan['jenis']?.toString(),
                    laporan['report_type']?.toString(),
                  )) ...[
                    MonitoringSummaryCard(laporan: laporan),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    MonitoringCalculator.isMonitoringReportType(
                          laporan['jenis']?.toString(),
                          laporan['report_type']?.toString(),
                        )
                        ? 'Naskah Lengkap Monitoring'
                        : 'Isi Laporan (Berdasarkan Template)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF18221B)
                          : LaporanColors.templateBackground,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF2E3D34)
                            : LaporanColors.borderDetail,
                      ),
                    ),
                    child: Text(
                      ReportTemplateManager.sanitizeReportIsi(
                        rawIsi: (laporan['isi'] ?? '').toString(),
                        jenis: (laporan['jenis'] ?? 'Laporan Kegiatan')
                            .toString(),
                        judul: (laporan['judul'] ?? 'Kegiatan Lapangan')
                            .toString(),
                        lokasi: (laporan['lokasi'] ?? 'Kawasan Hutan Garut')
                            .toString(),
                      ),
                      style: TextStyle(height: 1.5, color: textColor),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (latitude.isNotEmpty || longitude.isNotEmpty) ...[
                    _DetailRow(
                      icon: Icons.explore_outlined,
                      title: 'Koordinat',
                      value: coordinates,
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    'Lampiran Foto Dokumentasi',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildReportPhotoSection(ctx, laporan, isDark),
                  const SizedBox(height: 18),
                  _ReportFilesSection(laporan: laporan, isDark: isDark),
                  const SizedBox(height: 20),
                  if (isAdmin && onUpdateStatus != null) ...[
                    const Text(
                      'Tindakan Monitoring Admin:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (currentStatus != 'Selesai')
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                onUpdateStatus(laporan, 'Selesai');
                              },
                              icon: const Icon(
                                Icons.verified_outlined,
                                size: 18,
                              ),
                              label: const Text('Verifikasi Selesai'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF245C3A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        if (currentStatus != 'Selesai' &&
                            currentStatus != 'Diproses')
                          const SizedBox(width: 10),
                        if (currentStatus != 'Diproses')
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                onUpdateStatus(laporan, 'Diproses');
                              },
                              icon: const Icon(
                                Icons.pending_actions_rounded,
                                size: 18,
                              ),
                              label: const Text('Tandai Diproses'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFB26A00),
                                side: const BorderSide(
                                  color: Color(0xFFE7C98A),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (!isAdmin &&
                      currentStatus == 'Draft' &&
                      onEdit != null) ...[
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          onEdit(
                            (laporan['jenis'] ?? 'Laporan Kegiatan').toString(),
                            existing: laporan,
                          );
                        },
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Lanjutkan / Edit Draft'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        onDownload(laporan);
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded),
                      label: const Text(
                        'Unduh Laporan (PDF / Word)',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF245C3A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Komponen Penampil Foto Dokumentasi Laporan (Mendukung Base64, File Lokal, & Server URL)
// ---------------------------------------------------------------------------

Widget _buildPhotoImageWidget(
  String sourceUrl, {
  double height = 220,
  required bool isDark,
}) {
  if (sourceUrl.startsWith('data:image')) {
    try {
      final cleanB64 = sourceUrl.contains(',')
          ? sourceUrl.split(',').last
          : sourceUrl;
      final bytes = base64Decode(cleanB64);
      return Image.memory(
        bytes,
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
      );
    } catch (_) {}
  }

  if (!kIsWeb && !sourceUrl.startsWith('http')) {
    try {
      final f = File(sourceUrl);
      if (f.existsSync()) {
        return Image.file(
          f,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
        );
      }
    } catch (_) {}
  }

  final fullUrl = sourceUrl.startsWith('http')
      ? sourceUrl
      : (sourceUrl.startsWith('/')
            ? '${ApiConstants.baseUrl}$sourceUrl'
            : '${ApiConstants.baseUrl}/storage/$sourceUrl');

  return Image.network(
    fullUrl,
    height: height,
    width: double.infinity,
    fit: BoxFit.cover,
    loadingBuilder: (ctx, child, progress) {
      if (progress == null) return child;
      return Container(
        height: height,
        color: isDark ? const Color(0xFF1B261F) : Colors.grey.shade100,
        alignment: Alignment.center,
        child: const CircularProgressIndicator(strokeWidth: 2.2),
      );
    },
    errorBuilder: (ctx, err, stack) {
      return Container(
        height: 140,
        color: isDark ? const Color(0xFF2E1A1A) : Colors.red.shade50,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_rounded,
              color: Colors.red.shade300,
              size: 36,
            ),
            const SizedBox(height: 6),
            const Text(
              'Foto lampiran tidak dapat dimuat dari server',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      );
    },
  );
}

Widget _buildReportPhotoSection(
  BuildContext context,
  Map<String, dynamic> laporan,
  bool isDark,
) {
  String? photoUrl;

  if (laporan['photos'] is List && (laporan['photos'] as List).isNotEmpty) {
    final first = (laporan['photos'] as List).first;
    if (first is Map) {
      final resolved = LaporanService.resolvePhotoUrl(first);
      if (resolved.isNotEmpty) {
        photoUrl = resolved;
      } else if (first['local_path'] != null &&
          first['local_path'].toString().trim().isNotEmpty) {
        photoUrl = first['local_path'].toString().trim();
      }
    }
  }

  final rawB64 = (laporan['photo_base64'] ?? '').toString().trim();
  final rawFoto = (laporan['foto'] ?? '').toString().trim();
  if (photoUrl == null || photoUrl.isEmpty) {
    if (rawFoto.startsWith('http://') ||
        rawFoto.startsWith('https://') ||
        rawFoto.startsWith('data:image')) {
      photoUrl = rawFoto;
    } else if (rawB64.isNotEmpty) {
      photoUrl = rawB64.startsWith('data:image')
          ? rawB64
          : 'data:image/jpeg;base64,$rawB64';
    } else if (rawFoto.isNotEmpty) {
      photoUrl = rawFoto;
    }
  }

  if ((photoUrl == null || photoUrl.isEmpty) &&
      laporan['localPhotoPath'] != null) {
    final raw = laporan['localPhotoPath'].toString().trim();
    if (raw.isNotEmpty) photoUrl = raw;
  }

  if (photoUrl == null || photoUrl.isEmpty) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF18221B) : LaporanColors.fieldFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF2E3D34) : LaporanColors.borderDetail,
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.photo_outlined, color: Colors.grey, size: 24),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Tidak ada lampiran foto untuk laporan ini.',
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  final String activePhotoUrl = photoUrl;
  final String lat = (laporan['latitude'] ?? '').toString().trim();
  final String lng = (laporan['longitude'] ?? '').toString().trim();
  final String photoAddr = (laporan['alamatGeolokasi'] ?? '').toString().trim();

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      InkWell(
        onTap: () {
          showDialog(
            context: context,
            builder: (_) => Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.all(12),
              child: Stack(
                alignment: Alignment.topRight,
                children: [
                  InteractiveViewer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: _buildPhotoImageWidget(
                        activePhotoUrl,
                        height: 360,
                        isDark: isDark,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          );
        },
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: _buildPhotoImageWidget(
                activePhotoUrl,
                height: 230,
                isDark: isDark,
              ),
            ),
            Positioned(
              bottom: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.zoom_in_rounded, color: Colors.white, size: 14),
                    SizedBox(width: 4),
                    Text(
                      'Ketuk untuk perbesar',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      if (lat.isNotEmpty || lng.isNotEmpty) ...[
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF18221B) : const Color(0xFFF2F7F0),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF2E3D34) : const Color(0xFFDCE6DC),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.gps_fixed_rounded,
                    size: 15,
                    color: isDark
                        ? const Color(0xFF81C784)
                        : const Color(0xFF245C3A),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      (lat.isNotEmpty && lng.isNotEmpty)
                          ? 'Koordinat Foto: $lat, $lng'
                          : (lat.isNotEmpty ? 'Lat: $lat' : 'Lng: $lng'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? const Color(0xFF81C784)
                            : const Color(0xFF245C3A),
                      ),
                    ),
                  ),
                ],
              ),
              if (photoAddr.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  photoAddr,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark ? Colors.white70 : const Color(0xFF37473B),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ],
  );
}

// ---------------------------------------------------------------------------
// Submit handler (Menyimpan Laporan + Foto + Koordinat Geolokasi + Notifikasi)
// ---------------------------------------------------------------------------

Future<void> _handleSubmit({
  required BuildContext context,
  required BuildContext parentContext,
  required String jenisLaporan,
  required Map<String, dynamic>? existing,
  required TextEditingController judulCtrl,
  required TextEditingController isiCtrl,
  required TextEditingController lokasiCtrl,
  required TextEditingController latCtrl,
  required TextEditingController lngCtrl,
  String? addressGeolokasi,
  String? customActivityDate,
  required String status,
  required Future<void> Function() onReportSaved,
  bool closeOnSuccess = false,
  Uint8List? photoBytes,
  String? photoFilename,
  String? existingPhotoUrl,
  double? photoLatitude,
  double? photoLongitude,
  String? photoAddress,
  Uint8List? documentBytes,
  String? documentFilename,
  Map<String, dynamic>? monitoringData,
  int? reportTemplateId,
  Map<String, dynamic>? dynamicData,
  void Function(double progress, String label)? onProgress,
  void Function(int reportId, bool photoPending, bool docPending)?
  onUploadRetryRequired,
  void Function(String message, bool isError)? onStatusFeedback,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final token = await TokenStorageService.getToken();

  if (token.isEmpty) {
    const msg = 'Sesi berakhir. Silakan login kembali.';
    onStatusFeedback?.call(msg, true);
    if (!parentContext.mounted) return;
    showTopFrontNotification(parentContext, message: msg, isError: true);
    return;
  }

  final title = judulCtrl.text.trim();
  final location = lokasiCtrl.text.trim();

  if (title.isEmpty) {
    const msg = 'Judul laporan wajib diisi.';
    onStatusFeedback?.call(msg, true);
    if (!parentContext.mounted) return;
    showTopFrontNotification(parentContext, message: msg, isError: true);
    return;
  }

  final now = DateTime.now();
  final existingDate = existing?['tanggalApi']?.toString();
  final activityDate =
      (customActivityDate != null && customActivityDate.isNotEmpty)
      ? customActivityDate
      : ((existingDate != null && existingDate.isNotEmpty)
            ? existingDate
            : '${now.year}-${now.month.toString().padLeft(2, '0')}'
                  '-${now.day.toString().padLeft(2, '0')}');

  final apiStatus = status == 'Draft' ? 'draft' : 'terkirim';
  final currentUserName =
      prefs.getString('profil_nama') ??
      prefs.getString('name') ??
      (prefs.getString('email')?.isNotEmpty == true
          ? prefs.getString('email')!.split('@').first
          : 'Pengguna');

  final String? photoDataUri = (photoBytes != null && photoBytes.isNotEmpty)
      ? 'data:image/jpeg;base64,${base64Encode(photoBytes)}'
      : existingPhotoUrl;

  final bool isMonitoring = MonitoringCalculator.isMonitoringReportType(
    jenisLaporan,
    monitoringData?['report_type']?.toString() ??
        existing?['report_type']?.toString(),
  );

  final payload = <String, dynamic>{
    'title': title,
    'activity_date': activityDate,
    'location': location,
    'address': (addressGeolokasi != null && addressGeolokasi.trim().isNotEmpty)
        ? addressGeolokasi.trim()
        : location,
    'description': isiCtrl.text.trim(),
    'latitude': latCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(latCtrl.text.trim()),
    'longitude': lngCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(lngCtrl.text.trim()),
    'status': apiStatus,
    'report_type': isMonitoring
        ? 'monitoring'
        : (jenisLaporan.isNotEmpty ? jenisLaporan : 'standard'),
    'report_template_id': ?reportTemplateId,
    if (dynamicData != null && dynamicData.isNotEmpty)
      'dynamic_data': dynamicData,
    if (monitoringData != null && monitoringData.isNotEmpty) ...monitoringData,
    if (monitoringData != null && monitoringData.isNotEmpty)
      'monitoring_data': monitoringData,
  };

  Future<void> syncToLocalMonitoringStorage(
    String recordId, {
    String? savedPhotoUrl,
    List<dynamic>? serverPhotos,
  }) async {
    try {
      final accountKey = (prefs.getString('email') ??
              prefs.get('user_id')?.toString() ??
              'guest')
          .trim()
          .toLowerCase();
      final draftKey = 'phonebook_laporan_drafts_v2_$accountKey';
      final rawDrafts = prefs.getString(draftKey);
      List<Map<String, dynamic>> drafts = [];
      if (rawDrafts != null && rawDrafts.isNotEmpty) {
        final decoded = jsonDecode(rawDrafts) as List<dynamic>;
        drafts = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
      }

      final effectivePhoto =
          savedPhotoUrl ?? photoDataUri ?? existing?['foto'] ?? '';

      final record = <String, dynamic>{
        'id': recordId,
        'judul': title,
        'jenis': jenisLaporan,
        'report_type': isMonitoring ? 'monitoring' : 'standard',
        'pelapor': currentUserName,
        'userName': currentUserName,
        'tanggal': LaporanDateUtils.formatApiDate(activityDate),
        'tanggalApi': activityDate,
        'lokasi': location,
        'alamatGeolokasi':
            (addressGeolokasi != null && addressGeolokasi.trim().isNotEmpty)
            ? addressGeolokasi.trim()
            : location,
        'isi': isiCtrl.text.trim(),
        'latitude': latCtrl.text.trim(),
        'longitude': lngCtrl.text.trim(),
        'status': status,
        if (monitoringData != null && monitoringData.isNotEmpty) ...monitoringData,
        if (monitoringData != null && monitoringData.isNotEmpty)
          'monitoring_data': monitoringData,
        'localPhotoPath': (serverPhotos != null && serverPhotos.isNotEmpty)
            ? null
            : (photoDataUri ?? existing?['localPhotoPath']),
        'foto': effectivePhoto,
        'photo_base64': (serverPhotos != null && serverPhotos.isNotEmpty)
            ? ''
            : (photoDataUri ?? existing?['photo_base64'] ?? ''),
        'photos':
            serverPhotos ??
            (effectivePhoto.toString().isNotEmpty
                ? [
                    {
                      'url': effectivePhoto,
                      'photo_base64': photoDataUri,
                      'latitude': latCtrl.text.trim(),
                      'longitude': lngCtrl.text.trim(),
                      'address': addressGeolokasi ?? location,
                    },
                  ]
                : (existing?['photos'] ?? <dynamic>[])),
      };

      final existingIdx = drafts.indexWhere(
        (d) => d['id'].toString() == recordId || d['judul'] == title,
      );
      if (existingIdx >= 0) {
        drafts[existingIdx] = record;
      } else {
        drafts.insert(0, record);
      }
      await prefs.setString(draftKey, jsonEncode(drafts));
    } catch (_) {}
  }

  final online = await ConnectivityService.instance.isOnline();
  final isOfflineToken =
      token.startsWith('offline_') || token.startsWith('google_session_');

  if (!online || isOfflineToken) {
    try {
      final insertedId = await LaporanService.saveOffline(
        payload: payload,
        jenisLaporan: jenisLaporan,
        photoBytes: photoBytes,
        photoFilename: photoFilename,
        documentBytes: documentBytes,
        documentFilename: documentFilename,
      );
      final recordId = 'local_$insertedId';
      await syncToLocalMonitoringStorage(recordId, savedPhotoUrl: photoDataUri);

      await NotificationService.instance.addReportCreatedNotification(
        title: title,
        jenisLaporan: jenisLaporan,
        location: location,
        status: status,
        reportId: recordId,
      );

      final offlineMsg = photoBytes != null
          ? 'Laporan dan foto bukti disimpan secara offline. Akan otomatis disinkronkan ke ImageKit saat online.'
          : 'Laporan disimpan secara offline. Akan otomatis dikirim saat ada koneksi.';
      onStatusFeedback?.call(offlineMsg, false);

      await onReportSaved();
      if (closeOnSuccess && context.mounted) {
        Navigator.pop(context);
      }

      if (!parentContext.mounted) return;
      showTopFrontNotification(parentContext, message: offlineMsg);
    } catch (e) {
      final errMsg = 'Gagal menyimpan offline: $e';
      onStatusFeedback?.call(errMsg, true);
      if (!parentContext.mounted) return;
      showTopFrontNotification(parentContext, message: errMsg, isError: true);
    }
    return;
  }

  try {
    final existingId = existing?['id'] != null
        ? int.tryParse(existing!['id'].toString())
        : null;

    onProgress?.call(0.15, 'Menyimpan data laporan...');
    final response = await LaporanService.submitReport(
      token: token,
      payload: payload,
      existingId: existingId,
    );

    if (!parentContext.mounted) return;

    if (response.statusCode == 200 || response.statusCode == 201) {
      final body = jsonDecode(response.body);
      final reportData = body['data'] as Map<String, dynamic>?;
      final reportId = reportData?['id'] != null
          ? int.tryParse(reportData!['id'].toString())
          : existingId;

      List<dynamic> serverPhotos = (reportData?['photos'] is List)
          ? List<dynamic>.from(reportData!['photos'] as List<dynamic>)
          : <dynamic>[];

      bool photoUploaded =
          photoBytes == null || (existingId == null && serverPhotos.isNotEmpty);
      String? photoError;

      if (reportId != null && photoBytes != null && !photoUploaded) {
        try {
          onProgress?.call(0.3, 'Mengunggah foto ke ImageKit...');
          final photoRes = await LaporanService.uploadReportPhoto(
            token: token,
            reportId: reportId,
            photoBytes: photoBytes,
            filename:
                photoFilename ??
                'bukti_laporan_${DateTime.now().millisecondsSinceEpoch}.jpg',
            latitude: photoLatitude ?? double.tryParse(latCtrl.text.trim()),
            longitude: photoLongitude ?? double.tryParse(lngCtrl.text.trim()),
            address: photoAddress,
            onProgress: (p) {
              onProgress?.call(
                0.3 + (p * 0.4),
                'Mengunggah foto ke ImageKit...',
              );
            },
          );
          if (photoRes.statusCode == 200 || photoRes.statusCode == 201) {
            photoUploaded = true;
            try {
              final pBody = jsonDecode(photoRes.body);
              if (pBody['data'] != null) {
                final newPhoto = pBody['data'];
                final newId =
                    (newPhoto is Map) ? newPhoto['id']?.toString() : null;
                final alreadyPresent = newId != null &&
                    serverPhotos.any(
                      (p) => p is Map && p['id']?.toString() == newId,
                    );
                if (!alreadyPresent) {
                  serverPhotos = [...serverPhotos, newPhoto];
                }
              }
            } catch (_) {}
          } else {
            photoError = LaporanService.extractErrorMessage(photoRes);
          }
        } catch (e) {
          photoError = LaporanService.friendlyErrorMessage(e);
        }
      } else if (photoBytes != null && reportId == null && !photoUploaded) {
        photoError =
            'Foto belum dapat dikaitkan karena ID laporan tidak tersedia.';
      }

      String? docError;
      if (reportId != null &&
          documentBytes != null &&
          documentFilename != null) {
        try {
          onProgress?.call(0.75, 'Mengunggah dokumen ke Supabase Storage...');
          final docRes = await LaporanService.uploadReportFile(
            token: token,
            reportId: reportId,
            fileBytes: documentBytes,
            filename: documentFilename,
            onProgress: (p) {
              onProgress?.call(
                0.75 + (p * 0.25),
                'Mengunggah dokumen ke Supabase Storage...',
              );
            },
          );
          if (docRes.statusCode != 200 && docRes.statusCode != 201) {
            docError = LaporanService.extractErrorMessage(docRes);
          }
        } catch (e) {
          docError = LaporanService.friendlyErrorMessage(e);
        }
      }

      String? resolvedRemotePhotoUrl;
      if (serverPhotos.isNotEmpty && serverPhotos.first is Map) {
        final remote = LaporanService.resolvePhotoUrl(
          serverPhotos.first as Map,
        );
        if (remote.isNotEmpty) {
          resolvedRemotePhotoUrl = remote;
        }
      }

      final finalRecordId = (reportId ?? DateTime.now().millisecondsSinceEpoch)
          .toString();

      await syncToLocalMonitoringStorage(
        finalRecordId,
        savedPhotoUrl: resolvedRemotePhotoUrl ?? photoDataUri,
        serverPhotos: serverPhotos.isNotEmpty ? serverPhotos : null,
      );
      await NotificationService.instance.addReportCreatedNotification(
        title: title,
        jenisLaporan: jenisLaporan,
        location: location,
        status: status,
        reportId: finalRecordId,
      );

      await onReportSaved();

      if (!parentContext.mounted) return;

      final hasUploadError = photoError != null || docError != null;
      if (hasUploadError && reportId != null) {
        onUploadRetryRequired?.call(
          reportId,
          photoError != null,
          docError != null,
        );
      }

      final String notifyMsg;
      if (hasUploadError) {
        final parts = <String>[
          if (photoError != null) 'Foto: $photoError',
          if (docError != null) 'Dokumen: $docError',
        ];
        notifyMsg =
            'Laporan tersimpan, tetapi upload lampiran gagal (${parts.join('; ')}). Tekan Coba Upload Ulang.';
      } else if (apiStatus == 'draft') {
        notifyMsg = photoBytes != null
            ? 'Draft laporan beserta lampiran berhasil disimpan.'
            : 'Draft berhasil disimpan ke database.';
      } else {
        notifyMsg = (photoBytes != null || documentBytes != null)
            ? 'Laporan dan lampiran berhasil dikirim.'
            : 'Laporan berhasil dikirim ke database.';
      }

      onStatusFeedback?.call(notifyMsg, hasUploadError);

      if (closeOnSuccess && !hasUploadError && context.mounted) {
        Navigator.pop(context);
      }
      if (!parentContext.mounted) return;
      showTopFrontNotification(
        parentContext,
        message: notifyMsg,
        isError: hasUploadError,
      );
    } else {
      final serverError = LaporanService.extractErrorMessage(response);
      final errMsg = 'Gagal menyimpan laporan ke server: $serverError';
      onStatusFeedback?.call(errMsg, true);
      if (!parentContext.mounted) return;
      showTopFrontNotification(parentContext, message: errMsg, isError: true);
    }
  } catch (e) {
    try {
      final insertedId = await LaporanService.saveOffline(
        payload: payload,
        jenisLaporan: jenisLaporan,
        photoBytes: photoBytes,
        photoFilename: photoFilename,
        documentBytes: documentBytes,
        documentFilename: documentFilename,
      );
      final recordId = 'local_$insertedId';
      await syncToLocalMonitoringStorage(recordId, savedPhotoUrl: photoDataUri);
      await NotificationService.instance.addReportCreatedNotification(
        title: title,
        jenisLaporan: jenisLaporan,
        location: location,
        status: status,
        reportId: recordId,
      );
      const fallbackMsg =
          'Koneksi bermasalah. Laporan dan lampiran disimpan di perangkat.';
      onStatusFeedback?.call(fallbackMsg, false);
      if (closeOnSuccess && context.mounted) {
        Navigator.pop(context);
      }
      await onReportSaved();
      if (parentContext.mounted) {
        showTopFrontNotification(parentContext, message: fallbackMsg);
      }
    } catch (_) {
      final errMsg = 'Gagal mengirim laporan: $e';
      onStatusFeedback?.call(errMsg, true);
      if (!parentContext.mounted) return;
      showTopFrontNotification(parentContext, message: errMsg, isError: true);
    }
  }
}

/// Seksi daftar dokumen lampiran laporan (Supabase Storage) pada modal detail laporan.
class _ReportFilesSection extends StatefulWidget {
  final Map<String, dynamic> laporan;
  final bool isDark;

  const _ReportFilesSection({required this.laporan, required this.isDark});

  @override
  State<_ReportFilesSection> createState() => _ReportFilesSectionState();
}

class _ReportFilesSectionState extends State<_ReportFilesSection> {
  List<Map<String, dynamic>> _files = [];
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String? _statusMessage;
  bool _isError = false;
  int? _downloadingFileId;

  @override
  void initState() {
    super.initState();
    final raw = widget.laporan['files'];
    if (raw is List) {
      _files = raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    _refreshFiles();
  }

  int? get _reportId => int.tryParse((widget.laporan['id'] ?? '').toString());

  Future<void> _refreshFiles() async {
    final reportId = _reportId;
    if (reportId == null || widget.laporan['isOffline'] == true) return;

    try {
      final token = await TokenStorageService.getToken();
      if (token.isEmpty ||
          token.startsWith('offline_') ||
          token.startsWith('google_session_')) {
        return;
      }
      final loaded = await LaporanService.fetchReportFiles(token, reportId);
      if (!mounted) return;
      setState(() {
        _files = loaded;
        widget.laporan['files'] = loaded;
      });
    } catch (_) {
      // Gunakan daftar files dari cache laporan bila gagal refresh
    }
  }

  Future<void> _pickAndUploadDocument() async {
    final reportId = _reportId;
    if (reportId == null) return;

    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'pdf',
          'doc',
          'docx',
          'xls',
          'xlsx',
          'csv',
          'txt',
        ],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;

      final picked = res.files.single;
      Uint8List? bytes = picked.bytes;
      if (bytes == null &&
          !kIsWeb &&
          picked.path != null &&
          picked.path!.isNotEmpty) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) return;

      if (bytes.length > 20 * 1024 * 1024) {
        if (mounted) {
          setState(() {
            _isError = true;
            _statusMessage = 'Ukuran dokumen maksimal 20 MB.';
          });
        }
        return;
      }

      final token = await TokenStorageService.getToken();
      if (token.isEmpty) return;

      setState(() {
        _isUploading = true;
        _uploadProgress = 0.05;
        _statusMessage = null;
        _isError = false;
      });

      final uploadRes = await LaporanService.uploadReportFile(
        token: token,
        reportId: reportId,
        fileBytes: bytes,
        filename: picked.name,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p);
        },
      );

      if (!mounted) return;
      if (uploadRes.statusCode == 200 || uploadRes.statusCode == 201) {
        setState(() {
          _isUploading = false;
          _isError = false;
          _statusMessage = 'Dokumen "${picked.name}" berhasil diunggah.';
        });
        await _refreshFiles();
      } else {
        setState(() {
          _isUploading = false;
          _isError = true;
          _statusMessage = LaporanService.extractErrorMessage(uploadRes);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _isError = true;
        _statusMessage = LaporanService.friendlyErrorMessage(e);
      });
    }
  }

  Future<void> _downloadFile(Map<String, dynamic> file) async {
    final fileId = int.tryParse((file['id'] ?? '').toString());
    if (fileId == null) return;
    final filename = (file['file_name'] ?? 'dokumen_laporan').toString();

    setState(() {
      _downloadingFileId = fileId;
      _statusMessage = null;
      _isError = false;
    });

    try {
      final token = await TokenStorageService.getToken();
      final saved = await LaporanService.downloadReportFile(
        token: token,
        fileId: fileId,
        filename: filename,
      );
      if (!mounted) return;
      setState(() {
        _downloadingFileId = null;
        _isError = !saved.success;
        _statusMessage = saved.message;
      });
      if (saved.success && saved.filePath != null && !kIsWeb) {
        await DeviceFileStorageService.instance.openFile(saved.filePath!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloadingFileId = null;
        _isError = true;
        _statusMessage = LaporanService.friendlyErrorMessage(e);
      });
    }
  }

  Future<void> _deleteFile(Map<String, dynamic> file) async {
    final fileId = int.tryParse((file['id'] ?? '').toString());
    if (fileId == null) return;

    try {
      final token = await TokenStorageService.getToken();
      await LaporanService.deleteReportFile(token, fileId);
      if (!mounted) return;
      setState(() {
        _files.removeWhere((f) => f['id'].toString() == fileId.toString());
        widget.laporan['files'] = _files;
        _isError = false;
        _statusMessage = 'Dokumen berhasil dihapus.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = LaporanService.friendlyErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textColor = widget.isDark ? Colors.white : const Color(0xFF24352A);
    final primaryGreen =
        widget.isDark ? const Color(0xFF81C784) : LaporanColors.primary;
    final borderCol = widget.isDark
        ? const Color(0xFF2E3D34)
        : LaporanColors.borderDetail;
    final bgCol =
        widget.isDark ? const Color(0xFF18221B) : LaporanColors.fieldFill;
    final canManageOnline =
        _reportId != null && widget.laporan['isOffline'] != true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Dokumen Lampiran Laporan',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            if (canManageOnline)
              TextButton.icon(
                onPressed: _isUploading ? null : _pickAndUploadDocument,
                icon: const Icon(Icons.upload_file_rounded, size: 17),
                label: const Text(
                  'Tambah Dokumen',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                style: TextButton.styleFrom(foregroundColor: primaryGreen),
              ),
          ],
        ),
        if (_isUploading) ...[
          const SizedBox(height: 6),
          LinearProgressIndicator(value: _uploadProgress, color: primaryGreen),
          const SizedBox(height: 8),
        ],
        if (_statusMessage != null) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _isError
                  ? Colors.red.withValues(alpha: 0.12)
                  : primaryGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _isError ? Colors.red.shade700 : primaryGreen,
              ),
            ),
          ),
        ],
        if (_files.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
            decoration: BoxDecoration(
              color: bgCol,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: const Row(
              children: [
                Icon(Icons.attach_file_rounded, color: Colors.grey, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Belum ada dokumen pendukung yang dilampirkan.',
                    style: TextStyle(color: Colors.grey, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          )
        else
          ..._files.map((file) {
            final fileId = int.tryParse((file['id'] ?? '').toString());
            final fileName = (file['file_name'] ?? 'Dokumen').toString();
            final sizeBytes = int.tryParse((file['file_size'] ?? '0').toString()) ?? 0;
            final sizeLabel = sizeBytes >= 1024 * 1024
                ? '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                : '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
            final isDownloading =
                fileId != null && _downloadingFileId == fileId;

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: bgCol,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderCol),
              ),
              child: Row(
                children: [
                  Icon(Icons.description_outlined, color: primaryGreen, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        ),
                        Text(
                          sizeLabel,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Unduh Dokumen',
                    onPressed:
                        isDownloading ? null : () => _downloadFile(file),
                    icon: isDownloading
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: primaryGreen,
                            ),
                          )
                        : Icon(Icons.download_rounded, color: primaryGreen),
                  ),
                  IconButton(
                    tooltip: 'Hapus Dokumen',
                    onPressed: () => _deleteFile(file),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.red,
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

// ===========================================================================
// KOMPONEN UI PENDUKUNG FORMULIR (RAPI, LEGA & RESPONSIF)
// ===========================================================================

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 42,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.grey.shade300,
          borderRadius: BorderRadius.circular(5),
        ),
      ),
    );
  }
}

class _SectionContainerCard extends StatelessWidget {
  final String stepNumber;
  final String title;
  final String subtitle;
  final Color cardBg;
  final Color borderCol;
  final Color primaryGreen;
  final Color textPrimary;
  final Color textSecondary;
  final Widget child;

  const _SectionContainerCard({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
    required this.cardBg,
    required this.borderCol,
    required this.primaryGreen,
    required this.textPrimary,
    required this.textSecondary,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: primaryGreen.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  stepNumber,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: primaryGreen,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _SpaciousLabeledField extends StatelessWidget {
  const _SpaciousLabeledField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.maxLines = 1,
    this.onChanged,
    this.validator,
    this.suffixWidget,
    this.keyboardType,
    this.helperText,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final String? Function(String?)? validator;
  final Widget? suffixWidget;
  final TextInputType? keyboardType;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? const Color(0xFF18221B) : const Color(0xFFF7FAF7);
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : const Color(0xFFDCE6DC);
    final iconCol = isDark
        ? const Color(0xFF81C784)
        : LaporanColors.textFieldIcon;
    final primaryColor = isDark
        ? const Color(0xFF81C784)
        : const Color(0xFF245C3A);
    final labelColor = isDark ? Colors.white : const Color(0xFF24352A);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: labelColor,
                ),
              ),
            ),
            ?suffixWidget,
          ],
        ),
        const SizedBox(height: 7),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: keyboardType,
          onChanged: onChanged,
          validator: validator,
          autovalidateMode: validator != null
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          style: TextStyle(
            fontSize: 14,
            color: isDark ? Colors.white : Colors.black87,
          ),
          decoration: InputDecoration(
            hintText: hint,
            helperText: helperText,
            helperMaxLines: 2,
            hintStyle: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.white38 : Colors.grey.shade500,
            ),
            prefixIcon: maxLines == 1
                ? Icon(icon, color: iconCol, size: 20)
                : null,
            filled: true,
            fillColor: fill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: borderCol),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: borderCol),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: primaryColor, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _DateSelectorField extends StatelessWidget {
  final String label;
  final String valueText;
  final VoidCallback onTap;

  const _DateSelectorField({
    required this.label,
    required this.valueText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? const Color(0xFF18221B) : const Color(0xFFF7FAF7);
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : const Color(0xFFDCE6DC);
    final iconCol = isDark
        ? const Color(0xFF81C784)
        : LaporanColors.textFieldIcon;
    final labelColor = isDark ? Colors.white : const Color(0xFF24352A);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: labelColor,
          ),
        ),
        const SizedBox(height: 7),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: borderCol),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_today_outlined, size: 19, color: iconCol),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    valueText,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: labelColor,
                    ),
                  ),
                ),
                Icon(Icons.edit_calendar_rounded, size: 18, color: iconCol),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StepTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _StepTabButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = isDark ? const Color(0xFF245C3A) : Colors.white;
    final activeFg = isDark ? Colors.white : const Color(0xFF245C3A);
    final inactiveFg = isDark ? Colors.white70 : const Color(0xFF6E7A72);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: isSelected ? activeFg : inactiveFg),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? activeFg : inactiveFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityTemplatePicker extends StatelessWidget {
  final List<Map<String, dynamic>> templates;
  final void Function(String jenisLaporan, {Map<String, dynamic>? existing}) onSelect;

  const _ActivityTemplatePicker({
    required this.templates,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _DragHandle(),
            const SizedBox(height: 14),
            const Text(
              'Pilih Template Laporan Kegiatan',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            ...templates.map((tpl) => _TypeOption(
                  icon: ReportTemplateManager.iconFromKey(
                    tpl['iconKey']?.toString(),
                  ),
                  title: (tpl['title'] ?? 'Laporan Kegiatan').toString(),
                  subtitle: (tpl['description'] ?? '').toString(),
                  onTap: () {
                    Navigator.pop(context);
                    onSelect((tpl['title'] ?? 'Laporan Kegiatan').toString());
                  },
                )),
          ],
        ),
      ),
    );
  }
}

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark
        ? const Color(0xFF26352B)
        : LaporanColors.templateBackground;
    final cardBorder = isDark
        ? const Color(0xFF2E3D34)
        : LaporanColors.borderDetail;
    final primaryColor = isDark
        ? const Color(0xFF81C784)
        : LaporanColors.primary;
    final titleColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white70 : Colors.grey.shade600;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cardBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: primaryColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: primaryColor, size: 23),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      color: titleColor,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: subColor),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 15,
              color: isDark ? Colors.white38 : Colors.grey,
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoButton extends StatelessWidget {
  final VoidCallback onTap;
  const _PhotoButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? const Color(0xFF18221B) : const Color(0xFFF7FAF7);
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : const Color(0xFFDCE6DC);
    final primaryColor = isDark
        ? const Color(0xFF81C784)
        : LaporanColors.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 15),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderCol),
        ),
        child: Row(
          children: [
            Icon(Icons.add_a_photo_rounded, color: primaryColor, size: 25),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ambil Foto Lokasi (Kamera + Geolocator)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Rekam foto kegiatan beserta koordinat GPS & alamat otomatis',
                    style: TextStyle(
                      color: isDark ? Colors.white60 : Colors.grey,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 15,
              color: isDark ? Colors.white38 : Colors.grey,
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 20,
            color: isDark
                ? const Color(0xFF81C784)
                : LaporanColors.textFieldIcon,
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 68,
            child: Text(
              title,
              style: TextStyle(
                color: isDark ? Colors.white60 : Colors.grey,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
