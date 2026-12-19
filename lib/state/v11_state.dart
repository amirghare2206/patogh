import 'package:flutter/foundation.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v11_models.dart';
import 'package:patogh/services/platform_services.dart';

class V11State extends ChangeNotifier {
  bool memorialsLoading = false;
  String? memorialsError;
  bool timeDataLoading = false;
  String? timeDataError;
  final List<Map<String, dynamic>> circles = <Map<String, dynamic>>[];

  static const List<int> _defaultReminderOffsets = <int>[
    43200, // 30 days
    10080, // 7 days
    4320,  // 3 days
    0,     // event day
  ];

  static String _occasionVisibilityKey(OccasionAudience audience) =>
      switch (audience) {
        OccasionAudience.private => 'private',
        OccasionAudience.family => 'family',
        OccasionAudience.closeFriends => 'close_friends',
        OccasionAudience.circle => 'circle',
        OccasionAudience.public => 'public',
      };

  static OccasionAudience _occasionAudienceFromKey(String? value) =>
      switch (value) {
        'family' => OccasionAudience.family,
        'close_friends' => OccasionAudience.closeFriends,
        'circle' => OccasionAudience.circle,
        'public' => OccasionAudience.public,
        _ => OccasionAudience.private,
      };

  static PatoghCalendarLayer _calendarLayerFromKey(String? value) =>
      switch (value) {
        'iran_official' || 'iranOfficial' => PatoghCalendarLayer.iranOfficial,
        'islamic' => PatoghCalendarLayer.islamic,
        'iranian_heritage' || 'iranianHeritage' => PatoghCalendarLayer.iranianHeritage,
        'global' => PatoghCalendarLayer.global,
        'sports' => PatoghCalendarLayer.sports,
        'seasonal' => PatoghCalendarLayer.seasonal,
        'personal' => PatoghCalendarLayer.personal,
        'circle' => PatoghCalendarLayer.circle,
        'organization' => PatoghCalendarLayer.organization,
        _ => PatoghCalendarLayer.global,
      };

  static String _reminderLabel(int minutes) {
    if (minutes == 0) return 'همان روز';
    if (minutes == 43200) return 'یک ماه قبل';
    if (minutes == 10080) return 'یک هفته قبل';
    if (minutes == 4320) return 'سه روز قبل';
    if (minutes == 1440) return 'یک روز قبل';
    return '$minutes دقیقه قبل';
  }

