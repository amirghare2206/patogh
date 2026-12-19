import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/pages/payment_success_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:url_launcher/url_launcher.dart';

class PaymentPage extends StatefulWidget {
  final PatoghEvent event;
  final int? checkoutTotal;
  final String? checkoutNote;
  final int seatCount;
  final Future<void> Function()? onPaid;

  const PaymentPage({
    super.key,
    required this.event,
    this.checkoutTotal,
    this.checkoutNote,
    this.seatCount = 1,
    this.onPaid,
  });

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
  bool loading = false;
  String? intentId;
  int? serverAmount;
  String? paymentStatus;

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final amount = serverAmount ?? widget.checkoutTotal ?? event.finalPrice;
    return Scaffold(
      appBar: AppBar(
        title: const Text('پرداخت و رزرو'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(padding: const EdgeInsets.all(22), children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(22)),
              child: Column(children: [
                _line('پاتوق', event.title),
                _line('تاریخ', event.date),
                _line('مبلغ فعلی', '$amount تومان'),
                if (widget.checkoutNote != null) _line('جزئیات', widget.checkoutNote!),
                if (serverAmount != null) const Padding(padding: EdgeInsets.only(top: 8), child: Text('مبلغ از اطلاعات معتبر سرور محاسبه شده است.', style: TextStyle(color: Color(0xFF8FD9A8), fontSize: 10))),
              ]),
            ),
            const SizedBox(height: 18),
            Text(
              AppConfig.canStartPaymentApi
                  ? 'مبلغ نهایی از دیتابیس سرور محاسبه می‌شود؛ پرداخت فقط پس از تأیید مستقیم درگاه ثبت خواهد شد.'
                  : AppConfig.useSupabase
                      ? 'پرداخت Production تا تأیید کامل درگاه و آزمون Staging غیرفعال است.'
                      : 'حالت تست فعال است؛ پرداخت به‌صورت آزمایشی ثبت می‌شود.',
              style: const TextStyle(color: Color(0xFFD0D5E2), height: 1.7),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: loading || (AppConfig.useSupabase && !AppConfig.canStartPaymentApi) ? null : _startPayment,
              icon: const Icon(Icons.lock_rounded),
              label: Text(loading ? 'در حال اتصال...' : 'ایجاد پرداخت امن'),
            ),
            if (intentId != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: loading ? null : _checkPaymentStatus,
                icon: const Icon(Icons.sync_rounded),
                label: Text(paymentStatus == 'pending' ? 'بررسی مجدد وضعیت پرداخت' : 'بررسی وضعیت پرداخت از سرور'),
              ),
              if (paymentStatus != null)
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('وضعیت تراکنش: ${_statusLabel(paymentStatus!)}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD0D5E2)))),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _startPayment() async {
    setState(() => loading = true);
    try {
      final result = await PlatformServices.createPayment(
        event: widget.event,
        seatCount: widget.seatCount,
      );
      if (!mounted) return;
      if (result.demo) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PaymentSuccessPage(event: widget.event)));
        return;
      }
      if (result.intentId == null || result.url == null || result.url!.isEmpty) {
        throw StateError('PAYMENT_INTENT_RESPONSE_INCOMPLETE');
      }
      setState(() {
        intentId = result.intentId;
        serverAmount = result.amount;
        paymentStatus = 'pending';
      });
      final opened = await launchUrl(Uri.parse(result.url!), mode: LaunchMode.externalApplication, webOnlyWindowName: '_self');
      if (!opened && mounted) throw StateError('PAYMENT_GATEWAY_OPEN_FAILED');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('درگاه باز شد. پس از بازگشت، وضعیت را از سرور بررسی کن.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('شروع پرداخت ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _checkPaymentStatus() async {
    final id = intentId;
    if (id == null) return;
    setState(() => loading = true);
    try {
      final result = await PlatformServices.fetchPaymentStatusV14(id);
      final status = result['status']?.toString() ?? 'unknown';
      if (!mounted) return;
      setState(() => paymentStatus = status);
      if (status == 'paid') {
        await widget.onPaid?.call();
        await appState.refreshParticipantHomeV14();
        if (!mounted) return;
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PaymentSuccessPage(event: widget.event)));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(switch (status) {
          'pending' => 'هنوز تأیید درگاه به سرور نرسیده است.',
          'failed' => 'پرداخت تأیید نشد؛ رزرو لغو شده است.',
          'expired' => 'مهلت پرداخت تمام شده است.',
          _ => 'وضعیت پرداخت: $status',
        })));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بررسی وضعیت ناموفق بود: $error')));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _statusLabel(String value) => switch (value) {
        'pending' => 'در انتظار تأیید درگاه',
        'paid' => 'پرداخت تأییدشده',
        'failed' => 'ناموفق',
        'expired' => 'منقضی‌شده',
        _ => value,
      };

  Widget _line(String title, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(children: [
      Text(title, style: const TextStyle(color: Color(0xFFC2C9D9))),
      const Spacer(),
      Flexible(child: Text(value, textAlign: TextAlign.left, style: const TextStyle(fontWeight: FontWeight.w900))),
    ]),
  );
}
