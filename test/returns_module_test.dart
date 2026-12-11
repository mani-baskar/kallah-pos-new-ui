import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/returns/returns_service.dart';
import 'package:app_kallah_pos/features/suppliers/suppliers_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, int branchId, int saleId, int saleLineId, int item1Id, int item2Id, String supplierUid})>
_seedReturnsFixture() async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 41,
    userId: 1,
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
        'assigned_user_id': 1,
      },
    ],
    users: [
      {
        'user_id': 1,
        'display_name': 'Owner',
        'role_code': 'owner',
        'status': 'active',
      },
    ],
  );
  await db.applySystemCatalog(
    modules: [
      for (final m in const [
        'returns',
        'sales',
        'inventory',
        'customers',
        'suppliers',
      ])
        {'module_key': m, 'enabled': true},
    ],
    features: [
      for (final f in ReturnsFunctionKeys.all)
        {'module_key': 'returns', 'feature_key': f, 'enabled': true},
      {
        'module_key': 'sales',
        'feature_key': 'sales.history.preserve_invoice_snapshot',
        'enabled': true,
      },
      {
        'module_key': 'inventory',
        'feature_key': InventoryFunctionKeys.productsLookup,
        'enabled': true,
      },
      {
        'module_key': 'inventory',
        'feature_key': InventoryFunctionKeys.ledgerRecordSaleReturn,
        'enabled': true,
      },
      {
        'module_key': 'customers',
        'feature_key': 'customers.customer_directory.add_customer',
        'enabled': true,
      },
      {
        'module_key': 'suppliers',
        'feature_key': 'suppliers.supplier_directory.create_supplier',
        'enabled': true,
      },
      {
        'module_key': 'suppliers',
        'feature_key': 'suppliers.supplier_directory.search_supplier',
        'enabled': true,
      },
    ],
    assetModules: [],
  );
  final raw = await db.open();
  final now = DateTime.now().millisecondsSinceEpoch;
  final branchId = ModuleFoundation.number(
    (await raw.query('org_branches', limit: 1)).single['branch_id'],
  );

  final custId = await CustomersService(db).saveCustomer(
    name: 'Ravi Kumar',
    newPartyUid: 'CUST-RAVI',
  );
  await SuppliersService(db).saveSupplier(
    name: 'Sri Murugan Flour Mill',
    newPartyUid: 'SUP-MILL',
  );

  final unitId = await raw.insert('mst_units', {
    'unit_uid': 'U-PCS',
    'unit_code': 'PCS',
    'unit_name': 'Piece',
    'decimal_precision': 0,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });
  final item1Id = await raw.insert('mst_items', {
    'item_uid': 'ITEM-BUN',
    'tenant_uid': 'T1',
    'item_code': 'PRD001',
    'item_type': 'PRODUCT',
    'item_name': 'Butter Bun',
    'unit_id': unitId,
    'is_active': 1,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });
  await raw.insert('mst_branch_items', {
    'branch_item_uid': 'BI-BUN',
    'branch_id': branchId,
    'item_id': item1Id,
    'selling_price_paise': 1500,
    'cost_price_paise': 900,
    'is_available': 1,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });
  final item2Id = await raw.insert('mst_items', {
    'item_uid': 'ITEM-BISC',
    'tenant_uid': 'T1',
    'item_code': 'PRD002',
    'item_type': 'PRODUCT',
    'item_name': 'Ghee Biscuit',
    'unit_id': unitId,
    'is_active': 1,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });
  await raw.insert('mst_branch_items', {
    'branch_item_uid': 'BI-BISC',
    'branch_id': branchId,
    'item_id': item2Id,
    'selling_price_paise': 4500,
    'cost_price_paise': 2800,
    'is_available': 1,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });

  // Seed opening stock: 20 Butter Bun, 10 Ghee Biscuit
  await raw.insert('inv_stock_movements', {
    'movement_uid': 'OPEN-BUN',
    'branch_id': branchId,
    'item_id': item1Id,
    'reason': 'OPENING',
    'qty_delta_milli': 20000,
    'movement_at_ms': now,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });
  await raw.insert('inv_stock_movements', {
    'movement_uid': 'OPEN-BISC',
    'branch_id': branchId,
    'item_id': item2Id,
    'reason': 'OPENING',
    'qty_delta_milli': 10000,
    'movement_at_ms': now,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });

  // Posted Sale: 4 x Butter Bun @ ₹15 = ₹60.00
  final saleId = await raw.insert('pos_sales', {
    'sale_uid': 'SALE-100',
    'branch_id': branchId,
    'customer_id': custId,
    'sale_no': 'POS-1001',
    'status': 'POSTED',
    'sub_total_paise': 6000,
    'discount_paise': 0,
    'tax_paise': 0,
    'total_paise': 6000,
    'created_at_ms': now,
    'posted_at_ms': now,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });
  final saleLineId = await raw.insert('pos_sale_lines', {
    'sale_line_uid': 'SL-100-1',
    'sale_id': saleId,
    'line_no': 1,
    'item_id': item1Id,
    'item_name_snapshot': 'Butter Bun',
    'unit_code_snapshot': 'PCS',
    'qty_milli': 4000,
    'unit_price_paise': 1500,
    'discount_paise': 0,
    'tax_paise': 0,
    'line_total_paise': 6000,
    'last_updated': now,
    'row_version': 1,
    'sync_status': 'SYNCED',
  });

  return (
    db: db,
    raw: raw,
    branchId: branchId,
    saleId: saleId,
    saleLineId: saleLineId,
    item1Id: item1Id,
    item2Id: item2Id,
    supplierUid: 'SUP-MILL',
  );
}

