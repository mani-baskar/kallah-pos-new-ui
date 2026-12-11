import 'dart:convert';

enum NotificationPriority { info, success, warning, critical }
enum NotificationDelivery { inApp, popup, system }
enum NativeNotificationPermission { granted, denied, osManaged, unavailable }
enum NativeNotificationStatus { none, scheduled, submitting, submitted, cancelled, failed }

/// Each nonempty dimension must match; tenant and branch are implicit.
class NotificationTarget {
  const NotificationTarget({
    this.currentDeviceOnly = false,
    this.userUids = const [],
    this.deviceUids = const [],
    this.roles = const [],
    this.plans = const [],
    this.featureKey,
  });
  static const currentDevice = NotificationTarget(currentDeviceOnly: true);
  final bool currentDeviceOnly;
  final List<String> userUids, deviceUids, roles, plans;
  final String? featureKey;

  Map<String, Object?> toJson(String device, String user) => {
    'users': currentDeviceOnly && userUids.isEmpty ? [user] : userUids,
    'devices': currentDeviceOnly ? [device] : deviceUids,
    'roles': roles.map((r) => r.trim().toUpperCase()).toList(),
    'plans': plans.map((p) => p.trim().toLowerCase()).toList(),
    'feature': featureKey,
  };
}

class NotificationEntry {
  NotificationEntry.fromRow(Map<String, Object?> row)
    : uid = row['notification_uid'] as String,
      source = row['source_key'] as String,
      eventKey = row['event_key'] as String,
      title = row['title'] as String,
      message = row['message'] as String,
      priority = NotificationPriority.values.byName(row['priority'] as String),
      delivery = NotificationDelivery.values.byName(row['delivery_type'] as String),
      actionKey = row['action_key'] as String?,
      payload = Map<String, dynamic>.unmodifiable(
        jsonDecode(row['payload_json'] as String) as Map<String, dynamic>),
      dismissible = row['is_dismissible'] == 1,
      read = row['read_at_ms'] != null,
      delivered = row['delivered_at_ms'] != null,
      nativeStatus = NativeNotificationStatus.values.byName(row['native_status'] as String? ?? 'none');
  final String uid, source, eventKey, title, message;
  final NotificationPriority priority;
  final NotificationDelivery delivery;
  final String? actionKey;
  final Map<String, dynamic> payload;
  final bool dismissible, read, delivered;
  final NativeNotificationStatus nativeStatus;
  bool get isSystemNotice => source == 'system.sync';
}

class NotificationPreferences {
  const NotificationPreferences({
    this.enabled = true, this.muted = false,
    this.sound = true, this.vibration = true,
  });
  final bool enabled, muted, sound, vibration;
  Map<String, bool> toJson() => {
    'enabled': enabled, 'muted': muted, 'sound': sound, 'vibration': vibration,
  };
  factory NotificationPreferences.fromJson(Map<String, dynamic> map) =>
    NotificationPreferences(enabled: map['enabled'] != false,
      muted: map['muted'] == true, sound: map['sound'] != false,
      vibration: map['vibration'] != false);
}

class NotificationSystemProjection {
  const NotificationSystemProjection({
    required this.id, required this.title, required this.message,
    required this.priority, required this.dismissible,
  });
  final String id, title, message;
  final NotificationPriority priority;
  final bool dismissible;
}

class NotificationAccess {
  const NotificationAccess({required this.role, this.plan = '', this.features = const {}});
  final String role, plan;
  final Set<String> features;
}
