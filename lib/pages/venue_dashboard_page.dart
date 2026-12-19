import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/professional_public_profile_page.dart';
import 'package:patogh/pages/pricing_management_page.dart';
import 'package:patogh/pages/reputation_page.dart';
import 'package:patogh/pages/sponsorship_page.dart';
import 'package:patogh/pages/enterprise_page.dart';
import 'package:patogh/pages/create_event_page.dart';
import 'package:patogh/pages/venue_menu_page.dart';
import 'package:patogh/pages/conference_center_page.dart';
import 'package:patogh/pages/membership_clubs_page.dart';
import 'package:patogh/pages/venue_types_page.dart';
import 'package:patogh/pages/venue_reputation_page.dart';
import 'package:patogh/pages/role_reputation_dashboard_page.dart';
import 'package:patogh/pages/venue_profile_edit_page.dart';
import 'package:patogh/pages/venue_locations_page.dart';
import 'package:patogh/pages/venue_booking_requests_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/role_operations_panel.dart';
import 'package:patogh/widgets/role_header_card.dart';
import 'package:patogh/models/user_role.dart';

class VenueDashboardPage extends StatelessWidget {
  const VenueDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const RoleHeaderCard(
            role: UserRole.venue,
            title: 'پنل کسب‌وکار میزبان',
            subtitle: 'مدیریت فضای میزبانی، درخواست‌ها و عملکرد رویدادها',
            icon: Icons.storefront_rounded,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CreateEventPage()),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('ساخت رویداد جدید'),
          ),
          if (AppConfig.useSupabase) ...[
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const RoleReputationDashboardPage(role: 'venue'),
              )),
              icon: const Icon(Icons.workspace_premium_rounded),
              label: const Text('اعتبار حرفه‌ای و بازخورد میزبان'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PricingManagementPage(role: 'venue'))),
              icon: const Icon(Icons.price_change_rounded),
              label: const Text('تعرفه اجاره فضا و قیمت خدمات'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VenueLocationsPage()),
              ),
              icon: const Icon(Icons.location_city_rounded),
              label: const Text('مدیریت کسب‌وکارها، مکان‌ها و سالن‌ها'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VenueProfileEditPage()),
              ),
              icon: const Icon(Icons.manage_accounts_rounded),
              label: const Text('ویرایش پروفایل پایه میزبان'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VenueBookingRequestsPage(incoming: true)),
              ),
              icon: const Icon(Icons.inbox_rounded),
              label: const Text('درخواست‌های میزبانی از برگزارکنندگان'),
            ),
          ],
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
                  role: 'venue',
                ),
              ));
            },
            icon: const Icon(Icons.public_rounded),
            label: const Text('مشاهده پروفایل عمومی و گالری مکان'),
          ),
          const SizedBox(height: 18),
          const RoleOperationsPanel(
            role: 'venue',
            heading: 'عملیات و رویدادهای تحت مسئولیت',
          ),
          const SizedBox(height: 12),
          const Text(
            'ابزارهای میزبان',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          if (!AppConfig.useSupabase) ...[
            _Tool(
              title: 'مدیریت منو و پیش‌سفارش (نمایشی)',
              icon: Icons.restaurant_menu_rounded,
              page: const VenueMenuPage(),
            ),
            _Tool(
              title: 'اعتبار و بازخورد (داده نمایشی)',
              icon: Icons.verified_rounded,
              page: const ReputationPage(reputationId: 'venue-roshan'),
            ),
            _Tool(
              title: 'انواع فضا و میزبان',
              icon: Icons.storefront_rounded,
              page: const VenueTypesPage(),
            ),
          ] else ...[
            _Tool(
              title: 'مدیریت منو و پیش‌سفارش سروری',
              icon: Icons.restaurant_menu_rounded,
              page: const VenueMenuPage(),
            ),
            _Tool(
              title: 'اعتبار و بازخورد تأییدشده',
              icon: Icons.verified_rounded,
              page: const VenueReputationPage(),
            ),
            _Tool(
              title: 'کاتالوگ انواع فضا و میزبان',
              icon: Icons.storefront_rounded,
              page: const VenueTypesPage(),
            ),
          ],
          if (!AppConfig.useSupabase || AppConfig.batch3ServicesEnabled) ...[
            _Tool(
              title: 'پذیرایی سازمانی B2B / B2E',
              icon: Icons.apartment_rounded,
              page: const EnterprisePage(),
            ),
            _Tool(
              title: 'رویدادهای اسپانسری',
              icon: Icons.volunteer_activism_rounded,
              page: const SponsorshipPage(),
            ),
            _Tool(
              title: 'مدیریت همایش و کنفرانس',
              icon: Icons.co_present_rounded,
              page: const ConferenceCenterPage(),
            ),
            _Tool(
              title: 'مدیریت باشگاه‌ها',
              icon: Icons.workspace_premium_rounded,
              page: const MembershipClubsPage(),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget page;

  const _Tool({required this.title, required this.icon, required this.page});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => page)),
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

