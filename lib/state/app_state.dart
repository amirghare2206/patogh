import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/data/mock_data.dart' as mock;
import 'package:patogh/models/chat_message.dart';
import 'package:patogh/models/community.dart';
import 'package:patogh/models/ecosystem_models.dart';
import 'package:patogh/models/media_attachment.dart';
import 'package:patogh/models/patogh_category.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/models/role_request.dart';
import 'package:patogh/models/story_item.dart';
import 'package:patogh/models/timeline_comment.dart';
import 'package:patogh/models/timeline_post.dart';
import 'package:patogh/models/user_profile.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/models/v8_models.dart';
import 'package:patogh/services/media_service.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/v9_state.dart';
import 'package:patogh/state/v10_state.dart';
import 'package:patogh/state/v11_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

String? _bannerAssetPathV27(dynamic raw) {
  final value = raw?.toString().trim() ?? '';
  return value.startsWith('asset://') ? value.substring(8) : null;
}

String? _bannerRemoteUrlV27(dynamic raw) {
  final value = raw?.toString().trim() ?? '';
  if (value.isEmpty || value.startsWith('asset://')) return null;
  return value;
}

class AppState extends ChangeNotifier {
  static const Map<String, String> _moduleRefreshDomains = {
    'event_feed': 'patogh_events',
    'event_engagement': 'event_engagement',
    'event_requests': 'event_requests',
    'event_operations': 'event_operations',
    'circles': 'circle_members',
    'memorials': 'memorials_v14',
    'calendar': 'calendar_sources',
    'memories': 'event_memories',
    'private_events': 'event_invitations',
    'clubs': 'membership_clubs',
    'conferences': 'conference_registrations',
    'enterprise': 'organizations',
    'sponsorship': 'event_sponsorships',
    'surprises': 'surprise_plans',
    'golrizon': 'golrizon_campaigns',
    'discovery': 'venue_profiles',
    'roles': 'user_roles',
    'role_reviews': 'role_reviews_v16',
  };
  SharedPreferences? _prefs;
  StreamSubscription<List<ChatMessage>>? _chatSubscription;
  Timer? _sharedRefreshDebounce;
  Timer? _professionalRoleRefreshDebounce;
  Completer<void>? _professionalRoleRefreshCompleter;
  bool _sharedRefreshRunning = false;
  final Set<String> _pendingRealtimeTables = <String>{};
  Completer<void>? _sharedRefreshCompleter;
  final Set<String> lastRealtimeTables = <String>{};

  bool loggedIn = false;
  String phone = '';
  UserProfile? profile;

  final List<PatoghEvent> events = <PatoghEvent>[];
  final List<PatoghCategory> categories = <PatoghCategory>[];

  final Set<String> reservedIds = <String>{};
  final Set<String> waitlistIds = <String>{};
  final Set<String> favoriteIds = <String>{};
  final Set<String> paidIds = <String>{};

  final Map<String, List<ChatMessage>> chats = <String, List<ChatMessage>>{};

  final List<TimelinePost> timelinePosts = <TimelinePost>[
    const TimelinePost(
      id: 'post-1',
      author: 'سارا',
      roleLabel: 'شرکت‌کننده',
      eventTitle: 'قرار صبحانه پاتوق',
      text: 'جمع خیلی صمیمی بود و تعداد کم نفرات باعث شد واقعاً فرصت گفت‌وگو داشته باشیم.',
      createdAt: 'امروز، ۱۰:۴۵',
      likes: 18,
    ),
    const TimelinePost(
      id: 'post-2',
      author: 'آرمان',
      roleLabel: 'شرکت‌کننده',
      eventTitle: 'شب بازی پاتوق',
      text: 'بازی‌ها کمک کرد یخ جمع خیلی سریع باز بشه. برای بار اول تجربه خوبی بود.',
      createdAt: 'دیروز، ۲۱:۱۰',
      likes: 31,
    ),
  ];

  final Map<String, List<TimelineComment>> timelineComments =
      <String, List<TimelineComment>>{};
  final Set<String> _timelineActionBusy = <String>{};
  final Set<String> _timelineCommentsLoading = <String>{};
  final Set<String> _demoSharedPostIds = <String>{};

  bool timelineLoading = false;
  String? timelineError;

  bool isTimelineActionBusy(String postId) =>
      _timelineActionBusy.contains(postId);

  bool areTimelineCommentsLoading(String postId) =>
      _timelineCommentsLoading.contains(postId);

  List<TimelineComment> commentsForPost(String postId) =>
      List<TimelineComment>.unmodifiable(
        timelineComments[postId] ?? const <TimelineComment>[],
      );

  final List<StoryItem> stories = <StoryItem>[
    const StoryItem(
      id: 'story-1',
      owner: 'کافه روشن',
      ownerRole: UserRole.venue,
      title: 'پاتوق امشب',
      subtitle: 'آماده پذیرایی از یک جمع ۸ نفره',
      createdAt: '۱ ساعت پیش',
    ),
    const StoryItem(
      id: 'story-2',
      owner: 'آژانس دورهمی نو',
      ownerRole: UserRole.organizer,
      title: 'رویداد جدید',
      subtitle: 'پاتوق سفر آخر هفته منتشر شد',
      createdAt: '۳ ساعت پیش',
    ),
  ];

  final List<Community> communities = <Community>[
    const Community(
      id: 'community-1',
      title: 'کتاب‌خوان‌های مشهد',
      description: 'گروه آزاد برای معرفی کتاب و هماهنگی پاتوق‌های فکری',
      type: CommunityType.group,
      owner: 'کاربران پاتوق',
      members: 128,
    ),
    const Community(
      id: 'community-2',
      title: 'اعلان رویدادهای مشهد',
      description: 'کانال معرفی رویدادهای جدید و ظرفیت‌های آزادشده',
      type: CommunityType.channel,
      owner: 'پاتوق',
      members: 842,
    ),
  ];

  final List<VenueType> venueTypes = <VenueType>[
    const VenueType(
      id: 'cafe',
      title: 'کافه',
      group: 'خوراک و پذیرایی',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'restaurant',
      title: 'رستوران',
      group: 'خوراک و پذیرایی',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'foodcourt',
      title: 'فودکورت',
      group: 'خوراک و پذیرایی',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'hotel',
      title: 'هتل / هتل‌آپارتمان',
      group: 'اقامت و پذیرایی',
      familyFriendly: true,
    ),
    const VenueType(id: 'hostel', title: 'هاستل / مهمان‌پذیر', group: 'اقامت'),
    const VenueType(
      id: 'ecolodge',
      title: 'بوم‌گردی',
      group: 'گردشگری',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'garden',
      title: 'باغ / باغ‌رستوران',
      group: 'تفریح و پذیرایی',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'amusement',
      title: 'شهربازی',
      group: 'تفریح و سرگرمی',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'waterpark',
      title: 'پارک آبی',
      group: 'تفریح و سرگرمی',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'playhouse',
      title: 'خانه بازی کودک',
      group: 'کودک',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'kindergarten',
      title: 'مهدکودک',
      group: 'کودک و آموزش',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'gameclub',
      title: 'کلوپ بازی / گیم‌کلاب',
      group: 'تفریح و سرگرمی',
    ),
    const VenueType(id: 'escape', title: 'اتاق فرار', group: 'تفریح و سرگرمی'),
    const VenueType(
      id: 'bowling',
      title: 'بولینگ',
      group: 'ورزش و تفریح',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'cinema',
      title: 'سینما / سالن نمایش',
      group: 'فرهنگی',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'gallery',
      title: 'نگارخانه / گالری',
      group: 'فرهنگی و هنری',
    ),
    const VenueType(
      id: 'bookstore',
      title: 'کتاب‌فروشی / کتابخانه',
      group: 'فرهنگی',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'historic',
      title: 'خانه تاریخی / موزه',
      group: 'میراث و گردشگری',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'mosque',
      title: 'مسجد / فضای مذهبی',
      group: 'مذهبی و اجتماعی',
      familyFriendly: true,
    ),
    const VenueType(
      id: 'charity',
      title: 'موسسه خیریه / اجتماعی',
      group: 'اجتماعی',
    ),
    const VenueType(
      id: 'sports',
      title: 'باشگاه / مجموعه ورزشی',
      group: 'ورزش',
    ),
    const VenueType(id: 'cowork', title: 'فضای کار اشتراکی', group: 'کسب‌وکار'),
    const VenueType(id: 'education', title: 'مرکز آموزشی', group: 'آموزش'),
    const VenueType(
      id: 'artworkshop',
      title: 'کارگاه هنری',
      group: 'هنر و خلاقیت',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'farm',
      title: 'مزرعه / مجموعه طبیعت‌گردی',
      group: 'طبیعت و گردشگری',
      familyFriendly: true,
      childFriendly: true,
    ),
    const VenueType(
      id: 'conference',
      title: 'مرکز همایش / سالن',
      group: 'رویداد و سازمانی',
    ),
    const VenueType(
      id: 'mall',
      title: 'مرکز تجاری / مجتمع',
      group: 'تجاری و تفریحی',
      familyFriendly: true,
    ),
  ];

  final List<DependentProfile> dependents = <DependentProfile>[
    const DependentProfile(
      id: 'child-1',
      name: 'نازنین',
      age: 7,
      relation: 'فرزند',
    ),
  ];

  final Map<String, EventAudiencePolicy> eventPolicies =
      <String, EventAudiencePolicy>{
        'dinner-01': const EventAudiencePolicy(
          eventId: 'dinner-01',
          geographicLevel: 'شهری',
          geographicLabel: 'مشهد',
          minAge: 23,
          maxAge: 38,
          genderPolicy: 'عمومی',
          attendanceMode: 'بزرگسال',
          noShowPenalty: 180000,
        ),
        'breakfast-01': const EventAudiencePolicy(
          eventId: 'breakfast-01',
          geographicLevel: 'محلی',
          geographicLabel: 'مشهد - سجاد',
          minAge: 18,
          maxAge: 35,
          genderPolicy: 'عمومی',
          attendanceMode: 'بزرگسال',
          sponsored: true,
          sponsorName: 'شرکت آینده روشن',
          noShowPenalty: 350000,
        ),
        'think-01': const EventAudiencePolicy(
          eventId: 'think-01',
          geographicLevel: 'شهری',
          geographicLabel: 'مشهد',
          minAge: 18,
          maxAge: 55,
          genderPolicy: 'عمومی',
          attendanceMode: 'بزرگسال',
          noShowPenalty: 150000,
        ),
        'women-talk-01': const EventAudiencePolicy(
          eventId: 'women-talk-01',
          geographicLevel: 'شهری',
          geographicLabel: 'مشهد',
          minAge: 20,
          maxAge: 45,
          genderPolicy: 'ویژه بانوان',
          attendanceMode: 'بزرگسال',
          noShowPenalty: 120000,
        ),
        'game-01': const EventAudiencePolicy(
          eventId: 'game-01',
          geographicLevel: 'منطقه‌ای',
          geographicLabel: 'خراسان رضوی',
          minAge: 16,
          maxAge: 40,
          genderPolicy: 'عمومی',
          attendanceMode: 'نوجوان و بزرگسال',
          noShowPenalty: 200000,
        ),
        'kids-01': const EventAudiencePolicy(
          eventId: 'kids-01',
          geographicLevel: 'محلی',
          geographicLabel: 'مشهد - خانواده و کودک',
          minAge: 5,
          maxAge: 9,
          genderPolicy: 'خانوادگی',
          attendanceMode: 'کودک با والد / تحویل امن',
          noShowPenalty: 120000,
        ),
        'work-01': const EventAudiencePolicy(
          eventId: 'work-01',
          geographicLevel: 'کشوری',
          geographicLabel: 'سراسر کشور',
          minAge: 20,
          maxAge: 50,
          genderPolicy: 'عمومی',
          attendanceMode: 'حرفه‌ای',
          sponsored: true,
          sponsorName: 'گروه صنعتی نمونه',
          noShowPenalty: 500000,
        ),
      };

