import 'package:flutter/material.dart';

import '../models/customer_event.dart';
import '../services/api_service.dart';
import '../utils/csv_export.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late final Stream<List<CustomerEvent>> _historyStream =
      ApiService().watchHistory();
  DateTimeRange? _range;
  String _densityFilter = 'Semua';

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final initial = _range ??
        DateTimeRange(
          start: DateTime(now.year, now.month, now.day)
              .subtract(const Duration(days: 6)),
          end: DateTime(now.year, now.month, now.day),
        );
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: initial,
      helpText: 'Pilih periode riwayat',
      saveText: 'Terapkan',
    );
    if (selected != null && mounted) setState(() => _range = selected);
  }

  List<CustomerEvent> _filter(List<CustomerEvent> records) {
    final range = _range;
    return records.where((record) {
      final timestamp = record.timestamp?.toLocal();
      if (range != null) {
        final start =
            DateTime(range.start.year, range.start.month, range.start.day);
        final endExclusive =
            DateTime(range.end.year, range.end.month, range.end.day)
                .add(const Duration(days: 1));
        if (timestamp == null ||
            timestamp.isBefore(start) ||
            !timestamp.isBefore(endExclusive)) {
          return false;
        }
      }
      return _densityFilter == 'Semua' ||
          record.densityStatus.toUpperCase() == _densityFilter.toUpperCase();
    }).toList(growable: false);
  }

  String _date(DateTime value) =>
      value.day.toString().padLeft(2, '0') +
      '/' +
      value.month.toString().padLeft(2, '0') +
      '/' +
      value.year.toString();

  String _rangeLabel() {
    final range = _range;
    if (range == null) return 'Semua tanggal';
    return _date(range.start) + ' – ' + _date(range.end);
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
    downloadCsv('smart-customer-riwayat.csv', rows);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Ekspor ' + records.length.toString() + ' baris dimulai.')),
    );
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'SEPI':
        return Colors.green;
      case 'RAMAI':
        return Colors.orange;
      case 'SANGAT RAMAI':
        return Colors.red;
      default:
        return Colors.blue;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat'),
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
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Gagal memuat riwayat dari Firestore. Periksa koneksi dan izin akses.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final allRecords = snapshot.data ?? const <CustomerEvent>[];
          final records = _filter(allRecords);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickRange,
                      icon: const Icon(Icons.date_range_rounded),
                      label: Text(_rangeLabel()),
                    ),
                    SizedBox(
                      width: 160,
                      child: DropdownButtonFormField<String>(
                        value: _densityFilter,
                        decoration: const InputDecoration(
                          labelText: 'Kepadatan',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Semua', child: Text('Semua status')),
                          DropdownMenuItem(value: 'SEPI', child: Text('Sepi')),
                          DropdownMenuItem(value: 'NORMAL', child: Text('Normal')),
                          DropdownMenuItem(value: 'RAMAI', child: Text('Ramai')),
                          DropdownMenuItem(value: 'SANGAT RAMAI', child: Text('Sangat ramai')),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _densityFilter = value);
                        },
                      ),
                    ),
                    if (_range != null || _densityFilter != 'Semua')
                      TextButton.icon(
                        onPressed: () => setState(() {
                          _range = null;
                          _densityFilter = 'Semua';
                        }),
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('Reset filter'),
                      ),
                    FilledButton.icon(
                      onPressed: records.isEmpty ? null : () => _export(records),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Ekspor CSV'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    records.length.toString() +
                        ' dari ' +
                        allRecords.length.toString() +
                        ' snapshot · ' +
                        _rangeLabel(),
                    style: const TextStyle(
                      color: Color(0xFF667085),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: records.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Tidak ada riwayat yang cocok dengan filter. Ubah tanggal atau status kepadatan.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                        itemCount: records.length,
                        itemBuilder: (context, index) {
                          final event = records[index];
                          final statusColor = _statusColor(event.densityStatus);
                          final timestamp = event.timestamp?.toLocal();
                          final timeLabel = timestamp == null
                              ? event.time
                              : _date(timestamp) +
                                  ' · ' +
                                  timestamp.hour.toString().padLeft(2, '0') +
                                  ':' +
                                  timestamp.minute.toString().padLeft(2, '0');

                          return Card(
                            margin: const EdgeInsets.only(bottom: 9),
                            child: ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFE3F2FD),
                                child: Icon(
                                  Icons.people,
                                  color: Color(0xFF1565C0),
                                ),
                              ),
                              title: Text(
                                event.customersInside.toString() + ' orang',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(
                                timeLabel + ' · Kapasitas ' + event.maxCapacity.toString(),
                              ),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  event.densityStatus,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
