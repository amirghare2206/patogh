import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/ecosystem_models.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/pages/booking_builder_page.dart';
import 'package:patogh/pages/professional_public_profile_page.dart';
import 'package:patogh/pages/event_memories_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class EventDetailPage extends StatefulWidget {
  final PatoghEvent event;

  const EventDetailPage({super.key, required this.event});

  @override
  State<EventDetailPage> createState() => _EventDetailPageState();
}

class _EventDetailPageState extends State<EventDetailPage> {
  int selectedTab = 0;
  late PatoghEvent _event;
  bool _eventUnavailable = false;
  bool _engagementLoading = false;
  String? _engagementError;
  List<Map<String, dynamic>> _discussionRows = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _ratingRows = <Map<String, dynamic>>[];
  bool _canRate = false;
  Map<String, dynamic>? _myRating;
  double _averageScore = 0;
  int _ratingCount = 0;
  String _exactLocationNote = '';
  Map<String, dynamic>? _venueInfo;
  bool _venueInfoLoading = false;
  bool _eventReputationLoading = false;
  List<Map<String, dynamic>> _eventReputations = [];
  bool _privateLocationLoading = false;
  bool _pricingLoading = false;
  Map<String, dynamic>? _pricingInfo;
  String? _pricingError;
  final TextEditingController _couponController = TextEditingController();
  Map<String, dynamic>? _couponQuote;
  String? _couponError;

