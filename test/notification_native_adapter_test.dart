import 'package:app_kallah_pos/core/common/notification/notification_native_adapter.dart';
import 'package:app_kallah_pos/core/common/notification/notification_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic fake for the OS boundary: no platform channel calls.
class FakeNativeAdapter implements NotificationNativeAdapter {
  bool granted = true;
  bool background = true;
  int scheduleCount = 0, cancelAllCount = 0;
  final scheduled = <int, String>{};
  final shown = <int, String>{};
  void Function(String)? _tap;
  @override
  bool get supportsBackgroundScheduling => background;
  @override
  Future<void> initialize(void Function(String) onTap) async { _tap = onTap; }
  void tap(String token) => _tap?.call(token);
  @override
  Future<NativeNotificationPermission> permission({bool request = false}) async =>
      granted ? NativeNotificationPermission.granted : NativeNotificationPermission.denied;
  @override
  Future<bool> requestExactAlarmPermission() async => granted;
  @override
  Future<Set<int>> pendingIds() async => scheduled.keys.toSet();
  @override
  Future<void> show(int id, String token, NotificationPreferences preferences) async {
    shown[id] = token;
  }
  @override
  Future<void> schedule(int id, String token, DateTime at, NotificationPreferences preferences) async {
    scheduleCount++;
    scheduled[id] = token;
  }
  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
    shown.remove(id);
  }
  @override
  Future<void> cancelAll() async {
    cancelAllCount++;
    scheduled.clear();
    shown.clear();
  }
}

void main() {
  test('OS text and click token are generic', () {
    expect(PlatformNotificationNativeAdapter.genericTitle, 'KALLAH POS');
    expect(PlatformNotificationNativeAdapter.genericBody, 'Open KALLAH POS to view a notification.');
    expect(PlatformNotificationNativeAdapter.validToken('0123456789abcdef0123456789abcdef'), isTrue);
    expect(PlatformNotificationNativeAdapter.validToken('sales/customer/42'), isFalse);
    expect(PlatformNotificationNativeAdapter.validToken(null), isFalse);
  });
}
