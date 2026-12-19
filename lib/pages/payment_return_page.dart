import 'package:flutter/material.dart';
import 'package:patogh/pages/root_shell.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/state/v10_state.dart';
import 'package:patogh/state/v9_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class PaymentReturnPage extends StatefulWidget {
  final String intentId;
  const PaymentReturnPage({super.key, required this.intentId});

  @override
  State<PaymentReturnPage> createState() => _PaymentReturnPageState();
}

class _PaymentReturnPageState extends State<PaymentReturnPage> {
  bool loading = false;
  String? status;
  String? error;
  int? amount;
  String? purpose;

  @override
  void initState() {
    super.initState();
    Future.microtask(_checkStatus);
  }

  Future<void> _checkStatus() async {
    if (!appState.loggedIn) {
      setState(() => error = 'برای مشاهده وضعیت پرداخت، ابتدا وارد همان حسابی شو که پرداخت را آغاز کرده است.');
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final result = await PlatformServices.fetchPaymentStatusV14(widget.intentId);
      if (!mounted) return;
      setState(() {
        status = result['status']?.toString() ?? 'unknown';
        amount = (result['amount'] as num?)?.toInt();
        purpose = result['purpose']?.toString();
      });
      if (status == 'paid') {
        try { await appState.refreshParticipantHomeV14(); } catch (_) {}
        try { await v9State.loadRemoteData(); } catch (_) {}
        try { await v10State.loadRemoteData(); } catch (_) {}
      }
    } catch (exception) {
      if (mounted) setState(() => error = exception.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نتیجه پرداخت')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(
                status == 'paid' ? Icons.verified_rounded : status == 'failed' || status == 'expired' ? Icons.error_outline_rounded : Icons.pending_actions_rounded,
                size: 56,
                color: status == 'paid' ? PatoghTheme.green : PatoghTheme.orange,
              ),
              const SizedBox(height: 16),
              Text(_statusTitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              Text(_statusDescription, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD0D5E2), height: 1.7)),
              if (amount != null) ...[
                const SizedBox(height: 8),
                Text('مبلغ: ${_money(amount!)} تومان', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
              if (purpose != null) ...[
                const SizedBox(height: 4),
                Text('نوع پرداخت: ${_purposeLabel(purpose!)}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFADB6CA), fontSize: 11)),
              ],
              if (loading) ...[
                const SizedBox(height: 20),
                const LinearProgressIndicator(),
              ],
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: const Color(0xFFEABBCB), fontSize: 11)),
              ],
              const SizedBox(height: 24),
              if (status == null || status == 'pending' || error != null)
                OutlinedButton.icon(onPressed: loading ? null : _checkStatus, icon: const Icon(Icons.sync_rounded), label: const Text('بررسی دوباره از سرور')),
              const SizedBox(height: 8),
              FilledButton(onPressed: _returnToApp, child: const Text('بازگشت به پاتوق')),
            ]),
          ),
        ),
      ),
    );
  }

  String get _statusTitle => switch (status) {
        'paid' => 'پرداخت با موفقیت تأیید شد',
        'failed' => 'پرداخت ناموفق بود',
        'expired' => 'مهلت پرداخت پایان یافت',
        'pending' => 'در انتظار تأیید درگاه',
        _ => 'در حال بررسی پرداخت',
      };

  String get _statusDescription => switch (status) {
        'paid' => 'وضعیت پرداخت از سرور و ارائه‌دهنده تأیید شده است. اطلاعات رزرو/مشارکت به‌روزرسانی شد.',
        'failed' => 'تراکنش توسط درگاه تأیید نشد. اگر مبلغی از حسابت کسر شده، رسید را نگه دار و با پشتیبانی پیگیری کن.',
        'expired' => 'این درخواست پرداخت منقضی شده و رزرو/مشارکت pending آزاد شده است.',
        'pending' => 'هنوز پاسخ نهایی درگاه به سرور نرسیده است. چند دقیقه بعد دوباره وضعیت را بررسی کن؛ تا قبل از تأیید سرور پرداخت موفق محسوب نمی‌شود.',
        _ => 'شناسه تراکنش دریافت شد. وضعیت نهایی فقط از سرور پاتوق خوانده می‌شود.',
      };

  String _purposeLabel(String value) => switch (value) {
        'event_reservation' => 'رزرو رویداد',
        'golrizon_contribution' => 'مشارکت گل‌ریزون',
        'private_event_publication' => 'فعال‌سازی صفحه دعوت خصوصی',
        _ => value,
      };

  String _money(int value) => value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => ',');

  void _returnToApp() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RootShell()),
      (route) => false,
    );
  }
}
