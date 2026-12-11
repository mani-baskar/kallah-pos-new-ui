import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:sqflite_common/sqlite_api.dart';

import '../../database/database_tables.dart';
import '../sync/sync_policy.dart';

abstract final class MigrationManager {
  static Future<void> create(Database db, int version) async {
    _requireTarget(version);
    await DatabaseTables.create(db);
    await _validate(db);
  }

  static void _requireTarget(int version) {
    if (version != DatabaseTables.version) {
      throw UnsupportedError('Unsupported target schema $version');
    }
  }

  // sqflite holds its upgrade transaction before this callback. AppDatabase
  // checkpoints WAL in onConfigure before onUpgrade starts; preserve the
  // encrypted main file and any journal/WAL sidecars before the first DDL.
  static Future<void> _backup(Database db, int version) async {
    if (db.path == inMemoryDatabasePath) return;
    final journalRows = await db.rawQuery('PRAGMA journal_mode');
    final journalMode = journalRows.isNotEmpty
        ? journalRows.first.values.first?.toString() ?? 'unknown'
        : 'unknown';
    final directory = await Directory(path.dirname(db.path))
        .createTemp('kallah-before-v$version-');
    final filename = path.basename(db.path);
    final files = <String>[];
    final sizes = <String, int>{};
    try {
      for (final suffix in const ['', '-wal', '-shm', '-journal']) {
        final source = File('${db.path}$suffix');
        if (!await source.exists()) {
          if (suffix.isEmpty) {
            throw StateError('Primary database file missing before migration');
          }
          continue;
        }
        final expectedLength = await source.length();
        final copied = await source.copy(
          path.join(directory.path, '$filename$suffix'),
        );
        final actualLength = await copied.length();
        if (actualLength != expectedLength) {
          throw StateError('Incomplete migration backup for $filename$suffix');
        }
        files.add('$filename$suffix');
        sizes['$filename$suffix'] = actualLength;
      }
      // A backup is complete only when its manifest exists and is flushed.
      await File(path.join(directory.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'schema': version,
          'journal_mode': journalMode,
          'files': files,
          'sizes': sizes,
          'created_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
        }),
        flush: true,
      );
    } catch (_) {
      try {
        if (await directory.exists()) await directory.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup of incomplete backup directory.
      }
      rethrow;
    }
  }

  static Future<void> _integrity(Database db) async {
    final check = await db.rawQuery('PRAGMA integrity_check(1)');
    if (check.single.values.single != 'ok' ||
        (await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw StateError('SQLite integrity or foreign key validation failed');
    }
  }

  static Future<void> _validate(Database db) async {
    final names = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    )).map((row) => row['name']).toSet();
    if (!names.containsAll(SyncPolicy.tables.keys)) {
      throw StateError('Incomplete schema after migration');
    }
    // Prepare the columns introduced in supported upgrade steps without scanning their rows.
    for (final query in const [
      'SELECT device_id FROM sys_audit_events',
      'SELECT assigned_user_id FROM org_devices',
      'SELECT event_uid,table_name FROM syn_queue',
      'SELECT tax_paise FROM fin_expenses',
      'SELECT drawer_code FROM fin_cash_sessions',
      'SELECT tax_rate_milli_pct FROM pos_sale_lines',
      'SELECT request_hash,local_seq FROM syn_replica_commands',
      'SELECT epoch,applied_seq FROM syn_replica_checkpoints',
      'SELECT notification_uid,tenant_uid,branch_uid FROM sys_notifications',
      'SELECT notification_uid,user_uid,device_uid,native_id,native_token,native_status,native_settings FROM sys_notification_receipts',
      'SELECT customer_price_override FROM pos_sale_lines',
      'SELECT branch_id,party_uid,item_uid,unit_price_paise FROM mst_customer_item_prices',
      'SELECT tenant_uid,branch_id,entity_type,entity_uid,name,regional_name,regional_language FROM mst_regional_names',
    ]) {
      await db.rawQuery('$query LIMIT 0');
    }
    await _integrity(db);
  }

  // In-place v6 -> v7 rename. Missing old names are permitted only during
  // earlier upgrades where v6 tables are created directly with v7 names.
  // SQLite ALTER TABLE RENAME preserves rows and updates FK/trigger SQL.
  static Future<void> _migrateVersion7TableNames(
    DatabaseExecutor db, {
    bool allowMissing = false,
  }) async {
    final tableRows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final existingTables = <String>{
      for (final row in tableRows)
        if (row['name'] is String) row['name'] as String,
    };

    for (final entry in DatabaseTables.version7TableRenames.entries) {
      final hasLegacy = existingTables.contains(entry.key);
      final hasCurrent = existingTables.contains(entry.value);
      if (hasLegacy && hasCurrent) {
        throw StateError(
          'Both legacy and v7 tables exist: ${entry.key}, ${entry.value}',
        );
      }
      if (hasLegacy) {
        await db.execute(
          'ALTER TABLE "${entry.key}" RENAME TO "${entry.value}"',
        );
        existingTables
          ..remove(entry.key)
          ..add(entry.value);
      } else if (!hasCurrent && !allowMissing) {
        throw StateError(
          'Cannot complete v7 migration; table missing: ${entry.key}',
        );
      }
    }

    if (existingTables.contains('syn_queue')) {
      final queueColumns = await db.rawQuery('PRAGMA table_info(syn_queue)');
      if (!queueColumns.any((row) => row['name'] == 'table_name')) {
        throw StateError('syn_queue.table_name is required for v7 migration');
      }
      // Existing pending v1 events carry their source table name as data.
      for (final entry in DatabaseTables.version7TableRenames.entries) {
        await db.update(
          'syn_queue',
          <String, Object?>{'table_name': entry.value},
          where: 'table_name = ?',
          whereArgs: <Object?>[entry.key],
        );
      }
    } else if (!allowMissing) {
      throw StateError('Cannot complete v7 migration; syn_queue is missing');
    }

    // ALTER TABLE updates trigger bodies, but not trigger names. Remove the
    // old capture triggers so the activated open can install exactly one set.
    for (final legacyTable in const <String>['media_assets', 'media_links']) {
      await db.execute('DROP TRIGGER IF EXISTS trg_${legacyTable}_sync_insert');
      await db.execute('DROP TRIGGER IF EXISTS trg_${legacyTable}_sync_update');
    }
  }

  static Future<void> upgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    _requireTarget(newVersion);
    if (oldVersion < 1 || oldVersion >= newVersion) {
      throw UnsupportedError('Unsupported source schema $oldVersion');
    }
    await _integrity(db);
    await _backup(db, oldVersion);
    if (oldVersion < 2 && newVersion >= 2) {
      await db.execute(
        'ALTER TABLE sys_audit_events ADD COLUMN device_id INTEGER',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_audit_device_date '
        'ON sys_audit_events(device_id,event_at_ms DESC)',
      );
    }
    if (oldVersion < 3 && newVersion >= 3) {
      await DatabaseTables.createSyncQueue(db);
      await _migrateVersion7TableNames(db, allowMissing: true);
      await DatabaseTables.refreshDirtyTriggers(db);
    }
    if (oldVersion < 4 && newVersion >= 4) {
      await DatabaseTables.createSystemDevices(db);
    }
    if (oldVersion < 5 && newVersion >= 5) {
      final columns = await db.rawQuery('PRAGMA table_info(org_devices)');
      if (!columns.any((row) => row['name'] == 'assigned_user_id')) {
        await db.execute(
          'ALTER TABLE org_devices ADD COLUMN '
          'assigned_user_id INTEGER REFERENCES org_users(user_id)',
        );
      }
    }
    if (oldVersion < 6 && newVersion >= 6) {
      await DatabaseTables.createVersion6Foundations(db);
    }
    if (oldVersion < 7 && newVersion >= 7) {
      await _migrateVersion7TableNames(db);
    }
    if (oldVersion < 8 && newVersion >= 8) {
      await DatabaseTables.createVersion8Notifications(db);
    }
    if (oldVersion < 9 && newVersion >= 9) {
      await DatabaseTables.createVersion9NativeNotifications(db);
    }
    if (oldVersion < 10 && newVersion >= 10) {
      await DatabaseTables.createVersion10CustomerPrices(db);
      await DatabaseTables.refreshDirtyTriggers(db);
    }
    if (oldVersion < 11 && newVersion >= 11) {
      await DatabaseTables.createVersion11RegionalNames(db);
      await db.execute('UPDATE syn_replica_checkpoints SET snapshot_uid=NULL');
    }
    await _validate(db);
  }
}
