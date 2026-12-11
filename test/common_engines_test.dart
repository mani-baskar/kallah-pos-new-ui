import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app_kallah_pos/core/common/barcode/barcode_engine.dart';
import 'package:app_kallah_pos/core/common/image_process/image_process_engine.dart';
import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/common/print/print_engine.dart';
import 'package:app_kallah_pos/core/common/scan/scan_engine.dart';
import 'package:app_kallah_pos/core/common/sync/business_transaction/business_transaction_engine.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/branches/branches_service.dart';
import 'package:app_kallah_pos/features/cash/cash_service.dart';
import 'package:app_kallah_pos/features/credit_dues/credit_dues_service.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:app_kallah_pos/features/employees/employees_service.dart';
import 'package:app_kallah_pos/features/expenses/expenses_service.dart';
import 'package:app_kallah_pos/features/inventory/inventory_service.dart';
import 'package:app_kallah_pos/features/purchase/purchase_service.dart';
import 'package:app_kallah_pos/features/returns/returns_service.dart';
import 'package:app_kallah_pos/features/suppliers/suppliers_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Code formats validate checksums and generate printable labels',
    () async {
      BarcodeEngine.validate('000123', CodeFormat.code128);
      BarcodeEngine.validate('4006381333931', CodeFormat.ean13);
      expect(
        () => BarcodeEngine.validate('4006381333932', CodeFormat.ean13),
        throwsFormatException,
      );
      expect(
        () => BarcodeEngine.validate('abc\n123', CodeFormat.qr),
        throwsFormatException,
      );
      final pdf = await BarcodeEngine.labelPdf(
        value: '000123',
        title: 'Tea',
        copies: 2,
      );
      PrintEngine.validatePdf(pdf);
      final multilingual = await PrintEngine.tablePdf(
        title: 'விற்பனை',
        headers: ['Item', 'Amount'],
        rows: [
          ['தேநீர்', 'INR 10.00'],
        ],
      );
      PrintEngine.validatePdf(multilingual);
      expect(ScanEngine.normalize('000123\r\n'), '000123');
      expect(() => ScanEngine.normalize('abc\u0000def'), throwsFormatException);
      expect(
        ModuleFoundation.parsePaise('90071992547409.91'),
        9007199254740991,
      );
      expect(() => ModuleFoundation.parsePaise('1.005'), throwsFormatException);
      expect(ModuleFoundation.parseMilli('0.001'), 1);
    },
  );

  test(
    'Invalid replacement preserves image and distinct UIDs have distinct media',
    () async {
      final root = await Directory.systemTemp.createTemp('kallah_image_check_');
      addTearDown(() => root.delete(recursive: true));
      final engine = ImageProcessEngine(documentsDirectory: () async => root);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawColor(const ui.Color(0xffee3322), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(2, 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data!.buffer.asUint8List();
      image.dispose();
      picture.dispose();
      final first = await engine.processBytes(
        entityKind: 'product',
        entityUid: 'a:b',
        bytes: bytes,
        extension: 'png',
      );
      final other = await engine.processBytes(
        entityKind: 'product',
        entityUid: 'a_b',
        bytes: bytes,
        extension: 'png',
      );
      expect(first.originalPath, isNot(other.originalPath));
      await expectLater(
        engine.processBytes(
          entityKind: 'product',
          entityUid: 'a:b',
          bytes: base64Decode('AQID'),
          extension: 'png',
        ),
        throwsA(anything),
      );
      final resolved = await engine.resolveExisting(
        entityKind: 'product',
        entityUid: 'a:b',
        forceRefresh: true,
      );
      expect(resolved?.originalPath, first.originalPath);
      expect(await File(first.originalPath).readAsBytes(), bytes);
      final repeated = await engine.processBytes(
        entityKind: 'product',
        entityUid: 'a:b',
        bytes: bytes,
        extension: 'png',
      );
      // Identical content reuses the retained offline history revision.
      expect(repeated.originalPath, first.originalPath);
      expect(await File(first.originalPath).readAsBytes(), bytes);
      expect((await engine.listLocalHistory(entityKind: 'product', entityUid: 'a:b')).length, 1);
    },
  );

  test(
    'Shared writes use real schema and parent denial overrides explicit grants',
    () async {
      sqfliteFfiInit();
      final db = AppDatabase(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
        databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
        tenantUid: 'T',
        branchUid: 'B',
        deviceId: 41,
        userId: 1,
      );
      addTearDown(db.close);
      await db.upsertHostedBranch(
        hostedTenantUid: 'T',
        hostedBranchUid: 'B',
        hostedBranchCode: 'B',
        hostedBranchName: 'Branch',
        hostedBusinessType: 'retail',
      );
      await db.applySystemRoster(
        devices: [
          {
            'device_id': 41,
            'label': 'Terminal',
            'platform': 'windows',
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
          {'module_key': 'sales', 'enabled': true},
        ],
        features: [
          {
            'module_key': 'sales',
            'feature_key': 'sales.billing.post_bill',
            'enabled': true,
          },
        ],
        assetModules: [],
      );
      final foundation = ModuleFoundation(db, moduleCode: 'sales');
      final policy = await foundation.loadPolicy();
      expect(policy.branchName, 'Branch');
      expect(policy.can('sales.billing.post_bill'), isTrue);
      expect(policy.can('sales.history.share_whatsapp_pdf'), isFalse);
      expect(
        policy.resolveLeaseFunction(
          'sales.billing.post_bill',
          'sales_document',
        ),
        isNull,
      );
      Future<void> save() => foundation.commitEnvelope<void>(
        canonicalKey: 'sales.billing.post_bill',
        domain: 'sales_document',
        aggregateUid: 'party',
        auditAction: 'TEST_WRITE',
        commandBody: {'value': 1},
        writeLocal: (txn, policy) async {
          await txn.insert('mst_parties', {
            'party_uid': 'party',
            'tenant_uid': 'T',
            'branch_id': policy.branchId,
            'party_type': 'CUSTOMER',
            'party_name': 'Customer',
          });
        },
      );
      await save();
      final opened = await db.open();
      final outbox = (await opened.query('syn_replica_commands')).single;
      expect(outbox['local_seq'], 1);
      expect(outbox['function_key'], 'sales.billing.post_bill');
      expect(outbox['state'], 'HELD');
      expect(outbox['request_hash'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(await db.pendingPush(), isEmpty);
      await expectLater(save(), throwsA(anything));
      expect(await opened.query('syn_replica_commands'), hasLength(1));
      expect(await opened.query('sys_audit_events'), hasLength(1));
      final branch = (await opened.query('org_branches')).single['branch_id'];
      final module = (await opened.query('app_modules')).single['module_id'];
      await opened.insert('app_features', {
        'feature_uid': 'parent-denied',
        'module_id': module,
        'branch_id': branch,
        'feature_key': 'sales.billing',
        'enabled': 0,
      });
      expect(
        (await foundation.loadPolicy()).can('sales.billing.post_bill'),
        isFalse,
      );
      await opened.update(
        'org_users',
        {'status': 'DISABLED'},
        where: 'user_id=?',
        whereArgs: [1],
      );
      expect((await foundation.loadPolicy()).accessError, isNotNull);
    },
  );
  test(
    'Relationship and expense registries match the approved owner catalog',
    () {
      final catalog = File('.ai/Function Backend & Database Mapping.md')
          .readAsStringSync();
      for (final entry in {
        'customers': CustomersFunctionKeys.all,
        'suppliers': SuppliersFunctionKeys.all,
        'expenses': ExpensesFunctionKeys.all,
      }.entries) {
        final quote = String.fromCharCode(96);
        final expected = RegExp(
          '$quote(${entry.key}'
          r'\.[a-z_]+\.[a-z_]+)'
          '$quote',
        ).allMatches(catalog).map((m) => m.group(1)!).toSet();
        expect(entry.value.toSet(), expected, reason: entry.key);
        expect(entry.value.length, expected.length);
      }
    },
  );

  test(
    'Customer lifecycle, corrections and denied reads stay branch scoped',
    () async {
      final f = await _relationshipFixture();
      final service = CustomersService(f.db);
      final id = await service.saveCustomer(
        name: 'Customer',
        phone: '98765 43210',
        newPartyUid: 'C',
      );
      expect((await service.load()).customers.single['phone'], '+919876543210');
      await f.raw.update(
        'mst_parties',
        {'party_type': 'BOTH'},
        where: 'party_id=?',
        whereArgs: [id],
      );
      final original = (await f.raw.query(
        'mst_parties',
        where: 'party_id=?',
        whereArgs: [id],
      )).single;
      await service.saveCustomer(
        partyId: id,
        name: 'Customer Updated',
        phone: '+91 98765 43210',
        expectedRowVersion: original['row_version'] as int,
      );
      expect((await service.load()).customers.single['party_type'], 'BOTH');
      await expectLater(
        service.saveCustomer(
          partyId: id,
          name: 'Stale',
          phone: '9876543210',
          expectedRowVersion: original['row_version'] as int,
        ),
        throwsStateError,
      );
      await expectLater(
        service.saveCustomer(name: 'Duplicate', phone: '9876543210'),
        throwsStateError,
      );
      await f.raw.insert('mst_parties', {
        'party_uid': 'OTHER-C',
        'tenant_uid': 'T',
        'branch_id': f.otherBranch,
        'party_type': 'CUSTOMER',
        'party_name': 'Private',
        'phone': '9000000000',
      });
      final other = (await f.raw.query(
        'mst_parties',
        where: 'party_uid=?',
        whereArgs: ['OTHER-C'],
      )).single;
      await expectLater(
        service.saveCustomer(
          partyId: other['party_id'] as int,
          name: 'Cross branch',
        ),
        throwsStateError,
      );
      await expectLater(
        service.logInteraction(
          partyUid: 'OTHER-C',
          kind: 'FEEDBACK',
          summary: 'Invalid',
        ),
        throwsStateError,
      );
      await expectLater(
        service.logInteraction(
          partyUid: 'C',
          kind: 'FEEDBACK',
          summary: 'Invalid rating',
          rating: 6,
        ),
        throwsFormatException,
      );
      await service.logInteraction(
        partyUid: 'C',
        kind: 'FEEDBACK',
        summary: 'Good service',
        rating: 5,
      );
      await service.saveGroup(groupName: 'VIP');
      await expectLater(
        service.saveGroup(groupName: ' vip '),
        throwsStateError,
      );
      await service.postRewardPoints(
        partyUid: 'C',
        pointsDelta: 10,
        reason: 'Reviewed correction',
        requestUid: 'ADJ',
      );
      await expectLater(
        service.postRewardPoints(
          partyUid: 'C',
          pointsDelta: 10,
          reason: 'Retry',
          requestUid: 'ADJ',
        ),
        throwsStateError,
      );
      await expectLater(
        service.postRewardPoints(
          partyUid: 'C',
          pointsDelta: -11,
          reason: 'Too much',
        ),
        throwsStateError,
      );
      await service.postRewardPoints(
        partyUid: 'C',
        pointsDelta: -3,
        reason: 'Correction',
      );
      final loaded = await service.load();
      expect(loaded.customers, hasLength(1));
      expect(loaded.customerCount, 1);
      expect(loaded.totalLoyaltyPoints, 7);
      expect(loaded.interactions.single['score'], 5);
      final command = (await f.raw.query(
        'syn_replica_commands',
        where: 'function_key=?',
        whereArgs: [CustomersFunctionKeys.recordCustomerFeedback],
      )).single;
      final row =
          ((jsonDecode(command['command_body'] as String) as Map)['fields']
                  as Map)['row']
              as Map;
      expect(row['actor_uid'], '1');
      await _deny(f.raw, 'customers.customer_directory');
      await _deny(f.raw, 'customers.feedback_insights');
      final denied = await service.load();
      expect(denied.customers, isEmpty);
      expect(denied.interactions, isEmpty);
      await expectLater(service.saveCustomer(name: 'Denied'), throwsStateError);
      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test('Supplier offers validate parents, dates, composite permissions and credit owner gates', () async {
    final f = await _relationshipFixture();
    final supplier = SuppliersService(f.db);
    await supplier.saveSupplier(name: 'Supplier', newPartyUid: 'S');
    final unit = await f.raw.insert('mst_units', {
      'unit_uid': 'U',
      'unit_code': 'PCS',
      'unit_name': 'Pieces',
    });
    final item = await f.raw.insert('mst_items', {
      'item_uid': 'I',
      'tenant_uid': 'T',
      'item_code': 'I',
      'item_type': 'PRODUCT',
      'item_name': 'Item',
      'unit_id': unit,
    });
    final hiddenItem = await f.raw.insert('mst_items', {
      'item_uid': 'HIDDEN',
      'tenant_uid': 'T',
      'item_code': 'HIDDEN',
      'item_type': 'PRODUCT',
      'item_name': 'Not assigned',
      'unit_id': unit,
    });
    expect(hiddenItem, isNot(item));
    await f.raw.insert('mst_branch_items', {
      'branch_item_uid': 'BI',
      'branch_id': f.branch,
      'item_id': item,
    });
    await expectLater(
      supplier.saveCatalogOffer(
        supplierUid: 'S',
        itemUid: 'HIDDEN',
        unitPricePaise: 500,
      ),
      throwsStateError,
    );
    await expectLater(
      supplier.saveCatalogOffer(
        supplierUid: 'S',
        itemUid: 'I',
        unitPricePaise: 500,
        minMilli: 0,
      ),
      throwsFormatException,
    );
    await supplier.saveCatalogOffer(
      supplierUid: 'S',
      itemUid: 'I',
      unitPricePaise: 500,
    );
    final loaded = await supplier.load();
    expect(loaded.catalogLines, hasLength(1));
    expect(loaded.catalogLines.single['valid_from_ms'], isA<int>());
    expect(loaded.items, hasLength(1));
    await f.raw.insert('crd_obligations', {
      'branch_id': f.branch,
      'record_uid': 'O',
      'party_uid': 'S',
      'side': 'PAYABLE',
      'source_kind': 'PURCHASE',
      'source_uid': 'INV',
      'principal_paise': 10000,
      'issue_ms': 1,
      'currency': 'INR',
      'state': 'OPEN',
      'modified_at_ms': 1,
    });
    for (final leg in [('APPLY', 3000), ('REVERSE', 500)]) {
      await f.raw.insert('crd_allocations', {
        'branch_id': f.branch,
        'record_uid': leg.$1,
        'obligation_uid': 'O',
        'evidence_kind': 'PAYMENT',
        'evidence_uid': leg.$1,
        'leg_no': 1,
        'amount_paise': leg.$2,
        'direction': leg.$1,
        'effective_ms': 1,
        'modified_at_ms': 1,
      });
    }
    expect((await supplier.load()).totalPayablePaise, 7500);
    await _deny(f.raw, 'credit.supplier_dues');
    expect((await supplier.load()).creditAvailable, isFalse);
    expect((await supplier.load()).payables, isEmpty);
    await _deny(f.raw, SuppliersFunctionKeys.supplierPrice);
    await expectLater(
      supplier.saveCatalogOffer(
        supplierUid: 'S',
        itemUid: 'I',
        unitPricePaise: 100,
      ),
      throwsStateError,
    );
    expect(await f.raw.query('sup_catalog_lines'), hasLength(1));
    await _deny(f.raw, 'suppliers.supplier_directory');
    expect((await supplier.load()).suppliers, isEmpty);
    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Expense draft, independent approval and recognition never confirm a payment', () async {
    final f = await _relationshipFixture();
    final service = ExpensesService(f.db);
    await service.saveBudget(categoryName: 'Rent', limitPaise: 50000);
    await expectLater(
      service.saveBudget(categoryName: ' rent ', limitPaise: 10000),
      throwsStateError,
    );
    await expectLater(
      service.saveExpense(
        categoryName: 'Stock purchase',
        sourceKind: 'PURCHASE',
        amountPaise: 10000,
      ),
      throwsFormatException,
    );
    await service.saveExpense(
      categoryName: 'Rent',
      amountPaise: 12000,
      method: 'UPI',
      expenseUid: 'E',
    );
    expect((await service.load()).totalPaise, 0);
    expect(await f.raw.query('fin_payments'), isEmpty);
    final request = (await service.load()).approvals.single;
    await expectLater(
      service.reviewExpense(
        requestUid: request['record_uid'] as String,
        expectedVersion: 1,
        approve: true,
        reason: 'Self approve',
      ),
      throwsStateError,
    );
    await expectLater(service.recognizeExpense('E'), throwsStateError);
    final reviewer = ExpensesService(f.reviewer);
    await reviewer.reviewExpense(
      requestUid: request['record_uid'] as String,
      expectedVersion: 1,
      approve: true,
      reason: 'Verified operating bill',
    );
    await expectLater(
      reviewer.reviewExpense(
        requestUid: request['record_uid'] as String,
        expectedVersion: 1,
        approve: true,
        reason: 'Repeated approval',
      ),
      throwsStateError,
    );
    await service.recognizeExpense('E');
    await expectLater(service.recognizeExpense('E'), throwsStateError);
    final loaded = await service.load();
    expect(loaded.totalPaise, 12000);
    expect(loaded.budgets.single['actual_paise'], 12000);
    expect(loaded.expenses.single['status'], 'POSTED');
    expect(await f.raw.query('fin_payments'), isEmpty);
    expect(await f.raw.query('fin_cash_entries'), isEmpty);
    final before = (await f.raw.query('syn_replica_commands')).length;
    await f.raw.execute(
      "CREATE TRIGGER fail_expense_audit BEFORE INSERT ON sys_audit_events "
      "WHEN NEW.action='CREATE_EXPENSE_DRAFT' BEGIN SELECT RAISE(ABORT,'test rollback'); END",
    );
    await expectLater(
      service.saveExpense(
        categoryName: 'Rent',
        amountPaise: 500,
        expenseUid: 'ROLLBACK',
      ),
      throwsA(anything),
    );
    expect(
      await f.raw.query(
        'fin_expenses',
        where: 'expense_uid=?',
        whereArgs: ['ROLLBACK'],
      ),
      isEmpty,
    );
    expect(
      await f.raw.query(
        'ops_work_items',
        where: 'source_uid=?',
        whereArgs: ['ROLLBACK'],
      ),
      isEmpty,
    );
    expect(await f.raw.query('syn_replica_commands'), hasLength(before));
    await f.raw.execute('DROP TRIGGER fail_expense_audit');
    await _deny(f.raw, 'expenses.expense_entry');
    await expectLater(
      service.saveExpense(categoryName: 'Rent', amountPaise: 500),
      throwsStateError,
    );
    expect((await service.load()).expenses, isEmpty);
    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    final path = f.db.databasePath;
    await f.reviewer.close();
    await f.db.close();
    final reopened = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path,
      databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
      tenantUid: 'T',
      branchUid: 'B',
      deviceId: 41,
      userId: 1,
    );
    final reopenedRaw = await reopened.open();
    expect(
      await reopenedRaw.query(
        'syn_queue',
        where:
            "table_name='fin_expenses' AND record_uid='E' AND direction='PUSH'",
      ),
      isEmpty,
    );
    expect(
      await reopenedRaw.query(
        'syn_replica_commands',
        where: "aggregate_uid='E' AND state='HELD'",
      ),
      hasLength(2),
    );
    await reopened.close();
  });
  test(
    'Selected replica domains use v7 columns and reject cross-branch mutation',
    () async {
      final f = await _relationshipFixture();
      await SuppliersService(f.db)
          .saveSupplier(name: 'Supplier', newPartyUid: 'S');
      Future<void> apply(
        String uid,
        String table,
        Map<String, Object?> row, {
        String domain = 'supplier',
        String tenant = 'T',
        String branch = 'B',
      }) => f.db.transaction(
        (txn) => ModuleDomainAdapter.apply(txn, f.branch, (
          sequence: 1,
          domain: domain,
          branchUid: branch,
          tenantUid: tenant,
          aggregateUid: uid,
          baseRevision: 0,
          revision: 1,
          aggregate: {'table': table, 'row': row},
        )),
      );
      await apply('S', 'mst_parties', {'party_name': 'Received Supplier'});
      expect(
        (await SuppliersService(f.db).load()).suppliers.single['party_name'],
        'Received Supplier',
      );
      await f.raw.insert('mst_parties', {
        'party_uid': 'OTHER-S',
        'tenant_uid': 'T',
        'branch_id': f.otherBranch,
        'party_type': 'SUPPLIER',
        'party_name': 'Private',
      });
      await expectLater(
        apply('OTHER-S', 'mst_parties', {'party_name': 'Overwrite'}),
        throwsStateError,
      );
      await expectLater(
        apply('S', 'mst_parties', {'party_name': 'Wrong tenant'}, tenant: 'X'),
        throwsStateError,
      );
      await expectLater(
        apply('S', 'mst_parties', {'party_id': 100, 'party_name': 'Local ID'}),
        throwsFormatException,
      );
      await apply('REMOTE-E', 'fin_expenses', {
        'expense_no': 'REMOTE',
        'category_name': 'Rent',
        'amount_paise': 500,
        'status': 'POSTED',
        'occurred_at_ms': 1,
      }, domain: 'expense_entry');
      await expectLater(
        apply('REMOTE-E', 'fin_expenses', {
          'amount_paise': 100,
        }, domain: 'expense_entry'),
        throwsStateError,
      );
      expect(
        (await f.raw.query(
          'fin_expenses',
          where: 'expense_uid=?',
          whereArgs: ['REMOTE-E'],
        )).single['amount_paise'],
        500,
      );
      await expectLater(
        apply('BAD', 'fin_payments', {
          'amount_paise': 100,
        }, domain: 'expense_entry'),
        throwsA(isA<ReplicaHold>()),
      );
      expect(await f.raw.query('fin_payments'), isEmpty);
      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'Remaining six operational registries match the approved owner catalog',
    () {
      final catalog = File('.ai/Function Backend & Database Mapping.md')
          .readAsStringSync();
      for (final entry in {
        'branches': BranchesFunctionKeys.all,
        'cash': CashFunctionKeys.all,
        'employees': EmployeesFunctionKeys.all,
        'purchase': PurchaseFunctionKeys.all,
        'returns': ReturnsFunctionKeys.all,
        'credit': CreditDuesFunctionKeys.all,
      }.entries) {
        final quote = String.fromCharCode(96);
        final expected = RegExp(
          '$quote(${entry.key}'
          r'\.[a-z0-9_]+\.[a-z0-9_]+)'
          '$quote',
        ).allMatches(catalog).map((m) => m.group(1)!).toSet();
        expect(entry.value.toSet(), expected, reason: entry.key);
        expect(entry.value.length, expected.length);
      }
    },
  );

  test('Branches stays read-only for current branch and Cash enforces sealed-count variance review', () async {
    final f = await _operationalFixture();
    final branches = BranchesService(f.db);
    final bSnap = await branches.load();
    expect(bSnap.branches, hasLength(1));
    expect(bSnap.branches.single['branch_uid'], 'B');
    expect(bSnap.staffCount, 2);
    await expectLater(
      branches.createTransferRequest(
        targetBranchCode: 'OTHER',
        notes: 'Direct',
      ),
      throwsUnsupportedError,
    );

    final cash = CashService(f.db);
    final reviewerCash = CashService(f.reviewer);
    await cash.openRegister(openingPaise: 100000, sessionUid: 'CS-1');
    await expectLater(cash.openRegister(openingPaise: 50000), throwsStateError);
    await cash.postCashEntry(
      direction: 'IN',
      entryKind: 'CASH_IN',
      amountPaise: 20000,
      notes: 'Float top up',
      requestUid: 'CE-1',
    );
    await expectLater(
      cash.postCashEntry(
        direction: 'OUT',
        entryKind: 'CASH_OUT',
        amountPaise: 500000,
        notes: 'Overdraw',
      ),
      throwsStateError,
    );
    final open = (await cash.load()).openSession!;
    expect((await cash.load()).drawerBalancePaise, 120000);
    // Close with variance (1100 vs expected 1200) -> freezes drawer for independent review.
    await cash.closeRegister(
      sessionId: ModuleFoundation.number(open['cash_session_id']),
      sessionUid: 'CS-1',
      closingPaise: 110000,
      denominationCounts: {50000: 2, 10000: 1},
    );
    final frozenSnap = await cash.load();
    expect(frozenSnap.countFrozen, isTrue);
    expect(frozenSnap.pendingCounts, hasLength(1));
    await expectLater(
      cash.postCashEntry(
        direction: 'IN',
        entryKind: 'CASH_IN',
        amountPaise: 1000,
        notes: 'Blocked while frozen',
      ),
      throwsStateError,
    );
    final countReq = frozenSnap.pendingCounts.single;
    // Self-approval blocked.
    await expectLater(
      cash.approveVariance(
        countReq['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(countReq['record_version']),
        reason: 'Self approve',
      ),
      throwsStateError,
    );
    await reviewerCash.approveVariance(
      countReq['record_uid'] as String,
      expectedVersion: ModuleFoundation.number(countReq['record_version']),
      reason: 'Verified physical drawer count',
    );
    final closedSnap = await cash.load();
    expect(closedSnap.openSession, isNull);
    expect(closedSnap.countFrozen, isFalse);
    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Employees enforces branch roster, attendance pairs, leave overlap and independent payroll finalize', () async {
    final f = await _operationalFixture();
    final emp = EmployeesService(f.db);
    final reviewerEmp = EmployeesService(f.reviewer);
    final snap = await emp.load();
    expect(snap.staffCount, 2);
    final staffUid = snap.users.first['user_uid'] as String;
    await emp.recordPunch(staffUid: staffUid, punchKind: 'IN');
    await expectLater(
      emp.recordPunch(staffUid: staffUid, punchKind: 'IN'),
      throwsStateError,
    );
    await emp.recordPunch(staffUid: staffUid, punchKind: 'OUT');
    await expectLater(
      emp.recordPunch(staffUid: staffUid, punchKind: 'OUT'),
      throwsStateError,
    );
    final start = DateTime.now().millisecondsSinceEpoch;
    await emp.applyLeave(
      staffUid: staffUid,
      leaveKind: 'CASUAL',
      reason: 'Family event',
      startMs: start,
      endMs: start + 86400000,
    );
    await expectLater(
      emp.applyLeave(
        staffUid: staffUid,
        leaveKind: 'CASUAL',
        reason: 'Overlap',
        startMs: start + 1000,
        endMs: start + 86400000,
      ),
      throwsStateError,
    );
    await emp.postSalaryLine(
      staffUid: staffUid,
      amountPaise: 1500000,
      payKind: 'SALARY',
    );
    final draft = (await emp.load()).payLines.single;
    expect(draft['state'], 'DRAFT');
    await expectLater(
      emp.finalizeSalaryLine(
        draft['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(draft['record_version']),
        reason: 'Self finalize',
      ),
      throwsStateError,
    );
    await reviewerEmp.finalizeSalaryLine(
      draft['record_uid'] as String,
      expectedVersion: ModuleFoundation.number(draft['record_version']),
      reason: 'Approved monthly payroll',
    );
    expect((await emp.load()).payLines.single['state'], 'POSTED');
    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Purchase PO -> GRN inspect adds stock once -> Invoice approval creates Credit payable', () async {
    final f = await _operationalFixture();
    final supId = await SuppliersService(f.db)
        .saveSupplier(name: 'Flour Mill', newPartyUid: 'SUP-1');
    final unit = await f.raw.insert('mst_units', {
      'unit_uid': 'U-KG',
      'unit_code': 'KG',
      'unit_name': 'Kilogram',
      'decimal_precision': 3,
    });
    final itemId = await f.raw.insert('mst_items', {
      'item_uid': 'ITEM-1',
      'tenant_uid': 'T',
      'item_code': 'PRD001',
      'item_type': 'PRODUCT',
      'item_name': 'Maida',
      'unit_id': unit,
    });
    await f.raw.insert('mst_branch_items', {
      'branch_item_uid': 'BI-1',
      'branch_id': f.branch,
      'item_id': itemId,
      'selling_price_paise': 6000,
      'cost_price_paise': 4000,
    });

    final pur = PurchaseService(f.db);
    final reviewerPur = PurchaseService(f.reviewer);
    await pur.createPurchaseOrder(
      supplierUid: 'SUP-1',
      notes: 'Weekly flour order',
    );
    await expectLater(
      pur.postPurchaseReceipt(
        supplierId: supId,
        itemId: itemId,
        qtyMilli: 10000,
        unitCostPaise: 4000,
        createPayable: true,
      ),
      throwsStateError,
    );
    await pur.postPurchaseReceipt(
      supplierId: supId,
      itemId: itemId,
      qtyMilli: 10000,
      unitCostPaise: 4000,
      receiptUid: 'GRN-1',
    );
    // Stock is NOT added until physical inspection approval.
    expect(await f.raw.query('inv_stock_movements'), isEmpty);
    await reviewerPur.approveReceipt(
      'GRN-1',
      expectedVersion: 1,
      physicallyReceived: true,
      reason: 'Weighed 10kg on scale',
    );
    final movesAfterGrn = await f.raw.query('inv_stock_movements');
    expect(movesAfterGrn, hasLength(1));
    expect(movesAfterGrn.single['qty_delta_milli'], 10000);
    expect(await f.raw.query('inv_stock_cost_entries'), hasLength(1));

    await pur.captureInvoice('GRN-1', supplierBillNumber: 'MILL-INV-101');
    final invDraft = (await pur.load()).purchases.single;
    expect(invDraft['status'], 'DRAFT');
    await reviewerPur.approveInvoice(
      invDraft['purchase_uid'] as String,
      expectedVersion: ModuleFoundation.number(invDraft['row_version']),
      reason: 'Matched supplier bill against GRN',
    );
    // Stock must NOT double-add on invoice approval; Credit payable created.
    expect(await f.raw.query('inv_stock_movements'), hasLength(1));
    final payables = (await CreditDuesService(f.db).load()).payables;
    expect(payables, hasLength(1));
    expect(payables.single['principal_paise'], 40000);
    expect(payables.single['outstanding_paise'], 40000);
    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Returns quote -> approve -> sellable restock & Credit preserves principal across allocations', () async {
    final f = await _operationalFixture();
    final custId = await CustomersService(f.db)
        .saveCustomer(name: 'Walkin Customer', newPartyUid: 'CUST-1');
    final unit = await f.raw.insert('mst_units', {
      'unit_uid': 'U-PCS',
      'unit_code': 'PCS',
      'unit_name': 'Piece',
      'decimal_precision': 0,
    });
    final itemId = await f.raw.insert('mst_items', {
      'item_uid': 'ITEM-R',
      'tenant_uid': 'T',
      'item_code': 'PRD002',
      'item_type': 'PRODUCT',
      'item_name': 'Cake Box',
      'unit_id': unit,
    });
    await f.raw.insert('mst_branch_items', {
      'branch_item_uid': 'BI-R',
      'branch_id': f.branch,
      'item_id': itemId,
      'selling_price_paise': 25000,
      'cost_price_paise': 15000,
    });
    final now = DateTime.now().millisecondsSinceEpoch;
    final saleId = await f.raw.insert('pos_sales', {
      'sale_uid': 'SALE-1',
      'branch_id': f.branch,
      'customer_id': custId,
      'sale_no': 'POS-1001',
      'status': 'POSTED',
      'sub_total_paise': 50000,
      'discount_paise': 0,
      'tax_paise': 0,
      'total_paise': 50000,
      'created_at_ms': now,
      'posted_at_ms': now,
    });
    final saleLineId = await f.raw.insert('pos_sale_lines', {
      'sale_line_uid': 'SL-1',
      'sale_id': saleId,
      'line_no': 1,
      'item_id': itemId,
      'item_name_snapshot': 'Cake Box',
      'unit_code_snapshot': 'PCS',
      'qty_milli': 2000,
      'unit_price_paise': 25000,
      'discount_paise': 0,
      'tax_paise': 0,
      'line_total_paise': 50000,
    });

    // Returns flow: quote -> request -> independent approve -> sellable restock
    final ret = ReturnsService(f.db);
    final reviewerRet = ReturnsService(f.reviewer);
    final quote = await ret.quoteSaleReturn(
      saleId,
      quantities: {saleLineId: 1000},
    );
    expect(quote.single['return_value_paise'], 25000);
    await ret.postSaleReturn(
      saleId: saleId,
      refundPaise: 25000,
      method: 'CASH',
      reason: 'Wrong flavour packed',
      quantitiesBySaleLine: {saleLineId: 1000},
      requestUid: 'RET-1',
    );
    expect(await f.raw.query('fin_payments'), isEmpty);
    expect(await f.raw.query('inv_stock_movements'), isEmpty);
    await reviewerRet.reviewReturn(
      'RET-1',
      approve: true,
      expectedVersion: 1,
      reason: 'Approved return',
    );
    expect(await f.raw.query('inv_stock_movements'), isEmpty);
    await reviewerRet.inspectReturn(
      'RET-1',
      condition: 'SELLABLE',
      physicallyReceived: true,
      reason: 'Sealed box intact',
    );
    final retMoves = await f.raw.query('inv_stock_movements');
    expect(retMoves, hasLength(1));
    expect(retMoves.single['qty_delta_milli'], 1000);

    // Credit & Dues flow: capture receivable -> request collection -> allocate confirmed payment
    final credit = CreditDuesService(f.db);
    await credit.createObligation(
      partyUid: 'CUST-1',
      direction: 'RECEIVABLE',
      totalPaise: 50000,
      sourceRef: 'POS-1001',
    );
    final rec = (await credit.load()).receivables.single;
    final obUid = rec['record_uid'] as String;
    await credit.settleObligation(
      obligationUid: obUid,
      partyUid: 'CUST-1',
      direction: 'RECEIVABLE',
      amountPaise: 20000,
      method: 'CASH',
    );
    expect(
      (await credit.load()).receivables.single['outstanding_paise'],
      50000,
    );
    await f.raw.insert('fin_payments', {
      'payment_uid': 'PAY-CONF-1',
      'branch_id': f.branch,
      'sale_id': saleId,
      'method': 'CASH',
      'direction': 'IN',
      'amount_paise': 20000,
      'payment_status': 'CONFIRMED',
      'occurred_at_ms': now,
    });
    await credit.allocateConfirmedPayment(
      obligationUid: obUid,
      paymentUid: 'PAY-CONF-1',
      amountPaise: 20000,
      supplier: false,
    );
    final afterAlloc = (await credit.load()).receivables.single;
    // Original principal is preserved; outstanding reduced by allocation.
    expect(afterAlloc['principal_paise'], 50000);
    expect(afterAlloc['outstanding_paise'], 30000);
    await expectLater(
      credit.allocateConfirmedPayment(
        obligationUid: obUid,
        paymentUid: 'PAY-CONF-1',
        amountPaise: 1000,
        supplier: false,
      ),
      throwsStateError,
    );
    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Six operational replica domains enforce v7 dialects, scope and posted immutability', () async {
    final f = await _operationalFixture();
    await SuppliersService(f.db)
        .saveSupplier(name: 'Remote Supplier', newPartyUid: 'RSUP-1');
    final now = DateTime.now().millisecondsSinceEpoch;
    Future<void> apply(
      String domain,
      String uid,
      String table,
      Map<String, Object?> row, {
      String tenant = 'T',
      String branch = 'B',
      bool deleted = false,
    }) => f.db.transaction(
      (txn) => ModuleDomainAdapter.apply(txn, f.branch, (
        sequence: 1,
        domain: domain,
        branchUid: branch,
        tenantUid: tenant,
        aggregateUid: uid,
        baseRevision: 0,
        revision: 1,
        aggregate: {'table': table, 'row': row, 'deleted': deleted},
      )),
    );

    // 1. cash_register: legacy fin_cash_sessions + append-only fin_cash_entries
    await apply('cash_register', 'REM-CS', 'fin_cash_sessions', {
      'opening_paise': 10000,
      'opened_at_ms': now,
      'status': 'CLOSED',
      'closing_paise': 10000,
      'closed_at_ms': now,
    });
    await expectLater(
      apply('cash_register', 'REM-CS', 'fin_cash_sessions', {
        'closing_paise': 99999,
      }),
      throwsStateError,
    );
    await apply('cash_register', 'REM-CE', 'fin_cash_entries', {
      'session_uid': 'REM-CS',
      'source_kind': 'MANUAL',
      'source_uid': 'REM-CE',
      'leg_no': 1,
      'direction': 'IN',
      'amount_paise': 500,
      'actor_uid': '1',
      'event_ms': now,
    });
    await expectLater(
      apply('cash_register', 'REM-CE', 'fin_cash_entries', {
        'amount_paise': 999,
      }),
      throwsStateError,
    );

    // 2. purchase_document: legacy pos_purchases via supplier_uid + posted immutability
    await apply('purchase_document', 'REM-PUR', 'pos_purchases', {
      'supplier_uid': 'RSUP-1',
      'purchase_no': 'PUR-REM-1',
      'status': 'POSTED',
      'total_paise': 10000,
      'created_at_ms': now,
      'received_at_ms': now,
    });
    await expectLater(
      apply('purchase_document', 'REM-PUR', 'pos_purchases', {
        'total_paise': 1,
      }),
      throwsStateError,
    );
    // Reject transported local integer FK
    await expectLater(
      apply('purchase_document', 'BAD-PUR', 'pos_purchases', {
        'supplier_id': 1,
        'purchase_no': 'BAD',
        'created_at_ms': now,
      }),
      throwsFormatException,
    );

    // 3. credit_obligation: protects principal_paise from overwrite
    await apply('credit_obligation', 'REM-OB', 'crd_obligations', {
      'party_uid': 'RSUP-1',
      'side': 'PAYABLE',
      'source_kind': 'PURCHASE',
      'source_uid': 'REM-PUR',
      'principal_paise': 10000,
      'issue_ms': now,
      'due_ms': now,
      'original_due_ms': now,
      'currency': 'INR',
      'state': 'OPEN',
    });
    await expectLater(
      apply('credit_obligation', 'REM-OB', 'crd_obligations', {
        'principal_paise': 100,
      }),
      throwsStateError,
    );

    // 4. Cross-domain ops_work_items protection
    await expectLater(
      apply('cash_register', 'BAD-WI', 'ops_work_items', {
        'source_kind': 'PAYROLL',
        'source_uid': 'X',
        'action_code': 'FINALIZE_PAYROLL',
        'state': 'REQUESTED',
        'requested_by': '1',
      }),
      throwsFormatException,
    );

    // 5. branch_ops step_kind guard
    await apply('branch_ops', 'REM-TR', 'ops_document_steps', {
      'step_kind': 'TRANSFER',
      'state': 'OPEN',
      'document_no': 'TR-1',
      'request_key': 'transfer:REM-TR',
      'occurred_at_ms': now,
    });
    await expectLater(
      apply('branch_ops', 'BAD-PO', 'ops_document_steps', {
        'step_kind': 'PO',
        'state': 'DRAFT',
        'occurred_at_ms': now,
      }),
      throwsFormatException,
    );

    expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
    'Remaining six operational registries match the approved owner catalog',
    () {
      final catalog = File('.ai/Function Backend & Database Mapping.md')
          .readAsStringSync();
      for (final entry in {
        'branches': BranchesFunctionKeys.all,
        'cash': CashFunctionKeys.all,
        'employees': EmployeesFunctionKeys.all,
        'purchase': PurchaseFunctionKeys.all,
        'returns': ReturnsFunctionKeys.all,
        'credit': CreditDuesFunctionKeys.all,
      }.entries) {
        final quote = String.fromCharCode(96);
        final expected = RegExp(
          '$quote(${entry.key}'
          r'\.[a-z0-9_]+\.[a-z0-9_]+)'
          '$quote',
        ).allMatches(catalog).map((m) => m.group(1)!).toSet();
        expect(entry.value.toSet(), expected, reason: entry.key);
        expect(entry.value.length, expected.length);
      }
    },
  );

  test(
    'Branches stays read-only for current branch and Cash enforces sealed-count variance review',
    () async {
      final f = await _operationalFixture();
      final branches = BranchesService(f.db);
      final bSnap = await branches.load();
      expect(bSnap.branches, hasLength(1));
      expect(bSnap.branches.single['branch_uid'], 'B');
      expect(bSnap.staffCount, 2);
      await expectLater(
        branches.createTransferRequest(
          targetBranchCode: 'OTHER',
          notes: 'Direct',
        ),
        throwsUnsupportedError,
      );

      final cash = CashService(f.db);
      final reviewerCash = CashService(f.reviewer);
      await cash.openRegister(openingPaise: 100000, sessionUid: 'CS-1');
      await expectLater(
        cash.openRegister(openingPaise: 50000),
        throwsStateError,
      );
      await cash.postCashEntry(
        direction: 'IN',
        entryKind: 'CASH_IN',
        amountPaise: 20000,
        notes: 'Float top up',
        requestUid: 'CE-1',
      );
      await expectLater(
        cash.postCashEntry(
          direction: 'OUT',
          entryKind: 'CASH_OUT',
          amountPaise: 500000,
          notes: 'Overdraw',
        ),
        throwsStateError,
      );
      final open = (await cash.load()).openSession!;
      expect((await cash.load()).drawerBalancePaise, 120000);
      // Close with variance (1100 vs expected 1200) -> freezes drawer for independent review.
      await cash.closeRegister(
        sessionId: ModuleFoundation.number(open['cash_session_id']),
        sessionUid: 'CS-1',
        closingPaise: 110000,
        denominationCounts: {50000: 2, 10000: 1},
      );
      final frozenSnap = await cash.load();
      expect(frozenSnap.countFrozen, isTrue);
      expect(frozenSnap.pendingCounts, hasLength(1));
      await expectLater(
        cash.postCashEntry(
          direction: 'IN',
          entryKind: 'CASH_IN',
          amountPaise: 1000,
          notes: 'Blocked while frozen',
        ),
        throwsStateError,
      );
      final countReq = frozenSnap.pendingCounts.single;
      // Self-approval blocked.
      await expectLater(
        cash.approveVariance(
          countReq['record_uid'] as String,
          expectedVersion: ModuleFoundation.number(countReq['record_version']),
          reason: 'Self approve',
        ),
        throwsStateError,
      );
      await reviewerCash.approveVariance(
        countReq['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(countReq['record_version']),
        reason: 'Verified physical drawer count',
      );
      final closedSnap = await cash.load();
      expect(closedSnap.openSession, isNull);
      expect(closedSnap.countFrozen, isFalse);
      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'Employees enforces branch roster, attendance pairs, leave overlap and independent payroll finalize',
    () async {
      final f = await _operationalFixture();
      final emp = EmployeesService(f.db);
      final reviewerEmp = EmployeesService(f.reviewer);
      final snap = await emp.load();
      expect(snap.staffCount, 2);
      final staffUid = snap.users.first['user_uid'] as String;
      await emp.recordPunch(staffUid: staffUid, punchKind: 'IN');
      await expectLater(
        emp.recordPunch(staffUid: staffUid, punchKind: 'IN'),
        throwsStateError,
      );
      await emp.recordPunch(staffUid: staffUid, punchKind: 'OUT');
      await expectLater(
        emp.recordPunch(staffUid: staffUid, punchKind: 'OUT'),
        throwsStateError,
      );
      final start = DateTime.now().millisecondsSinceEpoch;
      await emp.applyLeave(
        staffUid: staffUid,
        leaveKind: 'CASUAL',
        reason: 'Family event',
        startMs: start,
        endMs: start + 86400000,
      );
      await expectLater(
        emp.applyLeave(
          staffUid: staffUid,
          leaveKind: 'CASUAL',
          reason: 'Overlap',
          startMs: start + 1000,
          endMs: start + 86400000,
        ),
        throwsStateError,
      );
      await emp.postSalaryLine(
        staffUid: staffUid,
        amountPaise: 1500000,
        payKind: 'SALARY',
      );
      final draft = (await emp.load()).payLines.single;
      expect(draft['state'], 'DRAFT');
      await expectLater(
        emp.finalizeSalaryLine(
          draft['record_uid'] as String,
          expectedVersion: ModuleFoundation.number(draft['record_version']),
          reason: 'Self finalize',
        ),
        throwsStateError,
      );
      await reviewerEmp.finalizeSalaryLine(
        draft['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(draft['record_version']),
        reason: 'Approved monthly payroll',
      );
      expect((await emp.load()).payLines.single['state'], 'POSTED');
      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'Purchase PO -> GRN inspect adds stock once -> Invoice approval creates Credit payable',
    () async {
      final f = await _operationalFixture();
      final supId = await SuppliersService(
        f.db,
      ).saveSupplier(name: 'Flour Mill', newPartyUid: 'SUP-1');
      final unit = await f.raw.insert('mst_units', {
        'unit_uid': 'U-KG',
        'unit_code': 'KG',
        'unit_name': 'Kilogram',
        'decimal_precision': 3,
      });
      final itemId = await f.raw.insert('mst_items', {
        'item_uid': 'ITEM-1',
        'tenant_uid': 'T',
        'item_code': 'PRD001',
        'item_type': 'PRODUCT',
        'item_name': 'Maida',
        'unit_id': unit,
      });
      await f.raw.insert('mst_branch_items', {
        'branch_item_uid': 'BI-1',
        'branch_id': f.branch,
        'item_id': itemId,
        'selling_price_paise': 6000,
        'cost_price_paise': 4000,
      });

      final pur = PurchaseService(f.db);
      final reviewerPur = PurchaseService(f.reviewer);
      await pur.createPurchaseOrder(
        supplierUid: 'SUP-1',
        notes: 'Weekly flour order',
      );
      await expectLater(
        pur.postPurchaseReceipt(
          supplierId: supId,
          itemId: itemId,
          qtyMilli: 10000,
          unitCostPaise: 4000,
          createPayable: true,
        ),
        throwsStateError,
      );
      await pur.postPurchaseReceipt(
        supplierId: supId,
        itemId: itemId,
        qtyMilli: 10000,
        unitCostPaise: 4000,
        receiptUid: 'GRN-1',
      );
      // Stock is NOT added until physical inspection approval.
      expect(await f.raw.query('inv_stock_movements'), isEmpty);
      await reviewerPur.approveReceipt(
        'GRN-1',
        expectedVersion: 1,
        physicallyReceived: true,
        reason: 'Weighed 10kg on scale',
      );
      final movesAfterGrn = await f.raw.query('inv_stock_movements');
      expect(movesAfterGrn, hasLength(1));
      expect(movesAfterGrn.single['qty_delta_milli'], 10000);
      expect(await f.raw.query('inv_stock_cost_entries'), hasLength(1));

      await pur.captureInvoice('GRN-1', supplierBillNumber: 'MILL-INV-101');
      final invDraft = (await pur.load()).purchases.single;
      expect(invDraft['status'], 'DRAFT');
      await reviewerPur.approveInvoice(
        invDraft['purchase_uid'] as String,
        expectedVersion: ModuleFoundation.number(invDraft['row_version']),
        reason: 'Matched supplier bill against GRN',
      );
      // Stock must NOT double-add on invoice approval; Credit payable created.
      expect(await f.raw.query('inv_stock_movements'), hasLength(1));
      final payables = (await CreditDuesService(f.db).load()).payables;
      expect(payables, hasLength(1));
      expect(payables.single['principal_paise'], 40000);
      expect(payables.single['outstanding_paise'], 40000);
      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'Returns quote -> approve -> sellable restock & Credit preserves principal across allocations',
    () async {
      final f = await _operationalFixture();
      final custId = await CustomersService(
        f.db,
      ).saveCustomer(name: 'Walkin Customer', newPartyUid: 'CUST-1');
      final unit = await f.raw.insert('mst_units', {
        'unit_uid': 'U-PCS',
        'unit_code': 'PCS',
        'unit_name': 'Piece',
        'decimal_precision': 0,
      });
      final itemId = await f.raw.insert('mst_items', {
        'item_uid': 'ITEM-R',
        'tenant_uid': 'T',
        'item_code': 'PRD002',
        'item_type': 'PRODUCT',
        'item_name': 'Cake Box',
        'unit_id': unit,
      });
      await f.raw.insert('mst_branch_items', {
        'branch_item_uid': 'BI-R',
        'branch_id': f.branch,
        'item_id': itemId,
        'selling_price_paise': 25000,
        'cost_price_paise': 15000,
      });
      final now = DateTime.now().millisecondsSinceEpoch;
      final saleId = await f.raw.insert('pos_sales', {
        'sale_uid': 'SALE-1',
        'branch_id': f.branch,
        'customer_id': custId,
        'sale_no': 'POS-1001',
        'status': 'POSTED',
        'sub_total_paise': 50000,
        'discount_paise': 0,
        'tax_paise': 0,
        'total_paise': 50000,
        'created_at_ms': now,
        'posted_at_ms': now,
      });
      final saleLineId = await f.raw.insert('pos_sale_lines', {
        'sale_line_uid': 'SL-1',
        'sale_id': saleId,
        'line_no': 1,
        'item_id': itemId,
        'item_name_snapshot': 'Cake Box',
        'unit_code_snapshot': 'PCS',
        'qty_milli': 2000,
        'unit_price_paise': 25000,
        'discount_paise': 0,
        'tax_paise': 0,
        'line_total_paise': 50000,
      });

      // Returns flow: quote -> request -> independent approve -> sellable restock
      final ret = ReturnsService(f.db);
      final reviewerRet = ReturnsService(f.reviewer);
      final quote = await ret.quoteSaleReturn(
        saleId,
        quantities: {saleLineId: 1000},
      );
      expect(quote.single['return_value_paise'], 25000);
      await ret.postSaleReturn(
        saleId: saleId,
        refundPaise: 25000,
        method: 'CASH',
        reason: 'Wrong flavour packed',
        quantitiesBySaleLine: {saleLineId: 1000},
        requestUid: 'RET-1',
      );
      expect(await f.raw.query('fin_payments'), isEmpty);
      expect(await f.raw.query('inv_stock_movements'), isEmpty);
      await reviewerRet.reviewReturn(
        'RET-1',
        approve: true,
        expectedVersion: 1,
        reason: 'Approved return',
      );
      expect(await f.raw.query('inv_stock_movements'), isEmpty);
      await reviewerRet.inspectReturn(
        'RET-1',
        condition: 'SELLABLE',
        physicallyReceived: true,
        reason: 'Sealed box intact',
      );
      final retMoves = await f.raw.query('inv_stock_movements');
      expect(retMoves, hasLength(1));
      expect(retMoves.single['qty_delta_milli'], 1000);

      // Credit & Dues flow: capture receivable -> request collection -> allocate confirmed payment
      final credit = CreditDuesService(f.db);
      await credit.createObligation(
        partyUid: 'CUST-1',
        direction: 'RECEIVABLE',
        totalPaise: 50000,
        sourceRef: 'POS-1001',
      );
      final rec = (await credit.load()).receivables.single;
      final obUid = rec['record_uid'] as String;
      await credit.settleObligation(
        obligationUid: obUid,
        partyUid: 'CUST-1',
        direction: 'RECEIVABLE',
        amountPaise: 20000,
        method: 'CASH',
      );
      expect((await credit.load()).receivables.single['outstanding_paise'], 50000);
      await f.raw.insert('fin_payments', {
        'payment_uid': 'PAY-CONF-1',
        'branch_id': f.branch,
        'sale_id': saleId,
        'method': 'CASH',
        'direction': 'IN',
        'amount_paise': 20000,
        'payment_status': 'CONFIRMED',
        'occurred_at_ms': now,
      });
      await credit.allocateConfirmedPayment(
        obligationUid: obUid,
        paymentUid: 'PAY-CONF-1',
        amountPaise: 20000,
        supplier: false,
      );
      final afterAlloc = (await credit.load()).receivables.single;
      // Original principal is preserved; outstanding reduced by allocation.
      expect(afterAlloc['principal_paise'], 50000);
      expect(afterAlloc['outstanding_paise'], 30000);
      await expectLater(
        credit.allocateConfirmedPayment(
          obligationUid: obUid,
          paymentUid: 'PAY-CONF-1',
          amountPaise: 1000,
          supplier: false,
        ),
        throwsStateError,
      );
      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'Six operational replica domains enforce v7 dialects, scope and posted immutability',
    () async {
      final f = await _operationalFixture();
      await SuppliersService(
        f.db,
      ).saveSupplier(name: 'Remote Supplier', newPartyUid: 'RSUP-1');
      final now = DateTime.now().millisecondsSinceEpoch;
      Future<void> apply(
        String domain,
        String uid,
        String table,
        Map<String, Object?> row, {
        String tenant = 'T',
        String branch = 'B',
        bool deleted = false,
      }) => f.db.transaction(
        (txn) => ModuleDomainAdapter.apply(txn, f.branch, (
          sequence: 1,
          domain: domain,
          branchUid: branch,
          tenantUid: tenant,
          aggregateUid: uid,
          baseRevision: 0,
          revision: 1,
          aggregate: {'table': table, 'row': row, 'deleted': deleted},
        )),
      );

      // 1. cash_register: legacy fin_cash_sessions + append-only fin_cash_entries
      await apply('cash_register', 'REM-CS', 'fin_cash_sessions', {
        'opening_paise': 10000,
        'opened_at_ms': now,
        'status': 'CLOSED',
        'closing_paise': 10000,
        'closed_at_ms': now,
      });
      await expectLater(
        apply('cash_register', 'REM-CS', 'fin_cash_sessions', {
          'closing_paise': 99999,
        }),
        throwsStateError,
      );
      await apply('cash_register', 'REM-CE', 'fin_cash_entries', {
        'session_uid': 'REM-CS',
        'source_kind': 'MANUAL',
        'source_uid': 'REM-CE',
        'leg_no': 1,
        'direction': 'IN',
        'amount_paise': 500,
        'actor_uid': '1',
        'event_ms': now,
      });
      await expectLater(
        apply(
          'cash_register',
          'REM-CE',
          'fin_cash_entries',
          {'amount_paise': 999},
        ),
        throwsStateError,
      );

      // 2. purchase_document: legacy pos_purchases via supplier_uid + posted immutability
      await apply('purchase_document', 'REM-PUR', 'pos_purchases', {
        'supplier_uid': 'RSUP-1',
        'purchase_no': 'PUR-REM-1',
        'status': 'POSTED',
        'total_paise': 10000,
        'created_at_ms': now,
        'received_at_ms': now,
      });
      await expectLater(
        apply('purchase_document', 'REM-PUR', 'pos_purchases', {
          'total_paise': 1,
        }),
        throwsStateError,
      );
      // Reject transported local integer FK
      await expectLater(
        apply('purchase_document', 'BAD-PUR', 'pos_purchases', {
          'supplier_id': 1,
          'purchase_no': 'BAD',
          'created_at_ms': now,
        }),
        throwsFormatException,
      );

      // 3. credit_obligation: protects principal_paise from overwrite
      await apply('credit_obligation', 'REM-OB', 'crd_obligations', {
        'party_uid': 'RSUP-1',
        'side': 'PAYABLE',
        'source_kind': 'PURCHASE',
        'source_uid': 'REM-PUR',
        'principal_paise': 10000,
        'issue_ms': now,
        'due_ms': now,
        'original_due_ms': now,
        'currency': 'INR',
        'state': 'OPEN',
      });
      await expectLater(
        apply('credit_obligation', 'REM-OB', 'crd_obligations', {
          'principal_paise': 100,
        }),
        throwsStateError,
      );

      // 4. Cross-domain ops_work_items protection
      await expectLater(
        apply('cash_register', 'BAD-WI', 'ops_work_items', {
          'source_kind': 'PAYROLL',
          'source_uid': 'X',
          'action_code': 'FINALIZE_PAYROLL',
          'state': 'REQUESTED',
          'requested_by': '1',
        }),
        throwsFormatException,
      );

      // 5. branch_ops step_kind guard
      await apply('branch_ops', 'REM-TR', 'ops_document_steps', {
        'step_kind': 'TRANSFER',
        'state': 'OPEN',
        'document_no': 'TR-1',
        'request_key': 'transfer:REM-TR',
        'occurred_at_ms': now,
      });
      await expectLater(
        apply('branch_ops', 'BAD-PO', 'ops_document_steps', {
          'step_kind': 'PO',
          'state': 'DRAFT',
          'occurred_at_ms': now,
        }),
        throwsFormatException,
      );

      expect(await f.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );
}

Future<
  ({
    AppDatabase db,
    AppDatabase reviewer,
    Database raw,
    int branch,
    int otherBranch,
  })
>
_operationalFixture() async {
  sqfliteFfiInit();
  final root = await Directory.systemTemp.createTemp(
    'kallah_operational_check_',
  );
  final key = base64UrlEncode(List.generate(32, (i) => i + 1));
  AppDatabase actor(int user) => AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: '${root.path}/pos.db',
    databaseKey: key,
    tenantUid: 'T',
    branchUid: 'B',
    deviceId: 41,
    userId: user,
  );
  final db = actor(1);
  final reviewer = actor(2);
  addTearDown(() async {
    await reviewer.close();
    await db.close();
    await root.delete(recursive: true);
  });
  await db.upsertHostedBranch(
    hostedTenantUid: 'T',
    hostedBranchUid: 'B',
    hostedBranchCode: 'B',
    hostedBranchName: 'Branch',
    hostedBusinessType: 'retail',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 41,
        'label': 'Terminal',
        'platform': 'windows',
        'status': 'active',
        'assigned_user_id': 1,
      },
    ],
    users: [
      {
        'user_id': 1,
        'display_name': 'Maker',
        'role_code': 'owner',
        'status': 'active',
      },
      {
        'user_id': 2,
        'display_name': 'Reviewer',
        'role_code': 'manager',
        'status': 'active',
      },
    ],
  );
  final keys = [
    ...BranchesFunctionKeys.all,
    ...CashFunctionKeys.all,
    ...EmployeesFunctionKeys.all,
    ...PurchaseFunctionKeys.all,
    ...ReturnsFunctionKeys.all,
    ...CreditDuesFunctionKeys.all,
    ...CustomersFunctionKeys.all,
    ...SuppliersFunctionKeys.all,
    ...InventoryFunctionKeys.all,
    'sales.history.preserve_invoice_snapshot',
  ];
  await db.applySystemCatalog(
    modules: [
      for (final m in [
        'branches',
        'cash',
        'employees',
        'purchase',
        'returns',
        'credit',
        'customers',
        'suppliers',
        'inventory',
        'sales',
      ])
        {'module_key': m, 'enabled': true},
    ],
    features: [
      for (final k in keys)
        {'module_key': k.split('.').first, 'feature_key': k, 'enabled': true},
    ],
    assetModules: [],
  );
  final raw = await db.open();
  final branch = (await raw.query('org_branches')).single['branch_id'] as int;
  final other = await raw.insert('org_branches', {
    'tenant_uid': 'T',
    'branch_uid': 'OTHER',
    'branch_code': 'OTHER',
    'name': 'Other',
    'business_type': 'retail',
  });
  return (
    db: db,
    reviewer: reviewer,
    raw: raw,
    branch: branch,
    otherBranch: other,
  );
}

Future<
  ({
    AppDatabase db,
    AppDatabase reviewer,
    Database raw,
    int branch,
    int otherBranch,
  })
>
_relationshipFixture() async {
  sqfliteFfiInit();
  final root = await Directory.systemTemp.createTemp(
    'kallah_relationship_check_',
  );
  final key = base64UrlEncode(List.generate(32, (i) => i + 1));
  AppDatabase actor(int user) => AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: '${root.path}/pos.db',
    databaseKey: key,
    tenantUid: 'T',
    branchUid: 'B',
    deviceId: 41,
    userId: user,
  );
  final db = actor(1);
  final reviewer = actor(2);
  addTearDown(() async {
    await reviewer.close();
    await db.close();
    await root.delete(recursive: true);
  });
  await db.upsertHostedBranch(
    hostedTenantUid: 'T',
    hostedBranchUid: 'B',
    hostedBranchCode: 'B',
    hostedBranchName: 'Branch',
    hostedBusinessType: 'retail',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 41,
        'label': 'Terminal',
        'platform': 'windows',
        'status': 'active',
        'assigned_user_id': 1,
      },
    ],
    users: [
      {
        'user_id': 1,
        'display_name': 'Maker',
        'role_code': 'owner',
        'status': 'active',
      },
      {
        'user_id': 2,
        'display_name': 'Reviewer',
        'role_code': 'manager',
        'status': 'active',
      },
    ],
  );
  final keys = [
    ...CustomersFunctionKeys.all,
    ...SuppliersFunctionKeys.all,
    ...ExpensesFunctionKeys.all,
    'credit.accounts.customer_outstanding',
    'credit.supplier_dues.supplier_outstanding',
  ];
  await db.applySystemCatalog(
    modules: [
      for (final m in ['customers', 'suppliers', 'expenses', 'credit'])
        {'module_key': m, 'enabled': true},
    ],
    features: [
      for (final k in keys)
        {'module_key': k.split('.').first, 'feature_key': k, 'enabled': true},
    ],
    assetModules: [],
  );
  final raw = await db.open();
  final branch = (await raw.query('org_branches')).single['branch_id'] as int;
  final other = await raw.insert('org_branches', {
    'tenant_uid': 'T',
    'branch_uid': 'OTHER',
    'branch_code': 'OTHER',
    'name': 'Other',
    'business_type': 'retail',
  });
  return (
    db: db,
    reviewer: reviewer,
    raw: raw,
    branch: branch,
    otherBranch: other,
  );
}

Future<void> _deny(Database raw, String key) async {
  final module = (await raw.query(
    'app_modules',
    where: 'module_key=?',
    whereArgs: [key.split('.').first],
  )).single['module_id'];
  final rows = await raw.query(
    'app_features',
    where: 'feature_key=?',
    whereArgs: [key],
  );
  if (rows.isEmpty) {
    await raw.insert('app_features', {
      'feature_uid': 'deny-$key',
      'module_id': module,
      'feature_key': key,
      'enabled': 0,
    });
  } else {
    await raw.update(
      'app_features',
      {'enabled': 0},
      where: 'feature_key=?',
      whereArgs: [key],
    );
  }
}
