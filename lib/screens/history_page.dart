import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/customer_event.dart';
import '../services/api_service.dart';
import '../utils/csv_export.dart';

enum _HistoryDateFilter {
  today,
  yesterday,
  all;

  String get label {
    switch (this) {
      case _HistoryDateFilter.today:
        return 'Hari Ini';
      case _HistoryDateFilter.yesterday:
        return 'Kemarin';
      case _HistoryDateFilter.all:
        return 'Semua';
    }
  }

  DateTime? get startAt {
    final now = DateTime.now();
    switch (this) {
      case _HistoryDateFilter.today:
        return DateTime(now.year, now.month, now.day);
      case _HistoryDateFilter.yesterday:
        final yesterday = now.subtract(const Duration(days: 1));
        return DateTime(yesterday.year, yesterday.month, yesterday.day);
      case _HistoryDateFilter.all:
        return null;
    }
  }

  DateTime? get endBefore {
    final now = DateTime.now();
    switch (this) {
      case _HistoryDateFilter.today:
        return DateTime(now.year, now.month, now.day + 1);
      case _HistoryDateFilter.yesterday:
        return DateTime(now.year, now.month, now.day);
      case _HistoryDateFilter.all:
        return null;
    }
  }
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  static const int _pageSize = 10;

  _HistoryDateFilter _selectedDateFilter = _HistoryDateFilter.all;

  final ApiService _api = ApiService();
  final List<DocumentSnapshot<Map<String, dynamic>>?> _pageStarts = [null];

  List<CustomerEvent> _records = const [];
  DocumentSnapshot<Map<String, dynamic>>? _nextCursor;
  bool _hasNextPage = false;
  bool _loading = true;
  String? _error;
  int _pageIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadPage(startAfter: null);
  }

  Future<void> _loadPage({
    required DocumentSnapshot<Map<String, dynamic>>? startAfter,
    bool addPageStart = false,
    bool previousPage = false,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final page = await _api.fetchHistoryPage(
        startAfter: startAfter,
        pageSize: _pageSize,
        startAt: _selectedDateFilter.startAt,
        endBefore: _selectedDateFilter.endBefore,
      );
      if (!mounted) return;

      setState(() {
        _records = page.records;
        _nextCursor = page.nextCursor;
        _hasNextPage = page.hasMore;
        _loading = false;

        if (addPageStart) {
          _pageStarts.add(startAfter);
          _pageIndex++;
        } else if (previousPage && _pageIndex > 0) {
          _pageIndex--;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat riwayat. Periksa koneksi dan izin Firestore.';
      });
      debugPrint('History pagination error: $error');
    }
  }

  void _nextPage() {
    final cursor = _nextCursor;
    if (_loading || !_hasNextPage || cursor == null) return;
    _loadPage(startAfter: cursor, addPageStart: true);
  }

  void _previousPage() {
    if (_loading || _pageIndex == 0) return;
    _loadPage(
      startAfter: _pageStarts[_pageIndex - 1],
      previousPage: true,
    );
  }

  void _changeDateFilter(_HistoryDateFilter filter) {
    if (_selectedDateFilter == filter || _loading) return;
    setState(() {
      _selectedDateFilter = filter;
      _pageStarts
        ..clear()
        ..add(null);
      _pageIndex = 0;
      _records = const [];
      _nextCursor = null;
      _hasNextPage = false;
    });
    _loadPage(startAfter: null);
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} $hour:$minute';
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

  void _exportCurrentPage() {
    if (_records.isEmpty) return;

    final rows = <List<Object?>>[
      ['Waktu', 'Jumlah pengunjung di dalam', 'Kapasitas maksimum', 'Kepadatan'],
      ..._records.map((record) => <Object?>[
            record.timestamp == null
                ? record.time
                : _formatDate(record.timestamp!),
            record.customersInside,
            record.maxCapacity,
            record.densityStatus,
          ]),
    ];

    downloadCsv('smart-customer-riwayat-halaman-${_pageIndex + 1}.csv', rows);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Ekspor ${_records.length} baris pada halaman ini dimulai.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat'),
        backgroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _loading
                ? null
                : () => _loadPage(startAfter: _pageStarts[_pageIndex]),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Data Aktivitas Pengunjung',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Data terbaru ditampilkan terlebih dahulu.',
                            style: TextStyle(
                              color: Color(0xFF667085),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _records.isEmpty || _loading
                          ? null
                          : _exportCurrentPage,
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Ekspor CSV'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final filter in _HistoryDateFilter.values)
                      ChoiceChip(
                        label: Text(filter.label),
                        selected: _selectedDateFilter == filter,
                        onSelected: (selected) {
                          if (selected) _changeDateFilter(filter);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading && _records.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: () => _loadPage(
                                  startAfter: _pageStarts[_pageIndex],
                                ),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Coba lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _records.isEmpty
                        ? const Center(
                            child: Text('Belum ada data riwayat pengunjung.'),
                          )
                        : Stack(
                            children: [
                              SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                                scrollDirection: Axis.horizontal,
                                child: SingleChildScrollView(
                                  child: DataTable(
                                    headingRowColor: WidgetStateProperty.all(
                                      const Color(0xFFF2F4F7),
                                    ),
                                    columnSpacing: 34,
                                    horizontalMargin: 16,
                                    columns: const [
                                      DataColumn(
                                        label: Text(
                                          'Waktu',
                                          style: TextStyle(fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      DataColumn(
                                        label: Text(
                                          'Pengunjung',
                                          style: TextStyle(fontWeight: FontWeight.w800),
                                        ),
                                        numeric: true,
                                      ),
                                      DataColumn(
                                        label: Text(
                                          'Kapasitas',
                                          style: TextStyle(fontWeight: FontWeight.w800),
                                        ),
                                        numeric: true,
                                      ),
                                      DataColumn(
                                        label: Text(
                                          'Kepadatan',
                                          style: TextStyle(fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ],
                                    rows: _records.map((record) {
                                      final color = _statusColor(record.densityStatus);
                                      return DataRow(
                                        cells: [
                                          DataCell(
                                            Text(
                                              record.timestamp == null
                                                  ? record.time
                                                  : _formatDate(record.timestamp!),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              record.customersInside.toString(),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          DataCell(Text(record.maxCapacity.toString())),
                                          DataCell(
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 6,
                                              ),
                                              decoration: BoxDecoration(
                                                color: color.withValues(alpha: 0.10),
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              child: Text(
                                                record.densityStatus,
                                                style: TextStyle(
                                                  color: color,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                              if (_loading)
                                const Positioned(
                                  top: 8,
                                  right: 24,
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                            ],
                          ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFE4E7EC))),
            ),
            child: Row(
              children: [
                Text(
                  'Halaman ${_pageIndex + 1} · ${_records.length} data',
                  style: const TextStyle(
                    color: Color(0xFF667085),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _pageIndex == 0 || _loading ? null : _previousPage,
                  icon: const Icon(Icons.chevron_left, size: 18),
                  label: const Text('Sebelumnya'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: !_hasNextPage || _loading ? null : _nextPage,
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: const Text('Berikutnya'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
