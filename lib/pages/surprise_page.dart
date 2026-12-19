import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v10_models.dart';
import 'package:patogh/state/v10_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class SurprisePage extends StatefulWidget {
  const SurprisePage({super.key});

  @override
  State<SurprisePage> createState() => _SurprisePageState();
}

class _SurprisePageState extends State<SurprisePage> {
  @override
  void initState() {
    super.initState();
    if (AppConfig.useSupabase) {
      Future.microtask(() => v10State.loadRemoteData()).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: v10State,
        builder: (context, _) {
          return Scaffold(
            body: ListView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 110),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('سورپرایز', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                          SizedBox(height: 3),
                          Text('با آدم‌هایی که خودت انتخاب می‌کنی یک غافلگیری واقعی بساز.',
                            style: TextStyle(color: Color(0xFFADB6CA), fontSize: 11)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => v10State.loadRemoteData().catchError((_) {}), icon: const Icon(Icons.refresh_rounded)),
                    IconButton.filled(onPressed: () => _createSurprise(context), icon: const Icon(Icons.add_rounded)),
                  ],
                ),
                if (v10State.remoteError != null)
                  _notice('بارگذاری اطلاعات سورپرایز ناموفق بود: ${v10State.remoteError}'),
                if (v10State.remoteLoading) const LinearProgressIndicator(),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF503040), Color(0xFF1A1718)]),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.card_giftcard_rounded, color: PatoghTheme.orange, size: 38),
                      SizedBox(height: 10),
                      Text('سورپرایز از دید فرد هدف مخفی می‌ماند', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                      SizedBox(height: 6),
                      Text('فرد هدف تا زمان رونمایی به برنامه، فهرست همراهان و ایده‌ها دسترسی ندارد. همراهان فقط پس از پذیرش دعوت می‌توانند همکاری کنند.',
                        style: TextStyle(color: Color(0xFFE0E4EE), fontSize: 11, height: 1.7)),
                    ],
                  ),
                ),
                if (v10State.surpriseInvites.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text('دعوت‌های دریافتی', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  ...v10State.surpriseInvites.map(_inviteCard),
                ],
                const SizedBox(height: 18),
                const Text('برنامه‌های من و سورپرایزهای پذیرفته‌شده', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                if (v10State.surprises.isEmpty)
                  _notice('هنوز برنامه سورپرایزی ثبت نشده است.'),
                ...v10State.surprises.map((plan) => _surpriseCard(context, plan)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _notice(String text) => Container(
    margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFF2A314A), borderRadius: BorderRadius.circular(12)),
    child: Text(text, style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11, height: 1.6)),
  );

  Widget _inviteCard(Map<String, dynamic> invite) {
    final memberId = invite['member_id']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFF2A314A), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(invite['title']?.toString() ?? 'دعوت سورپرایز', style: const TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text('${invite['creator_name'] ?? 'کاربر پاتوق'} • ${invite['member_role'] ?? 'همراه'}',
          style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: memberId.isEmpty ? null : () => _respondInvite(memberId, false), child: const Text('رد دعوت'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(onPressed: memberId.isEmpty ? null : () => _respondInvite(memberId, true), child: const Text('پذیرش و همکاری'))),
        ]),
      ]),
    );
  }

  Widget _surpriseCard(BuildContext context, SurprisePlan plan) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.celebration_rounded, color: PatoghTheme.orange),
          const SizedBox(width: 9),
          Expanded(child: Text(plan.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          Chip(label: Text(plan.status.label)),
        ]),
        const SizedBox(height: 10),
        Text('برای: ${plan.targetLabel}'),
        const SizedBox(height: 4),
        Text('${plan.occasion} • ${plan.revealLabel}', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
        const SizedBox(height: 4),
        Text('همراه‌ها: ${plan.audienceLabel} • ${plan.joinedCount}/${plan.invitedCount}',
          style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
        const SizedBox(height: 12),
        if ((plan.canManage || plan.canInvite || plan.isCreator) && plan.status != SurpriseStatus.revealed && plan.status != SurpriseStatus.cancelled)
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (plan.canInvite) OutlinedButton.icon(onPressed: () => _inviteCompanion(context, plan), icon: const Icon(Icons.person_add_rounded), label: const Text('دعوت همراه')),
            if (plan.canManage) OutlinedButton.icon(onPressed: () => _addIdea(context, plan), icon: const Icon(Icons.lightbulb_outline_rounded), label: const Text('افزودن ایده یا وظیفه')),
            if (plan.isCreator) FilledButton.icon(onPressed: () => _confirmReveal(context, plan), icon: const Icon(Icons.visibility_rounded), label: const Text('رونمایی')),
          ])
        else if (plan.status == SurpriseStatus.revealed)
          const Text('این سورپرایز رونمایی شده است.', style: TextStyle(color: PatoghTheme.green, fontSize: 11)),
        if (plan.canManage || plan.status == SurpriseStatus.revealed) ...[
          const SizedBox(height: 8),
          TextButton.icon(onPressed: () => _loadItems(plan.id), icon: const Icon(Icons.list_alt_rounded), label: const Text('مشاهده ایده‌ها و وظایف')),
          ...(v10State.surpriseItems[plan.id] ?? const <Map<String, dynamic>>[]).map((item) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text('• ${item['body'] ?? ''}', style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11)),
          )),
        ],
        if (AppConfig.useSupabase && plan.canInvite) ...[
          TextButton.icon(onPressed: () => _loadMembers(plan.id), icon: const Icon(Icons.groups_2_outlined), label: const Text('مدیریت همراهان')),
          ...(v10State.surpriseMembers[plan.id] ?? const <Map<String, dynamic>>[]).map((member) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Text('${member['display_name'] ?? 'همراه'} • ${member['status'] ?? ''}', style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 10))),
              if (plan.isCreator) DropdownButton<String>(
                value: const {'cohost','collaborator','guest'}.contains(member['member_role']) ? member['member_role']?.toString() : 'collaborator',
                underline: const SizedBox.shrink(),
                items: const [DropdownMenuItem(value: 'cohost', child: Text('هم‌میزبان')), DropdownMenuItem(value: 'collaborator', child: Text('همکار')), DropdownMenuItem(value: 'guest', child: Text('مهمان'))],
                onChanged: (role) { if (role != null) _changeMemberRole(plan.id, member['id']?.toString() ?? '', role); },
              ),
              if (plan.isCreator) IconButton(onPressed: () => _removeMember(plan.id, member['id']?.toString() ?? ''), icon: const Icon(Icons.person_remove_alt_1_rounded, size: 18), tooltip: 'حذف همراه'),
            ]),
          )),
        ],
      ]),
    );
  }

  Future<void> _respondInvite(String memberId, bool accept) async {
    try {
      await v10State.respondSurpriseInvite(memberId, accept: accept);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(accept ? 'دعوت را پذیرفتی.' : 'دعوت رد شد.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ثبت پاسخ ناموفق بود: $error')));
    }
  }

  Future<void> _loadItems(String id) async {
    try { await v10State.loadSurpriseItems(id); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('دریافت ایده‌ها ناموفق بود: $error'))); }
  }

  Future<void> _loadMembers(String id) async {
    try { await v10State.loadSurpriseMembers(id); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('دریافت همراهان ناموفق بود: $error'))); }
  }

  Future<void> _changeMemberRole(String surpriseId, String memberId, String role) async {
    if (memberId.isEmpty) return;
    try { await v10State.updateSurpriseCompanionRole(surpriseId: surpriseId, memberId: memberId, role: role); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تغییر سطح دسترسی همراه ناموفق بود: $error'))); }
  }

  Future<void> _removeMember(String surpriseId, String memberId) async {
    if (memberId.isEmpty) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('حذف همراه؟'),
      content: const Text('این فرد دیگر به برنامه‌ریزی و محتوای سورپرایز دسترسی نخواهد داشت.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
    ));
    if (confirmed != true) return;
    try { await v10State.removeSurpriseCompanion(surpriseId: surpriseId, memberId: memberId); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حذف همراه ناموفق بود: $error'))); }
  }

  Future<void> _inviteCompanion(BuildContext context, SurprisePlan plan) async {
    final phone = TextEditingController();
    var role = 'collaborator';
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setLocalState) => AlertDialog(
      title: const Text('دعوت همراه'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'شماره موبایل ثبت‌شده در پاتوق')),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(initialValue: role, decoration: const InputDecoration(labelText: 'سطح همکاری'),
          items: const [DropdownMenuItem(value: 'cohost', child: Text('هم‌میزبان')), DropdownMenuItem(value: 'collaborator', child: Text('همکار')), DropdownMenuItem(value: 'guest', child: Text('مهمان'))],
          onChanged: (value) { if (value != null) setLocalState(() => role = value); }),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
        FilledButton(onPressed: () async {
          if (phone.text.trim().isEmpty) return;
          try {
            await v10State.inviteToSurprise(plan.id, phone: phone.text.trim(), memberRole: role);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          } catch (error) {
            if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('دعوت انجام نشد: $error')));
          }
        }, child: const Text('ارسال دعوت'))],
    )));
    phone.dispose();
  }

  Future<void> _addIdea(BuildContext context, SurprisePlan plan) async {
    final body = TextEditingController();
    var type = 'gift_idea';
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setLocalState) => AlertDialog(
      title: const Text('افزودن ایده یا وظیفه'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'نوع'),
          items: const [DropdownMenuItem(value: 'gift_idea', child: Text('ایده هدیه')), DropdownMenuItem(value: 'task', child: Text('وظیفه همراهان')), DropdownMenuItem(value: 'message', child: Text('پیام'))],
          onChanged: (value) { if (value != null) setLocalState(() => type = value); }),
        const SizedBox(height: 10), TextField(controller: body, maxLines: 3, decoration: const InputDecoration(labelText: 'توضیح')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
        FilledButton(onPressed: () async {
          if (body.text.trim().isEmpty) return;
          try { await v10State.addSurpriseItem(surpriseId: plan.id, itemType: type, body: body.text.trim()); if (dialogContext.mounted) Navigator.pop(dialogContext); }
          catch (error) { if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('ثبت ایده ناموفق بود: $error'))); }
        }, child: const Text('ثبت'))],
    )));
    body.dispose();
  }

  Future<void> _createSurprise(BuildContext context) async {
    final title = TextEditingController();
    final target = TextEditingController();
    final reveal = TextEditingController();
    var occasion = 'تولد';
    var audience = 'دوستان نزدیک';
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setLocalState) => AlertDialog(
      title: const Text('سورپرایز جدید'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: occasion, decoration: const InputDecoration(labelText: 'مناسبت'),
          items: const ['تولد','سالگرد','موفقیت','بازگشت از سفر','قدردانی','سایر'].map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
          onChanged: (value) { if (value != null) setLocalState(() => occasion = value); }),
        const SizedBox(height: 10), TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان')),
        const SizedBox(height: 10), TextField(controller: target, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'شماره موبایل فرد هدف (حساب ثبت‌شده پاتوق)')),
        const SizedBox(height: 10), TextField(controller: reveal, decoration: const InputDecoration(labelText: 'زمان رونمایی (اختیاری، ISO مثل 2026-12-25T20:00:00+03:30)')),
        if (!AppConfig.useSupabase) ...[
          const SizedBox(height: 10), DropdownButtonFormField<String>(initialValue: audience, decoration: const InputDecoration(labelText: 'همراه‌های اولیه'),
            items: const ['دوستان نزدیک','خانواده','یک حلقه مشخص','دعوت دستی'].map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
            onChanged: (value) { if (value != null) setLocalState(() => audience = value); }),
        ],
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
        FilledButton(onPressed: () async {
          if (title.text.trim().isEmpty || target.text.trim().isEmpty) return;
          try {
            await v10State.createSurprise(title: title.text.trim(), occasion: occasion,
              targetLabel: target.text.trim(), revealLabel: reveal.text.trim().isEmpty ? 'زمان تعیین نشده' : reveal.text.trim(), audienceLabel: audience);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          } catch (error) {
            if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('ساخت سورپرایز ناموفق بود: $error')));
          }
        }, child: const Text('ساخت'))],
    )));
    title.dispose(); target.dispose(); reveal.dispose();
  }

  Future<void> _confirmReveal(BuildContext context, SurprisePlan plan) async {
    final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('رونمایی سورپرایز؟'),
      content: Text('بعد از رونمایی، ${plan.targetLabel} می‌تواند برنامه و محتوای آماده‌شده برای خودش را ببیند.'),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('نه')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('رونمایی کن'))],
    ));
    if (confirmed == true) {
      try { await v10State.revealSurprise(plan.id); }
      catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('رونمایی انجام نشد: $error'))); }
    }
  }
}
