import 'dart:io';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'notification_models.dart';

/// OS-only boundary. No tenant, user, branch, title, message or business payload
/// is passed to the OS. Tokens are opaque and are revalidated in SQLite.
abstract interface class NotificationNativeAdapter {
  bool get supportsBackgroundScheduling;
  Future<void> initialize(void Function(String token) onTap);
  Future<NativeNotificationPermission> permission({bool request = false});
  Future<bool> requestExactAlarmPermission();
  Future<Set<int>> pendingIds();
  Future<void> show(int id, String token, NotificationPreferences preferences);
  Future<void> schedule(int id, String token, DateTime at, NotificationPreferences preferences);
  Future<void> cancel(int id);
  Future<void> cancelAll();
}

class PlatformNotificationNativeAdapter implements NotificationNativeAdapter {
  PlatformNotificationNativeAdapter({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _initializing;
  void Function(String)? _onTap;

  static const genericTitle = 'KALLAH POS';
  static const genericBody = 'Open KALLAH POS to view a notification.';
  static bool validToken(String? value) =>
      value != null && RegExp(r'^[a-f0-9]{32}$').hasMatch(value);

  @override
  bool get supportsBackgroundScheduling => Platform.isAndroid;
  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> initialize(void Function(String token) onTap) async {
    _onTap = onTap;
    try {
      await (_initializing ??= _initialize());
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    if (!Platform.isAndroid && !Platform.isWindows) {
      throw UnsupportedError('Native notifications require Android or Windows');
    }
    tzdata.initializeTimeZones();
    final result = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        windows: WindowsInitializationSettings(
          appName: 'KALLAH POS', appUserModelId: 'DNAtechy.KallahPOS',
          guid: 'ebcd929a-09fd-4772-aeac-8a46b7c1fa7d',
        ),
      ),
      onDidReceiveNotificationResponse: (response) => _receive(response.payload),
    );
    if (result == false) throw StateError('Native notification initialization failed');
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _receive(launch?.notificationResponse?.payload);
    }
  }

  void _receive(String? token) {
    if (validToken(token)) _onTap?.call(token!);
  }

  @override
  Future<NativeNotificationPermission> permission({bool request = false}) async {
    if (Platform.isWindows) return NativeNotificationPermission.osManaged;
    final android = _android;
    if (!Platform.isAndroid || android == null) return NativeNotificationPermission.unavailable;
    final granted = request
        ? await android.requestNotificationsPermission()
        : await android.areNotificationsEnabled();
    return granted == true ? NativeNotificationPermission.granted : NativeNotificationPermission.denied;
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    if (!Platform.isAndroid) return false;
    return await _android?.requestExactAlarmsPermission() == true;
  }

  NotificationDetails _details(NotificationPreferences prefs) {
    final sound = prefs.sound && !prefs.muted;
    final vibration = prefs.vibration && !prefs.muted;
    // Android channels are immutable after creation; use distinct stable IDs.
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'kallah_native_v1_s${sound ? 1 : 0}_v${vibration ? 1 : 0}',
        'KALLAH notifications',
        channelDescription: 'Generic KALLAH POS reminders',
        icon: 'ic_notification', importance: Importance.high,
        priority: Priority.high, playSound: sound, enableVibration: vibration,
        visibility: NotificationVisibility.private,
      ),
      windows: sound ? const WindowsNotificationDetails() :
        WindowsNotificationDetails(audio: WindowsNotificationAudio.silent()),
    );
  }

  @override
  Future<void> show(int id, String token, NotificationPreferences preferences) =>
      _plugin.show(id: id, title: genericTitle, body: genericBody,
        notificationDetails: _details(preferences), payload: token);

  @override
  Future<void> schedule(int id, String token, DateTime at, NotificationPreferences preferences) async {
    if (!supportsBackgroundScheduling) {
      throw UnsupportedError('Windows EXE uses the in-app scheduler');
    }
    final exact = await _android?.canScheduleExactNotifications() == true;
    await _plugin.zonedSchedule(id: id, title: genericTitle, body: genericBody,
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      notificationDetails: _details(preferences), payload: token,
      androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle :
        AndroidScheduleMode.inexactAllowWhileIdle);
  }

  @override
  Future<Set<int>> pendingIds() async => supportsBackgroundScheduling
      ? (await _plugin.pendingNotificationRequests()).map((n) => n.id).toSet()
      : <int>{};

  @override
  Future<void> cancel(int id) async {
    if (Platform.isAndroid) await _plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    if (Platform.isAndroid) await _plugin.cancelAll();
  }
}
