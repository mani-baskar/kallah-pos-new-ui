import 'package:app_kallah_pos/core/common/regional_name_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/core/common/sync/business_transaction/business_transaction_engine.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/inventory/inventory_overview_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_product_detail_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_reorder_alerts_page.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _sample = InventorySnapshot(
  products: [
    <String, Object?>{
      'item_id': 1,
      'branch_item_id': 11,
      'item_name': 'Tea',
      'item_code': 'TEA',
      'unit_code': 'PCS',
      'qty_milli': 2500,
      'reserved_milli': 0,
      'sellable_milli': 2500,
      'cost_price_paise': 1000,
      'selling_price_paise': 2000,
      'reorder_level_milli': 3000,
      'is_active': 1,
    },
    <String, Object?>{
      'item_id': 2,
      'branch_item_id': 12,
      'item_name': 'Bun',
      'item_code': 'BUN',
      'unit_code': 'PCS',
      'qty_milli': 0,
      'reserved_milli': 0,
      'sellable_milli': 0,
      'cost_price_paise': 2000,
      'selling_price_paise': 3000,
      'reorder_level_milli': 5000,
      'is_active': 1,
    },
    <String, Object?>{
      'item_id': 3,
      'branch_item_id': null,
      'item_name': 'Not stocked',
      'item_code': 'OTHER',
      'unit_code': 'PCS',
      'qty_milli': 0,
      'reserved_milli': 0,
      'sellable_milli': 0,
      'cost_price_paise': 5000,
      'selling_price_paise': 6000,
      'reorder_level_milli': 0,
      'is_active': 1,
    },
  ],
  units: const [],
  categories: const [],
  movements: const [],
);