  final List<ReputationProfile> reputations = <ReputationProfile>[
    const ReputationProfile(
      id: 'venue-roshan',
      title: 'کافه روشن',
      entityType: 'میزبان',
      overall: 4.8,
      verifiedReviews: 482,
      confidence: 96,
      claimMatch: 92,
      metrics: {
        'کیفیت محیط': 8.8,
        'برخورد میزبان': 9.3,
        'تطابق معرفی با واقعیت': 9.1,
        'کیفیت پذیرایی': 8.9,
      },
      claims: ['فضای آرام', 'مناسب جمع‌های کوچک', 'پذیرایی باکیفیت'],
      strengths: ['برخورد کارکنان', 'پاکیزگی', 'فضای مناسب گفت‌وگو'],
      improvements: ['سرعت سرویس در ساعات شلوغ'],
    ),
    const ReputationProfile(
      id: 'org-novin',
      title: 'آژانس تجربه نو',
      entityType: 'برگزارکننده',
      overall: 4.6,
      verifiedReviews: 217,
      confidence: 92,
      claimMatch: 88,
      metrics: {
        'نظم زمانی': 8.6,
        'پاسخگویی': 9.0,
        'تطابق برنامه با توضیحات': 8.8,
        'ارزش خرید': 8.4,
      },
      claims: ['برگزاری منظم', 'پشتیبانی قبل از رویداد'],
      strengths: ['پاسخگویی', 'کیفیت برنامه‌ریزی'],
      improvements: ['اطلاع‌رسانی زودتر درباره تغییرات'],
    ),
    const ReputationProfile(
      id: 'coord-demo',
      title: 'مریم رضایی',
      entityType: 'هماهنگ‌کننده',
      overall: 4.7,
      verifiedReviews: 96,
      confidence: 90,
      claimMatch: 93,
      metrics: {
        'مدیریت جمع': 9.2,
        'وقت‌شناسی': 9.0,
        'حل مشکل': 8.9,
        'ارتباط قبل از رویداد': 8.5,
      },
      claims: ['هماهنگی دقیق', 'مدیریت صمیمی و حرفه‌ای'],
      strengths: ['مدیریت جمع', 'حل مسئله'],
      improvements: ['اطلاع‌رسانی محل دقیق زودتر انجام شود'],
    ),
    const ReputationProfile(
      id: 'event-demo',
      title: 'شب بازی پاتوق',
      entityType: 'رویداد',
      overall: 4.9,
      verifiedReviews: 81,
      confidence: 91,
      claimMatch: 95,
      metrics: {
        'جذابیت برنامه': 9.4,
        'ارزش نسبت به هزینه': 9.0,
        'نظم اجرا': 8.8,
        'تمایل به شرکت مجدد': 9.5,
      },
      claims: ['رقابت دوستانه', 'جمع صمیمی'],
      strengths: ['بازی‌های جذاب', 'تعامل بالا'],
      improvements: ['شروع دقیق‌تر در ساعت اعلام‌شده'],
    ),
    const ReputationProfile(
      id: 'user-demo',
      title: 'کاربر پاتوق',
      entityType: 'شرکت‌کننده',
      overall: 4.7,
      verifiedReviews: 34,
      confidence: 84,
      claimMatch: 90,
      metrics: {
        'حضور موفق': 9.4,
        'وقت‌شناسی': 8.9,
        'تعامل محترمانه': 9.2,
        'همکاری با جمع': 8.8,
      },
      claims: ['خوش‌قول', 'علاقه‌مند به گفت‌وگو'],
      strengths: ['حضور منظم', 'تعامل مثبت'],
      improvements: ['لغو دیرهنگام: ۱ مورد'],
    ),
  ];

  final Map<String, int> eventPopularity = <String, int>{
    'dinner-01': 86,
    'breakfast-01': 91,
    'think-01': 84,
    'women-talk-01': 88,
    'game-01': 96,
    'kids-01': 93,
    'work-01': 89,
  };

  final List<EventCommentItem> eventComments = <EventCommentItem>[
    const EventCommentItem(
      id: 'comment-1',
      eventId: 'game-01',
      author: 'سارا',
      text: 'برای کسی که اولین بار میاد هم مناسبه؟',
      createdAt: '۲ ساعت پیش',
    ),
    const EventCommentItem(
      id: 'comment-2',
      eventId: 'kids-01',
      author: 'مریم',
      text: 'والد می‌تونه داخل مجموعه حضور داشته باشه؟',
      createdAt: 'امروز',
    ),
  ];

  final List<FeedbackEntry> feedbackEntries = <FeedbackEntry>[
    const FeedbackEntry(
      id: 'fb-1',
      eventId: 'breakfast-01',
      eventTitle: 'قرار صبحانه پاتوق',
      targetTitle: 'کافه روشن',
      targetType: 'میزبان',
      score: 4.8,
      comment: 'فضا دقیقاً شبیه معرفی بود و سرویس خوبی داشت.',
    ),
    const FeedbackEntry(
      id: 'fb-2',
      eventId: 'game-01',
      eventTitle: 'شب بازی پاتوق',
      targetTitle: 'خود رویداد',
      targetType: 'رویداد',
      score: 4.9,
      comment: 'جمع صمیمی و بازی‌ها جذاب بود.',
    ),
  ];

  final List<EventRequestItem> eventRequests = <EventRequestItem>[
    const EventRequestItem(
      id: 'er-1',
      title: 'پاتوق موسیقی سنتی',
      city: 'مشهد',
      category: 'فرهنگی',
      ageRange: '۱۸ تا ۴۰',
      supporters: 34,
      status: 'در حال بررسی',
    ),
  ];

  final List<MenuItemModel> venueMenu = <MenuItemModel>[
    const MenuItemModel(
      id: 'menu-1',
      title: 'قهوه + کیک',
      category: 'پکیج',
      price: 165000,
      description: 'یک نوشیدنی گرم و یک برش کیک روز',
    ),
    const MenuItemModel(
      id: 'menu-2',
      title: 'صبحانه ایرانی',
      category: 'صبحانه',
      price: 295000,
      description: 'املت، پنیر، گردو، چای و نان تازه',
    ),
    const MenuItemModel(
      id: 'menu-3',
      title: 'نوشیدنی سرد',
      category: 'نوشیدنی',
      price: 110000,
      description: 'انتخاب از منوی نوشیدنی سرد میزبان',
    ),
  ];

  final List<DiscountCampaign> discountCampaigns = <DiscountCampaign>[
    const DiscountCampaign(
      id: 'camp-1',
      title: 'اولین پاتوق',
      code: 'FIRST20',
      audience: 'کاربران جدید',
      percent: 20,
      maxDiscount: 150000,
      status: 'فعال',
    ),
    const DiscountCampaign(
      id: 'camp-2',
      title: 'دوستات رو بیار',
      code: 'GROUP15',
      audience: 'رزرو گروهی ۴ نفر به بالا',
      percent: 15,
      maxDiscount: 400000,
      status: 'فعال',
    ),
  ];

  final List<BannerItem> banners = <BannerItem>[
    const BannerItem(
      id: 'banner-discover',
      title: 'رویدادهای شهر همین‌جاست',
      subtitle: 'کافه‌گردی، سفر، بازی، دورهمی و تجربه‌های تازه',
      placement: 'home',
      audience: 'همه کاربران',
      actionLabel: 'مشاهده رویدادها',
      actionTarget: 'events',
      imageAsset: 'assets/banners/01_discover_events.jpg',
    ),
    const BannerItem(
      id: 'banner-invites',
      title: 'دعوت‌نامه و رویدادهای خصوصی',
      subtitle: 'تولد، عروسی، دورهمی خانوادگی، یادبود و همایش',
      placement: 'home',
      audience: 'همه کاربران',
      actionLabel: 'ساخت دعوت‌نامه',
      actionTarget: 'private_events',
      imageAsset: 'assets/banners/02_private_invites.jpg',
    ),
    const BannerItem(
      id: 'banner-memories',
      title: 'استوری و آلبوم خاطرات',
      subtitle: 'لحظه‌های رویداد را ثبت کن و با جمع خودت به اشتراک بگذار',
      placement: 'home',
      audience: 'همه کاربران',
      actionLabel: 'مشاهده خاطره‌ها',
      actionTarget: 'memories',
      imageAsset: 'assets/banners/03_memories.jpg',
    ),
    const BannerItem(
      id: 'banner-surprise',
      title: 'سورپرایز و گل‌ریزون',
      subtitle: 'برای شادی، حمایت و کار خیر کنار هم باشیم',
      placement: 'home',
      audience: 'همه کاربران',
      actionLabel: 'شروع',
      actionTarget: 'surprise',
      imageAsset: 'assets/banners/04_surprise_golrizon.jpg',
    ),
    const BannerItem(
      id: 'banner-calendar',
      title: 'تقویم هوشمند مناسبت‌ها',
      subtitle: 'ملی، مذهبی، جهانی، فصلی و شخصی؛ هر مناسبت یک فرصت تازه',
      placement: 'home',
      audience: 'همه کاربران',
      actionLabel: 'دیدن مناسبت‌ها',
      actionTarget: 'calendar',
      imageAsset: 'assets/banners/05_smart_calendar.jpg',
    ),
    const BannerItem(
      id: 'banner-timeline',
      title: 'تجربه‌ات را ثبت کن',
      subtitle: 'بازخورد تأییدشده به بهتر شدن رویدادها و میزبان‌ها کمک می‌کند',
      placement: 'timeline',
      audience: 'شرکت‌کنندگان',
      actionLabel: 'ثبت تجربه',
      actionTarget: 'events',
      imageAsset: 'assets/banners/03_memories.jpg',
    ),
  ];

  final List<OrganizationAccount> organizations = <OrganizationAccount>[
    const OrganizationAccount(
      id: 'org-1',
      name: 'شرکت نمونه',
      type: 'B2B / B2E',
      employees: 320,
      monthlyBudget: 250000000,
      usedBudget: 138000000,
    ),
  ];

  final List<CorporateRequestItem> corporateRequests = <CorporateRequestItem>[
    const CorporateRequestItem(
      id: 'corp-1',
      title: 'تیم‌سازی واحد محصول',
      city: 'مشهد',
      people: 80,
      budget: 120000000,
      catering: true,
      status: '۳ پیشنهاد دریافت شده',
    ),
  ];

  final List<SponsorshipPlan> sponsorships = <SponsorshipPlan>[
    const SponsorshipPlan(
      id: 'sp-1',
      sponsorName: 'شرکت آینده روشن',
      purpose: 'مسئولیت اجتماعی',
      eventTitle: 'صبحانه گفت‌وگوی نسل جوان',
      capacity: 30,
      invited: 42,
      registered: 26,
      unitCost: 700000,
      status: 'در حال تکمیل ظرفیت',
    ),
    const SponsorshipPlan(
      id: 'sp-2',
      sponsorName: 'خانواده نیک‌اندیش',
      purpose: 'یادبود و عام‌المنفعه',
      eventTitle: 'پاتوق کتاب و کودک',
      capacity: 20,
      invited: 25,
      registered: 20,
      unitCost: 450000,
      status: 'تکمیل ظرفیت - دعوت متوقف',
    ),
  ];

  final List<AttendanceRecord> attendanceHistory = <AttendanceRecord>[
    const AttendanceRecord(
      title: 'قرار صبحانه پاتوق',
      status: 'حضور موفق',
      impact: 3,
    ),
    const AttendanceRecord(title: 'شب بازی', status: 'حضور موفق', impact: 3),
    const AttendanceRecord(
      title: 'پاتوق فکری',
      status: 'لغو به‌موقع',
      impact: 0,
    ),
  ];

  int outstandingDebt = 0;
  int attendanceReputation = 94;

  final Set<UserRole> enabledRoles = <UserRole>{UserRole.participant};
  UserRole activeRole = UserRole.participant;

  String selectedProvince = 'خراسان رضوی';
  String selectedCity = 'مشهد';

  bool socialLinksLoading = false;
  String? socialLinksError;

  final List<SocialLinkItem> socialLinks = <SocialLinkItem>[
    const SocialLinkItem(
      id: 'social-1',
      platform: 'اینستاگرام',
      handleOrUrl: '@patogh_demo',
      visibility: SocialLinkVisibility.mutual,
    ),
    const SocialLinkItem(
      id: 'social-2',
      platform: 'ایتا',
      handleOrUrl: 'eitaa.com/patogh_demo',
      visibility: SocialLinkVisibility.circle,
    ),
  ];

  final List<CircleMember> circleMembers = <CircleMember>[
    const CircleMember(
      id: 'circle-1',
      name: 'سارا',
      relation: 'دوست نزدیک',
      accepted: true,
      notifyOnEventJoin: true,
    ),
    const CircleMember(
      id: 'circle-2',
      name: 'مهدی',
      relation: 'برادر',
      accepted: true,
      notifyOnEventJoin: false,
    ),
    const CircleMember(
      id: 'circle-3',
      name: 'ندا',
      relation: 'دوست',
      accepted: false,
    ),
  ];

