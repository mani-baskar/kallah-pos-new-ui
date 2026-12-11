import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../activation/activation_service.dart';
import '../../activation/secure_device_store.dart';
import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/notification/notification_engine.dart';
import '../../core/common/notification/notification_models.dart';
import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/config/app_environment.dart';
import '../../core/database/app_database.dart';
import '../module_registry.dart';

/// Holds the active runtime session references so any Riverpod feature
/// controller can read `AppDatabase`, `ControllingEngine`, `ActivationService`,
/// or `AppDataProvider` cleanly without prop-drilling.
@immutable
class KallahRuntimeSession {
  const KallahRuntimeSession({
    this.database,
    this.controller,
    this.activationService,
    this.dataProvider,
    this.notificationEngine,
    this.activationSession,
    this.businessName = 'KALLAH POS',
    this.appVersion,
    this.systemSyncLoading = false,
    this.systemNotices = const [],
    this.notifications = const [],
    this.catalogModuleEnabled = const {},
    this.catalogModuleTitles = const {},
    this.mobileShortcuts = kDefaultMobileShortcuts,
    this.dashboardPrivacyUnlocked = false,
    this.dashboardPrivacyAuthenticating = false,
  });

  final AppDatabase? database;
  final ControllingEngine? controller;
  final ActivationService? activationService;
  final AppDataProvider? dataProvider;
  final NotificationEngine? notificationEngine;
  final ActivationSession? activationSession;
  final String businessName;
  final String? appVersion;
  final bool systemSyncLoading;
  final List<SystemNotice> systemNotices;
  final List<NotificationEntry> notifications;
  final Map<String, bool> catalogModuleEnabled;
  final Map<String, String> catalogModuleTitles;
  final List<String> mobileShortcuts;
  final bool dashboardPrivacyUnlocked;
  final bool dashboardPrivacyAuthenticating;

  KallahDbEnv? get activeEnvironment =>
      KallahDbEnv.tryParse(activationSession?.environment) ??
      AppEnvironment.current.value;

  int get unreadNotificationCount =>
      notifications.where((n) => !n.read).length;

  bool isModuleEnabledInCatalog(String moduleId) {
    if (catalogModuleEnabled.isEmpty) return true;
    return catalogModuleEnabled[moduleId] ?? true;
  }

  String moduleTitle(PosModuleDefinition def) =>
      catalogModuleTitles[def.id]?.trim().isNotEmpty == true
          ? catalogModuleTitles[def.id]!.trim()
          : def.title;

  KallahRuntimeSession copyWith({
    AppDatabase? database,
    ControllingEngine? controller,
    ActivationService? activationService,
    AppDataProvider? dataProvider,
    NotificationEngine? notificationEngine,
    ActivationSession? activationSession,
    String? businessName,
    String? appVersion,
    bool? systemSyncLoading,
    List<SystemNotice>? systemNotices,
    List<NotificationEntry>? notifications,
    Map<String, bool>? catalogModuleEnabled,
    Map<String, String>? catalogModuleTitles,
    List<String>? mobileShortcuts,
    bool? dashboardPrivacyUnlocked,
    bool? dashboardPrivacyAuthenticating,
  }) {
    return KallahRuntimeSession(
      database: database ?? this.database,
      controller: controller ?? this.controller,
      activationService: activationService ?? this.activationService,
      dataProvider: dataProvider ?? this.dataProvider,
      notificationEngine: notificationEngine ?? this.notificationEngine,
      activationSession: activationSession ?? this.activationSession,
      businessName: businessName ?? this.businessName,
      appVersion: appVersion ?? this.appVersion,
      systemSyncLoading: systemSyncLoading ?? this.systemSyncLoading,
      systemNotices: systemNotices ?? this.systemNotices,
      notifications: notifications ?? this.notifications,
      catalogModuleEnabled: catalogModuleEnabled ?? this.catalogModuleEnabled,
      catalogModuleTitles: catalogModuleTitles ?? this.catalogModuleTitles,
      mobileShortcuts: mobileShortcuts ?? this.mobileShortcuts,
      dashboardPrivacyUnlocked:
          dashboardPrivacyUnlocked ?? this.dashboardPrivacyUnlocked,
      dashboardPrivacyAuthenticating:
          dashboardPrivacyAuthenticating ?? this.dashboardPrivacyAuthenticating,
    );
  }
}

class AppSessionNotifier extends Notifier<KallahRuntimeSession> {
  @override
  KallahRuntimeSession build() => const KallahRuntimeSession();

  void update(KallahRuntimeSession Function(KallahRuntimeSession s) fn) {
    state = fn(state);
  }

  void clearSession() {
    state = const KallahRuntimeSession();
  }
}

final appSessionProvider =
    NotifierProvider<AppSessionNotifier, KallahRuntimeSession>(
      AppSessionNotifier.new,
    );

/// Convenience provider for feature controllers needing the active SQLCipher DB.
final activeDatabaseProvider = Provider<AppDatabase?>((ref) {
  return ref.watch(appSessionProvider.select((s) => s.database));
});

/// Convenience provider for feature controllers needing the active ControllingEngine.
final controllingEngineProvider = Provider<ControllingEngine?>((ref) {
  return ref.watch(appSessionProvider.select((s) => s.controller));
});
