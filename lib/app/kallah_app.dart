import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart' show sqfliteDatabaseFactoryFfi;

import '../Secret Page/secret_db_service.dart';
import '../Secret Page/secret_page.dart';
import '../activation/Page.dart';
import '../activation/activation_service.dart';
import '../activation/secure_device_store.dart';
import '../core/common/app_data_provider.dart';
import '../core/common/controlling/controlling_engine.dart';
import '../core/common/device_data_access/device_data_request_engine.dart';
import '../core/common/notification/notification_engine.dart';
import '../core/common/notification/notification_models.dart';
import '../core/common/notification/notification_native_adapter.dart';
import '../core/common/sync/business_transaction/business_transaction_engine.dart';
import '../core/common/sync/infrastructure/infrastructure_engine.dart';
import '../core/common/sync/sync_policy.dart';
import '../core/common/sync/system_sync/system_sync_engine.dart';
import '../core/config/app_environment.dart';
import '../core/database/app_database.dart';
import '../core/database/database_tables.dart';
import '../core/security/rbac_controller.dart';
import '../core/theme/kallah_theme_preset.dart';
import '../core/theme/theme_controller.dart';
import 'module_registry.dart';
import 'providers/app_session_providers.dart';
import 'shell/adaptive_pos_shell.dart';
import 'shell/workspace_tabs_controller.dart';

/// Root KALLAH POS v2 Application Widget.
///
/// Replaces Work 1's 3,200-line monolithic `lib/app.dart` while preserving
/// 100% of production behavior:
/// - Dynamic `LD`/`LT`/`LP` license environment routing (`DEV` / `TST` / `PRD`)
/// - Environment-scoped SQLCipher database & `ControllingEngine` sync lifecycle
/// - 8 persisted KALLAH Theme Presets + Windows 11 native title bar sync
/// - Granular RBAC role enforcement across sidebar, tabs & modules
/// - Biometric Dashboard Privacy Unlock (30s idle lock + background auto-lock)
/// - 10-tap-in-4s Secret Access Console (OTP verified with lifecycle auto-lock)
class KallahApp extends StatelessWidget {
  // Windows inactive means focus moved to another visible window. It must not
  // stop branch sync; hidden/paused/detached still suspend background work.
  static bool keepsSyncRunning(
    AppLifecycleState state,
    TargetPlatform platform,
  ) =>
      state == AppLifecycleState.resumed ||
      (!kIsWeb &&
          platform == TargetPlatform.windows &&
          state == AppLifecycleState.inactive);

  const KallahApp({super.key})
      : _skipActivation = false,
        authenticatePrivacy = null,
        onSecretAccessTriggered = null;

  @visibleForTesting
  const KallahApp.testing({
    super.key,
    this.authenticatePrivacy,
    this.onSecretAccessTriggered,
  }) : _skipActivation = true;

  final bool _skipActivation;
  @visibleForTesting
  final Future<bool> Function()? authenticatePrivacy;
  @visibleForTesting
  final VoidCallback? onSecretAccessTriggered;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      child: _KallahAppRoot(
        skipActivation: _skipActivation,
        authenticatePrivacy: authenticatePrivacy,
        onSecretAccessTriggered: onSecretAccessTriggered,
      ),
    );
  }
}

class _KallahAppRoot extends ConsumerStatefulWidget {
  const _KallahAppRoot({
    required this.skipActivation,
    this.authenticatePrivacy,
    this.onSecretAccessTriggered,
  });

  final bool skipActivation;
  final Future<bool> Function()? authenticatePrivacy;
  final VoidCallback? onSecretAccessTriggered;

  @override
  ConsumerState<_KallahAppRoot> createState() => _KallahAppState();
}

