import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';
import 'package:sqflite_common/sqlite_api.dart';
import '../../database/app_database.dart';
import 'notification_models.dart';
import 'notification_native_adapter.dart';

export 'notification_models.dart';

typedef NotificationAction = Future<bool> Function(Map<String, dynamic> payload);

/// Installation-local notification engine. No business feature dependencies.
class NotificationEngine {
  NotificationEngine({
    required Future<Database> Function() open,
    required this.tenantUid, required this.branchUid,
    required this.deviceUid, required this.userUid,
    required Future<NotificationAccess?> Function() access,
    DateTime Function()? clock,
    NotificationNativeAdapter? nativeAdapter,
  }) : _open = open, _access = access, _clock = clock ?? DateTime.now, _native = nativeAdapter {
    if ([tenantUid, branchUid, deviceUid, userUid].any((s) => s.trim().isEmpty)) {
      throw ArgumentError('Verified notification identity required');
    }
  }

  factory NotificationEngine.forSession(AppDatabase database, {NotificationNativeAdapter? nativeAdapter}) => NotificationEngine(
    nativeAdapter: nativeAdapter,
    open: database.open, tenantUid: database.tenantUid ?? '',
    branchUid: database.branchUid ?? '', deviceUid: database.deviceId?.toString() ?? '',
    userUid: database.userId?.toString() ?? '',
    access: () async {
      final role = await database.readCurrentUserRole();
      final roster = await database.readSystemRoster();
      final devices = roster?['devices'];
      if (role == null || devices is! List || !devices.any((d) =>
          d is Map && d['device_id'] == database.deviceId &&
          d['status'].toString().toUpperCase() == 'ACTIVE')) return null;
      final plan = await database.readSystemPlan('plan.current');
      final db = await database.open();
      final rows = await db.rawQuery(
        'SELECT f.feature_key, f.enabled, m.enabled AS module_enabled '
        'FROM app_features f JOIN app_modules m ON m.module_id=f.module_id '
        'JOIN org_branches b ON b.tenant_uid=? AND b.branch_uid=? '
        'WHERE b.is_active=1 '
        'AND f.deleted_at_ms IS NULL AND m.deleted_at_ms IS NULL '
        'AND (f.branch_id=b.branch_id OR f.branch_id IS NULL) '
        'ORDER BY CASE WHEN f.branch_id IS NULL THEN 0 ELSE 1 END',
        [database.tenantUid, database.branchUid]);
      final features = <String>{};
      for (final row in rows) {
        final key = row['feature_key'].toString().toLowerCase();
        if (row['enabled'] == 1 && row['module_enabled'] == 1) {
          features.add(key);
        } else {
          features.remove(key);
        }
      }
      return NotificationAccess(role: role,
        plan: (plan?['plan_name'] ?? plan?['name'] ?? '').toString(), features: features);
    },
  );

  static NotificationEngine? _active;
  static NotificationEngine get instance => _active ??
      (throw StateError('No active notification engine'));
  void attach() { _active = this; }
  final Future<Database> Function() _open;
  final Future<NotificationAccess?> Function() _access;
  final DateTime Function() _clock;
  final NotificationNativeAdapter? _native;
  final _nativeTaps = StreamController<NotificationEntry>.broadcast();
  final _pendingNativeTokens = <String>{};
  bool _nativeReady = false, _nativeRevoked = false;
  NativeNotificationPermission _nativePermission = NativeNotificationPermission.unavailable;
  NativeNotificationPermission get nativePermission => _nativePermission;
  bool get supportsBackgroundScheduling => _native?.supportsBackgroundScheduling ?? false;
  Stream<NotificationEntry> get nativeTaps => _nativeTaps.stream;
  final String tenantUid, branchUid, deviceUid, userUid;
  final _changes = StreamController<List<NotificationEntry>>.broadcast();
  final _popups = StreamController<NotificationEntry>.broadcast();
  final _actions = <String, NotificationAction>{};
  Future<void> _tail = Future.value();
  Timer? _timer;
  bool _running = false, _closed = false, _systemReady = false;
  int _generation = 0;
  List<NotificationEntry> _entries = const [];
  NotificationPreferences _preferences = const NotificationPreferences();
  NotificationPreferences get preferences => _preferences;
  List<NotificationEntry> get entries => _entries;
  int get unreadCount => entries.where((n) => !n.read).length;
  Stream<List<NotificationEntry>> watchNotifications() async* {
    yield _entries;
    yield* _changes.stream;
  }
  Stream<int> watchUnreadCount() => watchNotifications().map(
      (rows) => rows.where((n) => !n.read).length).distinct();
  Stream<NotificationEntry> get popups => _popups.stream;
  int get _now => _clock().toUtc().millisecondsSinceEpoch;
  String _id(List<String> parts) => jsonEncode(parts);
  String get _settingsScope => _id([tenantUid, branchUid, userUid, deviceUid]);
  static const _settingsKey = 'notification.preferences.v1';

