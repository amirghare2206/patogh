import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/chat_message.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/models/user_profile.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/services/media_service.dart';
import 'package:patogh/models/v10_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

@pragma('vm:entry-point')
Future<void> patoghFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(options: AppConfig.firebaseOptions);
  }
}

class PaymentStartResult {
  final String? url;
  final String? reference;
  final String? intentId;
  final int? amount;
  final bool demo;

  const PaymentStartResult({this.url, this.reference, this.intentId, this.amount, this.demo = false});
}

class PlatformServices {
  static bool _initialized = false;
  static RealtimeChannel? _sharedChangesChannel;
  static StreamSubscription<String>? _pushTokenRefreshSubscription;
  static bool _pushRegistrationPaused = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    AppConfig.ensureProductionReady();

    if (AppConfig.useSupabase) {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        publishableKey: AppConfig.supabaseAnonKey,
      );
    }

    if (AppConfig.useFirebase) {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: AppConfig.firebaseOptions);
      }
      if (!kIsWeb) {
        FirebaseMessaging.onBackgroundMessage(
          patoghFirebaseMessagingBackgroundHandler,
        );
      }
    }

    _initialized = true;
  }

  static SupabaseClient? get _supabase =>
      AppConfig.useSupabase ? Supabase.instance.client : null;

  static String? get currentUserId => _supabase?.auth.currentUser?.id;

  static bool get hasRemoteSession => currentUserId != null;

  /// Subscribe to shared Staging/Production tables so other installations see
  /// remote changes without requiring a manual pull-to-refresh.
  /// Subscribe directly only to public/safe tables in supabase_realtime.
  /// RPC-only business tables use the non-sensitive module_sync_pulses_v14
  /// signal; clients then reload their own authorized RPC views.
  static Future<void> subscribeToSharedData(
    void Function(String table) onChange, {
    void Function()? onRoleChange,
  }) async {
    final client = _supabase;
    if (client == null) return;
    await _sharedChangesChannel?.unsubscribe();

    final channel = client.channel(
      'patogh-shared-data-${currentUserId ?? 'guest'}',
    );

    const tables = <String>[
      'profiles',
      'dependents',
      'dependent_pickup_people',
      'reservations',
      'timeline_posts',
      'user_blocks',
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
      'notifications',
      'social_links',
      'user_roles',
      'role_requests',
      'game_rooms',
      'game_room_players',
      'game_room_states',
    ];

    for (final table in tables) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) {
          onChange(table);
          if (table == 'user_roles' || table == 'role_requests') {
            onRoleChange?.call();
          }
        },
      );
    }

    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'module_sync_pulses_v14',
      callback: (payload) {
        final moduleKey =
            payload.newRecord['module_key']?.toString() ??
            payload.oldRecord['module_key']?.toString();
        if (moduleKey == null) return;
        onChange(moduleKey);
        if (moduleKey == 'roles') onRoleChange?.call();
      },
    );

    _sharedChangesChannel = channel;
    channel.subscribe();
  }

  static Future<void> unsubscribeFromSharedData() async {
    final channel = _sharedChangesChannel;
    _sharedChangesChannel = null;
    if (channel != null) await channel.unsubscribe();
  }

  static String normalizeIranPhone(String input) {
    final phone = input.replaceAll(' ', '').replaceAll('-', '');
    if (phone.startsWith('+98')) return phone;
    if (phone.startsWith('0098')) return '+${phone.substring(2)}';
    if (phone.startsWith('09')) return '+98${phone.substring(1)}';
    return phone;
  }

  static Future<void> requestOtp(String phone) async {
    if (!AppConfig.useSupabase) {
      if (AppConfig.isProduction) {
        throw StateError('AUTH_BACKEND_NOT_CONFIGURED');
      }
      return;
    }
    if (AppConfig.useStagingAnonymousAuth) return;
    await _supabase!.auth.signInWithOtp(phone: normalizeIranPhone(phone));
  }

  static Future<void> verifyOtp(String phone, String code) async {
    if (!AppConfig.useSupabase) {
      if (AppConfig.isProduction) {
        throw StateError('AUTH_BACKEND_NOT_CONFIGURED');
      }
      if (code != '1234') {
        throw Exception('کد آزمایشی صحیح 1234 است.');
      }
      return;
    }

    if (AppConfig.useStagingAnonymousAuth) {
      if (code != '1234') {
        throw Exception('کد تست چندکاربره 1234 است.');
      }

      final normalizedPhone = normalizeIranPhone(phone);
      final currentUser = _supabase!.auth.currentUser;
      final currentTesterPhone = currentUser?.userMetadata?['tester_phone']
          ?.toString();

      if (currentUser == null || currentTesterPhone != normalizedPhone) {
        if (currentUser != null) {
          await _supabase!.auth.signOut();
        }
        await _supabase!.auth.signInAnonymously(
          data: {'tester_phone': normalizedPhone},
        );
      }

      await _supabase!.rpc(
        'ensure_profile_v12',
        params: {'p_phone': normalizedPhone},
      );
      return;
    }

    await _supabase!.auth.verifyOTP(
      phone: normalizeIranPhone(phone),
      token: code,
      type: OtpType.sms,
    );
  }

  static Future<void> signOut() async {
    if (!AppConfig.useSupabase) return;
    _pushRegistrationPaused = true;

    try {
      await unregisterCurrentPushToken();
    } catch (error) {
      debugPrint('Push token cleanup skipped during sign out: $error');
    }

    // Staging keeps its anonymous auth identity, but the signed-out tester
    // must not remain subscribed to account-specific push notifications.
    if (AppConfig.useStagingAnonymousAuth) return;
    await _supabase!.auth.signOut();
  }

  static Future<UserProfile?> loadProfile() async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) return null;

    final row = await _supabase!
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();

    if (row == null) return null;
    if ((row['onboarding_completed'] as bool?) != true) return null;

    return UserProfile(
      name: (row['name'] as String?) ?? 'کاربر پاتوق',
      age: (row['age'] as num?)?.toInt() ?? 25,
      city: (row['city'] as String?) ?? 'مشهد',
      province: (row['province'] as String?) ?? '',
      interests: List<String>.from(
        (row['interests'] as List?) ?? const <String>[],
      ),
      avatarUrl: (row['avatar_url'] as String?) ?? '',
      education: (row['education'] as String?) ?? '',
      maritalStatus: (row['marital_status'] as String?) ?? '',
      hasChildren: row['has_children'] as bool?,
      militaryStatus: (row['military_status'] as String?) ?? '',
      personalityType: (row['personality_type'] as String?) ?? '',
      leisureStyle: (row['leisure_style'] as String?) ?? '',
      personalityTags: List<String>.from(
        (row['personality_tags'] as List?) ?? const <String>[],
      ),
      personalityAnswers: Map<String, String>.from(
        (row['personality_answers'] as Map?) ?? const <String, String>{},
      ),
      showAge: (row['show_age'] as bool?) ?? true,
      allowChat: (row['allow_chat'] as bool?) ?? true,
      role: UserRoleX.fromKey(row['role'] as String?),
    );
  }

  /// Save a profile picture to Supabase Storage for shared Staging/Production
  /// profiles. Demo mode stores a compact data URI in the local profile only.
  static Future<String> saveProfileAvatar({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (bytes.isEmpty) throw ArgumentError('Profile image is empty.');

    final client = _supabase;
    final userId = currentUserId;
    if (client == null) {
      return 'data:$mimeType;base64,${base64Encode(bytes)}';
    }
    if (userId == null) {
      throw StateError('برای ذخیره عکس، ابتدا باید وارد حساب شوی.');
    }

    final rawExtension = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : 'jpg';
    final extension =
        const {'jpg', 'jpeg', 'png', 'webp'}.contains(rawExtension)
        ? rawExtension
        : 'jpg';
    final objectPath =
        '$userId/avatar-${DateTime.now().microsecondsSinceEpoch}.$extension';

    await client.storage
        .from('profile-avatars')
        .uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );
    return client.storage.from('profile-avatars').getPublicUrl(objectPath);
  }

  static Future<void> saveProfile(
    UserProfile profile, {
    String? province,
    bool acceptTerms = false,
  }) async {
    if (!AppConfig.useSupabase) return;
    final client = _supabase;
    final userId = currentUserId;
    if (client == null || userId == null) {
      throw StateError('PROFILE_SAVE_REQUIRES_AUTHENTICATED_SESSION');
    }

    final resolvedProvince = (province ?? profile.province).trim();
    final payload = <String, dynamic>{
      'name': profile.name,
      'age': profile.age,
      'province': resolvedProvince,
      'city': profile.city,
      'interests': profile.interests,
      'education': profile.education,
      'marital_status': profile.maritalStatus,
      'has_children': profile.hasChildren,
      'military_status': profile.militaryStatus,
      'personality_type': profile.personalityType,
      'leisure_style': profile.leisureStyle,
      'personality_tags': profile.personalityTags,
      'personality_answers': profile.personalityAnswers,
      'show_age': profile.showAge,
      'allow_chat': profile.allowChat,
    };
    if (profile.avatarUrl.startsWith('http')) {
      payload['avatar_url'] = profile.avatarUrl;
    }
    final result = await client.rpc(
      'save_my_profile_v17',
      params: {
        'p_profile': payload,
        'p_accept_terms': acceptTerms,
      },
    );
    if (result is! Map || result['saved'] != true) {
      throw StateError('PROFILE_SAVE_NOT_CONFIRMED');
    }
  }

  static Future<List<Map<String, dynamic>>> fetchMyDependentsV17() async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای دریافت افراد تحت سرپرستی باید وارد حساب شوی.');
    }
    final result = await client.rpc('list_my_dependents_v17');
    if (result is! List) throw StateError('DEPENDENTS_RESPONSE_INVALID');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> saveMyDependentV17({
    String? dependentId,
    required String name,
    required int age,
    required String relation,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای ذخیره فرد تحت سرپرستی باید وارد حساب شوی.');
    }
    final result = await client.rpc('save_my_dependent_v17', params: {
      'p_dependent_id': dependentId,
      'p_name': name,
      'p_age': age,
      'p_relation': relation,
    });
    if (result == null) throw StateError('DEPENDENT_SAVE_NOT_CONFIRMED');
    return result.toString();
  }

  static Future<void> deleteMyDependentV17(String dependentId) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای حذف فرد تحت سرپرستی باید وارد حساب شوی.');
    }
    await client.rpc('delete_my_dependent_v17', params: {
      'p_dependent_id': dependentId,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyDependentPickupPeopleV17(
    String dependentId,
  ) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای دریافت افراد مجاز تحویل باید وارد حساب شوی.');
    }
    final result = await client.rpc(
      'list_my_dependent_pickup_people_v17',
      params: {'p_dependent_id': dependentId},
    );
    if (result is! List) throw StateError('PICKUP_PEOPLE_RESPONSE_INVALID');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> saveMyDependentPickupPersonV17({
    required String dependentId,
    required String name,
    required String relation,
    required String phone,
    String? contactId,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای ذخیره فرد مجاز تحویل باید وارد حساب شوی.');
    }
    await client.rpc('save_my_dependent_pickup_person_v17', params: {
      'p_dependent_id': dependentId,
      'p_name': name,
      'p_relation': relation,
      'p_phone': phone,
      'p_contact_id': contactId,
    });
  }

  static Future<void> deleteMyDependentPickupPersonV17(
    String contactId,
  ) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای حذف فرد مجاز تحویل باید وارد حساب شوی.');
    }
    await client.rpc('delete_my_dependent_pickup_person_v17', params: {
      'p_contact_id': contactId,
    });
  }

  static Future<Map<String, dynamic>> reserveEventWithDependentsV17({
    required String eventId,
    required bool includeSelf,
    required List<String> dependentIds,
    bool waitlistOnly = false,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای رزرو رویداد باید وارد حساب شوی.');
    }
    final result = await client.rpc('reserve_event_with_dependents_v17', params: {
      'p_event_id': eventId,
      'p_include_self': includeSelf,
      'p_dependent_ids': dependentIds,
      'p_waitlist_only': waitlistOnly,
    });
    if (result is! Map) throw StateError('RESERVATION_RESPONSE_INVALID');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchMySocialLinksV14() async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      throw StateError('برای دریافت شبکه‌های اجتماعی باید وارد حساب شوی.');
    }
    final rows = await _supabase!
        .from('social_links')
        .select('id,user_id,platform,handle_or_url,visibility,is_verified,created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return (rows as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchVisibleSocialLinksV14(
    String userId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده لینک‌های عمومی باید وارد حساب شوی.');
    }
    final rows = await _supabase!
        .from('visible_social_links_v14')
        .select('id,user_id,platform,handle_or_url,visibility,is_verified,created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return (rows as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> createSocialLinkV14({
    required String platform,
    required String handleOrUrl,
    required String visibility,
  }) async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      throw StateError('برای ذخیره شبکه اجتماعی باید وارد حساب شوی.');
    }
    final cleanPlatform = platform.trim();
    final cleanValue = handleOrUrl.trim();
    const allowedVisibility = {'public', 'shared_event', 'circle', 'mutual', 'private'};
    if (cleanPlatform.isEmpty || cleanPlatform.length > 50) {
      throw ArgumentError('نام شبکه اجتماعی باید بین ۱ تا ۵۰ نویسه باشد.');
    }
    if (cleanValue.isEmpty || cleanValue.length > 500) {
      throw ArgumentError('نشانی یا شناسه شبکه اجتماعی معتبر نیست.');
    }
    if (!allowedVisibility.contains(visibility)) {
      throw ArgumentError('سطح دسترسی شبکه اجتماعی معتبر نیست.');
    }
    final row = await _supabase!
        .from('social_links')
        .insert({
          'user_id': userId,
          'platform': cleanPlatform,
          'handle_or_url': cleanValue,
          'visibility': visibility,
        })
        .select('id')
        .single();
    return row['id'].toString();
  }

  static Future<void> updateSocialLinkVisibilityV14({
    required String id,
    required String visibility,
  }) async {
    final userId = currentUserId;
    const allowedVisibility = {'public', 'shared_event', 'circle', 'mutual', 'private'};
    if (!AppConfig.useSupabase || userId == null) {
      throw StateError('برای تغییر سطح دسترسی باید وارد حساب شوی.');
    }
    if (!allowedVisibility.contains(visibility)) {
      throw ArgumentError('سطح دسترسی شبکه اجتماعی معتبر نیست.');
    }
    final row = await _supabase!
        .from('social_links')
        .update({'visibility': visibility})
        .eq('id', id)
        .eq('user_id', userId)
        .select('id')
        .maybeSingle();
    if (row == null) throw StateError('لینک پیدا نشد یا اجازه ویرایش آن را نداری.');
  }

  static Future<void> deleteSocialLinkV14(String id) async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      throw StateError('برای حذف لینک باید وارد حساب شوی.');
    }
    final row = await _supabase!
        .from('social_links')
        .delete()
        .eq('id', id)
        .eq('user_id', userId)
        .select('id')
        .maybeSingle();
    if (row == null) throw StateError('لینک پیدا نشد یا اجازه حذف آن را نداری.');
  }

  // Calendar and personal occasions are server-authoritative in connected
  // environments. Reminder rows are durable queue entries; delivery requires
  // the separately configured scheduler/Push provider.
  static Future<List<Map<String, dynamic>>> fetchCalendarOccasionsV14({
    DateTime? from,
    DateTime? to,
    List<String>? layers,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت تقویم مشترک باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'list_calendar_occasions_v14',
      params: {
        'p_from': (from ?? DateTime.now()).toUtc().toIso8601String(),
        'p_to': (to ?? DateTime.now().add(const Duration(days: 400)))
            .toUtc()
            .toIso8601String(),
        'p_layers': layers,
      },
    );
    if (result is! List) throw StateError('پاسخ تقویم معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchPersonalOccasionsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت مناسبت‌های شخصی باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_personal_occasions_v14');
    if (result is! List) throw StateError('فهرست مناسبت‌های شخصی معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchPrivateEventsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت مراسم خصوصی باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_private_events_v14');
    if (result is! List) throw StateError('فهرست مراسم خصوصی معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchEventInvitationsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت دعوت‌نامه‌ها باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_event_invitations_v14');
    if (result is! List) throw StateError('فهرست دعوت‌نامه‌ها معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> createPrivateEventV14({
    required String title,
    required String eventType,
    required String dateLabel,
    required String locationLabel,
    String? invitationMessage,
    bool allowPlusOne = false,
    int plusOneLimit = 0,
    bool hostCoversHostingCost = true,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ساخت مراسم باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'create_private_event_v14',
      params: {
        'p_title': title,
        'p_event_type': eventType,
        'p_date_label': dateLabel,
        'p_location_label': locationLabel,
        'p_invitation_message': invitationMessage,
        'p_allow_plus_one': allowPlusOne,
        'p_plus_one_limit': plusOneLimit,
        'p_host_covers_hosting_cost': hostCoversHostingCost,
      },
    );
    if (result == null) throw StateError('ساخت مراسم تأیید نشد.');
    return result.toString();
  }

  static Future<Map<String, dynamic>> invitePrivateEventGuestV14({
    required String eventId,
    required String phone,
    int plusOneLimit = 0,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دعوت مهمان باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'invite_private_event_guest_v14',
      params: {
        'p_event_id': eventId,
        'p_phone': phone,
        'p_plus_one_limit': plusOneLimit,
      },
    );
    if (result is! Map) throw StateError('ثبت دعوت‌نامه معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<int> invitePrivateEventCircleV14({
    required String eventId,
    required String circleId,
    int plusOneLimit = 0,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دعوت اعضای حلقه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'invite_private_event_circle_v14',
      params: {
        'p_event_id': eventId,
        'p_circle_id': circleId,
        'p_plus_one_limit': plusOneLimit,
      },
    );
    if (result is! num) throw StateError('تعداد دعوت‌های حلقه معتبر نیست.');
    return result.toInt();
  }

  static Future<void> respondEventInvitationV14({
    required String invitationId,
    required String status,
    int plusOneCount = 0,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای پاسخ به دعوت‌نامه باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'respond_private_event_invitation_v14',
      params: {
        'p_invitation_id': invitationId,
        'p_status': status,
        'p_plus_one_count': plusOneCount,
      },
    );
  }

  static Future<void> revokeEventInvitationV14(String invitationId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای لغو دعوت‌نامه باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'revoke_event_invitation_v14',
      params: {'p_invitation_id': invitationId},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchMemoryCapsulesV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت کپسول‌های خاطره باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_memory_capsules_v14');
    if (result is! List) throw StateError('فهرست کپسول‌های خاطره معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchEventMemoriesV14(
    String eventId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت خاطرات باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'list_event_memories_v14',
      params: {'p_event_id': eventId},
    );
    if (result is! List) throw StateError('فهرست خاطرات معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> createEventMemoryV14({
    required String eventId,
    required String memoryType,
    String? body,
    String? mediaAssetId,
    required String visibility,
    required int retentionDays,
    required bool keepPersonalCopy,
    required bool sharedToTimeline,
    String? circleId,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت خاطره باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'create_event_memory_v14',
      params: {
        'p_event_id': eventId,
        'p_memory_type': memoryType,
        'p_body': body,
        'p_media_asset_id': mediaAssetId,
        'p_visibility': visibility,
        'p_retention_days': retentionDays,
        'p_keep_personal_copy': keepPersonalCopy,
        'p_shared_to_timeline': sharedToTimeline,
        'p_circle_id': circleId,
      },
    );
    if (result == null) throw StateError('ثبت خاطره تأیید نشد.');
    return result.toString();
  }

  static Future<void> setAnniversarySubscriptionV14({
    required String eventId,
    required bool enabled,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تنظیم یادآور سالگرد باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'set_anniversary_subscription_v14',
      params: {'p_event_id': eventId, 'p_enabled': enabled},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchMyCirclesV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت حلقه‌ها باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_my_circles_v14');
    if (result is! List) throw StateError('فهرست حلقه‌ها معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> createCircleV14(String title) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ساخت حلقه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'create_circle_v14',
      params: {'p_title': title.trim()},
    );
    if (result == null) throw StateError('ساخت حلقه تأیید نشد.');
    return result.toString();
  }

  static Future<void> inviteCircleMemberV14({
    required String circleId,
    required String phone,
    String? relationLabel,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دعوت عضو باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'invite_circle_member_v14',
      params: {
        'p_circle_id': circleId,
        'p_phone': phone.trim(),
        'p_relation_label': relationLabel?.trim(),
      },
    );
  }

  static Future<void> respondCircleInvitationV14({
    required String circleId,
    required bool accept,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای پاسخ به دعوت باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'respond_circle_invitation_v14',
      params: {'p_circle_id': circleId, 'p_accept': accept},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchCircleMembersV14(
    String circleId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت اعضای حلقه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'list_circle_members_v14',
      params: {'p_circle_id': circleId},
    );
    if (result is! List) throw StateError('فهرست اعضای حلقه معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchMyCircleMembershipsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت عضویت‌های حلقه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_my_circle_memberships_v14');
    if (result is! List) throw StateError('فهرست عضویت‌های حلقه معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> setCircleOccasionNotificationPreferenceV14({
    required String circleId,
    required bool enabled,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تغییر تنظیمات حلقه باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'set_circle_occasion_notification_preference_v14',
      params: {'p_circle_id': circleId, 'p_enabled': enabled},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchSportsSeasonalEventsV14({
    DateTime? from,
    DateTime? to,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت رویدادهای ورزشی باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'list_sports_seasonal_events_v14',
      params: {
        'p_from': (from ?? DateTime.now()).toUtc().toIso8601String(),
        'p_to': (to ?? DateTime.now().add(const Duration(days: 400)))
            .toUtc()
            .toIso8601String(),
      },
    );
    if (result is! List) throw StateError('فهرست رویدادهای ورزشی معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchCalendarSourcesV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت منابع تقویم باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_calendar_sources_v14');
    if (result is! List) throw StateError('فهرست منابع تقویم معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> upsertCalendarSourceV14({
    required String sourceKey,
    required String title,
    required String sourceType,
    required String providerName,
    required String feedProvider,
    String? feedUrl,
    Map<String, dynamic> feedConfig = const <String, dynamic>{},
    bool feedEnabled = false,
    int syncIntervalMinutes = 1440,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مدیریت منابع تقویم باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'upsert_calendar_source_v14',
      params: {
        'p_source_key': sourceKey,
        'p_title': title,
        'p_source_type': sourceType,
        'p_provider_name': providerName,
        'p_feed_provider': feedProvider,
        'p_feed_url': feedUrl,
        'p_feed_config': feedConfig,
        'p_feed_enabled': feedEnabled,
        'p_sync_interval_minutes': syncIntervalMinutes,
      },
    );
    if (result == null) throw StateError('ذخیره منبع تقویم تأیید نشد.');
    return result.toString();
  }

  static Future<String> createPersonalOccasionV14({
    required String title,
    required String occasionType,
    required DateTime eventDate,
    required String visibility,
    required bool repeatsYearly,
    required bool suggestEvents,
    required bool notifyAudience,
    required List<int> reminderOffsets,
    String? circleId,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ذخیره مناسبت شخصی باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'create_personal_occasion_v14',
      params: {
        'p_title': title.trim(),
        'p_occasion_type': occasionType.trim(),
        'p_event_date': eventDate.toIso8601String().substring(0, 10),
        'p_visibility': visibility,
        'p_repeats_yearly': repeatsYearly,
        'p_suggest_events': suggestEvents,
        'p_notify_audience': notifyAudience,
        'p_reminder_offsets': reminderOffsets,
        'p_circle_id': circleId,
      },
    );
    if (result == null) throw StateError('ثبت مناسبت تأیید نشد.');
    return result.toString();
  }

  static Future<int> schedulePersonalOccasionRemindersV14({
    required String occasionId,
    required List<int> reminderOffsets,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تنظیم یادآور باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'schedule_personal_occasion_reminders_v14',
      params: {
        'p_personal_occasion_id': occasionId,
        'p_reminder_offsets': reminderOffsets,
      },
    );
    return (result as num?)?.toInt() ?? 0;
  }

  static Future<List<Map<String, dynamic>>> fetchOccasionRemindersV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت یادآورها باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_occasion_reminders_v14');
    if (result is! List) throw StateError('فهرست یادآورها معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<bool> deletePersonalOccasionV14(String occasionId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای حذف مناسبت باید وارد حساب شوی.');
    }
    return await _supabase!.rpc(
      'delete_personal_occasion_v14',
      params: {'p_personal_occasion_id': occasionId},
    ) == true;
  }

  static Future<List<Map<String, dynamic>>> fetchEventOpportunitiesV14({
    int limit = 30,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت فرصت‌ها باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'list_event_opportunities_v14',
      params: {'p_limit': limit.clamp(1, 100).toInt()},
    );
    if (result is! List) throw StateError('فهرست فرصت‌ها معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<bool> reviewMemorialV14({
    required String memorialId,
    required String decision,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای بررسی مموریال باید وارد حساب ادمین شوی.');
    }
    return await _supabase!.rpc(
      'review_memorial_v14',
      params: {
        'p_memorial_id': memorialId,
        'p_decision': decision,
      },
    ) == true;
  }

  // Memorial data is stored server-side in connected environments. The
  // database RPCs enforce visibility and ownership; clients never write tables
  // directly.
  static Future<List<Map<String, dynamic>>> fetchMemorialsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت مموریال‌های مشترک باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_memorials_v14');
    if (result is! List) throw StateError('پاسخ مموریال‌ها معتبر نیست.');
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> createMemorialV14({
    required String personName,
    required String lifeLabel,
    required String relationLabel,
    required String anniversaryLabel,
    required String visibility,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ایجاد مموریال مشترک باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'create_memorial_v14',
      params: {
        'p_person_name': personName.trim(),
        'p_life_label': lifeLabel.trim(),
        'p_relation_label': relationLabel.trim(),
        'p_anniversary_label': anniversaryLabel.trim(),
        'p_visibility': visibility,
      },
    );
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchMemorialMessagesV14(
    String memorialId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت پیام‌ها باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'list_memorial_messages_v14',
      params: {'p_memorial_id': memorialId},
    );
    if (result is! List) throw StateError('پاسخ پیام‌های یادبود معتبر نیست.');
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> addMemorialMessageV14({
    required String memorialId,
    required String text,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت پیام یادبود باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'add_memorial_message_v14',
      params: {'p_memorial_id': memorialId, 'p_message': text.trim()},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchSuggestedProfilesV14({
    int limit = 20,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final rows = await _supabase!.rpc(
      'list_suggested_profiles_v14',
      params: {'p_limit': limit.clamp(1, 50)},
    );
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> discoverExperiencesV14({
    String? query,
    String? city,
    int? maxPrice,
    int limit = 20,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای کشف تجربه‌های واقعی باید به حساب Staging وارد شوی.');
    }
    final result = await _supabase!.rpc(
      'discover_experiences_v14',
      params: {
        'p_query': query?.trim(),
        'p_city': city?.trim().isEmpty == true ? null : city?.trim(),
        'p_max_price': maxPrice,
        'p_limit': limit.clamp(1, 30).toInt(),
      },
    );
    if (result is! List) throw StateError('پاسخ موتور کشف معتبر نیست.');
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> recordDiscoveryInteractionV14({
    required String entityType,
    required String entityId,
    required String action,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت تعامل باید وارد حساب کاربری شوی.');
    }
    await _supabase!.rpc(
      'record_discovery_interaction_v14',
      params: {
        'p_entity_type': entityType,
        'p_entity_id': entityId,
        'p_action': action,
      },
    );
  }

  static Future<Map<String, dynamic>> askPatoghAssistantV14({
    required String query,
    String? city,
    int? maxPrice,
    bool allowAiProcessing = false,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('دستیار پاتوق برای دریافت داده واقعی به ورود Staging نیاز دارد.');
    }
    final response = await _supabase!.functions.invoke(
      'patogh-assistant',
      body: {
        'query': query.trim(),
        'city': city?.trim().isEmpty == true ? null : city?.trim(),
        'max_price': maxPrice,
        'allow_ai_processing': allowAiProcessing,
      },
    );
    if (response.data is! Map) throw StateError('پاسخ دستیار پاتوق معتبر نیست.');
    return Map<String, dynamic>.from(response.data as Map);
  }

  static Future<List<Map<String, dynamic>>> fetchGameRoomsV14({
    required String gameType,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final rows = await _supabase!.rpc(
      'list_game_rooms_v14',
      params: {'p_game_type': gameType},
    );
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<Map<String, dynamic>> createGameRoomV14({
    required String gameType,
    required int maxPlayers,
    required bool isPrivate,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ساخت اتاق مشترک، ورود به Staging لازم است.');
    }
    final row = await _supabase!.rpc(
      'create_game_room_v14',
      params: {
        'p_game_type': gameType,
        'p_max_players': maxPlayers,
        'p_is_private': isPrivate,
      },
    );
    return Map<String, dynamic>.from(row as Map);
  }

  static Future<Map<String, dynamic>> joinGameRoomV14(String roomCode) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ورود به اتاق مشترک، ورود به Staging لازم است.');
    }
    final row = await _supabase!.rpc(
      'join_game_room_v14',
      params: {'p_room_code': roomCode.trim()},
    );
    return Map<String, dynamic>.from(row as Map);
  }

  static Future<bool> leaveGameRoomV14(String roomId) async {
    if (!AppConfig.useSupabase || currentUserId == null) return false;
    final result = await _supabase!.rpc(
      'leave_game_room_v14',
      params: {'p_room_id': roomId},
    );
    return result == true;
  }

  static Future<Map<String, dynamic>> getGameStateV14(String roomCode) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت وضعیت بازی باید به Staging وارد شده باشی.');
    }
    final result = await _supabase!.rpc(
      'get_game_state_v14',
      params: {'p_room_code': roomCode.trim()},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>> submitGameActionV14({
    required String roomCode,
    required Map<String, dynamic> action,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای حرکت در بازی باید به Staging وارد شده باشی.');
    }
    final result = await _supabase!.rpc(
      'submit_game_action_v14',
      params: {'p_room_code': roomCode.trim(), 'p_action': action},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Fetches operational data for one currently active professional role.
  /// Ownership and role authorization are enforced by the database RPC.
  static Future<Map<String, dynamic>> fetchMyRoleOperationsV14(String role) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده داشبورد عملیاتی باید وارد حساب کاربری شوی.');
    }
    final result = await _supabase!.rpc(
      'get_my_role_operations_v24',
      params: {'p_role': role},
    );
    if (result is! Map) throw StateError('پاسخ داشبورد عملیاتی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> createProfessionalEventV14({
    required PatoghEvent event,
    required Map<String, dynamic> policy,
    required String role,
    required String eventMode,
    String? venueId,
    String? venueSpaceId,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت رویداد باید به حساب Staging متصل باشی.');
    }
    final remoteEvent = event.toRemoteMap(hostId: currentUserId);
    if (venueId != null && venueId.isNotEmpty) remoteEvent['venue_id'] = venueId;
    if (venueSpaceId != null && venueSpaceId.isNotEmpty) remoteEvent['venue_space_id'] = venueSpaceId;
    final result = await _supabase!.rpc(
      'create_professional_event_v14',
      params: {
        'p_event': remoteEvent,
        'p_policy': policy,
        'p_role': role,
        'p_event_mode': eventMode,
      },
    );
    if (result is! Map) throw StateError('پاسخ ثبت رویداد معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> fetchRejectedOrganizerEventForEditV14(
    String eventId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای اصلاح رویداد باید وارد حساب برگزارکننده شوی.');
    }
    final result = await _supabase!.rpc(
      'get_rejected_organizer_event_for_edit_v14',
      params: {'p_event_id': eventId},
    );
    if (result is! Map) throw StateError('اطلاعات رویداد برای اصلاح معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> resubmitRejectedOrganizerEventV14({
    required String eventId,
    required PatoghEvent event,
    required Map<String, dynamic> policy,
    required String eventMode,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ارسال مجدد رویداد باید وارد حساب برگزارکننده شوی.');
    }
    final result = await _supabase!.rpc(
      'resubmit_rejected_organizer_event_v14',
      params: {
        'p_event_id': eventId,
        'p_event': event.toRemoteMap(hostId: currentUserId),
        'p_policy': policy,
        'p_event_mode': eventMode,
      },
    );
    if (result is! Map) throw StateError('پاسخ ارسال مجدد رویداد معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchEventStaffV14(
    String eventId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده نیروی اجرایی باید وارد حساب برگزارکننده شوی.');
    }
    return _rpcRows(await _supabase!.rpc(
      'list_event_staff_v14',
      params: {'p_event_id': eventId},
    ));
  }

  static Future<List<Map<String, dynamic>>> searchEventStaffCandidatesV14({
    required String eventId,
    String search = '',
    int limit = 30,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای جست‌وجوی نیروی اجرایی باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc(
      'search_event_staff_candidates_v14',
      params: {
        'p_event_id': eventId,
        'p_search': search.trim(),
        'p_limit': limit.clamp(1, 100).toInt(),
      },
    ));
  }

  static Future<void> setEventStaffV14({
    required String eventId,
    required String userId,
    required String staffRole,
    required bool assigned,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تغییر نیروی اجرایی باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'set_event_staff_v14',
      params: {
        'p_event_id': eventId,
        'p_user_id': userId,
        'p_staff_role': staffRole,
        'p_assigned': assigned,
      },
    );
  }

  static Future<List<Map<String, dynamic>>> fetchAdminModerationReportsV14({
    String? status,
    int limit = 100,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده گزارش تخلف باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc(
      'list_admin_moderation_reports_v14',
      params: {
        'p_status': status,
        'p_limit': limit.clamp(1, 300).toInt(),
      },
    );
    if (result is! List) throw StateError('فهرست گزارش‌ها معتبر نیست.');
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> reviewModerationReportV14({
    required String reportId,
    required String decision,
    required String note,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای بررسی گزارش باید وارد حساب ادمین شوی.');
    }
    await _supabase!.rpc(
      'review_moderation_report_v14',
      params: {
        'p_report_id': reportId,
        'p_decision': decision,
        'p_note': note,
      },
    );
  }

  // V16 Cross-role verified reputation and professional profile scoring.
  static Future<Map<String, dynamic>> fetchMyRoleReputationV16({
    required String role,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت اعتبار واقعی باید به حساب سرور متصل باشی.');
    }
    final result = await _supabase!.rpc('get_my_role_reputation_v16', params: {
      'p_role': role,
    });
    if (result is! Map) throw StateError('پاسخ اعتبار حرفه‌ای معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchEventRoleReputationV16({
    required String eventId,
  }) async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('get_event_role_reputation_v16', params: {
      'p_event_id': eventId,
    });
    if (result is! List) throw StateError('اعتبار عوامل رویداد معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<Map<String, dynamic>?> fetchPublicRoleReputationV16({
    required String userId,
    required String role,
  }) async {
    if (!AppConfig.useSupabase) return null;
    final result = await _supabase!.rpc('get_public_role_reputation_v16', params: {
      'p_user_id': userId,
      'p_role': role,
    });
    if (result == null) return null;
    if (result is! Map) throw StateError('پاسخ پروفایل اعتبار معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchMyReviewableTargetsV16() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده فرصت‌های ثبت بازخورد باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_my_reviewable_targets_v16');
    if (result is! List) throw StateError('فهرست بازخوردهای قابل ثبت معتبر نیست.');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<Map<String, dynamic>> submitRoleReviewV16({
    required String eventId,
    required String targetUserId,
    required String targetRole,
    required String contextRole,
    required Map<String, int> dimensions,
    String publicComment = '',
    String positiveNote = '',
    String improvementNote = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('ثبت بازخورد معتبر به اتصال سرور نیاز دارد.');
    }
    final result = await _supabase!.rpc('submit_role_review_v19', params: {
      'p_event_id': eventId,
      'p_target_user_id': targetUserId,
      'p_target_role': targetRole,
      'p_context_role': contextRole,
      'p_dimensions': dimensions,
      'p_public_comment': publicComment,
      'p_positive_note': positiveNote,
      'p_improvement_note': improvementNote,
    });
    if (result is! Map) throw StateError('نتیجه ثبت بازخورد معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<void> setMyReputationVisibilityV16({
    required bool isPublic,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('تنظیم حریم خصوصی اعتبار به اتصال سرور نیاز دارد.');
    }
    await _supabase!.rpc('set_my_reputation_visibility_v16', params: {
      'p_public': isPublic,
    });
  }

  static Future<void> flagRoleReviewV16({
    required String reviewId,
    required String reason,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('گزارش بازخورد به اتصال سرور نیاز دارد.');
    }
    await _supabase!.rpc('flag_role_review_v16', params: {
      'p_review_id': reviewId,
      'p_reason': reason,
    });
  }

  // V15 Pricing Governance — market samples, transparent offers and coordinator remuneration.
  static Future<Map<String, dynamic>> fetchAdminPricingDashboardV15() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده ارزیابی قیمت‌ها باید به حساب ادمین متصل باشی.');
    }
    final result = await _supabase!.rpc('get_admin_pricing_dashboard_v15');
    if (result is! Map) throw StateError('گزارش قیمت‌گذاری معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<String> addPricingMarketSampleV15(Map<String, dynamic> sample) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('ثبت نمونه بازار فقط برای ادمین متصل فعال است.');
    }
    final result = await _supabase!.rpc('add_pricing_market_sample_v15', params: {
      'p_sample': sample,
    });
    return result.toString();
  }

  static Future<void> verifyPricingMarketSampleV15({
    required String sampleId,
    required bool verified,
    String note = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('تأیید نمونه بازار فقط برای ادمین متصل فعال است.');
    }
    await _supabase!.rpc('verify_pricing_market_sample_v15', params: {
      'p_sample_id': sampleId,
      'p_verified': verified,
      'p_admin_note': note,
    });
  }

  static Future<Map<String, dynamic>> reviewPricingOfferV15({
    required String offerId,
    required String decision,
    String publicNote = '',
    String internalNote = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('ثبت ارزیابی قیمت فقط برای ادمین متصل فعال است.');
    }
    final result = await _supabase!.rpc('review_pricing_offer_v15', params: {
      'p_offer_id': offerId,
      'p_decision': decision,
      'p_public_note': publicNote,
      'p_internal_note': internalNote,
    });
    if (result is! Map) throw StateError('پاسخ ارزیابی قیمت معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchMyPricingOffersV15() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده تعرفه‌ها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_pricing_offers_v15'));
  }

  static Future<Map<String, dynamic>> upsertPricingOfferV15(Map<String, dynamic> offer) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت تعرفه باید به سرور متصل باشی.');
    }
    final result = await _supabase!.rpc('upsert_pricing_offer_v15', params: {
      'p_offer': offer,
    });
    if (result is! Map) throw StateError('پاسخ ثبت تعرفه معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<String> upsertPricingDiscountV15({
    required String offerId,
    required Map<String, dynamic> rule,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت کد تخفیف باید به سرور متصل باشی.');
    }
    final result = await _supabase!.rpc('upsert_pricing_discount_v15', params: {
      'p_offer_id': offerId,
      'p_rule': rule,
    });
    return result.toString();
  }

  static Future<Map<String, dynamic>> fetchPublicEventPricingV15(String eventId) async {
    final client = _supabase;
    if (client == null) return const <String, dynamic>{};
    final result = await client.rpc('list_public_event_pricing_v15', params: {
      'p_event_id': eventId,
    });
    if (result is! Map) throw StateError('اطلاعات شفافیت قیمت معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> quotePublicEventPricingV15({
    required String eventId,
    int quantity = 1,
    String? couponCode,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('محاسبه قیمت به سرور نیاز دارد.');
    final result = await client.rpc('quote_public_event_pricing_v15', params: {
      'p_event_id': eventId,
      'p_quantity': quantity,
      'p_coupon_code': couponCode,
    });
    if (result is! Map) throw StateError('پیش‌فاکتور قیمت معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchEventCompensationCandidatesV15(String eventId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('فهرست هماهنگ‌کنندگان به اتصال سرور نیاز دارد.');
    }
    final result = await _supabase!.rpc('list_event_compensation_candidates_v15', params: {
      'p_event_id': eventId,
    });
    if (result is! List) throw StateError('فهرست هماهنگ‌کنندگان معتبر نیست.');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<List<Map<String, dynamic>>> fetchMyCoordinatorCompensationsV15() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده پیشنهادهای همکاری باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('list_my_coordinator_compensations_v15');
    if (result is! List) throw StateError('فهرست پیشنهادهای همکاری معتبر نیست.');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<String> proposeCoordinatorCompensationV15({
    required String eventId,
    required String coordinatorUserId,
    required Map<String, dynamic> terms,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای پیشنهاد شرایط همکاری باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('propose_coordinator_compensation_v15', params: {
      'p_event_id': eventId,
      'p_coordinator_user_id': coordinatorUserId,
      'p_terms': terms,
    });
    return result.toString();
  }

  static Future<Map<String, dynamic>> respondCoordinatorCompensationV15({
    required String compensationId,
    required bool accept,
    String note = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای پاسخ به پیشنهاد همکاری باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('respond_coordinator_compensation_v15', params: {
      'p_compensation_id': compensationId,
      'p_accept': accept,
      'p_note': note,
    });
    if (result is! Map) throw StateError('پاسخ پیشنهاد همکاری معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> fetchAdminCommandCenterV22() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت مرکز فرماندهی باید وارد حساب مدیر سامانه شوی.');
    }
    final result = await _supabase!.rpc('get_admin_command_center_v22');
    if (result is! Map) throw StateError('پاسخ مرکز فرماندهی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> fetchAdminCommandCenterV21() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت مرکز فرماندهی باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc('get_admin_command_center_v21');
    if (result is! Map) throw StateError('پاسخ مرکز فرماندهی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchAdminWorkQueueV21({int limit = 40}) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده صف عملیات باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc('list_admin_work_queue_v21', params: {
      'p_limit': limit.clamp(1, 100).toInt(),
    });
    if (result is! List) throw StateError('صف عملیات مدیریتی معتبر نیست.');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<List<Map<String, dynamic>>> fetchAdminAuditTrailV21({int limit = 50}) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده سوابق مدیریت باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc('list_admin_audit_trail_v21', params: {
      'p_limit': limit.clamp(1, 200).toInt(),
    });
    if (result is! List) throw StateError('سوابق مدیریتی معتبر نیست.');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<Map<String, dynamic>> fetchAdminSystemHealthV22() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای بررسی سلامت سامانه باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc('get_admin_system_health_v22');
    if (result is! Map) throw StateError('گزارش سلامت سامانه معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> setAdminFeatureFlagV22({
    required String featureKey,
    required bool enabled,
    required String reason,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تغییر تنظیمات سراسری باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc('set_admin_feature_flag_v22', params: {
      'p_feature_key': featureKey,
      'p_enabled': enabled,
      'p_reason': reason,
    });
    if (result is! Map) throw StateError('پاسخ تغییر تنظیمات معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> fetchAdminEnterpriseOperationsV23({
    int limit = 100,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده عملیات سازمانی باید وارد حساب مدیر سامانه شوی.');
    }
    final result = await _supabase!.rpc(
      'list_admin_enterprise_operations_v23',
      params: {'p_limit': limit.clamp(1, 200).toInt()},
    );
    if (result is! Map) throw StateError('گزارش عملیات سازمانی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> reviewAdminEnterpriseEntityV23({
    required String entityType,
    required String entityId,
    required String decision,
    required String reason,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای بررسی سازمان یا حامی باید وارد حساب مدیر سامانه شوی.');
    }
    final result = await _supabase!.rpc(
      'review_admin_enterprise_entity_v23',
      params: {
        'p_entity_type': entityType,
        'p_entity_id': entityId,
        'p_decision': decision,
        'p_reason': reason,
      },
    );
    if (result is! Map) throw StateError('نتیجه بررسی سازمانی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> setAdminSponsorshipActiveV23({
    required String sponsorshipId,
    required bool active,
    required String reason,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مدیریت حمایت مالی باید وارد حساب مدیر سامانه شوی.');
    }
    final result = await _supabase!.rpc(
      'set_admin_sponsorship_active_v23',
      params: {
        'p_sponsorship_id': sponsorshipId,
        'p_active': active,
        'p_reason': reason,
      },
    );
    if (result is! Map) throw StateError('نتیجه تغییر وضعیت حمایت معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> setAdminCorporateRequestHoldV23({
    required String requestId,
    required String action,
    required String reason,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای نظارت بر درخواست سازمانی باید وارد حساب مدیر سامانه شوی.');
    }
    final result = await _supabase!.rpc(
      'set_admin_corporate_request_hold_v23',
      params: {
        'p_request_id': requestId,
        'p_action': action,
        'p_reason': reason,
      },
    );
    if (result is! Map) throw StateError('نتیجه عملیات نظارتی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> fetchAdminOverviewV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت آمار مدیریت باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc('get_admin_overview_v14');
    if (result is! Map) {
      throw StateError('پاسخ آمار مدیریت معتبر نیست.');
    }
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchAdminUsersV14({
    String search = '',
    int limit = 100,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده کاربران باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc(
      'list_admin_users_v14',
      params: {
        'p_search': search.trim().isEmpty ? null : search.trim(),
        'p_limit': limit.clamp(1, 200).toInt(),
      },
    );
    if (result is! List) throw StateError('فهرست کاربران معتبر نیست.');
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchAdminProfessionalEntitiesV14({
    String search = '',
    int limit = 200,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده نقش‌های حرفه‌ای باید وارد حساب ادمین شوی.');
    }
    final result = await _supabase!.rpc(
      'list_admin_professional_entities_v14',
      params: {
        'p_search': search.trim().isEmpty ? null : search.trim(),
        'p_limit': limit.clamp(1, 500).toInt(),
      },
    );
    if (result is! List) {
      throw StateError('فهرست نقش‌های حرفه‌ای معتبر نیست.');
    }
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> transitionEventLifecycleV14({
    required String eventId,
    required String role,
    required String nextStatus,
    String note = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تغییر وضعیت رویداد باید وارد حساب کاربری شوی.');
    }
    await _supabase!.rpc(
      'transition_event_lifecycle_v14',
      params: {
        'p_event_id': eventId,
        'p_role': role,
        'p_next_status': nextStatus,
        'p_note': note,
      },
    );
  }

  static Future<void> recordEventAttendeeCheckinV24({
    required String eventId,
    required String reservationId,
    String? attendeeUserId,
    String? dependentId,
    bool checkedIn = true,
    String note = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت حضور باید وارد حساب کاربری شوی.');
    }
    if ((attendeeUserId == null) == (dependentId == null)) {
      throw ArgumentError('برای ثبت حضور باید دقیقاً یک شناسه شرکت‌کننده یا فرد تحت سرپرستی ارسال شود.');
    }
    await _supabase!.rpc(
      'record_event_attendee_checkin_v24',
      params: {
        'p_event_id': eventId,
        'p_reservation_id': reservationId,
        'p_attendee_user_id': attendeeUserId,
        'p_dependent_id': dependentId,
        'p_checked_in': checkedIn,
        'p_note': note,
      },
    );
  }

  static Future<void> recordEventCheckinV14({
    required String eventId,
    required String reservationId,
    bool checkedIn = true,
    String note = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت حضور باید وارد حساب کاربری شوی.');
    }
    await _supabase!.rpc(
      'record_event_checkin_v14',
      params: {
        'p_event_id': eventId,
        'p_reservation_id': reservationId,
        'p_checked_in': checkedIn,
        'p_note': note,
      },
    );
  }

  /// Publicly discoverable event requests are returned through a field-limited
  /// RPC; private requester identity and budget details are never selected.
  static Future<List<Map<String, dynamic>>> fetchEventRequestsV14({
    int limit = 50,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای مشاهده درخواست‌های مشترک باید وارد حساب کاربری شوی.');
    }
    final result = await _supabase!.rpc(
      'list_event_requests_v14',
      params: {'p_limit': limit.clamp(1, 100).toInt()},
    );
    if (result is! List) {
      throw StateError('پاسخ درخواست‌های رویداد معتبر نیست.');
    }
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<String> createEventRequestV14({
    required String title,
    required String city,
    required String category,
    required String ageRange,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت درخواست رویداد باید وارد حساب کاربری شوی.');
    }
    final result = await _supabase!.rpc(
      'create_event_request_v14',
      params: {
        'p_title': title.trim(),
        'p_city': city.trim(),
        'p_category': category.trim(),
        'p_age_range': ageRange.trim(),
      },
    );
    if (result == null) throw StateError('ثبت درخواست تأیید نشد.');
    return result.toString();
  }

  static Future<int> supportEventRequestV14(String requestId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای حمایت از درخواست باید وارد حساب کاربری شوی.');
    }
    final result = await _supabase!.rpc(
      'support_event_request_v14',
      params: {'p_request_id': requestId},
    );
    return (result as num?)?.toInt() ?? 0;
  }

  static Future<Map<String, dynamic>> createEventInvitationV14({
    required String eventId,
    String? inviteeUserId,
    String? inviteePhone,
    String? inviteeUsername,
    String deliveryChannel = 'patogh',
    int plusOneLimit = 0,
    DateTime? expiresAt,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ارسال دعوت‌نامه باید وارد حساب کاربری شوی.');
    }
    final result = await _supabase!.rpc(
      'create_event_invitation_v14',
      params: {
        'p_event_id': eventId,
        'p_invitee_user_id': inviteeUserId,
        'p_invitee_phone': inviteePhone,
        'p_invitee_username': inviteeUsername,
        'p_delivery_channel': deliveryChannel,
        'p_plus_one_limit': plusOneLimit,
        'p_expires_at': expiresAt?.toUtc().toIso8601String(),
      },
    );
    if (result is! Map) throw StateError('ساخت دعوت‌نامه تأیید نشد.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> claimEventInvitationV14(
    String invitationToken,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت دعوت‌نامه باید وارد حساب کاربری شوی.');
    }
    final result = await _supabase!.rpc(
      'claim_event_invitation_v14',
      params: {'p_invitation_token': invitationToken},
    );
    if (result is! Map) throw StateError('دریافت دعوت‌نامه معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchNotificationsV14({
    int limit = 50,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final rows = await _supabase!
        .from('notifications')
        .select('id,title,body,data,read_at,created_at')
        .eq('user_id', currentUserId!)
        .order('created_at', ascending: false)
        .limit(limit.clamp(1, 100).toInt());
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<void> markNotificationReadV14(String notificationId) async {
    if (!AppConfig.useSupabase || currentUserId == null) return;
    await _supabase!.rpc(
      'mark_notification_read_v14',
      params: {'p_notification_id': notificationId},
    );
  }

  static Future<int> markAllNotificationsReadV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) return 0;
    final result = await _supabase!.rpc('mark_all_notifications_read_v14');
    return (result as num?)?.toInt() ?? 0;
  }

  static Future<List<PatoghEvent>> fetchEvents() async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];

    final rows = await _supabase!
        .from('patogh_events')
        .select('id,category_id,title,subtitle,date_label,time_label,area,price,capacity,reserved_count,women_only,discounted,discount_percent,description,tags,published,created_at,lifecycle_status,venue_id,venue_space_id')
        .eq('published', true)
        .neq('event_mode', 'conference')
        .inFilter('lifecycle_status', ['booking_open', 'full'])
        .order('created_at', ascending: false);

    return (rows as List)
        .map(
          (row) => PatoghEvent.fromMap(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  static Future<Map<String, dynamic>?> fetchPublicEventVenueInfoV15(String eventId) async {
    final client = _supabase;
    if (client == null) return null;
    final result = await client.rpc('get_public_event_venue_info_v15', params: {
      'p_event_id': eventId,
    });
    if (result is! Map) return null;
    return Map<String, dynamic>.from(result);
  }

  static Future<String> fetchEventPrivateLocationV14(String eventId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('EVENT_LOCATION_BACKEND_REQUIRED');
    }
    final result = await _supabase!.rpc(
      'get_my_event_private_location_v14',
      params: {'p_event_id': eventId},
    );
    return result?.toString() ?? '';
  }

  static Future<List<Map<String, dynamic>>> fetchEventPoliciesV14(
    List<String> eventIds,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null || eventIds.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    final result = await _supabase!.rpc(
      'list_event_policies_v14',
      params: {'p_event_ids': eventIds},
    );
    if (result is! List) {
      throw StateError('سیاست‌های رویداد از سرور پاسخ معتبر نگرفتند.');
    }
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<Map<String, dynamic>> saveEventPolicyV14({
    required String eventId,
    required Map<String, dynamic> policy,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ذخیره شرایط رویداد باید وارد حساب حرفه‌ای شوی.');
    }
    final result = await _supabase!.rpc(
      'upsert_event_policy_v14',
      params: {'p_event_id': eventId, 'p_policy': policy},
    );
    if (result is! Map) {
      throw StateError('پاسخ ذخیره شرایط رویداد معتبر نیست.');
    }
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, String>> fetchMyReservations() async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) return const {};

    final rows = await _supabase!
        .from('reservations')
        .select('event_id,status')
        .eq('user_id', userId);

    final result = <String, String>{};
    for (final row in rows as List) {
      final map = Map<String, dynamic>.from(row as Map);
      result['${map['event_id']}'] = '${map['status']}';
    }
    return result;
  }

  static Future<Map<String, dynamic>> fetchMyEventHistoryV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      return const <String, dynamic>{'reservations': <dynamic>[], 'favorites': <dynamic>[]};
    }
    final result = await _supabase!.rpc('list_my_event_history_v14');
    if (result is! Map) throw StateError('EVENT_HISTORY_RESPONSE_INVALID');
    return Map<String, dynamic>.from(result);
  }

  static Future<String> openDirectConversationV20(String otherUserId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای گفت‌وگوی خصوصی به حساب متصل نیاز است.');
    }
    final result = await _supabase!.rpc('open_direct_conversation_v20', params: {
      'p_other_user_id': otherUserId,
    });
    final roomId = result?.toString() ?? '';
    if (!roomId.startsWith('dm:')) throw StateError('DIRECT_CONVERSATION_RESPONSE_INVALID');
    return roomId;
  }

  static Future<List<Map<String, dynamic>>> fetchMyChatRoomsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final result = await _supabase!.rpc('list_my_chat_rooms_v14');
    if (result is! List) throw StateError('CHAT_ROOMS_RESPONSE_INVALID');
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<Map<String, dynamic>> fetchEventEngagementV14(String eventId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('EVENT_ENGAGEMENT_BACKEND_REQUIRED');
    }
    final result = await _supabase!.rpc(
      'list_event_engagement_v14',
      params: {'p_event_id': eventId},
    );
    if (result is! Map) throw StateError('EVENT_ENGAGEMENT_RESPONSE_INVALID');
    return Map<String, dynamic>.from(result);
  }

  static Future<void> addEventDiscussionV14({
    required String eventId,
    required String body,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('AUTH_REQUIRED');
    }
    await _supabase!.rpc(
      'add_event_discussion_v14',
      params: {'p_event_id': eventId, 'p_body': body},
    );
  }

  static Future<void> editEventDiscussionV19({
    required String discussionId,
    required String body,
  }) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('edit_event_discussion_v19', params: {
      'p_discussion_id': discussionId,
      'p_body': body,
    });
  }

  static Future<void> deleteEventDiscussionV19(String discussionId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('delete_event_discussion_v19', params: {
      'p_discussion_id': discussionId,
    });
  }

  static Future<Map<String, dynamic>> upsertEventRatingV14({
    required String eventId,
    required int score,
    String comment = '',
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('AUTH_REQUIRED');
    }
    final result = await _supabase!.rpc(
      'upsert_event_rating_v14',
      params: {
        'p_event_id': eventId,
        'p_score': score,
        'p_comment': comment,
      },
    );
    if (result is! Map) throw StateError('EVENT_RATING_RESPONSE_INVALID');
    return Map<String, dynamic>.from(result);
  }

  static Future<String> reserveEvent(
    String eventId, {
    bool waitlistOnly = false,
  }) async {
    if (!AppConfig.useSupabase) {
      if (AppConfig.isProduction) {
        throw StateError('RESERVATION_BACKEND_NOT_CONFIGURED');
      }
      return waitlistOnly ? 'waitlist' : 'reserved';
    }
    if (currentUserId == null) {
      throw StateError('برای رزرو رویداد باید وارد حساب کاربری شوی.');
    }

    final response = await _supabase!.rpc(
      'reserve_event',
      params: {'p_event_id': eventId, 'p_waitlist_only': waitlistOnly},
    );

    if (response is Map) {
      return '${response['status'] ?? 'reserved'}';
    }
    return 'reserved';
  }

  static Future<void> cancelReservation(String eventId) async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      if (AppConfig.isProduction || AppConfig.useSupabase) {
        throw StateError('RESERVATION_BACKEND_OR_SESSION_REQUIRED');
      }
      return;
    }

    final result = await _supabase!.rpc(
      'cancel_my_reservation_v14',
      params: {'p_event_id': eventId},
    );
    if (result is Map && result['status'] == 'error') {
      throw StateError(result['message']?.toString() ?? 'RESERVATION_CANCEL_FAILED');
    }
  }

  static Future<void> setFavorite(String eventId, bool favorite) async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      if (AppConfig.isProduction || AppConfig.useSupabase) {
        throw StateError('FAVORITES_BACKEND_OR_SESSION_REQUIRED');
      }
      return;
    }

    if (favorite) {
      await _supabase!.from('favorites').upsert({
        'user_id': userId,
        'event_id': eventId,
      });
    } else {
      await _supabase!
          .from('favorites')
          .delete()
          .eq('user_id', userId)
          .eq('event_id', eventId);
    }
  }

  static Future<Set<String>> fetchFavorites() async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) return <String>{};

    final rows = await _supabase!
        .from('favorites')
        .select('event_id')
        .eq('user_id', userId);

    return {for (final row in rows as List) '${(row as Map)['event_id']}'};
  }

  static Future<void> createEvent(PatoghEvent event) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      if (AppConfig.isProduction || AppConfig.useSupabase) {
        throw StateError('EVENT_BACKEND_NOT_CONFIGURED');
      }
      return;
    }

    await _supabase!
        .from('patogh_events')
        .insert(event.toRemoteMap(hostId: currentUserId));
  }

  static Future<void> registerPushToken() async {
    if (!AppConfig.useFirebase || !AppConfig.useSupabase || currentUserId == null) {
      return;
    }
    _pushRegistrationPaused = false;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }

      String platform;
      if (kIsWeb) {
        platform = 'web';
      } else {
        platform = switch (defaultTargetPlatform) {
          TargetPlatform.android => 'android',
          TargetPlatform.iOS => 'ios',
          TargetPlatform.macOS => 'macos',
          TargetPlatform.windows => 'windows',
          _ => 'android',
        };
      }

      Future<void> saveToken(String token) async {
        if (token.isEmpty || currentUserId == null || _pushRegistrationPaused) return;
        await _supabase!.rpc(
          'register_device_token_v14',
          params: {'p_token': token, 'p_platform': platform},
        );
      }

      final token = await messaging.getToken(
        vapidKey: kIsWeb && AppConfig.fcmVapidKey.isNotEmpty
            ? AppConfig.fcmVapidKey
            : null,
      );
      if (token != null && token.isNotEmpty) {
        await saveToken(token);
      }

      _pushTokenRefreshSubscription ??= messaging.onTokenRefresh.listen(
        (refreshedToken) {
          saveToken(refreshedToken).catchError((Object error) {
            debugPrint('FCM token refresh registration failed: $error');
          });
        },
        onError: (Object error) {
          debugPrint('FCM token refresh stream failed: $error');
        },
      );
    } catch (error) {
      // Push is an optional channel until the FCM secrets and migration are
      // installed; a registration failure must not block authentication.
      debugPrint('FCM token registration unavailable: $error');
    }
  }

  static Future<void> unregisterCurrentPushToken() async {
    if (!AppConfig.useFirebase || !AppConfig.useSupabase || currentUserId == null) {
      return;
    }
    final token = await FirebaseMessaging.instance.getToken(
      vapidKey: kIsWeb && AppConfig.fcmVapidKey.isNotEmpty
          ? AppConfig.fcmVapidKey
          : null,
    );
    if (token == null || token.isEmpty) return;
    await _supabase!.rpc(
      'unregister_device_token_v14',
      params: {'p_token': token},
    );
  }

  // V14 Batch 3 — membership clubs and conference operations.
  static Future<List<Map<String, dynamic>>> fetchMembershipClubsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت باشگاه‌ها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_membership_clubs_v14'));
  }

  static Future<String> createMembershipClubV14({
    required String title,
    required String description,
    required int monthlyPrice,
    required List<String> benefits,
    int? maxMembers,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ساخت باشگاه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('create_membership_club_v14', params: {
      'p_title': title.trim(),
      'p_description': description.trim(),
      'p_monthly_price': monthlyPrice,
      'p_benefits': benefits,
      'p_max_members': maxMembers,
    });
    return result.toString();
  }

  static Future<Map<String, dynamic>> joinMembershipClubV14(String clubId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای عضویت در باشگاه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'join_membership_club_v14',
      params: {'p_club_id': clubId},
    );
    if (result is! Map) throw StateError('پاسخ عضویت باشگاه معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<void> leaveMembershipClubV14(String clubId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای لغو عضویت باید وارد حساب شوی.');
    }
    await _supabase!.rpc(
      'leave_membership_club_v14',
      params: {'p_club_id': clubId},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchConferencesV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت همایش‌ها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_conferences_v14'));
  }

  static Future<Map<String, dynamic>> fetchPublicMembershipClubPricingV15(String clubId) async {
    final client = _supabase;
    if (client == null) throw StateError('دریافت تعرفه باشگاه به سرور نیاز دارد.');
    final result = await client.rpc('list_public_membership_club_pricing_v15', params: {
      'p_club_id': clubId,
    });
    if (result is! Map) throw StateError('اطلاعات تعرفه باشگاه معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> fetchVenueServicePricingForOrganizerV15(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('دریافت تعرفه میزبان به سرور نیاز دارد.');
    final result = await client.rpc('list_venue_service_pricing_for_organizer_v15', params: {
      'p_venue_id': venueId,
    });
    if (result is! Map) throw StateError('اطلاعات تعرفه میزبان معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchPublicConferenceTicketPricingV15(String eventId) async {
    final client = _supabase;
    if (client == null) return const [];
    final result = await client.rpc('list_public_conference_ticket_pricing_v15', params: {
      'p_event_id': eventId,
    });
    if (result is! List) throw StateError('تعرفه بلیت‌های همایش معتبر نیست.');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<Map<String, dynamic>> configureConferenceEventV14(String eventId) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تنظیم همایش باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'configure_conference_event_v14',
      params: {'p_event_id': eventId},
    );
    if (result is! Map) throw StateError('پاسخ تنظیم همایش معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<String> addConferenceTicketTierV14({
    required String eventId,
    required String title,
    int price = 0,
    int? capacity,
    List<String> benefits = const [],
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای افزودن نوع بلیت باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('add_conference_ticket_tier_priced_v15', params: {
      'p_event_id': eventId,
      'p_title': title.trim(),
      'p_price': price,
      'p_capacity': capacity,
      'p_benefits': benefits,
    });
    return result.toString();
  }

  static Future<String> addConferenceSpeakerV14({
    required String eventId,
    required String name,
    String? title,
    String? bio,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای افزودن سخنران باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('add_conference_speaker_v14', params: {
      'p_event_id': eventId,
      'p_name': name.trim(),
      'p_title': title?.trim(),
      'p_bio': bio?.trim(),
    });
    return result.toString();
  }

  static Future<String> addConferenceSessionV14({
    required String eventId,
    required String title,
    DateTime? startsAt,
    DateTime? endsAt,
    String? roomLabel,
    String? description,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای افزودن برنامه همایش باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('add_conference_session_v14', params: {
      'p_event_id': eventId,
      'p_title': title.trim(),
      'p_starts_at': startsAt?.toUtc().toIso8601String(),
      'p_ends_at': endsAt?.toUtc().toIso8601String(),
      'p_room_label': roomLabel?.trim(),
      'p_description': description?.trim(),
    });
    return result.toString();
  }

  static Future<void> setConferenceRegistrationOpenV14({
    required String eventId,
    required bool open,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تغییر وضعیت ثبت‌نام باید وارد حساب شوی.');
    }
    await _supabase!.rpc('set_conference_registration_open_v14', params: {
      'p_event_id': eventId,
      'p_open': open,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyConferenceRegistrationsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت بلیت‌ها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_conference_registrations_v14'));
  }

  static Future<Map<String, dynamic>> registerConferenceV14({
    required String eventId,
    String? ticketTierId,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت‌نام همایش باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'register_conference_v14',
      params: {
        'p_event_id': eventId,
        'p_ticket_tier_id': ticketTierId,
      },
    );
    if (result is! Map) throw StateError('پاسخ ثبت‌نام همایش معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> cancelMyConferenceRegistrationV14(
    String registrationId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای لغو ثبت‌نام همایش باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'cancel_my_conference_registration_v14',
      params: {'p_registration_id': registrationId},
    );
    if (result is! Map) throw StateError('پاسخ لغو ثبت‌نام همایش معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> checkinConferenceRegistrationV14(
    String registrationCode,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای کنترل ورود باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc(
      'checkin_conference_registration_v14',
      params: {'p_registration_code': registrationCode.trim()},
    );
    if (result is! Map) throw StateError('پاسخ کنترل ورود معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  // V14 Batch 3 — sponsorship and enterprise operations.
  static Future<List<Map<String, dynamic>>> fetchMyOrganizationsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت سازمان‌ها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_organizations_v14'));
  }

  static Future<String> createOrganizationV14({
    required String name,
    required String organizationType,
    String? registrationNo,
    String? city,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت سازمان باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('create_organization_v14', params: {
      'p_name': name.trim(),
      'p_organization_type': organizationType,
      'p_registration_no': registrationNo?.trim(),
      'p_city': city?.trim(),
    });
    return result.toString();
  }

  static Future<String> createOrganizationBudgetV14({
    required String organizationId,
    required String title,
    required int totalAmount,
    DateTime? periodStart,
    DateTime? periodEnd,
    Map<String, dynamic> rules = const {},
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت بودجه باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('create_organization_budget_v14', params: {
      'p_organization_id': organizationId,
      'p_title': title.trim(),
      'p_total_amount': totalAmount,
      'p_period_start': periodStart?.toIso8601String().substring(0, 10),
      'p_period_end': periodEnd?.toIso8601String().substring(0, 10),
      'p_rules': rules,
    });
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchCorporateRequestsV14({
    String? organizationId,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت درخواست‌های سازمانی باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc(
      'list_corporate_requests_v14',
      params: {'p_organization_id': organizationId},
    ));
  }

  static Future<String> createCorporateRequestV14({
    required String organizationId,
    required String title,
    required String eventType,
    required String city,
    required int peopleCount,
    required int budget,
    DateTime? preferredDate,
    required bool cateringRequired,
    required bool privateSpace,
    Map<String, dynamic> requirements = const {},
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت درخواست سازمانی باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('create_corporate_request_v14', params: {
      'p_organization_id': organizationId,
      'p_title': title.trim(),
      'p_event_type': eventType.trim(),
      'p_city': city.trim(),
      'p_people_count': peopleCount,
      'p_budget': budget,
      'p_preferred_date': preferredDate?.toUtc().toIso8601String(),
      'p_catering_required': cateringRequired,
      'p_private_space': privateSpace,
      'p_requirements': requirements,
    });
    return result.toString();
  }

  static Future<String> inviteOrganizationEmployeeV14({
    required String organizationId,
    required String employeeUserId,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دعوت کارمند باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('invite_organization_employee_v14', params: {
      'p_organization_id': organizationId,
      'p_employee_user_id': employeeUserId,
    });
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchMyOrganizationInvitesV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت دعوت‌های سازمانی باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_organization_invites_v14'));
  }

  static Future<Map<String, dynamic>> respondOrganizationInviteV14({
    required String inviteId,
    required String response,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای پاسخ به دعوت سازمانی باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('respond_organization_invite_v14', params: {
      'p_invite_id': inviteId,
      'p_response': response,
    });
    if (result is! Map) throw StateError('پاسخ دعوت سازمانی معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchMyProviderEntitiesV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت پروفایل‌های حرفه‌ای باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_provider_entities_v14'));
  }

  static Future<String> createCorporateProposalV14({
    required String requestId,
    required String proposerType,
    required String proposerRef,
    required int totalPrice,
    Map<String, dynamic> proposal = const {},
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ارسال پیشنهاد باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('create_corporate_proposal_v14', params: {
      'p_request_id': requestId,
      'p_proposer_type': proposerType,
      'p_proposer_ref': proposerRef,
      'p_total_price': totalPrice,
      'p_proposal': proposal,
    });
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchCorporateProposalsV14(
    String requestId,
  ) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت پیشنهادها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc(
      'list_corporate_proposals_v14',
      params: {'p_request_id': requestId},
    ));
  }

  static Future<Map<String, dynamic>> decideCorporateProposalV14({
    required String proposalId,
    required String decision,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تصمیم‌گیری باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('decide_corporate_proposal_v14', params: {
      'p_proposal_id': proposalId,
      'p_decision': decision,
    });
    if (result is! Map) throw StateError('پاسخ تصمیم‌گیری معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<String> grantEmployeeCreditV14({
    required String organizationId,
    required String employeeUserId,
    required int amount,
    DateTime? expiresAt,
    Map<String, dynamic> rules = const {},
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای تخصیص اعتبار باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('grant_employee_credit_v14', params: {
      'p_organization_id': organizationId,
      'p_employee_user_id': employeeUserId,
      'p_amount': amount,
      'p_expires_at': expiresAt?.toUtc().toIso8601String(),
      'p_rules': rules,
    });
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchMyEmployeeCreditsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت اعتبارهای سازمانی باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_employee_credits_v14'));
  }

  static Future<List<Map<String, dynamic>>> fetchSponsorshipEligibleEventsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت رویدادهای قابل حمایت باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_sponsorship_eligible_events_v14'));
  }

  static Future<String> createEventSponsorshipV14({
    required String eventId,
    required String sponsorName,
    required String sponsorType,
    String? organizationId,
    required String purpose,
    required String coverageType,
    required int sponsoredAmount,
    required int seatUnitCost,
    String? disclosureText,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ثبت حمایت باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('create_event_sponsorship_v14', params: {
      'p_event_id': eventId,
      'p_sponsor_name': sponsorName.trim(),
      'p_sponsor_type': sponsorType,
      'p_organization_id': organizationId,
      'p_purpose': purpose.trim(),
      'p_coverage_type': coverageType,
      'p_sponsored_amount': sponsoredAmount,
      'p_seat_unit_cost': seatUnitCost,
      'p_disclosure_text': disclosureText?.trim(),
    });
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchMySponsorshipsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت حمایت‌ها باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_sponsorships_v14'));
  }

  static Future<String> inviteSponsoredUserV14({
    required String sponsorshipId,
    required String userId,
    int? score,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای ارسال دعوت حمایت‌شده باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('invite_sponsored_user_v14', params: {
      'p_sponsorship_id': sponsorshipId,
      'p_user_id': userId,
      'p_score': score,
    });
    return result.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchMySponsoredInvitationsV14() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای دریافت دعوت‌های حمایت‌شده باید وارد حساب شوی.');
    }
    return _rpcRows(await _supabase!.rpc('list_my_sponsored_invitations_v14'));
  }

  static Future<Map<String, dynamic>> respondSponsoredInvitationV14({
    required String invitationId,
    required String response,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('برای پاسخ به دعوت باید وارد حساب شوی.');
    }
    final result = await _supabase!.rpc('respond_sponsored_invitation_v14', params: {
      'p_invitation_id': invitationId,
      'p_response': response,
    });
    if (result is! Map) throw StateError('پاسخ دعوت معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static List<Map<String, dynamic>> _rpcRows(dynamic value) {
    if (value is List) {
      return value.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
    }
    if (value is Map && value['items'] is List) {
      return (value['items'] as List).whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
    }
    return const <Map<String, dynamic>>[];
  }

  static Future<List<Map<String, dynamic>>> fetchMySurprisesV14() async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('list_my_surprises_v14');
    return _rpcRows(result);
  }

  static Future<List<Map<String, dynamic>>> fetchMySurpriseInvitesV14() async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('list_my_surprise_invites_v14');
    return _rpcRows(result);
  }

  static Future<List<Map<String, dynamic>>> fetchSurpriseMembersV14(String surpriseId) async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('list_surprise_members_v14', params: {'p_surprise_id': surpriseId});
    return _rpcRows(result);
  }

  static Future<void> removeSurpriseCompanionV14({required String surpriseId, required String memberId}) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('remove_surprise_companion_v14', params: {'p_surprise_id': surpriseId, 'p_member_id': memberId});
  }

  static Future<void> updateSurpriseCompanionRoleV14({required String surpriseId, required String memberId, required String role}) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('update_surprise_companion_role_v14', params: {'p_surprise_id': surpriseId, 'p_member_id': memberId, 'p_member_role': role});
  }

  static Future<List<Map<String, dynamic>>> fetchSurpriseItemsV14(String surpriseId) async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('list_surprise_items_v14', params: {'p_surprise_id': surpriseId});
    return _rpcRows(result);
  }

  static Future<String> createSurpriseV14({
    required String title,
    required String occasion,
    required String targetPhone,
    DateTime? revealAt,
    String? linkedEventId,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    final result = await _supabase!.rpc('create_surprise_plan_v14', params: {
      'p_title': title,
      'p_occasion': occasion,
      'p_target_phone': normalizeIranPhone(targetPhone),
      'p_reveal_at': revealAt?.toUtc().toIso8601String(),
      'p_linked_event_id': linkedEventId,
    });
    return '${(result as Map)['id']}';
  }

  static Future<void> inviteSurpriseCompanionV14({
    required String surpriseId,
    required String phone,
    required String memberRole,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('invite_surprise_companion_v14', params: {
      'p_surprise_id': surpriseId,
      'p_phone': normalizeIranPhone(phone),
      'p_member_role': memberRole,
    });
  }

  static Future<void> respondSurpriseInviteV14({required String memberId, required bool accept}) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('respond_surprise_invite_v14', params: {
      'p_member_id': memberId,
      'p_accept': accept,
    });
  }

  static Future<void> addSurpriseItemV14({
    required String surpriseId,
    required String itemType,
    required String body,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('add_surprise_item_v14', params: {
      'p_surprise_id': surpriseId,
      'p_item_type': itemType,
      'p_body': body,
    });
  }

  static Future<void> revealSurpriseV14(String surpriseId) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('reveal_surprise_v14', params: {'p_surprise_id': surpriseId});
  }

  static Future<void> cancelSurpriseV14(String surpriseId) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('cancel_surprise_v14', params: {'p_surprise_id': surpriseId});
  }

  static Future<List<Map<String, dynamic>>> fetchGolrizonCampaignsV14({bool admin = false}) async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('list_golrizon_campaigns_v14', params: {'p_admin': admin});
    return _rpcRows(result);
  }

  static Future<String> createGolrizonCampaignV14({
    required String purpose,
    required String title,
    required String description,
    required String beneficiaryLabel,
    required int goalAmount,
    DateTime? deadlineAt,
    String? linkedEventId,
    bool publicListing = true,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    final result = await _supabase!.rpc('create_golrizon_campaign_v14', params: {
      'p_purpose': purpose,
      'p_title': title,
      'p_description': description,
      'p_beneficiary_label': beneficiaryLabel,
      'p_goal_amount': goalAmount,
      'p_deadline_at': deadlineAt?.toUtc().toIso8601String(),
      'p_linked_event_id': linkedEventId,
      'p_public_listing': publicListing,
    });
    return '$result';
  }

  static Future<void> reviewGolrizonCampaignV14({
    required String campaignId,
    required bool approve,
    String? note,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('review_golrizon_campaign_v14', params: {
      'p_campaign_id': campaignId,
      'p_approve': approve,
      'p_review_note': note,
    });
  }

  static Future<void> closeGolrizonCampaignV14(String campaignId) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('close_golrizon_campaign_v14', params: {'p_campaign_id': campaignId});
  }

  static Future<List<Map<String, dynamic>>> fetchGolrizonSettlementsV14() async {
    if (!AppConfig.useSupabase) return const [];
    final result = await _supabase!.rpc('list_golrizon_settlements_v14');
    return _rpcRows(result);
  }

  static Future<String> createGolrizonSettlementV14({
    required String campaignId,
    required int amount,
    required String destinationType,
    required String destinationReference,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    final result = await _supabase!.rpc('create_golrizon_settlement_v14', params: {
      'p_campaign_id': campaignId,
      'p_amount': amount,
      'p_destination_type': destinationType,
      'p_destination_reference': destinationReference,
    });
    return '$result';
  }

  static Future<void> transitionGolrizonSettlementV14({
    required String settlementId,
    required String action,
    String? transferReference,
    String? reviewNote,
  }) async {
    if (!AppConfig.useSupabase) throw StateError('SUPABASE_REQUIRED');
    await _supabase!.rpc('transition_golrizon_settlement_v14', params: {
      'p_settlement_id': settlementId,
      'p_action': action,
      'p_transfer_reference': transferReference,
      'p_review_note': reviewNote,
    });
  }

  static Future<PaymentStartResult> _createRemotePaymentIntent(Map<String, dynamic> body) async {
    final client = _supabase;
    if (client == null) throw StateError('PAYMENT_BACKEND_NOT_CONFIGURED');
    if (!AppConfig.canStartPaymentApi) throw StateError('PAYMENT_NOT_CONFIGURED');
    final key = '${currentUserId ?? 'user'}-${DateTime.now().microsecondsSinceEpoch}';
    final response = await client.functions.invoke(
      'payment-create',
      headers: {'idempotency-key': key},
      body: {...body, 'idempotency_key': key},
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    if (data['error'] != null) throw Exception(data['error'].toString());
    return PaymentStartResult(
      url: data['payment_url']?.toString(),
      reference: data['reference']?.toString(),
      intentId: data['intent_id']?.toString(),
      amount: (data['amount'] as num?)?.toInt(),
    );
  }

  static Future<PaymentStartResult> createPayment({
    required PatoghEvent event,
    int seatCount = 1,
  }) async {
    if (!AppConfig.useSupabase) {
      if (AppConfig.isProduction) throw StateError('PAYMENT_BACKEND_NOT_CONFIGURED');
      return const PaymentStartResult(demo: true);
    }
    if (currentUserId == null) throw StateError('PAYMENT_AUTH_REQUIRED');
    return _createRemotePaymentIntent({
      'purpose': 'event_reservation',
      'event_id': event.id,
      'seat_count': seatCount,
    });
  }

  static Future<PaymentStartResult> createPrivateEventPublicationPayment({
    required String eventId,
    required bool premiumTemplate,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) throw StateError('PAYMENT_AUTH_REQUIRED');
    return _createRemotePaymentIntent({
      'purpose': 'private_event_publication',
      'event_id': eventId,
      'send_sms': false,
      'boost': false,
      'premium_template': premiumTemplate,
    });
  }

  static Future<PaymentStartResult> createGolrizonContributionPayment({
    required String campaignId,
    required int amount,
    required bool anonymous,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) throw StateError('PAYMENT_AUTH_REQUIRED');
    return _createRemotePaymentIntent({
      'purpose': 'golrizon_contribution',
      'campaign_id': campaignId,
      'amount': amount,
      'anonymous': anonymous,
    });
  }

  static Future<Map<String, dynamic>> fetchPaymentStatusV14(String intentId) async {
    final client = _supabase;
    if (client == null) throw StateError('PAYMENT_BACKEND_NOT_CONFIGURED');
    final response = await client.functions.invoke('payment-status', body: {'intent_id': intentId});
    final data = Map<String, dynamic>.from(response.data as Map);
    if (data['error'] != null) throw Exception(data['error'].toString());
    return data;
  }

  static Future<List<Map<String, dynamic>>> fetchBannersV13() async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final rows = await _supabase!
        .from('banners')
        .select(
          'id,title,subtitle,media_url,action_label,action_target,sponsored,audience_rules,priority,banner_placements(placement)',
        )
        .eq('active', true)
        .order('priority', ascending: false);
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchAdminBannersV27() async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      return const <Map<String, dynamic>>[];
    }
    final rows = await _supabase!
        .from('banners')
        .select('id,title,subtitle,media_url,action_label,action_target,sponsored,audience_rules,priority,active,start_at,end_at,created_at,banner_placements(placement)')
        .order('priority', ascending: false)
        .order('created_at', ascending: false);
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<void> updateAdminBannerV27({
    required String id,
    required String title,
    required String subtitle,
    required String placement,
    required String audience,
    required bool sponsored,
    required String? imageUrl,
    required String actionLabel,
    required String actionTarget,
    int priority = 0,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('ADMIN_BANNER_BACKEND_REQUIRED');
    }
    await _supabase!.from('banners').update({
      'title': title,
      'subtitle': subtitle,
      'media_url': imageUrl?.trim().isEmpty == true ? null : imageUrl?.trim(),
      'sponsored': sponsored,
      'action_label': actionLabel,
      'action_target': actionTarget,
      'audience_rules': {'label': audience},
      'priority': priority,
    }).eq('id', id).select('id').single();
    await _supabase!.from('banner_placements').upsert({
      'banner_id': id,
      'placement': placement,
    });
    await _supabase!.from('banner_placements')
        .delete().eq('banner_id', id).neq('placement', placement);
  }

  static Future<void> setAdminBannerActiveV27(String id, bool active) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('ADMIN_BANNER_BACKEND_REQUIRED');
    }
    await _supabase!.from('banners').update({'active': active})
        .eq('id', id).select('id').single();
  }

  static Future<void> deleteAdminBannerV27(String id) async {
    if (!AppConfig.useSupabase || currentUserId == null) {
      throw StateError('ADMIN_BANNER_BACKEND_REQUIRED');
    }
    await _supabase!.from('banners').delete().eq('id', id);
  }

  static Future<String?> saveBannerV13({
    required String title,
    required String subtitle,
    required String placement,
    required String audience,
    required bool sponsored,
    String? imageUrl,
    String actionLabel = 'مشاهده',
    String actionTarget = 'events',
    int priority = 0,
  }) async {
    if (!AppConfig.useSupabase) return null;
    final row = await _supabase!
        .from('banners')
        .insert({
          'title': title,
          'subtitle': subtitle,
          'media_url': imageUrl?.trim().isEmpty == true
              ? null
              : imageUrl?.trim(),
          'action_label': actionLabel,
          'action_type': 'open',
          'action_target': actionTarget,
          'priority': priority,
          'sponsored': sponsored,
          'audience_rules': {'label': audience},
          'active': true,
        })
        .select('id')
        .single();
    final id = '${row['id']}';
    await _supabase!.from('banner_placements').upsert({
      'banner_id': id,
      'placement': placement,
    });
    return id;
  }

  static Future<List<Map<String, dynamic>>> fetchCategoriesV6() async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final rows = await _supabase!
        .from('categories')
        .select()
        .order('sort_order');
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<void> saveCategoryV6(Map<String, dynamic> category) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.from('categories').upsert(category);
  }

  static Future<void> toggleCategoryV6(String id, bool active) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!
        .from('categories')
        .update({'is_active': active})
        .eq('id', id);
  }

  /// Submits the role profile, request and evidence metadata in one database
  /// transaction. Evidence objects are uploaded first; the RPC validates that
  /// every object exists in the owner's private bucket before linking it.
  static Future<String> submitProfessionalRoleApplication({
    required String role,
    required Map<String, dynamic> profile,
    required List<Map<String, dynamic>> documents,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null) {
      throw StateError('ارسال درخواست نقش حرفه‌ای فقط در حالت متصل ممکن است.');
    }
    final result = await client.rpc(
      'submit_professional_role_application_v14',
      params: {
        'p_role': role,
        'p_note': note,
        'p_profile': profile,
        'p_documents': documents,
      },
    );
    return result.toString();
  }

  /// Uploads confidential evidence objects without creating metadata rows.
  /// The following role-application RPC attaches all metadata atomically.
  static Future<Map<String, dynamic>> uploadProfessionalRoleDocumentObject({
    required String role,
    required String documentType,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final client = _supabase;
    final userId = currentUserId;
    if (client == null || userId == null) {
      throw StateError('برای بارگذاری مدرک باید وارد حساب شده باشی.');
    }
    if (!const {'venue', 'coordinator', 'organizer'}.contains(role)) {
      throw ArgumentError.value(role, 'role', 'نقش حرفه‌ای نامعتبر است.');
    }
    const allowedMimeTypes = {
      'application/pdf',
      'image/jpeg',
      'image/png',
      'image/webp',
    };
    if (!allowedMimeTypes.contains(mimeType)) {
      throw ArgumentError.value(mimeType, 'mimeType', 'نوع فایل مجاز نیست.');
    }
    if (bytes.isEmpty || bytes.length > 15 * 1024 * 1024) {
      throw ArgumentError(
        'حجم مدرک باید بیشتر از صفر و حداکثر ۱۵ مگابایت باشد.',
      );
    }
    const allowedDocumentTypes = {
      'license',
      'certificate',
      'portfolio',
      'supporting_evidence',
    };
    if (!allowedDocumentTypes.contains(documentType)) {
      throw ArgumentError.value(
        documentType,
        'documentType',
        'دسته مدرک نامعتبر است.',
      );
    }
    final safeName = fileName
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '_');
    final path =
        '$userId/$role/${DateTime.now().microsecondsSinceEpoch}_$safeName';
    await client.storage
        .from('professional-verification')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );
    return {
      'document_type': documentType,
      'storage_path': path,
      'file_name': fileName,
      'mime_type': mimeType,
      'byte_size': bytes.length,
    };
  }

  /// Removes evidence objects only when the path belongs to the current user.
  static Future<void> deleteProfessionalRoleDocumentObjects(
    List<String> storagePaths,
  ) async {
    final client = _supabase;
    final userId = currentUserId;
    if (client == null || userId == null) {
      throw StateError('برای حذف مدرک باید وارد حساب شده باشی.');
    }
    final owned = storagePaths
        .where((path) => path.split('/').first == userId)
        .toList();
    if (owned.isNotEmpty) {
      await client.storage.from('professional-verification').remove(owned);
    }
  }

  /// Uploads an intentionally public venue photograph. Unlike verification
  /// evidence, these images are not private and must never contain IDs or
  /// confidential documents.
  static Future<String> uploadVenuePublicImage({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final client = _supabase;
    final userId = currentUserId;
    if (client == null || userId == null) {
      throw StateError('برای بارگذاری تصویر مکان باید وارد حساب شده باشی.');
    }
    if (!const {'image/jpeg', 'image/png', 'image/webp'}.contains(mimeType)) {
      throw ArgumentError.value(mimeType, 'mimeType', 'فرمت تصویر مجاز نیست.');
    }
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw ArgumentError(
        'حجم تصویر باید بیشتر از صفر و حداکثر ۱۰ مگابایت باشد.',
      );
    }
    final safeName = fileName
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '_');
    final path = '$userId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
    await client.storage
        .from('venue-public-media')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );
    return path;
  }

  /// Returns an allow-listed public professional profile. The server only
  /// returns data when the requested role is active in user_roles.
  static Future<List<Map<String, dynamic>>> fetchPublicEventVenueMenuV14(String eventId) async {
    final client = _supabase;
    if (client == null) return const [];
    final result = await client.rpc('list_public_event_venue_menu_pricing_v15', params: {
      'p_event_id': eventId,
    });
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<Map<String, dynamic>> createEventPreorderV14({
    required String eventId,
    required String reservationId,
    required List<Map<String, dynamic>> items,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('ثبت پیش‌سفارش به اتصال سرور نیاز دارد.');
    final result = await client.rpc('create_event_preorder_v14', params: {
      'p_event_id': eventId,
      'p_reservation_id': reservationId,
      'p_items': items,
      'p_participant_user_id': currentUserId,
      'p_payment_method': 'cash_at_venue',
    });
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<List<Map<String, dynamic>>> fetchMyVenueMenuV14() async {
    final client = _supabase;
    if (client == null) throw StateError('مدیریت منو به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_my_venue_menu_v14');
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveMyVenueMenuItemV14({
    String? itemId,
    required String title,
    required String description,
    required int price,
    required bool active,
    int? stockLimit,
    int? preparationMinutes,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('ذخیره منو به اتصال سرور نیاز دارد.');
    await client.rpc('save_my_venue_menu_item_v14', params: {
      'p_item_id': itemId,
      'p_title': title,
      'p_description': description,
      'p_price': price,
      'p_active': active,
      'p_stock_limit': stockLimit,
      'p_preparation_minutes': preparationMinutes,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyVenueOrdersV14() async {
    final client = _supabase;
    if (client == null) throw StateError('سفارش‌ها به اتصال سرور نیاز دارند.');
    final result = await client.rpc('list_my_venue_orders_v14');
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> confirmMyVenueOrderCashPaymentV14(String orderId) async {
    final client = _supabase;
    if (client == null) throw StateError('تأیید پرداخت به اتصال سرور نیاز دارد.');
    await client.rpc('confirm_my_venue_order_cash_payment_v14', params: {
      'p_order_id': orderId,
    });
  }

  static Future<void> updateMyVenueOrderStatusV14({
    required String orderId,
    required String status,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('به‌روزرسانی سفارش به اتصال سرور نیاز دارد.');
    await client.rpc('update_my_venue_order_status_v14', params: {
      'p_order_id': orderId,
      'p_status': status,
    });
  }

  static Future<Map<String, dynamic>> submitEventFeedbackBundleV25({
    required String eventId,
    required int eventScore,
    int? venueScore,
    String comment = '',
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('AUTH_REQUIRED');
    }
    final result = await client.rpc('submit_event_feedback_bundle_v25', params: {
      'p_event_id': eventId,
      'p_event_score': eventScore,
      'p_venue_score': venueScore,
      'p_comment': comment,
    });
    if (result is! Map) throw StateError('EVENT_FEEDBACK_RESPONSE_INVALID');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> submitVerifiedVenueFeedbackV14({
    required String eventId,
    required int score,
    required String comment,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('ثبت بازخورد به اتصال سرور نیاز دارد.');
    final result = await client.rpc('upsert_verified_venue_feedback_v14', params: {
      'p_event_id': eventId,
      'p_score': score,
      'p_comment': comment,
    });
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>> fetchVenueReputationV14(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('اعتبار میزبان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('get_venue_reputation_v14', params: {
      'p_venue_id': venueId,
    });
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>> fetchMyVenueReputationV14() async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای مشاهده اعتبار میزبان باید وارد حساب شوی.');
    }
    // The venues table is RPC-only in connected builds. Resolve the current
    // owner's approved venue on the server rather than issuing a direct
    // SELECT that RLS intentionally denies.
    final result = await client.rpc('get_my_venue_reputation_v14');
    if (result is! Map) {
      throw StateError('پاسخ اعتبار میزبان از سرور معتبر نیست.');
    }
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchVenueTypesV14({
    bool activeOnly = true,
  }) async {
    final client = _supabase;
    if (client == null) return const [];
    var query = client.from('venue_types').select(
      'id,title,group_title,family_friendly,child_friendly,is_active,sort_order,description,capabilities,icon_key',
    );
    if (activeOnly) query = query.eq('is_active', true);
    final rows = await query.order('sort_order').order('title');
    return (rows as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveVenueTypeV14({
    required String id,
    required String title,
    required String group,
    required bool familyFriendly,
    required bool childFriendly,
    required bool active,
    required int sortOrder,
    Map<String, dynamic> capabilities = const {},
    String description = '',
    String iconKey = 'storefront',
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('مدیریت کاتالوگ به اتصال سرور نیاز دارد.');
    await client.from('venue_types').upsert({
      'id': id,
      'title': title,
      'group_title': group,
      'family_friendly': familyFriendly,
      'child_friendly': childFriendly,
      'is_active': active,
      'sort_order': sortOrder,
      'capabilities': capabilities,
      'description': description,
      'icon_key': iconKey,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchPublicBookableVenuesV15({
    String city = '',
    String search = '',
    int limit = 100,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('جست‌وجوی مکان‌های میزبان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_public_bookable_venues_v15', params: {
      'p_city': city.trim().isEmpty ? null : city.trim(),
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_limit': limit.clamp(1, 200).toInt(),
    });
    return _rpcRows(result);
  }

  static Future<List<Map<String, dynamic>>> fetchPublicBookableVenueSpacesV15(
    String venueId,
  ) async {
    final client = _supabase;
    if (client == null) throw StateError('فضاهای میزبان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_public_bookable_venue_spaces_v15', params: {
      'p_venue_id': venueId,
    });
    return _rpcRows(result);
  }

  static Future<Map<String, dynamic>> createVenueBookingRequestV15({
    required String eventId,
    required String venueId,
    String? venueSpaceId,
    int durationMinutes = 120,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای درخواست مکان باید به حساب برگزارکننده وارد شوی.');
    }
    final result = await client.rpc('create_venue_booking_request_v15', params: {
      'p_event_id': eventId,
      'p_venue_id': venueId,
      'p_venue_space_id': venueSpaceId,
      'p_duration_minutes': durationMinutes,
      'p_note': note.trim(),
    });
    if (result is! Map) throw StateError('پاسخ درخواست مکان معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> createVenueEventWithDurationV15({
    required PatoghEvent event,
    required Map<String, dynamic> policy,
    required String eventMode,
    required String venueId,
    String? venueSpaceId,
    int durationMinutes = 120,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای ثبت رویداد میزبان باید وارد حساب شوی.');
    }
    final result = await client.rpc('create_venue_event_with_duration_v15', params: {
      'p_event': event.toRemoteMap(hostId: currentUserId),
      'p_policy': policy,
      'p_event_mode': eventMode,
      'p_venue_id': venueId,
      'p_venue_space_id': venueSpaceId,
      'p_duration_minutes': durationMinutes,
    });
    if (result is! Map) throw StateError('پاسخ ثبت رویداد میزبان معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> createOrganizerEventWithVenueRequestV15({
    required PatoghEvent event,
    required Map<String, dynamic> policy,
    required String eventMode,
    required String venueId,
    String? venueSpaceId,
    int durationMinutes = 120,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای ارسال درخواست میزبانی باید به حساب برگزارکننده وارد شوی.');
    }
    final result = await client.rpc('create_organizer_event_with_venue_request_v15', params: {
      'p_event': event.toRemoteMap(hostId: currentUserId),
      'p_policy': policy,
      'p_event_mode': eventMode,
      'p_venue_id': venueId,
      'p_venue_space_id': venueSpaceId,
      'p_duration_minutes': durationMinutes,
      'p_note': note.trim(),
    });
    if (result is! Map) throw StateError('پاسخ ثبت درخواست مکان معتبر نیست.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchEventsEligibleForVenueRequestV15() async {
    final client = _supabase;
    if (client == null) throw StateError('فهرست رویدادهای بدون مکان به اتصال سرور نیاز دارد.');
    return _rpcRows(await client.rpc('list_my_events_eligible_for_venue_request_v15'));
  }

  static Future<List<Map<String, dynamic>>> fetchIncomingVenueBookingRequestsV15() async {
    final client = _supabase;
    if (client == null) throw StateError('درخواست‌های میزبانی به اتصال سرور نیاز دارد.');
    return _rpcRows(await client.rpc('list_my_incoming_venue_booking_requests_v15'));
  }

  static Future<List<Map<String, dynamic>>> fetchOutgoingVenueBookingRequestsV15() async {
    final client = _supabase;
    if (client == null) throw StateError('درخواست‌های مکان به اتصال سرور نیاز دارد.');
    return _rpcRows(await client.rpc('list_my_outgoing_venue_booking_requests_v15'));
  }

  static Future<void> respondVenueBookingRequestV15({
    required String requestId,
    required String decision,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('پاسخ به درخواست به اتصال سرور نیاز دارد.');
    await client.rpc('respond_venue_booking_request_v15', params: {
      'p_request_id': requestId,
      'p_decision': decision,
      'p_note': note.trim(),
    });
  }

  static Future<void> withdrawVenueBookingRequestV15({
    required String requestId,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('پس‌گرفتن پذیرش به اتصال سرور نیاز دارد.');
    await client.rpc('withdraw_my_venue_booking_request_v15', params: {
      'p_request_id': requestId,
      'p_note': note.trim(),
    });
  }

  static Future<void> cancelVenueBookingRequestV15({
    required String requestId,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('لغو درخواست به اتصال سرور نیاز دارد.');
    await client.rpc('cancel_my_venue_booking_request_v15', params: {
      'p_request_id': requestId,
      'p_note': note.trim(),
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyVenueLocationsV15() async {
    final client = _supabase;
    if (client == null) throw StateError('مدیریت مکان‌ها به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_my_venue_locations_v15');
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<String> saveMyVenueLocationV15({
    String? venueId,
    String? businessId,
    required String businessName,
    required String name,
    String? typeId,
    String customTypeLabel = '',
    String province = '',
    required String city,
    required String address,
    String description = '',
    required int capacity,
    List<String> amenities = const [],
    Map<String, dynamic> capabilities = const {},
    bool isPrimary = false,
    String contactPhone = '',
    String website = '',
    String bookingMode = 'request',
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('ذخیره مکان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('save_my_venue_location_v15', params: {
      'p_venue_id': venueId,
      'p_business_id': businessId,
      'p_business_name': businessName,
      'p_name': name,
      'p_type_id': typeId,
      'p_custom_type_label': customTypeLabel,
      'p_province': province,
      'p_city': city,
      'p_address': address,
      'p_description': description,
      'p_capacity': capacity,
      'p_amenities': amenities,
      'p_capabilities': capabilities,
      'p_is_primary': isPrimary,
      'p_contact_phone': contactPhone,
      'p_website': website,
      'p_booking_mode': bookingMode,
    });
    return result.toString();
  }

  static Future<void> archiveMyVenueLocationV15(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('بایگانی مکان به اتصال سرور نیاز دارد.');
    await client.rpc('archive_my_venue_location_v15', params: {'p_venue_id': venueId});
  }

  static Future<void> setMyPrimaryVenueLocationV15(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('تغییر مکان اصلی به اتصال سرور نیاز دارد.');
    await client.rpc('set_my_primary_venue_location_v15', params: {'p_venue_id': venueId});
  }

  static Future<List<Map<String, dynamic>>> fetchMyVenueSpacesV15(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('فضاهای مکان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_my_venue_spaces_v15', params: {'p_venue_id': venueId});
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<String> saveMyVenueSpaceV15({
    String? spaceId,
    required String venueId,
    required String name,
    String spaceType = 'general',
    String description = '',
    required int capacityMin,
    required int capacityMax,
    List<String> amenities = const [],
    List<String> equipment = const [],
    String bookingMode = 'request',
    bool active = true,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('ذخیره فضای داخلی به اتصال سرور نیاز دارد.');
    final result = await client.rpc('save_my_venue_space_v15', params: {
      'p_space_id': spaceId,
      'p_venue_id': venueId,
      'p_name': name,
      'p_space_type': spaceType,
      'p_description': description,
      'p_capacity_min': capacityMin,
      'p_capacity_max': capacityMax,
      'p_amenities': amenities,
      'p_equipment': equipment,
      'p_booking_mode': bookingMode,
      'p_is_active': active,
    });
    return result.toString();
  }

  static Future<void> archiveMyVenueSpaceV15(String spaceId) async {
    final client = _supabase;
    if (client == null) throw StateError('بایگانی فضای داخلی به اتصال سرور نیاز دارد.');
    await client.rpc('archive_my_venue_space_v15', params: {'p_space_id': spaceId});
  }

  static Future<List<Map<String, dynamic>>> fetchMyVenueMenuV15(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('مدیریت منو به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_my_venue_menu_v15', params: {'p_venue_id': venueId});
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveMyVenueMenuItemV15({
    required String venueId,
    String? itemId,
    required String title,
    required String description,
    required int price,
    required bool active,
    int? stockLimit,
    int? preparationMinutes,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('ذخیره منو به اتصال سرور نیاز دارد.');
    await client.rpc('save_my_venue_menu_item_v15', params: {
      'p_venue_id': venueId,
      'p_item_id': itemId,
      'p_title': title,
      'p_description': description,
      'p_price': price,
      'p_active': active,
      'p_stock_limit': stockLimit,
      'p_preparation_minutes': preparationMinutes,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyVenueOrdersV15(String venueId) async {
    final client = _supabase;
    if (client == null) throw StateError('سفارش‌های مکان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('list_my_venue_orders_v15', params: {'p_venue_id': venueId});
    return (result as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<Map<String, dynamic>> fetchMyVenueProfileV14() async {
    final client = _supabase;
    if (client == null) throw StateError('مدیریت پروفایل میزبان به اتصال سرور نیاز دارد.');
    final result = await client.rpc('get_my_venue_profile_v14');
    if (result == null) throw StateError('پروفایل میزبان پیدا نشد.');
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>> updateMyVenueProfileV14(
    Map<String, dynamic> profile,
  ) async {
    final client = _supabase;
    if (client == null) throw StateError('ذخیره پروفایل میزبان به اتصال سرور نیاز دارد.');
    final result = await client.rpc(
      'update_my_venue_profile_v14',
      params: {'p_profile': profile},
    );
    if (result == null) throw StateError('پاسخ معتبری از سرور دریافت نشد.');
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<Map<String, dynamic>?> fetchPublicProfessionalProfile({
    required String userId,
    required String role,
  }) async {
    final client = _supabase;
    if (client == null) {
      throw StateError('نمایش پروفایل عمومی به اتصال سرور نیاز دارد.');
    }
    if (!const {'venue', 'coordinator', 'organizer'}.contains(role)) {
      throw ArgumentError.value(role, 'role', 'نقش حرفه‌ای نامعتبر است.');
    }
    final result = await client.rpc(
      'get_public_professional_profile_v14',
      params: {'p_user_id': userId, 'p_role': role},
    );
    if (result == null) return null;
    return Map<String, dynamic>.from(result as Map);
  }

  static String venuePublicImageUrl(String storagePath) {
    final client = _supabase;
    if (client == null) throw StateError('اتصال سرور در دسترس نیست.');
    return client.storage.from('venue-public-media').getPublicUrl(storagePath);
  }

  static Future<void> deleteVenuePublicImages(List<String> storagePaths) async {
    final client = _supabase;
    final userId = currentUserId;
    if (client == null || userId == null) {
      throw StateError('برای حذف تصویر باید وارد حساب شده باشی.');
    }
    final owned = storagePaths
        .where((path) => path.split('/').first == userId)
        .toList();
    if (owned.isNotEmpty) {
      await client.storage.from('venue-public-media').remove(owned);
    }
  }

  /// Returns a short-lived signed URL for an owner's/admin's private evidence.
  static Future<String> createProfessionalDocumentSignedUrl(
    String storagePath, {
    int expiresInSeconds = 120,
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('اتصال سرور در دسترس نیست.');
    final seconds = expiresInSeconds.clamp(30, 600).toInt();
    return client.storage
        .from('professional-verification')
        .createSignedUrl(storagePath, seconds);
  }

  /// Admin review: approved, rejected, or needs_changes.
  static Future<void> reviewProfessionalRoleApplication({
    required String requestId,
    required String decision,
    String reviewerNote = '',
  }) async {
    final client = _supabase;
    if (client == null) throw StateError('اتصال سرور در دسترس نیست.');
    await client.rpc(
      'review_professional_role_application',
      params: {
        'p_request_id': requestId,
        'p_decision': decision,
        'p_reviewer_note': reviewerNote,
      },
    );
  }

  /// Fetches the professional applications and their role-specific evidence.
  /// This query is intentionally admin-only through the database RLS policies.
  static Future<Map<String, dynamic>> fetchMyProfessionalProfileV17(
    String role,
  ) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای دریافت پروفایل حرفه‌ای باید وارد حساب شوی.');
    }
    final result = await client.rpc(
      'get_my_professional_profile_v17',
      params: {'p_role': role},
    );
    if (result is! Map) throw StateError('PROFESSIONAL_PROFILE_RESPONSE_INVALID');
    return Map<String, dynamic>.from(result);
  }

  static Future<Map<String, dynamic>> updateMyProfessionalProfileV17({
    required String role,
    required Map<String, dynamic> profile,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('برای ذخیره پروفایل حرفه‌ای باید وارد حساب شوی.');
    }
    final result = await client.rpc(
      'update_my_professional_profile_v17',
      params: {'p_role': role, 'p_profile': profile},
    );
    if (result is! Map) throw StateError('PROFESSIONAL_PROFILE_SAVE_NOT_CONFIRMED');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> fetchAdminRoleReviewQueueV17({
    String status = 'needs_review',
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('ADMIN_SESSION_REQUIRED');
    }
    final result = await client.rpc(
      'get_admin_role_review_queue_v17',
      params: {'p_status': status, 'p_limit': 100},
    );
    if (result is! List) throw StateError('ROLE_REVIEW_QUEUE_INVALID');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchRoleReviewModerationHistoryV17(
    String reviewId,
  ) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('ADMIN_SESSION_REQUIRED');
    }
    final result = await client.rpc(
      'get_role_review_moderation_history_v17',
      params: {'p_review_id': reviewId},
    );
    if (result is! List) throw StateError('ROLE_REVIEW_HISTORY_INVALID');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> moderateRoleReviewV17({
    required String reviewId,
    required String decision,
    required String note,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('ADMIN_SESSION_REQUIRED');
    }
    await client.rpc('moderate_role_review_v17', params: {
      'p_review_id': reviewId,
      'p_decision': decision,
      'p_note': note,
    });
  }

  static Future<void> resolveRoleReviewAppealV17({
    required String appealId,
    required String decision,
    required String note,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('ADMIN_SESSION_REQUIRED');
    }
    await client.rpc('resolve_role_review_appeal_v17', params: {
      'p_appeal_id': appealId,
      'p_decision': decision,
      'p_note': note,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyAuthoredRoleReviewsV17() async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('AUTH_REQUIRED');
    }
    final result = await client.rpc('list_my_authored_role_reviews_v17');
    if (result is! List) throw StateError('AUTHORED_ROLE_REVIEWS_INVALID');
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  static Future<void> submitRoleReviewAppealV17({
    required String reviewId,
    required String reason,
  }) async {
    final client = _supabase;
    if (client == null || currentUserId == null) {
      throw StateError('AUTH_REQUIRED');
    }
    await client.rpc('submit_role_review_appeal_v17', params: {
      'p_review_id': reviewId,
      'p_reason': reason,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchProfessionalRoleApplications({
    bool openOnly = true,
  }) async {
    final client = _supabase;
    if (client == null) return const [];
    var query = client
        .from('role_requests')
        .select(
          'id,user_id,requested_role,note,status,reviewer_note,created_at',
        );
    if (openOnly) {
      query = query.inFilter('status', ['pending', 'needs_changes']);
    }
    final rows = await query.order('created_at', ascending: false);
    final output = <Map<String, dynamic>>[];
    for (final raw in rows as List) {
      final request = Map<String, dynamic>.from(raw as Map);
      final role = '${request['requested_role']}';
      final userId = '${request['user_id']}';
      final profileTable = switch (role) {
        'venue' => 'venue_profiles',
        'coordinator' => 'coordinator_profiles',
        'organizer' => 'organizer_profiles',
        _ => null,
      };
      Map<String, dynamic> roleProfile = {};
      if (profileTable != null) {
        final profileRows = await client
            .from(profileTable)
            .select()
            .eq('user_id', userId)
            .limit(1);
        if ((profileRows as List).isNotEmpty) {
          roleProfile = Map<String, dynamic>.from(profileRows.first as Map);
        }
      }
      final docs = await client
          .from('professional_role_documents')
          .select(
            'id,role,document_type,storage_path,file_name,mime_type,byte_size,created_at',
          )
          .eq('role_request_id', '${request['id']}')
          .order('created_at');
      final history = await client
          .from('professional_role_review_history')
          .select('decision,reviewer_note,created_at')
          .eq('role_request_id', '${request['id']}')
          .order('created_at', ascending: false);
      request['professional_profile'] = roleProfile;
      request['documents'] = (docs as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      request['review_history'] = (history as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      output.add(request);
    }
    return output;
  }

  /// Resubmits a professional application after an administrator requested changes.
  static Future<String> resubmitProfessionalRoleApplication({
    required String requestId,
    required Map<String, dynamic> profile,
    required List<Map<String, dynamic>> documents,
    String note = '',
  }) async {
    final client = _supabase;
    if (client == null) {
      throw StateError('ارسال مجدد درخواست فقط در حالت متصل ممکن است.');
    }
    final result = await client.rpc(
      'resubmit_professional_role_application_v14',
      params: {
        'p_request_id': requestId,
        'p_note': note,
        'p_profile': profile,
        'p_documents': documents,
      },
    );
    return result.toString();
  }

  static Future<void> withdrawProfessionalRoleApplication(
    String requestId,
  ) async {
    final client = _supabase;
    if (client == null) {
      throw StateError('انصراف از درخواست فقط در حالت متصل ممکن است.');
    }
    await client.rpc(
      'withdraw_professional_role_application',
      params: {'p_request_id': requestId},
    );
  }

  /// User-facing application history. RLS restricts this query to the owner.
  static Future<List<Map<String, dynamic>>>
  fetchMyProfessionalRoleApplications() async {
    final client = _supabase;
    final userId = currentUserId;
    if (client == null || userId == null) return const [];
    final rows = await client
        .from('role_requests')
        .select(
          'id,user_id,requested_role,note,status,reviewer_note,created_at,reviewed_at,revision,last_submitted_at',
        )
        .eq('user_id', userId)
        .inFilter('requested_role', ['venue', 'coordinator', 'organizer'])
        .order('created_at', ascending: false);

    final output = <Map<String, dynamic>>[];
    for (final raw in rows as List) {
      final request = Map<String, dynamic>.from(raw as Map);
      final role = '${request['requested_role']}';
      final profileTable = switch (role) {
        'venue' => 'venue_profiles',
        'coordinator' => 'coordinator_profiles',
        'organizer' => 'organizer_profiles',
        _ => null,
      };
      Map<String, dynamic> roleProfile = {};
      if (profileTable != null) {
        final profileRows = await client
            .from(profileTable)
            .select()
            .eq('user_id', userId)
            .limit(1);
        if ((profileRows as List).isNotEmpty) {
          roleProfile = Map<String, dynamic>.from(profileRows.first as Map);
        }
      }
      final docs = await client
          .from('professional_role_documents')
          .select(
            'id,role,document_type,storage_path,file_name,mime_type,byte_size,created_at',
          )
          .eq('role_request_id', '${request['id']}')
          .order('created_at', ascending: false);
      final history = await client
          .from('professional_role_review_history')
          .select('decision,reviewer_note,created_at')
          .eq('role_request_id', '${request['id']}')
          .order('created_at', ascending: false);
      request['professional_profile'] = roleProfile;
      request['documents'] = (docs as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      request['review_history'] = (history as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      output.add(request);
    }
    return output;
  }

  static Future<List<String>> fetchMyRolesV12() async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) return const ['participant'];
    final rows = await _supabase!
        .from('user_roles')
        .select('role')
        .eq('user_id', userId)
        .eq('status', 'active');
    final roles = <String>{'participant'};
    for (final row in rows as List) {
      roles.add('${(row as Map)['role']}');
    }
    return roles.toList();
  }

  static Future<List<Map<String, dynamic>>> fetchRoleRequestsV6() async {
    if (!AppConfig.useSupabase) return const [];
    final rows = await _supabase!
        .from('role_requests')
        .select()
        .order('created_at', ascending: false);
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchTimelineV14() async {
    if (!AppConfig.useSupabase) return const [];
    final rows = await _supabase!.rpc('list_timeline_feed_v14');
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  // Compatibility alias for older call sites. V14 feed is now authoritative.
  static Future<List<Map<String, dynamic>>> fetchTimelineV6() =>
      fetchTimelineV14();

  static Future<List<Map<String, dynamic>>> fetchTimelineCommentsV14(
    String postId,
  ) async {
    if (!AppConfig.useSupabase) return const [];
    final rows = await _supabase!.rpc(
      'list_timeline_comments_v14',
      params: {'p_post_id': postId},
    );
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<bool> toggleTimelineSaveV14(String postId) async {
    if (!AppConfig.useSupabase) return false;
    final result = await _supabase!.rpc(
      'toggle_timeline_save_v14',
      params: {'p_post_id': postId},
    );
    return result == true;
  }

  static Future<String?> addTimelineCommentV14({
    required String postId,
    required String text,
    required String authorName,
    String? parentCommentId,
  }) async {
    if (!AppConfig.useSupabase) return null;
    final result = await _supabase!.rpc(
      'add_timeline_comment_v18',
      params: {
        'p_post_id': postId,
        'p_text': text,
        'p_parent_comment_id': parentCommentId,
      },
    );
    return result?.toString();
  }

  static Future<void> editTimelineCommentV18({
    required String commentId,
    required String text,
  }) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('edit_timeline_comment_v18', params: {
      'p_comment_id': commentId,
      'p_text': text,
    });
  }

  static Future<void> deleteTimelineCommentV18(String commentId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('delete_timeline_comment_v18', params: {
      'p_comment_id': commentId,
    });
  }

  static Future<int?> recordTimelineShareV14(String postId) async {
    if (!AppConfig.useSupabase) return null;
    final result = await _supabase!.rpc(
      'record_timeline_share_v14',
      params: {'p_post_id': postId},
    );
    if (result is num) return result.toInt();
    return int.tryParse('$result');
  }

  static Future<String?> createTimelinePostV12({
    required String text,
    required String authorName,
    required String roleLabel,
    required String eventTitle,
    String? eventId,
    String contextRole = 'participant',
    List<String> mediaIds = const <String>[],
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return null;
    final result = await _supabase!.rpc('create_timeline_post_v19', params: {
      'p_text': text,
      'p_event_id': eventId,
      'p_media_ids': mediaIds,
      'p_context_role': contextRole,
    });
    return result?.toString();
  }

  static Future<void> editTimelinePostV18({
    required String postId,
    required String text,
  }) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('edit_timeline_post_v18', params: {
      'p_post_id': postId,
      'p_text': text,
    });
  }

  static Future<void> deleteTimelinePostV18(String postId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('delete_timeline_post_v18', params: {
      'p_post_id': postId,
    });
  }

  static Future<void> toggleTimelineLikeV12(String postId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc(
      'toggle_timeline_like_v12',
      params: {'p_post_id': postId},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchStoriesV6() async {
    if (!AppConfig.useSupabase) return const [];
    final rows = await _supabase!.rpc('list_active_stories_v12');
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<String?> createStoryV12({
    required String title,
    required String subtitle,
    required String ownerName,
    required String ownerRole,
    List<String> mediaIds = const <String>[],
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return null;
    final result = await _supabase!.rpc('create_story_v19', params: {
      'p_title': title,
      'p_subtitle': subtitle,
      'p_media_ids': mediaIds,
      'p_context_role': ownerRole,
    });
    return result?.toString();
  }

  static Future<void> deleteMyStoryV18(String storyId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('delete_my_story_v18', params: {
      'p_story_id': storyId,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchCommunitiesV6() async {
    if (!AppConfig.useSupabase) return const [];
    final rows = await _supabase!.rpc('list_communities_v12');
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<String?> createCommunityV12({
    required String title,
    required String description,
    required String type,
    required String ownerName,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return null;
    final result = await _supabase!.rpc('create_community_v18', params: {
      'p_title': title,
      'p_description': description,
      'p_community_type': type,
    });
    return result?.toString();
  }

  static Future<List<Map<String, dynamic>>> fetchCommunityMembersV19(String communityId) async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final result = await _supabase!.rpc('list_community_members_v19', params: {
      'p_community_id': communityId,
    });
    if (result is! List) throw StateError('COMMUNITY_MEMBERS_RESPONSE_INVALID');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<void> manageCommunityMemberV19({
    required String communityId,
    required String targetUserId,
    required String action,
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) throw StateError('AUTH_REQUIRED');
    await _supabase!.rpc('manage_community_member_v19', params: {
      'p_community_id': communityId,
      'p_target_user_id': targetUserId,
      'p_action': action,
    });
  }

  static Future<void> toggleCommunityMembershipV12(String communityId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc(
      'toggle_community_membership_v12',
      params: {'p_community_id': communityId},
    );
  }

  static Future<List<Map<String, dynamic>>> fetchChatRowsV12(
    String roomId,
  ) async {
    if (!AppConfig.useSupabase) return const [];
    final rows = await _supabase!.rpc(
      'list_chat_messages_v12',
      params: {'p_room_id': roomId},
    );
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<List<ChatMessage>> fetchMessages(String roomId) async {
    if (!AppConfig.useSupabase) return const [];
    final userId = currentUserId;
    final rows = await _supabase!.rpc(
      'list_chat_messages_v12',
      params: {'p_room_id': roomId},
    );
    return Future.wait((rows as List).map((row) async {
      final map = Map<String, dynamic>.from(row as Map);
      final created = DateTime.tryParse('${map['created_at']}');
      final time = created == null
          ? ''
          : '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';
      return ChatMessage(
        id: '${map['id']}',
        userId: map['user_id'] as String?,
        text: (map['text'] as String?) ?? '',
        mine: '${map['user_id']}' == userId,
        time: time,
        isDeleted: map['is_deleted'] == true,
        editedAt: map['edited_at']?.toString(),
        media: await MediaService.hydrate(map['media'] as List?),
      );
    }).toList());
  }

  static Stream<List<ChatMessage>> watchMessages(String roomId) {
    if (!AppConfig.useSupabase) {
      return const Stream<List<ChatMessage>>.empty();
    }
    final userId = currentUserId;
    return _supabase!
        .from('chat_messages')
        .stream(primaryKey: ['id'])
        .eq('room_id', roomId)
        .order('created_at')
        .map(
          (rows) => rows.map((map) {
            final created = DateTime.tryParse('${map['created_at']}');
            final time = created == null
                ? ''
                : '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';
            return ChatMessage(
              id: '${map['id']}',
              userId: map['user_id'] as String?,
              text: (map['text'] as String?) ?? '',
              mine: '${map['user_id']}' == userId,
              time: time,
              isDeleted: map['deleted_at'] != null,
              editedAt: map['edited_at']?.toString(),
            );
          }).toList(),
        );
  }

  static Future<String?> sendMessageV12(
    String roomId,
    String text, {
    List<String> mediaIds = const <String>[],
  }) async {
    if (!AppConfig.useSupabase || currentUserId == null) return null;
    final result = await _supabase!.rpc('send_chat_message_v18', params: {
      'p_room_id': roomId,
      'p_text': text,
      'p_media_ids': mediaIds,
    });
    return result?.toString();
  }

  static Future<void> editChatMessageV18({
    required String messageId,
    required String text,
  }) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('edit_chat_message_v18', params: {
      'p_message_id': int.parse(messageId),
      'p_text': text,
    });
  }

  static Future<void> deleteChatMessageV18(String messageId) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('delete_chat_message_v18', params: {
      'p_message_id': int.parse(messageId),
    });
  }

  static Future<void> reportContentV12({
    required String targetType,
    required String targetId,
    required String reason,
  }) async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      if (AppConfig.isProduction || AppConfig.useSupabase) {
        throw StateError('MODERATION_BACKEND_OR_SESSION_REQUIRED');
      }
      return;
    }
    final normalizedTargetType = switch (targetType) {
      'chat_message' => 'message',
      'timeline_post' => 'post',
      'میزبان' || 'user' => 'user',
      'رویداد' || 'event' => 'event',
      'story' || 'community' || 'message' || 'post' || 'comment' || 'event_discussion' || 'event_rating' || 'other' => targetType,
      _ => 'other',
    };
    await _supabase!.rpc(
      'create_moderation_report_v14',
      params: {
        'p_target_type': normalizedTargetType,
        'p_target_id': targetId,
        'p_reason': reason,
        'p_details': '',
      },
    );
  }

  static Future<void> moderateSocialContentV19({
    required String targetType,
    required String targetId,
    required String action,
    required String note,
  }) async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.rpc('moderate_social_content_v19', params: {
      'p_target_type': targetType,
      'p_target_id': targetId,
      'p_action': action,
      'p_note': note,
    });
  }

  static Future<void> blockUserV12(String blockedUserId) async {
    final userId = currentUserId;
    if (!AppConfig.useSupabase || userId == null) {
      if (AppConfig.isProduction || AppConfig.useSupabase) {
        throw StateError('BLOCK_USER_BACKEND_OR_SESSION_REQUIRED');
      }
      return;
    }
    if (blockedUserId == userId) return;
    await _supabase!.rpc('block_user_v20', params: {
      'p_blocked_user_id': blockedUserId,
    });
  }

  static Future<void> unblockUserV20(String blockedUserId) async {
    if (!AppConfig.useSupabase || currentUserId == null) throw StateError('AUTH_REQUIRED');
    await _supabase!.rpc('unblock_user_v20', params: {
      'p_blocked_user_id': blockedUserId,
    });
  }

  static Future<List<Map<String, dynamic>>> fetchMyBlockedUsersV20() async {
    if (!AppConfig.useSupabase || currentUserId == null) return const [];
    final result = await _supabase!.rpc('list_my_blocked_users_v20');
    if (result is! List) throw StateError('BLOCKED_USERS_RESPONSE_INVALID');
    return result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  static Future<void> deleteMyAccountV12() async {
    if (!AppConfig.useSupabase) return;
    await _supabase!.functions.invoke('delete-account');
  }

  static Future<void> addTimelinePostV6({
    required String text,
    required String authorName,
    required String roleLabel,
    required String eventTitle,
    String? eventId,
  }) async {
    await createTimelinePostV12(
      text: text,
      authorName: authorName,
      roleLabel: roleLabel,
      eventTitle: eventTitle,
      eventId: eventId,
    );
  }

  static Future<void> addStoryV6({
    required String title,
    required String subtitle,
    required String ownerName,
    required String ownerRole,
  }) async {
    await createStoryV12(
      title: title,
      subtitle: subtitle,
      ownerName: ownerName,
      ownerRole: ownerRole,
    );
  }

  static Future<void> createCommunityV6({
    required String title,
    required String description,
    required String type,
    required String ownerName,
  }) async {
    await createCommunityV12(
      title: title,
      description: description,
      type: type,
      ownerName: ownerName,
    );
  }

  static Future<void> sendMessage(String roomId, String text) async {
    await sendMessageV12(roomId, text);
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

}