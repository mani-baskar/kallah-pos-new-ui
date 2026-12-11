import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/rbac_controller.dart';
import '../../core/security/rbac_models.dart';
import '../../core/theme/kallah_theme_preset.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/rbac_policy_matrix_sheet.dart';
import '../../core/widgets/theme_picker_sheet.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';
import 'workspace_tabs_controller.dart';

/// Categorized Android Mobile Module Drawer.
///
/// Preserves Work 1's 10-tap-in-4s Secret Access gesture on the brand lockup,
/// filters modules by RBAC + SQLite catalog, and offers direct access to
/// Appearance/Themes (8 presets) and Owner RBAC controls.
class MobileModuleDrawer extends ConsumerWidget {
  const MobileModuleDrawer({
    super.key,
    required this.onBrandTapForSecretAccess,
    required this.onExitRequested,
  });

  final VoidCallback onBrandTapForSecretAccess;
  final VoidCallback onExitRequested;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(appSessionProvider);
    final rbac = ref.watch(rbacControllerProvider);
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final appearance = ref.watch(themeControllerProvider);
    final tabsCtrl = ref.read(workspaceTabsControllerProvider.notifier);
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    final allowed = kallahModules
        .where(
          (m) =>
              rbac.canViewModule(m.id) &&
              session.isModuleEnabledInCatalog(m.id),
        )
        .toList(growable: false);

    return Drawer(
      backgroundColor: tokens.sidebar,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Brand Lockup (10-tap secret trigger preserved)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: GestureDetector(
                key: const ValueKey('drawer-secret-access-trigger'),
                behavior: HitTestBehavior.opaque,
                onTap: onBrandTapForSecretAccess,
                child: Row(
                  children: [
                    Image.asset(
                      'assets/Kallah Logo.png',
                      width: 36,
                      height: 36,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.storefront_rounded,
                        color: primary,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            session.businessName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: tokens.ink,
                            ),
                          ),
                          Text(
                            [
                              rbac.activeRole.label,
                              if (session.activeEnvironment != null)
                                session.activeEnvironment!.shortLabel,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: tokens.borderSubtle),

            // Categorized Permitted Modules
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                children: [
                  for (final group in PosModuleGroup.values) ...[
                    Builder(
                      builder: (context) {
                        final items = allowed
                            .where((m) => m.group == group)
                            .toList(growable: false);
                        if (items.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
                              child: Text(
                                group.label,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.muted,
                                ),
                              ),
                            ),
                            for (final mod in items)
                              ListTile(
                                dense: true,
                                selected: tabs.activeModuleId == mod.id,
                                selectedTileColor: tokens.selected,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                leading: Icon(
                                  mod.icon,
                                  size: 20,
                                  color: tabs.activeModuleId == mod.id
                                      ? primary
                                      : tokens.muted,
                                ),
                                title: Text(
                                  session.moduleTitle(mod),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: tabs.activeModuleId == mod.id
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  tabsCtrl.openModule(mod.id);
                                },
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),

            Divider(height: 1, color: tokens.borderSubtle),
            ListTile(
              dense: true,
              leading: Icon(Icons.palette_outlined, color: tokens.ink, size: 20),
              title: Text('Theme · ${appearance.preset.title}'),
              onTap: () {
                Navigator.of(context).pop();
                showKallahThemePicker(context);
              },
            ),
            if (rbac.canUseFeature(KallahFeaturePermission.manageRbacPolicy))
              ListTile(
                dense: true,
                leading: Icon(
                  Icons.admin_panel_settings_outlined,
                  color: tokens.ink,
                  size: 20,
                ),
                title: const Text('Role & Access Control (RBAC)'),
                onTap: () {
                  Navigator.of(context).pop();
                  showRbacPolicyMatrixModal(context);
                },
              ),
            ListTile(
              dense: true,
              leading: Icon(
                Icons.power_settings_new_rounded,
                color: tokens.muted,
                size: 20,
              ),
              title: Text('Exit', style: TextStyle(color: tokens.muted)),
              onTap: () {
                Navigator.of(context).pop();
                onExitRequested();
              },
            ),
          ],
        ),
      ),
    );
  }
}
