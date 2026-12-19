import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class ParticipantPublicProfilePage extends StatefulWidget {
  final String userId;
  const ParticipantPublicProfilePage({super.key, required this.userId});

  @override
  State<ParticipantPublicProfilePage> createState() =>
      _ParticipantPublicProfilePageState();
}

class _ParticipantPublicProfilePageState extends State<ParticipantPublicProfilePage> {
  late Future<Map<String, dynamic>?> _future;

  @override
  void initState() {
    super.initState();
    _future = PlatformServices.fetchPublicRoleReputationV16(
      userId: widget.userId,
      role: 'participant',
    );
  }

  Future<void> _flagReview(String reviewId) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('گزارش بازخورد'),
        content: TextField(
          controller: controller, minLines: 2, maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'دلیل گزارش (حداقل ۵ نویسه)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('ارسال')),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.length < 5) return;
    try {
      await PlatformServices.flagRoleReviewV16(reviewId: reviewId, reason: reason);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('گزارش ثبت شد.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('گزارش ثبت نشد: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('پروفایل عمومی شرکت‌کننده')),
    body: FutureBuilder<Map<String, dynamic>?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data;
        if (snapshot.hasError || data == null) {
          return const Center(child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('پروفایل عمومی یا اعتبار قابل نمایش نیست.',
              textAlign: TextAlign.center),
          ));
        }
        final count = (data['review_count'] as num?)?.toInt() ?? 0;
        final score = (data['adjusted_score'] as num?)?.toDouble() ?? 0;
        final tier = switch ('${data['tier'] ?? 'unranked'}') {
          'emerging' => 'در حال رشد',
          'trusted' => 'قابل اعتماد',
          'professional' => 'حرفه‌ای',
          'elite' => 'برگزیده',
          _ => 'در حال کسب اعتبار',
        };
        final reviews = (data['reviews'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        return ListView(padding: const EdgeInsets.all(20), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
                colors: [PatoghTheme.surface3, PatoghTheme.surface]),
              border: Border.all(color: PatoghTheme.purple.withAlpha(125)),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(children: [
              CircleAvatar(radius: 36, backgroundColor: PatoghTheme.purple.withAlpha(45),
                child: const Icon(Icons.person_rounded, size: 35, color: PatoghTheme.purple)),
              const SizedBox(height: 10),
              Text('${data['display_name'] ?? 'شرکت‌کننده پاتوق'}',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 5),
              const Text('شرکت‌کننده تأییدشده پاتوق',
                style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 14),
              Text(count < 3 ? '—' : score.toStringAsFixed(2),
                style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
              Text(tier, style: const TextStyle(color: Colors.white)),
              Text('$count تجربه تأییدشده',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ]),
          ),
          const SizedBox(height: 15),
          const Text('شاخص‌های رفتار و مشارکت', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          ...Map<String, dynamic>.from(data['metrics'] as Map? ?? const {}).entries.map((entry) {
            const labels = {
              'respect': 'احترام به دیگران',
              'punctuality': 'وقت‌شناسی',
              'cooperation': 'همکاری و مشارکت',
              'community_conduct': 'رفتار مسئولانه در جمع',
            };
            final value = (entry.value as num).toDouble();
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Column(children: [
                Row(children: [
                  Expanded(child: Text(labels[entry.key] ?? entry.key)),
                  Text('${value.toStringAsFixed(1)}/5'),
                ]),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: (value / 5).clamp(0, 1).toDouble()),
              ]),
            );
          }),
          const SizedBox(height: 15),
          const Text('بازخوردهای تأییدشده',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          if (reviews.isEmpty)
            const Text('هنوز تجربه تأییدشده‌ای برای این پروفایل ثبت نشده است.',
              style: TextStyle(color: PatoghTheme.muted, height: 1.7))
          else
            ...reviews.map((r) => Card(
              child: ListTile(
                leading: const Icon(Icons.verified_rounded, color: PatoghTheme.green),
                title: Text('${r['score']}/5'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${r['comment'] ?? ''}'),
                    if (r['id'] != null)
                      TextButton.icon(
                        onPressed: () => _flagReview('${r['id']}'),
                        icon: const Icon(Icons.flag_outlined, size: 14),
                        label: const Text('گزارش بازخورد'),
                      ),
                  ],
                ),
              ),
            )),
          const SizedBox(height: 10),
          const Text('اطلاعات شخصی مانند سن، شماره تماس و نشانی در این پروفایل عمومی نمایش داده نمی‌شوند.',
            style: TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.6)),
        ]);
      },
    ),
  );
}
