import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 27 canonical `customers.*` function keys matching Hosting SQL catalog.
abstract final class CustomersFunctionKeys {
  static const overviewLanding = 'customers.overview.overview_landing';
  static const customerCount = 'customers.overview.customer_count';
  static const newCustomerCount = 'customers.overview.new_customer_count';
  static const repeatCustomerRate = 'customers.overview.repeat_customer_rate';
  static const customerProfileView =
      'customers.customer_directory.customer_profile_view';
  static const nameAndPhoneSearch =
      'customers.customer_directory.name_and_phone_search';
  static const addCustomer = 'customers.customer_directory.add_customer';
  static const customerPreferences =
      'customers.customer_directory.customer_preferences';
  static const addressesAndPreferredAddress =
      'customers.customer_directory.addresses_and_preferred_address';
  static const taxIdentity = 'customers.customer_directory.tax_identity';
  static const reviewedProfileMerge =
      'customers.customer_directory.reviewed_profile_merge';
  static const createGroup = 'customers.customer_groups.create_group';
  static const assignGroup = 'customers.customer_groups.assign_group';
  static const retailAndWholesaleClassification =
      'customers.customer_groups.retail_and_wholesale_classification';
  static const loyaltyProgramRules =
      'customers.loyalty_rewards.loyalty_program_rules';
  static const earnPointsOnEligibleSale =
      'customers.loyalty_rewards.earn_points_on_eligible_sale';
  static const reversePointsForReturnOrVoid =
      'customers.loyalty_rewards.reverse_points_for_return_or_void';
  static const redeemPoints = 'customers.loyalty_rewards.redeem_points';
  static const customerSpecificOfferEligibility =
      'customers.loyalty_rewards.customer_specific_offer_eligibility';
  static const creditLinkedTab = 'customers.credit_dues.credit_linked_tab';
  static const recordCommunicationConsent =
      'customers.communication_engagement.record_communication_consent';
  static const greetingTemplateManagement =
      'customers.communication_engagement.greeting_template_management';
  static const manualWhatsappSharing =
      'customers.communication_engagement.manual_whatsapp_sharing';
  static const recordCustomerFeedback =
      'customers.feedback_insights.record_customer_feedback';
  static const createComplaint = 'customers.feedback_insights.create_complaint';
  static const customerVisitFrequency =
      'customers.feedback_insights.customer_visit_frequency';
  static const customerRetentionSummary =
      'customers.feedback_insights.customer_retention_summary';

  static const all = <String>[
    overviewLanding,
    customerCount,
    newCustomerCount,
    repeatCustomerRate,
    customerProfileView,
    nameAndPhoneSearch,
    addCustomer,
    customerPreferences,
    addressesAndPreferredAddress,
    taxIdentity,
    reviewedProfileMerge,
    createGroup,
    assignGroup,
    retailAndWholesaleClassification,
    loyaltyProgramRules,
    earnPointsOnEligibleSale,
    reversePointsForReturnOrVoid,
    redeemPoints,
    customerSpecificOfferEligibility,
    creditLinkedTab,
    recordCommunicationConsent,
    greetingTemplateManagement,
    manualWhatsappSharing,
    recordCustomerFeedback,
    createComplaint,
    customerVisitFrequency,
    customerRetentionSummary,
  ];
}

