import 'package:app_kallah_pos/core/common/image_process/image_prompt_builder.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/inventory/inventory_categories_units_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_category_detail_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_product_detail_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_products_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

InventoryService _fakeService() => InventoryService(
  AppDatabase(
    databasePath: inMemoryDatabasePath,
    databaseKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    databaseFactory: databaseFactoryFfi,
  ),
);

InventoryPolicySnapshot _policy({
  Map<String, bool>? flags,
  bool allowAll = true,
}) => InventoryPolicySnapshot(
  branchId: 1,
  branchUid: 'br-1',
  branchName: 'Ponmalar Bakery',
  branchCode: 'BR01',
  tenantUid: 'ten-1',
  deviceLocked: false,
  moduleEnabled: true,
  actorRole: 'OWNER',
  actorUserId: 1,
  actorDisplayName: 'Owner',
  hasCanonicalThreePartKeys: true,
  featureFlags:
      flags ??
      (allowAll
          ? {for (final k in InventoryFunctionKeys.all) k: true}
          : const {}),
  planName: 'Pro',
  planLimits: const {'products': 500},
  stockPolicy: const InventoryStockPolicy(),
  hasWriteLease: true,
  writeLeaseExpired: false,
  writeLeasePolicyRevision: '1',
  writeLeaseInstallationUid: 'inst-1',
  leaseFunctions: InventoryFunctionKeys.all.toSet(),
);

