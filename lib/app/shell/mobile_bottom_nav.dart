import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/rbac_controller.dart';
import '../../core/theme/kallah_theme_preset.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';
import 'workspace_tabs_controller.dart';

/// Ergonomic Android thumb-zone Bottom Navigation Bar.
///
/// Displays up to 4 customizable user shortcuts (strictly filtered by RBAC &
/// catalog status) plus a `Menu` button opening the categorized module drawer.
class MobileBottomNav extends ConsumerWidget {
  const MobileBottomNav({
    super.key,
    required this.onOpenDrawer,
  });

  final VoidCallback onOpenDrawer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(appSessionProvider);
    final rbac = ref.watch(rbacControllerProvider);
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final tabsCtrl = ref.read(workspaceTabsControllerProvider.notifier);
    final tokens = KallahThemeTokens.of(context);
    final primary = Theme.of(context).colorScheme.primary;

    final allowedIds = kallahModules
        .where(
          (m) =>
              rbac.canViewModule(m.id) &&
              session.isModuleEnabledInCatalog(m.id),
        )
        .map((m) => m.id)
        .toSet();

    final shortcutDefs = <PosModuleDefinition>[];
    for (final id in session.mobileShortcuts) {
      if (shortcutDefs.length >= 4) break;
      if (!allowedIds.contains(id)) continue;
      final def = findKallahModule(id);
      if (def != null) shortcutDefs.add(def);
    }
    if (shortcutDefs.isEmpty) {
      for (final mod in kallahModules) {
        if (shortcutDefs.length >= 4) break;
        if (allowedIds.contains(mod.id)) shortcutDefs.add(mod);
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.card,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (final mod in shortcutDefs)
                Expanded(
                  child: _BottomNavButton(
                    icon: mod.icon,
                    label: mod.shortTitle,
                    active: tabs.activeModuleId == mod.id,
                    activeColor: primary,
                    inactiveColor: tokens.muted,
                    onTap: () => tabsCtrl.openModule(mod.id),
                  ),
                ),
              Expanded(
                child: _BottomNavButton(
                  icon: Icons.grid_view_rounded,
                  label: 'Modules',
                  active: false,
                  activeColor: primary,
                  inactiveColor: tokens.muted,
                  onTap: onOpenDrawer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavButton extends StatelessWidget {
  const _BottomNavButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : inactiveColor;
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 62,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
