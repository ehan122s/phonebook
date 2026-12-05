import 'package:flutter/material.dart';

import '../admin_theme.dart';

class AdminMonitoringComparisonCard extends StatefulWidget {
  final Map<String, dynamic> comparison;
  final DateTime? compareFrom;
  final DateTime? compareTo;
  final void Function(DateTimeRange periodA, DateTimeRange periodB)
  onPresetChanged;
  final ValueChanged<DateTimeRange> onRangeChanged;

  const AdminMonitoringComparisonCard({
    super.key,
    required this.comparison,
    required this.compareFrom,
    required this.compareTo,
    required this.onPresetChanged,
    required this.onRangeChanged,
  });

  @override
  State<AdminMonitoringComparisonCard> createState() =>
      _AdminMonitoringComparisonCardState();
}

class _AdminMonitoringComparisonCardState
    extends State<AdminMonitoringComparisonCard> {
  String _selectedView = 'Periode';

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  List<dynamic> _list(dynamic value) =>
      value is List ? List<dynamic>.from(value) : <dynamic>[];

  double _number(dynamic value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  DateTimeRange _aRange(int days) {
    final today = DateTime.now();
    final aEnd = DateTime(today.year, today.month, today.day);
    return DateTimeRange(
      start: aEnd.subtract(Duration(days: days - 1)),
      end: aEnd,
    );
  }

  void _applyPreset(int days) {
    final periodA = _aRange(days);
    final periodBEnd = periodA.start.subtract(const Duration(days: 1));
    final periodB = DateTimeRange(
      start: periodBEnd.subtract(Duration(days: days - 1)),
      end: periodBEnd,
    );
    widget.onPresetChanged(periodA, periodB);
  }

  Future<void> _selectCustomRange() async {
    final periodB = _map(widget.comparison['period_b']);
    final initialStart =
        widget.compareFrom ??
        _parseDate(periodB['date_from']) ??
        DateTime.now();
    final initialEnd =
        widget.compareTo ?? _parseDate(periodB['date_to']) ?? initialStart;
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(
        start: initialStart.isAfter(initialEnd) ? initialEnd : initialStart,
        end: initialStart.isAfter(initialEnd) ? initialStart : initialEnd,
      ),
      helpText: 'Pilih Tanggal Pembanding',
    );
    if (selected != null) widget.onRangeChanged(selected);
  }

  Widget _emptyState(AdminTheme theme, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.surfaceBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(color: theme.textSecondary, fontSize: 14, height: 1.4),
      ),
    );
  }

  Widget _periodPanel(
    AdminTheme theme,
    String title,
    Map<String, dynamic> period,
  ) {
    final metrics = [
      ('Total laporan', period['total_reports'] ?? 0),
      ('Menunggu', period['pending_reports'] ?? 0),
      ('Diproses', period['processed_reports'] ?? 0),
      ('Laporan monitoring', period['monitoring_reports'] ?? 0),
      (
        'Rata-rata capaian',
        period['avg_achievement_percentage'] == null
            ? '-'
            : '${_number(period['avg_achievement_percentage']).toStringAsFixed(1)}%',
      ),
    ];
    return Container(
      constraints: const BoxConstraints(minWidth: 220),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.surfaceBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: theme.primaryAccent,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            period['label']?.toString() ?? '-',
            style: TextStyle(color: theme.textSecondary, fontSize: 13),
          ),
          const Divider(height: 22),
          ...metrics.map(
            (metric) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      metric.$1,
                      style: TextStyle(
                        color: theme.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${metric.$2}',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _deltaBadge(
    AdminTheme theme,
    String label,
    dynamic rawValue, {
    String suffix = '',
  }) {
    final value = _number(rawValue);
    final isUp = value > 0;
    final color = value == 0
        ? theme.textSecondary
        : isUp
        ? (theme.isDark ? const Color(0xFF8FE3A6) : const Color(0xFF16804A))
        : (theme.isDark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E));
    final text = rawValue == null
        ? '$label: tidak tersedia'
        : '$label: ${value > 0 ? '+' : ''}${value.toStringAsFixed(rawValue is int || rawValue is double ? 0 : 1)}$suffix';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _periodView(AdminTheme theme, Map<String, dynamic> comparison) {
    final periodA = _map(comparison['period_a']);
    final periodB = _map(comparison['period_b']);
    if (_number(periodA['total_reports']) == 0 &&
        _number(periodB['total_reports']) == 0) {
      return _emptyState(theme, 'Belum ada laporan pada periode yang dipilih.');
    }
    final deltas = _map(comparison['deltas']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _deltaBadge(theme, 'Total laporan', deltas['total_reports_diff']),
            _deltaBadge(
              theme,
              'Perubahan total',
              deltas['total_reports_pct'],
              suffix: '%',
            ),
            _deltaBadge(
              theme,
              'Laporan diproses',
              deltas['processed_reports_diff'],
            ),
            _deltaBadge(
              theme,
              'Selisih capaian',
              deltas['avg_achievement_diff'],
              suffix: ' poin %',
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 620;
            final panelWidth = stacked
                ? constraints.maxWidth
                : (constraints.maxWidth - 13) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: panelWidth,
                  child: _periodPanel(theme, 'Periode Ini', periodA),
                ),
                SizedBox(
                  width: panelWidth,
                  child: _periodPanel(theme, 'Periode Sebelumnya', periodB),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _comparisonRows(
    AdminTheme theme,
    List<dynamic> values, {
    required String labelKey,
  }) {
    final rows = values.whereType<Map>().map(_map).toList();
    if (rows.isEmpty) {
      return _emptyState(theme, 'Belum ada data untuk dibandingkan.');
    }
    final maxValue = rows.fold<double>(0, (max, row) {
      final current = _number(row['period_a']) > _number(row['period_b'])
          ? _number(row['period_a'])
          : _number(row['period_b']);
      return current > max ? current : max;
    });
    return Column(
      children: rows.map((row) {
        final countA = _number(row['period_a']);
        final countB = _number(row['period_b']);
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.surfaceBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                row[labelKey]?.toString() ?? 'Tidak diketahui',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              _barRow(
                theme,
                'Periode Ini',
                countA,
                maxValue,
                AdminTheme.kPrimary,
              ),
              const SizedBox(height: 8),
              _barRow(
                theme,
                'Periode Sebelumnya',
                countB,
                maxValue,
                const Color(0xFFB26A00),
              ),
              const SizedBox(height: 6),
              Text(
                'Selisih: ${_number(row['diff']) > 0 ? '+' : ''}${_number(row['diff']).toStringAsFixed(0)}',
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _barRow(
    AdminTheme theme,
    String label,
    double value,
    double maxValue,
    Color color,
  ) {
    return Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 100, maxWidth: 150),
          child: Text(
            '$label (${value.toStringAsFixed(0)})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.textSecondary, fontSize: 12),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: LinearProgressIndicator(
            value: maxValue <= 0
                ? 0
                : (value / maxValue).clamp(0.0, 1.0).toDouble(),
            minHeight: 9,
            borderRadius: BorderRadius.circular(6),
            color: theme.isDark && color == AdminTheme.kPrimary
                ? const Color(0xFF81C784)
                : (theme.isDark && color == const Color(0xFFB26A00)
                      ? const Color(0xFFFFC857)
                      : color),
            backgroundColor: theme.borderColor,
          ),
        ),
      ],
    );
  }

  Widget _monitoringView(AdminTheme theme, Map<String, dynamic> comparison) {
    final indicators = _map(comparison['monitoring_indicators']);
    final periodA = _map(indicators['period_a']);
    final periodB = _map(indicators['period_b']);
    if (periodA['available'] != true || periodB['available'] != true) {
      return _emptyState(
        theme,
        'Data capaian monitoring belum tersedia pada sumber data laporan.',
      );
    }
    if (_number(periodA['report_count']) == 0 &&
        _number(periodB['report_count']) == 0) {
      return _emptyState(
        theme,
        'Belum ada laporan monitoring pada periode ini.',
      );
    }
    final byUnit = _list(comparison['by_unit']);
    return LayoutBuilder(
      builder: (context, constraints) {
        final panelWidth = constraints.maxWidth < 620
            ? constraints.maxWidth
            : (constraints.maxWidth - 13) / 2;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _indicatorPanel(theme, 'Periode Ini', periodA, panelWidth),
                _indicatorPanel(
                  theme,
                  'Periode Sebelumnya',
                  periodB,
                  panelWidth,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Target vs Hasil Aktual per Satuan',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (byUnit.isEmpty)
              _emptyState(theme, 'Belum ada data satuan monitoring.')
            else
              ...byUnit.whereType<Map>().map((raw) {
                final row = _map(raw);
                final unit = row['unit']?.toString() ?? 'tanpa satuan';
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.surfaceBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        unit,
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'A: ${_number(row['total_target_a']).toStringAsFixed(1)} target / ${_number(row['total_actual_a']).toStringAsFixed(1)} aktual • ${row['avg_achievement_a'] == null ? '-' : '${_number(row['avg_achievement_a']).toStringAsFixed(1)}%'}',
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'B: ${_number(row['total_target_b']).toStringAsFixed(1)} target / ${_number(row['total_actual_b']).toStringAsFixed(1)} aktual • ${row['avg_achievement_b'] == null ? '-' : '${_number(row['avg_achievement_b']).toStringAsFixed(1)}%'}',
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  Widget _indicatorPanel(
    AdminTheme theme,
    String title,
    Map<String, dynamic> indicators,
    double width,
  ) {
    final average = indicators['avg_achievement_percentage'];
    final metrics = [
      ('Tercapai', indicators['tercapai'] ?? 0),
      ('Belum Tercapai', indicators['belum_tercapai'] ?? 0),
      ('Tidak Tercapai', indicators['tidak_tercapai'] ?? 0),
      ('Perlu Diperiksa', indicators['perlu_diperiksa'] ?? 0),
      (
        'Rata-rata capaian',
        average == null ? '-' : '${_number(average).toStringAsFixed(1)}%',
      ),
    ];
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.surfaceBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: theme.primaryAccent,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            ...metrics.map(
              (metric) => Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        metric.$1,
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${metric.$2}',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AdminTheme.of(context);
    final comparison = widget.comparison;
    final periodB = _map(comparison['period_b']);
    final selectedFrom = widget.compareFrom ?? _parseDate(periodB['date_from']);
    final selectedTo = widget.compareTo ?? _parseDate(periodB['date_to']);
    final selectedDays = selectedFrom != null && selectedTo != null
        ? selectedTo.difference(selectedFrom).inDays + 1
        : 0;
    final isCustom = selectedDays != 7 && selectedDays != 30;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Monitoring Perbandingan Data',
            style: TextStyle(
              color: theme.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Bandingkan laporan dan capaian antarperiode.',
            style: TextStyle(color: theme.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('7 Hari vs Sebelumnya'),
                selected: selectedDays == 7,
                onSelected: (_) => _applyPreset(7),
              ),
              ChoiceChip(
                label: const Text('30 Hari vs Sebelumnya'),
                selected: selectedDays == 30,
                onSelected: (_) => _applyPreset(30),
              ),
              ChoiceChip(
                label: Text(
                  isCustom && selectedFrom != null && selectedTo != null
                      ? 'Kustom: ${_formatDate(selectedFrom)} - ${_formatDate(selectedTo)}'
                      : 'Pilih Tanggal Pembanding',
                ),
                selected: isCustom,
                onSelected: (_) => _selectCustomRange(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final view in [
                  'Periode',
                  'Kategori',
                  'Lokasi',
                  'Capaian Monitoring',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(view),
                      selected: _selectedView == view,
                      onSelected: (_) => setState(() => _selectedView = view),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (comparison['available'] != true)
            _emptyState(theme, 'Data perbandingan belum tersedia.')
          else if (_selectedView == 'Periode')
            _periodView(theme, comparison)
          else if (_selectedView == 'Kategori')
            _comparisonRows(
              theme,
              _list(comparison['by_category']),
              labelKey: 'category_name',
            )
          else if (_selectedView == 'Lokasi')
            _comparisonRows(
              theme,
              _list(comparison['by_location']),
              labelKey: 'location',
            )
          else
            _monitoringView(theme, comparison),
        ],
      ),
    );
  }
}
