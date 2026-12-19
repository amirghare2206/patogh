import 'dart:async';

import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/admin/admin_approvals_page.dart';
import 'package:patogh/pages/admin/admin_banner_campaign_page.dart';
import 'package:patogh/pages/admin/admin_entities_page.dart';
import 'package:patogh/pages/admin/admin_events_page.dart';
import 'package:patogh/pages/admin/admin_enterprise_operations_page.dart';
import 'package:patogh/pages/admin/admin_finance_page.dart';
import 'package:patogh/pages/admin/admin_golrizon_page.dart';
import 'package:patogh/pages/admin/admin_moderation_page.dart';
import 'package:patogh/pages/admin/admin_pricing_intelligence_page.dart';
import 'package:patogh/pages/admin/admin_role_review_moderation_page.dart';
import 'package:patogh/pages/admin/admin_users_page.dart';
import 'package:patogh/pages/admin/time_engine_admin_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/role_operations_panel.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  late Future<Map<String, dynamic>> _bundle;
  bool _refreshing = false;
  bool _featureFlagBusy = false;
  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    _bundle = _loadBundle();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _silentReload());
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _silentReload() async {
    if (!mounted || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      final fresh = await _loadBundle();
      if (mounted) setState(() => _bundle = Future<Map<String, dynamic>>.value(fresh));
    } catch (_) {
      // Preserve the last successful snapshot; the next cycle or manual refresh retries.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<Map<String, dynamic>> _loadBundle() async {
    final results = await Future.wait<dynamic>([
      PlatformServices.fetchAdminCommandCenterV22(),
      PlatformServices.fetchAdminWorkQueueV21(limit: 40),
      PlatformServices.fetchAdminAuditTrailV21(limit: 40),
      PlatformServices.fetchAdminSystemHealthV22(),
      PlatformServices.fetchAdminEnterpriseOperationsV23(limit: 30),
    ]);
    return {
      'overview': Map<String, dynamic>.from(results[0] as Map),
      'queue': List<Map<String, dynamic>>.from(results[1] as List),
      'audit': List<Map<String, dynamic>>.from(results[2] as List),
      'health': Map<String, dynamic>.from(results[3] as Map),
      'enterprise': Map<String, dynamic>.from(results[4] as Map),
    };
  }

  Future<void> _reload() async {
    setState(() {
      _refreshing = true;
      _bundle = _loadBundle();
    });
    try {
      await _bundle;
    } catch (_) {
      // The FutureBuilder renders the server error without replacing it with demo data.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<Map<String, dynamic>>(
        future: _bundle,
        builder: (context, snapshot) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1000;
              return RefreshIndicator(
                onRefresh: _reload,
                child: ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? 28 : 16,
                    vertical: 18,
                  ),
                  children: [
                    _header(snapshot.connectionState == ConnectionState.waiting || _refreshing),
                    const SizedBox(height: 18),
                    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (snapshot.hasError)
                      _errorPanel(_localizeError('${snapshot.error}'))
                    else if (snapshot.hasData) ...[
                      _commandHero(snapshot.data!['overview'] as Map<String, dynamic>),
                      const SizedBox(height: 16),
                      const RoleOperationsPanel(role: 'admin', heading: 'عملیات سراسری رویدادها'),
                      const SizedBox(height: 18),
                      _metrics(snapshot.data!['overview'] as Map<String, dynamic>, wide),
                      const SizedBox(height: 18),
                      _enterpriseSummaryPanel(
                        context,
                        snapshot.data!['enterprise'] as Map<String, dynamic>,
                        wide,
                      ),
                      const SizedBox(height: 22),
                      _sectionTitle('صف فرماندهی و موارد نیازمند اقدام',
                          subtitle: 'موارد قدیمی‌تر در اولویت نمایش قرار می‌گیرند. تصمیم‌ها در ماژول تخصصی ثبت می‌شوند.'),
                      const SizedBox(height: 10),
                      _queuePanel(context, snapshot.data!['queue'] as List<Map<String, dynamic>>),
                      const SizedBox(height: 22),
                      _sectionTitle('نقشه سرویس‌ها و ابزار مدیریت'),
                      const SizedBox(height: 10),
                      _managementGrid(context, wide),
                      const SizedBox(height: 22),
                      _sectionTitle('آخرین سوابق مدیریتی',
                          subtitle: 'ترکیبی از سوابق حسابرسی عمومی، عملیات رویداد و تاریخچه رسیدگی بازخوردها.'),
                      const SizedBox(height: 10),
                      _auditPanel(snapshot.data!['audit'] as List<Map<String, dynamic>>),
                      const SizedBox(height: 22),
                      _featureFlagPanel(snapshot.data!['overview'] as Map<String, dynamic>),
                      const SizedBox(height: 22),
                      _systemHealthPanel(snapshot.data!['health'] as Map<String, dynamic>),
                      const SizedBox(height: 28),
                      _footer(snapshot.data!['overview'] as Map<String, dynamic>),
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _header(bool busy) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('مرکز فرماندهی پاتوق',
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                SizedBox(height: 5),
                Text('نظارت یکپارچه بر نقش‌ها، سرویس‌ها، تأییدها و زیرساخت · تازه‌سازی خودکار هر ۶۰ ثانیه',
                    style: TextStyle(color: Colors.white60, height: 1.5)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'به‌روزرسانی داده‌های سرور',
            onPressed: busy ? null : _reload,
            icon: busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      );

  Widget _commandHero(Map<String, dynamic> data) {
    final approvals = _map(data['approvals']);
    final infrastructure = _map(data['infrastructure']);
    final finance = _map(data['finance']);
    final urgent = _number(approvals['role_requests']) +
        _number(approvals['event_reviews']) +
        _number(approvals['venue_booking_requests']) +
        _number(approvals['role_review_flags']) +
        _number(approvals['role_review_appeals']) +
          _number(data['community'] is Map ? _map(data['community'])['open_reports'] : 0);
    final pushFailed = _number(infrastructure['push_failed']);
    final paymentFailed = _number(finance['failed_intents_24h']);
    final warnings = pushFailed + paymentFailed;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [PatoghTheme.surface3, PatoghTheme.surface, PatoghTheme.background],
        ),
        border: Border.all(color: Colors.white.withOpacity(.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.admin_panel_settings_rounded, color: PatoghTheme.orange, size: 28),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('وضعیت عملیاتی اکوسیستم',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              ),
              _statusPill(warnings == 0 ? 'بدون هشدار ثبت‌شده' : '${_faNumber(warnings)} هشدار عملیاتی',
                  warnings == 0 ? Colors.green : Colors.orange),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 22,
            runSpacing: 12,
            children: [
              _heroNumber('موارد در صف اقدام', urgent, Icons.pending_actions_rounded),
              _heroNumber('خطاهای اعلان فوری', pushFailed, Icons.notifications_off_rounded),
              _heroNumber('پرداخت ناموفق در ۲۴ ساعت', paymentFailed, Icons.payment_rounded),
              _heroNumber('سوابق حسابرسی در ۲۴ ساعت', _number(infrastructure['audit_events_24h']), Icons.history_rounded),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroNumber(String label, int value, IconData icon) => SizedBox(
        width: 190,
        child: Row(
          children: [
            Icon(icon, color: Colors.white54, size: 20),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_faNumber(value), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _metrics(Map<String, dynamic> data, bool wide) {
    final users = _map(data['users']);
    final approvals = _map(data['approvals']);
    final events = _map(data['events']);
    final community = _map(data['community']);
    final finance = _map(data['finance']);
    final infra = _map(data['infrastructure']);
    final ecosystem = _map(data['ecosystem']);
    final cards = <_MetricData>[
      _MetricData('کل کاربران', users['total'], Icons.people_alt_rounded),
      _MetricData('شرکت‌کنندگان فعال', users['active_participant_roles'], Icons.person_rounded),
      _MetricData('برگزارکنندگان فعال', users['active_organizer_roles'], Icons.campaign_rounded),
      _MetricData('میزبانان فعال', users['active_venue_roles'], Icons.storefront_rounded),
      _MetricData('هماهنگ‌کننده / لیدر فعال', users['active_coordinator_roles'], Icons.badge_rounded),
      _MetricData('نقش‌های معلق/غیرفعال', users['suspended_roles'], Icons.person_off_rounded),
      _MetricData('درخواست نقش', approvals['role_requests'], Icons.fact_check_rounded),
      _MetricData('تأیید رویداد', approvals['event_reviews'], Icons.event_available_rounded),
      _MetricData('درخواست مکان', approvals['venue_booking_requests'], Icons.store_mall_directory_rounded),
      _MetricData('گزارش تخلف باز', community['open_reports'], Icons.gavel_rounded),
      _MetricData('پرچم بازخورد حرفه‌ای', approvals['role_review_flags'], Icons.flag_rounded),
      _MetricData('اعتراض بازخورد', approvals['role_review_appeals'], Icons.rate_review_rounded),
      _MetricData('رویداد منتشرشده', events['published'], Icons.event_rounded),
      _MetricData('رزرو فعال', events['active_reservations'], Icons.event_seat_rounded),
      _MetricData('لیست انتظار', events['waitlist'], Icons.hourglass_bottom_rounded),
      _MetricData('همایش فعال', events['active_conferences'], Icons.co_present_rounded),
      _MetricData('ثبت‌نام همایش', events['conference_registrations'], Icons.confirmation_number_rounded),
      _MetricData('پست‌های اجتماعی', community['posts'], Icons.article_rounded),
      _MetricData('استوری فعال', community['stories'], Icons.auto_stories_rounded),
      _MetricData('گروه و کانال', community['communities'], Icons.forum_rounded),
      _MetricData('اعضای اجتماع', community['memberships'], Icons.groups_2_rounded),
      _MetricData('پرداخت در انتظار', finance['pending_intents'], Icons.hourglass_top_rounded),
      _MetricData('پرداخت موفق امروز', finance['paid_intents_today'], Icons.verified_rounded),
      _MetricData('پرداخت ناموفق ۲۴ ساعت', finance['failed_intents_24h'], Icons.error_outline_rounded),
      _MetricData('آیتم‌های دفترکل', finance['ledger_entries'], Icons.account_balance_wallet_rounded),
      _MetricData('اعلان فوری در صف', infra['push_pending'], Icons.notifications_active_rounded),
      _MetricData('اعلان فوری در حال پردازش', infra['push_processing'], Icons.sync_rounded),
      _MetricData('اعلان فوری ناموفق', infra['push_failed'], Icons.notification_important_rounded),
      _MetricData('اعلان فوری ارسال‌شده در ۲۴ ساعت', infra['push_sent_24h'], Icons.notifications_active_rounded),
      _MetricData('باشگاه فعال', ecosystem['active_clubs'], Icons.card_membership_rounded),
      _MetricData('عضویت باشگاه فعال', ecosystem['active_memberships'], Icons.group_rounded),
      _MetricData('عضویت باشگاه در انتظار', ecosystem['pending_memberships'], Icons.pending_rounded),
      _MetricData('یادمان در انتظار تأیید', ecosystem['pending_memorial_reviews'], Icons.local_florist_rounded),
      _MetricData('منابع تقویم فعال', ecosystem['enabled_calendar_sources'], Icons.calendar_month_rounded),
      _MetricData('یادآور ناموفق', ecosystem['failed_calendar_reminders'], Icons.alarm_off_rounded),
      _MetricData('مصرف دستیار امروز', ecosystem['assistant_requests_today'], Icons.auto_awesome_rounded),
      _MetricData('اتاق بازی باز', ecosystem['open_game_rooms'], Icons.sports_esports_rounded),
      _MetricData('سورپرایزهای در جریان', ecosystem['active_surprises'], Icons.card_giftcard_rounded),
      _MetricData('گل‌ریزون در انتظار تأیید', ecosystem['pending_golrizon_campaigns'], Icons.volunteer_activism_rounded),
      _MetricData('تسویه گل‌ریزون در انتظار', ecosystem['requested_golrizon_settlements'], Icons.price_check_rounded),
      _MetricData('مشارکت پرداخت‌نشده', ecosystem['pending_golrizon_contributions'], Icons.payments_rounded),
      _MetricData('سازمان تأییدشده', ecosystem['verified_organizations'], Icons.apartment_rounded),
      _MetricData('درخواست سازمانی باز', ecosystem['open_corporate_requests'], Icons.business_center_rounded),
      _MetricData('فاکتور سازمانی صادرشده', ecosystem['issued_organization_invoices'], Icons.receipt_long_rounded),
      _MetricData('حمایت فعال', ecosystem['active_sponsorships'], Icons.handshake_rounded),
      _MetricData('دعوت اسپانسری ارسال‌شده', ecosystem['pending_sponsored_invitations'], Icons.mail_outline_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('شاخص‌های زنده سرویس‌ها'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: cards.map((card) => SizedBox(
            width: wide ? 190 : 155,
            child: _metricCard(card),
          )).toList(),
        ),
      ],
    );
  }

  Widget _metricCard(_MetricData item) => Container(
        constraints: const BoxConstraints(minHeight: 105),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(.045)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(item.icon, color: PatoghTheme.orange, size: 20),
            const Spacer(),
            Text(_display(item.value),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            Text(item.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 10, height: 1.4)),
          ],
        ),
      );

  Widget _queuePanel(BuildContext context, List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return _emptyPanel('در حال حاضر مورد بازی در صف بررسی وجود ندارد.');
    return _panel(
      Column(
        children: rows.take(16).map((row) {
          final kind = '${row['kind'] ?? ''}';
          return ListTile(
            dense: true,
            onTap: () => _openQueueItem(context, kind, '${row['item_id'] ?? ''}'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            leading: CircleAvatar(
              backgroundColor: PatoghTheme.orange.withOpacity(.13),
              child: Icon(_queueIcon(kind), color: PatoghTheme.orange, size: 19),
            ),
            title: Text(_localizeText('${row['title'] ?? 'مورد بدون عنوان'}'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            subtitle: Text('${_localizeText('${row['subtitle'] ?? ''}')} · ${_statusLabel('${row['status'] ?? ''}')}',
                style: const TextStyle(color: Colors.white60, fontSize: 11)),
            trailing: Text(_dateLabel(row['created_at']),
                style: const TextStyle(color: Colors.white38, fontSize: 10)),
          );
        }).toList(),
      ),
    );
  }

  Widget _enterpriseSummaryPanel(
    BuildContext context,
    Map<String, dynamic> data,
    bool wide,
  ) {
    final summary = _map(data['summary']);
    final items = <_MetricData>[
      _MetricData('سازمان‌های احرازنشده', summary['organizations_unverified'], Icons.apartment_rounded),
      _MetricData('درخواست‌های سازمانی باز', summary['corporate_requests_open'], Icons.business_center_rounded),
      _MetricData('حامیان احرازنشده', summary['sponsors_unverified'], Icons.handshake_rounded),
      _MetricData('حمایت‌های فعال', summary['active_sponsorships'], Icons.volunteer_activism_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('عملیات سازمانی و اسپانسری',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const AdminEnterpriseOperationsPage(),
                ),
              ),
              child: const Text('ورود به مرکز عملیات'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 9,
          runSpacing: 9,
          children: items
              .map((item) => SizedBox(
                    width: wide ? 190 : 155,
                    child: _metricCard(item),
                  ))
              .toList(),
        ),
      ],
    );
  }

  Widget _managementGrid(BuildContext context, bool wide) {
    final destinations = <_AdminDestination>[
      _AdminDestination('درخواست‌های احراز نقش', Icons.verified_user_rounded, const AdminApprovalsPage()),
      _AdminDestination('کاربران و نقش‌ها', Icons.people_rounded, const AdminUsersPage()),
      _AdminDestination('کسب‌وکارها و عوامل حرفه‌ای', Icons.business_center_rounded, const AdminEntitiesPage()),
      _AdminDestination('عملیات سازمان‌ها و اسپانسرها', Icons.apartment_rounded, const AdminEnterpriseOperationsPage()),
      _AdminDestination('رویدادها و تأیید انتشار', Icons.event_note_rounded, const AdminEventsPage()),
      _AdminDestination('پوسترها و کمپین‌های صفحه اصلی', Icons.view_carousel_rounded, const AdminBannerCampaignPage()),
      _AdminDestination('نظارت اجتماعی و گزارش‌ها', Icons.gavel_rounded, const AdminModerationPage()),
      _AdminDestination('اعتراض‌ها و گزارش اعتبار حرفه‌ای', Icons.rate_review_rounded, const AdminRoleReviewModerationPage()),
      _AdminDestination('تقویم، مناسبت و مموریال', Icons.calendar_month_rounded, const TimeEngineAdminPage()),
      _AdminDestination('مالی و وضعیت پرداخت', Icons.account_balance_wallet_rounded, const AdminFinancePage()),
      if (AppConfig.useSupabase)
        _AdminDestination('هوشمندی قیمت‌گذاری', Icons.query_stats_rounded, const AdminPricingIntelligencePage()),
      if (AppConfig.isStaging)
        _AdminDestination('بازبینی تسویه‌های گل‌ریزون (محیط آزمایشی)', Icons.volunteer_activism_rounded, const AdminGolrizonPage()),
    ];
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: destinations.map((item) => SizedBox(
        width: wide ? 260 : 155,
        child: Material(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => item.page)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(item.icon, color: PatoghTheme.orange),
                  const SizedBox(width: 10),
                  Expanded(child: Text(item.title,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                  const Icon(Icons.chevron_left_rounded, color: Colors.white38),
                ],
              ),
            ),
          ),
        ),
      )).toList(),
    );
  }

  Widget _auditPanel(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return _emptyPanel('هنوز سابقه‌ای برای نمایش در منابع متصل ثبت نشده است.');
    return _panel(
      Column(
        children: rows.take(20).map((row) {
          final payload = _map(row['payload']);
          final detail = payload.entries.take(2).map((e) => '${_auditFieldLabel(e.key)}: ${_localizeText('${e.value}')}').join(' · ');
          return ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            leading: const Icon(Icons.history_rounded, color: Colors.white54),
            title: Text('${_actionLabel('${row['action'] ?? ''}')} · ${_entityLabel('${row['entity_type'] ?? ''}')}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            subtitle: Text(
              '${row['actor_name'] ?? 'کاربر سیستمی'} · شناسه: ${row['entity_id'] ?? ''}${detail.isEmpty ? '' : ' · $detail'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 10),
            ),
            trailing: Text(_dateLabel(row['created_at']),
                style: const TextStyle(color: Colors.white38, fontSize: 10)),
          );
        }).toList(),
      ),
    );
  }

  Widget _featureFlagPanel(Map<String, dynamic> data) {
    final flags = (data['feature_flags'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('تنظیمات قابلیت‌های سراسری',
            subtitle: 'تغییر هر قابلیت با تأیید مدیر و ثبت دلیل در سوابق حسابرسی انجام می‌شود. کلیدهای انتشار نسخه و اسرار محیط از این بخش قابل تغییر نیستند.'),
        const SizedBox(height: 10),
        if (flags.isEmpty)
          _emptyPanel('هیچ تنظیم قابلیت فعالی در پایگاه داده ثبت نشده است.')
        else
          _panel(Column(
            children: flags.map((flag) {
              final key = '${flag['feature_key'] ?? ''}';
              final enabled = flag['enabled'] == true;
              final manageable = key == 'batch4' && AppConfig.isStaging;
              return SwitchListTile.adaptive(
                value: enabled,
                onChanged: !manageable || _featureFlagBusy
                    ? null
                    : (value) => _changeFeatureFlag(key, value),
                secondary: Icon(
                  enabled ? Icons.toggle_on_rounded : Icons.toggle_off_rounded,
                  color: enabled ? const Color(0xFFAEDCC0) : Colors.white38,
                  size: 30,
                ),
                title: Text(_featureFlagLabel(key),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(
                  '${manageable ? 'قابل مدیریت در محیط آزمایشی' : key == 'batch4' ? 'تغییر فقط در محیط آزمایشی مجاز است' : 'فقط نمایشی؛ تغییر از مسیر انتشار کنترل می‌شود'} · آخرین تغییر: ${_dateLabel(flag['updated_at'])}',
                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                ),
                activeColor: PatoghTheme.orange,
              );
            }).toList(),
          )),
        if (_featureFlagBusy)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }

  Future<void> _changeFeatureFlag(String key, bool enabled) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(enabled ? 'فعال‌سازی ${_featureFlagLabel(key)}' : 'غیرفعال‌سازی ${_featureFlagLabel(key)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('این تغییر روی سرویس‌های وابسته اثر می‌گذارد. دلیل تصمیم را ثبت کن؛ این متن در سوابق حسابرسی نگهداری می‌شود.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'دلیل تغییر (حداقل ۱۰ نویسه)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().length < 10) return;
              Navigator.pop(dialogContext, controller.text.trim());
            },
            child: const Text('تأیید و ثبت'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || !mounted) return;
    setState(() => _featureFlagBusy = true);
    try {
      final result = await PlatformServices.setAdminFeatureFlagV22(
        featureKey: key,
        enabled: enabled,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result['changed'] == true
            ? 'تنظیم قابلیت با موفقیت تغییر کرد و در سوابق ثبت شد.'
            : 'وضعیت قابلیت از قبل همین مقدار بود؛ تغییری انجام نشد.'),
      ));
      await _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تغییر تنظیم قابلیت انجام نشد: ${_localizeError('$error')}')),
        );
      }
    } finally {
      if (mounted) setState(() => _featureFlagBusy = false);
    }
  }

  Widget _systemHealthPanel(Map<String, dynamic> health) {
    final dependencies = (health['schema_dependencies'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final realtime = _map(health['realtime']);
    final push = _map(health['push_queue']);
    final external = _map(health['external_runtime']);
    final deploymentEnvironment = health['deployment_environment']?.toString() ?? 'unknown';
    final missing = _number(health['missing_dependency_count']);
    final realtimeExpected = _number(realtime['expected_tables']);
    final realtimeEnabled = _number(realtime['enabled_tables']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('سلامت زیرساخت و اتصال سرویس‌ها',
            subtitle: 'این گزارش فقط مواردی را سبز اعلام می‌کند که از دیتابیس قابل مشاهده و سنجش باشند.'),
        const SizedBox(height: 10),
        _panel(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              dense: true,
              leading: Icon(deploymentEnvironment == 'staging' ? Icons.science_rounded : Icons.lock_rounded,
                  color: deploymentEnvironment == 'staging' ? const Color(0xFFEEDCA6) : const Color(0xFFAEDCC0)),
              title: const Text('محیط استقرار دیتابیس', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(deploymentEnvironment == 'staging' ? 'محیط آزمایشی؛ عملیات آزمایشی مجاز است.' : deploymentEnvironment == 'production' ? 'محیط اصلی؛ تغییر آزمایشی قابلیت‌ها مسدود است.' : 'محیط استقرار مشخص نشده است.'),
              trailing: _statusPill(deploymentEnvironment == 'staging' ? 'آزمایشی' : deploymentEnvironment == 'production' ? 'اصلی' : 'نامشخص', deploymentEnvironment == 'production' ? Colors.green : Colors.orange),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              dense: true,
              leading: Icon(missing == 0 ? Icons.check_circle_rounded : Icons.error_rounded,
                  color: missing == 0 ? const Color(0xFFAEDCC0) : const Color(0xFFEABBCB)),
              title: const Text('وابستگی‌های اصلی پایگاه داده', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(missing == 0 ? 'تمام جدول‌های مورد انتظار در دسترس‌اند.' : '${_faNumber(missing)} وابستگی پیدا نشد.'),
              trailing: Text('${_faNumber(dependencies.where((e) => e['available'] == true).length)}/${_faNumber(dependencies.length)}',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              dense: true,
              leading: Icon(realtimeEnabled == realtimeExpected ? Icons.sync_rounded : Icons.sync_problem_rounded,
                  color: realtimeEnabled == realtimeExpected ? const Color(0xFFAEDCC0) : const Color(0xFFEEDCA6)),
              title: const Text('پوشش انتشار بلادرنگ', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('جدول‌های فعال در انتشار بلادرنگ از ${_faNumber(realtimeExpected)} جدول مورد انتظار'),
              trailing: Text('${_faNumber(realtimeEnabled)}/${_faNumber(realtimeExpected)}', style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              dense: true,
              leading: Icon(_number(push['failed']) == 0 ? Icons.notifications_active_rounded : Icons.notification_important_rounded,
                  color: _number(push['failed']) == 0 ? const Color(0xFFAEDCC0) : const Color(0xFFEEDCA6)),
              title: const Text('صف اعلان فوری', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('در انتظار: ${_faNumber(push['pending'])} · در حال پردازش: ${_faNumber(push['processing'])} · ناموفق: ${_faNumber(push['failed'])}'),
              trailing: const Icon(Icons.info_outline_rounded, color: Colors.white38),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              dense: true,
              leading: const Icon(Icons.cloud_off_rounded, color: const Color(0xFFEEDCA6)),
              title: const Text('سلامت سرویس‌های بیرونی', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${external['message'] ?? 'برای تأیید سلامت سرویس بیرونی، پایش مستقل لازم است.'}'),
              trailing: const Text('قابل سنجش نیست', style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10)),
            ),
            if (dependencies.isNotEmpty) ...[
              const Divider(height: 1, color: Colors.white12),
              ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('جزئیات وابستگی‌ها', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                children: dependencies.map((item) => ListTile(
                  dense: true,
                  title: Text('${item['label'] ?? item['table_name']}', style: const TextStyle(fontSize: 11)),
                  trailing: Icon(item['available'] == true ? Icons.check_circle : Icons.cancel,
                      color: item['available'] == true ? const Color(0xFFAEDCC0) : const Color(0xFFEABBCB), size: 18),
                )).toList(),
              ),
            ],
          ],
        )),
        const SizedBox(height: 5),
        Text('زمان بررسی: ${_dateLabel(health['checked_at'])}',
            style: const TextStyle(color: Colors.white38, fontSize: 10)),
      ],
    );
  }

  Widget _footer(Map<String, dynamic> data) => Text(
        'آخرین دریافت از سرور: ${_dateLabel(data['generated_at'])} · داده‌ها با مجوز نقش فعال مدیر سامانه دریافت شده‌اند.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white38, fontSize: 10, height: 1.6),
      );

  Widget _sectionTitle(String title, {String? subtitle}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 11, height: 1.5)),
          ],
        ],
      );

  Widget _panel(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withOpacity(.04)),
        ),
        child: child,
      );

  Widget _emptyPanel(String message) => _panel(
        Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              const Icon(Icons.check_circle_outline_rounded, color: Colors.white38),
              const SizedBox(width: 10),
              Expanded(child: Text(message, style: const TextStyle(color: Colors.white60, fontSize: 12))),
            ],
          ),
        ),
      );

  Widget _errorPanel(String error) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFEABBCB).withOpacity(.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('داده‌های مرکز فرماندهی دریافت نشد',
                style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 7),
            const Text('هیچ عدد نمونه یا داده جایگزین نمایش داده نمی‌شود. دسترسی مدیر سامانه، اتصال محیط آزمایشی و اجرای مهاجرت‌های نسخه ۲۱ و ۲۲ را بررسی کن.',
                style: TextStyle(color: Colors.white60, height: 1.6, fontSize: 12)),
            const SizedBox(height: 6),
            Text(error, maxLines: 3, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: const Color(0xFFEABBCB), fontSize: 10)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _reload, child: const Text('تلاش دوباره')),
            ),
          ],
        ),
      );

  Widget _statusPill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: color.withOpacity(.13),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: color.withOpacity(.35)),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800)),
      );

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  int _number(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  String _display(dynamic value) => value == null ? '—' : _faDigits(_number(value).toString());

  String _dateLabel(dynamic value) {
    if (value == null) return '—';
    final date = DateTime.tryParse('$value');
    if (date == null) return _faDigits('$value');
    final local = date.toUtc().add(const Duration(hours: 3, minutes: 30));
    final jalali = _toJalali(local.year, local.month, local.day);
    return _faDigits('${jalali.$1}/${jalali.$2.toString().padLeft(2, '0')}/${jalali.$3.toString().padLeft(2, '0')} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}');
  }

  (int, int, int) _toJalali(int gy, int gm, int gd) {
    const gDays = <int>[0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    var jy = 0;
    final gy2 = gm > 2 ? gy + 1 : gy;
    var days = 355666 + 365 * gy + (gy2 + 3) ~/ 4 - (gy2 + 99) ~/ 100 + (gy2 + 399) ~/ 400 + gd + gDays[gm - 1];
    jy = -1595 + 33 * (days ~/ 12053);
    days %= 12053;
    jy += 4 * (days ~/ 1461);
    days %= 1461;
    if (days > 365) {
      jy += (days - 1) ~/ 365;
      days = (days - 1) % 365;
    }
    final jm = days < 186 ? 1 + days ~/ 31 : 7 + (days - 186) ~/ 30;
    final jd = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
    return (jy, jm, jd);
  }

  String _faDigits(String value) => value
      .replaceAll('0', '۰').replaceAll('1', '۱').replaceAll('2', '۲')
      .replaceAll('3', '۳').replaceAll('4', '۴').replaceAll('5', '۵')
      .replaceAll('6', '۶').replaceAll('7', '۷').replaceAll('8', '۸')
      .replaceAll('9', '۹');

  String _faNumber(dynamic value) => _faDigits(_display(value));

  String _statusLabel(String status) {
    const labels = <String, String>{
      'pending': 'در انتظار بررسی', 'pending_approval': 'در انتظار تأیید', 'needs_changes': 'نیازمند اصلاح',
      'submitted': 'ارسال‌شده برای بررسی', 'open': 'باز', 'reviewing': 'در حال رسیدگی',
      'requested': 'درخواست‌شده', 'approved': 'تأییدشده', 'rejected': 'ردشده',
      'resolved': 'رسیدگی‌شده', 'dismissed': 'مختومه', 'active': 'فعال',
      'failed': 'ناموفق', 'paid': 'پرداخت‌شده', 'sent': 'ارسال‌شده',
      'processing': 'در حال پردازش', 'waitlisted': 'در فهرست انتظار', 'withdrawn': 'پس‌گرفته‌شده',
    };
    return labels[status] ?? _localizeText(status);
  }

  String _localizeText(String value) {
    const replacements = <String, String>{
      'role_review_appeal': 'اعتراض به بازخورد', 'role_review_flag': 'گزارش بازخورد حرفه‌ای',
      'golrizon_settlement': 'تسویه گل‌ریزون', 'golrizon_campaign': 'کمپین گل‌ریزون',
      'moderation_report': 'گزارش تخلف', 'venue_booking': 'درخواست رزرو مکان',
      'memorial_review': 'بررسی یادمان', 'role_request': 'درخواست نقش',
      'event_review': 'بررسی رویداد', 'participant': 'شرکت‌کننده',
      'organizer': 'برگزارکننده', 'venue': 'میزبان',
      'coordinator': 'هماهنگ‌کننده', 'admin': 'مدیر سامانه',
    };
    var result = value;
    final ordered = replacements.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in ordered) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return _faDigits(result);
  }

  String _actionLabel(String action) {
    const labels = <String, String>{
      'review_professional_role_application': 'رسیدگی به درخواست نقش',
      'review_moderation_report': 'رسیدگی به گزارش تخلف',
      'admin_feature_flag_changed': 'تغییر تنظیم قابلیت سراسری',
      'checkin_updated': 'به‌روزرسانی ثبت حضور',
      'role_review_hide': 'پنهان‌سازی بازخورد',
      'role_review_restore': 'بازگردانی بازخورد',
    };
    return labels[action] ?? _localizeText(action.replaceAll('_', ' '));
  }

  String _entityLabel(String entity) {
    const labels = <String, String>{
      'role_request': 'درخواست نقش', 'moderation_report': 'گزارش تخلف',
      'feature_flag': 'تنظیم قابلیت', 'event_operation': 'عملیات رویداد',
      'role_review': 'بازخورد حرفه‌ای',
    };
    return labels[entity] ?? _localizeText(entity.replaceAll('_', ' '));
  }

  String _auditFieldLabel(String field) {
    const labels = <String, String>{
      'previous_enabled': 'وضعیت قبلی', 'enabled': 'وضعیت جدید',
      'reason': 'دلیل', 'from_status': 'وضعیت قبلی', 'to_status': 'وضعیت جدید',
      'reviewer_note': 'یادداشت بررسی', 'review_note': 'یادداشت رسیدگی',
      'user_id': 'شناسه کاربر', 'role': 'نقش', 'reservation_id': 'شناسه رزرو',
      'checked_in': 'ثبت حضور', 'previous_checked_in': 'وضعیت حضور قبلی',
      'note': 'یادداشت',
    };
    return labels[field] ?? _localizeText(field.replaceAll('_', ' '));
  }

  String _featureFlagLabel(String key) {
    if (key == 'batch4') return 'کشف تجربه، دستیار هوشمند و بازی‌ها';
    return _localizeText(key.replaceAll('_', ' '));
  }

  String _localizeError(String error) {
    const labels = <String, String>{
      'ADMIN_REQUIRED': 'دسترسی مدیر سامانه لازم است.',
      'ADMIN_REASON_REQUIRED': 'ثبت دلیل معتبر با حداقل ۱۰ نویسه الزامی است.',
      'FEATURE_FLAG_NOT_FOUND': 'تنظیم قابلیت موردنظر پیدا نشد.',
      'FEATURE_FLAG_NOT_MANAGED_BY_ADMIN_PANEL': 'این قابلیت از پنل مدیریت قابل تغییر نیست.',
      'FEATURE_FLAG_STATE_REQUIRED': 'وضعیت جدید قابلیت مشخص نشده است.',
      'STAGING_ONLY': 'تغییر این قابلیت فقط در محیط آزمایشی مجاز است.',
      'AUTH_REQUIRED': 'برای ادامه باید وارد حساب کاربری شوید.',
      'permission denied': 'دسترسی لازم برای این عملیات وجود ندارد.',
      'network': 'ارتباط با سرور برقرار نشد؛ اتصال شبکه را بررسی کنید.',
    };
    var result = error;
    final ordered = labels.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in ordered) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return _faDigits(result);
  }

  void _openQueueItem(BuildContext context, String kind, String itemId) {
    Widget? page;
    switch (kind) {
      case 'role_request':
        page = const AdminApprovalsPage();
        break;
      case 'event_review':
        page = const AdminEventsPage();
        break;
      case 'moderation_report':
        page = const AdminModerationPage();
        break;
      case 'role_review_appeal':
      case 'role_review_flag':
        page = const AdminRoleReviewModerationPage();
        break;
      case 'memorial_review':
        page = const TimeEngineAdminPage();
        break;
      case 'golrizon_campaign':
      case 'golrizon_settlement':
        if (AppConfig.isStaging) {
          page = const AdminGolrizonPage();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('رسیدگی عملیاتی گل‌ریزون در این نسخه فقط در محیط آزمایشی فعال است.'),
          ));
          return;
        }
        break;
      case 'venue_booking':
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('درخواست رزرو مکان'),
            content: Text('شناسه درخواست: $itemId\n\nتصمیم رزرو در گردش‌کار میزبانِ مالک مکان انجام می‌شود. ادمین می‌تواند وضعیت و سوابق را نظارت کند، اما نباید بدون اختیار تعریف‌شده جای میزبان تصمیم بگیرد.'),
            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('متوجه شدم'))],
          ),
        );
        return;
    }
    if (page != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page!));
    }
  }

  IconData _queueIcon(String kind) {
    switch (kind) {
      case 'role_request': return Icons.verified_user_rounded;
      case 'event_review': return Icons.event_available_rounded;
      case 'venue_booking': return Icons.storefront_rounded;
      case 'moderation_report': return Icons.gavel_rounded;
      case 'role_review_appeal':
      case 'role_review_flag': return Icons.rate_review_rounded;
      case 'memorial_review': return Icons.local_florist_rounded;
      case 'golrizon_campaign':
      case 'golrizon_settlement': return Icons.volunteer_activism_rounded;
      default: return Icons.pending_actions_rounded;
    }
  }
}

class _MetricData {
  final String label;
  final dynamic value;
  final IconData icon;
  const _MetricData(this.label, this.value, this.icon);
}

class _AdminDestination {
  final String title;
  final IconData icon;
  final Widget page;
  const _AdminDestination(this.title, this.icon, this.page);
}
