import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/cash/cash_page.dart';
import 'package:app_kallah_pos/features/cash/cash_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, int branchId})> _seedCashFixture({
  List<String>? disabledKeys,
  int actorUserId = 1,
  String actorRole = 'owner',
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
    users: [
      {
        'user_id': 1,
        'display_name': 'Mani Owner',
        'role_code': 'owner',
        'status': 'active',
      },
      {
        'user_id': 2,
        'display_name': 'Karthik Cashier',
        'role_code': 'employee',
        'status': 'active',
      },
      {
        'user_id': 3,
        'display_name': 'Priya Manager',
        'role_code': 'manager',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'cash', 'enabled': true},
    ],
    features: [
      for (final f in CashFunctionKeys.all)
        {
          'module_key': 'cash',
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
  test('Presentation preserves business references and hides opaque identities', () {
    expect(ModuleFoundation.displayReference('0123456789abcdef0123456789abcdef'), isEmpty);
    expect(ModuleFoundation.displayReference('cust-0123456789abcdef0123456789abcdef'), isEmpty);
    expect(ModuleFoundation.displayReference('01234567-89ab-cdef-0123-456789abcdef'), isEmpty);
    expect(ModuleFoundation.displayReference('system:user:1:42', fallback: 'Cashier'), 'Cashier');
    expect(ModuleFoundation.displayReference('POS-B0012-abcdef'), 'BB0012');
    expect(ModuleFoundation.displayReference('UTR202612345678'), 'UTR202612345678');
  });

  test('Cash document labels never join a sale from another branch', () async {
    final fx = await _seedCashFixture();
    final branch = Map<String, Object?>.from((await fx.raw.query(
      'org_branches', where: 'branch_id=?', whereArgs: [fx.branchId],
    )).single)..remove('branch_id');
    branch['branch_uid'] = 'B-OTHER';
    branch['branch_code'] = 'B02';
    final otherBranch = await fx.raw.insert('org_branches', branch);
    final now = DateTime.now().millisecondsSinceEpoch;
    final saleId = await fx.raw.insert('pos_sales', {
      'sale_uid': 'OTHER-BRANCH-SALE', 'branch_id': otherBranch,
      'sale_no': 'PRIVATE-OTHER-BRANCH-INVOICE', 'status': 'POSTED',
      'sub_total_paise': 1000, 'tax_paise': 0, 'discount_paise': 0,
      'total_paise': 1000, 'created_at_ms': now, 'posted_at_ms': now,
    });
    await fx.raw.insert('fin_payments', {
      'payment_uid': '0123456789abcdef0123456789abcdef', 'branch_id': fx.branchId,
      'sale_id': saleId, 'method': 'CASH', 'direction': 'IN', 'amount_paise': 1000,
      'payment_status': 'CONFIRMED', 'occurred_at_ms': now,
    });
    final data = await CashService(fx.db).load();
    expect(data.payments, hasLength(1));
    expect(data.payments.single['display_reference'], isNull);
    expect(ModuleFoundation.documentLabel(data.payments.single, fallback: 'Cash payment'), 'Cash payment');
  });


  test('Cash Handling full lifecycle covers all 7 submodules & 38 keys', () async {
    final fx = await _seedCashFixture();
    final cash = CashService(fx.db);

    // 1. Register: Add drawer, open register, assign cashier, prevent double-open
    await cash.addDrawer(drawerName: 'Express Till', note: 'Bakery counter 2');
    await cash.openRegister(
      openingPaise: 500000, // ₹5,000.00
      drawerName: 'Main Counter',
    );
    await expectLater(
      cash.openRegister(openingPaise: 100000),
      throwsStateError,
    );
    await cash.assignCashier(
      cashierName: 'Mani Owner',
      note: 'Morning shift custodian',
    );

    // 2. Manual Cash In + all 7 operational cash payment categories
    await cash.postCashEntry(
      direction: 'IN',
      entryKind: 'CASH_IN',
      amountPaise: 600000, // +₹6,000 -> ₹11,000 (triggers cash limit alert!)
      notes: 'Extra change float from safe',
    );
    var snap = await cash.load();
    expect(snap.drawerBalancePaise, 1100000);
    expect(snap.cashLimitExceeded, isTrue); // >= ₹10,000 threshold!
    expect(CashService.shortSessionCode(snap.openSession!), startsWith('S'));

    // All 7 operational categories
    await cash.postOperationalCash(
      category: 'PETTY_CASH',
      amountPaise: 30000, // -₹300 -> ₹10,700
      notes: 'Tea & cleaning supplies',
      reference: 'PC-01',
    );
    await cash.postOperationalCash(
      category: 'SALE_COLLECTION',
      amountPaise: 40000, // +₹400 -> ₹11,100
      notes: 'Counter cake order settlement',
      reference: 'INV-101',
    );
    await cash.postOperationalCash(
      category: 'CUSTOMER_ADVANCE',
      amountPaise: 50000, // +₹500 -> ₹11,600
      notes: 'Birthday cake advance deposit',
      reference: 'ADV-09',
    );
    await cash.postOperationalCash(
      category: 'SUPPLIER_PAYMENT',
      amountPaise: 100000, // -₹1,000 -> ₹10,600
      notes: 'Flour mill COD settlement',
      reference: 'SUP-44',
    );
    await cash.postOperationalCash(
      category: 'EXPENSE_PAYMENT',
      amountPaise: 20000, // -₹200 -> ₹10,400
      notes: 'Packaging boxes cash purchase',
      reference: 'EXP-12',
    );
    await cash.postOperationalCash(
      category: 'SALARY_PAYMENT',
      amountPaise: 50000, // -₹500 -> ₹9,900
      notes: 'Helper daily wages',
      reference: 'SAL-02',
    );
    await cash.postOperationalCash(
      category: 'REFUND_PAYOUT',
      amountPaise: 10000, // -₹100 -> ₹9,800
      notes: 'Returned pastry cash refund',
      reference: 'RET-01',
    );

    // Over-balance payout must fail closed
    await expectLater(
      cash.postCashEntry(
        direction: 'OUT',
        entryKind: 'CASH_OUT',
        amountPaise: 990000,
        notes: 'Exceeds physical cash',
      ),
      throwsStateError,
    );

    snap = await cash.load();
    expect(snap.drawerBalancePaise, 980000); // ₹9,800.00
    expect(snap.cashLimitExceeded, isFalse);

    // 3. Shifts: Handover request -> accept + Emergency Reassign
    await cash.requestShiftHandover(
      receiverName: 'Evening Cashier',
      handedOverPaise: 980000,
      note: 'Lunch break handover',
    );
    snap = await cash.load();
    expect(snap.pendingHandoversCount, 1);
    final handoverUid = '${snap.handovers.first['record_uid']}';
    await cash.acceptShiftHandover(
      handoverUid: handoverUid,
      note: 'Verified ₹9,800 cash in drawer',
    );
    await cash.emergencyReassignShift(
      newCustodianName: 'Priya Manager',
      reason: 'Cashier medical leave',
    );

    // 4. Transfers: Drawer->Manager, Bank Deposit (+ Verify Slip), Inter-Branch
    await cash.requestTransfer(
      kind: 'CASH_TRANSFER',
      amountPaise: 100000, // ₹1,000 to safe
      destination: 'Branch Safe',
      note: 'Mid-day safe drop',
    );
    await cash.requestTransfer(
      kind: 'BANK_DEPOSIT',
      amountPaise: 200000, // ₹2,000 to SBI
      destination: 'SBI Main Branch',
      note: 'Daily bank deposit',
    );
    await cash.requestTransfer(
      kind: 'INTERBRANCH_CASH',
      amountPaise: 50000, // ₹500 to Branch 2
      destination: 'Town Hall Branch',
      note: 'Change float handoff',
    );

    snap = await cash.load();
    expect(snap.pendingTransfersCount, 3);
    // Approve all 3 transfers -> deducts ₹3,500 total -> ₹6,300 remaining
    for (final t in snap.transfers) {
      await cash.approveTransfer(
        transferUid: '${t['record_uid']}',
        reason: 'Supervisor verified cash drop',
      );
    }
    snap = await cash.load();
    expect(snap.drawerBalancePaise, 630000); // ₹6,300.00
    expect(snap.pendingTransfersCount, 0);

    // Verify Bank Settlement with UTR
    final bankDep = snap.transfers.firstWhere(
      (t) => t['step_kind'] == 'BANK_DEPOSIT',
    );
    await cash.verifyBankSettlement(
      depositUid: '${bankDep['record_uid']}',
      bankReference: 'UTR-SBI-2026-901',
      note: 'Stamped deposit slip verified',
    );
    snap = await cash.load();
    final verifiedDep = snap.transfers.firstWhere(
      (t) => t['record_uid'] == bankDep['record_uid'],
    );
    expect(verifiedDep['state'], 'VERIFIED');

    // 5. Reconciliation: Blind Close with ₹100 shortage -> freezes drawer!
    final open = snap.openSession!;
    await cash.closeRegister(
      sessionId: ModuleFoundation.number(open['cash_session_id']),
      sessionUid: '${open['cash_session_uid']}',
      closingPaise: 620000, // ₹6,200 counted vs ₹6,300 expected (-₹100 shortage)
      denominationCounts: const {50000: 12, 20000: 1}, // 6000 + 200 = 6200
      blindClose: true,
    );
    snap = await cash.load();
    expect(snap.countFrozen, isTrue);
    expect(snap.pendingCounts.length, 1);
    expect(snap.totalVariancePaise, -10000); // -₹100.00

    // Frozen drawer blocks new cash entries AND new transfers!
    await expectLater(
      cash.postCashEntry(
        direction: 'IN',
        entryKind: 'CASH_IN',
        amountPaise: 10000,
        notes: 'Must be blocked while frozen',
      ),
      throwsStateError,
    );
    await expectLater(
      cash.requestTransfer(
        kind: 'CASH_TRANSFER',
        amountPaise: 10000,
        destination: 'Safe',
        note: 'Must be blocked while frozen',
      ),
      throwsStateError,
    );

    // Strict self-approval block preserved by default (allowOwnerOverride: false)
    final pending = snap.pendingCounts.single;
    await expectLater(
      cash.approveVariance(
        '${pending['record_uid']}',
        expectedVersion: ModuleFoundation.number(pending['record_version']),
        reason: 'Self approval must fail without override',
      ),
      throwsStateError,
    );

    // Single-owner audited Owner Override succeeds and closes shift cleanly
    await cash.approveVariance(
      '${pending['record_uid']}',
      expectedVersion: ModuleFoundation.number(pending['record_version']),
      reason: 'Owner verified ₹100 coin shortage',
      allowOwnerOverride: true,
    );
    snap = await cash.load();
    expect(snap.openSession, isNull);
    expect(snap.countFrozen, isFalse);
    expect(snap.pendingCounts, isEmpty);
    expect(snap.sessions.first['status'], 'CLOSED');
    expect(snap.sessions.first['closing_paise'], 620000);

    // 6. Audit & Report Handoff CSV export + SQLite FK integrity
    final csv = await cash.exportDailyCashBookCsv();
    expect(csv, contains('Timestamp,SourceKind,Direction,AmountINR,Actor,Note'));
    expect(csv, contains('PETTY_CASH'));
    expect(csv, contains('BANK_DEPOSIT'));

    final fkErrors = await fx.raw.rawQuery('PRAGMA foreign_key_check');
    expect(fkErrors, isEmpty);
  });

  test('Cash Handling enforces fail-closed feature gating even for Owner', () async {
    final fx = await _seedCashFixture(
      disabledKeys: [
        CashFunctionKeys.pettyCashPayout,
        CashFunctionKeys.blindCashClosing,
        CashFunctionKeys.bankDepositRequest,
        CashFunctionKeys.reportHandoff,
      ],
    );
    final cash = CashService(fx.db);
    await cash.openRegister(openingPaise: 100000);

    // Disabled petty cash payout must throw StateError
    await expectLater(
      cash.postOperationalCash(
        category: 'PETTY_CASH',
        amountPaise: 5000,
        notes: 'Should be blocked',
      ),
      throwsStateError,
    );

    // Disabled bank deposit must throw StateError
    await expectLater(
      cash.requestTransfer(
        kind: 'BANK_DEPOSIT',
        amountPaise: 5000,
        destination: 'HDFC',
        note: 'Should be blocked',
      ),
      throwsStateError,
    );

    // Disabled blind close must throw StateError when blindClose=true,
    // while standard close with exact cash succeeds!
    final snap = await cash.load();
    final open = snap.openSession!;
    await expectLater(
      cash.closeRegister(
        sessionId: ModuleFoundation.number(open['cash_session_id']),
        sessionUid: '${open['cash_session_uid']}',
        closingPaise: 100000,
        denominationCounts: const {50000: 2},
        blindClose: true,
      ),
      throwsStateError,
    );
    await cash.closeRegister(
      sessionId: ModuleFoundation.number(open['cash_session_id']),
      sessionUid: '${open['cash_session_uid']}',
      closingPaise: 100000,
      denominationCounts: const {50000: 2},
      blindClose: false,
    );

    // Disabled report handoff blocks CSV export
    await expectLater(cash.exportDailyCashBookCsv(), throwsStateError);
  });

  test('Employee role cannot execute supervisor-only payouts or overrides', () async {
    final fx = await _seedCashFixture(actorUserId: 2, actorRole: 'employee');
    final cash = CashService(fx.db);
    await cash.openRegister(openingPaise: 200000);

    // Cashier can post Petty Cash (non-supervisor OUT) & Cash In
    await cash.postCashEntry(
      direction: 'IN',
      entryKind: 'CASH_IN',
      amountPaise: 50000,
      notes: 'Cashier float add',
    );
    await cash.postOperationalCash(
      category: 'PETTY_CASH',
      amountPaise: 10000,
      notes: 'Stationery',
    );

    // Cashier CANNOT post Salary payout, Manual Cash Out, or Emergency Reassign
    await expectLater(
      cash.postOperationalCash(
        category: 'SALARY_PAYMENT',
        amountPaise: 50000,
        notes: 'Unauthorized salary payout',
      ),
      throwsStateError,
    );
    await expectLater(
      cash.postCashEntry(
        direction: 'OUT',
        entryKind: 'CASH_OUT',
        amountPaise: 10000,
        notes: 'Unauthorized cash out',
      ),
      throwsStateError,
    );
    await expectLater(
      cash.emergencyReassignShift(
        newCustodianName: 'Someone',
        reason: 'Not supervisor',
      ),
      throwsStateError,
    );
  });

  testWidgets(
    'Cash Overview renders compact responsive KPI cards and includes POS cash sales',
    (WidgetTester tester) async {
      final fx = await _seedCashFixture();
      final now = DateTime.now().millisecondsSinceEpoch;
      final saleId = await fx.raw.insert('pos_sales', {
        'sale_uid': 'SALE-CASH-UI-1',
        'branch_id': fx.branchId,
        'sale_no': 'BA0001',
        'status': 'POSTED',
        'sub_total_paise': 251500,
        'discount_paise': 0,
        'tax_paise': 0,
        'total_paise': 251500,
        'created_at_ms': now,
        'posted_at_ms': now,
      });
      await fx.raw.insert('fin_payments', {
        'payment_uid': '0123456789abcdef0123456789abcdef',
        'branch_id': fx.branchId,
        'sale_id': saleId,
        'method': 'CASH',
        'direction': 'IN',
        'amount_paise': 251500,
        'payment_status': 'CONFIRMED',
        'reference_code': null,
        'occurred_at_ms': now,
      });

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CashPage(database: fx.db))),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final kpiFinder = find.byKey(const ValueKey('cash-kpi-expected_balance'));
      expect(kpiFinder, findsOneWidget);
      expect(tester.getSize(kpiFinder).height, lessThanOrEqualTo(130));
      expect(find.text('POS Cash Sale'), findsOneWidget);
      expect(find.textContaining('BA0001'), findsWidgets);
      expect(find.textContaining('0123456789abcdef0123456789abcdef'), findsNothing);
      expect(find.text('+${ModuleFoundation.rupees(251500)}'), findsWidgets);
      expect(find.text('Cash Flow Breakdown'), findsOneWidget);
      await tester.tap(find.text('POS Cash Sale'));
      await tester.pumpAndSettle();
      expect(find.text('Transaction Details'), findsOneWidget);
      expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('BA0001')), findsWidgets);
      expect(find.textContaining('0123456789abcdef0123456789abcdef'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
