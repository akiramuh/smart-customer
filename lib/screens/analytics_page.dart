import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/customer_event.dart';
import '../services/api_service.dart';
import '../utils/csv_export.dart';
import '../widgets/info_card.dart';

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key});

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  final ApiService _api = ApiService();

  late DateTimeRange _range;
  late Stream<List<CustomerEvent>> _historyStream;

  @override
  void initState() {
    super.initState();
    _range = _defaultRange();
    _historyStream = _streamForRange(_range);
  }

  DateTimeRange _defaultRange() {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    return DateTimeRange(
      start: end.subtract(const Duration(days: 6)),
      end: end,
    );
  }

  Stream<List<CustomerEvent>> _streamForRange(DateTimeRange range) {
    final startAt = DateTime(
      range.start.year,
      range.start.month,
      range.start.day,
    );
    final endBefore = DateTime(
      range.end.year,
      range.end.month,
      range.end.day,
    ).add(const Duration(days: 1));

    return _api.watchHistory(startAt: startAt, endBefore: endBefore);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range,
      helpText: 'Pilih periode analitik',
      saveText: 'Terapkan',
    );

    if (selected != null && mounted) {
      setState(() {
        _range = selected;
        _historyStream = _streamForRange(selected);
      });
    }
  }

  void _resetRange() {
    final range = _defaultRange();
    setState(() {
      _range = range;
      _historyStream = _streamForRange(range);
    });
  }

  AnalyticsSummary _summarize(List<CustomerEvent> records) {
    if (records.isEmpty) {
      return const AnalyticsSummary(
        averageVisitors: 'Belum ada data',
        busiestHour: 'Belum ada data',
        highestDensity: 'Belum ada data',
        lowestDensity: 'Belum ada data',
      );
    }

    final values = records.map((record) => record.customersInside).toList();
    final average = values.reduce((a, b) => a + b) / values.length;
    final highest = values.reduce((a, b) => a > b ? a : b);
    final lowest = values.reduce((a, b) => a < b ? a : b);
    final byHour = <int, List<int>>{};

    for (final record in records) {
      final hour = record.timestamp?.toLocal().hour;
      if (hour != null) {
        byHour.putIfAbsent(hour, () => <int>[]).add(record.customersInside);
      }
    }

    var busiestHour = 0;
    var busiestAverage = -1.0;
    for (final entry in byHour.entries) {
      final hourAverage =
          entry.value.reduce((a, b) => a + b) / entry.value.length;
      if (hourAverage > busiestAverage) {
        busiestAverage = hourAverage;
        busiestHour = entry.key;
      }
    }

    String two(int value) => value.toString().padLeft(2, '0');
    final nextHour = (busiestHour + 1) % 24;

    return AnalyticsSummary(
      averageVisitors: '${average.toStringAsFixed(1)} orang',
      busiestHour: byHour.isEmpty
          ? 'Belum ada data'
          : '${two(busiestHour)}:00 - ${two(nextHour)}:00',
      highestDensity: '$highest orang',
      lowestDensity: '$lowest orang',
    );
  }

  String _rangeLabel() =>
      '${_date(_range.start)} – ${_date(_range.end)}';

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/'
      '${value.year}';

  String _readableError(Object? error) {
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'Akses Firestore ditolak. Pastikan akun memiliki dokumen users/{UID}, role admin/operator/viewer, dan disabled bernilai false atau tidak ada.';
        case 'failed-precondition':
          return 'Firestore meminta konfigurasi indeks atau prasyarat query. Periksa detail teknis di bawah.';
        case 'unavailable':
          return 'Firestore sedang tidak tersedia. Periksa koneksi internet lalu coba lagi.';
        case 'unauthenticated':
          return 'Sesi login tidak valid. Silakan keluar lalu login kembali.';
        default:
          return 'Firestore mengembalikan error: ${error.code}.';
      }
    }
    return 'Terjadi kesalahan saat membaca data analitik.';
  }

  void _retryLoading() {
    setState(() {
      _historyStream = _streamForRange(_range);
    });
  }

  void _export(List<CustomerEvent> records) {
    final rows = <List<Object?>>[
      ['Waktu', 'Jumlah pengunjung di dalam', 'Kapasitas maksimum', 'Kepadatan'],
      ...records.map((record) => <Object?>[
            record.timestamp?.toLocal().toIso8601String() ?? record.time,
            record.customersInside,
            record.maxCapacity,
            record.densityStatus,
          ]),
    ];
    downloadCsv('smart-customer-analitik.csv', rows);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Ekspor ${records.length} baris dimulai.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analitik'),
        backgroundColor: Colors.white,
      ),
      body: StreamBuilder<List<CustomerEvent>>(
        stream: _historyStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final exceedsRangeLimit =
                error is AnalyticsRangeLimitException;
            final technicalDetails = error is FirebaseException
                ? '${error.code}: ${error.message ?? 'Tidak ada detail dari Firebase.'}'
                : error.toString();

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        exceedsRangeLimit
                            ? Icons.filter_alt_off_rounded
                            : Icons.cloud_off_rounded,
                        size: 42,
                        color: Colors.grey,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        exceedsRangeLimit
                            ? 'Rentang data terlalu luas'
                            : 'Gagal memuat analitik',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        exceedsRangeLimit
                            ? 'Periode ini melebihi batas '
                                '${ApiService.maxAnalyticsRecords} dokumen per '
                                'permintaan. Perkecil rentang tanggal lalu coba lagi.'
                            : _readableError(error),
                        textAlign: TextAlign.center,
                      ),
                      if (!exceedsRangeLimit) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: SelectableText(
                            technicalDetails,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _retryLoading,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Coba lagi'),
                          ),
                          if (exceedsRangeLimit)
                            FilledButton.icon(
                              onPressed: _pickRange,
                              icon: const Icon(Icons.date_range_rounded),
                              label: const Text('Perkecil rentang tanggal'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final records = snapshot.data ?? const <CustomerEvent>[];
          final summary = _summarize(records);

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
            children: [
              const Text(
                'Analitik Pengunjung',
                style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Ringkasan dihitung dari snapshot Firestore dalam rentang tanggal yang dipilih.',
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickRange,
                    icon: const Icon(Icons.date_range_rounded),
                    label: Text(_rangeLabel()),
                  ),
                  TextButton.icon(
                    onPressed: _resetRange,
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: const Text('7 hari terakhir'),
                  ),
                  FilledButton.icon(
                    onPressed: records.isEmpty ? null : () => _export(records),
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Ekspor CSV'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '${records.length} titik data pada ${_rangeLabel()}',
                style: const TextStyle(
                  color: Color(0xFF667085),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Batas aman: ${ApiService.maxAnalyticsRecords} snapshot '
                'per permintaan. Perkecil periode bila batas terlampaui.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey,
                    ),
              ),
              const SizedBox(height: 16),
              if (records.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Tidak ada snapshot pada periode yang dipilih. Pilih rentang tanggal lain atau tunggu data baru.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else ...[
                InfoCard(
                  title: 'Rata-rata Pengunjung',
                  value: summary.averageVisitors,
                  icon: Icons.people,
                ),
                InfoCard(
                  title: 'Jam Paling Ramai',
                  value: summary.busiestHour,
                  icon: Icons.access_time,
                ),
                InfoCard(
                  title: 'Kepadatan Tertinggi',
                  value: summary.highestDensity,
                  icon: Icons.trending_up,
                ),
                InfoCard(
                  title: 'Kepadatan Terendah',
                  value: summary.lowestDensity,
                  icon: Icons.trending_down,
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, color: Color(0xFF175CD3)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Query menggunakan batas waktu Firestore untuk mengambil seluruh snapshot pada periode yang dipilih.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
