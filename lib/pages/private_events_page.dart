import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v9_models.dart';
import 'package:patogh/pages/event_memories_page.dart';
import 'package:patogh/state/v9_state.dart';
import 'package:patogh/state/v10_state.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class PrivateEventsPage extends StatefulWidget {
  const PrivateEventsPage({super.key});

  @override
  State<PrivateEventsPage> createState() => _PrivateEventsPageState();
}

class _PrivateEventsPageState extends State<PrivateEventsPage> {
  @override
  void initState() {
    super.initState();
    v9State.loadRemoteData().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مراسم خصوصی و دعوت‌نامه'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createEvent(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('ساخت مراسم'),
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge([v9State, v10State]),
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF35274A), Color(0xFF20263B)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.mark_email_read_rounded,
                      color: PatoghTheme.orange,
                      size: 36,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'کارت دعوت دیجیتال پاتوق',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'برای عروسی، تولد، نامزدی، سالگرد، دورهمی خانوادگی و یادبود؛ مهمان ثبت‌نام‌شده را با شماره موبایل یا اعضای حلقه دعوت کن و پاسخ حضور را یک‌جا ببین.',
                      style: TextStyle(
                        color: Color(0xFFE0E4EE),
                        fontSize: 11,
                        height: 1.7,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF292929)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, color: PatoghTheme.orange),
                    SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'مراسم در این مرحله خصوصی و دعوتی باقی می‌ماند. فعال‌سازی صفحه دعوت با پرداخت تأییدشده سرور انجام می‌شود؛ پیامک و انتشار عمومی/Boost فعلاً غیرفعال‌اند.',
                        style: TextStyle(
                          color: Color(0xFFD0D5E2),
                          fontSize: 11,
                          height: 1.7,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (v9State.loading && v9State.privateEvents.isEmpty)
                const Center(child: CircularProgressIndicator()),
              if (v9State.loadError != null)
                Text(v9State.loadError!, style: const TextStyle(color: const Color(0xFFEABBCB))),
              ...v9State.privateEvents.map(
                (event) => _eventCard(context, event),
              ),
              const SizedBox(height: 8),
              const Text(
                'دعوت‌های اخیر',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 10),
              ...v9State.invitations.map((item) => _invitationCard(context, item)),
            ],
          );
        },
      ),
    );
  }

  Widget _eventCard(BuildContext context, PrivateEventPlan event) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.celebration_rounded, color: PatoghTheme.orange),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  event.title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Chip(label: Text(event.eventType)),
            ],
          ),
          const SizedBox(height: 9),
          Text(event.dateLabel),
          const SizedBox(height: 4),
          Text(
            event.locationLabel,
            style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              Chip(label: Text(event.privacyMode)),
              Chip(
                label: Text(
                  '${event.acceptedCount}/${event.invitedCount} تأیید حضور',
                ),
              ),
              if (event.hostCoversHostingCost)
                const Chip(label: Text('هزینه میزبانی با صاحب مراسم')),
              if (event.allowPlusOne)
                Chip(label: Text('همراه مجاز: تا ${event.plusOneLimit} نفر')),
            ],
          ),
          const SizedBox(height: 10),
          if (!AppConfig.useSupabase)
            Builder(
              builder: (context) {
                final publication = v10State.publicationFor(event.id);
                final quote = v10State.quotePrivateEvent(
                  inviteCount: event.invitedCount,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            publication.published
                                ? 'منتشر شده • پرداخت ${publication.amountPaid} تومان'
                                : 'هزینه انتشار فعلی از ${quote.total} تومان',
                            style: TextStyle(
                              color: publication.published
                                  ? const Color(0xFFAEDCC0)
                                  : const Color(0xFFC2C9D9),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (publication.boostEnabled)
                          const Chip(label: Text('Boost')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _inviteGuest(context, event),
                            icon: const Icon(Icons.person_add_alt_1_rounded),
                            label: const Text('دعوت مهمان'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: publication.published
                                ? null
                                : () => _publishEvent(context, event),
                            icon: const Icon(Icons.publish_rounded),
                            label: Text(publication.published ? 'منتشر شده' : 'پرداخت و انتشار'),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (event.isHost || event.invitationStatus == 'accepted')
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => EventMemoriesPage(
                          eventId: event.id,
                          eventTitle: event.title,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.photo_album_outlined),
                    label: const Text('خاطرات و آلبوم مراسم'),
                  ),
                if (event.isHost) ...[
                  OutlinedButton.icon(
                    onPressed: () => _inviteGuest(context, event),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('دعوت مهمان'),
                  ),
                  if (event.publicationStatus == 'published')
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('صفحه دعوت فعال است • پرداخت ${event.publicationAmount} تومان', style: const TextStyle(color: PatoghTheme.green, fontSize: 10)),
                    )
                  else ...[
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('صفحه دعوت خصوصی پس از پرداخت تأییدشده فعال می‌شود. انتشار عمومی، Boost و پیامک در این مرحله غیرفعال‌اند.', style: TextStyle(color: Color(0xFF9BA5BC), fontSize: 10)),
                    ),
                    const SizedBox(height: 7),
                    FilledButton.icon(
                      onPressed: (!AppConfig.useSupabase || AppConfig.canStartPaymentApi) ? () => _publishEvent(context, event) : null,
                      icon: const Icon(Icons.lock_rounded),
                      label: const Text('پرداخت امن و فعال‌سازی صفحه دعوت'),
                    ),
                  ],
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _invitationCard(BuildContext context, EventInvitation invitation) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Row(
        children: [
          const Icon(Icons.mail_outline_rounded, color: PatoghTheme.orange),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invitation.invitee,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                Text(
                  '${invitation.eventTitle} • ${invitation.deliveryChannel}',
                  style: const TextStyle(
                    color: Color(0xFFADB6CA),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          if (invitation.isInvitee && invitation.status == InvitationStatus.invited)
            PopupMenuButton<InvitationStatus>(
              tooltip: 'پاسخ به دعوت',
              onSelected: (status) => _respondToInvitation(context, invitation, status),
              itemBuilder: (_) => const [
                PopupMenuItem(value: InvitationStatus.accepted, child: Text('می‌پذیرم')),
                PopupMenuItem(value: InvitationStatus.maybe, child: Text('شاید')),
                PopupMenuItem(value: InvitationStatus.declined, child: Text('رد می‌کنم')),
              ],
              child: Chip(label: Text(invitation.status.label)),
            )
          else
            Chip(label: Text(invitation.status.label)),
        ],
      ),
    );
  }

  Future<void> _createEvent(BuildContext context) async {
    final titleController = TextEditingController();
    final dateController = TextEditingController();
    final locationController = TextEditingController();
    var eventType = 'تولد';
    var allowPlusOne = false;
    var plusOneLimit = 0;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) {
          return AlertDialog(
            title: const Text('ساخت مراسم خصوصی'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: eventType,
                    decoration: const InputDecoration(labelText: 'نوع مراسم'),
                    items: const [
                      'تولد', 'عروسی', 'نامزدی', 'سالگرد',
                      'دورهمی خانوادگی', 'یادبود / عزا', 'فارغ‌التحصیلی', 'سایر',
                    ].map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
                    onChanged: (value) {
                      if (value != null) setLocalState(() => eventType = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(labelText: 'عنوان مراسم'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: dateController,
                    decoration: const InputDecoration(labelText: 'تاریخ و ساعت'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: locationController,
                    decoration: const InputDecoration(labelText: 'محل / توضیح آدرس'),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: allowPlusOne,
                    title: const Text('اجازه دعوت همراه'),
                    onChanged: (value) => setLocalState(() {
                      allowPlusOne = value;
                      if (!value) plusOneLimit = 0;
                      if (value && plusOneLimit == 0) plusOneLimit = 1;
                    }),
                  ),
                  if (allowPlusOne)
                    DropdownButtonFormField<int>(
                      initialValue: plusOneLimit,
                      decoration: const InputDecoration(labelText: 'حداکثر همراه برای هر دعوت'),
                      items: const [1, 2, 3, 4, 5]
                          .map((value) => DropdownMenuItem(value: value, child: Text('$value نفر')))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setLocalState(() => plusOneLimit = value);
                      },
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: () async {
                  if (titleController.text.trim().length < 2) return;
                  try {
                    await v9State.createPrivateEvent(
                      title: titleController.text.trim(),
                      eventType: eventType,
                      dateLabel: dateController.text.trim().isEmpty
                          ? 'تاریخ تعیین نشده'
                          : dateController.text.trim(),
                      locationLabel: locationController.text.trim().isEmpty
                          ? 'محل بعداً اعلام می‌شود'
                          : locationController.text.trim(),
                      allowPlusOne: allowPlusOne,
                      plusOneLimit: allowPlusOne ? plusOneLimit : 0,
                    );
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  } catch (error) {
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(content: Text('ساخت مراسم انجام نشد: $error')),
                      );
                    }
                  }
                },
                child: const Text('ساخت'),
              ),
            ],
          );
        },
      ),
    );

    titleController.dispose();
    dateController.dispose();
    locationController.dispose();
  }

  Future<void> _respondToInvitation(
    BuildContext context,
    EventInvitation invitation,
    InvitationStatus status,
  ) async {
    var plusOneCount = 0;
    if (status == InvitationStatus.accepted && invitation.plusOneLimit > 0) {
      final selected = await showDialog<int>(
        context: context,
        builder: (dialogContext) {
          var value = 0;
          return StatefulBuilder(
            builder: (context, setLocalState) => AlertDialog(
              title: const Text('تعداد همراهان'),
              content: DropdownButtonFormField<int>(
                initialValue: value,
                decoration: const InputDecoration(labelText: 'چند همراه با خودت می‌آوری؟'),
                items: List.generate(invitation.plusOneLimit + 1, (index) => index)
                    .map((count) => DropdownMenuItem(value: count, child: Text('$count نفر')))
                    .toList(),
                onChanged: (count) {
                  if (count != null) setLocalState(() => value = count);
                },
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
                FilledButton(onPressed: () => Navigator.pop(dialogContext, value), child: const Text('ثبت پاسخ')),
              ],
            ),
          );
        },
      );
      if (selected == null) return;
      plusOneCount = selected;
    }
    try {
      await v9State.updateInvitationStatus(
        invitation.id,
        status,
        plusOneCount: plusOneCount,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ثبت پاسخ انجام نشد: $error')),
        );
      }
    }
  }

  Future<void> _publishEvent(
    BuildContext context,
    PrivateEventPlan event,
  ) async {
    var includeBoost = false;
    var premiumTemplate = false;
    var sendSms = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setLocalState) {
            final quote = v10State.quotePrivateEvent(
              inviteCount: event.invitedCount,
              smsCount: sendSms ? event.invitedCount : 0,
              includeBoost: includeBoost,
              premiumTemplate: premiumTemplate,
            );

            return AlertDialog(
              title: const Text('انتشار دعوت‌نامه'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'مراسم خصوصی بدون اجازه شما عمومی نمی‌شود. Boost فقط برای مراسمی استفاده می‌شود که خودتان بخواهید قابلیت معرفی عمومی داشته باشد.',
                      style: TextStyle(
                        color: Color(0xFFC2C9D9),
                        fontSize: 11,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      value: sendSms,
                      onChanged: AppConfig.useSupabase ? null : (value) =>
                          setLocalState(() => sendSms = value),
                      title: const Text('ارسال پیامک دعوت'),
                      subtitle: Text('${event.invitedCount} دعوت ثبت‌شده'),
                    ),
                    SwitchListTile(
                      value: premiumTemplate,
                      onChanged: (value) =>
                          setLocalState(() => premiumTemplate = value),
                      title: const Text('قالب حرفه‌ای دعوت‌نامه'),
                    ),
                    SwitchListTile(
                      value: includeBoost,
                      onChanged: AppConfig.useSupabase ? null : (value) =>
                          setLocalState(() => includeBoost = value),
                      title: const Text('افزایش دیده‌شدن / Boost'),
                      subtitle: const Text('فقط برای مراسم قابل معرفی عمومی'),
                    ),
                    const Divider(height: 24),
                    if (AppConfig.useSupabase)
                      const Text('مبلغ نهایی با تعداد دعوت‌های ثبت‌شده و تعرفه معتبر سرور محاسبه می‌شود؛ مبلغ ورودی دستگاه مبنای پرداخت نیست.', style: TextStyle(color: Color(0xFFD0D5E2), fontSize: 11, height: 1.7))
                    else ...[
                      _priceLine('هزینه پایه', quote.baseFee),
                      _priceLine('دعوت اضافه', quote.extraInviteCost),
                      _priceLine('پیامک', quote.smsCost),
                      _priceLine('قالب حرفه‌ای', quote.premiumTemplateCost),
                      _priceLine('Boost', quote.boostCost),
                      const Divider(height: 24),
                      _priceLine('جمع کل', quote.total, emphasized: true),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('انصراف'),
                ),
                FilledButton(
                  onPressed: () async {
                    try {
                      if (AppConfig.useSupabase) {
                        if (!AppConfig.canStartPaymentApi) throw StateError('PAYMENT_NOT_CONFIGURED');
                        final result = await PlatformServices.createPrivateEventPublicationPayment(
                          eventId: event.id,
                          premiumTemplate: premiumTemplate,
                        );
                        if (result.intentId == null || result.url == null || result.url!.isEmpty) {
                          throw StateError('PAYMENT_INTENT_RESPONSE_INCOMPLETE');
                        }
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        final opened = await launchUrl(Uri.parse(result.url!), mode: LaunchMode.externalApplication, webOnlyWindowName: '_self');
                        if (!opened) throw StateError('PAYMENT_GATEWAY_OPEN_FAILED');
                        if (mounted) await _showPublicationPaymentStatus(result.intentId!);
                      } else {
                        await v10State.payAndPublishPrivateEvent(
                          eventId: event.id,
                          quote: quote,
                          boostEnabled: includeBoost,
                          premiumTemplateEnabled: premiumTemplate,
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      }
                    } catch (error) {
                      if (mounted) ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text('شروع پرداخت/انتشار ناموفق بود: $error')));
                    }
                  },
                  child: Text(AppConfig.useSupabase ? 'ایجاد پرداخت امن و فعال‌سازی' : 'پرداخت آزمایشی و انتشار'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showPublicationPaymentStatus(String intentId) async {
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('وضعیت پرداخت انتشار'),
      content: const Text('پس از بازگشت از درگاه، وضعیت تراکنش را از سرور بررسی کن. صفحه دعوت فقط پس از تأیید پرداخت فعال می‌شود.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('بعداً')),
        FilledButton(onPressed: () async {
          try {
            final result = await PlatformServices.fetchPaymentStatusV14(intentId);
            final status = result['status']?.toString() ?? 'unknown';
            if (status != 'pending' && dialogContext.mounted) Navigator.pop(dialogContext);
            if (mounted) {
              await v9State.loadRemoteData();
              ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text(switch (status) {
                'paid' => 'پرداخت تأیید شد و صفحه دعوت فعال شد.',
                'pending' => 'پرداخت هنوز تأیید نشده است؛ دوباره بررسی کن.',
                _ => 'وضعیت پرداخت: $status',
              })));
            }
          } catch (error) {
            if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('بررسی پرداخت ناموفق بود: $error')));
          }
        }, child: const Text('بررسی از سرور')),
      ],
    ));
  }

  Widget _priceLine(String title, int amount, {bool emphasized = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontWeight: emphasized ? FontWeight.w900 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            '$amount تومان',
            style: TextStyle(
              color: emphasized ? PatoghTheme.orange : Colors.white,
              fontWeight: emphasized ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _inviteGuest(
    BuildContext context,
    PrivateEventPlan event,
  ) async {
    final inviteeController = TextEditingController();
    var channel = 'شماره موبایل';
    var plusOneLimit = 0;
    String? circleId;

    final channels = AppConfig.useSupabase
        ? const ['شماره موبایل', 'حلقه من']
        : const ['شماره موبایل', 'نام کاربری پاتوق'];
    final plusOneOptions = event.allowPlusOne
        ? List<int>.generate(event.plusOneLimit + 1, (index) => index)
        : const [0];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setLocalState) {
            return AlertDialog(
              title: const Text('دعوت مهمان'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: channel,
                      decoration: const InputDecoration(labelText: 'روش دعوت'),
                      items: channels.map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setLocalState(() {
                            channel = value;
                            circleId = null;
                            inviteeController.clear();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    if (channel == 'حلقه من')
                      DropdownButtonFormField<String>(
                        initialValue: circleId,
                        decoration: const InputDecoration(labelText: 'انتخاب حلقه'),
                        items: v9State.circles.map((circle) {
                          final id = circle['id']?.toString() ?? '';
                          final title = circle['title']?.toString() ?? 'حلقه';
                          return DropdownMenuItem(value: id, child: Text(title));
                        }).toList(),
                        onChanged: (value) => setLocalState(() => circleId = value),
                      )
                    else
                      TextField(
                        controller: inviteeController,
                        keyboardType: channel == 'شماره موبایل' ? TextInputType.phone : TextInputType.text,
                        decoration: InputDecoration(
                          labelText: channel == 'شماره موبایل'
                              ? (AppConfig.useSupabase ? 'شماره موبایل ثبت‌شده در پاتوق' : 'شماره موبایل')
                              : 'نام کاربری',
                        ),
                      ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: plusOneLimit,
                      decoration: const InputDecoration(labelText: 'تعداد همراه مجاز'),
                      items: plusOneOptions
                          .map((item) => DropdownMenuItem(value: item, child: Text('$item نفر')))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) setLocalState(() => plusOneLimit = value);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('انصراف'),
                ),
                FilledButton(
                  onPressed: () async {
                    try {
                      String successMessage;
                      if (channel == 'حلقه من') {
                        if (circleId == null || circleId!.isEmpty) {
                          throw StateError('ابتدا یک حلقه انتخاب کن.');
                        }
                        final count = await v9State.inviteCircleGuests(
                          eventId: event.id,
                          circleId: circleId!,
                          plusOneLimit: plusOneLimit,
                        );
                        successMessage = count == 0
                            ? 'عضو جدیدی برای دعوت پیدا نشد؛ اعضای قبلاً دعوت‌شده تکرار نشدند.'
                            : 'دعوت‌نامه برای $count عضو حلقه ثبت و اعلان شد.';
                      } else {
                        final invitee = inviteeController.text.trim();
                        if (invitee.isEmpty) throw StateError('شماره یا شناسه مهمان را وارد کن.');
                        await v9State.inviteGuest(
                          eventId: event.id,
                          eventTitle: event.title,
                          invitee: invitee,
                          deliveryChannel: channel,
                          plusOneLimit: plusOneLimit,
                        );
                        successMessage = 'دعوت‌نامه در حساب مهمان ثبت و اعلان شد.';
                      }
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(successMessage)),
                        );
                      }
                    } catch (error) {
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(content: Text('ارسال دعوت انجام نشد: $error')),
                        );
                      }
                    }
                  },
                  child: const Text('ارسال دعوت'),
                ),
              ],
            );
          },
        );
      },
    );

    inviteeController.dispose();
  }

}