class CustomersSnapshot {
  const CustomersSnapshot({
    required this.policy,
    required this.customers,
    required this.groups,
    required this.rewards,
    required this.interactions,
    required this.obligations,
    required this.totalLoyaltyPoints,
    required this.customerCount,
    required this.creditAvailable,
    required this.totalReceivablePaise,
    this.newCustomerCount = 0,
    this.repeatCustomerRatePct = 0.0,
    this.groupMembers = const [],
    this.templates = const [],
    this.preferencesByParty = const {},
    this.loyaltyPointsByParty = const {},
    this.visitCountByParty = const {},
    this.consentByParty = const {},
    this.loyaltyRuleSummary = '1 pt per ₹100 eligible sale · 1 pt = ₹1 value',
    this.pointsPerHundredRupees = 1,
    this.averageRating = 0.0,
    this.openComplaintsCount = 0,
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> customers;
  final List<Map<String, Object?>> groups;
  final List<Map<String, Object?>> rewards;
  final List<Map<String, Object?>> interactions;
  final List<Map<String, Object?>> obligations;
  final int totalLoyaltyPoints;
  final int customerCount;
  final bool creditAvailable;
  final int totalReceivablePaise;
  final int newCustomerCount;
  final double repeatCustomerRatePct;
  final List<Map<String, Object?>> groupMembers;
  final List<Map<String, Object?>> templates;
  final Map<String, String> preferencesByParty;
  final Map<String, int> loyaltyPointsByParty;
  final Map<String, int> visitCountByParty;
  final Map<String, String> consentByParty;
  final String loyaltyRuleSummary;
  final int pointsPerHundredRupees;
  final double averageRating;
  final int openComplaintsCount;

  String partyName(String partyUid) {
    for (final c in customers) {
      if ('${c['party_uid']}' == partyUid) return '${c['party_name']}';
    }
    return partyUid.trim().isEmpty ? '' : 'Customer';
  }

  List<String> groupsForParty(String partyUid) {
    final uids = groupMembers
        .where((m) => '${m['party_uid']}' == partyUid)
        .map((m) => '${m['group_uid']}')
        .toSet();
    return groups
        .where((g) => uids.contains('${g['record_uid']}'))
        .map((g) => '${g['name']}')
        .toList();
  }

  /// Customer-specific offer eligibility based on group membership (VIP/Wholesale)
  /// or loyalty points threshold (>= 25 pts).
  String offerEligibilityLabel(String partyUid) {
    final pts = loyaltyPointsByParty[partyUid] ?? 0;
    final grpUids = groupMembers
        .where((m) => '${m['party_uid']}' == partyUid)
        .map((m) => '${m['group_uid']}')
        .toSet();
    final kinds = groups
        .where((g) => grpUids.contains('${g['record_uid']}'))
        .map((g) => '${g['group_kind']}'.toUpperCase())
        .toSet();
    if (kinds.contains('VIP')) return 'VIP Tier Offer (10% Off)';
    if (kinds.contains('WHOLESALE')) return 'Wholesale Slab Eligible';
    if (pts >= 25) return 'Loyalty Offer Unlocked ($pts pts)';
    return 'Standard Retail';
  }
}

class CustomersService {
  CustomersService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'customers',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  Future<CustomersSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final credit = await ModuleFoundation(
      database,
      moduleCode: 'credit_dues',
    ).loadPolicyInTransaction(txn);
    final mayRead = p.canAny([
      CustomersFunctionKeys.customerProfileView,
      CustomersFunctionKeys.nameAndPhoneSearch,
    ]);
    final customers = mayRead
        ? await txn.rawQuery(
            'SELECT p.* FROM mst_parties p WHERE ${ModuleFoundation.partyScope('CUSTOMER')} '
            'ORDER BY p.party_name,p.party_uid',
            ModuleFoundation.partyScopeArgs(p),
          )
        : <Map<String, Object?>>[];

    // Search-only access must not materialize tax identity, addresses or notes.
    final safeCustomers = p.can(CustomersFunctionKeys.customerProfileView)
        ? customers
        : customers
              .map(
                (r) => <String, Object?>{
                  for (final k in [
                    'party_id',
                    'party_uid',
                    'party_name',
                    'phone',
                    'is_active',
                  ])
                    k: r[k],
                },
              )
              .toList();

    final count = p.can(CustomersFunctionKeys.customerCount)
        ? ModuleFoundation.number(
            (await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM mst_parties p WHERE ${ModuleFoundation.partyScope('CUSTOMER')}',
              ModuleFoundation.partyScopeArgs(p),
            )).single['n'],
          )
        : 0;

    final thirtyDaysAgo = DateTime.now()
        .subtract(const Duration(days: 30))
        .millisecondsSinceEpoch;
    final newCount = p.can(CustomersFunctionKeys.newCustomerCount)
        ? ModuleFoundation.number(
            (await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM mst_parties p WHERE ${ModuleFoundation.partyScope('CUSTOMER')} '
              'AND p.last_updated >= ?',
              [...ModuleFoundation.partyScopeArgs(p), thirtyDaysAgo],
            )).single['n'],
          )
        : 0;

    // Visit frequency & repeat customer rate from posted sales
    final visitMap = <String, int>{};
    var repeatRatePct = 0.0;
    if (p.canAny([
      CustomersFunctionKeys.repeatCustomerRate,
      CustomersFunctionKeys.customerVisitFrequency,
      CustomersFunctionKeys.customerRetentionSummary,
    ])) {
      final visits = await txn.rawQuery(
        'SELECT p.party_uid, COUNT(s.sale_id) AS visits '
        'FROM pos_sales s JOIN mst_parties p ON p.party_id=s.customer_id '
        "WHERE s.branch_id=? AND s.status='POSTED' AND s.deleted_at_ms IS NULL "
        'AND ${ModuleFoundation.partyScope('CUSTOMER')} '
        'GROUP BY p.party_uid',
        [p.branchId, ...ModuleFoundation.partyScopeArgs(p)],
      );
      var billedCustomers = 0;
      var repeatCustomers = 0;
      for (final v in visits) {
        final uid = '${v['party_uid']}';
        final cnt = ModuleFoundation.number(v['visits']);
        visitMap[uid] = cnt;
        if (cnt > 0) billedCustomers++;
        if (cnt >= 2) repeatCustomers++;
      }
      if (billedCustomers > 0) {
        repeatRatePct = (repeatCustomers * 100.0) / billedCustomers;
      }
    }

