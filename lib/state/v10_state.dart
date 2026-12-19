import 'package:flutter/foundation.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v10_models.dart';
import 'package:patogh/services/platform_services.dart';

class V10State extends ChangeNotifier {
  bool remoteLoading = false;
  String? remoteError;
  final List<Map<String, dynamic>> surpriseInvites = <Map<String, dynamic>>[];
  final Map<String, List<Map<String, dynamic>>> surpriseItems =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, List<Map<String, dynamic>>> surpriseMembers =
      <String, List<Map<String, dynamic>>>{};
  final List<Map<String, dynamic>> golrizonSettlements = <Map<String, dynamic>>[];
  final Set<String> loadedSurpriseItemIds = <String>{};
  final Set<String> loadedSurpriseMemberIds = <String>{};

  PrivateEventPricingConfig privateEventPricing =
      const PrivateEventPricingConfig(
        basePublishFee: 300000,
        includedInvites: 20,
        extraInviteFee: 10000,
        smsUnitFee: 1500,
        boostFee: 250000,
        premiumTemplateFee: 180000,
      );

  final Map<String, PrivateEventPublicationRecord> publicationRecords =
      <String, PrivateEventPublicationRecord>{};

  final List<SurprisePlan> surprises = <SurprisePlan>[
    const SurprisePlan(
      id: 'surprise-1',
      title: 'تولد غافلگیرکننده برای سارا',
      occasion: 'تولد',
      targetLabel: '@sara_patogh',
      revealLabel: 'جمعه، ساعت ۲۰',
      audienceLabel: 'دوستان نزدیک',
      invitedCount: 12,
      joinedCount: 9,
      hiddenFromTarget: true,
      status: SurpriseStatus.inviting,
      isCreator: true,
      canManage: true,
      canInvite: true,
    ),
  ];

  final List<GolrizonCampaign> golrizons = <GolrizonCampaign>[
    const GolrizonCampaign(
      id: 'gol-1',
      title: 'یک صندلی برای یک هم‌پاتوقی',
      purpose: GolrizonPurpose.eventSeat,
      beneficiaryLabel: 'هویت برای عموم مخفی است',
      goalAmount: 850000,
      raisedAmount: 620000,
      deadlineLabel: 'تا ۳ روز دیگر',
      eventId: 'breakfast-01',
      eventTitle: 'قرار صبحانه پاتوق',
      beneficiaryVerified: true,
      publicListing: true,
      status: GolrizonStatus.active,
      contributorCount: 8,
    ),
    const GolrizonCampaign(
      id: 'gol-2',
      title: 'گل‌ریزون برای تهیه بسته‌های فرهنگی کودک',
      purpose: GolrizonPurpose.charity,
      beneficiaryLabel: 'پویش تأییدشده پاتوق',
      goalAmount: 5000000,
      raisedAmount: 3400000,
      deadlineLabel: 'تا پایان ماه',
      beneficiaryVerified: true,
      publicListing: true,
      status: GolrizonStatus.active,
      contributorCount: 31,
    ),
  ];

  final List<GolrizonContribution> contributions = <GolrizonContribution>[];

  static SurpriseStatus _surpriseStatus(String? value) => switch (value) {
        'inviting' => SurpriseStatus.inviting,
        'ready' => SurpriseStatus.ready,
        'revealed' => SurpriseStatus.revealed,
        'cancelled' => SurpriseStatus.cancelled,
        _ => SurpriseStatus.planning,
      };

  static GolrizonPurpose _golrizonPurpose(String? value) => switch (value) {
        'charity' => GolrizonPurpose.charity,
        'personal_help' => GolrizonPurpose.personalHelp,
        'community_cause' => GolrizonPurpose.communityCause,
        _ => GolrizonPurpose.eventSeat,
      };

