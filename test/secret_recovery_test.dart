import 'dart:async';
import 'dart:convert';

import 'package:app_kallah_pos/activation/activation_service.dart';
import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _SavedDeviceStore extends SecureDeviceStore {
  ActivationSession? saved;
  String? instanceId = '11111111-1111-4111-8111-111111111111';
  int writes = 0;

  @override
  Future<ActivationSession?> readActivation() async => saved;

  @override
  Future<String?> readInstallationInstanceId() async => instanceId;

  @override
  Future<void> saveActivation(ActivationSession session) async {
    writes++;
    saved = session;
  }
}

ActivationSession _expiredSession({String? token = 'synthetic-signed-token'}) =>
    ActivationSession(
      username: 'synthetic@example.invalid',
      licenseKey: 'synthetic-license',
      deviceKey: 'synthetic-device',
      databaseKey: 'original-local-key',
      expiresAt: DateTime.now().toUtc().subtract(const Duration(days: 1)),
      accessToken: token,
      refreshToken: 'synthetic-revoked-refresh',
      deviceUid: '501',
    );

void main() {
  test(
    'A renewed license is checked online using the existing registration',
    () async {
      final store = _SavedDeviceStore()
        ..saved = _liveSession().copyWith(
          expiresAt: DateTime.now().subtract(const Duration(days: 1)),
        );
      final paths = <String>[];
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path.endsWith('/auth/refresh')) {
            final body = jsonDecode(request.body) as Map;
            return http.Response(
              jsonEncode({
                'data': {
                  'device_id': 501,
                  'access_token': 'renewed',
                  'refresh_token': 'renewed-refresh',
                  'expires_in': 900,
                  'refresh_protocol': 2,
                  'refresh_request_id': body['refresh_request_id'],
                  'license_expires_at': DateTime.now()
                      .add(const Duration(days: 30))
                      .toUtc()
                      .toIso8601String(),
                },
              }),
              200,
            );
          }
          return _activeStatus();
        }),
      );
      addTearDown(service.dispose);
      final registered = await service.restoreSession();
      expect(registered, isNotNull);
      final verified = await service.validateDeviceSession(registered!);
      expect(verified.expiresAt.isAfter(DateTime.now()), isTrue);
      expect(verified.databaseKey, 'original-local-key');
      expect(paths, ['/api/v1/auth/refresh', '/api/v1/devices/status']);
    },
  );
  test(
    'Lost refresh reply reuses its secure request after app restart',
    () async {
      final store = _SavedDeviceStore()..saved = _liveSession();
      final requests = <Map<String, dynamic>>[];
      final first = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          throw TimeoutException('Synthetic response lost after server commit');
        }),
      );
      await expectLater(
        first.sessionForSync(),
        throwsA(isA<TimeoutException>()),
      );
      final pending = store.saved!.pendingRefreshRequestId;
      expect(pending, isNotNull);
      expect(store.saved!.refreshToken, 'synthetic-revoked-refresh');
      first.dispose();
      store.saved = ActivationSession.fromJson(
        Map<String, dynamic>.from(store.saved!.toJson()),
      );
      final restarted = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          expect(request.url.path.endsWith('/auth/refresh'), isTrue);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          requests.add(body);
          return http.Response(
            jsonEncode({
              'data': {
                'device_id': 501,
                'access_token': 'resumed-access',
                'refresh_token': 'resumed-refresh',
                'expires_in': 900,
                'refresh_protocol': 2,
                'refresh_request_id': body['refresh_request_id'],
              },
            }),
            200,
          );
        }),
      );
      addTearDown(restarted.dispose);
      final renewed = await restarted.sessionForSync();
      expect(requests, hasLength(2));
      expect(requests[1], requests[0]);
      expect(renewed.pendingRefreshRequestId, isNull);
      expect(store.saved!.refreshToken, 'resumed-refresh');
      expect(store.saved!.databaseKey, 'original-local-key');
      expect(store.saved!.deviceKey, _liveSession().deviceKey);
    },
  );

  test('Registered refresh proofs match the API Python contract vector', () async {
    final raw = Map<String, dynamic>.from(_liveSession().toJson());
    raw.addAll({
      'device_key': 'ABCD-EFGH-JKLM-NPQR',
      'license_key': 'K7MP-9XQR-4TBN-6WYZ',
      'refresh_token':
          '11111111-1111-4111-8111-111111111111.${List.filled(64, 's').join()}',
      'pending_refresh_request_id': '22222222-2222-4222-8222-222222222222',
    });
    final store = _SavedDeviceStore()..saved = ActivationSession.fromJson(raw);
    final service = ActivationService(
      secureStore: store,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(
          body['installation_proof'],
          '7ea1eba8ee7bed6398a9c84e245f11e7b4d39fa9e8ba2c17f905d102739445e2',
        );
        expect(
          body['license_proof'],
          '9ee65d3a34f9ac45d6e070fd2c2760e7ea3fc87892966ff987499616d2da5c2a',
        );
        expect(body.containsKey('device_key'), isFalse);
        expect(body.containsKey('license_key'), isFalse);
        return http.Response(
          jsonEncode({
            'data': {
              'device_id': 501,
              'access_token': 'new',
              'refresh_token': 'rotated',
              'expires_in': 900,
              'refresh_protocol': 2,
              'refresh_request_id': body['refresh_request_id'],
            },
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    expect((await service.sessionForSync()).pendingRefreshRequestId, isNull);
  });

  test(
    'Status validation and background sync retain the newest rotated token',
    () async {
      final store = _SavedDeviceStore()..saved = _liveSession();
      final entered = Completer<void>();
      final status = Completer<http.Response>();
      var rotations = 0;
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/refresh')) {
            rotations++;
            return http.Response(
              jsonEncode({
                'data': {
                  'device_id': 501,
                  'access_token': 'access-$rotations',
                  'refresh_token': 'refresh-$rotations',
                  'expires_in': 1,
                },
              }),
              200,
            );
          }
          entered.complete();
          return status.future;
        }),
      );
      addTearDown(service.dispose);
      final validation = service.validateDeviceSession(store.saved!);
      await entered.future;
      final background = service.sessionForSync();
      await Future<void>.delayed(Duration.zero);
      status.complete(_activeStatus());
      await validation;
      final synced = await background;
      expect(rotations, 2);
      expect(store.saved!.refreshToken, synced.refreshToken);
      expect(store.saved!.refreshToken, 'refresh-2');
      expect(store.saved!.databaseKey, 'original-local-key');
    },
  );

  test('Concurrent sync readers share one token rotation', () async {
    final store = _SavedDeviceStore()..saved = _liveSession();
    var rotations = 0;
    final service = ActivationService(
      secureStore: store,
      client: MockClient((_) async {
        rotations++;
        await Future<void>.delayed(Duration.zero);
        return http.Response(
          jsonEncode({
            'data': {
              'device_id': 501,
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
              'expires_in': 900,
            },
          }),
          200,
        );
      }),
    );
    addTearDown(service.dispose);
    final sessions = await Future.wait(
      List.generate(8, (_) => service.sessionForSync()),
    );
    expect(rotations, 1);
    expect(sessions.every((s) => s.refreshToken == 'new-refresh'), isTrue);
  });

  test('HTML gateway failure retains a valid offline lease', () async {
    final store = _SavedDeviceStore()
      ..saved = _liveSession().copyWith(
        accessTokenExpiresAt: DateTime.now().toUtc().add(
          const Duration(minutes: 15),
        ),
      );
    final service = ActivationService(
      secureStore: store,
      client: MockClient(
        (_) async => http.Response('<html>Bad gateway</html>', 502),
      ),
    );
    addTearDown(service.dispose);
    final session = await service.validateDeviceSession(store.saved!);
    expect(session.databaseKey, 'original-local-key');
    expect(store.writes, 0);
  });

  test(
    'Late rejection reuses the current rotation without replaying refresh',
    () async {
      final stale = _liveSession();
      final store = _SavedDeviceStore()
        ..saved = stale.copyWith(
          accessToken: 'rotated-access',
          refreshToken: 'rotated-refresh',
          accessTokenExpiresAt: DateTime.now().toUtc().add(
            const Duration(minutes: 15),
          ),
        );
      var requests = 0;
      final service = ActivationService(
        secureStore: store,
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 401);
        }),
      );
      addTearDown(service.dispose);
      final current = await service.refreshSessionAfterRejection(stale);
      expect(current.refreshToken, 'rotated-refresh');
      expect(requests, 0);
      await expectLater(
        service.refreshSessionAfterRejection(
          stale.copyWith(branchUid: 'other'),
        ),
        throwsA(isA<ActivationException>()),
      );
      expect(requests, 0);
    },
  );

  test('Revoked session stays rejected and the queue permits fresh activation', () async {
    final store = _SavedDeviceStore()..saved = _liveSession();
    var rejected = true;
    final service = ActivationService(
      secureStore: store,
      client: MockClient(
        (_) async => rejected
            ? http.Response(
                '{"error":{"message":"Session is inactive or invalid"}}',
                401,
              )
            : _activeStatus(),
      ),
    );
    addTearDown(service.dispose);
    await expectLater(
      service.validateDeviceSession(store.saved!),
      throwsA(
        isA<ActivationException>().having(
          (e) => e.requiresActivation,
          'requiresActivation',
          isTrue,
        ),
      ),
    );
    // An unexpired cached lease never overrides an explicit Hosting rejection.
    rejected = false;
    final fresh = _liveSession().copyWith(
      accessToken: 'fresh-access',
      refreshToken: 'fresh-refresh',
      accessTokenExpiresAt: DateTime.now().toUtc().add(
        const Duration(minutes: 15),
      ),
    );
    final verified = await service.validateDeviceSession(
      fresh,
      preferStoredSession: false,
    );
    expect(verified.accessToken, 'fresh-access');
  });

  test('Gateway failure cannot extend an expired offline lease', () async {
    final store = _SavedDeviceStore()
      ..saved = _liveSession().copyWith(
        offlineLeaseExpiresAt: DateTime.now().toUtc().subtract(
          const Duration(seconds: 1),
        ),
      );
    final service = ActivationService(
      secureStore: store,
      client: MockClient(
        (_) async => http.Response('<html>Unavailable</html>', 503),
      ),
    );
    addTearDown(service.dispose);
    await expectLater(
      service.validateDeviceSession(store.saved!),
      throwsA(
        isA<ActivationException>().having(
          (e) => e.requiresActivation,
          'requiresActivation',
          isTrue,
        ),
      ),
    );
  });

  test(
    'Recovery requests OTP with saved identity without refreshing login',
    () async {
      final store = _SavedDeviceStore()..saved = _expiredSession();
      final requests = <http.Request>[];
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          requests.add(request);
          expect(
            request.url.path,
            '/api/v1/devices/secret-access/recovery/request',
          );
          expect(
            request.headers['Authorization'],
            'Bearer synthetic-signed-token',
          );
          expect(jsonDecode(request.body), {
            'purpose': 'secret_page',
            'installation_instance_id': store.instanceId,
          });
          return http.Response(
            jsonEncode({
              'data': {
                'request_id': 'synthetic-request',
                'status': 'pending',
                'expires_at': DateTime.now()
                    .toUtc()
                    .add(const Duration(seconds: 90))
                    .toIso8601String(),
              },
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final challenge = await service.requestSecretAccess(recovery: true);
      expect(challenge.requestId, 'synthetic-request');
      expect(requests, hasLength(1));
      expect(store.writes, 0);
      expect(store.saved!.databaseKey, 'original-local-key');
    },
  );

  test(
    'Recovery OTP verification uses the same installation and no refresh',
    () async {
      final store = _SavedDeviceStore()..saved = _expiredSession();
      var calls = 0;
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          calls++;
          expect(
            request.url.path,
            '/api/v1/devices/secret-access/recovery/verify',
          );
          expect(
            request.headers['Authorization'],
            'Bearer synthetic-signed-token',
          );
          expect(jsonDecode(request.body), {
            'request_id': 'synthetic-request',
            'code': '0042',
            'installation_instance_id': store.instanceId,
          });
          return http.Response('{"data":{"verified":true}}', 200);
        }),
      );
      addTearDown(service.dispose);
      await service.verifySecretAccess(
        requestId: 'synthetic-request',
        code: '0042',
        recovery: true,
      );
      expect(calls, 1);
      expect(store.writes, 0);
    },
  );

  test('Rejected recovery OTP is never accepted locally', () async {
    final store = _SavedDeviceStore()..saved = _expiredSession();
    final service = ActivationService(
      secureStore: store,
      client: MockClient(
        (_) async => http.Response('{"data":{"verified":false}}', 200),
      ),
    );
    addTearDown(service.dispose);
    await expectLater(
      service.verifySecretAccess(
        requestId: 'synthetic-request',
        code: '9999',
        recovery: true,
      ),
      throwsA(isA<ActivationException>()),
    );
  });

  test(
    'Missing saved token or installation denies recovery before network',
    () async {
      for (final missingToken in [true, false]) {
        final store = _SavedDeviceStore()
          ..saved = _expiredSession(
            token: missingToken ? null : 'synthetic-token',
          )
          ..instanceId = missingToken ? 'saved-instance' : null;
        var calls = 0;
        final service = ActivationService(
          secureStore: store,
          client: MockClient((_) async {
            calls++;
            return http.Response('{}', 500);
          }),
        );
        try {
          await expectLater(
            service.requestSecretAccess(recovery: true),
            throwsA(isA<ActivationException>()),
          );
          expect(calls, 0);
          expect(store.writes, 0);
        } finally {
          service.dispose();
        }
      }
    },
  );

  test(
    'Expired cached license cannot open Secret Access when renewal fails',
    () async {
      final store = _SavedDeviceStore()..saved = _expiredSession();
      var calls = 0;
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          calls++;
          expect(request.url.path.endsWith('/auth/refresh'), isTrue);
          return http.Response('{}', 500);
        }),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.requestSecretAccess(),
        throwsA(isA<ActivationException>()),
      );
      expect(calls, 1);
    },
  );

  test(
    'Fresh re-activation validation ignores stale expired/revoked stored session',
    () async {
      final store = _SavedDeviceStore()
        ..saved = _expiredSession(token: 'old-revoked-token');
      final freshExpiry = DateTime.now().toUtc().add(const Duration(days: 30));
      final leaseExpiry = DateTime.now().toUtc().add(const Duration(days: 7));
      final freshSession = ActivationSession(
        username: 'synthetic@example.invalid',
        licenseKey: 'NEW-LICENSE-KEY',
        deviceKey: 'synthetic-device',
        databaseKey: 'original-local-key',
        expiresAt: freshExpiry,
        accessToken: 'fresh-active-token',
        refreshToken: 'fresh-refresh-token',
        tenantUid: '10',
        branchUid: '20',
        deviceUid: '501',
        accessTokenExpiresAt:
            DateTime.now().toUtc().add(const Duration(minutes: 15)),
        offlineLease: 'v1.payload.sig',
        offlineLeaseExpiresAt: leaseExpiry,
      );
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/devices/status');
          expect(
            request.headers['Authorization'],
            'Bearer fresh-active-token',
          );
          return http.Response(
            jsonEncode({
              'data': {
                'activated': true,
                'device_id': 501,
                'tenant_id': 10,
                'branch_id': 20,
                'branch_code': 'MAIN',
                'branch_name': 'Main Branch',
                'business_type': 'retail',
                'license_expires_at': freshExpiry.toIso8601String(),
                'offline_lease': 'v1.payload.sig',
                'offline_lease_expires_at': leaseExpiry.toIso8601String(),
              },
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final verified = await service.validateDeviceSession(
        freshSession,
        preferStoredSession: false,
      );
      expect(verified.accessToken, 'fresh-active-token');
      expect(verified.licenseKey, 'NEW-LICENSE-KEY');
      expect(store.writes, 1);
      expect(store.saved!.accessToken, 'fresh-active-token');
      expect(service.verifiedBranchDetails?.branchCode, 'MAIN');
    },
  );
}

ActivationSession _liveSession() => _expiredSession().copyWith(
  expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
  accessTokenExpiresAt: DateTime.now().toUtc().subtract(
    const Duration(seconds: 1),
  ),
  tenantUid: '10',
  branchUid: '20',
  deviceUid: '501',
  userId: 11,
  roleCode: 'employee',
  offlineLease: 'v1.payload.sig',
  offlineLeaseExpiresAt: DateTime.now().toUtc().add(const Duration(days: 1)),
);

http.Response _activeStatus() => http.Response(
  jsonEncode({
    'data': {
      'activated': true,
      'device_id': 501,
      'tenant_id': 10,
      'branch_id': 20,
      'branch_code': 'MAIN',
      'branch_name': 'Test Shop',
      'business_type': 'retail',
      'current_user': {'user_id': 11, 'role_code': 'employee'},
      'license_expires_at': DateTime.now()
          .toUtc()
          .add(const Duration(days: 30))
          .toIso8601String(),
      'offline_lease': 'v1.payload.sig',
      'offline_lease_expires_at': DateTime.now()
          .toUtc()
          .add(const Duration(days: 1))
          .toIso8601String(),
    },
  }),
  200,
);
