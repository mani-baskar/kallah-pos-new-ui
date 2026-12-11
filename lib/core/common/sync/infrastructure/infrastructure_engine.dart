import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../../../activation/secure_device_store.dart';
import '../../../config/app_environment.dart';

import '../../../database/app_database.dart';
import '../../../database/database_tables.dart';

/// Bounded authenticated JSON exchange shared by control-plane capability
/// inspection and the opt-in v2 transports. Never forward a bearer on redirect.
/// The caller signs the exact method, URI and encoded bytes when proof is required.
typedef InstallationProof = Future<Map<String, String>> Function(
  String method,
  Uri uri,
  List<int> body,
);

class BackendTransport {
  BackendTransport({
    http.Client? client,
    Uri? base,
    this.sessionProvider,
    this.refreshSession,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _baseOverride = base;
  final http.Client _client;
  final bool _ownsClient;
  final Uri? _baseOverride;
  final Future<ActivationSession> Function()? sessionProvider;
  final Future<ActivationSession> Function(ActivationSession)? refreshSession;

  Future<Map<String, Object?>> exchange(
    ActivationSession session,
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? payload,
    InstallationProof? proof,
    int maxBytes = 16384,
  }) async {
    var current = await sessionProvider?.call() ?? session;
    void verifySession() {
      if (!AppEnvironment.sameRoute(current, session) ||
          current.tenantUid != session.tenantUid ||
          current.branchUid != session.branchUid ||
          current.deviceUid != session.deviceUid ||
          current.userId != session.userId ||
          current.databaseKey != session.databaseKey) {
        throw StateError('Authenticated exchange identity changed');
      }
    }

    verifySession();
    try {
      return await _exchange(
        current,
        method,
        path,
        query: query,
        payload: payload,
        proof: proof,
        maxBytes: maxBytes,
      );
    } on BackendHttpError catch (error) {
      if (error.status != 401 || refreshSession == null) rethrow;
      current = await refreshSession!(current);
      verifySession();
      // Authentication rejected the request before handling it. Keep its exact
      // operation/body and regenerate proof for this single authenticated retry.
      return _exchange(
        current,
        method,
        path,
        query: query,
        payload: payload,
        proof: proof,
        maxBytes: maxBytes,
      );
    }
  }

  Future<Map<String, Object?>> _exchange(
    ActivationSession session,
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? payload,
    InstallationProof? proof,
    required int maxBytes,
  }) async {
    final base = _baseOverride ?? AppEnvironment.sessionBase(session);
    final expectedOrigin = AppEnvironment.transportBase(base).origin;
    final uri = AppEnvironment.endpoint(base, path, query: query);
    if (uri.scheme != 'https' ||
        uri.origin != expectedOrigin ||
        session.accessToken?.isNotEmpty != true ||
        maxBytes < 1 ||
        maxBytes > 1024 * 1024) {
      throw StateError('Invalid authenticated exchange');
    }
    final bytes = payload == null ? <int>[] : utf8.encode(jsonEncode(payload));
    if (bytes.length > maxBytes) {
      throw const FormatException('Request too large');
    }
    final request = http.Request(method, uri)..followRedirects = false;
    if (proof != null) {
      final headers = await proof(method, uri, bytes);
      if (headers.isEmpty) throw StateError('Missing installation proof');
      request.headers.addAll(headers);
    }
    request.headers.addAll({
      'Accept': 'application/json',
      if (path.startsWith('/api/v1/sync/v2/')) 'X-Kallah-Regional-Names': '1',
      'Authorization': 'Bearer ${session.accessToken}',
      ...AppEnvironment.sessionHeaders(session),
    });
    if (payload != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = bytes;
    }
    const timeout = Duration(seconds: 8);
    final response = await _client.send(request).timeout(timeout);
    final received = <int>[];
    final elapsed = Stopwatch()..start();
    await for (final chunk in response.stream.timeout(timeout)) {
      if (received.length + chunk.length > maxBytes ||
          elapsed.elapsed >= timeout) {
        throw const FormatException('Response exceeded limits');
      }
      received.addAll(chunk);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw BackendHttpError(response.statusCode);
    }
    final envelope = jsonDecode(utf8.decode(received));
    if (envelope is! Map ||
        envelope['success'] != true ||
        envelope['data'] is! Map) {
      throw const FormatException('Invalid backend response');
    }
    return Map<String, Object?>.from(envelope['data'] as Map);
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
class BackendHttpError implements Exception {
  const BackendHttpError(this.status);
  final int status;
}

enum ApiReadiness { unknown, ready, unavailable }

/// A successful authenticated System Sync is the heartbeat for the current
/// API. A socket or IP address alone cannot establish readiness.
class InfrastructureEngine {
  InfrastructureEngine(
    this.database,
    this.sessionProvider, {
    BackendTransport? transport,
  }) : _transport = transport ?? BackendTransport();
  final Future<ActivationSession> Function() sessionProvider;
  final BackendTransport _transport;
  int? serverContract;
  bool businessWrites = false;
  Set<String> serverDomains = const {};
  String? serverEpoch, serverInstallation;
  int? serverFilter;
  String? lastHold;
  bool deviceCommands = false;
  String? capabilityStatus;
  int? oldestPendingMs;
  int pendingCommands = 0;
  int unresolvedCommands = 0;
  final AppDatabase database;
  final _random = Random();
  ApiReadiness readiness = ApiReadiness.unknown;
  DateTime? lastHeartbeat, lastGeneralRecovery, lastPageSync;
  int pendingLegacyRows = 0;
  int unresolvedLegacyRows = 0;
  int get schema => DatabaseTables.version;
  int _failures = 0;

  void heartbeat(bool ok) {
    readiness = ok ? ApiReadiness.ready : ApiReadiness.unavailable;
    if (ok) lastHeartbeat = DateTime.now().toUtc();
  }

  Duration retryDelay() {
    final seconds = min(300, 5 * (1 << min(_failures, 6)));
    _failures = min(6, _failures + 1);
    return Duration(seconds: seconds + _random.nextInt(seconds ~/ 4 + 1));
  }

  // Publish exposes a small authenticated capability envelope. Version 1 is
  // an owner-only probe. A forbidden/unsupported response holds replication
  // without taking ordinary local operations or System Sync offline.
  Future<void> checkCompatibility({required bool negotiation}) async {
    businessWrites = false;
    deviceCommands = false;
    serverContract = null;
    serverDomains = const {};
    serverInstallation = null;
    serverEpoch = null;
    serverFilter = null;
    final session = await sessionProvider();
    if (session.tenantUid != database.tenantUid ||
        session.branchUid != database.branchUid ||
        session.deviceUid != database.deviceId?.toString() ||
        session.accessToken?.isNotEmpty != true ||
        !session.expiresAt.isAfter(DateTime.now())) {
      capabilityStatus = 'scope_denied';
      return;
    }
    try {
      final data = await _transport.exchange(
        session,
        'GET',
        negotiation
            ? '/api/v1/sync/v2/capabilities'
            : '/api/v1/sync/capabilities',
      );
      if (data['contract_version'] is! int) {
        throw const FormatException('Invalid capabilities');
      }
      serverContract = data['contract_version'] as int;
      capabilityStatus = 'unsupported_contract';
      if (data['schema_min'] is int &&
          data['schema_max'] is int &&
          ((data['schema_min'] as int) > schema ||
              (data['schema_max'] as int) < schema)) {
        capabilityStatus =
            'schema_mismatch:local=' +
            schema.toString() +
            ',server=' +
            data['schema_min'].toString() +
            '..' +
            data['schema_max'].toString();
      }
      // Even a future version must bind this reply to our scope and schema.
      if (!negotiation ||
          serverContract != 2 ||
          data['schema_min'] is! int ||
          data['schema_max'] is! int ||
          (data['schema_min'] as int) > schema ||
          (data['schema_max'] as int) < schema ||
          data['tenant_id'].toString() != session.tenantUid ||
          data['branch_id'].toString() != session.branchUid ||
          data['device_id'].toString() != session.deviceUid) {
        return;
      }
      if (data['installation_uid'] is! String ||
          (data['installation_uid'] as String).isEmpty ||
          data['epoch'] is! String ||
          (data['epoch'] as String).isEmpty ||
          data['filter_version'] is! int ||
          (data['filter_version'] as int) < 1 ||
          data['domains'] is! List ||
          (data['domains'] as List).any((d) => d is! String)) {
        throw const FormatException('Incomplete replica capabilities');
      }
      serverInstallation = data['installation_uid'] as String?;
      serverEpoch = data['epoch'] as String?;
      serverFilter = data['filter_version'] as int?;
      serverDomains =
          (data['domains'] as List?)?.whereType<String>().toSet() ?? {};
      businessWrites =
          data['business_writes'] == true && serverDomains.isNotEmpty;
      deviceCommands = data['device_commands'] == true;
      capabilityStatus = 'compatible';
    } on BackendHttpError catch (error) {
      capabilityStatus = 'http_${error.status}';
    } on TimeoutException {
      capabilityStatus = 'network_timeout';
    } on FormatException {
      capabilityStatus = 'invalid_capabilities';
    } catch (_) {
      capabilityStatus = 'network_or_capability_unavailable';
    }
  }

  void dispose() => _transport.close();

  void recovered() => _failures = 0;

  Future<void> refreshCounts() async {
    final db = await database.open();
    final stats = (await db.rawQuery(
      "SELECT coalesce(sum(CASE WHEN status='PENDING' AND device_uid=? "
      'THEN 1 ELSE 0 END),0) AS pending, '
      "min(CASE WHEN status='PENDING' AND device_uid=? THEN created_at END) AS oldest, "
      'count(*) AS unresolved FROM syn_queue '
      "WHERE branch_uid=? AND direction='PUSH' AND status!='SYNCED'",
      [
        database.deviceId?.toString(),
        database.deviceId?.toString(),
        database.branchUid,
      ],
    )).single;
    pendingLegacyRows = stats['pending'] as int;
    // Snapshot recovery waits for all unresolved branch work, including a
    // conflict or a record retained from an earlier installation identity.
    unresolvedLegacyRows = stats['unresolved'] as int;
    oldestPendingMs = stats['oldest'] as int?;
    pendingCommands =
        (await db.rawQuery(
              'SELECT count(*) AS pending FROM syn_replica_commands c JOIN org_branches b USING(branch_id) '
              "WHERE b.tenant_uid=? AND b.branch_uid=? AND c.state='PENDING' AND c.deleted_at_ms IS NULL",
              [database.tenantUid, database.branchUid],
            )).single['pending']
            as int;
    unresolvedCommands =
        (await db.rawQuery(
              "SELECT count(*) AS n FROM syn_replica_commands c JOIN org_branches b USING(branch_id) "
              "WHERE b.tenant_uid=? AND b.branch_uid=? AND c.state!='APPLIED' AND c.deleted_at_ms IS NULL",
              [database.tenantUid, database.branchUid],
            )).single['n']
            as int;
  }

}
