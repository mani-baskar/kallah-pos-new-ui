import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/core/common/sync/business_transaction/business_transaction_engine.dart';
import 'package:app_kallah_pos/core/database/database_tables.dart';
import 'package:app_kallah_pos/features/administration/data_import_service.dart';
import 'package:app_kallah_pos/features/cash/cash_service.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_service.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/sales/sales_new_bill_page.dart';
import 'package:app_kallah_pos/features/sales/sales_overview_page.dart';
import 'package:app_kallah_pos/features/sales/sales_quotation_orders_page.dart';
import 'package:app_kallah_pos/features/sales/sales_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ModulePolicySnapshot _testPolicy() => ModulePolicySnapshot(
  moduleCode: 'sales',
  tenantUid: 'tenant-test',
  branchId: 1,
  branchUid: 'branch-test',
  branchName: 'Main Branch',
  branchCode: 'B01',
  deviceId: 1,
  deviceLocked: false,
  moduleEnabled: true,
  actorUserId: 1,
  actorRoleCode: 'OWNER',
  planName: 'PRO',
  hasWriteLease: true,
  writeLeaseExpired: false,
  writeLeasePolicyRevision: 'v1',
  writeLeaseInstallationUid: 'inst-1',
  writeLeaseFunctions: SalesFunctionKeys.all.toSet(),
  enabledFeatures: SalesFunctionKeys.all.toSet(),
  disabledFeatures: const <String>{},
  planLimits: const <String, int>{},
  hasCanonicalKeysSeeded: true,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('paise and thousandths avoid floating point money quantities', () {
    expect(SalesService.parsePaise('10'), 1000);
    expect(SalesService.parsePaise('10.05'), 1005);
    expect(SalesService.parsePaise('0.01'), 1);
    expect(SalesService.parseQty('1.250'), 1250);
    expect(SalesService.lineBase(1500, 1999), 2999);
    expect(SalesService.money(1005), '₹10.05');
    expect(() => SalesService.parsePaise('1.999'), throwsFormatException);
    expect(() => SalesService.parsePaise('-5'), throwsFormatException);
    expect(() => SalesService.parseQty('1.0001'), throwsFormatException);
  });

  test('historical sales template validates CSV without writing a DB', () {
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: 'unused-in-parser-test',
      databaseKey: 'unused-in-parser-test',
    );
    final parser = DataImportService(db);
    final valid = parser.inspectSalesHistory(
      'Sales_History.csv',
      parser.salesHistoryCsvSample(),
    );
    expect(valid.valid, true);
    expect(valid.rows.length, 1);
    expect(valid.rows.first['sale_no'], 'BILL-001');
    expect(valid.rows.first['posted_date'], '2026-01-10');

    final invalid = parser.inspectSalesHistory(
      'bad.csv',
      Uint8List.fromList(utf8.encode('sale_no,other\nA,B')),
    );
    expect(invalid.valid, false);
    expect(invalid.errors, isNotEmpty);

    final sampleText = utf8.decode(parser.salesHistoryCsvSample());
    final noncash = parser.inspectSalesHistory(
      'history.csv',
      Uint8List.fromList(utf8.encode(sampleText.replaceAll('CASH', 'UPI'))),
    );
    expect(noncash.valid, false);
    expect(noncash.errors.first, contains('CASH'));
  });

  final sales = SalesSnapshot(
    policy: _testPolicy(),
    products: const [
      <String, Object?>{
        'item_id': 101,
        'item_uid': 'uid-101',
        'item_code': 'PRD000101',
        'item_name': 'Plastic Bucket 10 L',
        'item_type': 'PRODUCT',
        'unit_code': 'PCS',
        'decimal_precision': 3,
        'selling_price_paise': 21100,
        'is_available': 1,
        'branch_item_id': 1,
        'category_id': 10,
        'category_uid': 'cat-10',
        'category_name': 'Home Cleaning Tools',
        'stock_milli': 15000,
      },
      <String, Object?>{
        'item_id': 102,
        'item_uid': 'uid-102',
        'item_code': 'PRD000102',
        'item_name': 'Steel Dinner Plate',
        'item_type': 'PRODUCT',
        'unit_code': 'PCS',
        'decimal_precision': 3,
        'selling_price_paise': 14100,
        'is_available': 0,
        'branch_item_id': 2,
        'category_id': 11,
        'category_uid': 'cat-11',
        'category_name': 'Dining and Tableware',
        'stock_milli': 0,
      },
    ],
    categories: const [
      <String, Object?>{
        'category_id': 10,
        'category_uid': 'cat-10',
        'category_code': 'CAT0010',
        'name': 'Home Cleaning Tools',
      },
      <String, Object?>{
        'category_id': 11,
        'category_uid': 'cat-11',
        'category_code': 'CAT0011',
        'name': 'Dining and Tableware',
      },
    ],
    bills: [
      <String, Object?>{
        'sale_id': 1,
        'sale_no': 'TEST-1',
        'status': 'POSTED',
        'posted_at_ms': SalesService.istTodayStartMs + 1000,
        'total_paise': 2500,
        'paid_paise': 1000,
      },
      <String, Object?>{
        'sale_id': 2,
        'sale_no': 'DRAFT-1',
        'status': 'DRAFT',
        'total_paise': 9999,
        'paid_paise': 0,
      },
    ],
  );

  test('drafts are not counted as sales or credit balances', () {
    expect(sales.posted, hasLength(1));
    expect(sales.drafts, hasLength(1));
    expect(sales.todayCount, 1);
    expect(sales.todayTotal, 2500);
    expect(sales.outstanding, 1500);
  });

  testWidgets('sales overview only displays branch snapshot KPIs', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SalesOverviewPage(snapshot: sales, onOpen: (_) {}),
        ),
      ),
    );
    expect(find.text("Today's Sales"), findsOneWidget);
    expect(find.text('Recent Posted Bills'), findsOneWidget);
    expect(find.text('₹25.00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quotation page renders empty branch state cleanly', (
    tester,
  ) async {
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: 'unused-in-quote-test',
      databaseKey: 'unused-in-quote-test',
    );
    final service = SalesService(db);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SalesQuotationOrdersPage(
            service: service,
            snapshot: sales,
            onSaved: () {},
            onConvertToBill: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Quote'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'New Bill workspace renders split pane, SQLite catalog, cart math, and mobile max-4 grid selector',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: 'unused-in-new-bill-test',
        databaseKey: 'unused-in-new-bill-test',
      );
      final service = SalesService(db);
      var fullscreenToggled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SalesNewBillPage(
              service: service,
              snapshot: sales,
              onSaved: () {},
              onToggleFullscreen: () => fullscreenToggled = !fullscreenToggled,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Core workspace elements (header now displays live summary instead of "New bill")
      expect(find.text('New bill'), findsNothing);
      expect(find.byKey(const ValueKey('bill-summary')), findsOneWidget);
      expect(find.byKey(const ValueKey('bill-workspace')), findsOneWidget);
      expect(find.byKey(const ValueKey('bill-resize-handle')), findsOneWidget);
      expect(find.text('Product'), findsOneWidget);
      expect(find.text('Qty'), findsOneWidget);
      expect(find.text('Unit Price'), findsOneWidget);
      expect(find.text('Total Price'), findsOneWidget);
      expect(find.text('No items'), findsOneWidget);
      expect(find.text('0 Items'), findsOneWidget);
      expect(find.text('0.000 Qty'), findsOneWidget);
      expect(find.text('₹ 0.00'), findsOneWidget);
      expect(find.text('Hold'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('UPI'), findsOneWidget);
      expect(find.text('Credit'), findsOneWidget);

      // Fullscreen toggle button triggers shell callback
      await tester.tap(find.byKey(const ValueKey('bill-fullscreen-toggle')));
      await tester.pump();
      expect(fullscreenToggled, isTrue);

      // Frozen catalog tabs + Grid Column Selector + Collapse/Expand
      expect(find.byKey(const ValueKey('picker-tab-quick')), findsOneWidget);
      expect(find.byKey(const ValueKey('picker-tab-products')), findsOneWidget);
      expect(find.byKey(const ValueKey('picker-tab-search')), findsOneWidget);
      expect(find.byKey(const ValueKey('picker-tab-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('picker-grid-columns')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('picker-result-density')),
        findsOneWidget,
      );

      // SQLite products rendered with Available / Not available badges
      expect(find.text('Plastic Bucket 10 L'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('Steel Dinner Plate'), findsOneWidget);
      expect(find.text('Not available'), findsOneWidget);

      // Tap available product -> added to bill table & updates total
      await tester.tap(find.byKey(const ValueKey('picker-product-101')));
      await tester.pumpAndSettle();
      expect(find.text('1 Items'), findsOneWidget);
      expect(find.text('1.000 Qty'), findsOneWidget);
      expect(find.text('₹ 211.00'), findsOneWidget);

      // Open Grid Column Selector on mobile (<600px) -> max 4 columns
      await tester.tap(find.byKey(const ValueKey('picker-grid-columns')));
      await tester.pumpAndSettle();
      expect(find.text('1 Column'), findsOneWidget);
      expect(find.text('2 Columns'), findsOneWidget);
      expect(find.text('3 Columns'), findsOneWidget);
      expect(find.text('4 Columns'), findsOneWidget);
      expect(find.text('5 Columns'), findsNothing);

      // Select 4 columns on mobile -> renders cleanly with zero overflow
      await tester.tap(find.text('4 Columns'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Open Add tab -> Edit branch price dialog -> Cancel closes cleanly without controller-dispose error
      final addTab = find.byKey(const ValueKey('picker-tab-add'));
      await tester.ensureVisible(addTab);
      await tester.pumpAndSettle();
      await tester.tap(addTab);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit branch selling price').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Branch price'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'New Bill grid column popup offers up to 8 columns on desktop layout',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: 'unused-in-desktop-bill-test',
        databaseKey: 'unused-in-desktop-bill-test',
      );
      final service = SalesService(db);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SalesNewBillPage(
              service: service,
              snapshot: sales,
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('picker-grid-columns')));
      await tester.pumpAndSettle();
      expect(find.text('2 Columns'), findsOneWidget);
      expect(find.text('6 Columns'), findsOneWidget);
      expect(find.text('8 Columns'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('End-to-end SQLite checkout: Hold, Cash (drawer link), UPI (pending -> confirm), and Credit (receivable -> collect)', () async {
    final dir = await Directory.systemTemp.createTemp('kallah_sales_e2e_');
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(dir.path, 'pos_e2e.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      tenantUid: 'tenant-sales',
      branchUid: 'branch-sales',
      deviceId: 11,
      userId: 21,
    );
    addTearDown(() async {
      await db.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    await db.open();
    await db.upsertHostedBranch(
      hostedTenantUid: 'tenant-sales',
      hostedBranchUid: 'branch-sales',
      hostedBranchCode: 'B01',
      hostedBranchName: 'Main Counter',
      hostedBusinessType: 'retail',
    );
    await db.applySystemRoster(
      devices: const [
        {
          'device_id': 11,
          'label': 'POS Counter 1',
          'platform': 'android',
          'status': 'active',
          'assigned_user_id': 21,
        },
      ],
      users: const [
        {
          'user_id': 21,
          'display_name': 'Owner',
          'role_code': 'owner',
          'status': 'active',
        },
      ],
    );
    await db.applySystemCatalog(
      modules: const [
        {'module_key': 'sales', 'title': 'Sales & Billing', 'enabled': true},
        {
          'module_key': 'inventory',
          'title': 'Inventory & Stock',
          'enabled': true,
        },
        {'module_key': 'cash', 'title': 'Cash Handling', 'enabled': true},
        {'module_key': 'credit', 'title': 'Credit & Dues', 'enabled': true},
        {'module_key': 'customers', 'title': 'Customers', 'enabled': true},
        {
          'module_key': 'administration',
          'title': 'Administration',
          'enabled': true,
        },
      ],
      features: [
        for (final k in SalesFunctionKeys.all.toSet())
          {'module_key': 'sales', 'feature_key': k, 'enabled': true},
        for (final k in InventoryFunctionKeys.all.toSet())
          {'module_key': 'inventory', 'feature_key': k, 'enabled': true},
        for (final k in CashFunctionKeys.all.toSet())
          {'module_key': 'cash', 'feature_key': k, 'enabled': true},
        for (final k in CreditDuesFunctionKeys.all.toSet())
          {'module_key': 'credit', 'feature_key': k, 'enabled': true},
        for (final k in CustomersFunctionKeys.all.toSet())
          {'module_key': 'customers', 'feature_key': k, 'enabled': true},
        for (final k in [
          AdminFunctionKeys.dataManagementOpen,
          AdminFunctionKeys.dataManagementVerifyImportAccess,
        ])
          {'module_key': 'administration', 'feature_key': k, 'enabled': true},
      ],
      assetModules: const [
        {
          'id': 'sales',
          'title': 'Sales & Billing',
          'group': 'DAILY OPERATIONS',
          'icon': 'point_of_sale',
          'order': 1,
        },
        {
          'id': 'administration',
          'title': 'Administration',
          'group': 'BUSINESS MANAGEMENT',
          'icon': 'admin_panel_settings',
          'order': 14,
        },
        {
          'id': 'inventory',
          'title': 'Inventory & Stock',
          'group': 'YOUR SHOP',
          'icon': 'inventory',
          'order': 2,
        },
        {
          'id': 'cash',
          'title': 'Cash Handling',
          'group': 'DAILY OPERATIONS',
          'icon': 'account_balance_wallet',
          'order': 3,
        },
        {
          'id': 'credit',
          'title': 'Credit & Dues',
          'group': 'DAILY OPERATIONS',
          'icon': 'receipt_long',
          'order': 4,
        },
        {
          'id': 'customers',
          'title': 'Customers',
          'group': 'PEOPLE & PARTNERS',
          'icon': 'groups',
          'order': 5,
        },
      ],
    );

    final invService = InventoryService(db);
    final salesService = SalesService(db);
    final cashService = CashService(db);
    final creditService = CreditDuesService(db);
    final customerService = CustomersService(db);

    // Seed unit + category + product (₹200.00, 10 PCS opening stock) + open Cash Register (₹500.00) + Customer
    await invService.saveUnit(
      unitCode: 'PCS',
      unitName: 'Pieces',
      decimalPrecision: 3,
    );
    await invService.saveCategory(categoryCode: 'CAT0001', name: 'Hardware');
    final itemId = await invService.saveProduct(
      itemName: 'Steel Hammer',
      itemType: 'PRODUCT',
      unitCode: 'PCS',
      categoryCode: 'CAT0001',
    );
    await invService.saveBranchPricing(
      itemId: itemId,
      sellingPricePaise: 20000,
      costPricePaise: 14000,
      isAvailable: true,
      openingQtyMilli: 10000,
    );
    await cashService.openRegister(openingPaise: 50000);
    final customerId = await customerService.saveCustomer(
      name: 'Ramesh Kumar',
      phone: '9876543210',
    );

    // 1. HOLD BILL (2 PCS = ₹400.00) -> DRAFT only, stock untouched, cash drawer untouched
    final heldSaleId = await salesService.saveBill(
      lines: [SalesLineInput(itemId: itemId, qtyMilli: 2000)],
      post: false,
    );
    var snap = await salesService.load();
    expect(snap.drafts, hasLength(1));
    expect(snap.posted, isEmpty);
    expect(SalesService.integer(snap.products.single['stock_milli']), 10000);
    expect((await cashService.load()).drawerBalancePaise, 50000);

    // 2. RESUME HELD BILL -> CASH CHECKOUT (2 PCS = ₹400.00) -> POSTED, stock 8 PCS, drawer ₹900.00
    final postedCashId = await salesService.saveBill(
      lines: [SalesLineInput(itemId: itemId, qtyMilli: 2000)],
      post: true,
      draftSaleId: heldSaleId,
      payments: const [SalesPaymentInput(method: 'CASH', amountPaise: 40000)],
    );
    expect(postedCashId, heldSaleId);
    snap = await salesService.load();
    expect(snap.drafts, isEmpty);
    expect(snap.posted, hasLength(1));
    expect(SalesService.integer(snap.products.single['stock_milli']), 8000);
    expect((await cashService.load()).drawerBalancePaise, 90000);

    // 3. UPI CHECKOUT (1 PCS = ₹200.00) -> PENDING first, then Confirm UPI -> CONFIRMED
    await salesService.saveBill(
      lines: [SalesLineInput(itemId: itemId, qtyMilli: 1000)],
      post: true,
      payments: const [SalesPaymentInput(method: 'UPI', amountPaise: 20000)],
    );
    snap = await salesService.load();
    expect(SalesService.integer(snap.products.single['stock_milli']), 7000);
    expect(snap.pendingPayments, hasLength(1));
    expect((await cashService.load()).drawerBalancePaise, 90000);

    final pendingPaymentId = SalesService.integer(
      snap.pendingPayments.single['payment_id'],
    );
    await salesService.confirmPendingPayment(
      pendingPaymentId,
      referenceCode: 'UTR-778899',
    );
    snap = await salesService.load();
    expect(snap.pendingPayments, isEmpty);
    expect(snap.outstanding, 0);

    // 4. CREDIT CHECKOUT (3 PCS = ₹600.00) -> Creates Customer Receivable in Credit & Dues + Customers
    final creditSaleId = await salesService.saveBill(
      lines: [SalesLineInput(itemId: itemId, qtyMilli: 3000)],
      post: true,
      payments: const [],
      customerId: customerId,
    );
    snap = await salesService.load();
    expect(SalesService.integer(snap.products.single['stock_milli']), 4000);
    expect(snap.outstanding, 60000);

    var creditSnap = await creditService.load();
    expect(creditSnap.receivables, hasLength(1));
    expect(creditSnap.totalReceivablePaise, 60000);
    expect((await customerService.load()).totalReceivablePaise, 60000);

    // 5. COLLECT CREDIT BILL IN CASH -> Settles Customer Receivable & updates Cash Drawer to ₹1,500.00!
    await salesService.collect(
      creditSaleId,
      const SalesPaymentInput(method: 'CASH', amountPaise: 60000),
    );
    creditSnap = await creditService.load();
    expect(creditSnap.totalReceivablePaise, 0);
    expect((await cashService.load()).drawerBalancePaise, 150000);
    expect((await salesService.load()).outstanding, 0);

    final graphDb = await db.open();
    final commands = await graphDb.query(
      'syn_replica_commands',
      where: "aggregate_kind='sales_document'",
      orderBy: 'local_seq',
    );
    expect(commands, isNotEmpty);
    for (final command in commands) {
      final body = jsonDecode(command['command_body'] as String) as Map;
      final graph = body['canonical_graph'] as Map;
      expect(graph['version'], 1);
      final rows = graph['rows'] as List;
      expect(rows, isNotEmpty);
      for (final entry in rows) {
        final row = entry['row'] as Map;
        expect(row.containsKey('branch_id'), isFalse);
        expect(row.keys.where((k) => (k as String).endsWith('_id')), isEmpty);
      }
    }
    final collected =
        jsonDecode(commands.last['command_body'] as String) as Map;
    final collectedRows = collected['canonical_graph']['rows'] as List;
    final invoice =
        collectedRows.singleWhere((e) => e['table'] == 'pos_sales')['row']
            as Map;
    expect(invoice['total_paise'], 60000);
    expect(invoice['customer_uid'], isNotEmpty);
    expect(
      collectedRows.where((e) => e['table'] == 'pos_sale_lines'),
      hasLength(1),
    );
    expect(
      collectedRows.where((e) => e['table'] == 'inv_stock_movements'),
      hasLength(1),
    );
    expect(
      collectedRows.where((e) => e['table'] == 'crd_obligations'),
      hasLength(1),
    );
    expect(
      collectedRows.where((e) => e['table'] == 'crd_allocations'),
      hasLength(1),
    );

    // 6. Customer purchase history, returns handoff, and imported payment reconciliation
    final custHist = await salesService.customerPurchaseHistory(customerId);
    expect(custHist, hasLength(1));
    final retHandoff = await salesService.returnsHandoffForInvoice(
      creditSaleId,
    );
    expect(retHandoff.lines, hasLength(1));

    await salesService.saveBill(
      lines: [
        SalesLineInput(itemId: itemId, qtyMilli: 1000, discountPaise: 1000),
      ],
      post: true,
      payments: const [SalesPaymentInput(method: 'UPI', amountPaise: 19000)],
    );
    final reconciled = await salesService.reconcileImportedPayments([
      (referenceCode: 'STMT-UPI-001', amountPaise: 19000),
    ]);
    expect(reconciled, 1);
    expect((await salesService.load()).pendingPayments, isEmpty);

    final raw = await db.open();
    await raw.insert('app_settings', {
      'setting_uid': 'fixture-import-access',
      'scope_type': 'BRANCH',
      'scope_uid': 'branch-sales',
      'setting_key': DataImportService.devicePolicy,
      'value_json': jsonEncode({
        'device_users': {'11': 21},
      }),
      'sync_status': 'SYNCED',
    });
    final code =
        (await raw.query(
              'mst_items',
              columns: ['item_code'],
              where: 'item_id=?',
              whereArgs: [itemId],
            )).single['item_code']
            as String;
    final parser = DataImportService(db);
    final history = parser.inspectSalesHistory(
      'history.csv',
      Uint8List.fromList(
        utf8.encode(
          utf8
              .decode(parser.salesHistoryCsvSample())
              .replaceAll('SAMPLE_PRODUCT', code),
        ),
      ),
    );
    final beforeStock =
        (await salesService.load()).products.single['stock_milli'];
    final beforeCash = (await cashService.load()).drawerBalancePaise;
    expect(await salesService.importHistory(history), 1);
    expect(
      (await salesService.load()).products.single['stock_milli'],
      beforeStock,
    );
    expect((await cashService.load()).drawerBalancePaise, beforeCash);
    final historicalCommand = (await raw.query(
      'syn_replica_commands',
      where: "aggregate_kind='sales_document'",
      orderBy: 'local_seq DESC',
      limit: 1,
    )).single;
    final historicalBody =
        jsonDecode(historicalCommand['command_body'] as String) as Map;
    expect(historicalBody['action'], 'import_history');
    final historyRows = historicalBody['canonical_graph']['rows'] as List;
    expect(
      historyRows.where((e) => e['table'] == 'inv_stock_movements'),
      isEmpty,
    );
    expect(
      historyRows.singleWhere(
        (e) => e['table'] == 'fin_payments',
      )['row']['cash_session_uid'],
      isNull,
    );

    expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    // Customer pricing shares the real checkout/ledger fixture above.
    final branch = (await raw.query('org_branches')).single['branch_id'] as int;
    await raw.insert('inv_stock_movements', {
      'movement_uid': 'customer-price-test-stock',
      'branch_id': branch,
      'item_id': itemId,
      'reason': 'OPENING',
      'qty_delta_milli': 30000,
      'movement_at_ms': DateTime.now().millisecondsSinceEpoch,
    });
    Future<int> priceBill(
      int? customer, {
      int? price,
      bool remember = false,
      int version = 0,
      bool post = true,
      int? held,
      int payment = 20000,
    }) => salesService.saveBill(
      customerId: customer,
      post: post,
      draftSaleId: held,
      lines: [
        SalesLineInput(
          itemId: itemId,
          qtyMilli: 1000,
          unitPricePaise: price,
          priceCustomerId: customer,
          rememberCustomerPrice: remember,
          customerPriceVersion: version,
        ),
      ],
      payments: post
          ? [SalesPaymentInput(method: 'CASH', amountPaise: payment)]
          : [],
    );
    await expectLater(
      priceBill(null, price: 18000, remember: true),
      throwsStateError,
    );
    final priceHold = await priceBill(
      customerId,
      price: 18000,
      remember: true,
      post: false,
    );
    expect(await raw.query('mst_customer_item_prices'), isEmpty);
    expect(
      (await salesService.billLines(priceHold)).single['unit_price_paise'],
      18000,
    );
    final agreed = await priceBill(
      customerId,
      price: 18000,
      remember: true,
      held: priceHold,
      payment: 18000,
    );
    expect((await salesService.customerPrices(customerId))[itemId], (
      pricePaise: 18000,
      version: 1,
    ));
    expect(
      (await raw.query('mst_branch_items')).single['selling_price_paise'],
      20000,
    );
    final automatic = await priceBill(customerId, payment: 18000);
    expect(
      (await salesService.billLines(automatic)).single['unit_price_paise'],
      18000,
    );
    final secondCustomer = await customerService.saveCustomer(
      name: 'Other customer',
      phone: '9876543200',
    );
    final otherBill = await priceBill(secondCustomer);
    expect(
      (await salesService.billLines(otherBill)).single['unit_price_paise'],
      20000,
    );
    final walkIn = await priceBill(null);
    expect(
      (await salesService.billLines(walkIn)).single['unit_price_paise'],
      20000,
    );
    await expectLater(
      priceBill(
        customerId,
        price: 19000,
        remember: true,
        version: 1,
        payment: 40000,
      ),
      throwsStateError,
    );
    expect(
      (await salesService.customerPrices(customerId))[itemId]!.pricePaise,
      18000,
    );
    final changed = await priceBill(
      customerId,
      price: 19000,
      remember: true,
      version: 1,
      payment: 19000,
    );
    expect((await salesService.customerPrices(customerId))[itemId], (
      pricePaise: 19000,
      version: 2,
    ));
    expect(
      (await salesService.billLines(agreed)).single['unit_price_paise'],
      18000,
    );
    await expectLater(
      priceBill(
        customerId,
        price: 17000,
        remember: true,
        version: 1,
        payment: 17000,
      ),
      throwsStateError,
    );
    await expectLater(
      priceBill(customerId, price: 17000, payment: 17000),
      throwsStateError,
    );
    final changedUid = (await raw.query(
      'pos_sales',
      where: 'sale_id=?',
      whereArgs: [changed],
    )).single['sale_uid'];
    final command = (await raw.query(
      'syn_replica_commands',
      where: 'aggregate_uid=?',
      whereArgs: [changedUid],
    )).single;
    final graph =
        (jsonDecode(
              command['command_body'] as String,
            )['canonical_graph']['rows']
            as List);
    final priceImage = Map<String, Object?>.from(
      graph.singleWhere((r) => r['table'] == 'mst_customer_item_prices'),
    );
    expect((priceImage['row'] as Map).containsKey('branch_id'), isFalse);
    Future<void> applyPrice(Map<String, Object?> image) => db.transaction(
      (txn) => ModuleDomainAdapter.apply(txn, branch, (
        sequence: 1,
        domain: 'sales_document',
        branchUid: 'branch-sales',
        tenantUid: 'tenant-sales',
        aggregateUid: image['uid_val'] as String,
        baseRevision: 1,
        revision: 2,
        aggregate: image,
      )),
    );
    await applyPrice(priceImage);
    final invalid = {
      ...priceImage,
      'row': {...(priceImage['row'] as Map), 'party_uid': 'another-customer'},
    };
    await expectLater(applyPrice(invalid), throwsFormatException);
    await raw.insert('org_branches', {
      'branch_id': 999,
      'branch_uid': 'other-branch',
      'tenant_uid': 'tenant-sales',
      'branch_code': 'OTHER',
      'name': 'Other branch',
      'business_type': 'retail',
    });
    final foreign = await raw.insert('mst_parties', {
      'party_uid': 'foreign-customer',
      'tenant_uid': 'tenant-sales',
      'branch_id': 999,
      'party_type': 'CUSTOMER',
      'party_name': 'Foreign customer',
    });
    await expectLater(salesService.customerPrices(foreign), throwsStateError);
    await raw.update(
      'org_user_branches',
      {'role_code': 'EMPLOYEE'},
      where: 'branch_id=? AND user_id=?',
      whereArgs: [branch, 21],
    );
    await priceBill(customerId, payment: 19000);
    await expectLater(
      priceBill(
        customerId,
        price: 17000,
        remember: true,
        version: 2,
        payment: 17000,
      ),
      throwsStateError,
    );
    expect(
      (await salesService.customerPrices(customerId))[itemId]!.pricePaise,
      19000,
    );
    expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
    'Customer pricing v9 migration preserves encrypted bills and defaults',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'kallah_price_migration_',
      );
      final file = path.join(dir.path, 'migration.db');
      final key = base64UrlEncode(List<int>.generate(32, (i) => i + 1));
      AppDatabase makeDb() => AppDatabase(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: file,
        databaseKey: key,
      );
      final before = makeDb();
      final raw = await before.open();
      addTearDown(() async {
        await before.close();
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      await raw.insert('org_branches', {
        'branch_id': 1,
        'branch_uid': 'migration-branch',
        'tenant_uid': 'migration-tenant',
        'branch_code': 'M1',
        'name': 'Old shop',
        'business_type': 'retail',
      });
      await raw.insert('mst_units', {
        'unit_id': 1,
        'unit_uid': 'u1',
        'unit_code': 'PCS',
        'unit_name': 'Piece',
      });
      await raw.insert('mst_items', {
        'item_id': 1,
        'item_uid': 'i1',
        'tenant_uid': 'migration-tenant',
        'item_code': 'P1',
        'item_type': 'PRODUCT',
        'item_name': 'Old product',
        'unit_id': 1,
      });
      await raw.insert('pos_sales', {
        'sale_id': 1,
        'sale_uid': 'old-sale',
        'branch_id': 1,
        'sale_no': 'OLD1',
        'status': 'POSTED',
        'created_at_ms': 1,
        'posted_at_ms': 1,
        'total_paise': 12500,
      });
      await raw.insert('pos_sale_lines', {
        'sale_line_uid': 'old-line',
        'sale_id': 1,
        'line_no': 1,
        'item_id': 1,
        'item_name_snapshot': 'Old product',
        'unit_code_snapshot': 'PCS',
        'qty_milli': 1000,
        'unit_price_paise': 12500,
        'line_total_paise': 12500,
      });
      // Only this new temporary fixture is converted back to the v9 shape.
      await raw.execute('DROP TABLE mst_customer_item_prices');
      await raw.execute('DROP TRIGGER trg_pos_sale_lines_dirty');
      await raw.execute(
        'ALTER TABLE pos_sale_lines DROP COLUMN customer_price_override',
      );
      await raw.execute(
        'ALTER TABLE pos_sale_lines DROP COLUMN customer_price_version',
      );
      await raw.execute('PRAGMA user_version=9');
      await before.close();
      final after = makeDb();
      addTearDown(after.close);
      final migrated = await after.open();
      expect(
        (await migrated.rawQuery('PRAGMA user_version')).single.values.single,
        DatabaseTables.version,
      );
      final line = (await migrated.query('pos_sale_lines')).single;
      expect(line['unit_price_paise'], 12500);
      expect(line['customer_price_override'], 0);
      expect(line['customer_price_version'], 0);
      expect(await migrated.query('mst_customer_item_prices'), isEmpty);
      expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        dir.listSync().whereType<Directory>().any(
          (d) => path.basename(d.path).startsWith('kallah-before-v9-'),
        ),
        isTrue,
      );
    },
  );

  test('SalesFunctionKeys covers all 27 unique keys and enforces fail-closed gating', () async {
    expect(SalesFunctionKeys.all, hasLength(27));
    expect(SalesFunctionKeys.all.toSet(), hasLength(27));

    final dir = await Directory.systemTemp.createTemp('kallah_sales_gate_');
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(dir.path, 'pos_gate.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 5)),
      tenantUid: 'tenant-sg',
      branchUid: 'branch-sg',
      deviceId: 12,
      userId: 22,
    );
    addTearDown(() async {
      await db.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    await db.open();
    await db.upsertHostedBranch(
      hostedTenantUid: 'tenant-sg',
      hostedBranchUid: 'branch-sg',
      hostedBranchCode: 'B02',
      hostedBranchName: 'Gate Branch',
      hostedBusinessType: 'retail',
    );
    await db.applySystemRoster(
      devices: const [
        {
          'device_id': 12,
          'label': 'Counter',
          'platform': 'android',
          'status': 'active',
          'assigned_user_id': 22,
        },
      ],
      users: const [
        {
          'user_id': 22,
          'display_name': 'Owner',
          'role_code': 'owner',
          'status': 'active',
        },
      ],
    );
    final allowed = <String>{
      SalesFunctionKeys.overviewOpen,
      SalesFunctionKeys.billingOpen,
      SalesFunctionKeys.billingAddCartItem,
      SalesFunctionKeys.billingCreate,
    };
    await db.applySystemCatalog(
      modules: const [
        {'module_key': 'sales', 'title': 'Sales', 'enabled': true},
        {'module_key': 'inventory', 'title': 'Inventory', 'enabled': true},
      ],
      features: [
        for (final k in SalesFunctionKeys.all)
          {
            'module_key': 'sales',
            'feature_key': k,
            'enabled': allowed.contains(k),
          },
        for (final k in InventoryFunctionKeys.all)
          {'module_key': 'inventory', 'feature_key': k, 'enabled': true},
      ],
      assetModules: const [],
    );
    final inv = InventoryService(db);
    await inv.saveUnit(
      unitCode: 'PCS',
      unitName: 'Pieces',
      decimalPrecision: 0,
    );
    final itemId = await inv.saveProduct(itemName: 'Bun', unitCode: 'PCS');
    await inv.saveBranchPricing(
      itemId: itemId,
      sellingPricePaise: 2000,
      costPricePaise: 1000,
      isAvailable: true,
      openingQtyMilli: 5000,
    );
    final svc = SalesService(db);
    // Discount blocked
    await expectLater(
      () => svc.saveBill(
        lines: [
          SalesLineInput(itemId: itemId, qtyMilli: 1000, discountPaise: 100),
        ],
        post: true,
      ),
      throwsStateError,
    );
    // Cash checkout blocked
    await expectLater(
      () => svc.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 1000)],
        post: true,
        payments: const [SalesPaymentInput(method: 'CASH', amountPaise: 2000)],
      ),
      throwsStateError,
    );
    // Non-cash checkout blocked
    await expectLater(
      () => svc.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 1000)],
        post: true,
        payments: const [SalesPaymentInput(method: 'UPI', amountPaise: 2000)],
      ),
      throwsStateError,
    );
    // Credit checkout blocked
    await expectLater(
      () => svc.saveBill(
        lines: [SalesLineInput(itemId: itemId, qtyMilli: 1000)],
        post: true,
      ),
      throwsStateError,
    );
    // Reconcile blocked
    await expectLater(
      () => svc.reconcileImportedPayments([
        (referenceCode: 'R1', amountPaise: 2000),
      ]),
      throwsStateError,
    );
  });
}
