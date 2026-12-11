import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/orders/orders_service.dart';
import 'package:app_kallah_pos/features/sales/sales_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<AppDatabase> _openOrdersDb(
  Directory folder, {
  String fileName = 'orders.db',
  List<String>? enabledOrderFeatures,
}) async {
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: path.join(folder.path, fileName),
    databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 21)),
    tenantUid: 'tenant-ord',
    branchUid: 'branch-ord',
    deviceId: 61,
    userId: 111,
  );
  await db.open();
  await db.upsertHostedBranch(
    hostedTenantUid: 'tenant-ord',
    hostedBranchUid: 'branch-ord',
    hostedBranchCode: 'B1',
    hostedBranchName: 'Cafe Branch',
    hostedBusinessType: 'restaurant',
  );
  await db.applySystemRoster(
    devices: const [
      {
        'device_id': 61,
        'label': 'Waiter Tab',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': 111,
      },
    ],
    users: const [
      {
        'user_id': 111,
        'display_name': 'Owner',
        'role_code': 'owner',
        'status': 'active',
      },
    ],
  );
  final keys = enabledOrderFeatures ?? OrdersFunctionKeys.all;
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'orders', 'title': 'Orders', 'enabled': true},
      {'module_key': 'sales', 'title': 'Sales', 'enabled': true},
      {'module_key': 'inventory', 'title': 'Inventory', 'enabled': true},
      {'module_key': 'customers', 'title': 'Customers', 'enabled': true},
    ],
    features: [
      for (final k in OrdersFunctionKeys.all)
        {'module_key': 'orders', 'feature_key': k, 'enabled': keys.contains(k)},
      for (final k in SalesFunctionKeys.all)
        {'module_key': 'sales', 'feature_key': k, 'enabled': true},
      for (final k in InventoryFunctionKeys.all)
        {'module_key': 'inventory', 'feature_key': k, 'enabled': true},
      for (final k in CustomersFunctionKeys.all)
        {'module_key': 'customers', 'feature_key': k, 'enabled': true},
    ],
    assetModules: const [],
  );
  return db;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('OrdersFunctionKeys covers all 28 unique canonical keys', () {
    expect(OrdersFunctionKeys.all, hasLength(28));
    expect(OrdersFunctionKeys.all.toSet(), hasLength(28));
  });

  test('full Orders lifecycle: tables, reservations, dine-in/delivery/instructions, KOT, waiter, transfer, merge, billing & history', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_ord_e2e_');
    final db = await _openOrdersDb(folder);
    try {
      final inv = InventoryService(db);
      final cust = CustomersService(db);
      final ord = OrdersService(db);
      final sales = SalesService(db);

      await inv.saveUnit(unitCode: 'PCS', unitName: 'Pieces', decimalPrecision: 0);
      final itemId = await inv.saveProduct(itemName: 'Masala Dosa', unitCode: 'PCS');
      await inv.saveBranchPricing(
        itemId: itemId,
        sellingPricePaise: 9000,
        costPricePaise: 4000,
        isAvailable: true,
        openingQtyMilli: 50000,
      );
      final custId = await cust.saveCustomer(name: 'Karthik', phone: '9876500123');

      // 1. Tables & Reservations
      await ord.saveTable(name: 'Table 1', capacity: 4, area: 'Main Hall', active: true);
      await ord.saveTable(name: 'Table 2', capacity: 6, area: 'Garden', active: true);
      var snap = await ord.load();
      expect(snap.tables, hasLength(2));
      final t1 = OrdersService.number(snap.tables[0]['resource_id']);
      final t2 = OrdersService.number(snap.tables[1]['resource_id']);

      final resUid = await ord.saveTableReservation(
        tableId: t2,
        guestName: 'Karthik Family',
        partySize: 5,
        reservedForMs: DateTime.now().toUtc().millisecondsSinceEpoch + 3600000,
      );
      snap = await ord.load();
      expect(snap.reservations, hasLength(1));
      await ord.updateTableReservationState(
        reservationUid: resUid,
        nextState: 'SEATED',
      );

      // 2. Dine-in Order with item instructions + Delivery Order
      final ord1 = await ord.saveOrder(
        items: [
          OrderItemInput(
            itemId: itemId,
            quantityMilli: 2000,
            instructions: 'Extra crispy, less oil',
          ),
        ],
        tableId: t1,
        customerId: custId,
        fulfillmentMode: 'DINE_IN',
        orderInstructions: 'Serve hot together',
      );
      final ord2 = await ord.saveOrder(
        items: [OrderItemInput(itemId: itemId, quantityMilli: 1000)],
        fulfillmentMode: 'DELIVERY',
        deliveryAddress: '12 Gandhi Road, Lingam Nagar',
      );

      // 3. KOT generate + stage + Waiter assignment + Transfer + Merge
      await ord.generateKot(orderId: ord1, station: 'Kitchen', notes: 'Priority');
      await ord.assignWaiter(orderId: ord1, waiterName: 'Suresh');
      snap = await ord.load();
      final row1 = snap.open.firstWhere((r) => OrdersService.number(r['sale_id']) == ord1);
      expect(snap.waiterFor(row1), 'Suresh');
      expect(snap.fulfillmentModeFor(row1), 'DINE_IN');

      await ord.updateKotStage(
        saleUid: '${row1['sale_uid']}',
        saleNo: '${row1['sale_no']}',
        stage: 'PREPARING',
      );
      await ord.transferOrder(
        orderId: ord1,
        expectedVersion: OrdersService.number(row1['row_version']),
        tableId: t2,
      );
      await ord.mergeOrders(sourceOrderId: ord2, targetOrderId: ord1);

      // 4. Send to billing + Post via Sales + History timeline/returns/reports/customer
      snap = await ord.load();
      final mergedRow = snap.open.firstWhere((r) => OrdersService.number(r['sale_id']) == ord1);
      expect(OrdersService.number(mergedRow['total_paise']), 27000); // 3 * ₹90
      await ord.sendToBilling(ord1, OrdersService.number(mergedRow['row_version']));

      await sales.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 3000)],
        post: true,
        draftSaleId: ord1,
        customerId: custId,
        payments: const [SalesPaymentInput(method: 'CASH', amountPaise: 27000)],
      );

      final custOrders = await ord.customerOrderHistory(custId);
      expect(custOrders, hasLength(1));
      final timeline = await ord.orderLifecycleTimeline('${mergedRow['sale_uid']}');
      expect(timeline.length, greaterThanOrEqualTo(2));
      final retHandoff = await ord.returnsHandoff(ord1);
      expect(retHandoff.lines, hasLength(1));
      final summary = await ord.reportsSummary();
      expect(summary['posted_count'], 1);
      expect(summary['posted_paise'], 27000);

      final raw = await db.open();
      expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test('fail-closed gating blocks disabled Orders canonical keys', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_ord_gate_');
    final db = await _openOrdersDb(
      folder,
      enabledOrderFeatures: [
        OrdersFunctionKeys.overviewOpen,
        OrdersFunctionKeys.newOrderCreate,
        OrdersFunctionKeys.newOrderSelectProduct,
        OrdersFunctionKeys.tablesManage,
      ],
    );
    try {
      final inv = InventoryService(db);
      final ord = OrdersService(db);
      await inv.saveUnit(unitCode: 'PCS', unitName: 'Pieces', decimalPrecision: 0);
      final itemId = await inv.saveProduct(itemName: 'Tea', unitCode: 'PCS');
      await inv.saveBranchPricing(
        itemId: itemId,
        sellingPricePaise: 1500,
        costPricePaise: 800,
        isAvailable: true,
        openingQtyMilli: 20000,
      );
      await ord.saveTable(name: 'T1', capacity: 2, area: 'Main', active: true);
      final snap = await ord.load();
      final t1 = OrdersService.number(snap.tables.single['resource_id']);

      // Table selection blocked
      await expectLater(
        () => ord.saveOrder(
          items: [OrderItemInput(itemId: itemId, quantityMilli: 1000)],
          tableId: t1,
        ),
        throwsStateError,
      );
      // Item instructions blocked
      await expectLater(
        () => ord.saveOrder(
          items: [
            OrderItemInput(
              itemId: itemId,
              quantityMilli: 1000,
              instructions: 'No sugar',
            ),
          ],
        ),
        throwsStateError,
      );
      // Delivery fulfillment blocked
      await expectLater(
        () => ord.saveOrder(
          items: [OrderItemInput(itemId: itemId, quantityMilli: 1000)],
          fulfillmentMode: 'DELIVERY',
          deliveryAddress: 'Street 1',
        ),
        throwsStateError,
      );
      // Parcel order succeeds
      final parcelId = await ord.saveOrder(
        items: [OrderItemInput(itemId: itemId, quantityMilli: 1000)],
      );
      // Waiter, KOT generate, Reservations, History handoffs blocked
      await expectLater(
        () => ord.assignWaiter(orderId: parcelId, waiterName: 'Raj'),
        throwsStateError,
      );
      await expectLater(
        () => ord.generateKot(orderId: parcelId),
        throwsStateError,
      );
      await expectLater(
        () => ord.saveTableReservation(
          tableId: t1,
          guestName: 'Guest',
          partySize: 2,
          reservedForMs: DateTime.now().toUtc().millisecondsSinceEpoch + 3600000,
        ),
        throwsStateError,
      );
      await expectLater(() => ord.reportsSummary(), throwsStateError);
      await expectLater(() => ord.returnsHandoff(parcelId), throwsStateError);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });
}
