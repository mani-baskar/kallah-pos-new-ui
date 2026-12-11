import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/config/release_channel.dart';

// Android Keystore / Windows protected storage-ல் activation metadata மற்றும்
// per-device SQLCipher key மட்டும் சேமிக்கப்படும். Password சேமிக்கப்படாது.
class ActivationSession {
  const ActivationSession({
    required this.username,
    required this.licenseKey,
    required this.deviceKey,
    required this.databaseKey,
    required this.expiresAt,
    this.accessToken,
    this.refreshToken,
    this.pendingRefreshRequestId,
    this.tenantUid,
    this.branchUid,
    this.deviceUid,
    this.accessTokenExpiresAt,
    this.offlineLease,
    this.offlineLeaseExpiresAt,
    this.userId,
    this.roleCode,
    this.environment,
    this.apiBaseUrl,
    this.legacyEnvironment,
  });

  final String username;
  final String licenseKey;
  final String deviceKey;
  final String databaseKey; // Base64url encoding of a 32-byte key.
  final DateTime expiresAt;
  final String? accessToken;
  final String? refreshToken;
  final String? pendingRefreshRequestId;
  final String? tenantUid;
  final String? branchUid;
  final String? deviceUid;
  final DateTime? accessTokenExpiresAt;
  final String? offlineLease;
  final DateTime? offlineLeaseExpiresAt;
  final int? userId;
  final String? roleCode;
  final String? environment;
  final String? apiBaseUrl;
  final String? legacyEnvironment;

  ActivationSession copyWith({
    String? accessToken,
    String? refreshToken,
    String? pendingRefreshRequestId,
    bool clearPendingRefreshRequestId = false,
    String? tenantUid,
    String? branchUid,
    String? deviceUid,
    DateTime? accessTokenExpiresAt,
    String? offlineLease,
    DateTime? offlineLeaseExpiresAt,
    int? userId,
    String? roleCode,
    String? apiBaseUrl,
    String? legacyEnvironment,
    DateTime? expiresAt,
  }) => ActivationSession(
    username: username,
    licenseKey: licenseKey,
    deviceKey: deviceKey,
    databaseKey: databaseKey,
    expiresAt: expiresAt ?? this.expiresAt,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    pendingRefreshRequestId: clearPendingRefreshRequestId
        ? null
        : pendingRefreshRequestId ?? this.pendingRefreshRequestId,
    tenantUid: tenantUid ?? this.tenantUid,
    branchUid: branchUid ?? this.branchUid,
    deviceUid: deviceUid ?? this.deviceUid,
    accessTokenExpiresAt: accessTokenExpiresAt ?? this.accessTokenExpiresAt,
    offlineLease: offlineLease ?? this.offlineLease,
    offlineLeaseExpiresAt: offlineLeaseExpiresAt ?? this.offlineLeaseExpiresAt,
    userId: userId ?? this.userId,
    roleCode: roleCode ?? this.roleCode,
    environment: environment,
    apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
    legacyEnvironment: legacyEnvironment ?? this.legacyEnvironment,
  );

  Map<String, Object?> toJson() => {
    'username': username,
    'license_key': licenseKey,
    'device_key': deviceKey,
    'database_key': databaseKey,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'pending_refresh_request_id': pendingRefreshRequestId,
    'tenant_uid': tenantUid,
    'branch_uid': branchUid,
    'device_id': deviceUid,
    'access_token_expires_at': accessTokenExpiresAt?.toUtc().toIso8601String(),
    'offline_lease': offlineLease,
    'offline_lease_expires_at': offlineLeaseExpiresAt
        ?.toUtc()
        .toIso8601String(),
    'user_id': userId,
    'role_code': roleCode,
    'environment': environment,
    'api_base_url': apiBaseUrl,
    'legacy_environment': legacyEnvironment,
  };

  static ActivationSession? fromJson(Map<String, dynamic> json) {
    String? readString(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) return null;
      return value;
    }

    final username = readString('username');
    final licenseKey = readString('license_key');
    final deviceKey = readString('device_key');
    final databaseKey = readString('database_key');
    final expiryText = readString('expires_at');
    final expiresAt =
        expiryText == null ? null : DateTime.tryParse(expiryText)?.toUtc();
    final rawUserId = json['user_id'];
    final userId = rawUserId is int
        ? rawUserId
        : int.tryParse(rawUserId?.toString() ?? '');
    final roleCode = readString('role_code')?.trim().toLowerCase();
    final accessExpiryText = readString('access_token_expires_at');
    final accessTokenExpiresAt = accessExpiryText == null
        ? null
        : DateTime.tryParse(accessExpiryText)?.toUtc();

    if (username == null ||
        licenseKey == null ||
        deviceKey == null ||
        databaseKey == null ||
        expiresAt == null) {
      return null;
    }

    return ActivationSession(
      username: username,
      licenseKey: licenseKey,
      deviceKey: deviceKey,
      databaseKey: databaseKey,
      expiresAt: expiresAt,
      accessToken: readString('access_token'),
      refreshToken: readString('refresh_token'),
      pendingRefreshRequestId: readString('pending_refresh_request_id'),
      tenantUid: readString('tenant_uid'),
      branchUid: readString('branch_uid'),
      deviceUid: readString('device_id'),
      accessTokenExpiresAt: accessTokenExpiresAt,
      offlineLease: readString('offline_lease'),
      offlineLeaseExpiresAt: _readStoredDate(json, 'offline_lease_expires_at'),
      userId: userId != null && userId > 0 ? userId : null,
      roleCode: roleCode,
      environment: readString('environment'),
      apiBaseUrl: readString('api_base_url'),
      legacyEnvironment: readString('legacy_environment'),
    );
  }
  static DateTime? _readStoredDate(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }
}

class SecureDeviceStore {
  SecureDeviceStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              wOptions: WindowsOptions(),
            );

  // Windows secure storage may fall back to the user-wide Credential Manager.
  // Keep the original PRD names for an in-place upgrade of existing devices.
  static final _storageSuffix =
      Platform.isWindows && releaseChannel != 'prd' ? '.$releaseChannel' : '';
  static final _activationRecordKey = 'kallah.activation.record.v1$_storageSuffix';
  static final _installationInstanceKey =
      'kallah.installation.instance_id.v1$_storageSuffix';
  final FlutterSecureStorage _storage;

  Future<String?> readInstallationInstanceId() async {
    final value = await _storage.read(key: _installationInstanceKey);
    return value == null || value.trim().isEmpty ? null : value.trim();
  }

  Future<String> getOrCreateInstallationInstanceId() async {
    final existing = await readInstallationInstanceId();
    if (existing != null && existing.trim().isNotEmpty) {
      return existing.trim();
    }
    final generated = generateUuidV4();
    await _storage.write(key: _installationInstanceKey, value: generated);
    return generated;
  }

  static String generateUuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  Future<ActivationSession?> readActivation() async {
    final raw = await _storage.read(key: _activationRecordKey);
    if (raw == null || raw.isEmpty) return null;

    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Stored activation record is invalid');
    }
    return ActivationSession.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<void> saveActivation(ActivationSession session) async {
    await _storage.write(
      key: _activationRecordKey,
      value: jsonEncode(session.toJson()),
    );
  }

  /// Clears stored activation credentials & installation instance ID when
  /// intentionally resetting a device for a brand-new tenant/branch setup.
  Future<void> clearForFreshSetup() async {
    await _storage.delete(key: _activationRecordKey);
    await _storage.delete(key: _installationInstanceKey);
  }
}
