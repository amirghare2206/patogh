import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/pages/role_reputation_dashboard_page.dart';

class PostEventFeedbackPage extends StatefulWidget {
  const PostEventFeedbackPage({super.key});

  @override
  State<PostEventFeedbackPage> createState() => _PostEventFeedbackPageState();
}

class _PostEventFeedbackPageState extends State<PostEventFeedbackPage> {
  PatoghEvent? selectedEvent;
  double eventScore = 5;
  double venueScore = 4.5;
  double organizerScore = 4.5;
  double coordinatorScore = 4.5;
  double participantScore = 4.5;
  final TextEditingController positive = TextEditingController();
  final TextEditingController improvement = TextEditingController();
  bool _loading = false;
  bool _submitting = false;
  bool _selectedHasVenue = false;
  String? _error;
  List<Map<String, dynamic>> _eligibleRows = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) {
      _loadRemoteEligibleEvents();
    } else {
      final eligible = appState.events.where((event) => appState.reservedIds.contains(event.id)).toList();
      if (eligible.isNotEmpty) {
        selectedEvent = eligible.first;
      } else if (appState.events.isNotEmpty) {
        selectedEvent = appState.events.first;
      }
    }
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.any(const <String>{'event_operations', 'event_engagement'}.contains)) {
      _loadRemoteEligibleEvents();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    positive.dispose();
    improvement.dispose();
    super.dispose();
  }

  Future<void> _loadRemoteEligibleEvents() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await PlatformServices.fetchMyEventHistoryV14();
      final rows = (result['reservations'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where((row) =>
              row['self_checked_in'] == true &&
              ['completed', 'archived'].contains(row['lifecycle_status']) &&
              ['reserved', 'confirmed'].contains(row['reservation_status']) &&
              ['not_required', 'paid'].contains(row['payment_status']))
          .toList();
      if (!mounted) return;
      final previousId = selectedEvent?.id;
      Map<String, dynamic>? selectedRow;
      for (final row in rows) {
        if (row['id']?.toString() == previousId) {
          selectedRow = row;
          break;
        }
      }
      selectedRow ??= rows.isEmpty ? null : rows.first;
      setState(() {
        _eligibleRows = rows;
        selectedEvent = selectedRow == null
            ? null
            : PatoghEvent.fromMap(selectedRow!);
        _selectedHasVenue = selectedRow?['venue_id'] != null;
        eventScore = (selectedRow?['my_rating_score'] as num?)?.toDouble() ?? 5;
        positive.text = selectedRow?['my_rating_comment']?.toString() ?? '';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectRemoteEvent(String? id) {
    if (id == null) return;
    Map<String, dynamic>? row;
    for (final item in _eligibleRows) {
      if (item['id']?.toString() == id) {
        row = item;
        break;
      }
    }
    if (row == null) return;
    final selected = row;
    setState(() {
      selectedEvent = PatoghEvent.fromMap(selected);
      _selectedHasVenue = selected['venue_id'] != null;
      eventScore = (selected['my_rating_score'] as num?)?.toDouble() ?? 5;
      positive.text = selected['my_rating_comment']?.toString() ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (AppConfig.useSupabase) return _buildRemote();
    return _buildDemo();
  }

  Widget _buildRemote() {
    final event = selectedEvent;
    return Scaffold(
      appBar: AppBar(
        title: const Text('بازخورد بعد از رویداد'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [IconButton(onPressed: _loading ? null : _loadRemoteEligibleEvents, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF173026), borderRadius: BorderRadius.circular(18)),
            child: const Row(children: [
              Icon(Icons.verified_rounded, color: PatoghTheme.green),
              SizedBox(width: 8),
              Expanded(child: Text(
                'فقط رویداد تکمیل‌شده با حضور ثبت‌شده در سرور قابل ارزیابی است. امتیاز رویداد و بازخورد میزبان جداگانه ثبت می‌شوند.',
                style: TextStyle(color: Color(0xFFBFE8D2), fontSize: 11, height: 1.6),
              )),
            ]),
          ),
          const SizedBox(height: 14),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null) ...[
            Text('دریافت رویدادهای واجد شرایط انجام نشد: $_error', style: const TextStyle(color: const Color(0xFFEEDCA6), height: 1.6)),
            TextButton.icon(onPressed: _loadRemoteEligibleEvents, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
          ],
          if (!_loading && _eligibleRows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Text('هنوز رویداد تکمیل‌شده‌ای با حضور تأییدشده برای ارزیابی وجود ندارد.', textAlign: TextAlign.center, style: TextStyle(color: PatoghTheme.muted, height: 1.7)),
            )
          else if (event != null) ...[
            DropdownButtonFormField<String>(
              initialValue: event.id,
              items: _eligibleRows.map((row) => DropdownMenuItem(
                value: row['id']?.toString(),
                child: Text(row['title']?.toString() ?? 'رویداد'),
              )).toList(),
              onChanged: _loading || _submitting ? null : _selectRemoteEvent,
              decoration: const InputDecoration(labelText: 'رویداد واجد شرایط'),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                Row(children: [
                  const Expanded(child: Text('امتیاز تجربه', style: TextStyle(fontWeight: FontWeight.w900))),
                  Text('${eventScore.toInt()}/5', style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900)),
                ]),
                Slider(
                  value: eventScore.clamp(1.0, 5.0).toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  onChanged: _submitting ? null : (value) => setState(() => eventScore = value),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            if (_selectedHasVenue)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
                child: Column(children: [
                  Row(children: [
                    const Expanded(child: Text('امتیاز فضای میزبان', style: TextStyle(fontWeight: FontWeight.w900))),
                    Text('${venueScore.round()}/5', style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900)),
                  ]),
                  Slider(
                    value: venueScore.clamp(1.0, 5.0).toDouble(),
                    min: 1, max: 5, divisions: 4,
                    onChanged: _submitting ? null : (value) => setState(() => venueScore = value),
                  ),
                ]),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: positive,
              minLines: 3,
              maxLines: 5,
              maxLength: 1200,
              decoration: const InputDecoration(labelText: 'نظر درباره تجربه رویداد (اختیاری)', hintText: 'چه چیزی خوب بود یا چه چیزی می‌تواند بهتر شود؟'),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _submitting ? null : _submitRemote,
              icon: _submitting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
              label: Text(_submitting ? 'در حال ثبت...' : (_eligibleRows.any((row) => row['id']?.toString() == event.id && row['my_rating_score'] != null) ? 'به‌روزرسانی بازخورد' : 'ثبت بازخورد تأییدشده')),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: PatoghTheme.surface2,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'بازخورد تجربه رویداد با اعتبار حرفه‌ای نقش‌ها متفاوت است.',
                    style: TextStyle(fontWeight: FontWeight.w900, height: 1.5),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'برای ارزیابی جداگانه عملکرد میزبان، برگزارکننده یا هماهنگ‌کننده و مشاهده بازخوردهای نقش‌محور، وارد داشبورد اعتبار حرفه‌ای شو.',
                    style: TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.6),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const RoleReputationDashboardPage(
                                  role: 'participant',
                                ),
                              ),
                            ),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: const Text('رفتن به اعتبار حرفه‌ای نقش‌ها'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _submitRemote() async {
    final event = selectedEvent;
    if (event == null || _submitting) return;
    setState(() => _submitting = true);
    try {
      await PlatformServices.submitEventFeedbackBundleV25(
        eventId: event.id,
        eventScore: eventScore.round(),
        venueScore: _selectedHasVenue ? venueScore.round() : null,
        comment: positive.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('بازخورد تأییدشده ثبت شد.')));
      }
      await _loadRemoteEligibleEvents();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ثبت بازخورد انجام نشد: $error')));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildDemo() {
    final event = selectedEvent;
    return Scaffold(
      appBar: AppBar(
        title: const Text('بازخورد بعد از رویداد'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
      ),
      body: event == null
          ? const Center(child: Text('رویدادی برای ارزیابی وجود ندارد.'))
          : ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFF173026), borderRadius: BorderRadius.circular(18)),
                  child: const Row(children: [
                    Icon(Icons.verified_rounded, color: PatoghTheme.green),
                    SizedBox(width: 8),
                    Expanded(child: Text('در Production فقط حضور تأییدشده اجازه ثبت امتیاز دارد.', style: TextStyle(color: Color(0xFFBFE8D2), fontSize: 11))),
                  ]),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: event.id,
                  items: appState.events.map((item) => DropdownMenuItem(value: item.id, child: Text(item.title))).toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => selectedEvent = appState.events.firstWhere((item) => item.id == value));
                  },
                  decoration: const InputDecoration(labelText: 'رویداد'),
                ),
                const SizedBox(height: 14),
                _score('خود رویداد', eventScore, (value) => setState(() => eventScore = value)),
                _score('میزبان', venueScore, (value) => setState(() => venueScore = value)),
                _score('برگزارکننده', organizerScore, (value) => setState(() => organizerScore = value)),
                _score('هماهنگ‌کننده / لیدر', coordinatorScore, (value) => setState(() => coordinatorScore = value)),
                _score('تعامل شرکت‌کنندگان', participantScore, (value) => setState(() => participantScore = value)),
                const SizedBox(height: 10),
                TextField(controller: positive, maxLines: 3, decoration: const InputDecoration(labelText: 'نکته مثبت')),
                const SizedBox(height: 10),
                TextField(controller: improvement, maxLines: 3, decoration: const InputDecoration(labelText: 'نکته قابل بهبود')),
                const SizedBox(height: 18),
                FilledButton.icon(onPressed: _submitDemo, icon: const Icon(Icons.send_rounded), label: const Text('ثبت بازخورد تأییدشده Demo')),
              ],
            ),
    );
  }

  Widget _score(String label, double value, ValueChanged<double> onChanged) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
    child: Column(children: [
      Row(children: [Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))), Text(value.toStringAsFixed(1), style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900))]),
      Slider(value: value, min: 1, max: 5, divisions: 8, onChanged: onChanged),
    ]),
  );

  Future<void> _submitDemo() async {
    final event = selectedEvent;
    if (event == null) return;
    final comment = [positive.text.trim(), improvement.text.trim()].where((item) => item.isNotEmpty).join(' • ');
    await appState.addFeedback(eventId: event.id, eventTitle: event.title, targetTitle: 'خود رویداد', targetType: 'رویداد', score: eventScore, comment: comment.isEmpty ? 'بازخورد ثبت‌شده توسط شرکت‌کننده' : comment);
    await appState.addFeedback(eventId: event.id, eventTitle: event.title, targetTitle: 'کافه روشن', targetType: 'میزبان', score: venueScore, comment: comment.isEmpty ? 'بازخورد میزبان' : comment);
    await appState.addFeedback(eventId: event.id, eventTitle: event.title, targetTitle: 'آژانس تجربه نو', targetType: 'برگزارکننده', score: organizerScore, comment: comment.isEmpty ? 'بازخورد برگزارکننده' : comment);
    await appState.addFeedback(eventId: event.id, eventTitle: event.title, targetTitle: 'مریم رضایی', targetType: 'هماهنگ‌کننده', score: coordinatorScore, comment: comment.isEmpty ? 'بازخورد هماهنگ‌کننده' : comment);
    await appState.addFeedback(eventId: event.id, eventTitle: event.title, targetTitle: 'کاربر پاتوق', targetType: 'شرکت‌کننده', score: participantScore, comment: comment.isEmpty ? 'بازخورد تعامل در جمع' : comment);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('بازخورد Demo ثبت شد.')));
    Navigator.of(context).pop();
  }
}
