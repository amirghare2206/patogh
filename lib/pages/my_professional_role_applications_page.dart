import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/models/professional_role_application.dart';
import 'package:patogh/pages/professional_role_application_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class MyProfessionalRoleApplicationsPage extends StatefulWidget {
  const MyProfessionalRoleApplicationsPage({super.key});

  @override
  State<MyProfessionalRoleApplicationsPage> createState() =>
      _MyProfessionalRoleApplicationsPageState();
}

class _MyProfessionalRoleApplicationsPageState
    extends State<MyProfessionalRoleApplicationsPage> {
  late Future<List<Map<String, dynamic>>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = PlatformServices.fetchMyProfessionalRoleApplications();
  }

  String _statusLabel(String status) =>
      RoleApplicationStatusX.fromKey(status).label;

  Color _statusColor(String status) => switch (status) {
    'approved' => const Color(0xFF72D7A0),
    'needs_changes' || 'rejected' => const Color(0xFFFFA36C),
    'pending' => const Color(0xFF8CB9FF),
    _ => Colors.white54,
  };

  String _date(dynamic value) {
    if (value == null) return '—';
    final parsed = DateTime.tryParse('$value')?.toLocal();
    if (parsed == null) return '$value';
    return '${parsed.year}/${parsed.month.toString().padLeft(2, '0')}/${parsed.day.toString().padLeft(2, '0')}';
  }

  Future<void> _openForm(
    Map<String, dynamic> item, {
    required bool resubmission,
  }) async {
    final role = UserRoleX.fromKey('${item['requested_role']}');
    final profile = Map<String, dynamic>.from(
      (item['professional_profile'] as Map?) ?? const {},
    );
    final docs = (item['documents'] as List? ?? const []);
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfessionalRoleApplicationPage(
          role: role,
          existingRequestId: resubmission ? '${item['id']}' : null,
          initialProfile: profile,
          existingDocumentCount: docs.length,
        ),
      ),
    );
    if (result == true && mounted) {
      await appState.refreshProfessionalRoles();
      setState(_reload);
    }
  }

  Future<void> _withdraw(Map<String, dynamic> item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('انصراف از درخواست'),
        content: const Text('درخواست در حال بررسی متوقف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('بازگشت'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('انصراف از درخواست'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _busy = true);
    try {
      await PlatformServices.withdrawProfessionalRoleApplication(
        '${item['id']}',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('درخواست متوقف شد.')));
      setState(_reload);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('انصراف انجام نشد: $error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _applicationCard(Map<String, dynamic> item) {
    final status = '${item['status'] ?? 'pending'}';
    final role = UserRoleX.fromKey('${item['requested_role']}');
    final profile = Map<String, dynamic>.from(
      (item['professional_profile'] as Map?) ?? const {},
    );
    final docs = (item['documents'] as List? ?? const []);
    final history = (item['review_history'] as List? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final title =
        profile['business_name'] ??
        profile['display_name'] ??
        profile['legal_name'] ??
        role.label;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF414A66)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.badge_outlined, color: PatoghTheme.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  role.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                _statusLabel(status),
                style: TextStyle(
                  color: _statusColor(status),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('$title', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 5),
          Text(
            'آخرین ارسال: ${_date(item['last_submitted_at'] ?? item['created_at'])} • نسخه ${item['revision'] ?? 1}',
            style: const TextStyle(color: Colors.white38, fontSize: 10),
          ),
          if ('${item['reviewer_note'] ?? ''}'.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF292016),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'پیام کارشناس بررسی',
                    style: TextStyle(
                      color: PatoghTheme.orange,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${item['reviewer_note']}',
                    style: const TextStyle(
                      color: Colors.white70,
                      height: 1.7,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'مدارک ثبت‌شده: ${docs.length}',
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
          if (history.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'سوابق بررسی',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11),
            ),
            ...history
                .take(3)
                .map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${_statusLabel('${entry['decision']}')} • ${_date(entry['created_at'])}'
                      '${'${entry['reviewer_note'] ?? ''}'.trim().isEmpty ? '' : ' — ${entry['reviewer_note']}'}',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
          ],
          if (RoleApplicationStatusX.fromKey(status).canResubmit) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _openForm(item, resubmission: true),
              icon: const Icon(Icons.edit_document),
              label: const Text('اصلاح اطلاعات و ارسال مجدد'),
            ),
          ] else if (RoleApplicationStatusX.fromKey(status).isFinal &&
              status != 'approved') ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _openForm(item, resubmission: false),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('ثبت درخواست جدید با اطلاعات قبلی'),
            ),
          ],
          if (RoleApplicationStatusX.fromKey(status).canWithdraw) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : () => _withdraw(item),
                child: const Text('انصراف از درخواست'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('درخواست‌های نقش حرفه‌ای'),
        actions: [
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: _busy ? null : () => setState(_reload),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'دریافت وضعیت درخواست‌ها ممکن نشد:\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            );
          }
          final items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text(
                  'هنوز درخواست نقش حرفه‌ای ثبت نکرده‌ای.\nاز بخش «نقش‌های من» می‌توانی درخواست بدهی.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, height: 1.8),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => setState(_reload),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: items.map(_applicationCard).toList(),
            ),
          );
        },
      ),
    );
  }
}