    final groups =
        p.canAny([
          CustomersFunctionKeys.createGroup,
          CustomersFunctionKeys.assignGroup,
          CustomersFunctionKeys.retailAndWholesaleClassification,
        ])
        ? await txn.query(
            'crm_groups',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'name,record_uid',
          )
        : <Map<String, Object?>>[];

    final groupMembers =
        p.canAny([
          CustomersFunctionKeys.assignGroup,
          CustomersFunctionKeys.createGroup,
          CustomersFunctionKeys.customerSpecificOfferEligibility,
          CustomersFunctionKeys.retailAndWholesaleClassification,
        ])
        ? await txn.query(
            'crm_group_members',
            where: 'branch_id=? AND end_ms IS NULL AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'start_ms DESC',
          )
        : <Map<String, Object?>>[];

    final rewards =
        p.canAny([
          CustomersFunctionKeys.loyaltyProgramRules,
          CustomersFunctionKeys.earnPointsOnEligibleSale,
          CustomersFunctionKeys.redeemPoints,
          CustomersFunctionKeys.reversePointsForReturnOrVoid,
          CustomersFunctionKeys.customerSpecificOfferEligibility,
        ])
        ? await txn.rawQuery(
            'SELECT r.* FROM crm_reward_entries r JOIN mst_parties p ON p.party_uid=r.party_uid '
            'WHERE r.branch_id=? AND r.deleted_at_ms IS NULL '
            'AND ${ModuleFoundation.partyScope('CUSTOMER')} ORDER BY r.event_ms DESC,r.record_uid LIMIT 150',
            [p.branchId, ...ModuleFoundation.partyScopeArgs(p)],
          )
        : <Map<String, Object?>>[];

    final pointsByParty = <String, int>{};
    var totalPts = 0;
    if (p.canAny([
      CustomersFunctionKeys.loyaltyProgramRules,
      CustomersFunctionKeys.customerSpecificOfferEligibility,
    ])) {
      final sums = await txn.rawQuery(
        'SELECT r.party_uid, COALESCE(SUM(r.points_delta),0) AS n FROM crm_reward_entries r '
        'JOIN mst_parties p ON p.party_uid=r.party_uid WHERE r.branch_id=? '
        'AND r.deleted_at_ms IS NULL AND ${ModuleFoundation.partyScope('CUSTOMER')} '
        'GROUP BY r.party_uid',
        [p.branchId, ...ModuleFoundation.partyScopeArgs(p)],
      );
      for (final s in sums) {
        final pts = ModuleFoundation.number(s['n']);
        pointsByParty['${s['party_uid']}'] = pts;
        totalPts += pts;
      }
    }

    // Loyalty rule config
    var ruleSummary = '1 pt per ₹100 eligible sale · 1 pt = ₹1 value';
    var ptsPer100 = 1;
    if (p.can(CustomersFunctionKeys.loyaltyProgramRules)) {
      final rules = await txn.query(
        'ops_document_steps',
        where:
            "branch_id=? AND step_kind='LOYALTY_RULE' AND deleted_at_ms IS NULL",
        whereArgs: [p.branchId],
        orderBy: 'occurred_at_ms DESC',
        limit: 1,
      );
      if (rules.isNotEmpty) {
        ptsPer100 = ModuleFoundation.number(rules.first['charge_paise']).clamp(1, 50);
        final note = '${rules.first['note'] ?? ''}'.trim();
        ruleSummary = note.isNotEmpty
            ? note
            : '$ptsPer100 pt per ₹100 eligible sale · 1 pt = ₹1 value';
      }
    }

    final interactions = await txn.rawQuery(
      'SELECT c.* FROM crm_interactions c JOIN mst_parties p ON p.party_uid=c.party_uid '
      'WHERE c.branch_id=? AND c.deleted_at_ms IS NULL '
      'AND ${ModuleFoundation.partyScope('CUSTOMER')} AND '
      "((c.interaction_kind='FEEDBACK' AND ?=1) OR "
      "(c.interaction_kind='COMPLAINT' AND ?=1) OR "
      "(c.interaction_kind='NOTE' AND ?=1) OR "
      "(c.interaction_kind='CONSENT' AND ?=1)) "
      'ORDER BY c.event_ms DESC,c.record_uid LIMIT 150',
      [
        p.branchId,
        ...ModuleFoundation.partyScopeArgs(p),
        p.can(CustomersFunctionKeys.recordCustomerFeedback) ? 1 : 0,
        p.can(CustomersFunctionKeys.createComplaint) ? 1 : 0,
        p.can(CustomersFunctionKeys.manualWhatsappSharing) ? 1 : 0,
        p.can(CustomersFunctionKeys.recordCommunicationConsent) ? 1 : 0,
      ],
    );

