import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/rbac_controller.dart';
import '../../core/theme/kallah_theme_preset.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';
import 'workspace_tabs_controller.dart';

/// Work 2-inspired Windows Multi-Module Workspace Tab Bar.
///
/// Allows keeping multiple POS modules open simultaneously (e.g. Sales Billing
/// in Tab 1 while checking Inventory or Orders in Tab 2), strictly filtered
/// by RBAC permissions.
class WorkspaceTabBar extends ConsumerWidget {
  const WorkspaceTabBar({
    super.key,
    required this.onOpenLauncher,
    required this.onOpenNotifications,
  });

  final VoidCallback onOpenLauncher;
  final VoidCallback onOpenNotifications;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final tabsCtrl = ref.read(workspaceTabsControllerProvider.notifier);
    final session = ref.watch(appSessionProvider);
    final rbac = ref.watch(rbacControllerProvider);
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    final visibleTabs = tabs.openTabs
        .where(
          (id) =>
              rbac.canViewModule(id) && session.isModuleEnabledInCatalog(id),
        )
        .toList(growable: false);

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: tokens.tabStrip,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          // Multi-Module Open Tabs
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final tabId in visibleTabs)
                  Builder(
                    builder: (context) {
                      final mod = findKallahModule(tabId);
                      if (mod == null) return const SizedBox.shrink();
                      final isActive = tabId == tabs.activeModuleId;
                      return Padding(
                        padding: const EdgeInsets.only(top: 5, right: 4),
                        child: InkWell(
                          onTap: () => tabsCtrl.openModule(tabId),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(8),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11),
                            decoration: BoxDecoration(
                              color: isActive ? tokens.canvas : Colors.transparent,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(8),
                              ),
                              border: isActive
                                  ? Border(
                                      top: BorderSide(color: tokens.borderSubtle),
                                      left: BorderSide(color: tokens.borderSubtle),
                                      right: BorderSide(color: tokens.borderSubtle),
                                    )
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  mod.icon,
                                  size: 14,
                                  color: isActive ? primary : tokens.muted,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  session.moduleTitle(mod),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 12,
                                    fontWeight: isActive
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isActive ? tokens.ink : tokens.muted,
                                  ),
                                ),
                                if (visibleTabs.length > 1) ...[
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () => tabsCtrl.closeTab(tabId),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 13,
                                        color: tokens.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 5, left: 2),
                  child: IconButton(
                    tooltip: 'Open module tab (Ctrl+M)',
                    visualDensity: VisualDensity.compact,
                    onPressed: onOpenLauncher,
                    icon: Icon(Icons.add_rounded, size: 17, color: tokens.muted),
                  ),
                ),
              ],
            ),
          ),

          // Right Context Strip (unboxed clean metadata — zero pills)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (session.systemSyncLoading) ...[
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: primary,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                [
                  if (session.activeEnvironment != null)
                    session.activeEnvironment!.shortLabel,
                  rbac.activeRole.label.split(' ').first,
                  if (session.appVersion != null) 'v${session.appVersion}',
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: tokens.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Notifications',
                visualDensity: VisualDensity.compact,
                onPressed: onOpenNotifications,
                icon: Badge(
                  isLabelVisible: session.unreadNotificationCount > 0,
                  label: Text(
                    '${session.unreadNotificationCount}',
                    style: const TextStyle(fontSize: 9),
                  ),
                  child: Icon(
                    Icons.notifications_none_rounded,
                    size: 18,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
