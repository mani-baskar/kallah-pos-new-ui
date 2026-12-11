import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_service.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<
  ({
    AppDatabase db,
    Database raw,
    int branchId,
    String custUid,
    String supUid,
    int saleId,
    int purchaseId,
  })
>
_seedCreditFixture({List<String>? disabledKeys, int actorUserId = 1}) async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 61,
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
        'device_id': 61,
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
        'display_name': 'Suresh Cashier',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'credit', 'enabled': true},
      {'module_key': 'customers', 'enabled': true},
      {'module_key': 'sales', 'enabled': true},
      {'module_key': 'purchase', 'enabled': true},
    ],
    features: [
      for (final f in CreditDuesFunctionKeys.all)
        {
          'module_key': 'credit',
          'feature_key': f,
          'enabled': !disabled.contains(f),
        },
      {
        'module_key': 'customers',
        'feature_key': 'customers.customer_directory.name_and_phone_search',
        'enabled': true,
      },
      {
        'module_key': 'sales',
        'feature_key': 'sales.history.preserve_invoice_snapshot',
        'enabled': true,
      },
      {
        'module_key': 'purchase',
        'feature_key': 'purchase.invoices.approve_and_post_invoice',
        'enabled': true,
      },
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  final branchId = ModuleFoundation.number(
    (await raw.query('org_branches', limit: 1)).single['branch_id'],
  );
  final now = DateTime.now().millisecondsSinceEpoch;
  final custId = await raw.insert('mst_parties', {
    'party_uid': 'CUST-CRD-1',
    'tenant_uid': 'T1',
    'branch_id': branchId,
    'party_type': 'CUSTOMER',
    'party_name': 'Anitha Events',
    'phone': '9842200001',
    'is_active': 1,
  });
  final supId = await raw.insert('mst_parties', {
    'party_uid': 'SUP-CRD-1',
    'tenant_uid': 'T1',
    'branch_id': branchId,
    'party_type': 'SUPPLIER',
    'party_name': 'Sri Murugan Flour Mill',
    'phone': '9842200002',
    'is_active': 1,
  });
  final saleId = await raw.insert('pos_sales', {
    'sale_uid': 'SALE-CRD-1',
    'branch_id': branchId,
    'sale_no': 'INV-CRD-101',
    'customer_id': custId,
    'status': 'POSTED',
    'sub_total_paise': 100000,
    'tax_paise': 0,
    'discount_paise': 0,
    'total_paise': 100000,
    'created_at_ms': now,
    'posted_at_ms': now,
  });
  final purchaseId = await raw.insert('pos_purchases', {
    'purchase_uid': 'PUR-CRD-1',
    'branch_id': branchId,
    'purchase_no': 'PINV-201',
    'supplier_id': supId,
    'status': 'POSTED',
    'total_paise': 80000,
    'created_at_ms': now,
  });
  return (
    db: db,
    raw: raw,
    branchId: branchId,
    custUid: 'CUST-CRD-1',
    supUid: 'SUP-CRD-1',
    saleId: saleId,
    purchaseId: purchaseId,
  );
}

