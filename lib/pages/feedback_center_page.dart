import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/post_event_feedback_page.dart';
import 'package:patogh/pages/reputation_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class FeedbackCenterPage extends StatefulWidget {
  const FeedbackCenterPage({super.key});

  @override
  State<FeedbackCenterPage> createState() => _FeedbackCenterPageState();
}

class _FeedbackCenterPageState extends State<FeedbackCenterPage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _reservations = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _loadRemote();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.any(const <String>{'event_operations', 'event_engagement'}.contains)) {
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
      final rows = (result['reservations'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (mounted) setState(() => _reservations = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isVerifiedAttendance(Map<String, dynamic> row) =>
      row['self_checked_in'] == true &&
      ['reserved', 'confirmed'].contains(row['reservation_status']) &&
      ['not_required', 'paid'].contains(row['payment_status']);

  bool _isFeedbackEligible(Map<String, dynamic> row) =>
      _isVerifiedAttendance(row) &&
      ['completed', 'archived'].contains(row['lifecycle_status']);

  bool get _eligible => _reservations.any(_isFeedbackEligible);

  List<Map<String, dynamic>> get _rated => _reservations.where((row) =>
      _isFeedbackEligible(row) && row['my_rating_score'] != null).toList();

  @override
  Widget build(BuildContext context) {
    if (AppConfig.useSupabase) return _buildRemote();
    return _buildDemo();
  }

  Widget _buildRemote() {
    final attended = _reservations.where(_isVerifiedAttendance).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('اعتبار، حضور و بازخورد'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [IconButton(onPressed: _loading ? null : _loadRemote, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: RefreshIndicator(
        onRefresh: _loadRemote,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('سوابق حضور تأییدشده', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: _stat('حضور ثبت‌شده', '$attended')),
                  Expanded(child: _stat('بازخورد ثبت‌شده', '${_rated.length}')),
                ]),
                const SizedBox(height: 10),
                const Text(
                  'امتیاز حضور یا بدهی مالی ساختگی نمایش داده نمی‌شود. اطلاعات بدهی در این نسخه از یک دفترکل مستقل قابل استخراج نیست.',
                  style: TextStyle(color: PatoghTheme.muted, fontSize: 10, height: 1.6),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null) ...[
              Text('دریافت سوابق انجام نشد: $_error', style: const TextStyle(color: const Color(0xFFEEDCA6), height: 1.6)),
              TextButton.icon(onPressed: _loadRemote, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
            ],
            FilledButton.icon(
              onPressed: !_eligible || _loading
                  ? null
                  : () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PostEventFeedbackPage()));
                      if (mounted) _loadRemote();
                    },
              icon: const Icon(Icons.rate_review_rounded),
              label: const Text('ثبت بازخورد برای حضور تأییدشده'),
            ),
            if (!_eligible && !_loading)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('پس از پایان رویداد و ثبت حضور توسط برگزارکننده، امکان ثبت بازخورد فعال می‌شود.', style: TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.6)),
              ),
            const SizedBox(height: 18),
            const Text('بازخوردهای من', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            const SizedBox(height: 9),
            if (_rated.isEmpty && !_loading)
              const Text('هنوز بازخوردی از طرف این حساب ثبت نشده است.', style: TextStyle(color: PatoghTheme.muted))
            else
              ..._rated.map((row) => Container(
                margin: const EdgeInsets.only(bottom: 9),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(17)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.verified_rounded, color: PatoghTheme.green, size: 16),
                    const SizedBox(width: 6),
                    Expanded(child: Text(row['title']?.toString() ?? 'رویداد', style: const TextStyle(fontWeight: FontWeight.w900))),
                    Text('${row['my_rating_score']}/5', style: const TextStyle(fontWeight: FontWeight.w900)),
                  ]),
                  if ((row['my_rating_comment']?.toString() ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(row['my_rating_comment'].toString(), style: const TextStyle(height: 1.6)),
                  ],
                ]),
              )),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(children: [
    Text(value, style: const TextStyle(color: PatoghTheme.orange, fontSize: 24, fontWeight: FontWeight.w900)),
    const SizedBox(height: 4),
    Text(label, textAlign: TextAlign.center, style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
  ]);

  Widget _buildDemo() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('اعتبار، حضور و بازخورد'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(18),
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PostEventFeedbackPage())),
              icon: const Icon(Icons.rate_review_rounded),
              label: const Text('ثبت بازخورد بعد از رویداد'),
            ),
            const SizedBox(height: 14),
            _demoAttendance(),
            const SizedBox(height: 14),
            _demoEntityLinks(context),
            const SizedBox(height: 14),
            _demoVerifiedFeedback(),
          ],
        ),
      ),
    );
  }

  Widget _demoAttendance() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('اعتبار حضور من', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text('${appState.attendanceReputation}/100', style: const TextStyle(color: PatoghTheme.orange, fontSize: 26, fontWeight: FontWeight.w900))),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('بدهی باز', style: TextStyle(color: PatoghTheme.muted, fontSize: 10)),
          Text('${appState.outstandingDebt} تومان', style: TextStyle(color: appState.outstandingDebt > 0 ? const Color(0xFFFF9B9B) : PatoghTheme.green, fontWeight: FontWeight.w900)),
        ]),
      ]),
      const SizedBox(height: 8),
      ...appState.attendanceHistory.map((item) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(children: [
          Icon(item.impact < 0 ? Icons.trending_down_rounded : Icons.check_circle_outline_rounded, size: 16, color: item.impact < 0 ? const Color(0xFFFF9B9B) : PatoghTheme.green),
          const SizedBox(width: 6),
          Expanded(child: Text(item.title)),
          Text(item.status, style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
        ]),
      )),
      if (appState.outstandingDebt > 0) ...[
        const SizedBox(height: 10),
        FilledButton(onPressed: appState.settleDebt, child: const Text('تسویه بدهی Demo')),
      ],
    ]),
  );

  Widget _demoEntityLinks(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('صفحه اعتبار موجودیت‌ها', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
      const SizedBox(height: 8),
      _demoButton(context, 'کافه روشن', 'venue-roshan'),
      _demoButton(context, 'آژانس تجربه نو', 'org-novin'),
      _demoButton(context, 'مریم رضایی • هماهنگ‌کننده', 'coord-demo'),
      _demoButton(context, 'شب بازی پاتوق • رویداد', 'event-demo'),
      _demoButton(context, 'اعتبار شرکت‌کننده', 'user-demo'),
    ]),
  );

  Widget _demoButton(BuildContext context, String title, String id) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: OutlinedButton.icon(
      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReputationPage(reputationId: id))),
      icon: const Icon(Icons.verified_rounded),
      label: Text(title),
    ),
  );

  Widget _demoVerifiedFeedback() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('بازخوردهای تأییدشده اخیر', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
    const SizedBox(height: 10),
    if (appState.feedbackEntries.isEmpty)
      const Text('هنوز بازخورد نمایشی ثبت نشده.', style: TextStyle(color: PatoghTheme.muted))
    else
      ...appState.feedbackEntries.map((item) => Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.verified_rounded, size: 16, color: PatoghTheme.green),
            const SizedBox(width: 6),
            Expanded(child: Text(item.targetTitle, style: const TextStyle(fontWeight: FontWeight.w900))),
            Text('${item.score}/5'),
          ]),
          const SizedBox(height: 7),
          Text(item.comment, style: const TextStyle(height: 1.6)),
          Text(item.eventTitle, style: const TextStyle(color: PatoghTheme.muted, fontSize: 9)),
        ]),
      )),
  ]);
}
