import 'dart:convert';

import 'package:app_kallah_pos/activation/activation_service.dart';
import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:app_kallah_pos/core/config/app_environment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryDeviceStore extends SecureDeviceStore {
  ActivationSession? record;

  @override
  Future<String> getOrCreateInstallationInstanceId() async =>
      'a0bbe0e3-d81e-4b44-ba23-be5182046ff1';

  @override
  Future<ActivationSession?> readActivation() async => record;

  @override
  Future<void> saveActivation(ActivationSession session) async {
    record = session;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final target = AppEnvironment.buildEnvironment;
  final other = KallahDbEnv.values.firstWhere((env) => env != target);
  final base = AppEnvironment.approvedBase(target);
  final license = '${target.licensePrefix}-ABCD-2345';

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'kallah_db_env': other.headerValue,
    });
    await AppEnvironment.load();
  });

  test(
    'License input uses the branch prefix and accepts existing full keys',
    () {
      expect(AppEnvironment.normalizeLicense('abcd2345'), license);
      expect(AppEnvironment.normalizeLicense('abcD-2345'), license);
      expect(AppEnvironment.normalizeLicense(license.toLowerCase()), license);
      expect(AppEnvironment.normalizeLicense('lc-abcd-2345'), 'LC-ABCD-2345');
      expect(
        AppEnvironment.normalizeLicense('${other.licensePrefix}-ABCD-2345'),
        isNull,
      );
      expect(AppEnvironment.normalizeLicense('abcd234'), isNull);
    },
  );

  test(
    'Activation binds only to the branch URL and restores without a request',
    () async {
      final store = _MemoryDeviceStore();
      var requests = 0;
      var responseBase = AppEnvironment.approvedBase(other);
      final service = ActivationService(
        secureStore: store,
        client: MockClient((request) async {
          requests++;
          expect(request.url.toString(), '$base/api/v1/devices/activate');
          expect(request.headers['X-Kallah-Env'], target.headerValue);
          expect(jsonDecode(request.body)['activation_key'], license);
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'environment': target.headerValue,
                'api_base_url': responseBase.toString(),
                'tenant_id': 10,
                'branch_id': 13,
                'device_id': 42,
                'current_user': {'user_id': 101, 'role_code': 'owner'},
                'sqlite_key_hex': List.filled(32, '01').join(),
                'expires_at': '2099-12-31T00:00:00Z',
              },
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      Future<ActivationSession> activate(String key) => service.activate(
        username: 'owner@example.test',
        password: 'fixture-password',
        licenseKey: key,
        deviceKey: 'DA-ABCD-2345',
      );

      await expectLater(
        activate('${other.licensePrefix}-ABCD-2345'),
        throwsA(isA<ActivationException>()),
      );
      expect(requests, 0);
      await expectLater(
        activate('abcd2345'),
        throwsA(isA<ActivationException>()),
      );
      expect(store.record, isNull);

      responseBase = base;
      await service.persistSession(await activate('abcd2345'));
      final saved = (await service.restoreSession())!;
      expect(saved.licenseKey, license);
      expect(AppEnvironment.sessionBase(saved), base);
      expect(AppEnvironment.sessionHeaders(saved), {
        'X-Kallah-Env': target.headerValue,
      });
      expect(requests, 2);

      final otherBase = AppEnvironment.approvedBase(other);
      store.record = ActivationSession.fromJson({
        ...saved.toJson(),
        'environment': other.headerValue,
        'api_base_url': '$otherBase',
      });
      await expectLater(service.restoreSession(), throwsStateError);
      expect(
        () => AppEnvironment.endpoint(otherBase, '/api/v1/app-updates/latest'),
        throwsStateError,
      );
      expect(requests, 2);

      if (target == KallahDbEnv.prd) {
        store.record = saved.copyWith(apiBaseUrl: 'https://api.kallah.in');
        final upgraded = (await service.restoreSession())!;
        expect(upgraded.apiBaseUrl, base.toString());
        expect(upgraded.databaseKey, saved.databaseKey);
        expect(upgraded.deviceUid, saved.deviceUid);
        expect(requests, 2);
      }
    },
  );
}
