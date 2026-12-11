import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/purchase/purchase_service.dart';
import 'package:app_kallah_pos/features/suppliers/suppliers_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<AppDatabase> _openPurchaseDb(
  Directory folder, {
  String fileName = 'purchase.db',
  int userId = 101,
  String roleCode = 'owner',
  List<String>? enabledPurchaseFeatures,
}) async {
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: path.join(folder.path, fileName),
    databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 11)),
    tenantUid: 'tenant-pur',
    branchUid: 'branch-pur',
    deviceId: 51,
    userId: userId,
  );
  await db.open();
  await db.upsertHostedBranch(
    hostedTenantUid: 'tenant-pur',
    hostedBranchUid: 'branch-pur',
    hostedBranchCode: 'B1',
    hostedBranchName: 'Main Bakery',
    hostedBusinessType: 'retail',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 51,
        'label': 'Owner Tab',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': userId,
      },
    ],
    users: [
      {
        'user_id': userId,
        'display_name': 'Actor $userId',
        'role_code': roleCode,
        'status': 'active',
      },
    ],
  );
  final purKeys = enabledPurchaseFeatures ?? PurchaseFunctionKeys.all;
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'purchase', 'title': 'Purchase', 'enabled': true},
      {'module_key': 'inventory', 'title': 'Inventory', 'enabled': true},
      {'module_key': 'suppliers', 'title': 'Suppliers', 'enabled': true},
      {'module_key': 'credit_dues', 'title': 'Credit & Dues', 'enabled': true},
    ],
    features: [
      for (final k in PurchaseFunctionKeys.all)
        {
          'module_key': 'purchase',
          'feature_key': k,
          'enabled': purKeys.contains(k),
        },
      for (final k in InventoryFunctionKeys.all)
        {'module_key': 'inventory', 'feature_key': k, 'enabled': true},
      for (final k in SuppliersFunctionKeys.all)
        {'module_key': 'suppliers', 'feature_key': k, 'enabled': true},
      for (final k in CreditDuesFunctionKeys.all)
        {'module_key': 'credit_dues', 'feature_key': k, 'enabled': true},
    ],
    assetModules: const [],
  );
  return db;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('PurchaseFunctionKeys covers all 20 unique canonical keys', () {
    expect(PurchaseFunctionKeys.all, hasLength(20));
    expect(PurchaseFunctionKeys.all.toSet(), hasLength(20));
  });

  test('full Purchase lifecycle: PR, PO amend/cancel, partial GRN, invoice additional charges, approval history & FK integrity', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_pur_e2e_');
    final db = await _openPurchaseDb(folder);
    try {
      final inv = InventoryService(db);
      final sup = SuppliersService(db);
      final pur = PurchaseService(db);

      await inv.saveUnit(unitCode: 'KG', unitName: 'Kilogram', decimalPrecision: 3);
      final itemId = await inv.saveProduct(
        itemCode: 'FLOUR-1',
        itemName: 'Refined Flour',
        unitCode: 'KG',
      );
      await inv.saveBranchPricing(
        itemId: itemId,
        costPricePaise: 5000,
        sellingPricePaise: 6500,
        reorderLevelMilli: 10000,
      );
      await sup.saveSupplier(
        name: 'Sri Amman Mills',
        phone: '+919876500011',
      );
      final initialSnap = await pur.load();
      expect(initialSnap.suppliers, hasLength(1));
      final supplierUid = initialSnap.suppliers.single['party_uid'] as String;
      final supplierId = initialSnap.suppliers.single['party_id'] as int;

      // 1. Purchase Request + Supervisor Approval
      final prUid = await pur.createPurchaseRequest(
        itemId: itemId,
        qtyMilli: 20000,
        reason: 'Low stock bakery flour',
      );
      await pur.reviewPurchaseRequest(
        prUid,
        expectedVersion: 1,
        approve: true,
        reason: 'Approved for weekly restock',
      );

      // 2. Purchase Order + Amend + second PO Cancel
      final poUid = await pur.createPurchaseOrder(
        supplierUid: supplierUid,
        notes: 'Order 20kg flour',
      );
      await pur.amendOrCancelOrder(
        poUid,
        expectedVersion: 1,
        reason: 'Adjusted quantity',
        updatedNote: 'Order 25kg flour urgent',
      );
      final cancelPoUid = await pur.createPurchaseOrder(
        supplierUid: supplierUid,
        notes: 'Duplicate draft order',
      );
      await pur.amendOrCancelOrder(
        cancelPoUid,
        expectedVersion: 1,
        reason: 'Duplicate PO removed',
        cancel: true,
      );

      // 3. GRN Draft + Partial Receipt Acceptance (accept 15kg of 20kg)
      final grnUid = await pur.postPurchaseReceipt(
        supplierId: supplierId,
        itemId: itemId,
        qtyMilli: 20000,
        unitCostPaise: 5000,
      );
      await pur.approveReceipt(
        grnUid,
        expectedVersion: 1,
        physicallyReceived: true,
        accept: true,
        acceptedMilli: 15000,
        reason: '5kg bag damaged, accepted 15kg',
      );

      // 4. Capture Supplier Invoice with Additional Charges (₹120 freight) + Post
      final invUid = await pur.captureInvoice(
        grnUid,
        supplierBillNumber: 'AMMAN-2026-009',
        additionalChargesPaise: 12000,
        chargeNote: 'Tempo delivery fee',
      );
      final prePostSnap = await pur.load();
      expect(prePostSnap.openOrderCount, 1); // 1 amended PO, 1 cancelled PO
      expect(prePostSnap.expectedReceiptsCount, 1); // 1 open PO
      expect(prePostSnap.invoiceExceptionCount, 2); // 1 draft invoice + 1 partial GRN

      await pur.approveInvoice(
        invUid,
        expectedVersion: 1,
        reason: 'Matched against GRN & freight receipt',
      );

      final finalSnap = await pur.load();
      // 15kg * ₹50 = ₹750 (75000 paise) + ₹120 (12000 paise) = ₹870 (87000 paise)
      expect(finalSnap.totalSpendPaise, 87000);
      expect(finalSnap.requests.single['state'], 'APPROVED');
      expect(finalSnap.approvalHistory.length, greaterThanOrEqualTo(3));

      final output = await pur.invoiceForOutput(finalSnap.purchases.single['purchase_id'] as int);
      expect(output.invoice['purchase_uid'], invUid);
      expect(output.invoice['total_paise'], 87000);
      expect(output.lines.single['line_total_paise'], 87000);
      expect(output.lines.single['qty_milli'], 15000);
      await expectLater(pur.invoiceForOutput(-1), throwsStateError);
      final raw = await db.open();
      final fkIssues = await raw.rawQuery('PRAGMA foreign_key_check');
      expect(fkIssues, isEmpty);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test('fail-closed feature gating and non-supervisor boundaries on Purchase', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_pur_gate_');
    final db = await _openPurchaseDb(
      folder,
      enabledPurchaseFeatures: [
        PurchaseFunctionKeys.overviewOpen,
        PurchaseFunctionKeys.createPurchaseRequest,
        PurchaseFunctionKeys.createPurchaseOrder,
        PurchaseFunctionKeys.createGoodsReceipt,
        PurchaseFunctionKeys.approveOrRejectReceipt,
        PurchaseFunctionKeys.captureSupplierInvoice,
      ],
    );
    try {
      final inv = InventoryService(db);
      final sup = SuppliersService(db);
      final pur = PurchaseService(db);
      await expectLater(pur.authorizeInvoiceOutput(), throwsStateError);
      await expectLater(pur.invoiceForOutput(1), throwsStateError);

      await inv.saveUnit(unitCode: 'PCS', unitName: 'Pieces', decimalPrecision: 0);
      final itemId = await inv.saveProduct(
        itemCode: 'BOX-1',
        itemName: 'Cake Box',
        unitCode: 'PCS',
      );
      await inv.saveBranchPricing(
        itemId: itemId,
        costPricePaise: 1000,
        sellingPricePaise: 1500,
      );
      await sup.saveSupplier(name: 'Pack Co', phone: '+919000011122');
      final snap0 = await pur.load();
      final supplierUid = snap0.suppliers.single['party_uid'] as String;
      final supplierId = snap0.suppliers.single['party_id'] as int;

      final prUid = await pur.createPurchaseRequest(
        itemId: itemId,
        qtyMilli: 10000,
        reason: 'Need boxes',
      );
      await expectLater(
        () => pur.reviewPurchaseRequest(
          prUid,
          expectedVersion: 1,
          approve: true,
          reason: 'Should fail without key',
        ),
        throwsStateError,
      );

      final poUid = await pur.createPurchaseOrder(
        supplierUid: supplierUid,
        notes: 'Initial PO',
      );
      await expectLater(
        () => pur.amendOrCancelOrder(
          poUid,
          expectedVersion: 1,
          reason: 'Should fail without key',
          cancel: true,
        ),
        throwsStateError,
      );

      final grnUid = await pur.postPurchaseReceipt(
        supplierId: supplierId,
        itemId: itemId,
        qtyMilli: 10000,
        unitCostPaise: 1000,
      );
      // Partial receipt blocked when partialReceiptStatus is revoked
      await expectLater(
        () => pur.approveReceipt(
          grnUid,
          expectedVersion: 1,
          physicallyReceived: true,
          acceptedMilli: 5000,
          reason: 'Partial blocked',
        ),
        throwsStateError,
      );
      // Full receipt succeeds
      await pur.approveReceipt(
        grnUid,
        expectedVersion: 1,
        physicallyReceived: true,
        reason: 'Full receipt OK',
      );
      // Additional charges blocked when captureAdditionalCharges is revoked
      await expectLater(
        () => pur.captureInvoice(
          grnUid,
          supplierBillNumber: 'BILL-001',
          additionalChargesPaise: 5000,
        ),
        throwsStateError,
      );

      final snap = await pur.load();
      expect(snap.openOrderCount, 0);
      expect(snap.expectedReceiptsCount, 0);
      expect(snap.invoiceExceptionCount, 0);
      expect(snap.approvalHistory, isEmpty);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });
}
