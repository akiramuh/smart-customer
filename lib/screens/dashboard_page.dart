import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/customer_stats.dart';
import '../models/visitor_command.dart';
import '../services/command_service.dart';
import '../services/activity_log_service.dart';
import '../services/realtime_service.dart';
import '../widgets/customer_chart.dart';
import '../widgets/mobile_visitor_chart.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final Stream<CustomerStats> _statsStream =
      RealtimeService().watchStats();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Smart Customer',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Monitoring minimarket',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: StreamBuilder<CustomerStats>(
        stream: _statsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return const _DashboardMessage(
              icon: Icons.cloud_off_outlined,
              title: 'Data belum dapat dimuat',
              message:
                  'Periksa koneksi internet dan coba buka kembali halaman ini.',
            );
          }

          if (!snapshot.hasData) {
            return const _DashboardMessage(
              icon: Icons.storefront_outlined,
              title: 'Belum ada data pengunjung',
              message:
                  'Informasi pemantauan akan tampil setelah perangkat mengirim data.',
            );
          }

          return _DashboardContent(stats: snapshot.data!);
        },
      ),
    );
  }
}

class _DashboardContent extends StatefulWidget {
  const _DashboardContent({required this.stats});

  final CustomerStats stats;

  @override
  State<_DashboardContent> createState() => _DashboardContentState();
}

class _DashboardContentState extends State<_DashboardContent> {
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

  String _lastUpdate(CustomerStats stats) {
    final updated = stats.lastUpdated;
    if (updated == null) return 'Belum tersedia';

    final hour = updated.hour.toString().padLeft(2, '0');
    final minute = updated.minute.toString().padLeft(2, '0');
    final diff = _now.difference(updated);

    if (diff.inSeconds < 60) return '$hour:$minute · Baru saja';
    if (diff.inMinutes < 60) return '$hour:$minute · ${diff.inMinutes} menit lalu';
    if (diff.inHours < 24) return '$hour:$minute · ${diff.inHours} jam lalu';

    return '${updated.day}/${updated.month}/${updated.year} · $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final stale = stats.isStale(_now);
    final sensorActive = stats.isSensorActive(_now) && !stats.fromCache;
    final capacityPercent = (stats.capacityPercentage * 100).round();
    final systemOnline = !stats.fromCache;

    if (MediaQuery.sizeOf(context).width >= 900) {
      return _DesktopDashboardContent(
        stats: stats,
        stale: stale,
        sensorActive: sensorActive,
        capacityPercent: capacityPercent,
        systemOnline: systemOnline,
        lastUpdate: _lastUpdate(stats),
        dataFromCache: stats.fromCache,
      );
    }

    final colors = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        Text(
          'Ringkasan toko',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 25,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Pantau kondisi minimarket dalam satu tampilan.',
          style: TextStyle(
            color: colors.onSurfaceVariant,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 20),
        _VisitorOverviewCard(
          currentVisitors: stats.currentVisitors,
          maxCapacity: stats.maxCapacity,
          capacityPercent: capacityPercent,
          densityStatus: stats.densityStatus,
          densityColor: stats.densityColor,
          live: sensorActive,
          stale: stale,
        ),
        if (MediaQuery.sizeOf(context).width < 900) ...[
          const SizedBox(height: 16),
          _CameraControlCard(
            actualCameraOnline: sensorActive,
            dataFromCache: stats.fromCache,
            dataIsStale: stale,
          ),
        ],
        const SizedBox(height: 18),
        Text(
          'Aktivitas hari ini',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 11),
        Row(
          children: [
            Expanded(
              child: _ActivityCard(
                icon: Icons.login_rounded,
                label: 'Masuk',
                value: stats.totalEntry,
                accent: const Color(0xFF16794A),
                background: const Color(0xFFEAF8F0),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ActivityCard(
                icon: Icons.logout_rounded,
                label: 'Keluar',
                value: stats.totalExit,
                accent: const Color(0xFF175CD3),
                background: const Color(0xFFEAF2FF),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _VisitorGenderCard(
          maleCount: stats.maleEntryCount,
          femaleCount: stats.femaleEntryCount,
          unknownCount: stats.unknownGenderCount,
          classifierEnabled: stats.genderClassifierEnabled,
        ),
        const SizedBox(height: 18),
        const MobileVisitorChart(),
        const SizedBox(height: 20),
        Text(
          'Kondisi sistem',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 11),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              _SystemStatusRow(
                icon: Icons.wifi_rounded,
                label: 'Koneksi data',
                value: systemOnline ? 'Terhubung' : 'Offline',
                active: systemOnline,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: colors.outlineVariant),
              ),
              _SystemStatusRow(
                icon: Icons.sensors_rounded,
                label: 'Kamera & Computer Vision',
                value: sensorActive ? 'Aktif' : 'Tidak aktif',
                active: sensorActive,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: colors.outlineVariant),
              ),
              _SystemStatusRow(
                icon: Icons.update_rounded,
                label: 'Pembaruan terakhir',
                value: _lastUpdate(stats),
                active: !stale,
              ),
            ],
          ),
        ),
      ],
    );
  }
}


