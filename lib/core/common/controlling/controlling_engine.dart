
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

import 'package:http/http.dart' as http;

import '../../../activation/activation_service.dart';
import '../../../activation/secure_device_store.dart';
import '../../database/app_database.dart';
import '../../config/app_environment.dart';
import '../app_data_provider.dart';
import '../notification/notification_engine.dart';
import '../device_data_access/device_data_request_engine.dart';
import '../image_process/media_sync_service.dart';
import '../voice_model/voice_model_store.dart';
import '../sync/business_transaction/business_transaction_engine.dart';
import '../sync/infrastructure/infrastructure_engine.dart';
import '../sync/system_sync/system_sync_engine.dart';
import '../sync/sync_policy.dart';

enum SyncChannel { system, outbox, page, recovery, commands, health }

class ControllingEngine {
  ControllingEngine({
    required AppDatabase database,
    required ActivationSession initialSession,
    required Future<ActivationSession> Function() sessionProvider,
    required AppDataProvider provider,
    required void Function(bool, List<SystemNotice>) onState,
    required Future<void> Function() onCatalogChanged,
    required void Function() onSessionRejected,
    BusinessReplica? replica,
    WriteLeaseAuthority? writeLeases,
    DeviceCommandChannel? commandChannel,
    http.Client? client,
    Future<void> Function()? syncMedia,
    this.notifications,
  }) : _onSessionRejected = onSessionRejected,
       _system = SystemSyncEngine(
         database: database,
         initialSession: initialSession,
         writeLeases: writeLeases,
         client: client,
         sessionProvider: sessionProvider,
         provider: provider,
         onState: (loading, notices) {
           onState(loading, notices);
           final engine = notifications;
           if (engine != null) {
             unawaited(
               engine
                   .replaceSystemNotices(
                     notices.map((n) => n.toNotificationProjection()).toList(),
                   )
                   .catchError((Object error, StackTrace stack) {
                     developer.log(
                       'System notice projection failed',
                       error: error,
                       stackTrace: stack,
                       name: 'NotificationEngine',
                     );
                   }),
             );
           }
         },
         onCatalogChanged: onCatalogChanged,
         onSessionRejected: onSessionRejected,
       ),
       _provider = provider,
       _business = BusinessTransactionEngine(
         database,
         sessionProvider,
         replica: replica,
         writeLeases: writeLeases,
         onDataApplied: () {
           provider.notifyCatalogChanged();
         },
       ),
       infrastructure = InfrastructureEngine(
         database,
         sessionProvider,
         transport: BackendTransport(client: client),
       ),
       _requests = DeviceDataRequestEngine(
         database,
         sessionProvider,
         channel: commandChannel,
       ),
       _sessionProvider = sessionProvider,
       _connectivityClient = client ?? http.Client(),
       _ownsConnectivityClient = client == null,
       _syncMedia =
           syncMedia ??
           (() async {
             await MediaSyncService.instance.syncNow();
           }) {
    MediaSyncService.instance.attachSessionProvider(sessionProvider);
    _subscription = database.outboxCommitted.listen(
      (_) => request({SyncChannel.outbox}),
    );
  }
  final Future<ActivationSession> Function() _sessionProvider;
  final http.Client _connectivityClient;
  final bool _ownsConnectivityClient;
  final Future<void> Function() _syncMedia;
  final AppDataProvider _provider;
  final NotificationEngine? notifications;
  final SystemSyncEngine _system;
  final BusinessTransactionEngine _business;
  final InfrastructureEngine infrastructure;
  final void Function() _onSessionRejected;
  final DeviceDataRequestEngine _requests;
  late final StreamSubscription<void> _subscription;
  final _pending = <SyncChannel>{};
  final _businessHolds = <String, String>{};
  Timer? _hourly, _pagePoll, _retry, _network;
  bool _active = false, _disposed = false, _checkingNetwork = false;
  int _generation = 0;
  Future<void>? _cycle;
  Future<void>? _mediaCycle;
  DateTime? _lastMediaSync;
  String? _interfaces, _page;
  static const _interfaceInterval = Duration(seconds: 5);
  static const pagePollInterval = Duration(seconds: 2);
  static const _mediaInterval = Duration(minutes: 1);

  bool get canCommitBusiness => !_disposed && _active && _business.compatible;
  String? get replicaInstallationUid => _business.replica?.installation;