  static String _golrizonPurposeKey(GolrizonPurpose value) => switch (value) {
        GolrizonPurpose.eventSeat => 'event_seat',
        GolrizonPurpose.charity => 'charity',
        GolrizonPurpose.personalHelp => 'personal_help',
        GolrizonPurpose.communityCause => 'community_cause',
      };

  static GolrizonStatus _golrizonStatus(String? value) => switch (value) {
        'active' => GolrizonStatus.active,
        'funded' => GolrizonStatus.funded,
        'closed' => GolrizonStatus.closed,
        'rejected' => GolrizonStatus.rejected,
        _ => GolrizonStatus.pendingApproval,
      };

  static String _dateLabel(dynamic value) {
    if (value == null) return 'بدون مهلت مشخص';
    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return value.toString();
    final local = parsed.toLocal();
    return '${local.year}/${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')}';
  }

  Future<void> loadRemoteData({bool admin = false}) async {
    if (!AppConfig.useSupabase) return;
    golrizonSettlements.clear();
    remoteLoading = true;
    remoteError = null;
    notifyListeners();
    try {
      final surpriseRows = await PlatformServices.fetchMySurprisesV14();
      surprises
        ..clear()
        ..addAll(surpriseRows.map((row) => SurprisePlan(
              id: row['id']?.toString() ?? '',
              title: row['title']?.toString() ?? 'سورپرایز',
              occasion: row['occasion']?.toString() ?? '',
              targetLabel: row['target_label']?.toString() ?? 'فرد هدف',
              revealLabel: _dateLabel(row['reveal_at']),
              audienceLabel: row['audience_label']?.toString() ?? 'همراهان دعوت‌شده',
              invitedCount: (row['invited_count'] as num?)?.toInt() ?? 0,
              joinedCount: (row['joined_count'] as num?)?.toInt() ?? 0,
              hiddenFromTarget: row['hidden_from_target'] == true,
              status: _surpriseStatus(row['status']?.toString()),
              isCreator: row['is_creator'] == true,
              canManage: row['can_manage'] == true,
              canInvite: row['can_invite'] == true,
            )));
      surpriseInvites
        ..clear()
        ..addAll(await PlatformServices.fetchMySurpriseInvitesV14());
      final campaignRows = await PlatformServices.fetchGolrizonCampaignsV14(admin: admin);
      golrizons
        ..clear()
        ..addAll(campaignRows.map((row) => GolrizonCampaign(
              id: row['id']?.toString() ?? '',
              title: row['title']?.toString() ?? '',
              purpose: _golrizonPurpose(row['purpose']?.toString()),
              beneficiaryLabel: row['beneficiary_label']?.toString() ?? 'ذی‌نفع پس از بررسی اعلام می‌شود',
              goalAmount: (row['goal_amount'] as num?)?.toInt() ?? 0,
              raisedAmount: (row['raised_amount'] as num?)?.toInt() ?? 0,
              deadlineLabel: _dateLabel(row['deadline_at']),
              eventId: row['event_id']?.toString(),
              eventTitle: row['event_title']?.toString(),
              beneficiaryVerified: row['beneficiary_verified'] == true,
              publicListing: row['public_listing'] == true,
              status: _golrizonStatus(row['status']?.toString()),
              contributorCount: (row['contributor_count'] as num?)?.toInt() ?? 0,
            )));
      if (admin) {
        golrizonSettlements
          ..addAll(await PlatformServices.fetchGolrizonSettlementsV14());
      }
    } catch (error) {
      remoteError = error.toString();
      rethrow;
    } finally {
      remoteLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadSurpriseMembers(String surpriseId) async {
    if (!AppConfig.useSupabase) return;
    loadedSurpriseMemberIds.add(surpriseId);
    surpriseMembers[surpriseId] = await PlatformServices.fetchSurpriseMembersV14(surpriseId);
    notifyListeners();
  }

  Future<void> removeSurpriseCompanion({required String surpriseId, required String memberId}) async {
    if (!AppConfig.useSupabase) return;
    await PlatformServices.removeSurpriseCompanionV14(surpriseId: surpriseId, memberId: memberId);
    await loadSurpriseMembers(surpriseId);
    await loadRemoteData();
  }

  Future<void> updateSurpriseCompanionRole({required String surpriseId, required String memberId, required String role}) async {
    if (!AppConfig.useSupabase) return;
    await PlatformServices.updateSurpriseCompanionRoleV14(surpriseId: surpriseId, memberId: memberId, role: role);
    await loadSurpriseMembers(surpriseId);
  }

  Future<void> loadSurpriseItems(String surpriseId) async {
    if (!AppConfig.useSupabase) return;
    loadedSurpriseItemIds.add(surpriseId);
    surpriseItems[surpriseId] = await PlatformServices.fetchSurpriseItemsV14(surpriseId);
    notifyListeners();
  }


  Future<void> refreshLoadedSurpriseDetails() async {
    if (!AppConfig.useSupabase) return;
    final visibleIds = surprises.map((item) => item.id).toSet();
    loadedSurpriseItemIds.removeWhere((id) => !visibleIds.contains(id));
    loadedSurpriseMemberIds.removeWhere((id) => !visibleIds.contains(id));
    surpriseItems.removeWhere((id, _) => !visibleIds.contains(id));
    surpriseMembers.removeWhere((id, _) => !visibleIds.contains(id));
    final itemIds = loadedSurpriseItemIds.toList(growable: false);
    final memberIds = loadedSurpriseMemberIds.toList(growable: false);
    await Future.wait([
      ...itemIds.map(loadSurpriseItems),
      ...memberIds.map(loadSurpriseMembers),
    ]);
  }

  void clearAccountData() {
    remoteLoading = false;
    remoteError = null;
    surpriseInvites.clear();
    surpriseItems.clear();
    surpriseMembers.clear();
    loadedSurpriseItemIds.clear();
    loadedSurpriseMemberIds.clear();
    surprises.clear();
    golrizons.clear();
    golrizonSettlements.clear();
    contributions.clear();
    publicationRecords.clear();
    notifyListeners();
  }

  PrivateEventPublicationRecord publicationFor(String eventId) {
    return publicationRecords[eventId] ??
        PrivateEventPublicationRecord(eventId: eventId);
  }

  PrivateEventPublicationQuote quotePrivateEvent({
    required int inviteCount,
    int smsCount = 0,
    bool includeBoost = false,
    bool premiumTemplate = false,
  }) {
    final extraInvites = (inviteCount - privateEventPricing.includedInvites)
        .clamp(0, 1000000)
        .toInt();
    return PrivateEventPublicationQuote(
      baseFee: privateEventPricing.basePublishFee,
      extraInviteCost: extraInvites * privateEventPricing.extraInviteFee,
      smsCost: smsCount * privateEventPricing.smsUnitFee,
      boostCost: includeBoost ? privateEventPricing.boostFee : 0,
      premiumTemplateCost: premiumTemplate ? privateEventPricing.premiumTemplateFee : 0,
    );
  }

  Future<void> payAndPublishPrivateEvent({
    required String eventId,
    required PrivateEventPublicationQuote quote,
    required bool boostEnabled,
    required bool premiumTemplateEnabled,
  }) async {
    if (AppConfig.useSupabase) {
      throw StateError('PRIVATE_EVENT_PAYMENT_NOT_INCLUDED_IN_THIS_BATCH');
    }
    publicationRecords[eventId] = PrivateEventPublicationRecord(
      eventId: eventId,
      amountPaid: quote.total,
      paid: true,
      published: true,
      boostEnabled: boostEnabled,
      premiumTemplateEnabled: premiumTemplateEnabled,
    );
    notifyListeners();
  }

  Future<void> updatePrivateEventPricing(PrivateEventPricingConfig config) async {
    privateEventPricing = config;
    notifyListeners();
  }

  Future<void> createSurprise({
    required String title,
    required String occasion,
    required String targetLabel,
    required String revealLabel,
    required String audienceLabel,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.createSurpriseV14(
        title: title,
        occasion: occasion,
        targetPhone: targetLabel,
        revealAt: DateTime.tryParse(revealLabel),
      );
      await loadRemoteData();
      return;
    }
    surprises.insert(0, SurprisePlan(
      id: 'surprise-${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      occasion: occasion,
      targetLabel: targetLabel,
      revealLabel: revealLabel,
      audienceLabel: audienceLabel,
      invitedCount: 0,
      joinedCount: 0,
      hiddenFromTarget: true,
      status: SurpriseStatus.planning,
      isCreator: true,
      canManage: true,
      canInvite: true,
    ));
    notifyListeners();
  }

  Future<void> inviteToSurprise(
    String surpriseId, {
    required String phone,
    String memberRole = 'collaborator',
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.inviteSurpriseCompanionV14(
        surpriseId: surpriseId,
        phone: phone,
        memberRole: memberRole,
      );
      await loadRemoteData();
      return;
    }
    final index = surprises.indexWhere((item) => item.id == surpriseId);
    if (index == -1) return;
    final current = surprises[index];
    surprises[index] = current.copyWith(
      invitedCount: current.invitedCount + 1,
      status: SurpriseStatus.inviting,
    );
    notifyListeners();
  }

  Future<void> respondSurpriseInvite(String memberId, {required bool accept}) async {
    if (!AppConfig.useSupabase) return;
    await PlatformServices.respondSurpriseInviteV14(memberId: memberId, accept: accept);
    await loadRemoteData();
  }

  Future<void> addSurpriseItem({
    required String surpriseId,
    required String itemType,
    required String body,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.addSurpriseItemV14(
        surpriseId: surpriseId,
        itemType: itemType,
        body: body,
      );
      await loadSurpriseItems(surpriseId);
      return;
    }
    final items = surpriseItems.putIfAbsent(surpriseId, () => <Map<String, dynamic>>[]);
    items.add({'id': 'local-${DateTime.now().microsecondsSinceEpoch}', 'item_type': itemType, 'body': body, 'completed': false});
    notifyListeners();
  }

  Future<void> revealSurprise(String surpriseId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.revealSurpriseV14(surpriseId);
      await loadRemoteData();
      return;
    }
    final index = surprises.indexWhere((item) => item.id == surpriseId);
    if (index == -1) return;
    surprises[index] = surprises[index].copyWith(
      hiddenFromTarget: false,
      status: SurpriseStatus.revealed,
    );
    notifyListeners();
  }

  Future<void> createGolrizon({
    required String title,
    required GolrizonPurpose purpose,
    required String beneficiaryLabel,
    required int goalAmount,
    required String deadlineLabel,
    String? eventId,
    String? eventTitle,
  }) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.createGolrizonCampaignV14(
        purpose: _golrizonPurposeKey(purpose),
        title: title,
        description: beneficiaryLabel,
        beneficiaryLabel: beneficiaryLabel,
        goalAmount: goalAmount,
        deadlineAt: DateTime.tryParse(deadlineLabel),
        linkedEventId: eventId,
      );
      await loadRemoteData();
      return;
    }
    golrizons.insert(0, GolrizonCampaign(
      id: 'gol-${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      purpose: purpose,
      beneficiaryLabel: beneficiaryLabel,
      goalAmount: goalAmount,
      raisedAmount: 0,
      deadlineLabel: deadlineLabel,
      eventId: eventId,
      eventTitle: eventTitle,
      beneficiaryVerified: false,
      publicListing: true,
      status: GolrizonStatus.pendingApproval,
      contributorCount: 0,
    ));
    notifyListeners();
  }

  Future<void> approveGolrizon(String campaignId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.reviewGolrizonCampaignV14(campaignId: campaignId, approve: true);
      await loadRemoteData(admin: true);
      return;
    }
    final index = golrizons.indexWhere((item) => item.id == campaignId);
    if (index == -1) return;
    golrizons[index] = golrizons[index].copyWith(
      beneficiaryVerified: true,
      status: GolrizonStatus.active,
    );
    notifyListeners();
  }

  Future<void> rejectGolrizon(String campaignId) async {
    if (AppConfig.useSupabase) {
      await PlatformServices.reviewGolrizonCampaignV14(campaignId: campaignId, approve: false);
      await loadRemoteData(admin: true);
      return;
    }
    final index = golrizons.indexWhere((item) => item.id == campaignId);
    if (index == -1) return;
    golrizons[index] = golrizons[index].copyWith(status: GolrizonStatus.rejected);
    notifyListeners();
  }

  Future<PaymentStartResult> startContribution({
    required String campaignId,
    required int amount,
    required bool anonymous,
  }) async {
    if (AppConfig.useSupabase) {
      return PlatformServices.createGolrizonContributionPayment(
        campaignId: campaignId,
        amount: amount,
        anonymous: anonymous,
      );
    }
    GolrizonCampaign? campaign;
    for (final item in golrizons) {
      if (item.id == campaignId) { campaign = item; break; }
    }
    if (campaign == null) throw StateError('CAMPAIGN_NOT_FOUND');
    await contribute(
      campaignId: campaignId,
      contributorLabel: anonymous ? 'ناشناس' : 'کاربر پاتوق',
      amount: amount,
      anonymous: anonymous,
    );
    return const PaymentStartResult(demo: true);
  }

  Future<void> closeGolrizonCampaign(String campaignId) async {
    await PlatformServices.closeGolrizonCampaignV14(campaignId);
    await loadRemoteData(admin: true);
  }

  Future<void> createSettlement({
    required String campaignId,
    required int amount,
    required String destinationType,
    required String destinationReference,
  }) async {
    await PlatformServices.createGolrizonSettlementV14(
      campaignId: campaignId,
      amount: amount,
      destinationType: destinationType,
      destinationReference: destinationReference,
    );
    await loadRemoteData(admin: true);
  }

  Future<void> transitionSettlement({
    required String settlementId,
    required String action,
    String? transferReference,
    String? reviewNote,
  }) async {
    await PlatformServices.transitionGolrizonSettlementV14(
      settlementId: settlementId,
      action: action,
      transferReference: transferReference,
      reviewNote: reviewNote,
    );
    await loadRemoteData(admin: true);
  }

  Future<void> contribute({
    required String campaignId,
    required String contributorLabel,
    required int amount,
    required bool anonymous,
  }) async {
    if (AppConfig.useSupabase) {
      throw StateError('USE_SECURE_GOLRIZON_PAYMENT_INTENT');
    }
    if (amount <= 0) return;
    final index = golrizons.indexWhere((item) => item.id == campaignId);
    if (index == -1) return;
    final current = golrizons[index];
    if (current.status != GolrizonStatus.active) return;
    final actualAmount = amount.clamp(0, current.remaining).toInt();
    if (actualAmount <= 0) return;
    contributions.insert(0, GolrizonContribution(
      id: 'contribution-${DateTime.now().microsecondsSinceEpoch}',
      campaignId: campaignId,
      contributorLabel: anonymous ? 'ناشناس' : contributorLabel,
      amount: actualAmount,
      anonymous: anonymous,
      createdAtLabel: 'همین الان',
    ));
    final updatedRaised = current.raisedAmount + actualAmount;
    golrizons[index] = current.copyWith(
      raisedAmount: updatedRaised,
      contributorCount: current.contributorCount + 1,
      status: updatedRaised >= current.goalAmount ? GolrizonStatus.funded : GolrizonStatus.active,
    );
    notifyListeners();
  }
}

final V10State v10State = V10State();