class _DesktopDashboardContent extends StatelessWidget {
  const _DesktopDashboardContent({
    required this.stats,
    required this.stale,
    required this.sensorActive,
    required this.capacityPercent,
    required this.systemOnline,
    required this.lastUpdate,
    required this.dataFromCache,
  });

  final CustomerStats stats;
  final bool stale;
  final bool sensorActive;
  final int capacityPercent;
  final bool systemOnline;
  final String lastUpdate;
  final bool dataFromCache;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
      children: [
        const Text(
          'Dashboard',
          style: TextStyle(
            color: Color(0xFF152033),
            fontSize: 28,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Pantau jumlah pengunjung dan kondisi operasional minimarket.',
          style: TextStyle(color: Color(0xFF657184), fontSize: 14),
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: _VisitorOverviewCard(
                currentVisitors: stats.currentVisitors,
                maxCapacity: stats.maxCapacity,
                capacityPercent: capacityPercent,
                densityStatus: stats.densityStatus,
                densityColor: stats.densityColor,
                live: sensorActive,
                stale: stale,
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Aktivitas hari ini',
                    style: TextStyle(
                      color: Color(0xFF152033),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      Expanded(
                        child: _ActivityCard(
                          icon: Icons.login_rounded,
                          label: 'Masuk',
                          value: stats.totalEntry,
                          accent: const Color(0xFF16794A),
                          background: const Color(0xFFEAF8F0),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ActivityCard(
                          icon: Icons.logout_rounded,
                          label: 'Keluar',
                          value: stats.totalExit,
                          accent: const Color(0xFF175CD3),
                          background: const Color(0xFFEAF2FF),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _VisitorGenderCard(
          maleCount: stats.maleEntryCount,
          femaleCount: stats.femaleEntryCount,
          unknownCount: stats.unknownGenderCount,
          classifierEnabled: stats.genderClassifierEnabled,
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: CustomerChart(
                maxValue: stats.maxCapacity.toDouble(),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              flex: 2,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kondisi sistem',
                      style: TextStyle(
                        color: Color(0xFF152033),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 17),
                    _SystemStatusRow(
                      icon: Icons.wifi_rounded,
                      label: 'Koneksi data',
                      value: systemOnline ? 'Terhubung' : 'Offline',
                      active: systemOnline,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 13),
                      child: Divider(height: 1, color: Color(0xFFEEF1F5)),
                    ),
                    _SystemStatusRow(
                      icon: Icons.sensors_rounded,
                      label: 'Kamera & Computer Vision',
                      value: sensorActive ? 'Aktif' : 'Tidak aktif',
                      active: sensorActive,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 13),
                      child: Divider(height: 1, color: Color(0xFFEEF1F5)),
                    ),
                    _SystemStatusRow(
                      icon: Icons.update_rounded,
                      label: 'Pembaruan terakhir',
                      value: lastUpdate,
                      active: !stale,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _CameraControlCard(
          actualCameraOnline: sensorActive,
          dataFromCache: dataFromCache,
          dataIsStale: stale,
        ),
        const SizedBox(height: 12),
        _CameraMonitoringCard(
          actualCameraOnline: sensorActive,
          dataIsStale: stale,
          lastUpdate: lastUpdate,
        ),
      ],
    );
  }
}


class _VisitorGenderCard extends StatelessWidget {
  const _VisitorGenderCard({
    required this.maleCount,
    required this.femaleCount,
    required this.unknownCount,
    required this.classifierEnabled,
  });

  final int maleCount;
  final int femaleCount;
  final int unknownCount;
  final bool classifierEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final safeMale = maleCount < 0 ? 0 : maleCount;
    final safeFemale = femaleCount < 0 ? 0 : femaleCount;
    final safeUnknown = unknownCount < 0 ? 0 : unknownCount;
    final total = safeMale + safeFemale + safeUnknown;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant.withOpacity(0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Komposisi pengunjung (estimasi)',
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Dihitung dari pengunjung yang masuk hari ini.',
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: _VisitorGenderValue(
                  label: 'Laki-laki',
                  value: safeMale,
                  color: const Color(0xFF2878D0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _VisitorGenderValue(
                  label: 'Perempuan',
                  value: safeFemale,
                  color: const Color(0xFFD94A91),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _VisitorGenderValue(
                  label: 'Unknown',
                  value: safeUnknown,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (total > 0) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 8,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Row(
                  children: [
                    if (safeMale > 0)
                      Expanded(
                        flex: safeMale,
                        child: const ColoredBox(color: Color(0xFF2878D0)),
                      ),
                    if (safeFemale > 0)
                      Expanded(
                        flex: safeFemale,
                        child: const ColoredBox(color: Color(0xFFD94A91)),
                      ),
                    if (safeUnknown > 0)
                      Expanded(
                        flex: safeUnknown,
                        child: ColoredBox(color: colors.outlineVariant),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            classifierEnabled
                ? 'Kategori merupakan estimasi visual, bukan verifikasi jenis kelamin atau identitas seseorang.'
                : 'Classifier belum diaktifkan. Pengunjung yang masuk sementara tercatat sebagai Unknown.',
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _VisitorGenderValue extends StatelessWidget {
  const _VisitorGenderValue({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value.toString(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 23,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _CameraMonitoringCard extends StatelessWidget {
  const _CameraMonitoringCard({
    required this.actualCameraOnline,
    required this.dataIsStale,
    required this.lastUpdate,
  });

  final bool actualCameraOnline;
  final bool dataIsStale;
  final String lastUpdate;

  static final Stream<VisitorCommand?> _commands =
      CommandService().watchCommand(CommandService.defaultCameraId);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<VisitorCommand?>(
      stream: _commands,
      builder: (context, snapshot) {
        final requestedOn = snapshot.data?.cameraEnabled ?? true;
        final active = actualCameraOnline && !dataIsStale;
        final statusColor = active
            ? const Color(0xFF16824B)
            : const Color(0xFFB54708);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFEEF1F5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.videocam_outlined,
                    color: Color(0xFF175CD3),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Monitoring Kamera & Computer Vision',
                      style: TextStyle(
                        color: Color(0xFF152033),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      active ? 'ONLINE' : 'OFFLINE',
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 28,
                runSpacing: 12,
                children: [
                  _CameraInfoItem(
                    label: 'ID kamera',
                    value: CommandService.defaultCameraId,
                  ),
                  _CameraInfoItem(
                    label: 'Status aktual',
                    value: active
                        ? 'Kamera dan proses deteksi aktif'
                        : 'Tidak ada heartbeat kamera terbaru',
                  ),
                  _CameraInfoItem(
                    label: 'Perintah terakhir',
                    value: requestedOn ? 'Kamera diminta ON' : 'Kamera diminta OFF',
                  ),
                  _CameraInfoItem(
                    label: 'Heartbeat Firestore',
                    value: lastUpdate,
                  ),
                ],
              ),
              if (snapshot.hasError)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Status perintah kamera tidak dapat dibaca.',
                    style: TextStyle(color: Color(0xFFB42318), fontSize: 12),
                  ),
                ),
              if (!dataIsStale && requestedOn != actualCameraOnline)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Status perintah dan status aktual belum sama. Komputer mungkin sedang membuka kamera atau memerlukan pemeriksaan.',
                    style: TextStyle(color: Color(0xFFB54708), fontSize: 12),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CameraInfoItem extends StatelessWidget {
  const _CameraInfoItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: Color(0xFF98A2B3),
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFF344054),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _VisitorOverviewCard extends StatelessWidget {
  const _VisitorOverviewCard({
    required this.currentVisitors,
    required this.maxCapacity,
    required this.capacityPercent,
    required this.densityStatus,
    required this.densityColor,
    required this.live,
    required this.stale,
  });

  final int currentVisitors;
  final int maxCapacity;
  final int capacityPercent;
  final String densityStatus;
  final Color densityColor;
  final bool live;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final statusText = live ? 'LIVE' : (stale ? 'DATA TERTUNDA' : 'OFFLINE');
    final visitorHeading = live ? 'PENGUNJUNG SAAT INI' : 'PEMBACAAN TERAKHIR';
    final densityHeading = live ? 'Kondisi toko' : 'Kondisi terakhir tercatat';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF175CD3), Color(0xFF123B80)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF175CD3).withValues(alpha: 0.16),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  visitorHeading,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 7,
                      color: live ? const Color(0xFF5EF0A5) : Colors.orangeAccent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          if (!live) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: Colors.white,
                    size: 17,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Kamera atau koneksi data belum aktif. Angka ini adalah pembacaan terakhir yang diterima, bukan hitungan real-time. Jumlah sebenarnya mungkin sudah berubah.',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 13),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$currentVisitors',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 58,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 9, bottom: 7),
                child: Text(
                  'orang',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: LinearProgressIndicator(
              value: maxCapacity <= 0
                  ? 0
                  : (currentVisitors / maxCapacity).clamp(0.0, 1.0),
              minHeight: 9,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Text(
                  live
                      ? 'Kapasitas $currentVisitors dari $maxCapacity orang'
                      : 'Pembacaan terakhir: $currentVisitors dari $maxCapacity orang',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                  ),
                ),
              ),
              Text(
                '$capacityPercent%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: densityColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.people_alt_rounded,
                  color: Colors.white,
                  size: 17,
                ),
                const SizedBox(width: 8),
                Text(
                  '$densityHeading: $densityStatus',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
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

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
    required this.background,
  });

  final IconData icon;
  final String label;
  final int value;
  final Color accent;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconAccent = Color.lerp(accent, Colors.white, isDark ? 0.42 : 0)!;

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(19),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: isDark ? accent.withValues(alpha: 0.18) : background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconAccent, size: 20),
          ),
          const SizedBox(height: 13),
          Text(
            '$value',
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 25,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$label hari ini',
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _SystemStatusRow extends StatelessWidget {
  const _SystemStatusRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.active,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = active
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF16824B))
        : (isDark ? const Color(0xFFFFC078) : const Color(0xFFB54708));

    return Row(
      children: [
        Icon(icon, color: colors.onSurfaceVariant, size: 19),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _DashboardMessage extends StatelessWidget {
  const _DashboardMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: colors.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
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

  Future<void> _recordActivity({
    required String action,
    required String description,
    Map<String, dynamic> metadata = const {},
  }) async {
    try {
      await ActivityLogService().log(
        action: action,
        description: description,
        metadata: metadata,
      );
    } catch (error) {
      debugPrint('Pencatatan aktivitas gagal: $error');
    }
  }

  Future<void> _changeCamera(bool enabled) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(enabled ? 'Aktifkan kamera?' : 'Matikan kamera?'),
        content: Text(
          enabled
              ? 'Komputer akan mengaktifkan kembali kamera yang terhubung dan melanjutkan deteksi pengunjung.'
              : 'Kamera akan dinonaktifkan dan proses deteksi pengunjung dihentikan sementara. '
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
      await _recordActivity(
        action: 'camera.command.updated',
        description: enabled
            ? 'Perintah mengaktifkan kamera dikirim dari aplikasi mobile.'
            : 'Perintah mematikan kamera dikirim dari aplikasi mobile.',
        metadata: {
          'cameraId': CommandService.defaultCameraId,
          'cameraEnabled': enabled,
        },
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
    final colors = Theme.of(context).colorScheme;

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
              statusColor = colors.onSurfaceVariant;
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
                color: colors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.outlineVariant),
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
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          Icons.videocam_rounded,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kontrol Kamera',
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Kendali kamera dari dashboard',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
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
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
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
