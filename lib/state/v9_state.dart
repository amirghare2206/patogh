import 'package:flutter/foundation.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v9_models.dart';
import 'package:patogh/services/media_service.dart';
import 'package:patogh/services/platform_services.dart';

class V9State extends ChangeNotifier {
  bool loading = false;
  String? loadError;
  final Set<String> loadedMemoryEventIds = <String>{};
  final List<Map<String, dynamic>> circles = <Map<String, dynamic>>[];

  final List<EventMemoryItem> memories = <EventMemoryItem>[
    const EventMemoryItem(
      id: 'memory-1',
      eventId: 'breakfast-01',
      eventTitle: 'قرار صبحانه پاتوق',
      author: 'سارا',
      caption: 'عکس گروهی آخر برنامه؛ با رضایت اعضای حاضر.',
      mediaType: MemoryMediaType.photo,
      visibility: MemoryVisibility.eventMembers,
      retentionDays: 365,
      verifiedAttendance: true,
      sharedToTimeline: false,
      createdAtLabel: 'امروز',
    ),
    const EventMemoryItem(
      id: 'memory-2',
      eventId: 'game-01',
      eventTitle: 'شب بازی پاتوق',
      author: 'آرمان',
      caption: 'لحظه آخر بازی که تیم ما برنده شد :)',
      mediaType: MemoryMediaType.video,
      visibility: MemoryVisibility.circle,
      retentionDays: 0,
      verifiedAttendance: true,
      sharedToTimeline: true,
      createdAtLabel: '۳ روز پیش',
    ),
  ];

  final List<MemoryCapsule> capsules = <MemoryCapsule>[
    const MemoryCapsule(
      eventId: 'breakfast-01',
      eventTitle: 'قرار صبحانه پاتوق',
      eventDateLabel: '۲۶ تیر ۱۴۰۵',
      eventType: 'پاتوق اجتماعی',
      participantCount: 6,
      memoryCount: 18,
      anniversaryEnabled: true,
      nextAnniversaryLabel: '۲۶ تیر ۱۴۰۶',
    ),
    const MemoryCapsule(
      eventId: 'game-01',
      eventTitle: 'شب بازی پاتوق',
      eventDateLabel: '۱۲ مرداد ۱۴۰۵',
      eventType: 'پاتوق بازی',
      participantCount: 14,
      memoryCount: 54,
      anniversaryEnabled: true,
      nextAnniversaryLabel: '۱۲ مرداد ۱۴۰۶',
    ),
  ];

  final List<PrivateEventPlan> privateEvents = <PrivateEventPlan>[
    const PrivateEventPlan(
      id: 'private-1',
      title: 'جشن تولد نازنین',
      eventType: 'تولد',
      dateLabel: 'جمعه ۱۸ مهر، ساعت ۱۷',
      locationLabel: 'مشهد - آدرس فقط برای مهمان‌های تأییدشده',
      privacyMode: 'دعوتی',
      hostCoversHostingCost: true,
      invitedCount: 32,
      acceptedCount: 24,
    ),
    const PrivateEventPlan(
      id: 'private-2',
      title: 'سالگرد خانوادگی',
      eventType: 'سالگرد',
      dateLabel: 'سه‌شنبه ۲۲ آبان، ساعت ۲۰',
      locationLabel: 'خانه میزبان',
      privacyMode: 'خانواده و حلقه',
      hostCoversHostingCost: true,
      invitedCount: 18,
      acceptedCount: 12,
    ),
  ];

  final List<EventInvitation> invitations = <EventInvitation>[
    const EventInvitation(
      id: 'invite-1',
      eventId: 'private-1',
      eventTitle: 'جشن تولد نازنین',
      invitee: '0912***4567',
      deliveryChannel: 'شماره موبایل',
      status: InvitationStatus.accepted,
      plusOneLimit: 1,
    ),
    const EventInvitation(
      id: 'invite-2',
      eventId: 'private-1',
      eventTitle: 'جشن تولد نازنین',
      invitee: '@sara_patogh',
      deliveryChannel: 'نام کاربری پاتوق',
      status: InvitationStatus.invited,
      plusOneLimit: 2,
    ),
  ];

