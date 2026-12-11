import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rbac_controller.dart';
import 'rbac_models.dart';

/// Declarative RBAC widget gate.
///
/// Renders [child] only when the active user role satisfies [moduleId] and/or
/// [permission]; otherwise renders [fallback] (defaults to empty `SizedBox`).
class PermissionGate extends ConsumerWidget {
  const PermissionGate({
    super.key,
    this.moduleId,
    this.permission,
    required this.child,
    this.fallback = const SizedBox.shrink(),
  });

  final String? moduleId;
  final KallahFeaturePermission? permission;
  final Widget child;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rbac = ref.watch(rbacControllerProvider);
    final moduleAllowed = moduleId == null || rbac.canViewModule(moduleId!);
    final featureAllowed =
        permission == null || rbac.canUseFeature(permission!);
    return (moduleAllowed && featureAllowed) ? child : fallback;
  }
}
