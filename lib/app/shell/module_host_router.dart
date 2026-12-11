import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/security/rbac_controller.dart';
import '../../core/widgets/pos_design_primitives.dart';
import '../../features/administration/administration_page.dart';
import '../../features/assets/assets_page.dart';
import '../../features/branches/branches_page.dart';
import '../../features/cash/cash_page.dart';
import '../../features/credit_dues/credit_dues_page.dart';
import '../../features/customers/customers_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/employees/employees_page.dart';
import '../../features/expenses/expenses_page.dart';
import '../../features/inventory/inventory_page.dart';
import '../../features/orders/orders_page.dart';
import '../../features/purchase/purchase_page.dart';
import '../../features/reports/reports_page.dart';
import '../../features/returns/returns_page.dart';
import '../../features/sales/sales_page.dart';
import '../../features/suppliers/suppliers_page.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';
import 'workspace_tabs_controller.dart';

/// Mounts active POS modules with RBAC enforcement and preserves tab state
/// across Windows multi-tab switches via `IndexedStack`.
class ModuleHostRouter extends ConsumerWidget {
  const ModuleHostRouter({
    super.key,
    required this.skipActivation,
    required this.workspaceFullscreen,
    required this.onWorkspaceFullscreenChanged,
    required this.onPrivacyRequest,
    required this.onPrivacyLock,
    required this.onDashboardQuickAction,
    required this.onRequestSecretAccess,
    required this.onInstallUpdate,
  });

  final bool skipActivation;
  final bool workspaceFullscreen;
  final ValueChanged<bool> onWorkspaceFullscreenChanged;
  final Future<bool> Function() onPrivacyRequest;
  final VoidCallback onPrivacyLock;
  final void Function(String moduleId, String actionId) onDashboardQuickAction;
  final VoidCallback onRequestSecretAccess;
  final Future<void> Function(SystemNotice notice) onInstallUpdate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final rbac = ref.watch(rbacControllerProvider);
    final session = ref.watch(appSessionProvider);

    final openTabs = tabs.openTabs
        .where(
          (id) =>
              rbac.canViewModule(id) && session.isModuleEnabledInCatalog(id),
        )
        .toList(growable: false);

    if (openTabs.isEmpty) {
      return const PosEmptyErrorState(
        icon: Icons.lock_outline_rounded,
        title: 'No Modules Assigned',
        message:
            'Your current role does not have access to any active modules. Contact your store Owner to update RBAC access.',
      );
    }

    final activeIndex = openTabs.indexOf(tabs.activeModuleId);
    final safeIndex = activeIndex < 0 ? 0 : activeIndex;

    return IndexedStack(
      index: safeIndex,
      children: [
        for (final moduleId in openTabs)
          KeyedSubtree(
            key: ValueKey('pos-module-$moduleId'),
            child: _buildModuleScreen(context, ref, moduleId, session, tabs),
          ),
      ],
    );
  }

  Widget _buildModuleScreen(
    BuildContext context,
    WidgetRef ref,
    String moduleId,
    KallahRuntimeSession session,
    WorkspaceTabsState tabs,
  ) {
    final db = session.database;
    final controller = session.controller;

    if (moduleId == 'dashboard') {
      if (skipActivation && db == null) {
        return DashboardPage.testing(
          privacyUnlocked: session.dashboardPrivacyUnlocked,
          privacyAuthenticating: session.dashboardPrivacyAuthenticating,
          onPrivacyRequest: onPrivacyRequest,
          onPrivacyLock: onPrivacyLock,
          onQuickAction: onDashboardQuickAction,
        );
      }
      return DashboardPage(
        database: db,
        controller: controller,
        privacyUnlocked: session.dashboardPrivacyUnlocked,
        privacyAuthenticating: session.dashboardPrivacyAuthenticating,
        onPrivacyRequest: onPrivacyRequest,
        onPrivacyLock: onPrivacyLock,
        onQuickAction: onDashboardQuickAction,
      );
    }

    if (db == null) {
      final def = findKallahModule(moduleId);
      return PosEmptyErrorState(
        icon: def?.icon ?? Icons.hourglass_empty_rounded,
        title: def?.title ?? 'Initializing Workspace',
        message: 'Connecting to encrypted local database...',
      );
    }

    return switch (moduleId) {
      'administration' => AdministrationPage(
        database: db,
        api: session.activationService,
        controller: controller,
        notices: session.systemNotices,
        appVersion: session.appVersion,
        onRequestRecovery: onRequestSecretAccess,
        onInstallUpdate: onInstallUpdate,
      ),
      'inventory' => InventoryPage(database: db, controller: controller),
      'sales' => SalesPage(
        database: db,
        controller: controller,
        isFullscreen: workspaceFullscreen,
        onFullscreenChanged: onWorkspaceFullscreenChanged,
      ),
      'orders' => OrdersPage(database: db, controller: controller),
      'customers' || 'people' => CustomersPage(
        database: db,
        controller: controller,
      ),
      'suppliers' => SuppliersPage(database: db, controller: controller),
      'purchase' => PurchasePage(database: db, controller: controller),
      'returns' => ReturnsPage(database: db, controller: controller),
      'cash' => CashPage(
        database: db,
        controller: controller,
        initialAction: tabs.pendingActionByModule['cash'],
        onInitialActionHandled: () => ref
            .read(workspaceTabsControllerProvider.notifier)
            .consumePendingAction('cash'),
      ),
      'credit_dues' || 'credit' => CreditDuesPage(
        database: db,
        controller: controller,
      ),
      'expenses' => ExpensesPage(database: db, controller: controller),
      'employees' => EmployeesPage(database: db, controller: controller),
      'branches' => BranchesPage(database: db, controller: controller),
      'assets' => AssetsPage(database: db, controller: controller),
      'reports' => ReportsPage(database: db, controller: controller),
      _ => PosEmptyErrorState(
        icon: Icons.extension_outlined,
        title: findKallahModule(moduleId)?.title ?? moduleId,
        message: 'This module is not configured in the current workspace.',
      ),
    };
  }
}
