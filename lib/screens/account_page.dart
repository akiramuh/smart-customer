import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/app_theme_controller.dart';
import '../services/notification_service.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool _notificationsEnabled = true;
  bool _loadingNotificationStatus = true;
  bool _updatingNotification = false;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _loadNotificationStatus();
  }

  Future<void> _loadNotificationStatus() async {
    try {
      final enabled = await NotificationService.getNotificationsEnabled();
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = enabled;
        _loadingNotificationStatus = false;
      });
    } catch (_) {
      // Firebase Messaging belum siap atau platform tidak mendukung push.
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = false;
        _loadingNotificationStatus = false;
      });
    }
  }

  Future<void> _changeNotification(bool enabled) async {
    if (_updatingNotification) return;

    setState(() => _updatingNotification = true);
    try {
      await NotificationService.setNotificationsEnabled(enabled);
      if (!mounted) return;

      setState(() => _notificationsEnabled = enabled);
      _showSnack(
        enabled
            ? 'Notifikasi berhasil diaktifkan.'
            : 'Notifikasi berhasil dinonaktifkan.',
      );
    } catch (error) {
      if (!mounted) return;
      _showSnack(
        error is StateError
            ? error.message.toString()
            : 'Pengaturan notifikasi gagal diperbarui.',
      );
    } finally {
      if (mounted) setState(() => _updatingNotification = false);
    }
  }

  Future<void> _chooseThemeMode() async {
    final selectedMode = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        final currentMode = AppThemeController.instance.themeMode;

        Widget option({
          required ThemeMode mode,
          required String title,
          required String description,
        }) {
          final selected = currentMode == mode;
          return ListTile(
            leading: Icon(
              AppThemeController.iconFor(mode),
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            title: Text(title),
            subtitle: Text(description),
            trailing: selected
                ? Icon(Icons.check_circle_rounded, color: colors.primary)
                : null,
            onTap: () => Navigator.of(sheetContext).pop(mode),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Mode Tampilan',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                option(
                  mode: ThemeMode.light,
                  title: 'Terang',
                  description: AppThemeController.descriptionFor(
                    ThemeMode.light,
                  ),
                ),
                option(
                  mode: ThemeMode.dark,
                  title: 'Gelap',
                  description: AppThemeController.descriptionFor(
                    ThemeMode.dark,
                  ),
                ),
                option(
                  mode: ThemeMode.system,
                  title: 'Otomatis',
                  description: AppThemeController.descriptionFor(
                    ThemeMode.system,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selectedMode == null || !mounted) return;

    try {
      await AppThemeController.instance.setThemeMode(selectedMode);
      if (!mounted) return;
      _showSnack(
        'Mode tampilan ' +
            AppThemeController.labelFor(selectedMode) +
            ' diterapkan.',
      );
    } catch (_) {
      if (!mounted) return;
      _showSnack('Mode tampilan gagal disimpan di perangkat.');
    }
  }

  Future<void> _confirmAndSignOut() async {
    if (_signingOut) return;

    final currentUser = FirebaseAuth.instance.currentUser;
    final displayName = currentUser?.displayName?.trim() ?? '';
    final accountIdentifier = displayName.isNotEmpty
        ? displayName
        : (currentUser?.email ?? 'akun ini');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: Text(
          'Anda akan keluar dari akun $accountIdentifier. '
          'Anda harus login kembali untuk mengakses Smart Customer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB42318),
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
    } catch (_) {
      if (!mounted) return;
      _showSnack('Gagal keluar dari akun. Silakan coba lagi.');
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final notificationSupported = NotificationService.isSupported;
    final colors = Theme.of(context).colorScheme;
    final themeMode = AppThemeController.instance.themeMode;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Akun',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colors.onSurface,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          _AccountIdentityCard(user: FirebaseAuth.instance.currentUser),
          const SizedBox(height: 22),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 10),
            child: Text(
              'PREFERENSI',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _chooseThemeMode,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        AppThemeController.iconFor(themeMode),
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mode Tampilan',
                            style: TextStyle(
                              color: colors.onSurface,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            AppThemeController.descriptionFor(themeMode),
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          AppThemeController.labelFor(themeMode),
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Icon(
                          Icons.expand_more_rounded,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.notifications_active_outlined,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notifikasi',
                        style: TextStyle(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        notificationSupported
                            ? 'Pemberitahuan saat minimarket mencapai kondisi ramai.'
                            : 'Push notification browser belum dikonfigurasi. Gunakan aplikasi Android/iOS untuk menerima notifikasi.',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!notificationSupported)
                  Text(
                    'Tidak tersedia',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else if (_loadingNotificationStatus || _updatingNotification)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Switch.adaptive(
                    value: _notificationsEnabled,
                    onChanged: _changeNotification,
                  ),
              ],
            ),
          ),
          if (!notificationSupported) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Push notification saat ini hanya tersedia pada aplikasi Android dan iOS. Browser Web belum dikonfigurasi dengan service worker dan VAPID key.',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ),
          ],
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 10),
            child: Text(
              'SESI',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _signingOut ? null : _confirmAndSignOut,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        Icons.logout_rounded,
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Keluar Akun',
                            style: TextStyle(
                              color: colors.error,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Akhiri sesi penggunaan aplikasi.',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_signingOut)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


class _AccountIdentityCard extends StatelessWidget {
  const _AccountIdentityCard({required this.user});

  final User? user;

  String _roleLabel(Object? role) {
    switch (role) {
      case 'admin':
        return 'Administrator';
      case 'operator':
        return 'Operator';
      case 'viewer':
        return 'Pengamat';
      default:
        return 'Role belum tersedia';
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = user;

    if (currentUser == null) {
      return _buildCard(
        context,
        name: 'Tidak ada sesi login',
        email: '',
        role: 'Role tidak diketahui',
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final firestoreName = data?['displayName'];
        final authName = currentUser.displayName?.trim() ?? '';
        final email = currentUser.email?.trim() ?? '';

        final name = firestoreName is String && firestoreName.trim().isNotEmpty
            ? firestoreName.trim()
            : authName.isNotEmpty
                ? authName
                : email.isNotEmpty
                    ? email
                    : 'Pengguna Smart Customer';

        final roleText = snapshot.hasError
            ? 'Role tidak dapat dimuat'
            : snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData
                ? 'Memuat role...'
                : _roleLabel(data?['role']);

        return _buildCard(
          context,
          name: name,
          email: email == name ? '' : email,
          role: roleText,
        );
      },
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required String name,
    required String email,
    required String role,
  }) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 27,
            backgroundColor: colors.primaryContainer,
            child: Icon(
              Icons.person_rounded,
              color: colors.onPrimaryContainer,
              size: 30,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (email.isNotEmpty) ...[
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
  }
}