InventorySnapshot _sampleSnapshot({InventoryPolicySnapshot? policy}) =>
    InventorySnapshot(
      policy: policy ?? _policy(),
      units: const [
        {
          'unit_id': 1,
          'unit_uid': 'u-pcs',
          'unit_code': 'PCS',
          'unit_name': 'Pieces',
          'decimal_precision': 0,
          'is_active': 1,
        },
      ],
      categories: const [
        {
          'category_id': 1,
          'category_uid': 'cat-snacks',
          'category_code': 'SNACKS',
          'name': 'Snacks',
          'is_active': 1,
        },
        {
          'category_id': 2,
          'category_uid': 'cat-tea',
          'category_code': 'BEV',
          'name': 'Beverages',
          'is_active': 1,
        },
      ],
      products: const [
        {
          'item_id': 1,
          'item_uid': 'item-bun',
          'item_code': 'PRD001',
          'item_name': 'Butter Bun',
          'item_type': 'PRODUCT',
          'is_active': 1,
          'category_id': 1,
          'category_code': 'SNACKS',
          'category_name': 'Snacks',
          'unit_id': 1,
          'unit_code': 'PCS',
          'branch_item_id': 10,
          'selling_price_paise': 1500,
          'cost_price_paise': 900,
          'reorder_level_milli': 5000,
          'is_available': 1,
          'qty_milli': 20000,
        },
        {
          'item_id': 2,
          'item_uid': 'item-tea',
          'item_code': 'PRD002',
          'item_name': 'Masala Tea',
          'item_type': 'SERVICE',
          'is_active': 1,
          'category_id': 2,
          'category_code': 'BEV',
          'category_name': 'Beverages',
          'unit_id': 1,
          'unit_code': 'PCS',
          'branch_item_id': 11,
          'selling_price_paise': 2000,
          'cost_price_paise': 800,
          'reorder_level_milli': 0,
          'is_available': 1,
          'qty_milli': 0,
        },
        {
          'item_id': 3,
          'item_uid': 'item-old',
          'item_code': 'PRD003',
          'item_name': 'Old Cake',
          'item_type': 'PRODUCT',
          'is_active': 0,
          'category_id': 1,
          'category_code': 'SNACKS',
          'category_name': 'Snacks',
          'unit_id': 1,
          'unit_code': 'PCS',
          'branch_item_id': 12,
          'selling_price_paise': 5000,
          'cost_price_paise': 3000,
          'reorder_level_milli': 2000,
          'is_available': 0,
          'qty_milli': 0,
        },
        {
          'item_id': 4,
          'item_uid': 'item-unavail',
          'item_code': 'PRD004',
          'item_name': 'Cold Coffee',
          'item_type': 'PRODUCT',
          'is_active': 1,
          'category_id': 1,
          'category_code': 'SNACKS',
          'category_name': 'Snacks',
          'unit_id': 1,
          'unit_code': 'PCS',
          'branch_item_id': 13,
          'selling_price_paise': 4500,
          'cost_price_paise': 2000,
          'reorder_level_milli': 2000,
          'is_available': 0,
          'qty_milli': 0,
        },
      ],
      movements: const [],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ProductSocialCaptionPromptBuilder generates platform captions and composes price/availability',
    () {
      final igPrompt = ProductSocialCaptionPromptBuilder.build(
        platform: 'Instagram',
        productName: 'Masala Tea',
        categoryName: 'Beverages',
        branchName: 'Ponmalar Bakery',
        priceText: '₹20.00',
        availabilityText: 'Available Now',
      );
      expect(igPrompt, contains('Instagram'));
      expect(igPrompt, contains('Masala Tea'));
      expect(igPrompt, contains('8 to 12 relevant'));
      expect(igPrompt, contains('₹20.00'));

      final composed = ProductSocialCaptionPromptBuilder.composeShareCaption(
        productName: 'Masala Tea',
        savedCaption: 'Fresh hot masala tea! #TeaLovers',
        includePrice: true,
        priceText: '₹20.00',
        includeAvailability: true,
        availabilityText: 'Available Now',
      );
      expect(composed, contains('Fresh hot masala tea! #TeaLovers'));
      expect(composed, contains('Price: ₹20.00'));
      expect(composed, contains('Status: Available Now'));
    },
  );

  testWidgets(
    'InventoryProductsPage filters Active/Inactive/All + dynamic category pills and opens full-page detail',
    (tester) async {
      final service = _fakeService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsPage(
              snapshot: _sampleSnapshot(),
              service: service,
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      // Equal compact heights for Add & Lookup buttons
      final addSize = tester.getSize(find.byKey(const ValueKey('products-add-btn')));
      final lookupSize = tester.getSize(
        find.byKey(const ValueKey('products-lookup-btn')),
      );
      expect(addSize.height, 40);
      expect(lookupSize.height, 40);
      expect(addSize.width, lookupSize.width);

      // Default Active filter shows Butter Bun & Masala Tea (including SERVICE No Stock badge), hides Old Cake
      expect(find.text('Butter Bun'), findsOneWidget);
      expect(find.text('Masala Tea'), findsOneWidget);
      expect(find.text('No Stock'), findsOneWidget);
      expect(find.text('Old Cake'), findsNothing);

      // Filter by Beverages category pill
      await tester.tap(find.byKey(const ValueKey('products-cat-BEV')));
      await tester.pump();
      expect(find.text('Masala Tea'), findsOneWidget);
      expect(find.text('Butter Bun'), findsNothing);

      // Switch to Inactive filter -> shows BOTH Old Cake (deactivated) AND Cold Coffee (Not available)
      await tester.tap(find.byKey(const ValueKey('products-status-inactive')));
      await tester.pump();
      expect(find.text('Old Cake'), findsOneWidget);
      expect(find.text('Cold Coffee'), findsOneWidget);
      expect(find.text('Masala Tea'), findsNothing);
      expect(find.byKey(const ValueKey('products-cat-BEV')), findsNothing);
      expect(find.byKey(const ValueKey('products-cat-SNACKS')), findsOneWidget);

      // Verify frozen right-side Grid Column selector & Compact toggle exist and work
      expect(find.byKey(const ValueKey('products-grid-columns')), findsOneWidget);
      expect(find.byKey(const ValueKey('products-result-density')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('products-result-density')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('products-result-density')));
      await tester.pump();

      // Switch back to Active and tap Masala Tea card -> opens Full Page detail
      await tester.tap(find.byKey(const ValueKey('products-status-active')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('inventory-product-card-2')));
      await tester.pumpAndSettle();

      // Verify top-left back button, Camera hidden in View mode, and Instagram -> WhatsApp -> Edit order
      expect(find.byKey(const ValueKey('product-detail-back-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('product-detail-camera-btn')), findsNothing);
      final igX = tester
          .getCenter(find.byKey(const ValueKey('product-detail-instagram-btn')))
          .dx;
      final waX = tester
          .getCenter(find.byKey(const ValueKey('product-detail-whatsapp-btn')))
          .dx;
      final editX = tester
          .getCenter(find.byKey(const ValueKey('product-detail-edit-btn')))
          .dx;
      expect(igX, lessThan(waX));
      expect(waX, lessThan(editX));

      // Switch to Edit mode -> Camera icon now appears BEFORE Instagram!
      await tester.tap(find.byKey(const ValueKey('product-detail-edit-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('product-detail-camera-btn')), findsOneWidget);
      final camX = tester
          .getCenter(find.byKey(const ValueKey('product-detail-camera-btn')))
          .dx;
      final igEditX = tester
          .getCenter(find.byKey(const ValueKey('product-detail-instagram-btn')))
          .dx;
      expect(camX, lessThan(igEditX));
      expect(
        find.byKey(const ValueKey('mandatory-stock-qty-field')),
        findsNothing,
      );
      final detailScrollable = find
          .descendant(
            of: find.byType(InventoryProductDetailPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('toggle-track-inventory')),
        200,
        scrollable: detailScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('toggle-track-inventory')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('mandatory-stock-qty-field')),
        120,
        scrollable: detailScrollable,
      );
      expect(
        find.byKey(const ValueKey('mandatory-stock-qty-field')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('delete-product-detail-btn')),
        200,
        scrollable: detailScrollable,
      );
      expect(
        find.byKey(const ValueKey('delete-product-detail-btn')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Feature keys hide restricted controls (Add, Lookup, Price, Instagram, WhatsApp, Edit)',
    (tester) async {
      final restrictedPolicy = _policy(
        allowAll: false,
        flags: const {
          InventoryFunctionKeys.productsList: true,
          InventoryFunctionKeys.productsCreate: false,
          InventoryFunctionKeys.productsLookup: false,
          InventoryFunctionKeys.productsSellingPrice: false,
          InventoryFunctionKeys.productsCostPrice: false,
          InventoryFunctionKeys.productsLifecycle: false,
          InventoryFunctionKeys.alertsEditThresholdHandoff: false,
        },
      );
      final service = _fakeService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsPage(
              snapshot: _sampleSnapshot(policy: restrictedPolicy),
              service: service,
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('products-add-btn')), findsNothing);
      expect(find.byKey(const ValueKey('products-lookup-btn')), findsNothing);
      expect(find.text('₹15.00'), findsNothing);

      // Tap Butter Bun -> Detail page must hide Instagram, WhatsApp, and Edit icons
      await tester.tap(find.byKey(const ValueKey('inventory-product-card-1')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('product-detail-instagram-btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('product-detail-whatsapp-btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('product-detail-edit-btn')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Instagram share sheet copies AI caption prompt to clipboard',
    (tester) async {
      String? copiedPrompt;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedPrompt = (call.arguments as Map)['text']?.toString();
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final service = _fakeService();
      await tester.pumpWidget(
        MaterialApp(
          home: InventoryProductDetailPage(
            snapshot: _sampleSnapshot(),
            service: service,
            product: _sampleSnapshot().products.first,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey('product-detail-instagram-btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Share to Instagram · Butter Bun'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('copy-social-caption-prompt-btn')),
      );
      await tester.pumpAndSettle();

      expect(copiedPrompt, isNotNull);
      expect(copiedPrompt, contains('Instagram'));
      expect(copiedPrompt, contains('Butter Bun'));
      expect(copiedPrompt, contains('₹15.00'));
    },
  );

  test(
    'CategorySocialCaptionPromptBuilder generates platform prompt and composes item count/highlights',
    () {
      final prompt = CategorySocialCaptionPromptBuilder.build(
        platform: 'Instagram',
        categoryName: 'Snacks',
        branchName: 'Ponmalar Bakery',
        productCount: 4,
        highlightProducts: const ['Butter Bun', 'Ghee Biscuit'],
      );
      expect(prompt, contains('Instagram'));
      expect(prompt, contains('Snacks'));
      expect(prompt, contains('4 products'));
      expect(prompt, contains('Butter Bun, Ghee Biscuit'));

      final caption = CategorySocialCaptionPromptBuilder.composeShareCaption(
        categoryName: 'Snacks',
        savedCaption: 'Crispy fresh bakery snacks!',
        includeProductCount: true,
        productCount: 4,
        includeTopProducts: true,
        topProducts: const ['Butter Bun', 'Ghee Biscuit'],
      );
      expect(caption, contains('Crispy fresh bakery snacks!'));
      expect(caption, contains('4 items available now'));
      expect(caption, contains('Featured: Butter Bun · Ghee Biscuit'));
    },
  );

  testWidgets(
    'InventoryCategoriesUnitsPage renders HD grid, frozen controls, and opens full-page Category detail',
    (tester) async {
      final service = _fakeService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryCategoriesUnitsPage(
              snapshot: _sampleSnapshot(),
              service: service,
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify compact Add button, section tabs, frozen right-side grid/density controls
      expect(find.byKey(const ValueKey('categories-add-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('section-tab-categories')), findsOneWidget);
      expect(find.byKey(const ValueKey('section-tab-units')), findsOneWidget);
      expect(find.byKey(const ValueKey('categories-grid-columns')), findsOneWidget);
      expect(find.byKey(const ValueKey('categories-result-density')), findsOneWidget);

      // Tap Snacks category card -> opens Full Page detail
      await tester.tap(find.byKey(const ValueKey('inventory-category-card-1')));
      await tester.pumpAndSettle();

      // View mode: Back + Instagram -> WhatsApp -> Edit; Camera hidden in View mode
      expect(find.byKey(const ValueKey('category-detail-back-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('category-detail-camera-btn')), findsNothing);
      final igX = tester
          .getCenter(find.byKey(const ValueKey('category-detail-instagram-btn')))
          .dx;
      final waX = tester
          .getCenter(find.byKey(const ValueKey('category-detail-whatsapp-btn')))
          .dx;
      final editX = tester
          .getCenter(find.byKey(const ValueKey('category-detail-edit-btn')))
          .dx;
      expect(igX, lessThan(waX));
      expect(waX, lessThan(editX));

      // Switch to Edit mode -> Camera appears before Instagram, Delete Category button exists
      await tester.tap(find.byKey(const ValueKey('category-detail-edit-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('category-detail-camera-btn')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('delete-category-detail-btn')),
        findsOneWidget,
      );
    },
  );

  test('EntityImagePromptBuilder generates dedicated Unit of Measure prompt', () {
    final prompt = EntityImagePromptBuilder.build(
      entityKind: 'unit',
      subjectName: 'Kilogram',
      blurredBackground: true,
      text1: 'Kilogram',
      text1Language: 'English',
    );
    expect(prompt, contains('Unit of Measure: Kilogram'));
    expect(prompt, contains('measurement/packaging unit'));
    expect(prompt, contains('Text 1 (Bottom-Right Overlay): Kilogram'));
  });
}