  final List<FamiliarFace> familiarFaces = <FamiliarFace>[
    const FamiliarFace(
      name: 'هم‌پاتوقی آشنا ۱',
      sharedEvents: 3,
      mutualReconnect: true,
    ),
    const FamiliarFace(name: 'هم‌پاتوقی آشنا ۲', sharedEvents: 1),
  ];

  final List<EventTimeOption> eventTimeOptions = <EventTimeOption>[
    const EventTimeOption(
      id: 'time-1',
      label: 'پنجشنبه ۱۸:۰۰',
      yes: 34,
      maybe: 8,
    ),
    const EventTimeOption(
      id: 'time-2',
      label: 'پنجشنبه ۲۰:۰۰',
      yes: 51,
      maybe: 11,
    ),
    const EventTimeOption(id: 'time-3', label: 'جمعه ۱۷:۰۰', yes: 69, maybe: 9),
  ];

  final List<DynamicRegistrationQuestion> registrationQuestions =
      <DynamicRegistrationQuestion>[
        const DynamicRegistrationQuestion(
          id: 'q-1',
          label: 'قوانین حضور این رویداد را می‌پذیرم',
          type: 'رضایت‌نامه',
          required: true,
        ),
        const DynamicRegistrationQuestion(
          id: 'q-2',
          label: 'اگر محدودیت غذایی داری بنویس',
          type: 'متن',
        ),
        const DynamicRegistrationQuestion(
          id: 'q-3',
          label: 'شماره تماس اضطراری',
          type: 'شماره',
          required: true,
        ),
      ];

  final List<MembershipClub> membershipClubs = <MembershipClub>[
    const MembershipClub(
      id: 'club-1',
      title: 'باشگاه کتاب مشهد',
      subtitle: 'اولویت رزرو پاتوق‌های فکری و کانال اختصاصی',
      monthlyPrice: 0,
      members: 384,
      joined: true,
    ),
    const MembershipClub(
      id: 'club-2',
      title: 'پاتوق پلاس',
      subtitle: 'تخفیف کارمزد، اولویت Waitlist و رویدادهای ویژه',
      monthlyPrice: 350000,
      members: 126,
    ),
  ];

  final List<EventAlbumEntry> eventAlbum = <EventAlbumEntry>[
    const EventAlbumEntry(
      id: 'album-1',
      eventTitle: 'قرار صبحانه پاتوق',
      author: 'سارا',
      caption: 'عکس گروهی با رضایت اعضا',
    ),
    const EventAlbumEntry(
      id: 'album-2',
      eventTitle: 'شب بازی پاتوق',
      author: 'آرمان',
      caption: 'لحظه آخر بازی گروهی',
    ),
  ];

  final List<RoleRequest> roleRequests = <RoleRequest>[
    const RoleRequest(
      id: 'req-venue-1',
      applicantName: 'کافه روشن',
      requestedRole: UserRole.venue,
      note: 'درخواست ثبت به‌عنوان کسب‌وکار میزبان در مشهد',
    ),
    const RoleRequest(
      id: 'req-organizer-1',
      applicantName: 'آژانس تجربه شهر',
      requestedRole: UserRole.organizer,
      note: 'ارائه رویدادهای گردشگری و فرهنگی',
    ),
    const RoleRequest(
      id: 'req-coordinator-1',
      applicantName: 'مریم رضایی',
      requestedRole: UserRole.coordinator,
      note: 'سابقه هماهنگی رویداد و مدیریت جمع',
    ),
  ];

  UserRole get role => activeRole;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();

    loggedIn = _prefs?.getBool('logged_in') ?? false;
    phone = _prefs?.getString('phone') ?? '';

    final storedRoles =
        _prefs?.getStringList('enabled_roles') ?? const <String>[];
    enabledRoles
      ..clear()
      ..add(UserRole.participant)
      ..addAll(storedRoles.map(UserRoleX.fromKey));
    activeRole = UserRoleX.fromKey(_prefs?.getString('active_role'));
    if (!enabledRoles.contains(activeRole)) activeRole = UserRole.participant;

    selectedProvince = _prefs?.getString('selected_province') ?? 'خراسان رضوی';
    selectedCity = _prefs?.getString('selected_city') ?? 'مشهد';

    final profileRaw = _prefs?.getString('profile');
    if (profileRaw != null && profileRaw.isNotEmpty) {
      profile = UserProfile.fromJson(
        Map<String, dynamic>.from(jsonDecode(profileRaw) as Map),
      );

      if (profile != null && profile!.role != UserRole.participant) {
        enabledRoles.add(profile!.role);
        if (_prefs?.getString('active_role') == null) {
          activeRole = profile!.role;
        }
      }
    }

    if (AppConfig.useSupabase) {
      _clearDemoContentForRemoteMode();
    } else {
      _loadLocalSets();
      _loadLocalChats();
      if (!AppConfig.useSupabase) {
        _loadLocalTimelineV14();
      }
    }

    events
      ..clear();
    categories
      ..clear();
    if (!AppConfig.useSupabase) {
      events.addAll(mock.events);
      categories.addAll(mock.categories);
      _loadCustomCategories();
    }

    if (AppConfig.useSupabase) {
      loggedIn = PlatformServices.hasRemoteSession;
      eventRequests.clear();

      // The public shell is the login screen until a Supabase session exists.
      // Do not issue authenticated Data API reads as anon during cold startup.
      if (loggedIn) {
        final remoteEvents = await PlatformServices.fetchEvents();
        // In remote mode an empty server list is genuinely empty; never keep
        // demo events and present them as real beta data.
        events
          ..clear()
          ..addAll(remoteEvents);
  
        final remoteCategories = await PlatformServices.fetchCategoriesV6();
        categories
          ..clear()
          ..addAll(
            remoteCategories.map(
              (row) => PatoghCategory.fromJson({
                'id': row['id'],
                'title': row['title'],
                'subtitle': row['subtitle'],
                'iconCodePoint': row['icon_code_point'],
                'colorValue': row['color_value'],
                'sortOrder': row['sort_order'],
                'isActive': row['is_active'],
                'logoUrl': row['logo_url'],
              }),
            ),
          );
  
        final remoteBanners = await PlatformServices.fetchBannersV13();
        if (AppConfig.useSupabase) banners.clear();
        if (remoteBanners.isNotEmpty) {
          final parsed = <BannerItem>[];
          for (final row in remoteBanners) {
            final placements = (row['banner_placements'] as List?) ?? const [];
            final audienceRules = Map<String, dynamic>.from(
              (row['audience_rules'] as Map?) ?? const <String, dynamic>{},
            );
            for (final rawPlacement in placements) {
              final placementMap = Map<String, dynamic>.from(rawPlacement as Map);
              parsed.add(
                BannerItem(
                  id: '${row['id']}',
                  title: (row['title'] as String?) ?? 'پاتوق',
                  subtitle: (row['subtitle'] as String?) ?? '',
                  placement: (placementMap['placement'] as String?) ?? 'home',
                  audience: (audienceRules['label'] as String?) ?? 'همه کاربران',
                  actionLabel: (row['action_label'] as String?) ?? 'مشاهده',
                  actionTarget: (row['action_target'] as String?) ?? 'events',
                  sponsored: (row['sponsored'] as bool?) ?? false,
                  imageAsset: _bannerAssetPathV27(row['media_url']),
                  imageUrl: _bannerRemoteUrlV27(row['media_url']),
                ),
              );
          }
        }
        final baked = AppConfig.useSupabase
            ? const <BannerItem>[]
            : List<BannerItem>.from(banners);
        banners
          ..clear()
          ..addAll(parsed)
          ..addAll(
            baked.where(
              (item) => !parsed.any(
                (remote) =>
                    remote.id == item.id && remote.placement == item.placement,
              ),
            ),
          );
      }
      }

      if (loggedIn) {
        final remoteProfile = await PlatformServices.loadProfile();
        // The remote profile is authoritative in Staging/Production. Never let
        // a previous account's local profile bypass onboarding for this user.
        profile = remoteProfile;
        if (remoteProfile != null) {
          if (remoteProfile.province.isNotEmpty) selectedProvince = remoteProfile.province;
          selectedCity = remoteProfile.city;
          await _persistProfile();
        } else {
          await _prefs?.remove('profile');
        }

        final remoteRoles = await PlatformServices.fetchMyRolesV12();
        enabledRoles
          ..clear()
          ..add(UserRole.participant)
          ..addAll(remoteRoles.map(UserRoleX.fromKey));
        if (!enabledRoles.contains(activeRole)) {
          activeRole = UserRole.participant;
        }
        await _persistRoles();

        await _syncReservationsFromRemote();
        await refreshEventRequestsV14(notify: false);
        await _refreshEventPoliciesV14();
        favoriteIds
          ..clear()
          ..addAll(await PlatformServices.fetchFavorites());

        await _persistSets();
        await PlatformServices.registerPushToken();

        await refreshSocialV12(notify: false);
        try {
          await refreshSocialLinksV14(notify: false);
        } catch (error) {
          debugPrint('Social links load skipped: $error');
        }

        if (role == UserRole.admin) {
          final remoteRoleRequests =
              await PlatformServices.fetchRoleRequestsV6();
          roleRequests
            ..clear()
            ..addAll(
              remoteRoleRequests.map(
                (row) => RoleRequest(
                  id: '${row['id']}',
                  applicantName:
                      (row['applicant_name'] as String?) ??
                      'کاربر درخواست‌دهنده',
                  requestedRole: UserRoleX.fromKey(
                    row['requested_role'] as String?,
                  ),
                  note: (row['note'] as String?) ?? '',
                  status: (row['status'] as String?) ?? 'pending',
                ),
              ),
            );
        }
      }
    }

    if (!AppConfig.useSupabase) {
      chats.putIfAbsent(
        'support',
        () => const [
          ChatMessage(
            text: 'سلام! به پشتیبانی پاتوق خوش اومدی.',
            mine: false,
            time: '۱۰:۳۰',
          ),
        ],
      );
    }

