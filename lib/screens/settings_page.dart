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

  Future<void> _resetOccupancy() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset jumlah pengunjung?'),
        content: const Text(
          'Jumlah orang di dalam minimarket akan disetel ulang menjadi 0.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await _service!.requestOccupancyReset(CommandService.defaultCameraId);
      await _recordActivity(
        action: 'visitor.occupancy.reset',
        description: 'Permintaan reset jumlah pengunjung dikirim.',
        metadata: {'cameraId': CommandService.defaultCameraId},
      );
      if (!mounted) return;
      _showSnack('Permintaan reset dikirim ke kamera.');
    } catch (_) {
      if (mounted) _showSnack('Gagal mengirim permintaan reset.');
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

    final user = FirebaseAuth.instance.currentUser;
    final displayName = user?.displayName?.trim() ?? '';
    final accountIdentifier = displayName.isNotEmpty
        ? displayName
        : (user?.email ?? 'akun ini');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari aplikasi?'),
        content: Text(
          'Anda akan keluar dari akun $accountIdentifier. '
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
          const _SettingsProfileCard(),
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
          ListTile(
            leading: const Icon(Icons.restart_alt),
            title: const Text('Reset Jumlah Pengunjung'),
            subtitle: const Text(
              'Setel ulang jumlah orang di dalam ke 0',
              style: TextStyle(color: _muted),
            ),
            onTap: _canEdit ? _resetOccupancy : null,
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


class _SettingsProfileCard extends StatelessWidget {
  const _SettingsProfileCard();

  String _roleLabel(Object? role) {
    switch (role) {
      case 'admin':
        return 'Administrator';
      case 'operator':
        return 'Operator';
      case 'viewer':
        return 'Pengamat';
      default:
        return 'Role belum dapat diverifikasi';
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final firestoreName = data?['displayName'];
        final authName = user.displayName?.trim() ?? '';
        final email = user.email?.trim() ?? '';

        final displayName = firestoreName is String &&
                firestoreName.trim().isNotEmpty
            ? firestoreName.trim()
            : authName.isNotEmpty
                ? authName
                : email.isNotEmpty
                    ? email
                    : 'Pengguna Smart Customer';

        final role = snapshot.hasError
            ? 'Role tidak dapat dimuat'
            : snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData
                ? 'Memuat role...'
                : _roleLabel(data?['role']);

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: colors.primaryContainer,
                child: Icon(
                  Icons.person_rounded,
                  color: colors.onPrimaryContainer,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (email.isNotEmpty && email != displayName) ...[
                      const SizedBox(height: 3),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        role,
                        style: TextStyle(
                          color: colors.onPrimaryContainer,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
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