    // Derive consent map, avg rating, and open complaints count
    final consentMap = <String, String>{};
    var ratingSum = 0;
    var ratingCount = 0;
    var openComplaints = 0;
    for (final i in interactions) {
      final kind = '${i['interaction_kind']}';
      final partyUid = '${i['party_uid']}';
      if (kind == 'CONSENT' && !consentMap.containsKey(partyUid)) {
        consentMap[partyUid] = '${i['state']}';
      }
      if (kind == 'FEEDBACK' && i['score'] != null) {
        ratingSum += ModuleFoundation.number(i['score']);
        ratingCount++;
      }
      if (kind == 'COMPLAINT' && i['state'] == 'OPEN') {
        openComplaints++;
      }
    }

    // Customer preferences
    final prefMap = <String, String>{};
    if (p.can(CustomersFunctionKeys.customerPreferences)) {
      final prefs = await txn.query(
        'ops_document_steps',
        where:
            "branch_id=? AND step_kind='CUSTOMER_PREFERENCE' AND deleted_at_ms IS NULL",
        whereArgs: [p.branchId],
        orderBy: 'occurred_at_ms DESC',
      );
      for (final pr in prefs) {
        final uid = '${pr['party_uid'] ?? ''}';
        if (uid.isNotEmpty && !prefMap.containsKey(uid)) {
          prefMap[uid] = '${pr['note'] ?? ''}';
        }
      }
    }

    // Greeting templates
    final templates =
        p.canAny([
          CustomersFunctionKeys.greetingTemplateManagement,
          CustomersFunctionKeys.manualWhatsappSharing,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='GREETING_TEMPLATE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final creditAvailable =
        p.can(CustomersFunctionKeys.creditLinkedTab) &&
        credit.can('credit.accounts.customer_outstanding');
    final obligations = await ModuleFoundation.linkedOutstanding(
      txn,
      p,
      credit,
      consumerKey: CustomersFunctionKeys.creditLinkedTab,
      ownerKey: 'credit.accounts.customer_outstanding',
      side: 'RECEIVABLE',
    );

    return CustomersSnapshot(
      policy: p,
      customers: safeCustomers,
      customerCount: count,
      newCustomerCount: newCount,
      repeatCustomerRatePct: repeatRatePct,
      groups: groups,
      groupMembers: groupMembers,
      rewards: rewards,
      interactions: interactions,
      obligations: obligations,
      templates: templates,
      preferencesByParty: prefMap,
      loyaltyPointsByParty: pointsByParty,
      visitCountByParty: visitMap,
      consentByParty: consentMap,
      loyaltyRuleSummary: ruleSummary,
      pointsPerHundredRupees: ptsPer100,
      averageRating: ratingCount == 0 ? 0.0 : ratingSum / ratingCount,
      openComplaintsCount: openComplaints,
      creditAvailable: creditAvailable,
      totalLoyaltyPoints: totalPts,
      totalReceivablePaise: obligations.fold(
        0,
        (n, r) => n + ModuleFoundation.number(r['outstanding_paise']),
      ),
    );
  });

  Future<int> saveCustomer({
    int? partyId,
    String? newPartyUid,
    int? expectedRowVersion,
    required String name,
    String? phone,
    String? taxNumber,
    String? address,
    bool isActive = true,
  }) => foundation.saveBranchParty(
    side: 'CUSTOMER',
    canonicalKey: CustomersFunctionKeys.addCustomer,
    domain: 'customer',
    name: name,
    phone: phone,
    taxNumber: taxNumber,
    address: address,
    isActive: isActive,
    partyId: partyId,
    newPartyUid: newPartyUid,
    expectedRowVersion: expectedRowVersion,
    addressKey: CustomersFunctionKeys.addressesAndPreferredAddress,
    taxKey: CustomersFunctionKeys.taxIdentity,
  );