void main() {
  testWidgets('Readable invoice selection still captures the original canonical sale', (tester) async {
    final fx = await _seedCreditFixture();
    const saleUid = 'abcdef0123456789abcdef0123456789';
    await fx.raw.update('pos_sales', {'sale_uid': saleUid, 'sale_no': 'POS-A0001-abcdef'},
      where: 'sale_id=?', whereArgs: [fx.saleId]);
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CreditDuesPage(database: fx.db))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Capture Due').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('BA0001'), findsWidgets);
    expect(find.textContaining(saleUid), findsNothing);
    await tester.tap(find.text('Capture'));
    await tester.pumpAndSettle();
    final obligations = await fx.raw.query('crd_obligations', where: 'branch_id=?', whereArgs: [fx.branchId]);
    expect(obligations, hasLength(1));
    expect(obligations.single['source_uid'], saleUid);
    expect(obligations.single['principal_paise'], 100000);
    expect(tester.takeException(), isNull);
  });


  test('Credit & Dues full lifecycle covers all 7 submodules & 37 keys', () async {
    final fx = await _seedCreditFixture();
    final crd = CreditDuesService(fx.db);
    final now = DateTime.now().millisecondsSinceEpoch;
    final fiveDaysAgo = now - (5 * 86400000);

    // 1. Capture customer receivable (5 days overdue) & originate supplier payable
    await crd.createObligation(
      partyUid: fx.custUid,
      direction: 'RECEIVABLE',
      totalPaise: 100000,
      sourceRef: 'INV-CRD-101',
      dueMs: fiveDaysAgo,
    );
    await fx.db.transaction((txn) async {
      final purPolicy = await ModuleFoundation(
        fx.db,
        moduleCode: 'purchase',
      ).loadPolicyInTransaction(txn);
      await crd.originatePurchaseInTransaction(txn, purPolicy, 'PUR-CRD-1');
    });

    var snap = await crd.load();
    expect(snap.totalReceivablePaise, 100000);
    expect(snap.totalPayablePaise, 80000);
    expect(snap.overdueCount, 1);
    expect(snap.receivableAging.days1To30Paise, 100000);
    expect(snap.customerCreditStatus(fx.custUid), 'OVERDUE');

    final recUid = '${snap.receivables.single['record_uid']}';
    final payUid = '${snap.payables.single['record_uid']}';

    // 2. Credit limits + Limit change request -> Approve
    await crd.saveCreditLimit(
      partyUid: fx.custUid,
      side: 'CUSTOMER',
      limitPaise: 200000,
      note: 'Initial limit',
    );
    await crd.saveCreditLimit(
      partyUid: fx.supUid,
      side: 'SUPPLIER',
      limitPaise: 500000,
      note: 'Supplier credit line',
    );
    final lcrUid = await crd.requestCreditLimitChange(
      partyUid: fx.custUid,
      proposedLimitPaise: 300000,
      reason: 'Wedding catering expansion',
    );
    await crd.reviewCreditLimitChange(
      requestUid: lcrUid,
      approve: true,
      note: 'Approved by owner',
    );
    snap = await crd.load();
    expect(snap.creditLimitsByParty[fx.custUid], 300000);
    expect(snap.creditLimitsByParty[fx.supUid], 500000);

    // 3. Supplier payment claim -> Owner acceptance
    final claimUid = await crd.recordSupplierPaymentClaim(
      partyUid: fx.supUid,
      amountPaise: 30000,
      paymentRef: 'UTR-CLM-01',
      obligationUid: payUid,
      note: 'Transferred via NEFT',
    );
    snap = await crd.load();
    expect(snap.pendingAckCount, 1);
    await crd.reviewSupplierPaymentClaim(
      claimUid: claimUid,
      accept: true,
      note: 'Verified in bank statement',
    );
    snap = await crd.load();
    expect(snap.supplierClaims.single['state'], 'ACCEPTED');

    // 4. Due date extension request -> Approve (preserves original_due_ms, moves due_ms forward)
    final extUid = await crd.requestDueDateExtension(
      obligationUid: recUid,
      extendDays: 15,
      reason: 'Festival settlement extension',
    );
    await crd.reviewDueDateExtension(
      requestUid: extUid,
      approve: true,
      note: 'Granted 15 days',
    );
    snap = await crd.load();
    expect(snap.overdueCount, 0);
    expect(snap.receivables.single['original_due_ms'], fiveDaysAgo);
    expect(
      ModuleFoundation.number(snap.receivables.single['due_ms']),
      greaterThan(now),
    );

    // 5. Follow-up: Auto reminder config, Customer & Supplier reminders, Promise, Dispute -> Resolve
    await crd.saveAutoReminderConfig(
      enabled: true,
      daysBeforeDue: 3,
      channel: 'WHATSAPP',
    );
    await crd.logDueReminder(
      partyUid: fx.custUid,
      side: 'CUSTOMER',
      channel: 'WHATSAPP',
      message: 'Friendly reminder for INV-CRD-101',
      obligationUid: recUid,
    );
    await crd.logDueReminder(
      partyUid: fx.supUid,
      side: 'SUPPLIER',
      channel: 'CALL',
      message: 'Confirming PINV-201 payout date',
      obligationUid: payUid,
    );
    await crd.recordPaymentPromise(
      partyUid: fx.custUid,
      promisedPaise: 50000,
      promiseInDays: 2,
      note: 'Promised UPI payment',
      obligationUid: recUid,
    );
    await crd.disputeCustomerDue(
      obligationUid: recUid,
      reason: 'Billing qty check',
    );
    snap = await crd.load();
    expect(snap.customerCreditStatus(fx.custUid), 'DISPUTED');
    expect(snap.reminders.length, 2);
    expect(snap.promises.length, 1);
    expect(snap.autoReminderConfig?['state'], 'ENABLED');

    await crd.disputeCustomerDue(
      obligationUid: recUid,
      reason: 'Invoice verified accurate',
      resolve: true,
    );

    // 6. Collections & Settlements: Request collection, Allocate confirmed payment,
    //    Allocate advance, Return credit adjustment, Direct settle, Write-off, Supplier settle
    await crd.settleObligation(
      obligationUid: recUid,
      partyUid: fx.custUid,
      direction: 'RECEIVABLE',
      amountPaise: 20000,
      method: 'CASH',
    );
    await fx.raw.insert('fin_payments', {
      'payment_uid': 'PAY-CRD-CONF',
      'branch_id': fx.branchId,
      'sale_id': fx.saleId,
      'method': 'CASH',
      'direction': 'IN',
      'amount_paise': 20000,
      'payment_status': 'CONFIRMED',
      'occurred_at_ms': now,
    });
    await crd.allocateConfirmedPayment(
      obligationUid: recUid,
      paymentUid: 'PAY-CRD-CONF',
      amountPaise: 20000,
      supplier: false,
    );
    await crd.allocateCustomerAdvance(
      obligationUid: recUid,
      advanceRef: 'ADV-101',
      amountPaise: 20000,
    );
    await crd.applyReturnCreditAdjustment(
      obligationUid: recUid,
      returnRef: 'CRN-101',
      amountPaise: 10000,
    );
    await crd.settleDueDirect(
      obligationUid: recUid,
      amountPaise: 40000,
      method: 'UPI',
      referenceCode: 'UPI-101',
      supplier: false,
    );
    // Remaining 10,000 written off -> obligation becomes WRITTEN_OFF & outstanding 0
    await crd.approveWriteOff(
      obligationUid: recUid,
      amountPaise: 10000,
      reason: 'Final rounding write-off',
    );
    // Settle supplier payable partially (30,000 of 80,000)
    await crd.settleDueDirect(
      obligationUid: payUid,
      amountPaise: 30000,
      method: 'BANK',
      referenceCode: 'NEFT-SUP-101',
      supplier: true,
    );

    snap = await crd.load();
    expect(snap.totalReceivablePaise, 0);
    expect(snap.totalPayablePaise, 50000);
    expect(snap.settlements.length, 2);
    expect(snap.allocations.length, 6);

    // 7. SQLite referential integrity clean
    expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Credit & Dues fail-closed feature gating blocks disabled keys even for OWNER', () async {
    final fx = await _seedCreditFixture(
      disabledKeys: const [
        CreditDuesFunctionKeys.customerCreditLimit,
        CreditDuesFunctionKeys.paymentClaimStatus,
        CreditDuesFunctionKeys.automaticReminders,
        CreditDuesFunctionKeys.approveWriteOff,
      ],
    );
    final crd = CreditDuesService(fx.db);
    await crd.createObligation(
      partyUid: fx.custUid,
      direction: 'RECEIVABLE',
      totalPaise: 100000,
      sourceRef: 'INV-CRD-101',
    );
    final recUid = '${(await crd.load()).receivables.single['record_uid']}';

    await expectLater(
      crd.saveCreditLimit(
        partyUid: fx.custUid,
        side: 'CUSTOMER',
        limitPaise: 50000,
      ),
      throwsStateError,
    );
    await expectLater(
      crd.recordSupplierPaymentClaim(
        partyUid: fx.supUid,
        amountPaise: 10000,
        paymentRef: 'REF-1',
      ),
      throwsStateError,
    );
    await expectLater(
      crd.saveAutoReminderConfig(
        enabled: true,
        daysBeforeDue: 2,
        channel: 'SMS',
      ),
      throwsStateError,
    );
    await expectLater(
      crd.approveWriteOff(
        obligationUid: recUid,
        amountPaise: 1000,
        reason: 'Blocked',
      ),
      throwsStateError,
    );
  });

  test('Non-supervisor employee can log reminders/requests but is blocked from supervisor approvals & write-offs', () async {
    final fx = await _seedCreditFixture(actorUserId: 2);
    final crd = CreditDuesService(fx.db);
    await crd.createObligation(
      partyUid: fx.custUid,
      direction: 'RECEIVABLE',
      totalPaise: 100000,
      sourceRef: 'INV-CRD-101',
    );
    final recUid = '${(await crd.load()).receivables.single['record_uid']}';

    // Employee-allowed operational actions
    final lcrUid = await crd.requestCreditLimitChange(
      partyUid: fx.custUid,
      proposedLimitPaise: 200000,
      reason: 'Customer request',
    );
    final extUid = await crd.requestDueDateExtension(
      obligationUid: recUid,
      extendDays: 5,
      reason: 'Cashier logged grace request',
    );
    await crd.logDueReminder(
      partyUid: fx.custUid,
      side: 'CUSTOMER',
      channel: 'CALL',
      message: 'Called customer',
    );
    await crd.recordPaymentPromise(
      partyUid: fx.custUid,
      promisedPaise: 50000,
      promiseInDays: 2,
      note: 'Promised cash',
    );

    // Supervisor-only actions blocked for employee
    await expectLater(
      crd.saveCreditLimit(
        partyUid: fx.custUid,
        side: 'CUSTOMER',
        limitPaise: 150000,
      ),
      throwsStateError,
    );
    await expectLater(
      crd.reviewCreditLimitChange(
        requestUid: lcrUid,
        approve: true,
        note: 'Self approve',
      ),
      throwsStateError,
    );
    await expectLater(
      crd.reviewDueDateExtension(
        requestUid: extUid,
        approve: true,
        note: 'Self approve',
      ),
      throwsStateError,
    );
    await expectLater(
      crd.applyReturnCreditAdjustment(
        obligationUid: recUid,
        returnRef: 'CRN-1',
        amountPaise: 5000,
      ),
      throwsStateError,
    );
    await expectLater(
      crd.approveWriteOff(
        obligationUid: recUid,
        amountPaise: 5000,
        reason: 'Employee write-off',
      ),
      throwsStateError,
    );
    await expectLater(
      crd.saveAutoReminderConfig(
        enabled: true,
        daysBeforeDue: 3,
        channel: 'WHATSAPP',
      ),
      throwsStateError,
    );
  });

  test('Legacy disabled 1-part credit feature row does not block explicitly enabled canonical 3-part keys', () async {
    final fx = await _seedCreditFixture();
    // Simulate Hosting catalog having a legacy 1-part 'credit' row disabled
    // while app_modules.credit=1 and canonical credit.*.* keys are enabled.
    final modId = ModuleFoundation.number(
      (await fx.raw.query(
        'app_modules',
        where: "module_key='credit'",
        limit: 1,
      )).single['module_id'],
    );
    await fx.raw.insert('app_features', {
      'feature_uid': 'system:feature:B1:credit',
      'module_id': modId,
      'branch_id': fx.branchId,
      'feature_key': 'credit',
      'enabled': 0,
      'sync_status': 'SYNCED',
    });

    final crd = CreditDuesService(fx.db);
    final snap = await crd.load();
    expect(snap.policy.can(CreditDuesFunctionKeys.overviewOpen), isTrue);
    expect(snap.policy.can(CreditDuesFunctionKeys.accountsOpen), isTrue);

    // Submodule 2-part disable STILL blocks its child 3-part keys!
    await fx.raw.insert('app_features', {
      'feature_uid': 'system:feature:B1:credit.accounts',
      'module_id': modId,
      'branch_id': fx.branchId,
      'feature_key': 'credit.accounts',
      'enabled': 0,
      'sync_status': 'SYNCED',
    });
    final afterSubDeny = await crd.load();
    expect(afterSubDeny.policy.can(CreditDuesFunctionKeys.accountsOpen), isFalse);
    expect(afterSubDeny.policy.can(CreditDuesFunctionKeys.overviewOpen), isTrue);
  });
}
