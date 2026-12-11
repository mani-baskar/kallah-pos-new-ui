import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/module_registry.dart';
import '../security/rbac_controller.dart';
import '../security/rbac_models.dart';
import '../theme/kallah_theme_preset.dart';
import 'pos_design_primitives.dart';

/// Opens the Role-Based Access Control (RBAC) Policy Matrix modal.
/// Owners can inspect and toggle per-role module visibility and action permissions.
Future<void> showRbacPolicyMatrixModal(BuildContext context) {
  return showPosAdaptiveModal<void>(
    context: context,
    title: 'Role & Access Control (RBAC)',
    subtitle: 'Control which POS modules and actions each staff role can access',
    maxDesktopWidth: 820,
    builder: (_) => const _RbacPolicyMatrixBody(),
  );
}

class _RbacPolicyMatrixBody extends ConsumerStatefulWidget {
  const _RbacPolicyMatrixBody();

  @override
  ConsumerState<_RbacPolicyMatrixBody> createState() =>
      _RbacPolicyMatrixBodyState();
}

class _RbacPolicyMatrixBodyState extends ConsumerState<_RbacPolicyMatrixBody> {
  KallahUserRole _editingRole = KallahUserRole.manager;
  String? _notice;

  @override
  Widget build(BuildContext context) {
    final rbac = ref.watch(rbacControllerProvider);
    final controller = ref.read(rbacControllerProvider.notifier);
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);
    final canEdit = rbac.canUseFeature(KallahFeaturePermission.manageRbacPolicy);
    final policy = rbac.matrix[_editingRole]!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Active Device Role: ${rbac.activeRole.label} (${rbac.activeRole.code})',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (canEdit)
              TextButton.icon(
                onPressed: () async {
                  await controller.resetToDefaults();
                  if (mounted) {
                    setState(() => _notice = 'Role policy matrix reset to defaults.');
                  }
                },
                icon: const Icon(Icons.restore, size: 16),
                label: const Text('Reset Defaults'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SegmentedButton<KallahUserRole>(
          segments: [
            for (final role in KallahUserRole.values)
              ButtonSegment<KallahUserRole>(
                value: role,
                label: Text(role.label.split(' ').first),
              ),
          ],
          selected: {_editingRole},
          onSelectionChanged: (sel) {
            if (sel.isNotEmpty) {
              setState(() {
                _editingRole = sel.first;
                _notice = null;
              });
            }
          },
        ),
        const SizedBox(height: 8),
        Text(
          '${_editingRole.label} · ${_editingRole.summary}',
          style: theme.textTheme.bodySmall?.copyWith(color: tokens.muted),
        ),
        if (!canEdit) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: tokens.warning.withValues(alpha: 0.3)),
            ),
            child: Text(
              'Read-only preview: Only Owner accounts can modify RBAC access rules.',
              style: theme.textTheme.bodySmall?.copyWith(color: tokens.warning),
            ),
          ),
        ],
        if (_notice != null) ...[
          const SizedBox(height: 10),
          Text(
            _notice!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          'Module Visibility (${policy.modules.values.where((v) => v).length} / ${kallahModules.length})',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mod in kallahModules)
              SizedBox(
                width: 240,
                child: SwitchListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: tokens.borderSubtle),
                  ),
                  title: Text(
                    mod.title,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    mod.group.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: tokens.muted,
                    ),
                  ),
                  value: policy.canViewModule(mod.id),
                  onChanged: canEdit
                      ? (_) async {
                          final err = await controller.toggleModulePermission(
                            _editingRole,
                            mod.id,
                          );
                          if (mounted) {
                            setState(() => _notice = err);
                          }
                        }
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Divider(height: 1, color: tokens.borderSubtle),
        const SizedBox(height: 14),
        Text(
          'Feature & Action Guards',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final perm in KallahFeaturePermission.values)
          SwitchListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            title: Text(perm.label, style: theme.textTheme.bodySmall),
            value: policy.canUseFeature(perm),
            onChanged: canEdit
                ? (_) async {
                    final err = await controller.toggleFeaturePermission(
                      _editingRole,
                      perm,
                    );
                    if (mounted) {
                      setState(() => _notice = err);
                    }
                  }
                : null,
          ),
      ],
    );
  }
}
