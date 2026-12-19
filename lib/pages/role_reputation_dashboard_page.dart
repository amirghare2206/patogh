import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class RoleReputationDashboardPage extends StatefulWidget {
  final String role;
  const RoleReputationDashboardPage({super.key, required this.role});

  @override
  State<RoleReputationDashboardPage> createState() =>
      _RoleReputationDashboardPageState();
}

class _RoleReputationDashboardPageState
    extends State<RoleReputationDashboardPage> {
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _targets = [];
  List<Map<String, dynamic>> _authoredReviews = [];
  bool _loading = true;
  String? _error;
  bool _publicVisible = true;
  bool _visibilitySaving = false;

  static const Map<String, String> _roleLabels = {
    'participant': 'شرکت‌کننده',
    'organizer': 'برگزارکننده',
    'venue': 'میزبان',
    'coordinator': 'هماهنگ‌کننده / لیدر',
  };

  static const Map<String, Map<String, String>> _dimensionLabels = {
    'organizer': {
      'communication': 'ارتباط و پاسخ‌گویی',
      'planning': 'برنامه‌ریزی و نظم',
      'execution': 'کیفیت اجرا',
      'transparency': 'شفافیت و صداقت',
      'problem_solving': 'حل مسئله',
      'value': 'تناسب ارزش با هزینه',
    },
    'venue': {
      'cleanliness': 'نظافت و بهداشت',
      'facilities': 'امکانات و تجهیزات',
      'staff': 'رفتار کارکنان',
      'accessibility': 'دسترسی و راحتی',
      'safety': 'ایمنی',
      'accuracy': 'انطباق فضا با معرفی',
    },
    'coordinator': {
      'punctuality': 'وقت‌شناسی',
      'communication': 'ارتباط و اطلاع‌رسانی',
      'problem_solving': 'مدیریت شرایط و حل مسئله',
      'professionalism': 'رفتار حرفه‌ای',
      'care': 'توجه و همراهی',
    },
    'participant': {
      'respect': 'احترام به دیگران',
      'punctuality': 'وقت‌شناسی',
      'cooperation': 'همکاری و مشارکت',
      'community_conduct': 'رفتار مسئولانه در جمع',
    },
  };

  String get _roleLabel => _roleLabels[widget.role] ?? 'عضو پاتوق';

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _load();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.any(const <String>{
      'role_reviews_v16',
      'role_review_flags_v16',
      'role_review_appeals_v17',
      'role_review_moderation_history_v17',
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
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      if (!AppConfig.useSupabase) {
        throw StateError('برای نمایش اعتبار واقعی و ثبت بازخورد تأییدشده، نسخه متصل به سرور لازم است.');
      }
      final values = await Future.wait([
        PlatformServices.fetchMyRoleReputationV16(role: widget.role),
        PlatformServices.fetchMyReviewableTargetsV16(),
        PlatformServices.fetchMyAuthoredRoleReviewsV17(),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = Map<String, dynamic>.from(values[0] as Map);
        _publicVisible = _summary?['public_visible'] != false;
        _targets = (values[1] as List<Map<String, dynamic>>)
            .where((row) => row['target_role'] != widget.role ||
                row['target_user_id'] != PlatformServices.currentUserId)
            .toList();
        _authoredReviews = values[2] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reviews = (_summary?['reviews'] as List? ?? const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final metrics = Map<String, dynamic>.from(_summary?['metrics'] as Map? ?? const {});
    return Scaffold(
      appBar: AppBar(
        title: Text('اعتبار و پروفایل $_roleLabel'),
        actions: [IconButton(onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.cloud_off_rounded, size: 42, color: PatoghTheme.orange),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center,
                      style: const TextStyle(height: 1.7)),
                    TextButton(onPressed: _load, child: const Text('تلاش دوباره')),
                  ]),
                ))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      _summaryCard(),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        title: const Text('نمایش عمومی اعتبار من'),
                        subtitle: const Text('در پروفایل و صفحه رویدادها برای بازدیدکنندگان نمایش داده شود.'),
                        value: _publicVisible,
                        onChanged: _visibilitySaving ? null : _setVisibility,
                      ),
                      const SizedBox(height: 8),
                      _policyCard(),
                      const SizedBox(height: 20),
                      const Text('شاخص‌های اختصاصی این نقش',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 9),
                      if (metrics.isEmpty)
                        const _EmptyNote('پس از دریافت بازخوردهای تأییدشده، شاخص‌های عملکرد اینجا نمایش داده می‌شوند.')
                      else
                        ...metrics.entries.map((entry) => _metric(
                          _dimensionLabels[widget.role]?[entry.key] ?? entry.key,
                          (entry.value as num).toDouble(),
                        )),
                      const SizedBox(height: 20),
                      const Text('بازخوردهای دریافتی',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 9),
                      if (reviews.isEmpty)
                        const _EmptyNote('هنوز بازخورد تأییدشده‌ای ثبت نشده است؛ امتیاز یا سطحی به‌صورت ساختگی نمایش داده نمی‌شود.')
                      else
                        ...reviews.map(_reviewCard),
                      const SizedBox(height: 22),
                      const Text('بازخوردهای ثبت‌شده من',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 9),
                      if (_authoredReviews.isEmpty)
                        const _EmptyNote('هنوز بازخوردی از طرف شما ثبت نشده است.')
                      else
                        ..._authoredReviews.map(_authoredReviewCard),
                      const SizedBox(height: 22),
                      const Text('افرادی که می‌توانی به آن‌ها بازخورد بدهی',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      const Text('فقط ارتباط‌های تأییدشده با رویدادهای تکمیل‌شده در این فهرست قرار می‌گیرند.',
                        style: TextStyle(color: PatoghTheme.muted, height: 1.6, fontSize: 12)),
                      const SizedBox(height: 9),
                      if (_targets.isEmpty)
                        const _EmptyNote('در حال حاضر بازخورد تأییدنشده‌ای برای ثبت وجود ندارد.')
                      else
                        ..._targets.map(_targetCard),
                    ],
                  ),
                ),
    );
  }

  Future<void> _setVisibility(bool value) async {
    setState(() { _visibilitySaving = true; });
    try {
      await PlatformServices.setMyReputationVisibilityV16(isPublic: value);
      if (mounted) setState(() {
        _publicVisible = value;
        if (_summary != null) _summary!['public_visible'] = value;
        _visibilitySaving = false;
      });
    } catch (e) {
      if (mounted) setState(() { _visibilitySaving = false; });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تنظیم حریم خصوصی ذخیره نشد: $e')),
      );
    }
  }

  Widget _summaryCard() {
    final score = (_summary?['adjusted_score'] as num?)?.toDouble() ?? 0;
    final average = (_summary?['average_score'] as num?)?.toDouble() ?? 0;
    final count = (_summary?['review_count'] as num?)?.toInt() ?? 0;
    final confidence = (_summary?['confidence'] as num?)?.toInt() ?? 0;
    final tier = '${_summary?['tier'] ?? 'unranked'}';
    final tierLabel = switch (tier) {
      'emerging' => 'در حال رشد',
      'trusted' => 'قابل اعتماد',
      'professional' => 'حرفه‌ای',
      'elite' => 'برگزیده',
      _ => 'بدون سطح رتبه‌بندی',
    };
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: PatoghTheme.brandGradient,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.workspace_premium_rounded, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(child: Text(tierLabel,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18))),
          if (tier != 'unranked')
            const Chip(label: Text('اعتبار تأییدشده')),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _summaryStat('امتیاز تعدیل‌شده', count < 3 ? '—' : score.toStringAsFixed(2))),
          Expanded(child: _summaryStat('میانگین خام', count == 0 ? '—' : average.toStringAsFixed(2))),
          Expanded(child: _summaryStat('بازخورد معتبر', '$count')),
        ]),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LinearProgressIndicator(value: confidence / 100,
            minHeight: 7, backgroundColor: Colors.white24, color: Colors.white),
        ),
        const SizedBox(height: 5),
        Text('کفایت نمونه: $confidence٪ • رتبه‌بندی با حداقل ۳ تجربه آغاز می‌شود.',
          style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ]),
    );
  }

  Widget _summaryStat(String label, String value) => Column(children: [
    Text(value, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
    const SizedBox(height: 3),
    Text(label, textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.white70, fontSize: 10)),
  ]);

  Widget _policyCard() => const Card(
    child: Padding(
      padding: EdgeInsets.all(14),
      child: Text(
        'سطح اعتبار بر اساس تجربه‌های واقعی و تأییدشده محاسبه می‌شود، نه تعداد دنبال‌کننده یا خرید امتیاز. سطح بالاتر می‌تواند اعتماد اولیه و جایگاه رقابتی بهتری ایجاد کند؛ اما تضمین کیفیت آینده یا مجوز افزایش خودکار قیمت نیست. قیمت‌ها همچنان تابع شفافیت تعرفه، مقایسه بازار و سیاست‌های پاتوق هستند.',
        style: TextStyle(height: 1.7, color: PatoghTheme.muted, fontSize: 12),
      ),
    ),
  );

  Widget _metric(String label, double score) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(children: [
      Row(children: [
        Expanded(child: Text(label)),
        Text(score.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 5),
      LinearProgressIndicator(value: (score / 5).clamp(0, 1).toDouble(),
        minHeight: 7, borderRadius: BorderRadius.circular(20)),
    ]),
  );

  Widget _reviewCard(Map<String, dynamic> review) => Card(
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.verified_rounded, color: PatoghTheme.green, size: 18),
          const SizedBox(width: 6),
          Expanded(child: Text(
            review['reviewer_role'] == 'participant' ? 'شرکت‌کننده تأییدشده' : 'همکار حرفه‌ای تأییدشده',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
          Text('${review['score']}/5', style: const TextStyle(fontWeight: FontWeight.w900)),
        ]),
        if ('${review['event_title'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('${review['event_title']}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 11)),
        ],
        if ('${review['comment'] ?? ''}'.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${review['comment']}', style: const TextStyle(height: 1.6)),
        ],
        if ('${review['positive_note'] ?? ''}'.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('نقطه قوت: ${review['positive_note']}',
            style: const TextStyle(color: PatoghTheme.green, fontSize: 12)),
        ],
        if ('${review['improvement_note'] ?? ''}'.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('قابل بهبود: ${review['improvement_note']}',
            style: const TextStyle(color: PatoghTheme.orange, fontSize: 12)),
        ],
      ]),
    ),
  );

  Widget _authoredReviewCard(Map<String, dynamic> review) {
    final status = '${review['visibility_status'] ?? 'visible'}';
    final appealStatus = '${review['appeal_status'] ?? ''}';
    final canAppeal = status == 'hidden' && appealStatus != 'open';
    return Card(
      child: ListTile(
        leading: Icon(
          status == 'hidden' ? Icons.visibility_off_rounded : Icons.rate_review_rounded,
          color: status == 'hidden' ? PatoghTheme.orange : PatoghTheme.muted,
        ),
        title: Text('${review['event_title'] ?? 'رویداد'}'),
        subtitle: Text(
          'نقش هدف: ${_roleLabels['${review['target_role']}'] ?? review['target_role']} • '
          'وضعیت: ${status == 'hidden' ? 'پنهان‌شده' : status == 'under_review' ? 'در حال بررسی' : 'ثبت‌شده'}'
          '${appealStatus == 'open' ? ' • اعتراض در حال رسیدگی' : ''}',
        ),
        trailing: canAppeal
            ? TextButton(
                onPressed: () => _appeal(review),
                child: const Text('اعتراض'),
              )
            : const Icon(Icons.check_circle_outline_rounded, color: PatoghTheme.muted),
      ),
    );
  }

  Future<void> _appeal(Map<String, dynamic> review) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اعتراض به تصمیم رسیدگی'),
        content: TextField(
          controller: controller,
          minLines: 3,
          maxLines: 6,
          maxLength: 1500,
          decoration: const InputDecoration(
            labelText: 'دلیل اعتراض (حداقل ۱۰ نویسه)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('ارسال اعتراض'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.trim().length < 10) return;
    try {
      await PlatformServices.submitRoleReviewAppealV17(
        reviewId: '${review['review_id']}',
        reason: reason.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اعتراض برای بررسی ارسال شد.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ارسال اعتراض انجام نشد: $error')),
      );
    }
  }

  Widget _targetCard(Map<String, dynamic> target) {
    final targetRole = '${target['target_role']}';
    final reviewed = target['already_reviewed'] == true;
    final canEdit = target['can_edit'] == true;
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Icon(_roleIcon(targetRole))),
        title: Text('${target['target_name'] ?? _roleLabels[targetRole] ?? 'عضو پاتوق'}'),
        subtitle: Text('${target['event_title'] ?? 'رویداد تکمیل‌شده'} • ${_roleLabels[targetRole] ?? targetRole}'),
        trailing: reviewed
            ? Chip(label: Text(canEdit ? 'ویرایش بازخورد' : 'ثبت شده'))
            : const Icon(Icons.rate_review_outlined, color: PatoghTheme.orange),
        onTap: (reviewed && !canEdit) ? null : () => _openReview(target),
      ),
    );
  }

  IconData _roleIcon(String role) => switch (role) {
    'venue' => Icons.storefront_rounded,
    'organizer' => Icons.event_available_rounded,
    'coordinator' => Icons.support_agent_rounded,
    _ => Icons.person_rounded,
  };

  Future<void> _openReview(Map<String, dynamic> target) async {
    final targetRole = '${target['target_role']}';
    final labels = _dimensionLabels[targetRole] ?? const <String, String>{};
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RoleReviewForm(
        targetName: '${target['target_name'] ?? 'عضو پاتوق'}',
        eventTitle: '${target['event_title'] ?? 'رویداد'}',
        dimensions: labels,
        initialScores: Map<String, int>.from(
          (target['existing_dimensions'] as Map? ?? const {}).map(
            (key, value) => MapEntry('$key', (value as num).toInt()),
          ),
        ),
        initialComment: '${target['existing_comment'] ?? ''}',
        initialPositive: '${target['existing_positive_note'] ?? ''}',
        initialImprovement: '${target['existing_improvement_note'] ?? ''}',
        onSubmit: (scores, comment, positive, improvement) async {
          await PlatformServices.submitRoleReviewV16(
            eventId: '${target['event_id']}',
            targetUserId: '${target['target_user_id']}',
            targetRole: targetRole,
            contextRole: widget.role,
            dimensions: scores,
            publicComment: comment,
            positiveNote: positive,
            improvementNote: improvement,
          );
        },
      ),
    );
    if (result == true) await _load();
  }
}

