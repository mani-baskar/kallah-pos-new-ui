import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:app_kallah_pos/core/common/print/bill_printer_config.dart';
import 'package:app_kallah_pos/core/common/print/printer_models.dart';
import 'package:app_kallah_pos/core/common/print/print_engine.dart';
import 'package:app_kallah_pos/core/common/image_process/image_process_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
// SharedPreferences' in-memory test backend; no additional runtime dependency.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// SharedPreferences' in-memory test backend; no additional runtime dependency.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:app_kallah_pos/core/common/print/print_test_view.dart';
import 'package:app_kallah_pos/features/administration/printer_setup_page.dart';
import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:app_kallah_pos/core/common/app_data_provider.dart';
import 'package:app_kallah_pos/core/common/controlling/controlling_engine.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/administration/data_import_service.dart';
import 'package:app_kallah_pos/features/administration/data_export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart';
import 'package:cryptography/cryptography.dart' show Ed25519;
import 'package:app_kallah_pos/core/common/sync/sync_policy.dart';
import 'package:app_kallah_pos/core/common/sync/infrastructure/infrastructure_engine.dart';
import 'package:app_kallah_pos/core/common/sync/business_transaction/business_transaction_engine.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _ReceiptPrintingPlatform extends PrintingPlatform {
  @override
  Future<PrintingInfo> info() async => PrintingInfo.unavailable;
  @override
  Future<List<Printer>> listPrinters() async => [];
  @override
  Stream<PdfRaster> raster(
    Uint8List document,
    List<int>? pages,
    double dpi,
  ) async* {
    yield PdfRaster(1, 1, Uint8List.fromList([255, 255, 255, 255]));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<({AppDatabase db, Database raw, Directory tempDir})> _seedAdminFixture({
  List<String>? disabledKeys,
  int actorUserId = 1,
  int deviceId = 91,
  int designatedOwnerDeviceId = 91,
  bool fileBacked = false,
  bool seedImportDevicePolicy = true,
}) async {
  sqfliteFfiInit();
  final tempDir = await Directory.systemTemp.createTemp('kallah_admin_test_');
  addTearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });
  final dbPath = fileBacked
      ? p.join(tempDir.path, 'admin_test.db')
      : inMemoryDatabasePath;
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: dbPath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: deviceId,
    userId: actorUserId,
  );
  addTearDown(db.close);

  await db.upsertHostedBranch(
    hostedTenantUid: 'T1',
    hostedBranchUid: 'B1',
    hostedBranchCode: 'B34',
    hostedBranchName: 'Lingam Nagar',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 91,
        'label': 'Owner Emulator',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': 1,
      },
      {
        'device_id': 92,
        'label': 'Counter Billing Tablet',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': 2,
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
        'display_name': 'Suresh Cashier',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'administration', 'title': 'Administration', 'enabled': true},
      {'module_key': 'sales', 'title': 'Sales', 'enabled': true},
    ],
    features: [
      for (final f in AdminFunctionKeys.all)
        {
          'module_key': 'administration',
          'feature_key': f,
          'enabled': !disabled.contains(f),
          'reason_code': disabled.contains(f)
              ? 'ROLE_DENIED'
              : 'OWNER_WITHIN_PLAN_BRANCH',
        },
    ],
    assetModules: const [],
  );

  final raw = await db.open();
  Future<void> putSyncedSetting(String key, Map<String, Object?> value) async {
    await raw.insert(
      'app_settings',
      {
        'setting_uid': 'seed:BRANCH:B1:$key',
        'scope_type': 'BRANCH',
        'scope_uid': 'B1',
        'setting_key': key,
        'value_json': jsonEncode(value),
        'sync_status': 'SYNCED',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  await putSyncedSetting('plan.current', {
    'code': 'diamond',
    'name': 'Diamond',
    'status': 'ACTIVE',
    'expires_at': '2027-12-31T00:00:00Z',
  });
  await putSyncedSetting(DataImportService.planPolicy, {
    'devices': 12,
    'products': 500,
    'customers': 500,
    'suppliers': 200,
    'employees': 50,
    'staff': 50,
    'categories': 100,
  });
  if (seedImportDevicePolicy)
    await putSyncedSetting(DataImportService.devicePolicy, {
      'device_users': {'91': 1, '92': 2},
    });
  await putSyncedSetting('security.owner_device_id', {
    'device_id': designatedOwnerDeviceId,
    'mode': 'single',
  });

  return (db: db, raw: raw, tempDir: tempDir);
}

Future<DataImportService> _onboardingImporter(AppDatabase db) async {
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'administration', 'enabled': true},
      {'module_key': 'inventory', 'enabled': true},
    ],
    features: [
      for (final key in AdminFunctionKeys.all)
        {'module_key': 'administration', 'feature_key': key, 'enabled': true},
      for (final key in InventoryFunctionKeys.all)
        {'module_key': 'inventory', 'feature_key': key, 'enabled': true},
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  await db.applySystemPlan(
    plan: const {'code': 'diamond', 'name': 'Diamond', 'status': 'ACTIVE'},
    limits: {
      'units': 100,
      'categories': 100,
      'products': 500,
      'customers': 500,
    },
  );
  final signer = Ed25519();
  final pair = await signer.newKeyPairFromSeed(
    List.generate(32, (i) => i + 11),
  );
  final public = (await pair.extractPublicKey()).bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  final now = DateTime.now().millisecondsSinceEpoch - 1000;
  final claims = {
    'v': 1,
    'purpose': 'business_write',
    'tenant_uid': 'T1',
    'branch_uid': 'B1',
    'device_uid': '91',
    'installation_uid': 'import-test',
    'actor_uid': '1',
    'policy_revision': 'import-policy-1',
    'key_id': 'import-test-key',
    'issued_ms': now,
    'server_time_ms': now,
    'expires_ms': now + 3600000,
    'functions': [...AdminFunctionKeys.all, ...InventoryFunctionKeys.all],
  };
  final payload = utf8.encode(jsonEncode(claims));
  final signature = await signer.sign(payload, keyPair: pair);
  final envelope =
      'write1.${base64UrlEncode(payload)}.${base64UrlEncode(signature.bytes)}';
  final authority = WriteLeaseAuthority.pinned(
    installation: 'import-test',
    verifier: SignedEnvelopeVerifier(publicKeyHex: public),
  );
  final lease = await authority.validate(envelope, 'T1', 'B1', '91');
  final branch = (await raw.query('org_branches')).single['branch_id'] as int;
  await db.transaction((txn) => authority.cache(txn, branch, envelope, lease));
  final transport = BackendTransport();
  addTearDown(transport.close);
  final engine = BusinessTransactionEngine(
    db,
    () async => throw StateError('Network is not used by import'),
    replica: HttpBusinessReplica.customerPilot(
      transport: transport,
      installation: 'import-test',
    ),
    writeLeases: authority,
  );
  // A live controller owns native async resources. Keep the fixture equally
  // unsendable so background parsing cannot accidentally capture the service.
  final runtimePort = ReceivePort();
  addTearDown(runtimePort.close);
  return DataImportService(
    db,
    commandWriter: (txn, command) {
      runtimePort.sendPort.send(command.operation);
      return engine.commitInTransaction(txn, command);
    },
  );
}

Uint8List _onboardingBytes() {
  final book = Excel.decodeBytes(
    File('.ai/KALLAH_Customer_Onboarding_v3.xlsx').readAsBytesSync(),
  );
  final masters = book['03_CATEGORIES_UNITS'];
  // Replace the template's first rows with one real unit/category, retaining DEMO elsewhere.
  masters.updateCell(CellIndex.indexByString('A2'), TextCellValue('UPSERT'));
  masters.updateCell(CellIndex.indexByString('B2'), TextCellValue('UNIT'));
  masters.updateCell(
    CellIndex.indexByString('C2'),
    TextCellValue('Test Piece'),
  );
  masters.updateCell(CellIndex.indexByString('D2'), TextCellValue(''));
  masters.updateCell(CellIndex.indexByString('E2'), TextCellValue('TPCS'));
  masters.updateCell(CellIndex.indexByString('F2'), TextCellValue('0'));
  masters.updateCell(CellIndex.indexByString('A3'), TextCellValue('UPSERT'));
  masters.updateCell(CellIndex.indexByString('B3'), TextCellValue('CATEGORY'));
  masters.updateCell(
    CellIndex.indexByString('C3'),
    TextCellValue('Test Cakes'),
  );
  masters.updateCell(CellIndex.indexByString('D3'), TextCellValue(''));
  masters.updateCell(CellIndex.indexByString('E3'), TextCellValue(''));
  masters.updateCell(CellIndex.indexByString('F3'), TextCellValue(''));
  final sheet = book['04_PRODUCTS_PRICING'];
  final row = [
    'UPSERT',
    'Main Branch',
    'Birthday Cake 225',
    'PRODUCT',
    'Test Cakes',
    'Test Piece',
    'cake-225',
    '',
    '',
    '',
    '',
    '',
    '225',
    '',
    '',
    '',
    '',
    '',
    'ACTIVE',
    '',
    '',
  ];
  for (var i = 0; i < row.length; i++) {
    sheet.updateCell(
      CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 1),
      TextCellValue(row[i]),
    );
  }
  return Uint8List.fromList(book.save()!);
}

