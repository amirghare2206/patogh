import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v10_models.dart';
import 'package:patogh/state/v10_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminGolrizonPage extends StatefulWidget {
  const AdminGolrizonPage({super.key});

  @override
  State<AdminGolrizonPage> createState() => _AdminGolrizonPageState();
}

class _AdminGolrizonPageState extends State<AdminGolrizonPage> {
  @override
  void initState() {
    super.initState();
    if (AppConfig.useSupabase) Future.microtask(() => v10State.loadRemoteData(admin: true)).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت گل‌ریزون و تسویه'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [IconButton(onPressed: () => v10State.loadRemoteData(admin: true), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: AnimatedBuilder(
        animation: v10State,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'کمپین‌ها فقط پس از بررسی ذی‌نفع و هدف مصرف فعال می‌شوند. تسویه فقط برای وجوه تأییدشده انجام می‌شود و ثبت پرداخت نهایی به شماره پیگیری انتقال نیاز دارد.',
              style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
            ),
            if (v10State.remoteLoading) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
            if (v10State.remoteError != null) _notice('بارگذاری ناموفق: ${v10State.remoteError}'),
            const SizedBox(height: 16),
            const Text('کمپین‌ها', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            const SizedBox(height: 10),
            ...v10State.golrizons.map(_campaignCard),
            const SizedBox(height: 20),
            const Text('درخواست‌های تسویه', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            const SizedBox(height: 10),
            if (v10State.golrizonSettlements.isEmpty) _notice('در حال حاضر درخواست تسویه‌ای ثبت نشده است.'),
            ...v10State.golrizonSettlements.map(_settlementCard),
          ],
        ),
      ),
    );
  }

  Widget _notice(String value) => Container(
    margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFF2A314A), borderRadius: BorderRadius.circular(12)),
    child: Text(value, style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11, height: 1.6)),
  );

  Widget _campaignCard(GolrizonCampaign campaign) {
    final isPending = campaign.status == GolrizonStatus.pendingApproval;
    final canSettle = campaign.status == GolrizonStatus.funded || campaign.status == GolrizonStatus.closed;
    return Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.volunteer_activism_rounded, color: PatoghTheme.orange),
          const SizedBox(width: 9),
          Expanded(child: Text(campaign.title, style: const TextStyle(fontWeight: FontWeight.w900))),
          Chip(label: Text(campaign.status.label)),
        ]),
        const SizedBox(height: 7),
        Text(campaign.purpose.label),
        Text(campaign.beneficiaryLabel, style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
        const SizedBox(height: 6),
        Text('جمع‌آوری‌شده: ${_money(campaign.raisedAmount)} از ${_money(campaign.goalAmount)} تومان',
          style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11)),
        if (isPending) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton(onPressed: () => _review(campaign.id, true), child: const Text('تأیید ذی‌نفع و فعال‌سازی'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => _review(campaign.id, false), child: const Text('رد کمپین'))),
          ]),
        ],
        if (AppConfig.useSupabase && campaign.status == GolrizonStatus.active) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: () => _closeCampaign(campaign.id), icon: const Icon(Icons.lock_outline_rounded), label: const Text('بستن کمپین برای تسویه')),
        ],
        if (AppConfig.useSupabase && canSettle && campaign.purpose != GolrizonPurpose.eventSeat) ...[
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: () => _createSettlement(campaign), icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('ثبت درخواست تسویه')),
        ],
        if (campaign.purpose == GolrizonPurpose.eventSeat)
          const Padding(padding: EdgeInsets.only(top: 8), child: Text('این وجوه به رویداد مقصد اختصاص دارند و قابل برداشت نقدی نیستند.', style: TextStyle(color: Color(0xFFEEDCA6), fontSize: 10))),
      ]),
    );
  }

  String _settlementStatusLabel(String status) => switch (status) {
        'requested' => 'در انتظار بررسی',
        'approved' => 'تأییدشده برای پرداخت',
        'paid' => 'پرداخت‌شده',
        'rejected' => 'ردشده',
        _ => status,
      };

  Widget _settlementCard(Map<String, dynamic> settlement) {
    final id = settlement['id']?.toString() ?? '';
    final status = settlement['status']?.toString() ?? 'requested';
    return Container(
      margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFF2A314A), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(settlement['campaign_title']?.toString() ?? 'کمپین', style: const TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text('${_money((settlement['amount'] as num?)?.toInt() ?? 0)} تومان • ${_settlementStatusLabel(status)}', style: const TextStyle(color: Color(0xFFD0D5E2), fontSize: 11)),
        Text('مقصد: ${settlement['destination_reference'] ?? 'ثبت‌نشده'}', style: const TextStyle(color: Color(0xFFADB6CA), fontSize: 10)),
        if (settlement['transfer_reference'] != null)
          Text('شماره پیگیری: ${settlement['transfer_reference']}', style: const TextStyle(color: PatoghTheme.green, fontSize: 10)),
        if (status == 'requested') ...[
          const SizedBox(height: 9),
          Row(children: [
            Expanded(child: FilledButton(onPressed: () => _transitionSettlement(id, 'approve'), child: const Text('تأیید تسویه'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => _transitionSettlement(id, 'reject'), child: const Text('رد درخواست'))),
          ]),
        ],
        if (status == 'approved') ...[
          const SizedBox(height: 9),
          FilledButton.icon(onPressed: () => _markSettlementPaid(id), icon: const Icon(Icons.verified_rounded), label: const Text('ثبت انتقال وجه انجام‌شده')),
        ],
      ]),
    );
  }

  Future<void> _review(String id, bool approve) async {
    try {
      if (approve) { await v10State.approveGolrizon(id); } else { await v10State.rejectGolrizon(id); }
    } catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بررسی کمپین ناموفق بود: $error'))); }
  }

  Future<void> _closeCampaign(String id) async {
    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('بستن کمپین؟'), content: const Text('پس از بستن، دریافت مشارکت جدید متوقف می‌شود و امکان ثبت تسویه برای وجه آزادشده فراهم می‌شود.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('بستن کمپین'))],
    ));
    if (confirm != true) return;
    try { await v10State.closeGolrizonCampaign(id); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بستن کمپین ناموفق بود: $error'))); }
  }

  Future<void> _createSettlement(GolrizonCampaign campaign) async {
    final amount = TextEditingController(text: campaign.raisedAmount.toString());
    final destination = TextEditingController();
    var type = campaign.purpose == GolrizonPurpose.charity ? 'verified_charity_partner' : 'verified_beneficiary';
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setLocalState) => AlertDialog(
      title: const Text('درخواست تسویه گل‌ریزون'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('موجودی قابل بررسی: ${_money(campaign.raisedAmount)} تومان'),
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ تسویه (تومان)')),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'نوع مقصد'),
          items: const [DropdownMenuItem(value: 'verified_beneficiary', child: Text('ذی‌نفع تأییدشده')), DropdownMenuItem(value: 'verified_charity_partner', child: Text('مؤسسه خیریه تأییدشده'))],
          onChanged: (value) { if (value != null) setLocalState(() => type = value); }),
        const SizedBox(height: 10),
        TextField(controller: destination, decoration: const InputDecoration(labelText: 'شناسه مقصد تأییدشده (بدون شماره کارت/شبا خام)')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
        FilledButton(onPressed: () async {
          final value = int.tryParse(amount.text.trim()) ?? 0;
          if (value <= 0 || destination.text.trim().length < 4) return;
          try {
            await v10State.createSettlement(campaignId: campaign.id, amount: value, destinationType: type, destinationReference: destination.text.trim());
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          } catch (error) { if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('ثبت درخواست تسویه ناموفق بود: $error'))); }
        }, child: const Text('ثبت درخواست'))],
    )));
    amount.dispose(); destination.dispose();
  }

  Future<void> _transitionSettlement(String id, String action) async {
    try { await v10State.transitionSettlement(settlementId: id, action: action); }
    catch (error) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تغییر وضعیت تسویه ناموفق بود: $error'))); }
  }

  Future<void> _markSettlementPaid(String id) async {
    final reference = TextEditingController();
    await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('ثبت انتقال وجه'),
      content: TextField(controller: reference, decoration: const InputDecoration(labelText: 'شماره پیگیری بانکی / رسید انتقال')),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
        FilledButton(onPressed: () async {
          if (reference.text.trim().length < 4) return;
          try { await v10State.transitionSettlement(settlementId: id, action: 'mark_paid', transferReference: reference.text.trim()); if (dialogContext.mounted) Navigator.pop(dialogContext); }
          catch (error) { if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('ثبت رسید ناموفق بود: $error'))); }
        }, child: const Text('ثبت پرداخت'))],
    ));
    reference.dispose();
  }

  String _money(int value) => value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => ',');
}
