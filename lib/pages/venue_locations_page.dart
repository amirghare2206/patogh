import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/pages/venue_spaces_page.dart';

class VenueLocationsPage extends StatefulWidget {
  const VenueLocationsPage({super.key});

  @override
  State<VenueLocationsPage> createState() => _VenueLocationsPageState();
}

class _VenueLocationsPageState extends State<VenueLocationsPage> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _types = [];
  bool _loading = true;
  String? _error;

  static const Map<String, String> _capabilityLabels = {
    'event_booking': 'پذیرش و میزبانی رویداد',
    'ticketing': 'بلیت و ورودی',
    'seating': 'صندلی و چیدمان',
    'food_menu': 'منو و پیش‌سفارش غذا',
    'catering': 'پذیرایی و کترینگ',
    'time_slots': 'رزرو بازه زمانی',
    'spaces': 'چند سالن یا فضای داخلی',
    'equipment': 'تجهیزات تخصصی',
    'age_policy': 'محدودیت سنی',
    'table_booking': 'رزرو میز',
    'online_booking': 'رزرو آنلاین',
    'accessibility': 'امکانات دسترس‌پذیری',
    'private_events': 'رویداد خصوصی',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final values = await Future.wait([
        PlatformServices.fetchMyVenueLocationsV15(),
        PlatformServices.fetchVenueTypesV14(),
      ]);
      if (!mounted) return;
      setState(() {
        _venues = values[0] as List<Map<String, dynamic>>;
        _types = values[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  List<String> _split(String value) => value
      .split(RegExp(r'[,،\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final business = TextEditingController(text: '${row?['business_name'] ?? ''}');
    final name = TextEditingController(text: '${row?['name'] ?? ''}');
    final province = TextEditingController(text: '${row?['province'] ?? ''}');
    final city = TextEditingController(text: '${row?['city'] ?? ''}');
    final address = TextEditingController(text: '${row?['address'] ?? ''}');
    final description = TextEditingController(text: '${row?['description'] ?? ''}');
    final capacity = TextEditingController(text: '${row?['capacity'] ?? ''}');
    final amenities = TextEditingController(text: ((row?['amenities'] as List?) ?? const []).join('، '));
    final phone = TextEditingController(text: '${row?['contact_phone'] ?? ''}');
    final website = TextEditingController(text: '${row?['website'] ?? ''}');
    final customType = TextEditingController(text: '${row?['custom_type_label'] ?? ''}');
    final existingType = '${row?['venue_type_id'] ?? 'other'}';
    var typeId = _types.any((t) => t['id'] == existingType) ? existingType : 'other';
    final matchedType = _types.where((t) => t['id'] == typeId).toList();
    final initialCapabilities = (row?['capabilities'] as Map?) ??
        (matchedType.isNotEmpty ? (matchedType.first['capabilities'] as Map? ?? const {}) : const {});
    var capabilities = Map<String, dynamic>.from(initialCapabilities);
    var bookingMode = '${row?['booking_mode'] ?? 'request'}';
    if (capabilities['event_booking'] == false) bookingMode = 'none';
    var isPrimary = row?['is_primary'] == true;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
        title: Text(row == null ? 'افزودن مکان یا مجموعه' : 'ویرایش مکان'),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('هر مکان یک شعبه یا محل فیزیکی مستقل است. می‌توانی چند مکان را زیر یک نام تجاری مدیریت کنی. رزرو فعال پاتوق فعلاً بر اساس ظرفیت رویداد انجام می‌شود؛ فروش بلیت پولی، انتخاب صندلی و رزرو میز هنوز موتور مستقل ندارند.',
              style: TextStyle(color: Colors.white70, height: 1.5)),
            const SizedBox(height: 12),
            TextField(controller: business, decoration: const InputDecoration(labelText: 'نام کسب‌وکار / برند')),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'نام این مکان یا شعبه')),
            DropdownButtonFormField<String>(
              initialValue: typeId,
              decoration: const InputDecoration(labelText: 'نوع مکان'),
              items: _types.where((t) => t['is_active'] == true).map((t) => DropdownMenuItem(
                value: '${t['id']}', child: Text('${t['title']}'),
              )).toList(),
              onChanged: (value) {
                if (value == null) return;
                final type = _types.firstWhere((t) => t['id'] == value);
                setLocal(() {
                  typeId = value;
                  capabilities = Map<String, dynamic>.from((type['capabilities'] as Map?) ?? const {});
                  if (value != 'other') customType.clear();
                });
              },
            ),
            if (typeId == 'other') TextField(controller: customType,
              decoration: const InputDecoration(labelText: 'نوع دقیق مکان (مثلاً فضای اجرای موسیقی)')),
            TextField(controller: province, decoration: const InputDecoration(labelText: 'استان')),
            TextField(controller: city, decoration: const InputDecoration(labelText: 'شهر')),
            TextField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'نشانی دقیق')),
            TextField(controller: capacity, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'ظرفیت کل مکان (در صورت نامشخص بودن صفر)')),
            TextField(controller: description, maxLines: 3, decoration: const InputDecoration(labelText: 'معرفی مکان')),
            TextField(controller: amenities, maxLines: 2, decoration: const InputDecoration(labelText: 'امکانات عمومی، جداشده با ویرگول')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'تلفن تماس')),
            TextField(controller: website, decoration: const InputDecoration(labelText: 'وب‌سایت (اختیاری، با https://)')),
            DropdownButtonFormField<String>(
              initialValue: bookingMode,
              decoration: const InputDecoration(labelText: 'مدل اصلی رزرو'),
              items: const [
                DropdownMenuItem(value: 'request', child: Text('درخواست رزرو')),
                DropdownMenuItem(value: 'none', child: Text('بدون رزرو مستقیم')),
              ],
              onChanged: (v) { if (v != null) setLocal(() => bookingMode = v); },
            ),
            SwitchListTile(value: isPrimary, onChanged: (v) => setLocal(() => isPrimary = v),
              title: const Text('مکان اصلی حساب میزبان')),
            const Divider(),
            const Align(alignment: Alignment.centerRight,
              child: Text('قابلیت‌های همین مکان', style: TextStyle(fontWeight: FontWeight.w900))),
            const SizedBox(height: 6),
            ..._capabilityLabels.entries.map((entry) => SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: capabilities[entry.key] == true,
              onChanged: (v) => setLocal(() {
                capabilities[entry.key] = v;
                if (entry.key == 'event_booking') bookingMode = v ? 'request' : 'none';
              }),
              title: Text(entry.value, style: const TextStyle(fontSize: 13)),
            )),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ذخیره مکان')),
        ],
      )),
    );
    if (result == true) {
      try {
        final parsedCapacity = int.tryParse(capacity.text.trim());
        final selectedTypeRows = _types.where((t) => t['id'] == typeId).toList();
        final typeDefaults = selectedTypeRows.isEmpty
            ? <String, dynamic>{}
            : Map<String, dynamic>.from((selectedTypeRows.first['capabilities'] as Map?) ?? const {});
        final capabilityOverrides = <String, dynamic>{};
        for (final key in _capabilityLabels.keys) {
          if (capabilities[key] != typeDefaults[key]) capabilityOverrides[key] = capabilities[key] == true;
        }
        if (business.text.trim().length < 2 || name.text.trim().length < 2 ||
            city.text.trim().length < 2 || address.text.trim().length < 5 || parsedCapacity == null || parsedCapacity < 0) {
          throw StateError('نام برند، نام مکان، شهر، نشانی و ظرفیت را بررسی کن.');
        }
        if (typeId == 'other' && customType.text.trim().length < 2) {
          throw StateError('برای نوع «سایر» نوع دقیق مکان را وارد کن.');
        }
        await PlatformServices.saveMyVenueLocationV15(
          venueId: row?['id']?.toString(),
          businessId: row?['business_id']?.toString(),
          businessName: business.text.trim(),
          name: name.text.trim(),
          typeId: typeId,
          customTypeLabel: typeId == 'other' ? customType.text.trim() : '',
          province: province.text.trim(), city: city.text.trim(), address: address.text.trim(),
          description: description.text.trim(), capacity: parsedCapacity,
          amenities: _split(amenities.text), capabilities: capabilityOverrides,
          isPrimary: isPrimary, contactPhone: phone.text.trim(), website: website.text.trim(),
          bookingMode: bookingMode,
        );
        await _load();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
    for (final c in [business,name,province,city,address,description,capacity,amenities,phone,website,customType]) {
      c.dispose();
    }
  }

  Future<void> _archive(Map<String, dynamic> venue) async {
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('بایگانی مکان'),
      content: Text('«${venue['name']}» بایگانی شود؟ رویدادهای فعال مانع بایگانی خواهند شد.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('بایگانی'))],
    ));
    if (yes != true) return;
    try {
      await PlatformServices.archiveMyVenueLocationV15('${venue['id']}');
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _makePrimary(Map<String, dynamic> venue) async {
    try {
      await PlatformServices.setMyPrimaryVenueLocationV15('${venue['id']}');
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مکان‌ها و شعبه‌های میزبان'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(), icon: const Icon(Icons.add_location_alt_rounded), label: const Text('افزودن مکان'),
      ),
      body: _loading ? const Center(child: CircularProgressIndicator())
        : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
            mainAxisSize: MainAxisSize.min, children: [Text(_error!, textAlign: TextAlign.center),
              TextButton(onPressed: _load, child: const Text('تلاش دوباره'))])))
        : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16,16,16,96), children: [
            const Text('حساب میزبان می‌تواند چند برند، شعبه و مکان مستقل داشته باشد. هر مکان ظرفیت، دسته، امکانات و سالن‌های خودش را دارد. رویدادهای پاتوق فعلاً با ظرفیت کلی یا ظرفیت سالن رزرو می‌شوند؛ فروش بلیت پولی، انتخاب صندلی و رزرو میز هنوز فعال نیست.',
              style: TextStyle(color: Colors.white70, height: 1.6)),
            const SizedBox(height: 12),
            if (_venues.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('هنوز مکانی ثبت نشده است.')),
            ..._venues.map((venue) {
              final active = venue['is_active'] == true;
              final type = '${venue['custom_type_label'] ?? ''}'.isNotEmpty
                  ? '${venue['custom_type_label']}' : '${venue['venue_type_title'] ?? 'مکان'}';
              final spaces = (venue['spaces'] as List? ?? const []).length;
              return Card(color: const Color(0xFF191919), child: Padding(padding: const EdgeInsets.all(12), child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.place_rounded, color: PatoghTheme.orange),
                    const SizedBox(width: 8), Expanded(child: Text('${venue['name']}', style: const TextStyle(fontWeight: FontWeight.w900))),
                    if (venue['is_primary'] == true) const Chip(label: Text('اصلی')),
                    if (!active) const Chip(label: Text('بایگانی')),
                  ]),
                  Text('${venue['business_name']} • $type', style: const TextStyle(color: Colors.white70)),
                  Text('${venue['city']} • ظرفیت ${venue['capacity']}', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  Text('$spaces فضای داخلی ثبت‌شده', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    OutlinedButton.icon(onPressed: active ? () => _edit(venue) : null,
                      icon: const Icon(Icons.edit), label: const Text('ویرایش')),
                    OutlinedButton.icon(onPressed: active ? () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => VenueSpacesPage(venueId: '${venue['id']}', venueName: '${venue['name']}',
                        capabilities: Map<String,dynamic>.from((venue['capabilities'] as Map?) ?? const {})),
                    )).then((_) => _load()) : null,
                      icon: const Icon(Icons.meeting_room_outlined), label: const Text('سالن‌ها و فضاها')),
                    if (active && venue['is_primary'] != true)
                      TextButton(onPressed: () => _makePrimary(venue), child: const Text('انتخاب به‌عنوان اصلی')),
                    if (active) TextButton(onPressed: () => _archive(venue), child: const Text('بایگانی')),
                  ]),
                ],
              )));
            }),
          ])),
    );
  }
}
