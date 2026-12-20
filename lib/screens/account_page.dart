import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'admin_users_page.dart';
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

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text(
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

  Widget _adminUsersEntry(BuildContext context) {
    final User? user;
    try {
      user = FirebaseAuth.instance.currentUser;
    } catch (_) {
      // Widget tests and pre-Firebase previews have no default app instance.
      return const SizedBox.shrink();
    }
    if (user == null) return const SizedBox.shrink();

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        final document = snapshot.data;
        final data = document?.data();
        if (document == null ||
            !document.exists ||
            document.metadata.isFromCache ||
            data?['role'] != 'admin' ||
            data?['disabled'] == true) {
          return const SizedBox.shrink();
        }

        final colors = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.manage_accounts_rounded,
                  color: colors.onPrimaryContainer,
                ),
              ),
              title: const Text(
                'Panduan Pengelolaan Pengguna',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Kelola akun melalui Firebase Console (Spark)'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AdminUsersPage(),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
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
          Container(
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
                        'Akun Smart Customer',
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Kelola preferensi dan sesi akun Anda.',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _adminUsersEntry(context),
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
