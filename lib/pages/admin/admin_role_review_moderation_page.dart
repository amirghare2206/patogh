import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminRoleReviewModerationPage extends StatefulWidget {
  const AdminRoleReviewModerationPage({super.key});

  @override
  State<AdminRoleReviewModerationPage> createState() =>
      _AdminRoleReviewModerationPageState();
}

class _AdminRoleReviewModerationPageState
    extends State<AdminRoleReviewModerationPage> {
  String _status = 'needs_review';
  late Future<List<Map<String, dynamic>>> _queue;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _queue = _load();
  }

  void _onSharedDataChanged() {
    if (!mounted) return;
    if (appState.lastRealtimeTables.any(const <String>{
      'role_reviews_v16',
      'role_review_flags_v16',
      'role_review_appeals_v17',
      'role_review_moderation_history_v17',
    }.contains)) {
      _reload();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() =>
      PlatformServices.fetchAdminRoleReviewQueueV17(status: _status);

  void _reload() => setState(() => _queue = _load());

  Future<String?> _noteDialog(String title, {String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'یادداشت مستند ادمین (حداقل ۳ نویسه)',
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
            child: const Text('ثبت تصمیم'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().length < 3) return null;
    return value.trim();
  }

  Future<void> _showHistory(Map<String, dynamic> item) async {
    try {
      final rows = await PlatformServices.fetchRoleReviewModerationHistoryV17(
        '${item['review_id']}',
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تاریخچه رسیدگی'),
          content: SizedBox(
            width: 420,
            child: rows.isEmpty
                ? const Text('برای این بازخورد هنوز تصمیم مدیریتی ثبت نشده است.')
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: rows.map((row) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          row['decision'] == 'hide' ? 'پنهان‌سازی' : 'بازگردانی',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        subtitle: Text(
                          '${row['actor_name'] ?? 'مدیر'} • ${row['note'] ?? ''}\n'
                          '${row['previous_visibility']} ← ${row['new_visibility']}',
                        ),
                      )).toList(),
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بستن'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('دریافت تاریخچه انجام نشد: $error')),
      );
    }
  }

  Future<void> _moderate(Map<String, dynamic> item, String decision) async {
    final note = await _noteDialog(
      decision == 'hide' ? 'خارج‌کردن بازخورد از نمایش عمومی' : 'بازگرداندن بازخورد',
    );
    if (note == null) return;
    try {
      await PlatformServices.moderateRoleReviewV17(
        reviewId: '${item['review_id']}',
        decision: decision,
        note: note,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تصمیم رسیدگی ثبت شد.')),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ثبت تصمیم انجام نشد: $error')),
      );
    }
  }

  Future<void> _resolveAppeal(
    Map<String, dynamic> item,
    String decision,
  ) async {
    final note = await _noteDialog(
      decision == 'restore' ? 'پذیرش اعتراض و بازگردانی بازخورد' : 'رد اعتراض و حفظ تصمیم',
    );
    if (note == null) return;
    try {
      await PlatformServices.resolveRoleReviewAppealV17(
        appealId: '${item['appeal_id']}',
        decision: decision,
        note: note,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('نتیجه اعتراض ثبت شد.')),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('رسیدگی به اعتراض انجام نشد: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('رسیدگی به اعتبار و بازخوردها'),
        actions: [
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: DropdownButtonFormField<String>(
              value: _status,
              decoration: const InputDecoration(
                labelText: 'صف رسیدگی',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'needs_review', child: Text('نیازمند رسیدگی / اعتراض باز')),
                DropdownMenuItem(value: 'under_review', child: Text('در حال بررسی')),
                DropdownMenuItem(value: 'hidden', child: Text('پنهان‌شده‌ها')),
                DropdownMenuItem(value: 'all', child: Text('همه')),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _status = value;
                  _queue = _load();
                });
              },
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _queue,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('دریافت صف رسیدگی ممکن نشد: ${snapshot.error}',
                              textAlign: TextAlign.center),
                          TextButton(onPressed: _reload, child: const Text('تلاش دوباره')),
                        ],
                      ),
                    ),
                  );
                }
                final items = snapshot.data ?? const [];
                if (items.isEmpty) {
                  return const Center(child: Text('موردی در این صف وجود ندارد.'));
                }
                return RefreshIndicator(
                  onRefresh: () async => _reload(),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                    itemCount: items.length,
                    itemBuilder: (context, index) => _card(items[index]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> item) {
    final flags = (item['open_flags'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final appealOpen = item['has_open_appeal'] == true;
    final visibility = '${item['visibility_status'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${item['event_title'] ?? 'رویداد'}',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                Chip(label: Text(visibility == 'under_review'
                    ? 'در حال بررسی'
                    : visibility == 'hidden' ? 'پنهان' : 'نمایان')),
              ],
            ),
            const SizedBox(height: 5),
            Text('نویسنده: ${item['reviewer_name'] ?? 'کاربر'} • هدف: ${item['target_name'] ?? 'کاربر'}'),
            Text('نقش هدف: ${item['target_role'] ?? ''} • امتیاز: ${item['overall_score'] ?? ''}/5'),
            if ('${item['public_comment'] ?? ''}'.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${item['public_comment']}', style: const TextStyle(height: 1.5)),
            ],
            const SizedBox(height: 8),
            Text('گزارش‌های باز: ${item['open_flag_count'] ?? 0}',
                style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w800)),
            ...flags.map((flag) => Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text('• ${flag['reason'] ?? ''}',
                  style: const TextStyle(color: PatoghTheme.muted, fontSize: 12)),
            )),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _showHistory(item),
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('تاریخچه تصمیم‌ها'),
              ),
            ),
            if (appealOpen) ...[
              const Divider(height: 22),
              const Text('اعتراض نویسنده', style: TextStyle(fontWeight: FontWeight.w900)),
              Text('${item['appeal_reason'] ?? ''}', style: const TextStyle(height: 1.5)),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => _resolveAppeal(item, 'restore'),
                    child: const Text('پذیرش اعتراض و بازگردانی'),
                  ),
                  TextButton(
                    onPressed: () => _resolveAppeal(item, 'keep_hidden'),
                    child: const Text('رد اعتراض'),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _moderate(item, 'hide'),
                    icon: const Icon(Icons.visibility_off_rounded),
                    label: const Text('پنهان‌سازی'),
                  ),
                  TextButton.icon(
                    onPressed: () => _moderate(item, 'restore'),
                    icon: const Icon(Icons.visibility_rounded),
                    label: const Text('بازگردانی'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
