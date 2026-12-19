import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/state/v9_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class ConferenceCenterPage extends StatefulWidget {
  const ConferenceCenterPage({super.key});

  @override
  State<ConferenceCenterPage> createState() => _ConferenceCenterPageState();
}

class _ConferenceCenterPageState extends State<ConferenceCenterPage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _conferences = const [];
  List<Map<String, dynamic>> _myRegistrations = const [];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _load();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('conference_registrations') || appState.lastRealtimeTables.contains('pricing')) {
      _load();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        PlatformServices.fetchConferencesV14(),
        PlatformServices.fetchMyConferenceRegistrationsV14(),
      ]);
      final conferences = results[0];
      for (final conference in conferences) {
        final eventId = '${conference['event_id'] ?? ''}';
        if (eventId.isEmpty) continue;
        var ticketPricingChecked = !AppConfig.useSupabase;
        var eventPricingChecked = !AppConfig.useSupabase;
        try {
          conference['ticket_tiers'] = await PlatformServices.fetchPublicConferenceTicketPricingV15(eventId);
          ticketPricingChecked = true;
        } catch (_) { /* Fail closed if ticket tiers cannot be verified. */ }
        try {
          final eventPricing = await PlatformServices.fetchPublicEventPricingV15(eventId);
          conference['price'] = eventPricing['price_amount'];
          eventPricingChecked = true;
        } catch (_) { /* Fail closed if the event-level legacy price cannot be verified. */ }
        conference['pricing_checked'] = ticketPricingChecked && eventPricingChecked;
      }
      if (!mounted) return;
      setState(() {
        _conferences = conferences;
        _myRegistrations = results[1];
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancelRegistration(Map<String, dynamic> registration) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('لغو ثبت‌نام همایش'),
        content: const Text('ثبت‌نام رایگان لغو شود و ظرفیت آزاد گردد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('لغو ثبت‌نام')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await PlatformServices.cancelMyConferenceRegistrationV14(
        '${registration['registration_id'] ?? ''}',
      );
      if (mounted) _message('ثبت‌نام لغو شد و ظرفیت آزاد شد.');
      await _load();
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  Future<void> _register(String eventId, {String? tierId}) async {
    try {
      final result = await PlatformServices.registerConferenceV14(
        eventId: eventId,
        ticketTierId: tierId,
      );
      if (!mounted) return;
      if (result['status'] == 'payment_required') {
        _message('این بلیت پولی است (${result['amount']} تومان) و تا اتصال پرداخت بلیت همایش فعال نمی‌شود.');
      } else {
        final code = '${result['registration_code'] ?? ''}';
        if (code.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: code));
          _message('ثبت‌نام انجام شد. کد $code در کلیپ‌بورد کپی شد.');
        } else {
          _message('وضعیت ثبت‌نام: ${result['status']}');
        }
      }
      await _load();
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  Future<void> _checkinDialog() async {
    final code = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('کنترل ورود همایش'),
        content: TextField(
          controller: code,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'کد ثبت‌نام / QR code value'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تأیید ورود')),
        ],
      ),
    );
    if (ok == true && code.text.trim().isNotEmpty) {
      try {
        final result = await PlatformServices.checkinConferenceRegistrationV14(code.text);
        if (mounted) _message(result['status'] == 'already_checked_in' ? 'این بلیت قبلاً کنترل شده است.' : 'ورود با موفقیت ثبت شد.');
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    code.dispose();
  }

  Future<void> _addSpeaker(String eventId) async {
    final name = TextEditingController();
    final title = TextEditingController();
    final bio = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('افزودن سخنران'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'نام سخنران')),
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان / سمت')),
          TextField(controller: bio, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'معرفی کوتاه')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.addConferenceSpeakerV14(eventId: eventId, name: name.text, title: title.text, bio: bio.text);
        await _load();
      } catch (error) { if (mounted) _message(_friendly(error)); }
    }
    name.dispose(); title.dispose(); bio.dispose();
  }

  Future<void> _addSession(String eventId) async {
    final title = TextEditingController();
    final room = TextEditingController();
    final description = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('افزودن بخش برنامه'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان بخش')),
          TextField(controller: room, decoration: const InputDecoration(labelText: 'سالن / اتاق')),
          TextField(controller: description, decoration: const InputDecoration(labelText: 'توضیحات')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.addConferenceSessionV14(eventId: eventId, title: title.text, roomLabel: room.text, description: description.text);
        await _load();
      } catch (error) { if (mounted) _message(_friendly(error)); }
    }
    title.dispose(); room.dispose(); description.dispose();
  }

  Future<void> _addFreeTicket(String eventId) async {
    final title = TextEditingController();
    final capacity = TextEditingController();
    final price = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('افزودن نوع بلیت و تعرفه'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان بلیت')),
          TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت هر بلیت (تومان؛ صفر برای رایگان)')),
          TextField(controller: capacity, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ظرفیت اختصاصی (اختیاری)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.addConferenceTicketTierV14(
          eventId: eventId,
          title: title.text,
          price: int.parse(price.text.trim().isEmpty ? '0' : price.text.trim()),
          capacity: capacity.text.trim().isEmpty ? null : int.parse(capacity.text.trim()),
        );
        await _load();
      } catch (error) { if (mounted) _message(_friendly(error)); }
    }
    title.dispose(); capacity.dispose(); price.dispose();
  }

  Future<void> _toggleRegistration(String eventId, bool open) async {
    try {
      await PlatformServices.setConferenceRegistrationOpenV14(eventId: eventId, open: !open);
      await _load();
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _friendly(Object error) {
    final raw = error.toString();
    if (raw.contains('CONFERENCE_CAPACITY_REACHED')) return 'ظرفیت همایش تکمیل شده است.';
    if (raw.contains('CONFERENCE_REGISTRATION_CLOSED')) return 'ثبت‌نام این همایش بسته است.';
    if (raw.contains('CONFERENCE_CANCELLATION_CLOSED')) return 'مهلت لغو ثبت‌نام این همایش به پایان رسیده است.';
    if (raw.contains('CONFERENCE_ALREADY_CHECKED_IN')) return 'پس از ثبت ورود، امکان لغو ثبت‌نام وجود ندارد.';
    if (raw.contains('CONFERENCE_PAID_TICKET_CANCELLATION_NOT_ENABLED')) return 'لغو بلیت پولی تا اتصال فرایند بازپرداخت فعال نیست.';
    if (raw.contains('CONFERENCE_CHECKIN_FORBIDDEN')) return 'فقط میزبان، نیروی اجرایی مجاز یا مدیر می‌تواند ورود را ثبت کند.';
    if (raw.contains('CONFERENCE_REGISTRATION_NOT_FOUND')) return 'کد ثبت‌نام معتبر نیست.';
    return raw.replaceFirst('Exception: ', '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('همایش و رویداد بزرگ'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [
          if (AppConfig.useSupabase) IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: AppConfig.useSupabase ? _buildRemote() : _buildDemo(),
    );
  }

  Widget _buildRemote() {
    if (_loading && _conferences.isEmpty && _myRegistrations.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _conferences.isEmpty) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: PatoghTheme.muted),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('تلاش دوباره')),
        ]),
      ));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF18304A), Color(0xFF20263B)]),
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(Icons.co_present_rounded, color: PatoghTheme.orange, size: 36),
              SizedBox(height: 10),
              Text('ثبت‌نام و مدیریت همایش', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              SizedBox(height: 6),
              Text('فهرست همایش‌های منتشرشده، ظرفیت ثبت‌نام، برنامه، سخنرانان و کد بلیت از سرور خوانده می‌شود. کنترل ورود برای میزبان و نیروی اجرایی مجاز است.', style: TextStyle(color: Color(0xFFE0E4EE), fontSize: 11, height: 1.7)),
            ]),
          ),
          const SizedBox(height: 18),
          if (_myRegistrations.isNotEmpty) ...[
            const Text('بلیت‌های من', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            const SizedBox(height: 8),
            ..._myRegistrations.map(_registrationCard),
            const SizedBox(height: 12),
          ],
          Row(children: [
            const Expanded(child: Text('همایش‌های فعال', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
            if (_conferences.any((conference) => conference['can_checkin'] == true))
              OutlinedButton.icon(onPressed: _checkinDialog, icon: const Icon(Icons.qr_code_scanner_rounded, size: 18), label: const Text('کنترل ورود')),
          ]),
          const SizedBox(height: 8),
          if (_conferences.isEmpty) const Padding(
            padding: EdgeInsets.all(26),
            child: Text('همایش منتشرشده‌ای برای ثبت‌نام وجود ندارد.', textAlign: TextAlign.center, style: TextStyle(color: PatoghTheme.muted)),
          ),
          ..._conferences.map(_conferenceCard),
        ],
      ),
    );
  }

  Widget _registrationCard(Map<String, dynamic> registration) {
    final code = '${registration['registration_code'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: const Color(0xFF19271F), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        const Icon(Icons.confirmation_number_rounded, color: PatoghTheme.green),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${registration['title'] ?? 'همایش'}', style: const TextStyle(fontWeight: FontWeight.w800)),
          Text('${registration['date_label'] ?? ''} • ${registration['ticket_title'] ?? 'بلیت عادی'}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
          Text('کد: $code', style: const TextStyle(color: PatoghTheme.green, fontWeight: FontWeight.w900)),
        ])),
        IconButton(onPressed: () async {
          await Clipboard.setData(ClipboardData(text: code));
          if (mounted) _message('کد بلیت کپی شد.');
        }, icon: const Icon(Icons.copy_rounded)),
        if ((registration['ticket_price'] as num?)?.toInt() == 0 &&
            registration['checked_in_at'] == null &&
            const {'booking_open', 'full'}.contains(registration['event_lifecycle_status']))
          IconButton(
            tooltip: 'لغو ثبت‌نام',
            onPressed: () => _cancelRegistration(registration),
            icon: const Icon(Icons.event_busy_rounded, color: PatoghTheme.orange),
          ),
      ]),
    );
  }

  Widget _conferenceCard(Map<String, dynamic> conference) {
    final eventId = '${conference['event_id'] ?? ''}';
    final capacity = (conference['capacity'] as num?)?.toInt() ?? 0;
    final registered = (conference['registered'] as num?)?.toInt() ?? 0;
    final progress = capacity <= 0 ? 0.0 : (registered / capacity).clamp(0.0, 1.0);
    final tiers = (conference['ticket_tiers'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final speakers = (conference['speakers'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final sessions = (conference['sessions'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final myRegistration = conference['my_registration'] is Map ? Map<String, dynamic>.from(conference['my_registration']) : null;
    final canManage = conference['can_manage'] == true;
    final canCheckin = conference['can_checkin'] == true;
    final registrationOpen = conference['registration_open'] == true;
    final legacyPrice = (conference['price'] as num?)?.toInt() ?? 0;
    final pricingChecked = conference['pricing_checked'] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${conference['title'] ?? 'همایش'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text('${conference['city'] ?? ''} • ${conference['date_label'] ?? ''} • ${conference['time_label'] ?? ''}', style: const TextStyle(color: Color(0xFFC2C9D9))),
        if ('${conference['description'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${conference['description']}', style: const TextStyle(color: Color(0xFFD0D5E2), height: 1.6, fontSize: 11)),
        ],
        const SizedBox(height: 12),
        LinearProgressIndicator(value: progress, minHeight: 8, borderRadius: BorderRadius.circular(20), backgroundColor: const Color(0xFF2A314A), color: PatoghTheme.orange),
        const SizedBox(height: 6),
        Text('$registered ثبت‌نام از $capacity ظرفیت', style: const TextStyle(fontSize: 11)),
        const SizedBox(height: 8),
        Wrap(spacing: 7, runSpacing: 7, children: [
          if (conference['certificate_enabled'] == true) const Chip(label: Text('گواهی حضور')),
          if (conference['sponsor_booths_enabled'] == true) const Chip(label: Text('غرفه اسپانسر')),
          if (!registrationOpen) const Chip(label: Text('ثبت‌نام بسته')),
        ]),
        if (speakers.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('سخنرانان: ${speakers.map((s) => '${s['name'] ?? ''}').join(' • ')}', style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11)),
        ],
        if (sessions.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('برنامه همایش', style: TextStyle(fontWeight: FontWeight.w800)),
          ...sessions.take(5).map((s) => Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text('• ${s['title'] ?? ''} ${s['room_label'] == null ? '' : '— ${s['room_label']}'}', style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11)),
          )),
        ],
        if (myRegistration != null) ...[
          const SizedBox(height: 12),
          Text('ثبت‌نام شما: ${myRegistration['registration_code'] ?? ''}', style: const TextStyle(color: PatoghTheme.green, fontWeight: FontWeight.w900)),
        ] else if (registrationOpen && registered < capacity) ...[
          const SizedBox(height: 12),
          if (tiers.isEmpty)
            FilledButton(onPressed: _loading || (AppConfig.useSupabase && !pricingChecked) || legacyPrice > 0 ? null : () => _register(eventId), child: Text(!pricingChecked && AppConfig.useSupabase ? 'بررسی تعرفه' : legacyPrice > 0 ? 'پرداخت بلیت هنوز فعال نیست' : 'ثبت‌نام در همایش (رایگان)'))
          else
            ...tiers.map((tier) {
              final price = (tier['price'] as num?)?.toInt() ?? 0;
              final tierId = '${tier['id'] ?? ''}';
              final market = tier['market_assessment'] is Map ? Map<String, dynamic>.from(tier['market_assessment'] as Map) : null;
              final marketLabel = market == null ? 'هنوز ارزیابی نشده' : switch ('${market['market_position'] ?? ''}') {
                'below_market_range' => 'پایین‌تر از بازه بازار',
                'within_market_range' => 'در بازه بازار',
                'above_market_range' => 'بالاتر از بازه بازار',
                'official_tariff_documented' => 'تعرفه رسمی مستند',
                'free_or_sponsored' => 'رایگان / با حمایت',
                'insufficient_data' => 'نمونه معتبر کافی وجود ندارد',
                _ => 'وضعیت بازار مشخص نشده است',
              }; 
              return Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  OutlinedButton(
                    onPressed: _loading || (AppConfig.useSupabase && !pricingChecked) || price > 0 ? null : () => _register(eventId, tierId: tierId),
                    child: Text(price > 0 ? '${tier['title']} • ${price} تومان • ${marketLabel} (پرداخت غیرفعال)' : 'ثبت‌نام • ${tier['title']} (رایگان)'),
                  ),
                  if (market != null) Padding(padding: const EdgeInsets.only(right: 8, bottom: 4), child: Text(
                    'نمونه: ${market['sample_count'] ?? 0} منبع • میانه: ${market['median_amount'] ?? '—'} تومان • بازه: ${market['p25'] ?? '—'} تا ${market['p75'] ?? '—'} تومان • اطمینان: ${market['confidence'] ?? '—'}${market['public_note'] == null ? '' : ' • ${market['public_note']}'}${market['admin_decision'] == null ? '' : ' • تصمیم ادمین: ${market['admin_decision']}'}',
                    style: const TextStyle(color: Colors.white54, fontSize: 10),
                  )),
                ]),
              );
            }),
        ],
        if (canCheckin) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _checkinDialog, icon: const Icon(Icons.qr_code_scanner_rounded), label: const Text('ثبت ورود شرکت‌کنندگان')),
        ],
        if (canManage) ...[
          Wrap(spacing: 6, runSpacing: 4, children: [
            TextButton(onPressed: () => _addSpeaker(eventId), child: const Text('افزودن سخنران')),
            TextButton(onPressed: () => _addSession(eventId), child: const Text('افزودن برنامه')),
            TextButton(onPressed: () => _addFreeTicket(eventId), child: const Text('افزودن نوع بلیت / تعرفه')),
            TextButton(onPressed: () => _toggleRegistration(eventId, registrationOpen), child: Text(registrationOpen ? 'بستن ثبت‌نام' : 'بازکردن ثبت‌نام')),
          ]),
        ],
      ]),
    );
  }

  Widget _buildDemo() {
    return AnimatedBuilder(
      animation: v9State,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF18304A), Color(0xFF20263B)]), borderRadius: BorderRadius.circular(24)),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(Icons.co_present_rounded, color: PatoghTheme.orange, size: 36),
              SizedBox(height: 10),
              Text('ثبت‌نام و مدیریت همایش', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              SizedBox(height: 6),
              Text('ثبت‌نام، بلیت چندسطحی، کنترل ورود، برنامه جلسات، سخنران، غرفه اسپانسر و گواهی حضور.', style: TextStyle(color: Color(0xFFE0E4EE), fontSize: 11, height: 1.7)),
            ]),
          ),
          const SizedBox(height: 18),
          ...v9State.conferences.map((conference) {
            final progress = conference.capacity == 0 ? 0.0 : (conference.registered / conference.capacity).clamp(0.0, 1.0);
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(conference.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text('${conference.city} • ${conference.dateLabel}', style: const TextStyle(color: Color(0xFFC2C9D9))),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progress, minHeight: 9, borderRadius: BorderRadius.circular(20), backgroundColor: const Color(0xFF2A314A), color: PatoghTheme.orange),
                const SizedBox(height: 7),
                Text('${conference.registered} ثبت‌نام از ${conference.capacity} ظرفیت', style: const TextStyle(fontSize: 11)),
                const SizedBox(height: 12),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  ...conference.ticketTiers.map((tier) => Chip(label: Text('بلیت $tier'))),
                  if (conference.certificateEnabled) const Chip(label: Text('گواهی حضور')),
                  if (conference.sponsorBoothsEnabled) const Chip(label: Text('غرفه اسپانسر')),
                ]),
                const SizedBox(height: 10),
                Text('برنامه: ${conference.speakers.join(' • ')}', style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11, height: 1.7)),
              ]),
            );
          }),
        ],
      ),
    );
  }
}
