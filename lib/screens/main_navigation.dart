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

  static const _desktopPages = [
    DashboardPage(),
    AnalyticsPage(),
    HistoryPage(),
    SettingsPage(),
    ActivityLogPage(),
    AdminUsersPage(),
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
    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 248,
            color: Colors.white,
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
                            color: const Color(0xFFEAF2FF),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.storefront_rounded,
                            color: Color(0xFF175CD3),
                          ),
                        ),
                        const SizedBox(width: 11),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Smart Customer',
                                style: TextStyle(
                                  color: Color(0xFF152033),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'Monitoring Minimarket',
                                style: TextStyle(
                                  color: Color(0xFF657184),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFEEF1F5)),
                  Expanded(
                    child: NavigationRail(
                      extended: true,
                      minExtendedWidth: 248,
                      backgroundColor: Colors.white,
                      selectedIndex: _desktopIndex,
                      onDestinationSelected: (index) {
                        setState(() => _desktopIndex = index);
                      },
                      indicatorColor: const Color(0xFFEAF2FF),
                      selectedIconTheme: const IconThemeData(
                        color: Color(0xFF175CD3),
                      ),
                      selectedLabelTextStyle: const TextStyle(
                        color: Color(0xFF175CD3),
                        fontWeight: FontWeight.w700,
                      ),
                      unselectedIconTheme: const IconThemeData(
                        color: Color(0xFF667085),
                      ),
                      unselectedLabelTextStyle: const TextStyle(
                        color: Color(0xFF667085),
                        fontWeight: FontWeight.w600,
                      ),
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.dashboard_outlined),
                          selectedIcon: Icon(Icons.dashboard_rounded),
                          label: Text('Dashboard'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.insights_outlined),
                          selectedIcon: Icon(Icons.insights_rounded),
                          label: Text('Analitik'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.history_outlined),
                          selectedIcon: Icon(Icons.history_rounded),
                          label: Text('Riwayat'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings_rounded),
                          label: Text('Pengaturan'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.history_toggle_off_rounded),
                          selectedIcon: Icon(Icons.history_rounded),
                          label: Text('Log Aktivitas'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.manage_accounts_outlined),
                          selectedIcon: Icon(Icons.manage_accounts_rounded),
                          label: Text('Pengguna'),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFEEF1F5)),
                  const Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(
                      'Smart Customer · Web Dashboard',
                      style: TextStyle(
                        color: Color(0xFF98A2B3),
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
              index: _desktopIndex,
              children: _desktopPages,
            ),
          ),
        ],
      ),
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
