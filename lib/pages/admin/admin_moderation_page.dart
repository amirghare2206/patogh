import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminModerationPage extends StatefulWidget {
  const AdminModerationPage({super.key});

  @override
  State<AdminModerationPage> createState() => _AdminModerationPageState();
}

class _AdminModerationPageState extends State<AdminModerationPage> {
  String _status = 'open';
  late Future<List<Map<String, dynamic>>> _reports;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _reports = _load();
  }

  void _onSharedDataChanged() {
    if (!mounted) return;
    if (appState.lastRealtimeTables.contains('social') ||
        appState.lastRealtimeTables.contains('moderation_reports')) {
      _reload();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() {
    return PlatformServices.fetchAdminModerationReportsV14(
      status: _status == 'all' ? null : _status,
    );
  }

  void _reload() {
    setState(() => _reports = _load());
  }

  String _statusLabel(String status) => switch (status) {
        'open' => 'باز',
        'reviewing' => 'در حال بررسی',
        'resolved' => 'رسیدگی‌شده',
        'dismissed' => 'ردشده',
        _ => status,
      };

  String _targetLabel(String type) => switch (type) {
        'user' => 'کاربر',
        'event' => 'رویداد',
        'post' => 'پست',
        'comment' => 'کامنت تایم‌لاین',
        'event_discussion' => 'دیدگاه رویداد',
        'event_rating' => 'بازخورد رویداد',
        'story' => 'استوری',
        'community' => 'گروه / کانال',
        'message' => 'پیام',
        _ => 'سایر',
      };

  Future<void> _moderateContent(Map<String, dynamic> report, String action) async {
    final type = '${report['target_type'] ?? ''}';
    final id = '${report['target_id'] ?? ''}';
    if (!const {'post','comment','event_discussion','event_rating','story','message'}.contains(type) || id.isEmpty) return;
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(action == 'hide' ? 'پنهان‌سازی محتوای گزارش‌شده' : 'بازگردانی محتوای پنهان‌شده'),
        content: TextField(controller: controller, minLines: 2, maxLines: 4, maxLength: 1000, decoration: const InputDecoration(labelText: 'دلیل تصمیم ادمین')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: Text(action == 'hide' ? 'پنهان‌سازی' : 'بازگردانی')),
        ],
      ),
    );
    controller.dispose();
    if (note == null || note.length < 3) return;
    try {
      await PlatformServices.moderateSocialContentV19(targetType: type, targetId: id, action: action, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(action == 'hide' ? 'محتوا پنهان شد و در گزارش مدیریتی ثبت شد.' : 'محتوا بازگردانی شد.')));
      _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('پنهان‌سازی انجام نشد: $error')));
    }
  }

  Future<void> _review(Map<String, dynamic> report, String decision) async {
    final noteController = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          decision == 'reviewing'
              ? 'شروع بررسی گزارش'
              : decision == 'resolved'
                  ? 'ثبت نتیجه رسیدگی'
                  : 'رد گزارش',
        ),
        content: TextField(
          controller: noteController,
          minLines: 2,
          maxLines: 4,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'یادداشت ادمین (الزامی)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              noteController.text.trim(),
            ),
            child: const Text('ثبت تصمیم'),
          ),
        ],
      ),
    );
    noteController.dispose();
    if (note == null || note.length < 3) return;

    try {
      await PlatformServices.reviewModerationReportV14(
        reportId: '${report['id']}',
        decision: decision,
        note: note,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('نتیجه بررسی گزارش ثبت شد.')),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ثبت نتیجه انجام نشد: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('گزارش تخلف و نظارت'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
            child: DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'وضعیت گزارش'),
              items: const [
                DropdownMenuItem(value: 'open', child: Text('باز')),
                DropdownMenuItem(value: 'reviewing', child: Text('در حال بررسی')),
                DropdownMenuItem(value: 'resolved', child: Text('رسیدگی‌شده')),
                DropdownMenuItem(value: 'dismissed', child: Text('ردشده')),
                DropdownMenuItem(value: 'all', child: Text('همه گزارش‌ها')),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _status = value;
                  _reports = _load();
                });
              },
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _reports,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _empty(
                    'گزارش‌ها در دسترس نیستند',
                    'اتصال سرور یا مجوز ادمین را بررسی کن.',
                  );
                }
                final reports = snapshot.data ?? const <Map<String, dynamic>>[];
                if (reports.isEmpty) {
                  return _empty('گزارشی وجود ندارد', 'در این وضعیت گزارشی ثبت نشده است.');
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(18),
                  itemCount: reports.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final report = reports[index];
                    final status = '${report['status'] ?? ''}';
                    final target = '${report['target_type'] ?? 'other'}';
                    final targetName = report['target_user_name'] ??
                        report['event_title'] ??
                        report['target_id'] ??
                        'هدف گزارش';
                    return Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: PatoghTheme.surface,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.report_problem_rounded, color: PatoghTheme.orange),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${report['reason'] ?? 'گزارش بدون عنوان'}',
                                  style: const TextStyle(fontWeight: FontWeight.w900),
                                ),
                              ),
                              Chip(label: Text(_statusLabel(status))),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${_targetLabel(target)} • $targetName',
                            style: const TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                          Text(
                            'گزارش‌دهنده: ${report['reporter_name'] ?? 'کاربر حذف‌شده'}',
                            style: const TextStyle(color: Colors.white54, fontSize: 10),
                          ),
                          if ((report['details'] as String?)?.isNotEmpty == true) ...[
                            const SizedBox(height: 8),
                            Text('${report['details']}', style: const TextStyle(height: 1.5)),
                          ],
                          if ((report['review_note'] as String?)?.isNotEmpty == true) ...[
                            const SizedBox(height: 8),
                            Text(
                              'یادداشت بررسی: ${report['review_note']}',
                              style: const TextStyle(color: PatoghTheme.orange, fontSize: 11),
                            ),
                          ],
                          if (status == 'open' || status == 'reviewing') ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (const {'post','comment','event_discussion','event_rating','story','message'}.contains(target) && report['target_hidden'] != true)
                                  OutlinedButton.icon(
                                    onPressed: () => _moderateContent(report, 'hide'),
                                    icon: const Icon(Icons.visibility_off_rounded),
                                    label: const Text('پنهان‌سازی محتوا'),
                                  ),
                                if (const {'post','comment','event_discussion','event_rating','story','message'}.contains(target) && report['target_hidden'] == true)
                                  OutlinedButton.icon(
                                    onPressed: () => _moderateContent(report, 'restore'),
                                    icon: const Icon(Icons.visibility_rounded),
                                    label: const Text('بازگردانی محتوا'),
                                  ),
                                OutlinedButton(
                                  onPressed: () => _review(report, 'reviewing'),
                                  child: const Text('در حال بررسی'),
                                ),
                                FilledButton(
                                  onPressed: () => _review(report, 'resolved'),
                                  child: const Text('رسیدگی شد'),
                                ),
                                TextButton(
                                  onPressed: () => _review(report, 'dismissed'),
                                  child: const Text('رد گزارش'),
                                ),
                              ],
                            ),
                          ],
                          if (status != 'open' && status != 'reviewing' && report['target_hidden'] == true) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () => _moderateContent(report, 'restore'),
                              icon: const Icon(Icons.visibility_rounded),
                              label: const Text('بازگردانی محتوای پنهان‌شده'),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(String title, String body) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.shield_outlined, size: 42, color: PatoghTheme.orange),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ],
      ),
    ),
  );
}
