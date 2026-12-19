import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/models/ecosystem_models.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class VenueTypesPage extends StatelessWidget {
  const VenueTypesPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (AppConfig.useSupabase) return const _RemoteVenueTypesPage();
    return Scaffold(
      appBar: AppBar(
        title: const Text('انواع میزبان‌ها'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final groups = <String, List<VenueType>>{};
          for (final item in appState.venueTypes) {
            groups.putIfAbsent(item.group, () => <VenueType>[]).add(item);
          }

          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const Text(
                'نوع میزبان از دیتابیس مدیریت می‌شود؛ بنابراین پاتوق محدود به کافه و رستوران نیست و هر فضای تأییدشده می‌تواند میزبان شود.',
                style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
              ),
              if (appState.role == UserRole.admin) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('افزودن نوع میزبان'),
                ),
              ],
              const SizedBox(height: 16),
              ...groups.entries.map(
                (entry) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF20263B),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        entry.key,
                        style: const TextStyle(
                          color: PatoghTheme.orange,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...entry.value.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Icon(
                                item.childFriendly
                                    ? Icons.child_care_rounded
                                    : Icons.storefront_rounded,
                                size: 18,
                                color: item.childFriendly
                                    ? PatoghTheme.green
                                    : Colors.white70,
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(item.title)),
                              if (item.familyFriendly)
                                const Text(
                                  'خانوادگی',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFFC2C9D9),
                                  ),
                                ),
                            ],
                          ),
                        ),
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

  Future<void> _add(BuildContext context) async {
    final title = TextEditingController();
    final group = TextEditingController();
    var family = false;
    var child = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('نوع میزبان جدید'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'عنوان'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: group,
                decoration: const InputDecoration(labelText: 'گروه'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                value: family,
                onChanged: (value) => setLocalState(() => family = value),
                title: const Text('مناسب خانواده'),
              ),
              SwitchListTile(
                value: child,
                onChanged: (value) => setLocalState(() => child = value),
                title: const Text('مناسب کودک'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () async {
                if (title.text.trim().isEmpty || group.text.trim().isEmpty) {
                  return;
                }
                await appState.addVenueType(
                  title: title.text.trim(),
                  group: group.text.trim(),
                  familyFriendly: family,
                  childFriendly: child,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('افزودن'),
            ),
          ],
        ),
      ),
    );

    title.dispose();
    group.dispose();
  }
}


class _RemoteVenueTypesPage extends StatefulWidget {
  const _RemoteVenueTypesPage();

  @override
  State<_RemoteVenueTypesPage> createState() => _RemoteVenueTypesPageState();
}