  @override
  void initState() {
    super.initState();
    _event = widget.event;
    _exactLocationNote = widget.event.exactLocationNote;
    _eventUnavailable = AppConfig.useSupabase &&
        !const {'booking_open', 'full'}.contains(widget.event.lifecycleStatus);
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) {
      _loadEngagement();
      _loadPrivateLocation();
      _loadVenueInfo();
      _loadEventReputation();
      _loadPricingInfo();
    }
  }

  @override
  void didUpdateWidget(covariant EventDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.id != widget.event.id) {
      _event = widget.event;
      _exactLocationNote = widget.event.exactLocationNote;
      _eventUnavailable = AppConfig.useSupabase &&
          !const {'booking_open', 'full'}.contains(widget.event.lifecycleStatus);
      if (AppConfig.useSupabase) { _loadPrivateLocation(); _loadVenueInfo(); _loadEventReputation(); _loadPricingInfo(); }
    }
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('patogh_events')) {
      PatoghEvent? latest;
      for (final item in appState.events) {
        if (item.id == _event.id) {
          latest = item;
          break;
        }
      }
      if (latest == null) {
        setState(() => _eventUnavailable = true);
      } else {
        setState(() {
          _event = latest!;
          _eventUnavailable = !const {'booking_open', 'full'}.contains(latest.lifecycleStatus);
        });
        _loadVenueInfo();
        _loadEventReputation();
        _loadPricingInfo();
      }
    }
    if (appState.lastRealtimeTables.contains('pricing')) _loadPricingInfo();
    if (appState.lastRealtimeTables.contains('event_engagement')) {
      _loadEngagement();
    }
    if (appState.lastRealtimeTables.any(const <String>{'reservations','event_operations','event_checkins_v14'}.contains)) {
      _loadPrivateLocation();
    }
  }

  String get _venueName => _venueInfo?['venue_name']?.toString() ?? '';
  String get _venueType => _venueInfo?['venue_type_title']?.toString() ?? '';
  String get _venueCity => [
    _venueInfo?['province']?.toString() ?? '',
    _venueInfo?['city']?.toString() ?? '',
  ].where((part) => part.trim().isNotEmpty).join(' ');
  String get _venueSpaceName => _venueInfo?['space_name']?.toString() ?? '';
  String get _venueSpaceCapacity => _venueInfo?['space_capacity']?.toString() ?? 'نامشخص';

  Future<void> _loadVenueInfo() async {
    if (!AppConfig.useSupabase || _event.venueId == null) {
      if (mounted) setState(() => _venueInfo = null);
      return;
    }
    setState(() => _venueInfoLoading = true);
    try {
      final info = await PlatformServices.fetchPublicEventVenueInfoV15(_event.id);
      if (mounted) setState(() => _venueInfo = info);
    } catch (_) {
      if (mounted) setState(() => _venueInfo = null);
    } finally {
      if (mounted) setState(() => _venueInfoLoading = false);
    }
  }

  Future<void> _loadEventReputation() async {
    if (!AppConfig.useSupabase) return;
    if (mounted) setState(() => _eventReputationLoading = true);
    try {
      final rows = await PlatformServices.fetchEventRoleReputationV16(eventId: _event.id);
      if (mounted) setState(() => _eventReputations = rows);
    } catch (_) {
      if (mounted) setState(() => _eventReputations = []);
    } finally {
      if (mounted) setState(() => _eventReputationLoading = false);
    }
  }

  Future<void> _loadPricingInfo() async {
    if (!AppConfig.useSupabase) return;
    setState(() { _pricingLoading = true; _pricingError = null; });
    try {
      final info = await PlatformServices.fetchPublicEventPricingV15(_event.id);
      if (mounted) setState(() => _pricingInfo = info);
    } catch (error) {
      if (mounted) setState(() => _pricingError = error.toString());
    } finally {
      if (mounted) setState(() => _pricingLoading = false);
    }
  }

  int get _displayedUnitPrice =>
      (_pricingInfo?['price_amount'] as num?)?.toInt() ?? _event.finalPrice;

  bool get _paidOfferNeedsCheckout =>
      _displayedUnitPrice > 0 && _pricingInfo?['checkout_enabled'] != true;

  bool get _pricingAllowsBooking => !AppConfig.useSupabase ||
      (_pricingInfo != null && !_paidOfferNeedsCheckout);

  Future<void> _quoteCoupon() async {
    final code = _couponController.text.trim();
    try {
      final quote = await PlatformServices.quotePublicEventPricingV15(eventId: _event.id, couponCode: code.isEmpty ? null : code);
      if (mounted) setState(() { _couponQuote = quote; _couponError = null; });
    } catch (error) {
      if (mounted) setState(() { _couponQuote = null; _couponError = 'کد تخفیف معتبر نیست یا شرایط استفاده از آن برقرار نیست.'; });
    }
  }

  Widget _pricingTransparencyCard() {
    final info = _pricingInfo;
    if (_pricingLoading && info == null) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: LinearProgressIndicator(minHeight: 2));
    }
    if (_pricingError != null && info == null) {
      return Card(child: ListTile(
        leading: const Icon(Icons.price_check_rounded),
        title: const Text('شفافیت قیمت در دسترس نیست'),
        subtitle: Text('اطلاعات قیمت از سرور دریافت نشد. $_pricingError'),
        trailing: IconButton(onPressed: _loadPricingInfo, icon: const Icon(Icons.refresh_rounded)),
      ));
    }
    if (info == null) return const SizedBox.shrink();
    final basis = '${info['price_basis'] ?? 'self_set'}';
    final amount = _displayedUnitPrice;
    final assessment = info['market_assessment'] is Map
        ? Map<String, dynamic>.from(info['market_assessment'] as Map) : null;
    final discounts = (info['public_discounts'] as List? ?? const []).whereType<Map>().toList();
    final includes = (info['included_items'] as List? ?? const []).map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
    final fees = (info['mandatory_fees'] as List? ?? const []).whereType<Map>().toList();
    final unitLabel = switch ('${info['price_unit'] ?? 'per_person'}') {
      'per_person' => 'برای هر نفر', 'per_event' => 'برای کل رویداد', 'per_hour' => 'برای هر ساعت',
      'per_session' => 'برای هر جلسه', 'per_month' => 'برای هر ماه', 'per_item' => 'برای هر قلم',
      'per_order' => 'برای هر سفارش', 'per_group' => 'برای هر گروه', _ => '',
    };
    String basisLabel = switch (basis) {
      'official_tariff' => 'تعرفه رسمی', 'self_set' => 'تعرفه تعیین‌شده توسط ارائه‌دهنده',
      'free' => 'رایگان', 'sponsored' => 'با حمایت اسپانسر',
      'cost_recovery' => 'مبتنی بر پوشش هزینه‌ها', 'negotiable' => 'توافقی / شناور',
      'in_kind' => 'غیرنقدی', _ => 'تعرفه خدمات',
    };
    final marketPosition = '${assessment?['market_position'] ?? ''}';
    String marketLabel = assessment == null ? 'هنوز توسط ادمین ارزیابی نشده' : switch (marketPosition) {
      'below_market_range' => 'پایین‌تر از بازه نمونه‌های بازار',
      'within_market_range' => 'در بازه نمونه‌های بازار',
      'above_market_range' => 'بالاتر از بازه نمونه‌های بازار',
      'official_tariff_documented' => 'مبنای تعرفه رسمی ثبت شده',
      'free_or_sponsored' => 'بدون هزینه مستقیم برای شرکت‌کننده',
      'insufficient_data' => 'نمونه معتبر کافی برای مقایسه وجود ندارد',
      _ => 'وضعیت بازار مشخص نشده است',
    };
    return Container(
      margin: const EdgeInsets.only(top: 14), padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF36515E))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: const [Icon(Icons.price_check_rounded, color: PatoghTheme.orange), SizedBox(width: 8), Expanded(child: Text('شفافیت قیمت و ارزیابی بازار', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)))]),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(basisLabel, style: const TextStyle(color: Colors.white70)), Text(amount==0 ? 'رایگان' : '${amount.toString()} تومان • $unitLabel', style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900, fontSize: 16))]),
        if (basis == 'official_tariff') ...[
          const SizedBox(height: 6), Text('مرجع: ${info['official_tariff_issuer'] ?? '—'} • ${info['official_tariff_reference'] ?? '—'}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
        ],
        if (basis == 'negotiable' && (info['min_price'] != null || info['max_price'] != null))
          Text('بازه پیشنهادی: ${info['min_price'] ?? '—'} تا ${info['max_price'] ?? '—'} تومان', style: const TextStyle(color: Colors.white70, fontSize: 11)),
        if (includes.isNotEmpty) ...[
          const Divider(color: Colors.white12, height: 22),
          const Text('چه چیزهایی در قیمت لحاظ شده؟', style: TextStyle(fontWeight: FontWeight.w800)),
          ...includes.map((item) => Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [const Icon(Icons.check_circle_outline, size: 15, color: const Color(0xFFAEDCC0)), const SizedBox(width: 6), Expanded(child: Text(item, style: const TextStyle(color: Colors.white70, fontSize: 11)))]))),
        ],
        if (fees.isNotEmpty) ...[
          const Divider(color: Colors.white12, height: 22),
          const Text('هزینه‌های الزامی جداگانه', style: TextStyle(fontWeight: FontWeight.w800)),
          ...fees.map((fee) => Text('${fee['title'] ?? 'هزینه جانبی'}: ${fee['amount'] ?? 'متغیر'} تومان', style: const TextStyle(color: Colors.white70, fontSize: 11))),
        ],
        if (discounts.isNotEmpty) ...[
          const Divider(color: Colors.white12, height: 22),
          const Text('پیشنهادها و کدهای تخفیف', style: TextStyle(fontWeight: FontWeight.w800)),
          ...discounts.map((d) => Text('${d['code'] ?? 'تخفیف عمومی'} • ${d['discount_type']=='percent' ? '${d['discount_value']}٪' : '${d['discount_value']} تومان'}', style: const TextStyle(color: const Color(0xFFAEDCC0), fontSize: 11))),
          Row(children: [
            Expanded(child: TextField(controller: _couponController, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(isDense: true, hintText: 'کد تخفیف (برای تخفیف خودکار خالی بگذار)'))),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _quoteCoupon, child: const Text('محاسبه')),
          ]),
          if (_couponError != null) Text(_couponError!, style: const TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10)),
          if (_couponQuote != null) Text('مبلغ پایه: ${_couponQuote!['subtotal']} تومان • تخفیف: ${_couponQuote!['discount_amount']} تومان • جمع پایه پس از تخفیف: ${_couponQuote!['total']} تومان', style: const TextStyle(color: const Color(0xFFAEDCC0), fontSize: 11, height: 1.5)),
          if (_couponQuote?['total_excludes_mandatory_fees'] == true) const Text('هزینه‌های الزامی جداگانه در این پیش‌نمایش جمع نشده‌اند و باید جداگانه بررسی شوند.', style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10)),
          const Text('این محاسبه پیش‌نمایش است؛ ثبت و مصرف کد فقط هنگام اتصال کامل تسویه ثبت می‌شود.', style: TextStyle(color: Colors.white54, fontSize: 10)),
        ],
        const Divider(color: Colors.white12, height: 22),
        Text('ارزیابی قیمت توسط پاتوق: $marketLabel', style: const TextStyle(fontWeight: FontWeight.w800, color: PatoghTheme.orange)),
        if (assessment != null) ...[
          Text('تعداد نمونه‌های تأییدشده: ${assessment['sample_count'] ?? 0} • محدوده: ${assessment['benchmark_scope'] ?? '—'}', style: const TextStyle(color: Colors.white60, fontSize: 10)),
          if (assessment['median_amount'] != null) Text('میانه بازار: ${assessment['median_amount']} تومان • بازه میانی: ${assessment['p25'] ?? '—'} تا ${assessment['p75'] ?? '—'} تومان', style: const TextStyle(color: Colors.white70, fontSize: 11)),
          if (assessment['public_note']?.toString().trim().isNotEmpty == true) Text('${assessment['public_note']}', style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.5)),
          Text('سطح اطمینان: ${assessment['confidence'] ?? 'نامشخص'} • تاریخ بررسی: ${assessment['reviewed_at'] ?? '—'}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
          Text('تصمیم نظارتی: ${switch ('${assessment['admin_decision'] ?? ''}') { 'accepted' => 'تأیید شده', 'request_revision' => 'درخواست اصلاح از ارائه‌دهنده', 'flagged' => 'علامت‌گذاری برای بررسی بیشتر', 'not_applicable' => 'مقایسه بازار قابل اعمال نیست', _ => 'ثبت‌نشده' }}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
        ],
        if (info['coordination_disclosure']?.toString().trim().isNotEmpty == true) ...[
          const Divider(color: Colors.white12, height: 22),
          Text('${info['coordination_disclosure']}', style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.5)),
        ],
        if (info['payment_note']?.toString().trim().isNotEmpty == true) ...[
          const SizedBox(height: 8), Text('${info['payment_note']}', style: const TextStyle(color: const Color(0xFFEEDCA6), fontSize: 11, height: 1.5)),
        ],
        if (info['public_note']?.toString().trim().isNotEmpty == true) ...[
          const SizedBox(height: 8), Text('${info['public_note']}', style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.5)),
        ],
      ]),
    );
  }

  Future<void> _loadPrivateLocation() async {
    if (!AppConfig.useSupabase) return;
    setState(() => _privateLocationLoading = true);
    try {
      final location = await PlatformServices.fetchEventPrivateLocationV14(_event.id);
      if (mounted) setState(() => _exactLocationNote = location.trim());
    } catch (_) {
      if (mounted) setState(() => _exactLocationNote = 'نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود.');
    } finally {
      if (mounted) setState(() => _privateLocationLoading = false);
    }
  }

  Future<void> _loadEngagement() async {
    if (!AppConfig.useSupabase) return;
    setState(() { _engagementLoading = true; _engagementError = null; });
    try {
      final result = await PlatformServices.fetchEventEngagementV14(_event.id);
      if (!mounted) return;
      setState(() {
        _discussionRows = (result['comments'] as List? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        _ratingRows = (result['ratings'] as List? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        _canRate = result['can_rate'] == true;
        _myRating = result['my_rating'] is Map
            ? Map<String, dynamic>.from(result['my_rating'] as Map)
            : null;
        _averageScore = (result['average_score'] as num?)?.toDouble() ?? 0;
        _ratingCount = (result['rating_count'] as num?)?.toInt() ?? _ratingRows.length;
      });
    } catch (error) {
      if (mounted) setState(() => _engagementError = error.toString());
    } finally {
      if (mounted) setState(() => _engagementLoading = false);
    }
  }

  @override
  void dispose() {
    _couponController.dispose();
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    final eventFull = event.isFull || event.lifecycleStatus == 'full';
    final score = appState.matchScore(event.tags);
    final policy = appState.policyForEvent(event.id);
    final popularity = AppConfig.useSupabase ? null : appState.popularityForEvent(event.id);

    return Scaffold(
      appBar: AppBar(
        title: const Text('جزئیات پاتوق'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 130),
            children: [
              Container(
                height: 240,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(colors: event.gradient),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Icon(event.icon, size: 92, color: Colors.white),
                    ),
                    Positioned(
                      right: 16,
                      top: 16,
                      child: Chip(label: Text('علایق مشترک: $score مورد')),
                    ),
                    if (policy.sponsored)
                      const Positioned(
                        left: 16,
                        top: 16,
                        child: Chip(
                          avatar: Icon(
                            Icons.volunteer_activism_rounded,
                            size: 16,
                          ),
                          label: Text('اسپانسرشده'),
                        ),
                      ),
                    if (popularity != null)
                      Positioned(
                        left: 16,
                        bottom: 16,
                        child: Chip(
                          avatar: const Icon(
                            Icons.local_fire_department_rounded,
                            size: 16,
                          ),
                          label: Text('محبوبیت $popularity٪'),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                event.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              _audienceChips(policy),
              const SizedBox(height: 14),
              Container(
                height: 62,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: eventFull
                      ? const Color(0xFFC7CAD0)
                      : const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(28),
                  border: eventFull
                      ? null
                      : Border.all(color: PatoghTheme.blue),
                ),
                child: Text(
                  eventFull
                      ? 'تکمیل ظرفیت'
                      : '${event.seatsLeft} صندلی باقی مانده',
                  style: TextStyle(
                    color: eventFull
                        ? const Color(0xFF222222)
                        : Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF141414),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFF214A5F)),
                ),
                child: Column(
                  children: [
                    if (_venueInfoLoading) const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                    if (_venueInfo != null) ...[
                      _row(
                        Icons.storefront_outlined,
                        'مکان میزبان',
                        '$_venueName • $_venueType\n$_venueCity',
                      ),
                      if (_venueSpaceName.trim().isNotEmpty)
                        _row(Icons.meeting_room_outlined, 'سالن / فضای انتخاب‌شده', '$_venueSpaceName • ظرفیت $_venueSpaceCapacity نفر'),
                      const Divider(height: 28, color: Color(0xFF263B45)),
                    ],
                    _row(
                      Icons.location_on_outlined,
                      'محل برگزاری',
                      'محدوده: ${event.area}\n${_privateLocationLoading ? 'در حال بررسی دسترسی به نشانی...' : (_exactLocationNote.isEmpty ? 'نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود.' : _exactLocationNote)}',
                    ),
                    const Divider(height: 28, color: Color(0xFF263B45)),
                    _row(
                      Icons.calendar_month_rounded,
                      'تاریخ پاتوق',
                      '${event.date}، ساعت ${event.time}',
                    ),
                  ],
                ),
              ),
              if (policy.sponsored) ...[
                const SizedBox(height: 14),
                _sponsorCard(policy),
              ],
              const SizedBox(height: 16),
              _trustCard(context),
              _pricingTransparencyCard(),
              const SizedBox(height: 12),
              Material(
                color: const Color(0xFF20263B),
                borderRadius: BorderRadius.circular(20),
                child: ListTile(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => EventMemoriesPage(
                        eventId: event.id,
                        eventTitle: event.title,
                      ),
                    ),
                  ),
                  leading: const Icon(
                    Icons.photo_album_rounded,
                    color: PatoghTheme.orange,
                  ),
                  title: const Text(
                    'خاطرات و آلبوم این رویداد',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                  subtitle: const Text(
                    'عکس، ویدئو، خاطره و یادگاری با دسترسی انتخابی',
                    style: TextStyle(color: Color(0xFFADB6CA), fontSize: 10),
                  ),
                  trailing: const Icon(Icons.chevron_left_rounded),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _tab(
                      'جزئیات',
                      selectedTab == 0,
                      () => setState(() => selectedTab = 0),
                    ),
                  ),
                  Expanded(
                    child: _tab(
                      'بازخورد',
                      selectedTab == 1,
                      () => setState(() => selectedTab = 1),
                    ),
                  ),
                  Expanded(
                    child: _tab(
                      'گفت‌وگو',
                      selectedTab == 2,
                      () => setState(() => selectedTab = 2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (selectedTab == 0)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      event.description,
                      style: const TextStyle(
                        height: 1.9,
                        color: Color(0xFFE1E1E1),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'در مرحله رزرو می‌توانی رزرو فردی/گروهی، فرزند تحت سرپرستی، منوی میزبان و کد تخفیف را تنظیم کنی.',
                      style: TextStyle(
                        color: Color(0xFFC2C9D9),
                        fontSize: 11,
                        height: 1.7,
                      ),
                    ),
                  ],
                )
              else if (selectedTab == 1)
                _reviews()
              else
                _discussion(),
            ],
          ),
        ),
      ),
      bottomSheet: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: AnimatedBuilder(
            animation: appState,
            builder: (context, _) {
              final reserved = appState.reservedIds.contains(event.id);
              final waitlisted = appState.waitlistIds.contains(event.id);

              return Container(
                height: 100,
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFF151515),
                  border: Border(top: BorderSide(color: Color(0xFF252525))),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 112,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF111111),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        AppConfig.useSupabase && _pricingInfo == null
                            ? 'بررسی\nقیمت'
                            : policy.sponsored && _displayedUnitPrice == 0
                                ? 'با حمایت\nاسپانسر'
                                : _displayedUnitPrice == 0 ? 'رایگان' : '${_displayedUnitPrice}\nتومان',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: reserved || waitlisted || _eventUnavailable || !_pricingAllowsBooking
                            ? null
                            : () async {
                                if (eventFull) {
                                  await appState.joinWaitlist(event.id);
                                  return;
                                }
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        BookingBuilderPage(event: event),
                                  ),
                                );
                                if (mounted) setState(() {});
                              },
                        child: Text(
                          reserved
                              ? 'رزرو شده'
                              : waitlisted
                                  ? 'در لیست انتظار'
                                  : _eventUnavailable
                                      ? 'ثبت‌نام این رویداد بسته شده'
                                      : AppConfig.useSupabase && _pricingInfo == null
                                          ? 'در حال بررسی تعرفه'
                                          : _paidOfferNeedsCheckout
                                              ? 'ثبت‌نام پولی هنوز فعال نیست'
                                              : eventFull
                                                  ? 'لیست انتظار'
                                                  : 'تنظیم و رزرو پاتوق',
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _audienceChips(EventAudiencePolicy policy) {
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        Chip(label: Text(policy.geographicLevel)),
        Chip(label: Text(policy.geographicLabel)),
        Chip(label: Text('${policy.minAge}–${policy.maxAge} سال')),
        Chip(label: Text(policy.genderPolicy)),
      ],
    );
  }

  Widget _sponsorCard(EventAudiencePolicy policy) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF173026),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF285A46)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.volunteer_activism_rounded,
            color: PatoghTheme.green,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'این رویداد با حمایت ${policy.sponsorName} برگزار می‌شود. شرایط حضور و جریمه No-show قبل از رزرو نمایش داده می‌شود.',
              style: const TextStyle(
                color: Color(0xFFBFE8D2),
                fontSize: 11,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trustCard(BuildContext context) {
    if (!AppConfig.useSupabase) return const SizedBox.shrink();
    if (_eventReputationLoading && _eventReputations.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    if (_eventReputations.isEmpty) return const SizedBox.shrink();
    String roleLabel(String role) => switch (role) {
      'venue' => 'میزبان',
      'organizer' => 'برگزارکننده',
      'coordinator' => 'هماهنگ‌کننده / لیدر',
      _ => 'عامل رویداد',
    };
    String tierLabel(String tier) => switch (tier) {
      'emerging' => 'در حال رشد',
      'trusted' => 'قابل اعتماد',
      'professional' => 'حرفه‌ای',
      'elite' => 'برگزیده',
      _ => 'در حال کسب اعتبار',
    };
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('اعتبار حرفه‌ای عوامل این رویداد',
            style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          ..._eventReputations.map((item) {
            final role = '${item['role']}';
            final count = (item['review_count'] as num?)?.toInt() ?? 0;
            final score = (item['adjusted_score'] as num?)?.toDouble() ?? 0;
            return Card(
              color: const Color(0xFF222222),
              child: ListTile(
                leading: Icon(
                  role == 'venue' ? Icons.storefront_rounded
                    : role == 'organizer' ? Icons.campaign_rounded
                    : Icons.support_agent_rounded,
                  color: PatoghTheme.orange,
                ),
                title: Text('${item['display_name'] ?? roleLabel(role)}'),
                subtitle: Text('${roleLabel(role)} • ${tierLabel('${item['tier'] ?? 'unranked'}')} • $count تجربه تأییدشده'),
                trailing: Text(count < 3 ? '—' : score.toStringAsFixed(2),
                  style: const TextStyle(fontWeight: FontWeight.w900, color: PatoghTheme.orange)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProfessionalPublicProfilePage(
                    userId: '${item['user_id']}',
                    role: role,
                  ),
                )),
              ),
            );
          }),
          const SizedBox(height: 5),
          const Text(
            'امتیازها فقط از تجربه‌های تأییدشده محاسبه می‌شوند؛ نبود امتیاز به معنی ارزیابی منفی نیست.',
            style: TextStyle(color: Color(0xFF9BA5BC), fontSize: 10, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _discussion() {
    if (AppConfig.useSupabase) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_engagementLoading) const LinearProgressIndicator(minHeight: 2),
          if (_engagementError != null) ...[
            Text('گفت‌وگو بارگذاری نشد: $_engagementError', style: const TextStyle(color: const Color(0xFFEEDCA6), height: 1.6)),
            TextButton.icon(onPressed: _loadEngagement, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
          ],
          OutlinedButton.icon(
            onPressed: _engagementLoading ? null : _addRemoteComment,
            icon: const Icon(Icons.add_comment_rounded),
            label: const Text('سؤال یا نظر درباره این رویداد'),
          ),
          const SizedBox(height: 10),
          if (_discussionRows.isEmpty && !_engagementLoading)
            const Text('هنوز گفت‌وگویی برای این رویداد ثبت نشده است.', style: TextStyle(color: Color(0xFFADB6CA)))
          else
            ..._discussionRows.map((item) => Container(
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(17)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(child: Text(item['author_name']?.toString() ?? 'کاربر پاتوق', style: const TextStyle(fontWeight: FontWeight.w900))),
                    if (item['is_mine'] == true) const Text('شما', style: TextStyle(color: PatoghTheme.orange, fontSize: 10)),
                    PopupMenuButton<String>(
                      onSelected: (value) => _manageDiscussion(item, value),
                      itemBuilder: (_) => [
                        if (item['is_mine'] == true) const PopupMenuItem(value: 'edit', child: Text('ویرایش دیدگاه')),
                        if (item['can_delete'] == true) const PopupMenuItem(value: 'delete', child: Text('حذف دیدگاه')),
                        if (item['is_mine'] != true) const PopupMenuItem(value: 'report', child: Text('گزارش دیدگاه')),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 5),
                  Text(item['body']?.toString() ?? '', style: const TextStyle(height: 1.6)),
                  const SizedBox(height: 5),
                  Text(item['created_at']?.toString() ?? '', style: const TextStyle(color: Color(0xFF9BA5BC), fontSize: 9)),
                ],
              ),
            )),
        ],
      );
    }
    final comments = appState.eventComments
        .where((item) => item.eventId == _event.id)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _addComment,
          icon: const Icon(Icons.add_comment_rounded),
          label: const Text('سؤال یا نظر درباره این رویداد'),
        ),
        const SizedBox(height: 10),
        if (comments.isEmpty)
          const Text(
            'هنوز گفت‌وگویی شروع نشده.',
            style: TextStyle(color: Color(0xFFADB6CA)),
          )
        else
          ...comments.map(
            (item) => Container(
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFF20263B),
                borderRadius: BorderRadius.circular(17),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    item.author,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 5),
                  Text(item.text, style: const TextStyle(height: 1.6)),
                  const SizedBox(height: 5),
                  Text(
                    item.createdAt,
                    style: const TextStyle(
                      color: Color(0xFF9BA5BC),
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _manageDiscussion(Map<String, dynamic> item, String action) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      if (action == 'report') {
        await appState.reportContent(targetType: 'event_discussion', targetId: id);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('گزارش دیدگاه ثبت شد.')));
      } else if (action == 'delete') {
        await PlatformServices.deleteEventDiscussionV19(id);
        await _loadEngagement();
      } else if (action == 'edit') {
        final controller = TextEditingController(text: item['body']?.toString() ?? '');
        final edited = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('ویرایش دیدگاه'),
            content: TextField(controller: controller, minLines: 2, maxLines: 5, maxLength: 1500),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('ذخیره')),
            ],
          ),
        );
        controller.dispose();
        if (edited != null && edited.isNotEmpty) {
          await PlatformServices.editEventDiscussionV19(discussionId: id, body: edited);
          await _loadEngagement();
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('عملیات دیدگاه انجام نشد: $error')));
    }
  }

  Future<void> _addRemoteComment() async {
    if (!AppConfig.useSupabase) return;
    final controller = TextEditingController();
    var submitting = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('سؤال یا نظر درباره رویداد'),
          content: TextField(
            controller: controller,
            minLines: 2,
            maxLines: 5,
            maxLength: 1500,
            decoration: const InputDecoration(hintText: 'پیامت را بنویس...'),
          ),
          actions: [
            TextButton(onPressed: submitting ? null : () => Navigator.pop(dialogContext), child: const Text('انصراف')),
            FilledButton(
              onPressed: submitting ? null : () async {
                final body = controller.text.trim();
                if (body.isEmpty) return;
                setDialogState(() => submitting = true);
                try {
                  await PlatformServices.addEventDiscussionV14(eventId: _event.id, body: body);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  await _loadEngagement();
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('ثبت دیدگاه انجام نشد: $error')));
                  }
                } finally {
                  if (dialogContext.mounted) setDialogState(() => submitting = false);
                }
              },
              child: Text(submitting ? 'در حال ارسال...' : 'ارسال'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  Future<void> _rateRemoteEvent() async {
    if (!AppConfig.useSupabase || !_canRate) return;
    var score = (_myRating?['score'] as num?)?.toInt() ?? 5;
    final controller = TextEditingController(text: _myRating?['comment']?.toString() ?? '');
    var submitting = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(_myRating == null ? 'ثبت بازخورد حضور' : 'ویرایش بازخورد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('امتیاز تجربه‌ات را انتخاب کن.'),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                children: List.generate(5, (index) {
                  final value = index + 1;
                  return IconButton(
                    onPressed: submitting ? null : () => setDialogState(() => score = value),
                    icon: Icon(Icons.star_rounded, color: value <= score ? PatoghTheme.orange : Colors.grey, size: 30),
                  );
                }),
              ),
              TextField(
                controller: controller,
                minLines: 2,
                maxLines: 4,
                maxLength: 1200,
                decoration: const InputDecoration(hintText: 'توضیح کوتاه (اختیاری)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: submitting ? null : () => Navigator.pop(dialogContext), child: const Text('انصراف')),
            FilledButton(
              onPressed: submitting ? null : () async {
                setDialogState(() => submitting = true);
                try {
                  await PlatformServices.upsertEventRatingV14(
                    eventId: _event.id,
                    score: score,
                    comment: controller.text.trim(),
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  await _loadEngagement();
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('ثبت بازخورد انجام نشد: $error')));
                  }
                } finally {
                  if (dialogContext.mounted) setDialogState(() => submitting = false);
                }
              },
              child: Text(submitting ? 'در حال ثبت...' : 'ثبت بازخورد'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  Future<void> _addComment() async {
    if (AppConfig.useSupabase) return;
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('نظر یا سؤال'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'درباره رویداد بنویس...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () async {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              await appState.addEventComment(_event.id, text);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) setState(() {});
            },
            child: const Text('ارسال'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  Widget _reviews() {
    if (AppConfig.useSupabase) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_engagementLoading) const LinearProgressIndicator(minHeight: 2),
          if (_engagementError != null) ...[
            Text('بازخوردها بارگذاری نشدند: $_engagementError', style: const TextStyle(color: const Color(0xFFEEDCA6), height: 1.6)),
            TextButton.icon(onPressed: _loadEngagement, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
          ],
          if (_ratingCount > 0)
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                const Icon(Icons.star_rounded, color: PatoghTheme.orange, size: 28),
                const SizedBox(width: 8),
                Text(_averageScore.toStringAsFixed(2), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                const SizedBox(width: 8),
                Text('از ۵ • $_ratingCount بازخورد', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
              ]),
            ),
          if (_canRate)
            FilledButton.icon(
              onPressed: _rateRemoteEvent,
              icon: const Icon(Icons.rate_review_rounded),
              label: Text(_myRating == null ? 'ثبت بازخورد حضور تأییدشده' : 'ویرایش بازخورد من'),
            )
          else
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('ثبت امتیاز پس از پایان رویداد و تأیید حضور توسط برگزارکننده فعال می‌شود.', style: TextStyle(color: Color(0xFFC2C9D9), height: 1.6, fontSize: 11)),
            ),
          const SizedBox(height: 10),
          if (_ratingRows.isEmpty && !_engagementLoading)
            const Text('هنوز بازخورد تأییدشده‌ای برای این رویداد ثبت نشده است.', style: TextStyle(color: Color(0xFFC2C9D9)))
          else
            ..._ratingRows.map((item) => Container(
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(17)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.verified_rounded, color: PatoghTheme.green, size: 16),
                  const SizedBox(width: 5),
                  Expanded(child: Text(item['author_name']?.toString() ?? 'شرکت‌کننده', style: const TextStyle(fontWeight: FontWeight.w900))),
                  Text('${item['score'] ?? 0}/5', style: const TextStyle(fontWeight: FontWeight.w900)),
                  if (item['is_mine'] != true)
                    PopupMenuButton<String>(
                      onSelected: (value) async {
                        if (value == 'report') {
                          try {
                            await appState.reportContent(targetType: 'event_rating', targetId: '${item['id']}');
                            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('گزارش بازخورد ثبت شد.')));
                          } catch (error) {
                            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('گزارش ثبت نشد: $error')));
                          }
                        }
                      },
                      itemBuilder: (_) => const [PopupMenuItem(value: 'report', child: Text('گزارش بازخورد'))],
                    ),
                ]),
                if ((item['comment']?.toString() ?? '').isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(item['comment'].toString(), style: const TextStyle(height: 1.6)),
                ],
                const SizedBox(height: 5),
                const Text('حضور تأییدشده', style: TextStyle(color: PatoghTheme.green, fontSize: 9)),
              ]),
            )),
        ],
      );
    }
    final reviews = appState.feedbackEntries
        .where((item) => item.eventId == _event.id)
        .toList();
    if (reviews.isEmpty) {
      return const Text(
        'هنوز نظر تأییدشده‌ای برای این رویداد ثبت نشده.',
        style: TextStyle(color: Color(0xFFC2C9D9)),
      );
    }
    return Column(
      children: reviews.map((item) {
        return Container(
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: const Color(0xFF20263B),
            borderRadius: BorderRadius.circular(17),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.verified_rounded,
                    color: PatoghTheme.green,
                    size: 16,
                  ),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'حضور تأییدشده',
                      style: TextStyle(color: PatoghTheme.green, fontSize: 10),
                    ),
                  ),
                  Text(
                    '${item.score}/5',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(item.comment, style: const TextStyle(height: 1.6)),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _row(IconData icon, String title, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 5),
              Text(value, style: const TextStyle(height: 1.6)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tab(String title, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? PatoghTheme.blue : const Color(0xFF444444),
              width: selected ? 3 : 1,
            ),
          ),
        ),
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF9BA5BC),
            fontWeight: selected ? FontWeight.w900 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