  Future<T> _serial<T>(Future<T> Function() work) {
    if (_closed) return Future.error(StateError('Notification engine closed'));
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
  void _background(Future<void> future) {
    unawaited(future.catchError((Object error, StackTrace stack) {
      developer.log('Notification operation failed', error: error,
        stackTrace: stack, name: 'NotificationEngine');
    }));
  }
  void resume() {
    if (_closed) return;
    _running = true;
    _background(refresh());
  }
  void pause() {
    _generation++;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _entries = const [];
    if (!_closed) _changes.add(_entries);
  }
  Future<void> dispose() async {
    if (_closed) return;
    pause();
    _closed = true;
    if (identical(_active, this)) _active = null;
    await _tail;
    _actions.clear();
    await _nativeTaps.close();
    await _popups.close();
    await _changes.close();
  }

  Future<void> refresh() => _serial(_refresh);
  Future<void> processExpired() => refresh();
  Future<String> publish({
    required String source, required String eventKey,
    required String title, required String message,
    NotificationPriority priority = NotificationPriority.info,
    NotificationTarget target = NotificationTarget.currentDevice,
    NotificationDelivery delivery = NotificationDelivery.inApp,
    String? actionKey, Map<String, dynamic> payload = const {},
    DateTime? scheduledAt, DateTime? expiresAt, bool dismissible = true,
  }) => _serial(() async {
    if (source == 'system.sync') throw ArgumentError('Reserved source');
    if (delivery == NotificationDelivery.system && _native == null) {
      throw UnsupportedError('Native notification adapter unavailable');
    }
    if (await _access() == null) throw StateError('Notification access denied');
    final now = _now;
    final due = scheduledAt?.toUtc().millisecondsSinceEpoch ?? now;
    final expiry = expiresAt?.toUtc().millisecondsSinceEpoch;
    if (source.trim().isEmpty || source.length > 120 || eventKey.trim().isEmpty ||
        eventKey.length > 200 || title.trim().isEmpty || title.length > 200 ||
        message.length > 2000 || (expiry != null && expiry <= due)) {
      throw ArgumentError('Invalid notification');
    }
    final uid = _id([tenantUid, branchUid, source, eventKey]);
    final db = await _open();
    await db.insert('sys_notifications', {
      'notification_uid': uid, 'tenant_uid': tenantUid, 'branch_uid': branchUid,
      'source_key': source, 'event_key': eventKey, 'title': title, 'message': message,
      'priority': priority.name, 'target_json': jsonEncode(target.toJson(deviceUid, userUid)),
      'delivery_type': delivery.name, 'action_key': actionKey, 'payload_json': jsonEncode(payload),
      'scheduled_at_ms': due, 'expires_at_ms': expiry, 'created_at_ms': now,
      'is_dismissible': dismissible ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await _refresh();
    return uid;
  });
  Future<String> schedule({
    required String source, required String eventKey, required String title,
    required String message, required DateTime at, DateTime? expiresAt,
    NotificationPriority priority = NotificationPriority.info,
    NotificationTarget target = NotificationTarget.currentDevice,
    NotificationDelivery delivery = NotificationDelivery.inApp,
    String? actionKey, Map<String, dynamic> payload = const {},
  }) => publish(source: source, eventKey: eventKey, title: title, message: message,
      scheduledAt: at, expiresAt: expiresAt, priority: priority, target: target,
      delivery: delivery, actionKey: actionKey, payload: payload);

  /// Existing SystemSyncEngine owns system-notice eligibility and update execution.
  Future<void> replaceSystemNotices(List<NotificationSystemProjection> notices) =>
      _serial(() async {
    final db = await _open();
    final now = _now;
    await db.transaction((tx) async {
      await tx.update('sys_notifications', {'cancelled_at_ms': now},
        where: "tenant_uid=? AND branch_uid=? AND source_key='system.sync'",
        whereArgs: [tenantUid, branchUid]);
      for (final n in notices) {
        final uid = _id([tenantUid, branchUid, 'system.sync', n.id]);
        final values = <String, Object?>{
          'title': n.title, 'message': n.message, 'priority': n.priority.name,
          'is_dismissible': n.dismissible ? 1 : 0, 'cancelled_at_ms': null,
          'target_json': jsonEncode(NotificationTarget.currentDevice.toJson(deviceUid, userUid)),
        };
        final changed = await tx.update('sys_notifications', values,
          where: 'notification_uid=? AND tenant_uid=? AND branch_uid=?',
          whereArgs: [uid, tenantUid, branchUid]);
        if (changed == 0) {
          await tx.insert('sys_notifications', {
            ...values, 'notification_uid': uid, 'tenant_uid': tenantUid,
            'branch_uid': branchUid, 'source_key': 'system.sync', 'event_key': n.id,
            'delivery_type': 'inApp', 'payload_json': '{}',
            'scheduled_at_ms': now, 'created_at_ms': now,
          });
        }
      }
    });
    _systemReady = true;
    await _refresh();
  });
  Future<void> cancel(String uid) => _serial(() async {
    final access = await _access();
    if (access == null) return;
    final db = await _open();
    final rows = await db.query('sys_notifications', where:
      "notification_uid=? AND tenant_uid=? AND branch_uid=? AND source_key!='system.sync' AND is_dismissible=1",
      whereArgs: [uid, tenantUid, branchUid]);
    if (rows.isNotEmpty && _matches(rows.single, access)) {
      await db.update('sys_notifications', {'cancelled_at_ms': _now},
        where: 'notification_uid=? AND tenant_uid=? AND branch_uid=?',
        whereArgs: [uid, tenantUid, branchUid]);
    }
    await _refresh();
  });

  bool _matches(Map<String, Object?> row, NotificationAccess access) {
    final target = jsonDecode(row['target_json'] as String) as Map<String, dynamic>;
    bool accepts(String key, String value) {
      final list = target[key] as List;
      return list.isEmpty || list.contains(value);
    }
    final feature = target['feature']?.toString().toLowerCase();
    return accepts('users', userUid) && accepts('devices', deviceUid) &&
      accepts('roles', access.role.toUpperCase()) && accepts('plans', access.plan.toLowerCase()) &&
      (feature == null || (feature.split('.').length == 3 && access.features.contains(feature)));
  }
  Future<void> _loadPreferences(Database db) async {
    final rows = await db.query('app_settings', columns: ['value_json'],
      where: "scope_type='USER' AND scope_uid=? AND setting_key=? AND deleted_at_ms IS NULL",
      whereArgs: [_settingsScope, _settingsKey], limit: 1);
    _preferences = rows.isEmpty ? const NotificationPreferences() :
      NotificationPreferences.fromJson(jsonDecode(rows.single['value_json'] as String) as Map<String, dynamic>);
  }
  Future<void> updatePreferences(NotificationPreferences value) => _serial(() async {
    if (await _access() == null) throw StateError('Notification access denied');
    final db = await _open();
    final values = {'value_json': jsonEncode(value.toJson()), 'deleted_at_ms': null};
    await db.transaction((tx) async {
      final changed = await tx.update('app_settings', values,
        where: "scope_type='USER' AND scope_uid=? AND setting_key=?",
        whereArgs: [_settingsScope, _settingsKey]);
      if (changed == 0) {
        await tx.insert('app_settings', {...values,
          'setting_uid': _id([_settingsKey, _settingsScope]), 'scope_type': 'USER',
          'scope_uid': _settingsScope, 'setting_key': _settingsKey});
      }
    });
    await _refresh();
  });

  Future<void> _refresh() async {
    _timer?.cancel();
    _timer = null;
    if (!_running || _closed) return;
    final generation = _generation;
    final access = await _access();
    if (access == null) {
      await _cancelNativeAll();
      _entries = const [];
      if (_running && !_closed) _changes.add(_entries);
      return;
    }
    final db = await _open();
    await _loadPreferences(db);
    final now = _now;
    final rows = await db.rawQuery(
      'SELECT n.*,r.delivered_at_ms,r.read_at_ms,r.dismissed_at_ms,r.native_id,r.native_token,r.native_status,r.native_settings '
      'FROM sys_notifications n LEFT JOIN sys_notification_receipts r '
      'ON r.notification_uid=n.notification_uid AND r.user_uid=? AND r.device_uid=? '
      'WHERE n.tenant_uid=? AND n.branch_uid=? AND n.cancelled_at_ms IS NULL '
      'AND (n.expires_at_ms IS NULL OR n.expires_at_ms>?) AND r.dismissed_at_ms IS NULL '
      "ORDER BY CASE n.priority WHEN 'critical' THEN 0 WHEN 'warning' THEN 1 ELSE 2 END, n.created_at_ms DESC",
      [userUid, deviceUid, tenantUid, branchUid, now]);
    final visible = <NotificationEntry>[], popup = <NotificationEntry>[];
    final nativeCandidates = <Map<String, Object?>>[];
    int? next;
    void wake(int? at) {
      if (at != null && at > now && (next == null || at < next!)) next = at;
    }
    if (!_running || _closed || generation != _generation) return;
    await db.transaction((tx) async {
      for (final row in rows) {
        if (!_matches(row, access)) continue;
        final entry = NotificationEntry.fromRow(row);
        if (entry.isSystemNotice && !_systemReady) continue;
        if (!_preferences.enabled && entry.dismissible && !entry.isSystemNotice) continue;
        final due = row['scheduled_at_ms'] as int;
        wake(row['expires_at_ms'] as int?);
        if (entry.delivery == NotificationDelivery.system && !entry.read && _preferences.enabled) {
          nativeCandidates.add(row);
        }
        if (due > now) { wake(due); continue; }
        visible.add(entry);
        if (!entry.delivered) {
          await _receipt(tx, entry.uid, {'delivered_at_ms': now});
          if (!entry.isSystemNotice && entry.delivery == NotificationDelivery.popup &&
              !_preferences.muted) popup.add(entry);
        }
      }
    });
    if (!_running || _closed || generation != _generation) return;
    // Native errors must not hide or roll back local notifications.
    try {
      await _reconcileNative(db, nativeCandidates, now);
    } catch (error, stack) {
      developer.log('Native notification reconciliation failed', error: error,
        stackTrace: stack, name: 'NotificationEngine');
    }
    if (!_running || _closed || generation != _generation) return;
    // Re-read native status after dispatch and consume authenticated tap tokens.
    final updated = <NotificationEntry>[];
    for (final entry in visible) {
      if (entry.delivery != NotificationDelivery.system) {
        updated.add(entry);
        continue;
      }
      final receipt = await db.query('sys_notification_receipts',
        where: 'notification_uid=? AND user_uid=? AND device_uid=?',
        whereArgs: [entry.uid, userUid, deviceUid], limit: 1);
      final original = rows.firstWhere((row) => row['notification_uid'] == entry.uid);
      final current = <String, Object?>{...original, if (receipt.isNotEmpty) ...receipt.single};
      final token = current['native_token'] as String?;
      if (token != null && _pendingNativeTokens.remove(token) &&
          current['native_status'] != 'cancelled' && _preferences.enabled) {
        await _receipt(db, entry.uid, {'read_at_ms': _now});
        current['read_at_ms'] = _now;
        final tapped = NotificationEntry.fromRow(current);
        updated.add(tapped);
        if (_running && !_closed && generation == _generation) _nativeTaps.add(tapped);
      } else {
        updated.add(NotificationEntry.fromRow(current));
      }
    }
    // Never carry an unauthorized/stale token into another policy or session.
    _pendingNativeTokens.clear();
    if (!_running || _closed || generation != _generation) return;
    _entries = List.unmodifiable(updated);
    _changes.add(_entries);
    for (final item in popup) { _popups.add(item); }
    if (next != null) {
      final delay = next! - _now;
      _timer = Timer(Duration(milliseconds: delay > 0 ? delay : 1),
        () => _background(refresh()));
    }
  }

  Future<void> _ensureNative() async {
    final native = _native;
    if (native == null || _nativeReady) return;
    await native.initialize((token) {
      if (_closed || _nativeRevoked) return;
      _pendingNativeTokens.add(token);
      if (_running) _background(refresh());
    });
    _nativeReady = true;
  }

  /// Permission prompts must be invoked by an explicit UI interaction.
  Future<NativeNotificationPermission> checkNativePermission({bool request = false}) async {
    final native = _native;
    if (native == null || _closed || _nativeRevoked) return NativeNotificationPermission.unavailable;
    try {
      await _ensureNative();
      _nativePermission = await native.permission(request: request);
      if (_running) await refresh();
      return _nativePermission;
    } catch (error, stack) {
      developer.log('Native notification permission unavailable', error: error,
        stackTrace: stack, name: 'NotificationEngine');
      return NativeNotificationPermission.unavailable;
    }
  }

  Future<bool> requestExactAlarmPermission() async {
    final native = _native;
    if (native == null || !supportsBackgroundScheduling || _closed || _nativeRevoked) return false;
    try {
      await _ensureNative();
      final granted = await native.requestExactAlarmPermission();
      if (_running) await refresh();
      return granted;
    } catch (_) { return false; }
  }

  Future<void> _cancelNativeAll() async {
    final native = _native;
    if (native == null) return;
    try {
      await _ensureNative();
      await native.cancelAll();
      final db = await _open();
      // The DB is installation-local; clear old recipient dispatch states too.
      await db.update('sys_notification_receipts', {'native_status': 'cancelled'},
        where: "native_status IN ('scheduled','submitting','submitted','failed')");
    } catch (error, stack) {
      developer.log('Native cancellation unavailable', error: error,
        stackTrace: stack, name: 'NotificationEngine');
    }
  }

  /// Explicit activation rejection, not normal app shutdown.
  Future<void> revokeNativeNotifications() {
    _nativeRevoked = true;
    _pendingNativeTokens.clear();
    return _serial(_cancelNativeAll);
  }

  Future<void> _reconcileNative(Database db, List<Map<String, Object?>> candidates, int now) async {
    final native = _native;
    if (native == null || _nativeRevoked || !_running || _closed) return;
    await _ensureNative();
    _nativePermission = await native.permission();
    final enabled = _nativePermission == NativeNotificationPermission.granted ||
        _nativePermission == NativeNotificationPermission.osManaged;
    final desired = <String, Map<String, Object?>>{
      if (enabled) for (final row in candidates) row['notification_uid'] as String: row,
    };
    final pending = await native.pendingIds();
    final receipts = await db.query('sys_notification_receipts',
      where: 'native_id IS NOT NULL');
    final ownedIds = <int>{};
    // Cancel stale, expired, dismissed, disabled or different-recipient alarms.
    for (final receipt in receipts) {
      final id = receipt['native_id'] as int;
      ownedIds.add(id);
      final uid = receipt['notification_uid'] as String;
      final ours = receipt['user_uid'] == userUid && receipt['device_uid'] == deviceUid;
      if (!ours || !desired.containsKey(uid)) {
        final status = receipt['native_status'];
        if (pending.contains(id) || status == 'scheduled' || status == 'submitted' ||
            status == 'submitting' || status == 'failed') {
          try {
            await native.cancel(id);
            await db.update('sys_notification_receipts', {'native_status': 'cancelled'},
              where: 'receipt_uid=?', whereArgs: [receipt['receipt_uid']]);
          } catch (error) {
            developer.log('Native cancellation failed: $error', name: 'NotificationEngine');
          }
        }
      }
    }
    // A wiped/replaced local DB must not leave previous installation alarms.
    for (final id in pending.difference(ownedIds)) {
      try { await native.cancel(id); } catch (_) {}
    }
    if (!enabled || !_running || _closed || _nativeRevoked) return;
    final settings = jsonEncode(_preferences.toJson());
    for (final row in desired.values) {
      if (!_running || _closed || _nativeRevoked) return;
      final uid = row['notification_uid'] as String;
      final due = row['scheduled_at_ms'] as int;
      final future = due > now;
      if (future && !native.supportsBackgroundScheduling) continue;
      try {
        final identity = await db.transaction((tx) async {
          await _receipt(tx, uid, {});
          final rows = await tx.query('sys_notification_receipts',
            where: 'notification_uid=? AND user_uid=? AND device_uid=?',
            whereArgs: [uid, userUid, deviceUid], limit: 1);
          final receipt = Map<String, Object?>.of(rows.single);
          if (receipt['native_id'] == null) {
            final highest = (await tx.rawQuery(
              'SELECT COALESCE(MAX(native_id),0) AS n FROM sys_notification_receipts')).single['n'] as int;
            if (highest >= 2147483646) throw StateError('Native notification ID exhausted');
            final rng = Random.secure();
            final token = List.generate(16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
            final fields = {'native_id': highest + 1, 'native_token': token};
            await _receipt(tx, uid, fields);
            receipt.addAll(fields);
          }
          return receipt;
        });
        final id = identity['native_id'] as int;
        final token = identity['native_token'] as String;
        final status = identity['native_status'] as String;
        if (!future && (status == 'scheduled' || status == 'submitting' ||
            status == 'submitted' || pending.contains(id))) {
          // A previously scheduled request may already have displayed while
          // Flutter was closed. Never show it again; submission is not proof of display.
          await _receipt(db, uid, {'native_status': 'submitted'});
          continue;
        }
        if (future && pending.contains(id) && identity['native_settings'] == settings) {
          await _receipt(db, uid, {'native_status': 'scheduled'});
          continue;
        }
        // If previously cancelled and now eligible, only reschedule future
        // notifications; do not replay old dismissed/disabled notifications.
        if (!future && status == 'cancelled') continue;
        if (pending.contains(id)) await native.cancel(id);
        await _receipt(db, uid, {'native_status': 'submitting', 'native_settings': settings});
        if (future) {
          await native.schedule(id, token, DateTime.fromMillisecondsSinceEpoch(due, isUtc: true), _preferences);
        } else {
          await native.show(id, token, _preferences);
        }
        await _receipt(db, uid, {'native_status': future ? 'scheduled' : 'submitted'});
      } catch (error, stack) {
        await _receipt(db, uid, {'native_status': 'failed'});
        developer.log('Native notification dispatch failed', error: error,
          stackTrace: stack, name: 'NotificationEngine');
      }
    }
  }

  Future<void> _receipt(DatabaseExecutor db, String uid, Map<String, Object?> values) async {
    final key = _id([uid, userUid, deviceUid]);
    await db.insert('sys_notification_receipts', {
      'receipt_uid': key, 'notification_uid': uid, 'user_uid': userUid, 'device_uid': deviceUid,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    if (values.isEmpty) return;
    await db.update('sys_notification_receipts', values,
      where: 'receipt_uid=? AND user_uid=? AND device_uid=?', whereArgs: [key, userUid, deviceUid]);
  }
  Future<void> _mark({String? uid, bool clear = false}) => _serial(() async {
    await _refresh();
    final db = await _open();
    final now = _now;
    await db.transaction((tx) async {
      for (final n in _entries) {
        if (uid != null && uid != n.uid) continue;
        if (clear && (!n.dismissible || n.isSystemNotice)) continue;
        if (!clear && n.read) continue;
        await _receipt(tx, n.uid, {if (clear) 'dismissed_at_ms': now, 'read_at_ms': now});
      }
    });
    await _refresh();
  });
  Future<void> markAsRead(String uid) => _mark(uid: uid);
  Future<void> markAllAsRead() => _mark();
  Future<void> clear(String uid) => _mark(uid: uid, clear: true);
  Future<void> clearAll() => _mark(clear: true);

  void registerAction(String key, NotificationAction action) {
    if (key.trim().isEmpty) throw ArgumentError('Action key required');
    _actions[key] = action;
  }
  Future<bool> executeAction(String uid) async {
    final entry = await _serial<NotificationEntry?>(() async {
      await _refresh();
      for (final n in _entries) { if (n.uid == uid) return n; }
      return null;
    });
    final handler = _actions[entry?.actionKey];
    if (entry == null || handler == null || !_running || _closed) return false;
    if (!await handler(entry.payload)) return false;
    if (_closed) return true;
    await _serial(() async {
      final db = await _open();
      await _receipt(db, uid, {'read_at_ms': _now, 'action_at_ms': _now});
      await _refresh();
    });
    return true;
  }
}
