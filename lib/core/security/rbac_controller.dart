import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/app_data_provider.dart';
import 'rbac_models.dart';

@immutable
class RbacState {
  const RbacState({
    required this.activeRole,
    required this.matrix,
    this.roleSourceVerified = false,
  });

  final KallahUserRole activeRole;
  final Map<KallahUserRole, RoleAccessPolicy> matrix;
  final bool roleSourceVerified;

  RoleAccessPolicy get activePolicy =>
      matrix[activeRole] ?? buildDefaultRbacMatrix()[activeRole]!;

  bool canViewModule(String moduleId) => activePolicy.canViewModule(moduleId);

  bool canUseFeature(KallahFeaturePermission permission) =>
      activePolicy.canUseFeature(permission);

  /// Sub-module guard ensuring sensitive tabs (e.g., Profit & Payments or
  /// RBAC Policy) are hidden when the role lacks the underlying capability.
  bool canViewSubModule(String moduleId, String subModuleId) {
    if (!canViewModule(moduleId)) return false;
    if (moduleId == 'dashboard' && subModuleId == 'profit_payments') {
      return canUseFeature(KallahFeaturePermission.viewProfitMargins);
    }
    if (moduleId == 'administration' && subModuleId == 'access_security') {
      return activeRole == KallahUserRole.owner ||
          canUseFeature(KallahFeaturePermission.manageRbacPolicy);
    }
    return true;
  }

  RbacState copyWith({
    KallahUserRole? activeRole,
    Map<KallahUserRole, RoleAccessPolicy>? matrix,
    bool? roleSourceVerified,
  }) {
    return RbacState(
      activeRole: activeRole ?? this.activeRole,
      matrix: matrix ?? this.matrix,
      roleSourceVerified: roleSourceVerified ?? this.roleSourceVerified,
    );
  }
}

/// Centralized Riverpod RBAC Policy Controller.
///
/// Hydrates the server/SQLite verified role (`owner`, `manager`,
/// `senior_employee`, `employee`) and persists Owner-configured module/action
/// policy overrides to SQLite (`ui.rbac_policy`).
class RbacController extends Notifier<RbacState> {
  static const _storageKey = 'ui.rbac_policy';
  AppDataProvider? _provider;

  @override
  RbacState build() => RbacState(
    activeRole: KallahUserRole.owner,
    matrix: buildDefaultRbacMatrix(),
  );

  void setVerifiedRole(String? roleCode) {
    final parsed = KallahUserRole.fromCode(roleCode);
    state = state.copyWith(
      activeRole: parsed,
      roleSourceVerified: roleCode != null && roleCode.trim().isNotEmpty,
    );
  }

  Future<void> hydrateOverrides(AppDataProvider provider) async {
    _provider = provider;
    try {
      final raw = await provider.read(_storageKey);
      if (raw is! Map) return;
      final defaults = buildDefaultRbacMatrix();
      final hydrated = <KallahUserRole, RoleAccessPolicy>{};
      for (final role in KallahUserRole.values) {
        final roleRaw = raw[role.code];
        var policy = RoleAccessPolicy.fromJson(
          roleRaw is Map ? Map<String, dynamic>.from(roleRaw) : null,
          fallback: defaults[role]!,
        );
        if (role == KallahUserRole.owner) {
          // Owner lockout guard: Owner always retains Administration + RBAC control.
          policy = policy.copyWith(
            modules: {...policy.modules, 'administration': true},
            features: {
              ...policy.features,
              KallahFeaturePermission.manageRbacPolicy: true,
            },
          );
        }
        hydrated[role] = policy;
      }
      state = state.copyWith(matrix: hydrated);
    } catch (_) {
      // Fall back to built-in default matrix cleanly.
    }
  }

  /// Toggles a module permission for [targetRole]. Returns an error message if
  /// blocked by policy invariants, or `null` on success.
  Future<String?> toggleModulePermission(
    KallahUserRole targetRole,
    String moduleId,
  ) async {
    if (!state.canUseFeature(KallahFeaturePermission.manageRbacPolicy)) {
      return 'Only Owner / RBAC administrators can modify role access.';
    }
    if (targetRole == KallahUserRole.owner && moduleId == 'administration') {
      return 'Owner must retain Administration access to prevent lockout.';
    }
    final currentPolicy = state.matrix[targetRole]!;
    final nextValue = !(currentPolicy.modules[moduleId] ?? false);
    if (!nextValue) {
      final remaining =
          currentPolicy.modules.values.where((allowed) => allowed).length;
      if (remaining <= 1) {
        return 'Each role must retain at least one enabled module.';
      }
    }

    final updatedModules = Map<String, bool>.from(currentPolicy.modules)
      ..[moduleId] = nextValue;
    final nextMatrix = Map<KallahUserRole, RoleAccessPolicy>.from(state.matrix)
      ..[targetRole] = currentPolicy.copyWith(modules: updatedModules);

    state = state.copyWith(matrix: nextMatrix);
    await _persistMatrix(nextMatrix);
    return null;
  }

  Future<String?> toggleFeaturePermission(
    KallahUserRole targetRole,
    KallahFeaturePermission permission,
  ) async {
    if (!state.canUseFeature(KallahFeaturePermission.manageRbacPolicy)) {
      return 'Only Owner / RBAC administrators can modify feature permissions.';
    }
    if (targetRole == KallahUserRole.owner &&
        permission == KallahFeaturePermission.manageRbacPolicy) {
      return 'Owner must retain RBAC policy management.';
    }
    final currentPolicy = state.matrix[targetRole]!;
    final updatedFeatures =
        Map<KallahFeaturePermission, bool>.from(currentPolicy.features)
          ..[permission] = !(currentPolicy.features[permission] ?? false);
    final nextMatrix = Map<KallahUserRole, RoleAccessPolicy>.from(state.matrix)
      ..[targetRole] = currentPolicy.copyWith(features: updatedFeatures);

    state = state.copyWith(matrix: nextMatrix);
    await _persistMatrix(nextMatrix);
    return null;
  }

  Future<void> resetToDefaults() async {
    if (!state.canUseFeature(KallahFeaturePermission.manageRbacPolicy)) return;
    final defaults = buildDefaultRbacMatrix();
    state = state.copyWith(matrix: defaults);
    await _persistMatrix(defaults);
  }

  Future<void> _persistMatrix(
    Map<KallahUserRole, RoleAccessPolicy> matrix,
  ) async {
    try {
      await _provider?.write(
        _storageKey,
        data: {for (final e in matrix.entries) e.key.code: e.value.toJson()},
      );
    } catch (_) {
      // Local write failures should not crash the UI session.
    }
  }
}

final rbacControllerProvider = NotifierProvider<RbacController, RbacState>(
  RbacController.new,
);
