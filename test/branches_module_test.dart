import 'dart:convert';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/branches/branches_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, String ownerUid, String staffUid})>
_seedBranchesFixture({List<String>? disabledKeys, int actorUserId = 1}) async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 71,
    userId: actorUserId,
  );
  addTearDown(db.close);
  await db.upsertHostedBranch(
    hostedTenantUid: 'T1',
    hostedBranchUid: 'B1',
    hostedBranchCode: 'B34',
    hostedBranchName: 'Lingam Nagar',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 71,
        'label': 'Owner Emulator',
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
        'display_name': 'Suresh Staff',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'branches', 'enabled': true},
      {'module_key': 'employees', 'enabled': true},
    ],
    features: [
      for (final f in BranchesFunctionKeys.all)
        {
          'module_key': 'branches',
          'feature_key': f,
          'enabled': !disabled.contains(f),
        },
      {
        'module_key': 'employees',
        'feature_key': 'employees.overview.branch_staff_count',
        'enabled': true,
      },
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  final users = await raw.query('org_users', orderBy: 'user_id ASC');
  return (
    db: db,
    raw: raw,
    ownerUid: '${users[0]['user_uid']}',
    staffUid: '${users[1]['user_uid']}',
  );
}

void main() {
  test('Branches full lifecycle covers all 6 submodules & 18 canonical keys', () async {
    final fx = await _seedBranchesFixture();
    final br = BranchesService(fx.db);

    // 1. Read-only branch identity & direct transfer contract preserved
    var snap = await br.load();
    expect(snap.branches, hasLength(1));
    expect(snap.branches.single['branch_code'], 'B34');
    expect(snap.staffCount, 2);
    expect(snap.readinessPercent, lessThan(100));
    await expectLater(
      br.createTransferRequest(targetBranchCode: 'B35', notes: 'Direct'),
      throwsUnsupportedError,
    );

    // 2. Contact summary + all 6 Branch Configuration settings -> 100% Readiness
    await br.saveContactSummary(
      phone: '9842212345',
      email: 'b34@ponmalar.in',
      managerName: 'Mani',
      address: '14 Lingam Nagar Main Rd',
    );
    await br.saveOpeningHours(
      openTime: '07:00',
      closeTime: '22:00',
      closedDays: 'None',
    );
    await br.saveReceiptBranding(
      headerTitle: 'Ponmalar Bakery',
      tagline: 'Fresh Bakes',
      footerNote: 'Thank you!',
    );
    await br.saveInvoicePrefix(prefix: 'B34-INV-');
    await br.savePrinterBinding(
      printerName: 'Epson TM-T82',
      connectionType: 'BLUETOOTH',
      paperWidthMm: 80,
    );
    await br.saveAllowedPaymentMethods(methods: ['CASH', 'UPI', 'CARD']);
    await br.saveServiceMode(mode: 'HYBRID');

    snap = await br.load();
    expect(snap.contactSummary['phone'], '9842212345');
    expect(snap.configs.length, 6);
    expect(snap.readinessPercent, 100);

    // 3. Staff allocation: temporary transfer request -> Approve
    final stfReqUid = await br.requestStaffTransfer(
      staffUid: fx.staffUid,
      targetBranchCode: 'B35',
      durationDays: 5,
      reason: 'Festival rush support',
    );
    snap = await br.load();
    expect(snap.pendingStaffTransfersCount, 1);
    await br.reviewStaffTransfer(
      requestUid: stfReqUid,
      approve: true,
      note: 'Approved by owner',
    );
    snap = await br.load();
    expect(snap.pendingStaffTransfersCount, 0);
    expect(snap.staffTransferRequests.single['state'], 'APPROVED');

    // 4. Stock Transfers: Dispatch, Inbound Inbox, Confirm Receipt & Discrepancy
    await br.confirmTransferDispatch(
      targetBranchCode: 'B35',
      itemSummary: 'Cream Cakes',
      qtyCount: 20,
      note: 'Morning van',
    );
    final inbOkUid = await br.logInboundTransfer(
      sourceBranchCode: 'B31',
      itemSummary: 'Maida 25kg',
      expectedQty: 10,
      dispatchRef: 'TRN-B31-01',
    );
    await br.confirmTransferReceipt(
      transferUid: inbOkUid,
      receivedQty: 10,
      note: 'All 10 bags verified',
    );
    final inbBadUid = await br.logInboundTransfer(
      sourceBranchCode: 'B32',
      itemSummary: 'Sugar 50kg',
      expectedQty: 5,
      dispatchRef: 'TRN-B32-04',
    );
    await br.reportTransferDiscrepancy(
      transferUid: inbBadUid,
      receivedQty: 4,
      reason: '1 bag damaged in transit',
    );

    snap = await br.load();
    expect(snap.transfers.length, 3);
    expect(snap.inboundTransfers.length, 2);
    expect(snap.discrepancyCount, 1);
    expect(snap.readinessPercent, lessThan(100));

    // 5. SQLite referential integrity clean
    expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Branches fail-closed feature gating blocks disabled keys even for OWNER', () async {
    final fx = await _seedBranchesFixture(
      disabledKeys: const [
        BranchesFunctionKeys.invoicePrefix,
        BranchesFunctionKeys.temporaryTransferRequest,
        BranchesFunctionKeys.confirmDispatch,
        BranchesFunctionKeys.confirmReceipt,
      ],
    );
    final br = BranchesService(fx.db);

    await expectLater(
      br.saveInvoicePrefix(prefix: 'B34-'),
      throwsStateError,
    );
    await expectLater(
      br.requestStaffTransfer(
        staffUid: fx.staffUid,
        targetBranchCode: 'B35',
        durationDays: 3,
        reason: 'Blocked',
      ),
      throwsStateError,
    );
    await expectLater(
      br.confirmTransferDispatch(
        targetBranchCode: 'B35',
        itemSummary: 'Buns',
        qtyCount: 5,
      ),
      throwsStateError,
    );
    final inbUid = await br.logInboundTransfer(
      sourceBranchCode: 'B31',
      itemSummary: 'Flour',
      expectedQty: 2,
    );
    await expectLater(
      br.confirmTransferReceipt(
        transferUid: inbUid,
        receivedQty: 2,
        note: 'Blocked',
      ),
      throwsStateError,
    );
  });

  test('Non-supervisor employee can log inbound/discrepancy & request transfer but is blocked from supervisor config/approvals', () async {
    final fx = await _seedBranchesFixture(actorUserId: 2);
    final br = BranchesService(fx.db);

    // Employee-allowed operational actions
    final stfReqUid = await br.requestStaffTransfer(
      staffUid: fx.staffUid,
      targetBranchCode: 'B35',
      durationDays: 2,
      reason: 'Need support',
    );
    final inbUid = await br.logInboundTransfer(
      sourceBranchCode: 'B31',
      itemSummary: 'Yeast Packs',
      expectedQty: 6,
    );
    await br.reportTransferDiscrepancy(
      transferUid: inbUid,
      receivedQty: 5,
      reason: '1 pack missing',
    );

    // Supervisor-only actions blocked for employee
    await expectLater(
      br.saveContactSummary(phone: '999', email: '', managerName: '', address: 'A'),
      throwsStateError,
    );
    await expectLater(
      br.saveOpeningHours(openTime: '08:00', closeTime: '20:00'),
      throwsStateError,
    );
    await expectLater(
      br.saveInvoicePrefix(prefix: 'EMP-'),
      throwsStateError,
    );
    await expectLater(
      br.reviewStaffTransfer(requestUid: stfReqUid, approve: true, note: 'Self'),
      throwsStateError,
    );
    await expectLater(
      br.confirmTransferDispatch(
        targetBranchCode: 'B35',
        itemSummary: 'Cake',
        qtyCount: 2,
      ),
      throwsStateError,
    );
    await expectLater(
      br.confirmTransferReceipt(transferUid: inbUid, receivedQty: 5, note: 'Self'),
      throwsStateError,
    );
  });
}
