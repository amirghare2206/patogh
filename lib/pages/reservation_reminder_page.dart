import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/services/platform_services.dart';

class ReservationReminderPage extends StatefulWidget {
  final PatoghEvent event;

  const ReservationReminderPage({super.key, required this.event});

  @override
  State<ReservationReminderPage> createState() => _ReservationReminderPageState();
}

class _ReservationReminderPageState extends State<ReservationReminderPage> {
  bool _cancelling = false;
  bool _loadingLocation = false;
  bool _loadingReservationState = false;
  String? _paymentStatus;
  String? _reservationStatus;
  String _locationNote = '';

  @override
  void initState() {
    super.initState();
    _locationNote = widget.event.exactLocationNote;
    if (AppConfig.useSupabase) {
      _loadLocation();
      _loadReservationState();
    }
  }

  Future<void> _loadReservationState() async {
    setState(() => _loadingReservationState = true);
    try {
      final result = await PlatformServices.fetchMyEventHistoryV14();
      final rows = (result['reservations'] as List? ?? const []).whereType<Map>();
      Map? matched;
      for (final row in rows) {
        if (row['id']?.toString() == widget.event.id) {
          matched = row;
          break;
        }
      }
      if (mounted) {
        setState(() {
          _paymentStatus = matched?['payment_status']?.toString();
          _reservationStatus = matched?['reservation_status']?.toString();
        });
      }
    } catch (_) {
      if (mounted) setState(() { _paymentStatus = null; _reservationStatus = null; });
    } finally {
      if (mounted) setState(() => _loadingReservationState = false);
    }
  }

  bool get _canCancelRemote =>
      !_loadingReservationState &&
      _paymentStatus != null &&
      _paymentStatus != 'paid' &&
      _reservationStatus != null &&
      _reservationStatus != 'cancelled' &&
      const {'booking_open', 'full', 'cancelled'}.contains(widget.event.lifecycleStatus);

  Future<void> _loadLocation() async {
    setState(() => _loadingLocation = true);
    try {
      final location = await PlatformServices.fetchEventPrivateLocationV14(widget.event.id);
      if (mounted) setState(() => _locationNote = location.trim());
    } catch (_) {
      if (mounted) setState(() => _locationNote = 'نشانی دقیق پس از تأیید رزرو و زمان مجاز نمایش داده می‌شود.');
    } finally {
      if (mounted) setState(() => _loadingLocation = false);
    }
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('لغو رزرو'),
        content: const Text('از لغو این رزرو مطمئنی؟ در رزروهای پرداخت‌شده، لغو فقط پس از تعیین تکلیف بازپرداخت امکان‌پذیر است.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('بازگشت')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تأیید لغو')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancelling = true);
    try {
      await appState.cancelReservation(widget.event.id);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        final raw = error.toString();
        final message = raw.contains('PAID_RESERVATION_CANCELLATION_REQUIRES_REFUND')
            ? 'این رزرو پرداخت‌شده است؛ تا زمان تعیین تکلیف بازپرداخت، لغو مستقیم آن ممکن نیست.'
            : raw.contains('PAYMENT_RECONCILIATION_REQUIRED')
                ? 'پرداخت در حال تعیین تکلیف است؛ پس از دریافت پاسخ نهایی درگاه دوباره تلاش کن.'
                : raw.contains('EVENT_CANCELLATION_CLOSED')
                    ? 'مهلت لغو این رزرو به پایان رسیده است.'
                    : 'لغو رزرو انجام نشد: $raw';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final waitlist = appState.waitlistIds.contains(widget.event.id);
    final event = widget.event;
    final canCancel = AppConfig.useSupabase ? _canCancelRemote : true;
    final paid = AppConfig.useSupabase ? _paymentStatus == 'paid' : event.finalPrice > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('یادآوری پاتوق'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Container(
                height: 220,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(colors: event.gradient),
                ),
                child: Icon(event.icon, size: 88, color: Colors.white),
              ),
              const SizedBox(height: 16),
              Text(
                waitlist ? 'در لیست انتظار' : 'رزرو تأیید شده',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 14),
              Text('${event.date} • ${event.time} • ${event.area}'),
              const SizedBox(height: 12),
              Text(
                _loadingLocation
                    ? 'در حال بررسی دسترسی به نشانی...'
                    : (_locationNote.isEmpty
                        ? 'نشانی دقیق پس از تأیید رزرو نمایش داده می‌شود.'
                        : _locationNote),
                style: const TextStyle(color: Color(0xFFD0D5E2)),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _cancelling || !canCancel ? null : _cancel,
                icon: _cancelling
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.close_rounded),
                label: Text(
                  _cancelling
                      ? 'در حال لغو...'
                      : _loadingReservationState
                          ? 'در حال بررسی وضعیت رزرو...'
                          : paid
                              ? 'رزرو پرداخت‌شده قابل لغو مستقیم نیست'
                              : canCancel
                                  ? 'لغو رزرو'
                                  : 'مهلت لغو به پایان رسیده',
                ),
              ),
              if (AppConfig.useSupabase && paid) ...[
                const SizedBox(height: 8),
                const Text(
                  'برای رزروهای پرداخت‌شده، لغو و بازپرداخت باید از مسیر رسمی پشتیبانی پیگیری شود.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFC2C9D9), fontSize: 10, height: 1.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
