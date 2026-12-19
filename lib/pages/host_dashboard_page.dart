import 'package:flutter/material.dart';
import 'package:patogh/pages/create_event_page.dart';
import 'package:patogh/pages/group_quality_page.dart';
import 'package:patogh/pages/matching_page.dart';

class HostDashboardPage extends StatelessWidget {
  const HostDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('داشبورد میزبان'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'برای مشاهده داده‌های عملیاتی واقعی، نقش کسب‌وکار میزبان باید از مرکز نقش‌ها تأیید و فعال شده باشد.',
                  style: TextStyle(color: Colors.white70, height: 1.6),
                ),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const GroupQualityPage()),
                  );
                },
                icon: const Icon(Icons.insights_rounded),
                label: const Text('تحلیل کیفیت گروه'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const MatchingPage()),
                  );
                },
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('پیشنهاد هوشمند اعضا'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CreateEventPage()),
                  );
                },
                icon: const Icon(Icons.add_circle_outline_rounded),
                label: const Text('ساخت پاتوق جدید'),
              ),
            ],
          ),
        ),
      ),
    );
  }


}