  String get syncStatusMessage {
    if (_businessHolds.containsKey('server_domains')) {
      return 'Some saved changes are waiting for server support or current access permission.';
    }
    if (infrastructure.unresolvedCommands > infrastructure.pendingCommands ||
        infrastructure.unresolvedLegacyRows >
            infrastructure.pendingLegacyRows) {
      return 'Some changes need review. Saved data has been retained.';
    }
    return 'Sync is pending. Saved changes will retry automatically when the connection and server are ready.';
  }

  Future<void> commit(LocalBusinessCommand command) async {
    if (_disposed || !_active) throw StateError('Inactive business session');
    await _business.commit(command);
    _resetPagePoll();
    request({SyncChannel.outbox});
  }

  /// The caller owns commit/rollback; the database commit event schedules upload.
  Future<void> commitInTransaction(
    Transaction txn,
    LocalBusinessCommand command,
  ) async {
    if (_disposed || !_active) throw StateError('Inactive business session');
    await _business.commitInTransaction(txn, command);
  }

  void _resetPagePoll() {
    _schedulePagePoll();
  }

  void _schedulePagePoll() {
    _pagePoll?.cancel();
    _pagePoll = null;
    if (!_active || _disposed || _page == null) return;
    _pagePoll = Timer(pagePollInterval, () {
      _pagePoll = null;
      if (!_active || _disposed || _page == null) return;
      if (_cycle == null && _retry?.isActive != true) {
        request({SyncChannel.page});
      }
      _schedulePagePoll();
    });
  }

  bool get updating => _system.updating;
  double? get updateProgress => _system.updateProgress;
  String? get updateStatus => _system.updateStatus;
  String? get updateError => _system.updateError;
  DateTime? get lastSystemSyncAt => _system.lastCheckedAt;
  String? get systemCatalogRevision => _system.catalogRevision;
  String get installedVersion => _system.installedVersion;
  int get installedBuildNumber => _system.installedBuildNumber;
  List<SystemNotice> get cachedNotices => _system.cachedNotices;
  Future<bool> installUpdate(SystemNotice notice) =>
      _system.installUpdate(notice);
  Future<void> dismiss(SystemNotice notice) => _system.dismiss(notice);
  Future<void> dismissAll() => _system.dismissAll();

  void resume() {
    if (_active || _disposed) return;
    _active = true;
    notifications?.resume();
    _system.activate();
    _hourly = Timer.periodic(
      SystemSyncEngine.interval,
      (_) => request(SyncChannel.values.toSet()),
    );
    _resetPagePoll();
    _network = Timer.periodic(
      _interfaceInterval,
      (_) => unawaited(_checkInterfaces()),
    );
    unawaited(_checkInterfaces());
    _catchUp();
  }

  Future<void> _checkInterfaces() async {
    if (_checkingNetwork || !_active) return;
    _checkingNetwork = true;
    final generation = _generation;
    try {
      final interfaces = await NetworkInterface.list();
      final addresses =
          interfaces.expand((i) => i.addresses.map((a) => a.address)).toList()
            ..sort();
      if (!_active || generation != _generation) return;
      final previous = _interfaces;
      _interfaces = addresses.join(',');
      if (previous != null && previous != _interfaces && addresses.isNotEmpty) {
        _retry?.cancel();
        _retry = null;
        _catchUp();
      } else if (_retry?.isActive == true && _cycle == null) {
        // Internet recovery does not always change the LAN address. A public
        // health response only nudges authenticated negotiation; it grants no
        // business access and never acknowledges pending records.
        try {
          final session = _system.initialSession;
          final response = await AppEnvironment.send(
            _connectivityClient,
            'GET',
            AppEnvironment.endpoint(
              AppEnvironment.sessionBase(session),
              '/api/v1/health',
            ),
            headers: {
              'Accept': 'application/json',
              ...AppEnvironment.sessionHeaders(session),
            },
          ).timeout(const Duration(seconds: 3));
          final decoded = jsonDecode(response.body);
          final data = decoded is Map ? decoded['data'] : null;
          if (_active &&
              generation == _generation &&
              response.statusCode == 200 &&
              decoded is Map &&
              decoded['success'] == true &&
              data is Map &&
              data['status'] == 'ok' &&
              (session.environment == null ||
                  data['environment'] == session.environment)) {
            _retry?.cancel();
            _retry = null;
            _catchUp();
          }
        } catch (_) {
          // Keep the durable queue and its bounded authenticated retry.
        }
      }
    } on SocketException {
      // The authenticated heartbeat is authoritative.
    } finally {
      _checkingNetwork = false;
    }
  }

