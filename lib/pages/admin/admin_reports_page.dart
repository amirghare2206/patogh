import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminReportsPage extends StatefulWidget {
  const AdminReportsPage({super.key});

  @override
  State<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends State<AdminReportsPage> {
  late Future<Map<String, dynamic>> _report;

  @override
  void initState() {
    super.initState();
    _report = PlatformServices.fetchAdminOverviewV14();
  }

  void _reload() {
    setState(() {
      _report = PlatformServices.fetchAdminOverviewV14();
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'گزارشات عملیاتی',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'این گزارش فقط شمارنده‌های واقعی موجود در پایگاه داده را نمایش می‌دهد؛ نرخ‌ها و درآمدهای تأییدنشده حذف شده‌اند.',
            style: TextStyle(color: Colors.white70, height: 1.6),
          ),
          const SizedBox(height: 16),
          FutureBuilder<Map<String, dynamic>>(
            future: _report,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return _card(
                  'گزارش در دسترس نیست',
                  'برای مشاهده گزارش، اتصال سرور و مجوز ادمین را بررسی کن.',
                  Icons.error_outline_rounded,
                );
              }
              final data = snapshot.data ?? const <String, dynamic>{};
              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                childAspectRatio: 1.55,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                children: [
                  _metric('کل کاربران', data['total_users'], Icons.people_rounded),
                  _metric('رویدادهای منتشرشده', data['published_events'], Icons.event_available_rounded),
                  _metric('در انتظار بررسی رویداد', data['pending_event_reviews'], Icons.pending_actions_rounded),
                  _metric('درخواست نقش معلق', data['pending_role_requests'], Icons.fact_check_rounded),
                  _metric('رزرو فعال', data['active_reservations'], Icons.event_seat_rounded),
                  _metric('لیست انتظار', data['waitlist_reservations'], Icons.hourglass_bottom_rounded),
                  _metric('گزارش تخلف باز', data['open_moderation_reports'], Icons.gavel_rounded),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _metric(String title, dynamic rawValue, IconData icon) =>
      _card(title, rawValue is num ? rawValue.toString() : '—', icon);

  Widget _card(String title, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(18)),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: PatoghTheme.orange),
        const SizedBox(height: 6),
        Text(value, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 10)),
      ],
    ),
  );
}