    if (AppConfig.useSupabase && loggedIn) _startSharedDataRealtime();
  }

  /// Refreshes the participant's public discovery surface and account-owned
  /// booking state. Each source is isolated so one optional endpoint cannot
  /// prevent the remaining home data from refreshing.
  Future<List<String>> refreshParticipantHomeV14() async {
    if (!AppConfig.useSupabase || !loggedIn) return const <String>[];
    final errors = <String>[];

    try {
      final remoteEvents = await PlatformServices.fetchEvents();
      events
        ..clear()
        ..addAll(remoteEvents);
    } catch (error) {
      errors.add('رویدادها: $error');
    }

    try {
      final remoteCategories = await PlatformServices.fetchCategoriesV6();
      categories
        ..clear()
        ..addAll(remoteCategories.map((row) => PatoghCategory.fromJson({
          'id': row['id'],
          'title': row['title'],
          'subtitle': row['subtitle'],
          'iconCodePoint': row['icon_code_point'],
          'colorValue': row['color_value'],
          'sortOrder': row['sort_order'],
          'isActive': row['is_active'],
          'logoUrl': row['logo_url'],
        })));
    } catch (error) {
      errors.add('دسته‌ها: $error');
    }

    try {
      final remoteBanners = await PlatformServices.fetchBannersV13();
      final parsed = <BannerItem>[];
      for (final row in remoteBanners) {
        final placements = (row['banner_placements'] as List?) ?? const [];
        final audienceRules = Map<String, dynamic>.from(
          (row['audience_rules'] as Map?) ?? const <String, dynamic>{},
        );
        for (final rawPlacement in placements) {
          final placement = Map<String, dynamic>.from(rawPlacement as Map);
          parsed.add(BannerItem(
            id: '${row['id']}',
            title: (row['title'] as String?) ?? 'پاتوق',
            subtitle: (row['subtitle'] as String?) ?? '',
            placement: (placement['placement'] as String?) ?? 'home',
            audience: (audienceRules['label'] as String?) ?? 'همه کاربران',
            actionLabel: (row['action_label'] as String?) ?? 'مشاهده',
            actionTarget: (row['action_target'] as String?) ?? 'events',
            sponsored: (row['sponsored'] as bool?) ?? false,
            imageAsset: _bannerAssetPathV27(row['media_url']),
            imageUrl: _bannerRemoteUrlV27(row['media_url']),
          ));
        }
      }
      banners
        ..clear()
        ..addAll(parsed);
    } catch (error) {
      errors.add('بنرها: $error');
    }

    try {
      await refreshDependentsV17(notify: false);
    } catch (error) {
      errors.add('افراد تحت سرپرستی: $error');
    }

    try {
      await _syncReservationsFromRemote();
    } catch (error) {
      errors.add('رزروها: $error');
    }
    try {
      favoriteIds
        ..clear()
        ..addAll(await PlatformServices.fetchFavorites());
      await _persistSets();
    } catch (error) {
      errors.add('علاقه‌مندی‌ها: $error');
    }
    try {
      await _refreshEventPoliciesV14();
    } catch (error) {
      errors.add('شرایط رویدادها: $error');
    }
    try {
      await refreshSocialV12(notify: false);
    } catch (error) {
      errors.add('اجتماع: $error');
    }
    try {
      await refreshSocialLinksV14(notify: false);
    } catch (error) {
      errors.add('شبکه‌های اجتماعی: $error');
    }

    if (AppConfig.batch1ServicesEnabled) {
      try {
        await v9State.loadRemoteData();
        await v9State.refreshLoadedMemories();
      } catch (error) {
        errors.add('خاطرات/دعوت‌ها: $error');
      }
      try {
        await v11State.loadTimeData();
        await v11State.loadMemorials();
      } catch (error) {
        errors.add('تقویم/مموریال: $error');
      }
    }
    if (AppConfig.batch2ServicesEnabled) {
      try {
        await v10State.loadRemoteData(admin: activeRole == UserRole.admin);
        await v10State.refreshLoadedSurpriseDetails();
      } catch (error) {
        errors.add('سورپرایز/گل‌ریزون: $error');
      }
    }

    // Batch 3 pages load their own server-backed data when opened.

    notifyListeners();
    return errors;
  }

  void _clearDemoContentForRemoteMode() {
    profile = null;
    enabledRoles
      ..clear()
      ..add(UserRole.participant);
    events.clear();
    categories.clear();
    reservedIds.clear();
    waitlistIds.clear();
    favoriteIds.clear();
    paidIds.clear();
    outstandingDebt = 0;
    chats.clear();
    timelinePosts.clear();
    timelineComments.clear();
    stories.clear();
    communities.clear();
    dependents.clear();
    eventPolicies.clear();
    reputations.clear();
    eventPopularity.clear();
    eventComments.clear();
    feedbackEntries.clear();
    eventRequests.clear();
    venueMenu.clear();
    discountCampaigns.clear();
    banners.clear();
    organizations.clear();
    corporateRequests.clear();
    sponsorships.clear();
    attendanceHistory.clear();
    socialLinks.clear();
    socialLinksLoading = false;
    socialLinksError = null;
    circleMembers.clear();
    familiarFaces.clear();
    membershipClubs.clear();
    eventAlbum.clear();
    roleRequests.clear();
    _demoSharedPostIds.clear();
  }

  Future<void> _refreshEventPoliciesV14() async {
    if (!AppConfig.useSupabase || !loggedIn || events.isEmpty) {
      eventPolicies.clear();
      return;
    }
    final rows = await PlatformServices.fetchEventPoliciesV14(
      events.map((event) => event.id).toList(growable: false),
    );
    eventPolicies
      ..clear()
      ..addEntries(rows.map((row) {
        final eventId = '${row['event_id']}';
        return MapEntry(
          eventId,
          EventAudiencePolicy(
            eventId: eventId,
            geographicLevel: '${row['geographic_level'] ?? 'شهری'}',
            geographicLabel: '${row['geographic_label'] ?? ''}',
            minAge: (row['min_age'] as num?)?.toInt() ?? 18,
            maxAge: (row['max_age'] as num?)?.toInt() ?? 65,
            genderPolicy: '${row['gender_policy'] ?? 'عمومی'}',
            attendanceMode: '${row['attendance_mode'] ?? 'بزرگسال'}',
            sponsored: row['sponsored'] == true,
            sponsorName: '${row['sponsor_name'] ?? ''}',
            noShowPenalty: (row['no_show_penalty'] as num?)?.toInt() ?? 0,
          ),
        );
      }));
  }

  /// Reconciles locally cached role access with the server authority.
  /// A role becomes selectable only when user_roles marks it active.
  Future<void> refreshProfessionalRoles({bool notify = true}) async {
    if (!AppConfig.useSupabase || !loggedIn) return;
    final remoteRoles = await PlatformServices.fetchMyRolesV12();
    enabledRoles
      ..clear()
      ..add(UserRole.participant)
      ..addAll(remoteRoles.map(UserRoleX.fromKey));
    if (!enabledRoles.contains(activeRole)) {
      activeRole = UserRole.participant;
    }
    await _persistRoles();
    if (notify) notifyListeners();
  }

  void _startSharedDataRealtime() {
    if (!AppConfig.useSupabase || !loggedIn) return;
    unawaited(
      PlatformServices.subscribeToSharedData(
        _scheduleSharedRefresh,
        onRoleChange: _scheduleProfessionalRoleRefresh,
      ).catchError((_) {}),
    );
  }

  void _scheduleProfessionalRoleRefresh() {
    _professionalRoleRefreshDebounce?.cancel();
    _professionalRoleRefreshCompleter ??= Completer<void>();
    _professionalRoleRefreshDebounce = Timer(
      const Duration(milliseconds: 500),
      () async {
        try {
          if (!loggedIn || !AppConfig.useSupabase) return;
          await refreshProfessionalRoles(notify: false);
          await v10State.loadRemoteData(admin: activeRole == UserRole.admin);
          await v10State.refreshLoadedSurpriseDetails();
          notifyListeners();
        } catch (_) {
          // Keep the last known role grants; manual sync remains available.
        } finally {
          final completer = _professionalRoleRefreshCompleter;
          _professionalRoleRefreshCompleter = null;
          if (completer != null && !completer.isCompleted) {
            completer.complete();
          }
        }
      },
    );
  }

  void _scheduleSharedRefresh(String table) {
    if (!loggedIn || !AppConfig.useSupabase) return;
    _pendingRealtimeTables.add(_moduleRefreshDomains[table] ?? table);
    _sharedRefreshCompleter ??= Completer<void>();
    _sharedRefreshDebounce?.cancel();
    _sharedRefreshDebounce = Timer(
      const Duration(milliseconds: 650),
      () => unawaited(_drainSharedRefresh()),
    );
  }

  Future<void> _drainSharedRefresh() async {
    if (_sharedRefreshRunning) return;
    _sharedRefreshRunning = true;
    try {
      while (_pendingRealtimeTables.isNotEmpty && loggedIn) {
        final changed = Set<String>.from(_pendingRealtimeTables);
        _pendingRealtimeTables.clear();
        lastRealtimeTables
          ..clear()
          ..addAll(changed);

        await _refreshSharedDomains(changed);

        // Listeners consume the exact set for this refresh synchronously.
        notifyListeners();
        lastRealtimeTables.clear();
      }
    } finally {
      _sharedRefreshRunning = false;
      if (_pendingRealtimeTables.isNotEmpty && loggedIn) {
        _sharedRefreshDebounce?.cancel();
        _sharedRefreshDebounce = Timer(
          const Duration(milliseconds: 200),
          () => unawaited(_drainSharedRefresh()),
        );
      } else {
        final completer = _sharedRefreshCompleter;
        _sharedRefreshCompleter = null;
        if (completer != null && !completer.isCompleted) {
          completer.complete();
        }
      }
    }
  }

  Future<void> _refreshSharedDomains(Set<String> changed) async {
    if (changed.contains('dependents')) {
      try {
        await refreshDependentsV17(notify: false);
      } catch (_) {}
    }
    if (changed.contains('profiles')) {
      try {
        final remoteProfile = await PlatformServices.loadProfile();
        profile = remoteProfile;
        if (remoteProfile != null) {
          if (remoteProfile.province.isNotEmpty) selectedProvince = remoteProfile.province;
          selectedCity = remoteProfile.city;
          await _persistProfile();
        } else {
          await _prefs?.remove('profile');
        }
      } catch (_) {}
    }

    const socialTables = <String>{
      'profiles',
      'timeline_posts',
      'timeline_likes',
      'timeline_post_media',
      'timeline_comments',
      'timeline_saved_posts',
      'timeline_shares',
      'stories',
      'story_media',
      'communities',
      'community_members',
      'chat_messages',
      'user_blocks',
    };
    if (changed.contains('social') || changed.any(socialTables.contains)) {
      try {
        await refreshSocialV12(notify: false);
      } catch (_) {}
    }
    if ((changed.contains('timeline_comments') || changed.contains('social')) && timelineComments.isNotEmpty) {
      final postIds = List<String>.from(timelineComments.keys);
      for (final postId in postIds) {
        try {
          final rows = await PlatformServices.fetchTimelineCommentsV14(postId);
          timelineComments[postId] = rows
              .map((row) => TimelineComment.fromMap(row))
              .toList(growable: true);
        } catch (_) {
          // Keep the last authorized snapshot if the network is temporarily unavailable.
        }
      }
    }
    if (changed.contains('social')) {
      final roomIds = List<String>.from(chats.keys);
      for (final roomId in roomIds) {
        try {
          await _refreshChatRoomV12(roomId);
        } catch (_) {
          // Preserve the last authorized room snapshot on transient errors.
        }
      }
    }
    if (changed.contains('social_links')) {
      try {
        await refreshSocialLinksV14(notify: false);
      } catch (_) {}
    }

    if (changed.any(const <String>{
      'patogh_events',
      'reservations',
      'event_requests',
      'event_operations',
      'event_checkins_v14',
      'event_operations_audit_v14',
    }.contains)) {
      try {
        await _syncReservationsFromRemote();
        await refreshEventRequestsV14(notify: false);
        final remoteEvents = await PlatformServices.fetchEvents();
        events
          ..clear()
          ..addAll(remoteEvents);
        await _refreshEventPoliciesV14();
      } catch (_) {}
    }

    if (AppConfig.batch1ServicesEnabled && changed.any(const <String>{
      'event_requests',
      'circle_members',
      'memorials_v14',
      'event_invitations',
      'memory_capsules',
      'event_memories',
    }.contains)) {
      try {
        await v9State.loadRemoteData();
        await v9State.refreshLoadedMemories();
      } catch (_) {}
    }

    if (AppConfig.batch2ServicesEnabled && changed.any(const <String>{
      'surprise_plans',
      'surprise_members',
      'surprise_items',
      'golrizon_campaigns',
      'golrizon_settlements_v14',
      'payment_intents_v14',
    }.contains)) {
      try {
        await v10State.loadRemoteData(
          admin: activeRole == UserRole.admin,
        );
        await v10State.refreshLoadedSurpriseDetails();
      } catch (_) {}
    }

    if (AppConfig.batch1ServicesEnabled && (
        changed.contains('calendar_sources') ||
        changed.contains('personal_occasions') ||
        changed.contains('occasion_reminders') ||
        changed.contains('circle_members'))) {
      try {
        await v11State.loadTimeData();
      } catch (_) {}
    }

    if (AppConfig.batch1ServicesEnabled && (
        changed.contains('memorials_v14') ||
        changed.contains('memorial_messages_v14'))) {
      try {
        await v11State.loadMemorials();
      } catch (_) {}
    }
  }

  Future<void> requestOtp(String phoneNumber) =>
      PlatformServices.requestOtp(phoneNumber);

  Future<void> verifyOtp(String phoneNumber, String code) async {
    await PlatformServices.verifyOtp(phoneNumber, code);

    phone = phoneNumber;
    loggedIn = true;

    await _prefs?.setBool('logged_in', true);
    await _prefs?.setString('phone', phoneNumber);

    if (AppConfig.useSupabase) {
      final remoteProfile = await PlatformServices.loadProfile();
      // Clear cached profile when this authenticated account has not completed
      // onboarding; do not carry data over from a previous local session.
      profile = remoteProfile;
      if (remoteProfile != null) {
        if (remoteProfile.province.isNotEmpty) selectedProvince = remoteProfile.province;
        selectedCity = remoteProfile.city;
        await _persistProfile();
      } else {
        await _prefs?.remove('profile');
      }
      final remoteRoles = await PlatformServices.fetchMyRolesV12();
      enabledRoles
        ..clear()
        ..add(UserRole.participant)
        ..addAll(remoteRoles.map(UserRoleX.fromKey));
      if (!enabledRoles.contains(activeRole)) activeRole = UserRole.participant;
      await _persistRoles();

      await refreshEventRequestsV14(notify: false);
      await refreshParticipantHomeV14();
      await PlatformServices.registerPushToken();
      _startSharedDataRealtime();
    }

    notifyListeners();
  }

  Future<void> logout() async {
    // Stop receiving new events first, then let an already scheduled shared
    // refresh finish before clearing account-scoped caches.
    try {
      await PlatformServices.unsubscribeFromSharedData();
    } catch (_) {}
    try {
      await _sharedRefreshCompleter?.future;
      await _professionalRoleRefreshCompleter?.future;
    } catch (_) {}

    _sharedRefreshDebounce?.cancel();
    _professionalRoleRefreshDebounce?.cancel();
    _pendingRealtimeTables.clear();
    lastRealtimeTables.clear();

    try {
      await PlatformServices.signOut();
    } catch (_) {}

    loggedIn = false;
    phone = '';
    profile = null;
    selectedProvince = 'خراسان رضوی';
    selectedCity = 'مشهد';
    activeRole = UserRole.participant;
    enabledRoles
      ..clear()
      ..add(UserRole.participant);
    reservedIds.clear();
    waitlistIds.clear();
    favoriteIds.clear();
    paidIds.clear();
    chats.clear();
    timelineComments.clear();
    _timelineActionBusy.clear();
    _timelineCommentsLoading.clear();
    eventRequests.clear();

    if (AppConfig.useSupabase) {
      _clearDemoContentForRemoteMode();
      v9State.clearAccountData();
      v10State.clearAccountData();
      v11State.clearAccountData();
    }

    await _prefs?.setBool('logged_in', false);
    await _prefs?.remove('phone');
    await _prefs?.remove('profile');
    await _prefs?.remove('selected_province');
    await _prefs?.remove('selected_city');
    await _persistRoles();
    notifyListeners();
  }

  Future<void> saveProfile(
    UserProfile newProfile, {
    bool acceptTerms = false,
  }) async {
    final previous = profile;
    final previousProvince = selectedProvince;
    final previousCity = selectedCity;
    final resolvedProvince = newProfile.province.isNotEmpty
        ? newProfile.province
        : selectedProvince;
    final persistedProfile = newProfile.copyWith(province: resolvedProvince);
    try {
      if (AppConfig.useSupabase) {
        await PlatformServices.saveProfile(
          persistedProfile,
          province: resolvedProvince,
          acceptTerms: acceptTerms,
        );
      }
      profile = persistedProfile;
      if (resolvedProvince.isNotEmpty) {
        selectedProvince = resolvedProvince;
      }
      selectedCity = persistedProfile.city;
      await _persistProfile();
      await _prefs?.setString('selected_province', selectedProvince);
      await _prefs?.setString('selected_city', selectedCity);
      notifyListeners();
    } catch (_) {
      profile = previous;
      selectedProvince = previousProvince;
      selectedCity = previousCity;
      if (previous == null) {
        await _prefs?.remove('profile');
      } else {
        await _persistProfile();
      }
      rethrow;
    }
  }

  Future<void> setDemoRole(UserRole newRole) async {
    enabledRoles.add(newRole);
    activeRole = newRole;
    await _persistRoles();
    notifyListeners();
  }

  Future<void> switchRole(UserRole newRole) async {
    if (!enabledRoles.contains(newRole)) return;
    activeRole = newRole;
    await _persistRoles();
    if (AppConfig.useSupabase && AppConfig.batch2ServicesEnabled) {
      try {
        await v10State.loadRemoteData(admin: newRole == UserRole.admin);
        await v10State.refreshLoadedSurpriseDetails();
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> setSelectedLocation(String province, String city) async {
    final current = profile;
    if (AppConfig.useSupabase && current != null &&
        (current.province != province || current.city != city)) {
      await saveProfile(current.copyWith(province: province, city: city));
      return;
    }
    selectedProvince = province;
    selectedCity = city;
    await _prefs?.setString('selected_province', province);
    await _prefs?.setString('selected_city', city);
    notifyListeners();
  }

  String _socialLinkVisibilityKey(SocialLinkVisibility visibility) => switch (visibility) {
        SocialLinkVisibility.public => 'public',
        SocialLinkVisibility.sharedEvent => 'shared_event',
        SocialLinkVisibility.circle => 'circle',
        SocialLinkVisibility.mutual => 'mutual',
        SocialLinkVisibility.private => 'private',
      };

  SocialLinkVisibility _socialLinkVisibilityFromKey(String? value) => switch (value) {
        'shared_event' => SocialLinkVisibility.sharedEvent,
        'circle' => SocialLinkVisibility.circle,
        'mutual' => SocialLinkVisibility.mutual,
        'private' => SocialLinkVisibility.private,
        _ => SocialLinkVisibility.public,
      };

  Future<void> refreshSocialLinksV14({bool notify = true}) async {
    if (!AppConfig.useSupabase || !loggedIn) return;
    socialLinksLoading = true;
    socialLinksError = null;
    if (notify) notifyListeners();
    try {
      final rows = await PlatformServices.fetchMySocialLinksV14();
      socialLinks
        ..clear()
        ..addAll(rows.map((row) => SocialLinkItem(
              id: row['id'].toString(),
              platform: row['platform']?.toString() ?? '',
              handleOrUrl: row['handle_or_url']?.toString() ?? '',
              visibility: _socialLinkVisibilityFromKey(row['visibility']?.toString()),
            )));
    } catch (error) {
      socialLinksError = error.toString();
      rethrow;
    } finally {
      socialLinksLoading = false;
      if (notify) notifyListeners();
    }
  }

  Future<void> addSocialLink({
    required String platform,
    required String url,
    required SocialLinkVisibility visibility,
  }) async {
    if (AppConfig.useSupabase) {
      final id = await PlatformServices.createSocialLinkV14(
        platform: platform,
        handleOrUrl: url,
        visibility: _socialLinkVisibilityKey(visibility),
      );
      socialLinks.insert(0, SocialLinkItem(
        id: id,
        platform: platform.trim(),
        handleOrUrl: url.trim(),
        visibility: visibility,
      ));
      notifyListeners();
      return;
    }
    socialLinks.add(SocialLinkItem(
      id: 'social-${DateTime.now().microsecondsSinceEpoch}',
      platform: platform,
      handleOrUrl: url,
      visibility: visibility,
    ));
    notifyListeners();
  }

  Future<void> setSocialLinkVisibility(
    String id,
    SocialLinkVisibility visibility,
  ) async {
    final index = socialLinks.indexWhere((item) => item.id == id);
    if (index == -1) return;
    if (AppConfig.useSupabase) {
      await PlatformServices.updateSocialLinkVisibilityV14(
        id: id,
        visibility: _socialLinkVisibilityKey(visibility),
      );
    }
    socialLinks[index] = socialLinks[index].copyWith(visibility: visibility);
    notifyListeners();
  }

  Future<void> removeSocialLink(String id) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.deleteSocialLinkV14(id);
    }
    socialLinks.removeWhere((item) => item.id == id);
    notifyListeners();
  }

  Future<void> addCircleMember(String name, String relation) async {
    circleMembers.add(
      CircleMember(
        id: 'circle-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        relation: relation.isEmpty ? 'دوست' : relation,
      ),
    );
    notifyListeners();
  }

  Future<void> toggleCircleNotification(String id) async {
    final index = circleMembers.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final current = circleMembers[index];
    circleMembers[index] = current.copyWith(
      notifyOnEventJoin: !current.notifyOnEventJoin,
    );
    notifyListeners();
  }

  Future<void> toggleMembershipClub(String id) async {
    final index = membershipClubs.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final current = membershipClubs[index];
    membershipClubs[index] = current.copyWith(
      joined: !current.joined,
      members: current.joined ? current.members - 1 : current.members + 1,
    );
    notifyListeners();
  }

  Future<void> addCategory(PatoghCategory category) async {
    await PlatformServices.saveCategoryV6({
      'id': category.id,
      'title': category.title,
      'subtitle': category.subtitle,
      'icon_code_point': category.iconCodePoint,
      'color_value': category.colorValue,
      'sort_order': category.sortOrder,
      'is_active': category.isActive,
      'logo_url': category.logoUrl,
    });
    categories.add(category);
    categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    await _persistCategories();
    notifyListeners();
  }

  Future<void> toggleCategory(String categoryId) async {
    final index = categories.indexWhere(
      (category) => category.id == categoryId,
    );
    if (index == -1) return;
    final nextActive = !categories[index].isActive;
    // The server is authoritative in connected mode. Do not mutate local UI
    // state until the protected admin RPC succeeds.
    await PlatformServices.toggleCategoryV6(categoryId, nextActive);
    categories[index] = categories[index].copyWith(isActive: nextActive);
    await _persistCategories();
    notifyListeners();
  }

  Future<void> refreshTimelineV14({bool notify = true}) async {
    if (!AppConfig.useSupabase || !loggedIn) return;

    timelineLoading = true;
    timelineError = null;
    if (notify) notifyListeners();

    try {
      final remoteTimeline = await PlatformServices.fetchTimelineV14();
      final timeline = <TimelinePost>[];
      for (final row in remoteTimeline) {
        timeline.add(
          TimelinePost(
            id: '${row['id']}',
            authorId: row['user_id'] as String?,
            author: (row['author_name'] as String?) ?? 'کاربر پاتوق',
            roleLabel: (row['role_label'] as String?) ?? 'شرکت‌کننده',
            eventTitle: (row['event_title'] as String?) ?? 'پاتوق',
            text: (row['text'] as String?) ?? '',
            createdAt: _timelineTime(row['created_at']),
            likes: (row['likes_count'] as num?)?.toInt() ?? 0,
            commentsCount: (row['comments_count'] as num?)?.toInt() ?? 0,
            sharesCount: (row['shares_count'] as num?)?.toInt() ?? 0,
            likedByMe: (row['liked_by_me'] as bool?) ?? false,
            savedByMe: (row['saved_by_me'] as bool?) ?? false,
            media: await MediaService.hydrate(row['media'] as List?),
          ),
        );
      }
      timelinePosts
        ..clear()
        ..addAll(timeline);
    } catch (error) {
      timelineError = 'بارگذاری تایم‌لاین انجام نشد: $error';
      rethrow;
    } finally {
      timelineLoading = false;
      if (notify) notifyListeners();
    }
  }

  Future<void> refreshSocialV12({bool notify = true}) async {
    if (!AppConfig.useSupabase || !loggedIn) return;

    await refreshTimelineV14(notify: false);

    final remoteStories = await PlatformServices.fetchStoriesV6();
    final storyList = <StoryItem>[];
    for (final row in remoteStories) {
      storyList.add(
        StoryItem(
          id: '${row['id']}',
          ownerId: row['user_id'] as String?,
          owner: (row['owner_name'] as String?) ?? 'پاتوق',
          ownerRole: UserRoleX.fromKey(row['owner_role'] as String?),
          title: (row['title'] as String?) ?? 'استوری',
          subtitle: (row['subtitle'] as String?) ?? '',
          createdAt: 'آنلاین',
          media: await MediaService.hydrate(row['media'] as List?),
        ),
      );
    }
    stories
      ..clear()
      ..addAll(storyList);

    final remoteCommunities = await PlatformServices.fetchCommunitiesV6();
    communities
      ..clear()
      ..addAll(
        remoteCommunities.map(
          (row) => Community(
            id: '${row['id']}',
            title: (row['title'] as String?) ?? 'گروه پاتوق',
            description: (row['description'] as String?) ?? '',
            type: row['community_type'] == 'channel'
                ? CommunityType.channel
                : CommunityType.group,
            owner: (row['owner_name'] as String?) ?? 'کاربر پاتوق',
            members: (row['member_count'] as num?)?.toInt() ?? 1,
            joined: (row['joined'] as bool?) ?? false,
            canPost: (row['can_post'] as bool?) ?? false,
            memberRole: row['member_role'] as String?,
          ),
        ),
      );

    if (notify) notifyListeners();
  }

  Future<void> addTimelinePost({
    required String eventTitle,
    required String text,
    List<SelectedMedia> media = const [],
  }) async {
    String? eventId;
    for (final event in events) {
      if (event.title == eventTitle) {
        eventId = event.id;
        break;
      }
    }

    if (AppConfig.useSupabase) {
      final uploadedMedia = <MediaAttachment>[];
      for (final item in media) {
        uploadedMedia.add(
          await MediaService.uploadValidated(item, scope: 'post'),
        );
      }
      final postId = await PlatformServices.createTimelinePostV12(
        text: text,
        authorName: profile?.name ?? 'کاربر پاتوق',
        roleLabel: role.label,
        eventTitle: eventTitle,
        eventId: eventId,
        contextRole: role.key,
        mediaIds: uploadedMedia.map((item) => item.id).toList(growable: false),
      );
      if (postId == null) throw StateError('POST_CREATE_FAILED');
      await refreshTimelineV14();
      return;
    }

    final localMedia = <MediaAttachment>[];
    for (final item in media) {
      localMedia.add(await MediaService.uploadValidated(item, scope: 'post'));
    }
    timelinePosts.insert(
      0,
      TimelinePost(
        id: 'post-${DateTime.now().microsecondsSinceEpoch}',
        authorId: 'demo-me',
        author: profile?.name ?? 'کاربر پاتوق',
        roleLabel: role.label,
        eventTitle: eventTitle,
        text: text,
        createdAt: 'همین الان',
        media: localMedia,
      ),
    );
    await _persistLocalTimelineV14();
    notifyListeners();
  }

  Future<void> likeTimelinePost(String postId) async {
    if (_timelineActionBusy.contains(postId)) return;
    _timelineActionBusy.add(postId);
    timelineError = null;
    notifyListeners();

    try {
      if (AppConfig.useSupabase) {
        await PlatformServices.toggleTimelineLikeV12(postId);
        await refreshTimelineV14(notify: false);
        return;
      }

      final index = timelinePosts.indexWhere((post) => post.id == postId);
      if (index == -1) return;
      final current = timelinePosts[index];
      final nextLiked = !current.likedByMe;
      timelinePosts[index] = current.copyWith(
        likedByMe: nextLiked,
        likes: (current.likes + (nextLiked ? 1 : -1)).clamp(0, 1 << 30).toInt(),
      );
      await _persistLocalTimelineV14();
    } catch (error) {
      timelineError = 'ثبت پسند انجام نشد: $error';
      rethrow;
    } finally {
      _timelineActionBusy.remove(postId);
      notifyListeners();
    }
  }

  Future<bool> toggleTimelineSave(String postId) async {
    if (_timelineActionBusy.contains(postId)) {
      final index = timelinePosts.indexWhere((item) => item.id == postId);
      return index == -1 ? false : timelinePosts[index].savedByMe;
    }

    _timelineActionBusy.add(postId);
    timelineError = null;
    notifyListeners();

    try {
      final index = timelinePosts.indexWhere((post) => post.id == postId);
      if (index == -1) return false;

      final nextSaved = AppConfig.useSupabase
          ? await PlatformServices.toggleTimelineSaveV14(postId)
          : !timelinePosts[index].savedByMe;

      timelinePosts[index] = timelinePosts[index].copyWith(
        savedByMe: nextSaved,
      );
      if (!AppConfig.useSupabase) await _persistLocalTimelineV14();
      return nextSaved;
    } catch (error) {
      timelineError = 'ذخیره پست انجام نشد: $error';
      rethrow;
    } finally {
      _timelineActionBusy.remove(postId);
      notifyListeners();
    }
  }

  Future<List<TimelineComment>> loadTimelineComments(String postId) async {
    if (_timelineCommentsLoading.contains(postId)) {
      return commentsForPost(postId);
    }

    _timelineCommentsLoading.add(postId);
    timelineError = null;
    notifyListeners();

    try {
      if (AppConfig.useSupabase) {
        final rows = await PlatformServices.fetchTimelineCommentsV14(postId);
        timelineComments[postId] = rows
            .map((row) => TimelineComment.fromMap(row))
            .toList(growable: true);
      } else {
        timelineComments.putIfAbsent(postId, () => <TimelineComment>[]);
      }
      return commentsForPost(postId);
    } catch (error) {
      timelineError = 'بارگذاری کامنت‌ها انجام نشد: $error';
      rethrow;
    } finally {
      _timelineCommentsLoading.remove(postId);
      notifyListeners();
    }
  }

  Future<void> addTimelineComment(
    String postId,
    String text, {
    String? parentCommentId,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty || clean.length > 2000) {
      throw ArgumentError('متن کامنت باید بین ۱ تا ۲۰۰۰ نویسه باشد.');
    }
    if (_timelineActionBusy.contains(postId)) return;

    _timelineActionBusy.add(postId);
    timelineError = null;
    notifyListeners();

    try {
      if (AppConfig.useSupabase) {
        await PlatformServices.addTimelineCommentV14(
          postId: postId,
          text: clean,
          authorName: profile?.name ?? 'کاربر پاتوق',
          parentCommentId: parentCommentId,
        );
        final rows = await PlatformServices.fetchTimelineCommentsV14(postId);
        timelineComments[postId] = rows
            .map((row) => TimelineComment.fromMap(row))
            .toList(growable: true);
        await refreshTimelineV14(notify: false);
        return;
      }

      final comment = TimelineComment(
        id: 'comment-${DateTime.now().microsecondsSinceEpoch}',
        postId: postId,
        authorId: 'demo-me',
        authorName: profile?.name ?? 'کاربر پاتوق',
        text: clean,
        createdAt: DateTime.now().toIso8601String(),
        parentCommentId: parentCommentId,
        canReply: parentCommentId == null,
      );
      final comments = timelineComments.putIfAbsent(
        postId,
        () => <TimelineComment>[],
      );
      comments.add(comment);

      final index = timelinePosts.indexWhere((post) => post.id == postId);
      if (index != -1) {
        timelinePosts[index] = timelinePosts[index].copyWith(
          commentsCount: comments.length,
        );
      }
      await _persistLocalTimelineV14();
    } catch (error) {
      timelineError = 'ارسال کامنت انجام نشد: $error';
      rethrow;
    } finally {
      _timelineActionBusy.remove(postId);
      notifyListeners();
    }
  }

  Future<void> editTimelineComment(String postId, String commentId, String text) async {
    final clean = text.trim();
    if (clean.isEmpty || clean.length > 2000) {
      throw ArgumentError('متن کامنت باید بین ۱ تا ۲۰۰۰ نویسه باشد.');
    }
    if (AppConfig.useSupabase) {
      await PlatformServices.editTimelineCommentV18(commentId: commentId, text: clean);
      await loadTimelineComments(postId);
      return;
    }
    final rows = timelineComments[postId] ?? <TimelineComment>[];
    final index = rows.indexWhere((item) => item.id == commentId);
    if (index >= 0) {
      final old = rows[index];
      rows[index] = TimelineComment(
        id: old.id, postId: old.postId, authorId: old.authorId,
        authorName: old.authorName, text: clean, createdAt: old.createdAt,
        editedAt: DateTime.now().toIso8601String(), parentCommentId: old.parentCommentId,
        isDeleted: old.isDeleted, canReply: old.canReply,
      );
      notifyListeners();
    }
  }

  Future<void> deleteTimelineComment(String postId, String commentId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.deleteTimelineCommentV18(commentId);
      await loadTimelineComments(postId);
      await refreshTimelineV14(notify: false);
      notifyListeners();
      return;
    }
    final rows = timelineComments[postId] ?? <TimelineComment>[];
    final index = rows.indexWhere((item) => item.id == commentId);
    if (index >= 0) {
      final old = rows[index];
      rows[index] = TimelineComment(
        id: old.id, postId: old.postId, authorId: old.authorId,
        authorName: 'کاربر حذف‌شده', text: 'این دیدگاه حذف شده است.',
        createdAt: old.createdAt, parentCommentId: old.parentCommentId,
        isDeleted: true, canReply: false,
      );
      notifyListeners();
    }
  }

  Future<void> editTimelinePost(String postId, String text) async {
    final clean = text.trim();
    if (AppConfig.useSupabase) {
      await PlatformServices.editTimelinePostV18(postId: postId, text: clean);
      await refreshTimelineV14();
      return;
    }
    final index = timelinePosts.indexWhere((post) => post.id == postId);
    if (index >= 0) {
      final old = timelinePosts[index];
      timelinePosts[index] = TimelinePost(
        id: old.id, authorId: old.authorId, author: old.author,
        roleLabel: old.roleLabel, eventTitle: old.eventTitle, text: clean,
        createdAt: old.createdAt, likes: old.likes, commentsCount: old.commentsCount,
        sharesCount: old.sharesCount, likedByMe: old.likedByMe,
        savedByMe: old.savedByMe, media: old.media,
      );
      notifyListeners();
    }
  }

  Future<void> deleteTimelinePost(String postId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.deleteTimelinePostV18(postId);
      await refreshTimelineV14();
    } else {
      timelinePosts.removeWhere((post) => post.id == postId);
    }
    timelineComments.remove(postId);
    notifyListeners();
  }

  Future<void> shareTimelinePost(String postId) async {
    if (_timelineActionBusy.contains(postId)) return;
    _timelineActionBusy.add(postId);
    timelineError = null;
    notifyListeners();

    try {
      if (AppConfig.useSupabase) {
        await PlatformServices.recordTimelineShareV14(postId);
        await refreshTimelineV14(notify: false);
        return;
      }

      final index = timelinePosts.indexWhere((post) => post.id == postId);
      if (index == -1) return;
      if (_demoSharedPostIds.add(postId)) {
        timelinePosts[index] = timelinePosts[index].copyWith(
          sharesCount: timelinePosts[index].sharesCount + 1,
        );
        await _persistLocalTimelineV14();
      }
    } catch (error) {
      timelineError = 'ثبت اشتراک‌گذاری انجام نشد: $error';
      rethrow;
    } finally {
      _timelineActionBusy.remove(postId);
      notifyListeners();
    }
  }

  Future<void> addStory({
    required String title,
    required String subtitle,
    List<SelectedMedia> media = const [],
  }) async {
    if (AppConfig.useSupabase) {
      final uploadedMedia = <MediaAttachment>[];
      for (final item in media) {
        uploadedMedia.add(
          await MediaService.uploadValidated(item, scope: 'story'),
        );
      }
      final storyId = await PlatformServices.createStoryV12(
        title: title,
        subtitle: subtitle,
        ownerName: profile?.name ?? role.label,
        ownerRole: role.key,
        mediaIds: uploadedMedia.map((item) => item.id).toList(growable: false),
      );
      if (storyId == null) throw StateError('STORY_CREATE_FAILED');
      await refreshSocialV12();
      return;
    }

    final localMedia = <MediaAttachment>[];
    for (final item in media) {
      localMedia.add(await MediaService.uploadValidated(item, scope: 'story'));
    }
    stories.insert(
      0,
      StoryItem(
        id: 'story-${DateTime.now().microsecondsSinceEpoch}',
        owner: profile?.name ?? role.label,
        ownerRole: role,
        title: title,
        subtitle: subtitle,
        createdAt: 'همین الان',
        media: localMedia,
      ),
    );
    notifyListeners();
  }

  Future<void> deleteMyStory(String storyId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.deleteMyStoryV18(storyId);
      await refreshSocialV12();
    } else {
      stories.removeWhere((story) => story.id == storyId && story.ownerId == 'demo-me');
      notifyListeners();
    }
  }

  Future<void> createCommunity({
    required String title,
    required String description,
    required CommunityType type,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.createCommunityV12(
        title: title,
        description: description,
        type: type == CommunityType.channel ? 'channel' : 'group',
        ownerName: profile?.name ?? 'کاربر پاتوق',
      );
      await refreshSocialV12();
      return;
    }
    communities.insert(
      0,
      Community(
        id: 'community-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        description: description,
        type: type,
        owner: profile?.name ?? 'کاربر پاتوق',
        members: 1,
        joined: true,
        canPost: true,
        memberRole: 'owner',
      ),
    );
    notifyListeners();
  }

  Future<void> toggleCommunityMembership(String communityId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.toggleCommunityMembershipV12(communityId);
      await refreshSocialV12();
      return;
    }
    final index = communities.indexWhere(
      (community) => community.id == communityId,
    );
    if (index == -1) return;
    final current = communities[index];
    if (current.memberRole == 'owner') {
      throw StateError('مالک گروه/کانال نمی‌تواند با ترک عضویت خارج شود.');
    }
    communities[index] = current.copyWith(
      joined: !current.joined,
      canPost: current.type == CommunityType.group ? !current.joined : false,
      memberRole: current.joined ? null : 'member',
      clearMemberRole: current.joined,
      members: current.joined
          ? (current.members - 1).clamp(0, 1000000)
          : current.members + 1,
    );
    notifyListeners();
  }

  EventAudiencePolicy policyForEvent(String eventId) {
    return eventPolicies[eventId] ??
        EventAudiencePolicy(
          eventId: eventId,
          geographicLevel: 'شهری',
          geographicLabel: profile?.city ?? 'مشهد',
          minAge: 18,
          maxAge: 65,
          genderPolicy: 'عمومی',
          attendanceMode: 'بزرگسال',
          noShowPenalty: 150000,
        );
  }

  ReputationProfile reputationById(String id) {
    return reputations.firstWhere(
      (item) => item.id == id,
      orElse: () => reputations.first,
    );
  }

  Future<void> addVenueType({
    required String title,
    required String group,
    bool familyFriendly = false,
    bool childFriendly = false,
  }) async {
    venueTypes.add(
      VenueType(
        id: 'venue-type-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        group: group,
        familyFriendly: familyFriendly,
        childFriendly: childFriendly,
      ),
    );
    notifyListeners();
  }

  Future<void> addBanner({
    required String title,
    required String subtitle,
    required String placement,
    required String audience,
    bool sponsored = false,
    String? imageUrl,
    String actionLabel = 'مشاهده',
    String actionTarget = 'events',
    int priority = 0,
  }) async {
    final remoteId = await PlatformServices.saveBannerV13(
      title: title,
      subtitle: subtitle,
      placement: placement,
      audience: audience,
      sponsored: sponsored,
      imageUrl: imageUrl,
      actionLabel: actionLabel,
      actionTarget: actionTarget,
      priority: priority,
    );
    banners.insert(
      0,
      BannerItem(
        id: remoteId ?? 'banner-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        subtitle: subtitle,
        placement: placement,
        audience: audience,
        actionLabel: actionLabel,
        actionTarget: actionTarget,
        sponsored: sponsored,
        imageAsset: _bannerAssetPathV27(imageUrl),
        imageUrl: _bannerRemoteUrlV27(imageUrl),
      ),
    );
    notifyListeners();
  }

  void upsertLocalBannerV27(BannerItem item) {
    final index = banners.indexWhere((banner) => banner.id == item.id);
    if (index >= 0) {
      banners[index] = item;
    } else {
      banners.insert(0, item);
    }
    notifyListeners();
  }

  void removeLocalBannerV27(String id) {
    banners.removeWhere((banner) => banner.id == id);
    notifyListeners();
  }

  Future<void> refreshBannersV27() async {
    if (!AppConfig.useSupabase) return;
    final rows = await PlatformServices.fetchBannersV13();
    final parsed = <BannerItem>[];
    for (final row in rows) {
      final placements = (row['banner_placements'] as List?) ?? const [];
      final audienceRules = Map<String, dynamic>.from(
        (row['audience_rules'] as Map?) ?? const <String, dynamic>{},
      );
      for (final rawPlacement in placements) {
        final placement = Map<String, dynamic>.from(rawPlacement as Map);
        parsed.add(BannerItem(
          id: '${row['id']}',
          title: (row['title'] as String?) ?? 'پاتوق',
          subtitle: (row['subtitle'] as String?) ?? '',
          placement: (placement['placement'] as String?) ?? 'home',
          audience: (audienceRules['label'] as String?) ?? 'همه کاربران',
          actionLabel: (row['action_label'] as String?) ?? 'مشاهده',
          actionTarget: (row['action_target'] as String?) ?? 'events',
          sponsored: (row['sponsored'] as bool?) ?? false,
          active: (row['active'] as bool?) ?? true,
          imageAsset: _bannerAssetPathV27(row['media_url']),
          imageUrl: _bannerRemoteUrlV27(row['media_url']),
        ));
      }
    }
    banners
      ..clear()
      ..addAll(parsed);
    notifyListeners();
  }

  Future<void> addCorporateRequest({
    required String title,
    required String city,
    required int people,
    required int budget,
    required bool catering,
  }) async {
    corporateRequests.insert(
      0,
      CorporateRequestItem(
        id: 'corporate-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        city: city,
        people: people,
        budget: budget,
        catering: catering,
        status: 'در انتظار پیشنهاد میزبان‌ها و آژانس‌ها',
      ),
    );
    notifyListeners();
  }

  Future<void> addSponsorship({
    required String sponsorName,
    required String purpose,
    required String eventTitle,
    required int capacity,
    required int unitCost,
  }) async {
    sponsorships.insert(
      0,
      SponsorshipPlan(
        id: 'sponsorship-${DateTime.now().microsecondsSinceEpoch}',
        sponsorName: sponsorName,
        purpose: purpose,
        eventTitle: eventTitle,
        capacity: capacity,
        invited: 0,
        registered: 0,
        unitCost: unitCost,
        status: 'آماده شروع دعوت هدفمند',
      ),
    );
    notifyListeners();
  }

  Future<void> addDiscountCampaign({
    required String title,
    required String code,
    required String audience,
    required int percent,
    required int maxDiscount,
  }) async {
    discountCampaigns.insert(
      0,
      DiscountCampaign(
        id: 'campaign-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        code: code.toUpperCase(),
        audience: audience,
        percent: percent,
        maxDiscount: maxDiscount,
        status: 'فعال',
      ),
    );
    notifyListeners();
  }

  Future<void> refreshDependentsV17({bool notify = true}) async {
    if (!AppConfig.useSupabase || !loggedIn) return;
    final rows = await PlatformServices.fetchMyDependentsV17();
    dependents
      ..clear()
      ..addAll(rows.map((row) => DependentProfile(
        id: '${row['id']}',
        name: '${row['name'] ?? ''}',
        age: (row['age'] as num?)?.toInt() ?? 0,
        relation: '${row['relation'] ?? 'فرزند'}',
      )));
    if (notify) notifyListeners();
  }

  Future<void> addDependent(String name, int age, String relation) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.saveMyDependentV17(
        name: name,
        age: age,
        relation: relation,
      );
      await refreshDependentsV17();
      return;
    }
    dependents.add(
      DependentProfile(
        id: 'dependent-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        age: age,
        relation: relation,
      ),
    );
    notifyListeners();
  }

  Future<void> removeDependent(String dependentId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.deleteMyDependentV17(dependentId);
    }
    dependents.removeWhere((dependent) => dependent.id == dependentId);
    notifyListeners();
  }

  Future<String> reserveWithDependents(
    String eventId, {
    required bool includeSelf,
    required List<String> dependentIds,
    bool waitlistOnly = false,
  }) async {
    final response = await PlatformServices.reserveEventWithDependentsV17(
      eventId: eventId,
      includeSelf: includeSelf,
      dependentIds: dependentIds,
      waitlistOnly: waitlistOnly,
    );
    final status = '${response['status'] ?? 'reserved'}';
    if (status == 'waitlist') {
      waitlistIds.add(eventId);
      reservedIds.remove(eventId);
    } else {
      reservedIds.add(eventId);
      waitlistIds.remove(eventId);
    }
    await _persistSets();
    notifyListeners();
    return status;
  }

  Future<void> refreshEventRequestsV14({bool notify = true}) async {
    if (!AppConfig.useSupabase || !loggedIn) return;
    final rows = await PlatformServices.fetchEventRequestsV14();
    eventRequests
      ..clear()
      ..addAll(rows.map((row) {
        final rawAge = '${row['age_range'] ?? ''}';
        final ageRange = rawAge.replaceFirst('رده سنی پیشنهادی: ', '');
        final rawStatus = '${row['status'] ?? 'pending'}';
        final status = switch (rawStatus) {
          'pending' => 'در انتظار بررسی',
          'reviewing' => 'در حال بررسی',
          'matched' => 'در حال تطبیق با برگزارکننده',
          'converted' => 'به رویداد تبدیل شد',
          'rejected' => 'رد شده',
          _ => rawStatus,
        };
        return EventRequestItem(
          id: '${row['id']}',
          title: '${row['title'] ?? ''}',
          city: '${row['city'] ?? ''}',
          category: '${row['category'] ?? 'سایر'}',
          ageRange: ageRange,
          supporters: (row['supporters'] as num?)?.toInt() ?? 0,
          status: status,
        );
      }));
    if (notify) notifyListeners();
  }

  Future<void> addEventRequest({
    required String title,
    required String city,
    required String category,
    required String ageRange,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.createEventRequestV14(
        title: title,
        city: city,
        category: category,
        ageRange: ageRange,
      );
      await refreshEventRequestsV14(notify: false);
      notifyListeners();
      return;
    }

    eventRequests.insert(
      0,
      EventRequestItem(
        id: 'request-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        city: city,
        category: category,
        ageRange: ageRange,
        supporters: 1,
        status: 'در انتظار بررسی',
      ),
    );
    notifyListeners();
  }

  Future<void> supportEventRequest(String id) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.supportEventRequestV14(id);
      await refreshEventRequestsV14(notify: false);
      notifyListeners();
      return;
    }
    final index = eventRequests.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final current = eventRequests[index];
    eventRequests[index] = EventRequestItem(
      id: current.id,
      title: current.title,
      city: current.city,
      category: current.category,
      ageRange: current.ageRange,
      supporters: current.supporters + 1,
      status: current.status,
    );
    notifyListeners();
  }

  Future<void> addMenuItem({
    required String title,
    required String category,
    required int price,
    required String description,
  }) async {
    venueMenu.add(
      MenuItemModel(
        id: 'menu-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        category: category,
        price: price,
        description: description,
      ),
    );
    notifyListeners();
  }

  int calculateDiscount(String code, int subtotal) {
    final normalized = code.trim().toUpperCase();
    for (final campaign in discountCampaigns) {
      if (campaign.code == normalized && campaign.status == 'فعال') {
        final raw = subtotal * campaign.percent ~/ 100;
        return raw > campaign.maxDiscount ? campaign.maxDiscount : raw;
      }
    }
    return 0;
  }

  int? popularityForEvent(String eventId) => eventPopularity[eventId];

  Future<void> addEventComment(String eventId, String text) async {
    eventComments.insert(
      0,
      EventCommentItem(
        id: 'comment-${DateTime.now().microsecondsSinceEpoch}',
        eventId: eventId,
        author: profile?.name ?? 'کاربر پاتوق',
        text: text,
        createdAt: 'همین الان',
      ),
    );
    notifyListeners();
  }

  Future<void> addFeedback({
    required String eventId,
    required String eventTitle,
    required String targetTitle,
    required String targetType,
    required double score,
    required String comment,
  }) async {
    feedbackEntries.insert(
      0,
      FeedbackEntry(
        id: 'feedback-${DateTime.now().microsecondsSinceEpoch}',
        eventId: eventId,
        eventTitle: eventTitle,
        targetTitle: targetTitle,
        targetType: targetType,
        score: score,
        comment: comment,
      ),
    );
    notifyListeners();
  }

  Future<void> applyNoShowPenalty({
    required int eventCost,
    required int penalty,
  }) async {
    outstandingDebt += eventCost + penalty;
    attendanceReputation = (attendanceReputation - 22).clamp(0, 100).toInt();
    notifyListeners();
  }

  Future<void> settleDebt() async {
    outstandingDebt = 0;
    notifyListeners();
  }

  Future<void> reserve(String eventId) async {
    final status = await PlatformServices.reserveEvent(eventId);
    if (status == 'waitlist') {
      waitlistIds.add(eventId);
      reservedIds.remove(eventId);
    } else {
      reservedIds.add(eventId);
      waitlistIds.remove(eventId);
    }
    await _persistSets();
    notifyListeners();
  }

  Future<void> payAndReserve(String eventId) async {
    if (AppConfig.useSupabase) {
      // A verified payment callback has already finalized the reservation on
      // the server. Calling reserve_event here would reject paid events and
      // could leave the participant's local booking state stale.
      await _syncReservationsFromRemote();
      notifyListeners();
      return;
    }
    final status = await PlatformServices.reserveEvent(eventId);
    paidIds.add(eventId);
    if (status == 'waitlist') {
      waitlistIds.add(eventId);
      reservedIds.remove(eventId);
    } else {
      reservedIds.add(eventId);
      waitlistIds.remove(eventId);
    }
    await _persistSets();
    notifyListeners();
  }

  Future<void> joinWaitlist(String eventId) async {
    final status = await PlatformServices.reserveEvent(
      eventId,
      waitlistOnly: true,
    );
    if (status == 'reserved' || status == 'confirmed') {
      reservedIds.add(eventId);
      waitlistIds.remove(eventId);
    } else {
      waitlistIds.add(eventId);
    }
    await _persistSets();
    notifyListeners();
  }

  Future<void> cancelReservation(String eventId) async {
    // Do not change local state until the server confirms cancellation.
    await PlatformServices.cancelReservation(eventId);
    reservedIds.remove(eventId);
    waitlistIds.remove(eventId);
    paidIds.remove(eventId);
    await _persistSets();
    notifyListeners();
  }

  Future<void> toggleFavorite(String eventId) async {
    final becomingFavorite = !favoriteIds.contains(eventId);
    // Persist remotely first; a failed request must not leave a false local
    // favorite state that looks successful until the next refresh.
    await PlatformServices.setFavorite(eventId, becomingFavorite);
    if (becomingFavorite) {
      favoriteIds.add(eventId);
    } else {
      favoriteIds.remove(eventId);
    }
    await _persistSets();
    notifyListeners();
  }

  Future<void> sendMessage(
    String roomId,
    String text, {
    List<SelectedMedia> media = const [],
  }) async {
    if (AppConfig.useSupabase) {
      final uploadedMedia = <MediaAttachment>[];
      for (final item in media) {
        uploadedMedia.add(
          await MediaService.uploadValidated(item, scope: 'community'),
        );
      }
      final messageId = await PlatformServices.sendMessageV12(
        roomId,
        text,
        mediaIds: uploadedMedia.map((item) => item.id).toList(growable: false),
      );
      if (messageId == null) throw StateError('CHAT_MESSAGE_SEND_FAILED');
      await _refreshChatRoomV12(roomId);
      return;
    }
    final list = chats.putIfAbsent(roomId, () => <ChatMessage>[]);
    final localMedia = <MediaAttachment>[];
    for (final item in media) {
      localMedia.add(
        await MediaService.uploadValidated(item, scope: 'community'),
      );
    }
    list.add(
      ChatMessage(text: text, mine: true, time: _timeNow(), media: localMedia),
    );
    await _persistChats();
    notifyListeners();
  }

  Future<void> editChatMessage(String roomId, String messageId, String text) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.editChatMessageV18(messageId: messageId, text: text);
      await _refreshChatRoomV12(roomId);
      return;
    }
    final rows = chats[roomId] ?? <ChatMessage>[];
    final index = rows.indexWhere((item) => item.id == messageId);
    if (index >= 0) {
      final old = rows[index];
      rows[index] = ChatMessage(id: old.id, userId: old.userId, text: text,
        mine: old.mine, time: old.time, media: old.media, editedAt: DateTime.now().toIso8601String());
      notifyListeners();
    }
  }

  Future<void> deleteChatMessage(String roomId, String messageId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.deleteChatMessageV18(messageId);
      await _refreshChatRoomV12(roomId);
      return;
    }
    final rows = chats[roomId] ?? <ChatMessage>[];
    final index = rows.indexWhere((item) => item.id == messageId);
    if (index >= 0) {
      final old = rows[index];
      rows[index] = ChatMessage(id: old.id, userId: old.userId,
        text: 'این پیام حذف شده است.', mine: old.mine, time: old.time,
        isDeleted: true);
      notifyListeners();
    }
  }

  Future<void> _refreshChatRoomV12(String roomId) async {
    final rows = await PlatformServices.fetchChatRowsV12(roomId);
    final userId = PlatformServices.currentUserId;
    final output = <ChatMessage>[];
    for (final row in rows) {
      final created = DateTime.tryParse('${row['created_at']}');
      final time = created == null
          ? ''
          : '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';
      output.add(
        ChatMessage(
          id: '${row['id']}',
          userId: row['user_id'] as String?,
          text: (row['text'] as String?) ?? '',
          mine: '${row['user_id']}' == userId,
          time: time,
          media: await MediaService.hydrate(row['media'] as List?),
          isDeleted: row['is_deleted'] == true,
          editedAt: row['edited_at']?.toString(),
        ),
      );
    }
    chats[roomId] = output;
    notifyListeners();
  }

  Future<void> startChatRoom(String roomId) async {
    await _chatSubscription?.cancel();
    if (!AppConfig.useSupabase) return;
    await _refreshChatRoomV12(roomId);
    _chatSubscription = PlatformServices.watchMessages(roomId)
        .listen((_) async {
          await _refreshChatRoomV12(roomId);
        });
  }

  Future<void> stopChatRoom() async {
    await _chatSubscription?.cancel();
    _chatSubscription = null;
  }

  List<ChatMessage> roomMessages(String roomId) {
    if (AppConfig.useSupabase) return chats[roomId] ?? const <ChatMessage>[];
    return chats.putIfAbsent(
      roomId,
      () => const [
        ChatMessage(text: 'خوش اومدین 👋', mine: false, time: '۱۸:۰۰'),
      ],
    );
  }

  Future<void> reportContent({
    required String targetType,
    required String targetId,
    String reason = 'گزارش کاربر',
  }) async {
    await PlatformServices.reportContentV12(
      targetType: targetType,
      targetId: targetId,
      reason: reason,
    );
  }

  Future<void> blockUser(String userId) async {
    await PlatformServices.blockUserV12(userId);
    if (AppConfig.useSupabase) {
      await refreshSocialV12();
      for (final roomId in List<String>.from(chats.keys)) {
        final rows = chats[roomId];
        if (rows != null) {
          if (roomId.startsWith('dm:') && rows.any((message) => message.userId == userId)) {
            chats.remove(roomId);
            continue;
          }
          rows.removeWhere((message) => message.userId == userId);
        }
        try { await _refreshChatRoomV12(roomId); } catch (_) {}
      }
      notifyListeners();
    }
  }

  Future<void> unblockUser(String userId) async {
    await PlatformServices.unblockUserV20(userId);
    if (AppConfig.useSupabase) {
      await refreshSocialV12();
      for (final roomId in List<String>.from(chats.keys)) {
        try { await _refreshChatRoomV12(roomId); } catch (_) {}
      }
    }
  }

  /// Count transparent textual overlaps; this is not a compatibility percentage.
  int matchScore(List<String> eventTags) {
    final userTags =
        <String>{
              ...(profile?.interests ?? const <String>[]),
              ...(profile?.personalityTags ?? const <String>[]),
            }
            .map((value) => value.trim().toLowerCase())
            .where((value) => value.isNotEmpty)
            .toSet();
    final normalizedEventTags = eventTags
        .map((value) => value.trim().toLowerCase())
        .where((value) => value.isNotEmpty)
        .toSet();
    if (userTags.isEmpty || normalizedEventTags.isEmpty) return 0;
    return normalizedEventTags
        .where(
          (eventTag) => userTags.any(
            (userTag) =>
                userTag == eventTag ||
                userTag.contains(eventTag) ||
                eventTag.contains(userTag),
          ),
        )
        .length;
  }

  Future<void> setEventPolicy(EventAudiencePolicy policy) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.saveEventPolicyV14(
        eventId: policy.eventId,
        policy: {
          'geographic_level': policy.geographicLevel,
          'geographic_label': policy.geographicLabel,
          'min_age': policy.minAge,
          'max_age': policy.maxAge,
          'gender_policy': policy.genderPolicy,
          'attendance_mode': policy.attendanceMode,
          'sponsored': policy.sponsored,
          'sponsor_name': policy.sponsorName,
          'no_show_penalty': policy.noShowPenalty,
        },
      );
    } else if (AppConfig.useSupabase) {
      throw StateError('EVENT_POLICY_BACKEND_NOT_CONFIGURED');
    }
    eventPolicies[policy.eventId] = policy;
    notifyListeners();
  }

  Future<void> createEvent(PatoghEvent event) async {
    await PlatformServices.createEvent(event);
    if (!AppConfig.useSupabase) {
      events.insert(0, event);
    } else {
      // Draft/submitted events are operational records, not public catalogue
      // entries. They appear in the owner's role dashboard until approved.
      events.removeWhere((item) => item.id == event.id);
    }
    notifyListeners();
  }

  Future<void> _syncReservationsFromRemote() async {
    final statuses = await PlatformServices.fetchMyReservations();
    reservedIds.clear();
    waitlistIds.clear();
    for (final entry in statuses.entries) {
      if (entry.value == 'reserved' || entry.value == 'confirmed') {
        reservedIds.add(entry.key);
      } else if (entry.value == 'waitlist') {
        waitlistIds.add(entry.key);
      }
    }
    await _persistSets();
  }

  void _loadLocalSets() {
    reservedIds
      ..clear()
      ..addAll(_prefs?.getStringList('reserved_ids') ?? <String>[]);
    waitlistIds
      ..clear()
      ..addAll(_prefs?.getStringList('waitlist_ids') ?? <String>[]);
    favoriteIds
      ..clear()
      ..addAll(_prefs?.getStringList('favorite_ids') ?? <String>[]);
    paidIds
      ..clear()
      ..addAll(_prefs?.getStringList('paid_ids') ?? <String>[]);
  }

  void _loadLocalChats() {
    final chatRaw = _prefs?.getString('chats');
    if (chatRaw == null || chatRaw.isEmpty) return;
    final decoded = Map<String, dynamic>.from(jsonDecode(chatRaw) as Map);
    for (final entry in decoded.entries) {
      chats[entry.key] = (entry.value as List)
          .map(
            (item) =>
                ChatMessage.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
    }
  }

  void _loadCustomCategories() {
    final raw = _prefs?.getString('custom_categories');
    if (raw == null || raw.isEmpty) return;

    final stored = (jsonDecode(raw) as List)
        .map(
          (item) =>
              PatoghCategory.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();

    for (final category in stored) {
      final index = categories.indexWhere((item) => item.id == category.id);
      if (index == -1) {
        categories.add(category);
      } else {
        categories[index] = category;
      }
    }

    categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  void _loadLocalTimelineV14() {
    final postsRaw = _prefs?.getString('timeline_posts_v14');
    if (postsRaw != null && postsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(postsRaw) as List;
        final stored = decoded
            .map(
              (item) =>
                  TimelinePost.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList();
        timelinePosts
          ..clear()
          ..addAll(stored);
      } catch (_) {
        // Keep baked demo data when an old/corrupt local cache cannot be read.
      }
    }

    final commentsRaw = _prefs?.getString('timeline_comments_v14');
    if (commentsRaw != null && commentsRaw.isNotEmpty) {
      try {
        final decoded = Map<String, dynamic>.from(
          jsonDecode(commentsRaw) as Map,
        );
        timelineComments.clear();
        for (final entry in decoded.entries) {
          timelineComments[entry.key] = (entry.value as List)
              .map(
                (item) => TimelineComment.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ),
              )
              .toList(growable: true);
        }
      } catch (_) {
        timelineComments.clear();
      }
    }

    _demoSharedPostIds
      ..clear()
      ..addAll(
        _prefs?.getStringList('timeline_shared_post_ids_v14') ??
            const <String>[],
      );
  }

  Future<void> _persistLocalTimelineV14() async {
    if (AppConfig.useSupabase) return;
    await _prefs?.setString(
      'timeline_posts_v14',
      jsonEncode(timelinePosts.map((post) => post.toJson()).toList()),
    );

    final encodedComments = <String, dynamic>{};
    for (final entry in timelineComments.entries) {
      encodedComments[entry.key] = entry.value
          .map((comment) => comment.toJson())
          .toList();
    }
    await _prefs?.setString(
      'timeline_comments_v14',
      jsonEncode(encodedComments),
    );
    await _prefs?.setStringList(
      'timeline_shared_post_ids_v14',
      _demoSharedPostIds.toList(),
    );
  }

  String _timelineTime(dynamic raw) {
    final value = raw?.toString();
    if (value == null || value.isEmpty) return 'آنلاین';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;

    final now = DateTime.now();
    final local = parsed.toLocal();
    final diff = now.difference(local);
    if (diff.isNegative || diff.inMinutes < 1) return 'همین الان';
    if (diff.inMinutes < 60) return '${diff.inMinutes} دقیقه پیش';
    if (diff.inHours < 24) return '${diff.inHours} ساعت پیش';
    if (diff.inDays < 7) return '${diff.inDays} روز پیش';

    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}/$month/$day';
  }

  Future<void> _persistRoles() async {
    await _prefs?.setStringList(
      'enabled_roles',
      enabledRoles.map((role) => role.key).toList(),
    );
    await _prefs?.setString('active_role', activeRole.key);
  }

  Future<void> _persistProfile() async {
    final current = profile;
    if (current == null) return;
    await _prefs?.setString('profile', jsonEncode(current.toJson()));
  }

  Future<void> _persistSets() async {
    await _prefs?.setStringList('reserved_ids', reservedIds.toList());
    await _prefs?.setStringList('waitlist_ids', waitlistIds.toList());
    await _prefs?.setStringList('favorite_ids', favoriteIds.toList());
    await _prefs?.setStringList('paid_ids', paidIds.toList());
  }

  Future<void> _persistChats() async {
    final encoded = <String, dynamic>{};
    for (final entry in chats.entries) {
      encoded[entry.key] = entry.value
          .map((message) => message.toJson())
          .toList();
    }
    await _prefs?.setString('chats', jsonEncode(encoded));
  }

  Future<void> _persistCategories() async {
    await _prefs?.setString(
      'custom_categories',
      jsonEncode(categories.map((category) => category.toJson()).toList()),
    );
  }

  String _timeNow() {
    final now = DateTime.now();
    final hour = now.hour.toString().padLeft(2, '0');
    final minute = now.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

final AppState appState = AppState();
