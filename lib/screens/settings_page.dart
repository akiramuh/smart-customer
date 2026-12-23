import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/visitor_command.dart';
import '../services/command_service.dart';
import '../services/activity_log_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.commandService});

  /// Disuntikkan pada test; bila null memakai [CommandService] bawaan.
  final CommandService? commandService;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// Nilai bawaan yang sama dengan argumen default script Computer Vision.
  static const int defaultMaxCapacity = 40;
  static const int defaultAlertThreshold = 5;

  static const _textDark = Color(0xFF152033);
  static const _muted = Color(0xFF657184);

  CommandService? _service;
  StreamSubscription<VisitorCommand?>? _subscription;

  int _maxCapacity = defaultMaxCapacity;
  int _alertThreshold = defaultAlertThreshold;
  bool _loading = true;
  bool _alertsEnabled = true;
  bool _updatingAlerts = false;
  bool _resettingStatistics = false;
  String? _role;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _service = widget.commandService ?? _createDefaultService();
    if (_service == null) {
      // Firebase belum siap (mis. pada test); tampilkan nilai bawaan saja.
      _loading = false;
      return;
    }
    _loadRole();
    _subscription = _service!
        .watchCommand(CommandService.defaultCameraId)
        .handleError((Object _) {
          if (mounted) setState(() => _loading = false);
        })
        .listen((command) {
          if (!mounted) return;
          setState(() {
            _maxCapacity = command?.maxCapacity ?? defaultMaxCapacity;
            _alertThreshold = command?.alertThreshold ?? defaultAlertThreshold;
            _alertsEnabled = command?.alertsEnabled ?? true;
            _loading = false;
          });
        });
  }

  Future<void> _loadRole() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (mounted) setState(() => _role = snapshot.data()?['role'] as String?);
    } catch (_) {
      if (mounted) setState(() => _role = null);
    }
  }

  CommandService? _createDefaultService() {
    try {
      return CommandService();
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  /// True bila perintah boleh ditulis (layanan tersedia & data sudah termuat).
  bool get _canEdit =>
      _service != null &&
      !_loading &&
      (_role == 'admin' || _role == 'operator');

  /// Reset statistik bersifat destruktif dan hanya boleh dilakukan Admin.
  bool get _canResetStatistics =>
      _service != null && !_loading && _role == 'admin' && !_resettingStatistics;

  Future<void> _editCapacity() async {
    final value = await _showNumberDialog(
      title: 'Kapasitas Maksimum',
      label: 'Jumlah orang maksimum yang boleh berada di minimarket',
      initialValue: _maxCapacity,
    );
    if (value == null || !mounted) return;
    final service = _service;
    if (service == null) return;

    try {
      await service.setMaxCapacity(CommandService.defaultCameraId, value);
      if (!mounted) return;
      setState(() => _maxCapacity = value);
      await _recordActivity(
        action: 'settings.capacity.updated',
        description: 'Kapasitas maksimum diubah menjadi $value orang.',
        metadata: {'maxCapacity': value},
      );
      if (!mounted) return;
      _showSnack('Kapasitas maksimum diubah menjadi $value orang.');
    } catch (_) {
      if (mounted) _showSnack('Gagal menyimpan kapasitas maksimum.');
    }
  }

  Future<void> _editThreshold() async {
    final value = await _showNumberDialog(
      title: 'Ambang Notifikasi',
      label: 'Notifikasi dikirim saat jumlah pengunjung mencapai nilai ini',
      initialValue: _alertThreshold,
    );
    if (value == null || !mounted) return;

    try {
      await _service!.setAlertThreshold(CommandService.defaultCameraId, value);
      if (!mounted) return;
      setState(() => _alertThreshold = value);
      await _recordActivity(
        action: 'settings.threshold.updated',
        description: 'Ambang notifikasi diubah menjadi $value orang.',
        metadata: {'alertThreshold': value},
      );
      if (!mounted) return;
      _showSnack('Ambang notifikasi diubah menjadi $value orang.');
    } catch (_) {
      if (mounted) _showSnack('Gagal menyimpan ambang notifikasi.');
    }
  }

  Future<void> _resetStatistics() async {
    if (!_canResetStatistics) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset statistik pengunjung?'),
        content: const Text(
          'Total Masuk hari ini, total Keluar hari ini, estimasi pengunjung '
          'Di Dalam, dan komposisi pengunjung akan diatur menjadi 0. '
          'Riwayat grafik dan catatan aktivitas sebelumnya tetap disimpan. '
          'Pastikan seluruh statistik hari ini memang ingin direset.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Reset Statistik'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _resettingStatistics = true);
    try {
      await _service!.requestStatisticsReset(CommandService.defaultCameraId);
      await _recordActivity(
        action: 'visitor.statistics.reset',
        description:
            'Admin meminta reset total Masuk dan Keluar hari ini, estimasi Di Dalam, serta komposisi pengunjung.',
        metadata: {'cameraId': CommandService.defaultCameraId},
      );
      if (!mounted) return;
      _showSnack(
        'Permintaan reset statistik dikirim. Data akan diperbarui oleh Computer Vision.',
      );
    } catch (_) {
      if (mounted) _showSnack('Gagal mengirim permintaan reset statistik.');
    } finally {
      if (mounted) setState(() => _resettingStatistics = false);
    }
  }

  Future<void> _changeAlertsEnabled(bool enabled) async {
    if (!_canEdit || _updatingAlerts) return;
    setState(() => _updatingAlerts = true);
    try {
      await _service!.setAlertsEnabled(
        CommandService.defaultCameraId,
        enabled,
      );
      await _recordActivity(
        action: 'settings.alerts.updated',
        description: enabled
            ? 'Peringatan keramaian diaktifkan.'
            : 'Peringatan keramaian dinonaktifkan.',
        metadata: {'alertsEnabled': enabled},
      );
      if (!mounted) return;
      setState(() => _alertsEnabled = enabled);
      _showSnack(
        enabled
            ? 'Peringatan keramaian diaktifkan.'
            : 'Peringatan keramaian dinonaktifkan.',
      );
    } catch (_) {
      if (mounted) _showSnack('Gagal mengubah pengaturan peringatan.');
    } finally {
      if (mounted) setState(() => _updatingAlerts = false);
    }
  }

  Future<void> _confirmAndSignOut() async {
    if (_signingOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari aplikasi?'),
        content: const Text(
          'Anda harus login kembali untuk mengakses dashboard.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _signingOut = true);
    try {
      await FirebaseAuth.instance.signOut();
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      _showSnack('Gagal keluar (${error.code}).');
    } catch (_) {
      if (!mounted) return;
      _showSnack('Gagal keluar dari aplikasi.');
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
      // Operasi utama sudah tersimpan; kegagalan log tidak boleh membatalkan UI.
      debugPrint('Pencatatan aktivitas gagal: $error');
    }
  }

  Future<int?> _showNumberDialog({
    required String title,
    required String label,
    required int initialValue,
  }) {
    final controller = TextEditingController(text: '$initialValue');
    return showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: _muted, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                hintText: 'Contoh: 40',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) {
                final value = _parseValue(controller.text);
                if (value != null) Navigator.of(context).pop(value);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final value = _parseValue(controller.text);
              if (value != null) Navigator.of(context).pop(value);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  int? _parseValue(String raw) {
    final value = int.tryParse(raw.trim());
    if (value == null || value < 1) return null;
    return value;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengaturan'),
        backgroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle),
            title: const Text('Profil Pengguna'),
            subtitle: Text(
              _role == 'admin'
                  ? 'Peran: Administrator'
                  : _role == 'operator'
                      ? 'Peran: Operator'
                      : _role == 'viewer'
                          ? 'Peran: Viewer'
                          : 'Peran belum dapat diverifikasi',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Peringatan Keramaian'),
            subtitle: const Text(
              'Izinkan Computer Vision mengirim peringatan FCM saat jumlah orang mencapai ambang.',
              style: TextStyle(color: _muted),
            ),
            trailing: _updatingAlerts
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Switch.adaptive(
                    value: _alertsEnabled,
                    onChanged: _canEdit ? _changeAlertsEnabled : null,
                  ),
          ),

          const _SectionHeader('Ambang Batas'),
          ListTile(
            leading: const Icon(Icons.groups),
            title: const Text('Kapasitas Maksimum'),
            subtitle: const Text(
              'Batas jumlah orang di minimarket (dashboard)',
              style: TextStyle(color: _muted),
            ),
            trailing: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    '$_maxCapacity orang',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _textDark,
                    ),
                  ),
            onTap: _canEdit ? _editCapacity : null,
          ),
          ListTile(
            leading: const Icon(Icons.notification_important),
            title: const Text('Ambang Notifikasi'),
            subtitle: const Text(
              'Notifikasi dikirim saat pengunjung mencapai nilai ini',
              style: TextStyle(color: _muted),
            ),
            trailing: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    '$_alertThreshold orang',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _textDark,
                    ),
                  ),
            onTap: _canEdit ? _editThreshold : null,
          ),
          const _SectionHeader('Pemeliharaan Data'),
          ListTile(
            leading: const Icon(Icons.restart_alt, color: Colors.red),
            title: const Text('Reset Statistik Pengunjung'),
            subtitle: const Text(
              'Reset Masuk dan Keluar hari ini, estimasi Di Dalam, dan komposisi pengunjung. Khusus Admin.',
              style: TextStyle(color: _muted),
            ),
            trailing: _resettingStatistics
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _canResetStatistics ? _resetStatistics : null,
          ),

          const _SectionHeader('Informasi'),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Tentang Aplikasi'),
            subtitle: Text('Smart Customer v1.0'),
          ),
          const _SectionHeader('Sesi'),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const Text(
              'Keluar',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700),
            ),
            subtitle: const Text('Keluar dari akun administrator'),
            trailing: _signingOut
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _signingOut ? null : _confirmAndSignOut,
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: Color(0xFF657184),
        ),
      ),
    );
  }
}
