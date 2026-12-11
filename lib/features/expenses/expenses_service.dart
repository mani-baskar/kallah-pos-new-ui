import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 25 canonical `expenses.*` function keys matching Hosting SQL catalog.
abstract final class ExpensesFunctionKeys {
  static const sourceCostLink = 'expenses.expense_entry.source_cost_link';
  static const overviewOpen = 'expenses.overview.open';
  static const branchExpenseSummary =
      'expenses.overview.branch_expense_summary';
  static const dailyMonthlyTotals = 'expenses.overview.daily_monthly_totals';
  static const pendingApprovals = 'expenses.overview.pending_approvals';
  static const categoryPreview = 'expenses.overview.category_preview';
  static const createExpense = 'expenses.expense_entry.create_expense';
  static const ownershipClassification =
      'expenses.expense_entry.ownership_classification';
  static const attachReceipt = 'expenses.expense_entry.attach_receipt';
  static const recognizeCost = 'expenses.expense_entry.recognize_cost';
  static const bulkImportExpenses =
      'expenses.expense_entry.bulk_import_expenses';
  static const createSchedule = 'expenses.recurring_expenses.create_schedule';
  static const generateCycleDraft =
      'expenses.recurring_expenses.generate_cycle_draft';
  static const dueCalendar = 'expenses.recurring_expenses.due_calendar';
  static const registerBill = 'expenses.bills_due_tracking.register_bill';
  static const outstandingStatus =
      'expenses.bills_due_tracking.outstanding_status';
  static const paymentRequest = 'expenses.bills_due_tracking.payment_request';
  static const submitClaim = 'expenses.staff_reimbursements.submit_claim';
  static const recognizeClaimCost =
      'expenses.staff_reimbursements.recognize_claim_cost';
  static const approveExpense = 'expenses.approvals_controls.approve_expense';
  static const auditHistory = 'expenses.approvals_controls.audit_history';
  static const createCategoryBudget =
      'expenses.budget_reports.create_category_budget';
  static const actualVsBudget = 'expenses.budget_reports.actual_vs_budget';
  static const reportsHandoff = 'expenses.budget_reports.reports_handoff';
  static const operatingScope = 'expenses.budget_reports.operating_scope';

  static const all = <String>[
    sourceCostLink,
    overviewOpen,
    branchExpenseSummary,
    dailyMonthlyTotals,
    pendingApprovals,
    categoryPreview,
    createExpense,
    ownershipClassification,
    attachReceipt,
    recognizeCost,
    bulkImportExpenses,
    createSchedule,
    generateCycleDraft,
    dueCalendar,
    registerBill,
    outstandingStatus,
    paymentRequest,
    submitClaim,
    recognizeClaimCost,
    approveExpense,
    auditHistory,
    createCategoryBudget,
    actualVsBudget,
    reportsHandoff,
    operatingScope,
  ];
}

