import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminPricingIntelligencePage extends StatefulWidget {
  const AdminPricingIntelligencePage({super.key});

  @override
  State<AdminPricingIntelligencePage> createState() => _AdminPricingIntelligencePageState();
}

class _AdminPricingIntelligencePageState extends State<AdminPricingIntelligencePage> {
  bool _loading = false;
  String? _error;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await PlatformServices.fetchAdminPricingDashboardV15();
      if (mounted) setState(() => _data = result);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _rows(String key) =>
      (_data[key] as List? ?? const []).whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList();

  String _money(dynamic raw) {
    final value = (raw as num?)?.toInt() ?? 0;
    return '${_faDigits(value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ','))} تومان';
  }

  String _faDigits(String value) => value
      .replaceAll('0', '۰').replaceAll('1', '۱').replaceAll('2', '۲')
      .replaceAll('3', '۳').replaceAll('4', '۴').replaceAll('5', '۵')
      .replaceAll('6', '۶').replaceAll('7', '۷').replaceAll('8', '۸')
      .replaceAll('9', '۹');

  String _role(String value) => switch (value) {
    'venue' => 'میزبان', 'organizer' => 'برگزارکننده', 'coordinator' => 'هماهنگ‌کننده', _ => value,
  };

  String _statusLabel(String value) => switch (value) {
    'pending' => 'در انتظار بررسی', 'active' => 'فعال', 'published' => 'منتشرشده',
    'draft' => 'پیش‌نویس', 'paused' => 'متوقف', 'approved' => 'تأییدشده', 'rejected' => 'ردشده',
    'accepted' => 'پذیرفته‌شده', 'request_revision' => 'نیازمند اصلاح',
    'flagged' => 'علامت‌گذاری‌شده', 'not_applicable' => 'غیرقابل اعمال',
    'unreviewed' => 'بررسی‌نشده', 'insufficient_data' => 'داده ناکافی',
    _ => value,
  };

  String _compensationTypeLabel(String value) => switch (value) {
    'cash' => 'نقدی', 'in_kind' => 'غیرنقدی', 'mixed' => 'ترکیبی',
    'volunteer' => 'داوطلبانه', _ => value,
  };

  String _position(String value) => switch (value) {
    'below_market_range' => 'پایین‌تر از بازه بازار',
    'within_market_range' => 'در بازه بازار',
    'above_market_range' => 'بالاتر از بازه بازار',
    'official_tariff_documented' => 'تعرفه رسمی مستند',
    'free_or_sponsored' => 'رایگان / با حمایت',
    _ => 'داده کافی برای مقایسه نیست',
  };

  String _basisLabel(String value) => switch (value) {
    'official_tariff' => 'تعرفه رسمی مستند', 'self_set' => 'قیمت‌گذاری آزاد',
    'free' => 'رایگان', 'sponsored' => 'با حمایت اسپانسر',
    'cost_recovery' => 'پوشش هزینه', 'negotiable' => 'توافقی / شناور',
    'in_kind' => 'جبران غیرنقدی', _ => value,
  };

  String _unitLabel(String value) => switch (value) {
    'per_person' => 'هر نفر', 'per_event' => 'هر رویداد', 'per_hour' => 'هر ساعت',
    'per_session' => 'هر جلسه', 'per_month' => 'ماهانه', 'per_item' => 'هر قلم',
    'per_order' => 'هر سفارش', 'per_group' => 'هر گروه', _ => value,
  };

  Color _positionColor(String value) => switch (value) {
    'below_market_range' => Colors.lightBlueAccent,
    'within_market_range' => const Color(0xFFAEDCC0),
    'above_market_range' => const Color(0xFFEEDCA6),
    _ => Colors.white70,
  };

