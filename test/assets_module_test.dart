import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/assets/assets_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<
  ({
    AppDatabase db,
    Database raw,
    int branchId,
    String ownerUid,
    String staffUid,
    String supplierUid,
  })
>
_seedAssetsFixture({List<String>? disabledKeys, int actorUserId = 1}) async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 81,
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
        'device_id': 81,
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
        'display_name': 'Suresh Technician',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'assets', 'enabled': true},
    ],
    features: [
      for (final f in AssetsFunctionKeys.all)
        {
          'module_key': 'assets',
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
  const supplierUid = 'sup-oven-01';
  await raw.insert('mst_parties', {
    'party_uid': supplierUid,
    'tenant_uid': 'T1',
    'branch_id': branchId,
    'party_type': 'SUPPLIER',
    'party_name': 'Apex Bakery Equipments',
    'phone': '9842299001',
    'is_active': 1,
  });
  final users = await raw.query('org_users', orderBy: 'user_id ASC');
  return (
    db: db,
    raw: raw,
    branchId: branchId,
    ownerUid: '${users[0]['user_uid']}',
    staffUid: '${users[1]['user_uid']}',
    supplierUid: supplierUid,
  );
}

void main() {
  test(
    'Assets full lifecycle covers all 7 submodules & 40 canonical keys',
    () async {
      final fx = await _seedAssetsFixture();
      final svc = AssetsService(fx.db);

      // Verify all 40 keys are enabled for owner
      var snap = await svc.load();
      expect(AssetsFunctionKeys.all, hasLength(40));
      for (final key in AssetsFunctionKeys.all) {
        expect(snap.policy.can(key), isTrue, reason: 'Expected $key enabled');
      }
      expect(snap.suppliers, hasLength(1));

      // 1. Register asset with purchase reference & supplier reference
      final assetUid = await svc.saveAsset(
        name: 'Deck Bakery Oven 2-Tier',
        resourceType: 'EQUIPMENT',
        details: 'Gas + Electric 2-deck commercial oven',
        purchaseCostPaise: 8500000, // ₹85,000
        purchaseRef: 'PO-2026-0042',
        supplierUid: fx.supplierUid,
      );
      snap = await svc.load();
      expect(snap.assets, hasLength(1));
      expect(snap.activeAssetsCount, 1);
      expect(snap.healthPercent, 100);
      final details = AssetsSnapshot.parseDetails(snap.assets.single);
      expect(details['purchase_ref'], 'PO-2026-0042');
      expect(details['supplier_uid'], fx.supplierUid);

      // 2. Assignments: assign -> return -> transfer request + approve -> offboarding clearance
      await svc.assignCustodian(
        assetUid: assetUid,
        custodianUid: fx.staffUid,
        note: 'Main baking station custodian',
      );
      snap = await svc.load();
      expect(snap.currentCustodianUid(assetUid), fx.staffUid);

      await svc.returnAsset(
        assetUid: assetUid,
        conditionNote: 'Returned clean after morning shift',
      );
      snap = await svc.load();
      expect(snap.currentCustodianUid(assetUid), isNull);

      final transferUid = await svc.requestInterBranchTransfer(
        assetUid: assetUid,
        targetBranchCode: 'B35',
        reason: 'Festival demand backup',
      );
      await svc.reviewInterBranchTransfer(
        requestUid: transferUid,
        approve: true,
        note: 'Approved for 1-week dispatch',
      );
      await svc.recordOffboardingClearance(
        assetUid: assetUid,
        staffUid: fx.staffUid,
        note: 'All baking tools cleared on handover',
      );
      snap = await svc.load();
      expect(snap.transferRequests, hasLength(1));
      expect(snap.transferRequests.single['state'], 'APPROVED');

      // 3. Maintenance: fault (OOS + auto alert) -> work order -> preventive -> assign tech -> complete (restores ACTIVE) -> charge/expense/parts
      final faultUid = await svc.reportFault(
        assetUid: assetUid,
        faultSummary: 'Bottom deck thermostat drift',
        markOutOfService: true,
      );
      snap = await svc.load();
      expect(snap.outOfServiceCount, 1);
      expect(snap.healthPercent, 0);
      expect(snap.alerts, hasLength(1));

      final woUid = await svc.scheduleMaintenance(
        assetUid: assetUid,
        title: 'Replace thermostat & calibrate probe',
        costPaise: 250000,
        inDays: 2,
      );
      await svc.createPreventivePlan(
        assetUid: assetUid,
        planTitle: 'Quarterly burner cleaning',
        intervalDays: 90,
      );
      await svc.assignTechnician(jobUid: faultUid, technicianUid: fx.staffUid);
      await svc.completeJobWithDowntime(
        jobUid: faultUid,
        downtimeMinutes: 45,
        completionNote: 'Thermostat calibrated and tested at 220C',
      );
      snap = await svc.load();
      expect(snap.outOfServiceCount, 0);
      expect(snap.activeAssetsCount, 1);
      expect(snap.healthPercent, 100);
      expect(snap.openJobsCount, 2); // work order + preventive still open

      await svc.recordMaintenanceChargeSource(
        assetUid: assetUid,
        chargeSource: 'BRANCH_EXPENSE',
        amountPaise: 150000, // ₹1,500
        note: 'Emergency technician visit charge',
      );
      await svc.handoffMaintenanceExpense(
        assetUid: assetUid,
        amountPaise: 250000, // ₹2,500
        expenseRef: 'EXP-AST-01',
        jobUid: woUid,
      );
      await svc.handoffPartsFromInventory(
        assetUid: assetUid,
        partSummary: 'Digital Thermostat Sensor x1',
        costPaise: 120000, // ₹1,200
      );

      // 4. Warranty & AMC: add AMC -> verify COVERED -> warranty claim -> renew +1yr
      final amcUid = await svc.saveAgreement(
        assetUid: assetUid,
        agreementKind: 'AMC',
        durationMonths: 12,
        costPaise: 600000, // ₹6,000
        contractRef: 'AMC-OVEN-2026',
        supplierUid: fx.supplierUid,
      );
      snap = await svc.load();
      expect(snap.coverageStatus(assetUid), 'COVERED (AMC)');
      expect(snap.warrantyAmcContracts, hasLength(1));

      await svc.createWarrantyClaim(
        assetUid: assetUid,
        claimRef: 'CLM-2026-09',
        claimAmountPaise: 250000,
        issueNote: 'Thermostat failure covered under AMC parts',
      );
      await svc.recordAmcRenewalDecision(agreementUid: amcUid, renew: true);
      snap = await svc.load();
      expect(snap.warrantyAmcContracts.single['state'], 'RENEWED');

      // 5. Lifecycle: depreciation -> TCO check -> replacement approve -> retirement approve (RETIRED) -> sale handoff (SOLD)
      await svc.saveDepreciationPolicy(
        assetUid: assetUid,
        costPaise: 8500000,
        residualPaise: 1000000,
        usefulMonths: 60,
      );
      snap = await svc.load();
      expect(snap.depreciationPolicies, hasLength(1));
      // TCO = 85,000 (purchase) + 6,000 (AMC) + 1,500 (charge) + 2,500 (expense) + 1,200 (parts) = 96,200 = 9620000 paise
      expect(snap.totalOwnershipCostPaise(assetUid), 9620000);

      final repUid = await svc.requestLifecycleAction(
        assetUid: assetUid,
        kind: 'REPLACEMENT',
        reason: 'Upgrade to 3-tier rotary oven next year',
        estimatedPaise: 12000000,
      );
      await svc.reviewLifecycleRequest(
        requestUid: repUid,
        kind: 'REPLACEMENT',
        approve: true,
        note: 'Planned for Q4 capex',
      );

      final retUid = await svc.requestLifecycleAction(
        assetUid: assetUid,
        kind: 'RETIREMENT',
        reason: 'End of baking line rotation',
      );
      await svc.reviewLifecycleRequest(
        requestUid: retUid,
        kind: 'RETIREMENT',
        approve: true,
        note: 'Approved retirement',
      );
      snap = await svc.load();
      expect(snap.assets.single['status'], 'RETIRED');
      expect(snap.lifecycleRequests, hasLength(2));

      // 6. Alerts & Notifications: raise OOS -> acknowledge -> local notification handoff
      final oosUid = await svc.raiseOutOfServiceAlert(
        assetUid: assetUid,
        message: 'Gas line isolated prior to disposal',
      );
      await svc.acknowledgeAlert(
        assetUid: assetUid,
        alertSourceUid: oosUid,
        note: 'Verified safe and tagged out',
      );
      await svc.handoffLocalNotification(
        assetUid: assetUid,
        title: 'Oven AST001 tagged for buyer pickup',
      );
      snap = await svc.load();
      expect(snap.acknowledgedAlertUids, contains(oosUid));

      // Finally complete sale handoff -> status SOLD
      await svc.recordAssetSaleHandoff(
        assetUid: assetUid,
        buyerName: 'Sri Murugan Bakers',
        saleAmountPaise: 3200000,
        refNote: 'SALE-INV-01',
      );
      snap = await svc.load();
      expect(snap.assets.single['status'], 'SOLD');

      // 7. Database FK integrity check must be completely clean
      final fkViolations = await fx.raw.rawQuery('PRAGMA foreign_key_check');
      expect(fkViolations, isEmpty);
    },
  );

  test('Assets fail-closed feature gating blocks disabled canonical keys', () async {
    final fx = await _seedAssetsFixture(
      disabledKeys: const [
        AssetsFunctionKeys.registerCreate,
        AssetsFunctionKeys.purchaseReference,
        AssetsFunctionKeys.supplierReference,
        AssetsFunctionKeys.assignCustodian,
        AssetsFunctionKeys.warrantyCreate,
        AssetsFunctionKeys.depreciationPolicy,
        AssetsFunctionKeys.assetSaleHandoff,
      ],
    );
    final svc = AssetsService(fx.db);

    await expectLater(
      svc.saveAsset(name: 'Blocked Mixer'),
      throwsStateError,
    );

    // Seed an asset directly so downstream gated actions can be verified fail-closed
    await fx.raw.insert('biz_resources', {
      'resource_uid': 'ast-gated-1',
      'branch_id': fx.branchId,
      'resource_type': 'ASSET',
      'resource_code': 'AST901',
      'resource_name': 'Seeded Mixer',
      'status': 'ACTIVE',
      'details_json': '{}',
    });

    await expectLater(
      svc.assignCustodian(assetUid: 'ast-gated-1', custodianUid: fx.staffUid),
      throwsStateError,
    );
    await expectLater(
      svc.saveAgreement(
        assetUid: 'ast-gated-1',
        agreementKind: 'AMC',
        durationMonths: 12,
        costPaise: 100000,
        contractRef: 'AMC-BLK',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.saveDepreciationPolicy(
        assetUid: 'ast-gated-1',
        costPaise: 1000000,
        residualPaise: 100000,
        usefulMonths: 24,
      ),
      throwsStateError,
    );
    await expectLater(
      svc.recordAssetSaleHandoff(
        assetUid: 'ast-gated-1',
        buyerName: 'Buyer',
        saleAmountPaise: 200000,
        refNote: 'SALE-BLK',
      ),
      throwsStateError,
    );
  });

  test('Non-supervisor employee enforces Assets role boundaries', () async {
    final fx = await _seedAssetsFixture(actorUserId: 2);
    final svc = AssetsService(fx.db);

    // Seed one asset + one AMC directly for testing employee operations
    final now = DateTime.now().millisecondsSinceEpoch;
    await fx.raw.insert('biz_resources', {
      'resource_uid': 'ast-emp-1',
      'branch_id': fx.branchId,
      'resource_type': 'EQUIPMENT',
      'resource_code': 'AST101',
      'resource_name': 'Spiral Dough Mixer',
      'status': 'ACTIVE',
      'details_json': '{}',
    });
    await fx.raw.insert('ops_asset_agreements', {
      'branch_id': fx.branchId,
      'record_uid': 'agr-emp-1',
      'resource_uid': 'ast-emp-1',
      'agreement_kind': 'AMC',
      'start_ms': now,
      'end_ms': now + (365 * 86400000),
      'cost_paise': 300000,
      'useful_months': 12,
      'contract_ref': 'AMC-EMP',
      'state': 'ACTIVE',
      'record_version': 1,
      'modified_at_ms': now,
    });

    // Allowed non-supervisor operational actions
    await svc.returnAsset(
      assetUid: 'ast-emp-1',
      conditionNote: 'Cleaned after dough batch',
    );
    final trUid = await svc.requestInterBranchTransfer(
      assetUid: 'ast-emp-1',
      targetBranchCode: 'B36',
      reason: 'Short-term support',
    );
    final faultUid = await svc.reportFault(
      assetUid: 'ast-emp-1',
      faultSummary: 'Belt slipping under heavy load',
    );
    await svc.scheduleMaintenance(
      assetUid: 'ast-emp-1',
      title: 'Tighten drive belt',
    );
    await svc.completeJobWithDowntime(
      jobUid: faultUid,
      downtimeMinutes: 20,
      completionNote: 'Belt tightened',
    );
    await svc.handoffPartsFromInventory(
      assetUid: 'ast-emp-1',
      partSummary: 'V-Belt B42',
      costPaise: 45000,
    );
    await svc.createWarrantyClaim(
      assetUid: 'ast-emp-1',
      claimRef: 'CLM-EMP-1',
      claimAmountPaise: 45000,
      issueNote: 'Belt tensioner wear',
    );
    final lcUid = await svc.requestLifecycleAction(
      assetUid: 'ast-emp-1',
      kind: 'REPLACEMENT',
      reason: 'Motor overheating frequently',
    );
    final oosUid = await svc.raiseOutOfServiceAlert(
      assetUid: 'ast-emp-1',
      message: 'Safety guard loose',
    );
    await svc.acknowledgeAlert(
      assetUid: 'ast-emp-1',
      alertSourceUid: oosUid,
      note: 'Technician notified',
    );
    await svc.handoffLocalNotification(
      assetUid: 'ast-emp-1',
      title: 'Mixer safety check needed',
    );

    // Supervisor-only actions MUST be blocked for employee
    await expectLater(
      svc.saveAsset(name: 'Unauthorized Oven'),
      throwsStateError,
    );
    await expectLater(
      svc.assignCustodian(assetUid: 'ast-emp-1', custodianUid: fx.staffUid),
      throwsStateError,
    );
    await expectLater(
      svc.reviewInterBranchTransfer(
        requestUid: trUid,
        approve: true,
        note: 'Self approve',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.recordOffboardingClearance(
        assetUid: 'ast-emp-1',
        staffUid: fx.staffUid,
        note: 'Clearance',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.createPreventivePlan(
        assetUid: 'ast-emp-1',
        planTitle: 'Monthly grease',
        intervalDays: 30,
      ),
      throwsStateError,
    );
    await expectLater(
      svc.assignTechnician(jobUid: faultUid, technicianUid: fx.staffUid),
      throwsStateError,
    );
    await expectLater(
      svc.recordMaintenanceChargeSource(
        assetUid: 'ast-emp-1',
        chargeSource: 'AMC',
        amountPaise: 10000,
        note: 'Charge',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.handoffMaintenanceExpense(
        assetUid: 'ast-emp-1',
        amountPaise: 10000,
        expenseRef: 'EXP-NO',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.saveAgreement(
        assetUid: 'ast-emp-1',
        agreementKind: 'WARRANTY',
        durationMonths: 12,
        costPaise: 0,
        contractRef: 'WAR-NO',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.recordAmcRenewalDecision(agreementUid: 'agr-emp-1', renew: true),
      throwsStateError,
    );
    await expectLater(
      svc.saveDepreciationPolicy(
        assetUid: 'ast-emp-1',
        costPaise: 500000,
        residualPaise: 50000,
        usefulMonths: 36,
      ),
      throwsStateError,
    );
    await expectLater(
      svc.reviewLifecycleRequest(
        requestUid: lcUid,
        kind: 'REPLACEMENT',
        approve: true,
        note: 'Self approve',
      ),
      throwsStateError,
    );
    await expectLater(
      svc.recordAssetSaleHandoff(
        assetUid: 'ast-emp-1',
        buyerName: 'Scrap Dealer',
        saleAmountPaise: 100000,
        refNote: 'SALE-NO',
      ),
      throwsStateError,
    );
  });
}