class _RoleReviewForm extends StatefulWidget {
  final String targetName;
  final String eventTitle;
  final Map<String, String> dimensions;
  final Map<String, int> initialScores;
  final String initialComment;
  final String initialPositive;
  final String initialImprovement;
  final Future<void> Function(Map<String, int>, String, String, String) onSubmit;
  const _RoleReviewForm({
    required this.targetName,
    required this.eventTitle,
    required this.dimensions,
    this.initialScores = const {},
    this.initialComment = '',
    this.initialPositive = '',
    this.initialImprovement = '',
    required this.onSubmit,
  });

  @override
  State<_RoleReviewForm> createState() => _RoleReviewFormState();
}

class _RoleReviewFormState extends State<_RoleReviewForm> {
  late Map<String, int> _scores;
  final _comment = TextEditingController();
  final _positive = TextEditingController();
  final _improvement = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scores = {
      for (final key in widget.dimensions.keys)
        key: widget.initialScores[key] ?? 3,
    };
    _comment.text = widget.initialComment;
    _positive.text = widget.initialPositive;
    _improvement.text = widget.initialImprovement;
  }

  @override
  void dispose() {
    _comment.dispose();
    _positive.dispose();
    _improvement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(context).viewInsets.bottom + 18),
    child: SingleChildScrollView(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('ارزیابی ${widget.targetName}',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(widget.eventTitle, style: const TextStyle(color: PatoghTheme.muted)),
        const SizedBox(height: 15),
        ...widget.dimensions.entries.map((entry) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(entry.value)),
              Text('${_scores[entry.key]}/5', style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
            Slider(
              value: (_scores[entry.key] ?? 3).toDouble(),
              min: 1, max: 5, divisions: 4,
              onChanged: _saving ? null : (v) => setState(() => _scores[entry.key] = v.round()),
            ),
          ]),
        )),
        TextField(controller: _comment, maxLength: 1200, maxLines: 3,
          decoration: const InputDecoration(labelText: 'توضیح عمومی (اختیاری)', border: OutlineInputBorder())),
        const SizedBox(height: 9),
        TextField(controller: _positive, maxLength: 500,
          decoration: const InputDecoration(labelText: 'نقطه قوت (اختیاری)', border: OutlineInputBorder())),
        const SizedBox(height: 9),
        TextField(controller: _improvement, maxLength: 500,
          decoration: const InputDecoration(labelText: 'پیشنهاد بهبود (اختیاری)', border: OutlineInputBorder())),
        if (_error != null) Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error!, style: const TextStyle(color: const Color(0xFFEABBCB))),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : () async {
            setState(() { _saving = true; _error = null; });
            try {
              await widget.onSubmit(_scores, _comment.text.trim(), _positive.text.trim(), _improvement.text.trim());
              if (mounted) Navigator.of(context).pop(true);
            } catch (e) {
              if (mounted) setState(() { _error = e.toString(); _saving = false; });
            }
          },
          child: _saving
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('ثبت بازخورد تأییدشده'),
        ),
        const SizedBox(height: 5),
        const Text('فقط افرادی که در رویداد حضور تأییدشده داشته‌اند یا مسئولیت اجرایی ثبت‌شده داشته‌اند می‌توانند امتیاز بدهند.',
          style: TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.5)),
      ],
    )),
  );
}

class _EmptyNote extends StatelessWidget {
  final String text;
  const _EmptyNote(this.text);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: PatoghTheme.surface, borderRadius: BorderRadius.circular(14)),
    child: Text(text, style: const TextStyle(color: PatoghTheme.muted, height: 1.7, fontSize: 12)),
  );
}
