import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class ProfessionalProfileEditPage extends StatefulWidget {
  final String role;
  const ProfessionalProfileEditPage({super.key, required this.role});

  @override
  State<ProfessionalProfileEditPage> createState() =>
      _ProfessionalProfileEditPageState();
}

class _ProfessionalProfileEditPageState
    extends State<ProfessionalProfileEditPage> {
  final _name = TextEditingController();
  final _bio = TextEditingController();
  final _experience = TextEditingController(text: '0');
  final _teamSize = TextEditingController(text: '1');
  final _specialties = TextEditingController();
  final _serviceAreas = TextEditingController();
  final _languages = TextEditingController();
  final _certifications = TextEditingController();
  final _portfolio = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _coordinator => widget.role == 'coordinator';
  String get _title => _coordinator
      ? 'پروفایل حرفه‌ای هماهنگ‌کننده'
      : 'پروفایل حرفه‌ای برگزارکننده';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    _experience.dispose();
    _teamSize.dispose();
    _specialties.dispose();
    _serviceAreas.dispose();
    _languages.dispose();
    _certifications.dispose();
    _portfolio.dispose();
    super.dispose();
  }

  String _normalizeDigits(String value) => value.replaceAllMapped(
        RegExp(r'[۰-۹٠-٩]'),
        (match) {
          const digits = '01234567890123456789';
          final code = match.group(0)!.codeUnitAt(0);
          final index = code >= 0x06F0 && code <= 0x06F9
              ? code - 0x06F0
              : code - 0x0660 + 10;
          return digits[index];
        },
      );

  List<String> _parseLines(String value) => value
      .split(RegExp(r'[\n,،]'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();

  String _join(dynamic value) {
    if (value is List) return value.map((e) => '$e').join('\n');
    return '';
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final profile =
          await PlatformServices.fetchMyProfessionalProfileV17(widget.role);
      if (!mounted) return;
      setState(() {
        _name.text = '${profile['display_name'] ?? ''}';
        _bio.text = _coordinator
            ? '${profile['bio'] ?? ''}'
            : '${profile['description'] ?? ''}';
        _experience.text = '${profile['experience_years'] ?? 0}';
        _teamSize.text = '${profile['team_size'] ?? 1}';
        _specialties.text = _join(profile['specialties']);
        _serviceAreas.text = _join(profile['service_areas']);
        _languages.text = _join(profile['languages']);
        final certifications = profile['certifications'];
        _certifications.text = _join(certifications);
        _portfolio.text = _join(profile['portfolio_urls']);
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = '$error'; _loading = false; });
    }
  }

  Future<void> _save() async {
    final experience = int.tryParse(_normalizeDigits(_experience.text.trim()));
    final teamSize = int.tryParse(_normalizeDigits(_teamSize.text.trim())) ?? 1;
    if (_name.text.trim().length < 2 || experience == null ||
        experience < 0 || experience > 60 || (!_coordinator && teamSize < 1)) {
      setState(() => _error = 'نام، سابقه و اندازه تیم را بررسی کن.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      final payload = <String, dynamic>{
        'display_name': _name.text.trim(),
        'experience_years': experience,
        'service_areas': _parseLines(_serviceAreas.text),
        'portfolio_urls': _parseLines(_portfolio.text),
      };
      if (_coordinator) {
        payload.addAll({
          'bio': _bio.text.trim(),
          'specialties': _parseLines(_specialties.text),
          'languages': _parseLines(_languages.text),
          'certifications': _parseLines(_certifications.text),
        });
      } else {
        payload.addAll({
          'description': _bio.text.trim(),
          'team_size': teamSize,
        });
      }
      await PlatformServices.updateMyProfessionalProfileV17(
        role: widget.role,
        profile: payload,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('پروفایل حرفه‌ای ذخیره شد.')),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = 'ذخیره انجام نشد: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int lines = 1,
    TextInputType? keyboardType,
    String? helper,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [IconButton(onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(18),
              children: [
                const Text(
                  'اطلاعات هویتی و مدارک تأییدشده از این فرم قابل تغییر نیستند؛ برای اصلاح آن‌ها باید درخواست بازبینی ارسال شود.',
                  style: TextStyle(color: PatoghTheme.muted, height: 1.6),
                ),
                const SizedBox(height: 14),
                _field(_name, 'نام نمایشی'),
                _field(_experience, 'سابقه فعالیت (سال)',
                    keyboardType: TextInputType.number),
                _field(_bio, _coordinator ? 'معرفی و شرح فعالیت' : 'توضیحات مجموعه',
                    lines: 4),
                if (_coordinator) ...[
                  _field(_specialties, 'تخصص‌ها',
                      lines: 3, helper: 'هر مورد را در یک خط وارد کن.'),
                  _field(_languages, 'زبان‌ها', lines: 2),
                  _field(_certifications, 'گواهی‌ها و مدارک', lines: 3),
                ] else
                  _field(_teamSize, 'اندازه تیم',
                      keyboardType: TextInputType.number),
                _field(_serviceAreas, 'محدوده‌های فعالیت',
                    lines: 3, helper: 'هر استان یا شهر را در یک خط وارد کن.'),
                _field(_portfolio, 'پیوند نمونه‌کارها',
                    lines: 3, helper: 'هر نشانی کامل http یا https را در یک خط وارد کن.'),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!, style: const TextStyle(color: const Color(0xFFEABBCB))),
                  ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(height: 18, width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('ذخیره تغییرات'),
                ),
              ],
            ),
    );
  }
}