  Future<void> loadTimeData() async {
    if (!AppConfig.useSupabase) return;
    timeDataLoading = true;
    timeDataError = null;
    occasions.clear();
    personalOccasions.clear();
    opportunities.clear();
    moments.clear();
    reminderLogs.clear();
    notifyListeners();
    try {
      final calendarRows = await PlatformServices.fetchCalendarOccasionsV14();
      occasions.addAll(calendarRows.map((row) {
        final startsAt = row['starts_at']?.toString();
        final dateLabel = startsAt == null
            ? 'تاریخ تعیین نشده'
            : DateTime.tryParse(startsAt)?.toLocal().toString().substring(0, 10)
                  ?? startsAt;
        final certainty = (row['certainty'] as num?)?.toDouble() ?? 1;
        return CalendarOccasion(
          id: row['id']?.toString() ?? '',
          title: row['title']?.toString() ?? '',
          dateLabel: dateLabel,
          calendarSystem: row['calendar_system']?.toString() ?? 'میلادی',
          layer: _calendarLayerFromKey(row['layer']?.toString()),
          regionLabel: row['region_scope']?.toString() ?? 'عمومی',
          sourceLabel: row['source_title']?.toString() ??
              row['provider_name']?.toString() ?? 'منبع ثبت‌شده پاتوق',
          sourceVersion: row['source_version']?.toString() ?? 'ثبت‌شده در سرور',
          certaintyLabel: certainty >= 0.9
              ? 'اطمینان بالا'
              : certainty >= 0.6
                  ? 'نیازمند بازبینی'
                  : 'اطمینان پایین',
          description: row['description']?.toString() ?? '',
          eventGenerationEnabled: row['event_generation_enabled'] == true,
        );
      }));
      final personalRows = await PlatformServices.fetchPersonalOccasionsV14();
      personalOccasions.addAll(personalRows.map((row) {
        final offsets = (row['reminder_offsets'] as List? ?? const [])
            .whereType<num>()
            .map((value) => value.toInt())
            .toList();
        return PersonalOccasion(
          id: row['id']?.toString() ?? '',
          title: row['title']?.toString() ?? '',
          dateLabel: row['event_date']?.toString() ?? '',
          occasionType: row['occasion_type']?.toString() ?? '',
          audience: _occasionAudienceFromKey(row['visibility']?.toString()),
          reminderLabels: offsets.map(_reminderLabel).toList(),
          repeatsYearly: row['repeats_yearly'] == true,
          suggestEvents: row['suggest_events'] == true,
          notifyAudience: row['notify_audience'] == true,
        );
      }));
      final reminderRows = await PlatformServices.fetchOccasionRemindersV14();
      reminderLogs.addAll(reminderRows.map((row) {
        final offset = (row['offset_minutes'] as num?)?.toInt() ?? 0;
        return OccasionReminderLog(
          id: row['id']?.toString() ?? '',
          title: row['title']?.toString() ?? 'مناسبت',
          deliveryLabel: _reminderLabel(offset),
          audienceLabel: row['audience_type']?.toString() == 'owner'
              ? 'فقط صاحب مناسبت'
              : row['audience_type']?.toString() ?? 'صاحب مناسبت',
          scheduledLabel: row['scheduled_for']?.toString() ?? '',
        );
      }));
      final opportunityRows = await PlatformServices.fetchEventOpportunitiesV14();
      opportunities.addAll(opportunityRows.map((row) => EventOpportunity(
        id: row['id']?.toString() ?? '',
        title: row['title']?.toString() ?? '',
        reason: row['reason']?.toString() ?? '',
        locationLabel: [
          row['province_id']?.toString(),
          row['city_id']?.toString(),
        ].where((value) => value != null && value.isNotEmpty).join(' / '),
        demandCount: (row['demand_count'] as num?)?.toInt() ?? 0,
        matchingHosts: (row['matching_host_count'] as num?)?.toInt() ?? 0,
        opportunityScore: (row['opportunity_score'] as num?)?.toInt() ?? 0,
        suggestedTemplate: row['suggested_template']?.toString() ?? '',
      )));
      circles
        ..clear()
        ..addAll(await PlatformServices.fetchMyCirclesV14());
      final momentRows = await PlatformServices.fetchSportsSeasonalEventsV14();
      moments
        ..clear()
        ..addAll(momentRows.map((row) {
          final startsAt = row['starts_at']?.toString();
          final dateLabel = startsAt == null
              ? 'تاریخ تعیین نشده'
              : (DateTime.tryParse(startsAt)?.toLocal().toString().substring(0, 10) ?? startsAt);
          final geography = row['geography'];
          final geographyLabel = geography is Map
              ? [
                  geography['city']?.toString(),
                  geography['province']?.toString(),
                  geography['country']?.toString(),
                ].where((value) => value != null && value.isNotEmpty).join(' • ')
              : '';
          final metadata = row['metadata'];
          final metadataMap = metadata is Map ? metadata : const <String, dynamic>{};
          final participants = row['participants'];
          final hostTypes = participants is List
              ? participants.map((value) => value.toString()).toList()
              : <String>[];
          return SeasonalSportsMoment(
            id: row['id']?.toString() ?? '',
            title: row['title']?.toString() ?? '',
            dateLabel: dateLabel,
            category: row['event_type']?.toString() ?? 'other',
            scopeLabel: geographyLabel.isEmpty ? 'دامنه ثبت نشده' : geographyLabel,
            statusLabel: row['status']?.toString() ?? 'scheduled',
            suggestedHostTypes: hostTypes,
            eventTemplateTitle: metadataMap['event_template_title']?.toString() ?? 'بدون قالب پیشنهادی',
          );
        }));
    } catch (error) {
      timeDataError = error.toString();
      rethrow;
    } finally {
      timeDataLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadMemorials() async {
    if (!AppConfig.useSupabase) return;
    memorialsLoading = true;
    memorialsError = null;
    memorials.clear();
    memorialMessages.clear();
    notifyListeners();
    try {
      final rows = await PlatformServices.fetchMemorialsV14();
      memorials
        ..clear()
        ..addAll(rows.map((row) {
          final visibilityKey = row['visibility']?.toString() ?? 'family_only';
          final statusKey = row['status']?.toString() ?? 'pending';
          return MemorialProfile(
            id: row['id'].toString(),
            personName: row['person_name']?.toString() ?? '',
            lifeLabel: row['life_label']?.toString() ?? '',
            relationLabel: row['relation_label']?.toString() ?? '',
            anniversaryLabel: row['anniversary_label']?.toString() ?? '',
            visibility: switch (visibilityKey) {
              'invited' => MemorialVisibility.invited,
              'public' => MemorialVisibility.public,
              _ => MemorialVisibility.familyOnly,
            },
            status: switch (statusKey) {
              'verified' => MemorialStatus.verified,
              'archived' => MemorialStatus.archived,
              'rejected' => MemorialStatus.rejected,
              _ => MemorialStatus.pending,
            },
            memoryCount: (row['memory_count'] as num?)?.toInt() ?? 0,
            condolenceCount: (row['message_count'] as num?)?.toInt() ?? 0,
          );
        }));
      memorialMessages.clear();
      for (final memorial in memorials) {
        final messages = await PlatformServices.fetchMemorialMessagesV14(
          memorial.id,
        );
        memorialMessages.addAll(messages.map((row) => MemorialMessage(
              id: row['id'].toString(),
              memorialId: memorial.id,
              authorLabel: row['author_label']?.toString() ?? 'کاربر پاتوق',
              text: row['message']?.toString() ?? '',
              createdAtLabel: row['created_at']?.toString() ?? '',
            )));
      }
    } catch (error) {
      memorialsError = error.toString();
      rethrow;
    } finally {
      memorialsLoading = false;
      notifyListeners();
    }
  }

  void clearAccountData() {
    memorialsLoading = false;
    memorialsError = null;
    timeDataLoading = false;
    timeDataError = null;
    circles.clear();
    occasions.clear();
    personalOccasions.clear();
    opportunities.clear();
    moments.clear();
    memorials.clear();
    memorialMessages.clear();
    reminderLogs.clear();
    notifyListeners();
  }

  final Set<PatoghCalendarLayer> enabledLayers = {
    PatoghCalendarLayer.iranOfficial,
    PatoghCalendarLayer.islamic,
    PatoghCalendarLayer.iranianHeritage,
    PatoghCalendarLayer.global,
    PatoghCalendarLayer.sports,
    PatoghCalendarLayer.seasonal,
    PatoghCalendarLayer.personal,
    PatoghCalendarLayer.circle,
  };

  final List<CalendarOccasion> occasions = <CalendarOccasion>[
    CalendarOccasion(
      id: 'occasion-nowruz',
      title: 'نوروز',
      dateLabel: 'فروردین',
      calendarSystem: 'هجری شمسی',
      layer: PatoghCalendarLayer.iranOfficial,
      regionLabel: 'ایران',
      sourceLabel: 'تقویم مرکزی پاتوق',
      sourceVersion: 'نمونه دمو',
      certaintyLabel: 'پایدار',
      description: 'فرصت برای دورهمی خانوادگی، سفر، بوم‌گردی و جشن‌های محلی.',
    ),
    CalendarOccasion(
      id: 'occasion-yalda',
      title: 'شب یلدا',
      dateLabel: 'پایان آذر',
      calendarSystem: 'هجری شمسی',
      layer: PatoghCalendarLayer.iranianHeritage,
      regionLabel: 'ایران و جامعه ایرانی',
      sourceLabel: 'تقویم فرهنگی پاتوق',
      sourceVersion: 'نمونه دمو',
      certaintyLabel: 'پایدار',
      description:
          'پیشنهاد رویدادهای قصه، موسیقی، شاهنامه، کافه و جمع خانوادگی.',
    ),
    CalendarOccasion(
      id: 'occasion-ramadan',
      title: 'ماه رمضان و افطارهای جمعی',
      dateLabel: 'براساس تقویم قمری',
      calendarSystem: 'هجری قمری',
      layer: PatoghCalendarLayer.islamic,
      regionLabel: 'ایران و جهان اسلام',
      sourceLabel: 'منبع تقویم مذهبی',
      sourceVersion: 'قابل به‌روزرسانی',
      certaintyLabel: 'نیازمند همگام‌سازی سالانه',
      description:
          'فرصت برای افطاری، امور خیریه، گل‌ریزون و رویدادهای اجتماعی.',
    ),
    CalendarOccasion(
      id: 'occasion-child-day',
      title: 'روز جهانی کودک',
      dateLabel: 'تاریخ از منبع جهانی دریافت می‌شود',
      calendarSystem: 'میلادی',
      layer: PatoghCalendarLayer.global,
      regionLabel: 'جهانی',
      sourceLabel: 'منبع جهانی مناسبت‌ها',
      sourceVersion: 'قابل همگام‌سازی',
      certaintyLabel: 'منبع‌محور',
      description: 'پیشنهاد برنامه برای خانه بازی، شهربازی، مهدکودک و خانواده.',
    ),
  ];

  final List<PersonalOccasion> personalOccasions = [
    const PersonalOccasion(
      id: 'personal-1',
      title: 'تولد مادر',
      dateLabel: '۱۴ آذر',
      occasionType: 'تولد',
      audience: OccasionAudience.family,
      reminderLabels: ['یک ماه قبل', 'یک هفته قبل', 'سه روز قبل'],
      repeatsYearly: true,
      suggestEvents: true,
      notifyAudience: false,
    ),
    const PersonalOccasion(
      id: 'personal-2',
      title: 'سالگرد ازدواج',
      dateLabel: '۲۸ خرداد',
      occasionType: 'سالگرد',
      audience: OccasionAudience.private,
      reminderLabels: ['دو هفته قبل', 'سه روز قبل'],
      repeatsYearly: true,
      suggestEvents: true,
    ),
  ];

  final List<SeasonalSportsMoment> moments = <SeasonalSportsMoment>[
    SeasonalSportsMoment(
      id: 'sports-1',
      title: 'مسابقه فوتبال مهم',
      dateLabel: 'زمان از فید ورزشی به‌روزرسانی می‌شود',
      category: 'فوتبال',
      scopeLabel: 'ملی / بین‌المللی',
      statusLabel: 'فرصت تولید رویداد',
      suggestedHostTypes: ['کافه', 'رستوران', 'هتل', 'سالن', 'کلوپ'],
      eventTemplateTitle: 'تماشای گروهی فوتبال',
    ),
    SeasonalSportsMoment(
      id: 'seasonal-1',
      title: 'فصل طبیعت‌گردی و سفر کوتاه',
      dateLabel: 'براساس فصل و شرایط مقصد',
      category: 'گردشگری',
      scopeLabel: 'محلی / منطقه‌ای',
      statusLabel: 'فرصت فصلی',
      suggestedHostTypes: ['بوم‌گردی', 'هتل', 'مزرعه گردشگری', 'کمپ'],
      eventTemplateTitle: 'پاتوق سفر یک‌روزه',
    ),
    SeasonalSportsMoment(
      id: 'sports-olympic',
      title: 'رویدادهای المپیکی و مسابقات بزرگ',
      dateLabel: 'طبق تقویم رسمی مسابقات',
      category: 'چندرشته‌ای',
      scopeLabel: 'جهانی',
      statusLabel: 'منبع خارجی پویا',
      suggestedHostTypes: ['کافه', 'هتل', 'باشگاه ورزشی', 'مرکز فرهنگی'],
      eventTemplateTitle: 'تماشای جمعی مسابقات',
    ),
  ];

  final List<EventOpportunity> opportunities = <EventOpportunity>[
    EventOpportunity(
      id: 'opp-1',
      title: 'شب تماشای فوتبال در کافه',
      reason: 'رویداد ورزشی نزدیک + تقاضای بالا + ظرفیت میزبان',
      locationLabel: 'مشهد',
      demandCount: 184,
      matchingHosts: 12,
      opportunityScore: 94,
      suggestedTemplate: 'تماشای گروهی فوتبال',
    ),
    EventOpportunity(
      id: 'opp-2',
      title: 'کارگاه کودک و خانواده',
      reason: 'مناسبت کودک + کاربران والد + خانه‌های بازی فعال',
      locationLabel: 'مشهد',
      demandCount: 76,
      matchingHosts: 8,
      opportunityScore: 88,
      suggestedTemplate: 'کارگاه خلاق کودک',
    ),
    EventOpportunity(
      id: 'opp-3',
      title: 'دورهمی یلدایی محلی',
      reason: 'مناسبت فرهنگی + تقاضای محلی + ظرفیت خالی میزبان‌ها',
      locationLabel: 'محلی',
      demandCount: 129,
      matchingHosts: 17,
      opportunityScore: 91,
      suggestedTemplate: 'شب یلدا',
    ),
  ];

  final List<MemorialProfile> memorials = [
    const MemorialProfile(
      id: 'memorial-1',
      personName: 'یادبود خانوادگی نمونه',
      lifeLabel: 'صفحه نمونه برای نمایش ساختار مموریال',
      relationLabel: 'ایجادکننده: عضو خانواده',
      anniversaryLabel: 'یادآوری سالانه فعال',
      visibility: MemorialVisibility.invited,
      status: MemorialStatus.verified,
      memoryCount: 14,
      condolenceCount: 23,
    ),
  ];

  final List<MemorialMessage> memorialMessages = [
    const MemorialMessage(
      id: 'mem-msg-1',
      memorialId: 'memorial-1',
      authorLabel: 'یکی از اعضای خانواده',
      text: 'یاد و خاطره‌اش همیشه برای ما عزیز خواهد ماند.',
      createdAtLabel: 'نمونه پیام یادبود',
    ),
  ];

  final List<OccasionReminderLog> reminderLogs = [];

  void toggleLayer(PatoghCalendarLayer layer) {
    if (enabledLayers.contains(layer)) {
      enabledLayers.remove(layer);
    } else {
      enabledLayers.add(layer);
    }
    notifyListeners();
  }

  Future<void> addPersonalOccasion({
    required String title,
    required String dateLabel,
    required String occasionType,
    required OccasionAudience audience,
    required List<String> reminderLabels,
    required bool suggestEvents,
    required bool notifyAudience,
    String? circleId,
  }) async {
    final eventDate = DateTime.tryParse(dateLabel);
    if (eventDate == null) {
      throw ArgumentError('تاریخ را با قالب سال-ماه-روز وارد کن.');
    }
    if (AppConfig.useSupabase) {
      if (audience != OccasionAudience.private &&
          audience != OccasionAudience.circle) {
        throw StateError('در محیط متصل فقط مناسبت خصوصی یا حلقه انتخابی پشتیبانی می‌شود.');
      }
      if (audience == OccasionAudience.circle && (circleId == null || circleId.isEmpty)) {
        throw StateError('برای اشتراک مناسبت، یک حلقه انتخاب کن.');
      }
      await PlatformServices.createPersonalOccasionV14(
        title: title,
        occasionType: occasionType,
        eventDate: eventDate,
        visibility: _occasionVisibilityKey(audience),
        repeatsYearly: true,
        suggestEvents: suggestEvents,
        notifyAudience: notifyAudience,
        reminderOffsets: _defaultReminderOffsets,
        circleId: circleId,
      );
      await loadTimeData();
      return;
    }
    personalOccasions.insert(
      0,
      PersonalOccasion(
        id: 'personal-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        dateLabel: dateLabel,
        occasionType: occasionType,
        audience: audience,
        reminderLabels: reminderLabels,
        repeatsYearly: true,
        suggestEvents: suggestEvents,
        notifyAudience: notifyAudience,
      ),
    );
    notifyListeners();
  }

  Future<void> scheduleReminder(PersonalOccasion occasion) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.schedulePersonalOccasionRemindersV14(
        occasionId: occasion.id,
        reminderOffsets: _defaultReminderOffsets,
      );
      await loadTimeData();
      return;
    }
    reminderLogs.insert(
      0,
      OccasionReminderLog(
        id: 'reminder-${DateTime.now().microsecondsSinceEpoch}',
        title: occasion.title,
        deliveryLabel: occasion.reminderLabels.join('، '),
        audienceLabel: occasion.notifyAudience
            ? occasion.audience.label
            : 'فقط صاحب مناسبت',
        scheduledLabel: occasion.dateLabel,
      ),
    );
    notifyListeners();
  }

