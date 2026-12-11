import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/core/common/app_data_provider.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/cash/cash_service.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_service.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:app_kallah_pos/features/dashboard/dashboard_page.dart';
import 'package:app_kallah_pos/features/dashboard/dashboard_quick_access_page.dart';
import 'package:app_kallah_pos/features/dashboard/dashboard_service.dart';
import 'package:app_kallah_pos/features/expenses/expenses_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/orders/orders_service.dart';
import 'package:app_kallah_pos/features/reports/reports_service.dart';
import 'package:app_kallah_pos/features/sales/sales_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<AppDatabase> _openDashboardDb(
  Directory folder, {
  String fileName = 'dashboard.db',
  int userId = 301,
  String roleCode = 'owner',
  List<String>? enabledDashboardFeatures,
}) async {
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: path.join(folder.path, fileName),
    databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 41)),
    tenantUid: 'tenant-dash',
    branchUid: 'branch-dash',
    deviceId: 81,
    userId: userId,
  );
  await db.open();
  await db.upsertHostedBranch(
    hostedTenantUid: 'tenant-dash',
    hostedBranchUid: 'branch-dash',
    hostedBranchCode: 'B34',
    hostedBranchName: 'Ponmalar Bakery',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 81,
        'label': 'Owner Counter',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': userId,
      },
    ],
    users: [
      {
        'user_id': userId,
        'display_name': 'Owner $userId',
        'role_code': roleCode,
        'status': 'active',
      },
    ],
  );
  final dashKeys = enabledDashboardFeatures ?? DashboardFunctionKeys.all;
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'dashboard', 'title': 'Dashboard', 'enabled': true},
      {'module_key': 'sales', 'title': 'Sales', 'enabled': true},
      {'module_key': 'inventory', 'title': 'Inventory', 'enabled': true},
      {'module_key': 'cash', 'title': 'Cash Handling', 'enabled': true},
      {'module_key': 'credit_dues', 'title': 'Credit & Dues', 'enabled': true},
      {'module_key': 'orders', 'title': 'Orders', 'enabled': true},
      {'module_key': 'expenses', 'title': 'Expenses', 'enabled': true},
      {'module_key': 'customers', 'title': 'Customers', 'enabled': true},
      {'module_key': 'reports', 'title': 'Reports & Analytics', 'enabled': true},
    ],
    features: [
      for (final k in DashboardFunctionKeys.all)
        {
          'module_key': 'dashboard',
          'feature_key': k,
          'enabled': dashKeys.contains(k),
        },
      for (final k in SalesFunctionKeys.all)
        {'module_key': 'sales', 'feature_key': k, 'enabled': true},
      for (final k in InventoryFunctionKeys.all)
        {'module_key': 'inventory', 'feature_key': k, 'enabled': true},
      for (final k in CashFunctionKeys.all)
        {'module_key': 'cash', 'feature_key': k, 'enabled': true},
      for (final k in CreditDuesFunctionKeys.all)
        {'module_key': 'credit_dues', 'feature_key': k, 'enabled': true},
      for (final k in OrdersFunctionKeys.all)
        {'module_key': 'orders', 'feature_key': k, 'enabled': true},
      for (final k in ExpensesFunctionKeys.all)
        {'module_key': 'expenses', 'feature_key': k, 'enabled': true},
      for (final k in CustomersFunctionKeys.all)
        {'module_key': 'customers', 'feature_key': k, 'enabled': true},
      for (final k in ReportsFunctionKeys.all)
        {'module_key': 'reports', 'feature_key': k, 'enabled': true},
    ],
    assetModules: const [
      {
        'id': 'dashboard',
        'title': 'Dashboard',
        'group': 'YOUR SHOP',
        'icon': 'space_dashboard',
        'order': 1,
      },
      {
        'id': 'sales',
        'title': 'Sales & Billing',
        'group': 'YOUR SHOP',
        'icon': 'point_of_sale',
        'order': 2,
      },
      {
        'id': 'inventory',
        'title': 'Inventory',
        'group': 'YOUR SHOP',
        'icon': 'inventory',
        'order': 3,
      },
      {
        'id': 'cash',
        'title': 'Cash Handling',
        'group': 'YOUR SHOP',
        'icon': 'wallet',
        'order': 4,
      },
      {
        'id': 'credit_dues',
        'title': 'Credit & Dues',
        'group': 'YOUR SHOP',
        'icon': 'credit_card',
        'order': 5,
      },
      {
        'id': 'orders',
        'title': 'Orders',
        'group': 'YOUR SHOP',
        'icon': 'shopping_bag',
        'order': 6,
      },
      {
        'id': 'expenses',
        'title': 'Expenses',
        'group': 'YOUR SHOP',
        'icon': 'receipt',
        'order': 7,
      },
      {
        'id': 'customers',
        'title': 'Customers',
        'group': 'YOUR SHOP',
        'icon': 'people',
        'order': 8,
      },
      {
        'id': 'reports',
        'title': 'Reports & Analytics',
        'group': 'BUSINESS MANAGEMENT',
        'icon': 'analytics',
        'order': 9,
      },
    ],
  );
  return db;
}

