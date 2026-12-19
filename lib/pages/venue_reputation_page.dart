import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/pages/role_reputation_dashboard_page.dart';
import 'package:patogh/theme/patogh_theme.dart';

class VenueReputationPage extends StatefulWidget {
  const VenueReputationPage({super.key});

  @override
  State<VenueReputationPage> createState() => _VenueReputationPageState();
}

class _VenueReputationPageState extends State<VenueReputationPage> {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _venues = [];
  String? _selectedVenueId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _load();
  }

  void _onSharedDataChanged() {
    if (!mounted) return;
    if (appState.lastRealtimeTables.any(const <String>{
      'venue_profiles',
      'event_engagement',
    }.contains)) {
      _load();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final locations = await PlatformServices.fetchMyVenueLocationsV15();
      final active = locations.where((v) => v['is_active'] == true && v['approved'] == true).toList();
      String? selected = _selectedVenueId;
      if (selected == null || !active.any((v) => '${v['id']}' == selected)) {
        final primary = active.where((v) => v['is_primary'] == true).toList();
        selected = primary.isNotEmpty ? '${primary.first['id']}' : (active.isNotEmpty ? '${active.first['id']}' : null);
      }
      Map<String, dynamic>? result;
      if (selected != null) result = await PlatformServices.fetchVenueReputationV14(selected);
      if (mounted) setState(() { _venues = active; _selectedVenueId = selected; _data = result; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reviews = (_data?['reviews'] as List? ?? const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('اعتبار هر مکان و شعبه'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))]),
      body: _loading ? const Center(child: CircularProgressIndicator())
        : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center),
              TextButton(onPressed: _load, child: const Text('تلاش دوباره')),
            ])))
        : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(18), children: [
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('این گزارش مربوط به مکان انتخاب‌شده است؛ اعتبار حرفه‌ای صاحب کسب‌وکار جداگانه محاسبه می‌شود.',
                  style: TextStyle(height: 1.6, color: Colors.white70)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const RoleReputationDashboardPage(role: 'venue'),
                  )),
                  icon: const Icon(Icons.workspace_premium_rounded),
                  label: const Text('مشاهده اعتبار حرفه‌ای صاحب مجموعه'),
                ),
              ]),
            )),

            if (_venues.isNotEmpty) DropdownButtonFormField<String>(
              initialValue: _selectedVenueId,
              decoration: const InputDecoration(labelText: 'مکان مورد بررسی'),
              items: _venues.map((v) => DropdownMenuItem(value: '${v['id']}', child: Text('${v['name']} • ${v['city']}'))).toList(),
              onChanged: (value) async { if (value != null) { setState(() => _selectedVenueId = value); await _load(); } },
            ),
            if (_venues.isEmpty) const Text('هنوز مکان فعالی برای نمایش اعتبار ثبت نشده است.'),
            Container(padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('میانگین امتیاز تأییدشده', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 8),
                  Text('${_data?['average_score'] ?? 0}/5',
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: PatoghTheme.orange)),
                ])),
                Column(children: [
                  Text('${_data?['verified_reviews'] ?? 0}', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                  const Text('بازخورد معتبر', style: TextStyle(fontSize: 10, color: Colors.white70)),
                ]),
              ]),
            ),
            const SizedBox(height: 16),
            const Text('نظرهای تأییدشده', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (reviews.isEmpty) const Text('هنوز بازخورد تأییدشده‌ای برای این فضا ثبت نشده است.',
              style: TextStyle(color: Colors.white70)),
            ...reviews.map((r) => Card(child: ListTile(
              leading: const Icon(Icons.verified_rounded, color: PatoghTheme.green),
              title: Text('${r['score']}/5'),
              subtitle: Text('${r['comment'] ?? ''}\nرویداد: ${r['event_id'] ?? ''}'),
            ))),
          ])),
    );
  }
}
