import 'dart:async';
import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/pages/my_professional_role_applications_page.dart';
import 'package:patogh/pages/professional_role_application_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class RoleCenterPage extends StatefulWidget {
  const RoleCenterPage({super.key});

  @override
  State<RoleCenterPage> createState() => _RoleCenterPageState();
}

class _RoleCenterPageState extends State<RoleCenterPage> {
  @override
  void initState() {
    super.initState();
    unawaited(_refreshRoles(showError: false));
  }

  Future<void> _refreshRoles({bool showError = true}) async {
    try {
      await appState.refreshProfessionalRoles();
    } catch (error) {
      if (showError && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('همگام‌سازی نقش‌ها ناموفق بود: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const roles = [
      UserRole.participant,
      UserRole.venue,
      UserRole.coordinator,
      UserRole.organizer,
      UserRole.admin,
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('نقش‌های من'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          IconButton(
            tooltip: 'همگام‌سازی نقش‌های تأییدشده',
            onPressed: () async {
              await _refreshRoles();
            },
            icon: const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF20263B),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'حالت فعال',
                    style: TextStyle(color: Color(0xFFC2C9D9)),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    appState.role.label,
                    style: const TextStyle(
                      color: PatoghTheme.orange,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'یک حساب می‌تواند چند نقش داشته باشد. هماهنگ‌کننده و لیدر در یک نقش حرفه‌ای قرار دارند؛ برگزارکننده نیز می‌تواند از دسته‌هایی مانند شخص حقیقی، شرکت، آژانس یا مجموعه غیرانتفاعی باشد. محتوای سرویس‌ها و اجتماع برای همه نقش‌ها مشترک می‌ماند.',
                    style: TextStyle(
                      color: Color(0xFFD0D5E2),
                      fontSize: 11,
                      height: 1.7,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF20263B),
                borderRadius: BorderRadius.circular(18),
              ),
              child: ListTile(
                leading: const Icon(
                  Icons.fact_check_outlined,
                  color: PatoghTheme.orange,
                ),
                title: const Text(
                  'درخواست‌های حرفه‌ای من',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
                subtitle: const Text(
                  'وضعیت بررسی، پیام کارشناس، اصلاح مدارک و سوابق درخواست‌ها',
                ),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          const MyProfessionalRoleApplicationsPage(),
                    ),
                  );
                  if (mounted) await _refreshRoles();
                },
              ),
            ),
            ...roles.map((role) {
              final enabled = appState.enabledRoles.contains(role);
              final active = appState.role == role;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: active
                      ? const Color(0xFF2A2119)
                      : const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Icon(
                      active
                          ? Icons.radio_button_checked_rounded
                          : Icons.badge_outlined,
                      color: active ? PatoghTheme.orange : Colors.white,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            role.label,
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                          Text(
                            enabled
                                ? 'فعال برای این حساب'
                                : role == UserRole.admin
                                ? 'فقط با دسترسی مدیریتی'
                                : 'نیازمند درخواست و تأیید',
                            style: const TextStyle(
                              color: Color(0xFFADB6CA),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (enabled && !active)
                      FilledButton(
                        onPressed: () => appState.switchRole(role),
                        child: const Text('ورود به نقش'),
                      )
                    else if (!enabled && role != UserRole.admin)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (AppConfig.useSupabase)
                            TextButton(
                              onPressed: () => _requestRole(context, role),
                              child: const Text('درخواست'),
                            )
                          else if (AppConfig.isDemo)
                            OutlinedButton(
                              onPressed: () => appState.setDemoRole(role),
                              child: const Text('دمو'),
                            )
                          else
                            const Text(
                              'سرویس نقش‌ها متصل نیست',
                              style: TextStyle(
                                color: Color(0xFFFFB36B),
                                fontSize: 10,
                              ),
                            ),
                        ],
                      )
                    else if (!enabled &&
                        role == UserRole.admin &&
                        AppConfig.isDemo)
                      OutlinedButton(
                        onPressed: () => appState.setDemoRole(role),
                        child: const Text('ادمین Demo'),
                      ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _requestRole(BuildContext context, UserRole role) async {
    if (role == UserRole.participant || role == UserRole.admin) return;
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfessionalRoleApplicationPage(role: role),
      ),
    );
    if (submitted == true && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const MyProfessionalRoleApplicationsPage(),
        ),
      );
      if (context.mounted) await _refreshRoles();
    }
  }
}
