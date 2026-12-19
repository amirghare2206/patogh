import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/chat_room_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

/// Public-facing view of an approved professional profile.
/// Sensitive verification documents and legal/contact fields are never queried.
class ProfessionalPublicProfilePage extends StatefulWidget {
  final String userId;
  final String role;

  const ProfessionalPublicProfilePage({
    super.key,
    required this.userId,
    required this.role,
  });

  @override
  State<ProfessionalPublicProfilePage> createState() =>
      _ProfessionalPublicProfilePageState();
}

class _ProfessionalPublicProfilePageState
    extends State<ProfessionalPublicProfilePage> {
  late Future<Map<String, dynamic>?> _profileFuture;
  late Future<List<Map<String, dynamic>>> _socialLinksFuture;
  late Future<Map<String, dynamic>?> _reputationFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _profileFuture = PlatformServices.fetchPublicProfessionalProfile(
      userId: widget.userId,
      role: widget.role,
    );
    _socialLinksFuture = PlatformServices.fetchVisibleSocialLinksV14(widget.userId);
    _reputationFuture = PlatformServices.fetchPublicRoleReputationV16(
      userId: widget.userId,
      role: widget.role,
    );
  }

  String get _roleLabel => switch (widget.role) {
    'venue' => 'میزبان',
    'coordinator' => 'هماهنگ‌کننده / لیدر',
    'organizer' => 'برگزارکننده',
    _ => 'پروفایل حرفه‌ای',
  };

  Future<void> _startPrivateChat(String displayName) async {
    if (!AppConfig.useSupabase) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('گفت‌وگوی خصوصی در حالت نمایشی فعال نیست.')));
      return;
    }
    try {
      final roomId = await PlatformServices.openDirectConversationV20(widget.userId);
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ChatRoomPage(roomId: roomId, title: 'گفت‌وگو با $displayName', canPost: true),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('شروع گفت‌وگوی خصوصی انجام نشد: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('معرفی $_roleLabel'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          IconButton(
            tooltip: 'بارگذاری مجدد',
            onPressed: () => setState(_load),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _profileFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _message(
              icon: Icons.cloud_off_rounded,
              title: 'پروفایل بارگذاری نشد',
              detail: 'اتصال را بررسی کن و دوباره تلاش کن.',
              action: FilledButton.icon(
                onPressed: () => setState(_load),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('تلاش دوباره'),
              ),
            );
          }
          final data = snapshot.data;
          if (data == null) {
            return _message(
              icon: Icons.verified_user_outlined,
              title: 'پروفایل عمومی در دسترس نیست',
              detail: 'این نقش هنوز تأیید و فعال نشده یا اطلاعات عمومی آن ثبت نشده است.',
            );
          }
          return _content(data);
        },
      ),
    );
  }

  Widget _content(Map<String, dynamic> data) {
    final title = (data['business_name'] ?? data['display_name'] ?? _roleLabel)
        .toString();
    final description = (data['description'] ?? data['bio'] ?? '').toString();
    final province = (data['province'] ?? '').toString();
    final city = (data['city'] ?? '').toString();
    final location = [province, city].where((e) => e.trim().isNotEmpty).join('، ');
    final images = (data['public_image_paths'] as List? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    final chips = <String>[
      ..._strings(data['amenities']),
      ..._strings(data['service_tags']),
      ..._strings(data['specialties']),
      ..._strings(data['languages']),
      ..._strings(data['service_areas']),
    ];
    final experience = data['experience_years'];
    final capacity = data['capacity'];
    final teamSize = data['team_size'];
    final locations = (data['locations'] as List? ?? const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final roleAccent = switch (widget.role) {
      'venue' => PatoghTheme.teal,
      'coordinator' => PatoghTheme.blue,
      'organizer' => PatoghTheme.orange,
      _ => PatoghTheme.purple,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
              colors: [PatoghTheme.surface3, PatoghTheme.surface]),
            border: Border.all(color: roleAccent.withAlpha(120)),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.verified_rounded, color: roleAccent),
                  const SizedBox(width: 7),
                  Text('$_roleLabel تأییدشده',
                      style: TextStyle(color: roleAccent, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 12),
              Text(title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  )),
              if (location.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.location_on_outlined,
                      color: Colors.white70, size: 18),
                  const SizedBox(width: 5),
                  Text(location, style: const TextStyle(color: Colors.white70)),
                ]),
              ],
              if (PlatformServices.currentUserId != widget.userId) ...[
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: () => _startPrivateChat(title),
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('ارسال پیام خصوصی'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (images.isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionTitle('تصاویر مکان'),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) => ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Image.network(
                    PlatformServices.venuePublicImageUrl(images[index]),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: PatoghTheme.surface,
                      child: const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (locations.isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionTitle('مکان‌ها و شعبه‌های میزبان'),
          const SizedBox(height: 9),
          ...locations.map((location) {
            final locationAmenities = _strings(location['amenities']);
            final locationSpaces = (location['spaces'] as List? ?? const [])
                .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
            final spaceNames = locationSpaces.map((space) => space['name']?.toString() ?? '').join('، ');
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${location['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('${location['venue_type_title'] ?? ''} • ${location['province'] ?? ''} ${location['city'] ?? ''}',
                  style: const TextStyle(color: PatoghTheme.muted, fontSize: 12)),
                if ((location['capacity'] as num?) != null && (location['capacity'] as num) > 0)
                  Text('ظرفیت: ${location['capacity']} نفر', style: const TextStyle(fontSize: 11)),
                if (locationAmenities.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 5, runSpacing: 4, children: locationAmenities.map((a) => Chip(label: Text(a))).toList()),
                ],
                if (locationSpaces.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(
                    'فضاها: $spaceNames',
                    style: const TextStyle(fontSize: 11, color: PatoghTheme.muted))),
                if ('${location['description'] ?? ''}'.trim().isNotEmpty)
                  Text('${location['description']}', style: const TextStyle(height: 1.5, fontSize: 12)),
              ])),
            );
          }),
        ],
        if (description.trim().isNotEmpty) ...[
          const SizedBox(height: 20),
          const _SectionTitle('درباره'),
          const SizedBox(height: 8),
          _Panel(child: Text(description, style: const TextStyle(height: 1.8))),
        ],
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionTitle('ویژگی‌ها و تخصص‌ها'),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: chips.toSet().map((value) => Chip(label: Text(value))).toList(),
          ),
        ],
        if (experience is num || capacity is num || teamSize is num) ...[
          const SizedBox(height: 18),
          const _SectionTitle('اطلاعات تکمیلی'),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (capacity is num && capacity > 0)
                _InfoChip(label: 'ظرفیت', value: '$capacity نفر'),
              if (experience is num && experience > 0)
                _InfoChip(label: 'سابقه', value: '$experience سال'),
              if (teamSize is num && teamSize > 0)
                _InfoChip(label: 'تیم', value: '$teamSize نفر'),
            ],
          ),
        ],
        if ((data['website'] ?? '').toString().trim().isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionTitle('وب‌سایت'),
          const SizedBox(height: 8),
          _Panel(child: SelectableText(data['website'].toString())),
        ],
        if (_strings(data['portfolio_urls']).isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionTitle('نمونه‌کارها'),
          const SizedBox(height: 8),
          ..._strings(data['portfolio_urls']).map(
            (url) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Panel(child: SelectableText(url)),
            ),
          ),
        ],
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _socialLinksFuture,
          builder: (context, snapshot) {
            final links = snapshot.data ?? const <Map<String, dynamic>>[];
            if (links.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SectionTitle('شبکه‌های اجتماعی مجاز'),
                  const SizedBox(height: 8),
                  ...links.map((link) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _Panel(child: Row(
                      children: [
                        const Icon(Icons.link_rounded, color: PatoghTheme.orange),
                        const SizedBox(width: 8),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${link['platform'] ?? 'شبکه اجتماعی'}',
                              style: const TextStyle(fontWeight: FontWeight.w900)),
                            SelectableText('${link['handle_or_url'] ?? ''}',
                              style: const TextStyle(color: PatoghTheme.muted, fontSize: 12)),
                          ],
                        )),
                      ],
                    )),
                  )),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 18),
        FutureBuilder<Map<String, dynamic>?>(
          future: _reputationFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError || snapshot.data == null) {
              return const SizedBox.shrink();
            }
            return _reputationCard(snapshot.data!);
          },
        ),
        const SizedBox(height: 18),
        const Text(
          'اطلاعات محرمانه و مدارک احراز صلاحیت در این صفحه نمایش داده نمی‌شوند.', 
          textAlign: TextAlign.center,
          style: TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.6),
        ),
      ],
    );
  }

  Future<void> _flagPublicReview(String reviewId) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('گزارش بازخورد'),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'دلیل گزارش را بنویسید (حداقل ۵ نویسه)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('ارسال گزارش')),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.length < 5) return;
    try {
      await PlatformServices.flagRoleReviewV16(reviewId: reviewId, reason: reason);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('گزارش برای بررسی ثبت شد.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ثبت گزارش انجام نشد: $e')),
      );
    }
  }

  Widget _reputationCard(Map<String, dynamic> data) {
    final count = (data['review_count'] as num?)?.toInt() ?? 0;
    final score = (data['adjusted_score'] as num?)?.toDouble() ?? 0;
    final average = (data['average_score'] as num?)?.toDouble() ?? 0;
    final tier = '${data['tier'] ?? 'unranked'}';
    final tierLabel = switch (tier) {
      'emerging' => 'در حال رشد',
      'trusted' => 'قابل اعتماد',
      'professional' => 'حرفه‌ای',
      'elite' => 'برگزیده',
      _ => 'در حال کسب اعتبار',
    };
    final metrics = Map<String, dynamic>.from(data['metrics'] as Map? ?? const {});
    final reviews = (data['reviews'] as List? ?? const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).take(5).toList();
    const labels = {
      'communication': 'ارتباط و پاسخ‌گویی',
      'planning': 'برنامه‌ریزی و نظم',
      'execution': 'کیفیت اجرا',
      'transparency': 'شفافیت',
      'problem_solving': 'حل مسئله',
      'value': 'تناسب ارزش با هزینه',
      'cleanliness': 'نظافت و بهداشت',
      'facilities': 'امکانات',
      'staff': 'رفتار کارکنان',
      'accessibility': 'دسترسی',
      'safety': 'ایمنی',
      'accuracy': 'انطباق با معرفی',
      'punctuality': 'وقت‌شناسی',
      'professionalism': 'رفتار حرفه‌ای',
      'care': 'توجه و همراهی',
      'respect': 'احترام',
      'cooperation': 'همکاری',
      'community_conduct': 'رفتار مسئولانه',
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PatoghTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PatoghTheme.orange.withOpacity(.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.workspace_premium_rounded, color: PatoghTheme.orange),
          const SizedBox(width: 8),
          const Expanded(child: Text('اعتبار حرفه‌ای در پاتوق',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
          Chip(label: Text(tierLabel)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _InfoChip(label: 'امتیاز تعدیل‌شده', value: count < 3 ? '—' : score.toStringAsFixed(2))),
          Expanded(child: _InfoChip(label: 'میانگین', value: count == 0 ? '—' : average.toStringAsFixed(2))),
          Expanded(child: _InfoChip(label: 'تجربه', value: '$count')),
        ]),
        if (count < 3) ...[
          const SizedBox(height: 8),
          const Text('برای دریافت سطح رتبه‌بندی، حداقل ۳ تجربه تأییدشده لازم است.',
            style: TextStyle(color: PatoghTheme.muted, fontSize: 11)),
        ],
        if (metrics.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('شاخص‌های عملکرد', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          ...metrics.entries.map((entry) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(child: Text(labels[entry.key] ?? entry.key,
                style: const TextStyle(fontSize: 12))),
              Text('${(entry.value as num).toStringAsFixed(1)}/5',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
            ]),
          )),
        ],
        if (reviews.isNotEmpty) ...[
          const Divider(height: 22),
          const Text('بازخوردهای تأییدشده', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          ...reviews.map((review) => Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.verified_rounded, size: 15, color: PatoghTheme.green),
                const SizedBox(width: 5),
                Expanded(child: Text(review['reviewer_role'] == 'participant'
                  ? 'شرکت‌کننده تأییدشده' : 'همکار حرفه‌ای تأییدشده',
                  style: const TextStyle(fontSize: 11, color: PatoghTheme.muted))),
                Text('${review['score']}/5',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
              ]),
              if ('${review['comment'] ?? ''}'.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${review['comment']}', style: const TextStyle(height: 1.5, fontSize: 12)),
                ),
              if (review['id'] != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => _flagPublicReview('${review['id']}'),
                    icon: const Icon(Icons.flag_outlined, size: 15),
                    label: const Text('گزارش بازخورد'),
                  ),
                ),
            ]),
          )),
        ],
        const SizedBox(height: 5),
        const Text('امتیازها فقط از رویدادهای تکمیل‌شده و ارتباط‌های تأییدشده محاسبه می‌شوند.',
          style: TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
      ]),
    );
  }

  List<String> _strings(dynamic value) => (value as List? ?? const [])
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Widget _message({
    required IconData icon,
    required String title,
    required String detail,
    Widget? action,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: PatoghTheme.orange),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          Text(detail, textAlign: TextAlign.center,
              style: const TextStyle(color: PatoghTheme.muted, height: 1.6)),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);
  @override
  Widget build(BuildContext context) => Text(title,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900));
}

class _Panel extends StatelessWidget {
  final Widget child;
  const _Panel({required this.child});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: PatoghTheme.surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

class _InfoChip extends StatelessWidget {
  final String label;
  final String value;
  const _InfoChip({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Chip(
    avatar: const Icon(Icons.info_outline_rounded, size: 16),
    label: Text('$label: $value'),
  );
}
