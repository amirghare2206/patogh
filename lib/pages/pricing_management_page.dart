import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class PricingManagementPage extends StatefulWidget {
  final String role;
  const PricingManagementPage({super.key, required this.role});
  @override
  State<PricingManagementPage> createState() => _PricingManagementPageState();
}

class _PricingManagementPageState extends State<PricingManagementPage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _events = [];
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _compensations = [];
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _venues = [];
  String? _venueId;
  String? _eventId;
  String? _coordinatorId;
  String _subjectType = 'event';
  String _basis = 'self_set';
  String _unit = 'per_person';
  String _compType = 'in_kind';
  String _discountType = 'percent';
  final _title = TextEditingController();
  final _category = TextEditingController();
  final _amount = TextEditingController(text: '0');
  final _minPrice = TextEditingController();
  final _maxPrice = TextEditingController();
  final _discountMinQuantity = TextEditingController(text: '1');
  final _discountMinPurchase = TextEditingController(text: '0');
  final _discountMaxRedemptions = TextEditingController();
  final _discountStartsAt = TextEditingController();
  final _discountEndsAt = TextEditingController();
  final _included = TextEditingController();
  final _mandatoryFees = TextEditingController();
  final _publicNote = TextEditingController();
  final _tariffIssuer = TextEditingController();
  final _tariffRef = TextEditingController();
  final _tariffEffectiveAt = TextEditingController();
  final _discountCode = TextEditingController();
  final _discountPercent = TextEditingController();
  final _cashAmount = TextEditingController(text: '0');
  final _inKind = TextEditingController();
  final _inKindValue = TextEditingController(text: '0');

  bool get _isCoordinator => widget.role == 'coordinator';
  bool get _isVenue => widget.role == 'venue';
  String get _roleLabel => _isCoordinator ? 'هماهنگ‌کننده' : _isVenue ? 'میزبان' : 'برگزارکننده';

  @override
  void initState() {
    super.initState();
    if (_isVenue) _subjectType = 'venue_service';
    _load();
  }

  @override
  void dispose() {
    _title.dispose(); _category.dispose(); _amount.dispose(); _minPrice.dispose(); _maxPrice.dispose();
    _discountMinQuantity.dispose(); _discountMinPurchase.dispose(); _discountMaxRedemptions.dispose(); _discountStartsAt.dispose(); _discountEndsAt.dispose(); _included.dispose(); _mandatoryFees.dispose(); _publicNote.dispose();
    _tariffIssuer.dispose(); _tariffRef.dispose(); _tariffEffectiveAt.dispose(); _discountCode.dispose(); _discountPercent.dispose();
    _cashAmount.dispose(); _inKind.dispose(); _inKindValue.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        PlatformServices.fetchMyRoleOperationsV14(widget.role),
        PlatformServices.fetchMyPricingOffersV15(),
        PlatformServices.fetchMyCoordinatorCompensationsV15(),
        if (_isVenue) PlatformServices.fetchMyVenueLocationsV15(),
      ]);
      final ops = Map<String, dynamic>.from(results[0] as Map);
      if (!mounted) return;
      setState(() {
        _events = (ops['events'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _offers = (results[1] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _compensations = (results[2] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        if (_isVenue && results.length > 3) {
          _venues = (results[3] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          if (_venueId == null && _venues.isNotEmpty) _venueId = '${_venues.first['id']}';
        }
        if (_eventId == null && _events.isNotEmpty) _eventId = '${_events.first['id']}';
      });
      if (!_isCoordinator && _eventId != null) await _loadStaff(_eventId!);
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _loadStaff(String eventId) async {
    try {
      final rows = await PlatformServices.fetchEventCompensationCandidatesV15(eventId);
      if (mounted) setState(() {
        _staff = rows;
        if (_coordinatorId != null && !_staff.any((r) => '${r['user_id']}' == _coordinatorId)) _coordinatorId = null;
      });
    } catch (_) { if (mounted) setState(() => _staff = []); }
  }

  String _marketLabel(Map<String, dynamic> offer) {
    final market = offer['market'] is Map ? Map<String, dynamic>.from(offer['market'] as Map) : null;
    if (market == null) return 'هنوز ارزیابی نشده';
    return switch ('${market['market_position'] ?? ''}') {
      'below_market_range' => 'پایین‌تر از بازه بازار',
      'within_market_range' => 'در بازه بازار',
      'above_market_range' => 'بالاتر از بازه بازار',
      'official_tariff_documented' => 'تعرفه رسمی مستند',
      'free_or_sponsored' => 'رایگان / با حمایت',
      _ => 'نمونه معتبر کافی نیست',
    };
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  Future<void> _saveOffer() async {
    final eventId = _eventId;
    final subjectId = _isVenue && _subjectType == 'venue_service' ? _venueId : eventId;
    final amount = int.tryParse(_amount.text.replaceAll(',', '').trim());
    final discount = int.tryParse(_discountPercent.text.trim());
    if (subjectId == null || (_subjectType != 'venue_service' && eventId == null) || amount == null || amount < 0 || _title.text.trim().length < 2 || _category.text.trim().length < 2) {
      _message(_subjectType == 'venue_service' ? 'مکان، عنوان، دسته خدمت و مبلغ معتبر را وارد کن.' : 'رویداد، عنوان، دسته خدمت و مبلغ معتبر را وارد کن.'); return;
    }
    if (_discountType == 'percent' && discount != null && discount > 100) { _message('درصد تخفیف نمی‌تواند بیشتر از ۱۰۰ باشد.'); return; }
    try {
      final existing = _offers.where((o) => o['owner_role'] == widget.role && o['subject_type'] == _subjectType && '${o['subject_id']}' == subjectId).toList();
      final offer = await PlatformServices.upsertPricingOfferV15({
        if (existing.isNotEmpty) 'id': existing.first['id'],
        'owner_role': widget.role,
        'subject_type': _subjectType,
        'subject_id': subjectId,
        'title': _title.text.trim(),
        'service_category': _category.text.trim(),
        'price_basis': _basis,
        'price_unit': _unit,
        'price_amount': amount,
        'min_price': _basis == 'negotiable' ? int.tryParse(_minPrice.text.trim()) : null,
        'max_price': _basis == 'negotiable' ? int.tryParse(_maxPrice.text.trim()) : null,
        'official_tariff_issuer': _tariffIssuer.text.trim(),
        'official_tariff_reference': _tariffRef.text.trim(),
        'official_tariff_effective_at': _tariffEffectiveAt.text.trim().isEmpty ? null : _tariffEffectiveAt.text.trim(),
        'included_items': _included.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
        'mandatory_fees': _mandatoryFees.text.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).map((line) {
          final parts = line.split('|');
          return <String, dynamic>{'title': parts.first.trim(), 'amount': parts.length > 1 ? parts.sublist(1).join('|').trim() : 'متغیر'};
        }).toList(),
        'public_note': _publicNote.text.trim(),
        'participant_visible': _subjectType == 'event',
        'status': 'active',
      });
      final code = _discountCode.text.trim();
      if (_subjectType == 'event' && amount > 0 && discount != null && discount > 0) {
        try {
          await PlatformServices.upsertPricingDiscountV15(
            offerId: '${offer['id']}',
            rule: {
            'code': code, 'discount_type': _discountType, 'discount_value': discount,
            'public_code': code.isNotEmpty, 'active': true, 'per_user_limit': 1,
            'min_quantity': int.tryParse(_discountMinQuantity.text.trim()) ?? 1,
            'min_purchase': int.tryParse(_discountMinPurchase.text.trim()) ?? 0,
            'max_redemptions': int.tryParse(_discountMaxRedemptions.text.trim()),
            'starts_at': _discountStartsAt.text.trim().isEmpty ? null : _discountStartsAt.text.trim(),
            'ends_at': _discountEndsAt.text.trim().isEmpty ? null : _discountEndsAt.text.trim(),
            },
          );
        } catch (discountError) {
          _message('تعرفه ذخیره شد، اما ثبت تخفیف انجام نشد: $discountError');
          await _load();
          return;
        }
      } else if (discount != null && discount > 0 && amount == 0) {
        _message('تعرفه رایگان ذخیره شد؛ برای قیمت صفر تخفیف مالی جداگانه ثبت نمی‌شود.');
      }
      _message((amount > 0 || _mandatoryFees.text.trim().isNotEmpty) && _subjectType == 'event'
          ? 'تعرفه و هزینه‌های الزامی ثبت شد؛ نمایش برای شرکت‌کننده فعال است اما رزرو تا اتصال کامل تسویه مسدود می‌ماند.'
          : _subjectType == 'venue_service' ? 'تعرفه مکان ثبت شد؛ برای برگزارکنندگان قابل مشاهده است.' : 'تعرفه ثبت شد.');
      _title.clear(); _category.clear(); _amount.text = '0'; _minPrice.clear(); _maxPrice.clear(); _included.clear(); _mandatoryFees.clear(); _publicNote.clear();
      _tariffIssuer.clear(); _tariffRef.clear(); _tariffEffectiveAt.clear(); _discountCode.clear(); _discountPercent.clear();
      _discountMinQuantity.text = '1'; _discountMinPurchase.text = '0'; _discountMaxRedemptions.clear(); _discountStartsAt.clear(); _discountEndsAt.clear();
      await _load();
    } catch (e) { _message('ثبت تعرفه انجام نشد: $e'); }
  }

  Future<void> _proposeCompensation() async {
    final eventId = _eventId;
    final coordinatorId = _coordinatorId;
    final cash = int.tryParse(_cashAmount.text.replaceAll(',', '').trim()) ?? 0;
    final inKindValue = int.tryParse(_inKindValue.text.replaceAll(',', '').trim()) ?? 0;
    if (eventId == null || coordinatorId == null) { _message('ابتدا رویداد و هماهنگ‌کننده تخصیص‌یافته را انتخاب کن.'); return; }
    try {
      await PlatformServices.proposeCoordinatorCompensationV15(
        eventId: eventId,
        coordinatorUserId: coordinatorId,
        terms: {
          'compensation_type': _compType,
          'cash_amount': cash,
          'in_kind_description': _inKind.text.trim(),
          'estimated_in_kind_value': inKindValue,
          'participant_disclosure': 'هزینه هماهنگی جداگانه‌ای از شرکت‌کننده دریافت نمی‌شود.',
        },
      );
      _message('پیشنهاد برای هماهنگ‌کننده ارسال شد؛ تا پذیرش او توافق قطعی نیست.');
      _cashAmount.text = '0'; _inKind.clear(); _inKindValue.text = '0';
      await _load();
    } catch (e) { _message('ارسال پیشنهاد انجام نشد: $e'); }
  }

  Future<void> _respond(Map<String, dynamic> row, bool accept) async {
    try {
      await PlatformServices.respondCoordinatorCompensationV15(
        compensationId: '${row['id']}', accept: accept,
      );
      _message(accept ? 'شرایط همکاری پذیرفته شد و برای ارزیابی قیمت ثبت شد.' : 'پیشنهاد همکاری رد شد.');
      await _load();
    } catch (e) { _message('ثبت پاسخ انجام نشد: $e'); }
  }

  @override
  Widget build(BuildContext context) {
    final roleOffers = _offers.where((o) => o['owner_role'] == widget.role).toList();
    final proposals = _compensations.where((c) => _isCoordinator
        ? c['coordinator_user_id'] == PlatformServices.currentUserId && c['status'] == 'proposed'
        : c['proposer_user_id'] == PlatformServices.currentUserId).toList();
    return Scaffold(
      appBar: AppBar(title: Text('تعرفه‌ها و شرایط مالی • $_roleLabel'), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))]),
      body: _loading && _events.isEmpty && _compensations.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('اطلاعات مالی دریافت نشد: $_error'))) :
      ListView(padding: const EdgeInsets.all(16), children: [
        const Text('قیمت خدمت، هزینه شرکت‌کننده و جبران خدمات نیروی اجرایی سه موضوع جدا هستند. پاتوق آن‌ها را در یک فاکتور مبهم ادغام نمی‌کند.', style: TextStyle(color: Colors.white70, height: 1.6)),
        if (_isCoordinator) ...[
          const SizedBox(height: 18),
          const Text('پیشنهادهای مالی / غیرنقدی دریافتی', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          if (proposals.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('پیشنهاد در انتظار پاسخ نداری.', style: TextStyle(color: Colors.white60))),
          ...proposals.map((r) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['event_title'] ?? r['event_id']}', style: const TextStyle(fontWeight: FontWeight.w900)),
            Text('نوع: ${r['compensation_type']} • نقدی: ${r['cash_amount']} تومان • ارزش غیرنقدی: ${r['estimated_in_kind_value']} تومان'),
            if ('${r['in_kind_description'] ?? ''}'.isNotEmpty) Text('دریافتی غیرنقدی: ${r['in_kind_description']}'),
            Row(children: [Expanded(child: OutlinedButton(onPressed: () => _respond(r, false), child: const Text('رد پیشنهاد'))), const SizedBox(width: 8), Expanded(child: FilledButton(onPressed: () => _respond(r, true), child: const Text('پذیرش شرایط')))]),
          ])))),
        ] else ...[
          const SizedBox(height: 18),
          Text(_isVenue && _subjectType == 'venue_service' ? 'تعرفه‌گذاری مکان / شعبه' : 'ثبت تعرفه برای رویداد', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          if (_events.isEmpty) const Text('رویداد قابل مدیریت پیدا نشد.', style: TextStyle(color: Colors.white60)),
          if (_events.isNotEmpty) DropdownButtonFormField<String>(value: _eventId, decoration: InputDecoration(labelText: _isVenue && _subjectType == 'venue_service' ? 'رویداد مرتبط (برای پیشنهاد همکاری هماهنگ‌کننده)' : 'رویداد'),
            items: _events.map((e) => DropdownMenuItem(value: '${e['id']}', child: Text('${e['title'] ?? e['id']}', overflow: TextOverflow.ellipsis))).toList(),
            onChanged: (v) { setState(() => _eventId = v); if (v != null) _loadStaff(v); }),
          if (_isVenue) ...[
            DropdownButtonFormField<String>(value: _subjectType, decoration: const InputDecoration(labelText: 'نوع تعرفه میزبان'),
              items: const [DropdownMenuItem(value: 'venue_service', child: Text('تعرفه عمومی اجاره / استفاده از یک مکان')), DropdownMenuItem(value: 'venue_booking', child: Text('توافق اختصاصی برای رویداد پذیرفته‌شده')), DropdownMenuItem(value: 'event', child: Text('قیمت شرکت‌کننده برای رویداد متعلق به میزبان'))], onChanged: (v) => setState(() => _subjectType = v ?? 'venue_service')),
            if (_subjectType == 'venue_service') DropdownButtonFormField<String>(value: _venueId, decoration: const InputDecoration(labelText: 'مکان / شعبه'),
              items: _venues.map((v) => DropdownMenuItem(value: '${v['id']}', child: Text('${v['business_name'] ?? ''} • ${v['name']} • ${v['city']}', overflow: TextOverflow.ellipsis))).toList(),
              onChanged: (v) => setState(() => _venueId = v)),
          ],
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'عنوان تعرفه')),
          TextField(controller: _category, decoration: const InputDecoration(labelText: 'دسته خدمت برای مقایسه بازار')),
          DropdownButtonFormField<String>(value: _basis, decoration: const InputDecoration(labelText: 'مبنای قیمت'),
            items: const [DropdownMenuItem(value: 'self_set', child: Text('تعیین‌شده توسط ارائه‌دهنده')), DropdownMenuItem(value: 'official_tariff', child: Text('تعرفه رسمی')), DropdownMenuItem(value: 'free', child: Text('رایگان')), DropdownMenuItem(value: 'sponsored', child: Text('با حمایت اسپانسر')), DropdownMenuItem(value: 'cost_recovery', child: Text('پوشش هزینه‌ها')), DropdownMenuItem(value: 'negotiable', child: Text('توافقی / شناور'))], onChanged: (v) => setState(() => _basis = v ?? _basis)),
          DropdownButtonFormField<String>(value: _unit, decoration: const InputDecoration(labelText: 'واحد قیمت'),
            items: const [DropdownMenuItem(value: 'per_person', child: Text('هر نفر')), DropdownMenuItem(value: 'per_event', child: Text('هر رویداد')), DropdownMenuItem(value: 'per_hour', child: Text('هر ساعت')), DropdownMenuItem(value: 'per_session', child: Text('هر جلسه')), DropdownMenuItem(value: 'per_month', child: Text('ماهانه')), DropdownMenuItem(value: 'per_item', child: Text('هر قلم')), DropdownMenuItem(value: 'per_order', child: Text('هر سفارش')), DropdownMenuItem(value: 'per_group', child: Text('هر گروه'))], onChanged: (v) => setState(() => _unit = v ?? _unit)),
          TextField(controller: _amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ پایه / مقدار مرجع (تومان)')),
          if (_basis == 'negotiable') ...[
            Row(children: [Expanded(child: TextField(controller: _minPrice, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداقل قیمت'))), const SizedBox(width: 8), Expanded(child: TextField(controller: _maxPrice, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداکثر قیمت')))]),
          ],
          if (_basis == 'official_tariff') ...[
            TextField(controller: _tariffIssuer, decoration: const InputDecoration(labelText: 'مرجع صادرکننده تعرفه')),
            TextField(controller: _tariffRef, decoration: const InputDecoration(labelText: 'شماره / لینک مستند تعرفه')),
            TextField(controller: _tariffEffectiveAt, decoration: const InputDecoration(labelText: 'تاریخ اثرگذاری تعرفه (YYYY-MM-DD)')),
          ],
          TextField(controller: _included, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'موارد شامل قیمت (هر مورد در یک خط)')),
          TextField(controller: _mandatoryFees, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'هزینه‌های اجباری جداگانه (هر خط: عنوان | مبلغ تومان؛ اگر مبلغ متغیر است فقط عنوان)')),
          TextField(controller: _publicNote, maxLines: 2, decoration: const InputDecoration(labelText: 'توضیح برای شرکت‌کننده')),
          if (_subjectType == 'event') ...[
          const Divider(height: 28),
          const Text('کد تخفیف و پیشنهادهای فروش (اختیاری)', style: TextStyle(fontWeight: FontWeight.w800)),
          TextField(controller: _discountCode, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'کد تخفیف (خالی = تخفیف خودکار)')),
          DropdownButtonFormField<String>(value: _discountType, decoration: const InputDecoration(labelText: 'نوع تخفیف'),
            items: const [DropdownMenuItem(value: 'percent', child: Text('درصدی')), DropdownMenuItem(value: 'fixed', child: Text('مبلغ ثابت'))], onChanged: (v) => setState(() => _discountType = v ?? _discountType)),
          TextField(controller: _discountPercent, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: _discountType == 'percent' ? 'درصد تخفیف' : 'مبلغ تخفیف (تومان)')),
          Row(children: [Expanded(child: TextField(controller: _discountMinQuantity, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداقل تعداد (گروهی)'))), const SizedBox(width: 8), Expanded(child: TextField(controller: _discountMinPurchase, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداقل خرید (تومان)')))]),
          Row(children: [Expanded(child: TextField(controller: _discountMaxRedemptions, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'سقف استفاده'))), const SizedBox(width: 8), Expanded(child: TextField(controller: _discountStartsAt, decoration: const InputDecoration(labelText: 'شروع اعتبار (ISO 8601)')))]),
          TextField(controller: _discountEndsAt, decoration: const InputDecoration(labelText: 'پایان اعتبار (ISO 8601)')),
          const Text('با تعیین حداقل تعداد، تخفیف گروهی؛ و با تعیین پایان اعتبار، پیشنهاد محدود / ثبت‌نام زودهنگام قابل تعریف است. فعلاً محاسبه کد پیش‌نمایش است.', style: TextStyle(color: Colors.white54, fontSize: 10, height: 1.5)),
          ],
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: _saveOffer, icon: const Icon(Icons.save_rounded), label: Text(_subjectType == 'event' ? 'ذخیره تعرفه و تخفیف' : 'ذخیره تعرفه')),
          if (_staff.isNotEmpty) ...[
            const Divider(height: 30),
            const Text('پیشنهاد جبران خدمات به هماهنگ‌کننده تخصیص‌یافته', style: TextStyle(fontWeight: FontWeight.w900)),
            DropdownButtonFormField<String>(value: _coordinatorId, decoration: const InputDecoration(labelText: 'هماهنگ‌کننده'),
              items: _staff.map((s) => DropdownMenuItem(value: '${s['user_id']}', child: Text('${s['display_name'] ?? s['name'] ?? s['user_id']} • ${s['staff_role']}'))).toList(),
              onChanged: (v) => setState(() => _coordinatorId = v)),
            DropdownButtonFormField<String>(value: _compType, decoration: const InputDecoration(labelText: 'نوع جبران خدمات'),
              items: const [DropdownMenuItem(value: 'cash', child: Text('نقدی')), DropdownMenuItem(value: 'in_kind', child: Text('غیرنقدی: غذا / نوشیدنی / خدمت')), DropdownMenuItem(value: 'mixed', child: Text('ترکیبی نقدی و غیرنقدی')), DropdownMenuItem(value: 'volunteer', child: Text('داوطلبانه / بدون دریافتی'))], onChanged: (v) => setState(() => _compType = v ?? _compType)),
            if (_compType == 'cash' || _compType == 'mixed') TextField(controller: _cashAmount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ نقدی (تومان)')),
            if (_compType == 'in_kind' || _compType == 'mixed') ...[
              TextField(controller: _inKind, decoration: const InputDecoration(labelText: 'شرح دریافتی غیرنقدی (مثلاً یک وعده غذا و نوشیدنی)')),
              TextField(controller: _inKindValue, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ارزش تخمینی غیرنقدی برای مقایسه بازار (تومان)')),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _proposeCompensation, icon: const Icon(Icons.handshake_outlined), label: const Text('ارسال پیشنهاد برای پذیرش هماهنگ‌کننده')),
          ],
          const Divider(height: 30),
          const Text('تعرفه‌های ثبت‌شده من', style: TextStyle(fontWeight: FontWeight.w900)),
          ...roleOffers.map((o) => ListTile(dense: true, title: Text('${o['title']}'), subtitle: Text('${o['subject_type']} • ${o['price_basis']} • ${o['price_amount']} تومان • ${o['status']} • ${_marketLabel(o)}${(o['assessment'] as Map?)?['public_note'] == null ? '' : ' • ${(o['assessment'] as Map?)?['public_note']}'}'))),
          const Text('تعرفه مثبت رویداد برای شفافیت قابل نمایش است، اما تا اتصال و تأیید درگاه، دکمه رزرو پولی برای شرکت‌کننده غیرفعال می‌ماند. کد تخفیف در این مرحله پیش‌نمایش قیمت است و هنوز سهمیه مصرف آن در تسویه واقعی ثبت نمی‌شود.', style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 11, height: 1.6)),
        ],
      ]),
    );
  }
}
