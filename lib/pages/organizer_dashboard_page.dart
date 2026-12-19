import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/campaigns_page.dart';
import 'package:patogh/pages/conference_center_page.dart';
import 'package:patogh/pages/membership_clubs_page.dart';
import 'package:patogh/pages/create_event_page.dart';
import 'package:patogh/pages/venue_booking_requests_page.dart';
import 'package:patogh/pages/enterprise_page.dart';
import 'package:patogh/pages/professional_public_profile_page.dart';
import 'package:patogh/pages/professional_profile_edit_page.dart';
import 'package:patogh/pages/pricing_management_page.dart';
import 'package:patogh/pages/reputation_page.dart';
import 'package:patogh/pages/role_reputation_dashboard_page.dart';
import 'package:patogh/pages/sponsorship_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/role_operations_panel.dart';
import 'package:patogh/widgets/role_header_card.dart';
import 'package:patogh/models/user_role.dart';

class OrganizerDashboardPage extends StatelessWidget {
  const OrganizerDashboardPage({super.key});
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          RoleHeaderCard(
            role: UserRole.organizer,
            title: 'پنل برگزارکننده',
            subtitle: 'ساخت و ارائه رویدادها در دسته‌بندی‌های پاتوق',
            icon: Icons.campaign_rounded,
            trailing: IconButton.filledTonal(
              tooltip: 'ساخت رویداد جدید',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CreateEventPage()),
              ),
              icon: const Icon(Icons.add_rounded),
            ),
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
                  role: 'organizer',
                ),
              ));
            },
            icon: const Icon(Icons.public_rounded),
            label: const Text('مشاهده پروفایل عمومی مجموعه'),
          ),
          if (AppConfig.useSupabase) ...[
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const ProfessionalProfileEditPage(role: 'organizer'),
              )),
              icon: const Icon(Icons.edit_rounded),
              label: const Text('ویرایش پروفایل حرفه‌ای برگزارکننده'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const RoleReputationDashboardPage(role: 'organizer'),
              )),
              icon: const Icon(Icons.workspace_premium_rounded),
              label: const Text('اعتبار حرفه‌ای و بازخورد برگزارکننده'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PricingManagementPage(role: 'organizer'))),
              icon: const Icon(Icons.price_change_rounded),
              label: const Text('تعرفه خدمات، قیمت رویداد و تخفیف‌ها'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const VenueBookingRequestsPage(incoming: false),
              )),
              icon: const Icon(Icons.location_searching_rounded),
              label: const Text('درخواست‌های مکان و پاسخ میزبان‌ها'),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 18),
          const RoleOperationsPanel(
            role: 'organizer',
            heading: 'عملیات و رویدادهای تحت مسئولیت',
          ),
          const SizedBox(height: 18),
          const Text(
            'ابزارهای برگزارکننده',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          if (!AppConfig.useSupabase)
            _Tool(
              title: 'اعتبار و بازخورد برگزارکننده',
              icon: Icons.verified_rounded,
              page: const ReputationPage(reputationId: 'org-novin'),
            ),
          if (!AppConfig.useSupabase || AppConfig.batch3ServicesEnabled) ...[
            _Tool(
              title: 'مدیریت باشگاه‌ها',
              icon: Icons.workspace_premium_rounded,
              page: const MembershipClubsPage(),
            ),
            _Tool(
              title: 'مدیریت همایش و کنفرانس',
              icon: Icons.co_present_rounded,
              page: const ConferenceCenterPage(),
            ),
            _Tool(
              title: 'بازار سازمانی B2B / B2E',
              icon: Icons.apartment_rounded,
              page: const EnterprisePage(),
            ),
            _Tool(
              title: 'اسپانسرینگ رویداد',
              icon: Icons.volunteer_activism_rounded,
              page: const SponsorshipPage(),
            ),
          ],
          if (!AppConfig.useSupabase)
            _Tool(
              title: 'جشنواره و کد تخفیف',
              icon: Icons.discount_rounded,
              page: const CampaignsPage(),
            ),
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

