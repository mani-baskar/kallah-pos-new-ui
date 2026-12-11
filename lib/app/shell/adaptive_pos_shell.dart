import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/theme/kallah_theme_preset.dart';
import '../../core/widgets/theme_picker_sheet.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';
import 'desktop_sidebar_rail.dart';
import 'mobile_bottom_nav.dart';
import 'mobile_module_drawer.dart';
import 'module_host_router.dart';
import 'module_launcher_dialog.dart';
import 'workspace_tab_bar.dart';
import 'workspace_tabs_controller.dart';
import 'notifications_drawer.dart';

/// Adaptive Windows Desktop & Android Mobile POS Shell.
///
/// - Desktop / Wide Tablet (`>= 760px`): Collapsible Left Sidebar Rail +
///   Multi-Module Workspace Tab Bar + Desktop Keyboard Shortcuts (`Ctrl+M`,
///   `Ctrl+W`, `F2`, `Esc`).
/// - Android Mobile (`< 760px`): Compact 52dp AppBar + Thumb-Zone Bottom Nav +
///   Categorized Module Drawer.
class AdaptivePosShell extends ConsumerWidget {
  const AdaptivePosShell({
    super.key,
    required this.scaffoldKey,
    required this.skipActivation,
    required this.workspaceFullscreen,
    required this.onWorkspaceFullscreenChanged,
    required this.onPrivacyRequest,
    required this.onPrivacyLock,
    required this.onDashboardQuickAction,
    required this.onBrandTapForSecretAccess,
    required this.onRequestSecretAccess,
    required this.onInstallUpdate,
    required this.onExitRequested,
    required this.onUserActivity,
  });

  final GlobalKey<ScaffoldState> scaffoldKey;
  final bool skipActivation;
  final bool workspaceFullscreen;
  final ValueChanged<bool> onWorkspaceFullscreenChanged;
  final Future<bool> Function() onPrivacyRequest;
  final VoidCallback onPrivacyLock;
  final void Function(String moduleId, String actionId) onDashboardQuickAction;
  final VoidCallback onBrandTapForSecretAccess;
  final VoidCallback onRequestSecretAccess;
  final Future<void> Function(SystemNotice notice) onInstallUpdate;
  final VoidCallback onExitRequested;
  final VoidCallback onUserActivity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(appSessionProvider);
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final tabsCtrl = ref.read(workspaceTabsControllerProvider.notifier);
    final tokens = KallahThemeTokens.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 760;
    final activeDef = findKallahModule(tabs.activeModuleId);

    void openLauncher() => showModuleLauncherDialog(context);
    void openNotifications() => scaffoldKey.currentState?.openEndDrawer();

    final moduleBody = ModuleHostRouter(
      skipActivation: skipActivation,
      workspaceFullscreen: workspaceFullscreen,
      onWorkspaceFullscreenChanged: onWorkspaceFullscreenChanged,
      onPrivacyRequest: onPrivacyRequest,
      onPrivacyLock: onPrivacyLock,
      onDashboardQuickAction: onDashboardQuickAction,
      onRequestSecretAccess: onRequestSecretAccess,
      onInstallUpdate: onInstallUpdate,
    );

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyM, control: true):
          openLauncher,
      const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
        tabsCtrl.closeTab(tabs.activeModuleId);
      },
      const SingleActivator(LogicalKeyboardKey.f2): () {
        tabsCtrl.openModule('sales');
      },
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (workspaceFullscreen) onWorkspaceFullscreenChanged(false);
      },
    };

    return CallbackShortcuts(
      bindings: shortcuts,
      child: Focus(
        autofocus: true,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => onUserActivity(),
          child: Scaffold(
            key: scaffoldKey,
            backgroundColor: tokens.canvas,
            drawer: isDesktop
                ? null
                : MobileModuleDrawer(
                    onBrandTapForSecretAccess: onBrandTapForSecretAccess,
                    onExitRequested: onExitRequested,
                  ),
            endDrawer: const KallahNotificationsDrawer(),
            appBar: isDesktop || workspaceFullscreen
                ? null
                : AppBar(
                    toolbarHeight: 54,
                    backgroundColor: tokens.card,
                    surfaceTintColor: Colors.transparent,
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(1),
                      child: Divider(height: 1, color: tokens.borderSubtle),
                    ),
                    titleSpacing: 6,
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeDef != null
                              ? session.moduleTitle(activeDef)
                              : session.businessName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        if (session.activeEnvironment != null)
                          Text(
                            '${session.businessName} · ${session.activeEnvironment!.shortLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  fontSize: 11,
                                  color: tokens.muted,
                                ),
                          ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: 'Quick module switch',
                        onPressed: openLauncher,
                        icon: const Icon(Icons.search_rounded, size: 21),
                      ),
                      IconButton(
                        tooltip: 'Theme',
                        onPressed: () => showKallahThemePicker(context),
                        icon: const Icon(Icons.palette_outlined, size: 20),
                      ),
                      IconButton(
                        tooltip: 'Notifications',
                        onPressed: openNotifications,
                        icon: Badge(
                          isLabelVisible: session.unreadNotificationCount > 0,
                          label: Text(
                            '${session.unreadNotificationCount}',
                            style: const TextStyle(fontSize: 9),
                          ),
                          child: const Icon(
                            Icons.notifications_none_rounded,
                            size: 21,
                          ),
                        ),
                      ),
                    ],
                  ),
            body: isDesktop
                ? Row(
                    children: [
                      if (!workspaceFullscreen)
                        DesktopSidebarRail(
                          onOpenLauncher: openLauncher,
                          onOpenNotifications: openNotifications,
                          onBrandTapForSecretAccess: onBrandTapForSecretAccess,
                          onExitRequested: onExitRequested,
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            if (!workspaceFullscreen)
                              WorkspaceTabBar(
                                onOpenLauncher: openLauncher,
                                onOpenNotifications: openNotifications,
                              ),
                            Expanded(child: moduleBody),
                          ],
                        ),
                      ),
                    ],
                  )
                : moduleBody,
            bottomNavigationBar: isDesktop || workspaceFullscreen
                ? null
                : MobileBottomNav(
                    onOpenDrawer: () => scaffoldKey.currentState?.openDrawer(),
                  ),
          ),
        ),
      ),
    );
  }
}
