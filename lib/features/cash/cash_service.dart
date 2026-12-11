import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 38 canonical `cash.*` function keys matching Hosting SQL catalog.
abstract final class CashFunctionKeys {
  static const overviewOpen = 'cash.overview.open';
  static const cashInSummary = 'cash.overview.cash_in_summary';
  static const expectedBalance = 'cash.overview.expected_balance';
  static const varianceSummary = 'cash.overview.variance_summary';
  static const currentShiftStatus = 'cash.overview.current_shift_status';
  static const pendingApprovals = 'cash.overview.pending_approvals';
  static const cashLimitAlert = 'cash.overview.cash_limit_alert';
  static const registerOpen = 'cash.register.open';
  static const assignCashier = 'cash.register.assign_cashier';
  static const openRegister = 'cash.register.open_register';
  static const closeRegister = 'cash.register.close_register';
  static const multipleDrawers = 'cash.register.multiple_drawers';
  static const paymentsOpen = 'cash.payments.open';
  static const manualCashIn = 'cash.payments.manual_cash_in';
  static const pettyCashPayout = 'cash.payments.petty_cash_payout';
  static const recordSaleCollection = 'cash.payments.record_sale_collection';
  static const makeSupplierPayment = 'cash.payments.make_supplier_payment';
  static const recordExpenseCashPayment =
      'cash.payments.record_expense_cash_payment';
  static const recordSalaryCashPayment =
      'cash.payments.record_salary_cash_payment';
  static const recordRefundCashPayout =
      'cash.payments.record_refund_cash_payout';
  static const recordCustomerAdvance = 'cash.payments.record_customer_advance';
  static const shiftsOpen = 'cash.shifts.open';
  static const handoverReceiverAcceptance =
      'cash.shifts.handover_receiver_acceptance';
  static const shiftHandoverHistory = 'cash.shifts.shift_handover_history';
  static const emergencyReassignment = 'cash.shifts.emergency_reassignment';
  static const reconciliationOpen = 'cash.reconciliation.open';
  static const blindCashClosing = 'cash.reconciliation.blind_cash_closing';
  static const varianceApproval = 'cash.reconciliation.variance_approval';
  static const endOfDayCashClose = 'cash.reconciliation.end_of_day_cash_close';
  static const drawerToManager = 'cash.transfers.drawer_to_manager';
  static const transferApproval = 'cash.transfers.transfer_approval';
  static const bankDepositRequest = 'cash.transfers.bank_deposit_request';
  static const bankSettlementVerification =
      'cash.transfers.bank_settlement_verification';
  static const interbranchCashHandoff =
      'cash.transfers.interbranch_cash_handoff';
  static const dailyCashBook = 'cash.audit.daily_cash_book';
  static const cashierStatement = 'cash.audit.cashier_statement';
  static const sourceLinkNavigation = 'cash.audit.source_link_navigation';
  static const reportHandoff = 'cash.audit.report_handoff';

  static const all = <String>[
    overviewOpen,
    cashInSummary,
    expectedBalance,
    varianceSummary,
    currentShiftStatus,
    pendingApprovals,
    cashLimitAlert,
    registerOpen,
    assignCashier,
    openRegister,
    closeRegister,
    multipleDrawers,
    paymentsOpen,
    manualCashIn,
    pettyCashPayout,
    recordSaleCollection,
    makeSupplierPayment,
    recordExpenseCashPayment,
    recordSalaryCashPayment,
    recordRefundCashPayout,
    recordCustomerAdvance,
    shiftsOpen,
    handoverReceiverAcceptance,
    shiftHandoverHistory,
    emergencyReassignment,
    reconciliationOpen,
    blindCashClosing,
    varianceApproval,
    endOfDayCashClose,
    drawerToManager,
    transferApproval,
    bankDepositRequest,
    bankSettlementVerification,
    interbranchCashHandoff,
    dailyCashBook,
    cashierStatement,
    sourceLinkNavigation,
    reportHandoff,
  ];
}

