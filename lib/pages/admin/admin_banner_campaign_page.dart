import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/ecosystem_models.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminBannerCampaignPage extends StatefulWidget {
  const AdminBannerCampaignPage({super.key});
  @override
  State<AdminBannerCampaignPage> createState() => _AdminBannerCampaignPageState();
}

class _AdminBannerCampaignPageState extends State<AdminBannerCampaignPage> {
  List<Map<String, dynamic>> _remote = [];
  bool _loading = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (AppConfig.useSupabase) _loadRemote();
  }

  Future<void> _loadRemote() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await PlatformServices.fetchAdminBannersV27();
      if (mounted) setState(() => _remote = rows);
    } catch (error) {
      if (mounted) setState(() => _error = 'دریافت بنرها انجام نشد: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _targetEnabled(String key) => switch (key) {
    'private_events' || 'memories' || 'calendar' => !AppConfig.useSupabase || AppConfig.batch1ServicesEnabled,
    'surprise' => !AppConfig.useSupabase || AppConfig.batch2ServicesEnabled,
    _ => true,
  };

  String _targetLabel(String key) => switch (key) {
    'events' => 'رویدادها و رزرو', 'private_events' => 'دعوت‌نامه خصوصی',
    'memories' => 'خاطرات و آلبوم', 'calendar' => 'تقویم مناسبت‌ها',
    'surprise' => 'سورپرایز', 'profile' => 'پروفایل من',
    'social' => 'اجتماع', 'services' => 'فهرست سرویس‌ها', _ => 'رویدادها و رزرو',
  };

  String _placementLabel(String key) => switch (key) {
    'home' => 'صفحه اصلی', 'category' => 'دسته‌بندی‌ها',
    'event_detail' => 'جزئیات رویداد', 'timeline' => 'تایم‌لاین',
    'stories' => 'استوری‌ها', 'communities' => 'گروه‌ها و اجتماع',
    'profile' => 'پروفایل', 'checkout' => 'پرداخت',
    'venue_panel' => 'پنل میزبان', 'organizer_panel' => 'پنل برگزارکننده',
    'enterprise_panel' => 'پنل سازمانی', _ => 'جایگاه نامشخص',
  };

  List<Map<String, dynamic>> get _items {
    if (AppConfig.useSupabase) return _remote;
    return appState.banners.map((b) => <String, dynamic>{
      'id': b.id, 'title': b.title, 'subtitle': b.subtitle,
      'media_url': b.imageUrl ?? (b.imageAsset == null ? null : 'asset://${b.imageAsset}'), 'image_asset': b.imageAsset, 'action_label': b.actionLabel, 'action_target': b.actionTarget,
      'sponsored': b.sponsored, 'active': b.active,
      'audience_rules': {'label': b.audience},
      'banner_placements': [{'placement': b.placement}],
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت پوسترها و کمپین‌ها'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [IconButton(tooltip: 'تازه‌سازی', onPressed: _loading ? null : (AppConfig.useSupabase ? _loadRemote : () => setState(() {})), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) => RefreshIndicator(
          onRefresh: AppConfig.useSupabase ? _loadRemote : () async => setState(() {}),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              _introCard(),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: FilledButton.icon(onPressed: _busy ? null : () => _editDialog(), icon: const Icon(Icons.add_photo_alternate_rounded), label: const Text('افزودن پوستر'))),
                const SizedBox(width: 9),
                if (!AppConfig.useSupabase)
                  Expanded(child: OutlinedButton.icon(onPressed: _addCampaign, icon: const Icon(Icons.discount_rounded), label: const Text('کد تخفیف دمو'))),
              ]),
              const SizedBox(height: 18),
              Row(children: [
                const Expanded(child: Text('پوسترهای تبلیغاتی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                Text('${_items.length} مورد', style: const TextStyle(color: PatoghTheme.muted, fontSize: 11)),
              ]),
              const SizedBox(height: 10),
              if (_loading) const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())),
              if (_error != null) _notice(_error!, PatoghTheme.pink),
              if (!_loading && _items.isEmpty) _notice('هنوز پوستری ثبت نشده است.', PatoghTheme.muted),
              ..._items.map(_bannerCard),
              if (!AppConfig.useSupabase) ...[
                const SizedBox(height: 18),
                const Text('کدهای تخفیف آزمایشی', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                ...appState.discountCampaigns.map((c) => _campaignCard(c)),
              ] else ...[
                const SizedBox(height: 14),
                _notice('مدیریت کدهای تخفیف از این بخش در نسخه متصل فعال نیست؛ کدهای محلی یا آزمایشی به‌عنوان کمپین واقعی نمایش داده نمی‌شوند.', PatoghTheme.yellow),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _introCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
        colors: [Color(0xFF3A344E), PatoghTheme.surface]),
      border: Border.all(color: PatoghTheme.purple.withAlpha(85)),
    ),
    child: const Row(children: [
      Icon(Icons.view_carousel_rounded, color: PatoghTheme.purple, size: 30),
      SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('مرکز مدیریت محتوای تبلیغاتی', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        SizedBox(height: 5),
        Text('پوستر را بساز، جایگاه نمایش را تعیین کن، پیش‌نمایش بگیر و انتشار آن را کنترل کن.', style: TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.6)),
      ])),
    ]),
  );

  Widget _notice(String text, Color accent) => Container(
    margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(color: accent.withAlpha(20), borderRadius: BorderRadius.circular(15), border: Border.all(color: accent.withAlpha(70))),
    child: Text(text, style: const TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.6)),
  );

  Widget _bannerCard(Map<String, dynamic> row) {
    final placements = (row['banner_placements'] as List? ?? const []).whereType<Map>().map((e) => '${e['placement'] ?? ''}').toList();
    final audience = (row['audience_rules'] is Map) ? ((row['audience_rules'] as Map)['label']?.toString() ?? 'همه کاربران') : 'همه کاربران';
    final active = row['active'] == true;
    final targetEnabled = _targetEnabled('${row['action_target'] ?? 'events'}');
    final rawMedia = row['media_url']?.toString();
    final imageAsset = row['image_asset']?.toString() ??
        (rawMedia?.startsWith('asset://') == true ? rawMedia!.substring(8) : null);
    final imageUrl = rawMedia?.startsWith('asset://') == true ? null : rawMedia;
    return Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: active ? PatoghTheme.border : PatoghTheme.pink.withAlpha(90))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if ((imageAsset?.isNotEmpty ?? false) || (imageUrl?.isNotEmpty ?? false)) ...[
          ClipRRect(borderRadius: BorderRadius.circular(15), child: AspectRatio(aspectRatio: 16/9,
            child: imageAsset?.isNotEmpty == true ? Image.asset(imageAsset!, fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _imageFallback()) : Image.network(imageUrl!, fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _imageFallback()))),
          const SizedBox(height: 10),
        ],
        Row(children: [
          Expanded(child: Text('${row['title'] ?? 'پوستر بدون عنوان'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
          _statusPill(!active ? 'متوقف' : targetEnabled ? 'منتشرشده' : 'مقصد غیرفعال',
            !active ? PatoghTheme.pink : targetEnabled ? PatoghTheme.green : PatoghTheme.yellow),
        ]),
        if ('${row['subtitle'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${row['subtitle']}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.5))),
        if ('${row['action_label'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text('فراخوان: ${row['action_label']}', style: const TextStyle(color: PatoghTheme.teal, fontSize: 10))),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ...placements.map((p) => _tag(_placementLabel(p), PatoghTheme.blue)),
          _tag(audience, PatoghTheme.purple),
          _tag(_targetLabel('${row['action_target'] ?? 'events'}'), PatoghTheme.teal),
          if (row['sponsored'] == true) _tag('اسپانسرشده', PatoghTheme.yellow),
        ]),
        const Divider(height: 20),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : () => _editDialog(existing: row), icon: const Icon(Icons.edit_rounded, size: 17), label: const Text('ویرایش'))),
          const SizedBox(width: 7),
          Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : () => _toggleBanner(row), icon: Icon(active ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 17), label: Text(active ? 'توقف انتشار' : 'انتشار'))),
          const SizedBox(width: 7),
          IconButton.filledTonal(tooltip: 'حذف پوستر', onPressed: _busy ? null : () => _deleteBanner(row), icon: const Icon(Icons.delete_outline_rounded, color: PatoghTheme.pink)),
        ]),
      ]),
    );
  }

  Widget _imageFallback() => const ColoredBox(color: PatoghTheme.surface2, child: Center(child: Icon(Icons.image_not_supported_outlined, size: 34, color: PatoghTheme.muted)));
  Widget _tag(String text, Color color) => Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: color.withAlpha(25), borderRadius: BorderRadius.circular(20)), child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w600)));
  Widget _statusPill(String text, Color color) => Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: color.withAlpha(25), borderRadius: BorderRadius.circular(20)), child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)));

  Future<void> _editDialog({Map<String, dynamic>? existing}) async {
    final title = TextEditingController(text: '${existing?['title'] ?? ''}');
    final subtitle = TextEditingController(text: '${existing?['subtitle'] ?? ''}');
    final audience = TextEditingController(text: existing == null ? 'همه کاربران' : ((existing['audience_rules'] is Map) ? '${(existing['audience_rules'] as Map)['label'] ?? 'همه کاربران'}' : 'همه کاربران'));
    final existingMedia = existing?['media_url']?.toString() ??
        (existing?['image_asset'] == null ? '' : 'asset://${existing?['image_asset']}');
    final imageUrl = TextEditingController(text: existingMedia);
    final actionLabel = TextEditingController(text: '${existing?['action_label'] ?? 'مشاهده'}');
    final currentPlacements = (existing?['banner_placements'] as List? ?? const []).whereType<Map>().map((e) => '${e['placement'] ?? ''}').toList();
    var placement = currentPlacements.isEmpty ? 'home' : currentPlacements.first;
    var sponsored = existing?['sponsored'] == true;
    const supportedTargets = ['events','private_events','memories','calendar','surprise','profile','social','services'];
    var actionTarget = supportedTargets.contains(existing?['action_target']) ? '${existing?['action_target']}' : 'events';
    var priority = int.tryParse('${existing?['priority'] ?? 0}') ?? 0;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: Text(existing == null ? 'پوستر تبلیغاتی جدید' : 'ویرایش پوستر'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان پوستر')),
          const SizedBox(height: 9),
          TextField(controller: subtitle, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'توضیح کوتاه')),
          const SizedBox(height: 9),
          TextField(controller: audience, decoration: const InputDecoration(labelText: 'مخاطب هدف')),
          const SizedBox(height: 9),
          DropdownButtonFormField<String>(
            value: const ['asset://assets/banners/01_discover_events.jpg','asset://assets/banners/02_private_invites.jpg','asset://assets/banners/03_memories.jpg','asset://assets/banners/04_surprise_golrizon.jpg','asset://assets/banners/05_smart_calendar.jpg'].contains(imageUrl.text) ? imageUrl.text : '',
            isExpanded: true,
            items: const [
              DropdownMenuItem(value: '', child: Text('بدون تصویر آماده')),
              DropdownMenuItem(value: 'asset://assets/banners/01_discover_events.jpg', child: Text('پوستر کشف رویدادها')),
              DropdownMenuItem(value: 'asset://assets/banners/02_private_invites.jpg', child: Text('پوستر دعوت‌نامه خصوصی')),
              DropdownMenuItem(value: 'asset://assets/banners/03_memories.jpg', child: Text('پوستر خاطرات')),
              DropdownMenuItem(value: 'asset://assets/banners/04_surprise_golrizon.jpg', child: Text('پوستر سورپرایز و گل‌ریزون')),
              DropdownMenuItem(value: 'asset://assets/banners/05_smart_calendar.jpg', child: Text('پوستر تقویم هوشمند')),
            ],
            onChanged: (v) { if (v != null) setDialogState(() => imageUrl.text = v); },
            decoration: const InputDecoration(labelText: 'انتخاب پوستر آماده'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: imageUrl,
            keyboardType: TextInputType.url,
            onChanged: (_) => setDialogState(() {}),
            decoration: const InputDecoration(labelText: 'یا نشانی تصویر بیرونی', hintText: 'https://... یا asset://...'),
          ),
          const SizedBox(height: 9),
          if (imageUrl.text.startsWith('asset://'))
            ClipRRect(borderRadius: BorderRadius.circular(13), child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.asset(imageUrl.text.substring(8), fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _imageFallback()),
            ))
          else if (imageUrl.text.startsWith('https://') || imageUrl.text.startsWith('http://'))
            ClipRRect(borderRadius: BorderRadius.circular(13), child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.network(imageUrl.text, fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _imageFallback()),
            ))
          else
            Container(height: 92, decoration: BoxDecoration(color: PatoghTheme.surface2, borderRadius: BorderRadius.circular(13)),
              child: const Center(child: Text('پیش‌نمایش پوستر پس از انتخاب تصویر', style: TextStyle(color: PatoghTheme.muted, fontSize: 10)))),
          const SizedBox(height: 9),
          TextField(controller: actionLabel, decoration: const InputDecoration(labelText: 'متن دکمه فراخوان')),
          const SizedBox(height: 9),
          DropdownButtonFormField<String>(value: placement, isExpanded: true,
            items: const ['home','category','event_detail','timeline','stories','communities','profile','checkout','venue_panel','organizer_panel','enterprise_panel']
              .map((v) => DropdownMenuItem(value: v, child: Text(_placementLabelStatic(v)))).toList(),
            onChanged: (v) { if (v != null) setDialogState(() => placement = v); },
            decoration: const InputDecoration(labelText: 'جایگاه نمایش')),
          const SizedBox(height: 9),
          DropdownButtonFormField<String>(
            value: actionTarget,
            isExpanded: true,
            items: const ['events','private_events','memories','calendar','surprise','profile','social','services']
              .map((v) => DropdownMenuItem(value: v, child: Text(_targetLabelStatic(v)))).toList(),
            onChanged: (v) { if (v != null) setDialogState(() => actionTarget = v); },
            decoration: const InputDecoration(labelText: 'مقصد دکمه پوستر'),
          ),
          const SizedBox(height: 9),
          TextFormField(initialValue: '$priority', keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'اولویت نمایش'),
            onChanged: (v) => priority = int.tryParse(v) ?? 0),
          SwitchListTile(value: sponsored, contentPadding: EdgeInsets.zero,
            onChanged: (v) => setDialogState(() => sponsored = v), title: const Text('نمایش برچسب اسپانسرشده')),
          if (imageUrl.text.trim().isNotEmpty) Align(alignment: Alignment.centerRight, child: Text('پیش‌نمایش تصویر پس از ذخیره در کارت پوستر نمایش داده می‌شود.', style: TextStyle(color: PatoghTheme.muted, fontSize: 10))),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
          FilledButton(onPressed: () {
            if (title.text.trim().isEmpty || audience.text.trim().isEmpty) return;
            Navigator.pop(dialogContext, {'title': title.text.trim(), 'subtitle': subtitle.text.trim(), 'audience': audience.text.trim(), 'imageUrl': imageUrl.text.trim(), 'actionLabel': actionLabel.text.trim().isEmpty ? 'مشاهده' : actionLabel.text.trim(), 'actionTarget': actionTarget, 'placement': placement, 'sponsored': sponsored, 'priority': priority});
          }, child: Text(existing == null ? 'ثبت پوستر' : 'ذخیره تغییرات')),
        ],
      )),
    );
    title.dispose(); subtitle.dispose(); audience.dispose(); imageUrl.dispose(); actionLabel.dispose();
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (AppConfig.useSupabase) {
        if (existing == null) {
          await PlatformServices.saveBannerV13(title: result['title'], subtitle: result['subtitle'], placement: result['placement'], audience: result['audience'], sponsored: result['sponsored'], imageUrl: result['imageUrl'], actionLabel: result['actionLabel'], actionTarget: result['actionTarget'], priority: result['priority']);
        } else {
          await PlatformServices.updateAdminBannerV27(id: '${existing['id']}', title: result['title'], subtitle: result['subtitle'], placement: result['placement'], audience: result['audience'], sponsored: result['sponsored'], imageUrl: result['imageUrl'], actionLabel: result['actionLabel'], actionTarget: result['actionTarget'], priority: result['priority']);
        }
        await _loadRemote();
        await appState.refreshBannersV27();
      } else {
        if (existing == null) {
          await appState.addBanner(title: result['title'], subtitle: result['subtitle'], placement: result['placement'], audience: result['audience'], sponsored: result['sponsored'], imageUrl: result['imageUrl'], actionLabel: result['actionLabel'], actionTarget: result['actionTarget'], priority: result['priority']);
        } else {
          final index = appState.banners.indexWhere((b) => b.id == existing['id']);
          if (index >= 0) {
            final previous = appState.banners[index];
            appState.upsertLocalBannerV27(BannerItem(
              id: previous.id, title: result['title'], subtitle: result['subtitle'],
              placement: result['placement'], audience: result['audience'],
              actionLabel: result['actionLabel'], actionTarget: result['actionTarget'], sponsored: result['sponsored'],
              active: previous.active,
              imageAsset: result['imageUrl'].startsWith('asset://')
                  ? result['imageUrl'].substring(8)
                  : result['imageUrl'].isEmpty ? previous.imageAsset : null,
              imageUrl: result['imageUrl'].startsWith('asset://')
                  ? null
                  : result['imageUrl'].isEmpty ? previous.imageUrl : result['imageUrl'],
            ));
          }
        }
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('پوستر ذخیره شد.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ذخیره پوستر انجام نشد: $error')));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _toggleBanner(Map<String, dynamic> row) async {
    final next = row['active'] != true;
    setState(() => _busy = true);
    try {
      if (AppConfig.useSupabase) {
        await PlatformServices.setAdminBannerActiveV27('${row['id']}', next);
        await _loadRemote();
        await appState.refreshBannersV27();
      } else {
        final index = appState.banners.indexWhere((item) => item.id == row['id']);
        if (index >= 0) {
          final b = appState.banners[index];
          appState.upsertLocalBannerV27(BannerItem(id:b.id,title:b.title,subtitle:b.subtitle,placement:b.placement,audience:b.audience,actionLabel:b.actionLabel,actionTarget:b.actionTarget,sponsored:b.sponsored,active:next,imageAsset:b.imageAsset,imageUrl:b.imageUrl));
        }
      }
    } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تغییر وضعیت پوستر انجام نشد: $error'))); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _deleteBanner(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('حذف پوستر'), content: Text('پوستر «${row['title']}» حذف شود؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
    ));
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      if (AppConfig.useSupabase) {
        await PlatformServices.deleteAdminBannerV27('${row['id']}');
        await _loadRemote();
        await appState.refreshBannersV27();
      } else { appState.removeLocalBannerV27('${row['id']}'); }
    } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حذف پوستر انجام نشد: $error'))); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _campaignCard(DiscountCampaign c) => Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(15), border: Border.all(color: PatoghTheme.border)), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)), Text('${c.audience} • ${c.code}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10))])), Text('${c.percent}٪', style: const TextStyle(color: PatoghTheme.yellow, fontWeight: FontWeight.w800))]));

  Future<void> _addCampaign() async {
    final title = TextEditingController(); final code = TextEditingController();
    final audience = TextEditingController(text: 'همه کاربران'); final percent = TextEditingController(text: '10'); final maxDiscount = TextEditingController(text: '100000');
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(title: const Text('کد تخفیف آزمایشی'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان جشنواره')),
      TextField(controller: code, decoration: const InputDecoration(labelText: 'کد تخفیف')),
      TextField(controller: audience, decoration: const InputDecoration(labelText: 'مخاطب')),
      TextField(controller: percent, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'درصد تخفیف')),
      TextField(controller: maxDiscount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'سقف تخفیف')),
    ])), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')), FilledButton(onPressed: () async {
      final p = int.tryParse(percent.text.trim()); final m = int.tryParse(maxDiscount.text.trim());
      if (title.text.trim().isEmpty || code.text.trim().isEmpty || p == null || m == null) return;
      await appState.addDiscountCampaign(title: title.text.trim(), code: code.text.trim(), audience: audience.text.trim(), percent: p, maxDiscount: m);
      if (ctx.mounted) Navigator.pop(ctx);
    }, child: const Text('ساخت دمو'))]));
    title.dispose(); code.dispose(); audience.dispose(); percent.dispose(); maxDiscount.dispose();
  }
}

String _targetLabelStatic(String key) => switch (key) {
  'events' => 'رویدادها و رزرو', 'private_events' => 'دعوت‌نامه خصوصی',
  'memories' => 'خاطرات و آلبوم', 'calendar' => 'تقویم مناسبت‌ها',
  'surprise' => 'سورپرایز', 'profile' => 'پروفایل من',
  'social' => 'اجتماع', 'services' => 'فهرست سرویس‌ها', _ => key,
};

String _placementLabelStatic(String key) => switch (key) {
  'home' => 'صفحه اصلی', 'category' => 'دسته‌بندی‌ها', 'event_detail' => 'جزئیات رویداد',
  'timeline' => 'تایم‌لاین', 'stories' => 'استوری‌ها', 'communities' => 'گروه‌ها و اجتماع',
  'profile' => 'پروفایل', 'checkout' => 'پرداخت', 'venue_panel' => 'پنل میزبان',
  'organizer_panel' => 'پنل برگزارکننده', 'enterprise_panel' => 'پنل سازمانی', _ => key,
};