void main() {
  group('ReturnsService helpers', () {
    test('shortReturnCode formats memorable max-5-char code', () {
      expect(
        ReturnsService.shortReturnCode({'return_id': 1, 'return_no': 'RET001'}),
        'R0001',
      );
      expect(
        ReturnsService.shortReturnCode({'return_id': 123456}),
        '23456',
      );
      final fallback = ReturnsService.shortReturnCode({'return_no': 'RET009'});
      expect(fallback.length, lessThanOrEqualTo(5));
      expect(fallback.startsWith('R'), isTrue);
    });

    test('calculateExchangeDifference computes upgrade, equal & refund delta', () {
      final upgrade = ReturnsService.calculateExchangeDifference(
        returnValuePaise: 1500,
        replacementUnitPricePaise: 4500,
        replacementQtyMilli: 1000,
      );
      expect(upgrade.replacementTotalPaise, 4500);
      expect(upgrade.netDeltaPaise, 3000);

      final equal = ReturnsService.calculateExchangeDifference(
        returnValuePaise: 2000,
        replacementUnitPricePaise: 2000,
        replacementQtyMilli: 1000,
      );
      expect(equal.netDeltaPaise, 0);

      final refundDue = ReturnsService.calculateExchangeDifference(
        returnValuePaise: 4500,
        replacementUnitPricePaise: 1500,
        replacementQtyMilli: 2000,
      );
      expect(refundDue.replacementTotalPaise, 3000);
      expect(refundDue.netDeltaPaise, -1500);
    });
  });

  group('Returns & Refunds end-to-end lifecycle', () {
    test(
      'Partial return -> Owner approve -> SELLABLE restock -> Cash + UPI refund & cap guard -> Exchange -> Damaged supplier return & dispatch',
      () async {
        final f = await _seedReturnsFixture();
        final svc = ReturnsService(f.db);

        // 1. Partial return #1: 2 of 4 Butter Bun (₹30)
        await svc.postSaleReturn(
          saleId: f.saleId,
          refundPaise: 3000,
          method: 'CASH',
          reason: 'Extra buns not needed',
          quantitiesBySaleLine: {f.saleLineId: 2000},
          requestUid: 'ret-1',
        );

        // Owner self-approval succeeds (audit-tagged decided_by passes SQLite CHECK)
        await svc.reviewReturn(
          'ret-1',
          approve: true,
          expectedVersion: 1,
          reason: 'Verified bill and customer',
        );

        // Inspect SELLABLE -> restocks +2 Butter Bun into Inventory!
        await svc.inspectReturn(
          'ret-1',
          condition: 'SELLABLE',
          physicallyReceived: true,
          reason: 'Fresh sealed pack',
        );

        Future<int> stockOf(int itemId) async => ModuleFoundation.number(
          (await f.raw.rawQuery(
            'SELECT COALESCE(SUM(qty_delta_milli),0) AS q FROM inv_stock_movements WHERE branch_id=? AND item_id=?',
            [f.branchId, itemId],
          )).single['q'],
        );

        expect(await stockOf(f.item1Id), 22000); // 20 + 2 restocked!

        // Process split refund: ₹15 CASH (CONFIRMED) + ₹15 UPI (PENDING -> CONFIRMED)
        await svc.processRefund(
          returnUid: 'ret-1',
          amountPaise: 1500,
          method: 'CASH',
          reason: 'Partial cash refund',
        );
        await svc.processRefund(
          returnUid: 'ret-1',
          amountPaise: 1500,
          method: 'UPI',
          referenceCode: 'UTR12345',
        );

        // Over-refund guard MUST reject any further payout on ret-1!
        await expectLater(
          svc.processRefund(
            returnUid: 'ret-1',
            amountPaise: 100,
            method: 'CASH',
          ),
          throwsStateError,
        );

        // Confirm pending UPI refund
        var snap = await svc.load();
        final pendingUpi = snap.refunds.firstWhere(
          (r) => r['method'] == 'UPI',
        );
        expect(pendingUpi['payment_status'], 'PENDING');
        await svc.confirmRefundPayment(
          paymentUid: '${pendingUpi['payment_uid']}',
          referenceCode: 'UTR-CONFIRMED-99',
        );
        snap = await svc.load();
        expect(snap.totalRefundedPaise, 3000);
        expect(snap.pendingRefundPaise, 0);

        // 2. Partial return #2: 1 of remaining 2 Butter Bun (₹15) -> DAMAGED + Exchange for 1 Ghee Biscuit (₹45, customer pays ₹30)
        await svc.postSaleReturn(
          saleId: f.saleId,
          refundPaise: 1500,
          method: 'CASH',
          reason: 'Crushed bun',
          quantitiesBySaleLine: {f.saleLineId: 1000},
          requestUid: 'ret-2',
        );
        await svc.reviewReturn(
          'ret-2',
          approve: true,
          expectedVersion: 1,
          reason: 'Approved exchange',
        );
        // Inspect DAMAGED -> MUST NOT increase sellable stock!
        await svc.inspectReturn(
          'ret-2',
          condition: 'DAMAGED',
          physicallyReceived: true,
          reason: 'Crushed packaging',
        );
        expect(await stockOf(f.item1Id), 22000); // Unchanged!

        // Post Exchange for 1 Ghee Biscuit (₹45) -> customer pays ₹30 delta, Ghee Biscuit stock 10 -> 9
        final exQuote = await svc.postReplacement(
          returnUid: 'ret-2',
          replacementItemId: f.item2Id,
          replacementQtyMilli: 1000,
          reason: 'Customer upgraded to Ghee Biscuit',
        );
        expect(exQuote.netDeltaPaise, 3000);
        expect(await stockOf(f.item2Id), 9000); // 10 - 1 replacement!

        // 3. Supplier Return Escalation -> Dispatch -> Credit Note Applied
        await svc.createSupplierReturnHandoff(
          returnUid: 'ret-2',
          supplierUid: f.supplierUid,
          amountPaise: 1500,
          reason: 'Supplier transit damage',
        );
        snap = await svc.load();
        expect(snap.supplierReturns, hasLength(1));
        final supRetUid = '${snap.supplierReturns.single['record_uid']}';
        await svc.dispatchSupplierReturn(
          stepUid: supRetUid,
          itemId: f.item1Id,
          qtyMilli: 1000,
          reason: 'Sent back on supplier van',
        );
        expect(await stockOf(f.item1Id), 21000); // 22 - 1 dispatched!
        await svc.applySupplierCreditAdjustment(
          stepUid: supRetUid,
          creditNoteRef: 'SCN-2026-01',
          reason: 'Supplier issued credit note',
        );

        // 4. Final return #3: last 1 Butter Bun (₹15) -> Reject (VOID)
        await svc.postSaleReturn(
          saleId: f.saleId,
          refundPaise: 1500,
          method: 'CASH',
          reason: 'Test reject',
          quantitiesBySaleLine: {f.saleLineId: 1000},
          requestUid: 'ret-3',
        );
        await svc.reviewReturn(
          'ret-3',
          approve: false,
          expectedVersion: 1,
          reason: 'Outside policy',
        );

        // Verify Overview KPIs, Audit Trail & FK integrity
        final finalSnap = await svc.load();
        expect(finalSnap.todayReturnCount, 3);
        expect(finalSnap.approvedReturnValuePaise, 4500); // ret-1 + ret-2
        expect(finalSnap.exchanges, hasLength(1));
        expect(finalSnap.auditTrail, hasLength(3));
        expect(
          finalSnap.supplierReturns.single['state'],
          'CREDIT_APPLIED',
        );
        final csv = await svc.exportReturnHistoryCsv();
        expect(csv, contains('ReturnCode,ReturnNo,BillCode,Status'));
        expect(csv, contains('RA0001'));
        expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        await f.raw.close();
      },
    );
  });
}
