import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/pages/event_detail_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/event_card.dart';

class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  int selected = 0;
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _reservations = <Map<String, dynamic>>[];
  List<PatoghEvent> _favorites = <PatoghEvent>[];

  final demoLabels = const [
    'شرکت کرده‌ام',
    'برگزار کرده‌ام',
    'لغوشده',
    'علاقه‌مندی‌ها',
  ];
  final remoteLabels = const [
    'رزروهای من',
    'حضور ثبت‌شده',
    'لغوشده',
    'علاقه‌مندی‌ها',
  ];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _loadRemote();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.any(const <String>{
      'event_operations',
      'reservations',
      'event_checkins_v14',
      'event_attendee_checkins_v24',
    }.contains)) {
      _loadRemote();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _loadRemote() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await PlatformServices.fetchMyEventHistoryV14();
      final reservations = (result['reservations'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final favorites = (result['favorites'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => PatoghEvent.fromMap(Map<String, dynamic>.from(row)))
          .toList();
      if (!mounted) return;
      setState(() {
        _reservations = reservations;
        _favorites = favorites;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.useSupabase) return _buildDemo();

    final labels = remoteLabels;
    final reservations = switch (selected) {
      0 => _reservations.where((row) =>
          ['reserved', 'confirmed', 'waitlist'].contains(row['reservation_status'])).toList(),
      1 => _reservations.where((row) =>
          row['checked_in'] == true ||
          ((row['checked_in_count'] as num?)?.toInt() ?? 0) > 0).toList(),
      2 => _reservations.where((row) => row['reservation_status'] == 'cancelled').toList(),
      _ => <Map<String, dynamic>>[],
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('آرشیو پاتوق‌ها'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [IconButton(onPressed: _loading ? null : _loadRemote, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 50,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              scrollDirection: Axis.horizontal,
              itemCount: labels.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => ChoiceChip(
                label: Text(labels[index]),
                selected: selected == index,
                onSelected: (_) => setState(() => selected = index),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: const Color(0xFFEEDCA6))),
                TextButton(onPressed: _loadRemote, child: const Text('تلاش دوباره')),
              ]),
            ),
          Expanded(
            child: selected == 3
                ? _favorites.isEmpty
                    ? _empty('هنوز رویدادی را به علاقه‌مندی‌ها اضافه نکرده‌ای.')
                    : ListView.separated(
                        padding: const EdgeInsets.all(18),
                        itemCount: _favorites.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 22),
                        itemBuilder: (context, index) => _eventCard(_favorites[index]),
                      )
                : reservations.isEmpty
                    ? _empty(_emptyLabel(selected))
                    : ListView.separated(
                        padding: const EdgeInsets.all(18),
                        itemCount: reservations.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 22),
                        itemBuilder: (context, index) {
                          final row = reservations[index];
                          final event = PatoghEvent.fromMap(row);
                          final status = row['reservation_status']?.toString() ?? '';
                          final checkedIn = row['checked_in'] == true;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _eventCard(event),
                              const SizedBox(height: 8),
                              Wrap(spacing: 7, runSpacing: 7, children: [
                                Chip(label: Text(_statusLabel(status))),
                                if (checkedIn)
                                  const Chip(avatar: Icon(Icons.verified_rounded, size: 15), label: Text('حضور تمام افراد ثبت شده')),
                                if (!checkedIn && ((row['checked_in_count'] as num?)?.toInt() ?? 0) > 0)
                                  Chip(label: Text('حضور ${(row['checked_in_count'] as num).toInt()} از ${(row['attendee_count'] as num?)?.toInt() ?? 1} نفر ثبت شده')),
                                if (row['payment_status'] == 'paid') const Chip(label: Text('پرداخت‌شده')),
                              ]),
                              if (row['amount'] is num)
                                Text('مبلغ ثبت‌شده: ${(row['amount'] as num).toInt()} تومان', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
                            ],
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _eventCard(PatoghEvent event) => EventCard(
    event: event,
    compact: true,
    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventDetailPage(event: event))),
  );

  Widget _empty(String text) => Center(
    child: Padding(padding: const EdgeInsets.all(28), child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: PatoghTheme.muted, height: 1.6))),
  );

  String _emptyLabel(int index) => switch (index) {
    0 => 'هنوز رزروی برای این حساب ثبت نشده است.',
    1 => 'هنوز حضور تأییدشده‌ای در سوابق این حساب وجود ندارد.',
    2 => 'رزرو لغوشده‌ای ثبت نشده است.',
    _ => 'موردی وجود ندارد.',
  };

  String _statusLabel(String status) => switch (status) {
    'reserved' => 'رزرو ثبت‌شده',
    'confirmed' => 'رزرو تأییدشده',
    'waitlist' => 'فهرست انتظار',
    'cancelled' => 'لغوشده',
    _ => status,
  };

  Widget _buildDemo() {
    final list = switch (selected) {
      0 => appState.events.where((event) => appState.reservedIds.contains(event.id)).toList(),
      1 => appState.events.take(1).toList(),
      2 => appState.events.skip(1).take(1).toList(),
      _ => appState.events.where((event) => appState.favoriteIds.contains(event.id)).toList(),
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('آرشیو پاتوق‌ها'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: demoLabels.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => ChoiceChip(
                label: Text(demoLabels[index]),
                selected: selected == index,
                onSelected: (_) => setState(() => selected = index),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? _empty('هنوز موردی در این بخش وجود ندارد.')
                : ListView.separated(
                    padding: const EdgeInsets.all(18),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 22),
                    itemBuilder: (context, index) => _eventCard(list[index]),
                  ),
          ),
        ],
      ),
    );
  }
}
