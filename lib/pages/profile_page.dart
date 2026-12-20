import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/archive_page.dart';
import 'package:patogh/pages/badges_page.dart';
import 'package:patogh/pages/calendar_page.dart';
import 'package:patogh/pages/edit_profile_page.dart';
import 'package:patogh/pages/feedback_center_page.dart';
import 'package:patogh/pages/role_reputation_dashboard_page.dart';
import 'package:patogh/pages/participant_public_profile_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/pages/ecosystem_hub_page.dart';
import 'package:patogh/pages/engagement_hub_page.dart';
import 'package:patogh/pages/dependents_page.dart';
import 'package:patogh/pages/host_dashboard_page.dart';
import 'package:patogh/pages/chat_page.dart';
import 'package:patogh/pages/notifications_page.dart';
import 'package:patogh/pages/game_page.dart';
import 'package:patogh/pages/privacy_page.dart';
import 'package:patogh/pages/role_center_page.dart';
import 'package:patogh/pages/social_links_page.dart';
import 'package:patogh/pages/my_circle_page.dart';
import 'package:patogh/pages/iran_location_picker_page.dart';
import 'package:patogh/pages/social_discovery_page.dart';
import 'package:patogh/pages/memories_library_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/profile_avatar_picker.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final profile = appState.profile;

          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              // Profile heading uses explicit brand text styles, regardless of
              // platform defaults or inherited text decoration.
              const Text(
                'پروفایل',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: 'PatoghNoto',
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: PatoghTheme.text,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 16),
              Builder(builder: (context) {
                final role = appState.role;
                final accent = PatoghTheme.accentForRole(role);
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 22,
                  ),
                  decoration: BoxDecoration(
                    color: PatoghTheme.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: PatoghTheme.border),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: accent, width: 2),
                        ),
                        child: ProfileAvatarImage(
                          avatarUrl: profile?.avatarUrl,
                          radius: 40,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        profile?.name ?? 'کاربر پاتوق',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'PatoghNoto',
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: PatoghTheme.text,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        profile?.city ?? 'شهر ثبت‌نشده',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'PatoghNoto',
                          color: PatoghTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withAlpha(35),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: accent.withAlpha(85)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_user_rounded,
                                color: accent, size: 17),
                            const SizedBox(width: 7),
                            Text(
                              role.label,
                              style: const TextStyle(
                                fontFamily: 'PatoghNoto',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: PatoghTheme.text,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 7,
                runSpacing: 7,
                children: (profile?.interests ?? const <String>[])
                    .map((interest) => Chip(label: Text(interest)))
                    .toList(),
              ),
              const SizedBox(height: 20),
              _tile(
                context,
                Icons.edit_rounded,
                'ویرایش پروفایل',
                const EditProfilePage(),
              ),
              _tile(
                context,
                Icons.switch_account_rounded,
                'نقش‌های من و تغییر پنل',
                const RoleCenterPage(),
              ),
              if (AppConfig.useSupabase && PlatformServices.currentUserId != null) ...[
                _tile(
                  context,
                  Icons.workspace_premium_rounded,
                  'اعتبار و بازخورد من',
                  const RoleReputationDashboardPage(role: 'participant'),
                ),
                _tile(
                  context,
                  Icons.public_rounded,
                  'پروفایل عمومی شرکت‌کننده',
                  ParticipantPublicProfilePage(
                    userId: PlatformServices.currentUserId!,
                  ),
                ),
              ],
              _tile(
                context,
                Icons.link_rounded,
                'شبکه‌های اجتماعی و دسترسی',
                const SocialLinksPage(),
              ),
              if (!AppConfig.useSupabase)
                _tile(
                  context,
                  Icons.location_city_rounded,
                  'استان و شهر فعالیت',
                  IranLocationPickerPage(
                    initialProvince: appState.selectedProvince,
                    initialCity: appState.selectedCity,
                    title: 'استان و شهر فعالیت',
                  ),
                ),
              if (!AppConfig.useSupabase || AppConfig.batch1ServicesEnabled)
                _tile(
                  context,
                  Icons.diversity_1_rounded,
                  'حلقه من؛ دوستان و خانواده',
                  const MyCirclePage(),
                ),
              if (!AppConfig.useSupabase ||
                  (AppConfig.isStaging && AppConfig.batch4ServicesEnabled))
                _tile(
                  context,
                  Icons.people_alt_rounded,
                  'تعامل هوشمند و هم‌پاتوقی‌ها',
                  const SocialDiscoveryPage(),
                ),
              _tile(
                context,
                Icons.calendar_month_rounded,
                'تقویم شخصی',
                const CalendarPage(),
              ),
              _tile(
                context,
                Icons.history_rounded,
                'آرشیو پاتوق‌ها و علاقه‌مندی‌ها',
                const ArchivePage(),
              ),
              if (!AppConfig.useSupabase || AppConfig.batch1ServicesEnabled)
                _tile(
                  context,
                  Icons.photo_album_rounded,
                  'خاطرات و سالگردها',
                  const MemoriesLibraryPage(),
                ),
              // XP, passport stamps, story routes and badges are local demo
              // state only; never expose them as real account data.
              if (!AppConfig.useSupabase) ...[
                _tile(
                  context,
                  Icons.emoji_events_outlined,
                  'مدال‌ها و افتخارات (دمو)',
                  const BadgesPage(),
                ),
                _tile(
                  context,
                  Icons.explore_rounded,
                  'گذرنامه، چالش و مسیر (دمو)',
                  const EngagementHubPage(),
                ),
              ],
              _tile(
                context,
                Icons.verified_rounded,
                'اعتبار، حضور و بازخورد',
                const FeedbackCenterPage(),
              ),
              _tile(
                context,
                Icons.family_restroom_rounded,
                'فرزندان و افراد تحت سرپرستی',
                const DependentsPage(),
              ),
              _tile(
                context,
                Icons.hub_rounded,
                'اکوسیستم پاتوق',
                const EcosystemHubPage(),
              ),
              _tile(
                context,
                Icons.sports_esports_rounded,
                'بازی‌های پاتوق',
                const GamePage(),
              ),
              _tile(
                context,
                Icons.notifications_active_rounded,
                'اعلان‌ها',
                const NotificationsPage(),
              ),
              _tile(
                context,
                Icons.chat_bubble_rounded,
                'پیام‌ها و گفت‌وگوها',
                const ChatPage(),
              ),
              _tile(
                context,
                Icons.verified_user_outlined,
                'حریم خصوصی',
                const PrivacyPage(),
              ),
              if (!AppConfig.useSupabase)
                _tile(
                  context,
                  Icons.dashboard_customize_rounded,
                  'داشبورد میزبان (دمو)',
                  const HostDashboardPage(),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => appState.logout(),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('خروج از حساب'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFF9B9B),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String title, Widget page) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(18),
        child: ListTile(
          onTap: () {
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
          },
          leading: Icon(icon, color: PatoghTheme.orange),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          trailing: const Icon(Icons.chevron_left_rounded),
        ),
      ),
    );
  }
}
