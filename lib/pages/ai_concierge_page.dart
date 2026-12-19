import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/pages/event_detail_page.dart';
import 'package:patogh/pages/professional_public_profile_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AiConciergePage extends StatefulWidget {
  const AiConciergePage({super.key});

  @override
  State<AiConciergePage> createState() => _AiConciergePageState();
}

class _AiConciergePageState extends State<AiConciergePage> {
  final _queryController = TextEditingController();
  final _cityController = TextEditingController();
  final _budgetController = TextEditingController();
  bool _allowAiProcessing = false;
  bool _loading = false;
  String? _error;
  String _answer = '';
  String _aiStatus = 'consent_not_given';
  String _privacy = '';
  List<Map<String, dynamic>> _recommendations = const [];

  @override
  void initState() {
    super.initState();
    _cityController.text = '';
  }

  @override
  void dispose() {
    _queryController.dispose();
    _cityController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  int? _parseBudget(String value) {
    final normalized = value
        .replaceAll('۰', '0')
        .replaceAll('۱', '1')
        .replaceAll('۲', '2')
        .replaceAll('۳', '3')
        .replaceAll('۴', '4')
        .replaceAll('۵', '5')
        .replaceAll('۶', '6')
        .replaceAll('۷', '7')
        .replaceAll('۸', '8')
        .replaceAll('۹', '9')
        .replaceAll('٠', '0')
        .replaceAll('١', '1')
        .replaceAll('٢', '2')
        .replaceAll('٣', '3')
        .replaceAll('٤', '4')
        .replaceAll('٥', '5')
        .replaceAll('٦', '6')
        .replaceAll('٧', '7')
        .replaceAll('٨', '8')
        .replaceAll('٩', '9')
        .replaceAll(',', '')
        .replaceAll('٬', '')
        .trim();
    if (normalized.isEmpty) return null;
    return int.tryParse(normalized);
  }

  Future<void> _ask() async {
    final query = _queryController.text.trim();
    if (query.length < 2) {
      setState(() => _error = 'کمی بیشتر از تجربه‌ای که می‌خواهی بنویس.');
      return;
    }
    final budget = _parseBudget(_budgetController.text);
    if (_budgetController.text.trim().isNotEmpty && budget == null) {
      setState(() => _error = 'بودجه را به عدد وارد کن.');
      return;
    }
    if (!AppConfig.useSupabase) {
      setState(() => _error = 'برای پیشنهادهای واقعی، نسخه Staging و اتصال Supabase لازم است.');
      return;
    }
    if (!AppConfig.isStaging || !AppConfig.batch4ServicesEnabled) {
      setState(() => _error = 'قابلیت‌های مرحله ۷ تا پایان آزمون Staging پشت قفل ایمنی هستند.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _answer = '';
      _recommendations = const [];
    });
    try {
      final result = await PlatformServices.askPatoghAssistantV14(
        query: query,
        city: _cityController.text.trim().isEmpty ? null : _cityController.text.trim(),
        maxPrice: budget,
        allowAiProcessing: _allowAiProcessing,
      );
      final rawItems = result['recommendations'];
      final items = rawItems is List
          ? rawItems.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
          : <Map<String, dynamic>>[];
      if (result['error'] != null) {
        throw StateError('${result['error']}');
      }
      if (!mounted) return;
      setState(() {
        _answer = '${result['answer'] ?? ''}';
        _recommendations = items;
        _aiStatus = '${result['ai_status'] ?? 'not_configured'}';
        _privacy = '${result['privacy'] ?? ''}';
      });
    } catch (error) {
      if (mounted) setState(() => _error = _friendly(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendly(Object error) {
    final raw = error.toString();
    if (raw.contains('PROFILE_ONBOARDING_REQUIRED')) return 'برای پیشنهاد شخصی، ابتدا اطلاعات پایه پروفایل را کامل کن.';
    if (raw.contains('BATCH4_DISABLED')) return 'قابلیت مرحله ۷ هنوز در Feature Flag سروری Staging فعال نشده است.';
    if (raw.contains('DISCOVERY_FAILED')) return 'موتور کشف فعلاً پاسخ نداد؛ اتصال Staging و Migration مرحله ۷ را بررسی کن.';
    if (raw.contains('FUNCTIONS_FETCH_ERROR') || raw.contains('patogh-assistant')) return 'دستیار به Edge Function متصل نشد؛ استقرار تابع patogh-assistant را بررسی کن.';
    return 'درخواست انجام نشد. اتصال را بررسی کن و دوباره تلاش کن.';
  }

  Future<void> _openItem(Map<String, dynamic> item) async {
    final kind = '${item['kind'] ?? 'event'}';
    final id = '${item['id'] ?? ''}';
    try {
      await PlatformServices.recordDiscoveryInteractionV14(
        entityType: kind,
        entityId: id,
        action: 'view',
      );
    } catch (_) {
      // Opening the public result remains possible if the analytics write fails.
    }
    if (!mounted) return;
    if (kind == 'venue') {
      final userId = '${item['venue_user_id'] ?? id}';
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfessionalPublicProfilePage(userId: userId, role: 'venue'),
      ));
    } else {
      final event = PatoghEvent.fromMap({
        ...item,
        'id': id,
        'category_id': item['category_id'] ?? 'intro',
        'title': item['title'] ?? 'پاتوق',
        'date_label': item['date_label'] ?? '',
        'time_label': item['time_label'] ?? '',
        'area': item['city'] ?? '',
        'price': item['price'] ?? 0,
        'capacity': item['capacity'] ?? 0,
        'reserved_count': item['reserved_count'] ?? 0,
        'women_only': false,
        'discounted': false,
        'discount_percent': 0,
        'participants': const <String>[],
        'tags': item['tags'] ?? const <String>[],
      });
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EventDetailPage(event: event),
      ));
    }
  }

  Future<void> _hideItem(Map<String, dynamic> item) async {
    final kind = '${item['kind'] ?? 'event'}';
    final id = '${item['id'] ?? ''}';
    try {
      await PlatformServices.recordDiscoveryInteractionV14(
        entityType: kind,
        entityId: id,
        action: 'hide',
      );
      if (mounted) {
        setState(() => _recommendations.removeWhere((value) => '${value['id']}' == id && '${value['kind']}' == kind));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'ثبت «کمتر نشان بده» انجام نشد.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('دستیار پاتوق'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF3B2819), Color(0xFF20263B)]),
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.auto_awesome_rounded, color: PatoghTheme.orange, size: 42),
                SizedBox(height: 10),
                Text('دنبال چه تجربه‌ای هستی؟', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                SizedBox(height: 5),
                Text('درخواستت را بنویس؛ پیشنهادها از رویدادهای منتشرشده و میزبان‌های تأییدشده پاتوق پیدا می‌شوند.', style: TextStyle(color: Color(0xFFD0D5E2), height: 1.6)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _queryController,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'چه تجربه‌ای می‌خواهی؟',
              hintText: 'مثلاً جمعه یک برنامه آرام برای گفت‌وگو و کتاب‌خوانی...',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: TextField(controller: _cityController, decoration: const InputDecoration(labelText: 'شهر', hintText: 'پیش‌فرض: شهر پروفایل'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _budgetController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداکثر بودجه', hintText: 'تومان'))),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _allowAiProcessing,
                  onChanged: _loading ? null : (value) => setState(() => _allowAiProcessing = value ?? false),
                  title: const Text('استفاده از مدل هوش مصنوعی', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  subtitle: const Text('اختیاری؛ در صورت انتخاب، فقط متن درخواست و خلاصه اطلاعات عمومی گزینه‌ها به سرویس مدل ارسال می‌شود.', style: TextStyle(fontSize: 10, height: 1.5)),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const Text('اطلاعات پروفایل، شماره تلفن و نشانی دقیق برای مدل ارسال نمی‌شود. اطلاعات حساس را در درخواست ننویس.', style: TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _loading ? null : _ask,
            icon: _loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search_rounded),
            label: Text(_loading ? 'در حال بررسی تجربه‌ها...' : 'پیشنهاد بده'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _notice(_error!, error: true),
          ],
          if (_answer.isNotEmpty) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: PatoghTheme.surface2)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [const Icon(Icons.auto_awesome, color: PatoghTheme.orange, size: 18), const SizedBox(width: 7), const Expanded(child: Text('پاسخ دستیار', style: TextStyle(fontWeight: FontWeight.w900))), _aiBadge()]),
                  const SizedBox(height: 10),
                  Text(_answer, style: const TextStyle(height: 1.8, fontSize: 12)),
                  if (_privacy.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_privacy, style: const TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [const Expanded(child: Text('پیشنهادهای مرتبط', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))), Text('${_recommendations.length} مورد', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10))]),
            const SizedBox(height: 10),
            if (_recommendations.isEmpty) _notice('موردی با این شرایط پیدا نشد. شهر، بودجه یا شرح درخواست را تغییر بده.'),
            ..._recommendations.map(_recommendationCard),
          ],
          if (!AppConfig.useSupabase) ...[
            const SizedBox(height: 12),
            _notice('این بخش در نسخه Demo از داده ساختگی استفاده نمی‌کند؛ برای دیدن پیشنهادهای واقعی، Staging را متصل کن.'),
          ],
        ],
      ),
    );
  }

  Widget _aiBadge() {
    final used = _aiStatus == 'used';
    final label = switch (_aiStatus) {
      'used' => 'مدل هوشمند',
      'not_configured' => 'پیشنهاد تطبیقی',
      'temporarily_unavailable' => 'حالت جایگزین',
      'quota_exceeded' => 'سقف روزانه تکمیل شد',
      _ => 'موتور تطبیق',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: used ? PatoghTheme.teal.withAlpha(25) : PatoghTheme.orange.withAlpha(22), borderRadius: BorderRadius.circular(12)),
      child: Text(label, style: TextStyle(color: used ? PatoghTheme.teal : PatoghTheme.orange, fontSize: 10, fontWeight: FontWeight.w800)),
    );
  }

  Widget _recommendationCard(Map<String, dynamic> item) {
    final isVenue = item['kind'] == 'venue';
    final reasons = (item['reasons'] as List? ?? const []).map((value) => value.toString()).where((value) => value.isNotEmpty).toList();
    final price = (item['price'] as num?)?.toInt();
    final capacity = (item['capacity'] as num?)?.toInt();
    final reserved = (item['reserved_count'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: PatoghTheme.surface2)),
      child: Column(
        children: [
          ListTile(
            onTap: () => _openItem(item),
            leading: CircleAvatar(backgroundColor: PatoghTheme.orange.withAlpha(25), child: Icon(isVenue ? Icons.storefront_rounded : Icons.event_available_rounded, color: PatoghTheme.orange)),
            title: Text('${item['title'] ?? 'پاتوق'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text([
                '${item['city'] ?? ''}',
                if (!isVenue && '${item['date_label'] ?? ''}'.isNotEmpty) '${item['date_label']}',
                if (!isVenue && '${item['time_label'] ?? ''}'.isNotEmpty) '${item['time_label']}',
                if (isVenue) '${item['business_type'] ?? 'میزبان تأییدشده'}',
                if (!isVenue && price != null) price == 0 ? 'رایگان' : '$price تومان',
                if (!isVenue && capacity != null) 'ظرفیت ${capacity - reserved} نفر',
              ].where((value) => value.trim().isNotEmpty).join(' • '), style: const TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
            ),
            trailing: const Icon(Icons.chevron_left_rounded),
          ),
          if (reasons.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Align(alignment: Alignment.centerRight, child: Wrap(spacing: 5, runSpacing: 5, children: reasons.take(3).map((reason) => Chip(label: Text(reason, style: const TextStyle(fontSize: 9)), visualDensity: VisualDensity.compact, padding: EdgeInsets.zero)).toList())),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _hideItem(item),
              icon: const Icon(Icons.visibility_off_outlined, size: 15),
              label: const Text('کمتر نشان بده', style: TextStyle(fontSize: 10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notice(String text, {bool error = false}) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(15), border: Border.all(color: error ? const Color(0xFFEABBCB).withAlpha(120) : PatoghTheme.surface2)),
    child: Text(text, style: const TextStyle(fontSize: 11, height: 1.65)),
  );
}
