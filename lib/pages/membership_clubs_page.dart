import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class MembershipClubsPage extends StatefulWidget {
  const MembershipClubsPage({super.key});

  @override
  State<MembershipClubsPage> createState() => _MembershipClubsPageState();
}

class _MembershipClubsPageState extends State<MembershipClubsPage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _clubs = const [];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _load();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('membership_clubs') || appState.lastRealtimeTables.contains('pricing')) {
      _load();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await PlatformServices.fetchMembershipClubsV14();
      for (final club in rows) {
        club['pricing_checked'] = false;
        try {
          final pricing = await PlatformServices.fetchPublicMembershipClubPricingV15('${club['id']}');
          club['pricing_info'] = pricing;
          club['monthly_price'] = pricing['price_amount'] ?? club['monthly_price'];
          club['pricing_checked'] = true;
        } catch (_) { /* Fail closed for membership actions until pricing is checked. */ }
      }
      if (!mounted) return;
      setState(() => _clubs = rows);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> club) async {
    final id = '${club['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      if (club['joined'] == true) {
        await PlatformServices.leaveMembershipClubV14(id);
      } else {
        final result = await PlatformServices.joinMembershipClubV14(id);
        if (result['status'] == 'payment_required') {
          if (!mounted) return;
          _message('هزینه عضویت این باشگاه ${result['amount']} تومان است؛ پرداخت اشتراک هنوز به جریان پرداخت متصل نشده و عضویت ثبت نشد.');
          return;
        }
      }
      await _load();
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  Future<void> _createClub() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final price = TextEditingController(text: '0');
    final benefits = TextEditingController();
    final capacity = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ساخت باشگاه جدید'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان باشگاه')),
              TextField(controller: description, decoration: const InputDecoration(labelText: 'توضیحات')),
              TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حق عضویت ماهانه (تومان؛ صفر برای رایگان)')),
              TextField(controller: benefits, decoration: const InputDecoration(labelText: 'مزایا (با ویرگول جدا کن)')),
              TextField(controller: capacity, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'حداکثر اعضا (اختیاری)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ایجاد')),
        ],
      ),
    );
    if (ok != true) {
      title.dispose(); description.dispose(); price.dispose(); benefits.dispose(); capacity.dispose();
      return;
    }
    try {
      await PlatformServices.createMembershipClubV14(
        title: title.text,
        description: description.text,
        monthlyPrice: int.parse(price.text.trim()),
        benefits: benefits.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
        maxMembers: capacity.text.trim().isEmpty ? null : int.parse(capacity.text.trim()),
      );
      await _load();
    } catch (error) {
      if (mounted) _message(_friendly(error));
    } finally {
      title.dispose(); description.dispose(); price.dispose(); benefits.dispose(); capacity.dispose();
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _friendly(Object error) {
    final raw = error.toString();
    if (raw.contains('ACTIVE_ORGANIZER_OR_ADMIN_REQUIRED')) return 'ساخت باشگاه فقط برای برگزارکننده فعال یا مدیر مجاز است.';
    if (raw.contains('CLUB_CAPACITY_REACHED')) return 'ظرفیت این باشگاه تکمیل شده است.';
    if (raw.contains('PAID_CLUB_CREATION_DISABLED_UNTIL_PAYMENT_FLOW')) return 'تا اتصال پرداخت اشتراک، فقط ساخت باشگاه رایگان مجاز است.';
    if (raw.contains('AUTH_REQUIRED')) return 'برای ادامه وارد حساب کاربری شو.';
    return raw.replaceFirst('Exception: ', '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('باشگاه‌های پاتوق'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [
          if (AppConfig.useSupabase)
            IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: AppConfig.useSupabase ? _buildRemote() : _buildDemo(),
    );
  }

  Widget _buildRemote() {
    if (_loading && _clubs.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null && _clubs.isEmpty) {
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
          const Text('باشگاه‌ها از سرور دریافت می‌شوند. در این نسخه فقط باشگاه رایگان قابل ساخت و عضویت است؛ پرداخت اشتراک هنوز به درگاه متصل نشده است.', style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7)),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _createClub, icon: const Icon(Icons.add_rounded), label: const Text('ساخت باشگاه (برگزارکننده / مدیر)')),
          const SizedBox(height: 16),
          if (_clubs.isEmpty) const Padding(
            padding: EdgeInsets.all(28),
            child: Text('هنوز باشگاه فعالی ثبت نشده است.', textAlign: TextAlign.center, style: TextStyle(color: PatoghTheme.muted)),
          ),
          ..._clubs.map((club) {
            final joined = club['joined'] == true;
            final price = (club['monthly_price'] as num?)?.toInt() ?? 0;
            final pricingInfo = club['pricing_info'] is Map ? Map<String, dynamic>.from(club['pricing_info'] as Map) : null;
            final market = pricingInfo?['market_assessment'] is Map ? Map<String, dynamic>.from(pricingInfo!['market_assessment'] as Map) : null;
            final marketPosition = '${market?['market_position'] ?? ''}';
            final marketLabel = switch (marketPosition) {
              'below_market_range' => 'پایین‌تر از بازه بازار',
              'within_market_range' => 'در بازه بازار',
              'above_market_range' => 'بالاتر از بازه بازار',
              'free_or_sponsored' => 'رایگان / با حمایت',
              _ => 'هنوز ارزیابی کافی ندارد',
            };
            final benefits = (club['benefits'] as List? ?? const []).map((e) => '$e').toList();
            final count = (club['member_count'] as num?)?.toInt() ?? 0;
            final max = (club['max_members'] as num?)?.toInt();
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.workspace_premium_rounded, color: PatoghTheme.orange),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${club['title'] ?? 'باشگاه'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                  Text(max == null ? '$count عضو' : '$count/$max عضو', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
                ]),
                const SizedBox(height: 8),
                Text('${club['description'] ?? ''}', style: const TextStyle(color: Color(0xFFD0D5E2), height: 1.6)),
                if (benefits.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: benefits.map((b) => Chip(label: Text(b), visualDensity: VisualDensity.compact)).toList()),
                ],
                const SizedBox(height: 8),
                Text(price == 0 ? 'عضویت رایگان' : 'ماهانه $price تومان', style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900)),
                if (market != null) Text('ارزیابی بازار: $marketLabel • ${market['sample_count'] ?? 0} منبع • میانه ${market['median_amount'] ?? '—'} تومان • بازه ${market['p25'] ?? '—'} تا ${market['p75'] ?? '—'} تومان • اطمینان ${market['confidence'] ?? '—'} • تصمیم ادمین: ${market['admin_decision'] ?? '—'}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                if (pricingInfo != null && market == null) const Text('ارزیابی بازار هنوز توسط ادمین تأیید نشده است.', style: TextStyle(color: Colors.white54, fontSize: 10)),
                if (pricingInfo?['public_note']?.toString().isNotEmpty == true) Text('${pricingInfo?['public_note']}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: _loading || (!joined && AppConfig.useSupabase && club['pricing_checked'] != true) || (!joined && price > 0) ? null : () => _toggle(club),
                  child: Text(joined ? 'لغو عضویت' : price == 0 ? 'عضویت' : 'نیازمند پرداخت اشتراک'),
                ),
              ]),
            );
          }),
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
          const Text('عضویت رایگان یا اشتراکی برای اولویت رزرو، رویدادهای مخصوص اعضا و کانال اختصاصی.', style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7)),
          const SizedBox(height: 16),
          ...appState.membershipClubs.map((club) => Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.workspace_premium_rounded, color: PatoghTheme.orange),
                const SizedBox(width: 10),
                Expanded(child: Text(club.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                Text('${club.members} عضو', style: const TextStyle(color: Color(0xFFADB6CA), fontSize: 10)),
              ]),
              const SizedBox(height: 8),
              Text(club.subtitle, style: const TextStyle(color: Color(0xFFD0D5E2), height: 1.6)),
              const SizedBox(height: 10),
              Text(club.monthlyPrice == 0 ? 'عضویت رایگان' : 'ماهانه ${club.monthlyPrice} تومان', style: const TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: () => appState.toggleMembershipClub(club.id), child: Text(club.joined ? 'عضو هستی ✓' : 'عضویت')),
            ]),
          )),
        ],
      ),
    );
  }
}
