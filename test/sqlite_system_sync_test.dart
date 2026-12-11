import 'package:app_kallah_pos/core/common/sync/infrastructure/infrastructure_engine.dart';
import 'package:app_kallah_pos/core/common/controlling/controlling_engine.dart';

import 'dart:async';

import 'package:app_kallah_pos/core/config/app_environment.dart';
import 'package:app_kallah_pos/core/common/notification/notification_engine.dart';
import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:app_kallah_pos/activation/activation_service.dart';
import 'package:app_kallah_pos/core/common/sync/business_transaction/business_transaction_engine.dart';
import 'package:app_kallah_pos/core/common/sync/sync_policy.dart';
import 'package:app_kallah_pos/core/common/app_data_provider.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/core/database/database_tables.dart';
import 'package:app_kallah_pos/core/common/sync/system_sync/system_sync_engine.dart';
import 'package:app_kallah_pos/features/administration/access_security_page.dart';
import 'package:app_kallah_pos/features/administration/administration_page.dart';
import 'package:app_kallah_pos/features/administration/data_import_service.dart';
import 'package:app_kallah_pos/features/administration/data_management_page.dart';
import 'package:app_kallah_pos/features/administration/license_devices_page.dart';
import 'package:app_kallah_pos/ui_kit/ui_kit.dart';
import 'package:cryptography/cryptography.dart' show Sha256, Ed25519;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _devices = <Map<String, dynamic>>[
  {
    'device_id': 42, 'label': 'Cash Counter Tablet', 'platform': 'android',
    'status': 'active', 'assigned_user_id': 101,
  },
  {
    'device_id': 43, 'label': 'Office Windows PC', 'platform': 'windows',
    'status': 'active', 'assigned_user_id': 102,
  },
];

const _users = <Map<String, dynamic>>[
  {
    'user_id': 101, 'display_name': 'Shop Owner',
    'role_code': 'owner', 'status': 'active',
  },
  {
    'user_id': 102, 'display_name': 'Shop Manager',
    'role_code': 'manager', 'status': 'active',
  },
];

const _modules = <Map<String, dynamic>>[
  {'module_key': 'dashboard', 'enabled': true},
  {'module_key': 'sales', 'enabled': true},
  {'module_key': 'suppliers', 'enabled': false},
];

const _seed = <Map<String, dynamic>>[
  {
    'id': 'dashboard', 'title': 'Dashboard', 'group': 'YOUR SHOP',
    'icon': 'space_dashboard', 'order': 1,
  },
  {
    'id': 'sales', 'title': 'Sales & Billing', 'group': 'YOUR SHOP',
    'icon': 'point_of_sale', 'order': 3,
  },
  {
    'id': 'suppliers', 'title': 'Suppliers', 'group': 'PEOPLE & PARTNERS',
    'icon': 'local_shipping', 'order': 10,
  },
];

Future<AppDatabase> _createDatabase(Directory folder, {int? userId}) async {
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: path.join(folder.path, 'kallah.db'),
    databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
    tenantUid: 'test-tenant',
    branchUid: 'test-branch',
    deviceId: 42,
    userId: userId,
  );
  await db.open();
  await db.upsertHostedBranch(
    hostedTenantUid: 'test-tenant',
    hostedBranchUid: 'test-branch',
    hostedBranchCode: 'BR-1',
    hostedBranchName: 'Demo Shop',
    hostedBusinessType: 'retail',
  );
  return db;
}

class _TestReplica implements BusinessReplica {
  @override
  final installation = 'installation';
  @override
  final epoch = 'epoch-1';
  @override
  final filterVersion = 1;
  @override
  final domains = {'test-domain'};
  @override
  Set<String> domainsForPage(String page) =>
      pageStreams.contains(page) ? domains : {};
  final pageStreams = {'page:inventory'};
  bool failInventoryPage = false;
  bool wrongBranch = false, lostReceipt = true;
  String receiptStatus = 'APPLIED';
  Future<void> Function()? beforeReceipt;
  final pulls = <String>[];
  final sent = <String>[];
  final acknowledgements = <(String, int)>[];
  @override
  Future<CommandReceipt> push(
    ActivationSession session,
    Map<String, Object?> row,
  ) async {
    sent.add(row['record_uid'] as String);
    if (lostReceipt)
      throw StateError('Test lost connection after server commit');
    await beforeReceipt?.call();
    return (
      operation: sent.last,
      hash: row['request_hash'] as String,
      status: receiptStatus,
    );
  }

  @override
  Future<ChangePage> pull(
    ActivationSession session,
    String stream,
    int after,
  ) async {
    pulls.add(stream);
    if (failInventoryPage && stream == 'page:inventory') {
      throw TimeoutException('Synthetic page timeout');
    }
    return (
      epoch: epoch,
      stream: stream,
      after: after,
      more: false,
      changes: after > 0
          ? <ReplicaChange>[]
          : [
              (
                sequence: 1,
                domain: 'test-domain',
                aggregateUid: 'record',
                baseRevision: 0,
                revision: 1,
                tenantUid: session.tenantUid!,
                branchUid: session.branchUid!,
                aggregate: <String, Object?>{},
              ),
              if (wrongBranch)
                (
                  sequence: 2,
                  domain: 'test-domain',
                  aggregateUid: 'record',
                  baseRevision: 0,
                  revision: 1,
                  tenantUid: session.tenantUid!,
                  branchUid: 'other',
                  aggregate: <String, Object?>{},
                ),
            ],
    );
  }

