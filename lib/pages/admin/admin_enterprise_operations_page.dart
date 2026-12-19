import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminEnterpriseOperationsPage extends StatefulWidget {
  const AdminEnterpriseOperationsPage({super.key});

  @override
  State<AdminEnterpriseOperationsPage> createState() =>
      _AdminEnterpriseOperationsPageState();
}

class _AdminEnterpriseOperationsPageState
    extends State<AdminEnterpriseOperationsPage> {
  late Future<Map<String, dynamic>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _future = _load();
  }

  void _onSharedDataChanged() {
    if (!mounted) return;
    if (appState.lastRealtimeTables.contains('organizations')) {
      _refresh();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<Map<String, dynamic>> _load() =>
      PlatformServices.fetchAdminEnterpriseOperationsV23(limit: 100);

  Future<void> _refresh() async {
    setState(() => _future = _load());
    try {
      await _future;
    } catch (_) {}
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  String _fa(dynamic value) {
    final raw = value?.toString() ?? '۰';
    return raw
        .replaceAll('0', '۰')
        .replaceAll('1', '۱')
        .replaceAll('2', '۲')
        .replaceAll('3', '۳')
        .replaceAll('4', '۴')
        .replaceAll('5', '۵')
        .replaceAll('6', '۶')
        .replaceAll('7', '۷')
        .replaceAll('8', '۸')
        .replaceAll('9', '۹');
  }

  String _money(dynamic value) {
    final amount = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    final digits = amount.toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (m) => '٬',
        );
    return '${_fa(digits)} تومان';
  }

  String _organizationType(String value) => switch (value) {
        'company' => 'شرکت',
        'factory' => 'کارخانه',
        'school' => 'مدرسه',
        'university' => 'دانشگاه',
        'ngo' => 'سازمان مردم‌نهاد',
        'government' => 'نهاد دولتی',
        'other' => 'سایر',
        _ => value.isEmpty ? 'نامشخص' : value,
      };

  String _sponsorType(String value) => switch (value) {
        'person' => 'شخص حقیقی',
        'company' => 'شرکت',
        'organization' => 'سازمان',
        'factory' => 'کارخانه',
        'brand' => 'برند',
        'charity' => 'مؤسسه خیریه',
        _ => value.isEmpty ? 'نامشخص' : value,
      };

  String _coverageType(String value) => switch (value) {
        'full' => 'حمایت کامل',
        'partial' => 'حمایت بخشی',
        'seat_based' => 'حمایت بر مبنای صندلی',
        'catering_only' => 'فقط پذیرایی',
        _ => value.isEmpty ? 'نامشخص' : value,
      };

  String _friendlyError(Object error) {
    final raw = '$error';
    const labels = <String, String>{
      'ADMIN_REQUIRED': 'دسترسی مدیر سامانه برای این عملیات لازم است.',
      'ADMIN_REASON_REQUIRED': 'ثبت دلیل معتبر با حداقل ۱۰ نویسه الزامی است.',
      'ENTERPRISE_ENTITY_NOT_FOUND': 'سازمان یا حامی موردنظر پیدا نشد.',
      'VERIFIED_SPONSOR_REQUIRED': 'ابتدا باید هویت حامی تأیید شود.',
      'PUBLISHED_EVENT_REQUIRED': 'فقط برای رویداد منتشرشده می‌توان حمایت را فعال کرد.',
      'CORPORATE_REQUEST_ADMIN_HOLD': 'این درخواست با تصمیم نظارتی موقتاً متوقف شده است.',
      'ORGANIZATION_VERIFICATION_REQUIRED': 'ابتدا باید هویت سازمان تأیید شود.',
      'CORPORATE_REQUEST_NOT_ON_HOLD': 'این درخواست در وضعیت توقف نظارتی نیست.',
      'SPONSORSHIP_NOT_FOUND': 'حمایت موردنظر پیدا نشد.',
    };
    for (final entry in labels.entries) {
      if (raw.contains(entry.key)) return entry.value;
    }
    return 'ارتباط با سرور یا اجرای عملیات ناموفق بود. جزئیات فنی در سوابق سرور ثبت شده است.';
  }

  String _status(String value) => switch (value) {
        'verified' => 'تأییدشده',
        'needs_changes' => 'نیازمند اصلاح',
        'pending' => 'در انتظار بررسی',
        'open' => 'باز',
        'collecting' => 'دریافت پیشنهاد',
        'selected' => 'پیشنهاد انتخاب شده',
        'completed' => 'تکمیل‌شده',
        'cancelled' => 'لغوشده',
        'issued' => 'صادرشده',
        'paid' => 'پرداخت‌شده',
        'draft' => 'پیش‌نویس',
        'refunded' => 'مستردشده',
        'submitted' => 'ارسال‌شده',
        'shortlisted' => 'راه‌یافته به فهرست نهایی',
        'accepted' => 'پذیرفته‌شده',
        'rejected' => 'ردشده',
        _ => value.isEmpty ? 'نامشخص' : value,
      };

  String _date(dynamic value) {
    if (value == null) return '—';
    final parsed = DateTime.tryParse('$value');
    if (parsed == null) return _fa('$value');
    final local = parsed.toUtc().add(const Duration(hours: 3, minutes: 30));
    final jalali = _toJalali(local.year, local.month, local.day);
    return _fa('${jalali.$1}/${jalali.$2.toString().padLeft(2, '0')}/${jalali.$3.toString().padLeft(2, '0')}');
  }

  (int, int, int) _toJalali(int gy, int gm, int gd) {
    const gDays = <int>[0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    final gy2 = gm > 2 ? gy + 1 : gy;
    var days = 355666 + 365 * gy + (gy2 + 3) ~/ 4 -
        (gy2 + 99) ~/ 100 + (gy2 + 399) ~/ 400 + gd + gDays[gm - 1];
    var jy = -1595 + 33 * (days ~/ 12053);
    days %= 12053;
    jy += 4 * (days ~/ 1461);
    days %= 1461;
    if (days > 365) {
      jy += (days - 1) ~/ 365;
      days = (days - 1) % 365;
    }
    final jm = days < 186 ? 1 + days ~/ 31 : 7 + (days - 186) ~/ 30;
    final jd = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
    return (jy, jm, jd);
  }

  Future<String?> _askReason({
    required String title,
    required String message,
    String actionLabel = 'ثبت تصمیم',
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message, style: const TextStyle(height: 1.6, fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'دلیل تصمیم (حداقل ۱۰ نویسه)',
                border: OutlineInputBorder(),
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
            onPressed: () {
              if (controller.text.trim().length < 10) return;
              Navigator.pop(dialogContext, controller.text.trim());
            },
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('عملیات با موفقیت در سرور ثبت شد.')),
        );
      }
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('عملیات انجام نشد: ${_friendlyError(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reviewEntity(
    String type,
    String id,
    String decision,
    String name,
  ) async {
    final labels = {
      'verified': 'تأیید',
      'rejected': 'رد',
      'needs_changes': 'درخواست اصلاح',
    };
    final reason = await _askReason(
      title: '${labels[decision]} $name',
      message: 'این تصمیم وضعیت احراز را تغییر می‌دهد و در سوابق حسابرسی ثبت می‌شود.',
      actionLabel: 'ثبت ${labels[decision]}',
    );
    if (reason == null) return;
    await _run(() async {
      await PlatformServices.reviewAdminEnterpriseEntityV23(
        entityType: type,
        entityId: id,
        decision: decision,
        reason: reason,
      );
    });
  }

  Future<void> _toggleSponsorship(
    String id,
    bool active,
    String title,
  ) async {
    final reason = await _askReason(
      title: active ? 'فعال‌سازی حمایت' : 'توقف حمایت',
      message: active
          ? 'فعال‌سازی فقط برای حامی تأییدشده و رویداد منتشرشده مجاز است: $title'
          : 'حمایت متوقف می‌شود؛ سابقه آن حذف نخواهد شد: $title',
      actionLabel: active ? 'فعال‌سازی' : 'توقف حمایت',
    );
    if (reason == null) return;
    await _run(() async {
      await PlatformServices.setAdminSponsorshipActiveV23(
        sponsorshipId: id,
        active: active,
        reason: reason,
      );
    });
  }

  Future<void> _toggleHold(
    String id,
    bool onHold,
    String title,
  ) async {
    final reason = await _askReason(
      title: onHold ? 'رفع توقف نظارتی' : 'توقف موقت درخواست',
      message: onHold
          ? 'درخواست دوباره وارد گردش‌کار عادی می‌شود: $title'
          : 'ثبت پیشنهاد جدید و تغییر وضعیت پیشنهادها موقتاً مسدود می‌شود. تصمیم نهایی سازمان دست‌نخورده می‌ماند: $title',
      actionLabel: onHold ? 'رفع توقف' : 'ثبت توقف',
    );
    if (reason == null) return;
    await _run(() async {
      await PlatformServices.setAdminCorporateRequestHoldV23(
        requestId: id,
        action: onHold ? 'release' : 'hold',
        reason: reason,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت سازمان‌ها و حامیان'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded, size: 42),
                    const SizedBox(height: 12),
                    const Text('اطلاعات مدیریتی دریافت نشد',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Text(
                      'اتصال محیط آزمایشی، دسترسی مدیر و اجرای مهاجرت نسخه ۲۳ را بررسی کن.\n${_friendlyError(snapshot.error!)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white60, height: 1.6),
                    ),
                    TextButton(onPressed: _refresh, child: const Text('تلاش دوباره')),
                  ],
                ),
              ),
            );
          }
          final data = snapshot.data ?? {};
          final summary = _map(data['summary']);
          final organizations = _rows(data['organizations']);
          final requests = _rows(data['corporate_requests']);
          final sponsors = _rows(data['sponsors']);
          final sponsorships = _rows(data['sponsorships']);
          final invoices = _rows(data['invoices']);

          return Stack(
            children: [
              RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _intro(),
                    const SizedBox(height: 14),
                    _summary(summary),
                    const SizedBox(height: 18),
                    _section(
                      'سازمان‌ها و احراز هویت',
                      'تأیید یا رد احراز سازمان؛ بدون تغییر مالکیت یا عضویت سازمان.',
                      organizations,
                      (row) => _organizationCard(row),
                    ),
                    _section(
                      'درخواست‌های سازمانی',
                      'ادمین می‌تواند تخلف یا ریسک را متوقف کند؛ انتخاب پیشنهاد و پذیرش قرارداد در اختیار نقش مجاز سازمان باقی می‌ماند.',
                      requests,
                      (row) => _requestCard(row),
                    ),
                    _section(
                      'حامیان و اسپانسرها',
                      'تأیید هویت حامی پیش‌نیاز فعال‌سازی حمایت‌های متوقف‌شده است.',
                      sponsors,
                      (row) => _sponsorCard(row),
                    ),
                    _section(
                      'حمایت‌های رویداد',
                      'توقف یا فعال‌سازی حمایت ثبت و حسابرسی می‌شود؛ رویداد باید منتشرشده و حامی تأییدشده باشد.',
                      sponsorships,
                      (row) => _sponsorshipCard(row),
                    ),
                    _section(
                      'فاکتورهای سازمانی',
                      'این فهرست فقط وضعیت فاکتور را نشان می‌دهد؛ پرداخت واقعی تا اتصال درگاه تأیید نمی‌شود.',
                      invoices,
                      (row) => _invoiceCard(row),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      'آخرین دریافت از سرور: ${_date(data['generated_at'])} · عملیات حساس فقط از RPC امن سمت سرور انجام می‌شوند.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white38, fontSize: 10),
                    ),
                  ],
                ),
              ),
              if (_busy)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(minHeight: 2),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _intro() => Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withOpacity(.05)),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('مرکز عملیات سازمانی و اسپانسری',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
            SizedBox(height: 7),
            Text(
              'این بخش برای نظارت، احراز هویت و مدیریت ریسک طراحی شده است. ادمین جای مالک سازمان، میزبان یا برگزارکننده تصمیم تجاری نمی‌گیرد.',
              style: TextStyle(color: Colors.white60, height: 1.7, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _summary(Map<String, dynamic> s) {
    final items = <(String, String)>[
      ('کل سازمان‌ها', _fa(s['organizations_total'])),
      ('سازمان‌های احرازنشده', _fa(s['organizations_unverified'])),
      ('درخواست سازمانی باز', _fa(s['corporate_requests_open'])),
      ('درخواست متوقف‌شده', _fa(s['corporate_requests_on_hold'])),
      ('کل حامیان', _fa(s['sponsors_total'])),
      ('حامیان احرازنشده', _fa(s['sponsors_unverified'])),
      ('حمایت فعال', _fa(s['active_sponsorships'])),
      ('فاکتور صادرشده', _fa(s['issued_invoices'])),
    ];
    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: items
          .map((item) => Container(
                width: 155,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PatoghTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.$2,
                        style: const TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(item.$1,
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 10)),
                  ],
                ),
              ))
          .toList(),
    );
  }

  Widget _section(
    String title,
    String subtitle,
    List<Map<String, dynamic>> rows,
    Widget Function(Map<String, dynamic>) builder,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(
                  color: Colors.white54, fontSize: 10, height: 1.6)),
          const SizedBox(height: 9),
          if (rows.isEmpty)
            _empty('موردی برای نمایش وجود ندارد.')
          else
            ...rows.map(builder),
        ],
      ),
    );
  }

  Widget _card(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white.withOpacity(.04)),
        ),
        child: child,
      );

  Widget _organizationCard(Map<String, dynamic> row) {
    final id = '${row['id'] ?? ''}';
    final name = '${row['name'] ?? 'سازمان بدون نام'}';
    final status = '${row['review_status'] ?? 'pending'}';
    final organizationType = _organizationType('${row['organization_type'] ?? ''}');
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _titleLine(name, _status(status), row['verified'] == true),
        Text(
          '$organizationType · ${row['city'] ?? 'شهر ثبت نشده'} · ${_fa(row['member_count'])} عضو فعال',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
        if ('${row['registration_no'] ?? ''}'.isNotEmpty)
          Text('شناسه ثبت: ${row['registration_no']}',
              style: const TextStyle(color: Colors.white54, fontSize: 10)),
        if ('${row['review_reason'] ?? ''}'.isNotEmpty)
          Text('دلیل آخرین بررسی: ${row['review_reason']}',
              style: const TextStyle(color: Colors.white54, fontSize: 10)),
        const SizedBox(height: 8),
        _reviewButtons('organization', id, name, status),
      ],
    ));
  }

  Widget _sponsorCard(Map<String, dynamic> row) {
    final id = '${row['id'] ?? ''}';
    final name = '${row['display_name'] ?? 'حامی بدون نام'}';
    final status = '${row['review_status'] ?? 'pending'}';
    final sponsorType = _sponsorType('${row['sponsor_type'] ?? ''}');
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _titleLine(name, _status(status), row['verified'] == true),
        Text(
          '$sponsorType · ${row['organization_name'] ?? 'حامی مستقل'} · ${_fa(row['sponsorship_count'])} حمایت',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
        _reviewButtons('sponsor', id, name, status),
      ],
    ));
  }

  Widget _reviewButtons(String type, String id, String name, String status) {
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        if (status != 'verified')
          FilledButton.tonal(
            onPressed: _busy ? null : () => _reviewEntity(type, id, 'verified', name),
            child: const Text('تأیید احراز'),
          ),
        OutlinedButton(
          onPressed: _busy ? null : () => _reviewEntity(type, id, 'needs_changes', name),
          child: const Text('درخواست اصلاح'),
        ),
        OutlinedButton(
          onPressed: _busy ? null : () => _reviewEntity(type, id, 'rejected', name),
          child: const Text('رد احراز'),
        ),
      ],
    );
  }

  Widget _requestCard(Map<String, dynamic> row) {
    final id = '${row['id'] ?? ''}';
    final title = '${row['title'] ?? 'درخواست سازمانی'}';
    final hold = row['on_hold'] == true;
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _titleLine(title, hold ? 'متوقف‌شده' : _status('${row['status'] ?? ''}'), !hold),
        Text(
          '${row['organization_name'] ?? 'سازمان'} · ${row['city'] ?? 'شهر نامشخص'} · ${_fa(row['people_count'])} نفر',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
        Text(
          'بودجه اعلامی: ${row['budget'] == null ? 'اعلام نشده' : _money(row['budget'])} · پیشنهادها: ${_fa(row['proposal_count'])} · تاریخ: ${_date(row['preferred_date'])}',
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
        if (hold && '${row['hold_reason'] ?? ''}'.isNotEmpty)
          Text('دلیل توقف: ${row['hold_reason']}',
              style: const TextStyle(color: Color(0xFFEEDCA6), fontSize: 10)),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => _toggleHold(id, hold, title),
            icon: Icon(hold ? Icons.play_arrow_rounded : Icons.pause_circle_outline_rounded),
            label: Text(hold ? 'رفع توقف نظارتی' : 'توقف موقت گردش پیشنهادها'),
          ),
        ),
      ],
    ));
  }

  Widget _sponsorshipCard(Map<String, dynamic> row) {
    final id = '${row['id'] ?? ''}';
    final active = row['active'] == true;
    final name = '${row['sponsor_name'] ?? 'حامی'} · ${row['event_title'] ?? 'رویداد'}';
    final coverageType = _coverageType('${row['coverage_type'] ?? ''}');
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _titleLine(name, active ? 'فعال' : 'متوقف', active),
        Text(
          '${row['purpose'] ?? 'بدون شرح'} · $coverageType',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
        Text(
          'مبلغ حمایت: ${row['sponsored_amount'] == null ? 'ثبت نشده' : _money(row['sponsored_amount'])} · دعوت‌ها: ${_fa(row['invitation_count'])} · پذیرفته‌شده: ${_fa(row['accepted_invitation_count'])}',
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
        const SizedBox(height: 7),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => _toggleSponsorship(id, !active, name),
            icon: Icon(active ? Icons.pause_rounded : Icons.play_arrow_rounded),
            label: Text(active ? 'توقف حمایت' : 'فعال‌سازی حمایت'),
          ),
        ),
      ],
    ));
  }

  Widget _invoiceCard(Map<String, dynamic> row) => _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _titleLine(
              '${row['organization_name'] ?? 'سازمان'}',
              _status('${row['status'] ?? ''}'),
              row['status'] == 'paid',
            ),
            Text(
              '${_money(row['amount'])} · شناسه فاکتور: ${row['id'] ?? '—'}',
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            Text(
              'تاریخ ایجاد: ${_date(row['created_at'])} · این نما به‌تنهایی اثبات پرداخت نیست.',
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
        ),
      );

  Widget _titleLine(String title, String status, bool positive) => Row(
        children: [
          Expanded(
            child: Text(title,
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: (positive ? Colors.green : Colors.orange).withOpacity(.13),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Text(status,
                style: TextStyle(
                    color: positive ? const Color(0xFFAEDCC0) : const Color(0xFFEEDCA6),
                    fontSize: 10,
                    fontWeight: FontWeight.w800)),
          ),
        ],
      );

  Widget _empty(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(text,
            style: const TextStyle(color: Colors.white54, fontSize: 11)),
      );
}