  void _catchUp() {
    final last = infrastructure.lastGeneralRecovery;
    request({
      SyncChannel.health,
      SyncChannel.commands,
      SyncChannel.outbox,
      SyncChannel.page,
      if (_system.due || infrastructure.readiness != ApiReadiness.ready)
        SyncChannel.system,
      if (last == null ||
          DateTime.now().difference(last) >= SystemSyncEngine.interval)
        SyncChannel.recovery,
    });
  }

  void selectPage(String? page) {
    if (_page == page) return;
    _businessHolds.removeWhere((key, _) => key.startsWith('page:'));
    infrastructure.lastHold = _businessHolds.isEmpty
        ? null
        : _businessHolds.entries.map((e) => '${e.key}: ${e.value}').join('; ');
    _retry?.cancel();
    _retry = null;
    _page = page;
    _resetPagePoll();
    if (page != null) request({SyncChannel.page});
  }

  /// Waits for the queued refresh channels, or for work to be handed to retry.
  Future<bool> refreshAll() async {
    if (!_active || _disposed) return false;
    _retry?.cancel();
    _retry = null;
    _pending.addAll(SyncChannel.values.toSet());
    while (true) {
      _startDrain();
      final cycle = _cycle;
      if (cycle == null) break;
      await cycle;
    }
    if (!_disposed) {
      _resetPagePoll();
      _provider.notifyCatalogChanged();
    }
    return _pending.isEmpty &&
        _retry?.isActive != true &&
        _businessHolds.isEmpty &&
        infrastructure.unresolvedLegacyRows == 0 &&
        infrastructure.unresolvedCommands == 0 &&
        infrastructure.lastHold == null;
  }

  void request(Set<SyncChannel> channels) {
    if (!_active || _disposed) return;
    // New durable work must not wait behind an older page/network retry.
    if (channels.contains(SyncChannel.outbox)) {
      _retry?.cancel();
      _retry = null;
    }
    _pending.addAll(channels);
    _startDrain();
  }

  void _startDrain() {
    if (!_active ||
        _disposed ||
        _cycle != null ||
        _retry?.isActive == true ||
        _pending.isEmpty) {
      return;
    }
    _cycle = _drain().whenComplete(() {
      _cycle = null;
      _startDrain();
    });
  }

  Future<bool> _runBusiness({
    required bool Function() active,
    required bool push,
    String? stream,
  }) async {
    final key = stream ?? 'outbox';
    try {
      final more = await _business.run(
        active: active,
        push: push,
        stream: stream,
        enabledDomains: infrastructure.serverDomains,
      );
      _businessHolds.remove(key);
      infrastructure.lastHold = _businessHolds.isEmpty
          ? null
          : _businessHolds.entries
                .map((e) => e.key + ': ' + e.value)
                .join('; ');
      return more;
    } catch (error) {
      if ((error is ActivationException && error.requiresActivation) ||
          (error is BackendHttpError && error.status == 401)) {
        if (active()) _onSessionRejected();
      }
      final reason = error is ReplicaHold
          ? error.reason
          : error is ActivationException
          ? error.requiresActivation
                ? 'authentication_required'
                : 'session_refresh_unavailable'
          : error is BackendHttpError
          ? 'http_' + error.status.toString()
          : error is SocketException ||
                error is http.ClientException ||
                error is HttpException ||
                error is TlsException
          ? 'network_unavailable'
          : error is TimeoutException
          ? 'network_timeout'
          : error is FormatException
          ? 'invalid_projection'
          : 'local_apply_failed';
      if (!active()) return false;
      _businessHolds[key] = reason;
      infrastructure.lastHold = _businessHolds.entries
          .map((e) => e.key + ': ' + e.value)
          .join('; ');
      developer.log(
        'Business sync held for ' + key + ': ' + reason,
        name: 'Kallah.Sync',
      );
      final transient =
          error is SocketException ||
          error is http.ClientException ||
          error is HttpException ||
          error is TlsException ||
          error is TimeoutException ||
          (error is ActivationException && !error.requiresActivation) ||
          (error is BackendHttpError &&
              (error.status >= 500 ||
                  error.status == 408 ||
                  error.status == 429));
      if (transient && active()) {
        _pending.add(
          stream == 'general'
              ? SyncChannel.recovery
              : stream == null
              ? SyncChannel.outbox
              : SyncChannel.page,
        );
        _retry ??= Timer(infrastructure.retryDelay(), () {
          _retry = null;
          request({});
        });
      }
      // Preserve each checkpoint and continue unrelated active-page work.
      return false;
    }
  }

