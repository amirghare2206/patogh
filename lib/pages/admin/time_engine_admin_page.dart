import 'package:flutter/material.dart';
import 'package:patogh/models/v11_models.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/v11_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class TimeEngineAdminPage extends StatefulWidget {
  const TimeEngineAdminPage({super.key});

  @override
  State<TimeEngineAdminPage> createState() => _TimeEngineAdminPageState();
}

class _TimeEngineAdminPageState extends State<TimeEngineAdminPage> {
  bool _sourcesLoading = false;
  String? _sourcesError;
  List<Map<String, dynamic>> _sources = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    v11State.loadTimeData().catchError((_) {});
    v11State.loadMemorials().catchError((_) {});
    _loadSources();
  }

  Future<void> _loadSources() async {
    setState(() {
      _sourcesLoading = true;
      _sourcesError = null;
    });
    try {
      final rows = await PlatformServices.fetchCalendarSourcesV14();
      if (mounted) setState(() => _sources = rows);
    } catch (error) {
      if (mounted) setState(() => _sourcesError = error.toString());
    } finally {
      if (mounted) setState(() => _sourcesLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: v11State,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const Text(
                'مدیریت زمان و مناسبت',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              const Text(
                'کنترل منابع تقویم، مناسبت‌های پویا، فرصت‌های تولید رویداد و مموریال‌های نیازمند بررسی.',
                style: TextStyle(color: Color(0xFFC2C9D9), height: 1.6),
              ),
              const SizedBox(height: 18),
              _metric(
                'لایه‌های تقویم انتخاب‌شده',
                '${v11State.enabledLayers.length}',
                Icons.sync_rounded,
              ),
              _metric(
                'فرصت تولید رویداد',
                '${v11State.opportunities.length}',
                Icons.auto_awesome_rounded,
              ),
              _metric(
                'مموریال در انتظار بررسی',
                '${v11State.memorials.where((item) => item.status == MemorialStatus.pending).length}',
                Icons.fact_check_rounded,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'منابع فید تقویم',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                    ),
                  ),
                  IconButton(
                    onPressed: _sourcesLoading ? null : _loadSources,
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'تازه‌سازی منابع',
                  ),
                  FilledButton.icon(
                    onPressed: _addFeedSource,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('افزودن'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'کلیدهای API و Secretهای زمان‌بند فقط در تنظیمات Edge Function ذخیره می‌شوند؛ هیچ کلید محرمانه‌ای در اپ قرار نمی‌گیرد.',
                style: TextStyle(color: Color(0xFF9BA5BC), fontSize: 10, height: 1.6),
              ),
              if (_sourcesLoading && _sources.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_sourcesError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_sourcesError!, style: const TextStyle(color: const Color(0xFFEABBCB))),
                ),
              if (!_sourcesLoading && _sources.isEmpty && _sourcesError == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('هنوز منبع فید سروری ثبت نشده است.'),
                ),
              ..._sources.map(_sourceCard),
              const SizedBox(height: 18),
              const Text(
                'مموریال‌های نیازمند بررسی',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              ...v11State.memorials
                  .where((item) => item.status == MemorialStatus.pending)
                  .map(
                    (item) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF20263B),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.local_florist_rounded,
                            color: PatoghTheme.orange,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              item.personName,
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                          FilledButton(
                            onPressed: () => v11State.approveMemorial(item.id),
                            child: const Text('تأیید'),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  Widget _sourceCard(Map<String, dynamic> source) {
    final status = _syncStatusLabel(source['last_sync_status']?.toString() ?? 'never');
    final lastSync = source['last_synced_at']?.toString() ?? 'هنوز اجرا نشده';
    final error = source['last_sync_error']?.toString();
    final count = (source['last_sync_count'] as num?)?.toInt() ?? 0;
    final enabled = source['feed_enabled'] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                status == 'success' ? Icons.check_circle_rounded : Icons.source_rounded,
                color: status == 'success' ? PatoghTheme.green : PatoghTheme.orange,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  source['title']?.toString() ?? 'منبع تقویم',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                enabled ? 'فعال' : 'خاموش',
                style: TextStyle(
                  color: enabled ? PatoghTheme.green : const Color(0xFF9BA5BC),
                  fontSize: 10,
                ),
              ),
              IconButton(
                tooltip: enabled ? 'خاموش‌کردن فید' : 'فعال‌کردن فید',
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggleFeedSource(source),
                icon: Icon(
                  enabled ? Icons.pause_circle_outline_rounded : Icons.play_circle_outline_rounded,
                  color: enabled ? const Color(0xFFEEDCA6) : PatoghTheme.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${_feedProviderLabel('${source['feed_provider'] ?? 'manual'}')} • ${source['provider_name'] ?? ''}',
            style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 10),
          ),
          const SizedBox(height: 4),
          Text(
            'آخرین همگام‌سازی: $lastSync • ${_faDigits('$count')} رکورد • وضعیت: $status',
            style: const TextStyle(color: Color(0xFF9BA5BC), fontSize: 10),
          ),
          if (error != null && error.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(error, style: TextStyle(color: Color(0xFFEEDCA6), fontSize: 10)),
          ],
        ],
      ),
    );
  }

  String _syncStatusLabel(String status) => switch (status) {
        'success' => 'موفق',
        'partial' => 'ناقص',
        'failed' => 'ناموفق',
        'running' => 'در حال اجرا',
        'never' => 'اجرا نشده',
        _ => status,
      };

  String _feedProviderLabel(String provider) => switch (provider) {
        'manual' => 'ثبت دستی',
        'nager_date_v4' => 'تقویم تعطیلات Nager.Date نسخه ۴',
        'timestamp_ir' => 'تقویم Timestamp.ir',
        'aladhan_hijri' => 'تقویم هجری AlAdhan',
        'ics' => 'فید استاندارد تقویم (iCalendar)',
        _ => 'منبع تقویم دیگر',
      };

  String _faDigits(String value) => value
      .replaceAll('0', '۰').replaceAll('1', '۱').replaceAll('2', '۲')
      .replaceAll('3', '۳').replaceAll('4', '۴').replaceAll('5', '۵')
      .replaceAll('6', '۶').replaceAll('7', '۷').replaceAll('8', '۸')
      .replaceAll('9', '۹');

  Future<void> _toggleFeedSource(Map<String, dynamic> source) async {
    try {
      final rawConfig = source['feed_config'];
      final config = rawConfig is Map
          ? Map<String, dynamic>.from(rawConfig)
          : <String, dynamic>{};
      await PlatformServices.upsertCalendarSourceV14(
        sourceKey: source['source_key']?.toString() ?? '',
        title: source['title']?.toString() ?? '',
        sourceType: source['source_type']?.toString() ?? 'global',
        providerName: source['provider_name']?.toString() ?? '',
        feedProvider: source['feed_provider']?.toString() ?? 'manual',
        feedUrl: source['feed_url']?.toString(),
        feedConfig: config,
        feedEnabled: source['feed_enabled'] != true,
      );
      await _loadSources();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تغییر وضعیت فید انجام نشد: $error')),
        );
      }
    }
  }

  Future<void> _addFeedSource() async {
    final key = TextEditingController();
    final title = TextEditingController();
    final providerName = TextEditingController();
    final feedUrl = TextEditingController();
    final countryCode = TextEditingController();
    final monthsAhead = TextEditingController(text: '2');
    var sourceType = 'global';
    var provider = 'nager_date_v4';
    var enabled = true;
    var eventGeneration = false;
    var certainty = 0.85;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isIcs = provider == 'ics';
          final isNager = provider == 'nager_date_v4';
          final isTimestamp = provider == 'timestamp_ir';
          final isAladhan = provider == 'aladhan_hijri';
          return AlertDialog(
            title: const Text('افزودن منبع تقویم'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: key,
                      decoration: const InputDecoration(
                        labelText: 'کلید یکتا',
                        hintText: 'iran_official_feed',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'عنوان منبع'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: providerName,
                      decoration: const InputDecoration(labelText: 'نام ارائه‌دهنده'),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: sourceType,
                      decoration: const InputDecoration(labelText: 'نوع تقویم'),
                      items: const [
                        DropdownMenuItem(value: 'official', child: Text('رسمی (منبع تأییدشده)')),
                        DropdownMenuItem(value: 'religious', child: Text('مذهبی')),
                        DropdownMenuItem(value: 'heritage', child: Text('میراث و فرهنگی')),
                        DropdownMenuItem(value: 'global', child: Text('جهانی')),
                        DropdownMenuItem(value: 'sports', child: Text('ورزشی')),
                        DropdownMenuItem(value: 'seasonal', child: Text('فصلی')),
                        DropdownMenuItem(value: 'organization', child: Text('سازمانی')),
                      ],
                      onChanged: (value) => setDialogState(() => sourceType = value ?? sourceType),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: provider,
                      decoration: const InputDecoration(labelText: 'نوع فید'),
                      items: const [
                        DropdownMenuItem(value: 'nager_date_v4', child: Text('Nager.Date v4')),
                        DropdownMenuItem(value: 'timestamp_ir', child: Text('Timestamp.ir')),
                        DropdownMenuItem(value: 'aladhan_hijri', child: Text('AlAdhan Hijri')),
                        DropdownMenuItem(value: 'ics', child: Text('فید استاندارد iCalendar')),
                      ],
                      onChanged: (value) => setDialogState(() => provider = value ?? provider),
                    ),
                    if (isIcs) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: feedUrl,
                        decoration: const InputDecoration(
                          labelText: 'نشانی HTTPS فید ICS',
                          hintText: 'https://...',
                        ),
                      ),
                    ],
                    if (isNager) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: countryCode,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'کد کشور بر اساس استاندارد ISO 3166-1',
                          hintText: 'DE / IQ / TR',
                        ),
                      ),
                    ],
                    if (isTimestamp) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: monthsAhead,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'تعداد ماه برای همگام‌سازی (۱ تا ۳)',
                        ),
                      ),
                    ],
                    if (isAladhan)
                      const Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'روش پیش‌فرض محاسبه هجری شمسی HJCoSA است؛ تاریخ قمری محاسباتی است و ممکن است با رؤیت محلی هلال اختلاف داشته باشد.',
                          style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10, height: 1.5),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      initialValue: certainty.toStringAsFixed(2),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'ضریب اطمینان (۰ تا ۱)',
                      ),
                      onChanged: (value) {
                        final parsed = double.tryParse(value);
                        if (parsed != null) certainty = parsed.clamp(0, 1).toDouble();
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: enabled,
                      onChanged: (value) => setDialogState(() => enabled = value),
                      title: const Text('همگام‌سازی خودکار فعال باشد'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: eventGeneration,
                      onChanged: (value) => setDialogState(() => eventGeneration = value),
                      title: const Text('اجازه پیشنهاد ساخت رویداد'),
                    ),
                    const Text(
                      'Nager.Date فقط برای کشورهای موجود در فهرست پشتیبانی‌شده است و ایران در فهرست فعلی آن نیست؛ برای تقویم ایران از Timestamp.ir یا ICS رسمی استفاده کن. Timestamp.ir به Secret سمت سرور نیاز دارد. AlAdhan تاریخ قمری محاسباتی می‌دهد. برچسب «رسمی» فقط برای منبع دستی تأییدشده یا ICS رسمی مجاز است؛ ICS فقط از میزبان‌های CALENDAR_FEED_ALLOWED_HOSTS دریافت می‌شود.',
                      style: TextStyle(color: Color(0xFF9BA5BC), fontSize: 10, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: () async {
                  if (key.text.trim().isEmpty || title.text.trim().isEmpty) return;
                  final config = <String, dynamic>{
                    'certainty': certainty,
                    'event_generation_enabled': eventGeneration,
                  };
                  if (isNager) config['country_code'] = countryCode.text.trim().toUpperCase();
                  if (isTimestamp) {
                    config['months_ahead'] = int.tryParse(monthsAhead.text.trim()) ?? 2;
                  }
                  if (isAladhan) config['calendar_method'] = 'HJCoSA';
                  try {
                    await PlatformServices.upsertCalendarSourceV14(
                      sourceKey: key.text.trim(),
                      title: title.text.trim(),
                      sourceType: sourceType,
                      providerName: providerName.text.trim(),
                      feedProvider: provider,
                      feedUrl: isIcs ? feedUrl.text.trim() : null,
                      feedConfig: config,
                      feedEnabled: enabled,
                    );
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                    await _loadSources();
                  } catch (error) {
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(content: Text('ذخیره منبع انجام نشد: $error')),
                      );
                    }
                  }
                },
                child: const Text('ذخیره منبع'),
              ),
            ],
          );
        },
      ),
    );
    key.dispose();
    title.dispose();
    providerName.dispose();
    feedUrl.dispose();
    countryCode.dispose();
    monthsAhead.dispose();
  }

  Widget _metric(String title, String value, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(icon, color: PatoghTheme.orange),
          const SizedBox(width: 10),
          Expanded(child: Text(title)),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}
