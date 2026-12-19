import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/pages/ai_concierge_page.dart';
import 'package:patogh/pages/event_detail_page.dart';
import 'package:patogh/pages/professional_public_profile_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class SocialDiscoveryPage extends StatefulWidget {
  const SocialDiscoveryPage({super.key});

  @override
  State<SocialDiscoveryPage> createState() => _SocialDiscoveryPageState();
}

class _SocialDiscoveryPageState extends State<SocialDiscoveryPage> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _profiles = const [];
  List<Map<String, dynamic>> _experiences = const [];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _load();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('venue_profiles')) {
      _load();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _load() async {
    if (!AppConfig.isStaging || !AppConfig.useSupabase || !AppConfig.batch4ServicesEnabled) {
      setState(() {
        _loading = false;
        _profiles = const [];
        _experiences = const [];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        PlatformServices.fetchSuggestedProfilesV14(limit: 20),
        PlatformServices.discoverExperiencesV14(limit: 12),
      ]);
      if (!mounted) return;
      setState(() {
        _profiles = results[0];
        _experiences = results[1];
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().contains('BATCH4_DISABLED')
          ? 'Feature Flag سروری مرحله ۷ هنوز در Staging فعال نشده است.'
          : error.toString().contains('PROFILE_ONBOARDING_REQUIRED')
              ? 'برای پیشنهاد شخصی، ابتدا اطلاعات پایه پروفایل را کامل کن.'
              : 'دریافت پیشنهادهای کشف انجام نشد. اتصال Staging و Migration مرحله ۷ را بررسی کن.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openExperience(Map<String, dynamic> item) async {
    final kind = '${item['kind'] ?? 'event'}';
    final id = '${item['id'] ?? ''}';
    try {
      await PlatformServices.recordDiscoveryInteractionV14(entityType: kind, entityId: id, action: 'view');
    } catch (_) {}
    if (!mounted) return;
    if (kind == 'venue') {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfessionalPublicProfilePage(
          userId: '${item['venue_user_id'] ?? id}',
          role: 'venue',
        ),
      ));
      return;
    }
    final event = PatoghEvent.fromMap({
      ...item,
      'id': id,
      'category_id': item['category_id'] ?? 'intro',
      'area': item['city'] ?? '',
      'date_label': item['date_label'] ?? '',
      'time_label': item['time_label'] ?? '',
      'capacity': item['capacity'] ?? 0,
      'reserved_count': item['reserved_count'] ?? 0,
      'price': item['price'] ?? 0,
      'participants': const <String>[],
      'women_only': false,
      'discounted': false,
      'discount_percent': 0,
      'tags': item['tags'] ?? const <String>[],
    });
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EventDetailPage(event: event),
    ));
  }

  Future<void> _hideExperience(Map<String, dynamic> item) async {
    final kind = '${item['kind'] ?? 'event'}';
    final id = '${item['id'] ?? ''}';
    try {
      await PlatformServices.recordDiscoveryInteractionV14(entityType: kind, entityId: id, action: 'hide');
      if (mounted) {
        setState(() => _experiences.removeWhere((value) => '${value['id']}' == id && '${value['kind']}' == kind));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'ثبت ترجیح شما انجام نشد.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تعامل و کشف هوشمند'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded), tooltip: 'به‌روزرسانی')],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: PatoghTheme.brandGradient, borderRadius: BorderRadius.circular(22)),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.explore_rounded, color: Colors.white, size: 32),
                SizedBox(height: 8),
                Text('کشف آدم‌ها و تجربه‌های هم‌سلیقه', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                SizedBox(height: 5),
                Text('پیشنهادها از علایق و شهر پروفایل و فقط از داده‌های عمومی و مجاز ساخته می‌شوند.', style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.6)),
              ],
            ),
          ),
          if (_loading) ...[
            const SizedBox(height: 18),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            _notice(_error!, error: true),
          ],
          const SizedBox(height: 20),
          Row(children: [const Expanded(child: Text('هم‌پاتوقی‌های پیشنهادی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))), Text('${_profiles.length} نفر', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10))]),
          const SizedBox(height: 10),
          if (!_loading && _profiles.isEmpty) _notice('در حال حاضر پیشنهاد هم‌پاتوقی قابل‌نمایشی وجود ندارد. کامل بودن علایق پروفایل به بهتر شدن تطبیق کمک می‌کند.'),
          ..._profiles.map(_profileCard),
          const SizedBox(height: 18),
          Row(children: [const Expanded(child: Text('تجربه‌ها و مکان‌های نزدیک به علایق', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))), Text('${_experiences.length} مورد', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10))]),
          const SizedBox(height: 10),
          if (!_loading && _experiences.isEmpty) _notice('رویداد منتشرشده یا میزبان تأییدشده‌ای برای نمایش پیدا نشد.'),
          ..._experiences.map(_experienceCard),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AiConciergePage())),
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('با دستیار پاتوق تجربه دقیق‌تری پیدا کن'),
          ),
          const SizedBox(height: 12),
          _notice('شماره تلفن، نشانی خصوصی و پاسخ‌های حساس پروفایل در این فهرست نمایش داده نمی‌شوند. پیشنهاد افراد نیز به معنی رضایت آن‌ها برای گفت‌وگو یا ارتباط نیست.'),
          if (!AppConfig.isStaging || !AppConfig.useSupabase || !AppConfig.batch4ServicesEnabled) ...[
            const SizedBox(height: 12),
            _notice('این بخش پس از اجرای Migration مرحله ۷ و فعال‌سازی کنترل‌شده Staging در دسترس قرار می‌گیرد.'),
          ],
        ],
      ),
    );
  }

  Widget _profileCard(Map<String, dynamic> profile) {
    final name = '${profile['name'] ?? 'کاربر پاتوق'}';
    final city = '${profile['city'] ?? ''}';
    final age = profile['age'];
    final shared = (profile['shared_interests'] as List? ?? const []).map((value) => value.toString()).where((value) => value.isNotEmpty).toList();
    final avatar = '${profile['avatar_url'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(17), border: Border.all(color: PatoghTheme.surface2)),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: PatoghTheme.surface2,
            backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
            child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded, color: PatoghTheme.muted) : null,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Text([city, if (age != null) '$age سال'].where((value) => value.isNotEmpty).join(' • '), style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
                if (shared.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text('علایق مشترک: ${shared.take(3).join('، ')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: PatoghTheme.teal, fontSize: 9)),
                ],
              ],
            ),
          ),
          const Icon(Icons.person_outline_rounded, color: PatoghTheme.muted, size: 18),
        ],
      ),
    );
  }

  Widget _experienceCard(Map<String, dynamic> item) {
    final venue = item['kind'] == 'venue';
    final reasons = (item['reasons'] as List? ?? const []).map((value) => value.toString()).where((value) => value.isNotEmpty).take(2).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(17), border: Border.all(color: PatoghTheme.surface2)),
      child: ListTile(
        onTap: () => _openExperience(item),
        leading: CircleAvatar(backgroundColor: PatoghTheme.orange.withAlpha(25), child: Icon(venue ? Icons.storefront_rounded : Icons.event_rounded, color: PatoghTheme.orange)),
        title: Text('${item['title'] ?? 'پاتوق'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
        subtitle: Text([
          '${item['city'] ?? ''}',
          if (!venue && '${item['date_label'] ?? ''}'.isNotEmpty) '${item['date_label']}',
          if (venue) '${item['business_type'] ?? 'میزبان تأییدشده'}',
          ...reasons,
        ].where((value) => value.trim().isNotEmpty).join(' • '), style: const TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.5)),
        trailing: PopupMenuButton<String>(
          onSelected: (value) { if (value == 'hide') _hideExperience(item); },
          itemBuilder: (_) => const [PopupMenuItem(value: 'hide', child: Text('کمتر نشان بده'))],
        ),
      ),
    );
  }

  Widget _notice(String text, {bool error = false}) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(15), border: Border.all(color: error ? const Color(0xFFEABBCB).withAlpha(120) : PatoghTheme.surface2)),
    child: Text(text, style: const TextStyle(fontSize: 10, height: 1.7)),
  );
}