class ExpensesSnapshot {
  const ExpensesSnapshot({
    required this.policy,
    required this.expenses,
    required this.budgets,
    required this.schedules,
    required this.totalPaise,
    required this.approvals,
    this.todayPaise = 0,
    this.monthPaise = 0,
    this.categoryTotals = const {},
    this.bills = const [],
    this.claims = const [],
    this.auditLog = const [],
    this.staff = const [],
    this.scheduleMetaByUid = const {},
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> expenses;
  final List<Map<String, Object?>> budgets;
  final List<Map<String, Object?>> schedules;
  final int totalPaise;
  final List<Map<String, Object?>> approvals;
  final int todayPaise;
  final int monthPaise;
  final Map<String, int> categoryTotals;
  final List<Map<String, Object?>> bills;
  final List<Map<String, Object?>> claims;
  final List<Map<String, Object?>> auditLog;
  final List<Map<String, Object?>> staff;
  final Map<String, Map<String, Object?>> scheduleMetaByUid;

  int get outstandingBillsPaise => bills
      .where((b) => '${b['state']}' != 'PAID')
      .fold<int>(0, (s, b) => s + ModuleFoundation.number(b['charge_paise']));

  int get pendingClaimsCount =>
      claims.where((c) => '${c['state']}' == 'SUBMITTED').length;

  int get totalPendingCount => approvals.length + pendingClaimsCount;
}

class ExpensesService {
  ExpensesService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'expenses',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  static const excludedNonOperatingCategories = <String>{
    'STOCK',
    'STOCK PURCHASE',
    'STOCK_PURCHASE',
    'PAYROLL',
    'SALARY',
    'STAFF SALARY & WAGES',
    'REFUND',
    'OWNER DRAWING',
    'OWNER_DRAWING',
    'LOAN PRINCIPAL',
    'LOAN_PRINCIPAL',
    'ASSET ACQUISITION',
    'ASSET_ACQUISITION',
    'TRANSFER',
  };

  static const suggestedOperatingCategories = <String>[
    'Rent',
    'Electricity',
    'Water & Gas',
    'Internet & Phone',
    'Packaging & Supplies',
    'Shop Maintenance',
    'Cleaning & Hygiene',
    'Delivery & Fuel',
    'Marketing & Ads',
    'Office Stationery',
  ];

  Future<ExpensesSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final expenses =
        p.canAny([
          ExpensesFunctionKeys.createExpense,
          ExpensesFunctionKeys.recognizeCost,
          ExpensesFunctionKeys.sourceCostLink,
          ExpensesFunctionKeys.ownershipClassification,
        ])
        ? await txn.rawQuery(
            'SELECT e.*,w.state AS approval_state,w.requested_by AS requested_by, '
            'w.decided_by AS decided_by, w.reason AS approval_reason '
            'FROM fin_expenses e LEFT JOIN ops_work_items w ON w.branch_id=e.branch_id '
            "AND w.source_kind='EXPENSE' AND w.source_uid=e.expense_uid "
            "AND w.action_code='RECOGNIZE_COST' AND w.deleted_at_ms IS NULL "
            'WHERE e.branch_id=? AND e.deleted_at_ms IS NULL '
            'ORDER BY e.occurred_at_ms DESC,e.expense_uid LIMIT 200',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final actualExpression = p.can(ExpensesFunctionKeys.actualVsBudget)
        ? "(SELECT COALESCE(SUM(e.amount_paise),0) FROM fin_expenses e "
              "WHERE e.branch_id=b.branch_id AND UPPER(TRIM(e.category_name))=b.category_code "
              "AND e.status='POSTED' AND e.deleted_at_ms IS NULL "
              "AND e.occurred_at_ms>=b.start_ms AND e.occurred_at_ms<b.end_ms)"
        : 'NULL';

    final budgets =
        p.canAny([
          ExpensesFunctionKeys.createCategoryBudget,
          ExpensesFunctionKeys.actualVsBudget,
        ])
        ? await txn.rawQuery(
            'SELECT b.*,$actualExpression AS actual_paise '
            'FROM fin_budgets b WHERE b.branch_id=? AND b.deleted_at_ms IS NULL '
            'ORDER BY b.start_ms DESC,b.category_code',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final schedules =
        p.canAny([
          ExpensesFunctionKeys.createSchedule,
          ExpensesFunctionKeys.dueCalendar,
          ExpensesFunctionKeys.generateCycleDraft,
        ])
        ? await txn.query(
            'ops_schedules',
            where:
                "branch_id=? AND source_kind='EXPENSE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'next_due_ms ASC',
          )
        : <Map<String, Object?>>[];

    final scheduleMetaRows = schedules.isNotEmpty
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='EXPENSE_SCHEDULE_META' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
          )
        : <Map<String, Object?>>[];
    final scheduleMetaByUid = <String, Map<String, Object?>>{
      for (final m in scheduleMetaRows) '${m['source_uid']}': m,
    };

    final bills =
        p.canAny([
          ExpensesFunctionKeys.registerBill,
          ExpensesFunctionKeys.outstandingStatus,
          ExpensesFunctionKeys.paymentRequest,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='EXPENSE_BILL' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'due_at_ms ASC, occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final claims =
        p.canAny([
          ExpensesFunctionKeys.submitClaim,
          ExpensesFunctionKeys.recognizeClaimCost,
          ExpensesFunctionKeys.pendingApprovals,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='STAFF_REIMBURSEMENT' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final total = p.can(ExpensesFunctionKeys.branchExpenseSummary)
        ? ModuleFoundation.number(
            (await txn.rawQuery(
              "SELECT COALESCE(SUM(amount_paise),0) AS n FROM fin_expenses "
              "WHERE branch_id=? AND status='POSTED' AND deleted_at_ms IS NULL",
              [p.branchId],
            )).single['n'],
          )
        : 0;

    // Daily & monthly recognized totals + category preview breakdown
    var todayPaise = 0;
    var monthPaise = 0;
    final catTotals = <String, int>{};
    if (p.canAny([
      ExpensesFunctionKeys.dailyMonthlyTotals,
      ExpensesFunctionKeys.categoryPreview,
    ])) {
      final now = DateTime.now();
      final dayStart = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
      final monthStart = DateTime(now.year, now.month).millisecondsSinceEpoch;
      final postedRows = await txn.query(
        'fin_expenses',
        columns: ['category_name', 'amount_paise', 'occurred_at_ms'],
        where: "branch_id=? AND status='POSTED' AND deleted_at_ms IS NULL",
        whereArgs: [p.branchId],
      );
      for (final r in postedRows) {
        final amt = ModuleFoundation.number(r['amount_paise']);
        final ts = ModuleFoundation.number(r['occurred_at_ms']);
        if (ts >= dayStart) todayPaise += amt;
        if (ts >= monthStart) monthPaise += amt;
        final cat = '${r['category_name'] ?? 'Other'}'.trim();
        catTotals[cat] = (catTotals[cat] ?? 0) + amt;
      }
    }

    final approvals =
        p.canAny([
          ExpensesFunctionKeys.approveExpense,
          ExpensesFunctionKeys.pendingApprovals,
        ])
        ? await txn.rawQuery(
            'SELECT w.*,e.expense_no,e.category_name,e.description FROM ops_work_items w '
            'JOIN fin_expenses e ON e.branch_id=w.branch_id AND e.expense_uid=w.source_uid '
            "WHERE w.branch_id=? AND w.source_kind='EXPENSE' AND w.action_code='RECOGNIZE_COST' "
            "AND w.state='REQUESTED' AND e.status='DRAFT' "
            'AND w.deleted_at_ms IS NULL AND e.deleted_at_ms IS NULL ORDER BY w.modified_at_ms,w.record_uid',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final auditLog = p.can(ExpensesFunctionKeys.auditHistory)
        ? await txn.rawQuery(
            'SELECT w.*,e.expense_no,e.category_name,e.status AS expense_status '
            'FROM ops_work_items w JOIN fin_expenses e ON e.branch_id=w.branch_id AND e.expense_uid=w.source_uid '
            "WHERE w.branch_id=? AND w.source_kind='EXPENSE' AND w.state<>'REQUESTED' "
            'AND w.deleted_at_ms IS NULL AND e.deleted_at_ms IS NULL '
            'ORDER BY w.modified_at_ms DESC LIMIT 100',
            [p.branchId],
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

    return ExpensesSnapshot(
      policy: p,
      expenses: expenses,
      budgets: budgets,
      schedules: schedules,
      totalPaise: total,
      approvals: approvals,
      todayPaise: todayPaise,
      monthPaise: monthPaise,
      categoryTotals: catTotals,
      bills: bills,
      claims: claims,
      auditLog: auditLog,
      staff: staff,
      scheduleMetaByUid: scheduleMetaByUid,
    );
  });

  static void validateOperating(String category, String sourceKind) {
    final code = category.trim().toUpperCase();
    if (code.isEmpty || code.length > 100) {
      throw const FormatException('Category must contain 1–100 characters.');
    }
    if (sourceKind != 'OPERATING' ||
        excludedNonOperatingCategories.contains(code)) {
      throw const FormatException(
        'Use the owning Purchase, Employees, Returns, Assets or Cash module for this cost.',
      );
    }
  }

  /// Capture an unposted source and approval request. Cash owns settlement.
  Future<String> saveExpense({
    required String categoryName,
    required int amountPaise,
    String? description,
    String method = 'CASH',
    String sourceKind = 'OPERATING',
    String? expenseUid,
  }) async {
    validateOperating(categoryName, sourceKind);
    if (amountPaise <= 0 || amountPaise > 9007199254740991) {
      throw const FormatException(
        'Enter a positive amount within the supported range.',
      );
    }
    final route = method.trim().toUpperCase();
    if (!{'CASH', 'UPI', 'BANK'}.contains(route)) {
      throw const FormatException(
        'Select an available intended payment route.',
      );
    }
    final note = (description ?? '').trim();
    if (note.length > 2000) throw const FormatException('Notes are too long.');
    final db = await database.open();
    final uid = expenseUid ?? await foundation.newUid(db, 'exp');
    if (uid.isEmpty || uid.length > 128) {
      throw const FormatException('Invalid expense UID.');
    }
    final policy = await foundation.loadPolicy();
    final no = await foundation.nextCode(
      db,
      table: 'fin_expenses',
      column: 'expense_no',
      prefix: 'EXP',
      branchId: policy.branchId,
    );
    final request = await foundation.newUid(db, 'wrk');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final row = <String, Object?>{
      'expense_uid': uid,
      'expense_no': no,
      'category_name': categoryName.trim(),
      'description': note,
      'amount_paise': amountPaise,
      'status': 'DRAFT',
      'occurred_at_ms': now,
      'last_updated': now,
      'sync_status': 'SYNCED',
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.createExpense,
      domain: 'expense_entry',
      aggregateUid: uid,
      auditAction: 'CREATE_EXPENSE_DRAFT',
      commandBody: {
        'action': 'create_draft',
        'fields': {
          'table': 'fin_expenses',
          'uid_col': 'expense_uid',
          'uid_val': uid,
          'row': row,
          'approval_request': {
            'record_uid': request,
            'source_kind': 'EXPENSE',
            'source_uid': uid,
            'action_code': 'RECOGNIZE_COST',
            'state': 'REQUESTED',
            'requested_by': '${policy.actorUserId}',
            'amount_paise': amountPaise,
            'request_key': 'expense-recognition:$uid',
            'payment_route_intent': route,
          },
        },
      },
      writeLocal: (txn, p) async {
        if (p.branchId != policy.branchId ||
            p.actorUserId != policy.actorUserId) {
          throw StateError('Branch or actor changed. Reopen the draft.');
        }
        await txn.insert('fin_expenses', {'branch_id': p.branchId, ...row});
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': request,
          'source_kind': 'EXPENSE',
          'source_uid': uid,
          'action_code': 'RECOGNIZE_COST',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': amountPaise,
          'request_key': 'expense-recognition:$uid',
          'reason': 'OPERATING; intended route $route',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Bulk import operating expense drafts from CSV lines (`Category,Amount,Method,Notes`)
  /// gated by `expenses.expense_entry.bulk_import_expenses`.
  Future<int> bulkImportExpensesCsv(String csvText) async {
    await foundation.authorize(ExpensesFunctionKeys.bulkImportExpenses);
    final lines = csvText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      throw const FormatException(
        'Enter at least one line: Category,Amount,Method,Notes',
      );
    }
    final parsed = <({String cat, int paise, String method, String note})>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (i == 0 && line.toLowerCase().startsWith('category,')) continue;
      final parts = line.split(',').map((s) => s.trim()).toList();
      if (parts.length < 2) {
        throw FormatException('Line ${i + 1}: expected Category,Amount[,Method,Notes]');
      }
      final cat = parts[0];
      validateOperating(cat, 'OPERATING');
      final paise = ModuleFoundation.parsePaise(parts[1]);
      ModuleFoundation.positiveAmount(paise);
      final method = parts.length >= 3 && parts[2].isNotEmpty
          ? parts[2].toUpperCase()
          : 'CASH';
      if (!{'CASH', 'UPI', 'BANK'}.contains(method)) {
        throw FormatException('Line ${i + 1}: method must be CASH, UPI, or BANK.');
      }
      final note = parts.length >= 4 ? parts.sublist(3).join(', ') : 'Bulk CSV import';
      parsed.add((cat: cat, paise: paise, method: method, note: note));
    }
    if (parsed.isEmpty) {
      throw const FormatException('No valid expense rows found in CSV.');
    }
    var count = 0;
    for (final row in parsed) {
      await saveExpense(
        categoryName: row.cat,
        amountPaise: row.paise,
        method: row.method,
        description: '[BULK] ${row.note}',
      );
      count++;
    }
    return count;
  }

  /// Reviews a pending expense draft (`expenses.approvals_controls.approve_expense`).
  /// Default (`allowOwnerOverride: false`) strictly requires an independent reviewer.
  /// On single-owner shops, explicit `allowOwnerOverride: true` by `OWNER` records
  /// an audited `<uid>:owner_override` decision.
  Future<void> reviewExpense({
    required String requestUid,
    required int expectedVersion,
    required bool approve,
    required String reason,
    bool allowOwnerOverride = false,
  }) async {
    if (reason.trim().isEmpty || reason.trim().length > 1000) {
      throw const FormatException(
        'A review reason is required (up to 1000 characters).',
      );
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.approveExpense,
      domain: 'expense_entry',
      aggregateUid: requestUid,
      auditAction: approve ? 'APPROVE_EXPENSE' : 'REJECT_EXPENSE',
      commandBody: {
        'action': 'review',
        'fields': {
          'request_uid': requestUid,
          'expected_version': expectedVersion,
          'decision': approve ? 'APPROVED' : 'REJECTED',
          'reason': reason.trim(),
          'owner_override': allowOwnerOverride,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('A supervisor must review the expense.');
        }
        final rows = await txn.rawQuery(
          'SELECT w.*,e.amount_paise AS source_amount,e.status AS source_status '
          'FROM ops_work_items w JOIN fin_expenses e '
          'ON e.branch_id=w.branch_id AND e.expense_uid=w.source_uid '
          "WHERE w.branch_id=? AND w.record_uid=? AND w.source_kind='EXPENSE' "
          "AND w.action_code='RECOGNIZE_COST' AND w.deleted_at_ms IS NULL AND e.deleted_at_ms IS NULL",
          [p.branchId, requestUid],
        );
        if (rows.length != 1 ||
            rows.single['state'] != 'REQUESTED' ||
            rows.single['source_status'] != 'DRAFT' ||
            ModuleFoundation.number(rows.single['record_version']) !=
                expectedVersion ||
            rows.single['source_amount'] != rows.single['amount_paise']) {
          throw StateError(
            'Expense request changed. Refresh the review queue.',
          );
        }
        final isSelf = rows.single['requested_by'] == '${p.actorUserId}';
        final isOwnerOverride =
            allowOwnerOverride && p.actorRoleCode.toUpperCase() == 'OWNER';
        if (isSelf && !isOwnerOverride) {
          throw StateError(
            'Another authorized reviewer must approve or reject this expense.',
          );
        }
        final decidedBy = isSelf && isOwnerOverride
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        final changed = await txn.update(
          'ops_work_items',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': reason.trim(),
            'record_version': expectedVersion + 1,
            'modified_at_ms': now,
          },
          where:
              'branch_id=? AND record_uid=? AND record_version=? AND state=?',
          whereArgs: [p.branchId, requestUid, expectedVersion, 'REQUESTED'],
        );
        if (changed != 1) throw StateError('Expense review conflict.');
      },
    );
  }

  Future<void> recognizeExpense(String expenseUid) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.recognizeCost,
      domain: 'expense_entry',
      aggregateUid: expenseUid,
      auditAction: 'RECOGNIZE_OPERATING_COST',
      commandBody: {
        'action': 'recognize',
        'fields': {'expense_uid': expenseUid},
      },
      writeLocal: (txn, p) async {
        if (controller != null) {
          final pending = await txn.query(
            'syn_queue',
            columns: ['event_uid'],
            where:
                "table_name='fin_expenses' AND record_uid=? AND direction='PUSH' AND status<>'SYNCED'",
            whereArgs: [expenseUid],
            limit: 1,
          );
          if (pending.isNotEmpty) {
            throw StateError(
              'Reconcile the earlier legacy expense operation before command recognition.',
            );
          }
        }
        final sources = await txn.query(
          'fin_expenses',
          where:
              'branch_id=? AND expense_uid=? AND status=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, expenseUid, 'DRAFT'],
        );
        if (sources.length != 1) {
          throw StateError('Expense is unavailable or already recognized.');
        }
        final source = sources.single;
        validateOperating('${source['category_name']}', 'OPERATING');
        final reviews = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND source_kind='EXPENSE' AND source_uid=? "
              "AND action_code='RECOGNIZE_COST' AND state='APPROVED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, expenseUid],
        );
        if (reviews.length != 1 ||
            reviews.single['decided_by'] == null ||
            reviews.single['decided_by'] == reviews.single['requested_by'] ||
            reviews.single['amount_paise'] != source['amount_paise']) {
          throw StateError(
            'An independent approval for this exact amount is required.',
          );
        }
        final changed = await txn.update(
          'fin_expenses',
          {
            'status': 'POSTED',
            'sync_status': 'SYNCED',
            'last_updated': now,
            'row_version': ModuleFoundation.number(source['row_version']) + 1,
          },
          where: 'branch_id=? AND expense_uid=? AND status=?',
          whereArgs: [p.branchId, expenseUid, 'DRAFT'],
        );
        if (changed != 1) throw StateError('Expense recognition conflict.');
      },
    );
  }

  /// Creates a recurring operating expense schedule (`expenses.recurring_expenses.create_schedule`).
  Future<String> createRecurringSchedule({
    required String categoryName,
    required int amountPaise,
    required String cadence,
    required int nextDueMs,
    String method = 'BANK',
    String note = '',
  }) async {
    validateOperating(categoryName, 'OPERATING');
    ModuleFoundation.positiveAmount(amountPaise);
    final cad = cadence.trim().toUpperCase();
    if (!{'WEEKLY', 'MONTHLY', 'QUARTERLY', 'YEARLY'}.contains(cad)) {
      throw const FormatException('Select WEEKLY, MONTHLY, QUARTERLY, or YEARLY.');
    }
    final route = method.trim().toUpperCase();
    if (!{'CASH', 'UPI', 'BANK'}.contains(route)) {
      throw const FormatException('Payment route must be CASH, UPI, or BANK.');
    }
    final db = await database.open();
    final uid = await foundation.newUid(db, 'sch');
    final metaUid = 'meta-$uid';
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.createSchedule,
      domain: 'expense_entry',
      aggregateUid: uid,
      auditAction: 'CREATE_EXPENSE_SCHEDULE',
      commandBody: {
        'action': 'create_schedule',
        'fields': {
          'schedule_uid': uid,
          'category_name': categoryName.trim(),
          'amount_paise': amountPaise,
          'cadence': cad,
          'next_due_ms': nextDueMs,
          'method': route,
        },
      },
      writeLocal: (txn, p) async {
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'REC',
          branchId: p.branchId,
        );
        await txn.insert('ops_schedules', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'EXPENSE',
          'source_uid': categoryName.trim(),
          'cadence': cad,
          'timezone_name': 'Asia/Kolkata',
          'start_ms': now,
          'next_due_ms': nextDueMs,
          'state': 'ACTIVE',
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': metaUid,
          'step_kind': 'EXPENSE_SCHEDULE_META',
          'source_uid': uid,
          'counterparty_ref': categoryName.trim(),
          'state': route,
          'document_no': code,
          'request_key': 'sched-meta:$uid',
          'occurred_at_ms': now,
          'due_at_ms': nextDueMs,
          'charge_paise': amountPaise,
          'note': note.trim().isEmpty ? '$cad recurring expense' : note.trim(),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Generates a draft expense for the current recurring cycle and advances `next_due_ms`
  /// (`expenses.recurring_expenses.generate_cycle_draft`).
  Future<String> generateCycleDraft(String scheduleUid) async {
    await foundation.authorize(ExpensesFunctionKeys.generateCycleDraft);
    final db = await database.open();
    final expUid = await foundation.newUid(db, 'exp');
    final wrkUid = await foundation.newUid(db, 'wrk');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.generateCycleDraft,
      domain: 'expense_entry',
      aggregateUid: scheduleUid,
      auditAction: 'GENERATE_RECURRING_DRAFT',
      commandBody: {
        'action': 'generate_cycle_draft',
        'fields': {'schedule_uid': scheduleUid, 'expense_uid': expUid},
      },
      writeLocal: (txn, p) async {
        final sRows = await txn.query(
          'ops_schedules',
          where:
              "branch_id=? AND record_uid=? AND source_kind='EXPENSE' AND state='ACTIVE' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, scheduleUid],
        );
        if (sRows.length != 1) {
          throw StateError('Active recurring schedule not found.');
        }
        final sched = sRows.single;
        final mRows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND step_kind='EXPENSE_SCHEDULE_META' AND source_uid=? AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, scheduleUid],
          limit: 1,
        );
        if (mRows.isEmpty) {
          throw StateError('Recurring schedule details missing.');
        }
        final meta = mRows.single;
        final cat = '${meta['counterparty_ref'] ?? sched['source_uid']}';
        final amount = ModuleFoundation.number(meta['charge_paise']);
        final route = '${meta['state'] ?? 'BANK'}';
        final dueMs = ModuleFoundation.number(sched['next_due_ms']);
        final dueDate = DateTime.fromMillisecondsSinceEpoch(dueMs);
        final cycleKey =
            '${dueDate.year}-${dueDate.month.toString().padLeft(2, '0')}-${dueDate.day.toString().padLeft(2, '0')}';
        if ('${sched['last_cycle_key'] ?? ''}' == cycleKey) {
          throw StateError('Cycle $cycleKey draft was already generated.');
        }
        final nextDate = switch ('${sched['cadence']}') {
          'WEEKLY' => dueDate.add(const Duration(days: 7)),
          'QUARTERLY' => DateTime(dueDate.year, dueDate.month + 3, dueDate.day),
          'YEARLY' => DateTime(dueDate.year + 1, dueDate.month, dueDate.day),
          _ => DateTime(dueDate.year, dueDate.month + 1, dueDate.day),
        };
        final expNo = await foundation.nextCode(
          txn,
          table: 'fin_expenses',
          column: 'expense_no',
          prefix: 'EXP',
          branchId: p.branchId,
        );
        await txn.insert('fin_expenses', {
          'branch_id': p.branchId,
          'expense_uid': expUid,
          'expense_no': expNo,
          'category_name': cat,
          'description':
              '[RECURRING ${meta['document_no'] ?? ''}] Cycle $cycleKey · ${meta['note'] ?? ''}',
          'amount_paise': amount,
          'status': 'DRAFT',
          'occurred_at_ms': now,
          'last_updated': now,
          'sync_status': 'SYNCED',
        });
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': wrkUid,
          'source_kind': 'EXPENSE',
          'source_uid': expUid,
          'action_code': 'RECOGNIZE_COST',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': amount,
          'request_key': 'expense-recognition:$expUid',
          'reason': 'OPERATING; recurring ${meta['document_no']} route $route',
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'ops_schedules',
          {
            'last_cycle_key': cycleKey,
            'next_due_ms': nextDate.millisecondsSinceEpoch,
            'record_version': ModuleFoundation.number(sched['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, scheduleUid],
        );
      },
    );
    return expUid;
  }

  /// Registers a vendor/utility operating bill for due tracking
  /// (`expenses.bills_due_tracking.register_bill`).
  Future<String> registerBill({
    required String vendorName,
    required String categoryName,
    required int amountPaise,
    required int dueAtMs,
    String billRef = '',
    String note = '',
  }) async {
    validateOperating(categoryName, 'OPERATING');
    ModuleFoundation.positiveAmount(amountPaise);
    final vendor = ModuleFoundation.requiredNote(
      vendorName,
      label: 'Vendor / Biller name',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'bil');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.registerBill,
      domain: 'expense_entry',
      aggregateUid: uid,
      auditAction: 'REGISTER_EXPENSE_BILL',
      commandBody: {
        'action': 'register_bill',
        'fields': {
          'record_uid': uid,
          'vendor': vendor,
          'category': categoryName.trim(),
          'amount_paise': amountPaise,
          'due_at_ms': dueAtMs,
        },
      },
      writeLocal: (txn, p) async {
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'BIL',
          branchId: p.branchId,
        );
        final payload = jsonEncode({
          'category': categoryName.trim(),
          'bill_ref': billRef.trim(),
          'note': note.trim(),
        });
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'EXPENSE_BILL',
          'counterparty_ref': vendor,
          'state': 'UNPAID',
          'document_no': code,
          'request_key': 'exp-bill:$uid',
          'occurred_at_ms': now,
          'due_at_ms': dueAtMs,
          'charge_paise': amountPaise,
          'note': payload,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Creates a payment handoff request for an unpaid bill (never confirms cash directly)
  /// (`expenses.bills_due_tracking.payment_request`).
  Future<void> requestBillPayment({
    required String billUid,
    required String method,
    required String note,
  }) async {
    final route = method.trim().toUpperCase();
    if (!{'CASH', 'UPI', 'BANK'}.contains(route)) {
      throw const FormatException('Payment route must be CASH, UPI, or BANK.');
    }
    final cleanNote = ModuleFoundation.requiredNote(
      note,
      label: 'Payment request note',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.paymentRequest,
      domain: 'expense_entry',
      aggregateUid: billUid,
      auditAction: 'REQUEST_BILL_PAYMENT',
      commandBody: {
        'action': 'request_bill_payment',
        'fields': {'bill_uid': billUid, 'method': route, 'note': cleanNote},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='EXPENSE_BILL' AND state='UNPAID' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, billUid],
        );
        if (rows.length != 1) {
          throw StateError('Unpaid bill not found.');
        }
        final bill = rows.single;
        final meta = _decodeJsonMap('${bill['note'] ?? '{}'}');
        meta['payment_route'] = route;
        meta['payment_request_note'] = cleanNote;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'PAY_REQUESTED',
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(bill['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, billUid],
        );
      },
    );
  }

  /// Marks a bill as settled once Cash/Bank reference is confirmed (`outstanding_status`).
  Future<void> markBillSettled({
    required String billUid,
    required String settlementRef,
  }) async {
    final ref = ModuleFoundation.requiredNote(
      settlementRef,
      label: 'Settlement reference',
      max: 80,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.outstandingStatus,
      domain: 'expense_entry',
      aggregateUid: billUid,
      auditAction: 'MARK_BILL_PAID',
      commandBody: {
        'action': 'mark_bill_paid',
        'fields': {'bill_uid': billUid, 'settlement_ref': ref},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='EXPENSE_BILL' AND state IN ('UNPAID','PAY_REQUESTED') AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, billUid],
        );
        if (rows.length != 1) {
          throw StateError('Open bill not found.');
        }
        final bill = rows.single;
        final meta = _decodeJsonMap('${bill['note'] ?? '{}'}');
        meta['settlement_ref'] = ref;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'PAID',
            'completed_at_ms': now,
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(bill['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, billUid],
        );
      },
    );
  }

  /// Submits a Staff Reimbursement Claim (`expenses.staff_reimbursements.submit_claim`).
  Future<String> submitReimbursementClaim({
    required String staffName,
    required String categoryName,
    required int amountPaise,
    required String note,
  }) async {
    validateOperating(categoryName, 'OPERATING');
    ModuleFoundation.positiveAmount(amountPaise);
    final cleanStaff = ModuleFoundation.requiredNote(
      staffName,
      label: 'Staff name',
      max: 80,
    );
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Claim details');
    final uid = await foundation.newUid(await database.open(), 'clm');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.submitClaim,
      domain: 'expense_entry',
      aggregateUid: uid,
      auditAction: 'SUBMIT_REIMBURSEMENT_CLAIM',
      commandBody: {
        'action': 'submit_claim',
        'fields': {
          'record_uid': uid,
          'staff_name': cleanStaff,
          'category': categoryName.trim(),
          'amount_paise': amountPaise,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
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
          'step_kind': 'STAFF_REIMBURSEMENT',
          'counterparty_ref': cleanStaff,
          'state': 'SUBMITTED',
          'document_no': code,
          'request_key': 'claim:$uid',
          'occurred_at_ms': now,
          'charge_paise': amountPaise,
          'note': jsonEncode({
            'category': categoryName.trim(),
            'note': cleanNote,
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Recognizes an approved staff reimbursement claim as an operating expense
  /// (`expenses.staff_reimbursements.recognize_claim_cost`).
  Future<String> recognizeReimbursementClaim({
    required String claimUid,
    required String reason,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Recognition note',
    );
    final expUid = await foundation.newUid(await database.open(), 'exp');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.recognizeClaimCost,
      domain: 'expense_entry',
      aggregateUid: claimUid,
      auditAction: 'RECOGNIZE_REIMBURSEMENT_COST',
      commandBody: {
        'action': 'recognize_claim',
        'fields': {
          'claim_uid': claimUid,
          'expense_uid': expUid,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to recognize claim cost.');
        }
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='STAFF_REIMBURSEMENT' AND state='SUBMITTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, claimUid],
        );
        if (rows.length != 1) {
          throw StateError('Submitted reimbursement claim not found.');
        }
        final clm = rows.single;
        final meta = _decodeJsonMap('${clm['note'] ?? '{}'}');
        final cat = '${meta['category'] ?? 'Shop Maintenance'}';
        validateOperating(cat, 'OPERATING');
        final amount = ModuleFoundation.number(clm['charge_paise']);
        final expNo = await foundation.nextCode(
          txn,
          table: 'fin_expenses',
          column: 'expense_no',
          prefix: 'EXP',
          branchId: p.branchId,
        );
        await txn.insert('fin_expenses', {
          'branch_id': p.branchId,
          'expense_uid': expUid,
          'expense_no': expNo,
          'category_name': cat,
          'description':
              '[REIMBURSEMENT ${clm['document_no']}] ${clm['counterparty_ref']} · ${meta['note'] ?? ''} | $cleanReason',
          'amount_paise': amount,
          'status': 'POSTED',
          'occurred_at_ms': now,
          'last_updated': now,
          'sync_status': 'SYNCED',
        });
        meta['expense_no'] = expNo;
        meta['recognized_reason'] = cleanReason;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'RECOGNIZED',
            'source_uid': expUid,
            'completed_at_ms': now,
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(clm['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, claimUid],
        );
      },
    );
    return expUid;
  }

  Future<void> saveBudget({
    required String categoryName,
    required int limitPaise,
    int? startMs,
    int? endMs,
  }) async {
    validateOperating(categoryName, 'OPERATING');
    if (limitPaise < 0 || limitPaise > 9007199254740991) {
      throw const FormatException(
        'Budget must be non-negative and within the supported range.',
      );
    }
    final date = DateTime.now();
    final start =
        startMs ?? DateTime(date.year, date.month).millisecondsSinceEpoch;
    final end =
        endMs ?? DateTime(date.year, date.month + 1).millisecondsSinceEpoch;
    if (start < 0 || end <= start) {
      throw const FormatException('Budget period must end after it starts.');
    }
    final uid = await foundation.newUid(await database.open(), 'bdg');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final row = <String, Object?>{
      'record_uid': uid,
      'category_code': categoryName.trim().toUpperCase(),
      'start_ms': start,
      'end_ms': end,
      'amount_paise': limitPaise,
      'state': 'ACTIVE',
      'record_version': 1,
      'modified_at_ms': now,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: ExpensesFunctionKeys.createCategoryBudget,
      domain: 'expense_entry',
      aggregateUid: uid,
      auditAction: 'CREATE_CATEGORY_BUDGET',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'fin_budgets',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': row,
        },
      },
      writeLocal: (txn, p) async {
        final overlap = await txn.query(
          'fin_budgets',
          columns: ['record_uid'],
          where:
              "branch_id=? AND category_code=? AND state='ACTIVE' "
              'AND deleted_at_ms IS NULL AND start_ms<? AND end_ms>?',
          whereArgs: [p.branchId, row['category_code'], end, start],
          limit: 1,
        );
        if (overlap.isNotEmpty) {
          throw StateError(
            'A category budget already covers this period. Review before revising it.',
          );
        }
        await txn.insert('fin_budgets', {'branch_id': p.branchId, ...row});
      },
    );
  }

  /// Exports branch operating expenses as CSV (`expenses.budget_reports.reports_handoff`).
  Future<String> exportExpensesCsv() async {
    await foundation.authorize(ExpensesFunctionKeys.reportsHandoff);
    final snap = await load();
    String esc(Object? v) {
      final s = '${v ?? ''}'.replaceAll('"', '""');
      return s.contains(',') || s.contains('"') || s.contains('\n')
          ? '"$s"'
          : s;
    }

    final buf = StringBuffer(
      'ExpenseNo,Category,Status,Approval,AmountINR,OccurredAt,Description\n',
    );
    for (final e in snap.expenses) {
      buf.writeln(
        [
          esc(e['expense_no']),
          esc(e['category_name']),
          esc(e['status']),
          esc(e['approval_state'] ?? 'POSTED'),
          (ModuleFoundation.number(e['amount_paise']) / 100).toStringAsFixed(2),
          esc(
            ModuleFoundation.formatDate(
              ModuleFoundation.number(e['occurred_at_ms']),
            ),
          ),
          esc(e['description']),
        ].join(','),
      );
    }
    return buf.toString();
  }

  static Map<String, Object?> _decodeJsonMap(String raw) {
    try {
      final d = jsonDecode(raw);
      if (d is Map) {
        return d.map((k, v) => MapEntry('$k', v));
      }
    } catch (_) {}
    return <String, Object?>{};
  }
}
