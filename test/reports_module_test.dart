import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_service.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:app_kallah_pos/features/expenses/expenses_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/orders/orders_service.dart';
import 'package:app_kallah_pos/features/purchase/purchase_service.dart';
import 'package:app_kallah_pos/features/reports/reports_page.dart';
import 'package:app_kallah_pos/features/reports/reports_service.dart';
import 'package:app_kallah_pos/features/sales/sales_service.dart';
import 'package:app_kallah_pos/features/suppliers/suppliers_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<AppDatabase> _openReportsDb(
  Directory folder, {
  String fileName = 'reports.db',
  int userId = 201,
  String roleCode = 'owner',
  List<String>? enabledReportFeatures,
}) async {
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: path.join(folder.path, fileName),
    databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 31)),
    tenantUid: 'tenant-rpt',
    branchUid: 'branch-rpt',
    deviceId: 71,
    userId: userId,
  );
  await db.open();
  await db.upsertHostedBranch(
    hostedTenantUid: 'tenant-rpt',
    hostedBranchUid: 'branch-rpt',
    hostedBranchCode: 'B34',
    hostedBranchName: 'Ponmalar Bakery',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 71,
        'label': 'Analytics Counter',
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
  final rptKeys = enabledReportFeatures ?? ReportsFunctionKeys.all;
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'reports', 'title': 'Reports & Analytics', 'enabled': true},
      {'module_key': 'sales', 'title': 'Sales', 'enabled': true},
      {'module_key': 'inventory', 'title': 'Inventory', 'enabled': true},
      {'module_key': 'purchase', 'title': 'Purchase', 'enabled': true},
      {'module_key': 'expenses', 'title': 'Expenses', 'enabled': true},
      {'module_key': 'orders', 'title': 'Orders', 'enabled': true},
      {'module_key': 'customers', 'title': 'Customers', 'enabled': true},
      {'module_key': 'suppliers', 'title': 'Suppliers', 'enabled': true},
      {'module_key': 'credit_dues', 'title': 'Credit & Dues', 'enabled': true},
    ],
    features: [
      for (final k in ReportsFunctionKeys.all)
        {
          'module_key': 'reports',
          'feature_key': k,
          'enabled': rptKeys.contains(k),
        },
      for (final k in SalesFunctionKeys.all)
        {'module_key': 'sales', 'feature_key': k, 'enabled': true},
      for (final k in InventoryFunctionKeys.all)
        {'module_key': 'inventory', 'feature_key': k, 'enabled': true},
      for (final k in PurchaseFunctionKeys.all)
        {'module_key': 'purchase', 'feature_key': k, 'enabled': true},
      for (final k in ExpensesFunctionKeys.all)
        {'module_key': 'expenses', 'feature_key': k, 'enabled': true},
      for (final k in OrdersFunctionKeys.all)
        {'module_key': 'orders', 'feature_key': k, 'enabled': true},
      for (final k in CustomersFunctionKeys.all)
        {'module_key': 'customers', 'feature_key': k, 'enabled': true},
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
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => Directory.systemTemp.path,
        );
  });

  test('ReportsFunctionKeys covers all 23 unique canonical keys', () {
    expect(ReportsFunctionKeys.all, hasLength(23));
    expect(ReportsFunctionKeys.all.toSet(), hasLength(23));
  });

  test('full cross-module Reports analytics, pivots, definitions, schedules, CSV & FK check', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_rpt_e2e_');
    final db = await _openReportsDb(folder);
    try {
      final inv = InventoryService(db);
      final sup = SuppliersService(db);
      final pur = PurchaseService(db);
      final cust = CustomersService(db);
      final sales = SalesService(db);
      final exp = ExpensesService(db);
      final ord = OrdersService(db);
      final rpt = ReportsService(db);

      // 1. Seed catalog + stock + supplier + purchase + partial GRN + invoice with charges
      await inv.saveUnit(unitCode: 'PCS', unitName: 'Pieces', decimalPrecision: 0);
      await inv.saveCategory(categoryCode: 'CAT01', name: 'Bakery');
      final itemId = await inv.saveProduct(
        itemCode: 'BUN-1',
        itemName: 'Butter Bun',
        unitCode: 'PCS',
        categoryCode: 'CAT01',
      );
      await inv.saveBranchPricing(
        itemId: itemId,
        sellingPricePaise: 5000, // ₹50
        costPricePaise: 2500, // ₹25
        isAvailable: true,
        openingQtyMilli: 30000,
      );
      await sup.saveSupplier(name: 'Amman Flour Mill', phone: '9876500099');
      final purSnap0 = await pur.load();
      final supplierId = purSnap0.suppliers.single['party_id'] as int;

      final grnUid = await pur.postPurchaseReceipt(
        supplierId: supplierId,
        itemId: itemId,
        qtyMilli: 10000,
        unitCostPaise: 2800, // +₹3 PPV vs ₹25 baseline
      );
      await pur.approveReceipt(
        grnUid,
        expectedVersion: 1,
        physicallyReceived: true,
        acceptedMilli: 8000, // 80% fill rate
        reason: '2 pieces damaged',
      );
      final purUid = await pur.captureInvoice(
        grnUid,
        supplierBillNumber: 'AFM-1001',
        additionalChargesPaise: 1000, // ₹10 input charge/tax
      );
      await pur.approveInvoice(
        purUid,
        expectedVersion: 1,
        reason: 'Verified invoice',
      );

      // 2. Seed customer + repeat sales (Cash + Credit + UPI pending) + posted sale return
      final custId = await cust.saveCustomer(name: 'Anitha', phone: '9840123456');
      final sale1 = await sales.saveBill(
        lines: [
          SalesLineInput(
            itemId: itemId,
            qtyMilli: 4000,
            discountPaise: 500,
            taxPaise: 1000,
          ),
        ],
        post: true,
        customerId: custId,
        payments: const [SalesPaymentInput(method: 'CASH', amountPaise: 20500)],
      );
      await sales.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 2000)],
        post: true,
        customerId: custId,
        payments: const [], // Credit bill ₹100
      );
      await sales.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 1000)],
        post: true,
        payments: const [SalesPaymentInput(method: 'UPI', amountPaise: 5000)],
      );

      // Insert a posted sale return (₹50) + 2 earlier sales days so forecast has >=3 active days
      final raw = await db.open();
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final branchId = (await raw.query('org_branches', columns: ['branch_id'], limit: 1)).single['branch_id'] as int;
      await raw.insert('pos_returns', {
        'return_uid': 'ret-rpt-1',
        'branch_id': branchId,
        'sale_id': sale1,
        'return_no': 'RET-001',
        'return_type': 'SALE_RETURN',
        'status': 'POSTED',
        'total_paise': 5000,
        'created_at_ms': nowMs,
        'posted_at_ms': nowMs,
      });
      for (final daysAgo in [2, 5, 35]) {
        final ts = nowMs - daysAgo * 86400000;
        await raw.insert('pos_sales', {
          'sale_uid': 'hist-sale-$daysAgo',
          'branch_id': branchId,
          'customer_id': custId,
          'sale_no': 'POS-HIST-$daysAgo',
          'status': 'POSTED',
          'sub_total_paise': 10000,
          'discount_paise': 0,
          'tax_paise': 500,
          'total_paise': 10500,
          'created_at_ms': ts,
          'posted_at_ms': ts,
        });
      }

      // 3. Seed posted operating expense (₹40) + completed dine-in order
      final expenseUid = await exp.saveExpense(
        categoryName: 'Electricity',
        amountPaise: 4000,
        description: 'Monthly bakery EB bill',
      );
      final expSnap = await exp.load();
      await exp.reviewExpense(
        requestUid: expSnap.approvals.single['record_uid'] as String,
        expectedVersion: 1,
        approve: true,
        reason: 'Verified EB receipt',
        allowOwnerOverride: true,
      );
      await exp.recognizeExpense(expenseUid);

      await ord.saveTable(name: 'Table 1', capacity: 4, area: 'Main', active: true);
      final ordSnap0 = await ord.load();
      final t1 = OrdersService.number(ordSnap0.tables.single['resource_id']);
      final ordId = await ord.saveOrder(
        items: [OrderItemInput(itemId: itemId, quantityMilli: 1000)],
        tableId: t1,
        fulfillmentMode: 'DINE_IN',
      );
      await ord.sendToBilling(ordId, 1);
      await sales.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 1000)],
        post: true,
        draftSaleId: ordId,
        payments: const [SalesPaymentInput(method: 'CASH', amountPaise: 5000)],
      );

      // 4. Verify all 7 Reports submodules & calculations
      final snap = await rpt.load(period: ReportsPeriod.d30);
      expect(snap.salesCount, greaterThanOrEqualTo(6));
      expect(snap.saleReturnsPaise, 5000);
      expect(snap.netSalesPaise, snap.salesTotalPaise - 5000);
      expect(snap.priorPeriodSalesPaise, 10500);
      expect(snap.periodSalesVariancePct, isNotNull);
      expect(snap.invoiceMargins, isNotEmpty);
      expect(snap.stockValuePaise, greaterThan(0));
      expect(snap.purchasePriceVariances, isNotEmpty);
      expect(snap.supplierPerformance, isNotEmpty);
      expect(snap.supplierReliability, isNotEmpty);
      expect(snap.expenseTotalPaise, 4000);
      expect(snap.cashInPaise, 25500);
      expect(snap.pendingDigitalPaise, 5000);
      expect(snap.openReceivablesPaise, 10000);
      expect(snap.taxTotalPaise, greaterThanOrEqualTo(2000));
      expect(snap.inputTaxPaise, 1000);
      expect(snap.customerCount, 1);
      expect(snap.repeatCustomerCount, 1);
      expect(snap.ordersCompletedCount, 1);
      expect(snap.peakHours, isNotEmpty);
      expect(snap.hasForecastSufficiency, isTrue);
      expect(snap.forecastNext7DaysPaise, greaterThan(0));

      // 5. Verify active-branch navigation guard rejects foreign branch
      final navOk = await rpt.resolveReportNavigation(
        targetTab: 'financial',
        requestedBranchId: branchId,
      );
      expect(navOk.targetTab, 'financial');
      await expectLater(
        () => rpt.resolveReportNavigation(
          targetTab: 'financial',
          requestedBranchId: branchId + 99,
        ),
        throwsStateError,
      );

      // 6. Verify Report Studio live pivots, rpt_definitions save, ops_schedules link, toggle & CSV export
      for (final ds in const ['SALES', 'EXPENSES', 'PURCHASES', 'INVENTORY']) {
        final pivot = await rpt.runPivotReport(dataset: ds, period: ReportsPeriod.d30);
        expect(pivot, isNotEmpty);
      }
      final defUid = await rpt.saveReportDefinition(
        title: 'Monthly Category Sales',
        reportKind: 'SALES',
        outputFormat: 'PDF',
      );
      final schedUid = await rpt.scheduleReport(
        reportUid: defUid,
        cadence: 'WEEKLY',
      );
      await rpt.toggleReportSchedule(scheduleUid: schedUid, active: false);
      final studioSnap = await rpt.load();
      expect(studioSnap.savedReports, hasLength(1));
      expect(studioSnap.savedReports.single['name'], 'Monthly Category Sales');
      expect(studioSnap.scheduledReports, hasLength(1));
      expect(studioSnap.scheduledReports.single['state'], 'PAUSED');

      final csvPath = await rpt.exportSummaryCsv(studioSnap);
      expect(File(csvPath).existsSync(), isTrue);

      expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test('fail-closed gating and non-supervisor payroll privacy masking in Reports', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_rpt_gate_');
    final db = await _openReportsDb(
      folder,
      userId: 302,
      roleCode: 'employee',
      enabledReportFeatures: [
        ReportsFunctionKeys.overviewOpen,
        ReportsFunctionKeys.customersEmployeeProductivity,
      ],
    );
    try {
      final rpt = ReportsService(db);
      final snap = await rpt.load();
      expect(snap.payrollMasked, isTrue);
      expect(snap.staffPayrollPaise, 0);
      expect(snap.salesTotalPaise, 0);
      expect(snap.stockValuePaise, 0);
      expect(snap.expenseTotalPaise, 0);

      await expectLater(
        () => rpt.resolveReportNavigation(targetTab: 'sales'),
        throwsStateError,
      );
      await expectLater(
        () => rpt.runPivotReport(dataset: 'SALES'),
        throwsStateError,
      );
      await expectLater(
        () => rpt.saveReportDefinition(title: 'Blocked', reportKind: 'SALES'),
        throwsStateError,
      );
      await expectLater(
        () => rpt.scheduleReport(reportUid: 'x', cadence: 'DAILY'),
        throwsStateError,
      );
      await expectLater(() => rpt.exportSummaryCsv(snap), throwsStateError);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets('ReportsPage renders all 7 submodules cleanly on mobile width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late Directory folder;
    late AppDatabase db;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('kallah_rpt_ui_');
      db = await _openReportsDb(folder, fileName: 'ui.db');
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await db.close();
        if (await folder.exists()) await folder.delete(recursive: true);
      });
    });

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ReportsPage(database: db))),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump();

    expect(find.text('Sales & Profit Analysis'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -450));
    await tester.pump();
    expect(find.text('Custom Report Studio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