  /// Saves customer preferences (`customers.customer_directory.customer_preferences`).
  Future<void> saveCustomerPreferences({
    required String partyUid,
    required String preferences,
  }) async {
    final clean = ModuleFoundation.requiredNote(
      preferences,
      label: 'Customer preferences',
      max: 500,
    );
    final uid = await foundation.newUid(await database.open(), 'pref');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.customerPreferences,
      domain: 'customer',
      aggregateUid: partyUid,
      auditAction: 'SAVE_CUSTOMER_PREFERENCES',
      commandBody: {
        'action': 'save_preferences',
        'fields': {'party_uid': partyUid, 'preferences': clean},
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CUSTOMER_PREFERENCE',
          'party_uid': partyUid,
          'state': 'ACTIVE',
          'request_key': 'pref:$uid',
          'occurred_at_ms': now,
          'note': clean,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Supervisor-reviewed merge of duplicate customer profile into primary profile
  /// (`customers.customer_directory.reviewed_profile_merge`).
  Future<void> mergeCustomerProfiles({
    required String primaryPartyUid,
    required String duplicatePartyUid,
    required String reason,
  }) async {
    if (primaryPartyUid == duplicatePartyUid) {
      throw const FormatException('Select two different customer profiles to merge.');
    }
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Merge review reason',
    );
    final uid = await foundation.newUid(await database.open(), 'mrg');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.reviewedProfileMerge,
      domain: 'customer',
      aggregateUid: primaryPartyUid,
      auditAction: 'REVIEWED_CUSTOMER_MERGE',
      commandBody: {
        'action': 'merge_profiles',
        'fields': {
          'primary_party_uid': primaryPartyUid,
          'duplicate_party_uid': duplicatePartyUid,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor review required for profile merge.');
        }
        final primary = await ModuleFoundation.requireParty(
          txn,
          p,
          primaryPartyUid,
          'CUSTOMER',
        );
        final dup = await ModuleFoundation.requireParty(
          txn,
          p,
          duplicatePartyUid,
          'CUSTOMER',
        );
        // Move interactions & sales to primary
        await txn.update(
          'crm_interactions',
          {'party_uid': primaryPartyUid, 'modified_at_ms': now},
          where: 'branch_id=? AND party_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, duplicatePartyUid],
        );
        await txn.update(
          'pos_sales',
          {'customer_id': primary['party_id'], 'last_updated': now},
          where: 'branch_id=? AND customer_id=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, dup['party_id']],
        );
        // Soft-close duplicate party
        await txn.update(
          'mst_parties',
          {
            'is_active': 0,
            'deleted_at_ms': now,
            'last_updated': now,
            'row_version': ModuleFoundation.number(dup['row_version']) + 1,
          },
          where: 'party_uid=?',
          whereArgs: [duplicatePartyUid],
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CUSTOMER_PROFILE_MERGE',
          'party_uid': primaryPartyUid,
          'source_uid': duplicatePartyUid,
          'counterparty_ref': '${dup['party_name']}',
          'state': 'MERGED',
          'request_key': 'merge:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'note': cleanReason,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  Future<void> saveGroup({required String groupName, String? groupType}) async {
    final clean = groupName.trim();
    if (clean.isEmpty || clean.length > 100) {
      throw const FormatException('Group name must contain 1–100 characters.');
    }
    final type = (groupType ?? 'SEGMENT').trim().toUpperCase();
    if (!{'SEGMENT', 'VIP', 'RETAIL', 'WHOLESALE'}.contains(type)) {
      throw const FormatException('Unsupported customer group type.');
    }
    final db = await database.open();
    final policy = await foundation.loadPolicy();
    if ((type == 'RETAIL' || type == 'WHOLESALE') &&
        !policy.can(CustomersFunctionKeys.retailAndWholesaleClassification)) {
      throw StateError(
        'Retail/Wholesale classification is disabled by policy.',
      );
    }
    final uid = await foundation.newUid(db, 'grp');
    final code = await foundation.nextCode(
      db,
      table: 'crm_groups',
      column: 'group_code',
      prefix: 'GRP',
      branchId: policy.branchId,
    );
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.createGroup,
      domain: 'crm_group',
      aggregateUid: uid,
      auditAction: 'CREATE_CUSTOMER_GROUP',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'crm_groups',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': {
            'record_uid': uid,
            'group_code': code,
            'name': clean,
            'group_kind': type,
            'state': 'ACTIVE',
            'modified_at_ms': nowMs,
          },
        },
      },
      writeLocal: (txn, p) async {
        if (p.branchId != policy.branchId ||
            p.actorUserId != policy.actorUserId) {
          throw StateError('Branch or actor changed. Reopen the group.');
        }
        final duplicate = await txn.query(
          'crm_groups',
          columns: ['record_uid'],
          where:
              'branch_id=? AND LOWER(TRIM(name))=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, clean.toLowerCase()],
          limit: 1,
        );
        if (duplicate.isNotEmpty) {
          throw StateError('A customer group already uses this name.');
        }
        await txn.insert('crm_groups', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'group_code': code,
          'name': clean,
          'group_kind': type,
          'state': 'ACTIVE',
          'record_version': 1,
          'modified_at_ms': nowMs,
        });
      },
    );
  }

  /// Assigns a customer to an active group (`customers.customer_groups.assign_group`).
  Future<void> assignCustomerToGroup({
    required String groupUid,
    required String partyUid,
  }) async {
    final uid = await foundation.newUid(await database.open(), 'gmb');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.assignGroup,
      domain: 'crm_group',
      aggregateUid: uid,
      auditAction: 'ASSIGN_CUSTOMER_GROUP',
      commandBody: {
        'action': 'assign_member',
        'fields': {'group_uid': groupUid, 'party_uid': partyUid},
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        final grp = await txn.query(
          'crm_groups',
          where:
              'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, groupUid],
          limit: 1,
        );
        if (grp.isEmpty) throw StateError('Customer group not found.');
        final existing = await txn.query(
          'crm_group_members',
          columns: ['record_uid'],
          where:
              'branch_id=? AND group_uid=? AND party_uid=? AND end_ms IS NULL AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, groupUid, partyUid],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          throw StateError('Customer is already assigned to this group.');
        }
        await txn.insert('crm_group_members', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'group_uid': groupUid,
          'party_uid': partyUid,
          'start_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Configures branch loyalty earning rule (`customers.loyalty_rewards.loyalty_program_rules`).
  Future<void> saveLoyaltyRule({
    required int pointsPerHundredRupees,
    required String description,
  }) async {
    if (pointsPerHundredRupees < 1 || pointsPerHundredRupees > 50) {
      throw const FormatException('Points per ₹100 must be between 1 and 50.');
    }
    final clean = ModuleFoundation.requiredNote(
      description,
      label: 'Program rule description',
      max: 240,
    );
    final uid = await foundation.newUid(await database.open(), 'lrl');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.loyaltyProgramRules,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: 'SAVE_LOYALTY_RULE',
      commandBody: {
        'action': 'save_rule',
        'fields': {
          'points_per_100': pointsPerHundredRupees,
          'description': clean,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to update loyalty rules.');
        }
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'LOYALTY_RULE',
          'state': 'ACTIVE',
          'request_key': 'loyalty-rule:$uid',
          'occurred_at_ms': now,
          'charge_paise': pointsPerHundredRupees,
          'note': clean,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Awards loyalty points for an eligible sale (`customers.loyalty_rewards.earn_points_on_eligible_sale`).
  Future<String> earnPointsOnSale({
    required String partyUid,
    required String saleReference,
    required int saleAmountPaise,
    int pointsPerHundredRupees = 1,
  }) async {
    ModuleFoundation.positiveAmount(saleAmountPaise);
    final ref = ModuleFoundation.requiredNote(
      saleReference,
      label: 'Sale bill reference',
      max: 80,
    );
    final earned = ((saleAmountPaise ~/ 10000) * pointsPerHundredRupees);
    if (earned <= 0) {
      throw const FormatException(
        'Sale amount must be at least ₹100 to earn loyalty points.',
      );
    }
    final uid = await foundation.newUid(await database.open(), 'ern');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.earnPointsOnEligibleSale,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: 'EARN_LOYALTY_POINTS',
      commandBody: {
        'action': 'earn',
        'fields': {
          'record_uid': uid,
          'party_uid': partyUid,
          'sale_ref': ref,
          'points_delta': earned,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        await txn.insert('crm_reward_entries', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'party_uid': partyUid,
          'program_uid': 'DEFAULT',
          'source_uid': ref,
          'entry_kind': 'EARN',
          'points_delta': earned,
          'event_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Reverses previously earned loyalty points for a return or voided bill
  /// (`customers.loyalty_rewards.reverse_points_for_return_or_void`).
  Future<void> reverseRewardEntry({
    required String originalEntryUid,
    required String reason,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Reversal reason',
    );
    final uid = await foundation.newUid(await database.open(), 'rev');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.reversePointsForReturnOrVoid,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: 'REVERSE_LOYALTY_POINTS',
      commandBody: {
        'action': 'reverse',
        'fields': {
          'record_uid': uid,
          'reversal_of': originalEntryUid,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        final origRows = await txn.query(
          'crm_reward_entries',
          where:
              "branch_id=? AND record_uid=? AND entry_kind='EARN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, originalEntryUid],
        );
        if (origRows.length != 1) {
          throw StateError('Original earned loyalty entry not found.');
        }
        final orig = origRows.single;
        final already = await txn.query(
          'crm_reward_entries',
          columns: ['record_uid'],
          where: 'branch_id=? AND reversal_of=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, originalEntryUid],
          limit: 1,
        );
        if (already.isNotEmpty) {
          throw StateError('This loyalty entry was already reversed.');
        }
        final delta = -ModuleFoundation.number(orig['points_delta']);
        await txn.insert('crm_reward_entries', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'party_uid': orig['party_uid'],
          'program_uid': orig['program_uid'],
          'source_uid': '${orig['source_uid']}',
          'entry_kind': 'REVERSAL',
          'points_delta': delta,
          'event_ms': now,
          'reversal_of': originalEntryUid,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// An explicit manager correction, not a sale award or checkout redemption.
  Future<void> postRewardPoints({
    required String partyUid,
    required int pointsDelta,
    required String reason,
    String? requestUid,
  }) async {
    if (pointsDelta == 0 || pointsDelta.abs() > 1000000000) {
      throw const FormatException(
        'Enter non-zero points within the supported range.',
      );
    }
    if (reason.trim().isEmpty || reason.trim().length > 1000) {
      throw const FormatException(
        'A correction reason is required (up to 1000 characters).',
      );
    }
    final uid =
        requestUid ?? await foundation.newUid(await database.open(), 'rwd');
    if (uid.isEmpty || uid.length > 128) {
      throw const FormatException('Invalid correction UID.');
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final row = <String, Object?>{
      'record_uid': uid,
      'party_uid': partyUid,
      'program_uid': 'DEFAULT',
      'source_uid': uid,
      'entry_kind': 'ADJUSTMENT',
      'points_delta': pointsDelta,
      'event_ms': now,
      'record_version': 1,
      'modified_at_ms': now,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.redeemPoints,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: 'LOYALTY_MANAGER_CORRECTION',
      commandBody: {
        'action': 'post',
        'fields': {
          'table': 'crm_reward_entries',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': row,
          'reason': reason.trim(),
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Manager permission is required for corrections.');
        }
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        final existing = await txn.query(
          'crm_reward_entries',
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, uid],
        );
        if (existing.isNotEmpty) {
          throw StateError(
            'This correction was already posted. Refresh the ledger.',
          );
        }
        if (pointsDelta < 0) {
          final balance = (await txn.rawQuery(
            'SELECT COALESCE(SUM(points_delta),0) AS n, '
            'COUNT(CASE WHEN expires_ms IS NOT NULL THEN 1 END) AS expiring '
            'FROM crm_reward_entries WHERE branch_id=? AND party_uid=? '
            "AND program_uid='DEFAULT' AND deleted_at_ms IS NULL",
            [p.branchId, partyUid],
          )).single;
          if (ModuleFoundation.number(balance['expiring']) > 0 ||
              ModuleFoundation.number(balance['n']) + pointsDelta < 0) {
            throw StateError(
              'Insufficient unexpired points or allocation review required.',
            );
          }
        }
        await txn.insert('crm_reward_entries', {
          'branch_id': p.branchId,
          ...row,
        });
      },
    );
  }

  /// Records communication consent (`customers.communication_engagement.record_communication_consent`).
  Future<void> recordConsent({
    required String partyUid,
    required String channel,
    required bool granted,
    required String note,
  }) async {
    final ch = channel.trim().toUpperCase();
    if (!{'WHATSAPP', 'SMS', 'PHONE', 'EMAIL'}.contains(ch)) {
      throw const FormatException('Select WHATSAPP, SMS, PHONE, or EMAIL.');
    }
    final clean = ModuleFoundation.requiredNote(note, label: 'Consent note');
    final uid = await foundation.newUid(await database.open(), 'cns');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.recordCommunicationConsent,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: granted ? 'GRANT_COMM_CONSENT' : 'REVOKE_COMM_CONSENT',
      commandBody: {
        'action': 'consent',
        'fields': {
          'record_uid': uid,
          'party_uid': partyUid,
          'channel': ch,
          'granted': granted,
          'note': clean,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        await txn.insert('crm_interactions', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'actor_uid': '${p.actorUserId}',
          'party_uid': partyUid,
          'interaction_kind': 'CONSENT',
          'channel': ch,
          'state': granted ? 'GRANTED' : 'REVOKED',
          'note': clean,
          'event_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Saves a reusable greeting template (`customers.communication_engagement.greeting_template_management`).
  Future<String> saveGreetingTemplate({
    required String title,
    required String messageBody,
  }) async {
    final cleanTitle = ModuleFoundation.requiredNote(
      title,
      label: 'Template title',
      max: 80,
    );
    final cleanBody = ModuleFoundation.requiredNote(
      messageBody,
      label: 'Template message',
      max: 1000,
    );
    final uid = await foundation.newUid(await database.open(), 'tpl');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.greetingTemplateManagement,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: 'SAVE_GREETING_TEMPLATE',
      commandBody: {
        'action': 'save_template',
        'fields': {'record_uid': uid, 'title': cleanTitle, 'body': cleanBody},
      },
      writeLocal: (txn, p) async {
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'TPL',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'GREETING_TEMPLATE',
          'counterparty_ref': cleanTitle,
          'state': 'ACTIVE',
          'document_no': code,
          'request_key': 'tpl:$uid',
          'occurred_at_ms': now,
          'note': cleanBody,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Creates a customer complaint (`customers.feedback_insights.create_complaint`).
  Future<String> createComplaint({
    required String partyUid,
    required String subject,
    required String details,
    String severity = 'MEDIUM',
  }) async {
    final cleanSubj = ModuleFoundation.requiredNote(
      subject,
      label: 'Complaint subject',
      max: 120,
    );
    final cleanDet = ModuleFoundation.requiredNote(
      details,
      label: 'Complaint details',
    );
    final sev = severity.trim().toUpperCase();
    if (!{'LOW', 'MEDIUM', 'HIGH'}.contains(sev)) {
      throw const FormatException('Severity must be LOW, MEDIUM, or HIGH.');
    }
    final uid = await foundation.newUid(await database.open(), 'cmp');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.createComplaint,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: 'CREATE_CUSTOMER_COMPLAINT',
      commandBody: {
        'action': 'create_complaint',
        'fields': {
          'record_uid': uid,
          'party_uid': partyUid,
          'subject': cleanSubj,
          'severity': sev,
          'details': cleanDet,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        await txn.insert('crm_interactions', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'actor_uid': '${p.actorUserId}',
          'party_uid': partyUid,
          'interaction_kind': 'COMPLAINT',
          'channel': sev,
          'state': 'OPEN',
          'note': jsonEncode({'subject': cleanSubj, 'details': cleanDet}),
          'event_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Resolves an open complaint (`customers.feedback_insights.create_complaint`).
  Future<void> resolveComplaint({
    required String complaintUid,
    required String resolutionNote,
  }) async {
    final clean = ModuleFoundation.requiredNote(
      resolutionNote,
      label: 'Resolution note',
    );
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CustomersFunctionKeys.createComplaint,
      domain: 'crm_engagement',
      aggregateUid: complaintUid,
      auditAction: 'RESOLVE_CUSTOMER_COMPLAINT',
      commandBody: {
        'action': 'resolve_complaint',
        'fields': {'record_uid': complaintUid, 'resolution': clean},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'crm_interactions',
          where:
              "branch_id=? AND record_uid=? AND interaction_kind='COMPLAINT' AND state='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, complaintUid],
        );
        if (rows.length != 1) throw StateError('Open complaint not found.');
        final prev = rows.single;
        final meta = <String, Object?>{};
        try {
          final d = jsonDecode('${prev['note'] ?? '{}'}');
          if (d is Map) d.forEach((k, v) => meta['$k'] = v);
        } catch (_) {}
        meta['resolution'] = clean;
        await txn.update(
          'crm_interactions',
          {
            'state': 'RESOLVED',
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(prev['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, complaintUid],
        );
      },
    );
  }

  Future<void> logInteraction({
    required String partyUid,
    required String kind,
    required String summary,
    int? rating,
  }) async {
    final channel = kind.trim().toUpperCase();
    if (!{
      'FEEDBACK',
      'NOTE',
      'WHATSAPP',
      'SMS',
      'PHONE',
      'IN_PERSON',
    }.contains(channel)) {
      throw const FormatException('Unsupported interaction type.');
    }
    if (summary.trim().isEmpty || summary.trim().length > 2000) {
      throw const FormatException('Summary must contain 1–2000 characters.');
    }
    final feedback = channel == 'FEEDBACK';
    if (rating != null && (!feedback || rating < 1 || rating > 5)) {
      throw const FormatException('Feedback rating must be between 1 and 5.');
    }
    final policy = await foundation.loadPolicy();
    final uid = await foundation.newUid(await database.open(), 'int');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final row = <String, Object?>{
      'record_uid': uid,
      'actor_uid': '${policy.actorUserId}',
      'party_uid': partyUid,
      'interaction_kind': feedback ? 'FEEDBACK' : 'NOTE',
      'channel': channel,
      'state': 'LOGGED',
      'note': summary.trim(),
      'score': rating,
      'event_ms': now,
      'record_version': 1,
      'modified_at_ms': now,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: feedback
          ? CustomersFunctionKeys.recordCustomerFeedback
          : CustomersFunctionKeys.manualWhatsappSharing,
      domain: 'crm_engagement',
      aggregateUid: uid,
      auditAction: feedback ? 'RECORD_FEEDBACK' : 'LOG_INTERACTION',
      commandBody: {
        'action': 'post',
        'fields': {
          'table': 'crm_interactions',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': row,
        },
      },
      writeLocal: (txn, p) async {
        if (p.actorUserId != policy.actorUserId) {
          throw StateError('Actor changed. Reopen the interaction.');
        }
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        await txn.insert('crm_interactions', {
          'branch_id': p.branchId,
          'actor_uid': '${p.actorUserId}',
          ...row,
        });
      },
    );
  }
}
