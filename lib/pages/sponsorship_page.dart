import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class SponsorshipPage extends StatefulWidget {
  const SponsorshipPage({super.key});

  @override
  State<SponsorshipPage> createState() => _SponsorshipPageState();
}

class _SponsorshipPageState extends State<SponsorshipPage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _plans = const [];
  List<Map<String, dynamic>> _events = const [];
  List<Map<String, dynamic>> _invitations = const [];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _load();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    final changed = appState.lastRealtimeTables;
    if (changed.contains('event_sponsorships') ||
        changed.contains('event_operations') ||
        changed.contains('organizations')) {
      _load();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  bool get _canCreateSponsorship =>
      appState.role == UserRole.venue || appState.role == UserRole.organizer;

  String _invitationStatusLabel(String status) => switch (status) {
        'sent' => 'ارسال‌شده',
        'viewed' => 'مشاهده‌شده',
        'accepted' => 'پذیرفته‌شده',
        'declined' => 'ردشده',
        'expired' => 'منقضی‌شده',
        'stopped_capacity_full' => 'ظرفیت تکمیل',
        'cancelled' => 'لغوشده',
        _ => status,
      };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await Future.wait([
        PlatformServices.fetchMySponsorshipsV14(),
        PlatformServices.fetchSponsorshipEligibleEventsV14(),
        PlatformServices.fetchMySponsoredInvitationsV14(),
      ]);
      if (!mounted) return;
      setState(() {
        _plans = rows[0];
        _events = rows[1];
        _invitations = rows[2];
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createPlan() async {
    if (_events.isEmpty) {
      _message('برای ثبت حمایت، ابتدا باید یک رویداد منتشرشده تحت میزبانی حساب تو وجود داشته باشد.');
      return;
    }
    String eventId = '${_events.first['id']}';
    String sponsorType = 'company';
    String coverage = 'partial';
    final sponsor = TextEditingController();
    final purpose = TextEditingController(text: 'مسئولیت اجتماعی');
    final amount = TextEditingController(text: '0');
    final seatCost = TextEditingController(text: '0');
    final disclosure = TextEditingController(text: 'این رویداد با حمایت مالی اسپانسر برگزار می‌شود.');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('ثبت حمایت جدید'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: eventId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'رویداد'),
                items: _events.map((e) => DropdownMenuItem(value: '${e['id']}', child: Text('${e['title']}', overflow: TextOverflow.ellipsis))).toList(),
                onChanged: (value) => setLocalState(() => eventId = value ?? eventId),
              ),
              TextField(controller: sponsor, decoration: const InputDecoration(labelText: 'نام اسپانسر')),
              DropdownButtonFormField<String>(
                value: sponsorType,
                decoration: const InputDecoration(labelText: 'نوع اسپانسر'),
                items: const [
                  DropdownMenuItem(value: 'person', child: Text('شخص حقیقی')),
                  DropdownMenuItem(value: 'company', child: Text('شرکت')),
                  DropdownMenuItem(value: 'organization', child: Text('سازمان')),
                  DropdownMenuItem(value: 'factory', child: Text('کارخانه')),
                  DropdownMenuItem(value: 'brand', child: Text('برند')),
                  DropdownMenuItem(value: 'charity', child: Text('خیریه')),
                ],
                onChanged: (value) => setLocalState(() => sponsorType = value ?? sponsorType),
              ),
              TextField(controller: purpose, decoration: const InputDecoration(labelText: 'هدف حمایت')),
              DropdownButtonFormField<String>(
                value: coverage,
                decoration: const InputDecoration(labelText: 'نوع پوشش'),
                items: const [
                  DropdownMenuItem(value: 'full', child: Text('کامل')),
                  DropdownMenuItem(value: 'partial', child: Text('بخشی')),
                  DropdownMenuItem(value: 'seat_based', child: Text('بر مبنای صندلی')),
                  DropdownMenuItem(value: 'catering_only', child: Text('فقط پذیرایی')),
                ],
                onChanged: (value) => setLocalState(() => coverage = value ?? coverage),
              ),
              TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ حمایت (تومان)')),
              TextField(controller: seatCost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'هزینه هر صندلی (تومان)')),
              TextField(controller: disclosure, decoration: const InputDecoration(labelText: 'متن شفاف‌سازی حمایت')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت حمایت')),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.createEventSponsorshipV14(
          eventId: eventId,
          sponsorName: sponsor.text,
          sponsorType: sponsorType,
          purpose: purpose.text,
          coverageType: coverage,
          sponsoredAmount: int.parse(amount.text.trim()),
          seatUnitCost: int.parse(seatCost.text.trim()),
          disclosureText: disclosure.text,
        );
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    sponsor.dispose(); purpose.dispose(); amount.dispose(); seatCost.dispose(); disclosure.dispose();
  }

  Future<void> _invite(Map<String, dynamic> plan) async {
    final userId = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('دعوت حمایت‌شده'),
        content: TextField(
          controller: userId,
          decoration: const InputDecoration(labelText: 'شناسه کاربری مقصد (UUID)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ارسال دعوت')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.inviteSponsoredUserV14(
          sponsorshipId: '${plan['id']}',
          userId: userId.text.trim(),
        );
        await _load();
        if (mounted) _message('دعوت ثبت شد. ارسال اعلان و رزرو صندلی، مراحل جداگانه‌اند.');
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    userId.dispose();
  }

  Future<void> _respond(Map<String, dynamic> invite, String response) async {
    try {
      final result = await PlatformServices.respondSponsoredInvitationV14(
        invitationId: '${invite['id']}',
        response: response,
      );
      await _load();
      if (mounted) _message(result['message']?.toString() ?? 'پاسخ ثبت شد.');
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _friendly(Object error) {
    final raw = error.toString();
    if (raw.contains('EVENT_SPONSORSHIP_OWNER_REQUIRED')) return 'فقط میزبان رویداد یا مدیر می‌تواند حمایت ثبت کند.';
    if (raw.contains('SPONSOR_INVITE_FORBIDDEN')) return 'اجازه ارسال دعوت برای این حمایت را نداری.';
    if (raw.contains('SPONSORED_CAPACITY_REACHED')) return 'ظرفیت قابل دعوت این رویداد تکمیل شده است.';
    return raw.replaceFirst('Exception: ', '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('اسپانسرینگ رویداد'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [if (AppConfig.useSupabase) IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: AppConfig.useSupabase ? _buildRemote() : _buildDemo(),
    );
  }

  Widget _buildRemote() {
    if (_loading && _plans.isEmpty && _invitations.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null && _plans.isEmpty) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: PatoghTheme.muted),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('تلاش دوباره')),
        ]),
      ));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('حمایت‌ها، دعوت‌ها و شمارنده‌ها از دیتابیس خوانده می‌شوند. مبلغ حمایت در این بخش قرارداد/تعهد مالی را ثبت می‌کند؛ دریافت و تسویه وجه از درگاه پرداخت مستقل است.', style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7)),
          const SizedBox(height: 12),
          if (_canCreateSponsorship)
            FilledButton.icon(onPressed: _loading ? null : _createPlan, icon: const Icon(Icons.add_rounded), label: const Text('ثبت حمایت برای رویداد خودم')),
          const SizedBox(height: 18),
          const Text('حمایت‌های من و رویدادهایم', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          if (_plans.isEmpty) const Text('حمایتی ثبت نشده است.', style: TextStyle(color: PatoghTheme.muted)),
          ..._plans.map((plan) {
            final invited = (plan['invited_count'] as num?)?.toInt() ?? 0;
            final accepted = (plan['accepted_count'] as num?)?.toInt() ?? 0;
            final active = plan['active'] == true;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${plan['event_title'] ?? 'رویداد'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                Text('${plan['sponsor_name'] ?? ''} • ${plan['purpose'] ?? ''}', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
                const SizedBox(height: 8),
                Text('پوشش: ${plan['coverage_type']} • مبلغ حمایت: ${plan['sponsored_amount'] ?? 'تعیین‌نشده'} تومان', style: const TextStyle(fontSize: 11)),
                if (plan['sponsor_verified'] != true)
                  const Text('هویت حامی در انتظار تأیید مدیر سامانه است.', style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10)),
                if (plan['organization_id'] != null && plan['organization_verified'] != true)
                  const Text('احراز سازمان وابسته نیز باید تکمیل شود.', style: TextStyle(color: const Color(0xFFEEDCA6), fontSize: 10)),
                Text('دعوت‌شده: $invited • پذیرفته‌شده: $accepted', style: const TextStyle(color: PatoghTheme.orange, fontSize: 11)),
                if ('${plan['disclosure_text'] ?? ''}'.isNotEmpty) Text('${plan['disclosure_text']}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: Text(active ? 'فعال' : 'غیرفعال', style: TextStyle(color: active ? PatoghTheme.green : PatoghTheme.muted))),
                  if (active && plan['can_invite'] == true)
                    OutlinedButton.icon(onPressed: () => _invite(plan), icon: const Icon(Icons.person_add_alt_1_rounded, size: 16), label: const Text('دعوت کاربر')),
                ]),
              ]),
            );
          }),
          const SizedBox(height: 14),
          const Text('دعوت‌های حمایت‌شده برای من', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          if (_invitations.isEmpty) const Text('دعوت جدیدی نداری.', style: TextStyle(color: PatoghTheme.muted)),
          ..._invitations.map((invite) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${invite['event_title'] ?? 'رویداد'}', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${invite['sponsor_name'] ?? ''} • ${_invitationStatusLabel('${invite['status'] ?? ''}')}', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
              if (invite['status'] == 'sent' || invite['status'] == 'viewed') Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => _respond(invite, 'declined'), child: const Text('رد دعوت'))),
                const SizedBox(width: 8),
                Expanded(child: FilledButton(onPressed: () => _respond(invite, 'accepted'), child: const Text('پذیرش دعوت'))),
              ]),
            ]),
          )),
        ],
      ),
    );
  }

  Widget _buildDemo() {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('شرکت، سازمان، کارخانه، برند یا شخص حقیقی می‌تواند تمام یا بخشی از هزینه رویداد را با هدف تبلیغ، یادبود، مسئولیت اجتماعی یا عام‌المنفعه تأمین کند.', style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7)),
          if (appState.role == UserRole.admin || appState.role == UserRole.organizer) ...[
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: () => _newDemoPlan(context), icon: const Icon(Icons.add_rounded), label: const Text('ثبت حمایت / اسپانسر جدید')),
          ],
          const SizedBox(height: 16),
          ...appState.sponsorships.map((plan) {
            final full = plan.registered >= plan.capacity;
            final progress = plan.capacity == 0 ? 0.0 : plan.registered / plan.capacity;
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.volunteer_activism_rounded, color: PatoghTheme.orange),
                  const SizedBox(width: 8),
                  Expanded(child: Text(plan.eventTitle, style: const TextStyle(fontWeight: FontWeight.w900))),
                ]),
                const SizedBox(height: 6),
                Text('${plan.sponsorName} • ${plan.purpose}', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progress.clamp(0.0, 1.0).toDouble(), minHeight: 9, borderRadius: BorderRadius.circular(20), color: full ? PatoghTheme.green : PatoghTheme.orange, backgroundColor: const Color(0xFF2A314A)),
                const SizedBox(height: 7),
                Text('${plan.registered}/${plan.capacity} ثبت‌نام • ${plan.invited} دعوت ارسال‌شده', style: const TextStyle(fontSize: 11)),
                Text('ارزش واقعی هر صندلی: ${plan.unitCost} تومان', style: const TextStyle(color: Color(0xFF9BA5BC), fontSize: 10)),
                Text(plan.status, style: const TextStyle(color: PatoghTheme.blue, fontSize: 10)),
              ]),
            );
          }),
        ],
      ),
    );
  }

  Future<void> _newDemoPlan(BuildContext context) async {
    final sponsor = TextEditingController();
    final purpose = TextEditingController(text: 'مسئولیت اجتماعی');
    final event = TextEditingController();
    final capacity = TextEditingController(text: '30');
    final unitCost = TextEditingController(text: '700000');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حمایت جدید'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: sponsor, decoration: const InputDecoration(labelText: 'نام اسپانسر')),
          TextField(controller: purpose, decoration: const InputDecoration(labelText: 'هدف حمایت')),
          TextField(controller: event, decoration: const InputDecoration(labelText: 'عنوان رویداد')),
          TextField(controller: capacity, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ظرفیت')),
          TextField(controller: unitCost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ارزش واقعی هر صندلی')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
          FilledButton(onPressed: () async {
            final c = int.tryParse(capacity.text.trim());
            final cost = int.tryParse(unitCost.text.trim());
            if (sponsor.text.trim().isEmpty || event.text.trim().isEmpty || c == null || cost == null) return;
            await appState.addSponsorship(sponsorName: sponsor.text.trim(), purpose: purpose.text.trim(), eventTitle: event.text.trim(), capacity: c, unitCost: cost);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          }, child: const Text('ثبت')),
        ],
      ),
    );
    sponsor.dispose(); purpose.dispose(); event.dispose(); capacity.dispose(); unitCost.dispose();
  }
}
