import 'dart:convert';

import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:app_kallah_pos/core/common/device_data_access/device_data_access_policy.dart';
import 'package:app_kallah_pos/core/common/device_data_access/device_data_request_engine.dart';
import 'package:app_kallah_pos/core/common/sync/business_transaction/business_transaction_engine.dart';
import 'package:app_kallah_pos/core/common/sync/infrastructure/infrastructure_engine.dart';
import 'package:app_kallah_pos/core/common/sync/sync_policy.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Inbox implements DeviceCommandChannel {
  @override
  final installation = 'install-A';
  Map<String, Object?>? pending, result;
  bool granted = true;
  @override
  Future<Map<String, Object?>?> claim(ActivationSession session) async {
    final once = pending;
    pending = null;
    return once;
  }

  @override
  Future<bool> authorized(
    ActivationSession session,
    Map<String, Object?> claim,
  ) async => granted;
  @override
  Future<void> submit(
    ActivationSession session,
    Map<String, Object?> result,
  ) async => this.result = result;
}

void main() {
  test('Scoped device diagnostic is read-only and rejects expired or unapproved commands', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    sqfliteFfiInit();
    final key = base64UrlEncode(List.filled(32, 31));
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
      databaseKey: key,
      tenantUid: 'T',
      branchUid: 'B',
      deviceId: 41,
    );
    addTearDown(database.close);
    await database.upsertHostedBranch(
      hostedTenantUid: 'T',
      hostedBranchUid: 'B',
      hostedBranchCode: 'B',
      hostedBranchName: 'Branch',
      hostedBusinessType: 'retail',
    );
    await database.applySystemRoster(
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
    await database.applySystemRoster(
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
    final db = await database.open();
    final session = ActivationSession(
      username: 'owner',
      licenseKey: 'fixture',
      deviceKey: 'fixture',
      databaseKey: key,
      expiresAt: DateTime.now().add(const Duration(days: 1)),
      tenantUid: 'T',
      branchUid: 'B',
      deviceUid: '41',
      accessToken: 'fixture',
    );
    final inbox = _Inbox();
    final engine = DeviceDataRequestEngine(
      database,
      () async => session,
      channel: inbox,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final command = <String, Object?>{
      'request_uid': 'request',
      'command_uid': 'command',
      'installation_uid': 'install-A',
      'tenant_uid': 'T',
      'branch_uid': 'B',
      'device_uid': '41',
      'query_id': DeviceDataAccessPolicy.query,
      'query_version': 1,
      'requester': 'authorized-owner',
      'purpose': DeviceDataAccessPolicy.purpose,
      'permission': DeviceDataAccessPolicy.permission,
      'parameters': {},
      'policy_revision': 'rev1',
      'created_ms': now - 1000,
      'expires_ms': now + 60000,
    };
    final before = await db.rawQuery('SELECT total_changes() AS writes');
    inbox.pending = command;
    await engine.check(() => true);
    expect(inbox.result?['status'], 'COMPLETED');
    expect(inbox.result?['rows'], [
      {'pending_count': 0},
    ]);
    expect(await db.rawQuery('SELECT total_changes() AS writes'), before);
    inbox.pending = command;
    await engine.check(() => true);
    expect(inbox.result?['status'], 'REJECTED');
    for (final change in [
      {'sql': 'SELECT * FROM org_users'},
      {'query_id': 'unregistered'},
      {
        'parameters': {'branch_uid': 'other'},
      },
      {'expires_ms': now - 1},
    ]) {
      inbox.pending = {...command, ...change};
      await engine.check(() => true);
      expect(inbox.result?['status'], 'REJECTED');
      expect(inbox.result?.containsKey('rows'), isFalse);
    }
    inbox.result = null;
    inbox.pending = {...command, 'installation_uid': 'other'};
    await expectLater(engine.check(() => true), throwsFormatException);
    expect(inbox.result, isNull);
    inbox.pending = command;
    inbox.granted = false;
    await engine.check(() => true);
    expect(inbox.result?['status'], 'REJECTED');
    expect(await db.rawQuery('SELECT total_changes() AS writes'), before);

    // Additional allowlisted read-only queries: replica_status & audit_summary.
    inbox.granted = true;
    inbox.pending = {
      ...command,
      'request_uid': 'req-replica',
      'command_uid': 'cmd-replica',
      'query_id': DeviceDataAccessPolicy.replicaStatusQuery,
      'permission': 'device.diagnostics.sync.read',
      'purpose': 'sync_diagnostics',
      'parameters': {},
    };
    await engine.check(() => true);
    expect(inbox.result?['status'], 'COMPLETED');
    expect((inbox.result?['rows'] as List).first, containsPair('pending_commands', 0));
    expect(await db.rawQuery('SELECT total_changes() AS writes'), before);

    inbox.pending = {
      ...command,
      'request_uid': 'req-audit',
      'command_uid': 'cmd-audit',
      'query_id': DeviceDataAccessPolicy.auditSummaryQuery,
      'permission': 'device.diagnostics.audit.read',
      'purpose': 'audit_diagnostics',
      'parameters': {'since_ms': 0},
    };
    await engine.check(() => true);
    expect(inbox.result?['status'], 'COMPLETED');
    expect(inbox.result?['rows'], isA<List>());
    expect(await db.rawQuery('SELECT total_changes() AS writes'), before);
  });

  test('Pinned Ed25519 write lease verifies Python-signed token and enables customer pilot commit', () async {
    sqfliteFfiInit();
    final key = base64UrlEncode(List.filled(32, 41));
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
      databaseKey: key,
      tenantUid: 'T',
      branchUid: 'B',
      deviceId: 41,
    );
    addTearDown(database.close);
    await database.upsertHostedBranch(
      hostedTenantUid: 'T',
      hostedBranchUid: 'B',
      hostedBranchCode: 'B',
      hostedBranchName: 'Branch',
      hostedBusinessType: 'retail',
    );
    await database.applySystemRoster(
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
    final db = await database.open();
    final branchId = (await db.query('org_branches', columns: ['branch_id'])).single['branch_id'] as int;
    await db.insert('app_modules', {
      'module_uid': 'mod-cust',
      'module_key': 'customers',
      'title': 'Customers',
      'group_key': 'PEOPLE & PARTNERS',
      'icon_key': 'groups',
      'enabled': 1,
      'sync_status': 'SYNCED',
    });
    final modId = (await db.query('app_modules', columns: ['module_id'])).single['module_id'] as int;
    await db.insert('app_features', {
      'feature_uid': 'feat-cust-manage',
      'module_id': modId,
      'branch_id': branchId,
      'feature_key': 'customer.manage',
      'enabled': 1,
      'sync_status': 'SYNCED',
    });

    // Vector signed by Python app.core.device_crypto.sign_write_lease with key='17'*32.
    const pubHex = '31debe55d37c722768b137131caa6087080b2e0b60b94bd785d14575cfa498bc';
    const token =
        'write1.eyJhY3Rvcl91aWQiOiIxIiwiYnJhbmNoX3VpZCI6IkIiLCJkZXZpY2VfdWlkIjoiNDEiLCJleHBpcmVzX21zIjo0MTAyNDQ0ODAwMDAwLCJmdW5jdGlvbnMiOlsiY3VzdG9tZXIubWFuYWdlIl0sImluc3RhbGxhdGlvbl91aWQiOiJpbnN0YWxsLUEiLCJpc3N1ZWRfbXMiOjE3MDAwMDAwMDAwMDAsImtleV9pZCI6ImVkMjU1MTk6ZTM3YWJjZDc5ZWZkMDhkYiIsInBvbGljeV9yZXZpc2lvbiI6InJldjEiLCJwdXJwb3NlIjoiYnVzaW5lc3Nfd3JpdGUiLCJzZXJ2ZXJfdGltZV9tcyI6MTcwMDAwMDAwMDAwMCwidGVuYW50X3VpZCI6IlQiLCJ2IjoxfQ.IsWfZdlRksfl7ddjiEhpfpVRMJQlWdSwmyVO6uWLZYcaqnGZCG_vLAJEk0kxRziBQX7SM1vh218VBWpG6scQCg';

    final verifier = SignedEnvelopeVerifier(publicKeyHex: pubHex);
    final authority = WriteLeaseAuthority.pinned(
      installation: 'install-A',
      verifier: verifier,
    );
    final lease = await authority.validate(token, 'T', 'B', '41');
    expect(lease.actor, '1');
    expect(lease.functions, contains('customer.manage'));
    await db.transaction((txn) => authority.cache(txn, branchId, token, lease));

    final transport = BackendTransport();
    addTearDown(transport.close);
    final replica = HttpBusinessReplica.customerPilot(
      transport: transport,
      installation: 'install-A',
      initialEpoch: 'epoch-1',
      verifier: verifier,
    );
    final engine = BusinessTransactionEngine(
      database,
      () async => ActivationSession(
        username: 'owner',
        licenseKey: 'k',
        deviceKey: 'd',
        databaseKey: key,
        expiresAt: DateTime.now().add(const Duration(days: 1)),
        tenantUid: 'T',
        branchUid: 'B',
        deviceUid: '41',
        accessToken: 'tok',
      ),
      replica: replica,
      writeLeases: authority,
    );

    final cmd = CustomerUpsertCommand(
      operation: 'op-cust-1',
      aggregate: 'cust-uid-1',
      installation: 'install-A',
      actor: '1',
      policyRevision: 'rev1',
      tenantUid: 'T',
      deviceId: 41,
      baseRevision: 0,
      customerCode: 'C001',
      customerName: 'Asha Traders',
      phoneE164: '+919876543210',
    );
    await engine.commit(cmd);

    final party = (await db.query('mst_parties', where: 'party_uid=?', whereArgs: ['cust-uid-1'])).single;
    expect(party['party_name'], 'Asha Traders');
    final queued = (await db.query('syn_replica_commands', where: 'record_uid=?', whereArgs: ['op-cust-1'])).single;
    expect(queued['state'], 'PENDING');
    expect(queued['request_hash'], cmd.sha256);

    // Tampered token fails closed.
    final tampered = '${token.substring(0, token.length - 2)}AA';
    await expectLater(
      authority.validate(tampered, 'T', 'B', '41'),
      throwsStateError,
    );
  });
}