  @override
  Future<void> apply(Transaction txn, int branch, ReplicaChange change) async {
    await txn.insert('sys_audit_events', {
      'branch_id': branch,
      'audit_uid': 'test:${change.sequence}',
      'entity_uid': 'record',
      'entity_type': 'fixture',
      'action': 'APPLY',
      'event_at_ms': 1,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<void> acknowledge(
    ActivationSession session,
    String stream,
    int sequence,
  ) async {
    acknowledgements.add((stream, sequence));
  }
}

class _RecoveryReplica extends _TestReplica implements SnapshotRecovery {
  bool complete = false;
  String currentEpoch='epoch-1';
  @override String get epoch=>currentEpoch;
  @override
  Set<String> get domains => {'customer', 'sales_document'};
  @override
  Set<String> domainsForPage(String page) => domains;
  @override
  Future<void> apply(Transaction txn, int branch, ReplicaChange change) =>
      change.domain == 'customer'
      ? CustomerDomainAdapter.applyChange(txn, branch, change)
      : ModuleDomainAdapter.apply(txn, branch, change);
  @override
  Future<VerifiedSnapshot> loadSnapshot(
    ActivationSession session,
    String stream,
  ) async {
    final changes = <ReplicaChange>[
      (
        sequence: 0,
        domain: 'sales_document',
        aggregateUid: 'sale',
        baseRevision: 0,
        revision: 1,
        tenantUid: session.tenantUid!,
        branchUid: session.branchUid!,
        aggregate: {
          'table': 'pos_sales',
          'uid_col': 'sale_uid',
          'uid_val': 'sale',
          'row': {
            'sale_uid': 'sale',
            'sale_no': 'INV-1',
            'status': 'POSTED',
            'created_at_ms': 1,
            'modified_at_ms': 1,
            if (complete) 'sub_total_paise': 2500,
            if (complete) 'total_paise': 2500,
          },
        },
      ),
      (
        sequence: 0,
        domain: 'customer',
        aggregateUid: 'customer',
        baseRevision: 0,
        revision: 1,
        tenantUid: session.tenantUid!,
        branchUid: session.branchUid!,
        aggregate: {'customer_name':currentEpoch=='epoch-1'?'Recovered customer':'Recovered after epoch', 'status': 'active'},
      ),
    ];
    return VerifiedSnapshot(
      uid: 'snapshot',
      installation: installation,
      tenant: session.tenantUid!,
      branch: session.branchUid!,
      epoch: epoch,
      stream: stream,
      filterVersion: filterVersion,
      sequence: 217,
      domains: domains,
      changes: changes,
      apply: (txn, branch) async {
        for (final change in changes) {
          await apply(txn, branch, change);
        }
      },
    );
  }
}

class _SalesReceiptReplica extends _TestReplica {
  @override
  Set<String> get domains => {'sales_document'};
}

class _TypedReceiptReplica extends _TestReplica {
  @override
  Set<String> get domains => {'inv_unit'};
}

class _ActivationRouteStore extends SecureDeviceStore {
  ActivationSession? record;

  @override
  Future<String> getOrCreateInstallationInstanceId() async =>
      '00000000-0000-4000-8000-000000000042';

  @override
  Future<ActivationSession?> readActivation() async => record;

  @override
  Future<void> saveActivation(ActivationSession session) async {
    record = ActivationSession.fromJson(Map<String, dynamic>.from(session.toJson()));
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('LOCAL DEV transport rejects hosted identity and cannot escape to hosting', () {
    final localIdentity = AppEnvironment.localIdentity;
    const local = 'https://192.168.1.20:8443/dev';
    expect(AppEnvironment.debugTransportBase(localIdentity, local, debug: true),
        Uri.parse(local));
    expect(() => AppEnvironment.debugTransportBase(localIdentity, local, debug: false),
        throwsStateError);
    expect(() => AppEnvironment.debugTransportBase(localIdentity, '', debug: true),
        throwsStateError);
    for (final env in KallahDbEnv.values) {
      final hosted = Uri.parse('https://api.kallah.in/${env.headerValue}');
      expect(() => AppEnvironment.debugTransportBase(hosted, local, debug: true),
          throwsStateError);
      expect(AppEnvironment.debugTransportBase(hosted, '', debug: true), hosted);
    }
    for (final bad in ['http://192.168.1.20:8443/dev',
        'https://example.com:8443/dev', 'https://192.168.1.20:8443/prd',
        'https://192.168.1.20:8443/dev?x=1']) {
      expect(() => AppEnvironment.debugTransportBase(localIdentity, bad, debug: true),
          throwsFormatException);
    }
  });

  test(
    'Write leases tolerate small signed clock drift and reject unsafe claims',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      var ahead = 800;
      var expired = false;
      var device = '42';
      final authority = WriteLeaseAuthority(
        'installation',
        (_) async => (
          tenant: 'test-tenant',
          branch: 'test-branch',
          device: device,
          installation: 'installation',
          actor: '101',
          purpose: 'business_write',
          revision: 'policy',
          keyId: 'key',
          issued: now + ahead,
          serverTime: now + ahead,
          expires: expired ? now - 1 : now + 86400000,
          functions: {'sales.billing.create'},
        ),
      );
      Future<VerifiedWriteLease> validate() => authority.validate(
        'verified-by-test-authority',
        'test-tenant',
        'test-branch',
        '42',
      );
      expect((await validate()).actor, '101');
      ahead = 6 * 60000;
      await expectLater(validate(), throwsStateError);
      ahead = 0;
      expired = true;
      await expectLater(validate(), throwsStateError);
      expired = false;
      device = '43';
      await expectLater(validate(), throwsStateError);
    },
  );

  test('APPLIED graph receipts clear only unchanged owned bill rows', () async {
    final folder = Directory.systemTemp.createTempSync('kallah_bill_ack_');
    final database = await _createDatabase(folder);
    addTearDown(() async {
      await database.close();
      folder.deleteSync(recursive: true);
    });
    final db = await database.open();
    final branch = (await db.query('org_branches')).single['branch_id'] as int;
    await db.insert('pos_sales', {
      'sale_uid': 'bill',
      'branch_id': branch,
      'sale_no': 'TEST-BILL',
      'status': 'DRAFT',
      'created_at_ms': 1,
    });
    // Production v2 commits suppress the old queue while capturing the graph.
    await db.delete('syn_queue');
    final replica = _SalesReceiptReplica()..lostReceipt = false;
    final session = ActivationSession(
      username: 'fixture',
      licenseKey: 'fixture',
      deviceKey: 'fixture',
      databaseKey: 'fixture',
      tenantUid: 'test-tenant',
      branchUid: 'test-branch',
      deviceUid: '42',
      accessToken: 'fixture',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
    final engine = BusinessTransactionEngine(
      database,
      () async => session,
      replica: replica,
    );
    Future<void> queue(int n) async {
      await db.transaction((txn) async {
        final rows = await ModuleDomainAdapter.captureRows(
          txn,
          branch: branch,
          tenantUid: 'test-tenant',
          domain: 'sales_document',
          table: 'pos_sales',
          where: 'sale_uid=?',
          whereArgs: ['bill'],
        );
        final body = InventoryBusinessCommand.capturedBody(
          '{"action":"upsert"}',
          rows,
        );
        await txn.insert('syn_replica_commands', {
          'branch_id': branch,
          'record_uid': 'op-$n',
          'installation_uid': 'installation',
          'local_seq': n,
          'aggregate_kind': 'sales_document',
          'aggregate_uid': 'bill',
          'base_revision': n - 1,
          'actor_uid': '101',
          'policy_revision': 'policy',
          'function_key': 'sales.billing.create',
          'command_body': body,
          'request_hash': KallahCrypto.sha256Hex(utf8.encode(body)),
          'state': 'PENDING',
          'modified_at_ms': n,
        });
      });
    }

    Future<String> status() async =>
        (await db.query('pos_sales')).single['sync_status'] as String;
    await queue(1);
    replica.lostReceipt = true;
    await expectLater(
      engine.run(active: () => true, push: true),
      throwsStateError,
    );
    expect(await status(), 'NOT_SYNCED');
    replica.lostReceipt = false;
    replica.beforeReceipt = () async {
      await db.update(
        'pos_sales',
        {'sale_no': 'EDITED-DURING-UPLOAD'},
        where: 'sale_uid=?',
        whereArgs: ['bill'],
      );
      await db.delete('syn_queue');
    };
    await engine.run(active: () => true, push: true);
    expect(await status(), 'NOT_SYNCED');
    replica.beforeReceipt = null;
    await queue(2);
    await engine.run(active: () => true, push: true);
    expect(await status(), 'SYNCED');
    final version = (await db.query('pos_sales')).single['row_version'];
    await db.update(
      'pos_sales',
      {'sale_no': 'LATER-EDIT'},
      where: 'sale_uid=?',
      whereArgs: ['bill'],
    );
    await db.delete('syn_queue');
    await queue(3);
    replica.receiptStatus = 'CONFLICT';
    await engine.run(active: () => true, push: true);
    expect(await status(), 'NOT_SYNCED');
    expect(
      (await db.query('pos_sales')).single['row_version'],
      (version as int) + 1,
    );
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Typed v2 edits stay dirty through offline replay and acknowledge the current version', () async {
    final folder = Directory.systemTemp.createTempSync('kallah_typed_ack_');
    final database = await _createDatabase(folder);
    addTearDown(() async {
      await database.close();
      folder.deleteSync(recursive: true);
    });
    final db = await database.open();
    final branch = (await db.query('org_branches')).single['branch_id'] as int;
    await db.insert('mst_units', {
      'unit_uid': 'unit',
      'unit_code': 'PC',
      'unit_name': 'Piece',
      'decimal_precision': 0,
      'sync_status': 'SYNCED',
    });
    await db.delete('syn_queue');
    final now = DateTime.now().millisecondsSinceEpoch;
    final VerifiedWriteLease lease = (
      tenant: 'test-tenant',
      branch: 'test-branch',
      device: '42',
      installation: 'installation',
      actor: '101',
      purpose: 'business_write',
      revision: 'policy',
      keyId: 'key',
      issued: now,
      expires: now + 86400000,
      serverTime: now,
      functions: {'inventory.categories_units.list_units'},
    );
    final authority = WriteLeaseAuthority('installation', (_) async => lease);
    await db.transaction(
      (txn) => authority.cache(txn, branch, 'fixture-lease', lease),
    );
    final replica = _TypedReceiptReplica();
    final session = ActivationSession(
      username: 'fixture',
      licenseKey: 'fixture',
      deviceKey: 'fixture',
      databaseKey: 'fixture',
      tenantUid: 'test-tenant',
      branchUid: 'test-branch',
      deviceUid: '42',
      accessToken: 'fixture',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
    final engine = BusinessTransactionEngine(
      database,
      () async => session,
      replica: replica,
      writeLeases: authority,
    );
    var writes = 0;
    InventoryBusinessCommand command(String operation, String name, int base) =>
        InventoryBusinessCommand(
          operation: operation,
          domain: 'inv_unit',
          aggregate: 'unit',
          installation: 'installation',
          actor: '101',
          policyRevision: 'policy',
          function: 'inventory.categories_units.list_units',
          baseRevision: base,
          canonicalBody: jsonEncode({
            'action': 'upsert',
            'fields': {'unit_code': 'PC', 'unit_name': name},
          }),
          onCheckPermission: (_, _) async {},
          onWrite: (txn, _) async {
            writes++;
            await txn.update(
              'mst_units',
              {'unit_name': name},
              where: 'unit_uid=?',
              whereArgs: ['unit'],
            );
          },
        );
    final first = command('first', 'Pieces', 0);
    await engine.commit(first);
    expect((await db.query('mst_units')).single['sync_status'], 'NOT_SYNCED');
    expect((await db.query('mst_units')).single['row_version'], 2);
    expect(await db.query('syn_queue'), isEmpty);
    await engine.commit(command('first', 'Pieces', 0));
    expect(writes, 1);
    expect(
      (await db.query('syn_replica_commands')).single['request_hash'],
      first.sha256,
    );
    await expectLater(
      engine.run(active: () => true, push: true),
      throwsStateError,
    );
    expect((await db.query('mst_units')).single['sync_status'], 'NOT_SYNCED');
    replica.lostReceipt = false;
    replica.beforeReceipt = () async {
      await engine.commit(command('second', 'Packet', 1));
    };
    await engine.run(active: () => true, push: true);
    expect((await db.query('mst_units')).single['sync_status'], 'NOT_SYNCED');
    expect((await db.query('mst_units')).single['row_version'], 3);
    replica.beforeReceipt = null;
    await engine.run(active: () => true, push: true);
    expect((await db.query('mst_units')).single['sync_status'], 'SYNCED');
    expect((await db.query('mst_units')).single['unit_name'], 'Packet');
    expect((await db.query('mst_units')).single['row_version'], 3);
    expect(await db.query('syn_queue'), isEmpty);
    expect(replica.sent, ['first', 'first', 'second']);
    await engine.commit(command('legacy-import-third', 'Packet units', 2));
    await db.insert('syn_queue', {
      'event_uid': 'old-import-event',
      'direction': 'PUSH',
      'table_name': 'mst_units',
      'record_uid': 'unit',
      'device_uid': '42',
      'branch_uid': 'test-branch',
      'created_at': now,
      'status': 'PENDING',
      'changes_json': jsonEncode({
        'replica_operation_uid': 'legacy-import-third',
      }),
    });
    await engine.run(active: () => true, push: true);
    expect((await db.query('syn_queue')).single['status'], 'SYNCED');
    expect((await db.query('mst_units')).single['sync_status'], 'SYNCED');
  });

  test(
    'Active page polls every two seconds while media remains in flight',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final folder = Directory.systemTemp.createTempSync('kallah_page_poll_');
      final database = await _createDatabase(folder);
      final provider = AppDataProvider()..bindDatabase(database);
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: 'test-tenant',
        branchUid: 'test-branch',
        deviceUid: '42',
        accessToken: 'fixture',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      final replica = _TestReplica()..lostReceipt = false;
      final media = Completer<void>();
      var mediaCalls = 0;
      var healthReady = false;
      var healthChecks = 0;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/health')) {
          healthChecks++;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'status': 'ok'},
            }),
            healthReady ? 200 : 503,
          );
        }
        if (request.url.path.endsWith('/sync/v2/capabilities')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'contract_version': 2,
                'schema_min': 7,
                'schema_max': DatabaseTables.version,
                'tenant_id': 'test-tenant',
                'branch_id': 'test-branch',
                'device_id': '42',
                'installation_uid': replica.installation,
                'epoch': replica.epoch,
                'filter_version': 1,
                'domains': ['test-domain'],
                'business_writes': true,
                'device_commands': false,
              },
            }),
            200,
          );
        }
        return http.Response('{}', 503);
      });
      final controller = ControllingEngine(
        database: database,
        initialSession: session,
        sessionProvider: () async => session,
        provider: provider,
        onState: (_, _) {},
        onCatalogChanged: () async {},
        onSessionRejected: () => fail('Unexpected rejection'),
        replica: replica,
        client: client,
        syncMedia: () {
          mediaCalls++;
          return media.future;
        },
      );
      addTearDown(() async {
        media.complete();
        await controller.dispose();
        client.close();
        await database.close();
        folder.deleteSync(recursive: true);
      });
      controller.selectPage('inventory');
      controller.resume();
      await Future<void>.delayed(const Duration(milliseconds: 4600));
      expect(
        replica.pulls.where((s) => s == 'page:inventory').length,
        greaterThanOrEqualTo(3),
      );
      expect(mediaCalls, 1);
      replica.failInventoryPage = true;
      controller.request({SyncChannel.page});
      for (
        var attempt = 0;
        attempt < 40 &&
            controller.infrastructure.lastHold?.contains(
                  'page:inventory: network_timeout',
                ) !=
                true;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        controller.infrastructure.lastHold,
        contains('page:inventory: network_timeout'),
      );
      replica.pageStreams.add('page:sales');
      controller.selectPage('sales');
      for (
        var attempt = 0;
        attempt < 40 && !replica.pulls.contains('page:sales');
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(replica.pulls, contains('page:sales'));
      expect(
        controller.infrastructure.lastHold,
        isNot(contains('page:inventory')),
      );
      controller.selectPage('inventory');
      for (
        var attempt = 0;
        attempt < 40 &&
            controller.infrastructure.lastHold?.contains(
                  'page:inventory: network_timeout',
                ) !=
                true;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final beforeRecovery = replica.pulls
          .where((s) => s == 'page:inventory')
          .length;
      replica.failInventoryPage = false;
      healthReady = true;
      for (
        var attempt = 0;
        attempt < 120 &&
            replica.pulls.where((s) => s == 'page:inventory').length ==
                beforeRecovery;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(healthChecks, greaterThan(0));
      expect(
        replica.pulls.where((s) => s == 'page:inventory').length,
        greaterThan(beforeRecovery),
      );
      controller.pause();
      final before = replica.pulls.length;
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(replica.pulls.length, before);
    },
  );

  test('DEV, TST and PRD lease verifiers use their pinned public-key defaults', () {
    final dev = SignedEnvelopeVerifier.forEnvironment('dev');
    final tst = SignedEnvelopeVerifier.forEnvironment('tst');
    final prd = SignedEnvelopeVerifier.forEnvironment('prd');
    final devNormalized = SignedEnvelopeVerifier.forEnvironment(' DEV ');
    final tstNormalized = SignedEnvelopeVerifier.forEnvironment('TST');
    final prdNormalized = SignedEnvelopeVerifier.forEnvironment(' PRD ');
    expect(
      SignedEnvelopeVerifier.devDefaultPublicKeyHex,
      'ad7cc72aff5c543977612915f7d99b75944cf8a398439ec684dadd925fef8b59',
    );
    expect(
      SignedEnvelopeVerifier.tstDefaultPublicKeyHex,
      '9938a91ce74835ea55c21b2fe8a21230e3aee5d41d9efeb9fc4a765a50b90aaa',
    );
    expect(
      SignedEnvelopeVerifier.prdDefaultPublicKeyHex,
      'e41be8a909e0f223a5abf5e88d3369127b7776fb8b5c3c591da5b8102b2aaa57',
    );
    expect(
      dev.pinnedPublicKeyHex,
      const String.fromEnvironment(
        'KALLAH_LEASE_PUBLIC_KEY_HEX_DEV',
        defaultValue: SignedEnvelopeVerifier.devDefaultPublicKeyHex,
      ),
    );
    expect(
      tst.pinnedPublicKeyHex,
      const String.fromEnvironment(
        'KALLAH_LEASE_PUBLIC_KEY_HEX_TST',
        defaultValue: SignedEnvelopeVerifier.tstDefaultPublicKeyHex,
      ),
    );
    expect(
      prd.pinnedPublicKeyHex,
      const String.fromEnvironment(
        'KALLAH_LEASE_PUBLIC_KEY_HEX_PRD',
        defaultValue: SignedEnvelopeVerifier.prdDefaultPublicKeyHex,
      ),
    );
    expect(dev.configured, isTrue);
    expect(tst.configured, isTrue);
    expect(prd.configured, isTrue);
    expect(devNormalized.configured, isTrue);
    expect(tstNormalized.configured, isTrue);
    expect(prdNormalized.configured, isTrue);
    expect(
      devNormalized.pinnedPublicKeyHex,
      SignedEnvelopeVerifier.devDefaultPublicKeyHex,
    );
    expect(
      tstNormalized.pinnedPublicKeyHex,
      SignedEnvelopeVerifier.tstDefaultPublicKeyHex,
    );
    expect(
      prdNormalized.pinnedPublicKeyHex,
      SignedEnvelopeVerifier.prdDefaultPublicKeyHex,
    );
  });

  for (final (prefix, otherPrefix, env, otherEnv) in [
    ('LD', 'LT', KallahDbEnv.dev, KallahDbEnv.tst),
    ('LT', 'LD', KallahDbEnv.tst, KallahDbEnv.dev),
  ]) {
    test('Common activation binds and restores ${env.headerValue} only', () async {
      final store = _ActivationRouteStore();
      addTearDown(() => AppEnvironment.showSession(null));
      final canonical = AppEnvironment.approvedBase(env);
      var requests = 0;
      var reportedUrl = AppEnvironment.approvedBase(otherEnv).toString();
      var reportedEnv = env.headerValue;
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          requests++;
          final expectedBase = store.record == null
              ? Uri.parse('https://api.kallah.in')
              : canonical;
          expect(request.url, AppEnvironment.endpoint(
              expectedBase, '/api/v1/devices/activate'));
          expect(request.headers['X-Kallah-Env'], env.headerValue);
          expect(request.followRedirects, isFalse);
          return http.Response(jsonEncode({
            'success': true,
            'data': {
              'environment': reportedEnv,
              'api_base_url': reportedUrl,
              'tenant_id': 10,
              'branch_id': 13,
              'device_id': 42,
              'current_user': {'user_id': 101, 'role_code': 'owner'},
              'sqlite_key_hex': List.filled(32, '01').join(),
              'expires_at': DateTime.now().toUtc()
                  .add(const Duration(days: 1)).toIso8601String(),
            },
          }), 200);
        }),
      );
      Future<ActivationSession> activate(String key) => service.activate(
        username: 'owner@example.test',
        password: 'test-password',
        licenseKey: key,
        deviceKey: 'DA-ABCD-2345',
      );

      await expectLater(activate('$prefix-ABCD-2345'),
          throwsA(isA<ActivationException>()));
      expect(store.record, isNull);
      reportedUrl = canonical.toString();
      reportedEnv = otherEnv.headerValue;
      await expectLater(activate('$prefix-ABCD-2345'),
          throwsA(isA<ActivationException>()));
      expect(store.record, isNull);
      reportedEnv = env.headerValue;
      await service.persistSession(await activate('$prefix-ABCD-2345'));
      final saved = (await service.restoreSession())!;
      expect(saved.environment, env.headerValue);
      expect(saved.apiBaseUrl, canonical.toString());
      expect(AppEnvironment.sessionBase(saved), canonical);
      expect(AppEnvironment.sessionHeaders(saved)['X-Kallah-Env'], env.headerValue);
      expect(AppEnvironment.endpoint(canonical, '/api/v1/health').path,
          '/${env.headerValue}/api/v1/health');
      await expectLater(activate('$otherPrefix-ABCD-2345'),
          throwsA(isA<ActivationException>()));
      expect(requests, 3);
      await activate('$prefix-ABCD-2345');
      expect(requests, 4);
      expect(() => AppEnvironment.sessionBase(
          saved.copyWith(apiBaseUrl: AppEnvironment.approvedBase(otherEnv).toString())),
          throwsStateError);
      expect(
        () => AppEnvironment.endpoint(canonical, '/api/v1/../health'),
        throwsFormatException,
      );
    });
  }

  test('LP maps to the PRD mount without making a production request', () {
    expect(AppEnvironment.licenseEnvironment('LP-ABCD-2345'), KallahDbEnv.prd);
    expect(AppEnvironment.approvedBase(KallahDbEnv.prd).toString(),
        'https://api.kallah.in/prd');
  });

  test(
    'Canonical upload waits for explicit server graph negotiation',
    () async {
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: '7',
        branchUid: '11',
        deviceUid: '21',
        accessToken: 'fixture',
        expiresAt: DateTime.utc(2030),
      );
      var posts = 0;
      final transport = BackendTransport(
        client: MockClient((request) async {
          if (request.method == 'POST') posts++;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'contract_version': 2,
                'tenant_id': 7,
                'branch_id': 11,
                'device_id': 21,
                'installation_uid': 'installation',
                'epoch': 'epoch',
              },
            }),
            200,
          );
        }),
      );
      addTearDown(transport.close);
      final replica = HttpBusinessReplica.customerPilot(
        transport: transport,
        installation: 'installation',
        initialEpoch: 'epoch',
      );
      await expectLater(
        replica.push(session, {
          'aggregate_kind': 'sales_document',
          'installation_uid': 'installation',
          'command_body': jsonEncode({
            'action': 'post',
            'canonical_graph': {'version': 1},
          }),
        }),
        throwsA(
          isA<ReplicaHold>().having(
            (e) => e.reason,
            'reason',
            'canonical_graph_server_upgrade_required',
          ),
        ),
      );
      expect(posts, 0);
    },
  );

  test(
    'Canonical capture freezes saved facts and binds immutable replay',
    () async {
      final folder = Directory.systemTemp.createTempSync(
        'kallah_graph_capture_',
      );
      final database = await _createDatabase(folder);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      final db = await database.open();
      final branch =
          (await db.query('org_branches')).single['branch_id'] as int;
      var captures = 0;
      InventoryBusinessCommand command({
        String action = 'upsert',
        bool fail = false,
      }) => InventoryBusinessCommand(
        installation: 'installation',
        operation: 'operation',
        domain: 'sales_document',
        aggregate: 'quote',
        baseRevision: 0,
        actor: '101',
        function: 'sales.quotations.create',
        policyRevision: 'policy',
        canonicalBody: jsonEncode({
          'action': action,
          'fields': {'local_id': 99},
        }),
        onCheckPermission: (_, _) async {},
        onWrite: (txn, branch) async {
          await txn.insert('ops_document_steps', {
            'branch_id': branch,
            'record_uid': fail ? 'rollback' : 'quote',
            'request_key': fail ? 'rollback' : 'quote',
            'step_kind': 'QUOTATION',
            'state': 'OPEN',
            'charge_paise': 2500,
            'occurred_at_ms': 1,
            'modified_at_ms': 1,
          });
        },
        onCapture: (txn, branch) async {
          captures++;
          if (fail) return [];
          return ModuleDomainAdapter.captureRows(
            txn,
            branch: branch,
            tenantUid: 'test-tenant',
            domain: 'sales_document',
            table: 'ops_document_steps',
            where: 'branch_id=? AND record_uid=?',
            whereArgs: [branch, 'quote'],
          );
        },
      );
      final first = command();
      await db.transaction((txn) => first.writeAggregateAndAudit(txn, branch));
      final frozen = first.canonicalBody;
      final capturesBeforeReplay = captures;
      final hash = first.sha256;
      final decoded = jsonDecode(frozen) as Map;
      final saved =
          (decoded['canonical_graph']['rows'] as List).single['row'] as Map;
      expect(saved['charge_paise'], 2500);
      expect(saved.containsKey('branch_id'), isFalse);
      expect(decoded.containsKey('fields'), isFalse);
      await db.update(
        'ops_document_steps',
        {'charge_paise': 9000},
        where: 'record_uid=?',
        whereArgs: ['quote'],
      );
      final replay = command()..restoreCapturedBody(frozen, hash);
      expect(replay.canonicalBody, frozen);
      expect(replay.sha256, hash);
      expect(captures, capturesBeforeReplay);
      expect(
        () => command(action: 'void').restoreCapturedBody(frozen, hash),
        throwsStateError,
      );
      expect(
        () => command().restoreCapturedBody(frozen, 'changed'),
        throwsStateError,
      );
      await expectLater(
        db.transaction(
          (txn) => command(fail: true).writeAggregateAndAudit(txn, branch),
        ),
        throwsFormatException,
      );
      expect(
        await db.query(
          'ops_document_steps',
          where: 'record_uid=?',
          whereArgs: ['rollback'],
        ),
        isEmpty,
      );
      expect(await db.query('syn_replica_commands'), isEmpty);
    },
  );

  test(
    'Cash and credit capture actual writes and reject untracked mutations',
    () async {
      final folder = Directory.systemTemp.createTempSync(
        'kallah_financial_capture_',
      );
      final database = await _createDatabase(folder);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      final db = await database.open();
      final branch =
          (await db.query('org_branches')).single['branch_id'] as int;
      for (final domain in ['cash_register', 'credit_obligation']) {
        InventoryBusinessCommand make({bool unsafe = false}) =>
            InventoryBusinessCommand(
              installation: 'installation',
              operation: 'operation-$domain',
              domain: domain,
              aggregate: domain,
              baseRevision: 0,
              actor: '101',
              function: '$domain.test.write',
              policyRevision: 'policy',
              canonicalBody: jsonEncode({
                'action': 'test',
                'fields': {'amount': 999},
              }),
              onCheckPermission: (_, _) async {},
              onWrite: (txn, branch) async {
                await txn.insert('ops_document_steps', {
                  'branch_id': branch,
                  'record_uid': unsafe ? 'unsafe-$domain' : domain,
                  'step_kind': domain == 'cash_register'
                      ? 'CASH_DRAWER'
                      : 'CRD_REMINDER',
                  'state': 'OPEN',
                  'request_key': unsafe ? 'unsafe-$domain' : domain,
                  'occurred_at_ms': 1,
                  'charge_paise': 100,
                  'modified_at_ms': 1,
                });
                if (unsafe)
                  await txn.execute(
                    'UPDATE ops_document_steps SET charge_paise=0',
                  );
                await txn.update(
                  'ops_document_steps',
                  {'charge_paise': 2500},
                  where: 'record_uid=?',
                  whereArgs: [domain],
                );
              },
            );
        final command = make();
        await db.transaction(
          (txn) => command.writeAggregateAndAudit(txn, branch),
        );
        final body = jsonDecode(command.canonicalBody) as Map;
        final rows = body['canonical_graph']['rows'] as List;
        expect(rows.length, 1);
        expect(rows.single['row']['charge_paise'], 2500);
        expect(rows.single['row'].containsKey('branch_id'), isFalse);
        expect(body.containsKey('fields'), isFalse);
        expect(
          (make()..restoreCapturedBody(command.canonicalBody, command.sha256))
              .sha256,
          command.sha256,
        );
        await expectLater(
          db.transaction(
            (txn) => make(unsafe: true).writeAggregateAndAudit(txn, branch),
          ),
          throwsUnsupportedError,
        );
        expect(
          await db.query(
            'ops_document_steps',
            where: 'record_uid=?',
            whereArgs: ['unsafe-$domain'],
          ),
          isEmpty,
        );
      }
    },
  );

  test(
    'Canonical graphs apply atomically with portable cash parents',
    () async {
      final folder = Directory.systemTemp.createTempSync('kallah_graph_apply_');
      final database = await _createDatabase(folder, userId: 101);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      await database.applySystemRoster(devices: _devices, users: _users);
      final db = await database.open();
      final branch =
          (await db.query('org_branches')).single['branch_id'] as int;
      final user = (await db.query(
        'org_users',
        where: 'user_id=?',
        whereArgs: [101],
      )).single['user_uid'];
      Map<String, Object?> graph({bool missing = false, int amount = 100}) => {
        'canonical_graph': {
          'version': 1,
          'rows': [
            {
              'table': 'fin_cash_sessions',
              'uid_col': 'cash_session_uid',
              'uid_val': 'session',
              'row': {
                'cash_session_uid': 'session',
                'opened_by_user_uid': user,
                'opening_paise': 0,
                'opened_at_ms': 1,
                'status': 'OPEN',
              },
            },
            {
              'table': 'fin_cash_entries',
              'uid_col': 'record_uid',
              'uid_val': 'entry',
              'row': {
                'record_uid': 'entry',
                'session_uid': missing ? 'absent' : 'session',
                'source_kind': 'MANUAL',
                'source_uid': 'source',
                'leg_no': 1,
                'direction': 'IN',
                'amount_paise': amount,
                'actor_uid': user,
                'event_ms': 2,
                'modified_at_ms': 2,
              },
            },
          ],
        },
      };
      Future<void> apply(Map<String, Object?> aggregate) =>
          db.transaction((txn) async {
            await txn.insert('syn_queue', {
              'event_uid': 'graph-apply',
              'direction': 'PULL',
              'table_name': 'syn_replica_commands',
              'record_uid': 'session',
              'changes_json': '{}',
              'device_uid': '42',
              'branch_uid': 'test-branch',
              'created_at': 1,
              'status': 'APPLYING',
            });
            await ModuleDomainAdapter.apply(txn, branch, (
              sequence: 1,
              domain: 'cash_register',
              tenantUid: 'test-tenant',
              branchUid: 'test-branch',
              aggregateUid: 'session',
              baseRevision: 0,
              revision: 1,
              aggregate: aggregate,
            ));
            await txn.delete(
              'syn_queue',
              where: 'event_uid=?',
              whereArgs: ['graph-apply'],
            );
          });
      await expectLater(apply(graph(missing: true)), throwsStateError);
      expect(await db.query('fin_cash_sessions'), isEmpty);
      expect(await db.query('fin_cash_entries'), isEmpty);
      await apply(graph());
      await apply(graph());
      expect(await db.query('fin_cash_entries'), hasLength(1));
      expect(
        (await db.query('fin_cash_sessions')).single['opened_by_user_id'],
        101,
      );
      await expectLater(apply(graph(amount: 200)), throwsStateError);
      expect((await db.query('fin_cash_entries')).single['amount_paise'], 100);
      await db.insert('syn_replica_commands', {
        'branch_id': branch,
        'record_uid': 'another-root-proposal',
        'installation_uid': 'installation',
        'local_seq': 1,
        'aggregate_kind': 'cash_register',
        'aggregate_uid': 'different-root',
        'base_revision': 0,
        'actor_uid': '101',
        'policy_revision': 'policy',
        'function_key': 'cash.drawer.save',
        'command_body': jsonEncode(graph()),
        'request_hash': 'fixture-hash',
        'state': 'HELD',
        'modified_at_ms': 1,
      });
      await expectLater(
        apply(graph()),
        throwsA(
          isA<ReplicaHold>().having(
            (e) => e.reason,
            'reason',
            'graph_blocked_by_local_work',
          ),
        ),
      );
      expect((await db.query('fin_cash_entries')).single['amount_paise'], 100);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await expectLater(
        db.transaction(
          (txn) => ModuleDomainAdapter.captureRows(
            txn,
            branch: branch + 1,
            tenantUid: 'test-tenant',
            domain: 'cash_register',
            table: 'fin_cash_sessions',
            where: 'cash_session_uid=?',
            whereArgs: ['session'],
          ),
        ),
        throwsStateError,
      );
    },
  );

  test(
    'Repeated offline edits reserve revisions without advancing pull identity',
    () async {
      final folder = Directory.systemTemp.createTempSync(
        'kallah_causal_queue_',
      );
      final database = await _createDatabase(folder);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      final db = await database.open();
      final branch =
          (await db.query('org_branches')).single['branch_id'] as int;
      await db.insert('syn_replica_identity', {
        'branch_id': branch,
        'record_uid': 'identity',
        'entity_kind': 'customer',
        'entity_uid': 'customer',
        'server_revision': 1,
        'modified_at_ms': 1,
      });
      Future<int> next({
        String installation = 'installation',
        String domain = 'customer',
      }) => BusinessTransactionEngine.nextCommandRevision(
        db,
        branch: branch,
        installation: installation,
        domain: domain,
        aggregate: 'customer',
      );
      Future<void> queue(int sequence, int base, String state) async {
        await db.insert('syn_replica_commands', {
          'branch_id': branch,
          'record_uid': 'operation-$sequence',
          'installation_uid': 'installation',
          'local_seq': sequence,
          'aggregate_kind': 'customer',
          'aggregate_uid': 'customer',
          'base_revision': base,
          'actor_uid': '101',
          'policy_revision': 'policy',
          'function_key': 'customers.directory.edit',
          'command_body': '{}',
          'request_hash': 'hash-$sequence',
          'state': state,
          'modified_at_ms': sequence,
        });
      }

      await queue(1, 0, 'APPLIED');
      expect(await next(), 1);
      await queue(2, await next(), 'PENDING');
      expect(await next(), 2);
      await queue(3, await next(), 'PENDING');
      expect(await next(), 3);
      expect(
        (await db.query('syn_replica_identity')).single['server_revision'],
        1,
      );
      expect(await db.query('syn_replica_checkpoints'), isEmpty);
      expect(await next(domain: 'supplier'), 0);
      await expectLater(
        next(installation: 'another-installation'),
        throwsA(isA<ReplicaHold>()),
      );
      await db.update('syn_replica_commands', {
        'state': 'APPLIED',
      }, where: 'local_seq=2');
      expect(await next(), 3);
      await db.update('syn_replica_commands', {
        'state': 'CONFLICT',
      }, where: 'local_seq=3');
      await expectLater(
        next(),
        throwsA(
          isA<ReplicaHold>().having(
            (e) => e.reason,
            'reason',
            'aggregate_reconciliation_required',
          ),
        ),
      );
      expect(await db.query('syn_replica_commands'), hasLength(3));
    },
  );

  test(
    'System Sync retains TLS failure without rejecting activation',
    () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final folder = Directory.systemTemp.createTempSync('kallah_sync_tls_');
      final database = await _createDatabase(folder);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      var reject = false;
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: 'test-tenant',
        branchUid: 'test-branch',
        deviceUid: '42',
        accessToken: 'fixture',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      final worker = SystemSyncEngine(
        database: database,
        initialSession: session,
        sessionProvider: () async => session,
        provider: AppDataProvider.shared,
        onState: (_, _) {},
        onCatalogChanged: () async {},
        onSessionRejected: () => reject = true,
        installedVersionOverride: '1.1.0',
        installedBuildNumberOverride: 4,
        client: MockClient(
          (_) async =>
              throw const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
        ),
      );
      addTearDown(worker.dispose);
      worker.activate();
      expect(await worker.syncNow(), isFalse);
      expect(worker.lastFailure, 'tls_certificate_or_handshake_failed');
      expect(reject, isFalse);
      expect(worker.lastCheckedAt, isNull);
    },
  );

  test(
    'Legacy sync counts retain history and expose unresolved branch work',
    () async {
      final folder = Directory.systemTemp.createTempSync(
        'kallah_legacy_health_',
      );
      final database = await _createDatabase(folder);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      final db = await database.open();
      var id = 0;
      for (final row in [
        ('PUSH', 'PENDING', '42', 'test-branch'),
        ('PUSH', 'CONFLICT', '42', 'test-branch'),
        ('PUSH', 'PENDING', 'previous-device', 'test-branch'),
        ('PUSH', 'SYNCED', '42', 'test-branch'),
        ('PULL', 'APPLYING', '42', 'test-branch'),
        ('PUSH', 'PENDING', '42', 'another-branch'),
      ]) {
        await db.insert('syn_queue', {
          'event_uid': 'health-${++id}',
          'record_uid': 'health-$id',
          'direction': row.$1,
          'status': row.$2,
          'device_uid': row.$3,
          'branch_uid': row.$4,
          'table_name': 'mst_parties',
          'changes_json': '{}',
          'created_at': id,
        });
      }
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      final engine = InfrastructureEngine(database, () async => session);
      addTearDown(engine.dispose);
      await engine.refreshCounts();
      expect(engine.pendingLegacyRows, 1);
      expect(engine.unresolvedLegacyRows, 3);
      expect(engine.oldestPendingMs, 1);
      await db.update(
        'syn_queue',
        {'status': 'SYNCED'},
        where: "branch_uid=? AND direction='PUSH' AND status!='SYNCED'",
        whereArgs: ['test-branch'],
      );
      await engine.refreshCounts();
      expect(engine.pendingLegacyRows, 0);
      expect(engine.unresolvedLegacyRows, 0);
      expect(engine.oldestPendingMs, isNull);
      expect((await db.query('syn_queue')).length, 6);
    },
  );
  test(
    'Backend transport renews a rejected token once with the same command body',
    () async {
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: 'tenant',
        branchUid: 'branch',
        deviceUid: '42',
        accessToken: 'old',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      var requests = 0, refreshes = 0, proofs = 0;
      final bodies = <String>[];
      final transport = BackendTransport(
        sessionProvider: () async => session.copyWith(accessToken: 'current'),
        refreshSession: (rejected) async {
          refreshes++;
          expect(rejected.accessToken, 'current');
          return session.copyWith(accessToken: 'renewed');
        },
        client: MockClient((request) async {
          requests++;
          bodies.add(request.body);
          expect(
            request.headers['Authorization'],
            requests == 1 ? 'Bearer current' : 'Bearer renewed',
          );
          expect(request.headers['X-Kallah-Env'], isNotEmpty);
          expect(request.headers['X-Proof'], '$requests');
          return http.Response(
            requests == 1 ? '{}' : '{"success":true,"data":{"applied":true}}',
            requests == 1 ? 401 : 200,
          );
        }),
      );
      addTearDown(transport.close);
      final result = await transport.exchange(
        session,
        'POST',
        '/api/v1/sync/v2/commands',
        payload: {'operation_uid': 'stable-id'},
        proof: (_, _, _) async => {'X-Proof': '${++proofs}'},
      );
      expect(result['applied'], isTrue);
      expect(refreshes, 1);
      expect(bodies[0], bodies[1]);
      expect(proofs, 2);
    },
  );

  test(
    'Backend transport stops repeated auth rejection and rejects changed scope',
    () async {
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: 'tenant',
        branchUid: 'branch',
        deviceUid: '42',
        accessToken: 'old',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      for (final status in [401, 403]) {
        var requests = 0, refreshes = 0;
        final transport = BackendTransport(
          refreshSession: (s) async {
            refreshes++;
            return s.copyWith(accessToken: 'new');
          },
          client: MockClient((_) async {
            requests++;
            return http.Response('{}', status);
          }),
        );
        try {
          await expectLater(
            transport.exchange(session, 'GET', '/api/v1/sync/v2/capabilities'),
            throwsA(
              isA<BackendHttpError>().having((e) => e.status, 'status', status),
            ),
          );
          expect(requests, status == 401 ? 2 : 1);
          expect(refreshes, status == 401 ? 1 : 0);
        } finally {
          transport.close();
        }
      }
      var calls = 0;
      final transport = BackendTransport(
        sessionProvider: () async => session.copyWith(branchUid: 'other'),
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(transport.close);
      await expectLater(
        transport.exchange(session, 'GET', '/api/v1/sync/v2/capabilities'),
        throwsStateError,
      );
      expect(calls, 0);
    },
  );

  test('Compatibility reports schema mismatch and clears stale negotiation',() async {
    final folder=Directory.systemTemp.createTempSync('kallah_capability_guard_');
    final database=await _createDatabase(folder);
    addTearDown(() async {await database.close();folder.deleteSync(recursive:true);});
    final session=ActivationSession(username:'fixture',licenseKey:'fixture',deviceKey:'fixture',databaseKey:'fixture',
      tenantUid:'test-tenant',branchUid:'test-branch',deviceUid:'42',accessToken:'fixture',expiresAt:DateTime.now().add(const Duration(days:1)));
    final data=<String,Object?>{'contract_version':2,'schema_min':7,'schema_max':7,
      'tenant_id':'test-tenant','branch_id':'test-branch','device_id':'42','installation_uid':'installation',
      'epoch':'epoch','filter_version':1,'domains':['customer'],'business_writes':true};
    final transport=BackendTransport(client:MockClient((_) async=>http.Response(jsonEncode({'success':true,'data':data}),200)));
    final engine=InfrastructureEngine(database,() async=>session,transport:transport);
    addTearDown(engine.dispose);
    await engine.checkCompatibility(negotiation:true);
    expect(engine.businessWrites,isFalse);
    expect(engine.capabilityStatus,startsWith('schema_mismatch:'));
    data['schema_max']=DatabaseTables.version;
    await engine.checkCompatibility(negotiation:true);
    expect(engine.businessWrites,isTrue);
    data.remove('installation_uid');
    await engine.checkCompatibility(negotiation:true);
    expect(engine.businessWrites,isFalse);
    expect(engine.serverInstallation,isNull);
    expect(engine.capabilityStatus,'invalid_capabilities');
  });


  test(
    'Recovery hydrates customers without acknowledging incomplete invoices',
    () async {
      final folder = Directory.systemTemp.createTempSync(
        'kallah_recovery_guard_',
      );
      final database = await _createDatabase(folder, userId: 101);
      addTearDown(() async {
        await database.close();
        folder.deleteSync(recursive: true);
      });
      final session = ActivationSession(
        username: 'fixture',
        licenseKey: 'fixture',
        deviceKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: 'test-tenant',
        branchUid: 'test-branch',
        deviceUid: '42',
        accessToken: 'fixture',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      final replica = _RecoveryReplica();
      final engine = BusinessTransactionEngine(
        database,
        () async => session,
        replica: replica,
      );
      final raw = await database.open();
      final branch = (await raw.query('org_branches')).single['branch_id'];
      await raw.insert('syn_replica_commands', {
        'branch_id': branch,
        'record_uid': 'offline-new-bill',
        'installation_uid': 'installation',
        'local_seq': 1,
        'aggregate_kind': 'sales_document',
        'aggregate_uid': 'another-local-bill',
        'base_revision': 0,
        'actor_uid': '101',
        'policy_revision': 'policy',
        'function_key': 'sales.billing.create',
        'command_body': '{}',
        'request_hash': 'fixture',
        'state': 'PENDING',
        'modified_at_ms': 1,
      });
      await expectLater(
        engine.run(active: () => true, push: false, stream: 'general'),
        throwsA(
          isA<ReplicaHold>().having(
            (e) => e.reason,
            'reason',
            contains('incomplete_invoice_projection'),
          ),
        ),
      );
      expect(
        (await raw.query('mst_parties')).single['party_name'],
        'Recovered customer',
      );
      expect(await raw.query('pos_sales'), isEmpty);
      expect(await raw.query('syn_replica_checkpoints'), isEmpty);
      expect(replica.acknowledgements, isEmpty);
      expect(await raw.query('syn_queue'), isEmpty);
      replica.complete = true;
      await engine.run(active: () => true, push: false, stream: 'general');
      expect(
        (await raw.query('syn_replica_checkpoints')).single['applied_seq'],
        217,
      );
      expect((await raw.query('pos_sales')).single['total_paise'], 2500);
      expect(await raw.query('mst_parties'), hasLength(1));
      expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(replica.acknowledgements, [('general', 217)]);
      expect(
        (await raw.query('syn_replica_commands')).single['state'],
        'PENDING',
      );
      replica.currentEpoch = 'epoch-2';
      await engine.run(active: () => true, push: false, stream: 'general');
      expect(
        (await raw.query('mst_parties')).single['party_name'],
        'Recovered after epoch',
      );
      expect(
        (await raw.query('syn_replica_checkpoints')).single['epoch'],
        'epoch-2',
      );
    },
  );

  test('Signed recovery rejects changed content and mismatched metadata', () async {
    final signer = Ed25519();
    final pair = await signer.newKeyPairFromSeed(
      List.generate(32, (i) => i + 1),
    );
    final pub = (await pair.extractPublicKey()).bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final session = ActivationSession(
      username: 'x',
      licenseKey: 'x',
      deviceKey: 'x',
      databaseKey: 'x',
      tenantUid: 't',
      branchUid: 'b',
      deviceUid: 'd',
      expiresAt: DateTime.utc(2030),
    );
    final items = <Object?>[];
    final claims = <String, Object?>{
      'snapshot_uid': 'snapshot',
      'installation_uid': 'installation',
      'tenant_uid': 't',
      'branch_uid': 'b',
      'device_uid': 'd',
      'epoch': 'epoch',
      'stream': 'general',
      'filter_version': 1,
      'sequence': 0,
      'domains': ['customer'],
      'item_count': 0,
      'digest_sha256': KallahCrypto.sha256Hex(utf8.encode('[]')),
    };
    final bytes = utf8.encode(jsonEncode(claims));
    final signature = await signer.sign(bytes, keyPair: pair);
    final token =
        'snap1.${base64Url.encode(bytes)}.${base64Url.encode(signature.bytes)}';
    final manifest = <String, Object?>{
      ...claims,
      'signed_manifest': token,
      'items': items,
    };
    final verifier = SignedEnvelopeVerifier(publicKeyHex: pub);
    expect(
      (await CustomerDomainAdapter.verifySnapshot(
        manifest,
        session,
        'general',
        verifier,
      )).sequence,
      0,
    );
    await expectLater(
      CustomerDomainAdapter.verifySnapshot(
        {...manifest, 'sequence': 100},
        session,
        'general',
        verifier,
      ),
      throwsFormatException,
    );
    final modified = <Object?>[
      {
        'aggregate_kind': 'customer',
        'aggregate_uid': 'x',
        'revision': 1,
        'aggregate': {'customer_name': 'injected'},
      },
    ];
    // Re-sign the count so only the actual digest check can reject the tampering.
    final modifiedClaims = {...claims, 'item_count': 1};
    final payload = utf8.encode(jsonEncode(modifiedClaims));
    final sig = await signer.sign(payload, keyPair: pair);
    await expectLater(
      CustomerDomainAdapter.verifySnapshot(
        {
          ...manifest,
          'signed_manifest':
              'snap1.${base64Url.encode(payload)}.${base64Url.encode(sig.bytes)}',
          'items': modified,
        },
        session,
        'general',
        verifier,
      ),
      throwsFormatException,
    );
  });

  test(
    'Session notification access uses the real branch scoped schema',
    () async {
      final folder = Directory.systemTemp.createTempSync(
        'kallah_notification_scope_',
      );
      final database = await _createDatabase(folder, userId: 101);
      await database.applySystemRoster(devices: _devices, users: _users);
      await database.applySystemCatalog(
        modules: _modules,
        features: const [
          {
            'module_key': 'sales',
            'feature_key': 'sales.billing.open',
            'feature_name': 'Billing',
            'enabled': true,
          },
        ],
        assetModules: _seed,
      );
      final engine = NotificationEngine.forSession(database);
      engine.resume();
      try {
        await engine.refresh();
        await engine.publish(
          source: 'fixture',
          eventKey: 'scope',
          title: 'Verified scope',
          message: 'Local',
          target: const NotificationTarget(featureKey: 'sales.billing.open'),
        );
        expect(engine.entries, hasLength(1));
        expect(await (await database.open()).query('syn_queue'), isEmpty);
      } finally {
        await engine.dispose();
        await database.close();
        folder.deleteSync(recursive: true);
      }
    },
  );



  test('ActivationSession retains the authenticated user identity', () {
    final session = ActivationSession(
      username: 'employee@example.test',
      licenseKey: 'LIC-1',
      deviceKey: 'DEV-1',
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      expiresAt: DateTime.utc(2027, 11, 20),
      userId: 102,
      roleCode: 'manager',
    );
    final restored = ActivationSession.fromJson(session.toJson());
    expect(restored?.userId, 102);
    expect(restored?.roleCode, 'manager');
  });

  test(
    'Policy inventory, durable replay and independent scoped checkpoints',
    () async {
      final folder = await Directory.systemTemp.createTemp('kallah_replica_');
      final database = await _createDatabase(folder);
      addTearDown(() async {
        await database.close();
        await folder.delete(recursive: true);
      });
      final db = await database.open();
      final names = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      )).map((r) => r['name']).toSet();
      expect(names, SyncPolicy.tables.keys.toSet());
      for (final table in ['sys_notifications', 'sys_notification_receipts']) {
        expect(SyncPolicy.capturesLegacyTable(table), isFalse);
        expect(SyncPolicy.receivesControl(table), isFalse);
        expect(SyncPolicy.transport(table), 'none');
      }
      expect(
        SyncPolicy.tables.values.where((p) => p.kind == TableClass.business),
        hasLength(49),
      );
      expect(
        SyncPolicy.receivesControl(
          'app_settings',
          scope: 'BRANCH',
          scopeUid: 'B',
          activeBranch: 'B',
          key: 'plan.current',
        ),
        isTrue,
      );
      expect(
        SyncPolicy.receivesControl(
          'app_settings',
          scope: 'BRANCH',
          scopeUid: 'X',
          activeBranch: 'B',
          key: 'plan.current',
        ),
        isFalse,
      );
      expect(SyncPolicy.remoteQueries('org_users'), isEmpty);
      final adapter = _TestReplica();
      final session = ActivationSession(
        username: 'owner',
        deviceKey: 'fixture',
        licenseKey: 'fixture',
        databaseKey: 'fixture',
        tenantUid: database.tenantUid,
        branchUid: database.branchUid,
        deviceUid: '42',
        accessToken: 'fixture',
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      final business = BusinessTransactionEngine(
        database,
        () async => session,
        replica: adapter,
      );
      final branch = (await db.query('org_branches')).single['branch_id'];
      final wake = database.outboxCommitted.first;
      await database.transaction(
        (txn) => txn.insert('syn_replica_commands', {
          'branch_id': branch,
          'record_uid': 'operation',
          'installation_uid': adapter.installation,
          'local_seq': 1,
          'aggregate_kind': 'test-domain',
          'aggregate_uid': 'record',
          'base_revision': 0,
          'actor_uid': 'owner',
          'policy_revision': 'rev',
          'function_key': 'test.domain.write',
          'command_body': '{}',
          'request_hash': 'hash',
          'state': 'PENDING',
          'modified_at_ms': 1,
        }),
      );
      await wake.timeout(const Duration(seconds: 2));
      await expectLater(
        business.run(active: () => true, push: true),
        throwsStateError,
      );
      expect(
        (await db.query('syn_replica_commands')).single['state'],
        'PENDING',
      );
      adapter.lostReceipt = false;
      await business.run(active: () => true, push: true);
      expect(adapter.sent, ['operation', 'operation']);
      expect(
        (await db.query('syn_replica_commands')).single['state'],
        'APPLIED',
      );
      adapter.wrongBranch = true;
      await expectLater(
        business.run(active: () => true, push: false, stream: 'general'),
        throwsFormatException,
      );
      expect(await db.query('syn_replica_checkpoints'), isEmpty);
      expect(await db.query('sys_audit_events'), isEmpty);
      expect(adapter.acknowledgements, isEmpty);
      adapter.wrongBranch = false;
      for (final stream in ['page:inventory', 'general']) {
        await business.run(active: () => true, push: false, stream: stream);
      }
      expect(await db.query('syn_replica_checkpoints'), hasLength(2));
      expect(adapter.acknowledgements, [('page:inventory', 1), ('general', 1)]);
    },
  );

  test(
    'SQLite v6 to v7 migration renames tables and preserves queued references',
    () async {
      final folder = await Directory.systemTemp.createTemp('kallah_schema_v7_');
      final databasePath = path.join(folder.path, 'v6.db');
      final databaseKey =
          base64UrlEncode(List<int>.generate(32, (i) => i + 1));
      final keyHex = base64Url
          .decode(base64Url.normalize(databaseKey))
          .map((value) => value.toRadixString(16).padLeft(2, '0'))
          .join();

      final fixture = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 6,
          onConfigure: (db) async {
            await db.execute("PRAGMA key = \"x'$keyHex'\"");
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, version) async {
            await DatabaseTables.create(db);
            for (final entry in DatabaseTables.version7TableRenames.entries) {
              await db.execute('ALTER TABLE "${entry.value}" RENAME TO "${entry.key}"');
            }
            final branch = await db.insert('org_branches', {
              'tenant_uid':'tenant','branch_uid':'branch','branch_code':'B',
              'name':'Branch','business_type':'retail',
            });
            await db.insert('org_users', {'user_uid':'user','tenant_uid':'tenant','display_name':'User'});
            await db.insert('mst_parties', {'party_uid':'party','tenant_uid':'tenant','branch_id':branch,
              'party_name':'Customer','party_type':'CUSTOMER'});
            final scoped = {'branch_id':branch,'modified_at_ms':1};
            await db.insert('credit_obligations',{...scoped,'record_uid':'due-1','party_uid':'party',
              'side':'RECEIVABLE','source_kind':'sale','source_uid':'sale','principal_paise':100,
              'issue_ms':1,'currency':'INR','state':'OPEN'});
            await db.insert('credit_allocations',{...scoped,'record_uid':'allocation','obligation_uid':'due-1',
              'evidence_kind':'payment','evidence_uid':'payment','leg_no':1,'amount_paise':50,
              'direction':'APPLY','effective_ms':2});
            await db.insert('staff_shifts',{...scoped,'record_uid':'shift-1','user_uid':'user',
              'shift_kind':'regular','start_ms':1,'end_ms':2,'state':'active','timezone_name':'UTC'});
            await db.insert('staff_punches',{...scoped,'record_uid':'punch','user_uid':'user',
              'shift_uid':'shift-1','clock_in_ms':1,'method':'manual','state':'open'});
            final media = await db.insert('media_assets',{'media_uid':'media-1',
              'relative_path':'test.jpg','mime_type':'image/jpeg'});
            await db.insert('media_links',{'media_link_uid':'link','media_id':media,'branch_id':branch});
            for (final table in ['credit_obligations','media_assets','sync_queue']) {
              await db.insert('sync_queue',{'event_uid':'event-$table','direction':'PUSH',
                'table_name':table,'record_uid':'record','changes_json':'{}','device_uid':'42',
                'branch_uid':'branch','created_at':1});
            }
          },
        ),
      );
      await fixture.close();

      final database = AppDatabase(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: databasePath,
        databaseKey: databaseKey,
      );

      try {
        final migrated = await database.open();
        final tableRows = await migrated.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table'",
        );
        final tableNames = tableRows
            .map((row) => row['name'] as String)
            .toSet();

        expect(DatabaseTables.version, 11);
        expect(DatabaseTables.version7TableRenames.length, 25);
        for (final entry in DatabaseTables.version7TableRenames.entries) {
          expect(tableNames, contains(entry.value), reason: entry.value);
          expect(tableNames, isNot(contains(entry.key)), reason: entry.key);
        }

        final queued = await migrated.query(
          'syn_queue',
          columns: ['table_name'],
          orderBy: 'id ASC',
        );
        expect(
          queued.map((row) => row['table_name']).toList(),
          ['crd_obligations', 'med_assets', 'syn_queue'],
        );

        expect(
          (await migrated.query('crd_obligations')).single['record_uid'],
          'due-1',
        );
        expect(
          (await migrated.query('crd_allocations')).single['obligation_uid'],
          'due-1',
        );
        expect(
          (await migrated.query('hrm_staff_punches')).single['shift_uid'],
          'shift-1',
        );
        expect(
          (await migrated.rawQuery('SELECT media_uid FROM med_links JOIN med_assets USING(media_id)')).single['media_uid'],
          'media-1',
        );

        expect(
          (await migrated.rawQuery(
            'PRAGMA foreign_key_list(crd_allocations)',
          )).map((r) => r['table']),
          contains('crd_obligations'),
        );
        expect(
          (await migrated.rawQuery(
            'PRAGMA foreign_key_list(hrm_staff_punches)',
          )).map((r) => r['table']),
          contains('hrm_staff_shifts'),
        );
        expect(
          (await migrated.rawQuery(
            'PRAGMA foreign_key_list(med_links)',
          )).map((r) => r['table']),
          contains('med_assets'),
        );
        expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect(
          (await migrated.rawQuery('PRAGMA user_version'))
              .single['user_version'],
          DatabaseTables.version,
        );
      } finally {
        await database.close();
        await folder.delete(recursive: true);
      }
    },
  );

  test('Invalid limits roll back the roster and catalog in the same system snapshot', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();
    final folder=await Directory.systemTemp.createTemp('kallah_control_');
    final db=await _createDatabase(folder, userId: 101);
    addTearDown(() async { await db.close(); await folder.delete(recursive:true); });
    final session=ActivationSession(username:'owner',licenseKey:'fixture',deviceKey:'fixture',
      databaseKey:'fixture',expiresAt:DateTime.now().add(const Duration(days:1)),
      accessToken:'fixture',deviceUid:'42',tenantUid:db.tenantUid,branchUid:db.branchUid,
      userId:101,roleCode:'owner');
    final data=<String,Object?>{
      'contract':1,'activated':true,'tenant_id':db.tenantUid,'branch_id':db.branchUid,'device_id':'42',
      'current_user':{'user_id':101,'role_code':'owner'},
      'license_expires_at':session.expiresAt.toUtc().toIso8601String(),'catalog_revision':'one',
      'notices_revision':'one','catalog_changed':true,'notices_changed':false,
      'modules':_modules,'features':[],'branch_devices':_devices,'branch_users':_users,
      'plan_limits':{'items':-1},
    };
    final worker=SystemSyncEngine(database:db,initialSession:session,sessionProvider:()async=>session,
      provider:AppDataProvider()..bindDatabase(db),onState:(_,_) {},onCatalogChanged:() async {},
      onSessionRejected:() {},platformOverride:TargetPlatform.windows,
      installedVersionOverride:'1.0',installedBuildNumberOverride:3,
      client:MockClient((_) async=>http.Response(jsonEncode({'success':true,'data':data}),200)));
    addTearDown(worker.dispose);
    worker.activate();
    expect(await worker.syncNow(),isFalse);
    expect(await db.hasSystemRoster(),isFalse);
    expect(await db.hasSystemCatalog(),isFalse);
    data['plan_limits']={'items':10};
    expect(await worker.syncNow(),isTrue);
    expect(await db.hasSystemRoster(),isTrue);
    expect(await db.hasSystemCatalog(),isTrue);
    expect(await db.pendingPush(),isEmpty);
  });

  test('Device-to-user assignment and plan limits stay in scoped local SQLite',
      () async {
    final folder = await Directory.systemTemp.createTemp('kallah_system_local_');
    final db = await _createDatabase(folder, userId: 102);
    try {
      await db.applySystemRoster(devices: _devices, users: _users);
      final roster = await db.readSystemRoster();
      expect(roster, isNotNull);
      final devices = roster!['devices'] as List;
      final users = roster['users'] as List;
      expect(devices[0]['assigned_user_name'], 'Shop Owner');
      expect(devices[0]['assigned_role_code'], 'OWNER');
      expect(await db.readCurrentDeviceRole(), 'OWNER');
      expect(await db.readCurrentUserRole(), 'MANAGER');
      expect((await db.readCurrentUser())?['user_id'], 102);
      expect(devices[1]['assigned_user_name'], 'Shop Manager');
      expect(users[0]['assigned_devices'], contains('Cash Counter Tablet'));

      await db.applySystemPlan(
        plan: {
          'code': 'gold', 'name': 'Gold', 'status': 'ACTIVE',
          'valid_until': '2027-11-20T00:00:00Z',
        },
        limits: {'employees': 12, 'products': 4000},
      );
      final provider = AppDataProvider()..bindDatabase(db);
      expect((await provider.read('plan.current') as Map)['name'], 'Gold');
      expect((await provider.read('plan.import_limits') as Map)['products'], 4000);
      final displayDevices = await provider.read('branch.devices') as List;
      expect(displayDevices.first['assigned_user'], 'Shop Owner');
      expect(displayDevices.first['label'], 'Cash Counter Tablet');
      expect(displayDevices.first.containsKey('device_id'), isFalse);

      final rows = await db.open();
      final settings = await rows.query('app_settings',
        where: "setting_key IN (?, ?) AND scope_type='BRANCH' "
            "AND scope_uid='test-branch'",
        whereArgs: ['plan.current', 'plan.import_limits']);
      expect(settings.length, 2);
      expect(settings.every((row) => row['sync_status'] == 'SYNCED'), isTrue);
      final planPush = await rows.query('syn_queue',
          where: "direction='PUSH' AND table_name='app_settings'");
      expect(planPush, isEmpty);
      await expectLater(db.applySystemPlan(
          limits: {'employees': -1}), throwsFormatException);
      expect((await db.readSystemPlan('plan.import_limits'))!['employees'], 12);

      final badDevices = <Map<String, dynamic>>[
        {..._devices.first, 'assigned_user_id': 999}, _devices.last,
      ];
      await expectLater(db.applySystemRoster(
          devices: badDevices, users: _users), throwsFormatException);
      expect((await db.readSystemRoster())!['devices'][0]['assigned_user_id'], 101);

      // No assignment in a newer hourly roster clears the old one.
      await db.applySystemRoster(
          devices: [
            {..._devices.first}..remove('assigned_user_id'),
            _devices.last,
          ], users: _users);
      expect((await db.readSystemRoster())!['devices'][0]['assigned_user_name'],
          isNull);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test(
    'Authoritative catalog removes obsolete rows and preserves flags and IDs',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'kallah_exact_catalog_',
      );
      final db = await _createDatabase(folder);
      addTearDown(() async {
        await db.close();
        await folder.delete(recursive: true);
      });
      var raw = await db.open();
      final current = <Map<String, dynamic>>[
        for (var i = 0; i < 564; i++)
          {
            'module_key': 'sales',
            'feature_key': 'sales.current.function_$i',
            'enabled': i.isEven,
            'reason_code': i.isEven ? 'ROLE_GRANTED' : 'ROLE_DENIED',
          },
      ];
      await db.applySystemCatalog(
        modules: _modules,
        features: [
          ...current,
          for (var i = 0; i < 362; i++)
            {
              'module_key': 'suppliers',
              'feature_key': 'suppliers.old_$i',
              'enabled': false,
            },
        ],
        assetModules: _seed,
      );
      final stableModule = (await raw.query(
        'app_modules',
        where: "module_key='sales'",
      )).single;
      final stableFeature = (await raw.query(
        'app_features',
        where: "feature_key='sales.current.function_0'",
      )).single;
      final branchId = stableFeature['branch_id'];
      await raw.insert('app_features', {
        'feature_uid': 'old-global',
        'module_id': stableModule['module_id'],
        'feature_key': 'sales.old_global',
        'enabled': 1,
      });
      await raw.update(
        'app_features',
        {'feature_uid': 'old-local-row', 'deleted_at_ms': 123},
        where: 'feature_id=?',
        whereArgs: [stableFeature['feature_id']],
      );
      // Simulate an existing v9 device with the old unconditional guard.
      await raw.execute('DROP TRIGGER trg_app_features_no_delete');
      await raw.execute(
        'CREATE TRIGGER trg_app_features_no_delete '
        'BEFORE DELETE ON app_features BEGIN '
        "SELECT RAISE(ABORT, 'Old catalog guard'); END",
      );
      await db.close();
      raw = await db.open();
      final latestModules = [
        _modules[0],
        {..._modules[1], 'enabled': false},
      ];
      await db.applySystemCatalog(
        modules: latestModules,
        features: current,
        assetModules: _seed,
      );
      expect((await raw.query('app_features')).length, 564);
      expect((await raw.query('app_modules')).length, 2);
      final restored = (await raw.query(
        'app_features',
        where: 'feature_id=?',
        whereArgs: [stableFeature['feature_id']],
      )).single;
      expect(restored['branch_id'], branchId);
      expect(restored['deleted_at_ms'], isNull);
      expect(restored['enabled'], 1);
      expect(
        jsonDecode(restored['config_json'] as String)['reason_code'],
        'ROLE_GRANTED',
      );
      expect((await raw.query('app_features', where: 'enabled=0')).length, 282);
      expect(
        (await raw.query(
          'app_modules',
          where: 'module_id=?',
          whereArgs: [stableModule['module_id']],
        )).single['enabled'],
        0,
      );
      await db.applySystemCatalog(
        modules: latestModules,
        features: current,
        assetModules: _seed,
      );
      expect((await raw.query('app_features')).length, 564);
      expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.pendingPush(), isEmpty);
      await expectLater(raw.delete('app_features'), throwsA(anything));
      await expectLater(raw.delete('app_modules'), throwsA(anything));
      await db.applySystemCatalog(
        modules: const [],
        features: const [],
        assetModules: _seed,
      );
      expect(await raw.query('app_features'), isEmpty);
      expect(await raw.query('app_modules'), isEmpty);
      await expectLater(raw.delete('org_branches'), throwsA(anything));
    },
  );

  test('Catalog reparenting handles duplicates and preserves other branch controls', () async {
    final folder = await Directory.systemTemp.createTemp(
      'kallah_catalog_scope_',
    );
    final db = await _createDatabase(folder);
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    const feature = {
      'module_key': 'sales',
      'feature_key': 'sales.history.open',
      'enabled': true,
    };
    await db.applySystemCatalog(
      modules: _modules,
      features: const [feature],
      assetModules: _seed,
    );
    final raw = await db.open();
    final old = (await raw.query('app_features')).single;
    final otherModule = (await raw.query(
      'app_modules',
      where: "module_key='dashboard'",
    )).single['module_id'];
    await raw.insert('app_features', {
      'feature_uid': 'legacy-duplicate',
      'module_id': otherModule,
      'branch_id': old['branch_id'],
      'feature_key': feature['feature_key'],
      'enabled': 0,
    });
    final otherBranch = await raw.insert('org_branches', {
      'tenant_uid': 'test-tenant',
      'branch_uid': 'other',
      'branch_code': 'OTHER',
      'name': 'Other',
      'business_type': 'retail',
    });
    final otherId = await raw.insert('app_features', {
      'feature_uid': 'other-branch-feature',
      'module_id': otherModule,
      'branch_id': otherBranch,
      'feature_key': 'dashboard.other',
      'enabled': 0,
    });
    await db.applySystemCatalog(
      modules: _modules,
      features: [
        {...feature, 'module_key': 'dashboard', 'enabled': false},
      ],
      assetModules: _seed,
    );
    expect((await raw.query('app_features')).length, 2);
    final moved = (await raw.query(
      'app_features',
      where: 'feature_id=?',
      whereArgs: [old['feature_id']],
    )).single;
    expect(moved['module_id'], otherModule);
    expect(moved['enabled'], 0);
    await raw.transaction((txn) async {
      await txn.insert('syn_queue', {
        'event_uid': 'scope-guard',
        'direction': 'PULL',
        'status': 'APPLYING',
        'table_name': 'app_modules',
        'record_uid': 'test-branch',
        'changes_json': '{}',
        'device_uid': '42',
        'branch_uid': 'test-branch',
        'created_at': 1,
      });
      await expectLater(
        txn.delete('app_features', where: 'feature_id=?', whereArgs: [otherId]),
        throwsA(anything),
      );
      await expectLater(txn.delete('org_branches'), throwsA(anything));
      await txn.delete(
        'syn_queue',
        where: 'event_uid=?',
        whereArgs: ['scope-guard'],
      );
    });
    expect(
      (await raw.query(
        'app_features',
        where: 'feature_id=?',
        whereArgs: [otherId],
      )).single['enabled'],
      0,
    );
    await expectLater(
      db.applySystemCatalog(
        modules: _modules,
        features: [
          {...feature, 'module_key': 'unknown'},
        ],
        assetModules: _seed,
      ),
      throwsFormatException,
    );
    expect((await raw.query('app_features')).length, 2);
    await expectLater(
      raw.transaction((txn) async {
        await db.applySystemCatalog(
          modules: _modules,
          features: const [],
          assetModules: _seed,
          transaction: txn,
        );
        throw StateError('Later snapshot failure');
      }),
      throwsStateError,
    );
    expect((await raw.query('app_features')).length, 2);
    await expectLater(raw.delete('app_features'), throwsA(anything));
    expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(await db.pendingPush(), isEmpty);
  });

  test('Exact catalog cache refetches old installations and advances only after commit', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final folder = await Directory.systemTemp.createTemp(
      'kallah_catalog_cache_',
    );
    final db = await _createDatabase(folder, userId: 101);
    addTearDown(() async {
      await db.close();
      await folder.delete(recursive: true);
    });
    const prefix = 'kallah.system.v1.tst.test-tenant.test-branch.42';
    await SharedPreferencesAsync().setString('$prefix.catalog', 'old-revision');
    final session = ActivationSession(
      username: 'owner',
      licenseKey: 'fixture',
      deviceKey: 'fixture',
      databaseKey: 'fixture',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
      accessToken: 'fixture',
      deviceUid: '42',
      tenantUid: db.tenantUid,
      branchUid: db.branchUid,
      userId: 101,
      roleCode: 'owner',
      environment: 'tst',
      apiBaseUrl: 'https://api.kallah.in/tst',
    );
    var invalid = true;
    ActivationException? sessionError;
    var sessionRejections = 0;
    final revisions = <String?>[];
    final client = MockClient((request) async {
      if (!request.url.path.endsWith('/devices/system-sync')) {
        return http.Response('{}', 404);
      }
      expect(request.headers['X-Kallah-Env'], 'tst');
      expect(request.url.path, '/tst/api/v1/devices/system-sync');
      revisions.add(request.url.queryParameters['catalog_revision']);
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'contract': 1,
            'activated': true,
            'tenant_id': db.tenantUid,
            'branch_id': db.branchUid,
            'device_id': '42',
            'current_user': {'user_id': 101, 'role_code': 'owner'},
            'license_expires_at': session.expiresAt.toUtc().toIso8601String(),
            'catalog_revision': 'exact-revision',
            'notices_revision': 'one',
            'catalog_changed': true,
            'notices_changed': false,
            'modules': _modules,
            'features': [],
            'branch_devices': _devices,
            'branch_users': _users,
            'plan_limits': {'items': invalid ? -1 : 10},
          },
        }),
        200,
      );
    });
    addTearDown(client.close);
    SystemSyncEngine worker() => SystemSyncEngine(
      database: db,
      initialSession: session,
      sessionProvider: () async {
        if (sessionError != null) throw sessionError;
        return session;
      },
      provider: AppDataProvider()..bindDatabase(db),
      onState: (_, _) {},
      onCatalogChanged: () async {},
      onSessionRejected: () => sessionRejections++,
      installedVersionOverride: '1.1.0',
      installedBuildNumberOverride: 4,
      client: client,
    );
    final first = worker()..activate();
    addTearDown(first.dispose);
    expect(await first.syncNow(), isFalse);
    expect(
      await SharedPreferencesAsync().getString('$prefix.catalog.exact.v1'),
      isNull,
    );
    invalid = false;
    expect(await first.syncNow(), isTrue);
    first.dispose();
    final next = worker()..activate();
    addTearDown(next.dispose);
    expect(await next.syncNow(), isTrue);
    expect(revisions, [null, null, 'exact-revision']);
    sessionError = const ActivationException(
      'Refresh unavailable',
      requiresActivation: false,
    );
    expect(await next.syncNow(), isFalse);
    expect(sessionRejections, 0);
    sessionError = const ActivationException(
      'Session revoked',
      statusCode: 401,
    );
    expect(await next.syncNow(), isFalse);
    expect(sessionRejections, 1);
  });

  test('SQLite module title, order and visibility survive catalog refresh',
      () async {
    final folder = await Directory.systemTemp.createTemp('kallah_module_sql_');
    final db = await _createDatabase(folder);
    try {
      await db.applySystemCatalog(
          modules: _modules, features: const [], assetModules: _seed);
      final provider = AppDataProvider()..bindDatabase(db);
      var modules = await provider.read('modules') as List<Map<String, dynamic>>;
      expect(modules.length, 3);
      expect(modules.first['title'], 'Dashboard');
      expect(modules.last['status'], 'disable');

      // This local SQL edit must immediately drive the menu, not JSON.
      await db.transaction((txn) async {
        await txn.update('app_modules', {
          'title': 'Express Billing',
          'display_order': 1,
          'enabled': 0,
        }, where: 'module_key=?', whereArgs: ['sales']);
      });
      modules = await provider.read('modules') as List<Map<String, dynamic>>;
      final sales = modules.singleWhere((m) => m['id'] == 'sales');
      expect(sales['title'], 'Express Billing');
      expect(sales['status'], 'disable');
      expect(modules.first['id'], 'dashboard');

      // Hourly system catalog can refresh availability but cannot overwrite
      // existing SQLite label/icon/order using bundled JSON.
      await db.applySystemCatalog(
        modules: _modules, features: const [],
        assetModules: [
          for (final entry in _seed)
            {...entry, 'title': 'OUTDATED JSON NAME'},
        ],
      );
      modules = await provider.read('modules') as List<Map<String, dynamic>>;
      expect(modules.singleWhere((m) => m['id'] == 'sales')['title'],
          'Express Billing');
      expect(modules.singleWhere((m) => m['id'] == 'sales')['status'], 'enable');
      expect(modules.singleWhere((m) => m['id'] == 'suppliers')['status'],
          'disable');

      final raw = await db.open();
      expect((await raw.rawQuery('PRAGMA user_version')).single['user_version'],
          DatabaseTables.version);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test('New Hosting Credit group and denied feature appear in real SQLite',
      () async {
    final folder = await Directory.systemTemp.createTemp(
        'kallah_dynamic_credit_');
    final database = await _createDatabase(folder);
    try {
      final snapshot = <Map<String, dynamic>>[
        ..._modules,
        {'module_key': 'credit', 'title': 'Credit', 'enabled': false},
      ];
      final features = <Map<String, dynamic>>[
        {
          'module_key': 'credit',
          'feature_key': 'credit',
          'feature_name': 'Credit & Dues',
          'feature_group': 'Credit',
          'enabled': false,
          'reason_code': 'PLAN_ENTITLEMENT_REQUIRED',
        },
      ];
      await database.applySystemCatalog(
        modules: snapshot, features: features, assetModules: _seed);
      final sql = await database.open();
      var credits = await sql.query('app_modules',
          where: 'module_key=?', whereArgs: ['credit']);
      expect(credits.length, 1);
      expect(credits.single['title'], 'Credit');
      expect(credits.single['group_key'], 'BUSINESS MANAGEMENT');
      expect(credits.single['enabled'], 0);
      expect(credits.single['icon_key'], 'account_balance_wallet');

      var creditFeatures = await sql.rawQuery(
        'SELECT f.feature_key,f.enabled,f.config_json,m.module_key '
        'FROM app_features f JOIN app_modules m ON m.module_id=f.module_id '
        'WHERE f.feature_key=?',
        ['credit'],
      );
      expect(creditFeatures.length, 1);
      expect(creditFeatures.single['module_key'], 'credit');
      expect(creditFeatures.single['enabled'], 0);
      final config = jsonDecode(
          creditFeatures.single['config_json'] as String) as Map;
      expect(config['feature_name'], 'Credit & Dues');
      expect(config['feature_group'], 'Credit');
      final provider = AppDataProvider()..bindDatabase(database);
      var menu = await provider.read('modules') as List<Map<String, dynamic>>;
      expect(menu.singleWhere((m) => m['id'] == 'credit')['title'], 'Credit');
      expect(menu.singleWhere((m) => m['id'] == 'credit')['status'], 'disable');

      // Access changes update 0/1 only, without duplicating modules/features.
      await database.applySystemCatalog(
        modules: [
          ..._modules,
          {'module_key': 'credit', 'title': 'Credit', 'enabled': true},
        ],
        features: [
          {...features.single, 'enabled': true, 'reason_code': 'ROLE_GRANTED'},
        ],
        assetModules: _seed,
      );
      menu = await provider.read('modules') as List<Map<String, dynamic>>;
      expect(menu.singleWhere((m) => m['id'] == 'credit')['status'], 'enable');
      expect((await sql.query('app_modules',
          where: 'module_key=?', whereArgs: ['credit'])).length, 1);
      expect((await sql.query('app_features',
          where: 'feature_key=?', whereArgs: ['credit'])).length, 1);

      // If Hosting changes feature_group, reparent stable feature_uid.
      await database.applySystemCatalog(
        modules: [
          ..._modules,
          {'module_key': 'loans', 'title': 'Loans', 'enabled': true},
        ],
        features: [
          {
            ...features.single,
            'module_key': 'loans',
            'feature_group': 'Loans',
            'enabled': true,
            'reason_code': 'ROLE_GRANTED',
          },
        ],
        assetModules: _seed,
      );
      creditFeatures = await sql.rawQuery(
        'SELECT f.feature_key,m.module_key '
        'FROM app_features f JOIN app_modules m ON m.module_id=f.module_id '
        'WHERE f.feature_key=?',
        ['credit'],
      );
      expect(creditFeatures.length, 1);
      expect(creditFeatures.single['module_key'], 'loans');
      expect(await sql.query('app_modules',
          where: 'module_key=?', whereArgs: ['credit']), isEmpty);
      expect((await sql.query('app_modules',
          where: 'module_key=?', whereArgs: ['loans'])).single['title'], 'Loans');
      expect(await sql.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await database.pendingPush(), isEmpty);
    } finally {
      await database.close();
      await folder.delete(recursive: true);
    }
  });

  test('Old version 4 device rows upgrade without being deleted', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_v4_migration_');
    final databaseKey = base64UrlEncode(List<int>.generate(32,(i)=>i+1));
    final db = AppDatabase(databaseFactory:databaseFactoryFfiNoIsolate,
      databasePath:path.join(folder.path,'kallah.db'),databaseKey:databaseKey,
      tenantUid:'test-tenant',branchUid:'test-branch', deviceId:42);
    final keyHex = base64Url.decode(databaseKey).map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
    try {
      final opened = await databaseFactoryFfiNoIsolate.openDatabase(path.join(folder.path,'kallah.db'),
        options:OpenDatabaseOptions(version:4,onConfigure:(db) async {
          await db.execute("PRAGMA key = \"x'$keyHex'\"");
          await db.execute('PRAGMA foreign_keys=ON');
        }, onCreate:(db,_) async {
          await DatabaseTables.createLegacySchema(db);
          for (final name in ['sync_queue','media_assets','media_links']) {
            await db.execute('ALTER TABLE ${DatabaseTables.version7TableRenames[name]} RENAME TO $name');
          }
        }));
      final branch = await opened.insert('org_branches',{'tenant_uid':'test-tenant',
        'branch_uid':'test-branch','branch_code':'B','business_type':'retail','name':'Branch'});
      await opened.execute('DROP TABLE org_devices');
      await opened.execute('CREATE TABLE org_devices ('
          'device_id INTEGER PRIMARY KEY, '
          'branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id), '
          'device_label TEXT NOT NULL, '
          "platform TEXT NOT NULL CHECK(platform IN ('android','windows','web')), "
          "status TEXT NOT NULL CHECK(status IN ('active','disabled'))"
          ')');
      await opened.insert('org_devices', {
        'device_id': 42, 'branch_id': branch, 'device_label': 'Existing Tablet',
        'platform': 'android', 'status': 'active',
      });
      await opened.close();
      final migrated = await db.open();
      final columns = await migrated.rawQuery('PRAGMA table_info(org_devices)');
      expect(columns.any((row) => row['name'] == 'assigned_user_id'), isTrue);
      final rows = await migrated.query('org_devices');
      expect(rows.single['device_label'], 'Existing Tablet');
      expect(rows.single['assigned_user_id'], isNull);
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test(
      'R2 app update check populates notice, downloads APK and invokes Android installer',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final folder = await Directory.systemTemp.createTemp('kallah_r2_update_');
    final db = await _createDatabase(folder);
    const fakeApkBytes = <int>[0x50, 0x4B, 0x03, 0x04, 0xAA, 0xBB, 0xCC, 0xDD];
    final fakeSha256 = 'a' * 64;
    String? installedApkPath;
    String? installedSha256;

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/v1/app-updates/latest') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'app': 'kallah-pos',
              'platform': 'android',
              'release_available': true,
              'version': '1.0',
              'version_code': 3,
              'force_update': false,
              'release_notes': 'KALLAH POS 1.0 (build 3) bug fixes',
              'sha256': fakeSha256,
              'file_size_bytes': fakeApkBytes.length,
              'download_url':
                  'https://r2.example.invalid/kallah-pos-v1.0.0-b3.apk',
              'url_expires_in_seconds': 600,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.host == 'r2.example.invalid') {
        return http.Response.bytes(
          fakeApkBytes,
          200,
          headers: {'content-length': '${fakeApkBytes.length}'},
        );
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'contract': 1,
            'activated': true,
            'tenant_id': 'test-tenant',
            'branch_id': 'test-branch',
            'device_id': '42',
            'current_user': {'user_id': 42, 'role_code': 'owner'},
            'license_expires_at': '2027-11-20T00:00:00Z',
            'catalog_revision': 'c' * 64,
            'catalog_changed': false,
            'notices_revision': 'n' * 64,
            'notices_changed': false,
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final session = ActivationSession(
      username: 'owner',
      licenseKey: 'LIC-TEST',
      deviceKey: 'DEV-TEST',
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      expiresAt: DateTime.utc(2027, 11, 20),
      tenantUid: 'test-tenant',
      branchUid: 'test-branch',
      deviceUid: '42',
      userId: 42,
      roleCode: 'owner',
      accessToken: 'test-token',
    );
    List<SystemNotice> currentNotices = const [];
    final worker = SystemSyncEngine(
      database: db,
      initialSession: session,
      sessionProvider: () async => session,
      provider: AppDataProvider()..bindDatabase(db),
      onState: (_, notices) => currentNotices = notices,
      onCatalogChanged: () async {},
      onSessionRejected: () {},
      client: mockClient,
      tempDirectoryProvider: () async => folder,
      installedVersionOverride: '1.0.0',
      installedBuildNumberOverride: 2,
      platformOverride: TargetPlatform.android,
      apkInstaller: (apkPath, expectedSha256) async {
        installedApkPath = apkPath;
        installedSha256 = expectedSha256;
      },
    );

    try {
      worker.activate();
      await worker.syncNow();
      for (var i = 0; i < 100 && currentNotices.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(currentNotices, hasLength(1));
      final notice = currentNotices.single;
      expect(notice.isR2Update, isTrue);
      expect(notice.title, contains('v1.0'));

      final updateTriggered = await worker.installUpdate(notice);
      expect(updateTriggered, isTrue);
      expect(installedSha256, fakeSha256);
      expect(installedApkPath, isNotNull);
      expect(File(installedApkPath!).readAsBytesSync(), fakeApkBytes);

      await worker.dismissAll();
      expect(currentNotices, isEmpty);
    } finally {
      worker.dispose();
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  test(
      'Windows R2 app update checks platform=windows, verifies SHA-256 and invokes Windows installer',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final folder =
        await Directory.systemTemp.createTemp('kallah_r2_win_update_');
    final db = await _createDatabase(folder);
    const fakeExeBytes = <int>[0x4D, 0x5A, 0x90, 0x00, 0x11, 0x22, 0x33, 0x44];
    final digest = await Sha256().hash(fakeExeBytes);
    final validSha256 = digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toLowerCase();
    var reportedSha256 = validSha256;
    String? installedExePath;
    String? installedSha256;
    final requestedPlatforms = <String>[];

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/v1/app-updates/latest') {
        requestedPlatforms.add(request.url.queryParameters['platform'] ?? '');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'app': 'kallah-pos',
              'platform': 'windows',
              'release_available': true,
              'version': '1.0',
              'version_code': 4,
              'force_update': false,
              'release_notes': 'KALLAH POS 1.0 (build 4) Windows installer',
              'sha256': reportedSha256,
              'file_size_bytes': fakeExeBytes.length,
              'download_url':
                  'https://r2.example.invalid/kallah-pos-setup-v1.0.0-b4.exe',
              'url_expires_in_seconds': 600,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.host == 'r2.example.invalid') {
        return http.Response.bytes(
          fakeExeBytes,
          200,
          headers: {'content-length': '${fakeExeBytes.length}'},
        );
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'contract': 1,
            'activated': true,
            'tenant_id': 'test-tenant',
            'branch_id': 'test-branch',
            'device_id': '43',
            'current_user': {'user_id': 42, 'role_code': 'owner'},
            'license_expires_at': '2027-11-20T00:00:00Z',
            'catalog_revision': 'c' * 64,
            'catalog_changed': false,
            'notices_revision': 'n' * 64,
            'notices_changed': false,
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final session = ActivationSession(
      username: 'owner',
      licenseKey: 'LIC-TEST',
      deviceKey: 'DEV-TEST',
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      expiresAt: DateTime.utc(2027, 11, 20),
      tenantUid: 'test-tenant',
      branchUid: 'test-branch',
      deviceUid: '43',
      userId: 42,
      roleCode: 'owner',
      accessToken: 'test-token',
    );
    List<SystemNotice> currentNotices = const [];
    final worker = SystemSyncEngine(
      database: db,
      initialSession: session,
      sessionProvider: () async => session,
      provider: AppDataProvider()..bindDatabase(db),
      onState: (_, notices) => currentNotices = notices,
      onCatalogChanged: () async {},
      onSessionRejected: () {},
      client: mockClient,
      tempDirectoryProvider: () async => folder,
      installedVersionOverride: '1.0.0',
      installedBuildNumberOverride: 3,
      platformOverride: TargetPlatform.windows,
      windowsInstaller: (exePath, expectedSha256) async {
        installedExePath = exePath;
        installedSha256 = expectedSha256;
      },
    );

    try {
      worker.activate();
      await worker.syncNow();
      for (var i = 0; i < 100 && currentNotices.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(requestedPlatforms, contains('windows'));
      expect(currentNotices, hasLength(1));
      final notice = currentNotices.single;
      expect(notice.isR2Update, isTrue);
      expect(notice.id, 'r2-app-update:1.0:4');

      // 1. Tampered SHA-256 must abort before invoking installer.
      reportedSha256 = 'f' * 64;
      final badAttempt = await worker.installUpdate(notice);
      expect(badAttempt, isFalse);
      expect(worker.updateError, contains('checksum mismatch'));
      expect(installedExePath, isNull);

      // 2. Valid SHA-256 downloads .exe and hands off to Windows installer.
      reportedSha256 = validSha256;
      final ok = await worker.installUpdate(notice);
      expect(ok, isTrue);
      expect(installedSha256, validSha256);
      expect(installedExePath, isNotNull);
      expect(installedExePath!, endsWith('kallah-pos-setup-b4.exe'));
      expect(File(installedExePath!).readAsBytesSync(), fakeExeBytes);
    } finally {
      worker.dispose();
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets('SystemNoticeBar renders Update button for R2 app update notices',
      (WidgetTester tester) async {
    final notice = SystemNotice(
      id: 'r2-app-update:1.0:3',
      kind: 'app_update',
      title: 'App Update Available · v1.0',
      message: 'KALLAH POS 1.0 (build 3) bug fixes',
      dismissPolicy: 'repeat',
      condition: {
        'until_app_version': '1.0',
        'until_version_code': 3,
        'sha256': 'a' * 64,
        'force_update': false,
        'r2_update': true,
      },
    );
    SystemNotice? tappedNotice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SystemNoticeBar(
            notices: [notice],
            onDismiss: (_) {},
            onUpdate: (target) => tappedNotice = target,
          ),
        ),
      ),
    );
    final updateBtn = find.byKey(
      ValueKey('system-notice-update-${notice.id}'),
    );
    expect(updateBtn, findsOneWidget);
    await tester.tap(updateBtn);
    await tester.pump();
    expect(tappedNotice?.id, notice.id);
  });

  test('Module.submodule catalog flags expose only enabled tabs', () async {
    final folder = await Directory.systemTemp.createTemp('kallah_submodule_flags_');
    final database = await _createDatabase(folder);
    try {
      await database.applySystemCatalog(
        modules: const [
          {'module_key': 'inventory', 'title': 'Inventory & Stock', 'enabled': true},
          {'module_key': 'sales', 'title': 'Sales & Billing', 'enabled': true},
        ],
        features: const [
          {'module_key': 'inventory', 'feature_key': 'Inventory.Products', 'enabled': true},
          {'module_key': 'inventory', 'feature_key': 'Inventory.StockAdjustment', 'enabled': false},
          {'module_key': 'sales', 'feature_key': 'Sales.NewSale', 'enabled': true},
          {'module_key': 'sales', 'feature_key': 'Sales.SalesHistory', 'enabled': true},
          {'module_key': 'sales', 'feature_key': 'Sales.SalesHistory.open', 'enabled': true},
        ],
        assetModules: const [
          {'id': 'inventory', 'title': 'Inventory & Stock', 'group': 'YOUR SHOP', 'icon': 'inventory', 'order': 2},
          {'id': 'sales', 'title': 'Sales & Billing', 'group': 'YOUR SHOP', 'icon': 'point_of_sale', 'order': 3},
        ],
      );

      final provider = AppDataProvider()..bindDatabase(database);
      expect(
        await provider.readEnabledSubmodules('inventory', const {
          'products': ['Products'],
          'count': ['StockAdjustment'],
        }),
        {'products'},
      );
      expect(
        await provider.readEnabledSubmodules('sales', const {
          'billing': ['NewSale'],
          'history': ['SalesHistory'],
        }),
        {'billing', 'history'},
      );
      expect(await database.pendingPush(), isEmpty);
    } finally {
      await database.close();
      await folder.delete(recursive: true);
    }
  });

  test('Hosting tenant_name is cached without adding a table or PUSH event',
      () async {
    final folder = await Directory.systemTemp.createTemp('kallah_tenant_name_');
    final database = await _createDatabase(folder);
    try {
      await database.upsertHostedBranch(
        hostedTenantUid: 'test-tenant',
        hostedBranchUid: 'test-branch',
        hostedTenantName: 'KALLAH Retail Group',
        hostedBranchCode: 'BR-1',
        hostedBranchName: 'Demo Shop',
        hostedBusinessType: 'retail',
      );
      final provider = AppDataProvider()..bindDatabase(database);
      expect(
        (await provider.read('business') as Map)['name'],
        'KALLAH Retail Group',
      );
      final sql = await database.open();
      final setting = await sql.query(
        'app_settings',
        where: "scope_type='TENANT' AND scope_uid='test-tenant' "
            "AND setting_key='tenant.name'",
      );
      expect(setting, hasLength(1));
      expect(await database.pendingPush(), isEmpty);
      expect(await sql.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await database.close();
      await folder.delete(recursive: true);
    }
  });

  test(
      'Activation + SystemSyncEngine populates all expected SQLite tables even if write lease is rejected',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final folder = await Directory.systemTemp.createTemp('kallah_full_sync_');
    final database = await _createDatabase(folder, userId: 77);
    try {
      final provider = AppDataProvider()..bindDatabase(database);
      final session = ActivationSession(
        username: 'senior@kallah.test',
        licenseKey: 'LIC-1',
        deviceKey: 'DEV-1',
        databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 60)),
        accessToken: 'test-access-token',
        tenantUid: 'test-tenant',
        branchUid: 'test-branch',
        deviceUid: '42',
        userId: 77,
        roleCode: 'senior_employee',
      );
      final expiry = DateTime.now().toUtc().add(const Duration(days: 60));
      final payload = {
        'success': true,
        'data': {
          'contract': 1,
          'activated': true,
          'tenant_id': 'test-tenant',
          'branch_id': 'test-branch',
          'device_id': 42,
          'current_user': {'user_id': 77, 'role_code': 'senior_employee'},
          'license_expires_at': expiry.toIso8601String(),
          'catalog_revision': List.filled(64, 'a').join(),
          'catalog_changed': true,
          'business': {'tenant_name': 'Aadhavan Home and Hardware'},
          'modules': [
            {
              'module_key': 'dashboard',
              'title': 'Dashboard',
              'group_key': 'YOUR SHOP',
              'icon_key': 'space_dashboard',
              'display_order': 1,
              'enabled': true,
            },
            {
              'module_key': 'sales',
              'title': 'Sales & Billing',
              'group_key': 'YOUR SHOP',
              'icon_key': 'point_of_sale',
              'display_order': 2,
              'enabled': true,
            },
            {
              'module_key': 'administration',
              'title': 'Administration',
              'group_key': 'BUSINESS MANAGEMENT',
              'icon_key': 'admin_panel_settings',
              'display_order': 14,
              'enabled': false,
            },
          ],
          'features': [
            {
              'module_key': 'dashboard',
              'feature_key': 'dashboard.view',
              'feature_name': 'Dashboard View',
              'feature_group': 'Dashboard',
              'enabled': true,
              'reason_code': 'ROLE_GRANTED',
            },
            {
              'module_key': 'sales',
              'feature_key': 'Sales.NewSale',
              'feature_name': 'New Sale',
              'feature_group': 'Sales & Billing',
              'enabled': true,
              'reason_code': 'ROLE_GRANTED',
            },
            {
              'module_key': 'administration',
              'feature_key': 'admin.view',
              'feature_name': 'Admin View',
              'feature_group': 'Admin',
              'enabled': false,
              'reason_code': 'ROLE_DENIED',
            },
          ],
          'branch_devices': [
            {
              'device_id': 42,
              'label': 'Counter Tablet 1',
              'platform': 'android',
              'status': 'active',
            },
          ],
          'branch_users': [
            {
              'user_id': 77,
              'display_name': 'Senior Staff',
              'role_code': 'senior_employee',
              'status': 'active',
            },
          ],
          'plan': {
            'code': 'gold',
            'name': 'Gold',
            'status': 'ACTIVE',
            'valid_until': expiry.toIso8601String(),
          },
          'plan_limits': {'devices': 4},
          'notices_revision': List.filled(64, 'b').join(),
          'notices_changed': true,
          'notices': const [],
          'app_updates_configured': false,
          // Deliberately invalid envelope to prove lease rejection never blocks System Sync.
          'signed_write_lease': 'invalid.lease.envelope',
        },
      };

      var catalogReloads = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/devices/system-sync') {
          return http.Response(jsonEncode(payload), 200);
        }
        return http.Response('{"success":false}', 404);
      });
      final engine = SystemSyncEngine(
        database: database,
        initialSession: session,
        sessionProvider: () async => session,
        provider: provider,
        onState: (_, _) {},
        onCatalogChanged: () async => catalogReloads++,
        onSessionRejected: () => fail('Valid session must not be rejected'),
        client: client,
        installedVersionOverride: '1.0.0',
        installedBuildNumberOverride: 1,
        writeLeases: WriteLeaseAuthority.pinned(
          installation: 'inst-1',
          verifier: SignedEnvelopeVerifier(),
        ),
      );
      engine.activate();
      final ok = await engine.syncNow();
      expect(ok, isTrue);
      expect(catalogReloads, 1);

      final sql = await database.open();
      // 1. org_branches
      final branches = await sql.query('org_branches');
      expect(branches, hasLength(1));
      // 2. org_devices
      final devices = await sql.query('org_devices');
      expect(devices, hasLength(1));
      expect(devices.single['device_id'], 42);
      expect(devices.single['device_label'], 'Counter Tablet 1');
      // 3. org_users
      final users = await sql.query('org_users');
      expect(users, hasLength(1));
      expect(users.single['user_id'], 77);
      expect(users.single['display_name'], 'Senior Staff');
      // 4. org_user_branches (assigned role)
      final roles = await sql.query('org_user_branches');
      expect(roles, hasLength(1));
      expect(roles.single['role_code'], 'SENIOR_EMPLOYEE');
      expect(await database.readCurrentUserRole(), 'SENIOR_EMPLOYEE');
      expect((await database.readCurrentUser())?['user_id'], 77);
      // 5. app_modules (Hosting metadata + enabled flags)
      final modules = await provider.read('modules') as List<Map<String, dynamic>>;
      expect(modules.map((m) => m['id']), ['dashboard', 'sales', 'administration']);
      expect(modules.singleWhere((m) => m['id'] == 'dashboard')['status'], 'enable');
      expect(modules.singleWhere((m) => m['id'] == 'sales')['status'], 'enable');
      expect(modules.singleWhere((m) => m['id'] == 'administration')['status'], 'disable');
      // 6. app_features (submodule permissions)
      expect(
        await provider.readEnabledSubmodules('sales', const {
          'billing': ['NewSale'],
          'history': ['SalesHistory'],
        }),
        {'billing'},
      );
      // 7. app_settings (tenant business name + plan + plan limits)
      expect((await provider.read('business') as Map)['name'], 'Aadhavan Home and Hardware');
      expect((await provider.read('plan.current') as Map)['code'], 'gold');
      expect((await provider.read('plan.import_limits') as Map)['devices'], 4);
      expect(await database.pendingPush(), isEmpty);
      expect(await sql.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      engine.dispose();
    } finally {
      await database.close();
      await folder.delete(recursive: true);
    }
  });

  test(
      'AdministrationService enforces all 49 keys, Owner Device Management, '
      'dynamic quota, settings, exports, encrypted backups, and cache cleanup',
      () async {
    expect(AdminFunctionKeys.all.length, 49);
    expect(AdminFunctionKeys.all.toSet().length, 49);

    final folder = await Directory.systemTemp.createTemp('kallah_admin_full_');
    final database = await _createDatabase(folder, userId: 101);
    try {
      await database.applySystemRoster(devices: _devices, users: _users);
      await database.applySystemPlan(
        plan: const {'code': 'gold', 'name': 'Gold', 'status': 'ACTIVE'},
        limits: const {
          'devices': 3,
          'products': 100,
          'customers': 100,
          'suppliers': 50,
          'employees': 10,
          'staff': 10,
          'categories': 50,
          'units': 50,
        },
      );
      await database.applySystemCatalog(
        modules: const [
          {'module_key': 'dashboard', 'title': 'Dashboard', 'enabled': true},
          {'module_key': 'sales', 'title': 'Sales', 'enabled': true},
          {'module_key': 'inventory', 'title': 'Inventory', 'enabled': true},
          {
            'module_key': 'administration',
            'title': 'Administration',
            'enabled': true,
          },
          {'module_key': 'reports', 'title': 'Reports', 'enabled': false},
        ],
        features: [
          for (final key in AdminFunctionKeys.all)
            {
              'module_key': 'administration',
              'feature_key': key,
              'feature_name': key,
              'feature_group': 'Administration',
              'enabled': true,
              'reason_code': 'ROLE_GRANTED',
            },
          {
            'module_key': 'reports',
            'feature_key': 'reports.export_profit',
            'feature_name': 'Export Profit',
            'feature_group': 'Reports',
            'enabled': false,
            'reason_code': 'PLAN_TIER_DENIED',
          },
        ],
        assetModules: _seed,
      );

      final service = AdministrationService(database);

      // 1. Designated Owner Device verified on device #42 (assigned to OWNER #101)
      final policy = await service.loadPolicy();
      expect(policy.isActivated, isTrue);
      expect(policy.actor.verified, isTrue);
      expect(policy.actor.roleCode, 'OWNER');
      expect(policy.actor.isOwnerDevice, isTrue);

      // 2. Owner Device Management: Prepare Staff Device within dynamic quota (2 active / 3 max)
      final enrollUid = await service.requestPrepareStaffDevice(
        deviceLabel: 'Counter 3 Billing',
        platform: 'android',
        staffUserId: 102,
        roleCode: 'MANAGER',
        allowedModules: const ['dashboard', 'sales'],
        reason: 'Festival rush counter',
      );
      expect(enrollUid, startsWith('devenroll:'));

      // Dynamic quota now full (2 active + 1 pending == 3): next attempt MUST fail!
      await expectLater(
        () => service.requestPrepareStaffDevice(
          deviceLabel: 'Counter 4 Overflow',
          platform: 'android',
          staffUserId: 102,
          roleCode: 'EMPLOYEE',
          allowedModules: const ['sales'],
          reason: 'Should fail quota',
        ),
        throwsA(isA<AdminAccessDeniedException>()
            .having((e) => e.requiresPlanUpgrade, 'requiresPlanUpgrade', true)),
      );

      // Cancel pending enrollment -> frees quota slot
      await service.cancelPendingWorkItem(enrollUid, 'Test cleanup');

      // Disallowed module (reports is disabled) MUST be blocked
      await expectLater(
        () => service.requestPrepareStaffDevice(
          deviceLabel: 'Counter X',
          platform: 'windows',
          staffUserId: 102,
          roleCode: 'EMPLOYEE',
          allowedModules: const ['reports'],
          reason: 'Should fail module ceiling',
        ),
        throwsA(isA<AdminAccessDeniedException>()),
      );

      // Reassignment & revocation of secondary device #43 succeed; self (#42) blocked
      final reassignUid = await service.requestDeviceReassignment(
        targetDeviceId: 43,
        targetUserId: 102,
        targetRoleCode: 'SENIOR_EMPLOYEE',
        reason: 'Shift handoff',
      );
      expect(reassignUid, startsWith('devreassign:'));

      final revokeUid = await service.requestDeviceRevocation(
        targetDeviceId: 43,
        reason: 'Device replaced',
      );
      expect(revokeUid, startsWith('devrevoke:'));

      await expectLater(
        () => service.requestDeviceRevocation(
          targetDeviceId: 42,
          reason: 'Cannot revoke self',
        ),
        throwsA(isA<StateError>()),
      );

      // Role/Function Policy change within plan ceiling works; plan-blocked feature denied
      final polUid = await service.submitRolePermissionPolicyRequest(
        targetRole: 'MANAGER',
        targetUserId: 102,
        requestedGrants: const {
          AdminFunctionKeys.backupSyncCreateEncryptedBackup: true,
        },
        reason: 'Allow manager to take nightly backups',
      );
      expect(polUid, startsWith('polreq:'));

      await expectLater(
        () => service.submitRolePermissionPolicyRequest(
          targetRole: 'MANAGER',
          requestedGrants: const {'reports.export_profit': true},
          reason: 'Should fail plan ceiling',
        ),
        throwsA(isA<AdminAccessDeniedException>()
            .having((e) => e.requiresPlanUpgrade, 'requiresPlanUpgrade', true)),
      );

      // 3. Business Settings: BRANCH settings sync; APP printer settings stay device-local!
      final settingsSnap = await service.loadBusinessSettingsSnapshot();
      final currentSettings = settingsSnap['settings'] as AdminBusinessSettings;
      await service.saveBusinessSettings(
        currentSettings.copyWith(
          invoicePrefix: 'KLP',
          invoicePadWidth: 5,
        ),
        functionKey: AdminFunctionKeys.businessSettingsInvoiceNumbering,
      );
      final pendingBeforePrinter = (await database.pendingPush()).length;
      await service.saveBusinessSettings(
        currentSettings.copyWith(
          billPrinterType: 'USB',
          billPrinterName: 'Epson TM-T82',
        ),
        functionKey: AdminFunctionKeys.businessSettingsPrinterSetup,
      );
      // Device-local printer MUST NOT create a PUSH queue row
      expect((await database.pendingPush()).length, pendingBeforePrinter);

      final reloaded = (await service.loadBusinessSettingsSnapshot())['settings']
          as AdminBusinessSettings;
      expect(reloaded.invoicePrefix, 'KLP');
      expect(reloaded.invoicePreview, 'KLP-2627-00001');
      expect(reloaded.billPrinterName, 'Epson TM-T82');

      await service.restoreBusinessSettingsDefaults();
      final afterReset =
          (await service.loadBusinessSettingsSnapshot())['settings']
              as AdminBusinessSettings;
      expect(afterReset.invoicePrefix, 'INV');
      // Device-local printer is preserved when restoring branch defaults
      expect(afterReset.billPrinterName, 'Epson TM-T82');

      // 4. Redacted export & audit log redaction
      final exportRes = await service.exportDataset(
        ImportType.staff,
        asExcel: false,
      );
      final csv = utf8.decode(exportRes.bytes);
      expect(csv, contains('Shop Owner'));
      expect(csv, isNot(contains('credential')));

      final redacted = AdministrationService.redactSecrets({
        'password': 'secret',
        'access_token': 'tok-123',
        'safe_field': 'ok',
      }) as Map;
      expect(redacted['password'], '***REDACTED***');
      expect(redacted['access_token'], '***REDACTED***');
      expect(redacted['safe_field'], 'ok');

      // 5. Encrypted local backup, restore preview (match & mismatch), retention pruning
      final backupDir = Directory(path.join(folder.path, 'backups'));
      final backup = await service.createEncryptedBackup(
        backupDirOverride: backupDir,
      );
      expect(File(backup.filePath).existsSync(), isTrue);
      expect(backup.sha256.length, 64);

      final previewOk = await service.previewBackupRestore(backup);
      expect(previewOk.eligible, isTrue);
      expect(previewOk.sha256Verified, isTrue);
      expect(previewOk.bindingMatched, isTrue);

      final foreignPreview = await service.previewBackupRestore(
        AdminBackupRecord(
          directoryPath: backup.directoryPath,
          filePath: backup.filePath,
          fileName: backup.fileName,
          tenantUid: 'other-tenant',
          branchUid: backup.branchUid,
          deviceId: backup.deviceId,
          schemaVersion: backup.schemaVersion,
          byteSize: backup.byteSize,
          sha256: backup.sha256,
          createdAtMs: backup.createdAtMs,
          integrity: 'ok',
        ),
      );
      expect(foreignPreview.eligible, isFalse);
      expect(foreignPreview.bindingMatched, isFalse);

      // 6. Safe temp cache cleanup only deletes KALLAH/tmp/apk scratch files
      final tempDir = Directory(path.join(folder.path, 'scratch_temp'));
      await tempDir.create(recursive: true);
      final kallahTemp = File(path.join(tempDir.path, 'kallah_export.tmp'))
        ..writeAsStringSync('temp');
      final unrelated = File(path.join(tempDir.path, 'keep_me.txt'))
        ..writeAsStringSync('keep');
      final previewCache =
          await service.previewTempCacheCleanup(tempDirOverride: tempDir);
      expect(previewCache.filePaths, [kallahTemp.path]);
      final freed =
          await service.executeTempCacheCleanup(tempDirOverride: tempDir);
      expect(freed, greaterThan(0));
      expect(kallahTemp.existsSync(), isFalse);
      expect(unrelated.existsSync(), isTrue);

      // 7. Non-owner / secondary device (device #43, MANAGER #102) MUST be blocked from Owner device actions
      final managerDb = AppDatabase(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: database.databasePath,
        databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
        tenantUid: 'test-tenant',
        branchUid: 'test-branch',
        deviceId: 43,
        userId: 102,
      );
      try {
        final mgrService = AdministrationService(managerDb);
        final mgrPolicy = await mgrService.loadPolicy();
        expect(mgrPolicy.actor.roleCode, 'MANAGER');
        expect(mgrPolicy.actor.isOwnerDevice, isFalse);
        await expectLater(
          () => mgrService.requestPrepareStaffDevice(
            deviceLabel: 'Unauthorized Device',
            platform: 'android',
            staffUserId: 102,
            roleCode: 'EMPLOYEE',
            allowedModules: const ['sales'],
            reason: 'Manager cannot prepare devices',
          ),
          throwsA(isA<AdminAccessDeniedException>()),
        );
      } finally {
        await managerDb.close();
      }
    } finally {
      await database.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets(
      'AdministrationPage uses compact text pills with 7 fixed tabs and navigates cleanly',
      (WidgetTester tester) async {
    final folder = Directory.systemTemp.createTempSync('kallah_admin_ui_');
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'admin_ui.db'),
      databaseKey: base64UrlEncode(List<int>.filled(32, 7)),
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AdministrationPage(database: database)),
        ),
      );
      await tester.pumpAndSettle();

      final nav = tester.widget<UiSubModuleNavigation<void>>(
        find.byKey(const ValueKey('admin-submodule-navigation')),
      );
      expect(nav.style, UiSubModuleStyle.compactPills);
      expect(nav.reorderable, isFalse);
      expect(nav.items.map((s) => s.id).toList(), [
        'overview',
        'data_management',
        'access_security',
        'license_devices',
        'business_settings',
        'backup_sync',
        'system_maintenance',
      ]);
      expect(find.byKey(const ValueKey('admin-overview-page')), findsOneWidget);
      expect(
        nav.pageBuilder(
          tester.element(find.byKey(const ValueKey('admin-submodule-navigation'))),
          nav.items[1],
        ),
        isA<DataManagementPage>(),
      );

      final shortcut =
          find.byKey(const ValueKey('admin-overview-open-access_security'));
      await tester.ensureVisible(shortcut);
      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(find.byType(AccessSecurityPage), findsOneWidget);

      await tester.drag(find.byType(PageView), const Offset(-650, 0));
      await tester.pumpAndSettle();
      expect(find.byType(LicenseDevicesPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => database.close());
      folder.deleteSync(recursive: true);
    }
  });

  test(
      'SystemSyncEngine persists owner_device_id and branch_settings without generating PUSH events',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final folder = Directory.systemTemp.createTempSync('kallah_admin_sync_');
    final database = await _createDatabase(folder, userId: 101);
    try {
      final provider = AppDataProvider()..bindDatabase(database);
      final session = ActivationSession(
        username: 'owner@kallah.test',
        licenseKey: 'LIC-1',
        deviceKey: 'DEV-1',
        databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 60)),
        accessToken: 'test-access-token',
        tenantUid: 'test-tenant',
        branchUid: 'test-branch',
        deviceUid: '42',
        userId: 101,
        roleCode: 'owner',
      );
      final payload = {
        'success': true,
        'data': {
          'contract': 1,
          'activated': true,
          'tenant_id': 'test-tenant',
          'branch_id': 'test-branch',
          'device_id': 42,
          'owner_device_id': 42,
          'is_owner_device': true,
          'current_user': {'user_id': 101, 'role_code': 'owner'},
          'license_expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(days: 60))
              .toIso8601String(),
          'catalog_revision': List.filled(64, 'e').join(),
          'catalog_changed': true,
          'business': {'tenant_name': 'KALLAH Live Mart'},
          'modules': [
            {
              'module_key': 'administration',
              'title': 'Administration',
              'group_key': 'BUSINESS MANAGEMENT',
              'icon_key': 'admin_panel_settings',
              'display_order': 14,
              'enabled': true,
            },
          ],
          'features': [
            for (final key in AdminFunctionKeys.all)
              {
                'module_key': 'administration',
                'feature_key': key,
                'feature_name': key,
                'feature_group': 'Administration',
                'enabled': true,
                'reason_code': 'ROLE_GRANTED',
              },
          ],
          'branch_devices': _devices,
          'branch_users': _users,
          'branch_settings': {
            'admin.business.invoice_numbering': {
              'prefix': 'LIVE',
              'separator': '/',
              'pad_width': 5,
            },
            'admin.security.session_policy': {
              'inactivity_minutes': 30,
              'require_step_up_auth': true,
            },
          },
          'plan': {'code': 'gold', 'name': 'Gold', 'status': 'ACTIVE'},
          'plan_limits': {'devices': 5},
          'notices_revision': List.filled(64, 'f').join(),
          'notices_changed': true,
          'notices': const [],
        },
      };
      final engine = SystemSyncEngine(
        database: database,
        initialSession: session,
        sessionProvider: () async => session,
        provider: provider,
        onState: (_, _) {},
        onCatalogChanged: () async {},
        onSessionRejected: () => fail('Valid session must not be rejected'),
        client: MockClient(
          (_) async => http.Response(jsonEncode(payload), 200),
        ),
        installedVersionOverride: '1.0.0',
        installedBuildNumberOverride: 1,
      );
      engine.activate();
      expect(await engine.syncNow(), isTrue);

      final service = AdministrationService(database);
      final policy = await service.loadPolicy();
      expect(policy.actor.isOwnerDevice, isTrue);
      expect(policy.actor.ownerDeviceReason, contains('Hosting policy'));

      final settingsSnap = await service.loadBusinessSettingsSnapshot();
      final settings = settingsSnap['settings'] as AdminBusinessSettings;
      expect(settings.invoicePrefix, 'LIVE');
      expect(settings.invoiceSeparator, '/');
      expect(settings.invoicePadWidth, 5);

      final secSnap = await service.loadAccessSecuritySnapshot();
      final secPolicy = secSnap['session_policy'] as AdminSessionSecurityPolicy;
      expect(secPolicy.inactivityMinutes, 30);

      // SystemSync writes must never enqueue outgoing PUSH events.
      expect(await database.pendingPush(), isEmpty);
      engine.dispose();
    } finally {
      await database.close();
      folder.deleteSync(recursive: true);
    }
  });

  test(
      'AdministrationService.restoreEncryptedBackup safely restores SQLCipher snapshot and logs audit',
      () async {
    final folder = Directory.systemTemp.createTempSync('kallah_restore_test_');
    final database = await _createDatabase(folder, userId: 101);
    try {
      await database.applySystemRoster(devices: _devices, users: _users);
      await database.applySystemCatalog(
        modules: const [
          {
            'module_key': 'administration',
            'title': 'Administration',
            'enabled': true,
          },
        ],
        features: [
          for (final key in AdminFunctionKeys.all)
            {
              'module_key': 'administration',
              'feature_key': key,
              'feature_name': key,
              'feature_group': 'Administration',
              'enabled': true,
              'reason_code': 'ROLE_GRANTED',
            },
        ],
        assetModules: _seed,
      );

      final service = AdministrationService(database);
      final backupDir = Directory(path.join(folder.path, 'backups'));

      // 1. Save initial setting ('BEFORE') and create encrypted backup.
      final initial =
          (await service.loadBusinessSettingsSnapshot())['settings']
              as AdminBusinessSettings;
      await service.saveBusinessSettings(
        initial.copyWith(invoicePrefix: 'BEFORE', invoicePadWidth: 5),
        functionKey: AdminFunctionKeys.businessSettingsInvoiceNumbering,
      );
      final snapshot = await service.createEncryptedBackup(
        backupDirOverride: backupDir,
      );

      // 2. Mutate database after backup ('MUTATED').
      await service.saveBusinessSettings(
        initial.copyWith(invoicePrefix: 'MUTATED', invoicePadWidth: 6),
        functionKey: AdminFunctionKeys.businessSettingsInvoiceNumbering,
      );
      final mutated =
          (await service.loadBusinessSettingsSnapshot())['settings']
              as AdminBusinessSettings;
      expect(mutated.invoicePrefix, 'MUTATED');

      // 3. Execute actual safe restore (confirming pending local push queue).
      final integrity = await service.restoreEncryptedBackup(
        snapshot,
        allowWithPendingSync: true,
        backupDirOverride: backupDir,
      );
      expect(integrity.ok, isTrue);
      expect(integrity.foreignKeyViolations, 0);

      // 4. Verify live DB reverted to 'BEFORE', safety backup exists, and audit logged.
      final restored =
          (await service.loadBusinessSettingsSnapshot())['settings']
              as AdminBusinessSettings;
      expect(restored.invoicePrefix, 'BEFORE');
      expect(restored.invoicePadWidth, 5);

      final allBackups = await service.listLocalBackups(
        backupDirOverride: backupDir,
      );
      expect(allBackups.length, greaterThanOrEqualTo(2));

      final audits = await service.loadAuditLogs(entityType: 'backup');
      expect(
        audits.any((a) => a['action'] == 'RESTORE_ENCRYPTED_BACKUP'),
        isTrue,
      );
    } finally {
      await database.close();
      folder.deleteSync(recursive: true);
    }
  });

  test(
      'Business Sync v2 BranchSettingsDomainAdapter and WorkItemsDomainAdapter apply changes cleanly',
      () async {
    final folder = Directory.systemTemp.createTempSync('kallah_v2_adapters_');
    final database = await _createDatabase(folder, userId: 101);
    try {
      final branchId = (await (await database.open()).query(
        'org_branches',
        columns: ['branch_id'],
        limit: 1,
      )).single['branch_id'] as int;

      await database.transaction((txn) async {
        await BranchSettingsDomainAdapter.applyAggregate(
          txn,
          branchUid: 'test-branch',
          deviceUid: '42',
          aggregate: const {
            'setting_code': 'admin.business.tax_defaults',
            'value': {'gst_enabled': true, 'default_tax_rate_bps': 1200},
          },
        );
        await WorkItemsDomainAdapter.applyAggregate(
          txn,
          branch: branchId,
          recordUid: 'wi-test-1',
          aggregate: const {
            'source_kind': 'CATALOG_CHANGE',
            'source_uid': 'reports.export_profit',
            'action_code': 'REQUEST_CATALOG_CHANGE',
            'state': 'PENDING_REVIEW',
            'requested_by': 'owner',
            'reason': 'Need export feature',
            'request_key': 'req-wi-test-1',
          },
        );
      });

      final sql = await database.open();
      final settingRows = await sql.query(
        'app_settings',
        where:
            "scope_type='BRANCH' AND scope_uid='test-branch' AND setting_key='admin.business.tax_defaults'",
      );
      expect(settingRows, hasLength(1));
      expect(settingRows.single['sync_status'], 'SYNCED');
      expect(
        jsonDecode(settingRows.single['value_json'] as String),
        {'gst_enabled': true, 'default_tax_rate_bps': 1200},
      );

      final workRows = await sql.query(
        'ops_work_items',
        where: 'branch_id=? AND record_uid=?',
        whereArgs: [branchId, 'wi-test-1'],
      );
      expect(workRows, hasLength(1));
      expect(workRows.single['state'], 'PENDING_REVIEW');
      expect(await database.pendingPush(), isEmpty);
    } finally {
      await database.close();
      folder.deleteSync(recursive: true);
    }
  });

  test(
      'POS enforces Single vs Multiple Owner Device Policy and fail-closed canonical write permissions',
      () async {
    final folder = Directory.systemTemp.createTempSync('kallah_owner_policy_');
    final database = await _createDatabase(folder, userId: 101);
    try {
      await database.applySystemRoster(
        devices: const [
          {
            'device_id': 42,
            'label': 'Owner Emulator',
            'platform': 'android',
            'status': 'active',
            'assigned_user_id': 101,
          },
          {
            'device_id': 44,
            'label': 'Owner Windows PC',
            'platform': 'windows',
            'status': 'active',
            'assigned_user_id': 101,
          },
        ],
        users: _users,
      );
      // Seed canonical 3-part admin.* catalog WITHOUT backup_sync.create_encrypted_backup
      await database.applySystemCatalog(
        modules: const [
          {
            'module_key': 'administration',
            'title': 'Administration',
            'enabled': true,
          },
        ],
        features: [
          for (final key in AdminFunctionKeys.all)
            if (key != AdminFunctionKeys.backupSyncCreateEncryptedBackup)
              {
                'module_key': 'administration',
                'feature_key': key,
                'feature_name': key,
                'feature_group': 'Administration',
                'enabled': true,
                'reason_code': 'OWNER_WITHIN_PLAN_BRANCH',
              },
        ],
        assetModules: _seed,
      );

      // 1. Single mode designating #44 -> #42 (this device) MUST be denied Owner authority!
      await database.applySystemAdminSync(
        ownerDevicePolicy: const {
          'mode': 'single',
          'primary_owner_device_id': 44,
          'additional_owner_device_ids': <int>[],
          'authorized_owner_device_ids': <int>[44],
        },
      );
      final service = AdministrationService(database);
      final pSingle = await service.loadPolicy();
      expect(pSingle.actor.ownerPolicyMode, 'single');
      expect(pSingle.actor.primaryOwnerDeviceId, 44);
      expect(pSingle.actor.isOwnerDevice, isFalse);

      // 2. Multiple mode approving #42 alongside #44 -> #42 gains Owner authority!
      await database.applySystemAdminSync(
        ownerDevicePolicy: const {
          'mode': 'multiple',
          'primary_owner_device_id': 44,
          'additional_owner_device_ids': <int>[42],
          'authorized_owner_device_ids': <int>[44, 42],
        },
      );
      final pMulti = await service.loadPolicy();
      expect(pMulti.actor.ownerPolicyMode, 'multiple');
      expect(pMulti.actor.isOwnerDevice, isTrue);
      expect(pMulti.actor.authorizedOwnerDeviceIds, [42, 44]);

      // 3. Fail-closed canonical write permission: missing create_encrypted_backup MUST deny write!
      expect(
        pMulti.denialReasonCode(
          AdminFunctionKeys.backupSyncCreateEncryptedBackup,
          write: true,
        ),
        'ROLE_GRANT_REQUIRED',
      );

      // 4. Removing #42 (reverting to Single mode) immediately removes Owner authority!
      await database.applySystemAdminSync(
        ownerDevicePolicy: const {
          'mode': 'single',
          'primary_owner_device_id': 44,
          'additional_owner_device_ids': <int>[],
          'authorized_owner_device_ids': <int>[44],
        },
      );
      final pReverted = await service.loadPolicy();
      expect(pReverted.actor.isOwnerDevice, isFalse);
      expect(await database.pendingPush(), isEmpty);
    } finally {
      await database.close();
      folder.deleteSync(recursive: true);
    }
  });
}
