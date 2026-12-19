import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class VenueBookingRequestsPage extends StatefulWidget {
  final bool incoming;
  const VenueBookingRequestsPage({super.key, required this.incoming});

  @override
  State<VenueBookingRequestsPage> createState() => _VenueBookingRequestsPageState();
}

class _VenueBookingRequestsPageState extends State<VenueBookingRequestsPage> {
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _eligibleEvents = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      if (widget.incoming) {
        final rows = await PlatformServices.fetchIncomingVenueBookingRequestsV15();
        if (mounted) setState(() { _rows = rows; _eligibleEvents = []; _loading = false; });
      } else {
        final values = await Future.wait([
          PlatformServices.fetchOutgoingVenueBookingRequestsV15(),
          PlatformServices.fetchEventsEligibleForVenueRequestV15(),
        ]);
        if (mounted) setState(() {
          _rows = values[0] as List<Map<String, dynamic>>;
          _eligibleEvents = values[1] as List<Map<String, dynamic>>;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  String _status(String value) => switch (value) {
    'pending' => 'در انتظار پاسخ میزبان',
    'accepted' => 'تأیید شده',
    'rejected' => 'رد شده',
    'cancelled' => 'لغو شده',
    _ => value,
  };

  Future<void> _respond(Map<String, dynamic> row, String decision) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(decision == 'accept' ? 'تأیید درخواست میزبانی' : 'رد درخواست میزبانی'),
        content: TextField(
          controller: note,
          maxLines: 3,
          maxLength: 1000,
          decoration: InputDecoration(
            labelText: decision == 'accept' ? 'توضیح برای برگزارکننده (اختیاری)' : 'دلیل رد درخواست (پیشنهادی)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بازگشت')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(decision == 'accept' ? 'تأیید و رزرو مکان' : 'ثبت رد درخواست')),
        ],
      ),
    );
    if (confirmed != true) { note.dispose(); return; }
    try {
      await PlatformServices.respondVenueBookingRequestV15(
        requestId: '${row['id']}', decision: decision, note: note.text,
      );
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(decision == 'accept' ? 'مکان با موفقیت برای این رویداد رزرو شد.' : 'درخواست رد شد و برگزارکننده مطلع شد.'),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      note.dispose();
    }
  }

  Future<void> _withdrawAccepted(Map<String, dynamic> row) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پس‌گرفتن پذیرش مکان'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('این کار فقط پیش از انتشار عمومی رویداد و پیش از ثبت رزرو شرکت‌کنندگان ممکن است. پس از آن، میزبان نمی‌تواند یک‌طرفه مکان را از رویداد جدا کند.'),
          const SizedBox(height: 8),
          TextField(controller: note, maxLines: 2, maxLength: 1000,
            decoration: const InputDecoration(labelText: 'توضیح برای برگزارکننده (اختیاری)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بازگشت')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('پس‌گرفتن پذیرش')),
        ],
      ),
    );
    if (confirmed != true) { note.dispose(); return; }
    try {
      await PlatformServices.withdrawVenueBookingRequestV15(
        requestId: '${row['id']}', note: note.text,
      );
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      note.dispose();
    }
  }

  Future<void> _cancel(Map<String, dynamic> row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('لغو درخواست مکان'),
        content: Text(row['status'] == 'accepted'
            ? 'با لغو این درخواست، مکان از رویداد جدا می‌شود. این کار فقط پیش از انتشار عمومی و ثبت رزرو شرکت‌کنندگان ممکن است. ادامه می‌دهی؟'
            : 'درخواست در انتظار پاسخ لغو شود؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بازگشت')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('لغو درخواست')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await PlatformServices.cancelVenueBookingRequestV15(requestId: '${row['id']}');
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _requestVenueForUnassignedEvent() async {
    if (_eligibleEvents.isEmpty) return;
    String? eventId;
    final chosen = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
        title: const Text('انتخاب رویداد بدون مکان'),
        content: DropdownButtonFormField<String>(
          value: eventId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'رویداد'),
          items: _eligibleEvents.map((e) => DropdownMenuItem(
            value: '${e['event_id']}',
            child: Text('${e['event_title']} • ${e['event_date']} ${e['event_time']}',
              overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: (v) => setLocal(() => eventId = v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: eventId == null ? null : () => Navigator.pop(ctx, true),
            child: const Text('انتخاب مکان')),
        ],
      )),
    );
    if (chosen == true && eventId != null) {
      final event = _eligibleEvents.firstWhere((e) => '${e['event_id']}' == eventId);
      await _requestAnotherVenue(event);
    }
  }

  Future<void> _requestAnotherVenue(Map<String, dynamic> row) async {
    try {
      final venues = await PlatformServices.fetchPublicBookableVenuesV15(limit: 200);
      if (!mounted) return;
      if (venues.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('در حال حاضر مکان فعال دیگری برای درخواست وجود ندارد.')));
        return;
      }
      String? venueId;
      String? spaceId;
      List<Map<String, dynamic>> spaces = [];
      int duration = 120;
      Map<String, dynamic>? venuePricing;
      bool venuePricingLoading = false;
      final note = TextEditingController();
      final selected = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
          title: const Text('درخواست از میزبان دیگر'),
          content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: venueId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'مکان میزبان'),
                items: venues.map((v) => DropdownMenuItem(
                  value: '${v['id']}',
                  child: Text('${v['name']} • ${v['city']} • ${v['venue_type_title'] ?? ''}', overflow: TextOverflow.ellipsis),
                )).toList(),
                onChanged: (v) async {
                  if (v == null) return;
                  setLocal(() { venueId = v; spaceId = null; spaces = []; venuePricing = null; venuePricingLoading = true; });
                  try {
                    final fetched = await PlatformServices.fetchPublicBookableVenueSpacesV15(v);
                    setLocal(() => spaces = fetched);
                  } catch (_) {}
                  try {
                    final price = await PlatformServices.fetchVenueServicePricingForOrganizerV15(v);
                    setLocal(() { venuePricing = price; venuePricingLoading = false; });
                  } catch (_) { setLocal(() => venuePricingLoading = false); }
                },
              ),
              if (venuePricingLoading) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator(minHeight: 2)),
              if (!venuePricingLoading && venueId != null && venuePricing != null) _venuePricingQuote(venuePricing!),
              if (!venuePricingLoading && venueId != null && venuePricing == null) const Text('تعرفه مکان دریافت نشد؛ پیش از تأیید درخواست، شرایط مالی را با میزبان روشن کنید.', style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 11)),
              if (spaces.isNotEmpty) DropdownButtonFormField<String>(
                value: spaceId ?? '__whole__',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'سالن / فضا'),
                items: [
                  const DropdownMenuItem(value: '__whole__', child: Text('کل مکان')),
                  ...spaces.map((sp) => DropdownMenuItem(value: '${sp['id']}', child: Text('${sp['name']} • ${sp['capacity_max']} نفر'))),
                ],
                onChanged: (v) => setLocal(() => spaceId = v == '__whole__' ? null : v),
              ),
              DropdownButtonFormField<int>(
                value: duration,
                decoration: const InputDecoration(labelText: 'مدت زمان'),
                items: const [
                  DropdownMenuItem(value: 60, child: Text('۱ ساعت')),
                  DropdownMenuItem(value: 90, child: Text('۱٫۵ ساعت')),
                  DropdownMenuItem(value: 120, child: Text('۲ ساعت')),
                  DropdownMenuItem(value: 180, child: Text('۳ ساعت')),
                  DropdownMenuItem(value: 240, child: Text('۴ ساعت')),
                  DropdownMenuItem(value: 360, child: Text('۶ ساعت')),
                ],
                onChanged: (v) { if (v != null) setLocal(() => duration = v); },
              ),
              TextField(controller: note, maxLines: 2, maxLength: 1000,
                decoration: const InputDecoration(labelText: 'پیام برای میزبان (اختیاری)')),
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
            FilledButton(onPressed: venueId == null ? null : () => Navigator.pop(ctx, true), child: const Text('ارسال درخواست')),
          ],
        )),
      );
      if (selected == true && venueId != null) {
        await PlatformServices.createVenueBookingRequestV15(
          eventId: '${row['event_id']}', venueId: venueId!,
          venueSpaceId: spaceId, durationMinutes: duration, note: note.text,
        );
        await _load();
      }
      note.dispose();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget _venuePricingQuote(Map<String, dynamic> pricing) {
    if (pricing['available'] != true) {
      return Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFF252018), borderRadius: BorderRadius.circular(12)),
        child: Text('${pricing['message'] ?? 'تعرفه عمومی ثبت نشده است.'} شرایط مالی را پیش از پذیرش نهایی با میزبان توافق کنید.', style: const TextStyle(color: const Color(0xFFEEDCA6), fontSize: 11, height: 1.5)));
    }
    final market = pricing['market_assessment'] is Map ? Map<String, dynamic>.from(pricing['market_assessment'] as Map) : null;
    final position = '${market?['market_position'] ?? ''}';
    final marketLabel = switch (position) {
      'below_market_range' => 'پایین‌تر از بازه نمونه‌های بازار',
      'within_market_range' => 'در بازه نمونه‌های بازار',
      'above_market_range' => 'بالاتر از بازه نمونه‌های بازار',
      'official_tariff_documented' => 'تعرفه رسمی مستند',
      'free_or_sponsored' => 'رایگان / با حمایت',
      _ => 'هنوز ارزیابی بازار نشده',
    };
    final basis = switch ('${pricing['price_basis'] ?? ''}') {
      'official_tariff' => 'تعرفه رسمی مستند', 'self_set' => 'قیمت‌گذاری میزبان',
      'free' => 'رایگان', 'sponsored' => 'با حمایت', 'cost_recovery' => 'پوشش هزینه',
      'negotiable' => 'توافقی', _ => 'تعرفه میزبان',
    };
    final decisionLabel = switch ('${market?['admin_decision'] ?? ''}') {
      'accepted' => 'پذیرفته‌شده توسط ادمین', 'request_revision' => 'نیازمند اصلاح',
      'flagged' => 'علامت‌گذاری برای بررسی', 'not_applicable' => 'مقایسه قابل اعمال نیست', _ => '',
    };
    final unit = switch ('${pricing['price_unit'] ?? 'per_event'}') {
      'per_hour' => 'هر ساعت', 'per_person' => 'هر نفر', 'per_session' => 'هر جلسه',
      'per_month' => 'هر ماه', 'per_item' => 'هر قلم', 'per_group' => 'هر گروه', _ => 'کل رزرو / رویداد',
    };
    return Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: const Color(0xFF17231F), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF365E4A))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('تعرفه اعلام‌شده میزبان', style: TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text('${pricing['title'] ?? 'استفاده از مکان'} • $basis', style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text(pricing['price_amount'] == 0 ? 'رایگان' : '${pricing['price_amount']} تومان • $unit', style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900)),
        if (pricing['min_price'] != null || pricing['max_price'] != null) Text('بازه: ${pricing['min_price'] ?? '—'} تا ${pricing['max_price'] ?? '—'} تومان', style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text('ارزیابی بازار: $marketLabel', style: const TextStyle(color: PatoghTheme.orange, fontSize: 11)),
        if (decisionLabel.isNotEmpty) Text('تصمیم ادمین: $decisionLabel', style: const TextStyle(color: Colors.white54, fontSize: 10)),
        if (market?['median_amount'] != null) Text('میانه نمونه‌ها: ${market?['median_amount']} تومان • ${market?['sample_count']} منبع', style: const TextStyle(color: Colors.white60, fontSize: 10)),
        if (market?['p25'] != null && market?['p75'] != null) Text('بازه میانی: ${market?['p25']} تا ${market?['p75']} تومان', style: const TextStyle(color: Colors.white60, fontSize: 10)),
        if (pricing['official_tariff_reference']?.toString().isNotEmpty == true) Text('مرجع تعرفه: ${pricing['official_tariff_issuer']} • ${pricing['official_tariff_reference']} • اثر از ${pricing['official_tariff_effective_at'] ?? 'تاریخ ثبت‌نشده'}', style: const TextStyle(color: Colors.white60, fontSize: 10)),
        ...((pricing['included_items'] as List? ?? const []).map((item) => Text('شامل: $item', style: const TextStyle(color: Colors.white70, fontSize: 10)))),
        ...((pricing['mandatory_fees'] as List? ?? const []).whereType<Map>().map((fee) => Text('هزینه الزامی جداگانه: ${fee['title'] ?? ''} • ${fee['amount'] ?? 'متغیر'}', style: const TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10)))),
        if (pricing['public_note']?.toString().isNotEmpty == true) Text('${pricing['public_note']}', style: const TextStyle(color: Colors.white70, fontSize: 10)),
      ]));
  }

  Widget _hostCard(Map<String, dynamic> row) {
    final status = '${row['status']}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${row['event_title'] ?? 'رویداد'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 5),
          Text('برگزارکننده: ${row['organizer_name'] ?? '—'}'),
          Text('زمان: ${row['event_date'] ?? ''} • ${row['event_time'] ?? ''}'),
          Text('ظرفیت: ${row['event_capacity'] ?? 0} نفر • مدت: ${row['duration_minutes'] ?? 120} دقیقه'),
          if (row['space_name'] != null) Text('فضای درخواستی: ${row['space_name']}'),
          if ('${row['note'] ?? ''}'.trim().isNotEmpty) Text('پیام برگزارکننده: ${row['note']}'),
          const SizedBox(height: 8),
          Row(children: [
            const Text('وضعیت: '),
            Text(_status(status), style: TextStyle(
              color: status == 'pending' ? PatoghTheme.orange : status == 'accepted' ? PatoghTheme.green : Colors.white70,
              fontWeight: FontWeight.w900)),
          ]),
          if (status == 'pending') Wrap(spacing: 8, children: [
            FilledButton.icon(onPressed: () => _respond(row, 'accept'),
              icon: const Icon(Icons.check), label: const Text('تأیید و رزرو')),
            OutlinedButton.icon(onPressed: () => _respond(row, 'reject'),
              icon: const Icon(Icons.close), label: const Text('رد درخواست')),
          ]),
          if (status == 'accepted' &&
              const {'submitted','approved'}.contains('${row['event_lifecycle_status']}'))
            OutlinedButton.icon(
              onPressed: () => _withdrawAccepted(row),
              icon: const Icon(Icons.undo_rounded),
              label: const Text('پس‌گرفتن پذیرش مکان'),
            ),
        ]),
      ),
    );
  }

  Widget _organizerCard(Map<String, dynamic> row) {
    final status = '${row['status']}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${row['event_title'] ?? 'رویداد'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 5),
          Text('میزبان: ${row['venue_name'] ?? ''} • ${row['venue_type_title'] ?? ''}'),
          Text('موقعیت: ${row['venue_city'] ?? ''}'),
          if (row['space_name'] != null) Text('سالن: ${row['space_name']}'),
          Text('زمان: ${row['event_date'] ?? ''} • ${row['event_time'] ?? ''}'),
          Text('مدت: ${row['duration_minutes'] ?? 120} دقیقه • ظرفیت: ${row['event_capacity'] ?? 0} نفر'),
          const SizedBox(height: 8),
          Row(children: [
            const Text('وضعیت: '),
            Text(_status(status), style: TextStyle(
              color: status == 'pending' ? PatoghTheme.orange : status == 'accepted' ? PatoghTheme.green : Colors.white70,
              fontWeight: FontWeight.w900)),
          ]),
          if ('${row['host_response_note'] ?? ''}'.trim().isNotEmpty)
            Text('پاسخ میزبان: ${row['host_response_note']}'),
          if (status == 'accepted' && '${row['exact_address'] ?? ''}'.isNotEmpty)
            Text('نشانی تأییدشده: ${row['exact_address']}', style: const TextStyle(color: PatoghTheme.green)),
          if (status == 'pending' ||
              (status == 'accepted' && const {'submitted','approved','rejected'}.contains('${row['event_lifecycle_status']}')))
            OutlinedButton.icon(onPressed: () => _cancel(row),
              icon: const Icon(Icons.cancel_outlined), label: const Text('لغو درخواست مکان')),
          if ((status == 'rejected' || status == 'cancelled') &&
              const {'submitted','approved'}.contains('${row['event_lifecycle_status']}'))
            OutlinedButton.icon(onPressed: () => _requestAnotherVenue(row),
              icon: const Icon(Icons.add_location_alt_outlined), label: const Text('درخواست از میزبان دیگر')),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.incoming ? 'درخواست‌های میزبانی' : 'درخواست‌های مکان من'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading ? const Center(child: CircularProgressIndicator())
          : _error != null ? Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                TextButton(onPressed: _load, child: const Text('تلاش دوباره')),
              ])))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(widget.incoming
                      ? 'درخواست‌های ارسال‌شده از سوی برگزارکنندگان برای مکان‌های تأییدشده شما. با پذیرش، مکان به رویداد متصل و بازه زمانی رزرو می‌شود.'
                      : 'وضعیت درخواست‌های ارسالی شما. نشانی دقیق مکان فقط پس از پذیرش میزبان نمایش داده می‌شود.',
                    style: const TextStyle(color: Colors.white70, height: 1.6)),
                  const SizedBox(height: 12),
                  if (!widget.incoming && _eligibleEvents.isNotEmpty)
                    FilledButton.icon(
                      onPressed: _requestVenueForUnassignedEvent,
                      icon: const Icon(Icons.add_location_alt_rounded),
                      label: Text('درخواست مکان برای رویداد بدون میزبان (${_eligibleEvents.length})'),
                    ),
                  if (_rows.isEmpty && (widget.incoming || _eligibleEvents.isEmpty)) const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('درخواستی ثبت نشده است.', textAlign: TextAlign.center),
                  ),
                  ..._rows.map((row) => widget.incoming ? _hostCard(row) : _organizerCard(row)),
                ],
              ),
            ),
    );
  }
}
