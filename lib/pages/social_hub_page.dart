import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/pages/blocked_users_page.dart';
import 'package:patogh/pages/chat_page.dart';
import 'package:patogh/pages/communities_page.dart';
import 'package:patogh/pages/my_circle_page.dart';
import 'package:patogh/pages/notifications_page.dart';
import 'package:patogh/pages/stories_page.dart';
import 'package:patogh/pages/timeline_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

/// Social hub with one consistent information architecture for all roles.
/// The active role changes the accent only; social capabilities remain governed
/// by their existing page-level and backend authorization checks.
class SocialHubPage extends StatefulWidget {
  const SocialHubPage({super.key});

  @override
  State<SocialHubPage> createState() => _SocialHubPageState();
}

class _SocialHubPageState extends State<SocialHubPage> {
  int selected = 0;

  List<Widget> get pages => <Widget>[
        const StoriesPage(),
        const TimelinePage(),
        const ChatPage(),
        const CommunitiesPage(),
        if (!AppConfig.useSupabase || AppConfig.batch1ServicesEnabled)
          const MyCirclePage()
        else
          const _LockedCirclePage(),
        const NotificationsPage(),
      ];

  final titles = const <String>[
    'استوری‌ها',
    'تجربه‌ها',
    'گفت‌وگوها',
    'گروه‌ها و کانال‌ها',
    'حلقه من',
    'اعلان‌ها',
  ];

  final subtitles = const <String>[
    'لحظه‌های تازه هم‌پاتوقی‌ها',
    'تجربه‌ها و پست‌های تازه جامعه',
    'گفت‌وگوهای خصوصی و پیام‌ها',
    'جمع‌های علاقه‌مندی و کانال‌ها',
    'دوستان، اعضا و دعوت‌های حلقه',
    'اتفاق‌های مهم و به‌روزرسانی‌ها',
  ];

  final icons = const <IconData>[
    Icons.auto_stories_rounded,
    Icons.dynamic_feed_rounded,
    Icons.chat_bubble_rounded,
    Icons.groups_rounded,
    Icons.diversity_3_rounded,
    Icons.notifications_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final role = appState.role;
        final accent = PatoghTheme.accentForRole(role);
        return SafeArea(
          child: Column(
            children: [
              _header(role, accent),
              _sectionSelector(accent),
              const SizedBox(height: 6),
              Expanded(child: IndexedStack(index: selected, children: pages)),
            ],
          ),
        );
      },
    );
  }

  Widget _header(UserRole role, Color accent) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [accent.withAlpha(225), PatoghTheme.surface2],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: accent.withAlpha(150)),
        boxShadow: [
          BoxShadow(color: accent.withAlpha(30), blurRadius: 18, offset: const Offset(0, 7)),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(color: Colors.white.withAlpha(34), borderRadius: BorderRadius.circular(17)),
            child: const Icon(Icons.diversity_3_rounded, color: Colors.white, size: 29),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('اجتماع پاتوق', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(subtitles[selected], style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                Text('فضای اجتماعی · ${role.label}', style: TextStyle(color: Colors.white.withAlpha(220), fontSize: 10, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'کاربران مسدودشده',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BlockedUsersPage())),
            icon: const Icon(Icons.block_rounded, color: Colors.white),
          ),
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: Colors.white.withAlpha(32), shape: BoxShape.circle),
            child: Icon(icons[selected], color: Colors.white, size: 21),
          ),
        ],
      ),
    );
  }

  Widget _sectionSelector(Color accent) {
    return SizedBox(
      height: 62,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: pages.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final active = selected == index;
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => selected = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              decoration: BoxDecoration(
                color: active ? accent.withAlpha(42) : PatoghTheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: active ? accent : PatoghTheme.border),
                boxShadow: active
                    ? [BoxShadow(color: accent.withAlpha(25), blurRadius: 10, offset: const Offset(0, 3))]
                    : null,
              ),
              child: Row(
                children: [
                  Icon(icons[index], size: 18, color: active ? accent : PatoghTheme.muted),
                  const SizedBox(width: 7),
                  Text(
                    titles[index],
                    style: TextStyle(
                      color: active ? Colors.white : PatoghTheme.muted,
                      fontSize: 11,
                      fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}


class _LockedCirclePage extends StatelessWidget {
  const _LockedCirclePage();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: PatoghTheme.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: PatoghTheme.purple.withAlpha(100)),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, color: PatoghTheme.purple, size: 42),
              SizedBox(height: 12),
              Text('حلقه من', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              SizedBox(height: 8),
              Text(
                'این قابلیت پس از اجرای Migrationهای مربوط و پذیرش Batch 1 در محیط Staging فعال می‌شود.',
                textAlign: TextAlign.center,
                style: TextStyle(color: PatoghTheme.muted, fontSize: 12, height: 1.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
