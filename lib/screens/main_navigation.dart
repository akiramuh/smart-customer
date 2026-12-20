import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'account_page.dart';
import 'admin_users_page.dart';
import 'analytics_page.dart';
import 'dashboard_page.dart';
import 'history_page.dart';
import 'settings_page.dart';
import 'activity_log_page.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _mobileIndex = 0;
  int _desktopIndex = 0;

  static const _mobilePages = [
    DashboardPage(),
    AccountPage(),
  ];

  List<_DesktopNavigationItem> _desktopItems({required bool isAdmin}) => [
        _DesktopNavigationItem(
          page: const DashboardPage(),
          label: 'Dashboard',
          icon: Icons.dashboard_outlined,
          selectedIcon: Icons.dashboard_rounded,
        ),
        _DesktopNavigationItem(
          page: const AnalyticsPage(),
          label: 'Analitik',
          icon: Icons.insights_outlined,
          selectedIcon: Icons.insights_rounded,
        ),
        _DesktopNavigationItem(
          page: const HistoryPage(),
          label: 'Riwayat',
          icon: Icons.history_outlined,
          selectedIcon: Icons.history_rounded,
        ),
        _DesktopNavigationItem(
          page: const SettingsPage(),
          label: 'Pengaturan',
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings_rounded,
        ),
        if (isAdmin)
          _DesktopNavigationItem(
            page: const ActivityLogPage(),
            label: 'Log Aktivitas',
            icon: Icons.history_toggle_off_rounded,
            selectedIcon: Icons.history_rounded,
          ),
        if (isAdmin)
          _DesktopNavigationItem(
            page: const AdminUsersPage(),
            label: 'Panduan Pengguna',
            icon: Icons.manage_accounts_outlined,
            selectedIcon: Icons.manage_accounts_rounded,
          ),
      ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return _buildDesktopNavigation();
        }
        return _buildMobileNavigation();
      },
    );
  }

  Widget _buildDesktopNavigation() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('Silakan login kembali.')),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError || snapshot.data?.exists != true) {
          return const Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Menu belum dapat dimuat karena hak akses akun tidak '
                  'berhasil diverifikasi. Periksa koneksi dan dokumen role.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        final role = snapshot.data?.data()?['role'];
        final items = _desktopItems(isAdmin: role == 'admin');
        final selectedIndex =
            _desktopIndex < items.length ? _desktopIndex : 0;
        final colors = Theme.of(context).colorScheme;

        return Scaffold(
          body: Row(
            children: [
              Container(
                width: 248,
                color: colors.surface,
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 16, 22),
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
                                Icons.storefront_rounded,
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Smart Customer',
                                    style: TextStyle(
                                      color: colors.onSurface,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Monitoring Minimarket',
                                    style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: colors.outlineVariant),
                      Expanded(
                        child: NavigationRail(
                          extended: true,
                          minExtendedWidth: 248,
                          backgroundColor: colors.surface,
                          selectedIndex: selectedIndex,
                          onDestinationSelected: (index) {
                            setState(() => _desktopIndex = index);
                          },
                          indicatorColor: colors.primaryContainer,
                          selectedIconTheme: IconThemeData(
                            color: colors.primary,
                          ),
                          selectedLabelTextStyle: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                          unselectedIconTheme: IconThemeData(
                            color: colors.onSurfaceVariant,
                          ),
                          unselectedLabelTextStyle: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                          destinations: [
                            for (final item in items)
                              NavigationRailDestination(
                                icon: Icon(item.icon),
                                selectedIcon: Icon(item.selectedIcon),
                                label: Text(item.label),
                              ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: colors.outlineVariant),
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          'Smart Customer · Firebase Spark',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: selectedIndex,
                  children: [for (final item in items) item.page],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMobileNavigation() {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: IndexedStack(
        index: _mobileIndex,
        children: _mobilePages,
      ),
      bottomNavigationBar: NavigationBar(
        height: 68,
        selectedIndex: _mobileIndex,
        backgroundColor: colors.surface,
        indicatorColor: colors.primaryContainer,
        onDestinationSelected: (index) {
          setState(() => _mobileIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Beranda',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Akun',
          ),
        ],
      ),
    );
  }
}

class _DesktopNavigationItem {
  const _DesktopNavigationItem({
    required this.page,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final Widget page;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
