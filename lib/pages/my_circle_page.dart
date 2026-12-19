import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class MyCirclePage extends StatefulWidget {
  const MyCirclePage({super.key});

  @override
  State<MyCirclePage> createState() => _MyCirclePageState();
}

class _MyCirclePageState extends State<MyCirclePage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _memberships = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _ownedCircles = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _loadRemote();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('circle_members')) {
      _loadRemote();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _loadRemote() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        PlatformServices.fetchMyCircleMembershipsV14(),
        PlatformServices.fetchMyCirclesV14(),
      ]);
      final owned = <Map<String, dynamic>>[];
      for (final circle in results[1]) {
        final row = Map<String, dynamic>.from(circle);
        row['members'] = await PlatformServices.fetchCircleMembersV14(
          row['id']?.toString() ?? '',
        );
        owned.add(row);
      }
      if (!mounted) return;
      setState(() {
        _memberships = results[0];
        _ownedCircles = owned;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleOccasionNotifications(
    String circleId,
    bool enabled,
  ) async {
    try {
      await PlatformServices.setCircleOccasionNotificationPreferenceV14(
        circleId: circleId,
        enabled: enabled,
      );
      await _loadRemote();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ذخیره تنظیمات انجام نشد: $error')),
        );
      }
    }
  }

  Future<void> _respondToInvitation(String circleId, bool accept) async {
    try {
      await PlatformServices.respondCircleInvitationV14(
        circleId: circleId,
        accept: accept,
      );
      await _loadRemote();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ثبت پاسخ انجام نشد: $error')),
        );
      }
    }
  }

  Future<void> _createCircle() async {
    final title = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ساخت حلقه جدید'),
        content: TextField(
          controller: title,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'نام حلقه'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () async {
              if (title.text.trim().length < 2) return;
              try {
                await PlatformServices.createCircleV14(title.text.trim());
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                await _loadRemote();
              } catch (error) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('ساخت حلقه انجام نشد: $error')),
                  );
                }
              }
            },
            child: const Text('ایجاد حلقه'),
          ),
        ],
      ),
    );
    title.dispose();
  }

  Future<void> _inviteMember(String circleId) async {
    final phone = TextEditingController();
    final relation = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('دعوت عضو به حلقه'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'شماره موبایل ثبت‌شده در پاتوق',
                hintText: '09...',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: relation,
              decoration: const InputDecoration(labelText: 'نسبت (اختیاری)'),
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
              if (phone.text.trim().isEmpty) return;
              try {
                await PlatformServices.inviteCircleMemberV14(
                  circleId: circleId,
                  phone: phone.text.trim(),
                  relationLabel: relation.text.trim(),
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                await _loadRemote();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('دعوت‌نامه در پاتوق ثبت شد.')),
                  );
                }
              } catch (error) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('ارسال دعوت انجام نشد: $error')),
                  );
                }
              }
            },
            child: const Text('ارسال دعوت'),
          ),
        ],
      ),
    );
    phone.dispose();
    relation.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('حلقه من'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          if (AppConfig.useSupabase)
            IconButton(
              onPressed: _loading ? null : _loadRemote,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'تازه‌سازی',
            ),
        ],
      ),
      body: AppConfig.useSupabase ? _buildRemoteBody() : _buildDemoBody(),
    );
  }

  Widget _buildRemoteBody() {
    if (_loading && _memberships.isEmpty && _ownedCircles.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'اعضای حلقه فقط با رضایت خودشان اعلان‌های مناسبت را دریافت می‌کنند. دعوت، پذیرش عضویت و تنظیم رضایت همگی روی سرور ثبت می‌شوند.',
          style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _loading ? null : _createCircle,
          icon: const Icon(Icons.add_rounded),
          label: const Text('ساخت حلقه جدید'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: const Color(0xFFEABBCB))),
        ],
        const SizedBox(height: 18),
        const Text(
          'دعوت‌هایی که دریافت کرده‌ای',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        ..._memberships.where((item) => item['status'] == 'pending').map((membership) {
          final circleId = membership['circle_id']?.toString() ?? '';
          final title = membership['circle_title']?.toString() ?? 'حلقه';
          final owner = membership['owner_name']?.toString() ?? 'صاحب حلقه';
          return Container(
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF20263B),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('دعوت از طرف $owner', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _loading || circleId.isEmpty
                            ? null
                            : () => _respondToInvitation(circleId, false),
                        child: const Text('رد دعوت'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _loading || circleId.isEmpty
                            ? null
                            : () => _respondToInvitation(circleId, true),
                        child: const Text('پذیرش'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        if (_memberships.where((item) => item['status'] == 'pending').isEmpty)
          const Text('دعوت در انتظاری نداری.'),
        const SizedBox(height: 18),
        const Text(
          'حلقه‌هایی که عضو آن‌ها هستی',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        ..._memberships.where((item) => item['status'] == 'accepted').map((membership) {
          final circleId = membership['circle_id']?.toString() ?? '';
          final circleTitle = membership['circle_title']?.toString() ?? 'حلقه';
          final owner = membership['owner_name']?.toString() ?? 'صاحب حلقه';
          final relation = membership['relation_label']?.toString() ?? '';
          final enabled = membership['notify_on_owner_occasion'] == true;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF20263B),
              borderRadius: BorderRadius.circular(18),
            ),
            child: SwitchListTile(
              value: enabled,
              onChanged: _loading || circleId.isEmpty
                  ? null
                  : (value) => _toggleOccasionNotifications(circleId, value),
              secondary: const CircleAvatar(
                backgroundColor: Color(0xFF2A314A),
                child: Icon(Icons.groups_rounded, color: PatoghTheme.orange),
              ),
              title: Text(
                circleTitle,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: Text(
                '$owner${relation.isEmpty ? '' : ' • $relation'}\n'
                'یادآوری مناسبت‌های صاحب حلقه',
                style: const TextStyle(
                  color: Color(0xFFC2C9D9),
                  fontSize: 10,
                  height: 1.5,
                ),
              ),
            ),
          );
        }),
        if (_memberships.where((item) => item['status'] == 'accepted').isEmpty)
          const Text('عضویت پذیرفته‌شده‌ای برای این حساب ثبت نشده است.'),
        const SizedBox(height: 18),
        const Text(
          'حلقه‌هایی که ساخته‌ای',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        if (_ownedCircles.isEmpty)
          const Text('هنوز حلقه‌ای نساخته‌ای.'),
        ..._ownedCircles.map((circle) {
          final count = (circle['member_count'] as num?)?.toInt() ?? 0;
          final circleId = circle['id']?.toString() ?? '';
          final members = (circle['members'] as List? ?? const [])
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF20263B),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.people_alt_rounded, color: PatoghTheme.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        circle['title']?.toString() ?? 'حلقه',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                    Text('$count عضو', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 10)),
                  ],
                ),
                const SizedBox(height: 8),
                ...members.map((member) {
                  final status = member['status']?.toString() ?? 'pending';
                  final name = member['name']?.toString() ?? 'کاربر';
                  final relation = member['relation_label']?.toString() ?? '';
                  final statusLabel = switch (status) {
                    'accepted' => 'پذیرفته‌شده',
                    'declined' => 'رد شده',
                    'blocked' => 'مسدود',
                    _ => 'در انتظار',
                  };
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(name),
                    subtitle: Text('$relation • $statusLabel'),
                  );
                }),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: _loading || circleId.isEmpty
                      ? null
                      : () => _inviteMember(circleId),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('دعوت عضو با شماره موبایل'),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildDemoBody() {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'دوستان و اعضای خانواده را اضافه کن. اگر خودشان اجازه بدهند، وقتی در یک رویداد شرکت کردی پاتوق می‌تواند به‌جای تو خبرشان کند.',
              style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
            ),
            const SizedBox(height: 16),
            ...appState.circleMembers.map(
              (member) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(18),
                  child: SwitchListTile(
                    value: member.notifyOnEventJoin,
                    onChanged: member.accepted
                        ? (_) => appState.toggleCircleNotification(member.id)
                        : null,
                    secondary: CircleAvatar(
                      backgroundColor: const Color(0xFF2A314A),
                      child: Text(member.name.characters.first),
                    ),
                    title: Text(
                      member.name,
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    subtitle: Text(
                      member.accepted
                          ? '${member.relation} • ارتباط تأییدشده'
                          : '${member.relation} • منتظر تأیید',
                      style: TextStyle(
                        color: member.accepted
                            ? PatoghTheme.green
                            : const Color(0xFFEEDCA6),
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _invite(context),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('دعوت دوست یا عضو خانواده'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _invite(BuildContext context) async {
    final name = TextEditingController();
    final relation = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('دعوت به حلقه من'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'نام / شماره کاربر'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: relation,
              decoration: const InputDecoration(
                labelText: 'نسبت؛ دوست، همسر، خواهر...',
              ),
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
              if (name.text.trim().isEmpty) return;
              await appState.addCircleMember(
                name.text.trim(),
                relation.text.trim(),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('ارسال دعوت'),
          ),
        ],
      ),
    );
    name.dispose();
    relation.dispose();
  }
}
