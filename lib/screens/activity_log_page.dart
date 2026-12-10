import 'package:flutter/material.dart';

import '../services/activity_log_service.dart';

class ActivityLogPage extends StatelessWidget {
  const ActivityLogPage({super.key, this.logService});

  final ActivityLogService? logService;

  String _date(DateTime? value) {
    if (value == null) return 'Waktu belum tersedia';
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return two(local.day) +
        '/' +
        two(local.month) +
        '/' +
        local.year.toString() +
        ' · ' +
        two(local.hour) +
        ':' +
        two(local.minute) +
        ':' +
        two(local.second);
  }

  IconData _icon(String action) {
    if (action.startsWith('user.')) return Icons.manage_accounts_outlined;
    if (action.contains('camera')) return Icons.videocam_outlined;
    if (action.contains('threshold') || action.contains('capacity')) {
      return Icons.tune_rounded;
    }
    if (action.contains('reset')) return Icons.restart_alt_rounded;
    return Icons.history_rounded;
  }

  Color _color(String action) {
    if (action.endsWith('deleted') || action.endsWith('disabled')) {
      return const Color(0xFFB42318);
    }
    if (action.endsWith('created') || action.endsWith('enabled')) {
      return const Color(0xFF16824B);
    }
    return const Color(0xFF175CD3);
  }

  @override
  Widget build(BuildContext context) {
    final service = logService ?? ActivityLogService();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Log Aktivitas'),
        backgroundColor: Colors.white,
      ),
      body: StreamBuilder<List<ActivityLogEntry>>(
        stream: service.watchLatest(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline, size: 42),
                    SizedBox(height: 12),
                    Text(
                      'Log aktivitas hanya dapat dibaca administrator.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Pastikan akun memiliki role admin dan aturan Firestore terbaru sudah diterapkan.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          final entries = snapshot.data ?? const <ActivityLogEntry>[];
          if (entries.isEmpty) {
            return const Center(
              child: Text('Belum ada aktivitas yang tercatat.'),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
            children: [
              const Text(
                'Jejak Aktivitas Sistem',
                style: TextStyle(
                  color: Color(0xFF152033),
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Menampilkan ' +
                    entries.length.toString() +
                    ' aktivitas terbaru. Log hanya bisa ditambah, tidak bisa diedit atau dihapus dari aplikasi.',
                style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
              const SizedBox(height: 16),
              for (final entry in entries)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: _color(entry.action).withValues(alpha: 0.10),
                      child: Icon(_icon(entry.action), color: _color(entry.action)),
                    ),
                    title: Text(
                      entry.description,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      entry.actorEmail +
                          ' · ' +
                          _date(entry.createdAt) +
                          '\nAksi: ' +
                          entry.action,
                    ),
                    isThreeLine: true,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
