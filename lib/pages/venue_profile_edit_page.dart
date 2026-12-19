import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';

class VenueProfileEditPage extends StatefulWidget {
  const VenueProfileEditPage({super.key});

  @override
  State<VenueProfileEditPage> createState() => _VenueProfileEditPageState();
}

class _VenueProfileEditPageState extends State<VenueProfileEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _type = TextEditingController();
  final _name = TextEditingController();
  final _province = TextEditingController();
  final _city = TextEditingController();
  final _address = TextEditingController();
  final _description = TextEditingController();
  final _capacity = TextEditingController();
  final _amenities = TextEditingController();
  final _tags = TextEditingController();
  final _website = TextEditingController();
  final _phone = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_type, _name, _province, _city, _address, _description,
      _capacity, _amenities, _tags, _website, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _split(String value) => value
      .split(RegExp(r'[,،\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();

  void _fill(Map<String, dynamic> p) {
    _type.text = '${p['business_type'] ?? ''}';
    _name.text = '${p['business_name'] ?? ''}';
    _province.text = '${p['province'] ?? ''}';
    _city.text = '${p['city'] ?? ''}';
    _address.text = '${p['address'] ?? ''}';
    _description.text = '${p['description'] ?? ''}';
    _capacity.text = '${p['capacity'] ?? 0}';
    _amenities.text = ((p['amenities'] as List?) ?? const []).join('، ');
    _tags.text = ((p['service_tags'] as List?) ?? const []).join('، ');
    _website.text = '${p['website'] ?? ''}';
    _phone.text = '${p['contact_phone'] ?? ''}';
  }

  Future<void> _load() async {
    try {
      final profile = await PlatformServices.fetchMyVenueProfileV14();
      if (mounted) setState(() { _fill(profile); _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _saving = true; _error = null; });
    try {
      final result = await PlatformServices.updateMyVenueProfileV14({
        'business_type': _type.text.trim(),
        'business_name': _name.text.trim(),
        'province': _province.text.trim(),
        'city': _city.text.trim(),
        'address': _address.text.trim(),
        'description': _description.text.trim(),
        'capacity': int.parse(_capacity.text.trim()),
        'amenities': _split(_amenities.text),
        'service_tags': _split(_tags.text),
        'website': _website.text.trim(),
        'contact_phone': _phone.text.trim(),
      });
      if (!mounted) return;
      _fill(result);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('پروفایل ذخیره شد و اطلاعات فضای میزبان همگام‌سازی شد.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String? value, String label, {int min = 2}) {
    if ((value ?? '').trim().length < min) return '$label را کامل وارد کن.';
    return null;
  }

  Widget _field(String label, TextEditingController c, {
    int lines = 1, String? Function(String?)? validator,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: c,
      maxLines: lines,
      keyboardType: keyboard,
      validator: validator,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ویرایش پروفایل پایه میزبان')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _name.text.isEmpty
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: () { setState(() { _loading = true; _error = null; }); _load(); },
                      child: const Text('تلاش دوباره')),
                  ]),
                ))
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      const Text('این صفحه اطلاعات پایه حساب میزبان و مکان اصلی را نگه می‌دارد. برای افزودن چند کسب‌وکار، شعبه، سالن و تنظیم قابلیت‌های اختصاصی هر مکان از بخش «مدیریت مکان‌ها و سالن‌ها» استفاده کن.',
                        style: TextStyle(height: 1.7)),
                      const SizedBox(height: 16),
                      _field('نوع کسب‌وکار / فضا', _type,
                        validator: (v) => _required(v, 'نوع فضا')),
                      _field('نام مجموعه', _name,
                        validator: (v) => _required(v, 'نام مجموعه')),
                      _field('استان', _province),
                      _field('شهر', _city,
                        validator: (v) => _required(v, 'شهر')),
                      _field('نشانی کامل (خصوصی)', _address, lines: 2,
                        validator: (v) => _required(v, 'نشانی', min: 5)),
                      _field('ظرفیت', _capacity, keyboard: TextInputType.number,
                        validator: (v) => int.tryParse((v ?? '').trim()) == null
                          ? 'ظرفیت باید عدد باشد.' : null),
                      _field('معرفی مجموعه', _description, lines: 4),
                      _field('امکانات (با ویرگول جدا کن)', _amenities, lines: 2),
                      _field('برچسب خدمات (با ویرگول جدا کن)', _tags, lines: 2),
                      _field('وب‌سایت', _website,
                        validator: (v) => (v ?? '').trim().isNotEmpty &&
                          !RegExp(r'^https?://').hasMatch((v ?? '').trim())
                          ? 'نشانی وب‌سایت باید با http:// یا https:// شروع شود.' : null),
                      _field('تلفن تماس', _phone, keyboard: TextInputType.phone),
                      if (_error != null) Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(_error!, style: const TextStyle(color: const Color(0xFFEABBCB))),
                      ),
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.save_rounded),
                        label: Text(_saving ? 'در حال ذخیره…' : 'ذخیره تغییرات'),
                      ),
                    ],
                  ),
                ),
    );
  }
}
