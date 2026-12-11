import 'package:app_kallah_pos/core/common/notification/notification_engine.dart';
import 'notification_native_adapter_test.dart' show FakeNativeAdapter;
import 'package:app_kallah_pos/core/database/database_tables.dart';
import 'package:app_kallah_pos/core/common/migration_manager/migration_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late NotificationEngine engine;
  late DateTime now;
  NotificationEngine make({String branch = 'b', String user = '1', FakeNativeAdapter? native}) => NotificationEngine(
    nativeAdapter: native,
    open: () async => db, tenantUid: 't', branchUid: branch, deviceUid: '10',
    userUid: user, clock: () => now,
    access: () async => const NotificationAccess(role: 'OWNER', plan: 'gold', features: {'test.view.open'}));
  setUp(() async {
    now = DateTime.utc(2026, 12, 2);
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
      options: OpenDatabaseOptions(version: DatabaseTables.version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
        onCreate: MigrationManager.create));
    engine = make();
    engine.resume();
    await engine.refresh();
  });
  tearDown(() async { await engine.dispose(); await db.close(); });
  Future<String> publish(String key, {NotificationTarget target = NotificationTarget.currentDevice,
      DateTime? due, DateTime? expiry, bool dismissible = true, String? action}) =>
    engine.publish(source: 'test', eventKey: key, title: key, message: 'message',
      target: target, scheduledAt: due, expiresAt: expiry, dismissible: dismissible, actionKey: action);
  test('duplicate, persistent receipt and branch isolation', () async {
    final uid = await publish('same');
    expect(await publish('same'), uid);
    expect(engine.unreadCount, 1);
    await engine.markAsRead(uid);
    expect(engine.unreadCount, 0);
    await engine.dispose();
    engine = make(); engine.resume(); await engine.refresh();
    expect(engine.entries.single.read, isTrue);
    final other = make(branch: 'other'); other.resume(); await other.refresh();
    expect(other.entries, isEmpty); await other.dispose();
    final otherUser = make(user: '2'); otherUser.resume(); await otherUser.refresh();
    expect(otherUser.entries, isEmpty); await otherUser.dispose();
    await engine.clearAll(); expect(engine.entries, isEmpty);
  });
  test('schedule, expiry, role, feature, mandatory and action', () async {
    await publish('future', due: now.add(const Duration(seconds: 5)),
      expiry: now.add(const Duration(seconds: 10)));
    await publish('denied', target: const NotificationTarget(roles: ['EMPLOYEE']));
    await publish('allowed', target: const NotificationTarget(
      roles: ['OWNER'], plans: ['gold'], featureKey: 'test.view.open'));
    final required = await publish('required', dismissible: false, action: 'test.action');
    expect(engine.entries.map((n) => n.title), unorderedEquals(['allowed', 'required']));
    engine.registerAction('test.action', (_) async => true);
    expect(await engine.executeAction(required), isTrue);
    await engine.clearAll(); expect(engine.entries.single.uid, required);
    now = now.add(const Duration(seconds: 6)); await engine.refresh();
    expect(engine.entries.any((n) => n.title == 'future'), isTrue);
    now = now.add(const Duration(seconds: 5)); await engine.processExpired();
    expect(engine.entries.any((n) => n.title == 'future'), isFalse);
    expect(await db.query('syn_queue'), isEmpty);
  });
  test('native schedule is deduplicated, retained on normal dispose and cancelled', () async {
    await engine.dispose();
    final native = FakeNativeAdapter();
    engine = make(native: native); engine.resume(); await engine.refresh();
    final uid = await engine.publish(source: 'test', eventKey: 'native-future',
      title: 'Private title', message: 'Private message', delivery: NotificationDelivery.system,
      scheduledAt: now.add(const Duration(seconds: 30)));
    expect(native.scheduled.length, 1);
    await engine.refresh();
    expect(native.scheduleCount, 1);
    await engine.dispose();
    expect(native.scheduled.length, 1);
    engine = make(native: native); engine.resume(); await engine.refresh();
    expect(native.scheduleCount, 1);
    await engine.cancel(uid);
    expect(native.scheduled, isEmpty);
  });
  test('native tap is scoped, read and does not execute business action', () async {
    await engine.dispose();
    final native = FakeNativeAdapter();
    engine = make(native: native); engine.resume(); await engine.refresh();
    var actions = 0;
    engine.registerAction('test.action', (_) async { actions++; return true; });
    final uid = await engine.publish(source: 'test', eventKey: 'native-now',
      title: 'Private', message: 'Private', delivery: NotificationDelivery.system,
      actionKey: 'test.action');
    expect(native.shown.length, 1);
    expect(engine.entries.single.nativeStatus, NativeNotificationStatus.submitted);
    final event = engine.nativeTaps.first;
    native.tap(native.shown.values.single);
    await engine.refresh();
    expect((await event).uid, uid);
    expect(engine.entries.single.read, isTrue);
    expect(actions, 0);
    await engine.revokeNativeNotifications();
    expect(native.cancelAllCount, 1);
  });
  test('denied native permission keeps local entry and no native dispatch', () async {
    await engine.dispose();
    final native = FakeNativeAdapter()..granted = false;
    engine = make(native: native); engine.resume(); await engine.refresh();
    await engine.publish(source: 'test', eventKey: 'denied-native',
      title: 'Local', message: 'Local', delivery: NotificationDelivery.system);
    expect(engine.entries.length, 1);
    expect(native.shown, isEmpty);
  });
  test('authoritative system projection and preferences persist', () async {
    await engine.replaceSystemNotices(const [NotificationSystemProjection(id: 'update',
      title: 'Update', message: 'Required', priority: NotificationPriority.critical, dismissible: false)]);
    await engine.clearAll(); expect(engine.entries.single.isSystemNotice, isTrue);
    await engine.updatePreferences(const NotificationPreferences(enabled: false));
    await publish('hidden'); expect(engine.entries.single.isSystemNotice, isTrue);
    await engine.replaceSystemNotices([]); expect(engine.entries, isEmpty);
    await engine.dispose(); engine = make(); engine.resume(); await engine.refresh();
    expect(engine.preferences.enabled, isFalse);
  });
}
