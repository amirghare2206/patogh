import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/create_event_page.dart';
import 'package:patogh/widgets/event_staff_manager_button.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

/// Shared operational view. The service/RPC scopes every event to the active
/// role's ownership or assignment; the client never supplies an owner id.
class RoleOperationsPanel extends StatefulWidget {
  final String role;
  final String heading;

  const RoleOperationsPanel({
    super.key,
    required this.role,
    required this.heading,
  });

  @override
  State<RoleOperationsPanel> createState() => _RoleOperationsPanelState();
}

class _RoleOperationsPanelState extends State<RoleOperationsPanel> {
  late Future<Map<String, dynamic>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _future = AppConfig.useSupabase
        ? PlatformServices.fetchMyRoleOperationsV14(widget.role)
        : Future<Map<String, dynamic>>.value(const <String, dynamic>{});
  }

  void _onSharedDataChanged() {
    if (!mounted) return;
    if (appState.lastRealtimeTables.any(const <String>{
      'patogh_events',
      'reservations',
      'dependents',
      'dependent_pickup_people',
      'event_checkins_v14',
      'event_operations_audit_v14',
      'event_operations',
      'conference_registrations',
    }.contains)) {
      _reload();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  void _reload() {
    if (!AppConfig.useSupabase) return;
    setState(() {
      _future = PlatformServices.fetchMyRoleOperationsV14(widget.role);
    });
  }

  String _friendlyOperationError(Object error) {
    final raw = error.toString();
    if (raw.contains('EVENT_HAS_PAID_OR_PENDING_RESERVATIONS_REFUND_REQUIRED') ||
        raw.contains('EVENT_HAS_PAID_CONFERENCE_REGISTRATIONS_REFUND_REQUIRED')) {
      return 'این رویداد رزرو یا بلیت دارای پرداخت موفق/در انتظار پرداخت دارد؛ پیش از لغو باید وضعیت پرداخت/بازپرداخت تعیین تکلیف شود.';
    }
    if (raw.contains('CONFERENCE_USE_TICKET_REGISTRATION_ONLY')) {
      return 'برای همایش باید از ثبت‌نام اختصاصی همایش استفاده شود، نه رزرو عادی.';
    }
    return raw.replaceFirst('Exception: ', '');
  }

  String _statusLabel(String status) => switch (status) {
        'draft' => 'پیش‌نویس',
        'submitted' => 'ارسال‌شده برای بررسی',
        'approved' => 'تأییدشده',
        'published' => 'منتشرشده',
        'booking_open' => 'رزرو باز است',
        'full' => 'ظرفیت تکمیل',
        'in_progress' => 'در حال اجرا',
        'completed' => 'تکمیل‌شده',
        'archived' => 'بایگانی‌شده',
        'cancelled' => 'لغوشده',
        'rejected' => 'ردشده',
        _ => status,
      };

  String? _nextAction(String status) {
    if (widget.role == 'admin') {
      // Admin moderates submission; publication and operations remain owner actions.
      return status == 'submitted' ? 'approved' : null;
    }
    if (widget.role == 'organizer') {
      return switch (status) {
        'draft' => 'submitted',
        'approved' => 'published',
        'published' => 'booking_open',
        'booking_open' || 'full' => 'in_progress',
        'in_progress' => 'completed',
        'completed' => 'archived',
        _ => null,
      };
    }
    if (widget.role == 'venue') {
      return switch (status) {
        'draft' => 'submitted',
        'approved' => 'published',
        'published' => 'booking_open',
        'booking_open' || 'full' => 'in_progress',
        _ => null,
      };
    }
    if (widget.role == 'coordinator') {
      return switch (status) {
        'booking_open' || 'full' => 'in_progress',
        'in_progress' => 'completed',
        _ => null,
      };
    }
    return null;
  }

  String _reservationStatusLabel(String status) => switch (status) {
        'reserved' => 'رزروشده',
        'confirmed' => 'تأییدشده',
        'active' => 'ثبت‌نام فعال',
        'waitlist' || 'waitlisted' => 'صف انتظار',
        'cancelled' => 'لغوشده',
        _ => status,
      };

  String _paymentStatusLabel(String status) => switch (status) {
        'not_required' => 'بدون نیاز به پرداخت',
        'paid' => 'پرداخت‌شده',
        'unpaid' => 'پرداخت‌نشده',
        'pending' => 'در انتظار پرداخت',
        'failed' => 'پرداخت ناموفق',
        'refunded' => 'بازپرداخت‌شده',
        _ => status,
      };

  String _actionLabel(String next) => switch (next) {
        'submitted' => 'ارسال برای بررسی',
        'approved' => 'تأیید رویداد',
        'rejected' => 'رد درخواست',
        'published' => 'انتشار رویداد',
        'booking_open' => 'بازکردن رزرو',
        'in_progress' => 'شروع اجرا',
        'completed' => 'ثبت پایان اجرا',
        'archived' => 'بایگانی',
        'cancelled' => 'لغو نظارتی',
        _ => 'تغییر وضعیت',
      };

  Future<String?> _askAdminTransitionReason(String next) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(next == 'cancelled' ? 'لغو نظارتی رویداد' : 'رد درخواست انتشار رویداد'),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: next == 'cancelled' ? 'دلیل مستند لغو (حداقل ۱۰ نویسه)' : 'دلیل رد درخواست (حداقل ۱۰ نویسه)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().length < 10) return;
              Navigator.pop(dialogContext, controller.text.trim());
            },
            child: Text(next == 'cancelled' ? 'ثبت لغو' : 'ثبت رد درخواست'),
          ),
        ],
      ),
    );
    controller.dispose();
    return reason;
  }

  Future<void> _transition(String eventId, String next) async {
    var note = '';
    if (widget.role == 'admin' && (next == 'cancelled' || next == 'rejected')) {
      final reason = await _askAdminTransitionReason(next);
      if (reason == null) return;
      note = reason;
    }
    setState(() => _busy = true);
    try {
      await PlatformServices.transitionEventLifecycleV14(
        eventId: eventId,
        role: widget.role,
        nextStatus: next,
        note: note,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('وضعیت رویداد: ${_statusLabel(next)}')),
      );
      _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تغییر وضعیت انجام نشد: ${_friendlyOperationError(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showPrivateLocation(String eventId) async {
    if (_busy) return;
    setState(() => _busy = true);
    String location = '';
    String? errorText;
    try {
      location = await PlatformServices.fetchEventPrivateLocationV14(eventId);
      if (location.trim().isEmpty) {
        errorText = 'نشانی دقیقی برای این رویداد ثبت نشده است.';
      }
    } catch (error) {
      errorText = 'دسترسی به نشانی دقیق ممکن نیست: $error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('نشانی دقیق محل اجرا'),
        content: SelectableText(
          errorText ?? location,
          style: const TextStyle(height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('بستن'),
          ),
        ],
      ),
    );
  }

  Future<void> _checkin(String eventId, Map<String, dynamic> attendee) async {
    final reservationId = attendee['reservation_id']?.toString() ?? '';
    final attendeeUserId = attendee['attendee_user_id']?.toString();
    final dependentId = attendee['dependent_id']?.toString();
    if (reservationId.isEmpty || ((attendeeUserId == null || attendeeUserId.isEmpty) ==
        (dependentId == null || dependentId.isEmpty))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('شناسه شرکت‌کننده برای ثبت حضور معتبر نیست.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await PlatformServices.recordEventAttendeeCheckinV24(
        eventId: eventId,
        reservationId: reservationId,
        attendeeUserId: attendeeUserId?.isEmpty == true ? null : attendeeUserId,
        dependentId: dependentId?.isEmpty == true ? null : dependentId,
      );
      _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ثبت حضور انجام نشد: ${_friendlyOperationError(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkinConference(String registrationCode) async {
    if (registrationCode.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await PlatformServices.checkinConferenceRegistrationV14(registrationCode);
      _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ثبت ورود همایش انجام نشد: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.useSupabase) {
      return _message(
        'عملیات آنلاین در نسخه دمو فعال نیست',
        'این پنل پس از اتصال حساب Staging و دریافت مجوز سرور نمایش داده می‌شود.',
      );
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return _message(
            'داده عملیاتی در دسترس نیست',
            snapshot.error.toString(),
            retry: _reload,
          );
        }
        final data = snapshot.data ?? const <String, dynamic>{};
        final metrics = Map<String, dynamic>.from(
          (data['metrics'] as Map?) ?? const {},
        );
        final events = (data['events'] as List? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(widget.heading,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w900)),
                ),
                IconButton(
                  tooltip: 'به‌روزرسانی',
                  onPressed: _busy ? null : _reload,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              childAspectRatio: 2.2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              children: [
                _metric('رویدادهای تحت مسئولیت', metrics['event_count']),
                _metric('شرکت‌کنندگان رزروشده', metrics['reservation_count']),
                _metric('لیست انتظار', metrics['waitlist_count']),
                _metric('حضور ثبت‌شده', metrics['checked_in_count']),
              ],
            ),
            const SizedBox(height: 14),
            if (events.isEmpty)
              _message('رویدادی برای این نقش ثبت نشده است',
                  'با تخصیص رویداد یا ایجاد رویداد جدید، اطلاعات این بخش نمایش داده می‌شود.'),
            ...events.map(_eventCard),
          ],
        );
      },
    );
  }

  Widget _metric(String label, dynamic value) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${value ?? 0}',
                style: const TextStyle(
                    color: PatoghTheme.orange,
                    fontSize: 19,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 3),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
          ],
        ),
      );

  Widget _eventCard(Map<String, dynamic> event) {
    final id = '${event['id']}';
    final status = '${event['lifecycle_status'] ?? 'draft'}';
    final staffRoles = (event['my_staff_roles'] as List? ?? const [])
        .map((value) => value.toString()).toSet();
    final directCoordinator = event['direct_coordinator'] == true;
    final canManageLifecycle = widget.role != 'coordinator' ||
        directCoordinator || staffRoles.contains('manager') ||
        staffRoles.contains('coordinator');
    final hasCheckInPermission = widget.role != 'coordinator' ||
        directCoordinator || staffRoles.contains('manager') ||
        staffRoles.contains('coordinator') || staffRoles.contains('checkin_only');
    final canCheckIn = hasCheckInPermission &&
        const {'booking_open', 'full', 'in_progress'}.contains(status);
    final next = canManageLifecycle ? _nextAction(status) : null;
    final attendees = (event['attendees'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${event['title'] ?? 'رویداد'}',
                style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('${event['date_label'] ?? ''}  ${event['time_label'] ?? ''} • ${event['area'] ?? ''}',
                style: const TextStyle(color: PatoghTheme.muted, fontSize: 11)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              Chip(label: Text(_statusLabel(status))),
              Chip(label: Text('شرکت‌کنندگان ${event['reservation_count'] ?? 0}')),
              Chip(label: Text('فهرست انتظار ${event['waitlist_count'] ?? 0} نفر')),
              Chip(label: Text('ظرفیت ${event['capacity'] ?? 0}')),
              if (widget.role == 'coordinator')
                Chip(label: Text(directCoordinator
                    ? 'هماهنگ‌کننده اصلی'
                    : staffRoles.contains('manager')
                        ? 'مدیر اجرایی'
                        : staffRoles.contains('coordinator')
                            ? 'هماهنگ‌کننده / لیدر'
                            : staffRoles.contains('checkin_only')
                                ? 'مسئول کنترل ورود'
                                : 'دسترسی محدود')),
            ]),
            if (widget.role == 'coordinator' && canManageLifecycle)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _showPrivateLocation(id),
                    icon: const Icon(Icons.location_on_outlined, size: 18),
                    label: const Text('نمایش نشانی دقیق محل اجرا'),
                  ),
                ),
              ),
            if (widget.role == 'organizer' || widget.role == 'venue')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: EventStaffManagerButton(eventId: id),
              ),
            if ((widget.role == 'organizer' || widget.role == 'venue') && status == 'rejected')
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => CreateEventPage(editEventId: id),
                              ),
                            ).then((_) => _reload()),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('اصلاح و ارسال مجدد برای بررسی'),
                  ),
                ),
              ),
            if (next != null || (widget.role == 'admin' && status == 'submitted') ||
                (widget.role == 'admin' && !const {'completed', 'archived', 'cancelled'}.contains(status)))
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (next != null)
                      OutlinedButton(
                        onPressed: _busy ? null : () => _transition(id, next),
                        child: Text(_actionLabel(next)),
                      ),
                    if (widget.role == 'admin' && status == 'submitted')
                      TextButton(
                        onPressed: _busy ? null : () => _transition(id, 'rejected'),
                        child: const Text('رد درخواست'),
                      ),
                    if (widget.role == 'admin' && !const {'completed', 'archived', 'cancelled'}.contains(status))
                      TextButton.icon(
                        onPressed: _busy ? null : () => _transition(id, 'cancelled'),
                        icon: const Icon(Icons.block_rounded, size: 16),
                        label: const Text('لغو نظارتی'),
                      ),
                  ],
                ),
              ),
            if (attendees.isNotEmpty && hasCheckInPermission)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('شرکت‌کنندگان (${attendees.length})'),
                children: attendees.map((attendee) {
                  final registrationType = '${attendee['registration_type'] ?? 'reservation'}';
                  final isConference = registrationType == 'conference';
                  final registrationCode = attendee['registration_code']?.toString() ?? '';
                  final statusCode = '${attendee['status'] ?? ''}';
                  final paymentCode = '${attendee['payment_status'] ?? ''}';
                  final reservationStatus = _reservationStatusLabel(statusCode);
                  final paymentStatus = _paymentStatusLabel(paymentCode);
                  final checked = attendee['checked_in'] == true;
                  final reservationEligible = isConference
                      ? statusCode == 'active' &&
                          registrationCode.isNotEmpty &&
                          const {'not_required', 'paid'}.contains(paymentCode)
                      : const {'reserved', 'confirmed'}.contains(statusCode) &&
                          const {'not_required', 'paid'}.contains(paymentCode);
                  final attendeeCanCheckIn = canCheckIn && reservationEligible;
                  final ticketTitle = attendee['ticket_title']?.toString() ?? '';
                  final guardianName = attendee['guardian_name']?.toString() ?? '';
                  final pickupContacts = (attendee['pickup_contacts'] as List? ?? const [])
                      .whereType<Map>()
                      .map((row) => '${row['name'] ?? ''} (${row['relation'] ?? ''}) ${row['phone'] ?? ''}'.trim())
                      .where((value) => value.isNotEmpty)
                      .join('، ');
                  return ListTile(
                    dense: true,
                    title: Text('${attendee['attendee_name'] ?? 'شرکت‌کننده'}'),
                    subtitle: Text([
                      if (attendee['participant_kind'] == 'dependent') 'فرد تحت سرپرستی',
                      reservationStatus,
                      paymentStatus,
                      if (guardianName.isNotEmpty) 'سرپرست: $guardianName',
                      if (pickupContacts.isNotEmpty) 'افراد مجاز تحویل: $pickupContacts',
                      if (ticketTitle.isNotEmpty) ticketTitle,
                    ].join(' • ')),
                    trailing: checked
                        ? const Icon(Icons.check_circle, color: PatoghTheme.green)
                        : attendeeCanCheckIn
                            ? TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => isConference
                                        ? _checkinConference(registrationCode)
                                        : _checkin(id, attendee),
                                child: const Text('ثبت حضور'),
                              )
                            : Tooltip(
                                message: !canCheckIn
                                    ? 'پنجره ثبت حضور برای این رویداد بسته است.'
                                    : 'ثبت‌نام یا رزرو باید فعال و پرداخت آن تسویه شده باشد.',
                                child: Icon(Icons.lock_outline_rounded,
                                    color: PatoghTheme.muted),
                              ),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _message(String title, String body, {VoidCallback? retry}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: PatoghTheme.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 5),
            Text(body, style: const TextStyle(color: PatoghTheme.muted)),
            if (retry != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: retry, child: const Text('تلاش دوباره')),
              ),
          ],
        ),
      );
}
