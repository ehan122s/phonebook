import 'package:flutter/material.dart';

import '../../constants/laporan_constants.dart';
import '../../services/monitoring_calculator.dart';

class UserMonitoringComparisonCard extends StatefulWidget {
  final List<Map<String, dynamic>> reports;

  const UserMonitoringComparisonCard({super.key, required this.reports});

  @override
  State<UserMonitoringComparisonCard> createState() =>
      _UserMonitoringComparisonCardState();
}

class _UserMonitoringComparisonCardState
    extends State<UserMonitoringComparisonCard> {
  String _filterType = 'Satuan Target';
  String _selectedFilter = 'Semua';

  List<Map<String, dynamic>> get _monitoringReports => widget.reports
      .where((r) => MonitoringCalculator.isMonitoringReportType(
            r['jenis']?.toString(),
            r['report_type']?.toString(),
          ))
      .toList();

  Map<String, dynamic> _merged(Map<String, dynamic> report) =>
      MonitoringCalculator.extractMonitoringMap(report);

  @override
  Widget build(BuildContext context) {
    final reports = _monitoringReports;
    if (reports.isEmpty) return const SizedBox.shrink();

    final options = <String>{'Semua'};
    for (final report in reports) {
      final merged = _merged(report);
      final value = _filterType == 'Satuan Target'
          ? (report['target_unit'] ?? merged['target_unit'])
          : _filterType == 'Periode'
              ? (report['monitoring_period'] ?? merged['monitoring_period'])
              : (report['lokasi'] ?? report['location']);
      final text = value?.toString().trim();
      if (text != null && text.isNotEmpty) options.add(text);
    }
    if (!options.contains(_selectedFilter)) _selectedFilter = 'Semua';

    final filtered = reports.where((report) {
      if (_selectedFilter == 'Semua') return true;
      final merged = _merged(report);
      final value = _filterType == 'Satuan Target'
          ? (report['target_unit'] ?? merged['target_unit'])
          : _filterType == 'Periode'
              ? (report['monitoring_period'] ?? merged['monitoring_period'])
              : (report['lokasi'] ?? report['location']);
      return value?.toString().trim().toLowerCase() ==
          _selectedFilter.toLowerCase();
    }).toList();

    double target = 0;
    double actual = 0;
    double achievementSum = 0;
    int achievementCount = 0;
    for (final report in filtered) {
      final merged = _merged(report);
      final unit = (report['target_unit'] ?? merged['target_unit'])
          ?.toString();
      final calc = MonitoringCalculator.calculate(
        target: report['target_value'] ?? merged['target_value'],
        actual: report['actual_value'] ?? merged['actual_value'],
        unit: unit,
      );
      if (calc.targetValue != null) target += calc.targetValue!;
      if (calc.actualValue != null) actual += calc.actualValue!;
      if (calc.achievementPercentage != null) {
        achievementSum += calc.achievementPercentage!;
        achievementCount++;
      }
    }
    final average = achievementCount == 0
        ? null
        : achievementSum / achievementCount;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LaporanColors.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Perbandingan Data Monitoring Saya',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ['Satuan Target', 'Periode', 'Lokasi'].map((type) {
              return ChoiceChip(
                label: Text(type),
                selected: _filterType == type,
                onSelected: (_) => setState(() {
                  _filterType = type;
                  _selectedFilter = 'Semua';
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedFilter,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              labelText: 'Filter',
            ),
            items: options
                .map((value) => DropdownMenuItem(
                      value: value,
                      child: Text(value, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _selectedFilter = value);
            },
          ),
          const SizedBox(height: 12),
          Text(
            'Total target: ${MonitoringCalculator.formatNumber(target)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Total hasil aktual: ${MonitoringCalculator.formatNumber(actual)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Rata-rata progres: ${average == null ? '-' : '${MonitoringCalculator.formatNumber(average)}%'}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