  Future<void> _addSample() async {
    final category = TextEditingController();
    final province = TextEditingController();
    final city = TextEditingController();
    final amount = TextEditingController();
    final source = TextEditingController();
    final url = TextEditingController();
    final evidence = TextEditingController();
    final capacityMin = TextEditingController();
    final capacityMax = TextEditingController();
    final duration = TextEditingController();
    String role = 'organizer';
    String unit = 'per_person';
    bool verified = true;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        title: const Text('ثبت نمونه قابل استناد بازار'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(value: role, decoration: const InputDecoration(labelText: 'نقش / عرضه‌کننده'),
            items: const [DropdownMenuItem(value: 'organizer', child: Text('برگزارکننده')), DropdownMenuItem(value: 'venue', child: Text('میزبان')), DropdownMenuItem(value: 'coordinator', child: Text('هماهنگ‌کننده'))], onChanged: (v) => setDialog(() => role = v ?? role)),
          TextField(controller: category, decoration: const InputDecoration(labelText: 'دسته خدمت (مثلاً کارگاه داستان‌نویسی)')),
          DropdownButtonFormField<String>(value: unit, decoration: const InputDecoration(labelText: 'واحد مقایسه'),
            items: const [DropdownMenuItem(value: 'per_person', child: Text('هر نفر')), DropdownMenuItem(value: 'per_event', child: Text('هر رویداد')), DropdownMenuItem(value: 'per_hour', child: Text('هر ساعت')), DropdownMenuItem(value: 'per_session', child: Text('هر جلسه')), DropdownMenuItem(value: 'per_month', child: Text('ماهانه')), DropdownMenuItem(value: 'per_item', child: Text('هر قلم')), DropdownMenuItem(value: 'per_order', child: Text('هر سفارش')), DropdownMenuItem(value: 'per_group', child: Text('هر گروه'))], onChanged: (v) => setDialog(() => unit = v ?? unit)),
          TextField(controller: province, decoration: const InputDecoration(labelText: 'استان / منطقه')),
          TextField(controller: city, decoration: const InputDecoration(labelText: 'شهر')),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ نمونه (تومان)')),
          Row(children: [Expanded(child: TextField(controller: capacityMin, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداقل ظرفیت'))), const SizedBox(width: 8), Expanded(child: TextField(controller: capacityMax, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداکثر ظرفیت')))]),
          TextField(controller: duration, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مدت خدمت به دقیقه (اختیاری)')),
          TextField(controller: source, decoration: const InputDecoration(labelText: 'نام منبع / ارائه‌دهنده')),
          TextField(controller: url, decoration: const InputDecoration(labelText: 'لینک منبع (در صورت وجود)')),
          TextField(controller: evidence, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'شماره سند / شرح مدرک (اگر لینک ندارید)')),
          SwitchListTile(value: verified, onChanged: (v) => setDialog(() => verified = v), title: const Text('نمونه را تأییدشده علامت بزن'), contentPadding: EdgeInsets.zero),
          const Text('فقط نمونه‌های هم‌دسته، هم‌واحد و حداکثر ۱۸۰ روزه در مقایسه استفاده می‌شوند. برای نتیجه قابل اتکا حداقل ۳ نمونه لازم است.', style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.5)),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ثبت نمونه'))],
      ),
    ));
    if (ok == true) {
      try {
        final parsed = int.tryParse(amount.text.replaceAll(',', '').trim());
        if (category.text.trim().length < 2 || source.text.trim().length < 2 || parsed == null || parsed <= 0 || (url.text.trim().isEmpty && evidence.text.trim().length < 5)) throw StateError('دسته، منبع، مبلغ و لینک یا شرح مدرک معتبر را وارد کن.');
        await PlatformServices.addPricingMarketSampleV15({
          'owner_role': role, 'service_category': category.text.trim(), 'price_unit': unit,
          'province': province.text.trim(), 'city': city.text.trim(), 'amount': parsed,
          'capacity_min': int.tryParse(capacityMin.text.trim()), 'capacity_max': int.tryParse(capacityMax.text.trim()),
          'duration_minutes': int.tryParse(duration.text.trim()),
          'source_name': source.text.trim(), 'source_url': url.text.trim(), 'admin_note': evidence.text.trim(), 'verified': verified,
        });
        await _load();
        if (mounted) _message('نمونه بازار ثبت شد.');
      } catch (e) { if (mounted) _message('ثبت نمونه انجام نشد: $e'); }
    }
    category.dispose(); province.dispose(); city.dispose(); amount.dispose(); source.dispose(); url.dispose(); evidence.dispose();
    capacityMin.dispose(); capacityMax.dispose(); duration.dispose();
  }

  Future<void> _verifySample(Map<String, dynamic> sample) async {
    try {
      await PlatformServices.verifyPricingMarketSampleV15(sampleId: '${sample['id']}', verified: true);
      await _load();
      if (mounted) _message('نمونه بازار تأیید شد و ارزیابی‌های وابسته برای بازبینی مجدد علامت خوردند.');
    } catch (e) { if (mounted) _message('تأیید نمونه انجام نشد: $e'); }
  }

  Future<void> _review(Map<String, dynamic> offer) async {
    final publicNote = TextEditingController(text: '${(offer['assessment'] as Map?)?['public_note'] ?? ''}');
    final internalNote = TextEditingController(text: '${(offer['assessment'] as Map?)?['internal_note'] ?? ''}');
    String decision = 'accepted';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        title: const Text('ارزیابی تعرفه'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${offer['title'] ?? 'تعرفه'} • ${_money(offer['price_amount'])}', style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(_position('${(offer['market'] as Map?)?['market_position'] ?? 'insufficient_data'}'), style: const TextStyle(color: PatoghTheme.orange)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: decision, decoration: const InputDecoration(labelText: 'تصمیم ادمین'),
            items: const [DropdownMenuItem(value: 'accepted', child: Text('تأیید با شواهد / توضیح')), DropdownMenuItem(value: 'request_revision', child: Text('درخواست اصلاح')), DropdownMenuItem(value: 'flagged', child: Text('علامت‌گذاری برای بررسی')), DropdownMenuItem(value: 'not_applicable', child: Text('مقایسه بازار قابل اعمال نیست'))], onChanged: (v) => setDialog(() => decision = v ?? decision)),
          TextField(controller: publicNote, maxLines: 3, decoration: const InputDecoration(labelText: 'توضیح قابل نمایش به شرکت‌کننده')),
          TextField(controller: internalNote, maxLines: 3, decoration: const InputDecoration(labelText: 'یادداشت داخلی ادمین')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ثبت ارزیابی'))],
      ),
    ));
    if (ok == true) {
      try {
        await PlatformServices.reviewPricingOfferV15(
          offerId: '${offer['id']}', decision: decision,
          publicNote: publicNote.text.trim(), internalNote: internalNote.text.trim(),
        );
        await _load();
        if (mounted) _message('ارزیابی ثبت شد.');
      } catch (e) { if (mounted) _message('ثبت ارزیابی انجام نشد: $e'); }
    }
    publicNote.dispose(); internalNote.dispose();
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  @override
  Widget build(BuildContext context) {
    final offers = _rows('offers');
    final samples = _rows('market_samples');
    final compensations = _rows('compensations');
    final summary = Map<String, dynamic>.from((_data['summary'] as Map?) ?? const {});
    return Scaffold(
      appBar: AppBar(title: const Text('هوشمندی قیمت‌گذاری پاتوق'), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))]),
      body: _loading && _data.isEmpty ? const Center(child: CircularProgressIndicator()) : _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('داده قیمت‌گذاری بارگذاری نشد: $_error'), const SizedBox(height: 12), FilledButton(onPressed: _load, child: const Text('تلاش دوباره'))])))
          : ListView(padding: const EdgeInsets.all(16), children: [
              const Text('ارزیابی منصفانه‌بودن قیمت بر اساس نمونه‌های واقعی و قابل استناد بازار؛ نه حدس یا میانگین ساختگی.', style: TextStyle(color: Colors.white70, height: 1.6)),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _metric('تعرفه‌ها', summary['offers']), _metric('در انتظار بررسی', summary['pending_review']),
                _metric('نمونه معتبر بازار', summary['market_samples']), _metric('بالاتر از بازه', summary['above_market']),
                _metric('داده ناکافی', summary['insufficient_data']),
              ]),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _addSample, icon: const Icon(Icons.add_chart_rounded), label: const Text('افزودن نمونه قیمت بازار')),
              const SizedBox(height: 18),
              const Text('تعرفه‌های ثبت‌شده', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              if (offers.isEmpty) const Padding(padding: EdgeInsets.all(18), child: Text('هنوز تعرفه‌ای برای ارزیابی ثبت نشده است.', style: TextStyle(color: Colors.white60))),
              ...offers.map(_offerCard),
              const SizedBox(height: 18),
              const Text('شرایط همکاری هماهنگ‌کنندگان', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              if (compensations.isEmpty) const Text('پیشنهاد مالی یا غیرنقدی ثبت نشده است.', style: TextStyle(color: Colors.white60)),
              ...compensations.map((c) => Card(child: ListTile(
                title: Text('${c['event_title'] ?? c['event_id']} • ${_role('coordinator')}'),
                subtitle: Text('${_compensationTypeLabel('${c['compensation_type']}')} • نقدی: ${_money(c['cash_amount'])} • ارزش غیرنقدی: ${_money(c['estimated_in_kind_value'])}\n${c['in_kind_description'] ?? ''}\nوضعیت: ${_statusLabel('${c['status']}')}'),
              ))),
              const SizedBox(height: 18),
              const Text('نمونه‌های بازار', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              if (samples.isEmpty) const Text('برای مقایسه معتبر حداقل سه نمونه هم‌دسته و هم‌واحد وارد کن.', style: TextStyle(color: Colors.white60)),
              ...samples.take(60).map((s) => Card(child: ListTile(
                title: Text('${s['service_category']} • ${_money(s['amount'])}'),
                subtitle: Text('${_role('${s['owner_role']}')} • ${s['province'] ?? ''} ${s['city'] ?? ''} • ${s['source_name']} • ${s['sampled_at']}\n${s['source_url'] ?? ''}'),
                trailing: s['verified'] == true
                    ? const Icon(Icons.verified_rounded, color: const Color(0xFFAEDCC0))
                    : IconButton(onPressed: () => _verifySample(s), icon: const Icon(Icons.fact_check_outlined, color: const Color(0xFFEEDCA6)), tooltip: 'تأیید منبع'),
              ))),
            ]),
    );
  }

  Widget _metric(String label, dynamic value) => Container(
    width: 112, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(14)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_faDigits('${value ?? 0}'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: PatoghTheme.orange)), Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10))]),
  );

  Widget _offerCard(Map<String, dynamic> offer) {
    final market = Map<String, dynamic>.from((offer['market'] as Map?) ?? const {});
    final assessment = offer['assessment'] as Map?;
    final position = '${market['market_position'] ?? 'insufficient_data'}';
    final previousDecision = assessment?['admin_decision']?.toString() ?? 'unreviewed';
    final offerStatus = offer['status']?.toString() ?? '';
    return Card(
      margin: const EdgeInsets.only(top: 9),
      child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text('${offer['title'] ?? offer['subject_type']}', style: const TextStyle(fontWeight: FontWeight.w900))), Text(_money(offer['price_amount']), style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900))]),
        const SizedBox(height: 5),
        Text('${_role('${offer['owner_role']}')} • ${offer['service_category']} • ${_basisLabel('${offer['price_basis']}')} • ${_unitLabel('${offer['price_unit']}')}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
        if (offer['min_price'] != null || offer['max_price'] != null) Text('بازه اعلام‌شده: ${offer['min_price'] ?? '—'} تا ${offer['max_price'] ?? '—'} تومان', style: const TextStyle(color: Colors.white70, fontSize: 11)),
        if (offer['official_tariff_reference']?.toString().isNotEmpty == true) Text('مستند تعرفه: ${offer['official_tariff_issuer']} • ${offer['official_tariff_reference']} • اثر از ${offer['official_tariff_effective_at'] ?? 'ثبت‌نشده'}', style: const TextStyle(color: Colors.white70, fontSize: 10)),
        if (offer['in_kind_description']?.toString().isNotEmpty == true) Text('جبران غیرنقدی: ${offer['in_kind_description']}', style: const TextStyle(color: Colors.white70, fontSize: 10)),
        const SizedBox(height: 8),
        Text(_position(position), style: TextStyle(color: _positionColor(position), fontWeight: FontWeight.w800)),
        Text('نمونه: ${market['sample_count'] ?? 0} • میانه: ${market['median_amount'] == null ? '—' : _money(market['median_amount'])} • اختلاف با میانه: ${market['delta_percent'] ?? '—'}٪', style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text('تصمیم قبلی: ${_statusLabel(previousDecision)} • وضعیت انتشار: ${_statusLabel(offerStatus)}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _review(offer), icon: const Icon(Icons.rule_rounded), label: const Text('ارزیابی / ثبت تصمیم'))),
      ])),
    );
  }
}
