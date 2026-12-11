import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../../../core/security/rbac_controller.dart';
import '../../../core/security/rbac_models.dart';
import '../../../core/theme/kallah_theme_preset.dart';
import '../../../core/theme/theme_controller.dart';

/// Unified Riverpod view-model for Administration settings, exposing active
/// environment, RBAC policy management, 8-preset Theme state, and Sync notices.
class AdministrationOverviewState {
  const AdministrationOverviewState({
    required this.businessName,
    required this.environmentLabel,
    required this.activeRole,
    required this.activeTheme,
    required this.canManageRbac,
    required this.noticeCount,
  });

  final String businessName;
  final String environmentLabel;
  final KallahUserRole activeRole;
  final KallahThemePreset activeTheme;
  final bool canManageRbac;
  final int noticeCount;
}

final administrationOverviewProvider = Provider<AdministrationOverviewState>((
  ref,
) {
  final session = ref.watch(appSessionProvider);
  final rbac = ref.watch(rbacControllerProvider);
  final appearance = ref.watch(themeControllerProvider);
  return AdministrationOverviewState(
    businessName: session.businessName,
    environmentLabel: session.activeEnvironment?.shortLabel ?? 'AUTO',
    activeRole: rbac.activeRole,
    activeTheme: appearance.preset,
    canManageRbac: rbac.canUseFeature(KallahFeaturePermission.manageRbacPolicy),
    noticeCount: session.systemNotices.length,
  );
});
