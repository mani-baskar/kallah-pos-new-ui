import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:cryptography/cryptography.dart' show Sha256, Hmac, SecretKey;

import '../core/config/app_environment.dart';
import 'secure_device_store.dart';

class ActivationException implements Exception {
  const ActivationException(
    this.message, {
    this.statusCode,
    this.requiresActivation = true,
  });

  final String message;
  final int? statusCode;
  final bool requiresActivation;

  @override
  String toString() => message;
}
// Server-verified branch metadata is only held in memory until SQLite stores it.
// Device credentials, access tokens and the encryption key remain in Secure Storage.
class HostedBranchDetails {
  const HostedBranchDetails({
    required this.tenantUid,
    required this.branchUid,
    this.tenantName,
    required this.branchCode,
    required this.name,
    required this.businessType,
  });

  final String tenantUid;
  final String branchUid;
  final String? tenantName;
  final String branchCode;
  final String name;
  final String businessType;
}

class ActivationService {
  ActivationService({
    SecureDeviceStore? secureStore,
    http.Client? client,
    Uri? baseUri,
  })  : _secureStore = secureStore ?? SecureDeviceStore(),
        _client = client ?? http.Client(),
        _baseUriOverride = baseUri;

  static const String _activationPath = '/api/v1/devices/activate';
  static const String _deviceStatusPath = '/api/v1/devices/status';
  static const String _refreshPath = '/api/v1/auth/refresh';
  static const String _secretAccessRequestPath =
      '/api/v1/devices/secret-access/request';
  static const String _secretAccessVerifyPath =
      '/api/v1/devices/secret-access/verify';
  static const String _secretRecoveryRequestPath =
      '/api/v1/devices/secret-access/recovery/request';
  static const String _secretRecoveryVerifyPath =
      '/api/v1/devices/secret-access/recovery/verify';
  static const Set<String> _roleCodes = {
    'owner', 'manager', 'senior_employee', 'employee',
  };

  final SecureDeviceStore _secureStore;
  final http.Client _client;
  final Uri? _baseUriOverride;
  Uri _route(ActivationSession session, String path, {Map<String, String>? query}) =>
      AppEnvironment.endpoint(
        _baseUriOverride ?? AppEnvironment.sessionBase(session),
        path,
        query: query,
      );
  Future<void> _sessionOperation = Future<void>.value();
  HostedBranchDetails? _verifiedBranchDetails;

