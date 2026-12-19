import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/pages/admin/admin_approvals_page.dart';
import 'package:patogh/pages/admin/admin_dashboard_page.dart';
import 'package:patogh/pages/coordinator_dashboard_page.dart';
import 'package:patogh/pages/game_page.dart';
import 'package:patogh/pages/home_page.dart';
import 'package:patogh/pages/organizer_dashboard_page.dart';
import 'package:patogh/pages/profile_page.dart';
import 'package:patogh/pages/services_hub_page.dart';
import 'package:patogh/pages/social_hub_page.dart';
import 'package:patogh/pages/venue_dashboard_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int selectedIndex = 0;
  UserRole? _lastRole;

  @override
  void initState() {
    super.initState();
    _lastRole = appState.role;
    appState.addListener(_handleRoleChange);
  }

  void _handleRoleChange() {
    final currentRole = appState.role;
    if (currentRole == _lastRole) return;
    setState(() {
      _lastRole = currentRole;
      selectedIndex = 0;
    });
  }

  @override
  void dispose() {
    appState.removeListener(_handleRoleChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final config = _configFor(appState.role);
        final isWideLayout = MediaQuery.sizeOf(context).width >= 900;
        final safeIndex = selectedIndex >= config.pages.length ? 0 : selectedIndex;

        return Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWideLayout ? 1180 : 520),
              child: IndexedStack(index: safeIndex, children: config.pages),
            ),
          ),
          bottomNavigationBar: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWideLayout ? 840 : 520),
              child: Container(
                height: 76,
                decoration: const BoxDecoration(
                  color: PatoghTheme.surface,
                  border: Border(top: BorderSide(color: PatoghTheme.border, width: .8)),
                ),
                child: Row(
                  children: List.generate(config.items.length, (index) {
                    final item = config.items[index];
                    final active = safeIndex == index;
                    // The participant bottom bar follows the approved Android
                    // reference: orange active item, white inactive items,
                    // and no selected-pill background. Professional roles keep
                    // their own role accent while sharing the same navigation treatment.
                    final accent = appState.role == UserRole.participant
                        ? PatoghTheme.orange
                        : PatoghTheme.accentForRole(appState.role);
                    return Expanded(
                      child: Semantics(
                        button: true,
                        selected: active,
                        label: item.label,
                        child: InkWell(
                          onTap: () => setState(() => selectedIndex = index),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                item.icon,
                                size: 22,
                                color: active ? accent : Colors.white,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: active ? accent : Colors.white,
                                  fontSize: 11,
                                  fontWeight: active ? FontWeight.w900 : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  _ShellConfig _configFor(UserRole role) {
    // These two destinations are intentionally identical for every role.
    // Roles add operational dashboards; they do not get a reduced Social or
    // Services catalogue.
    switch (role) {
      case UserRole.venue:
        return const _ShellConfig(
          pages: [
            VenueDashboardPage(),
            SocialHubPage(),
            ServicesHubPage(),
            GamePage(),
            ProfilePage(),
          ],
          items: [
            _NavItem(Icons.storefront_rounded, 'میزبانی'),
            _NavItem(Icons.groups_rounded, 'اجتماع'),
            _NavItem(Icons.apps_rounded, 'سرویس‌ها'),
            _NavItem(Icons.sports_esports_rounded, 'بازی‌ها'),
            _NavItem(Icons.person_rounded, 'پروفایل'),
          ],
        );
      case UserRole.coordinator:
        return const _ShellConfig(
          pages: [
            CoordinatorDashboardPage(),
            SocialHubPage(),
            ServicesHubPage(),
            GamePage(),
            ProfilePage(),
          ],
          items: [
            _NavItem(Icons.event_note_rounded, 'هماهنگی'),
            _NavItem(Icons.groups_rounded, 'اجتماع'),
            _NavItem(Icons.apps_rounded, 'سرویس‌ها'),
            _NavItem(Icons.sports_esports_rounded, 'بازی‌ها'),
            _NavItem(Icons.person_rounded, 'پروفایل'),
          ],
        );
      case UserRole.organizer:
        return const _ShellConfig(
          pages: [
            OrganizerDashboardPage(),
            SocialHubPage(),
            ServicesHubPage(),
            GamePage(),
            ProfilePage(),
          ],
          items: [
            _NavItem(Icons.campaign_rounded, 'برگزاری'),
            _NavItem(Icons.groups_rounded, 'اجتماع'),
            _NavItem(Icons.apps_rounded, 'سرویس‌ها'),
            _NavItem(Icons.sports_esports_rounded, 'بازی‌ها'),
            _NavItem(Icons.person_rounded, 'پروفایل'),
          ],
        );
      case UserRole.admin:
        return const _ShellConfig(
          pages: [
            AdminDashboardPage(),
            AdminApprovalsPage(),
            SocialHubPage(),
            ServicesHubPage(),
            GamePage(),
            ProfilePage(),
          ],
          items: [
            _NavItem(Icons.dashboard_rounded, 'مدیریت'),
            _NavItem(Icons.fact_check_rounded, 'تأییدها'),
            _NavItem(Icons.groups_rounded, 'اجتماع'),
            _NavItem(Icons.apps_rounded, 'سرویس‌ها'),
            _NavItem(Icons.sports_esports_rounded, 'بازی‌ها'),
            _NavItem(Icons.person_rounded, 'پروفایل'),
          ],
        );
      case UserRole.participant:
        return const _ShellConfig(
          pages: [HomePage(), SocialHubPage(), ServicesHubPage(), GamePage()],
          items: [
            _NavItem(Icons.home_rounded, 'خانه'),
            _NavItem(Icons.groups_rounded, 'اجتماع'),
            _NavItem(Icons.apps_rounded, 'سرویس‌ها'),
            _NavItem(Icons.sports_esports_rounded, 'بازی‌ها'),
          ],
        );
    }
  }
}

class _ShellConfig {
  final List<Widget> pages;
  final List<_NavItem> items;

  const _ShellConfig({required this.pages, required this.items});
}

class _NavItem {
  final IconData icon;
  final String label;

  const _NavItem(this.icon, this.label);
}
