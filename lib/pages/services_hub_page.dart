import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/pages/ai_concierge_page.dart';
import 'package:patogh/pages/social_discovery_page.dart';
import 'package:patogh/pages/communities_page.dart';
import 'package:patogh/pages/conference_center_page.dart';
import 'package:patogh/pages/enterprise_page.dart';
import 'package:patogh/pages/event_request_page.dart';
import 'package:patogh/pages/golrizon_page.dart';
import 'package:patogh/pages/membership_clubs_page.dart';
import 'package:patogh/pages/memorial_center_page.dart';
import 'package:patogh/pages/memories_library_page.dart';
import 'package:patogh/pages/private_events_page.dart';
import 'package:patogh/pages/reservation_page.dart';
import 'package:patogh/pages/sponsorship_page.dart';
import 'package:patogh/pages/stories_page.dart';
import 'package:patogh/pages/surprise_page.dart';
import 'package:patogh/pages/time_occasion_hub_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

/// Shared service catalogue. The catalogue is common across roles, while its
/// visual accent follows the active role. Production-only feature gates remain
/// fail-closed and are never bypassed by the UI.
class ServicesHubPage extends StatelessWidget {
  const ServicesHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final role = appState.role;
        final roleAccent = PatoghTheme.accentForRole(role);
        final services = _services();

        return Scaffold(
          appBar: AppBar(
            title: const Text('سرویس‌های پاتوق'),
            automaticallyImplyLeading: false,
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: roleAccent.withAlpha(28),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: roleAccent.withAlpha(130)),
                    ),
                    child: Text(
                      role.label,
                      style: TextStyle(
                        color: roleAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 900
                    ? 4
                    : constraints.maxWidth >= 620
                        ? 3
                        : 2;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: [
                    _RoleServicesBanner(role: role, accent: roleAccent),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'همه سرویس‌ها',
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                        ),
                        Text(
                          '${services.length} امکان',
                          style: TextStyle(color: roleAccent, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'امکانات پاتوق را بر اساس نیازت انتخاب کن.',
                      style: TextStyle(color: PatoghTheme.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: services.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: columns == 2 ? 1.12 : 1.18,
                      ),
                      itemBuilder: (context, index) {
                        final item = services[index];
                        final locked = _isLocked(item);
                        return _ServiceTile(
                          item: item,
                          locked: locked,
                          roleAccent: roleAccent,
                          onTap: () {
                            if (locked) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '${item.title} تا تأیید زیرساخت و آزمون Staging غیرفعال است.',
                                  ),
                                ),
                              );
                              return;
                            }
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => item.page),
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    _RoleAccessNote(role: role, accent: roleAccent),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  List<_ServiceItem> _services() => const <_ServiceItem>[
        _ServiceItem('رویدادها و رزرو', 'پیدا کردن و رزرو تجربه‌ها', Icons.event_available_rounded, ReservationPage(), PatoghTheme.orange, productionEnabled: true),
        _ServiceItem('استوری‌ها', 'لحظه‌ها و خبرهای تازه پاتوق', Icons.auto_stories_rounded, StoriesPage(), PatoghTheme.pink, productionEnabled: true),
        _ServiceItem('گروه‌ها و کانال‌ها', 'جمع‌ها، گفت‌وگو و برنامه‌ریزی', Icons.groups_rounded, CommunitiesPage(), PatoghTheme.teal, productionEnabled: true),
        _ServiceItem('تقویم پاتوق', 'مناسبت‌ها، ورزش، فصل و یادآورها', Icons.calendar_month_rounded, TimeOccasionHubPage(), PatoghTheme.purple, productionEnabled: true, requiresBatch1: true),
        _ServiceItem('درخواست رویداد', 'چیزی پیدا نکردی؟ درخواستش کن', Icons.add_task_rounded, EventRequestPage(), PatoghTheme.blue, productionEnabled: true, requiresBatch1: true),
        _ServiceItem('خاطرات', 'آلبوم، یادگاری و سالگرد رویدادها', Icons.photo_album_rounded, MemoriesLibraryPage(), PatoghTheme.pink, productionEnabled: true, requiresBatch1: true),
        _ServiceItem('دعوت‌نامه', 'مراسم خصوصی و RSVP مهمان‌ها', Icons.mark_email_read_rounded, PrivateEventsPage(), PatoghTheme.orange, productionEnabled: true, requiresBatch1: true),
        _ServiceItem('سورپرایز', 'غافلگیری با حلقه و دوستان', Icons.card_giftcard_rounded, SurprisePage(), PatoghTheme.purple, requiresBatch2: true),
        _ServiceItem('گل‌ریزون', 'کمک جمعی برای رویداد یا کار خیر', Icons.volunteer_activism_rounded, GolrizonPage(), PatoghTheme.teal, requiresBatch2: true),
        _ServiceItem('همایش', 'ثبت‌نام و مدیریت رویدادهای بزرگ', Icons.co_present_rounded, ConferenceCenterPage(), PatoghTheme.blue, productionEnabled: true, requiresBatch3: true),
        _ServiceItem('باشگاه‌ها', 'عضویت و رویداد مخصوص اعضا', Icons.workspace_premium_rounded, MembershipClubsPage(), PatoghTheme.yellow, productionEnabled: true, requiresBatch3: true),
        _ServiceItem('تجربه و کشف', 'پیشنهاد تجربه، مکان و هم‌پاتوقی بر اساس علایق', Icons.explore_rounded, SocialDiscoveryPage(), PatoghTheme.teal, requiresBatch4: true),
        _ServiceItem('مموریال', 'یادبود، سالگرد و دفتر خاطرات', Icons.local_florist_rounded, MemorialCenterPage(), PatoghTheme.pink, productionEnabled: true, requiresBatch1: true),
        _ServiceItem('اسپانسری', 'رویدادهای حمایت‌شده', Icons.handshake_rounded, SponsorshipPage(), PatoghTheme.orange, productionEnabled: true, requiresBatch3: true),
        _ServiceItem('سازمانی', 'رویدادها و خدمات B2B / B2E', Icons.apartment_rounded, EnterprisePage(), PatoghTheme.blue, productionEnabled: true, requiresBatch3: true),
        _ServiceItem('دستیار پاتوق', 'پیشنهاد تجربه با زبان خودت', Icons.auto_awesome_rounded, AiConciergePage(), PatoghTheme.purple, requiresBatch4: true),
      ];

  bool _isLocked(_ServiceItem item) {
    if (!AppConfig.useSupabase) return false;
    if (item.requiresBatch1 && !AppConfig.batch1ServicesEnabled) return true;
    if (item.requiresBatch2 && !AppConfig.batch2ServicesEnabled) return true;
    if (item.requiresBatch3 && !AppConfig.batch3ServicesEnabled) return true;
    if (!item.productionEnabled && !AppConfig.isStaging) return true;
    if (item.requiresBatch4 &&
        (!AppConfig.isStaging || !AppConfig.batch4ServicesEnabled)) {
      return true;
    }
    return false;
  }
}

class _RoleServicesBanner extends StatelessWidget {
  final UserRole role;
  final Color accent;

  const _RoleServicesBanner({required this.role, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [PatoghTheme.surface2, accent.withAlpha(78)],
        ),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: accent.withAlpha(150)),
        boxShadow: [
          BoxShadow(color: accent.withAlpha(28), blurRadius: 18, offset: const Offset(0, 7)),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: Image.asset('assets/branding/patogh_logo.png'),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('همه امکانات پاتوق', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Colors.white)),
                const SizedBox(height: 5),
                Text(
                  'دسترسی‌های نقش ${role.label} در یک نگاه',
                  style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.6),
                ),
              ],
            ),
          ),
          Icon(Icons.apps_rounded, size: 32, color: Colors.white.withAlpha(230)),
        ],
      ),
    );
  }
}

