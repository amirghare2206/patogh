import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';

class VenueSpacesPage extends StatefulWidget {
  final String venueId;
  final String venueName;
  final Map<String, dynamic> capabilities;
  const VenueSpacesPage({super.key, required this.venueId, required this.venueName, this.capabilities = const {}});

  @override
  State<VenueSpacesPage> createState() => _VenueSpacesPageState();
}

class _VenueSpacesPageState extends State<VenueSpacesPage> {
  List<Map<String, dynamic>> _spaces = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await PlatformServices.fetchMyVenueSpacesV15(widget.venueId);
      if (mounted) setState(() { _spaces = rows; _loading = false; });
    } catch (e) { if (mounted) setState(() { _error = e.toString(); _loading = false; }); }
  }

  List<String> _split(String value) => value.split(RegExp(r'[,،\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final name = TextEditingController(text: '${row?['name'] ?? ''}');
    final type = TextEditingController(text: '${row?['space_type'] ?? 'general'}');
    final description = TextEditingController(text: '${row?['description'] ?? ''}');
    final min = TextEditingController(text: '${row?['capacity_min'] ?? 1}');
    final max = TextEditingController(text: '${row?['capacity_max'] ?? 20}');
    final amenities = TextEditingController(text: ((row?['amenities'] as List?) ?? const []).join('، '));
    final equipment = TextEditingController(text: ((row?['equipment'] as List?) ?? const []).join('، '));
    var mode = '${row?['booking_mode'] ?? 'request'}';
    var active = row?['is_active'] != false;
    final result = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
      title: Text(row == null ? 'افزودن سالن یا فضای داخلی' : 'ویرایش فضا'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'نام فضا (مثلاً سالن ۱، اتاق خصوصی، آمفی‌تئاتر)')),
        TextField(controller: type, decoration: const InputDecoration(labelText: 'نوع فضا / کد داخلی')),
        TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'توضیحات')),
        TextField(controller: min, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداقل ظرفیت')),
        TextField(controller: max, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداکثر ظرفیت')),
        TextField(controller: amenities, decoration: const InputDecoration(labelText: 'امکانات، جداشده با ویرگول')),
        TextField(controller: equipment, decoration: const InputDecoration(labelText: 'تجهیزات، جداشده با ویرگول')),
        DropdownButtonFormField<String>(initialValue: mode, decoration: const InputDecoration(labelText: 'مدل رزرو'),
          items: const [DropdownMenuItem(value:'request',child:Text('درخواست رزرو')),DropdownMenuItem(value:'none',child:Text('بدون رزرو مستقیم'))],
          onChanged: (v) { if (v != null) setLocal(() => mode = v); }),
        SwitchListTile(value: active, onChanged: (v) => setLocal(() => active = v), title: const Text('فعال')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('ذخیره'))],
    )));
    if (result == true) {
      try {
        final minValue = int.tryParse(min.text.trim()); final maxValue = int.tryParse(max.text.trim());
        if (name.text.trim().length < 2 || minValue == null || maxValue == null || minValue < 0 || maxValue < 1 || maxValue < minValue) {
          throw StateError('نام فضا و بازه ظرفیت را بررسی کن.');
        }
        await PlatformServices.saveMyVenueSpaceV15(
          spaceId: row?['id']?.toString(), venueId: widget.venueId,
          name: name.text.trim(), spaceType: type.text.trim(), description: description.text.trim(),
          capacityMin: minValue, capacityMax: maxValue, amenities: _split(amenities.text),
          equipment: _split(equipment.text), bookingMode: mode, active: active,
        );
        await _load();
      } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
    }
    for (final c in [name,type,description,min,max,amenities,equipment]) { c.dispose(); }
  }

  Future<void> _archive(Map<String,dynamic> row) async {
    try { await PlatformServices.archiveMyVenueSpaceV15('${row['id']}'); await _load(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
  }

  @override
  Widget build(BuildContext context) {
    final supportsSpaces = widget.capabilities['spaces'] != false;
    return Scaffold(
      appBar: AppBar(title: Text('فضاهای ${widget.venueName}')),
      floatingActionButton: supportsSpaces ? FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('افزودن فضا')) : null,
      body: _loading ? const Center(child: CircularProgressIndicator())
        : _error != null ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!), TextButton(onPressed: _load, child: const Text('تلاش دوباره'))]))
        : !supportsSpaces ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('این مکان براساس قابلیت‌های تعریف‌شده فضای داخلی چندگانه ندارد.')))
        : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('فضاهای داخلی مثل سالن سینما، سالن کنفرانس، اتاق خصوصی، زمین یا میزهای قابل رزرو را جدا تعریف کن.', style: TextStyle(color: Colors.white70, height: 1.6)),
            const SizedBox(height: 12),
            if (_spaces.isEmpty) const Text('هنوز فضای داخلی تعریف نشده است.'),
            ..._spaces.map((s) => Card(child: ListTile(
              title: Text('${s['name']}'), subtitle: Text('${s['capacity_min']} تا ${s['capacity_max']} نفر • ${s['booking_mode']} • ${s['is_active'] == true ? 'فعال' : 'غیرفعال'}'),
              trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'edit') _edit(s); if (v == 'archive') _archive(s); },
                itemBuilder: (_) => const [PopupMenuItem(value:'edit',child:Text('ویرایش')),PopupMenuItem(value:'archive',child:Text('بایگانی'))]),
            ))),
          ])),
    );
  }
}