Future<void> _seedDummyBranchData(AppDatabase db) async {
  final inv = InventoryService(db);
  final sales = SalesService(db);
  final customers = CustomersService(db);
  final expenses = ExpensesService(db);
  final orders = OrdersService(db);

  // 1. Products: one priced with cost, one low-stock with zero cost (missing cost).
  await inv.saveUnit(unitCode: 'PCS', unitName: 'Pieces', decimalPrecision: 0);
  await inv.saveCategory(categoryCode: 'CAT01', name: 'Bakery');
  final cakeId = await inv.saveProduct(
    itemCode: 'CAKE-01',
    itemName: 'Black Forest Cake',
    unitCode: 'PCS',
    categoryCode: 'CAT01',
  );
  await inv.saveBranchPricing(
    itemId: cakeId,
    sellingPricePaise: 40000, // ₹400
    costPricePaise: 20000, // ₹200
    isAvailable: true,
    openingQtyMilli: 10000, // 10
    reorderLevelMilli: 2000,
  );
  final bunId = await inv.saveProduct(
    itemCode: 'BUN-01',
    itemName: 'Sweet Bun',
    unitCode: 'PCS',
    categoryCode: 'CAT01',
  );
  await inv.saveBranchPricing(
    itemId: bunId,
    sellingPricePaise: 5000, // ₹50
    costPricePaise: 0, // missing cost -> triggers estimate warning
    isAvailable: true,
    openingQtyMilli: 3000, // 3 (after selling 2 -> 1 <= reorder 5 => Low Stock!)
    reorderLevelMilli: 5000,
  );

  // 2. Customer
  final customerId = await customers.saveCustomer(
    name: 'Anitha Bakery Buyer',
    phone: '9876543210',
  );

  // 3. Sale #1: Cash CONFIRMED (2x Cake = ₹800, COGS = ₹400)
  await sales.saveBill(
    lines: [SalesLineInput(itemId: cakeId, qtyMilli: 2000)],
    post: true,
    customerId: customerId,
    payments: const [SalesPaymentInput(method: 'CASH', amountPaise: 80000)],
  );

  // 4. Sale #2: UPI PENDING (1x Cake = ₹400, COGS = ₹200) -> pending payment alert
  final upiSaleId = await sales.saveBill(
    lines: [SalesLineInput(itemId: cakeId, qtyMilli: 1000)],
    post: true,
    payments: const [SalesPaymentInput(method: 'UPI', amountPaise: 40000)],
  );
  // Ensure the UPI payment is PENDING for testing pending digital alert + pie slice
  await db.transaction((txn) async {
    await txn.rawUpdate(
      "UPDATE fin_payments SET payment_status='PENDING' WHERE sale_id=?",
      [upiSaleId],
    );
  });

  // 5. Sale #3: Credit / Unpaid (2x Sweet Bun = ₹100, COGS = ₹0, missingCost = 1)
  await sales.saveBill(
    lines: [SalesLineInput(itemId: bunId, qtyMilli: 2000)],
    post: true,
    customerId: customerId,
    payments: const [],
  );

  // 6. Sale Return (₹100) directly inserted in pos_returns (valid FK)
  final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
  await db.transaction((txn) async {
    final branchRow =
        (await txn.query('org_branches', columns: ['branch_id'], limit: 1))
            .single;
    final branchId = branchRow['branch_id'] as int;
    await txn.insert('pos_returns', {
      'return_uid': 'ret-dash-1',
      'branch_id': branchId,
      'sale_id': upiSaleId,
      'return_no': 'RET-001',
      'return_type': 'SALE_RETURN',
      'status': 'POSTED',
      'total_paise': 10000,
      'created_at_ms': nowMs,
      'posted_at_ms': nowMs,
    });
  });

  // 7. Operating Expense (₹150)
  final expUid = await expenses.saveExpense(
    categoryName: 'Utilities',
    amountPaise: 15000,
    description: 'Electricity bill',
  );
  final expSnap = await expenses.load();
  await expenses.reviewExpense(
    requestUid: expSnap.approvals.single['record_uid'] as String,
    expectedVersion: 1,
    approve: true,
    reason: 'Verified EB bill',
    allowOwnerOverride: true,
  );
  await expenses.recognizeExpense(expUid);

  // 8. Active Order
  await orders.saveOrder(
    fulfillmentMode: 'TAKEAWAY',
    customerId: customerId,
    items: [OrderItemInput(itemId: cakeId, quantityMilli: 1000)],
  );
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

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('DashboardFunctionKeys covers all 9 unique canonical keys', () {
    expect(DashboardFunctionKeys.all, hasLength(9));
    expect(DashboardFunctionKeys.all.toSet(), hasLength(9));
  });

  test('DashboardService computes accurate Profit Preview, Payment Pie & Attention signals',
      () async {
    final dir = await Directory.systemTemp.createTemp('kallah_dash_e2e_');
    final db = await _openDashboardDb(dir);
    try {
      await _seedDummyBranchData(db);

      final service = DashboardService(db);
      final snap = await service.loadSupplemental();

      // Pending digital verification signal
      expect(snap.pendingDigitalCount, 1);
      expect(snap.pendingDigitalPaise, 40000);

      // Today period: Gross ₹1,300 (800+400+100), Returns ₹100 -> Net ₹1,200
      // Est COGS: ₹600 (3x Cake @ ₹200), Missing cost lines: 1 (Sweet Bun)
      // Expenses: ₹150 -> Net Profit Preview: 1200 - 600 - 150 = ₹450 (45000 paise)
      final today = snap.periods['today']!;
      final profit = today.profitPreview!;
      expect(profit.grossSalesPaise, 130000);
      expect(profit.saleReturnsPaise, 10000);
      expect(profit.netSalesPaise, 120000);
      expect(profit.estimatedCogsPaise, 60000);
      expect(profit.operatingExpensesPaise, 15000);
      expect(profit.netProfitPaise, 45000);
      expect(profit.missingCostLines, 1);
      expect(profit.netMarginPct, closeTo(37.5, 0.1));

      // Payment Pie slices: CASH ₹800, PENDING ₹400, CREDIT ₹100
      final byCode = {
        for (final s in today.paymentSlices) s.code: s,
      };
      expect(byCode['CASH']?.amountPaise, 80000);
      expect(byCode['PENDING']?.amountPaise, 40000);
      expect(byCode['CREDIT']?.amountPaise, 10000);

      // Zero FK violations
      final fkViolations = await db.transaction(
        (txn) => txn.rawQuery('PRAGMA foreign_key_check'),
      );
      expect(fkViolations, isEmpty);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('Dashboard feature keys enforce fail-closed gating even on Primary OWNER',
      () async {
    final dir = await Directory.systemTemp.createTemp('kallah_dash_gate_');
    final db = await _openDashboardDb(
      dir,
      roleCode: 'owner',
      enabledDashboardFeatures: const [
        DashboardFunctionKeys.open,
        // Revoke profit preview, payment pie, attention strip, privacy guard, visibility
      ],
    );
    try {
      await _seedDummyBranchData(db);
      final service = DashboardService(db);
      final snap = await service.loadSupplemental();

      expect(snap.policy.can(DashboardFunctionKeys.open), isTrue);
      expect(snap.policy.can(DashboardFunctionKeys.presentProfitPreview), isFalse);
      expect(snap.policy.can(DashboardFunctionKeys.renderPaymentPie), isFalse);
      expect(snap.policy.can(DashboardFunctionKeys.presentAttentionStrip), isFalse);
      expect(snap.policy.can(DashboardFunctionKeys.applyFeatureVisibility), isFalse);
      expect(snap.policy.can(DashboardFunctionKeys.financialPrivacyGuard), isFalse);

      expect(snap.pendingDigitalCount, 0);
      expect(snap.periods['today']!.profitPreview, isNull);
      expect(snap.periods['today']!.paymentSlices, isEmpty);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  testWidgets(
      'DashboardQuickAccessPage renders grid, large_cards, compact and Customize with zero overflow on 360px mobile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late Directory dir;
    late AppDatabase db;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('kallah_dash_qa_');
      db = await _openDashboardDb(dir);
    });
    AppDataProvider.shared.bindDatabase(db);
    addTearDown(() async {
      AppDataProvider.shared.bindDatabase(null);
      await tester.runAsync(() async {
        await db.close();
        if (await dir.exists()) await dir.delete(recursive: true);
      });
    });
    final tapped = <(String, String)>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardQuickAccessPage(
            database: db,
            controller: null,
            onAction: (m, a) => tapped.add((m, a)),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();

    // Grid style renders cleanly with zero RenderFlex overflow
    expect(find.byKey(const ValueKey('dashboard-quick-sales.open')), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-quick-cash.open_register')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap a shortcut
    await tester.tap(find.byKey(const ValueKey('dashboard-quick-sales.open')));
    await tester.pump();
    expect(tapped, contains(('sales', 'sales.open')));

    // Switch to Large Cards style -> zero overflow
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Large Cards'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Switch to Compact Grid style -> zero overflow
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compact Grid'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Open Customize -> Reports & Analytics shortcut available to add
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('dashboard-quick-access-list')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reports & Analytics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'DashboardPage live SQLite flow renders Privacy Guard, Attention Strip, Profit Preview, Payment Pie & Drilldowns',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late Directory dir;
    late AppDatabase db;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('kallah_dash_live_');
      db = await _openDashboardDb(dir);
      await _seedDummyBranchData(db);
    });
    AppDataProvider.shared.bindDatabase(db);
    addTearDown(() async {
      AppDataProvider.shared.bindDatabase(null);
      await tester.runAsync(() async {
        await db.close();
        if (await dir.exists()) await dir.delete(recursive: true);
      });
    });
    final drilldowns = <(String, String)>[];

    var unlocked = false;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          home: Scaffold(
            body: DashboardPage(
              database: db,
              privacyUnlocked: unlocked,
              onPrivacyRequest: () async {
                setState(() => unlocked = true);
                return true;
              },
              onPrivacyLock: () => setState(() => unlocked = false),
              onQuickAction: (m, a) => drilldowns.add((m, a)),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();

    // Starts on Quick Access cleanly
    expect(find.byKey(const ValueKey('dashboard-quick-access')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to KPI & Trends -> triggers privacy unlock -> shows full dashboard
    await tester.tap(find.text('KPI & Trends'));
    await tester.pumpAndSettle();

    // Attention Strip renders real alerts
    expect(find.byKey(const ValueKey('dashboard-attention-strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-attention-low_stock')), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-attention-pending_digital')), findsOneWidget);

    // Tap Low Stock attention chip -> drills down to inventory
    await tester.tap(find.byKey(const ValueKey('dashboard-attention-low_stock')));
    await tester.pump();
    expect(drilldowns, contains(('inventory', 'attention_low_stock')));

    // Featured Sales KPI renders exact ₹1300.00
    expect(find.byKey(const ValueKey('dashboard-kpi-Overall Sales')), findsOneWidget);
    expect(find.text('₹1300.00'), findsWidgets);

    // Scroll down to Profit Preview
    final profitFinder = find.byKey(const ValueKey('dashboard-profit-preview'));
    await tester.scrollUntilVisible(
      profitFinder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(profitFinder, findsOneWidget);
    expect(find.text('Profit Preview'), findsOneWidget);
    expect(find.text('₹450.00'), findsOneWidget);
    expect(find.textContaining('37.5% margin'), findsOneWidget);
    expect(find.textContaining('1 sold item line(s)'), findsOneWidget);

    // Tap Full P&L -> drills down to reports
    await tester.tap(find.text('Full P&L'));
    await tester.pump();
    expect(drilldowns, contains(('reports', 'kpi_profit_preview')));

    // Scroll down to Payment Method Pie
    final pieFinder = find.byKey(const ValueKey('dashboard-payment-pie'));
    await tester.scrollUntilVisible(
      pieFinder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(pieFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-payment-pie-chart')), findsOneWidget);
    expect(find.text('Payment Method Mix'), findsOneWidget);
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('Pending Verification'), findsOneWidget);
    expect(find.text('Credit / Unpaid'), findsOneWidget);

    // Scroll down to Sales Trend
    final trendFinder = find.byKey(const ValueKey('dashboard-trend-plot'));
    await tester.scrollUntilVisible(
      trendFinder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(trendFinder, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