  final List<ConferencePlan> conferences = <ConferencePlan>[
    const ConferencePlan(
      id: 'conference-1',
      title: 'همایش آینده تجربه شهری',
      city: 'مشهد',
      dateLabel: '۲۵ آذر ۱۴۰۵',
      capacity: 600,
      registered: 418,
      ticketTiers: ['عادی', 'دانشجویی', 'VIP'],
      speakers: ['سخنران ۱', 'سخنران ۲', 'پنل تخصصی'],
      certificateEnabled: true,
      sponsorBoothsEnabled: true,
    ),
  ];

  Future<void> loadRemoteData() async {
    if (!AppConfig.useSupabase) return;
    loading = true;
    loadError = null;
    memories.clear();
    circles.clear();
    capsules.clear();
    privateEvents.clear();
    invitations.clear();
    conferences.clear();
    notifyListeners();
    try {
      final results = await Future.wait([
        PlatformServices.fetchMemoryCapsulesV14(),
        PlatformServices.fetchPrivateEventsV14(),
        PlatformServices.fetchEventInvitationsV14(),
        PlatformServices.fetchMyCirclesV14(),
      ]);

      capsules
        ..clear()
        ..addAll(results[0].map((row) => MemoryCapsule(
          eventId: row['event_id']?.toString() ?? '',
          eventTitle: row['event_title']?.toString() ?? '',
          eventDateLabel: row['event_date_label']?.toString() ?? '',
          eventType: row['event_type']?.toString() ?? '',
          participantCount: (row['participant_count'] as num?)?.toInt() ?? 0,
          memoryCount: (row['memory_count'] as num?)?.toInt() ?? 0,
          anniversaryEnabled: row['anniversary_enabled'] == true,
          nextAnniversaryLabel: row['next_anniversary_label']?.toString() ?? '',
        )));

      privateEvents
        ..clear()
        ..addAll(results[1].map((row) => PrivateEventPlan(
          id: row['id']?.toString() ?? '',
          title: row['title']?.toString() ?? '',
          eventType: row['event_type']?.toString() ?? '',
          dateLabel: row['date_label']?.toString() ?? '',
          locationLabel: row['location_label']?.toString() ?? '',
          privacyMode: row['privacy_mode']?.toString() ?? 'دعوتی',
          hostCoversHostingCost: row['host_covers_hosting_cost'] == true,
          invitedCount: (row['invited_count'] as num?)?.toInt() ?? 0,
          acceptedCount: (row['accepted_count'] as num?)?.toInt() ?? 0,
          isHost: row['is_host'] == true,
          allowPlusOne: row['allow_plus_one'] == true,
          plusOneLimit: (row['plus_one_limit'] as num?)?.toInt() ?? 0,
          invitationStatus: row['invitation_status']?.toString(),
          publicationStatus: row['publication_status']?.toString() ?? 'draft',
          publicationPaymentStatus: row['publication_payment_status']?.toString() ?? 'unpaid',
          publicationAmount: (row['publication_amount'] as num?)?.toInt() ?? 0,
        )));

      invitations
        ..clear()
        ..addAll(results[2].map((row) => EventInvitation(
          id: row['id']?.toString() ?? '',
          eventId: row['event_id']?.toString() ?? '',
          eventTitle: row['event_title']?.toString() ?? '',
          invitee: row['invitee']?.toString() ?? '',
          deliveryChannel: row['delivery_channel']?.toString() ?? '',
          status: _invitationStatus(row['status']?.toString()),
          plusOneLimit: (row['plus_one_limit'] as num?)?.toInt() ?? 0,
          plusOneCount: (row['plus_one_count'] as num?)?.toInt() ?? 0,
          isInvitee: row['is_invitee'] == true,
        )));

      conferences.clear();
      circles
        ..clear()
        ..addAll(results[3]);
      memories.clear();
    } catch (error) {
      loadError = error.toString();
      memories.clear();
      capsules.clear();
      privateEvents.clear();
      invitations.clear();
      conferences.clear();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> loadMemoriesForEvent(String eventId) async {
    if (!AppConfig.useSupabase) return;
    loadedMemoryEventIds.add(eventId);
    try {
      final rows = await PlatformServices.fetchEventMemoriesV14(eventId);
      final loaded = <EventMemoryItem>[];
      for (final row in rows) {
        final assetId = row['media_asset_id']?.toString();
        final mediaUrl = assetId == null || assetId.isEmpty
            ? null
            : await MediaService.resolveSignedUrl(assetId);
        loaded.add(EventMemoryItem(
          id: row['id']?.toString() ?? '',
          eventId: row['event_id']?.toString() ?? eventId,
          eventTitle: row['event_title']?.toString() ?? '',
          author: row['author']?.toString() ?? 'کاربر پاتوق',
          caption: row['caption']?.toString() ?? '',
          mediaType: _memoryType(row['memory_type']?.toString()),
          visibility: _memoryVisibility(row['visibility']?.toString()),
          retentionDays: (row['retention_days'] as num?)?.toInt() ?? 0,
          verifiedAttendance: row['verified_attendance'] == true,
          sharedToTimeline: row['shared_to_timeline'] == true,
          createdAtLabel: row['created_at']?.toString() ?? '',
          mediaAssetId: assetId,
          mediaUrl: mediaUrl,
          moderationStatus: row['moderation_status']?.toString() ?? 'visible',
        ));
      }
      memories.removeWhere((item) => item.eventId == eventId);
      memories.addAll(loaded);
      notifyListeners();
    } catch (error) {
      loadError = error.toString();
      notifyListeners();
    }
  }


  Future<void> refreshLoadedMemories() async {
    if (!AppConfig.useSupabase || loadedMemoryEventIds.isEmpty) return;
    final eventIds = loadedMemoryEventIds.toList(growable: false);
    for (final eventId in eventIds) {
      await loadMemoriesForEvent(eventId);
    }
  }

  void clearAccountData() {
    loading = false;
    loadError = null;
    loadedMemoryEventIds.clear();
    memories.clear();
    capsules.clear();
    privateEvents.clear();
    invitations.clear();
    circles.clear();
    conferences.clear();
    notifyListeners();
  }

  static InvitationStatus _invitationStatus(String? value) {
    switch (value) {
      case 'accepted': return InvitationStatus.accepted;
      case 'declined': return InvitationStatus.declined;
      case 'maybe': return InvitationStatus.maybe;
      default: return InvitationStatus.invited;
    }
  }

  static MemoryMediaType _memoryType(String? value) {
    switch (value) {
      case 'image': return MemoryMediaType.photo;
      case 'video': return MemoryMediaType.video;
      case 'audio': return MemoryMediaType.audio;
      case 'guestbook': return MemoryMediaType.guestbook;
      default: return MemoryMediaType.text;
    }
  }

  static MemoryVisibility _memoryVisibility(String? value) {
    switch (value) {
      case 'private': return MemoryVisibility.privateOnly;
      case 'circle': return MemoryVisibility.circle;
      case 'public_timeline': return MemoryVisibility.publicTimeline;
      default: return MemoryVisibility.eventMembers;
    }
  }

  List<EventMemoryItem> memoriesForEvent(String eventId) {
    return memories.where((item) => item.eventId == eventId).toList();
  }

  Future<void> addMemory({
    required String eventId,
    required String eventTitle,
    required String author,
    required String caption,
    required MemoryMediaType mediaType,
    required MemoryVisibility visibility,
    required int retentionDays,
    required bool sharedToTimeline,
    String? mediaAssetId,
    String? circleId,
  }) async {
    if (AppConfig.useSupabase) {
      if (sharedToTimeline || visibility == MemoryVisibility.publicTimeline) {
        throw StateError('انتشار عمومی خاطره تا تکمیل مسیر بررسی محتوا فعال نیست.');
      }
      final memoryTypeKey = switch (mediaType) {
        MemoryMediaType.photo => 'image',
        MemoryMediaType.video => 'video',
        MemoryMediaType.text => 'text',
        MemoryMediaType.audio => 'audio',
        MemoryMediaType.guestbook => 'guestbook',
      };
      final visibilityKey = sharedToTimeline
          ? 'public_timeline'
          : switch (visibility) {
              MemoryVisibility.privateOnly => 'private',
              MemoryVisibility.eventMembers => 'event_members',
              MemoryVisibility.circle => 'circle',
              MemoryVisibility.publicTimeline => 'public_timeline',
            };
      await PlatformServices.createEventMemoryV14(
        eventId: eventId,
        memoryType: memoryTypeKey,
        body: caption,
        mediaAssetId: mediaAssetId,
        visibility: visibilityKey,
        retentionDays: retentionDays,
        keepPersonalCopy: true,
        sharedToTimeline: sharedToTimeline || visibility == MemoryVisibility.publicTimeline,
        circleId: circleId,
      );
      await loadRemoteData();
      await loadMemoriesForEvent(eventId);
      return;
    }
    memories.insert(
      0,
      EventMemoryItem(
        id: 'memory-${DateTime.now().microsecondsSinceEpoch}',
        eventId: eventId,
        eventTitle: eventTitle,
        author: author,
        caption: caption,
        mediaType: mediaType,
        visibility: visibility,
        retentionDays: retentionDays,
        verifiedAttendance: true,
        sharedToTimeline: sharedToTimeline,
        createdAtLabel: 'همین الان',
      ),
    );
    notifyListeners();
  }

  Future<void> createPrivateEvent({
    required String title,
    required String eventType,
    required String dateLabel,
    required String locationLabel,
    bool allowPlusOne = false,
    int plusOneLimit = 0,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.createPrivateEventV14(
        title: title,
        eventType: eventType,
        dateLabel: dateLabel,
        locationLabel: locationLabel,
        allowPlusOne: allowPlusOne,
        plusOneLimit: plusOneLimit,
      );
      await loadRemoteData();
      return;
    }
    privateEvents.insert(
      0,
      PrivateEventPlan(
        id: 'private-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        eventType: eventType,
        dateLabel: dateLabel,
        locationLabel: locationLabel,
        privacyMode: 'دعوتی',
        hostCoversHostingCost: true,
        invitedCount: 0,
        acceptedCount: 0,
      ),
    );
    notifyListeners();
  }

  Future<String?> inviteGuest({
    required String eventId,
    required String eventTitle,
    required String invitee,
    required String deliveryChannel,
    int plusOneLimit = 0,
  }) async {
    if (AppConfig.useSupabase) {
      if (deliveryChannel != 'شماره موبایل') {
        throw StateError('در نسخه متصل فعلاً دعوت با شماره موبایل پشتیبانی می‌شود.');
      }
      final invitation = await PlatformServices.invitePrivateEventGuestV14(
        eventId: eventId,
        phone: invitee,
        plusOneLimit: plusOneLimit,
      );
      await loadRemoteData();
      if (invitation['status'] == 'already_invited') {
        throw StateError('این مهمان قبلاً دعوت فعال دارد.');
      }
      return invitation['invitation_token']?.toString();
    }
    invitations.insert(
      0,
      EventInvitation(
        id: 'invite-${DateTime.now().microsecondsSinceEpoch}',
        eventId: eventId,
        eventTitle: eventTitle,
        invitee: invitee,
        deliveryChannel: deliveryChannel,
        status: InvitationStatus.invited,
        plusOneLimit: plusOneLimit,
      ),
    );
    notifyListeners();
    return null;
  }

  Future<int> inviteCircleGuests({
    required String eventId,
    required String circleId,
    int plusOneLimit = 0,
  }) async {
    if (!AppConfig.useSupabase) return 0;
    final count = await PlatformServices.invitePrivateEventCircleV14(
      eventId: eventId,
      circleId: circleId,
      plusOneLimit: plusOneLimit,
    );
    await loadRemoteData();
    return count;
  }

  Future<void> updateInvitationStatus(
    String invitationId,
    InvitationStatus status, {
    int plusOneCount = 0,
  }) async {
    if (AppConfig.useSupabase) {
      final matches = invitations.where((item) => item.id == invitationId);
      final item = matches.isEmpty ? null : matches.first;
      if (item == null || !item.isInvitee) {
        throw StateError('فقط دعوت‌شونده می‌تواند به این دعوت پاسخ دهد.');
      }
      final statusKey = switch (status) {
        InvitationStatus.accepted => 'accepted',
        InvitationStatus.declined => 'declined',
        InvitationStatus.maybe => 'maybe',
        InvitationStatus.invited => throw StateError('وضعیت دعوت معتبر نیست.'),
      };
      await PlatformServices.respondEventInvitationV14(
        invitationId: invitationId,
        status: statusKey,
        plusOneCount: plusOneCount,
      );
      await loadRemoteData();
      return;
    }
    final index = invitations.indexWhere((item) => item.id == invitationId);
    if (index == -1) return;
    invitations[index] = invitations[index].copyWith(status: status);
    notifyListeners();
  }
}

final V9State v9State = V9State();
