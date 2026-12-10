import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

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

  void _loadNotificationStatus() {
    try {
      _notificationsEnabled = NotificationService.notificationsEnabled;
    } catch (_) {
      // Firebase Messaging belum tersedia pada test atau platform lain.
      _notificationsEnabled = false;
    } finally {
      _loadingNotificationStatus = false;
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

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final notificationSupported = NotificationService.isSupported;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Akun',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: const Color(0xFFF5F7FB),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Row(
              children: [
                CircleAvatar(
                  radius: 27,
                  backgroundColor: Color(0xFFEAF2FF),
                  child: Icon(
                    Icons.person_rounded,
                    color: Color(0xFF175CD3),
                    size: 30,
                  ),
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Akun Smart Customer',
                        style: TextStyle(
                          color: Color(0xFF152033),
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Kelola notifikasi dan sesi akun Anda.',
                        style: TextStyle(
                          color: Color(0xFF657184),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 10),
            child: Text(
              'PREFERENSI',
              style: TextStyle(
                color: Color(0xFF657184),
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF2FF),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.notifications_active_outlined,
                    color: Color(0xFF175CD3),
                  ),
                ),
                const SizedBox(width: 13),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notifikasi',
                        style: TextStyle(
                          color: Color(0xFF152033),
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Pemberitahuan saat minimarket mencapai kondisi ramai.',
                        style: TextStyle(
                          color: Color(0xFF657184),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (_loadingNotificationStatus || _updatingNotification)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Switch.adaptive(
                    value: _notificationsEnabled,
                    onChanged: notificationSupported
                        ? _changeNotification
                        : null,
                  ),
              ],
            ),
          ),
          if (!notificationSupported) ...[
            const SizedBox(height: 8),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Kontrol notifikasi saat ini hanya tersedia pada Android.',
                style: TextStyle(color: Color(0xFF657184), fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 28),
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 10),
            child: Text(
              'SESI',
              style: TextStyle(
                color: Color(0xFF657184),
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          Material(
            color: Colors.white,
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
                        color: const Color(0xFFFFF0EF),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.logout_rounded,
                        color: Color(0xFFB42318),
                      ),
                    ),
                    const SizedBox(width: 13),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Keluar Akun',
                            style: TextStyle(
                              color: Color(0xFFB42318),
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Akhiri sesi penggunaan aplikasi.',
                            style: TextStyle(
                              color: Color(0xFF657184),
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
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Color(0xFF98A2B3),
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
