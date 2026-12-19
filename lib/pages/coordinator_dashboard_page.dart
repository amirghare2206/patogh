import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/professional_public_profile_page.dart';
import 'package:patogh/pages/professional_profile_edit_page.dart';
import 'package:patogh/pages/pricing_management_page.dart';
import 'package:patogh/pages/role_reputation_dashboard_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/widgets/role_operations_panel.dart';
import 'package:patogh/widgets/role_header_card.dart';
import 'package:patogh/models/user_role.dart';

class CoordinatorDashboardPage extends StatefulWidget {
  const CoordinatorDashboardPage({super.key});
  @override
  State<CoordinatorDashboardPage> createState() =>
      _CoordinatorDashboardPageState();
}

class _CoordinatorDashboardPageState extends State<CoordinatorDashboardPage> {
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const RoleHeaderCard(
            role: UserRole.coordinator,
            title: 'پنل هماهنگ‌کننده / لیدر',
            subtitle: 'هماهنگی عملیات رویدادهای تخصیص‌یافته، پیگیری رزروها و ثبت حضور مطابق سطح دسترسی',
            icon: Icons.event_note_rounded,
          ),
          OutlinedButton.icon(
            onPressed: () {
              final userId = PlatformServices.currentUserId;
              if (userId == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('برای نمایش پروفایل عمومی باید به سرور متصل باشی.')),
                );
                return;
              }
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ProfessionalPublicProfilePage(
                  userId: userId,
                  role: 'coordinator',
                ),
              ));
            },
            icon: const Icon(Icons.public_rounded),
            label: const Text('مشاهده پروفایل عمومی حرفه‌ای'),
          ),
          const SizedBox(height: 12),
          if (AppConfig.useSupabase)
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const ProfessionalProfileEditPage(role: 'coordinator'),
              )),
              icon: const Icon(Icons.edit_rounded),
              label: const Text('ویرایش پروفایل حرفه‌ای هماهنگ‌کننده'),
            ),
          if (AppConfig.useSupabase)
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const RoleReputationDashboardPage(role: 'coordinator'),
              )),
              icon: const Icon(Icons.workspace_premium_rounded),
              label: const Text('اعتبار حرفه‌ای و بازخورد هماهنگ‌کننده'),
            ),
          if (AppConfig.useSupabase)
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PricingManagementPage(role: 'coordinator'))),
              icon: const Icon(Icons.price_change_rounded),
              label: const Text('شرایط مالی و پیشنهادهای همکاری'),
            ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('حدود مسئولیت‌ها', style: TextStyle(fontWeight: FontWeight.w900)),
                  SizedBox(height: 6),
                  Text('مدیر اجرایی و هماهنگ‌کننده می‌توانند وضعیت‌های مجاز اجرای رویداد را مدیریت کنند. مسئول کنترل ورود فقط رویداد تخصیص‌یافته را برای ثبت حضور می‌بیند. هیچ‌یک از این مسئولیت‌ها به‌تنهایی مجوز مدیریت مالی، تغییر مالکیت یا دسترسی به رویدادهای تخصیص‌نیافته ایجاد نمی‌کند.', style: TextStyle(height: 1.6, color: Color(0xFFC2C9D9))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const RoleOperationsPanel(
            role: 'coordinator',
            heading: 'رویدادهای تخصیص‌یافته و ثبت حضور',
          ),
        ],
      ),
    );
  }
}
