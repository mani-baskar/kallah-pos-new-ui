import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 37 canonical `credit.*` function keys matching Hosting SQL catalog.
abstract final class CreditDuesFunctionKeys {
  static const overviewOpen = 'credit.overview.open';
  static const totalReceivables = 'credit.overview.total_receivables';
  static const totalPayables = 'credit.overview.total_payables';
  static const overdueSummary = 'credit.overview.overdue_summary';
  static const dueToday = 'credit.overview.due_today';
  static const pendingAcknowledgements =
      'credit.overview.pending_acknowledgements';
  static const accountsOpen = 'credit.accounts.open';
  static const customerOutstanding = 'credit.accounts.customer_outstanding';
  static const customerCreditLimit = 'credit.accounts.customer_credit_limit';
  static const customerCreditStatus = 'credit.accounts.customer_credit_status';
  static const customerDueAgeing = 'credit.accounts.customer_due_ageing';
  static const customerStatement = 'credit.accounts.customer_statement';
  static const creditLimitChangeRequest =
      'credit.accounts.credit_limit_change_request';
  static const supplierDuesOpen = 'credit.supplier_dues.open';
  static const supplierOutstanding =
      'credit.supplier_dues.supplier_outstanding';
  static const supplierDueAgeing = 'credit.supplier_dues.supplier_due_ageing';
  static const supplierStatement = 'credit.supplier_dues.supplier_statement';
  static const supplierCreditLimit =
      'credit.supplier_dues.supplier_credit_limit';
  static const paymentClaimStatus = 'credit.supplier_dues.payment_claim_status';
  static const collectionsOpen = 'credit.collections.open';
  static const recordCustomerCollection =
      'credit.collections.record_customer_collection';
  static const allocateCustomerPayment =
      'credit.collections.allocate_customer_payment';
  static const allocateCustomerAdvance =
      'credit.collections.allocate_customer_advance';
  static const settleCustomerDue = 'credit.collections.settle_customer_due';
  static const allocateSupplierPayment =
      'credit.settlements.allocate_supplier_payment';
  static const agingBuckets = 'credit.due_management.aging_buckets';
  static const overdueQueue = 'credit.due_management.overdue_queue';
  static const dueDateExtensionRequest =
      'credit.due_management.due_date_extension_request';
  static const customerDueReminder = 'credit.follow_up.customer_due_reminder';
  static const supplierDueReminder = 'credit.follow_up.supplier_due_reminder';
  static const recordPaymentPromise = 'credit.follow_up.record_payment_promise';
  static const disputeCustomerDue = 'credit.follow_up.dispute_customer_due';
  static const automaticReminders = 'credit.follow_up.automatic_reminders';
  static const settlementsOpen = 'credit.settlements.open';
  static const supplierOwnerPaymentAcceptance =
      'credit.settlements.supplier_owner_payment_acceptance';
  static const approveWriteOff = 'credit.settlements.approve_write_off';
  static const customerReturnCreditAdjustment =
      'credit.settlements.customer_return_credit_adjustment';

  static const all = <String>[
    overviewOpen,
    totalReceivables,
    totalPayables,
    overdueSummary,
    dueToday,
    pendingAcknowledgements,
    accountsOpen,
    customerOutstanding,
    customerCreditLimit,
    customerCreditStatus,
    customerDueAgeing,
    customerStatement,
    creditLimitChangeRequest,
    supplierDuesOpen,
    supplierOutstanding,
    supplierDueAgeing,
    supplierStatement,
    supplierCreditLimit,
    paymentClaimStatus,
    collectionsOpen,
    recordCustomerCollection,
    allocateCustomerPayment,
    allocateCustomerAdvance,
    settleCustomerDue,
    allocateSupplierPayment,
    agingBuckets,
    overdueQueue,
    dueDateExtensionRequest,
    customerDueReminder,
    supplierDueReminder,
    recordPaymentPromise,
    disputeCustomerDue,
    automaticReminders,
    settlementsOpen,
    supplierOwnerPaymentAcceptance,
    approveWriteOff,
    customerReturnCreditAdjustment,
  ];
}

class AgingBucketSummary {
  const AgingBucketSummary({
    this.currentPaise = 0,
    this.days1To30Paise = 0,
    this.days31To60Paise = 0,
    this.days60PlusPaise = 0,
  });

  final int currentPaise;
  final int days1To30Paise;
  final int days31To60Paise;
  final int days60PlusPaise;

  int get totalOverduePaise =>
      days1To30Paise + days31To60Paise + days60PlusPaise;
}