class _RemoteVenueTypesPageState extends State<_RemoteVenueTypesPage> {
  List<Map<String, dynamic>> _types = [];
  bool _loading = true;
  bool _canManage = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final values = await Future.wait([
        PlatformServices.fetchVenueTypesV14(activeOnly: false),
        PlatformServices.fetchMyRolesV12(),
      ]);
      final rows = values[0] as List<Map<String, dynamic>>;
      final roles = values[1] as List<String>;
      if (mounted) setState(() {
        _types = rows;
        _canManage = roles.contains('admin');
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final id = TextEditingController(text: '${row?['id'] ?? ''}');
    final title = TextEditingController(text: '${row?['title'] ?? ''}');
    final group = TextEditingController(text: '${row?['group_title'] ?? ''}');
    final description = TextEditingController(text: '${row?['description'] ?? ''}');
    var family = row?['family_friendly'] == true;
    var child = row?['child_friendly'] == true;
    var active = row?['is_active'] != false;
    final capabilities = Map<String, dynamic>.from((row?['capabilities'] as Map?) ?? const {
      'event_booking': true, 'ticketing': false, 'seating': false, 'food_menu': false,
      'catering': false, 'time_slots': true, 'spaces': true, 'equipment': false,
      'age_policy': true, 'table_booking': false, 'online_booking': false,
      'accessibility': false, 'private_events': true,
    });
    const capabilityLabels = <String, String>{
      'event_booking':'میزبانی رویداد','ticketing':'بلیت','seating':'صندلی','food_menu':'منو و غذا',
      'catering':'کترینگ','time_slots':'بازه زمانی','spaces':'چند فضای داخلی','equipment':'تجهیزات',
      'age_policy':'سیاست سنی','table_booking':'رزرو میز','online_booking':'رزرو آنلاین',
      'accessibility':'دسترس‌پذیری','private_events':'رویداد خصوصی',
    };
    final result = await showDialog<bool>(context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
        title: Text(row == null ? 'نوع میزبان جدید' : 'ویرایش نوع میزبان'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: id, enabled: row == null, decoration: const InputDecoration(labelText: 'شناسه انگلیسی (مثلاً cinema)')),
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان فارسی')),
          TextField(controller: group, decoration: const InputDecoration(labelText: 'گروه')),
          TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'توضیحات')),
          SwitchListTile(value: family, onChanged: (v) => setLocal(() => family = v), title: const Text('مناسب خانواده')),
          SwitchListTile(value: child, onChanged: (v) => setLocal(() => child = v), title: const Text('مناسب کودک')),
          SwitchListTile(value: active, onChanged: (v) => setLocal(() => active = v), title: const Text('فعال در کاتالوگ')),
          const Divider(),
          const Align(alignment: Alignment.centerRight, child: Text('قابلیت‌های پیش‌فرض این نوع مکان', style: TextStyle(fontWeight: FontWeight.w900))),
          const Text('این قابلیت‌ها ویژگی‌های مکان را توصیف می‌کنند. در نسخه فعلی، رزرو پاتوق ظرفیت‌محور است؛ فروش بلیت پولی و انتخاب صندلی جداگانه هنوز فعال نیست.', style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.5)),
          ...capabilityLabels.entries.map((entry) => SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            value: capabilities[entry.key] == true,
            onChanged: (v) => setLocal(() => capabilities[entry.key] = v),
            title: Text(entry.value, style: const TextStyle(fontSize: 13)),
          )),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ذخیره')),
        ],
      )));
    if (result == true) {
      try {
        final key = id.text.trim().toLowerCase();
        if (!RegExp(r'^[a-z0-9_-]{2,60}$').hasMatch(key) ||
            title.text.trim().isEmpty || group.text.trim().isEmpty) {
          throw StateError('شناسه انگلیسی، عنوان و گروه را کامل وارد کن.');
        }
        await PlatformServices.saveVenueTypeV14(
          id: key, title: title.text.trim(), group: group.text.trim(),
          familyFriendly: family, childFriendly: child, active: active,
          sortOrder: (row?['sort_order'] as num?)?.toInt() ?? _types.length + 1,
          capabilities: capabilities, description: description.text.trim(),
        );
        await _load();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
    id.dispose(); title.dispose(); group.dispose(); description.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final item in _types) {
      groups.putIfAbsent('${item['group_title']}', () => []).add(item);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('کاتالوگ انواع میزبان')),
      body: _loading ? const Center(child: CircularProgressIndicator())
        : _error != null ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!), TextButton(onPressed: _load, child: const Text('تلاش دوباره'))])
          )
        : RefreshIndicator(onRefresh: _load, child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const Text('کاتالوگ از جدول مشترک venue_types خوانده می‌شود. مدیریت نوشتن فقط با مجوز ادمین دیتابیس امکان‌پذیر است.',
                style: TextStyle(color: Colors.white70, height: 1.6)),
              const SizedBox(height: 12),
              ...groups.entries.map((entry) => Card(child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w900)),
                  ...entry.value.map((item) => ListTile(
                    dense: true,
                    title: Text('${item['title']}'),
                    subtitle: Text('${item['id']} • ${item['is_active'] == true ? 'فعال' : 'غیرفعال'}'),
                    trailing: _canManage ? IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(item)) : null,
                  )),
                ]),
              ))),
            ],
          )),
      floatingActionButton: _canManage ? FloatingActionButton.extended(
        onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('نوع جدید'),
      ) : null,
    );
  }
}