  Future<void> setCircleOccasionNotificationPreference({
    required String circleId,
    required bool enabled,
  }) async {
    if (!AppConfig.useSupabase) return;
    await PlatformServices.setCircleOccasionNotificationPreferenceV14(
      circleId: circleId,
      enabled: enabled,
    );
    notifyListeners();
  }

  Future<void> createMemorial({
    required String personName,
    required String lifeLabel,
    required String relationLabel,
    required String anniversaryLabel,
    required MemorialVisibility visibility,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.createMemorialV14(
        personName: personName,
        lifeLabel: lifeLabel,
        relationLabel: relationLabel,
        anniversaryLabel: anniversaryLabel,
        visibility: switch (visibility) {
          MemorialVisibility.familyOnly => 'family_only',
          MemorialVisibility.invited => 'invited',
          MemorialVisibility.public => 'public',
        },
      );
      await loadMemorials();
      return;
    }
    memorials.insert(
      0,
      MemorialProfile(
        id: 'memorial-${DateTime.now().microsecondsSinceEpoch}',
        personName: personName,
        lifeLabel: lifeLabel,
        relationLabel: relationLabel,
        anniversaryLabel: anniversaryLabel,
        visibility: visibility,
        status: MemorialStatus.pending,
      ),
    );
    notifyListeners();
  }