void main() {
  setUpAll(() async {
    // Native font loading must finish outside a widget test's fake clock.
    // These shared renderer caches are also used by the later file-sync tests.
    await Future.wait([
      for (final font in ReceiptFont.values)
        PrintEngine.bundledReceiptFontFamily(font),
    ]);
  });

  testWidgets(
    'Receipt picker selects a design, saves branch branding and returns from printer console',
    (tester) async {
      Future<void> settleReceipt() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
      }

      SharedPreferences.setMockInitialValues({});
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = _ReceiptPrintingPlatform();
      addTearDown(() => PrintingPlatform.instance = previous);
      final fx = await tester.runAsync(
        () => _seedAdminFixture(fileBacked: true),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PrinterSetupPage(database: fx!.db)),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await settleReceipt();
      expect(find.text('Branch receipt design'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('receipt-english-font')));
      await settleReceipt();
      await tester.tap(find.text('Montserrat').last);
      await settleReceipt();
      final regional = find.byKey(const ValueKey('receipt-regional-font'));
      await tester.tap(regional);
      await settleReceipt();
      await tester.tap(find.text('Noto Serif Tamil').last);
      await settleReceipt();
      await tester.tap(regional);
      await settleReceipt();
      await tester.tap(find.text('Add custom font...').last);
      await settleReceipt();
      expect(find.text('Custom regional font'), findsOneWidget);
      expect(find.text('Download fonts'), findsOneWidget);
      expect(find.text('Set downloaded font'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settleReceipt();
      expect(find.text('Classic Clean'), findsOneWidget);
      expect(find.text('Minimal Ribbon'), findsOneWidget);
      await tester.ensureVisible(find.text('Minimal Ribbon'));
      await tester.pump();
      await tester.tap(find.text('Minimal Ribbon'));
      await tester.pump();
      expect(find.text('Customize Minimal Ribbon'), findsOneWidget);
      final name = find.widgetWithText(TextField, 'Business name on print');
      await tester.ensureVisible(name);
      await tester.pump();
      await tester.enterText(name, 'Picker Bakery');
      final save = find.text('Save for this Branch');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.tap(save);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await settleReceipt();
      final brand = await tester.runAsync(
        () => BillPrinterConfig.resolveReceiptBranding(fx.db),
      );
      expect(brand!.design, ReceiptDesign.minimalRibbon);
      expect(brand.businessName, 'Picker Bakery');
      expect(brand.englishFont, ReceiptFont.montserrat);
      expect(brand.regionalFont, ReceiptFont.notoSerifTamil);
      expect(brand.customFontUid, isNull, reason: 'Cancelled import changes no font reference');
      final connection = find.text('Printer Connection & Test');
      await tester.scrollUntilVisible(
        connection,
        -500,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 20,
      );
      await tester.pump();
      await tester.tap(connection);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await settleReceipt();
      expect(find.byType(PrintTestView), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settleReceipt();
      expect(find.text('Branch receipt design'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('Offline receipt setting and command commit atomically and survive a closed session', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final fx = await _seedAdminFixture(fileBacked: true);
    await _onboardingImporter(
      fx.db,
    ); // Existing signed branch write-lease fixture.
    final key = await Ed25519().newKeyPairFromSeed(
      List.generate(32, (i) => i + 11),
    );
    final public = (await key.extractPublicKey()).bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final authority = WriteLeaseAuthority.pinned(
      installation: 'import-test',
      verifier: SignedEnvelopeVerifier(publicKeyHex: public),
    );
    final client = MockClient((_) async => http.Response('{}', 503));
    final transport = BackendTransport(client: client);
    final session = ActivationSession(
      username: 'fixture',
      licenseKey: 'fixture',
      deviceKey: 'fixture',
      databaseKey: 'fixture',
      tenantUid: 'T1',
      branchUid: 'B1',
      deviceUid: '91',
      userId: 1,
      roleCode: 'owner',
      accessToken: 'fixture',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final controller = ControllingEngine(
      database: fx.db,
      initialSession: session,
      sessionProvider: () async => session,
      provider: AppDataProvider()..bindDatabase(fx.db),
      onState: (_, _) {},
      onCatalogChanged: () async {},
      onSessionRejected: () => fail('No reactivation'),
      replica: HttpBusinessReplica.customerPilot(
        transport: transport,
        installation: 'import-test',
      ),
      writeLeases: authority,
      client: client,
      syncMedia: () async {},
    );
    addTearDown(() async {
      await controller.dispose();
      transport.close();
      client.close();
    });
    controller.resume();
    final admin = AdministrationService(fx.db, controller: controller);
    const brand = ReceiptBranding(
      design: ReceiptDesign.minimalRibbon,
      businessName: 'Offline Bakery',
    );
    await admin.saveReceiptBranding(brand);
    final commands = await fx.raw.query(
      'syn_replica_commands',
      where: 'aggregate_kind=?',
      whereArgs: ['branch_settings'],
    );
    expect(commands, hasLength(1));
    expect(commands.single['state'], 'PENDING');
    final body = jsonDecode(commands.single['command_body'] as String) as Map;
    expect(body['setting_code'], BillPrinterConfig.receiptTemplateKey);
    expect(
      (body['value'] as Map)['branding'],
      brand.toTemplatePatch()['branding'],
    );
    final setting = (await fx.raw.query(
      'app_settings',
      where: 'setting_key=?',
      whereArgs: [BillPrinterConfig.receiptTemplateKey],
    )).single;
    expect(setting['sync_status'], 'NOT_SYNCED');
    expect(
      await fx.raw.query(
        'syn_queue',
        where:
            "direction='PUSH' AND table_name='app_settings' AND record_uid=?",
        whereArgs: [setting['setting_uid']],
      ),
      isEmpty,
    );
    controller.pause();
    await expectLater(
      admin.saveReceiptBranding(
        const ReceiptBranding(
          design: ReceiptDesign.chefFrame,
          businessName: 'Unsaved Bakery',
        ),
      ),
      throwsStateError,
    );
    expect(
      (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.businessName,
      'Offline Bakery',
    );
    expect(
      await fx.raw.query(
        'syn_replica_commands',
        where: 'aggregate_kind=?',
        whereArgs: ['branch_settings'],
      ),
      hasLength(1),
    );
  });

  test('Receipt design round trips between branch replicas and preserves older settings', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final a = await _seedAdminFixture(fileBacked: true);
    final b = await _seedAdminFixture(fileBacked: true);
    final adminA = AdministrationService(a.db);
    final adminB = AdministrationService(b.db);
    const first = ReceiptBranding(
      design: ReceiptDesign.cafeCurve,
      businessName: 'KPS Bakery',
      subtitle: 'Fresh every day',
      footer: 'Thank You!',
      englishFont: ReceiptFont.lato,
      regionalFont: ReceiptFont.notoSerifTamil,
    );
    await adminA.saveReceiptBranding(first);
    final value = await BillPrinterConfig.readReceiptTemplate(a.db);
    await b.db.transaction(
      (txn) => BranchSettingsDomainAdapter.applyAggregate(
        txn,
        branchUid: 'B1',
        deviceUid: '92',
        aggregate: {
          'setting_code': BillPrinterConfig.receiptTemplateKey,
          'value': value,
        },
      ),
    );
    expect(
      (await BillPrinterConfig.resolveReceiptBranding(b.db))!.design,
      first.design,
    );
    expect(
      (await BillPrinterConfig.resolveBusinessHeader(b.db)).businessName,
      'KPS Bakery',
    );
    expect((await BillPrinterConfig.resolveBusinessHeader(b.db)).currencySymbol, '\u20b9');
    expect((await BillPrinterConfig.resolveReceiptBranding(b.db))!.englishFont, ReceiptFont.lato);
    expect((await BillPrinterConfig.resolveReceiptBranding(b.db))!.regionalFont, ReceiptFont.notoSerifTamil);
    final snapshot = await adminB.loadBusinessSettingsSnapshot();
    await adminB.saveBusinessSettings(
      (snapshot['settings'] as AdminBusinessSettings).copyWith(
        receiptFooterNote: 'Come again!',
      ),
      functionKey: AdminFunctionKeys.businessSettingsReceiptTemplate,
    );
    final back = await BillPrinterConfig.readReceiptTemplate(b.db);
    expect(back['branding'], value['branding']);
    await a.db.transaction(
      (txn) => BranchSettingsDomainAdapter.applyAggregate(
        txn,
        branchUid: 'B1',
        deviceUid: '91',
        aggregate: {
          'setting_code': BillPrinterConfig.receiptTemplateKey,
          'value': back,
        },
      ),
    );
    expect(
      (await BillPrinterConfig.resolveReceiptBranding(a.db))!.footer,
      'Come again!',
    );
    // Another branch's setting must never override the active branch.
    await a.raw.insert('app_settings', {
      'setting_uid': 'other-receipt',
      'scope_type': 'BRANCH',
      'scope_uid': 'B2',
      'setting_key': BillPrinterConfig.receiptTemplateKey,
      'value_json': jsonEncode(
        const ReceiptBranding(
          design: ReceiptDesign.chefFrame,
          businessName: 'Other Branch',
        ).toTemplatePatch(),
      ),
    });
    expect(
      (await BillPrinterConfig.resolveBusinessHeader(a.db)).businessName,
      'KPS Bakery',
    );
    expect(await adminB.loadPrinterProfiles(), isEmpty);
  });

  test(
    'Receipt keeps complete cached design until replacement logo is available',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final fx = await _seedAdminFixture();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => fx.tempDir.path,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            ),
      );
      final admin = AdministrationService(fx.db);
      await admin.saveReceiptBranding(
        const ReceiptBranding(
          design: ReceiptDesign.classicClean,
          businessName: 'Previous Bakery',
          footer: 'Previous footer',
        ),
      );
      expect(
        (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.businessName,
        'Previous Bakery',
      );
      await admin.saveReceiptBranding(
        ReceiptBranding(
          design: ReceiptDesign.chefFrame,
          businessName: 'New Bakery',
          footer: 'New footer',
          logoUid: '${BillPrinterConfig.receiptLogoPrefix(fx.db)}pending',
          logoSha256: 'a' * 64,
        ),
      );
      final held = await BillPrinterConfig.resolveReceiptBranding(fx.db);
      expect(held!.businessName, 'Previous Bakery');
      expect(held.footer, 'Previous footer');
      await expectLater(
        admin.saveReceiptBranding(
          ReceiptBranding(
            design: ReceiptDesign.chefFrame,
            businessName: 'Wrong branch',
            logoUid: 'receipt-another-branch',
            logoSha256: 'a' * 64,
          ),
        ),
        throwsFormatException,
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
          .drawCircle(const Offset(8, 8), 7, Paint()..color = Colors.black);
      final picture = recorder.endRecording();
      final image = await picture.toImage(16, 16);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      image.dispose();
      picture.dispose();
      final uid = '${BillPrinterConfig.receiptLogoPrefix(fx.db)}pending';
      await ImageProcessEngine.instance.processBytes(
        entityKind: 'branch',
        entityUid: uid,
        bytes: bytes,
        extension: 'png',
        markPendingUpload: false,
      );
      // A downloaded file with the wrong hash cannot replace the last complete design.
      expect(
        (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.businessName,
        'Previous Bakery',
      );
      await admin.saveReceiptBranding(
        ReceiptBranding(
          design: ReceiptDesign.chefFrame,
          businessName: 'New Bakery',
          footer: 'New footer',
          logoUid: uid,
          logoSha256: KallahCrypto.sha256Hex(bytes),
        ),
      );
      final complete = await BillPrinterConfig.resolveReceiptBranding(fx.db);
      expect(complete!.businessName, 'New Bakery');
      expect(complete.logoBytes, isNotEmpty);
      await admin.saveReceiptBranding(
        const ReceiptBranding(
          design: ReceiptDesign.chefFrame,
          businessName: 'New Bakery',
          footer: 'New footer',
        ),
      );
      expect(
        (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.businessName,
        'New Bakery',
      );
    },
  );

  test('Custom receipt fonts preserve pending designs and reject wrong hashes, branches and permissions', () async {
    SharedPreferences.setMockInitialValues({});
    final fx = await _seedAdminFixture();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => fx.tempDir.path,
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          ),
    );
    final admin = AdministrationService(fx.db);
    const previous = ReceiptBranding(
      design: ReceiptDesign.classicClean,
      businessName: 'Previous Font',
    );
    await admin.saveReceiptBranding(previous);
    await BillPrinterConfig.resolveReceiptBranding(fx.db);
    final bytes = await PrintEngine.bundledReceiptFont(
      ReceiptFont.notoSansTamil,
    );
    final other = await PrintEngine.bundledReceiptFont(
      ReceiptFont.notoSerifTamil,
    );
    final uid = '${BillPrinterConfig.receiptFontPrefix(fx.db)}pending-font';
    final pending = ReceiptBranding(
      design: ReceiptDesign.cafeCurve,
      businessName: 'Next Font',
      englishFont: ReceiptFont.openSans,
      regionalFont: ReceiptFont.notoSansTamil,
      customFontUid: uid,
      customFontSha256: KallahCrypto.sha256Hex(bytes),
      customFontName: 'My Tamil',
    );
    await admin.saveReceiptBranding(pending);
    expect(
      (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.businessName,
      'Previous Font',
    );
    await ImageProcessEngine.instance.processBytes(
      entityKind: 'receipt_font',
      entityUid: uid,
      bytes: other,
      extension: 'ttf',
      markPendingUpload: false,
    );
    expect(
      (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.businessName,
      'Previous Font',
    );
    await ImageProcessEngine.instance.processBytes(
      entityKind: 'receipt_font',
      entityUid: uid,
      bytes: bytes,
      extension: 'ttf',
      markPendingUpload: false,
    );
    final resolved = await BillPrinterConfig.resolveReceiptBranding(fx.db);
    expect(resolved!.businessName, 'Next Font');
    expect(resolved.customFontBytes, bytes);
    final imported = await admin.importReceiptFont(
      resolved,
      other,
      'Downloaded Tamil.ttf',
    );
    expect(
      imported.customFontUid,
      startsWith(BillPrinterConfig.receiptFontPrefix(fx.db)),
    );
    expect(imported.customFontSha256, KallahCrypto.sha256Hex(other));
    expect(imported.englishFont, ReceiptFont.openSans);
    expect(imported.customFontName, 'Downloaded Tamil');
    await admin.saveReceiptBranding(imported);
    final raw = await BillPrinterConfig.readReceiptTemplate(fx.db);
    expect(jsonEncode(raw).length, lessThan(1500));
    expect(
      (await BillPrinterConfig.resolveReceiptBranding(fx.db))!.customFontBytes,
      other,
    );
    await expectLater(
      admin.importReceiptFont(
        resolved,
        await PrintEngine.bundledReceiptFont(ReceiptFont.lato),
        'Latin.ttf',
      ),
      throwsFormatException,
    );
    await expectLater(
      admin.saveReceiptBranding(
        ReceiptBranding(
          design: ReceiptDesign.classicClean,
          businessName: 'Wrong branch',
          customFontUid: 'font-another-branch',
          customFontSha256: KallahCrypto.sha256Hex(bytes),
          customFontName: 'Wrong Tamil',
        ),
      ),
      throwsFormatException,
    );
    final denied = await _seedAdminFixture(
      disabledKeys: [AdminFunctionKeys.businessSettingsReceiptTemplate],
    );
    await expectLater(
      AdministrationService(denied.db)
          .importReceiptFont(previous, bytes, 'Tamil.ttf'),
      throwsA(isA<AdminAccessDeniedException>()),
    );
  });

  test(
    'Receipt design writes require owner or manager receipt permission',
    () async {
      final disabled = await _seedAdminFixture(
        disabledKeys: [AdminFunctionKeys.businessSettingsReceiptTemplate],
      );
      await expectLater(
        AdministrationService(disabled.db).saveReceiptBranding(
          const ReceiptBranding(
            design: ReceiptDesign.minimalRibbon,
            businessName: 'Denied',
          ),
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      expect(await BillPrinterConfig.readReceiptTemplate(disabled.db), isEmpty);
      final employee = await _seedAdminFixture(
        fileBacked: true,
        actorUserId: 2,
        deviceId: 92,
      );
      await expectLater(
        AdministrationService(employee.db).saveReceiptBranding(
          const ReceiptBranding(
            design: ReceiptDesign.minimalRibbon,
            businessName: 'Denied',
          ),
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      expect(await BillPrinterConfig.readReceiptTemplate(employee.db), isEmpty);
    },
  );

  test('Onboarding export uses template sheets and local scoped values', () async {
    final fx = await _seedAdminFixture();
    final importer = await _onboardingImporter(fx.db);
    final raw = fx.raw;
    final branchId =
        (await raw.query('org_branches')).single['branch_id'] as int;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch - 1000;
    await raw.insert('org_branches', {
      'branch_id': 999,
      'branch_uid': 'OTHER',
      'tenant_uid': 'T1',
      'branch_code': 'B99',
      'name': 'Hidden branch',
      'business_type': 'bakery',
    });
    await raw.update('org_users', {
      'credential_reference': 'never-export-credential',
    }, where: 'user_id=1');
    await raw.insert('mst_units', {
      'unit_id': 801,
      'unit_uid': 'export-unit',
      'unit_code': 'PCS',
      'unit_name': 'Piece',
      'decimal_precision': 0,
    });
    await raw.insert('mst_categories', {
      'category_id': 801,
      'category_uid': 'export-cat',
      'tenant_uid': 'T1',
      'category_code': 'CAKES',
      'name': 'Cakes',
    });
    await raw.insert('mst_categories', {
      'category_uid': 'hidden-cat',
      'tenant_uid': 'T2',
      'category_code': 'HIDDEN',
      'name': 'Hidden tenant category',
    });
    await raw.insert('mst_items', {
      'item_id': 801,
      'item_uid': 'export-product',
      'tenant_uid': 'T1',
      'item_code': '00042',
      'item_type': 'PRODUCT',
      'item_name': '=Cake',
      'category_id': 801,
      'unit_id': 801,
      'barcode': '00123456789',
      'description': 'Real description',
    });
    await raw.insert('mst_items', {
      'item_id': 802,
      'item_uid': 'hidden-product',
      'tenant_uid': 'T1',
      'item_code': 'HIDDEN',
      'item_type': 'PRODUCT',
      'item_name': 'Hidden branch item',
      'unit_id': 801,
    });
    await raw.insert('mst_branch_items', {
      'branch_item_uid': 'export-price',
      'branch_id': branchId,
      'item_id': 801,
      'selling_price_paise': 22550,
      'cost_price_paise': 15025,
      'reorder_level_milli': 1250,
    });
    await raw.insert('mst_branch_items', {
      'branch_item_uid': 'hidden-price',
      'branch_id': 999,
      'item_id': 802,
    });
    await raw.insert('inv_stock_movements', {
      'movement_uid': 'export-opening',
      'branch_id': branchId,
      'item_id': 801,
      'reason': 'OPENING',
      'qty_delta_milli': 5000,
      'movement_at_ms': now,
    });
    await raw.insert('inv_stock_movements', {
      'movement_uid': 'export-adjustment',
      'branch_id': branchId,
      'item_id': 801,
      'reason': 'ADJUSTMENT',
      'qty_delta_milli': -1250,
      'movement_at_ms': now,
    });
    await raw.insert('inv_stock_movements', {
      'movement_uid': 'future-adjustment',
      'branch_id': branchId,
      'item_id': 801,
      'reason': 'ADJUSTMENT',
      'qty_delta_milli': 1000,
      'movement_at_ms': now + 86400000,
    });
    await raw.insert('mst_parties', {
      'party_uid': 'export-party',
      'tenant_uid': 'T1',
      'branch_id': branchId,
      'party_type': 'BOTH',
      'party_name': 'Anitha',
      'phone': '009844221100',
      'address_json': 'Main road',
    });
    await raw.insert('mst_parties', {
      'party_uid': 'hidden-party',
      'tenant_uid': 'T1',
      'branch_id': 999,
      'party_type': 'CUSTOMER',
      'party_name': 'Hidden customer',
    });
    await raw.insert('crd_obligations', {
      'branch_id': branchId,
      'record_uid': 'export-due',
      'party_uid': 'export-party',
      'side': 'RECEIVABLE',
      'source_kind': 'OPENING',
      'source_uid': 'old-due',
      'principal_paise': 10000,
      'issue_ms': now,
      'currency': 'INR',
      'state': 'OPEN',
      'modified_at_ms': now,
    });
    await raw.insert('crd_allocations', {
      'branch_id': branchId,
      'record_uid': 'export-paid',
      'obligation_uid': 'export-due',
      'evidence_kind': 'PAYMENT',
      'evidence_uid': 'paid',
      'leg_no': 1,
      'amount_paise': 2000,
      'direction': 'APPLY',
      'effective_ms': now,
      'modified_at_ms': now,
    });
    await raw.insert('mst_party_terms', {
      'branch_id': branchId,
      'record_uid': 'terms',
      'party_uid': 'export-party',
      'side': 'CUSTOMER',
      'valid_from_ms': now,
      'limit_paise': 30000,
      'state': 'ACTIVE',
      'modified_at_ms': now,
    });
    await raw.insert('ops_document_steps', {
      'branch_id': branchId,
      'record_uid': 'sup-terms',
      'step_kind': 'SUPPLIER_TERMS',
      'party_uid': 'export-party',
      'state': 'ACTIVE',
      'request_key': 'export-terms',
      'occurred_at_ms': now,
      'modified_at_ms': now,
      'note': jsonEncode({
        'contact_person': 'Supplier contact',
        'payment_terms': '15 days',
        'credit_limit_paise': 50000,
        'secret_token': 'never-export-json',
      }),
    });
    await raw.insert('biz_resources', {
      'resource_uid': 'export-table',
      'branch_id': branchId,
      'resource_type': 'TABLE',
      'resource_code': 'T01',
      'resource_name': 'Window table',
      'details_json': jsonEncode({'area': 'Ground', 'capacity': 4}),
    });
    await raw.insert('biz_resources', {
      'resource_uid': 'export-asset',
      'branch_id': branchId,
      'resource_type': 'EQUIPMENT',
      'resource_code': 'E01',
      'resource_name': 'Oven',
      'details_json': jsonEncode({
        'purchase_cost_paise': 1250050,
        'supplier_uid': 'export-party',
        'notes': 'Real asset',
        'secret_token': 'never-export-json',
      }),
    });
    await raw.insert('ops_asset_agreements', {
      'branch_id': branchId,
      'record_uid': 'warranty',
      'resource_uid': 'export-asset',
      'agreement_kind': 'WARRANTY',
      'start_ms': now,
      'end_ms': now + 86400000,
      'state': 'ACTIVE',
      'modified_at_ms': now,
    });
    await raw.insert('fin_cash_sessions', {
      'cash_session_uid': 'export-session',
      'branch_id': branchId,
      'opening_paise': 100050,
      'opened_at_ms': now,
    });
    await raw.insert('fin_expenses', {
      'expense_uid': 'export-expense',
      'branch_id': branchId,
      'expense_no': 'EXP001',
      'category_name': 'Rent',
      'amount_paise': 500000,
      'status': 'POSTED',
      'occurred_at_ms': now,
    });
    final beforeQueue = await raw.query('syn_queue');
    final beforeCommands = await raw.query('syn_replica_commands');
    final export = await DataExportService(fx.db).exportWorkbook();
    final book = Excel.decodeBytes(export.bytes);
    final template = Excel.decodeBytes(
      File('.ai/KALLAH_Customer_Onboarding_v3.xlsx').readAsBytesSync(),
    );
    expect(book.tables.keys.toList(), template.tables.keys.toList());
    for (final name in DataExportService.sheets) {
      expect(
        book[name].rows.first.map((c) => c?.value.toString()).toList(),
        [...template[name].rows.first.map((c) => c?.value.toString()),
          if (const {'03_CATEGORIES_UNITS','04_PRODUCTS_PRICING','06_CUSTOMERS_GROUPS','07_SUPPLIERS'}.contains(name))
            ...DataImportService.regionalColumns],
        reason: name,
      );
    }
    Map<String, CellValue?> values(String name) => {
      for (var i = 0; i < DataExportService.headers[name]!.length; i++)
        DataExportService.headers[name]![i].replaceAll('*', ''):
            book[name].rows[1][i]?.value,
    };
    final product = values('04_PRODUCTS_PRICING');
    expect(book['04_PRODUCTS_PRICING'].rows, hasLength(2));
    expect(product['product_name'], isA<TextCellValue>());
    expect(product['product_name'].toString(), '=Cake');
    expect(product['barcode'].toString(), '00123456789');
    expect(product['existing_product_code'].toString(), '00042');
    expect(product['selling_price_inr'], isA<DoubleCellValue>());
    expect((product['selling_price_inr'] as DoubleCellValue).value, 225.5);
    expect(
      (values('05_OPENING_STOCK')['opening_qty'] as DoubleCellValue).value,
      3.75,
    );
    expect(
      num.parse(values('08_OPENING_DUES')['opening_amount_inr'].toString()),
      80,
    );
    expect(
      values('06_CUSTOMERS_GROUPS')['phone_e164'].toString(),
      '009844221100',
    );
    expect(
      num.parse(values('06_CUSTOMERS_GROUPS')['credit_limit_inr'].toString()),
      300,
    );
    expect(
      values('07_SUPPLIERS')['contact_person'].toString(),
      'Supplier contact',
    );
    expect(
      num.parse(values('07_SUPPLIERS')['credit_limit_inr'].toString()),
      500,
    );
    expect(values('09_TABLES_RESOURCES')['seating_capacity'].toString(), '4');
    expect(
      (values('12_ASSETS_EQUIPMENT')['purchase_cost_inr'] as DoubleCellValue)
          .value,
      12500.5,
    );
    expect(book['10_CASH_EXPENSES'].rows, hasLength(3));
    expect(book['11_DISCOUNTS_OFFERS'].rows, hasLength(1));
    final allText = book.tables.values
        .expand((s) => s.rows)
        .expand((r) => r)
        .map((c) => c?.value.toString())
        .join('|');
    for (final secret in [
      'never-export-credential',
      'never-export-json',
      'Hidden branch item',
      'Hidden customer',
      'Hidden tenant category',
    ]) {
      expect(allText, isNot(contains(secret)));
    }
    expect(await raw.query('syn_queue'), beforeQueue);
    expect(await raw.query('syn_replica_commands'), beforeCommands);
    expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    final history = await AdministrationService(fx.db).loadDataJobHistory();
    expect(history.first['entity_uid'], export.fileName);
    expect(
      jsonDecode(history.first['details_json'] as String)['state'],
      'PREPARED',
    );
    final single = Excel.decodeBytes(
      (await DataExportService(fx.db)
              .exportWorkbook(sheetName: '04_PRODUCTS_PRICING'))
          .bytes,
    );
    expect(single.tables.keys.toList(), [
      '00_START_HERE',
      '04_PRODUCTS_PRICING',
    ]);
    // The exported schema remains consumable by the existing onboarding parser
    // after a deliberate review/change of the two supported sheets' actions.
    for (final name in ['03_CATEGORIES_UNITS', '04_PRODUCTS_PRICING']) {
      for (var r = 1; r < book[name].rows.length; r++) {
        book[name].updateCell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r),
          TextCellValue('UPSERT'),
        );
      }
    }
    final draft = await importer.validateImportFile(
      'export.xlsx',
      Uint8List.fromList(book.encode()!),
    );
    expect(draft.valid, isTrue, reason: draft.errors.join('\n'));
    expect(
      draft.rows.where((r) => r.type == ImportType.products),
      hasLength(1),
    );
  });

  test('Onboarding export denies disabled feature and employee without business reads', () async {
    final denied = await _seedAdminFixture(
      disabledKeys: [AdminFunctionKeys.dataManagementExportBusinessData],
    );
    await expectLater(
      DataExportService(denied.db).exportWorkbook(),
      throwsA(isA<AdminAccessDeniedException>()),
    );
    expect(await denied.raw.query('sys_audit_events'), isEmpty);
    final employee = await _seedAdminFixture(actorUserId: 2, deviceId: 92);
    await expectLater(
      DataExportService(employee.db).exportWorkbook(),
      throwsA(isA<AdminAccessDeniedException>()),
    );
    expect(await employee.raw.query('sys_audit_events'), isEmpty);
    await expectLater(
      DataExportService(denied.db).exportWorkbook(sheetName: 'org_users'),
      throwsArgumentError,
    );
  });

  test('Import Owner authorization reuses roster without legacy cache and denies revoked devices', () async {
    final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
    final importer = DataImportService(fx.db);
    expect(await importer.accessError(), isNull);
    await fx.raw.update('org_devices', {
      'status': 'disabled',
    }, where: 'device_id=91');
    expect(await importer.accessError(), contains('not active'));
    await fx.raw.update('org_devices', {
      'status': 'active',
    }, where: 'device_id=91');
    await fx.raw.update('org_user_branches', {
      'role_code': 'EMPLOYEE',
    }, where: 'user_id=1');
    expect(await importer.accessError(), contains('Owner/Manager'));
    await fx.raw.update('org_user_branches', {
      'role_code': 'OWNER',
    }, where: 'user_id=1');
    await fx.raw.update(
      'app_features',
      {'enabled': 0},
      where: 'feature_key=?',
      whereArgs: [AdminFunctionKeys.dataManagementVerifyImportAccess],
    );
    expect(await importer.accessError(), isNotNull);
  });

  for (final noSnapshot in [false, true]) {
    test(
      'Onboarding works offline with ${noSnapshot ? 'no row-cap snapshot' : 'devices-only limits'}',
      () async {
        final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
        final importer = await _onboardingImporter(fx.db);
        await fx.db.applySystemPlan(limits: {'devices': 12});
        if (noSnapshot) {
          await fx.raw.update(
            'app_settings',
            {'deleted_at_ms': 1},
            where: 'setting_key=?',
            whereArgs: [DataImportService.planPolicy],
          );
        }
        expect(await importer.accessError(), isNull);
        final draft = await importer.validateImportFile(
          'v3.xlsx',
          _onboardingBytes(),
        );
        final preview = await importer.preview(draft);
        expect(preview.saved.added, 4);
        expect(await fx.raw.query('mst_items'), isEmpty);
        expect(await fx.raw.query('syn_replica_commands'), isEmpty);
        final saved = await importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        );
        expect(saved.added, 4);
        expect(await fx.raw.query('mst_items'), hasLength(1));
        expect(await fx.raw.query('syn_replica_commands'), hasLength(4));
        final again = await importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        );
        expect(again.added, 0);
        expect(again.updated, 4);
        expect(await fx.raw.query('mst_items'), hasLength(1));
        expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      },
    );
  }

  test('Onboarding enforces explicit SQLite caps atomically and permits updates at capacity', () async {
    final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
    final importer = await _onboardingImporter(fx.db);
    final draft = await importer.validateImportFile(
      'v3.xlsx',
      _onboardingBytes(),
    );
    await fx.db.applySystemPlan(limits: {'devices': 12, 'products': 0});
    await expectLater(
      importer.preview(draft),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Local plan limit reached: products (0/0)'),
        ),
      ),
    );
    for (final table in [
      'mst_units',
      'mst_categories',
      'mst_items',
      'syn_replica_commands',
    ]) {
      expect(
        await fx.raw.query(table),
        isEmpty,
        reason: 'Quota failure must roll back $table',
      );
    }
    await fx.db.applySystemPlan(limits: {'devices': 12, 'products': 1});
    final product = draft.rows.singleWhere(
      (r) => r.type == ImportType.products,
    );
    final extra = ImportRecord(product.type, product.line + 1, {
      ...product.data,
      'product_name': 'Second Cake',
      'sku': 'cake-450',
    });
    await expectLater(
      importer.commit(
        ImportDraft(
          'two.xlsx',
          [...draft.rows, extra],
          const [],
          onboarding: true,
        ),
        bindToActiveBranch: true,
        expectedBranchUid: 'B1',
      ),
      throwsStateError,
    );
    expect(await fx.raw.query('mst_items'), isEmpty);
    expect(await fx.raw.query('syn_replica_commands'), isEmpty);
    expect(
      (await importer.commit(
        draft,
        bindToActiveBranch: true,
        expectedBranchUid: 'B1',
      )).added,
      4,
    );
    expect(
      (await importer.commit(
        draft,
        bindToActiveBranch: true,
        expectedBranchUid: 'B1',
      )).updated,
      4,
    );
    expect(await fx.raw.query('mst_items'), hasLength(1));
  });

  test(
    'Legacy CSV uses optional local caps and retains duplicate updates offline',
    () async {
      final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
      final importer = DataImportService(fx.db);
      await fx.raw.update(
        'app_settings',
        {'deleted_at_ms': 1},
        where: 'setting_key=?',
        whereArgs: [DataImportService.planPolicy],
      );
      final draft = await importer.validateImportFile(
        'units.csv',
        Uint8List.fromList(utf8.encode('unit_code,unit_name\nPCS,Piece\n')),
        csvType: ImportType.units,
      );
      expect(draft.errors, isEmpty);
      expect((await importer.commit(draft)).added, 1);
      expect((await importer.commit(draft)).updated, 1);
      expect(await fx.raw.query('mst_units'), hasLength(1));
      await fx.db.applySystemPlan(limits: {'devices': 12, 'units': 1});
      final extra = importer.inspect(
        'extra.csv',
        Uint8List.fromList(utf8.encode('unit_code,unit_name\nBOX,Box\n')),
        csvType: ImportType.units,
      );
      await expectLater(importer.commit(extra), throwsStateError);
      expect(await fx.raw.query('mst_units'), hasLength(1));
    },
  );

  test('Regional import columns keep preview atomic and export saved common names', () async {
    final fx=await _seedAdminFixture(seedImportDevicePolicy:false);
    final importer=await _onboardingImporter(fx.db);
    final book=Excel.decodeBytes(_onboardingBytes());
    final sheet=book['04_PRODUCTS_PRICING'];
    final col=sheet.rows.first.length;
    sheet.updateCell(CellIndex.indexByColumnRow(columnIndex:col,rowIndex:0),TextCellValue('regional_name'));
    sheet.updateCell(CellIndex.indexByColumnRow(columnIndex:col+1,rowIndex:0),TextCellValue('regional_language'));
    sheet.updateCell(CellIndex.indexByColumnRow(columnIndex:col,rowIndex:1),TextCellValue('கேக்'));
    sheet.updateCell(CellIndex.indexByColumnRow(columnIndex:col+1,rowIndex:1),TextCellValue('ta'));
    final draft=importer.inspect('regional.xlsx',Uint8List.fromList(book.save()!));
    expect(draft.errors,isEmpty);
    await importer.preview(draft);
    expect(await fx.raw.query('mst_regional_names'),isEmpty);
    expect(await fx.raw.query('syn_replica_commands'),isEmpty);
    await importer.commit(draft,bindToActiveBranch:true,expectedBranchUid:'B1');
    final names=await fx.raw.query('mst_regional_names');
    expect(names,hasLength(1));
    expect(names.single['entity_type'],'PRODUCT');
    expect(names.single['regional_language'],'ta');
    expect(names.single['sync_status'],'NOT_SYNCED');
    final commands=await fx.raw.query('syn_replica_commands',where:'aggregate_kind=?',whereArgs:['regional_name_product']);
    expect(commands,hasLength(1));
    expect(commands.single['state'],'PENDING');
    final exported=await DataExportService(fx.db).exportWorkbook(sheetName:'04_PRODUCTS_PRICING');
    final again=Excel.decodeBytes(exported.bytes)['04_PRODUCTS_PRICING'];
    final columns=again.rows.first.map((c)=>c?.value.toString().replaceAll('*','')).toList();
    final nameIndex=columns.indexOf('regional_name');
    expect(nameIndex,greaterThanOrEqualTo(0));
    expect(again.rows[1][nameIndex]?.value.toString(),names.single['regional_name']);
  });

  test('Onboarding preview rolls back, typed import repeats safely and failures stay atomic', () async {
    final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
    final importer = await _onboardingImporter(fx.db);
    final draft = await importer.validateImportFile(
      'v3.xlsx',
      _onboardingBytes(),
    );
    expect(draft.errors, isEmpty);
    expect(draft.rows, hasLength(3));
    final preview = await importer.preview(draft);
    expect(preview.saved.added, 4); // unit, category, product, branch price
    expect(preview.branchCode, 'B34');
    for (final table in [
      'mst_units',
      'mst_categories',
      'mst_items',
      'mst_branch_items',
      'syn_replica_commands',
    ]) {
      expect(
        await fx.raw.query(table),
        isEmpty,
        reason: 'Preview must not persist $table',
      );
    }
    await expectLater(importer.commit(draft), throwsStateError);
    final saved = await importer.commit(
      draft,
      bindToActiveBranch: true,
      expectedBranchUid: 'B1',
    );
    expect(saved.added, 4);
    final firstCommands = await fx.raw.query('syn_replica_commands');
    expect(firstCommands, hasLength(4));
    expect(firstCommands.map((r) => r['aggregate_kind']).toList(), [
      'inv_unit',
      'inv_category',
      'inv_product',
      'inv_branch_item',
    ]);
    expect(
      await fx.raw.query(
        'syn_queue',
        where: "direction='PUSH' AND status='PENDING'",
      ),
      isEmpty,
    );
    expect(await fx.raw.query('inv_stock_movements'), isEmpty);
    await fx.raw.update('mst_branch_items', {
      'cost_price_paise': 1234,
      'reorder_level_milli': 5000,
    });
    final again = await importer.commit(
      draft,
      bindToActiveBranch: true,
      expectedBranchUid: 'B1',
    );
    expect(again.added, 0);
    expect(again.updated, 4);
    expect(await fx.raw.query('mst_items'), hasLength(1));
    expect(
      (await fx.raw.query('mst_branch_items')).single['cost_price_paise'],
      1234,
    );
    expect(
      (await fx.raw.query('mst_branch_items')).single['reorder_level_milli'],
      5000,
    );
    final before = (await fx.raw.query('syn_replica_commands')).length;
    final brokenRows = draft.rows
        .map(
          (r) => r.type == ImportType.products
              ? ImportRecord(r.type, r.line, {
                  ...r.data,
                  'selling_price_inr': '-1',
                })
              : r,
        )
        .toList();
    await expectLater(
      importer.commit(
        ImportDraft('bad.xlsx', brokenRows, const [], onboarding: true),
        bindToActiveBranch: true,
        expectedBranchUid: 'B1',
      ),
      throwsFormatException,
    );
    expect(await fx.raw.query('syn_replica_commands'), hasLength(before));
    expect(
      (await fx.raw.query('mst_branch_items')).single['selling_price_paise'],
      22500,
    );
    expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    final denied = Excel.decodeBytes(_onboardingBytes());
    denied['04_PRODUCTS_PRICING'].updateCell(
      CellIndex.indexByString('I2'),
      TextCellValue('1234'),
    );
    expect(
      importer
          .inspect('unmapped.xlsx', Uint8List.fromList(denied.save()!))
          .errors
          .join(),
      contains('hsn_code'),
    );
    denied['01_SHOP_BRANCH'].updateCell(
      CellIndex.indexByString('A2'),
      TextCellValue('UPSERT'),
    );
    expect(
      importer
          .inspect('unsupported.xlsx', Uint8List.fromList(denied.save()!))
          .errors
          .join(),
      contains('not mapped'),
    );
  });

  for (final action in ['UPSERT', 'SKIP']) {
    test(
      'Onboarding $action reuses the existing unit code without duplicate PCS records',
      () async {
        final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
        final importer = await _onboardingImporter(fx.db);
        final unitId = await fx.raw.insert('mst_units', {
          'unit_uid': 'existing-pcs',
          'unit_code': 'TPCS',
          'unit_name': 'Existing Pieces',
          'decimal_precision': 0,
          'is_active': 1,
        });
        final book = Excel.decodeBytes(_onboardingBytes());
        book['03_CATEGORIES_UNITS'].updateCell(
          CellIndex.indexByString('A2'),
          TextCellValue(action),
        );
        final draft = await importer.validateImportFile(
          'pcs.xlsx',
          Uint8List.fromList(book.save()!),
        );
        expect(draft.errors, isEmpty);
        final preview = await importer.preview(draft);
        expect(preview.saved.added, 3);
        final saved = await importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        );
        expect(saved.added, 3);
        expect(saved.updated, action == 'SKIP' ? 0 : 1);
        final unit = (await fx.raw.query('mst_units')).single;
        expect(
          unit['unit_name'],
          action == 'SKIP' ? 'Existing Pieces' : 'Test Piece',
        );
        expect((await fx.raw.query('mst_items')).single['unit_id'], unitId);
        expect(
          await fx.raw.query('syn_replica_commands'),
          hasLength(action == 'SKIP' ? 3 : 4),
        );
        expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      },
    );
  }

  for (final reference in ['unit_symbol', 'existing_code']) {
    test(
      'Onboarding SKIP $reference resolves duplicate Cup names by code',
      () async {
        final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
        final importer = await _onboardingImporter(fx.db);
        final cupId = await fx.raw.insert('mst_units', {
          'unit_uid': 'cup-original',
          'unit_code': 'CUP',
          'unit_name': 'Cup',
          'decimal_precision': 0,
          'is_active': 1,
        });
        await fx.raw.insert('mst_units', {
          'unit_uid': 'cup-other',
          'unit_code': 'U41',
          'unit_name': 'Cup',
          'decimal_precision': 0,
          'is_active': 1,
        });
        final unitsBefore = await fx.raw.query('mst_units');
        final book = Excel.decodeBytes(_onboardingBytes());
        final masters = book['03_CATEGORIES_UNITS'];
        masters.updateCell(
          CellIndex.indexByString('A2'),
          TextCellValue('SKIP'),
        );
        masters.updateCell(CellIndex.indexByString('C2'), TextCellValue('Cup'));
        masters.updateCell(
          CellIndex.indexByString('E2'),
          TextCellValue(reference == 'unit_symbol' ? 'cup' : 'U41'),
        );
        masters.updateCell(
          CellIndex.indexByString('H2'),
          TextCellValue(reference == 'existing_code' ? 'cup' : ''),
        );
        book['04_PRODUCTS_PRICING'].updateCell(
          CellIndex.indexByString('F2'),
          TextCellValue('Cup'),
        );
        final draft = await importer.validateImportFile(
          'duplicate-cup.xlsx',
          Uint8List.fromList(book.save()!),
        );
        expect(draft.errors, isEmpty);
        expect((await importer.preview(draft)).saved.added, 3);
        expect(await fx.raw.query('mst_items'), isEmpty);
        expect(await fx.raw.query('syn_replica_commands'), isEmpty);
        final saved = await importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        );
        expect(saved.added, 3);
        expect((await fx.raw.query('mst_items')).single['unit_id'], cupId);
        expect(await fx.raw.query('mst_units'), unitsBefore);
        expect(await fx.raw.query('syn_replica_commands'), hasLength(3));
        final again = await importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        );
        expect(again.added, 0);
        expect(await fx.raw.query('mst_items'), hasLength(1));
        expect(await fx.raw.query('mst_units'), unitsBefore);
        expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      },
    );
  }

  for (final failure in [
    'no alias',
    'missing code',
    'unknown code',
    'different unit',
    'inactive unit',
    'duplicate aliases',
  ]) {
    test('Onboarding SKIP rejects $failure without partial writes', () async {
      final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
      final importer = await _onboardingImporter(fx.db);
      for (final code in ['CUP', 'U41', 'GM']) {
        await fx.raw.insert('mst_units', {
          'unit_uid': 'unit-$code',
          'unit_code': code,
          'unit_name': code == 'GM' ? 'Gram' : 'Cup',
          'decimal_precision': 0,
          'is_active': failure == 'inactive unit' && code == 'CUP' ? 0 : 1,
        });
      }
      final parsed = await importer.validateImportFile(
        'v3.xlsx',
        _onboardingBytes(),
      );
      final alias = ImportRecord(ImportType.units, 2, {
        'display_name': 'Cup',
        'existing_code': switch (failure) {
          'unknown code' => 'MISSING',
          'different unit' => 'GM',
          'missing code' => '',
          _ => 'CUP',
        },
        'unit_symbol': '',
      });
      final draft = ImportDraft(
        'invalid-unit.xlsx',
        parsed.rows
            .where((r) => r.type != ImportType.units)
            .map(
              (r) => r.type == ImportType.products
                  ? ImportRecord(r.type, r.line, {
                      ...r.data,
                      'unit_name': 'Cup',
                    })
                  : r,
            )
            .toList(),
        const [],
        onboarding: true,
        skippedUnits: failure == 'no alias'
            ? const []
            : [alias, if (failure == 'duplicate aliases') alias],
      );
      final message = switch (failure) {
        'no alias' => 'Ambiguous Units: Cup',
        'missing code' => 'needs an existing_code or unit_symbol',
        'unknown code' => 'Unknown existing Units code: MISSING',
        'different unit' =>
          'Unit name and skipped reference point to different units',
        'inactive unit' => 'active category/unit not found',
        _ => 'Ambiguous skipped unit reference',
      };
      await expectLater(
        importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
      expect(await fx.raw.query('mst_categories'), isEmpty);
      expect(await fx.raw.query('mst_items'), isEmpty);
      expect(await fx.raw.query('mst_branch_items'), isEmpty);
      expect(await fx.raw.query('syn_replica_commands'), isEmpty);
      expect(await fx.raw.query('mst_units'), hasLength(3));
    });
  }

  for (final reference in [
    'CAT016',
    'no code',
    'DEMO',
    'unknown code',
    'different category',
    'inactive category',
  ]) {
    test('Onboarding category reference $reference preserves SKIP masters', () async {
      final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
      final importer = await _onboardingImporter(fx.db);
      for (final code in ['CAT016', 'CAT021', 'OTHER']) {
        await fx.raw.insert('mst_categories', {
          'category_uid': 'category-$code',
          'tenant_uid': 'T1',
          'category_code': code,
          'name': code == 'OTHER' ? 'Other Items' : 'Ice Cream',
          'is_active': reference == 'inactive category' && code == 'CAT016'
              ? 0
              : 1,
        });
      }
      final categoriesBefore = await fx.raw.query('mst_categories');
      final book = Excel.decodeBytes(_onboardingBytes());
      final masters = book['03_CATEGORIES_UNITS'];
      masters.updateCell(
        CellIndex.indexByString('A3'),
        TextCellValue(reference == 'DEMO' ? 'DEMO' : 'SKIP'),
      );
      masters.updateCell(
        CellIndex.indexByString('C3'),
        TextCellValue('Ice Cream'),
      );
      // Ignored master fields must never be applied or validated as an UPSERT.
      masters.updateCell(CellIndex.indexByString('D3'), TextCellValue('47'));
      masters.updateCell(
        CellIndex.indexByString('H3'),
        TextCellValue(switch (reference) {
          'no code' => '',
          'unknown code' => 'MISSING',
          'different category' => 'OTHER',
          _ => 'cat016',
        }),
      );
      book['04_PRODUCTS_PRICING'].updateCell(
        CellIndex.indexByString('E2'),
        TextCellValue('Ice Cream'),
      );
      final draft = await importer.validateImportFile(
        'category.xlsx',
        Uint8List.fromList(book.save()!),
      );
      expect(draft.errors, isEmpty);
      expect(draft.rows.where((r) => r.type == ImportType.categories), isEmpty);
      expect(
        draft.skippedCategories,
        hasLength(reference == 'no code' || reference == 'DEMO' ? 0 : 1),
      );
      if (reference == 'CAT016') {
        expect((await importer.preview(draft)).saved.added, 3);
        expect(await fx.raw.query('mst_items'), isEmpty);
        expect(await fx.raw.query('syn_replica_commands'), isEmpty);
        final saved = await importer.commit(
          draft,
          bindToActiveBranch: true,
          expectedBranchUid: 'B1',
        );
        expect(saved.added, 3);
        expect(saved.updated, 0);
        expect(
          (await fx.raw.query('mst_items')).single['category_id'],
          categoriesBefore.first['category_id'],
        );
        expect(
          await fx.raw.query(
            'syn_replica_commands',
            where: 'aggregate_kind=?',
            whereArgs: ['inv_category'],
          ),
          isEmpty,
        );
      } else {
        final message = switch (reference) {
          'no code' || 'DEMO' => 'Ambiguous Categories: Ice Cream',
          'unknown code' => 'Unknown existing Categories code: MISSING',
          'different category' =>
            'Category name and skipped reference point to different categories',
          _ => 'active category/unit not found',
        };
        await expectLater(
          importer.commit(
            draft,
            bindToActiveBranch: true,
            expectedBranchUid: 'B1',
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
        expect(await fx.raw.query('mst_units'), isEmpty);
        expect(await fx.raw.query('mst_items'), isEmpty);
        expect(await fx.raw.query('mst_branch_items'), isEmpty);
        expect(await fx.raw.query('syn_replica_commands'), isEmpty);
      }
      expect(await fx.raw.query('mst_categories'), categoriesBefore);
      expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    });
  }

  test(
    'Onboarding SKIP fails atomically when its referenced local unit is absent',
    () async {
      final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
      final importer = await _onboardingImporter(fx.db);
      final book = Excel.decodeBytes(_onboardingBytes());
      book['03_CATEGORIES_UNITS'].updateCell(
        CellIndex.indexByString('A2'),
        TextCellValue('SKIP'),
      );
      final draft = await importer.validateImportFile(
        'missing.xlsx',
        Uint8List.fromList(book.save()!),
      );
      expect(draft.errors, isEmpty);
      await expectLater(
        importer.preview(draft),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Unknown existing Units code: TPCS'),
          ),
        ),
      );
      expect(await fx.raw.query('mst_categories'), isEmpty);
      expect(await fx.raw.query('mst_items'), isEmpty);
      expect(await fx.raw.query('syn_replica_commands'), isEmpty);
    },
  );

  test('Onboarding reuses unique local product names across SKU changes and rejects ambiguous names', () async {
    final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
    final importer = await _onboardingImporter(fx.db);
    final original = await importer.validateImportFile(
      'first.xlsx',
      _onboardingBytes(),
    );
    await importer.commit(
      original,
      bindToActiveBranch: true,
      expectedBranchUid: 'B1',
    );
    final old = (await fx.raw.query('mst_items')).single;
    final book = Excel.decodeBytes(_onboardingBytes());
    book['04_PRODUCTS_PRICING'].updateCell(
      CellIndex.indexByString('G2'),
      TextCellValue('another-sku'),
    );
    final changed = await importer.validateImportFile(
      'next.xlsx',
      Uint8List.fromList(book.save()!),
    );
    final saved = await importer.commit(
      changed,
      bindToActiveBranch: true,
      expectedBranchUid: 'B1',
    );
    expect(saved.added, 0);
    expect(saved.updated, 4);
    final after = (await fx.raw.query('mst_items')).single;
    expect(after['item_id'], old['item_id']);
    expect(after['item_uid'], old['item_uid']);
    expect(after['item_code'], old['item_code']);
    await fx.raw.insert('mst_items', {
      'item_uid': 'ambiguous-item',
      'tenant_uid': 'T1',
      'item_code': 'ALT',
      'item_name': after['item_name'],
      'item_type': 'PRODUCT',
      'unit_id': after['unit_id'],
      'is_active': 1,
    });
    final before = (await fx.raw.query('syn_replica_commands')).length;
    await expectLater(importer.preview(changed), throwsStateError);
    expect(await fx.raw.query('syn_replica_commands'), hasLength(before));
    expect(await fx.raw.query('mst_items'), hasLength(2));
  });

  test(
    'Legacy inventory import receives one v2 command per saved record',
    () async {
      final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
      final importer = await _onboardingImporter(fx.db);
      await importer.commit(
        const ImportDraft('legacy.xlsx', [
          ImportRecord(ImportType.units, 2, {
            'unit_code': 'PCS',
            'unit_name': 'Pieces',
          }),
          ImportRecord(ImportType.categories, 2, {
            'category_code': 'BAK',
            'category_name': 'Bakery',
          }),
          ImportRecord(ImportType.products, 2, {
            'item_code': 'BUTTERBUN',
            'item_name': 'Butter Bun',
            'unit_code': 'PCS',
            'category_code': 'BAK',
            'barcode': '',
          }),
          ImportRecord(ImportType.prices, 2, {
            'item_code': 'BUTTERBUN',
            'selling_price': '12',
            'cost_price': '4',
            'reorder_level': '3',
            'opening_qty': '10',
          }),
        ], []),
      );
      expect(await fx.raw.query('syn_replica_commands'), isEmpty);
      final legacy = await fx.db.pendingPush();
      expect(legacy, hasLength(5));

      const domains = {
        'inv_unit',
        'inv_category',
        'inv_product',
        'inv_branch_item',
        'inv_stock_movement',
      };
      for (var attempt = 0; attempt < 2; attempt++) {
        await fx.db.transaction(
          (txn) => InventoryService.forImport(
            fx.db,
            txn,
            importer.commandWriter!,
          ).queueLegacyImport(domains),
        );
      }
      final commands = await fx.raw.query(
        'syn_replica_commands',
        orderBy: 'local_seq',
      );
      expect(commands.map((c) => c['aggregate_kind']), domains.toList());
      expect(commands.every((c) => c['state'] == 'PENDING'), isTrue);
      final linked = await fx.db.pendingPush();
      expect(linked, hasLength(5));
      final operations = commands.map((c) => c['record_uid']).toSet();
      expect(
        linked
            .map(
              (event) => jsonDecode(
                event['changes_json'] as String,
              )['replica_operation_uid'],
            )
            .toSet(),
        operations,
      );
      final fields = jsonDecode(
        commands.last['command_body'] as String,
      )['fields'];
      expect(fields['qty_delta_milli'], 10000);
      expect(await fx.raw.query('inv_stock_movements'), hasLength(1));
      expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  final actualWorkbook = Platform.environment['KALLAH_ONBOARDING_TEST_FILE'];
  if (actualWorkbook != null) {
    test('Actual 121 product onboarding saves mapped local records and portable commands', () async {
      final fx = await _seedAdminFixture(seedImportDevicePolicy: false);
      final importer = await _onboardingImporter(fx.db);
      await fx.db.applySystemPlan(limits: {'devices': 12});
      final draft = await importer.validateImportFile(
        'customer.xlsx',
        File(actualWorkbook).readAsBytesSync(),
      );
      expect(draft.errors, isEmpty);
      final products = draft.rows.where(
        (row) => row.type == ImportType.products,
      );
      final units = draft.rows.where((row) => row.type == ImportType.units);
      final categories = draft.rows.where(
        (row) => row.type == ImportType.categories,
      );
      expect(products, hasLength(121));
      final expectedWrites =
          units.length + categories.length + products.length * 2;
      final pcsId = await fx.raw.insert('mst_units', {
        'unit_uid': 'local-pcs',
        'unit_code': 'PCS',
        'unit_name': 'Existing Pieces',
        'decimal_precision': 0,
        'is_active': 1,
      });
      final existingName = draft.rows
          .firstWhere((r) => r.type == ImportType.products)
          .data['product_name'];
      final existingId = await fx.raw.insert('mst_items', {
        'item_uid': 'manual-product',
        'tenant_uid': 'T1',
        'item_code': 'MANUAL001',
        'item_name': existingName,
        'item_type': 'PRODUCT',
        'unit_id': pcsId,
        'is_active': 1,
      });
      final preview = await importer.preview(draft);
      expect(preview.saved.added + preview.saved.updated, expectedWrites);
      expect(preview.saved.updated, greaterThanOrEqualTo(1));
      expect(await fx.raw.query('mst_items'), hasLength(1));
      final saved = await importer.commit(
        draft,
        bindToActiveBranch: true,
        expectedBranchUid: 'B1',
      );
      expect(saved.added, preview.saved.added);
      expect(saved.updated, preview.saved.updated);
      final reused = (await fx.raw.query(
        'mst_items',
        where: 'item_id=?',
        whereArgs: [existingId],
      )).single;
      expect(reused['item_uid'], 'manual-product');
      expect(reused['item_code'], 'MANUAL001');
      for (final entry in {
        'mst_units':
            units.length +
            (units.any((row) => row.data['unit_symbol']?.toLowerCase() == 'pcs')
                ? 0
                : 1),
        'mst_categories': categories.length,
        'mst_items': 121,
        'mst_branch_items': 121,
        'syn_replica_commands': expectedWrites,
      }.entries) {
        expect(
          await fx.raw.query(entry.key),
          hasLength(entry.value),
          reason: entry.key,
        );
      }
      expect(await fx.raw.query('inv_stock_movements'), isEmpty);
      final again = await importer.commit(
        draft,
        bindToActiveBranch: true,
        expectedBranchUid: 'B1',
      );
      expect(again.added, 0);
      expect(again.updated, expectedWrites);
      expect(await fx.raw.query('mst_items'), hasLength(121));
      expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test(
    'Administration full lifecycle covers all 7 submodules & 49 canonical keys',
    () async {
      final fx = await _seedAdminFixture(fileBacked: true);
      final admin = AdministrationService(
        fx.db,
        stepUpAuthenticator: (_) async => true,
      );
      final importer = DataImportService(fx.db);

      // Verify all 49 canonical keys are active for Owner on Owner Device
      final policy = await admin.loadPolicy();
      expect(AdminFunctionKeys.all, hasLength(49));
      expect(policy.actor.isOwner, isTrue);
      expect(policy.actor.isOwnerDevice, isTrue);
      for (final key in AdminFunctionKeys.all) {
        expect(policy.canUse(key), isTrue, reason: 'Expected $key enabled');
      }

      // 1. Overview
      final overview = await admin.loadOverviewSnapshot(appVersion: '1.0.1');
      expect(overview['activated'], isTrue);
      expect(overview['branch_code'], 'B34');
      expect(overview['active_device_count'], 2);
      expect(overview['device_limit'], 12);

      // 2. Data Management (template -> validate + duplicate check -> commit -> export -> quality -> v2 map)
      expect(await importer.accessError(), isNull);
      final csvTemplate = await importer.downloadTemplateBytes(
        bulk: false,
        type: ImportType.customers,
      );
      expect(csvTemplate, isNotEmpty);

      const sampleCustomersCsv =
          'name,phone,tax_number\r\n'
          'Anitha Bakery Client,9842211001,33AABCP1234A1Z5\r\n'
          'Karthik Sweets,9842211002,\r\n';
      final draft = await importer.validateImportFile(
        'bakery_customers.csv',
        Uint8List.fromList(utf8.encode(sampleCustomersCsv)),
        csvType: ImportType.customers,
      );
      expect(draft.valid, isTrue, reason: 'Errors: ${draft.errors}');
      expect(draft.rows, hasLength(2));

      final saved = await importer.commit(draft);
      expect(saved.added, 2);
      expect(saved.updated, 0);

      // Re-importing same phone exercises duplicate update detection
      final dupDraft = await importer.validateImportFile(
        'bakery_customers_update.csv',
        Uint8List.fromList(utf8.encode(sampleCustomersCsv)),
        csvType: ImportType.customers,
      );
      final dupSaved = await importer.commit(dupDraft);
      expect(dupSaved.updated, 2);

      final exported = await admin.exportDataset(
        ImportType.customers,
        asExcel: false,
      );
      expect(exported.rowCount, 2);
      expect(exported.bytes, isNotEmpty);

      final qualityIssues = await admin.scanDataQuality();
      expect(qualityIssues, isEmpty);

      final history = await admin.loadDataJobHistory();
      expect(history.length, greaterThanOrEqualTo(3));

      final v2Status = await admin.loadV2OnboardingStatus();
      expect(v2Status['enabled'], isTrue);

      // 3. Access & Security
      final secSnap = await admin.loadAccessSecuritySnapshot();
      expect(secSnap['can_role_matrix'], isTrue);
      expect(secSnap['can_access_denied_feedback'], isTrue);

      await admin.saveSessionSecurityPolicy(
        const AdminSessionSecurityPolicy(
          inactivityMinutes: 30,
          requireStepUpAuth: true,
        ),
      );
      final polReqUid = await admin.submitRolePermissionPolicyRequest(
        targetRole: 'EMPLOYEE',
        requestedGrants: const {'sales.billing.open': true},
        reason: 'Enable counter billing for cashier',
      );
      expect(polReqUid, startsWith('polreq:'));
      await admin.cancelPendingWorkItem(polReqUid, 'Superseded by new shift');

      final audits = await admin.loadAuditLogs(limit: 20);
      expect(audits, isNotEmpty);

      // 4. License & Devices
      final licSnap = await admin.loadLicenseDevicesSnapshot();
      expect(licSnap['can_plan_summary'], isTrue);
      expect(licSnap['can_device_quota'], isTrue);
      expect(licSnap['can_device_list'], isTrue);
      expect(licSnap['can_device_user_mapping'], isTrue);
      expect(licSnap['can_activation_health'], isTrue);
      expect((licSnap['devices'] as List), hasLength(2));

      final prepUid = await admin.requestPrepareStaffDevice(
        deviceLabel: 'Bakery Kitchen KDS',
        platform: 'android',
        staffUserId: 2,
        roleCode: 'EMPLOYEE',
        allowedModules: const ['sales'],
        reason: 'New kitchen display',
      );
      expect(prepUid, isNotEmpty);

      final reassignUid = await admin.requestDeviceReassignment(
        targetDeviceId: 92,
        targetUserId: 2,
        targetRoleCode: 'SENIOR_EMPLOYEE',
        reason: 'Promote evening cashier',
      );
      expect(reassignUid, isNotEmpty);

      final revokeUid = await admin.requestDeviceRevocation(
        targetDeviceId: 92,
        reason: 'Tablet sent for screen repair',
      );
      expect(revokeUid, isNotEmpty);

      final rotUid = await admin.requestLicenseRotation(
        reason: 'Quarterly key hygiene rotation',
      );
      expect(rotUid, isNotEmpty);

      // 5. Business Settings & Printer Setup
      final bizSnap = await admin.loadBusinessSettingsSnapshot();
      final currentBiz = bizSnap['settings'] as AdminBusinessSettings;
      await admin.saveBusinessSettings(
        currentBiz.copyWith(defaultGstPercent: 5.0),
        functionKey: AdminFunctionKeys.businessSettingsTaxDefaults,
      );
      await admin.saveBusinessSettings(
        currentBiz.copyWith(activeFyLabel: 'FY 2026-27', fyStartMonth: 4),
        functionKey: AdminFunctionKeys.businessSettingsFinancialPeriod,
      );
      await admin.saveBusinessSettings(
        currentBiz.copyWith(invoicePrefix: 'PB', invoicePadWidth: 5),
        functionKey: AdminFunctionKeys.businessSettingsInvoiceNumbering,
      );
      await admin.saveBusinessSettings(
        currentBiz.copyWith(receiptFooterNote: 'Fresh from Ponmalar Bakery!'),
        functionKey: AdminFunctionKeys.businessSettingsReceiptTemplate,
      );
      await admin.saveBusinessSettings(
        currentBiz.copyWith(billPrinterType: 'BLUETOOTH', billPrinterName: 'Epson TM-T82'),
        functionKey: AdminFunctionKeys.businessSettingsPrinterSetup,
      );
      await admin.saveBusinessSettings(
        currentBiz.copyWith(barcodePrinterType: 'USB', barcodePrinterName: 'TSC TE244'),
        functionKey: AdminFunctionKeys.businessSettingsBarcodePrinterSetup,
      );
      await admin.restoreBusinessSettingsDefaults();
      await admin.authorizePrinterSetup();
      final profiles = await admin.loadPrinterProfiles();
      expect(profiles, isA<Map>());

      // 6. Backup & Sync
      final backupDir = Directory(p.join(fx.tempDir.path, 'backups'));
      final backupSnap = await admin.loadBackupSyncSnapshot(
        backupDirOverride: backupDir,
      );
      expect(backupSnap['can_queue'], isTrue);
      expect(backupSnap['can_conflicts'], isTrue);
      expect(backupSnap['can_system_sync'], isTrue);
      expect(backupSnap['can_retry_sync'], isTrue);

      final integrity = await admin.runDatabaseIntegrityCheck();
      expect(integrity.ok, isTrue);
      expect(integrity.foreignKeyViolations, 0);

      final backupRec = await admin.createEncryptedBackup(
        backupDirOverride: backupDir,
      );
      expect(backupRec.byteSize, greaterThan(0));
      final restorePreview = await admin.previewBackupRestore(backupRec);
      expect(restorePreview.sha256Verified, isTrue);
      expect(restorePreview.eligible, isTrue);
      await admin.saveBackupRetentionAndPrune(5, backupDirOverride: backupDir);
      expect(await admin.retryBusinessSync(), isFalse); // no controller attached

      // 7. System & Maintenance
      final cacheDir = Directory(p.join(fx.tempDir.path, 'cache_clean'));
      await cacheDir.create(recursive: true);
      final dummyTmp = File(p.join(cacheDir.path, 'kallah_preview.tmp'));
      await dummyTmp.writeAsString('temporary export preview');

      final maintSnap = await admin.loadSystemMaintenanceSnapshot(
        backupDirOverride: backupDir,
        tempDirOverride: cacheDir,
      );
      expect(maintSnap['can_app_health'], isTrue);
      expect(maintSnap['can_module_catalog'], isTrue);
      expect(maintSnap['can_feature_catalog'], isTrue);
      expect(maintSnap['can_update_availability'], isTrue);
      expect(maintSnap['can_safe_cleanup'], isTrue);

      final cleaned = await admin.executeTempCacheCleanup(
        tempDirOverride: cacheDir,
      );
      expect(cleaned, greaterThanOrEqualTo(1));

      final catReqUid = await admin.requestCatalogChange(
        moduleKey: 'sales',
        desiredEnabled: true,
        reason: 'Confirm sales module enabled for seasonal counter',
      );
      expect(catReqUid, startsWith('catreq:'));

      // Verify clean SQLite FK integrity after all operations
      final fkViolations = await fx.raw.rawQuery('PRAGMA foreign_key_check');
      expect(fkViolations, isEmpty);
    },
  );

  test(
    'Administration fail-closed gating blocks disabled keys without cascading crashes',
    () async {
      final fx = await _seedAdminFixture(
        disabledKeys: const [
          AdminFunctionKeys.overviewOpen,
          AdminFunctionKeys.dataManagementDownloadTemplate,
          AdminFunctionKeys.dataManagementValidateImport,
          AdminFunctionKeys.dataManagementConfirmLocalImport,
          AdminFunctionKeys.dataManagementExportBusinessData,
          AdminFunctionKeys.dataManagementDataQualityReview,
          AdminFunctionKeys.dataManagementV2OnboardingMapping,
          AdminFunctionKeys.accessSecurityRolePermissionMatrix,
          AdminFunctionKeys.accessSecurityAccessDeniedFeedback,
          AdminFunctionKeys.accessSecurityAuditLogView,
          AdminFunctionKeys.accessSecuritySessionTimeoutPolicy,
          AdminFunctionKeys.licenseDevicesPlanSummary,
          AdminFunctionKeys.licenseDevicesDeviceList,
          AdminFunctionKeys.licenseDevicesDeviceUserMapping,
          AdminFunctionKeys.licenseDevicesActivationHealth,
          AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
          AdminFunctionKeys.businessSettingsTaxDefaults,
          AdminFunctionKeys.backupSyncBusinessSyncQueue,
          AdminFunctionKeys.backupSyncSystemSyncStatus,
          AdminFunctionKeys.backupSyncConflictReview,
          AdminFunctionKeys.backupSyncRetryBusinessSync,
          AdminFunctionKeys.systemMaintenanceAppHealth,
          AdminFunctionKeys.systemMaintenanceModuleCatalogStatus,
          AdminFunctionKeys.systemMaintenanceFeatureCatalogStatus,
          AdminFunctionKeys.systemMaintenanceUpdateAvailability,
          AdminFunctionKeys.systemMaintenanceSafeCacheCleanup,
        ],
      );
      final admin = AdministrationService(
        fx.db,
        stepUpAuthenticator: (_) async => true,
      );
      final importer = DataImportService(fx.db);

      // Direct blocked calls MUST throw AdminAccessDeniedException
      await expectLater(
        admin.loadOverviewSnapshot(),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        importer.downloadTemplateBytes(bulk: false, type: ImportType.products),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        importer.validateImportFile(
          'blocked.csv',
          Uint8List.fromList(utf8.encode('code,name\n')),
          csvType: ImportType.products,
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.exportDataset(ImportType.products, asExcel: false),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.scanDataQuality(),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.loadV2OnboardingStatus(),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.saveSessionSecurityPolicy(
          const AdminSessionSecurityPolicy(inactivityMinutes: 15),
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.requestLicenseRotation(reason: 'Blocked'),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.saveBusinessSettings(
          const AdminBusinessSettings(),
          functionKey: AdminFunctionKeys.businessSettingsTaxDefaults,
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.retryBusinessSync(),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.executeTempCacheCleanup(tempDirOverride: fx.tempDir),
        throwsA(isA<AdminAccessDeniedException>()),
      );

      // Parent submodule snapshots MUST still load gracefully (no crash!) when child keys are disabled
      final secSnap = await admin.loadAccessSecuritySnapshot();
      expect(secSnap['can_role_matrix'], isFalse);
      expect(secSnap['can_access_denied_feedback'], isFalse);
      expect((secSnap['audit_logs'] as List), isEmpty);

      final licSnap = await admin.loadLicenseDevicesSnapshot();
      expect(licSnap['plan'], isNull);
      expect((licSnap['devices'] as List), isEmpty);
      expect((licSnap['users'] as List), isEmpty);

      final backupSnap = await admin.loadBackupSyncSnapshot(
        backupDirOverride: fx.tempDir,
      );
      expect(backupSnap['can_queue'], isFalse);
      expect(backupSnap['can_conflicts'], isFalse);
      expect(backupSnap['can_system_sync'], isFalse);
      expect(backupSnap['can_retry_sync'], isFalse);

      final maintSnap = await admin.loadSystemMaintenanceSnapshot(
        backupDirOverride: fx.tempDir,
        tempDirOverride: fx.tempDir,
      );
      expect(maintSnap['can_app_health'], isFalse);
      expect(maintSnap['integrity'], isNull);
      expect((maintSnap['modules'] as List), isEmpty);
      expect((maintSnap['features'] as List), isEmpty);
    },
  );

  test(
    'Employee on non-owner device enforces strict Administration role boundaries',
    () async {
      final fx = await _seedAdminFixture(
        actorUserId: 2,
        deviceId: 92,
        designatedOwnerDeviceId: 91,
      );
      final admin = AdministrationService(
        fx.db,
        stepUpAuthenticator: (_) async => true,
      );
      final importer = DataImportService(fx.db);

      final policy = await admin.loadPolicy();
      expect(policy.actor.isOwner, isFalse);
      expect(policy.actor.isManagerOrOwner, isFalse);
      expect(policy.actor.isOwnerDevice, isFalse);

      // Read-only views succeed when entitled
      expect((await admin.loadOverviewSnapshot())['activated'], isTrue);
      expect((await admin.loadAccessSecuritySnapshot())['activated'], isTrue);
      expect((await admin.loadLicenseDevicesSnapshot())['activated'], isTrue);
      expect(
        (await admin.loadBackupSyncSnapshot(backupDirOverride: fx.tempDir))['activated'],
        isTrue,
      );
      expect(
        (await admin.loadSystemMaintenanceSnapshot(
          backupDirOverride: fx.tempDir,
          tempDirOverride: fx.tempDir,
        ))['activated'],
        isTrue,
      );

      // Privileged writes MUST be denied for employee / non-owner device
      expect(await importer.accessError(), isNotNull);
      await expectLater(
        admin.saveSessionSecurityPolicy(
          const AdminSessionSecurityPolicy(inactivityMinutes: 15),
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.submitRolePermissionPolicyRequest(
          targetRole: 'EMPLOYEE',
          requestedGrants: const {'sales.billing.open': true},
          reason: 'Unauthorized change',
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.requestPrepareStaffDevice(
          deviceLabel: 'Rogue Device',
          platform: 'android',
          staffUserId: 2,
          roleCode: 'EMPLOYEE',
          allowedModules: const ['sales'],
          reason: 'Unauthorized',
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.saveBusinessSettings(
          const AdminBusinessSettings(),
          functionKey: AdminFunctionKeys.businessSettingsTaxDefaults,
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.retryBusinessSync(),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.executeTempCacheCleanup(tempDirOverride: fx.tempDir),
        throwsA(isA<AdminAccessDeniedException>()),
      );
      await expectLater(
        admin.requestCatalogChange(
          moduleKey: 'sales',
          desiredEnabled: false,
          reason: 'Unauthorized',
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );
    },
  );
}
