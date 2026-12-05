import 'package:flutter/material.dart';

import '../../constants/laporan_constants.dart';
import '../../services/monitoring_calculator.dart';

class MonitoringStatusBadge extends StatelessWidget {
  final String status;
  final bool compact;

  const MonitoringStatusBadge({
    super.key,
    required this.status,
    this.compact = false,
  });

  Color _backgroundColor() {
    switch (status) {
      case MonitoringCalculator.statusAchieved:
        return const Color(0xFFE8F5E9);
      case MonitoringCalculator.statusNotAchieved:
        return const Color(0xFFFFF3E0);
      default:
        return const Color(0xFFFFEBEE);
    }
  }

  Color _foregroundColor() {
    switch (status) {
      case MonitoringCalculator.statusAchieved:
        return const Color(0xFF2E7D32);
      case MonitoringCalculator.statusNotAchieved:
        return const Color(0xFFE65100);
      default:
        return const Color(0xFFC62828);
    }
  }

  IconData _icon() {
    switch (status) {
      case MonitoringCalculator.statusAchieved:
        return Icons.check_circle_outline_rounded;
      case MonitoringCalculator.statusNotAchieved:
        return Icons.timelapse_rounded;
      default:
        return Icons.warning_amber_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? switch (status) {
            MonitoringCalculator.statusAchieved => const Color(0xFF1B3B22),
            MonitoringCalculator.statusNotAchieved => const Color(0xFF3B2B11),
            _ => const Color(0xFF3B1F22),
          }
        : _backgroundColor();
    final fg = isDark
        ? switch (status) {
            MonitoringCalculator.statusAchieved => const Color(0xFFA5D6A7),
            MonitoringCalculator.statusNotAchieved => const Color(0xFFFFCC80),
            _ => const Color(0xFFEF9A9A),
          }
        : _foregroundColor();

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 9 : 11,
        vertical: compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon(), size: compact ? 13 : 15, color: fg),
          const SizedBox(width: 4),
          Text(
            status,
            style: TextStyle(
              fontSize: compact ? 12 : 12.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class MonitoringReportFormSections extends StatelessWidget {
  final TextEditingController activityNameController;
  final TextEditingController monitoringPeriodController;
  final TextEditingController officerNameController;
  final TextEditingController categoryNameController;
  final TextEditingController targetNameController;
  final TextEditingController targetValueController;
  final TextEditingController targetPeriodController;
  final TextEditingController targetNotesController;
  final TextEditingController customUnitController;
  final TextEditingController actualValueController;
  final TextEditingController actualUnitController;
  final TextEditingController actualNotesController;
  final TextEditingController fieldFactsController;
  final TextEditingController obstaclesController;
  final TextEditingController failureCausesController;
  final TextEditingController recommendationsController;
  final TextEditingController followUpPlanController;
  final String selectedUnit;
  final DateTime? nextTargetDate;
  final ValueChanged<String> onUnitChanged;
  final VoidCallback onPickNextTargetDate;
  final VoidCallback onClearNextTargetDate;
  final VoidCallback onValuesChanged;
  final Widget Function({
    required TextEditingController controller,
    required String label,
    required String hint,
    IconData? icon,
    int maxLines,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    ValueChanged<String>? onChanged,
  })
  fieldBuilder;

  const MonitoringReportFormSections({
    super.key,
    required this.activityNameController,
    required this.monitoringPeriodController,
    required this.officerNameController,
    required this.categoryNameController,
    required this.targetNameController,
    required this.targetValueController,
    required this.targetPeriodController,
    required this.targetNotesController,
    required this.customUnitController,
    required this.actualValueController,
    required this.actualUnitController,
    required this.actualNotesController,
    required this.fieldFactsController,
    required this.obstaclesController,
    required this.failureCausesController,
    required this.recommendationsController,
    required this.followUpPlanController,
    required this.selectedUnit,
    required this.nextTargetDate,
    required this.onUnitChanged,
    required this.onPickNextTargetDate,
    required this.onClearNextTargetDate,
    required this.onValuesChanged,
    required this.fieldBuilder,
  });

  String get _effectiveUnit {
    if (selectedUnit == 'Lainnya') {
      final custom = customUnitController.text.trim();
      return custom.isEmpty ? 'satuan' : custom;
    }
    return selectedUnit.trim().isEmpty ? 'satuan' : selectedUnit.trim();
  }

  String _formatDateLabel(DateTime? date) {
    if (date == null) return 'Pilih target tanggal penyelesaian';
    const months = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final calc = MonitoringCalculator.calculate(
      target: targetValueController.text,
      actual: actualValueController.text,
      unit: _effectiveUnit,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SubSectionHeader(
          badge: 'A',
          title: 'Identitas Kegiatan Monitoring',
          subtitle: 'Detail kegiatan yang dimonitor dan pelaksana lapangan.',
        ),
        const SizedBox(height: 10),
        fieldBuilder(
          controller: activityNameController,
          label: 'Nama Kegiatan yang Dimonitor *',
          hint: 'Contoh: Pembinaan Kelompok Tani Hutan',
          icon: Icons.assignment_outlined,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Nama kegiatan wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: monitoringPeriodController,
          label: 'Periode Monitoring *',
          hint: 'Contoh: Triwulan II 2026 / Bulan November',
          icon: Icons.date_range_outlined,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Periode monitoring wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: officerNameController,
          label: 'Nama Petugas / Pelaksana *',
          hint: 'Nama penyuluh atau tim monitoring lapangan',
          icon: Icons.badge_outlined,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Nama petugas wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: categoryNameController,
          label: 'Kategori Kegiatan (opsional)',
          hint: 'Contoh: Penyuluhan, TRK, Rehabilitasi',
          icon: Icons.category_outlined,
        ),
        const SizedBox(height: 18),
        _SubSectionHeader(
          badge: 'B',
          title: 'Target Kegiatan Direncanakan',
          subtitle: 'Isi target numerik beserta periode dan satuan kegiatan.',
        ),
        const SizedBox(height: 10),
        fieldBuilder(
          controller: targetNameController,
          label: 'Nama Target *',
          hint: 'Contoh: Kelompok Tani binaan',
          icon: Icons.outlined_flag,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Nama target wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: fieldBuilder(
                controller: targetValueController,
                label: 'Angka Target *',
                hint: 'Contoh: 5',
                icon: Icons.flag_outlined,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => onValuesChanged(),
                validator: (val) {
                  final parsed = MonitoringCalculator.parseNumber(val);
                  if (parsed == null || parsed <= 0) {
                    return 'Target > 0';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: fieldBuilder(
                controller: targetPeriodController,
                label: 'Periode Target *',
                hint: 'Contoh: 2 bulan',
                icon: Icons.schedule_outlined,
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Periode wajib'
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Satuan Target *',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1F2937),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: MonitoringCalculator.defaultUnits.map((unit) {
            final bool isSelected = selectedUnit == unit;
            return ChoiceChip(
              label: Text(unit),
              selected: isSelected,
              onSelected: (_) => onUnitChanged(unit),
              selectedColor: LaporanColors.primary.withValues(alpha: 0.16),
              backgroundColor: LaporanColors.fieldFill,
              side: BorderSide(
                color: isSelected
                    ? LaporanColors.primary
                    : LaporanColors.borderCard,
              ),
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? LaporanColors.primary
                    : const Color(0xFF374151),
              ),
            );
          }).toList(),
        ),
        if (selectedUnit == 'Lainnya') ...[
          const SizedBox(height: 10),
          fieldBuilder(
            controller: customUnitController,
            label: 'Satuan Kustom *',
            hint: 'Contoh: paket, bibit, unit, desa',
            icon: Icons.edit_outlined,
            onChanged: (_) => onValuesChanged(),
            validator: (val) {
              if (selectedUnit == 'Lainnya' &&
                  (val == null || val.trim().isEmpty)) {
                return 'Masukkan satuan kustom';
              }
              return null;
            },
          ),
        ],
        const SizedBox(height: 18),
        fieldBuilder(
          controller: targetNotesController,
          label: 'Keterangan Target (opsional)',
          hint: 'Catatan, ruang lingkup, atau rincian target',
          icon: Icons.notes_outlined,
          maxLines: 2,
        ),
        const SizedBox(height: 18),
        _SubSectionHeader(
          badge: 'C',
          title: 'Hasil Aktual & Fakta Lapangan',
          subtitle:
              'Isi manual capaian nyata di lapangan (tidak terisi otomatis).',
        ),
        const SizedBox(height: 10),
        fieldBuilder(
          controller: actualValueController,
          label: 'Hasil Aktual Dicapai *',
          hint: 'Masukkan angka hasil nyata yang dicapai',
          icon: Icons.analytics_outlined,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => onValuesChanged(),
          validator: (val) {
            final parsed = MonitoringCalculator.parseNumber(val);
            if (parsed == null || parsed < 0) {
              return 'Hasil aktual minimal 0';
            }
            return null;
          },
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: actualUnitController,
          label: 'Satuan Hasil Aktual *',
          hint: 'Default mengikuti satuan target',
          icon: Icons.straighten_outlined,
          onChanged: (_) => onValuesChanged(),
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Satuan hasil aktual wajib diisi'
              : null,
        ),
        if (actualUnitController.text.trim().isNotEmpty &&
            actualUnitController.text.trim().toLowerCase() !=
                _effectiveUnit.toLowerCase()) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFFE65100).withValues(alpha: 0.45),
              ),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: Color(0xFFE65100),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Satuan hasil aktual berbeda dari satuan target. Perbandingan disimpan terpisah dan harus ditinjau.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF8A4B08)),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        fieldBuilder(
          controller: actualNotesController,
          label: 'Keterangan Hasil Aktual (opsional)',
          hint: 'Catatan pencapaian atau kondisi hasil',
          icon: Icons.notes_outlined,
          maxLines: 2,
        ),
        const SizedBox(height: 12),
        _LiveCalculationPanel(calc: calc),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: fieldFactsController,
          label: 'Fakta / Kondisi Nyata di Lapangan *',
          hint: 'Jelaskan kondisi objektif yang ditemukan di lapangan selama monitoring...',
          maxLines: 3,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Fakta lapangan wajib diisi'
              : null,
        ),
        const SizedBox(height: 18),
        _SubSectionHeader(
          badge: 'D',
          title: 'Kendala & Rencana Tindak Lanjut',
          subtitle: 'Catat hambatan, rekomendasi, dan langkah penyelesaian.',
        ),
        const SizedBox(height: 10),
        fieldBuilder(
          controller: obstaclesController,
          label: 'Kendala yang Ditemukan *',
          hint: 'Contoh: Akses jalan rusak akibat hujan / keterbatasan pendamping...',
          maxLines: 3,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Kendala wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: failureCausesController,
          label: 'Penyebab Target Belum Tercapai',
          hint: 'Uraikan faktor penyebab jika target belum tercapai 100% (opsional jika tercapai)',
          maxLines: 2,
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: recommendationsController,
          label: 'Rekomendasi Perbaikan *',
          hint:
              'Saran atau solusi teknis untuk mengatasi kendala di lapangan...',
          maxLines: 3,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Rekomendasi perbaikan wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        fieldBuilder(
          controller: followUpPlanController,
          label: 'Rencana Tindak Lanjut *',
          hint: 'Langkah konkret, PIC, atau jadwal kunjungan lanjutan...',
          maxLines: 3,
          validator: (val) => (val == null || val.trim().isEmpty)
              ? 'Rencana tindak lanjut wajib diisi'
              : null,
        ),
        const SizedBox(height: 12),
        const Text(
          'Target Penyelesaian Berikutnya',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1F2937),
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: onPickNextTargetDate,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(
              color: LaporanColors.fieldFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: LaporanColors.borderCard),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.event_available_outlined,
                  size: 19,
                  color: LaporanColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _formatDateLabel(nextTargetDate),
                    style: TextStyle(
                      fontSize: 13.5,
                      color: nextTargetDate != null
                          ? const Color(0xFF111827)
                          : const Color(0xFF6B7280),
                    ),
                  ),
                ),
                if (nextTargetDate != null)
                  GestureDetector(
                    onTap: onClearNextTargetDate,
                    child: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Color(0xFF6B7280),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SubSectionHeader extends StatelessWidget {
  final String badge;
  final String title;
  final String subtitle;

  const _SubSectionHeader({
    required this.badge,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: LaporanColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: LaporanColors.primary,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              badge,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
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
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1B5E20),
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF4B5563),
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

class _LiveCalculationPanel extends StatelessWidget {
  final MonitoringCalculationResult calc;

  const _LiveCalculationPanel({required this.calc});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E2822)
            : const Color(0xFFF6FAF7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: LaporanColors.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Perhitungan Capaian Otomatis',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFE8F2E8)
                        : const Color(0xFF1F2937),
                  ),
                ),
              ),
              MonitoringStatusBadge(status: calc.status, compact: true),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: calc.progressFraction,
              minHeight: 8,
              backgroundColor: isDark
                  ? const Color(0xFF344238)
                  : const Color(0xFFE5E7EB),
              valueColor: AlwaysStoppedAnimation<Color>(
                calc.isAchieved
                    ? (isDark
                        ? const Color(0xFFA5D6A7)
                        : LaporanColors.primary)
                    : calc.isNotAchieved
                    ? const Color(0xFFEF6C00)
                    : const Color(0xFFC62828),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 420) {
                return Column(
                  children: [
                    Row(
                      children: [
                        _MetricCell(
                          label: 'Target',
                          value: calc.formattedTarget,
                        ),
                        const SizedBox(width: 8),
                        _MetricCell(
                          label: 'Hasil Aktual',
                          value: calc.formattedActual,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _MetricCell(
                          label: 'Capaian',
                          value: calc.formattedPercentage,
                          highlight: true,
                        ),
                        const SizedBox(width: 8),
                        _MetricCell(
                          label: 'Sisa Target',
                          value: calc.formattedRemaining,
                        ),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  _MetricCell(label: 'Target', value: calc.formattedTarget),
                  _MetricCell(
                    label: 'Hasil Aktual',
                    value: calc.formattedActual,
                  ),
                  _MetricCell(
                    label: 'Capaian',
                    value: calc.formattedPercentage,
                    highlight: true,
                  ),
                  _MetricCell(
                    label: 'Sisa Target',
                    value: calc.formattedRemaining,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            MonitoringCalculator.buildComparisonSummary(calc),
            style: TextStyle(
              fontSize: 13,
              color: isDark ? const Color(0xFFD0DDD2) : const Color(0xFF37443A),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _MetricCell({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? const Color(0xFFCFD8D1) : const Color(0xFF4B5A4E),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: highlight
                  ? (isDark
                      ? const Color(0xFFA5D6A7)
                      : LaporanColors.primary)
                  : (isDark
                        ? const Color(0xFFF1F5F2)
                        : const Color(0xFF17231A)),
            ),
          ),
        ],
      ),
    );
  }
}

class MonitoringSummaryCard extends StatelessWidget {
  final Map<String, dynamic> laporan;

  const MonitoringSummaryCard({super.key, required this.laporan});

  String _pick(
    Map<String, dynamic> merged,
    String key, [
    String fallback = '-',
  ]) {
    final direct = laporan[key];
    if (direct != null && direct.toString().trim().isNotEmpty) {
      return direct.toString().trim();
    }
    final nested = merged[key];
    if (nested != null && nested.toString().trim().isNotEmpty) {
      return nested.toString().trim();
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final merged = MonitoringCalculator.extractMonitoringMap(laporan);
    final unit = _pick(merged, 'target_unit', 'satuan');
    final calc = MonitoringCalculator.calculate(
      target: laporan['target_value'] ?? merged['target_value'],
      actual: laporan['actual_value'] ?? merged['actual_value'],
      unit: unit,
    );

    final activityName = _pick(merged, 'activity_name');
    final monitoringPeriod = _pick(merged, 'monitoring_period');
    final officerName = _pick(merged, 'officer_name');
    final targetPeriod = _pick(merged, 'target_period');
    final targetName = _pick(merged, 'target_name');
    final targetNotes = _pick(merged, 'target_notes');
    final actualUnit = _pick(merged, 'actual_unit', unit);
    final actualNotes = _pick(merged, 'actual_notes');
    final categoryName = _pick(merged, 'category_name');
    final fieldFacts = _pick(merged, 'field_facts');
    final obstacles = _pick(merged, 'obstacles');
    final failureCauses = _pick(merged, 'failure_causes');
    final recommendations = _pick(merged, 'recommendations');
    final followUpPlan = _pick(merged, 'follow_up_plan');
    final nextTargetDate = _pick(merged, 'next_target_date');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LiveCalculationPanel(calc: calc),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E2822) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF344238)
                  : LaporanColors.borderCard,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ringkasan Laporan Monitoring',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFFE8F2E8)
                      : const Color(0xFF1F2937),
                ),
              ),
              const SizedBox(height: 10),
              _SummaryRow(label: 'Kegiatan Dimonitor', value: activityName),
              _SummaryRow(label: 'Kategori', value: categoryName),
              _SummaryRow(label: 'Periode Monitoring', value: monitoringPeriod),
              _SummaryRow(label: 'Periode Target', value: targetPeriod),
              _SummaryRow(label: 'Petugas / Pelaksana', value: officerName),
              _SummaryRow(label: 'Nama Target', value: targetName),
              _SummaryRow(label: 'Keterangan Target', value: targetNotes),
              _SummaryRow(label: 'Target', value: calc.formattedTarget),
              _SummaryRow(
                label: 'Hasil Aktual',
                value:
                    '${calc.actualValue == null ? '-' : MonitoringCalculator.formatNumber(calc.actualValue)} $actualUnit',
              ),
              _SummaryRow(label: 'Keterangan Hasil', value: actualNotes),
              const Divider(height: 18),
              _SummaryRow(label: 'Fakta Lapangan', value: fieldFacts),
              _SummaryRow(label: 'Kendala', value: obstacles),
              if (failureCauses != '-')
                _SummaryRow(
                  label: 'Penyebab Belum Tercapai',
                  value: failureCauses,
                ),
              _SummaryRow(label: 'Rekomendasi', value: recommendations),
              _SummaryRow(label: 'Rencana Tindak Lanjut', value: followUpPlan),
              _SummaryRow(
                label: 'Target Penyelesaian Berikutnya',
                value: nextTargetDate,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFFCFD8D1) : const Color(0xFF4B5A4E),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              color: isDark ? const Color(0xFFF1F5F2) : const Color(0xFF17231A),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}