  Future<void> approveMemorial(String id) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.reviewMemorialV14(
        memorialId: id,
        decision: 'verified',
      );
      await loadMemorials();
      return;
    }
    final index = memorials.indexWhere((item) => item.id == id);
    if (index == -1) return;
    memorials[index] = memorials[index].copyWith(
      status: MemorialStatus.verified,
    );
    notifyListeners();
  }

  Future<void> addMemorialMessage({
    required String memorialId,
    required String authorLabel,
    required String text,
  }) async {
    if (text.trim().isEmpty) return;
    if (AppConfig.useSupabase) {
      await PlatformServices.addMemorialMessageV14(
        memorialId: memorialId,
        text: text,
      );
      await loadMemorials();
      return;
    }
    memorialMessages.insert(
      0,
      MemorialMessage(
        id: 'mem-msg-${DateTime.now().microsecondsSinceEpoch}',
        memorialId: memorialId,
        authorLabel: authorLabel,
        text: text.trim(),
        createdAtLabel: 'همین الان',
      ),
    );

    final index = memorials.indexWhere((item) => item.id == memorialId);
    if (index != -1) {
      memorials[index] = memorials[index].copyWith(
        memoryCount: memorials[index].memoryCount + 1,
      );
    }
    notifyListeners();
  }
}

final V11State v11State = V11State();
