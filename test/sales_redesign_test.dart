import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/cash/cash_service.dart';
import 'package:app_kallah_pos/features/orders/orders_service.dart';
import 'package:app_kallah_pos/features/returns/returns_service.dart';
import 'package:app_kallah_pos/features/sales/sales_new_bill_page.dart';
import 'package:app_kallah_pos/features/sales/sales_quotation_builder_page.dart';
import 'package:app_kallah_pos/features/sales/sales_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _PricingSalesService extends SalesService {
  _PricingSalesService({this.rates = const {}})
    : super(
        AppDatabase(
          databasePath: inMemoryDatabasePath,
          databaseKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
          databaseFactory: databaseFactoryFfi,
        ),
      );
  final Map<int, Map<int, ({int pricePaise, int version})>> rates;
  @override
  Future<Map<int, ({int pricePaise, int version})>> customerPrices(
    int customerId,
  ) async => rates[customerId] ?? {};
}

SalesService _fakeSalesService() => _PricingSalesService();

ModulePolicySnapshot _allowAllSalesPolicy() => ModulePolicySnapshot(
  moduleCode: 'sales',
  tenantUid: 'ten-1',
  branchId: 1,
  branchUid: 'br-1',
  branchName: 'Ponmalar Bakery',
  branchCode: 'B34',
  deviceId: 1,
  deviceLocked: false,
  moduleEnabled: true,
  actorUserId: 1,
  actorRoleCode: 'OWNER',
  planName: 'Diamond',
  hasWriteLease: true,
  writeLeaseExpired: false,
  writeLeasePolicyRevision: '1',
  writeLeaseInstallationUid: 'inst-1',
  writeLeaseFunctions: SalesFunctionKeys.all.toSet(),
  enabledFeatures: SalesFunctionKeys.all.toSet(),
  disabledFeatures: const <String>{},
  planLimits: const <String, int>{},
  hasCanonicalKeysSeeded: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Customer pricing long press updates totals and clears on walk-in',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = _PricingSalesService(
        rates: const {
          7: {1: (pricePaise: 1200, version: 1)},
        },
      );
      final snapshot = SalesSnapshot(
        policy: _allowAllSalesPolicy(),
        products: const [
          {
            'item_id': 1,
            'item_uid': 'bun',
            'item_code': 'BUN',
            'item_name': 'Butter Bun',
            'item_type': 'PRODUCT',
            'unit_code': 'PCS',
            'decimal_precision': 0,
            'selling_price_paise': 1500,
            'is_available': 1,
            'branch_item_id': 1,
            'stock_milli': 20000,
          },
        ],
        customers: const [
          {'party_id': 7, 'party_uid': 'cust-7', 'party_name': 'Ravi'},
        ],
        bills: const [],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SalesNewBillPage(
              service: service,
              snapshot: snapshot,
              onSaved: () {},
              initialQuotation: const {
                'record_uid': 'q1',
                'party_uid': 'cust-7',
                'counterparty_ref': 'Ravi',
                'note': '{"lines":[{"item_id":1,"qty_milli":2000}]}',
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('\u20b9 24.00'), findsWidgets);
      final unit = find.byKey(const ValueKey('bill-unit-price-1'));
      await tester.longPress(unit);
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('customer-unit-price-input'));
      expect(input, findsOneWidget);
      await tester.enterText(input, '0');
      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(find.text('Enter a price greater than zero.'), findsOneWidget);
      await tester.enterText(input, '10');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text('\u20b9 20.00'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('bill-customer')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Walk in Customer').last);
      await tester.pumpAndSettle();
      expect(find.text('\u20b9 30.00'), findsWidgets);
      await tester.longPress(unit);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('customer-unit-price-input')),
        findsNothing,
      );
      expect(
        find.text(
          'Select an existing saved customer to edit their unit price.',
        ),
        findsOneWidget,
      );
    },
  );

  test('shortBillCode & shortDocCode always return memorable max-5-char codes', () {
    expect(
      SalesService.shortBillCode({'sale_id': 1, 'status': 'POSTED'}),
      'B0001',
    );
    expect(
      SalesService.shortBillCode({'sale_id': 42, 'status': 'DRAFT'}),
      'H0042',
    );
    expect(
      SalesService.shortBillCode({'sale_id': 123456, 'status': 'POSTED'}).length,
      lessThanOrEqualTo(5),
    );
    expect(
      SalesService.shortDocCode({
        'step_kind': 'QUOTATION',
        'document_no': 'QUO001',
      }),
      'Q0001',
    );
    expect(
      SalesService.shortDocCode({
        'step_kind': 'PROFORMA',
        'document_no': 'PRF012',
      }),
      'P0012',
    );
  });

  test('Multi-device short codes prefix A, B, C across bills, drafts, quotes, orders, returns, and shifts', () {
    expect(ModuleFoundation.deviceIndexLetter(0), 'A');
    expect(ModuleFoundation.deviceIndexLetter(1), 'B');
    expect(ModuleFoundation.deviceIndexLetter(2), 'C');
    expect(ModuleFoundation.deviceIndexLetter(25), 'Z');
    expect(ModuleFoundation.deviceIndexLetter(26), 'AA');

    expect(
      SalesService.shortBillCode({'sale_id': 9, 'sale_no': 'POS-A0001-9f2e84', 'status': 'POSTED'}),
      'BA0001',
    );
    expect(
      SalesService.shortBillCode({'sale_id': 10, 'sale_no': 'POS-B0001-b3711c', 'status': 'POSTED'}),
      'BB0001',
    );
    expect(
      SalesService.shortBillCode({'sale_id': 11, 'sale_no': 'POS-C0004-c11111', 'status': 'DRAFT'}),
      'HC0004',
    );
    expect(
      SalesService.shortDocCode({'step_kind': 'QUOTATION', 'document_no': 'QB0002'}),
      'QB0002',
    );
    expect(
      SalesService.shortDocCode({'step_kind': 'PROFORMA', 'document_no': 'PC0003'}),
      'PC0003',
    );
    expect(
      OrdersService.shortOrderCode({'sale_id': 5, 'sale_no': 'ORD-B0001-a1b2c3'}),
      'OB0001',
    );
    expect(
      ReturnsService.shortReturnCode({'return_id': 5, 'return_no': 'RET-B0002'}),
      'RB0002',
    );
    expect(
      CashService.shortSessionCode({'cash_session_id': 5, 'cash_session_uid': 'cs-B0001-a1b2c3'}),
      'SB0001',
    );
  });

  test('decodeQuotationNote parses itemized JSON lines and plain legacy text', () {
    final jsonResult = SalesService.decodeQuotationNote(
      '{"note":"Urgent delivery","lines":[{"item_name":"Butter Bun","qty_milli":2000,"line_total_paise":3000}]}',
    );
    expect(jsonResult.note, 'Urgent delivery');
    expect(jsonResult.lines.length, 1);
    expect(jsonResult.lines.first['item_name'], 'Butter Bun');

    final legacy = SalesService.decodeQuotationNote('Plain text estimate note');
    expect(legacy.note, 'Plain text estimate note');
    expect(legacy.lines, isEmpty);
  });

  testWidgets('SalesQuotationBuilderPage adds catalog products and computes live total', (
    tester,
  ) async {
    final service = _fakeSalesService();
    final snapshot = SalesSnapshot(
      policy: _allowAllSalesPolicy(),
      products: const [
        {
          'item_id': 1,
          'item_uid': 'item-bun',
          'item_code': 'PRD001',
          'item_name': 'Butter Bun',
          'unit_code': 'BOX',
          'selling_price_paise': 1500,
          'category_code': 'SNACKS',
          'category_name': 'Snacks',
        },
        {
          'item_id': 2,
          'item_uid': 'item-tea',
          'item_code': 'PRD002',
          'item_name': 'Masala Tea',
          'unit_code': 'PCS',
          'selling_price_paise': 2000,
          'category_code': 'BEV',
          'category_name': 'Beverages',
        },
      ],
      bills: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SalesQuotationBuilderPage(
          service: service,
          snapshot: snapshot,
          initialKind: 'QUOTATION',
        ),
      ),
    );
    await tester.pump();

    // Tap Butter Bun twice (2 x ₹15 = ₹30) and Masala Tea once (₹20) => ₹50.00
    await tester.tap(find.byKey(const ValueKey('quote-prod-card-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quote-prod-card-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quote-prod-card-2')));
    await tester.pump();

    expect(find.text('₹50.00'), findsWidgets);
    expect(find.text('2 items'), findsOneWidget);
  });

  testWidgets('SalesNewBillPage pre-fills cart items & customer from initialQuotation', (
    tester,
  ) async {
    final service = _fakeSalesService();
    final snapshot = SalesSnapshot(
      policy: _allowAllSalesPolicy(),
      products: const [
        {
          'item_id': 1,
          'item_uid': 'item-bun',
          'item_code': 'PRD001',
          'item_name': 'Butter Bun',
          'item_type': 'PRODUCT',
          'unit_code': 'BOX',
          'decimal_precision': 0,
          'selling_price_paise': 1500,
          'is_available': 1,
          'branch_item_id': 1,
          'stock_milli': 20000,
          'category_code': 'SNACKS',
          'category_name': 'Snacks',
        },
      ],
      bills: const [],
      customers: const [
        {'party_id': 7, 'party_uid': 'cust-7', 'party_name': 'Ravi Kumar'},
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SalesNewBillPage(
            service: service,
            snapshot: snapshot,
            onSaved: () {},
            initialQuotation: const {
              'record_uid': 'quo-1',
              'step_kind': 'QUOTATION',
              'document_no': 'Q0001',
              'party_uid': 'cust-7',
              'counterparty_ref': 'Ravi Kumar',
              'note':
                  '{"note":"","lines":[{"item_id":1,"item_code":"PRD001","item_name":"Butter Bun","qty_milli":2000,"unit_price_paise":1500,"line_total_paise":3000}]}',
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Converting Q0001'), findsOneWidget);
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('₹ 30.00'), findsWidgets);
  });
}
