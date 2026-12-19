import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/pages/payment_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class BookingBuilderPage extends StatefulWidget {
  final PatoghEvent event;

  const BookingBuilderPage({super.key, required this.event});

  @override
  State<BookingBuilderPage> createState() => _BookingBuilderPageState();
}

class _BookingBuilderPageState extends State<BookingBuilderPage> {
  bool groupBooking = false;
  bool includeSelf = true;
  bool acceptedNoShow = false;
  final Set<String> selectedDependents = <String>{};
  final List<String> invitedMembers = <String>[];
  final Map<String, int> quantities = <String, int>{};
  final TextEditingController couponController = TextEditingController();
  int discount = 0;
  List<Map<String, dynamic>> _remoteMenu = [];
  bool _menuLoading = false;
  bool _pricingLoading = false;
  Map<String, dynamic>? _eventPricing;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    final policy = appState.policyForEvent(widget.event.id);
    if (policy.maxAge < 18 && policy.attendanceMode != 'کودک با والد') {
      includeSelf = false;
    }
    if (AppConfig.useSupabase) { _loadRemoteMenu(); _loadEventPricing(); }
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('dependents')) {
      setState(() {});
    }
    if (appState.lastRealtimeTables.contains('pricing')) {
      _loadRemoteMenu();
      _loadEventPricing();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    couponController.dispose();
    super.dispose();
  }

  int get seatCount =>
      (includeSelf ? 1 : 0) + selectedDependents.length + invitedMembers.length;

  Future<void> _loadEventPricing() async {
    setState(() => _pricingLoading = true);
    try {
      final result = await PlatformServices.fetchPublicEventPricingV15(widget.event.id);
      if (mounted) setState(() => _eventPricing = result);
    } catch (_) {
      if (mounted) setState(() => _eventPricing = null);
    } finally {
      if (mounted) setState(() => _pricingLoading = false);
    }
  }

  bool get _pricedEventCheckoutBlocked => AppConfig.useSupabase &&
      (_pricingLoading || _eventPricing == null || _eventPricing?['checkout_enabled'] != true);

  Future<void> _loadRemoteMenu() async {
    setState(() => _menuLoading = true);
    try {
      final rows = await PlatformServices.fetchPublicEventVenueMenuV14(widget.event.id);
      if (mounted) setState(() { _remoteMenu = rows; _menuLoading = false; });
    } catch (_) {
      if (mounted) setState(() => _menuLoading = false);
    }
  }

  int get menuTotal {
    var total = 0;
    if (AppConfig.useSupabase) {
      for (final item in _remoteMenu) {
        final id = item['id'].toString();
        total += ((item['price'] as num?)?.toInt() ?? 0) * (quantities[id] ?? 0);
      }
    } else {
      for (final item in appState.venueMenu) {
        total += item.price * (quantities[item.id] ?? 0);
      }
    }
    return total;
  }

  int get subtotal => widget.event.finalPrice * seatCount + (AppConfig.useSupabase ? 0 : menuTotal);
  int get payable => (subtotal - discount).clamp(0, 1 << 31).toInt();

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final policy = appState.policyForEvent(event.id);

    return Scaffold(
      appBar: AppBar(
        title: const Text('تنظیم رزرو'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
        children: [
          _summary(event, policy),
          const SizedBox(height: 12),
          if (AppConfig.useSupabase && _eventPricing != null && ((_eventPricing!['price_amount'] as num?)?.toInt() ?? 0) > 0) ...[
            Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF30210E), borderRadius: BorderRadius.circular(14)),
              child: Text('تعرفه اعلام‌شده: ${_eventPricing!['price_amount']} تومان. پرداخت این رویداد هنوز فعال نیست؛ بنابراین امکان ثبت رزرو پولی وجود ندارد.', style: const TextStyle(color: const Color(0xFFEEDCA6), height: 1.6))),
          ],
          _participants(),
          if (!AppConfig.useSupabase) ...[
            const SizedBox(height: 12),
            _menu(),
            const SizedBox(height: 12),
            _discount(),
            const SizedBox(height: 12),
          ],
          if (AppConfig.useSupabase) ...[
            _remoteMenuWidget(),
            const SizedBox(height: 12),
          ],
          _terms(policy),
          const SizedBox(height: 12),
          _invoice(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: FilledButton.icon(
            onPressed: !_pricedEventCheckoutBlocked && acceptedNoShow &&
                    appState.outstandingDebt == 0 &&
                    seatCount > 0 &&
                    (!includeSelf || _selfEligible())
                ? () async {
                    if (AppConfig.useSupabase && payable == 0) {
                      try {
                        final reservationStatus =
                            await appState.reserveWithDependents(
                          event.id,
                          includeSelf: includeSelf,
                          dependentIds: selectedDependents.toList(),
                        );
                        if (reservationStatus == 'reserved' ||
                            reservationStatus == 'confirmed') {
                          await _createRemotePreorder();
                        }
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              reservationStatus == 'waitlist'
                                  ? 'ظرفیت تکمیل است؛ درخواست شما در فهرست انتظار ثبت شد و پیش‌سفارش غذا انجام نشد.'
                                  : 'رزرو رایگان با موفقیت ثبت شد.',
                            ),
                          ),
                        );
                        Navigator.of(context).pop();
                      } catch (error) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('ثبت رزرو انجام نشد: $error')),
                        );
                      }
                      return;
                    }
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PaymentPage(
                          event: event,
                          checkoutTotal: payable,
                          checkoutNote: AppConfig.useSupabase
                              ? 'رزرو $seatCount نفر؛ منوی انتخابی ${menuTotal} تومان، پرداخت نقدی در محل'
                              : 'رزرو $seatCount نفر + سفارش میزبان',
                          seatCount: seatCount,
                          onPaid: AppConfig.useSupabase ? _createRemotePreorder : null,
                        ),
                      ),
                    );
                  }
                : null,
            icon: const Icon(Icons.payment_rounded),
            label: Text(
              _pricedEventCheckoutBlocked
                  ? (_pricingLoading ? 'در حال بررسی تعرفه' : 'رزرو پولی هنوز فعال نیست')
                  : appState.outstandingDebt > 0
                  ? 'ابتدا بدهی را تسویه کن'
                  : (AppConfig.useSupabase
                      ? (menuTotal > 0
                          ? 'ثبت رزرو رایگان + پیش‌سفارش نقدی'
                          : 'ثبت رزرو رایگان')
                      : 'ادامه به پرداخت • $payable تومان'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _remoteMenuWidget() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('پیش‌سفارش از منوی میزبان', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        const SizedBox(height: 5),
        const Text('سفارش به رزرو همین رویداد متصل می‌شود. مبلغ منو جدا از بهای صندلی است و در این نسخه نقداً در محل پرداخت می‌شود.',
          style: TextStyle(color: Colors.white70, fontSize: 10, height: 1.6)),
        const SizedBox(height: 10),
        if (_menuLoading) const LinearProgressIndicator(),
        if (!_menuLoading && _remoteMenu.isEmpty) const Text('برای این رویداد منوی فعالی ثبت نشده است.',
          style: TextStyle(color: Colors.white70)),
        ..._remoteMenu.map((item) {
          final id = item['id'].toString();
          final quantity = quantities[id] ?? 0;
          final market = item['market_assessment'] is Map ? Map<String, dynamic>.from(item['market_assessment'] as Map) : null;
          final marketPosition = '${market?['market_position'] ?? ''}';
          final marketLabel = market == null ? 'هنوز توسط ادمین ارزیابی نشده' : switch (marketPosition) {
            'below_market_range' => 'پایین‌تر از بازه بازار',
            'within_market_range' => 'در بازه بازار',
            'above_market_range' => 'بالاتر از بازه بازار',
            'insufficient_data' => 'نمونه معتبر کافی وجود ندارد',
            _ => 'وضعیت بازار مشخص نشده است',
          };
          return Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${item['title']}', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${item['description'] ?? ''}', style: const TextStyle(color: Colors.white60, fontSize: 10)),
              Text('${item['price']} تومان', style: const TextStyle(color: PatoghTheme.orange)),
              Text(marketLabel, style: const TextStyle(color: Colors.white54, fontSize: 10)),
              if (market?['median_amount'] != null) Text('میانه نمونه‌ها: ${market?['median_amount']} تومان • ${market?['sample_count']} منبع', style: const TextStyle(color: Colors.white54, fontSize: 10)),
              if (market?['p25'] != null && market?['p75'] != null) Text('بازه میانی: ${market?['p25']} تا ${market?['p75']} تومان', style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ])),
            IconButton(onPressed: quantity > 0 ? () => setState(() => quantities[id] = quantity - 1) : null,
              icon: const Icon(Icons.remove_circle_outline)),
            Text('$quantity'),
            IconButton(onPressed: quantity >= 20 ? null : () => setState(() => quantities[id] = quantity + 1),
              icon: const Icon(Icons.add_circle_outline)),
          ]));
        }),
        if (menuTotal > 0) Text('جمع پیش‌سفارش: $menuTotal تومان',
          textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w900, color: PatoghTheme.orange)),
      ]),
    );
  }

  Future<void> _createRemotePreorder() async {
    if (!AppConfig.useSupabase || menuTotal <= 0) return;
    final history = await PlatformServices.fetchMyEventHistoryV14();
    final rows = (history['reservations'] as List? ?? const []).whereType<Map>();
    Map<String, dynamic>? reservation;
    for (final row in rows) {
      if (row['id']?.toString() == widget.event.id &&
          ['reserved', 'confirmed'].contains(row['reservation_status']) &&
          ['paid', 'not_required'].contains(row['payment_status'])) {
        reservation = Map<String, dynamic>.from(row);
        break;
      }
    }
    final reservationId = reservation?['reservation_id']?.toString();
    if (reservationId == null || reservationId.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('پیش‌سفارش پس از تأیید قطعی رزرو قابل ثبت است.')),
      );
      return;
    }
    final selected = _remoteMenu.where((item) => (quantities[item['id'].toString()] ?? 0) > 0)
      .map((item) => {
        'menu_item_id': item['id'].toString(),
        'quantity': quantities[item['id'].toString()] ?? 0,
        'note': '',
      }).toList();
    if (selected.isEmpty) return;
    await PlatformServices.createEventPreorderV14(
      eventId: widget.event.id,
      reservationId: reservationId,
      items: selected,
    );
  }

  Widget _summary(PatoghEvent event, dynamic policy) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            event.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              Chip(label: Text(policy.geographicLevel)),
              Chip(label: Text('${policy.minAge} تا ${policy.maxAge} سال')),
              Chip(label: Text(policy.genderPolicy)),
              Chip(label: Text(policy.attendanceMode)),
            ],
          ),
          if (policy.sponsored) ...[
            const SizedBox(height: 10),
            Text(
              'این رویداد با حمایت ${policy.sponsorName} برگزار می‌شود. هزینه واقعی صندلی توسط اسپانسر تأمین شده یا یارانه دارد.',
              style: const TextStyle(
                color: PatoghTheme.green,
                height: 1.6,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _participants() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'شرکت‌کننده‌ها',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          const SizedBox(height: 10),
          if (!AppConfig.useSupabase) ...[
            Row(
              children: [
                const Expanded(child: Text('رزرو گروهی')),
                Switch(
                  value: groupBooking,
                  onChanged: (value) => setState(() => groupBooking = value),
                ),
              ],
            ),
            const Divider(color: Color(0xFF414A66)),
          ],
          Row(
            children: [
              Checkbox(
                value: includeSelf,
                onChanged: appState.policyForEvent(widget.event.id).attendanceMode == 'کودک با والد'
                    ? null
                    : (value) => setState(() => includeSelf = value ?? false),
              ),
              const Icon(Icons.person_rounded, color: PatoghTheme.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  appState.policyForEvent(widget.event.id).attendanceMode == 'کودک با والد'
                      ? 'سرپرست همراه'
                      : 'خودم',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                _selfEligible() ? 'واجد شرایط سنی' : 'خارج از رده سنی',
                style: TextStyle(
                  color: _selfEligible()
                      ? PatoghTheme.green
                      : const Color(0xFFFF9B9B),
                  fontSize: 10,
                ),
              ),
            ],
          ),
          if (appState.dependents.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'فرزندان / افراد تحت سرپرستی',
              style: TextStyle(color: Color(0xFFD0D5E2), fontSize: 11),
            ),
            const SizedBox(height: 6),
            ...appState.dependents.map(
              (child) => Row(
                children: [
                  Checkbox(
                    value: selectedDependents.contains(child.id),
                    onChanged: _dependentEligible(child.age)
                        ? (value) {
                            setState(() {
                              if (value == true) {
                                selectedDependents.add(child.id);
                              } else {
                                selectedDependents.remove(child.id);
                              }
                            });
                          }
                        : null,
                  ),
                  Expanded(child: Text('${child.name} • ${child.age} سال')),
                  Text(
                    _dependentEligible(child.age)
                        ? 'واجد شرایط'
                        : 'خارج از رده سنی',
                    style: TextStyle(
                      color: _dependentEligible(child.age)
                          ? PatoghTheme.green
                          : const Color(0xFFFF9B9B),
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (groupBooking && !AppConfig.useSupabase) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _inviteMember,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('دعوت عضو واقعی پاتوق'),
            ),
            if (invitedMembers.isNotEmpty) ...[
              const SizedBox(height: 8),
              ...invitedMembers.map(
                (name) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.hourglass_top_rounded,
                        size: 16,
                        color: Color(0xFFEEDCA6),
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(name)),
                      const Text(
                        'دعوت ارسال شد؛ رزرو نهایی پس از تأیید عضو',
                        style: TextStyle(color: Color(0xFFADB6CA), fontSize: 9),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  bool _selfEligible() {
    final policy = appState.policyForEvent(widget.event.id);
    if (policy.genderPolicy != 'عمومی' && policy.genderPolicy != 'خانوادگی') {
      return false;
    }
    if (policy.attendanceMode == 'کودک با والد' &&
        selectedDependents.isNotEmpty) {
      return true;
    }
    final age = appState.profile?.age ?? 25;
    return age >= policy.minAge && age <= policy.maxAge;
  }

  bool _dependentEligible(int age) {
    final policy = appState.policyForEvent(widget.event.id);
    const dependentModes = {
      'کودک با والد',
      'کودک بدون والد با تحویل امن',
      'خانوادگی',
      'نوجوان و بزرگسال',
    };
    return dependentModes.contains(policy.attendanceMode) &&
        (policy.genderPolicy == 'عمومی' || policy.genderPolicy == 'خانوادگی') &&
        age >= policy.minAge &&
        age <= policy.maxAge;
  }

  Future<void> _inviteMember() async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('دعوت عضو پاتوق'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'نام / شماره عضو'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isEmpty) return;
              setState(() => invitedMembers.add(value));
              Navigator.pop(dialogContext);
            },
            child: const Text('ارسال دعوت'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  Widget _menu() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'منوی میزبان برای زمان حضور',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          const SizedBox(height: 5),
          const Text(
            'آیتم‌ها همراه رزرو پرداخت و به همان رویداد متصل می‌شوند.',
            style: TextStyle(color: Color(0xFFADB6CA), fontSize: 10),
          ),
          const SizedBox(height: 10),
          ...appState.venueMenu.map((item) {
            final quantity = quantities[item.id] ?? 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          item.description,
                          style: const TextStyle(
                            color: Color(0xFF9BA5BC),
                            fontSize: 10,
                          ),
                        ),
                        Text(
                          '${item.price} تومان',
                          style: const TextStyle(
                            color: PatoghTheme.orange,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: quantity > 0
                        ? () =>
                              setState(() => quantities[item.id] = quantity - 1)
                        : null,
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  Text(
                    '$quantity',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  IconButton(
                    onPressed: () =>
                        setState(() => quantities[item.id] = quantity + 1),
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _discount() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'کد تخفیف و جشنواره',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: couponController,
                  decoration: const InputDecoration(hintText: 'مثلاً FIRST20'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  setState(
                    () => discount = appState.calculateDiscount(
                      couponController.text,
                      subtotal,
                    ),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        discount > 0
                            ? '$discount تومان تخفیف اعمال شد.'
                            : 'کد معتبر نیست یا شامل این رزرو نمی‌شود.',
                      ),
                    ),
                  );
                },
                child: const Text('اعمال'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'کدهای Demo: FIRST20 و GROUP15',
            style: TextStyle(color: Color(0xFF9BA5BC), fontSize: 9),
          ),
        ],
      ),
    );
  }

  Widget _terms(dynamic policy) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF221B16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF5C442E)),
      ),
      child: Column(
        children: [
          const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Color(0xFFEEDCA6)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تعهد حضور و قانون No-show',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            AppConfig.useSupabase
                ? 'این رویداد رایگان است. با ادامه، متعهد می‌شوی در زمان اعلام‌شده حضور داشته باشی و در صورت انصراف، رزرو را از مسیر رسمی لغو کنی. هیچ جریمه مالی در این نسخه فعال نیست.'
                : 'در صورت عدم حضور بدون لغو در مهلت مقرر، اعتبار حضور افت جدی می‌کند. برای این رویداد جریمه Demo برابر ${policy.noShowPenalty} تومان است. در رویداد اسپانسری ممکن است هزینه واقعی صندلی نیز بدهی شود و تا تسویه، رزرو جدید مسدود بماند.',
            style: const TextStyle(
              color: Color(0xFFD3C2B3),
              height: 1.7,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Checkbox(
                value: acceptedNoShow,
                onChanged: (value) =>
                    setState(() => acceptedNoShow = value ?? false),
              ),
              Expanded(
                child: Text(
                  AppConfig.useSupabase
                      ? 'شرایط حضور و لغو رزرو را خواندم و می‌پذیرم.'
                      : 'قوانین حضور، لغو و جریمه را خواندم و می‌پذیرم.',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _invoice() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          _line('تعداد شرکت‌کننده', '$seatCount نفر'),
          _line('رویداد', '${widget.event.finalPrice * seatCount} تومان'),
          _line(AppConfig.useSupabase ? 'پیش‌سفارش منو (پرداخت نقدی در محل)' : 'سفارش میزبان', '$menuTotal تومان'),
          _line('تخفیف', '-$discount تومان'),
          const Divider(color: Color(0xFF414A66)),
          _line(AppConfig.useSupabase ? 'مبلغ پرداخت آنلاین رزرو' : 'مبلغ نهایی', '$payable تومان', strong: true),
        ],
      ),
    );
  }

  Widget _line(String label, String value, {bool strong = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: strong ? FontWeight.w900 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: strong ? PatoghTheme.orange : Colors.white,
              fontWeight: strong ? FontWeight.w900 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