class CashSnapshot {
  const CashSnapshot({
    required this.policy,
    required this.sessions,
    required this.openSession,
    required this.entries,
    required this.payments,
    required this.drawerBalancePaise,
    required this.pendingCounts,
    required this.countFrozen,
    this.transfers = const [],
    this.handovers = const [],
    this.drawers = const [],
    this.staff = const [],
    this.totalCashInPaise = 0,
    this.totalCashOutPaise = 0,
    this.totalVariancePaise = 0,
    this.cashLimitPaise = 1000000, // ₹10,000 default drawer alert threshold
    this.assignedCashierName,
    this.activeDrawerName = 'Main Counter',
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> sessions;
  final Map<String, Object?>? openSession;
  final List<Map<String, Object?>> entries;
  final List<Map<String, Object?>> payments;
  final int drawerBalancePaise;
  final List<Map<String, Object?>> pendingCounts;
  final bool countFrozen;
  final List<Map<String, Object?>> transfers;
  final List<Map<String, Object?>> handovers;
  final List<Map<String, Object?>> drawers;
  final List<Map<String, Object?>> staff;
  final int totalCashInPaise;
  final int totalCashOutPaise;
  final int totalVariancePaise;
  final int cashLimitPaise;
  final String? assignedCashierName;
  final String activeDrawerName;

  String staffName(String uid) {
    for (final row in staff) {
      if ('${row['user_uid']}' == uid || '${row['user_id']}' == uid) {
        return ModuleFoundation.displayReference(row['full_name'], fallback: 'Cashier');
      }
    }
    return 'Cashier';
  }

  int get pendingTransfersCount =>
      transfers.where((t) => '${t['state']}' == 'REQUESTED').length;

  int get pendingHandoversCount =>
      handovers.where((h) => '${h['state']}' == 'PENDING').length;

  int get totalPendingApprovals =>
      pendingCounts.length + pendingTransfersCount + pendingHandoversCount;

  bool get cashLimitExceeded =>
      openSession != null && drawerBalancePaise >= cashLimitPaise;
}

class CashService {
  CashService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'cash',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  static const validDenominations = <int>[
    50000, // ₹500
    20000, // ₹200
    10000, // ₹100
    5000, // ₹50
    2000, // ₹20
    1000, // ₹10
    500, // ₹5
    200, // ₹2
    100, // ₹1
  ];

  /// Formats a memorable shift code (`SA0001`, `SB0001`, or legacy `S0001`) for UI.
  static String shortSessionCode(Map<String, Object?> row) {
    final raw = (row['cash_session_uid']?.toString() ?? '').toUpperCase();
    final tagged = ModuleFoundation.parseDeviceTaggedCode(
      raw,
      prefixes: const ['CS'],
    );
    if (tagged != null) {
      return ModuleFoundation.formatDeviceShortCode(
        'S',
        tagged.letter,
        tagged.seq,
      );
    }
    final id = ModuleFoundation.number(row['cash_session_id']);
    if (id > 0) {
      if (id <= 9999) return 'S${id.toString().padLeft(4, '0')}';
      final s = id.toString();
      return s.length <= 5 ? s : s.substring(s.length - 5);
    }
    final alnum = raw.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (alnum.isEmpty) return 'S0000';
    final tail = alnum.length <= 4
        ? alnum.padLeft(4, '0')
        : alnum.substring(alnum.length - 4);
    return 'S$tail';
  }

  Future<CashSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final sessions =
        p.canAny([
          CashFunctionKeys.registerOpen,
          CashFunctionKeys.shiftsOpen,
          CashFunctionKeys.shiftHandoverHistory,
          CashFunctionKeys.currentShiftStatus,
          CashFunctionKeys.expectedBalance,
          CashFunctionKeys.reconciliationOpen,
          CashFunctionKeys.varianceSummary,
          CashFunctionKeys.dailyCashBook,
        ])
        ? await txn.query(
            'fin_cash_sessions',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'opened_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];
    final active = sessions.where((s) => s['status'] == 'OPEN').toList();
    final openSession = active.length == 1 ? active.single : null;

    final entries =
        p.canAny([
          CashFunctionKeys.paymentsOpen,
          CashFunctionKeys.dailyCashBook,
          CashFunctionKeys.cashInSummary,
          CashFunctionKeys.registerOpen,
          CashFunctionKeys.cashierStatement,
          CashFunctionKeys.sourceLinkNavigation,
        ])
        ? await txn.query(
            'fin_cash_entries',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'event_ms DESC,record_uid',
            limit: 200,
          )
        : <Map<String, Object?>>[];

    final payments =
        p.canAny([
          CashFunctionKeys.paymentsOpen,
          CashFunctionKeys.dailyCashBook,
          CashFunctionKeys.cashInSummary,
          CashFunctionKeys.recordSaleCollection,
        ])
        ? await txn.rawQuery(
            "SELECT p.*, COALESCE(NULLIF(s.sale_no,''),NULLIF(b.purchase_no,''),"
            "NULLIF(r.return_no,''),NULLIF(p.reference_code,'')) AS display_reference "
            'FROM fin_payments p '
            'LEFT JOIN pos_sales s ON s.branch_id=p.branch_id AND s.sale_id=p.sale_id '
            'LEFT JOIN pos_purchases b ON b.branch_id=p.branch_id AND b.purchase_id=p.purchase_id '
            'LEFT JOIN pos_returns r ON r.branch_id=p.branch_id AND r.return_id=p.return_id '
            "WHERE p.branch_id=? AND p.method='CASH' AND p.payment_status='CONFIRMED' "
            'AND p.deleted_at_ms IS NULL ORDER BY p.occurred_at_ms DESC LIMIT 200',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final pending =
        p.canAny([
          CashFunctionKeys.varianceApproval,
          CashFunctionKeys.pendingApprovals,
          CashFunctionKeys.reconciliationOpen,
        ])
        ? await txn.query(
            'ops_work_items',
            where:
                "branch_id=? AND source_kind='CASH_SESSION' AND action_code='CLOSE_COUNT' "
                "AND state='REQUESTED' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
          )
        : <Map<String, Object?>>[];

    final transfers =
        p.canAny([
          CashFunctionKeys.drawerToManager,
          CashFunctionKeys.transferApproval,
          CashFunctionKeys.bankDepositRequest,
          CashFunctionKeys.bankSettlementVerification,
          CashFunctionKeys.interbranchCashHandoff,
          CashFunctionKeys.pendingApprovals,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('CASH_TRANSFER','BANK_DEPOSIT','INTERBRANCH_CASH') AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final handovers =
        p.canAny([
          CashFunctionKeys.shiftsOpen,
          CashFunctionKeys.handoverReceiverAcceptance,
          CashFunctionKeys.shiftHandoverHistory,
          CashFunctionKeys.emergencyReassignment,
          CashFunctionKeys.pendingApprovals,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('SHIFT_HANDOVER','EMERGENCY_REASSIGN') AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final drawers =
        p.canAny([
          CashFunctionKeys.multipleDrawers,
          CashFunctionKeys.registerOpen,
          CashFunctionKeys.assignCashier,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('CASH_DRAWER','CASH_DRAWER_ASSIGN') AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final staff = await txn.rawQuery(
      'SELECT u.user_id, u.user_uid, u.display_name, ub.role_code '
      'FROM org_users u JOIN org_user_branches ub USING(user_id) '
      "WHERE u.tenant_uid=? AND ub.branch_id=? AND u.status='ACTIVE' "
      'AND u.deleted_at_ms IS NULL AND ub.deleted_at_ms IS NULL '
      'ORDER BY u.display_name',
      [p.tenantUid, p.branchId],
    );

    final frozen =
        openSession != null &&
        (await txn.query(
          'ops_work_items',
          columns: ['record_uid'],
          where:
              "branch_id=? AND source_kind='CASH_SESSION' AND source_uid=? "
              "AND action_code='CLOSE_COUNT' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, openSession['cash_session_uid']],
          limit: 1,
        )).isNotEmpty;

    final balance =
        openSession != null &&
            p.canAny([
              CashFunctionKeys.expectedBalance,
              CashFunctionKeys.cashLimitAlert,
              CashFunctionKeys.registerOpen,
            ])
        ? await expectedBalance(txn, p.branchId, openSession)
        : 0;

    // Aggregate Cash IN / OUT summary
    var totalIn = 0;
    var totalOut = 0;
    for (final e in entries) {
      final amt = ModuleFoundation.number(e['amount_paise']);
      if (e['direction'] == 'IN') {
        totalIn += amt;
      } else {
        totalOut += amt;
      }
    }
    for (final py in payments) {
      final amt = ModuleFoundation.number(py['amount_paise']);
      if (py['direction'] == 'IN') {
        totalIn += amt;
      } else {
        totalOut += amt;
      }
    }

    // Aggregate approved & pending variance summary
    var totalVariance = 0;
    final allVarianceCases = await txn.query(
      'ops_work_items',
      where:
          "branch_id=? AND source_kind='CASH_SESSION' AND action_code='CLOSE_COUNT' AND deleted_at_ms IS NULL",
      whereArgs: [p.branchId],
    );
    for (final vc in allVarianceCases) {
      try {
        final ev = jsonDecode('${vc['reason'] ?? '{}'}');
        if (ev is Map) {
          final exp = ModuleFoundation.number(ev['expected_paise']);
          final cnt = ModuleFoundation.number(ev['counted_paise']);
          totalVariance += (cnt - exp);
        }
      } catch (_) {}
    }

    // Resolve active drawer label & assigned cashier name
    var drawerName = 'Main Counter';
    String? cashierName;
    for (final d in drawers) {
      if (d['step_kind'] == 'CASH_DRAWER' &&
          '${d['counterparty_ref'] ?? ''}'.isNotEmpty) {
        drawerName = '${d['counterparty_ref']}';
        break;
      }
    }
    for (final d in drawers) {
      if (d['step_kind'] == 'CASH_DRAWER_ASSIGN' &&
          '${d['counterparty_ref'] ?? ''}'.isNotEmpty) {
        cashierName = '${d['counterparty_ref']}';
        break;
      }
    }
    if (cashierName == null && openSession != null) {
      final uid = ModuleFoundation.number(openSession['opened_by_user_id']);
      final found = staff.where(
        (s) => ModuleFoundation.number(s['user_id']) == uid,
      );
      if (found.isNotEmpty) cashierName = '${found.first['display_name']}';
    }

    return CashSnapshot(
      policy: p,
      sessions: sessions,
      openSession: openSession,
      entries: entries,
      payments: payments,
      drawerBalancePaise: balance,
      pendingCounts: pending,
      countFrozen: frozen,
      transfers: transfers,
      handovers: handovers,
      drawers: drawers,
      staff: staff,
      totalCashInPaise: totalIn,
      totalCashOutPaise: totalOut,
      totalVariancePaise: totalVariance,
      assignedCashierName: cashierName,
      activeDrawerName: drawerName,
    );
  });

  static Future<int> expectedBalance(
    DatabaseExecutor txn,
    int branch,
    Map<String, Object?> session,
  ) async {
    final entries = ModuleFoundation.number(
      (await txn.rawQuery(
        "SELECT COALESCE(SUM(CASE direction WHEN 'IN' THEN amount_paise ELSE -amount_paise END),0) AS n "
        'FROM fin_cash_entries WHERE branch_id=? AND session_uid=? AND deleted_at_ms IS NULL',
        [branch, session['cash_session_uid']],
      )).single['n'],
    );
    final payments = ModuleFoundation.number(
      (await txn.rawQuery(
        "SELECT COALESCE(SUM(CASE p.direction WHEN 'IN' THEN p.amount_paise ELSE -p.amount_paise END),0) AS n "
        "FROM fin_payments p WHERE p.branch_id=? AND p.cash_session_id=? AND p.method='CASH' "
        "AND p.payment_status='CONFIRMED' AND p.deleted_at_ms IS NULL AND NOT EXISTS "
        "(SELECT 1 FROM fin_cash_entries e WHERE e.branch_id=p.branch_id AND e.source_kind='PAYMENT' "
        'AND e.source_uid=p.payment_uid AND e.deleted_at_ms IS NULL)',
        [branch, session['cash_session_id']],
      )).single['n'],
    );
    return ModuleFoundation.number(session['opening_paise']) +
        entries +
        payments;
  }

  Future<void> openRegister({
    required int openingPaise,
    String? sessionUid,
    String? drawerName,
  }) async {
    ModuleFoundation.positiveAmount(openingPaise, allowZero: true);
    final db = await database.open();
    late final String uid;
    if (sessionUid != null) {
      uid = sessionUid;
    } else {
      try {
        final branchId = await database.transaction(
          (txn) async => (await foundation.loadPolicyInTransaction(txn)).branchId,
        );
        uid = await foundation.nextDeviceUniqueNumber(
          db,
          table: 'fin_cash_sessions',
          column: 'cash_session_uid',
          prefix: 'cs',
          branchId: branchId,
        );
      } catch (_) {
        uid = await foundation.newUid(db, 'cs');
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanDrawer = (drawerName ?? '').trim();
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.openRegister,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'OPEN_CASH_REGISTER',
      commandBody: {
        'action': 'open_register',
        'fields': {
          'session_uid': uid,
          'opening_paise': openingPaise,
          'opened_at_ms': now,
          if (cleanDrawer.isNotEmpty) 'drawer_name': cleanDrawer,
        },
      },
      writeLocal: (txn, p) async {
        if ((await txn.query(
          'fin_cash_sessions',
          columns: ['cash_session_uid'],
          where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId],
          limit: 1,
        )).isNotEmpty) {
          throw StateError(
            'An active drawer must be closed before another opens.',
          );
        }
        await txn.insert('fin_cash_sessions', {
          'cash_session_uid': uid,
          'branch_id': p.branchId,
          'opened_by_user_id': p.actorUserId,
          'opening_paise': openingPaise,
          'opened_at_ms': now,
          'status': 'OPEN',
          'last_updated': now,
          'row_version': 1,
          'sync_status': 'SYNCED',
        });
        if (cleanDrawer.isNotEmpty) {
          final drwUid = 'drw-$uid';
          await txn.insert('ops_document_steps', {
            'branch_id': p.branchId,
            'record_uid': drwUid,
            'step_kind': 'CASH_DRAWER',
            'source_uid': uid,
            'counterparty_ref': cleanDrawer,
            'state': 'OPEN',
            'request_key': 'drawer:$drwUid',
            'occurred_at_ms': now,
            'record_version': 1,
            'modified_at_ms': now,
          });
        }
      },
    );
  }

  /// Registers an additional cash drawer / counter (`cash.register.multiple_drawers`).
  Future<void> addDrawer({required String drawerName, String note = ''}) async {
    final cleanName = ModuleFoundation.requiredNote(
      drawerName,
      label: 'Drawer name',
      max: 60,
    );
    final uid = await foundation.newUid(await database.open(), 'drw');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.multipleDrawers,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'ADD_CASH_DRAWER',
      commandBody: {
        'action': 'add_drawer',
        'fields': {'record_uid': uid, 'drawer_name': cleanName},
      },
      writeLocal: (txn, p) async {
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'DRW',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CASH_DRAWER',
          'counterparty_ref': cleanName,
          'state': 'ACTIVE',
          'document_no': code,
          'request_key': 'drawer:$uid',
          'occurred_at_ms': now,
          'note': note.trim().isEmpty ? 'Branch cash counter' : note.trim(),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Assigns a cashier to the active register (`cash.register.assign_cashier`).
  Future<void> assignCashier({
    required String cashierName,
    String? staffUid,
    String note = '',
  }) async {
    final cleanName = ModuleFoundation.requiredNote(
      cashierName,
      label: 'Cashier name',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'asgn');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.assignCashier,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'ASSIGN_CASHIER',
      commandBody: {
        'action': 'assign_cashier',
        'fields': {'record_uid': uid, 'cashier_name': cleanName},
      },
      writeLocal: (txn, p) async {
        final open = await txn.query(
          'fin_cash_sessions',
          where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId],
          limit: 1,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'CASH_DRAWER_ASSIGN',
          'source_uid': open.isEmpty ? null : '${open.single['cash_session_uid']}',
          'staff_uid': staffUid,
          'counterparty_ref': cleanName,
          'state': 'ASSIGNED',
          'request_key': 'assign:$uid',
          'occurred_at_ms': now,
          'note': note.trim().isEmpty ? 'Assigned to register' : note.trim(),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  static Map<int, int> parseDenominations(String raw) {
    final result = <int, int>{};
    for (final part in raw.split(',')) {
      if (part.trim().isEmpty) continue;
      final pair = part.trim().split('=');
      if (pair.length != 2) {
        throw const FormatException('Use denomination=count, e.g. 500=2,10=3.');
      }
      final denomination = ModuleFoundation.parsePaise(pair[0]);
      final count = int.tryParse(pair[1].trim());
      if (!validDenominations.contains(denomination) ||
          count == null ||
          count < 0 ||
          count > 1000000 ||
          result.containsKey(denomination)) {
        throw const FormatException(
          'Check unique denominations and non-negative counts.',
        );
      }
      result[denomination] = count;
    }
    return result;
  }

  Future<void> closeRegister({
    required int sessionId,
    required String sessionUid,
    required int closingPaise,
    Map<int, int>? denominationCounts,
    bool blindClose = false,
  }) async {
    ModuleFoundation.positiveAmount(closingPaise, allowZero: true);
    if (denominationCounts == null || denominationCounts.isEmpty) {
      throw const FormatException('A denomination count is required.');
    }
    var total = 0;
    for (final e in denominationCounts.entries) {
      if (!validDenominations.contains(e.key) ||
          e.value < 0 ||
          e.value > 1000000) {
        throw const FormatException('Invalid denomination count.');
      }
      total += e.key * e.value;
    }
    if (total != closingPaise) {
      throw const FormatException('Denominations must equal counted cash.');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final countUid = await foundation.newUid(await database.open(), 'count');
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.closeRegister,
      domain: 'cash_register',
      aggregateUid: sessionUid,
      auditAction: 'SEAL_CASH_CLOSE_COUNT',
      commandBody: {
        'action': 'seal_count',
        'fields': {
          'session_uid': sessionUid,
          'count_uid': countUid,
          'closing_paise': closingPaise,
          'blind_close': blindClose,
          'denominations': [
            for (final e in denominationCounts.entries)
              {'denomination_paise': e.key, 'quantity': e.value},
          ],
        },
      },
      writeLocal: (txn, p) async {
        foundation.requireFunctions(p, [
          CashFunctionKeys.endOfDayCashClose,
          if (blindClose) CashFunctionKeys.blindCashClosing,
        ]);
        final rows = await txn.query(
          'fin_cash_sessions',
          where:
              "branch_id=? AND cash_session_id=? AND cash_session_uid=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, sessionId, sessionUid],
        );
        if (rows.length != 1 ||
            rows.single['opened_by_user_id'] != p.actorUserId) {
          throw StateError(
            'Only the active drawer custodian can submit its closing count.',
          );
        }
        await foundation.requireLegacyReady(
          txn,
          'fin_cash_sessions',
          sessionUid,
        );
        final previous = await txn.query(
          'ops_work_items',
          columns: ['record_uid'],
          where: 'branch_id=? AND request_key=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, 'cash-close:$sessionUid'],
        );
        if (previous.isNotEmpty) {
          throw StateError(
            'A count has already been sealed. Refresh the drawer.',
          );
        }
        final expected = await expectedBalance(txn, p.branchId, rows.single);
        if (expected == closingPaise) {
          await txn.update(
            'fin_cash_sessions',
            {
              'closing_paise': closingPaise,
              'closed_at_ms': now,
              'closed_by_user_id': p.actorUserId,
              'status': 'CLOSED',
              'last_updated': now,
              'sync_status': 'SYNCED',
              'row_version':
                  ModuleFoundation.number(rows.single['row_version']) + 1,
            },
            where: 'branch_id=? AND cash_session_id=?',
            whereArgs: [p.branchId, sessionId],
          );
        } else {
          await txn.insert('ops_work_items', {
            'branch_id': p.branchId,
            'record_uid': countUid,
            'source_kind': 'CASH_SESSION',
            'source_uid': sessionUid,
            'action_code': 'CLOSE_COUNT',
            'state': 'REQUESTED',
            'requested_by': '${p.actorUserId}',
            'amount_paise': closingPaise,
            'request_key': 'cash-close:$sessionUid',
            'reason': jsonEncode({
              'expected_paise': expected,
              'counted_paise': closingPaise,
              'blind_close': blindClose,
              'denominations': [
                for (final e in denominationCounts.entries)
                  {'denomination_paise': e.key, 'quantity': e.value},
              ],
            }),
            'record_version': 1,
            'modified_at_ms': now,
          });
        }
      },
    );
  }

  /// Approves a sealed cash closing variance (`cash.reconciliation.variance_approval`).
  /// By default (`allowOwnerOverride: false`) strictly requires an independent
  /// reviewer. On single-owner shops, explicit `allowOwnerOverride: true` by an
  /// `OWNER` records an audited `<uid>:owner_override` decision.
  Future<void> approveVariance(
    String countUid, {
    required int expectedVersion,
    required String reason,
    bool allowOwnerOverride = false,
  }) async {
    final note = ModuleFoundation.requiredNote(reason);
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.varianceApproval,
      domain: 'cash_register',
      aggregateUid: countUid,
      auditAction: 'APPROVE_CASH_VARIANCE',
      commandBody: {
        'action': 'approve_count',
        'fields': {
          'count_uid': countUid,
          'expected_version': expectedVersion,
          'reason': note,
          'owner_override': allowOwnerOverride,
        },
      },
      writeLocal: (txn, p) async {
        foundation.requireFunctions(p, [
          CashFunctionKeys.closeRegister,
          CashFunctionKeys.endOfDayCashClose,
        ]);
        if (!p.isSupervisor) {
          throw StateError('Supervisor approval is required.');
        }
        final cases = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND record_uid=? AND source_kind='CASH_SESSION' AND action_code='CLOSE_COUNT' "
              "AND state='REQUESTED' AND record_version=? AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, countUid, expectedVersion],
        );
        final isOwnerOverride =
            allowOwnerOverride && p.actorRoleCode.toUpperCase() == 'OWNER';
        if (cases.length != 1 ||
            (!isOwnerOverride &&
                cases.single['requested_by'] == '${p.actorUserId}')) {
          throw StateError(
            'A different authorized reviewer must decide this sealed count.',
          );
        }
        final request = cases.single;
        final rows = await txn.query(
          'fin_cash_sessions',
          where:
              "branch_id=? AND cash_session_uid=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, request['source_uid']],
        );
        if (rows.length != 1) {
          throw StateError('The drawer is unavailable or closed.');
        }
        final evidence = jsonDecode(request['reason'] as String) as Map;
        if (await expectedBalance(txn, p.branchId, rows.single) !=
            evidence['expected_paise']) {
          throw StateError(
            'Drawer sources changed after count. A reviewed recount is required.',
          );
        }
        final decidedBy =
            isOwnerOverride && request['requested_by'] == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': 'APPROVED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'record_version': expectedVersion + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, countUid],
        );
        await txn.update(
          'fin_cash_sessions',
          {
            'status': 'CLOSED',
            'closing_paise': request['amount_paise'],
            'closed_by_user_id': p.actorUserId,
            'closed_at_ms': now,
            'last_updated': now,
            'row_version':
                ModuleFoundation.number(rows.single['row_version']) + 1,
            'sync_status': 'SYNCED',
          },
          where: 'branch_id=? AND cash_session_uid=?',
          whereArgs: [p.branchId, request['source_uid']],
        );
      },
    );
  }

  Future<void> postCashEntry({
    required String direction,
    required String entryKind,
    required int amountPaise,
    required String notes,
    String? requestUid,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final note = ModuleFoundation.requiredNote(notes);
    final dir = direction.trim().toUpperCase();
    final kind = entryKind.trim().toUpperCase();
    if (!{'IN', 'OUT'}.contains(dir) ||
        !{'CASH_IN', 'CASH_OUT'}.contains(kind) ||
        (kind == 'CASH_IN') != (dir == 'IN')) {
      throw const FormatException(
        'Use the source-owned payout or reviewed custody-transfer workflow.',
      );
    }
    await _insertDrawerEntry(
      canonicalKey: CashFunctionKeys.manualCashIn,
      sourceKind: 'MANUAL',
      direction: dir,
      tag: kind,
      amountPaise: amountPaise,
      note: note,
      requireSupervisorForOut: true,
      requestUid: requestUid,
    );
  }

  /// Records source-linked operational cash inflows & payouts strictly gated by
  /// their exact canonical `cash.payments.*` key.
  Future<void> postOperationalCash({
    required String category,
    required int amountPaise,
    required String notes,
    String reference = '',
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final note = ModuleFoundation.requiredNote(notes);
    final cat = category.trim().toUpperCase();
    final (String key, String dir, String sourceKind) = switch (cat) {
      'PETTY_CASH' => (
        CashFunctionKeys.pettyCashPayout,
        'OUT',
        'PETTY_CASH',
      ),
      'SALE_COLLECTION' => (
        CashFunctionKeys.recordSaleCollection,
        'IN',
        'SALE_COLLECTION',
      ),
      'SUPPLIER_PAYMENT' => (
        CashFunctionKeys.makeSupplierPayment,
        'OUT',
        'SUPPLIER_PAYMENT',
      ),
      'EXPENSE_PAYMENT' => (
        CashFunctionKeys.recordExpenseCashPayment,
        'OUT',
        'EXPENSE_PAYMENT',
      ),
      'SALARY_PAYMENT' => (
        CashFunctionKeys.recordSalaryCashPayment,
        'OUT',
        'SALARY_PAYMENT',
      ),
      'REFUND_PAYOUT' => (
        CashFunctionKeys.recordRefundCashPayout,
        'OUT',
        'REFUND_PAYOUT',
      ),
      'CUSTOMER_ADVANCE' => (
        CashFunctionKeys.recordCustomerAdvance,
        'IN',
        'CUSTOMER_ADVANCE',
      ),
      _ => throw const FormatException('Unsupported cash payment category.'),
    };
    final fullNote = reference.trim().isEmpty
        ? note
        : '$note (Ref: ${reference.trim()})';
    await _insertDrawerEntry(
      canonicalKey: key,
      sourceKind: sourceKind,
      direction: dir,
      tag: cat,
      amountPaise: amountPaise,
      note: fullNote,
      requireSupervisorForOut: cat == 'SALARY_PAYMENT' || cat == 'SUPPLIER_PAYMENT',
    );
  }

  Future<void> _insertDrawerEntry({
    required String canonicalKey,
    required String sourceKind,
    required String direction,
    required String tag,
    required int amountPaise,
    required String note,
    required bool requireSupervisorForOut,
    String? requestUid,
  }) async {
    final uid =
        requestUid ?? await foundation.newUid(await database.open(), 'ce');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: canonicalKey,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'CASH_$tag',
      commandBody: {
        'action': 'drawer_cash',
        'fields': {
          'entry_uid': uid,
          'source_kind': sourceKind,
          'direction': direction,
          'amount_paise': amountPaise,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        final sessions = await txn.query(
          'fin_cash_sessions',
          where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId],
        );
        if (sessions.length != 1 ||
            sessions.single['opened_by_user_id'] != p.actorUserId) {
          throw StateError(
            'An unambiguous open drawer and its custodian are required.',
          );
        }
        if (direction == 'OUT' && requireSupervisorForOut && !p.isSupervisor) {
          throw StateError('A supervisor must authorize this cash removal.');
        }
        final session = sessions.single;
        if ((await txn.query(
          'ops_work_items',
          columns: ['record_uid'],
          where:
              "branch_id=? AND source_kind='CASH_SESSION' AND source_uid=? "
              "AND action_code='CLOSE_COUNT' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, session['cash_session_uid']],
          limit: 1,
        )).isNotEmpty) {
          throw StateError('This drawer is frozen at its sealed count.');
        }
        if (direction == 'OUT' &&
            amountPaise > await expectedBalance(txn, p.branchId, session)) {
          throw StateError('Manual payout exceeds available physical cash.');
        }
        await txn.insert('fin_cash_entries', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'session_uid': session['cash_session_uid'],
          'source_kind': sourceKind,
          'source_uid': uid,
          'leg_no': 1,
          'direction': direction,
          'amount_paise': amountPaise,
          'actor_uid': '${p.actorUserId}',
          'event_ms': now,
          'note': '[$tag] $note',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Requests a Shift Handover (`cash.shifts.open`).
  Future<void> requestShiftHandover({
    required String receiverName,
    required int handedOverPaise,
    required String note,
  }) async {
    ModuleFoundation.positiveAmount(handedOverPaise, allowZero: true);
    final cleanReceiver = ModuleFoundation.requiredNote(
      receiverName,
      label: 'Receiver cashier name',
      max: 80,
    );
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Handover note');
    final uid = await foundation.newUid(await database.open(), 'shd');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.shiftsOpen,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'REQUEST_SHIFT_HANDOVER',
      commandBody: {
        'action': 'request_handover',
        'fields': {
          'record_uid': uid,
          'receiver': cleanReceiver,
          'amount_paise': handedOverPaise,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        final open = await txn.query(
          'fin_cash_sessions',
          where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId],
          limit: 1,
        );
        if (open.length != 1) {
          throw StateError('Open a register shift before requesting handover.');
        }
        final no = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'SHD',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SHIFT_HANDOVER',
          'source_uid': '${open.single['cash_session_uid']}',
          'counterparty_ref': cleanReceiver,
          'state': 'PENDING',
          'document_no': no,
          'request_key': 'handover:$uid',
          'occurred_at_ms': now,
          'charge_paise': handedOverPaise,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Accepts a pending Shift Handover (`cash.shifts.handover_receiver_acceptance`).
  Future<void> acceptShiftHandover({
    required String handoverUid,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Acceptance note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.handoverReceiverAcceptance,
      domain: 'cash_register',
      aggregateUid: handoverUid,
      auditAction: 'ACCEPT_SHIFT_HANDOVER',
      commandBody: {
        'action': 'accept_handover',
        'fields': {'record_uid': handoverUid, 'note': cleanNote},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SHIFT_HANDOVER' AND state='PENDING' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, handoverUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending shift handover not found.');
        }
        await txn.update(
          'ops_document_steps',
          {
            'state': 'ACCEPTED',
            'completed_at_ms': now,
            'note': '${rows.single['note'] ?? ''} | Accepted: $cleanNote',
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, handoverUid],
        );
      },
    );
  }

  /// Emergency custodian reassignment (`cash.shifts.emergency_reassignment`).
  Future<void> emergencyReassignShift({
    required String newCustodianName,
    required String reason,
  }) async {
    final cleanName = ModuleFoundation.requiredNote(
      newCustodianName,
      label: 'New custodian name',
      max: 80,
    );
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Emergency reason',
    );
    final uid = await foundation.newUid(await database.open(), 'emrg');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.emergencyReassignment,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'EMERGENCY_SHIFT_REASSIGN',
      commandBody: {
        'action': 'emergency_reassign',
        'fields': {
          'record_uid': uid,
          'new_custodian': cleanName,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required for emergency reassignment.');
        }
        final open = await txn.query(
          'fin_cash_sessions',
          where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId],
          limit: 1,
        );
        if (open.length != 1) {
          throw StateError('No open shift to reassign.');
        }
        final no = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'EMG',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'EMERGENCY_REASSIGN',
          'source_uid': '${open.single['cash_session_uid']}',
          'counterparty_ref': cleanName,
          'state': 'REASSIGNED',
          'document_no': no,
          'request_key': 'emergency:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'note': cleanReason,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Requests a cash transfer:
  /// - `CASH_TRANSFER` (Drawer → Manager / Safe: `drawerToManager`)
  /// - `BANK_DEPOSIT` (Bank deposit request: `bankDepositRequest`)
  /// - `INTERBRANCH_CASH` (Inter-branch handoff: `interbranchCashHandoff`)
  Future<void> requestTransfer({
    required String kind,
    required int amountPaise,
    required String destination,
    required String note,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final cleanDest = ModuleFoundation.requiredNote(
      destination,
      label: 'Destination / Bank / Branch',
      max: 80,
    );
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Transfer note');
    final upper = kind.trim().toUpperCase();
    final (String key, String prefix) = switch (upper) {
      'CASH_TRANSFER' => (CashFunctionKeys.drawerToManager, 'TRF'),
      'BANK_DEPOSIT' => (CashFunctionKeys.bankDepositRequest, 'DEP'),
      'INTERBRANCH_CASH' => (CashFunctionKeys.interbranchCashHandoff, 'IBT'),
      _ => throw const FormatException('Unsupported transfer kind.'),
    };
    final uid = await foundation.newUid(await database.open(), 'trf');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: key,
      domain: 'cash_register',
      aggregateUid: uid,
      auditAction: 'REQUEST_$upper',
      commandBody: {
        'action': 'request_transfer',
        'fields': {
          'record_uid': uid,
          'step_kind': upper,
          'amount_paise': amountPaise,
          'destination': cleanDest,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        final open = await txn.query(
          'fin_cash_sessions',
          where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId],
          limit: 1,
        );
        if (open.length != 1) {
          throw StateError('Open a cash register before requesting transfer.');
        }
        if ((await txn.query(
          'ops_work_items',
          columns: ['record_uid'],
          where:
              "branch_id=? AND source_kind='CASH_SESSION' AND source_uid=? "
              "AND action_code='CLOSE_COUNT' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, open.single['cash_session_uid']],
          limit: 1,
        )).isNotEmpty) {
          throw StateError('This drawer is frozen at its sealed count.');
        }
        final bal = await expectedBalance(txn, p.branchId, open.single);
        if (amountPaise > bal) {
          throw StateError(
            'Transfer exceeds available drawer cash (${ModuleFoundation.rupees(bal)}).',
          );
        }
        final docNo = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: prefix,
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': upper,
          'source_uid': '${open.single['cash_session_uid']}',
          'counterparty_ref': cleanDest,
          'state': 'REQUESTED',
          'document_no': docNo,
          'request_key': 'transfer:$uid',
          'occurred_at_ms': now,
          'charge_paise': amountPaise,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Approves a requested transfer (`cash.transfers.transfer_approval`) and
  /// deducts the approved cash amount from the open drawer once.
  Future<void> approveTransfer({
    required String transferUid,
    required String reason,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(reason, label: 'Approval note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.transferApproval,
      domain: 'cash_register',
      aggregateUid: transferUid,
      auditAction: 'APPROVE_CASH_TRANSFER',
      commandBody: {
        'action': 'approve_transfer',
        'fields': {'record_uid': transferUid, 'reason': cleanReason},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor transfer approval required.');
        }
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind IN ('CASH_TRANSFER','BANK_DEPOSIT','INTERBRANCH_CASH') "
              "AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, transferUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending cash transfer not found.');
        }
        final trf = rows.single;
        final amount = ModuleFoundation.number(trf['charge_paise']);
        final open = await txn.query(
          'fin_cash_sessions',
          where:
              "branch_id=? AND cash_session_uid=? AND status='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, trf['source_uid']],
        );
        if (open.length != 1) {
          throw StateError('Source register shift must be OPEN to approve transfer.');
        }
        if ((await txn.query(
          'ops_work_items',
          columns: ['record_uid'],
          where:
              "branch_id=? AND source_kind='CASH_SESSION' AND source_uid=? "
              "AND action_code='CLOSE_COUNT' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, open.single['cash_session_uid']],
          limit: 1,
        )).isNotEmpty) {
          throw StateError('This drawer is frozen at its sealed count.');
        }
        final bal = await expectedBalance(txn, p.branchId, open.single);
        if (amount > bal) {
          throw StateError('Insufficient drawer cash for transfer approval.');
        }
        await txn.update(
          'ops_document_steps',
          {
            'state': 'APPROVED',
            'completed_at_ms': now,
            'note': '${trf['note'] ?? ''} | Approved: $cleanReason',
            'record_version': ModuleFoundation.number(trf['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, transferUid],
        );
        await txn.insert('fin_cash_entries', {
          'branch_id': p.branchId,
          'record_uid': 'trf-out-$transferUid',
          'session_uid': '${open.single['cash_session_uid']}',
          'source_kind': '${trf['step_kind']}',
          'source_uid': transferUid,
          'leg_no': 1,
          'direction': 'OUT',
          'amount_paise': amount,
          'actor_uid': '${p.actorUserId}',
          'event_ms': now,
          'note': '[${trf['document_no']}] To ${trf['counterparty_ref']} · $cleanReason',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Verifies bank deposit settlement with bank slip / UTR reference
  /// (`cash.transfers.bank_settlement_verification`).
  Future<void> verifyBankSettlement({
    required String depositUid,
    required String bankReference,
    required String note,
  }) async {
    final ref = ModuleFoundation.requiredNote(
      bankReference,
      label: 'Bank slip / UTR reference',
      max: 80,
    );
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Verification note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: CashFunctionKeys.bankSettlementVerification,
      domain: 'cash_register',
      aggregateUid: depositUid,
      auditAction: 'VERIFY_BANK_SETTLEMENT',
      commandBody: {
        'action': 'verify_bank_settlement',
        'fields': {
          'record_uid': depositUid,
          'bank_reference': ref,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='BANK_DEPOSIT' AND state='APPROVED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, depositUid],
        );
        if (rows.length != 1) {
          throw StateError('Approved bank deposit required for settlement verification.');
        }
        await txn.update(
          'ops_document_steps',
          {
            'state': 'VERIFIED',
            'note': '${rows.single['note'] ?? ''} | Bank Slip $ref: $cleanNote',
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, depositUid],
        );
      },
    );
  }

  /// Exports the Daily Cash Book as CSV (`cash.audit.report_handoff`).
  Future<String> exportDailyCashBookCsv() async {
    await foundation.authorize(CashFunctionKeys.reportHandoff);
    final snap = await load();
    String esc(Object? v) {
      final s = '${v ?? ''}'.replaceAll('"', '""');
      return s.contains(',') || s.contains('"') || s.contains('\n')
          ? '"$s"'
          : s;
    }

    final buf = StringBuffer(
      'Timestamp,SourceKind,Direction,AmountINR,Actor,Note\n',
    );
    for (final e in snap.entries) {
      buf.writeln(
        [
          esc(ModuleFoundation.formatDate(ModuleFoundation.number(e['event_ms']))),
          esc(e['source_kind']),
          esc(e['direction']),
          (ModuleFoundation.number(e['amount_paise']) / 100).toStringAsFixed(2),
          esc(e['actor_uid']),
          esc(e['note']),
        ].join(','),
      );
    }
    for (final py in snap.payments) {
      buf.writeln(
        [
          esc(
            ModuleFoundation.formatDate(
              ModuleFoundation.number(py['occurred_at_ms']),
            ),
          ),
          'CASH_PAYMENT',
          esc(py['direction']),
          (ModuleFoundation.number(py['amount_paise']) / 100).toStringAsFixed(2),
          'POS',
          esc(py['reference_code'] ?? py['payment_uid']),
        ].join(','),
      );
    }
    return buf.toString();
  }
}