  Future<void> _drain() async {
    final generation = _generation;
    bool active() => _active && generation == _generation;
    while (active() && _pending.isNotEmpty && _retry?.isActive != true) {
      final work = Set.of(_pending);
      _pending.clear();
      try {
        // Local queue visibility must not depend on a successful network call.
        await infrastructure.refreshCounts();
        // Attempt control-plane refresh first, but do not let an optional
        // catalog/notice refresh failure suppress Business Sync. Business writes
        // still require a fresh authenticated v2 capability check and the API
        // revalidates current license, role, feature and branch scope per command.
        if (work.contains(SyncChannel.system) ||
            infrastructure.readiness != ApiReadiness.ready) {
          final ok = await _system.syncNow();
          if (!active()) return;
          infrastructure.heartbeat(ok);
          if (!ok) {
            _businessHolds['control'] =
                _system.lastFailure ?? 'system_sync_unavailable';
            infrastructure.lastHold = _businessHolds['control'];
            // Continue to authenticated capability negotiation below. If the
            // session/license was actually revoked, that endpoint will fail
            // closed and Business Sync will remain held.
          } else {
            _businessHolds.remove('control');
          }
        }
        if (!active()) return;
        if (active() &&
            (work.contains(SyncChannel.health) ||
                infrastructure.readiness != ApiReadiness.ready)) {
          await infrastructure.checkCompatibility(
            negotiation: _business.compatible || _requests.channel != null,
          );
          final negotiatedEpoch = infrastructure.serverEpoch;
          if (infrastructure.capabilityStatus == 'compatible' &&
              negotiatedEpoch != null &&
              negotiatedEpoch.isNotEmpty &&
              _business.replica is HttpBusinessReplica) {
            (_business.replica as HttpBusinessReplica).adoptEpoch(
              negotiatedEpoch,
            );
          }
        }
        final replica = _business.replica;
        if (infrastructure.businessWrites &&
            replica != null &&
            _business.compatible &&
            active() &&
            replica.installation == infrastructure.serverInstallation &&
            replica.epoch == infrastructure.serverEpoch &&
            replica.filterVersion == infrastructure.serverFilter &&
            infrastructure.serverDomains
                .intersection(replica.domains)
                .isNotEmpty) {
          if (work.contains(SyncChannel.outbox) ||
              work.contains(SyncChannel.recovery)) {
            try {
              await _business.enqueueLegacyInventory(
                infrastructure.serverDomains,
              );
              _businessHolds.remove('legacy_inventory');
            } catch (error) {
              _businessHolds['legacy_inventory'] = error is ReplicaHold
                  ? error.reason
                  : 'legacy_conversion_failed';
              developer.log(
                'Could not convert legacy inventory rows',
                name: 'Kallah.Sync',
                error: error,
              );
            }
            // A fresh snapshot can be held while local proposals are pending.
            // Finish all runnable push batches before trying either pull stream.
            while (active() &&
                await _runBusiness(active: active, push: true)) {}
            if (active() && work.contains(SyncChannel.recovery)) {
              final more = await _runBusiness(
                active: active,
                push: false,
                stream: 'general',
              );
              if (active() && more) {
                _pending.add(SyncChannel.recovery);
              } else if (active() && !_businessHolds.containsKey('general')) {
                infrastructure.lastGeneralRecovery = DateTime.now().toUtc();
              }
            }
          }
          final page = _page;
          bool pageActive() => active() && page == _page;
          if (page != null && pageActive() && work.contains(SyncChannel.page)) {
            final more = await _runBusiness(
              active: pageActive,
              push: false,
              stream: 'page:$page',
            );
            if (more && pageActive()) _pending.add(SyncChannel.page);
            if (pageActive() && !_businessHolds.containsKey('page:' + page)) {
              infrastructure.lastPageSync = DateTime.now().toUtc();
            }
          }
        }
        if (active() && replica == null) {
          _businessHolds['compatibility'] = 'replica_not_configured';
        } else if (active() &&
            replica != null &&
            (!infrastructure.businessWrites ||
                replica.installation != infrastructure.serverInstallation ||
                replica.epoch != infrastructure.serverEpoch ||
                replica.filterVersion != infrastructure.serverFilter ||
                infrastructure.serverDomains
                    .intersection(replica.domains)
                    .isEmpty)) {
          _businessHolds['compatibility'] =
              infrastructure.capabilityStatus == 'compatible'
              ? 'installation_filter_or_domain_mismatch'
              : infrastructure.capabilityStatus ?? 'unavailable';
          infrastructure.lastHold =
              'Business sync unavailable: ' + _businessHolds['compatibility']!;
        } else {
          _businessHolds.remove('compatibility');
        }
        if (active() &&
            infrastructure.deviceCommands &&
            _requests.channel?.installation ==
                infrastructure.serverInstallation &&
            work.contains(SyncChannel.commands)) {
          await _requests.check(active);
        }
        // Best-effort offline-first media sync (original files only in R2;
        // never blocks business sync or puts core channels into retry hold).
        if (active() &&
            (work.contains(SyncChannel.outbox) ||
                work.contains(SyncChannel.recovery) ||
                work.contains(SyncChannel.page))) {
          _startMediaSync();
        }
        await infrastructure.refreshCounts();
        final unavailable = await _business.pendingUnavailableDomains(
          infrastructure.serverDomains,
        );
        if (unavailable.isEmpty) {
          _businessHolds.remove('server_domains');
        } else {
          _businessHolds['server_domains'] =
              'unavailable:${(unavailable.toList()..sort()).join(',')}';
        }
        if (infrastructure.unresolvedLegacyRows > 0) {
          _businessHolds['legacy_rows'] =
              'legacy_reconciliation_required:${infrastructure.unresolvedLegacyRows}';
        } else {
          _businessHolds.remove('legacy_rows');
        }
        if (infrastructure.unresolvedCommands > 0) {
          _businessHolds['outbox_records'] = 'unresolved_commands';
        } else {
          _businessHolds.remove('outbox_records');
        }
        infrastructure.lastHold = _businessHolds.isEmpty
            ? null
            : _businessHolds.entries
                  .map((e) => '${e.key}: ${e.value}')
                  .join('; ');
        if (_retry?.isActive != true) infrastructure.recovered();
      } catch (error) {
        if (error is ActivationException && error.requiresActivation) {
          infrastructure.lastHold = 'authentication_required';
          _businessHolds['control'] = 'authentication_required';
          if (active()) _onSessionRejected();
          continue;
        }
        if (error is FormatException ||
            error is ReplicaHold ||
            (error is BackendHttpError &&
                error.status >= 400 &&
                error.status < 500 &&
                error.status != 408 &&
                error.status != 429)) {
          infrastructure.lastHold = error is BackendHttpError
              ? 'http_${error.status}'
              : error is ReplicaHold
              ? error.reason
              : 'invalid_response';
          developer.log(
            'Sync hold (${infrastructure.lastHold}): $error',
            name: 'Kallah.Sync',
          );
          _businessHolds['control'] =
              infrastructure.lastHold ?? 'invalid_response';
          // Preserve pending records. A future authorized refresh or recovery
          // can resolve a policy denial, missing predecessor or contract change.
          continue;
        }
        if (active()) {
          developer.log(
            'Sync postponed (${error.runtimeType})',
            name: 'Kallah.Sync',
          );
          _pending.addAll(work);
          _retry = Timer(infrastructure.retryDelay(), () {
            _retry = null;
            request({});
          });
        }
        return;
      }
    }
  }