class CreditDuesSnapshot {
  const CreditDuesSnapshot({
    required this.policy,
    required this.receivables,
    required this.payables,
    required this.settlements,
    required this.parties,
    required this.totalReceivablePaise,
    required this.totalPayablePaise,
    this.suppliers = const [],
    this.allObligations = const [],
    this.allocations = const [],
    this.collectionRequests = const [],
    this.limitChangeRequests = const [],
    this.extensionRequests = const [],
    this.creditLimitsByParty = const {},
    this.supplierClaims = const [],
    this.reminders = const [],
    this.promises = const [],
    this.disputes = const [],
    this.autoReminderConfig,
    this.eligibleSales = const [],
    this.dueTodayCount = 0,
    this.dueTodayPaise = 0,
    this.overdueCount = 0,
    this.overduePaise = 0,
    this.pendingAckCount = 0,
    this.receivableAging = const AgingBucketSummary(),
    this.payableAging = const AgingBucketSummary(),
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> receivables;
  final List<Map<String, Object?>> payables;
  final List<Map<String, Object?>> settlements;
  final List<Map<String, Object?>> parties;
  final int totalReceivablePaise;
  final int totalPayablePaise;
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> allObligations;
  final List<Map<String, Object?>> allocations;
  final List<Map<String, Object?>> collectionRequests;
  final List<Map<String, Object?>> limitChangeRequests;
  final List<Map<String, Object?>> extensionRequests;
  final Map<String, int> creditLimitsByParty;
  final List<Map<String, Object?>> supplierClaims;
  final List<Map<String, Object?>> reminders;
  final List<Map<String, Object?>> promises;
  final List<Map<String, Object?>> disputes;
  final Map<String, Object?>? autoReminderConfig;
  final List<Map<String, Object?>> eligibleSales;
  final int dueTodayCount;
  final int dueTodayPaise;
  final int overdueCount;
  final int overduePaise;
  final int pendingAckCount;
  final AgingBucketSummary receivableAging;
  final AgingBucketSummary payableAging;

  /// Days past due (0 if not overdue).
  static int overdueDays(Map<String, Object?> ob, {int? nowMs}) {
    final due = ob['due_ms'] != null ? ModuleFoundation.number(ob['due_ms']) : null;
    if (due == null) return 0;
    final ref = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (ref <= due) return 0;
    return ((ref - due) / 86400000).floor();
  }

  /// Computes customer credit health status (`GOOD`, `NEAR_LIMIT`, `OVER_LIMIT`, `OVERDUE`, `DISPUTED`).
  String customerCreditStatus(String partyUid) {
    final obs = receivables.where((r) => '${r['party_uid']}' == partyUid).toList();
    if (obs.any((r) => '${r['state']}' == 'DISPUTED')) return 'DISPUTED';
    if (obs.any((r) => overdueDays(r) > 0)) return 'OVERDUE';
    final total = obs.fold<int>(
      0,
      (n, r) => n + ModuleFoundation.number(r['outstanding_paise']),
    );
    final limit = creditLimitsByParty[partyUid] ?? 0;
    if (limit > 0) {
      if (total > limit) return 'OVER_LIMIT';
      if (total * 100 >= limit * 80) return 'NEAR_LIMIT';
    }
    return 'GOOD';
  }

  String partyName(String partyUid) {
    for (final p in parties) {
      if ('${p['party_uid']}' == partyUid) return '${p['party_name']}';
    }
    for (final s in suppliers) {
      if ('${s['party_uid']}' == partyUid) return '${s['party_name']}';
    }
    for (final r in allObligations) {
      if ('${r['party_uid']}' == partyUid && r['party_name'] != null) {
        return '${r['party_name']}';
      }
    }
    return partyUid.trim().isEmpty ? '' : 'Account';
  }

  List<Map<String, Object?>> get overdueList {
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = <Map<String, Object?>>[
      ...receivables.where((r) => overdueDays(r, nowMs: now) > 0),
      ...payables.where((p) => overdueDays(p, nowMs: now) > 0),
    ];
    items.sort(
      (a, b) => ModuleFoundation.number(
        a['due_ms'],
      ).compareTo(ModuleFoundation.number(b['due_ms'])),
    );
    return items;
  }
}

class CreditDuesService {
  CreditDuesService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'credit_dues',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  Future<CreditDuesSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    Future<List<Map<String, Object?>>> due(
      String side,
      List<String> keys,
    ) async {
      final key = keys.where(p.can).firstOrNull;
      return key == null
          ? <Map<String, Object?>>[]
          : ModuleFoundation.linkedOutstanding(
              txn,
              p,
              p,
              consumerKey: key,
              ownerKey: key,
              side: side,
            );
    }

    final allRec = await due('RECEIVABLE', [
      CreditDuesFunctionKeys.accountsOpen,
      CreditDuesFunctionKeys.customerOutstanding,
      CreditDuesFunctionKeys.totalReceivables,
      CreditDuesFunctionKeys.dueToday,
      CreditDuesFunctionKeys.overdueSummary,
      CreditDuesFunctionKeys.agingBuckets,
      CreditDuesFunctionKeys.overdueQueue,
      CreditDuesFunctionKeys.collectionsOpen,
    ]);
    final allPay = await due('PAYABLE', [
      CreditDuesFunctionKeys.supplierDuesOpen,
      CreditDuesFunctionKeys.supplierOutstanding,
      CreditDuesFunctionKeys.totalPayables,
      CreditDuesFunctionKeys.dueToday,
      CreditDuesFunctionKeys.overdueSummary,
      CreditDuesFunctionKeys.agingBuckets,
      CreditDuesFunctionKeys.overdueQueue,
      CreditDuesFunctionKeys.settlementsOpen,
    ]);
    final rec =
        p.canAny([
          CreditDuesFunctionKeys.accountsOpen,
          CreditDuesFunctionKeys.customerOutstanding,
          CreditDuesFunctionKeys.collectionsOpen,
          CreditDuesFunctionKeys.overdueQueue,
          CreditDuesFunctionKeys.agingBuckets,
          CreditDuesFunctionKeys.customerDueReminder,
        ])
        ? allRec
        : <Map<String, Object?>>[];
    final pay =
        p.canAny([
          CreditDuesFunctionKeys.supplierDuesOpen,
          CreditDuesFunctionKeys.supplierOutstanding,
          CreditDuesFunctionKeys.settlementsOpen,
          CreditDuesFunctionKeys.overdueQueue,
          CreditDuesFunctionKeys.agingBuckets,
          CreditDuesFunctionKeys.supplierDueReminder,
        ])
        ? allPay
        : <Map<String, Object?>>[];

    final allObligations =
        p.canAny([
          CreditDuesFunctionKeys.customerStatement,
          CreditDuesFunctionKeys.supplierStatement,
          CreditDuesFunctionKeys.settlementsOpen,
          CreditDuesFunctionKeys.accountsOpen,
          CreditDuesFunctionKeys.supplierDuesOpen,
        ])
        ? await txn.rawQuery(
            "SELECT o.*, pt.party_name, "
            "COALESCE((SELECT s.sale_no FROM pos_sales s WHERE s.branch_id=o.branch_id "
            "AND s.sale_uid=o.source_uid AND o.source_kind='SALE'),"
            "(SELECT b.purchase_no FROM pos_purchases b WHERE b.branch_id=o.branch_id "
            "AND b.purchase_uid=o.source_uid AND o.source_kind='PURCHASE'),o.source_uid) AS display_reference "
            'FROM crd_obligations o '
            'JOIN mst_parties pt ON pt.party_uid=o.party_uid '
            'WHERE o.branch_id=? AND o.deleted_at_ms IS NULL '
            'ORDER BY o.modified_at_ms DESC LIMIT 200',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final allocations =
        p.canAny([
          CreditDuesFunctionKeys.customerStatement,
          CreditDuesFunctionKeys.supplierStatement,
          CreditDuesFunctionKeys.collectionsOpen,
          CreditDuesFunctionKeys.settlementsOpen,
        ])
        ? await txn.rawQuery(
            'SELECT a.*, o.party_uid, o.side, o.source_uid '
            'FROM crd_allocations a '
            'JOIN crd_obligations o ON o.branch_id=a.branch_id AND o.record_uid=a.obligation_uid '
            'WHERE a.branch_id=? AND a.deleted_at_ms IS NULL '
            'ORDER BY a.effective_ms DESC LIMIT 200',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final settlements =
        p.canAny([
          CreditDuesFunctionKeys.collectionsOpen,
          CreditDuesFunctionKeys.settlementsOpen,
          CreditDuesFunctionKeys.settleCustomerDue,
        ])
        ? await txn.query(
            'fin_standalone_settlements',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final customer = await ModuleFoundation(
      database,
      moduleCode: 'customers',
    ).loadPolicyInTransaction(txn);
    final parties =
        p.canAny([
              CreditDuesFunctionKeys.accountsOpen,
              CreditDuesFunctionKeys.customerCreditLimit,
              CreditDuesFunctionKeys.customerDueReminder,
              CreditDuesFunctionKeys.collectionsOpen,
            ]) &&
            customer.can('customers.customer_directory.name_and_phone_search')
        ? await txn.rawQuery(
            'SELECT p.party_uid,p.party_name FROM mst_parties p WHERE '
            '${ModuleFoundation.partyScope('CUSTOMER')} '
            'AND p.is_active=1 ORDER BY p.party_name',
            ModuleFoundation.partyScopeArgs(p),
          )
        : <Map<String, Object?>>[];

    final suppliers =
        p.canAny([
          CreditDuesFunctionKeys.supplierDuesOpen,
          CreditDuesFunctionKeys.supplierCreditLimit,
          CreditDuesFunctionKeys.supplierDueReminder,
          CreditDuesFunctionKeys.paymentClaimStatus,
        ])
        ? await txn.rawQuery(
            'SELECT p.party_uid,p.party_name FROM mst_parties p WHERE '
            '${ModuleFoundation.partyScope('SUPPLIER')} '
            'AND p.is_active=1 ORDER BY p.party_name',
            ModuleFoundation.partyScopeArgs(p),
          )
        : <Map<String, Object?>>[];

    // Eligible posted customer sales without an existing receivable (for smooth Capture Due UX)
    final eligibleSales =
        p.can(CreditDuesFunctionKeys.accountsOpen)
        ? await txn.rawQuery(
            "SELECT s.sale_uid, s.sale_no, s.total_paise, pt.party_uid, pt.party_name "
            "FROM pos_sales s "
            "JOIN mst_parties pt ON pt.party_id=s.customer_id "
            "WHERE s.branch_id=? AND s.status='POSTED' AND s.deleted_at_ms IS NULL "
            "AND NOT EXISTS (SELECT 1 FROM crd_obligations o WHERE o.branch_id=s.branch_id "
            "AND o.side='RECEIVABLE' AND o.source_kind='SALE' AND o.source_uid=s.sale_uid AND o.deleted_at_ms IS NULL) "
            "ORDER BY s.created_at_ms DESC LIMIT 50",
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final collectionRequests =
        p.canAny([
          CreditDuesFunctionKeys.collectionsOpen,
          CreditDuesFunctionKeys.recordCustomerCollection,
          CreditDuesFunctionKeys.pendingAcknowledgements,
        ])
        ? await txn.query(
            'ops_work_items',
            where:
                "branch_id=? AND source_kind='CREDIT_COLLECTION' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final limitChangeRequests =
        p.canAny([
          CreditDuesFunctionKeys.creditLimitChangeRequest,
          CreditDuesFunctionKeys.pendingAcknowledgements,
        ])
        ? await txn.query(
            'ops_work_items',
            where:
                "branch_id=? AND source_kind='CREDIT_LIMIT_CHANGE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final extensionRequests =
        p.canAny([
          CreditDuesFunctionKeys.dueDateExtensionRequest,
          CreditDuesFunctionKeys.pendingAcknowledgements,
        ])
        ? await txn.query(
            'ops_work_items',
            where:
                "branch_id=? AND source_kind='DUE_DATE_EXTENSION' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final limitRows =
        p.canAny([
          CreditDuesFunctionKeys.customerCreditLimit,
          CreditDuesFunctionKeys.customerCreditStatus,
          CreditDuesFunctionKeys.supplierCreditLimit,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='CRD_CREDIT_LIMIT' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms ASC',
          )
        : <Map<String, Object?>>[];
    final creditLimitsByParty = <String, int>{};
    for (final lr in limitRows) {
      final puid = '${lr['party_uid'] ?? ''}';
      if (puid.isNotEmpty) {
        creditLimitsByParty[puid] = ModuleFoundation.number(lr['charge_paise']);
      }
    }

    final supplierClaims =
        p.canAny([
          CreditDuesFunctionKeys.paymentClaimStatus,
          CreditDuesFunctionKeys.supplierOwnerPaymentAcceptance,
          CreditDuesFunctionKeys.pendingAcknowledgements,
          CreditDuesFunctionKeys.supplierStatement,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='CRD_SUPPLIER_CLAIM' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final reminders =
        p.canAny([
          CreditDuesFunctionKeys.customerDueReminder,
          CreditDuesFunctionKeys.supplierDueReminder,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='CRD_REMINDER' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final promises =
        p.can(CreditDuesFunctionKeys.recordPaymentPromise)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='CRD_PROMISE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final disputes =
        p.can(CreditDuesFunctionKeys.disputeCustomerDue)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='CRD_DISPUTE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final autoRows =
        p.can(CreditDuesFunctionKeys.automaticReminders)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='CRD_AUTO_REMINDER' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 1,
          )
        : <Map<String, Object?>>[];

    // Compute live Overview & Aging summaries
    final nowDt = DateTime.now();
    final nowMs = nowDt.millisecondsSinceEpoch;
    final dayStart = DateTime(nowDt.year, nowDt.month, nowDt.day).millisecondsSinceEpoch;
    final dayEnd = dayStart + 86400000;

    AgingBucketSummary computeAging(List<Map<String, Object?>> list) {
      var cur = 0, b30 = 0, b60 = 0, b60p = 0;
      for (final ob in list) {
        final out = ModuleFoundation.number(ob['outstanding_paise']);
        final d = CreditDuesSnapshot.overdueDays(ob, nowMs: nowMs);
        if (d <= 0) {
          cur += out;
        } else if (d <= 30) {
          b30 += out;
        } else if (d <= 60) {
          b60 += out;
        } else {
          b60p += out;
        }
      }
      return AgingBucketSummary(
        currentPaise: cur,
        days1To30Paise: b30,
        days31To60Paise: b60,
        days60PlusPaise: b60p,
      );
    }

    var dueTodayCnt = 0;
    var dueTodaySum = 0;
    var overdueCnt = 0;
    var overdueSum = 0;
    for (final ob in [...allRec, ...allPay]) {
      final out = ModuleFoundation.number(ob['outstanding_paise']);
      final dueMs = ob['due_ms'] != null
          ? ModuleFoundation.number(ob['due_ms'])
          : null;
      if (dueMs != null && dueMs >= dayStart && dueMs < dayEnd) {
        dueTodayCnt++;
        dueTodaySum += out;
      }
      if (CreditDuesSnapshot.overdueDays(ob, nowMs: nowMs) > 0) {
        overdueCnt++;
        overdueSum += out;
      }
    }

    final pendingAck =
        collectionRequests.where((w) => w['state'] == 'REQUESTED').length +
        limitChangeRequests.where((w) => w['state'] == 'REQUESTED').length +
        extensionRequests.where((w) => w['state'] == 'REQUESTED').length +
        supplierClaims.where((c) => c['state'] == 'CLAIMED').length;

    return CreditDuesSnapshot(
      policy: p,
      receivables: rec,
      payables: pay,
      settlements: settlements,
      parties: parties,
      totalReceivablePaise: p.can(CreditDuesFunctionKeys.totalReceivables)
          ? allRec.fold(
              0,
              (n, r) => n + ModuleFoundation.number(r['outstanding_paise']),
            )
          : 0,
      totalPayablePaise: p.can(CreditDuesFunctionKeys.totalPayables)
          ? allPay.fold(
              0,
              (n, r) => n + ModuleFoundation.number(r['outstanding_paise']),
            )
          : 0,
      suppliers: suppliers,
      allObligations: allObligations,
      allocations: allocations,
      collectionRequests: collectionRequests,
      limitChangeRequests: limitChangeRequests,
      extensionRequests: extensionRequests,
      creditLimitsByParty: creditLimitsByParty,
      supplierClaims: supplierClaims,
      reminders: reminders,
      promises: promises,
      disputes: disputes,
      autoReminderConfig: autoRows.firstOrNull,
      eligibleSales: eligibleSales,
      dueTodayCount: p.can(CreditDuesFunctionKeys.dueToday) ? dueTodayCnt : 0,
      dueTodayPaise: p.can(CreditDuesFunctionKeys.dueToday) ? dueTodaySum : 0,
      overdueCount: p.can(CreditDuesFunctionKeys.overdueSummary)
          ? overdueCnt
          : 0,
      overduePaise: p.can(CreditDuesFunctionKeys.overdueSummary)
          ? overdueSum
          : 0,
      pendingAckCount: p.can(CreditDuesFunctionKeys.pendingAcknowledgements)
          ? pendingAck
          : 0,
      receivableAging: computeAging(allRec),
      payableAging: computeAging(allPay),
    );
  });

  static Future<int> remaining(
    DatabaseExecutor txn,
    int branch,
    Map<String, Object?> obligation,
  ) async {
    final applied = ModuleFoundation.number(
      (await txn.rawQuery(
        "SELECT COALESCE(SUM(CASE direction WHEN 'APPLY' THEN amount_paise ELSE -amount_paise END),0) AS n "
        'FROM crd_allocations WHERE branch_id=? AND obligation_uid=? AND deleted_at_ms IS NULL',
        [branch, obligation['record_uid']],
      )).single['n'],
    );
    return ModuleFoundation.number(obligation['principal_paise']) - applied;
  }

  Future<void> createObligation({
    required String partyUid,
    required String direction,
    required int totalPaise,
    required String sourceRef,
    int? dueMs,
  }) async {
    ModuleFoundation.positiveAmount(totalPaise);
    if (direction.trim().toUpperCase() != 'RECEIVABLE') {
      throw StateError(
        'Supplier payables originate from posted Purchase invoices.',
      );
    }
    final ref = ModuleFoundation.requiredNote(
      sourceRef,
      label: 'Posted Sales reference',
      max: 128,
    );
    final uid = await foundation.newUid(await database.open(), 'ob');
    final now = DateTime.now().millisecondsSinceEpoch;
    final targetDue = dueMs ?? now;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.accountsOpen,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'CAPTURE_SALES_RECEIVABLE',
      commandBody: {
        'action': 'capture_sales_receivable',
        'fields': {
          'record_uid': uid,
          'party_uid': partyUid,
          'sale_reference': ref,
          'principal_paise': totalPaise,
        },
      },
      writeLocal: (txn, p) async {
        await foundation.requireOwner(txn, 'sales', [
          'sales.history.preserve_invoice_snapshot',
        ], write: false);
        final party = await ModuleFoundation.requireParty(
          txn,
          p,
          partyUid,
          'CUSTOMER',
        );
        final sales = await txn.query(
          'pos_sales',
          where:
              "branch_id=? AND customer_id=? AND status='POSTED' AND deleted_at_ms IS NULL AND (sale_uid=? OR sale_no=?)",
          whereArgs: [p.branchId, party['party_id'], ref, ref],
        );
        if (sales.length != 1 || sales.single['total_paise'] != totalPaise) {
          throw StateError(
            'Amount and customer must match one posted invoice.',
          );
        }
        final sale = sales.single;
        final duplicate = await txn.query(
          'crd_obligations',
          columns: ['record_uid'],
          where:
              "branch_id=? AND side='RECEIVABLE' AND source_kind='SALE' AND source_uid=?",
          whereArgs: [p.branchId, sale['sale_uid']],
          limit: 1,
        );
        if (duplicate.isNotEmpty) {
          throw StateError('This invoice already has a receivable.');
        }
        final paid = await txn.query(
          'fin_payments',
          where:
              "branch_id=? AND sale_id=? AND direction='IN' AND payment_status='CONFIRMED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, sale['sale_id']],
        );
        final accepted = paid.fold<int>(
          0,
          (n, r) => n + ModuleFoundation.number(r['amount_paise']),
        );
        if (accepted >= totalPaise) {
          throw StateError(
            'This invoice has no unpaid amount or needs reconciliation.',
          );
        }
        await txn.insert('crd_obligations', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'party_uid': partyUid,
          'side': 'RECEIVABLE',
          'source_kind': 'SALE',
          'source_uid': sale['sale_uid'],
          'principal_paise': totalPaise,
          'issue_ms': sale['posted_at_ms'] ?? sale['created_at_ms'],
          'due_ms': targetDue,
          'original_due_ms': targetDue,
          'currency': 'INR',
          'state': accepted == 0 ? 'OPEN' : 'PARTIAL',
          'record_version': 1,
          'modified_at_ms': now,
        });
        for (final payment in paid) {
          if (await _evidenceUsed(
                txn,
                p.branchId,
                payment['payment_uid'] as String,
              ) !=
              0) {
            throw StateError(
              'Receipt already allocated; reconcile before capture.',
            );
          }
          await txn.insert('crd_allocations', {
            'branch_id': p.branchId,
            'record_uid': await foundation.newUid(txn, 'alloc'),
            'obligation_uid': uid,
            'evidence_kind': 'PAYMENT',
            'evidence_uid': payment['payment_uid'],
            'leg_no': 1,
            'amount_paise': payment['amount_paise'],
            'direction': 'APPLY',
            'effective_ms': payment['occurred_at_ms'],
            'record_version': 1,
            'modified_at_ms': now,
          });
        }
      },
    );
  }

  Future<void> originatePurchaseInTransaction(
    Transaction txn,
    ModulePolicySnapshot purchase,
    String purchaseUid,
  ) async {
    await foundation.requireOwner(txn, 'purchase', [
      'purchase.invoices.approve_and_post_invoice',
    ]);
    final p = await foundation.requireOwner(txn, 'credit_dues', [
      CreditDuesFunctionKeys.supplierDuesOpen,
    ], write: false);
    if (p.branchId != purchase.branchId || p.tenantUid != purchase.tenantUid) {
      throw StateError('Purchase/Credit scope mismatch.');
    }
    final rows = await txn.rawQuery(
      "SELECT d.*,p.party_uid FROM pos_purchases d JOIN mst_parties p ON p.party_id=d.supplier_id "
      "WHERE d.branch_id=? AND d.purchase_uid=? AND d.status='POSTED' AND d.deleted_at_ms IS NULL",
      [p.branchId, purchaseUid],
    );
    if (rows.length != 1) throw StateError('Posted supplier invoice required.');
    final row = rows.single;
    await ModuleFoundation.requireParty(
      txn,
      p,
      row['party_uid'] as String,
      'SUPPLIER',
    );
    final principal = ModuleFoundation.number(row['total_paise']);
    ModuleFoundation.positiveAmount(principal);
    final now = DateTime.now().millisecondsSinceEpoch;
    await txn.insert('crd_obligations', {
      'branch_id': p.branchId,
      'record_uid': 'payable-$purchaseUid',
      'party_uid': row['party_uid'],
      'side': 'PAYABLE',
      'source_kind': 'PURCHASE',
      'source_uid': purchaseUid,
      'principal_paise': principal,
      'issue_ms': row['created_at_ms'],
      'due_ms': now,
      'original_due_ms': now,
      'currency': 'INR',
      'state': 'OPEN',
      'record_version': 1,
      'modified_at_ms': now,
    });
  }

  /// Sets a customer or supplier credit limit (`credit.accounts.customer_credit_limit` /
  /// `credit.supplier_dues.supplier_credit_limit`).
  Future<void> saveCreditLimit({
    required String partyUid,
    required String side,
    required int limitPaise,
    String note = '',
  }) async {
    ModuleFoundation.positiveAmount(limitPaise, allowZero: true);
    final cleanSide = side.trim().toUpperCase();
    if (!{'CUSTOMER', 'SUPPLIER'}.contains(cleanSide)) {
      throw const FormatException('Party side must be CUSTOMER or SUPPLIER.');
    }
    final uid = await foundation.newUid(await database.open(), 'lim');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: cleanSide == 'CUSTOMER'
          ? CreditDuesFunctionKeys.customerCreditLimit
          : CreditDuesFunctionKeys.supplierCreditLimit,
      domain: 'credit_obligation',
      aggregateUid: partyUid,
      auditAction: 'SET_CREDIT_LIMIT',
      commandBody: {
        'action': 'set_credit_limit',
        'fields': {
          'party_uid': partyUid,
          'side': cleanSide,
          'limit_paise': limitPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to set credit limits.');
        }
        await ModuleFoundation.requireParty(txn, p, partyUid, cleanSide);
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CRD_CREDIT_LIMIT',
          'party_uid': partyUid,
          'counterparty_ref': cleanSide,
          'state': 'ACTIVE',
          'request_key': 'crd-lim:$uid',
          'occurred_at_ms': now,
          'charge_paise': limitPaise,
          'note': note.trim().isEmpty ? 'Credit limit configured' : note.trim(),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Submits a credit limit change request (`credit.accounts.credit_limit_change_request`).
  Future<String> requestCreditLimitChange({
    required String partyUid,
    required int proposedLimitPaise,
    required String reason,
  }) async {
    ModuleFoundation.positiveAmount(proposedLimitPaise);
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Limit change reason',
    );
    final uid = await foundation.newUid(await database.open(), 'lcr');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.creditLimitChangeRequest,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'REQUEST_CREDIT_LIMIT_CHANGE',
      commandBody: {
        'action': 'request_limit_change',
        'fields': {
          'party_uid': partyUid,
          'proposed_limit_paise': proposedLimitPaise,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'CREDIT_LIMIT_CHANGE',
          'source_uid': partyUid,
          'action_code': 'UPDATE_CREDIT_LIMIT',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': proposedLimitPaise,
          'reason': cleanReason,
          'request_key': 'crd-lcr:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Approves or rejects a credit limit change request (`credit.accounts.credit_limit_change_request`).
  Future<void> reviewCreditLimitChange({
    required String requestUid,
    required bool approve,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Decision note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.creditLimitChangeRequest,
      domain: 'credit_obligation',
      aggregateUid: requestUid,
      auditAction: approve
          ? 'APPROVE_CREDIT_LIMIT_CHANGE'
          : 'REJECT_CREDIT_LIMIT_CHANGE',
      commandBody: {
        'action': 'review_limit_change',
        'fields': {
          'request_uid': requestUid,
          'approve': approve,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to review credit limit requests.',
          );
        }
        final rows = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND record_uid=? AND source_kind='CREDIT_LIMIT_CHANGE' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, requestUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending credit limit request not found.');
        }
        final wi = rows.single;
        final decidedBy = '${wi['requested_by']}' == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': '${wi['reason'] ?? ''} | $cleanNote',
            'record_version': ModuleFoundation.number(wi['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, requestUid],
        );
        if (approve) {
          final limUid = await foundation.newUid(txn, 'lim');
          await txn.insert('ops_document_steps', {
            'branch_id': p.branchId,
            'record_uid': limUid,
            'step_kind': 'CRD_CREDIT_LIMIT',
            'source_uid': requestUid,
            'party_uid': wi['source_uid'],
            'counterparty_ref': 'CUSTOMER',
            'state': 'ACTIVE',
            'request_key': 'crd-lim:$limUid',
            'occurred_at_ms': now,
            'charge_paise': ModuleFoundation.number(wi['amount_paise']),
            'note': 'Approved request: $cleanNote',
            'record_version': 1,
            'modified_at_ms': now,
          });
        }
      },
    );
  }

  /// Logs a supplier payment claim for owner acceptance (`credit.supplier_dues.payment_claim_status`).
  Future<String> recordSupplierPaymentClaim({
    required String partyUid,
    required int amountPaise,
    required String paymentRef,
    String? obligationUid,
    String note = '',
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final ref = ModuleFoundation.requiredNote(
      paymentRef,
      label: 'Payment / UTR reference',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'clm');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.paymentClaimStatus,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'RECORD_SUPPLIER_PAYMENT_CLAIM',
      commandBody: {
        'action': 'supplier_payment_claim',
        'fields': {
          'party_uid': partyUid,
          'amount_paise': amountPaise,
          'ref': ref,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'SUPPLIER');
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'CLM',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CRD_SUPPLIER_CLAIM',
          'source_uid': obligationUid,
          'party_uid': partyUid,
          'counterparty_ref': ref,
          'state': 'CLAIMED',
          'document_no': code,
          'request_key': 'crd-clm:$uid',
          'occurred_at_ms': now,
          'charge_paise': amountPaise,
          'note': note.trim().isEmpty
              ? 'Awaiting supplier owner acceptance'
              : note.trim(),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Accepts or disputes a supplier payment claim
  /// (`credit.settlements.supplier_owner_payment_acceptance`).
  Future<void> reviewSupplierPaymentClaim({
    required String claimUid,
    required bool accept,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Acceptance note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.supplierOwnerPaymentAcceptance,
      domain: 'credit_obligation',
      aggregateUid: claimUid,
      auditAction: accept
          ? 'ACCEPT_SUPPLIER_PAYMENT_CLAIM'
          : 'DISPUTE_SUPPLIER_PAYMENT_CLAIM',
      commandBody: {
        'action': 'review_supplier_claim',
        'fields': {'claim_uid': claimUid, 'accept': accept, 'note': cleanNote},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required for supplier payment acceptance.',
          );
        }
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='CRD_SUPPLIER_CLAIM' AND state='CLAIMED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, claimUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending supplier payment claim not found.');
        }
        final row = rows.single;
        await txn.update(
          'ops_document_steps',
          {
            'state': accept ? 'ACCEPTED' : 'DISPUTED',
            'completed_at_ms': now,
            'note': '${row['note'] ?? ''} | $cleanNote',
            'record_version':
                ModuleFoundation.number(row['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, claimUid],
        );
      },
    );
  }

  Future<void> settleObligation({
    required String obligationUid,
    required String partyUid,
    required String direction,
    required int amountPaise,
    required String method,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    if (direction != 'RECEIVABLE' ||
        !{'CASH', 'UPI', 'CARD', 'BANK'}.contains(method)) {
      throw StateError('Supplier payout requires its Cash owner workflow.');
    }
    final uid = await foundation.newUid(await database.open(), 'collect');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.recordCustomerCollection,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'REQUEST_CUSTOMER_COLLECTION',
      commandBody: {
        'action': 'request_collection',
        'fields': {
          'record_uid': uid,
          'obligation_uid': obligationUid,
          'party_uid': partyUid,
          'amount_paise': amountPaise,
          'intended_method': method,
        },
      },
      writeLocal: (txn, p) async {
        final obligation = await _obligation(txn, p, obligationUid);
        if (obligation['party_uid'] != partyUid ||
            obligation['side'] != direction) {
          throw StateError('Due identity mismatch.');
        }
        final reserved = ModuleFoundation.number(
          (await txn.rawQuery(
            "SELECT COALESCE(SUM(amount_paise),0) AS n FROM ops_work_items WHERE branch_id=? "
            "AND source_kind='CREDIT_COLLECTION' AND source_uid=? AND state='REQUESTED' AND deleted_at_ms IS NULL",
            [p.branchId, obligationUid],
          )).single['n'],
        );
        if (amountPaise + reserved >
            await remaining(txn, p.branchId, obligation)) {
          throw StateError('Collection exceeds unreserved outstanding.');
        }
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'CREDIT_COLLECTION',
          'source_uid': obligationUid,
          'action_code': 'COLLECT',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': amountPaise,
          'request_key': 'collection:$uid',
          'reason': 'Intended $method; awaiting owner payment evidence',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Directly settles a customer receivable or supplier payable by recording a confirmed
  /// standalone settlement and applying its allocation atomically
  /// (`credit.collections.settle_customer_due` / `credit.settlements.allocate_supplier_payment`).
  Future<void> settleDueDirect({
    required String obligationUid,
    required int amountPaise,
    required String method,
    required String referenceCode,
    required bool supplier,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final cleanMethod = method.trim().toUpperCase();
    if (!{'CASH', 'UPI', 'CARD', 'BANK'}.contains(cleanMethod)) {
      throw const FormatException('Method must be CASH, UPI, CARD, or BANK.');
    }
    final ref = ModuleFoundation.requiredNote(
      referenceCode,
      label: 'Payment / Receipt reference',
      max: 80,
    );
    final setUid = await foundation.newUid(await database.open(), 'stl');
    final allocUid = await foundation.newUid(await database.open(), 'alloc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: supplier
          ? CreditDuesFunctionKeys.allocateSupplierPayment
          : CreditDuesFunctionKeys.settleCustomerDue,
      domain: 'credit_obligation',
      aggregateUid: setUid,
      auditAction: supplier ? 'SETTLE_SUPPLIER_DUE' : 'SETTLE_CUSTOMER_DUE',
      commandBody: {
        'action': 'settle_due_direct',
        'fields': {
          'obligation_uid': obligationUid,
          'amount_paise': amountPaise,
          'method': cleanMethod,
          'reference_code': ref,
        },
      },
      writeLocal: (txn, p) async {
        if (supplier && !p.isSupervisor) {
          throw StateError('Supervisor authority required for supplier payouts.');
        }
        final obligation = await _obligation(txn, p, obligationUid);
        if ((obligation['side'] == 'PAYABLE') != supplier) {
          throw StateError('Settlement side mismatch.');
        }
        final left = await remaining(txn, p.branchId, obligation);
        if (amountPaise > left) {
          throw StateError('Settlement exceeds remaining outstanding balance.');
        }
        await txn.insert('fin_standalone_settlements', {
          'branch_id': p.branchId,
          'record_uid': setUid,
          'source_kind': supplier ? 'SUPPLIER_PAYOUT' : 'CUSTOMER_COLLECTION',
          'source_uid': obligationUid,
          'leg_no': 1,
          'party_uid': obligation['party_uid'],
          'method': cleanMethod,
          'direction': supplier ? 'OUT' : 'IN',
          'amount_paise': amountPaise,
          'state': 'CONFIRMED',
          'reference_code': ref,
          'confirmed_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.insert('crd_allocations', {
          'branch_id': p.branchId,
          'record_uid': allocUid,
          'obligation_uid': obligationUid,
          'evidence_kind': 'SETTLEMENT',
          'evidence_uid': setUid,
          'leg_no': 1,
          'amount_paise': amountPaise,
          'direction': 'APPLY',
          'effective_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'crd_obligations',
          {
            'state': amountPaise == left ? 'SETTLED' : 'PARTIAL',
            'record_version':
                ModuleFoundation.number(obligation['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, obligationUid],
        );
      },
    );
  }

  /// Allocates a customer advance balance against an open receivable
  /// (`credit.collections.allocate_customer_advance`).
  Future<void> allocateCustomerAdvance({
    required String obligationUid,
    required String advanceRef,
    required int amountPaise,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final ref = ModuleFoundation.requiredNote(
      advanceRef,
      label: 'Advance reference',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'adv');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.allocateCustomerAdvance,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'ALLOCATE_CUSTOMER_ADVANCE',
      commandBody: {
        'action': 'allocate_advance',
        'fields': {
          'obligation_uid': obligationUid,
          'advance_ref': ref,
          'amount_paise': amountPaise,
        },
      },
      writeLocal: (txn, p) async {
        final obligation = await _obligation(txn, p, obligationUid);
        if (obligation['side'] != 'RECEIVABLE') {
          throw StateError('Advance allocation applies only to customer dues.');
        }
        final left = await remaining(txn, p.branchId, obligation);
        if (amountPaise > left) {
          throw StateError('Advance exceeds remaining outstanding balance.');
        }
        await txn.insert('crd_allocations', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'obligation_uid': obligationUid,
          'evidence_kind': 'ADVANCE',
          'evidence_uid': '$ref:$uid',
          'leg_no': 1,
          'amount_paise': amountPaise,
          'direction': 'APPLY',
          'effective_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'crd_obligations',
          {
            'state': amountPaise == left ? 'SETTLED' : 'PARTIAL',
            'record_version':
                ModuleFoundation.number(obligation['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, obligationUid],
        );
      },
    );
  }

  /// Applies a customer sales return credit note against an open receivable
  /// (`credit.settlements.customer_return_credit_adjustment`).
  Future<void> applyReturnCreditAdjustment({
    required String obligationUid,
    required String returnRef,
    required int amountPaise,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final ref = ModuleFoundation.requiredNote(
      returnRef,
      label: 'Return credit note reference',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'rcr');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.customerReturnCreditAdjustment,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'APPLY_RETURN_CREDIT_ADJUSTMENT',
      commandBody: {
        'action': 'return_credit_adjust',
        'fields': {
          'obligation_uid': obligationUid,
          'return_ref': ref,
          'amount_paise': amountPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required for return credit adjustments.',
          );
        }
        final obligation = await _obligation(txn, p, obligationUid);
        if (obligation['side'] != 'RECEIVABLE') {
          throw StateError(
            'Return credit adjustment applies only to customer receivables.',
          );
        }
        final left = await remaining(txn, p.branchId, obligation);
        if (amountPaise > left) {
          throw StateError('Return credit exceeds remaining due.');
        }
        await txn.insert('crd_allocations', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'obligation_uid': obligationUid,
          'evidence_kind': 'RETURN_CREDIT',
          'evidence_uid': '$ref:$uid',
          'leg_no': 1,
          'amount_paise': amountPaise,
          'direction': 'APPLY',
          'effective_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'crd_obligations',
          {
            'state': amountPaise == left ? 'SETTLED' : 'PARTIAL',
            'record_version':
                ModuleFoundation.number(obligation['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, obligationUid],
        );
      },
    );
  }

  /// Approves a bad-debt write-off against an open receivable
  /// (`credit.settlements.approve_write_off`).
  Future<void> approveWriteOff({
    required String obligationUid,
    required int amountPaise,
    required String reason,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Write-off reason',
    );
    final wiUid = await foundation.newUid(await database.open(), 'wo');
    final allocUid = await foundation.newUid(await database.open(), 'woa');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.approveWriteOff,
      domain: 'credit_obligation',
      aggregateUid: wiUid,
      auditAction: 'APPROVE_CREDIT_WRITE_OFF',
      commandBody: {
        'action': 'approve_write_off',
        'fields': {
          'obligation_uid': obligationUid,
          'amount_paise': amountPaise,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to approve write-offs.');
        }
        final obligation = await _obligation(txn, p, obligationUid);
        final left = await remaining(txn, p.branchId, obligation);
        if (amountPaise > left) {
          throw StateError('Write-off exceeds remaining balance.');
        }
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': wiUid,
          'source_kind': 'CREDIT_WRITE_OFF',
          'source_uid': obligationUid,
          'action_code': 'WRITE_OFF',
          'state': 'APPROVED',
          'requested_by': '${p.actorUserId}',
          'decided_by': '${p.actorUserId}:owner_override',
          'decided_at_ms': now,
          'amount_paise': amountPaise,
          'reason': cleanReason,
          'request_key': 'crd-wo:$wiUid',
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.insert('crd_allocations', {
          'branch_id': p.branchId,
          'record_uid': allocUid,
          'obligation_uid': obligationUid,
          'evidence_kind': 'WRITE_OFF',
          'evidence_uid': wiUid,
          'leg_no': 1,
          'amount_paise': amountPaise,
          'direction': 'APPLY',
          'effective_ms': now,
          'approval_uid': wiUid,
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'crd_obligations',
          {
            'state': amountPaise == left ? 'WRITTEN_OFF' : 'PARTIAL',
            'record_version':
                ModuleFoundation.number(obligation['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, obligationUid],
        );
      },
    );
  }

  /// Requests a due date extension (`credit.due_management.due_date_extension_request`).
  Future<String> requestDueDateExtension({
    required String obligationUid,
    required int extendDays,
    required String reason,
  }) async {
    if (extendDays <= 0 || extendDays > 180) {
      throw const FormatException('Extension days must be between 1 and 180.');
    }
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Extension reason',
    );
    final uid = await foundation.newUid(await database.open(), 'ext');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.dueDateExtensionRequest,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'REQUEST_DUE_DATE_EXTENSION',
      commandBody: {
        'action': 'request_due_extension',
        'fields': {
          'obligation_uid': obligationUid,
          'extend_days': extendDays,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        final ob = await _obligation(txn, p, obligationUid);
        final currentDue = ob['due_ms'] != null
            ? ModuleFoundation.number(ob['due_ms'])
            : now;
        final proposedDue = currentDue + (extendDays * 86400000);
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'DUE_DATE_EXTENSION',
          'source_uid': obligationUid,
          'action_code': 'EXTEND_DUE_DATE',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'due_at_ms': proposedDue,
          'reason': '+${extendDays}d · $cleanReason',
          'request_key': 'crd-ext:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Approves or rejects a due date extension request (`credit.due_management.due_date_extension_request`).
  Future<void> reviewDueDateExtension({
    required String requestUid,
    required bool approve,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Decision note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.dueDateExtensionRequest,
      domain: 'credit_obligation',
      aggregateUid: requestUid,
      auditAction: approve
          ? 'APPROVE_DUE_DATE_EXTENSION'
          : 'REJECT_DUE_DATE_EXTENSION',
      commandBody: {
        'action': 'review_due_extension',
        'fields': {'request_uid': requestUid, 'approve': approve},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to review due date extensions.',
          );
        }
        final rows = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND record_uid=? AND source_kind='DUE_DATE_EXTENSION' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, requestUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending due date extension request not found.');
        }
        final wi = rows.single;
        final decidedBy = '${wi['requested_by']}' == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': '${wi['reason'] ?? ''} | $cleanNote',
            'record_version': ModuleFoundation.number(wi['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, requestUid],
        );
        if (approve && wi['due_at_ms'] != null) {
          final obRows = await txn.query(
            'crd_obligations',
            where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId, wi['source_uid']],
          );
          if (obRows.length == 1) {
            await txn.update(
              'crd_obligations',
              {
                'due_ms': wi['due_at_ms'],
                'record_version':
                    ModuleFoundation.number(obRows.single['record_version']) +
                    1,
                'modified_at_ms': now,
              },
              where: 'branch_id=? AND record_uid=?',
              whereArgs: [p.branchId, wi['source_uid']],
            );
          }
        }
      },
    );
  }

  /// Logs a customer or supplier due reminder
  /// (`credit.follow_up.customer_due_reminder` / `credit.follow_up.supplier_due_reminder`).
  Future<void> logDueReminder({
    required String partyUid,
    required String side,
    required String channel,
    required String message,
    String? obligationUid,
  }) async {
    final cleanSide = side.trim().toUpperCase();
    if (!{'CUSTOMER', 'SUPPLIER'}.contains(cleanSide)) {
      throw const FormatException('Side must be CUSTOMER or SUPPLIER.');
    }
    final cleanChannel = channel.trim().toUpperCase();
    if (!{'WHATSAPP', 'SMS', 'CALL', 'EMAIL'}.contains(cleanChannel)) {
      throw const FormatException('Channel must be WHATSAPP, SMS, CALL, or EMAIL.');
    }
    final msg = ModuleFoundation.requiredNote(message, label: 'Reminder note');
    final uid = await foundation.newUid(await database.open(), 'rem');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: cleanSide == 'CUSTOMER'
          ? CreditDuesFunctionKeys.customerDueReminder
          : CreditDuesFunctionKeys.supplierDueReminder,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'LOG_DUE_REMINDER',
      commandBody: {
        'action': 'log_reminder',
        'fields': {
          'party_uid': partyUid,
          'side': cleanSide,
          'channel': cleanChannel,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, cleanSide);
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'REM',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CRD_REMINDER',
          'source_uid': obligationUid,
          'party_uid': partyUid,
          'counterparty_ref': '$cleanSide · $cleanChannel',
          'state': 'SENT',
          'document_no': code,
          'request_key': 'crd-rem:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'note': msg,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Records a customer payment promise (`credit.follow_up.record_payment_promise`).
  Future<void> recordPaymentPromise({
    required String partyUid,
    required int promisedPaise,
    required int promiseInDays,
    required String note,
    String? obligationUid,
  }) async {
    ModuleFoundation.positiveAmount(promisedPaise);
    if (promiseInDays < 0 || promiseInDays > 180) {
      throw const FormatException('Promise horizon must be 0 to 180 days.');
    }
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Promise note');
    final uid = await foundation.newUid(await database.open(), 'prm');
    final now = DateTime.now().millisecondsSinceEpoch;
    final dueAt = now + (promiseInDays * 86400000);
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.recordPaymentPromise,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'RECORD_PAYMENT_PROMISE',
      commandBody: {
        'action': 'record_promise',
        'fields': {
          'party_uid': partyUid,
          'promised_paise': promisedPaise,
          'due_at_ms': dueAt,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, partyUid, 'CUSTOMER');
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'PRM',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CRD_PROMISE',
          'source_uid': obligationUid,
          'party_uid': partyUid,
          'counterparty_ref': 'Promise +${promiseInDays}d',
          'state': 'OPEN',
          'document_no': code,
          'request_key': 'crd-prm:$uid',
          'occurred_at_ms': now,
          'due_at_ms': dueAt,
          'charge_paise': promisedPaise,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Flags or resolves a disputed customer due (`credit.follow_up.dispute_customer_due`).
  Future<void> disputeCustomerDue({
    required String obligationUid,
    required String reason,
    bool resolve = false,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: resolve ? 'Resolution note' : 'Dispute reason',
    );
    final uid = await foundation.newUid(await database.open(), 'dsp');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.disputeCustomerDue,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: resolve ? 'RESOLVE_DUE_DISPUTE' : 'DISPUTE_CUSTOMER_DUE',
      commandBody: {
        'action': resolve ? 'resolve_dispute' : 'dispute_due',
        'fields': {'obligation_uid': obligationUid, 'reason': cleanReason},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'crd_obligations',
          where:
              "branch_id=? AND record_uid=? AND side='RECEIVABLE' AND state IN ('OPEN','PARTIAL','OVERDUE','DISPUTED') AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, obligationUid],
        );
        if (rows.length != 1) {
          throw StateError('Customer receivable not found.');
        }
        final ob = rows.single;
        final left = await remaining(txn, p.branchId, ob);
        final nextState = resolve
            ? (left < ModuleFoundation.number(ob['principal_paise'])
                  ? 'PARTIAL'
                  : 'OPEN')
            : 'DISPUTED';
        await txn.update(
          'crd_obligations',
          {
            'state': nextState,
            'record_version':
                ModuleFoundation.number(ob['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, obligationUid],
        );
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'DSP',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CRD_DISPUTE',
          'source_uid': obligationUid,
          'party_uid': ob['party_uid'],
          'counterparty_ref': '${ob['source_uid']}',
          'state': resolve ? 'RESOLVED' : 'DISPUTED',
          'document_no': code,
          'request_key': 'crd-dsp:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': resolve ? now : null,
          'charge_paise': left,
          'note': cleanReason,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Configures automatic due reminders (`credit.follow_up.automatic_reminders`).
  Future<void> saveAutoReminderConfig({
    required bool enabled,
    required int daysBeforeDue,
    required String channel,
  }) async {
    if (daysBeforeDue < 0 || daysBeforeDue > 30) {
      throw const FormatException('Days before due must be 0 to 30.');
    }
    final cleanChannel = channel.trim().toUpperCase();
    if (!{'WHATSAPP', 'SMS', 'EMAIL'}.contains(cleanChannel)) {
      throw const FormatException('Channel must be WHATSAPP, SMS, or EMAIL.');
    }
    final uid = await foundation.newUid(await database.open(), 'arm');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CreditDuesFunctionKeys.automaticReminders,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'SAVE_AUTO_REMINDER_CONFIG',
      commandBody: {
        'action': 'auto_reminder_config',
        'fields': {
          'enabled': enabled,
          'days_before_due': daysBeforeDue,
          'channel': cleanChannel,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to configure automatic reminders.',
          );
        }
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CRD_AUTO_REMINDER',
          'counterparty_ref': cleanChannel,
          'state': enabled ? 'ENABLED' : 'DISABLED',
          'request_key': 'crd-arm:$uid',
          'occurred_at_ms': now,
          'note': jsonEncode({
            'enabled': enabled,
            'days_before_due': daysBeforeDue,
            'channel': cleanChannel,
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  static Future<int> _evidenceUsed(
    DatabaseExecutor txn,
    int branch,
    String uid,
  ) async => ModuleFoundation.number(
    (await txn.rawQuery(
      "SELECT COALESCE(SUM(CASE direction WHEN 'APPLY' THEN amount_paise ELSE -amount_paise END),0) AS n "
      "FROM crd_allocations WHERE branch_id=? AND evidence_kind='PAYMENT' AND evidence_uid=? AND deleted_at_ms IS NULL",
      [branch, uid],
    )).single['n'],
  );

  static Future<Map<String, Object?>> _obligation(
    DatabaseExecutor txn,
    ModulePolicySnapshot p,
    String uid,
  ) async {
    final rows = await txn.query(
      'crd_obligations',
      where:
          "branch_id=? AND record_uid=? AND state IN ('OPEN','PARTIAL','OVERDUE','DISPUTED') AND deleted_at_ms IS NULL",
      whereArgs: [p.branchId, uid],
    );
    if (rows.length != 1) {
      throw StateError('Open obligation not available in this branch.');
    }
    final row = rows.single;
    await ModuleFoundation.requireParty(
      txn,
      p,
      row['party_uid'] as String,
      row['side'] == 'RECEIVABLE' ? 'CUSTOMER' : 'SUPPLIER',
      active: false,
    );
    return row;
  }

  Future<void> allocateConfirmedPayment({
    required String obligationUid,
    required String paymentUid,
    required int amountPaise,
    required bool supplier,
    String? requestUid,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final uid =
        requestUid ?? await foundation.newUid(await database.open(), 'alloc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: supplier
          ? CreditDuesFunctionKeys.allocateSupplierPayment
          : CreditDuesFunctionKeys.allocateCustomerPayment,
      domain: 'credit_obligation',
      aggregateUid: uid,
      auditAction: 'ALLOCATE_CONFIRMED_PAYMENT',
      commandBody: {
        'action': 'allocate_payment',
        'fields': {
          'record_uid': uid,
          'obligation_uid': obligationUid,
          'payment_uid': paymentUid,
          'amount_paise': amountPaise,
        },
      },
      writeLocal: (txn, p) async {
        final obligation = await _obligation(txn, p, obligationUid);
        if ((obligation['side'] == 'PAYABLE') != supplier) {
          throw StateError('Allocation side mismatch.');
        }
        final join = supplier
            ? "JOIN pos_purchases d ON d.purchase_id=py.purchase_id JOIN mst_parties party ON party.party_id=d.supplier_id "
            : "JOIN pos_sales d ON d.sale_id=py.sale_id JOIN mst_parties party ON party.party_id=d.customer_id ";
        final payments = await txn.rawQuery(
          'SELECT py.*,party.party_uid AS payment_party FROM fin_payments py '
          '$join'
          "WHERE py.branch_id=? AND d.branch_id=py.branch_id AND py.payment_uid=? AND py.payment_status='CONFIRMED' "
          "AND d.status='POSTED' AND py.deleted_at_ms IS NULL AND d.deleted_at_ms IS NULL",
          [p.branchId, paymentUid],
        );
        if (payments.length != 1 ||
            payments.single['payment_party'] != obligation['party_uid'] ||
            payments.single['direction'] != (supplier ? 'OUT' : 'IN')) {
          throw StateError('A confirmed same-party owner payment is required.');
        }
        final payment = payments.single;
        final used = await _evidenceUsed(txn, p.branchId, paymentUid);
        final left = await remaining(txn, p.branchId, obligation);
        if (amountPaise > left ||
            amountPaise + used >
                ModuleFoundation.number(payment['amount_paise'])) {
          throw StateError(
            'Allocation exceeds due or available receipt value.',
          );
        }
        final leg = ModuleFoundation.number(
          (await txn.rawQuery(
            "SELECT COALESCE(MAX(leg_no),0)+1 AS n FROM crd_allocations WHERE branch_id=? AND evidence_kind='PAYMENT' AND evidence_uid=?",
            [p.branchId, paymentUid],
          )).single['n'],
        );
        await txn.insert('crd_allocations', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'obligation_uid': obligationUid,
          'evidence_kind': 'PAYMENT',
          'evidence_uid': paymentUid,
          'leg_no': leg,
          'amount_paise': amountPaise,
          'direction': 'APPLY',
          'effective_ms': now,
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'crd_obligations',
          {
            'state': amountPaise == left ? 'SETTLED' : 'PARTIAL',
            'record_version':
                ModuleFoundation.number(obligation['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, obligationUid],
        );
      },
    );
  }
}