Future<AppDatabase> _openEncryptedDb(
  Directory folder, {
  String fileName = 'kallah.db',
  int deviceId = 42,
  int userId = 101,
  String roleCode = 'owner',
  List<String>? enabledFeatures,
  Map<String, dynamic>? planLimits,
  bool seedWriteLease = false,
  int? leaseExpiresMs,
}) async {
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: path.join(folder.path, fileName),
    databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
    tenantUid: 'tenant-inv',
    branchUid: 'branch-inv',
    deviceId: deviceId,
    userId: userId,
  );
  await db.open();
  await db.upsertHostedBranch(
    hostedTenantUid: 'tenant-inv',
    hostedBranchUid: 'branch-inv',
    hostedBranchCode: 'BR-1',
    hostedBranchName: 'Main Store',
    hostedBusinessType: 'retail',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': deviceId,
        'label': 'Counter Device $deviceId',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': userId,
      },
    ],
    users: [
      {
        'user_id': userId,
        'display_name': 'Operator $userId',
        'role_code': roleCode,
        'status': 'active',
      },
    ],
  );
  final feats = enabledFeatures ?? InventoryFunctionKeys.all;
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'inventory', 'title': 'Inventory & Stock', 'enabled': true},
    ],
    features: [
      for (final key in InventoryFunctionKeys.all)
        {
          'module_key': 'inventory',
          'feature_key': key,
          'enabled': feats.contains(key),
        },
    ],
    assetModules: const [
      {
        'id': 'inventory',
        'title': 'Inventory & Stock',
        'group': 'YOUR SHOP',
        'icon': 'inventory',
        'order': 2,
      },
    ],
  );
  if (planLimits != null) {
    await db.applySystemPlan(
      plan: const {'code': 'gold', 'name': 'Gold', 'status': 'ACTIVE'},
      limits: planLimits,
    );
  }
  if (seedWriteLease) {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final expMs = leaseExpiresMs ?? (nowMs + 3600 * 1000);
    final claimsJson = jsonEncode({
      'v': 1,
      'purpose': 'business_write',
      'tenant_uid': 'tenant-inv',
      'branch_uid': 'branch-inv',
      'device_uid': '$deviceId',
      'installation_uid': 'inst-$deviceId',
      'actor_uid': '$userId',
      'policy_revision': 'rev-inv-1',
      'key_id': 'k1',
      'issued_ms': nowMs - 1000,
      'server_time_ms': nowMs,
      'expires_ms': expMs,
      'functions': feats,
    });
    final envelope =
        'write1.${base64UrlEncode(utf8.encode(claimsJson)).replaceAll('=', '')}.dummy';
    final raw = await db.open();
    final branchId =
        (await raw.query(
          'org_branches',
          columns: ['branch_id'],
          limit: 1,
        )).single['branch_id'] as int;
    await raw.insert('sys_policy_leases', {
      'branch_id': branchId,
      'record_uid': 'lease-$deviceId-$userId',
      'installation_uid': 'inst-$deviceId',
      'actor_uid': '$userId',
      'purpose': 'business_write',
      'issued_ms': nowMs - 1000,
      'expires_ms': expMs,
      'verified_server_ms': nowMs,
      'policy_revision': 'rev-inv-1',
      'key_id': 'k1',
      'signed_envelope': envelope,
      'modified_at_ms': nowMs,
    });
  }
  return db;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('Common regional names retain scoped offline commands and immutable print snapshots', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_names_');
    final db = await _openEncryptedDb(folder, seedWriteLease: true);
    try {
      final inventory = InventoryService(db);
      await inventory.saveUnit(unitCode: 'PCS', unitName: 'Pieces');
      final id = await inventory.saveProduct(itemCode: 'BUN', itemName: 'Bun', unitCode: 'PCS');
      await inventory.saveBranchPricing(itemId: id, sellingPricePaise: 1000);
      final raw = await db.open();
      final item = (await raw.query('mst_items', where: 'item_id=?', whereArgs: [id])).single;
      final uid = item['item_uid'] as String;
      final branch = (await raw.query('org_branches')).single['branch_id'] as int;
      final service = RegionalNameService(db);
      const tamil = 'பன்';
      RegionalName value(String text, {bool deleted=false}) => RegionalName(
        uid: service.recordUid(RegionalEntity.product, uid, RegionalLanguage.tamil), entity: RegionalEntity.product,
        entityUid: uid, name: 'Bun', regionalName: text, language: RegionalLanguage.tamil, deleted: deleted);
      await service.save(value(tamil));
      expect((await service.find(RegionalEntity.product, uid, 'Bun', RegionalLanguage.tamil))?.regionalName, tamil);
      final snapshot = await RegionalNameService.snapshot(raw, branch, 'tenant-inv', RegionalEntity.product, uid, 'Bun');
      expect(RegionalNameService.snapshotDisplay('Bun', snapshot, RegionalLanguage.tamil, NameDisplayMode.regional), tamil);
      await service.save(value('$tamil 2'));
      expect(RegionalNameService.snapshotDisplay('Bun', snapshot, RegionalLanguage.tamil, NameDisplayMode.regional), tamil);
      final commands = await raw.query('syn_replica_commands', where: 'aggregate_kind=?', whereArgs: [RegionalEntity.product.domain]);
      expect(commands, hasLength(2));
      expect(commands.every((c) => c['state'] == 'HELD'), isTrue);
      expect((await raw.query('syn_queue', where: 'table_name=?', whereArgs: ['mst_regional_names'])), isEmpty);
      expect(await service.find(RegionalEntity.product, uid, 'Changed Bun', RegionalLanguage.tamil), isNull);
      await service.save(value('$tamil 2', deleted: true));
      expect(await service.find(RegionalEntity.product, uid, 'Bun', RegionalLanguage.tamil), isNull);
      expect(RegionalNameService.snapshotDisplay('Bun', snapshot, RegionalLanguage.hindi, NameDisplayMode.regional), 'Bun');
      expect(RegionalNameService.snapshotDisplay('Bun', snapshot, RegionalLanguage.tamil, NameDisplayMode.bilingual), 'Bun\n$tamil');
      await expectLater(raw.delete('mst_regional_names'), throwsA(isA<DatabaseException>()));
      final invalid = RegionalName(uid: value(tamil).uid,entity: RegionalEntity.product,entityUid: uid,
        name: 'Old Bun',regionalName:tamil,language:RegionalLanguage.tamil);
      await expectLater(service.save(invalid),throwsStateError);
    } finally { await db.close(); await folder.delete(recursive: true); }
  });

  test('Regional suggestions cache by branch and language; offline/quota never replace names', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final folder=await Directory.systemTemp.createTemp('kallah_names_translate_');
    final db=await _openEncryptedDb(folder);
    var calls=0;
    final client=MockClient((request) async {
      calls++;
      expect(request.url.queryParameters['langpair'], startsWith('en|'));
      return http.Response(jsonEncode({'responseStatus':200,'responseData':{'translatedText':'Tamil Bun'}}),200);
    });
    final translator=RegionalTranslator(db,client:client);
    try {
      expect(await translator.suggest('Bun',RegionalLanguage.tamil),'Tamil Bun');
      expect(await translator.suggest('Bun',RegionalLanguage.tamil),'Tamil Bun');
      expect(calls,1);
      await translator.suggest('Bun',RegionalLanguage.hindi);
      expect(calls,2);
      final offline=RegionalTranslator(db,client:MockClient((_) async => throw const SocketException('offline')));
      expect(await offline.suggest('Uncached',RegionalLanguage.tamil),isNull);
      final quota=RegionalTranslator(db,client:MockClient((_) async => http.Response(jsonEncode({'responseStatus':200,'quotaFinished':true,'responseData':{'translatedText':'Bad'}}),200)));
      expect(await quota.suggest('Uncached',RegionalLanguage.tamil),isNull);
    } finally { client.close(); await db.close(); await folder.delete(recursive:true); }
  });

  test('canonical InventoryFunctionKeys covers all 37 unique keys', () {
    expect(InventoryFunctionKeys.all, hasLength(37));
    expect(InventoryFunctionKeys.all.toSet(), hasLength(37));
  });

  test('stock balance uses fixed milli units, precision checks and exact ratios', () {
    expect(InventoryService.parseMilli('2.500'), 2500);
    expect(InventoryService.parseMilli('10'), 10000);
    expect(InventoryService.parseMilli('0.001'), 1);
    expect(InventoryService.quantity(-500), '-0.5');
    expect(InventoryService.quantity(12345), '12.345');
    expect(() => InventoryService.parseMilli('-1'), throwsFormatException);
    expect(() => InventoryService.parseMilli('1.0005'), throwsFormatException);
    expect(() => InventoryService.parseMilli('abc'), throwsFormatException);

    expect(InventoryService.parsePaise('25.50'), 2550);
    expect(() => InventoryService.validateQtyForUnit(1500, 0), throwsFormatException);
    expect(() => InventoryService.validateQtyForUnit(2000, 0), returnsNormally);
    expect(
      InventoryService.convertQuantityMilli(
        qtyMilli: 2500,
        numerator: 12,
        denominator: 1,
      ),
      30000,
    );
  });

  test('branch stock and low alerts exclude unpriced tenant products', () {
    expect(_sample.stocked, hasLength(2));
    expect(_sample.lowStock, hasLength(2));
    expect(_sample.totalValuePaise, 2500);
  });

  test('SQLCipher control-first gating: device lock, expired lease, granular feature deny, and plan quota', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_inv_ctrl_');
    final db = await _openEncryptedDb(
      folder,
      enabledFeatures: InventoryFunctionKeys.all
          .where((k) => k != InventoryFunctionKeys.productsCostPrice)
          .toList(),
      planLimits: const {'products': 1},
      seedWriteLease: true,
    );
    try {
      final svc = InventoryService(db);
      final pcsId = await svc.saveUnit(
        unitCode: 'PCS',
        unitName: 'Pieces',
        decimalPrecision: 0,
      );
      expect(pcsId, greaterThan(0));

      final teaId = await svc.saveProduct(
        itemCode: 'TEA-1',
        itemName: 'Masala Tea',
        unitCode: 'PCS',
      );
      // Dynamic plan quota (products=1) blocks 2nd product!
      await expectLater(
        () => svc.saveProduct(
          itemCode: 'TEA-2',
          itemName: 'Ginger Tea',
          unitCode: 'PCS',
        ),
        throwsStateError,
      );

      // Granular canonical key check: cost_price denied while selling_price allowed!
      await expectLater(
        () => svc.saveBranchPricing(
          itemId: teaId,
          sellingPricePaise: 2500,
          costPricePaise: 1200,
        ),
        throwsStateError,
      );
      await svc.saveBranchPricing(
        itemId: teaId,
        sellingPricePaise: 2500,
        reorderLevelMilli: 5000,
      );

      // Device lock via System Sync (org_devices.status = 'disabled') MUST fail closed immediately!
      final raw = await db.open();
      await raw.update(
        'org_devices',
        {'status': 'disabled'},
        where: 'device_id=?',
        whereArgs: [42],
      );
      final lockedSnap = await svc.load();
      expect(lockedSnap.policy.deviceLocked, isTrue);
      expect(lockedSnap.products, isEmpty);
      await expectLater(
        () => svc.saveUnit(unitCode: 'KG', unitName: 'Kilogram'),
        throwsStateError,
      );

      // Unlock device -> works again; expire lease -> writes blocked offline!
      await raw.update(
        'org_devices',
        {'status': 'active'},
        where: 'device_id=?',
        whereArgs: [42],
      );
      final pastNow = DateTime.now().toUtc().millisecondsSinceEpoch;
      await raw.update('sys_policy_leases', {
        'issued_ms': pastNow - 60000,
        'verified_server_ms': pastNow - 50000,
        'expires_ms': pastNow - 5000,
      });
      final expiredSnap = await svc.load();
      expect(expiredSnap.policy.writeLeaseExpired, isTrue);
      await expectLater(
        () => svc.saveUnit(unitCode: 'KG', unitName: 'Kilogram'),
        throwsStateError,
      );
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test('Full 37-function offline workflow + Device A -> Device B v2 sync with zero v1 double-capture', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_inv_e2e_');
    final dbA = await _openEncryptedDb(
      folder,
      fileName: 'device_a.db',
      deviceId: 42,
      userId: 101,
      seedWriteLease: true,
    );
    final dbB = await _openEncryptedDb(
      folder,
      fileName: 'device_b.db',
      deviceId: 43,
      userId: 102,
      seedWriteLease: false,
    );
    try {
      final svcA = InventoryService(dbA);

      // 1. Units & Nested Categories (including cycle rejection)
      await svcA.saveUnit(
        unitCode: 'PCS',
        unitName: 'Pieces',
        decimalPrecision: 0,
      );
      await svcA.saveUnit(
        unitCode: 'BOX',
        unitName: 'Box',
        decimalPrecision: 0,
      );
      final bevId = await svcA.saveCategory(
        categoryCode: 'BEV',
        name: 'Beverages',
        sortOrder: 1,
      );
      final teaCatId = await svcA.saveCategory(
        categoryCode: 'TEA',
        name: 'Tea',
        parentCategoryId: bevId,
        sortOrder: 2,
      );
      await expectLater(
        () => svcA.saveCategory(
          categoryId: bevId,
          categoryCode: 'BEV',
          name: 'Beverages',
          parentCategoryId: teaCatId,
        ),
        throwsFormatException,
      );

      // 2. Product + Barcode + Branch Price + One-Time Opening Stock + Cost Layer
      final teaId = await svcA.saveProduct(
        itemCode: 'MASALA-TEA',
        itemName: 'Masala Tea',
        unitCode: 'PCS',
        categoryCode: 'TEA',
        barcode: '8901111222233',
      );
      await svcA.saveBranchPricing(
        itemId: teaId,
        sellingPricePaise: 2500,
        costPricePaise: 1200,
        reorderLevelMilli: 5000,
        openingQtyMilli: 10000,
      );
      // 2nd opening stock must fail!
      await expectLater(
        () => svcA.saveBranchPricing(
          itemId: teaId,
          sellingPricePaise: 2500,
          openingQtyMilli: 2000,
        ),
        throwsStateError,
      );

      // 3. Unit conversion (1 BOX = 12 PCS)
      final snap1 = await svcA.load();
      final pcsUid =
          snap1.units.firstWhere((u) => u['unit_code'] == 'PCS')['unit_uid']
              as String;
      final boxUid =
          snap1.units.firstWhere((u) => u['unit_code'] == 'BOX')['unit_uid']
              as String;
      await svcA.saveUnitConversion(
        itemId: teaId,
        fromUnitUid: boxUid,
        toUnitUid: pcsUid,
        numerator: 12,
        denominator: 1,
      );

      // 4. Stock Reservation + Sale & Transfer Availability
      final resUid = await svcA.createReservation(
        itemId: teaId,
        sourceLineUid: 'ORD-LINE-1',
        bucket: 'ORDER_HOLD',
        qtyMilli: 4000,
      );
      final saleBlocked = await svcA.checkSaleAvailability(
        itemId: teaId,
        requestedQtyMilli: 7000,
      );
      expect(saleBlocked.allowed, isFalse);
      expect(saleBlocked.sellableMilli, 6000);
      final transferOk = await svcA.checkAvailableToTransfer(
        itemId: teaId,
        requestedQtyMilli: 6000,
      );
      expect(transferOk.allowed, isTrue);

      // 5. Stale-count concurrency check + Staged ops_work_items approval
      await expectLater(
        () => svcA.countAndAdjust(
          itemId: teaId,
          countedMilli: 8000,
          expectedBalanceMilli: 9000,
          reason: 'Stale recount check',
        ),
        throwsStateError,
      );
      final wiUid = await svcA.stageAdjustmentForReview(
        itemId: teaId,
        expectedBalanceMilli: 10000,
        countedMilli: 9000,
        reason: 'One pack damaged',
      );
      final postedDelta = await svcA.decideAdjustmentWorkItem(
        workItemUid: wiUid,
        approve: true,
        decisionReason: 'Verified damaged pack',
      );
      expect(postedDelta, -1000); // On-hand now 9.000

      // 6. Idempotent Ledger Postings (Purchase, Sale, Returns, Transfers) + Source Drill-Down
      final mv1 = await svcA.recordPurchaseReceipt(
        itemId: teaId,
        qtyMilli: 3000,
        unitCostPaise: 1200,
        movementUid: 'mv-idemp-po-1',
      );
      final mv1Replay = await svcA.recordPurchaseReceipt(
        itemId: teaId,
        qtyMilli: 3000,
        unitCostPaise: 1200,
        movementUid: 'mv-idemp-po-1',
      );
      expect(mv1Replay, mv1); // Idempotent! (On-hand now 12.000)

      await svcA.recordSalePost(itemId: teaId, qtyMilli: 2000); // 10.000
      await svcA.recordSaleReturn(itemId: teaId, qtyMilli: 1000); // 11.000
      await svcA.recordPurchaseReturn(itemId: teaId, qtyMilli: 1000); // 10.000
      await svcA.recordTransferOut(
        itemId: teaId,
        qtyMilli: 2000,
        targetBranchRef: 'BR-2',
      ); // 8.000
      await svcA.recordTransferIn(
        itemId: teaId,
        qtyMilli: 1000,
        sourceBranchRef: 'BR-2',
        unitCostPaise: 1200,
      ); // 9.000

      final srcDetail = await svcA.loadMovementSourceDocument(mv1);
      expect(srcDetail.costEntries, isNotEmpty);
      expect(srcDetail.auditEvents, isNotEmpty);

      final page = await svcA.loadLedgerPage(limit: 4, offset: 0);
      expect(page.rows, hasLength(4));
      expect(page.hasMore, isTrue);

      // 7. Reorder handoff with supplier catalog + open PO step
      final rawA = await dbA.open();
      final branchIdA =
          (await rawA.query('org_branches', columns: ['branch_id'], limit: 1))
              .single['branch_id'] as int;
      final itemUidA =
          (await rawA.query(
                'mst_items',
                columns: ['item_uid'],
                where: 'item_id=?',
                whereArgs: [teaId],
              )).single['item_uid'] as String;
      await rawA.insert('mst_parties', {
        'party_uid': 'sup-1',
        'tenant_uid': 'tenant-inv',
        'branch_id': branchIdA,
        'party_type': 'SUPPLIER',
        'party_name': 'Nilgiri Tea Traders',
      });
      await rawA.insert('sup_catalog_lines', {
        'branch_id': branchIdA,
        'record_uid': 'scl-1',
        'party_uid': 'sup-1',
        'item_uid': itemUidA,
        'offer_ref': 'NT-01',
        'pack_milli': 1000,
        'min_milli': 5000,
        'unit_price_paise': 1150,
        'lead_days': 2,
        'valid_from_ms': 1700000000000,
        'state': 'ACTIVE',
        'record_version': 1,
        'modified_at_ms': 1700000000000,
      });
      final handoff = await svcA.buildReplenishmentHandoff(teaId);
      expect(handoff.supplierOffers, hasLength(1));
      expect(handoff.supplierOffers.single['supplier_name'], 'Nilgiri Tea Traders');

      // 8. Verify Device A captured ONLY v2 syn_replica_commands (ZERO v1 syn_queue double-capture on any Inventory table!)
      final v2Commands = await rawA.query(
        'syn_replica_commands',
        orderBy: 'local_seq ASC',
      );
      final v1PushRows = await rawA.query(
        'syn_queue',
        where: "direction='PUSH' AND table_name!='mst_parties'",
      );
      expect(v1PushRows, isEmpty);
      final kindsOnA = v2Commands.map((r) => r['aggregate_kind']).toSet();
      expect(
        kindsOnA,
        containsAll([
          'inv_unit',
          'inv_category',
          'inv_product',
          'inv_branch_item',
          'inv_stock_movement',
          'inv_unit_conversion',
          'inv_stock_reservation',
          'inv_stock_cost',
          'work_items',
        ]),
      );

      // 9. Replay Device A's v2 commands into fresh Device B via InventoryDomainAdapter!
      await dbB.transaction((txnB) async {
        final branchIdB =
            (await txnB.query('org_branches', columns: ['branch_id'], limit: 1))
                .single['branch_id'] as int;
        for (final cmd in v2Commands) {
          final kind = cmd['aggregate_kind'] as String;
          final aggUid = cmd['aggregate_uid'] as String;
          final body = Map<String, Object?>.from(
            jsonDecode(cmd['command_body'] as String) as Map,
          );
          final fields = Map<String, Object?>.from(
            (body['fields'] as Map?) ?? const {},
          );
          if (kind == 'work_items') {
            if (body['action'] == 'create') {
              await WorkItemsDomainAdapter.applyAggregate(
                txnB,
                branch: branchIdB,
                recordUid: aggUid,
                aggregate: fields,
              );
            }
          } else {
            await InventoryDomainAdapter.applyAggregate(
              txnB,
              kind: kind,
              branch: branchIdB,
              tenantUid: 'tenant-inv',
              aggregateUid: aggUid,
              aggregate: fields,
            );
          }
        }
      });

      final snapB = await InventoryService(dbB).load();
      expect(snapB.units, hasLength(2));
      expect(snapB.categories, hasLength(2));
      expect(snapB.products, hasLength(1));
      expect(snapB.products.single['item_code'], 'MASALA-TEA');
      expect(InventoryService.number(snapB.products.single['qty_milli']), 9000);
      expect(
        InventoryService.number(snapB.products.single['reserved_milli']),
        4000,
      );
      expect(
        InventoryService.number(snapB.products.single['sellable_milli']),
        5000,
      );
      expect(snapB.unitConversions, hasLength(1));
      expect(snapB.reservations.single['record_uid'], resUid);
    } finally {
      await dbA.close();
      await dbB.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets('overview displays current stock KPIs and respects permission filtering', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: InventoryOverviewPage(snapshot: _sample))),
    );
    expect(find.text('Inventory overview'), findsOneWidget);
    expect(find.text('Stock Value'), findsOneWidget);
    expect(find.text('₹25.00'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // When overviewPermissionFilteredCards is revoked, KPI cards are hidden.
    final restrictedPolicy = InventoryPolicySnapshot(
      branchId: 1,
      branchUid: 'branch-inv',
      branchName: 'Main Store',
      branchCode: 'BR-1',
      tenantUid: 'tenant-inv',
      deviceLocked: false,
      moduleEnabled: true,
      actorRole: 'OWNER',
      actorUserId: 101,
      actorDisplayName: 'Owner',
      hasCanonicalThreePartKeys: true,
      featureFlags: {
        for (final k in InventoryFunctionKeys.all)
          k: k != InventoryFunctionKeys.overviewPermissionFilteredCards,
      },
      planName: 'Gold',
      planLimits: const {},
      stockPolicy: const InventoryStockPolicy(),
      hasWriteLease: false,
      writeLeaseExpired: false,
      writeLeasePolicyRevision: null,
      writeLeaseInstallationUid: null,
      leaseFunctions: const {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InventoryOverviewPage(
            snapshot: InventorySnapshot(
              products: _sample.products,
              units: const [],
              categories: const [],
              movements: const [],
              policy: restrictedPolicy,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Stock Value'), findsNothing);
    expect(find.text('No overview KPI cards are granted for your role.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('alerts suggest a top-up without recording a purchase', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InventoryReorderAlertsPage(snapshot: _sample)),
      ),
    );
    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('Tea'), findsOneWidget);
    expect(find.text('Bun'), findsOneWidget);
    expect(find.text('Not stocked'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('auto-generates sequential CAT/PRD/UNT codes, sort_order, and blocks silent overwrite', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_inv_auto_');
    final db = await _openEncryptedDb(folder, fileName: 'auto.db');
    try {
      final svc = InventoryService(db);
      await svc.saveUnit(unitName: 'Pieces', decimalPrecision: 0);
      await svc.saveUnit(unitName: 'Kilogram', unitCode: 'KG', decimalPrecision: 3);
      await expectLater(
        () => svc.saveUnit(unitName: 'Duplicate KG', unitCode: 'KG'),
        throwsStateError,
      );

      final c1 = await svc.saveCategory(name: 'Bakery');
      final c2 = await svc.saveCategory(name: 'Beverages');
      expect(c1, isNot(c2));
      await expectLater(
        () => svc.saveCategory(categoryCode: 'CAT001', name: 'Overwrite Attempt'),
        throwsStateError,
      );

      final p1 = await svc.saveProduct(itemName: 'Sweet Bread', unitCode: 'UNT001', categoryCode: 'CAT001');
      final p2 = await svc.saveProduct(itemName: 'Milk Cake', unitCode: 'KG', categoryCode: 'CAT002');
      expect(p1, isNot(p2));
      await expectLater(
        () => svc.saveProduct(itemCode: 'PRD001', itemName: 'Dup Product', unitCode: 'KG'),
        throwsStateError,
      );

      final snap = await svc.load();
      expect(snap.units.map((u) => u['unit_code']), containsAll(['UNT001', 'KG']));
      expect(snap.categories.map((c) => c['category_code']), ['CAT001', 'CAT002']);
      expect(snap.categories.map((c) => c['sort_order']), [1, 2]);
      expect(snap.products.map((p) => p['item_code']), containsAll(['PRD001', 'PRD002']));
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets(
    'product detail print category row handles narrow mobile width without overflow and Cancel closes dialog without disposed controller error',
    (tester) async {
      late Directory folder;
      late AppDatabase db;
      late InventoryService svc;
      late InventorySnapshot snap;
      late Map<String, Object?> product;

      await tester.runAsync(() async {
        folder = await Directory.systemTemp.createTemp('kallah_inv_ui_');
        db = await _openEncryptedDb(folder, seedWriteLease: true);
        svc = InventoryService(db);
        await svc.saveUnit(unitCode: 'PCS', unitName: 'Pieces');
        final itemId = await svc.saveProduct(
          itemCode: 'BADAM',
          itemName: 'BADAM MILK',
          unitCode: 'PCS',
        );
        await svc.saveBranchPricing(itemId: itemId, sellingPricePaise: 3000);
        snap = await svc.load();
        product = snap.products.firstWhere((p) => p['item_id'] == itemId);
      });

      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.runAsync(() async {
          await db.close();
          await folder.delete(recursive: true);
        });
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(340, 800);

      await tester.pumpWidget(
        MaterialApp(
          home: InventoryProductDetailPage(
            snapshot: snap,
            service: svc,
            product: product,
            initialEditMode: true,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final toggleFinder = find.byKey(const ValueKey('toggle-auto-print-slip'));
      await tester.scrollUntilVisible(
        toggleFinder,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('product-print-category-dropdown')),
        findsOneWidget,
      );

      final addBtn = find.byKey(const ValueKey('add-print-category-btn'));
      await tester.scrollUntilVisible(
        addBtn,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(addBtn);
      await tester.pumpAndSettle();
      expect(find.text('New Print Category'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Juice Counter',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