  void _startMediaSync() {
    final last = _lastMediaSync;
    if (_mediaCycle != null ||
        (last != null && DateTime.now().difference(last) < _mediaInterval)) {
      return;
    }
    _lastMediaSync = DateTime.now();
    _mediaCycle = Future<void>.sync(() async {
          try {
            await _system.checkAppUpdateNow();
          } catch (_) {}
          await _syncMedia();
          await VoiceModelStore(sessionLoader: _sessionProvider).pullLatestFromR2();
        })
        .catchError((Object error, StackTrace stack) {
          developer.log(
            'Media sync postponed',
            error: error,
            stackTrace: stack,
            name: 'Kallah.MediaSync',
          );
        })
        .whenComplete(() => _mediaCycle = null);
  }

  void pause() {
    _active = false;
    notifications?.pause();
    _generation++;
    _pending.clear();
    _hourly?.cancel();
    _pagePoll?.cancel();
    _pagePoll = null;
    _retry?.cancel();
    _network?.cancel();
    if (!_disposed) _system.pause();
  }

  Future<void> dispose() async {
    _disposed = true;
    MediaSyncService.instance.detachSessionProvider(_sessionProvider);
    pause();
    _system.dispose();
    infrastructure.dispose();
    await _subscription.cancel();
    await _cycle;
    await _mediaCycle;
    if (_ownsConnectivityClient) _connectivityClient.close();
    await notifications?.dispose();
  }
}
