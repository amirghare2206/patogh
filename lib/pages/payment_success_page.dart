import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class PaymentSuccessPage extends StatefulWidget {
  final PatoghEvent event;

  const PaymentSuccessPage({super.key, required this.event});

  @override
  State<PaymentSuccessPage> createState() => _PaymentSuccessPageState();
}

class _PaymentSuccessPageState extends State<PaymentSuccessPage> {
  bool _loading = true;
  String? _error;
  bool _confirmed = false;

  @override
  void initState() {
    super.initState();
    _syncVerifiedReservation();
  }

  Future<void> _syncVerifiedReservation() async {
    try {
      if (AppConfig.useSupabase) {
        // The gateway callback has already marked the reservation paid and
        // confirmed. Never call reserve_event again for a paid event.
        await appState.refreshParticipantHomeV14();
        _confirmed = appState.reservedIds.contains(widget.event.id);
        if (!_confirmed) {
          _error = 'پرداخت تأیید شده، اما وضعیت رزرو هنوز از سرور دریافت نشده است. از بخش رزروهای من دوباره همگام‌سازی کن.';
        }
      } else {
        await appState.payAndReserve(widget.event.id);
        _confirmed = true;
      }
    } catch (error) {
      _error = error.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _confirmed ? Icons.check_circle_rounded : Icons.pending_actions_rounded,
                  size: 64,
                  color: _confirmed ? PatoghTheme.green : PatoghTheme.orange,
                ),
                const SizedBox(height: 22),
                Text(
                  _loading
                      ? 'در حال همگام‌سازی رزرو با سرور'
                      : _confirmed
                          ? 'پرداخت و رزرو با موفقیت تأیید شد'
                          : 'وضعیت رزرو نیازمند بررسی است',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                Text(widget.event.title, textAlign: TextAlign.center),
                if (_loading) ...[
                  const SizedBox(height: 18),
                  const LinearProgressIndicator(),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: const Color(0xFFEEDCA6), height: 1.6)),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : () {
                      setState(() { _loading = true; _error = null; });
                      _syncVerifiedReservation();
                    },
                    icon: const Icon(Icons.sync_rounded),
                    label: const Text('همگام‌سازی دوباره'),
                  ),
                ],
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: _loading ? null : () => Navigator.of(context).pop(),
                  child: const Text('بازگشت'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