class _ServiceTile extends StatelessWidget {
  final _ServiceItem item;
  final bool locked;
  final Color roleAccent;
  final VoidCallback onTap;

  const _ServiceTile({required this.item, required this.locked, required this.roleAccent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tint = Color.alphaBlend(item.color.withAlpha(24), PatoghTheme.surface);
    return Material(
      color: tint,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: item.color.withAlpha(95)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Container(
                    width: 43,
                    height: 43,
                    decoration: BoxDecoration(color: item.color.withAlpha(42), borderRadius: BorderRadius.circular(15)),
                    child: Icon(item.icon, color: item.color, size: 23),
                  ),
                  const Spacer(),
                  if (locked)
                    const Icon(Icons.lock_outline_rounded, size: 17, color: PatoghTheme.muted)
                  else
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: roleAccent, shape: BoxShape.circle)),
                ],
              ),
              const SizedBox(height: 11),
              Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
              const SizedBox(height: 4),
              Text(
                locked ? 'پس از تأیید Staging فعال می‌شود' : item.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleAccessNote extends StatelessWidget {
  final UserRole role;
  final Color accent;

  const _RoleAccessNote({required this.role, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: PatoghTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withAlpha(100)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, color: accent, size: 23),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'این فهرست برای نقش ${role.label} نمایش داده شده است؛ مجوز نهایی هر عملیات همچنان بر اساس نقش و کنترل دسترسی سرور تعیین می‌شود.',
              style: const TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget page;
  final Color color;
  final bool productionEnabled;
  final bool requiresBatch1;
  final bool requiresBatch2;
  final bool requiresBatch3;
  final bool requiresBatch4;

  const _ServiceItem(
    this.title,
    this.subtitle,
    this.icon,
    this.page,
    this.color, {
    this.productionEnabled = false,
    this.requiresBatch1 = false,
    this.requiresBatch2 = false,
    this.requiresBatch3 = false,
    this.requiresBatch4 = false,
  });
}
