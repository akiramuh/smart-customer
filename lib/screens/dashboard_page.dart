import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/customer_stats.dart';
import '../models/visitor_command.dart';
import '../services/command_service.dart';
import '../services/realtime_service.dart';
import '../widgets/customer_chart.dart';
import '../widgets/stat_card.dart';
import '../widgets/status_item.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final Stream<CustomerStats> _statsStream =
      RealtimeService().watchStats();

  static const _textDark = Color(0xFF152033);
  static const _muted = Color(0xFF657184);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Smart Customer',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: _textDark,
              ),
            ),
            Text(
              'Monitoring Minimarket',
              style: TextStyle(fontSize: 12, color: _muted),
            ),
          ],
        ),
        actions: const [
          IconButton(
            onPressed: null,
            icon: Icon(Icons.notifications_none, color: _textDark),
          ),
        ],
      ),
      body: StreamBuilder<CustomerStats>(
        stream: _statsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Gagal mengambil data: ${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: Text(
                'Belum ada data pengunjung dari Firestore.',
                textAlign: TextAlign.center,
              ),
            );
          }

          return _DashboardContent(stats: snapshot.data!);
        },
      ),
    );
  }
}

class _DashboardContent extends StatefulWidget {
  final CustomerStats stats;

  const _DashboardContent({required this.stats});

  @override
  State<_DashboardContent> createState() => _DashboardContentState();
}