class _KallahAppState extends ConsumerState<_KallahAppRoot>
    with WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  final _navigatorKey = GlobalKey<NavigatorState>();
  final AppDataProvider _provider = AppDataProvider.shared;
  final ActivationService _activationService = ActivationService();
  final LocalAuthentication _localAuthentication = LocalAuthentication();

  AppDatabase? _database;
  ControllingEngine? _controller;
  NotificationEngine? _notifications;
  PlatformNotificationNativeAdapter? _nativeNotificationAdapter;
  ActivationSession? _activationSession;

  StreamSubscription<List<NotificationEntry>>? _notificationSub;
  StreamSubscription<NotificationEntry>? _nativeTapSub;
  StreamSubscription<NotificationEntry>? _popupSub;
  Timer? _dashboardPrivacyIdleTimer;
  Timer? _activationExpiryTimer;
  Timer? _secretAccessTapResetTimer;

  bool _checkingActivation = true;
  bool _loadingWorkspace = true;
  bool _workspaceFullscreen = false;
  bool _requestingSecretAccess = false;
  bool _pendingNativeDrawer = false;
  int _secretAccessTapCount = 0;
  DateTime? _lastBackPressedAt;
  String? _activationError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAppVersion();
    if (widget.skipActivation) {
      _checkingActivation = false;
      _initializeWorkspace();
    } else {
      _restoreActivation();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dashboardPrivacyIdleTimer?.cancel();
    _activationExpiryTimer?.cancel();
    _secretAccessTapResetTimer?.cancel();
    _notificationSub?.cancel();
    _nativeTapSub?.cancel();
    _popupSub?.cancel();
    _notifications?.dispose();
    _controller?.dispose();
    unawaited(_database?.close());
    super.dispose();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final clean = info.version.replaceFirst(RegExp(r'\.0$'), '');
      ref.read(appSessionProvider.notifier).update(
            (s) => s.copyWith(appVersion: clean),
          );
    } catch (_) {
      // Package info may be absent in widget tests.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final session = ref.read(appSessionProvider);
    if (state != AppLifecycleState.resumed &&
        !session.dashboardPrivacyAuthenticating) {
      _lockDashboardPrivacy();
    }
    if (KallahApp.keepsSyncRunning(state, defaultTargetPlatform)) {
      _controller?.resume();
    } else {
      _controller?.pause();
    }
    if (state == AppLifecycleState.resumed &&
        !widget.skipActivation &&
        _activationSession != null) {
      unawaited(_checkActivationExpiry());
    }
  }

  // ── Activation & Environment-Scoped Encrypted Database ─────────────────────

  Future<AppDatabase> _openEncryptedDatabase(ActivationSession session) async {
    final supportDirectory = await getApplicationSupportDirectory();
    final dbFileName = AppEnvironment.databaseFileName(
      session,
      defaultPrdFileName: DatabaseTables.suggestedFileName,
    );
    final database = AppDatabase(
      databaseFactory: sqfliteDatabaseFactoryFfi,
      databasePath: path.join(supportDirectory.path, dbFileName),
      databaseKey: session.databaseKey,
      deviceId: int.tryParse(session.deviceUid ?? ''),
      userId: session.userId,
      branchUid: session.branchUid,
      tenantUid: session.tenantUid,
    );
    await database.open();
    return database;
  }

  Future<void> _ensureHostedBranch(
    AppDatabase database,
    ActivationSession session,
  ) async {
    final hosted = _activationService.verifiedBranchDetails;
    if (hosted != null) {
      await database.upsertHostedBranch(
        hostedTenantUid: hosted.tenantUid,
        hostedBranchUid: hosted.branchUid,
        hostedTenantName: hosted.tenantName,
        hostedBranchCode: hosted.branchCode,
        hostedBranchName: hosted.name,
        hostedBusinessType: hosted.businessType,
      );
      return;
    }
    final tenantUid = session.tenantUid;
    final branchUid = session.branchUid;
    if (tenantUid == null || branchUid == null) {
      throw StateError('Offline branch identity is unavailable.');
    }
    await database.requireHostedBranch(
      hostedTenantUid: tenantUid,
      hostedBranchUid: branchUid,
    );
  }

  Future<void> _restoreActivation() async {
    AppDatabase? database;
    try {
      final storedSession = await _activationService.restoreSession();
      ActivationSession? session;
      String? installationUid;
      if (storedSession != null) {
        session = await _activationService.validateDeviceSession(storedSession);
        installationUid = await _activationService.installationInstanceId();
        database = await _openEncryptedDatabase(session);
        await _ensureHostedBranch(database, session);
      }
      if (!mounted) {
        await database?.close();
        return;
      }
      setState(() {
        _activationSession = session;
        _database = database;
        _checkingActivation = false;
        _activationError = null;
      });
      if (session != null && database != null && installationUid != null) {
        _startController(database, session, installationUid: installationUid);
        _scheduleActivationExpiryCheck();
        await _initializeWorkspace();
      } else {
        await _cancelUnscopedNativeNotifications();
      }
    } catch (error) {
      await _cancelUnscopedNativeNotifications();
      await database?.close();
      if (!mounted) return;
      setState(() {
        _checkingActivation = false;
        _activationError = error.toString();
      });
    }
  }

  Future<void> _completeActivation(ActivationSession session) async {
    final verifiedSession = await _activationService.validateDeviceSession(
      session,
      preferStoredSession: false,
    );
    final installationUid = await _activationService.installationInstanceId();
    final database = await _openEncryptedDatabase(verifiedSession);
    try {
      await _ensureHostedBranch(database, verifiedSession);
    } catch (_) {
      await database.close();
      rethrow;
    }
    if (!mounted) {
      await database.close();
      return;
    }
    setState(() {
      _activationSession = verifiedSession;
      _database = database;
      _checkingActivation = false;
      _activationError = null;
    });
    _startController(
      database,
      verifiedSession,
      installationUid: installationUid,
    );
    _scheduleActivationExpiryCheck();
    await _initializeWorkspace();
  }

  void _scheduleActivationExpiryCheck() {
    _activationExpiryTimer?.cancel();
    _activationExpiryTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(_checkActivationExpiry()),
    );
  }

  Future<void> _checkActivationExpiry() async {
    final session = _activationSession;
    if (session == null || widget.skipActivation) return;
    try {
      final refreshed = await _activationService.validateDeviceSession(session);
      if (!mounted) return;
      _activationSession = refreshed;
      ref.read(appSessionProvider.notifier).update(
            (s) => s.copyWith(activationSession: refreshed),
          );
    } on ActivationException catch (error) {
      if (!error.requiresActivation || !mounted) return;
      _controller?.dispose();
      _controller = null;
      await _database?.close();
      _database = null;
      if (!mounted) return;
      ref.read(appSessionProvider.notifier).clearSession();
      setState(() {
        _activationSession = null;
        _activationError = error.message;
      });
    } catch (_) {
      // Transient offline errors keep the activated session usable offline.
    }
  }

  void _startController(
    AppDatabase database,
    ActivationSession session, {
    required String installationUid,
  }) {
    _provider.bindDatabase(database);
    final verifier = SignedEnvelopeVerifier.forEnvironment(session.environment);
    final transport = verifier.configured
        ? BackendTransport(
            sessionProvider: _activationService.sessionForSync,
            refreshSession: _activationService.refreshSessionAfterRejection,
          )
        : null;
    final writeLeases = verifier.configured
        ? WriteLeaseAuthority.pinned(
            installation: installationUid,
            verifier: verifier,
          )
        : null;
    final replica = transport != null
        ? HttpBusinessReplica.customerPilot(
            transport: transport,
            installation: installationUid,
            verifier: verifier,
          )
        : null;
    final commandChannel = transport != null
        ? HttpDeviceCommandChannel.pinned(
            transport: transport,
            proof: HttpBusinessReplica.installationProof(installationUid),
            installation: installationUid,
            database: database,
            verifier: verifier,
          )
        : null;

    NotificationEngine? notificationEngine;
    if (database.userId != null &&
        database.deviceId != null &&
        database.tenantUid?.isNotEmpty == true &&
        database.branchUid?.isNotEmpty == true) {
      final nativeAdapter =
          !kIsWeb && (Platform.isAndroid || Platform.isWindows)
              ? (_nativeNotificationAdapter ??=
                  PlatformNotificationNativeAdapter())
              : null;
      final engine = NotificationEngine.forSession(
        database,
        nativeAdapter: nativeAdapter,
      );
      notificationEngine = engine;
      _notifications = engine;
      engine.attach();
      _notificationSub?.cancel();
      _notificationSub = engine.watchNotifications().listen((entries) {
        if (mounted && identical(_notifications, engine)) {
          ref.read(appSessionProvider.notifier).update(
                (s) => s.copyWith(notifications: entries),
              );
        }
      });
      _nativeTapSub?.cancel();
      _nativeTapSub = engine.nativeTaps.listen((_) {
        if (mounted && identical(_notifications, engine)) {
          _pendingNativeDrawer = true;
          _showPendingNativeDrawer();
        }
      });
      _popupSub?.cancel();
      _popupSub = engine.popups.listen((entry) {
        if (!mounted || !identical(_notifications, engine)) return;
        _scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(entry.title)),
        );
        if (engine.preferences.sound) {
          unawaited(
            SystemSound.play(SystemSoundType.click).catchError((Object _) {}),
          );
        }
        if (engine.preferences.vibration) {
          unawaited(HapticFeedback.lightImpact().catchError((Object _) {}));
        }
      });
    }

    final worker = ControllingEngine(
      notifications: notificationEngine,
      database: database,
      initialSession: session,
      sessionProvider: _activationService.sessionForSync,
      provider: _provider,
      onState: (loading, notices) {
        if (!mounted) return;
        ref.read(appSessionProvider.notifier).update(
              (s) => s.copyWith(
                systemSyncLoading: loading,
                systemNotices: notices,
              ),
            );
      },
      onCatalogChanged: _reloadSystemModules,
      onSessionRejected: () {
        if (mounted) unawaited(_checkActivationExpiry());
      },
      replica: replica,
      writeLeases: writeLeases,
      commandChannel: commandChannel,
    );
    _controller = worker;

    ref.read(appSessionProvider.notifier).update(
          (s) => s.copyWith(
            database: database,
            controller: worker,
            activationService: _activationService,
            dataProvider: _provider,
            notificationEngine: notificationEngine,
            activationSession: session,
          ),
        );

    final activeModule = ref.read(workspaceTabsControllerProvider).activeModuleId;
    worker.selectPage(activeModule);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
      worker.resume();
    }
  }

  Future<void> _initializeWorkspace() async {
    setState(() => _loadingWorkspace = true);
    try {
      await ref
          .read(themeControllerProvider.notifier)
          .hydrateFromStorage(_provider);
      await ref
          .read(rbacControllerProvider.notifier)
          .hydrateOverrides(_provider);
      await _reloadSystemModules();
    } finally {
      if (mounted) {
        setState(() => _loadingWorkspace = false);
      }
    }
  }

  Future<void> _reloadSystemModules() async {
    final enabledMap = <String, bool>{};
    final titleMap = <String, String>{};
    String businessName = 'KALLAH POS';
    String? roleCode;
    List<String> shortcuts = kDefaultMobileShortcuts;

    try {
      final loaded = await _provider.read('modules');
      if (loaded is List) {
        for (final entry in loaded) {
          if (entry is! Map) continue;
          final id = entry['id']?.toString().trim();
          if (id == null || id.isEmpty) continue;
          final status = entry['status']?.toString().toLowerCase() ?? 'enabled';
          enabledMap[id] = status != 'disabled' && entry['enabled'] != false;
          final title = entry['title']?.toString().trim();
          if (title != null && title.isNotEmpty) {
            titleMap[id] = title;
          }
        }
      }
    } catch (_) {
      // Keep default module definitions if catalog read fails transiently.
    }

    try {
      final business = await _provider.read('business');
      final name = business is Map ? business['name'] : null;
      if (name is String && name.trim().isNotEmpty) {
        businessName = name.trim();
      }
    } catch (_) {}

    try {
      final savedShortcuts = await _provider.read('ui.shortcuts');
      if (savedShortcuts is List) {
        final parsed = savedShortcuts
            .map((e) => e.toString())
            .where((id) => id.isNotEmpty)
            .toList(growable: false);
        if (parsed.isNotEmpty) shortcuts = parsed;
      }
    } catch (_) {}

    try {
      final db = _database;
      if (db != null) {
        roleCode = await db.readCurrentUserRole();
      }
    } catch (_) {}

    if (!mounted) return;
    _provider.notifyCatalogChanged();

    if (roleCode != null && roleCode.trim().isNotEmpty) {
      ref.read(rbacControllerProvider.notifier).setVerifiedRole(roleCode);
    }

    ref.read(appSessionProvider.notifier).update(
          (s) => s.copyWith(
            businessName: businessName,
            catalogModuleEnabled: enabledMap,
            catalogModuleTitles: titleMap,
            mobileShortcuts: shortcuts,
          ),
        );
    ref.read(workspaceTabsControllerProvider.notifier).reconcilePermissions();

    final engine = _notifications;
    if (engine != null) {
      unawaited(engine.refresh().catchError((Object _) {}));
    }
  }

  void _showPendingNativeDrawer() {
    if (!_pendingNativeDrawer || !mounted || _loadingWorkspace) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pendingNativeDrawer) return;
      _pendingNativeDrawer = false;
      _scaffoldKey.currentState?.openEndDrawer();
    });
  }

  Future<void> _cancelUnscopedNativeNotifications() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final adapter =
          _nativeNotificationAdapter ??= PlatformNotificationNativeAdapter();
      await adapter.initialize((_) {});
      await adapter.cancelAll();
    } catch (_) {}
  }

  // ── Biometric Dashboard Privacy Unlock (30s Auto-Lock) ────────────────────

  void _lockDashboardPrivacy() {
    _dashboardPrivacyIdleTimer?.cancel();
    _dashboardPrivacyIdleTimer = null;
    final session = ref.read(appSessionProvider);
    if (session.dashboardPrivacyUnlocked && mounted) {
      ref.read(appSessionProvider.notifier).update(
            (s) => s.copyWith(dashboardPrivacyUnlocked: false),
          );
    }
  }

  void _recordDashboardActivity() {
    final session = ref.read(appSessionProvider);
    final activeId = ref.read(workspaceTabsControllerProvider).activeModuleId;
    if (!session.dashboardPrivacyUnlocked || activeId != 'dashboard') return;
    _dashboardPrivacyIdleTimer?.cancel();
    _dashboardPrivacyIdleTimer = Timer(
      const Duration(seconds: 30),
      _lockDashboardPrivacy,
    );
  }

  Future<bool> _requestDashboardPrivacyUnlock() async {
    final current = ref.read(appSessionProvider);
    if (current.dashboardPrivacyUnlocked) return true;
    if (current.dashboardPrivacyAuthenticating) return false;
    ref.read(appSessionProvider.notifier).update(
          (s) => s.copyWith(dashboardPrivacyAuthenticating: true),
        );
    var authenticated = false;
    try {
      final hook = widget.authenticatePrivacy;
      authenticated = hook != null
          ? await hook()
          : await _localAuthentication.authenticate(
              localizedReason:
                  'Authenticate to view dashboard financial details',
              biometricOnly: false,
            );
    } catch (_) {
      authenticated = false;
    }
    if (!mounted) return false;
    final activeId = ref.read(workspaceTabsControllerProvider).activeModuleId;
    final unlocked = authenticated && activeId == 'dashboard';
    ref.read(appSessionProvider.notifier).update(
          (s) => s.copyWith(
            dashboardPrivacyAuthenticating: false,
            dashboardPrivacyUnlocked: unlocked,
          ),
        );
    if (unlocked) _recordDashboardActivity();
    return unlocked;
  }

  // ── Secret Access Console (10 Taps in 4s + Server OTP Verification) ───────

  void _recordSecretAccessTap() {
    if (_requestingSecretAccess) return;
    _secretAccessTapCount++;
    _secretAccessTapResetTimer?.cancel();
    _secretAccessTapResetTimer = Timer(const Duration(seconds: 4), () {
      _secretAccessTapCount = 0;
    });
    if (_secretAccessTapCount < 10) return;
    _secretAccessTapCount = 0;
    _secretAccessTapResetTimer?.cancel();
    final testHook = widget.onSecretAccessTriggered;
    if (testHook != null) {
      testHook();
      return;
    }
    unawaited(_requestSecretAccess());
  }

  Future<void> _requestSecretAccess() async {
    if (_requestingSecretAccess) return;
    if (_activationSession == null) {
      _showInfoDialog(
        'Secret access unavailable',
        'Activate this POS device before requesting Secret Console OTP access.',
      );
      return;
    }
    setState(() => _requestingSecretAccess = true);
    try {
      final challenge = await _activationService.requestSecretAccess();
      if (!mounted) return;
      _scaffoldKey.currentState?.closeDrawer();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;
      final activeDatabase = _database;
      if (activeDatabase == null) {
        throw StateError('Activated SQLCipher database is unavailable.');
      }
      var consoleActive = false;
      await _navigatorKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SecretAccessPage(
            challenge: challenge,
            onVerify: (code) => _activationService.verifySecretAccess(
              requestId: challenge.requestId,
              code: code,
            ),
            openVerifiedConsole: () async {
              if (!mounted ||
                  _activationSession == null ||
                  !identical(_database, activeDatabase)) {
                throw StateError('POS activation expired. Access denied.');
              }
              await activeDatabase.open();
              consoleActive = true;
              return SecretDbService(
                activeDatabase,
                isActive: () =>
                    consoleActive &&
                    mounted &&
                    _activationSession != null &&
                    identical(_database, activeDatabase),
              );
            },
            onConsoleExit: () {
              consoleActive = false;
              if (!mounted) return;
              _lockDashboardPrivacy();
              ref
                  .read(workspaceTabsControllerProvider.notifier)
                  .openModule('dashboard');
            },
          ),
        ),
      );
      if (mounted && _database != null) {
        await _reloadSystemModules();
      }
    } catch (error) {
      if (mounted) {
        _showInfoDialog('Secret access unavailable', error.toString());
      }
    } finally {
      if (mounted) setState(() => _requestingSecretAccess = false);
    }
  }

  Future<void> _triggerAppUpdate(SystemNotice notice) async {
    final worker = _controller;
    if (worker == null || worker.updating) return;
    if (!kIsWeb && Platform.isWindows) {
      final dialogContext = _navigatorKey.currentContext;
      if (dialogContext == null) return;
      final confirmed = await showDialog<bool>(
        context: dialogContext,
        barrierDismissible: !notice.isForceUpdate,
        builder: (ctx) => AlertDialog(
          title: Text('Update & Restart (${notice.title})'),
          content: const Text(
            'KALLAH POS will download the verified Windows installer, close '
            'briefly to apply the update, and automatically reopen.\n\n'
            'Your encrypted database and device activation will remain intact.',
          ),
          actions: [
            if (!notice.isForceUpdate)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Later'),
              ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.system_update_alt_rounded, size: 18),
              label: const Text('Update & Restart'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final ok = await worker.installUpdate(notice);
    if (!ok && mounted && worker.updateError != null) {
      _showInfoDialog('Update failed', worker.updateError!);
    }
  }

  void _handleDashboardQuickAction(String moduleId, String actionId) {
    final normalized = switch (moduleId) {
      'people' => 'customers',
      'credit' => 'credit_dues',
      _ => moduleId,
    };
    ref
        .read(workspaceTabsControllerProvider.notifier)
        .openModule(normalized, initialAction: actionId.isEmpty ? null : actionId);
  }

  void _handleRootBack() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
      _lastBackPressedAt = null;
      return;
    }
    if (_workspaceFullscreen) {
      setState(() => _workspaceFullscreen = false);
      _lastBackPressedAt = null;
      return;
    }
    final now = DateTime.now();
    if (_lastBackPressedAt != null &&
        now.difference(_lastBackPressedAt!) < const Duration(seconds: 2)) {
      _lastBackPressedAt = null;
      if (!kIsWeb && Platform.isWindows) {
        exit(0);
      } else if (!kIsWeb && Platform.isAndroid) {
        SystemNavigator.pop();
      }
      return;
    }
    _lastBackPressedAt = now;
    _scaffoldMessengerKey.currentState?.showSnackBar(
      const SnackBar(
        content: Text('Press back again to exit KALLAH POS'),
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _confirmExitApp() async {
    final ctx = _navigatorKey.currentContext;
    if (ctx == null) return;
    final confirm = await showDialog<bool>(
      context: ctx,
      builder: (dialog) => AlertDialog(
        title: const Text('Exit KALLAH POS?'),
        content: const Text('Your encrypted local sales and stock data are safely saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Exit'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (!kIsWeb && Platform.isWindows) {
      exit(0);
    } else if (!kIsWeb && Platform.isAndroid) {
      SystemNavigator.pop();
    }
  }

  void _showInfoDialog(String title, String message) {
    final ctx = _navigatorKey.currentContext;
    if (ctx == null) return;
    showDialog<void>(
      context: ctx,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance = ref.watch(themeControllerProvider);
    final themeData = buildKallahTheme(appearance.preset);

    return MaterialApp(
      title: 'KALLAH POS',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: themeData,
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_checkingActivation) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(strokeWidth: 2.5),
              SizedBox(height: 14),
              Text('Verifying KALLAH POS device session...'),
            ],
          ),
        ),
      );
    }

    if (!widget.skipActivation && _activationSession == null) {
      return ActivationPage(
        service: _activationService,
        initialError: _activationError,
        onActivated: _completeActivation,
      );
    }

    if (_loadingWorkspace) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(strokeWidth: 2.5),
              SizedBox(height: 14),
              Text('Loading KALLAH POS workspace...'),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleRootBack();
      },
      child: AdaptivePosShell(
        scaffoldKey: _scaffoldKey,
        skipActivation: widget.skipActivation,
        workspaceFullscreen: _workspaceFullscreen,
        onWorkspaceFullscreenChanged: (fs) {
          if (mounted && _workspaceFullscreen != fs) {
            setState(() => _workspaceFullscreen = fs);
          }
        },
        onPrivacyRequest: _requestDashboardPrivacyUnlock,
        onPrivacyLock: _lockDashboardPrivacy,
        onDashboardQuickAction: _handleDashboardQuickAction,
        onBrandTapForSecretAccess: _recordSecretAccessTap,
        onRequestSecretAccess: () => unawaited(_requestSecretAccess()),
        onInstallUpdate: _triggerAppUpdate,
        onExitRequested: () => unawaited(_confirmExitApp()),
        onUserActivity: _recordDashboardActivity,
      ),
    );
  }
}