  // A status response contains the credentials it started with. Serialize all
  // credential reads/rotation/persistence so it cannot overwrite a newer token.
  Future<T> _withSession<T>(Future<T> Function() operation) {
    final result = _sessionOperation.then((_) => operation());
    _sessionOperation = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  // Null means the session was restored offline; use the existing local row.
  HostedBranchDetails? get verifiedBranchDetails => _verifiedBranchDetails;

  Future<String> installationInstanceId() =>
      _secureStore.getOrCreateInstallationInstanceId();

  Future<ActivationSession?> restoreSession() async {
    final session = await _secureStore.readActivation();
    if (session == null) {
      AppEnvironment.showSession(null);
      return null;
    }
    final bound = AppEnvironment.pinLegacySession(session);
    AppEnvironment.sessionBase(bound);
    AppEnvironment.showSession(bound);
    return bound;
  }

  Future<ActivationSession> activate({
    required String username,
    required String password,
    required String licenseKey,
    required String deviceKey,
  }) async {
    if (username.trim().isEmpty ||
        password.isEmpty ||
        licenseKey.trim().isEmpty ||
        deviceKey.trim().isEmpty) {
      throw const ActivationException('நான்கு தகவல்களையும் நிரப்பவும்.');
    }

    final canonicalLicense = AppEnvironment.normalizeLicense(licenseKey);
    if (canonicalLicense == null) {
      final pinned = AppEnvironment.pinnedEnvironment;
      throw ActivationException(pinned == null
          ? 'Enter a valid license key.'
          : 'Enter a license key for the ${pinned.shortLabel} build.');
    }
    final installationInstanceId =
        await _secureStore.getOrCreateInstallationInstanceId();
    final activationRequestId = SecureDeviceStore.generateUuidV4();
    ActivationSession? existingSession;
    try {
      final saved = await _secureStore.readActivation();
      existingSession = saved == null ? null : AppEnvironment.pinLegacySession(saved);
    } catch (_) {
      // Ignore unreadable legacy record during fresh activation.
    }
    final marked = AppEnvironment.licenseEnvironment(canonicalLicense);
    final existingEnvironment = KallahDbEnv.tryParse(existingSession?.environment);
    if (existingSession != null && marked != null && marked != existingEnvironment) {
      throw const ActivationException(
        'Reset the local device setup before activating in a different environment.',
      );
    }
    final expectedEnvironment =
        AppEnvironment.pinnedEnvironment ?? marked ?? existingEnvironment;
    final savedBase = existingSession == null
        ? null
        : AppEnvironment.sessionBase(existingSession);
    if (marked != null && savedBase != null &&
        savedBase != AppEnvironment.approvedBase(marked)) {
      throw const ActivationException(
        'Reset the local device setup before switching activation endpoints.',
      );
    }
    final base = _baseUriOverride ?? savedBase ??
        AppEnvironment.activationBase(expectedEnvironment);
    final registeredDeviceId = int.tryParse(existingSession?.deviceUid ?? '');

    final response = await AppEnvironment.send(
          _client,
          'POST',
          AppEnvironment.endpoint(base, _activationPath),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            if (expectedEnvironment != null)
              'X-Kallah-Env': expectedEnvironment.headerValue
            else if (existingSession != null)
              ...AppEnvironment.sessionHeaders(existingSession),
          },
          body: jsonEncode({
            'email': username.trim(),
            'password': password,
            'activation_key': canonicalLicense,
            'installation_key': deviceKey.trim().toUpperCase(),
            'platform': Platform.operatingSystem,
            'installation_instance_id': installationInstanceId,
            'activation_request_id': activationRequestId,
            'registered_device_id': ?registeredDeviceId,
          }),
        )
        .timeout(const Duration(seconds: 25));

    Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const FormatException('JSON object expected');
      }
      root = Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw ActivationException(
        'Activation server சரியான JSON response தரவில்லை (HTTP ${response.statusCode}).',
      );
    }

    final nested = root['data'] ?? root['activation'] ?? root['result'];
    final data = nested is Map ? Map<String, dynamic>.from(nested) : root;

    final statusText =
        (data['status'] ?? root['status'] ?? '').toString().toLowerCase();
    final successFlag = data['success'] ?? root['success'];
    final rejectedStatus = const {
      'failed',
      'failure',
      'error',
      'denied',
      'rejected',
      'inactive',
    }.contains(statusText);

    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        successFlag == false ||
        rejectedStatus) {
      throw ActivationException(
        _serverMessage(root, data),
        statusCode: response.statusCode,
      );
    }

    final reportedValue = data['environment'];
    final reportedEnvironment = reportedValue is String
        ? KallahDbEnv.tryParse(reportedValue)
        : null;
    final previouslyBound = existingSession != null && expectedEnvironment != null;
    final verifiedBase = previouslyBound
        ? savedBase
        : expectedEnvironment == null
            ? null
            : AppEnvironment.approvedBase(expectedEnvironment);
    final previousProductionRoot = existingSession != null &&
        AppEnvironment.usesPreviousProductionRoot(existingSession);
    if ((expectedEnvironment != null && !previousProductionRoot) ||
        data.containsKey('environment') ||
        data.containsKey('api_base_url')) {
      if (expectedEnvironment == null || reportedEnvironment != expectedEnvironment ||
          data['api_base_url'] != verifiedBase.toString()) {
        throw const ActivationException('Hosting activation environment could not be verified.');
      }
    }

    final tenantUid = _readId(data, const ['tenant_uid', 'tenant_id']);
    final branchUid = _readId(data, const ['branch_uid', 'branch_id']);
    final deviceUid = _readId(data, const ['device_id']);
    final currentUser = _currentUser(data);
    final userId = _readPositiveInt(currentUser['user_id']);
    final roleCode = _readString(currentUser, const ['role_code'])?.toLowerCase();
    if (userId == null || roleCode == null || !_roleCodes.contains(roleCode)) {
      throw const ActivationException(
        'Hosting current user ID / role தகவல் வழங்கவில்லை. Activation நிறுத்தப்பட்டது.',
      );
    }

    final sameInstallation = existingSession != null &&
        (existingSession.tenantUid == null ||
            existingSession.tenantUid == tenantUid) &&
        (existingSession.branchUid == null ||
            existingSession.branchUid == branchUid) &&
        (existingSession.deviceUid == null ||
            existingSession.deviceUid == deviceUid);
    if (existingSession != null && !sameInstallation) {
      throw const ActivationException(
        'இந்த credentials வேறொரு tenant / branch / device-க்கு சொந்தமானது. '
        'பழைய local data பாதுகாப்பிற்காக login நிறுத்தப்பட்டது.',
      );
    }

    final database = data['database'];
    final nestedDatabaseKey = database is Map
        ? (database['sqlite_key_hex'] ??
            database['database_key'] ??
            database['key'] ??
            database['sqlite_key'])
        : null;
    final rawDatabaseKey = _readString(data, const [
          'sqlite_key_hex',
          'database_key',
          'sqlite_key',
          'db_key',
        ]) ??
        (nestedDatabaseKey is String ? nestedDatabaseKey : null);

    final String databaseKey;
    if (rawDatabaseKey != null) {
      databaseKey = _normalizeDatabaseKey(rawDatabaseKey);
    } else if (sameInstallation) {
      // Same enrolled device re-authenticating after the 10-minute key window:
      // reuse the existing per-device SQLCipher key stored in secure storage.
      databaseKey = existingSession.databaseKey;
    } else {
      throw const ActivationException(
        'Activation response-ல் per-device database_key இல்லை. '
        'Database பாதுகாப்புக்காக activation நிறுத்தப்பட்டது.',
      );
    }
    final expiresAt = _readExpiry(
      data['expires_at'] ??
          data['license_expires_at'] ??
          data['valid_until'] ??
          root['expires_at'],
    );

    if (expiresAt == null) {
      throw const ActivationException(
        'Activation response-ல் சரியான expires_at இல்லை.',
      );
    }

    return ActivationSession(
      username: username.trim(),
      licenseKey: canonicalLicense,
      deviceKey: deviceKey.trim(),
      databaseKey: databaseKey,
      expiresAt: expiresAt,
      accessToken: _readString(data, const [
        'access_token',
        'token',
        'bearer_token',
      ]),
      refreshToken: _readString(data, const ['refresh_token']),
      tenantUid: tenantUid,
      branchUid: branchUid,
      deviceUid: deviceUid,
      userId: userId,
      roleCode: roleCode,
      accessTokenExpiresAt: _readTokenExpiry(data['expires_in']),
      offlineLease: _readString(data, const ['offline_lease']),
      offlineLeaseExpiresAt: _readExpiry(data['offline_lease_expires_at']),
      environment: reportedEnvironment?.headerValue ??
          (previousProductionRoot ? existingEnvironment?.headerValue : null),
      apiBaseUrl: reportedEnvironment == null
          ? (savedBase ?? AppEnvironment.legacyBaseUri).toString()
          : verifiedBase.toString(),
      legacyEnvironment: reportedEnvironment == null
          ? existingSession?.legacyEnvironment ?? existingSession?.environment
          : null,
    );
  }


  Future<void> persistSession(ActivationSession session) => _withSession(() async {
    final bound = AppEnvironment.pinLegacySession(session);
    AppEnvironment.sessionBase(bound);
    await _secureStore.saveActivation(bound);
    AppEnvironment.showSession(bound);
  });

  // Keep sync requests on the current verified/rotated bearer token.
  // The worker never stores activation secrets in SQLite.
  Future<ActivationSession> sessionForSync() =>
      _withSession(() => _sessionWithFreshAccessToken());

  // A long-running replica batch may receive a late 401 for a token that another
  // request already rotated. Reuse the current credentials before rotating once.
  Future<ActivationSession> refreshSessionAfterRejection(
    ActivationSession rejected,
  ) => _withSession(() async {
    final current = await _sessionWithFreshAccessToken();
    if (!AppEnvironment.sameRoute(current, rejected) ||
        current.tenantUid != rejected.tenantUid ||
        current.branchUid != rejected.branchUid ||
        current.deviceUid != rejected.deviceUid ||
        current.userId != rejected.userId ||
        current.databaseKey != rejected.databaseKey) {
      throw const ActivationException(
        'Authenticated session identity changed.',
      );
    }
    if (current.accessToken != rejected.accessToken ||
        current.refreshToken != rejected.refreshToken) {
      return current;
    }
    return _refreshAccessToken(current);
  });

  // App startup / resume / periodic check: Hosting remains the authority for
  // device, tenant, branch, license and current session status.
  Future<ActivationSession> validateDeviceSession(
    ActivationSession session, {
    bool preferStoredSession = true,
  }) => _withSession(
    () => _validateDeviceSession(
      session,
      preferStoredSession: preferStoredSession,
    ),
  );

  Future<ActivationSession> _validateDeviceSession(
    ActivationSession session, {
    required bool preferStoredSession,
  }) async {
    // Do not reuse a previous online response after an offline/failed check.
    _verifiedBranchDetails = null;
    ActivationSession latest = session;
    if (preferStoredSession) {
      try {
        final stored = await _secureStore.readActivation();
        if (stored != null &&
            AppEnvironment.sameRoute(stored, session) &&
            stored.databaseKey == session.databaseKey) {
          latest = stored;
        }
      } catch (_) {
        // Fall back to caller-provided session if secure storage read fails.
      }
    }
    try {
      var current = await _sessionWithFreshAccessToken(
        startingSession: latest,
      );
      latest = current;
      http.Response response;
      Map<String, dynamic> data;
      try {
        response = await _getDeviceStatus(current);
        data = _responseData(response, 'Device status');
      } on ActivationException catch (error) {
        if (error.statusCode != 401) rethrow;
        current = await _refreshAccessToken(current);
        latest = current;
        response = await _getDeviceStatus(current);
        data = _responseData(response, 'Device status');
      }
      _requireBoundEnvironment(current, data);

      final currentUser = _currentUser(data);
      final rawUserId = currentUser['user_id'];
      final serverUserId = _readPositiveInt(rawUserId);
      if (rawUserId != null && serverUserId == null) {
        throw const ActivationException('Hosting current user ID தவறாக உள்ளது.');
      }
      if (current.userId != null &&
          serverUserId != null &&
          current.userId != serverUserId) {
        throw const ActivationException('Authenticated user identity mismatch.');
      }
      final userId = serverUserId ?? current.userId;
      final rawRoleCode = currentUser['role_code'];
      final serverRoleCode = rawRoleCode is String
          ? rawRoleCode.trim().toLowerCase()
          : null;
      if (rawRoleCode != null &&
          (serverRoleCode == null || !_roleCodes.contains(serverRoleCode))) {
        throw const ActivationException('Hosting current user role தவறாக உள்ளது.');
      }
      final roleCode = serverRoleCode ?? current.roleCode;
      if (roleCode != null && !_roleCodes.contains(roleCode)) {
        throw const ActivationException('Stored current user role தவறாக உள்ளது.');
      }

      final serverDeviceId = _readId(data, const ['device_id']);
      if (serverDeviceId == null ||
          (current.deviceUid != null && serverDeviceId != current.deviceUid)) {
        throw const ActivationException(
          'Hosting Device ID இந்த device-ன் ID-யுடன் பொருந்தவில்லை.',
        );
      }
      if (data['activated'] != true) {
        throw const ActivationException(
          'இந்த device hosting-ல் active இல்லை. Administrator-ஐ தொடர்புகொள்ளவும்.',
        );
      }

      final tenantId = _readId(data, const ['tenant_id', 'tenant_uid']);
      final branchId = _readId(data, const ['branch_id', 'branch_uid']);
      if (current.tenantUid != null &&
          tenantId != null &&
          current.tenantUid != tenantId) {
        throw const ActivationException('Tenant identity mismatch.');
      }
      if (current.branchUid != null &&
          branchId != null &&
          current.branchUid != branchId) {
        throw const ActivationException('Branch identity mismatch.');
      }

      final licenseExpiry = _readExpiry(data['license_expires_at']);
      final lease = _readString(data, const ['offline_lease']);
      final leaseExpiry = _readExpiry(data['offline_lease_expires_at']);
      if (licenseExpiry == null ||
          !licenseExpiry.isAfter(DateTime.now().toUtc())) {
        throw const ActivationException('License expired.');
      }
      if (lease == null ||
          leaseExpiry == null ||
          !leaseExpiry.isAfter(DateTime.now().toUtc())) {
        throw const ActivationException(
          'Hosting valid offline lease வழங்கவில்லை.',
        );
      }

      // Existing org_tenants columns returned by the authenticated API.
      // Reject incomplete data rather than inventing a local branch code/type.
      final branchCode = _readString(data, const ['branch_code']);
      final branchName = _readString(data, const ['branch_name']);
      final businessType = _readString(data, const ['business_type']);
      final tenantPayload = data['tenant'];
      final tenantName = _readString(data, const [
            'tenant_name',
            'business_name',
          ]) ??
          (tenantPayload is Map
              ? _readString(
                  Map<String, dynamic>.from(tenantPayload),
                  const ['tenant_name', 'name', 'business_name'],
                )
              : null);
      if (tenantId == null ||
          branchId == null ||
          branchCode == null ||
          branchName == null ||
          businessType == null) {
        throw const ActivationException(
          'Hosting branch details முழுமையாக வரவில்லை. '
          'API Publish update/deployment சரிபார்க்கவும்.',
        );
      }
      _verifiedBranchDetails = HostedBranchDetails(
        tenantUid: tenantId,
        branchUid: branchId,
        tenantName: tenantName,
        branchCode: branchCode,
        name: branchName,
        businessType: businessType,
      );

      final verified = current.copyWith(
        expiresAt: licenseExpiry,
        tenantUid: tenantId,
        branchUid: branchId,
        deviceUid: serverDeviceId,
        userId: userId,
        roleCode: roleCode,
        offlineLease: lease,
        offlineLeaseExpiresAt: leaseExpiry,
      );
      await _secureStore.saveActivation(verified);
      AppEnvironment.showSession(verified);
      return verified;
    } on SocketException {
      return _useCachedOfflineLease(latest);
    } on TimeoutException {
      return _useCachedOfflineLease(latest);
    } on HandshakeException {
      return _useCachedOfflineLease(latest);
    } on TlsException {
      return _useCachedOfflineLease(latest);
    } on HttpException {
      return _useCachedOfflineLease(latest);
    } on http.ClientException {
      return _useCachedOfflineLease(latest);
    } on ActivationException catch (error) {
      final code = error.statusCode;
      if (!error.requiresActivation ||
          (code != null && (code >= 500 || code == 408 || code == 429))) {
        return _useCachedOfflineLease(latest);
      }
      rethrow;
    }
  }

  Future<http.Response> _getDeviceStatus(
    ActivationSession session,
  ) {
    final token = session.accessToken;
    if (token == null || token.isEmpty) {
      throw const ActivationException('Access token இல்லை.');
    }
    return AppEnvironment.send(
      _client,
      'GET',
      _route(session, _deviceStatusPath),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
        ...AppEnvironment.sessionHeaders(session),
      },
    ).timeout(const Duration(seconds: 15));
  }

  void _requireBoundEnvironment(ActivationSession session, Map<String, dynamic> data) {
    if (AppEnvironment.usesPreviousProductionRoot(session) &&
        !data.containsKey('environment') && !data.containsKey('api_base_url')) {
      return;
    }
    if (session.environment != null &&
        (data['environment'] != session.environment ||
         data['api_base_url'] != session.apiBaseUrl)) {
      throw const ActivationException('Hosting device environment did not match its activation.');
    }
  }

  ActivationSession _useCachedOfflineLease(ActivationSession session) {
    final now = DateTime.now().toUtc();
    final lease = session.offlineLease;
    final expiry = session.offlineLeaseExpiresAt;
    if (lease != null &&
        lease.startsWith('v1.') &&
        lease.split('.').length == 3 &&
        expiry != null &&
        expiry.isAfter(now) &&
        session.expiresAt.isAfter(now)) {
      return session;
    }
    throw const ActivationException(
      'Internet இல்லை அல்லது offline lease காலாவதியாகிவிட்டது. '
      'Internet இணைத்து device status சரிபார்க்கவும்.',
    );
  }

  Future<ActivationSession> _refreshAccessToken(
    ActivationSession session,
  ) async {
    final deviceId = int.tryParse(session.deviceUid ?? '') ??
        _deviceIdFromJwt(session.accessToken);
    final refreshToken = session.refreshToken;
    if (deviceId == null || deviceId <= 0 || refreshToken == null) {
      throw const ActivationException(
        'Session காலாவதியாகிவிட்டது. மீண்டும் activate செய்யவும்.',
      );
    }

    final requestId =
        session.pendingRefreshRequestId ?? SecureDeviceStore.generateUuidV4();
    final installation = await _secureStore.getOrCreateInstallationInstanceId();
    if (session.pendingRefreshRequestId == null) {
      // Persist before sending: a timeout/process exit after server commit must
      // retry the same rotation, including across an app restart.
      session = session.copyWith(pendingRefreshRequestId: requestId);
      await _secureStore.saveActivation(session);
    }
    final proofBytes = utf8.encode(
      jsonEncode([
        'kallah-device-refresh-v2',
        deviceId.toString(),
        installation,
        requestId,
        refreshToken,
      ]),
    );
    Future<String> keyProof(String key) async {
      final digest = await Sha256().hash(utf8.encode(key.trim().toUpperCase()));
      final mac = await Hmac.sha256().calculateMac(
        proofBytes,
        secretKey: SecretKey(digest.bytes),
      );
      return mac.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }

    final response = await AppEnvironment.send(
      _client,
      'POST',
      _route(session, _refreshPath),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        ...AppEnvironment.sessionHeaders(session),
      },
      body: jsonEncode({
        'refresh_token': refreshToken,
        'device_id': deviceId,
        'installation_instance_id': installation,
        'refresh_request_id': requestId,
        'installation_proof': await keyProof(session.deviceKey),
        'license_proof': await keyProof(session.licenseKey),
      }),
    ).timeout(const Duration(seconds: 15));
    final data = _responseData(response, 'Session refresh');
    final responseDeviceId = _readId(data, const ['device_id']);
    final accessToken = _readString(data, const [
      'access_token',
      'token',
      'bearer_token',
    ]);
    final rotatedRefreshToken = _readString(data, const ['refresh_token']);
    final expiresIn = data['expires_in'];
    final renewedLicenseExpiry = _readExpiry(data['license_expires_at']);
    if (responseDeviceId != deviceId.toString() ||
        accessToken == null ||
        rotatedRefreshToken == null ||
        (data['refresh_protocol'] == 2 &&
            data['refresh_request_id'] != requestId) ||
        expiresIn is! num ||
        expiresIn <= 0) {
      throw const ActivationException(
        'Hosting API சரியான device session வழங்கவில்லை.',
      );
    }

    final updated = session.copyWith(
      deviceUid: responseDeviceId,
      accessToken: accessToken,
      refreshToken: rotatedRefreshToken,
      expiresAt: renewedLicenseExpiry,
      clearPendingRefreshRequestId: true,
      accessTokenExpiresAt: _readTokenExpiry(expiresIn),
    );
    await _secureStore.saveActivation(updated);
    return updated;
  }

  int? _deviceIdFromJwt(String? token) {
    if (token == null || token.isEmpty) return null;
    final parts = token.split('.');
    if (parts.length < 2) return null;
    try {
      final decoded = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final payload = jsonDecode(decoded);
      if (payload is! Map) return null;
      final raw = payload['device_id'] ?? payload['did'];
      if (raw is int) return raw;
      if (raw is String) return int.tryParse(raw.trim());
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<({ActivationSession session, String? instanceId})>
  _secretAccessIdentity(bool recovery) async {
    if (!recovery) {
      return (session: await sessionForSync(), instanceId: null);
    }
    // A historical signed token identifies this installation only. The recovery
    // API still requires fresh Admin approval and OTP; it issues no login token.
    final saved = await _secureStore.readActivation();
    final instanceId = await _secureStore.readInstallationInstanceId();
    if (saved == null ||
        saved.accessToken == null ||
        saved.accessToken!.trim().isEmpty ||
        instanceId == null) {
      throw const ActivationException(
        'Saved POS identity இல்லை. Admin recovery-க்கு original device identity தேவை.',
      );
    }
    return (session: AppEnvironment.pinLegacySession(saved), instanceId: instanceId);
  }

  Future<SecretAccessChallenge> requestSecretAccess({
    bool recovery = false,
  }) async {
    final identity = await _secretAccessIdentity(recovery);
    final response = await AppEnvironment.send(
          _client,
          'POST',
          _route(
            identity.session,
            recovery ? _secretRecoveryRequestPath : _secretAccessRequestPath,
          ),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${identity.session.accessToken}',
            ...AppEnvironment.sessionHeaders(identity.session),
          },
          body: jsonEncode({
            'purpose': 'secret_page',
            'installation_instance_id': ?identity.instanceId,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _responseData(response, 'Secret access request');
    final requestId = _readString(data, const ['request_id']);
    final status = (data['status'] ?? '').toString().toLowerCase();
    final expiresAt = _readExpiry(data['expires_at']);

    if (requestId == null ||
        status != 'pending' ||
        expiresAt == null ||
        !expiresAt.isAfter(DateTime.now().toUtc())) {
      throw const ActivationException(
        'Hosting API சரியான pending OTP request-ஐ உருவாக்கவில்லை.',
      );
    }
    return SecretAccessChallenge(requestId: requestId, expiresAt: expiresAt);
  }

  Future<void> verifySecretAccess({
    required String requestId,
    required String code,
    bool recovery = false,
  }) async {
    if (requestId.trim().isEmpty || !RegExp(r'^[0-9]{4}$').hasMatch(code)) {
      throw const ActivationException('4 இலக்க OTP-ஐ சரியாக உள்ளிடவும்.');
    }

    final identity = await _secretAccessIdentity(recovery);
    final response = await AppEnvironment.send(
          _client,
          'POST',
          _route(
            identity.session,
            recovery ? _secretRecoveryVerifyPath : _secretAccessVerifyPath,
          ),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${identity.session.accessToken}',
            ...AppEnvironment.sessionHeaders(identity.session),
          },
          body: jsonEncode({
            'request_id': requestId,
            'code': code,
            'installation_instance_id': ?identity.instanceId,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _responseData(response, 'Secret access verification');
    if (data['verified'] != true) {
      throw const ActivationException(
        'OTP சரிபார்க்கப்படவில்லை. Secret Page திறக்கப்படாது.',
      );
    }
  }

  /// Authenticated JSON API helper for live POS Administration operations
  /// (Owner Device Management, Role/Function Permissions, Branch Settings).
  /// Reuses the verified bearer token and auto-refreshes once on HTTP 401.
  Future<Map<String, dynamic>> authenticatedJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String operation = 'Hosting API request',
  }) => _withSession(
    () => _authenticatedJson(
      method,
      path,
      query: query,
      body: body,
      operation: operation,
    ),
  );

  Future<Map<String, dynamic>> _authenticatedJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    required String operation,
  }) async {
    var session = await _sessionWithFreshAccessToken();

    Future<http.Response> send(ActivationSession current) {
      final uri = _route(current, path, query: query);
      final headers = <String, String>{
        'Accept': 'application/json',
        'Authorization': 'Bearer ${current.accessToken}',
        ...AppEnvironment.sessionHeaders(current),
        if (body != null) 'Content-Type': 'application/json',
      };
      final encoded = body == null ? null : jsonEncode(body);
      final verb = method.toUpperCase();
      if (!const {'GET', 'POST', 'PUT'}.contains(verb)) {
        throw ArgumentError('Unsupported HTTP method: $method');
      }
      return AppEnvironment.send(_client, verb, uri, headers: headers, body: encoded)
          .timeout(const Duration(seconds: 20));
    }

    var response = await send(session);
    if (response.statusCode == 401) {
      session = await _refreshAccessToken(session);
      response = await send(session);
    }
    return _responseData(response, operation);
  }

  Future<ActivationSession> _sessionWithFreshAccessToken({
    ActivationSession? startingSession,
  }) async {
    var session = startingSession ?? await _secureStore.readActivation();
    if (session == null) {
      throw const ActivationException(
        'இந்த POS device activate செய்யப்படவில்லை அல்லது license காலாவதியாகிவிட்டது.',
      );
    }

    session = AppEnvironment.pinLegacySession(session);
    AppEnvironment.sessionBase(session);

    // Older saved sessions did not persist device_id. Recover it from the
    // authenticated status endpoint, refreshing first if the access token expired.
    if (session.deviceUid == null) {
      final token = session.accessToken;
      if (token == null) {
        throw const ActivationException(
          'Device identity இல்லை. POS device-ஐ மீண்டும் activate செய்யவும்.',
        );
      }
      Map<String, dynamic> statusData;
      try {
        final statusResponse = await _getDeviceStatus(session);
        statusData = _responseData(statusResponse, 'Device session');
      } on ActivationException catch (error) {
        if (error.statusCode != 401) rethrow;
        session = await _refreshAccessToken(session);
        final statusResponse = await _getDeviceStatus(session);
        statusData = _responseData(statusResponse, 'Device session');
      }
      final deviceId = _readId(statusData, const ['device_id']);
      _requireBoundEnvironment(session, statusData);
      if (deviceId == null) {
        throw const ActivationException(
          'Hosting API device ID வழங்கவில்லை. மீண்டும் activate செய்யவும்.',
        );
      }
      session = session.copyWith(deviceUid: deviceId);
      await _secureStore.saveActivation(session);
    }

    final accessExpiry = session.accessTokenExpiresAt;
    if (session.accessToken != null &&
        accessExpiry != null &&
        accessExpiry.isAfter(
          DateTime.now().toUtc().add(const Duration(seconds: 30)),
        )) {
      return session;
    }

    return _refreshAccessToken(session);
  }

  Map<String, dynamic> _responseData(http.Response response, String operation) {
    Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException();
      root = Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw ActivationException(
        '$operation: Hosting API சரியான JSON response தரவில்லை '
        '(HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
        requiresActivation:
            response.statusCode == 401 || response.statusCode == 403,
      );
    }

    final nested = root['data'] ?? root['result'] ?? root['activation'];
    final data = nested is Map ? Map<String, dynamic>.from(nested) : root;
    final statusText = (data['status'] ?? root['status'] ?? '')
        .toString()
        .toLowerCase();
    final successFlag = data['success'] ?? root['success'];
    final rejectedStatus = const {
      'failed',
      'failure',
      'error',
      'denied',
      'rejected',
      'inactive',
      'expired',
    }.contains(statusText);

    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        successFlag == false ||
        rejectedStatus) {
      throw ActivationException(
        _serverMessage(root, data),
        statusCode: response.statusCode,
        requiresActivation:
            response.statusCode == 401 || response.statusCode == 403,
      );
    }
    return data;
  }

  DateTime? _readTokenExpiry(Object? value) {
    if (value is! num || value <= 0) return null;
    return DateTime.now().toUtc().add(Duration(seconds: value.toInt()));
  }

  String _serverMessage(
    Map<String, dynamic> root,
    Map<String, dynamic> data,
  ) {
    final nestedError = data['error'] ?? root['error'];
    final nestedMessage = nestedError is Map
        ? _readString(
            Map<String, dynamic>.from(nestedError),
            const ['message', 'detail', 'code'],
          )
        : null;
    final message = nestedMessage ??
        _readString(data, const [
          'message',
          'detail',
          'error_description',
          'error',
        ]) ??
        _readString(root, const [
          'message',
          'detail',
          'error_description',
          'error',
        ]);
    return message ??
        'Activation தோல்வியடைந்தது. Keys மற்றும் license status சரிபார்க்கவும்.';
  }

  Map<String, dynamic> _currentUser(Map<String, dynamic> data) {
    final nested = data['current_user'];
    final current = nested is Map
        ? Map<String, dynamic>.from(nested)
        : <String, dynamic>{};
    return {
      'user_id': data['user_id'] ?? current['user_id'],
      'role_code': data['role_code'] ?? current['role_code'],
    };
  }

  int? _readPositiveInt(Object? value) {
    final parsed = value is int
        ? value
        : value is num
            ? (value == value.toInt() ? value.toInt() : null)
            : int.tryParse(value?.toString().trim() ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  String? _readId(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      if (value is num) return value.toString();
    }
    return null;
  }

  String? _readString(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  DateTime? _readExpiry(Object? value) {
    if (value is num) {
      final numeric = value.toInt();
      final milliseconds =
          numeric > 1000000000000 ? numeric : numeric * 1000;
      return DateTime.fromMillisecondsSinceEpoch(
        milliseconds,
        isUtc: true,
      );
    }
    if (value is String) return DateTime.tryParse(value)?.toUtc();
    return null;
  }

  String _normalizeDatabaseKey(String value) {
    final trimmed = value.trim();
    List<int> bytes;

    if (trimmed.length == 64 &&
        RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(trimmed)) {
      bytes = List<int>.generate(
        32,
        (index) => int.parse(
          trimmed.substring(index * 2, index * 2 + 2),
          radix: 16,
        ),
      );
    } else {
      try {
        bytes = base64Url.decode(base64Url.normalize(trimmed));
      } on FormatException {
        try {
          bytes = base64.decode(base64.normalize(trimmed));
        } on FormatException {
          throw const ActivationException(
            'Server database_key format தவறாக உள்ளது.',
          );
        }
      }
    }

    if (bytes.length != 32) {
      throw const ActivationException(
        'Server database_key 32-byte key ஆக இருக்க வேண்டும்.',
      );
    }
    return base64UrlEncode(bytes);
  }

  void dispose() => _client.close();
}

class SecretAccessChallenge {
  const SecretAccessChallenge({
    required this.requestId,
    required this.expiresAt,
  });

  final String requestId;
  final DateTime expiresAt;
}