class _DashboardContentState extends State<_DashboardContent> {
  // Firestore hanya mengirim event saat data berubah, jadi tanpa timer
  // status "data basi" tidak akan pernah muncul ketika ESP32 mati.
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  String _lastUpdateText(CustomerStats stats) {
    final updated = stats.lastUpdated;
    if (updated == null) return 'Tidak ada data';

    final diff = _now.difference(updated);
    if (diff.inSeconds < 60) return '${_formatTime(updated)} (baru saja)';
    if (diff.inMinutes < 60) {
      return '${_formatTime(updated)} (${diff.inMinutes} mnt lalu)';
    }
    if (diff.inHours < 24) {
      return '${_formatTime(updated)} (${diff.inHours} jam lalu)';
    }
    return '${updated.day}/${updated.month}/${updated.year} ${_formatTime(updated)}';
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final sensorActive = stats.isSensorActive(_now);
    final stale = stats.isStale(_now);
    final live = !stats.fromCache && sensorActive;
    final capacity = stats.maxCapacity;
    final capacityText = '${(stats.capacityPercentage * 100).round()}%';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Dashboard',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF152033),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pemantauan kepadatan pengunjung secara real-time',
            style: TextStyle(color: Color(0xFF657184), fontSize: 14),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF1565C0),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'MONITORING REAL-TIME',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            color: live ? Colors.greenAccent : Colors.redAccent,
                            size: 9,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            live ? 'LIVE' : (stale ? 'TERTUNDA' : 'OFFLINE'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'Pengunjung Saat Ini',
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${stats.currentVisitors}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 64,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'orang',
                        style: TextStyle(color: Colors.white70, fontSize: 18),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: stats.capacityPercentage,
                    minHeight: 10,
                    backgroundColor: Colors.white30,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Kapasitas maksimal $capacity orang',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      capacityText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: stats.densityColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Status: ${stats.densityStatus}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (MediaQuery.sizeOf(context).width < 600) ...[
            const SizedBox(height: 16),
            _CameraControlCard(
              actualCameraOnline: sensorActive,
              dataFromCache: stats.fromCache,
              dataIsStale: stale,
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.login,
                  title: 'Masuk Hari Ini',
                  value: '${stats.totalEntry}',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatCard(
                  icon: Icons.logout,
                  title: 'Keluar Hari Ini',
                  value: '${stats.totalExit}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.groups,
                  title: 'Kapasitas',
                  value: '$capacity',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatCard(
                  icon: Icons.sensors,
                  title: 'Sensor',
                  value: sensorActive ? 'Online' : 'Offline',
                  valueColor: sensorActive ? Colors.green : Colors.red,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tren Pengunjung',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  '24 snapshot historis terakhir · interval sekitar 1 menit',
                  style: TextStyle(fontSize: 12, color: Color(0xFF657184)),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 230,
                  child: CustomerChart(maxValue: capacity.toDouble()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Status Sistem',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 15),
                StatusItem(
                  label: 'Internet',
                  value: stats.fromCache ? 'Tidak terhubung' : 'Terhubung',
                  color: stats.fromCache ? Colors.red : Colors.green,
                ),
                StatusItem(
                  label: 'ESP32',
                  value: stale ? 'Tidak merespons' : 'Online',
                  color: stale ? Colors.red : Colors.green,
                ),
                StatusItem(
                  label: 'Sensor',
                  value: sensorActive ? 'Aktif' : 'Nonaktif',
                  color: sensorActive ? Colors.green : Colors.red,
                ),
                StatusItem(
                  label: 'Update terakhir',
                  value: _lastUpdateText(stats),
                  color: stale ? Colors.orange : Colors.blue,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}


/// Kontrol kamera hanya ditampilkan pada layout mobile.
/// Perintah dikirim ke Firestore lalu dieksekusi proses Python di komputer.
class _CameraControlCard extends StatefulWidget {
  const _CameraControlCard({
    required this.actualCameraOnline,
    required this.dataFromCache,
    required this.dataIsStale,
  });

  final bool actualCameraOnline;
  final bool dataFromCache;
  final bool dataIsStale;

  @override
  State<_CameraControlCard> createState() => _CameraControlCardState();
}

class _CameraControlCardState extends State<_CameraControlCard> {
  late final Future<String?> _roleFuture;
  late final Stream<VisitorCommand?> _commandStream;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _roleFuture = _loadRole();
    _commandStream = CommandService().watchCommand(
      CommandService.defaultCameraId,
    );
  }

  Future<String?> _loadRole() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final role = snapshot.data()?['role'];
      return role is String ? role : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _changeCamera(bool enabled) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(enabled ? 'Aktifkan kamera?' : 'Matikan kamera?'),
        content: Text(
          enabled
              ? 'Komputer akan membuka kembali webcam dan melanjutkan deteksi pengunjung.'
              : 'Webcam akan dilepas dan proses deteksi pengunjung dihentikan sementara. '
                  'Program Computer Vision di komputer tetap berjalan untuk menerima perintah berikutnya.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: enabled
                  ? const Color(0xFF175CD3)
                  : const Color(0xFFB42318),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(enabled ? 'Aktifkan' : 'Matikan'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _sending = true);
    try {
      await CommandService().setCameraEnabled(
        CommandService.defaultCameraId,
        enabled,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'Perintah mengaktifkan kamera dikirim. Menunggu komputer...'
                : 'Perintah mematikan kamera dikirim. Menunggu komputer...',
          ),
        ),
      );
    } on FirebaseException catch (exception) {
      if (!mounted) return;
      final message = exception.code == 'permission-denied'
          ? 'Akun ini hanya memiliki izin melihat status kamera.'
          : 'Perintah kamera gagal dikirim: ' +
              (exception.message ?? exception.code);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Perintah kamera gagal dikirim: $exception')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<VisitorCommand?>(
      stream: _commandStream,
      builder: (context, commandSnapshot) {
        final command = commandSnapshot.data;
        final requestedEnabled = command?.cameraEnabled ?? true;

        return FutureBuilder<String?>(
          future: _roleFuture,
          builder: (context, roleSnapshot) {
            final role = roleSnapshot.data;
            final canControl = role == 'admin' || role == 'operator';
            final roleLoading =
                roleSnapshot.connectionState == ConnectionState.waiting;

            final actualEnabled =
                widget.actualCameraOnline && !widget.dataFromCache;
            final hasFreshState =
                !widget.dataIsStale && !widget.dataFromCache;
            final isSettled =
                hasFreshState && requestedEnabled == actualEnabled;

            String statusText;
            Color statusColor;
            if (!hasFreshState) {
              statusText = requestedEnabled
                  ? 'Menunggu komputer terhubung'
                  : 'Menunggu komputer mengonfirmasi';
              statusColor = const Color(0xFFB54708);
            } else if (isSettled && requestedEnabled) {
              statusText = 'Kamera aktif';
              statusColor = const Color(0xFF15803D);
            } else if (isSettled && !requestedEnabled) {
              statusText = 'Kamera dimatikan';
              statusColor = const Color(0xFF667085);
            } else if (requestedEnabled) {
              statusText = 'Mengaktifkan kamera...';
              statusColor = const Color(0xFFB54708);
            } else {
              statusText = 'Mematikan kamera...';
              statusColor = const Color(0xFFB54708);
            }

            final controlDisabled = roleLoading ||
                !canControl ||
                _sending ||
                commandSnapshot.hasError;

            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFE7ECF3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF4FF),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(
                          Icons.videocam_rounded,
                          color: Color(0xFF175CD3),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kontrol Kamera',
                              style: TextStyle(
                                color: Color(0xFF152033),
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Kendali webcam dari perangkat mobile',
                              style: TextStyle(
                                color: Color(0xFF657184),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_sending)
                        const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Switch.adaptive(
                          value: requestedEnabled,
                          onChanged: controlDisabled
                              ? null
                              : _changeCamera,
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 9,
                          color: statusColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            statusText,
                            style: TextStyle(
                              color: statusColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    commandSnapshot.hasError
                        ? 'Status perintah tidak dapat dibaca. Periksa koneksi dan izin Firestore.'
                        : roleLoading
                            ? 'Memeriksa hak akses akun...'
                            : canControl
                                ? 'Saat kamera dimatikan, komputer tetap menjalankan layanan agar dapat menerima perintah untuk mengaktifkannya kembali.'
                                : 'Akun viewer hanya dapat melihat status kamera. Hubungi administrator atau operator untuk mengubahnya.',
                    style: const TextStyle(
                      color: Color(0xFF667085),
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
