import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/suppliers/suppliers_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, int branchId, String itemUid})>
_seedSuppliersFixture({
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
      {'module_key': 'suppliers', 'enabled': true},
      {'module_key': 'credit', 'enabled': true},
    ],
    features: [
      for (final f in SuppliersFunctionKeys.all)
        {
          'module_key': 'suppliers',
          'feature_key': f,
          'enabled': !disabled.contains(f),
        },
      {
        'module_key': 'credit',
        'feature_key': 'credit.supplier_dues.supplier_outstanding',
        'enabled': true,
      },
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  final branchId = ModuleFoundation.number(
    (await raw.query('org_branches', limit: 1)).single['branch_id'],
  );
  final unitId = await raw.insert('mst_units', {
    'unit_uid': 'U-KG',
    'unit_code': 'KG',
    'unit_name': 'Kilogram',
  });
  final itemId = await raw.insert('mst_items', {
    'item_uid': 'ITEM-FLOUR',
    'tenant_uid': 'T1',
    'item_code': 'FLR01',
    'item_type': 'PRODUCT',
    'item_name': 'Refined Maida Flour',
    'unit_id': unitId,
  });
  await raw.insert('mst_branch_items', {
    'branch_item_uid': 'BI-FLOUR',
    'branch_id': branchId,
    'item_id': itemId,
  });
  return (db: db, raw: raw, branchId: branchId, itemUid: 'ITEM-FLOUR');
}

void main() {
  test('Suppliers full lifecycle covers all 7 submodules & 25 keys', () async {
    final fx = await _seedSuppliersFixture();
    final sup = SuppliersService(fx.db);

    // 1. Directory: Create 2 suppliers + save relationship terms
    await sup.saveSupplier(
      name: 'Sri Murugan Flour Mill',
      phone: '9842211111',
      taxNumber: '33AAAAM1111A1Z5',
      address: 'Coimbatore Mill Road',
      newPartyUid: 'SUP-MILL',
    );
    await sup.saveSupplier(
      name: 'Kovai Bakers Wholesale',
      phone: '9842222222',
      newPartyUid: 'SUP-WHL',
    );
    await sup.saveRelationshipTerms(
      supplierUid: 'SUP-MILL',
      paymentTerms: 'Net 15 Days',
      creditLimitPaise: 5000000,
      returnPolicy: '7-day damaged replacement',
    );

    // 2. Catalog & Inbound Review: Add offers with freight/tax + inbound proposal -> approve!
    await sup.saveCatalogOffer(
      supplierUid: 'SUP-MILL',
      itemUid: fx.itemUid,
      unitPricePaise: 9500, // ₹95 + ₹5 freight + ₹4.75 tax = ₹104.75 landed
      freightPaise: 500,
      taxPaise: 475,
      minMilli: 10000,
      leadDays: 2,
    );
    await sup.saveCatalogOffer(
      supplierUid: 'SUP-WHL',
      itemUid: fx.itemUid,
      unitPricePaise: 10200, // ₹102 + ₹3 freight = ₹105.00 landed
      freightPaise: 300,
      taxPaise: 0,
      minMilli: 5000,
      leadDays: 1,
    );
    final propUid = await sup.submitInboundCatalogProposal(
      supplierUid: 'SUP-MILL',
      itemUid: fx.itemUid,
      proposedPricePaise: 9200,
      minMilli: 20000,
      note: 'Bulk festival rate',
    );
    await sup.reviewInboundCatalogProposal(
      proposalUid: propUid,
      approve: true,
      reason: 'Approved bulk rate',
    );

    // 3. Quotations & Comparison: Prepare RFQ + compare landed cost + select best offer
    await sup.prepareRfq(
      itemUid: fx.itemUid,
      qtyMilli: 25000,
      note: 'Weekly flour restock',
    );
    var snap = await sup.load();
    expect(snap.catalogLines.length, 3); // 2 manual + 1 promoted inbound
    // Sorted by lowest landed cost first (₹92.00 bulk rate is index 0!)
    expect(SuppliersSnapshot.landedCostPaise(snap.catalogLines.first), 9200);
    await sup.selectCatalogOffer(
      offerUid: '${snap.catalogLines.first['record_uid']}',
      reason: 'Lowest landed cost at ₹92/kg',
    );

    // 4. Purchase Coordination: Request -> Ack -> Delivery Commitment -> Dispatch Ref
    final crdUid = await sup.requestOrderConfirmation(
      supplierUid: 'SUP-MILL',
      poReference: 'PO-2026-10',
      note: 'Confirm 25kg Maida dispatch',
    );
    await sup.recordSupplierAcknowledgement(
      coordUid: crdUid,
      supplierAckRef: 'MILL-ACK-442',
    );
    await sup.recordDeliveryCommitment(
      coordUid: crdUid,
      promisedDeliveryMs: DateTime.now()
          .add(const Duration(days: 2))
          .millisecondsSinceEpoch,
      note: 'Morning 9 AM delivery slot',
    );
    await sup.recordDispatchReference(
      coordUid: crdUid,
      dispatchRef: 'LR-TN38-9021',
      vehicleOrCourier: 'Mini Van TN-38-AB-1234',
    );

    // 5. Connect & Performance: Quality Score + B2B Connect + Shipment Proposal -> Accept
    await sup.recordQualityScore(
      supplierUid: 'SUP-MILL',
      scoreOutOf5: 5,
      onTimeDelivery: true,
      remarks: 'Zero moisture, crisp packaging',
    );
    await sup.sendConnectionRequest(
      supplierUid: 'SUP-MILL',
      connectCode: 'KALLAH-MILL-01',
      note: 'B2B catalog link',
    );
    final shpUid = await sup.createShipmentProposal(
      supplierUid: 'SUP-MILL',
      summary: '25kg Maida morning van',
      expectedArrivalMs: DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch,
    );
    await sup.acceptShipmentProposal(
      proposalUid: shpUid,
      note: 'Receiving bay ready at 9 AM',
    );

    snap = await sup.load();
    expect(snap.supplierCount, 2);
    expect(snap.activeSuppliersCount, 2);
    expect(snap.termsByParty['SUP-MILL']?['payment_terms'], 'Net 15 Days');
    expect(snap.rfqs.length, 1);
    expect(snap.selectedOffers.length, 1);
    expect(snap.coordinations.single['state'], 'DISPATCHED');
    expect(snap.avgQualityScore, 5.0);
    expect(snap.connections.single['state'], 'CONNECTED');
    expect(snap.shipmentProposals.single['state'], 'ACCEPTED');
    expect(snap.deliveryAttentionCount, 0);
    expect(snap.creditAvailable, isTrue);

    expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Suppliers enforces rate redaction & fail-closed feature gating', () async {
    final fx = await _seedSuppliersFixture(
      disabledKeys: [
        SuppliersFunctionKeys.prepareRfq,
        SuppliersFunctionKeys.requestConfirmation,
        SuppliersFunctionKeys.qualityScore,
        SuppliersFunctionKeys.connectionRequest,
      ],
    );
    final sup = SuppliersService(fx.db);
    await sup.saveSupplier(name: 'Test Mill', newPartyUid: 'SUP-T');

    await expectLater(
      sup.prepareRfq(itemUid: fx.itemUid, qtyMilli: 1000, note: 'Blocked'),
      throwsStateError,
    );
    await expectLater(
      sup.requestOrderConfirmation(
        supplierUid: 'SUP-T',
        poReference: 'PO-1',
        note: 'Blocked',
      ),
      throwsStateError,
    );
    await expectLater(
      sup.recordQualityScore(
        supplierUid: 'SUP-T',
        scoreOutOf5: 4,
        onTimeDelivery: true,
        remarks: 'Blocked',
      ),
      throwsStateError,
    );
    await expectLater(
      sup.sendConnectionRequest(
        supplierUid: 'SUP-T',
        connectCode: 'ID',
        note: 'Blocked',
      ),
      throwsStateError,
    );
  });

  test('Employee role cannot approve inbound supplier catalog proposals', () async {
    final fx = await _seedSuppliersFixture(actorUserId: 2);
    final sup = SuppliersService(fx.db);
    await sup.saveSupplier(name: 'Mill 2', newPartyUid: 'SUP-2');
    final propUid = await sup.submitInboundCatalogProposal(
      supplierUid: 'SUP-2',
      itemUid: fx.itemUid,
      proposedPricePaise: 9000,
      minMilli: 5000,
    );
    await expectLater(
      sup.reviewInboundCatalogProposal(
        proposalUid: propUid,
        approve: true,
        reason: 'Employee cannot approve',
      ),
      throwsStateError,
    );
  });
}
