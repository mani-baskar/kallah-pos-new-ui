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

/// Work 2-inspired collapsible Windows Desktop Sidebar Rail.
///
/// Groups all permitted modules into 4 crisp sections, preserves Work 1's
/// 10-tap Secret Access trigger on the KALLAH brand lockup, and exposes
/// quick access to Theme presets, RBAC Policy (Owner), and Notifications.
class DesktopSidebarRail extends ConsumerWidget {
  const DesktopSidebarRail({
    super.key,
    required this.onOpenLauncher,
    required this.onOpenNotifications,
    required this.onBrandTapForSecretAccess,
    required this.onExitRequested,
  });

  final VoidCallback onOpenLauncher;
  final VoidCallback onOpenNotifications;
  final VoidCallback onBrandTapForSecretAccess;
  final VoidCallback onExitRequested;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(themeControllerProvider);
    final rbac = ref.watch(rbacControllerProvider);
    final session = ref.watch(appSessionProvider);
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final tabsCtrl = ref.read(workspaceTabsControllerProvider.notifier);

    final collapsed = appearance.sidebarCollapsed;
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final width = collapsed ? 68.0 : 248.0;

    final allowed = kallahModules
        .where(
          (m) =>
              rbac.canViewModule(m.id) &&
              session.isModuleEnabledInCatalog(m.id),
        )
        .toList(growable: false);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: BoxDecoration(
        color: tokens.sidebar,
        border: Border(right: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Column(
        children: [
          // Brand Header (10-tap secret trigger preserved from Work 1)
          Container(
            height: 56,
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 8 : 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('drawer-secret-access-trigger'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onBrandTapForSecretAccess,
                    child: Row(
                      mainAxisAlignment: collapsed
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        Image.asset(
                          'assets/Kallah Logo.png',
                          width: 28,
                          height: 28,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.storefront_rounded,
                            color: primary,
                            size: 24,
                          ),
                        ),
                        if (!collapsed) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  session.businessName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: tokens.ink,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                Text(
                                  [
                                    rbac.activeRole.label.split(' ').first,
                                    if (session.activeEnvironment != null)
                                      session.activeEnvironment!.shortLabel,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: tokens.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!collapsed)
                  IconButton(
                    tooltip: 'Collapse sidebar',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => ref
                        .read(themeControllerProvider.notifier)
                        .toggleSidebarCollapsed(),
                    icon: Icon(
                      Icons.keyboard_double_arrow_left_rounded,
                      size: 18,
                      color: tokens.muted,
                    ),
                  ),
              ],
            ),
          ),

          // Quick Search / Module Launcher Trigger (Ctrl+M)
          Padding(
            padding: EdgeInsets.fromLTRB(
              collapsed ? 10 : 12,
              10,
              collapsed ? 10 : 12,
              6,
            ),
            child: InkWell(
              onTap: onOpenLauncher,
              borderRadius: BorderRadius.circular(9),
              child: Container(
                height: 36,
                padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10),
                decoration: BoxDecoration(
                  color: tokens.card,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Row(
                  mainAxisAlignment: collapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(Icons.search_rounded, size: 17, color: tokens.muted),
                    if (!collapsed) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Quick switch...',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.muted,
                          ),
                        ),
                      ),
                      Text(
                        'Ctrl+M',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10,
                          color: tokens.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // Grouped Module List
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              children: [
                for (final group in PosModuleGroup.values) ...[
                  Builder(
                    builder: (context) {
                      final items = allowed
                          .where((m) => m.group == group)
                          .toList(growable: false);
                      if (items.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!collapsed)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                              child: Text(
                                group.label,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.muted,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Divider(
                                height: 1,
                                indent: 12,
                                endIndent: 12,
                                color: tokens.borderSubtle,
                              ),
                            ),
                          for (final mod in items)
                            _SidebarModuleItem(
                              module: mod,
                              title: session.moduleTitle(mod),
                              active: tabs.activeModuleId == mod.id,
                              isOpenTab: tabs.openTabs.contains(mod.id),
                              collapsed: collapsed,
                              onTap: () => tabsCtrl.openModule(mod.id),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),

          // Footer Controls: Expand (if collapsed), Theme, RBAC, Notifications, Exit
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: tokens.borderSubtle)),
            ),
            child: collapsed
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Expand sidebar',
                        onPressed: () => ref
                            .read(themeControllerProvider.notifier)
                            .toggleSidebarCollapsed(),
                        icon: Icon(
                          Icons.keyboard_double_arrow_right_rounded,
                          size: 18,
                          color: tokens.muted,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Theme (${appearance.preset.title})',
                        onPressed: () => showKallahThemePicker(context),
                        icon: Icon(
                          Icons.palette_outlined,
                          size: 18,
                          color: tokens.ink,
                        ),
                      ),
                      if (rbac.canUseFeature(
                        KallahFeaturePermission.manageRbacPolicy,
                      ))
                        IconButton(
                          tooltip: 'RBAC Access Control',
                          onPressed: () => showRbacPolicyMatrixModal(context),
                          icon: Icon(
                            Icons.admin_panel_settings_outlined,
                            size: 18,
                            color: tokens.ink,
                          ),
                        ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _FooterActionTile(
                              icon: Icons.palette_outlined,
                              label: appearance.preset.title,
                              onTap: () => showKallahThemePicker(context),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Notifications',
                            visualDensity: VisualDensity.compact,
                            onPressed: onOpenNotifications,
                            icon: Badge(
                              isLabelVisible:
                                  session.unreadNotificationCount > 0,
                              label: Text(
                                '${session.unreadNotificationCount}',
                                style: const TextStyle(fontSize: 10),
                              ),
                              child: Icon(
                                Icons.notifications_none_rounded,
                                size: 19,
                                color: tokens.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (rbac.canUseFeature(
                            KallahFeaturePermission.manageRbacPolicy,
                          ))
                            Expanded(
                              child: _FooterActionTile(
                                icon: Icons.admin_panel_settings_outlined,
                                label: 'Role Access',
                                onTap: () => showRbacPolicyMatrixModal(context),
                              ),
                            ),
                          if (rbac.canUseFeature(
                            KallahFeaturePermission.manageRbacPolicy,
                          ))
                            const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Exit KALLAH POS',
                            visualDensity: VisualDensity.compact,
                            onPressed: onExitRequested,
                            icon: Icon(
                              Icons.power_settings_new_rounded,
                              size: 18,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidebarModuleItem extends StatelessWidget {
  const _SidebarModuleItem({
    required this.module,
    required this.title,
    required this.active,
    required this.isOpenTab,
    required this.collapsed,
    required this.onTap,
  });

  final PosModuleDefinition module;
  final String title;
  final bool active;
  final bool isOpenTab;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    final tile = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        height: 38,
        margin: const EdgeInsets.symmetric(vertical: 1.5),
        padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10),
        decoration: BoxDecoration(
          color: active ? tokens.selected : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisAlignment: collapsed
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Icon(
              module.icon,
              size: 18,
              color: active ? primary : tokens.muted,
            ),
            if (!collapsed) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? tokens.ink : tokens.ink.withValues(alpha: 0.85),
                  ),
                ),
              ),
              if (module.shortcutHint != null && !active)
                Text(
                  module.shortcutHint!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 10,
                    color: tokens.muted,
                  ),
                )
              else if (isOpenTab && !active)
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ],
        ),
      ),
    );

    return collapsed ? Tooltip(message: title, child: tile) : tile;
  }
}

class _FooterActionTile extends StatelessWidget {
  const _FooterActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: tokens.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
