import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/expenses/expenses_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, int branchId})> _seedExpensesFixture({
  List<String>? disabledKeys,
  int actorUserId = 1,
}) async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 41,
    userId: actorUserId,
  );
  addTearDown(db.close);
  await db.upsertHostedBranch(
    hostedTenantUid: 'T1',
    hostedBranchUid: 'B1',
    hostedBranchCode: 'B01',
    hostedBranchName: 'Lingam Nagar',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 41,
        'label': 'Emulator',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': actorUserId,
      },
    ],
    users: const [
      {
        'user_id': 1,
        'display_name': 'Mani Owner',
        'role_code': 'owner',
        'status': 'active',
      },
      {
        'user_id': 2,
        'display_name': 'Karthik Staff',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'expenses', 'enabled': true},
    ],
    features: [
      for (final f in ExpensesFunctionKeys.all)
        {
          'module_key': 'expenses',
          'feature_key': f,
          'enabled': !disabled.contains(f),
        },
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  final branchId = ModuleFoundation.number(
    (await raw.query('org_branches', limit: 1)).single['branch_id'],
  );
  return (db: db, raw: raw, branchId: branchId);
}

void main() {
  test('Expenses full lifecycle covers all 7 submodules & 25 keys', () async {
    final fx = await _seedExpensesFixture();
    final exp = ExpensesService(fx.db);

    // 1. Budgets + Operating Scope guard
    await exp.saveBudget(categoryName: 'Electricity', limitPaise: 500000); // ₹5,000
    await expectLater(
      exp.saveBudget(categoryName: 'Salary', limitPaise: 100000),
      throwsFormatException,
    );
    await expectLater(
      exp.saveExpense(
        categoryName: 'Stock Purchase',
        amountPaise: 200000,
        sourceKind: 'PURCHASE',
      ),
      throwsFormatException,
    );

    // 2. Expense Entry + Strict default self-approval block + Audited Owner Override + Recognition
    final e1 = await exp.saveExpense(
      categoryName: 'Electricity',
      amountPaise: 180000, // ₹1,800
      method: 'UPI',
      description: 'TNEB shop power bill',
    );
    var snap = await exp.load();
    expect(snap.totalPaise, 0); // Still DRAFT
    expect(snap.approvals.length, 1);

    final req1 = snap.approvals.single;
    await expectLater(
      exp.reviewExpense(
        requestUid: '${req1['record_uid']}',
        expectedVersion: ModuleFoundation.number(req1['record_version']),
        approve: true,
        reason: 'Default self-approval must fail',
      ),
      throwsStateError,
    );

    await exp.reviewExpense(
      requestUid: '${req1['record_uid']}',
      expectedVersion: ModuleFoundation.number(req1['record_version']),
      approve: true,
      reason: 'Owner verified power bill',
      allowOwnerOverride: true,
    );
    await exp.recognizeExpense(e1);

    snap = await exp.load();
    expect(snap.totalPaise, 180000);
    expect(snap.todayPaise, 180000);
    expect(snap.monthPaise, 180000);
    expect(snap.categoryTotals['Electricity'], 180000);
    expect(snap.budgets.single['actual_paise'], 180000);
    expect(snap.auditLog.length, 1);

    // 3. Bulk Import CSV
    final imported = await exp.bulkImportExpensesCsv(
      'Category,Amount,Method,Notes\n'
      'Packaging & Supplies,450,CASH,Cake boxes\n'
      'Internet & Phone,799,UPI,Fiber broadband',
    );
    expect(imported, 2);

    // 4. Recurring Schedule -> Due Calendar -> Generate Cycle Draft
    final dueMs = DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch;
    final schUid = await exp.createRecurringSchedule(
      categoryName: 'Rent',
      amountPaise: 1500000,
      cadence: 'MONTHLY',
      nextDueMs: dueMs,
      method: 'BANK',
      note: 'Shop monthly rent',
    );
    final recExpUid = await exp.generateCycleDraft(schUid);
    expect(recExpUid, startsWith('exp-'));
    snap = await exp.load();
    expect(snap.schedules.single['last_cycle_key'], isNotNull);
    expect(
      ModuleFoundation.number(snap.schedules.single['next_due_ms']),
      greaterThan(dueMs),
    );

    // 5. Bills & Due Tracking: Register -> Request Payment -> Mark Paid
    final bilUid = await exp.registerBill(
      vendorName: 'TNEB Power Board',
      categoryName: 'Electricity',
      amountPaise: 240000, // ₹2,400
      dueAtMs: DateTime.now().add(const Duration(days: 5)).millisecondsSinceEpoch,
      billRef: 'EB-2026-12',
    );
    snap = await exp.load();
    expect(snap.outstandingBillsPaise, 240000);

    await exp.requestBillPayment(
      billUid: bilUid,
      method: 'UPI',
      note: 'Queued for UPI bill payout',
    );
    await exp.markBillSettled(
      billUid: bilUid,
      settlementRef: 'UTR-TNEB-881',
    );
    snap = await exp.load();
    expect(snap.outstandingBillsPaise, 0);
    expect(snap.bills.single['state'], 'PAID');

    // 6. Staff Reimbursements: Submit Claim -> Supervisor Recognize Claim Cost
    final clmUid = await exp.submitReimbursementClaim(
      staffName: 'Karthik Staff',
      categoryName: 'Delivery & Fuel',
      amountPaise: 35000, // ₹350
      note: 'Cake delivery petrol',
    );
    snap = await exp.load();
    expect(snap.pendingClaimsCount, 1);

    await exp.recognizeReimbursementClaim(
      claimUid: clmUid,
      reason: 'Verified petrol receipt',
    );
    snap = await exp.load();
    expect(snap.pendingClaimsCount, 0);
    expect(snap.claims.single['state'], 'RECOGNIZED');
    expect(snap.totalPaise, 180000 + 35000); // ₹2,150 recognized!

    // 7. Reports Handoff CSV + Cash Ownership Boundary + FK Integrity
    final csv = await exp.exportExpensesCsv();
    expect(csv, contains('ExpenseNo,Category,Status,Approval,AmountINR'));
    expect(csv, contains('Electricity'));
    expect(csv, contains('Delivery & Fuel'));
    // Expenses MUST NEVER directly mutate fin_payments or fin_cash_entries!
    expect(await fx.raw.query('fin_payments'), isEmpty);
    expect(await fx.raw.query('fin_cash_entries'), isEmpty);
    expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Expenses enforces fail-closed feature gating even for Owner', () async {
    final fx = await _seedExpensesFixture(
      disabledKeys: [
        ExpensesFunctionKeys.bulkImportExpenses,
        ExpensesFunctionKeys.createSchedule,
        ExpensesFunctionKeys.registerBill,
        ExpensesFunctionKeys.submitClaim,
        ExpensesFunctionKeys.reportsHandoff,
      ],
    );
    final exp = ExpensesService(fx.db);

    await expectLater(
      exp.bulkImportExpensesCsv('Electricity,100,CASH,Test'),
      throwsStateError,
    );
    await expectLater(
      exp.createRecurringSchedule(
        categoryName: 'Rent',
        amountPaise: 10000,
        cadence: 'MONTHLY',
        nextDueMs: DateTime.now().millisecondsSinceEpoch,
      ),
      throwsStateError,
    );
    await expectLater(
      exp.registerBill(
        vendorName: 'Vendor',
        categoryName: 'Electricity',
        amountPaise: 10000,
        dueAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
      throwsStateError,
    );
    await expectLater(
      exp.submitReimbursementClaim(
        staffName: 'Staff',
        categoryName: 'Delivery & Fuel',
        amountPaise: 5000,
        note: 'Fuel',
      ),
      throwsStateError,
    );
    await expectLater(exp.exportExpensesCsv(), throwsStateError);
  });

  test('Employee role can submit claims & drafts but cannot approve or recognize claims', () async {
    final fx = await _seedExpensesFixture(actorUserId: 2);
    final exp = ExpensesService(fx.db);

    await exp.saveExpense(
      categoryName: 'Cleaning & Hygiene',
      amountPaise: 25000,
      description: 'Floor cleaner',
    );
    final clmUid = await exp.submitReimbursementClaim(
      staffName: 'Karthik Staff',
      categoryName: 'Delivery & Fuel',
      amountPaise: 20000,
      note: 'Delivery auto fare',
    );
    final snap = await exp.load();
    final req = snap.approvals.single;

    await expectLater(
      exp.reviewExpense(
        requestUid: '${req['record_uid']}',
        expectedVersion: ModuleFoundation.number(req['record_version']),
        approve: true,
        reason: 'Employee cannot approve',
        allowOwnerOverride: true,
      ),
      throwsStateError,
    );
    await expectLater(
      exp.recognizeReimbursementClaim(
        claimUid: clmUid,
        reason: 'Employee cannot self-recognize',
      ),
      throwsStateError,
    );
  });
}
