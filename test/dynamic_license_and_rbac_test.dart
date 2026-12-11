import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_kallah_pos/core/config/app_environment.dart';
import 'package:app_kallah_pos/core/security/rbac_controller.dart';
import 'package:app_kallah_pos/core/security/rbac_models.dart';
import 'package:app_kallah_pos/core/theme/kallah_theme_preset.dart';

void main() {
  group('Dynamic License Environment Routing', () {
    test('detects DEV, TST, and PRD from LD, LT, LP prefixes', () async {
      await AppEnvironment.load();
      expect(AppEnvironment.pinnedEnvironment, isNull);

      expect(AppEnvironment.licenseEnvironment('LD-AB12-CD34'), KallahDbEnv.dev);
      expect(AppEnvironment.licenseEnvironment('LT-AB12-CD34'), KallahDbEnv.tst);
      expect(AppEnvironment.licenseEnvironment('LP-AB12-CD34'), KallahDbEnv.prd);

      expect(
        AppEnvironment.activationBase(KallahDbEnv.dev).toString(),
        'https://api.kallah.in/dev',
      );
      expect(
        AppEnvironment.activationBase(KallahDbEnv.tst).toString(),
        'https://api.kallah.in/tst',
      );
      expect(
        AppEnvironment.activationBase(KallahDbEnv.prd).toString(),
        'https://api.kallah.in/prd',
      );
    });

    test('normalizes LD, LT, and LP keys cleanly on a single universal build', () async {
      await AppEnvironment.load();
      expect(AppEnvironment.normalizeLicense('ldab12cd34'), 'LD-AB12-CD34');
      expect(AppEnvironment.normalizeLicense('LT-9988-7766'), 'LT-9988-7766');
      expect(AppEnvironment.normalizeLicense('lp11223344'), 'LP-1122-3344');
    });
  });

  group('RBAC Policy Controller', () {
    test('prevents Owner from locking out Administration or RBAC policy', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final ctrl = container.read(rbacControllerProvider.notifier);
      ctrl.setVerifiedRole('owner');

      final adminErr = await ctrl.toggleModulePermission(
        KallahUserRole.owner,
        'administration',
      );
      expect(adminErr, isNotNull);

      final rbacErr = await ctrl.toggleFeaturePermission(
        KallahUserRole.owner,
        KallahFeaturePermission.manageRbacPolicy,
      );
      expect(rbacErr, isNotNull);
    });

    test('blocks non-owner roles from modifying RBAC matrix', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final ctrl = container.read(rbacControllerProvider.notifier);
      ctrl.setVerifiedRole('employee');

      expect(
        container.read(rbacControllerProvider).canViewModule('administration'),
        isFalse,
      );
      expect(
        container.read(rbacControllerProvider).canViewModule('sales'),
        isTrue,
      );

      final err = await ctrl.toggleModulePermission(
        KallahUserRole.employee,
        'administration',
      );
      expect(err, isNotNull);
    });
  });

  group('Theme Presets', () {
    test('preserves all 8 Work 1 theme presets with valid tokens', () {
      expect(KallahThemePreset.values.length, 8);
      for (final preset in KallahThemePreset.values) {
        final theme = buildKallahTheme(preset);
        final tokens = theme.extension<KallahThemeTokens>();
        expect(tokens, isNotNull);
        expect(tokens!.preset, preset);
      }
    });
  });
}
