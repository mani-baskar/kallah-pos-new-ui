import 'package:flutter/foundation.dart';

/// Maps Work 1's server-verified device role codes (`owner`, `manager`,
/// `senior_employee`, `employee`) to clean strongly-typed RBAC roles.
enum KallahUserRole {
  owner('owner', 'Owner', 'Full branch control, RBAC policy, financials & settings'),
  manager('manager', 'Manager / Supervisor', 'Operations, inventory, approvals, staff & reports'),
  seniorEmployee('senior_employee', 'Senior Cashier', 'Billing, orders, customers, returns & cash drawer'),
  employee('employee', 'Staff / Counter', 'POS billing, live orders & day-to-day floor tasks');

  const KallahUserRole(this.code, this.label, this.summary);

  final String code;
  final String label;
  final String summary;

  static KallahUserRole fromCode(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'owner' || 'admin' => KallahUserRole.owner,
      'manager' || 'supervisor' => KallahUserRole.manager,
      'senior_employee' || 'cashier' => KallahUserRole.seniorEmployee,
      'employee' || 'kitchen' || 'staff' => KallahUserRole.employee,
      _ => KallahUserRole.owner,
    };
  }
}

/// Granular feature/action permissions enforced across every POS module.
enum KallahFeaturePermission {
  manageRbacPolicy('manageRbacPolicy', 'Manage Role & Access Policy'),
  viewProfitMargins('viewProfitMargins', 'View Profit & Cost Margins'),
  applyDiscounts('applyDiscounts', 'Apply Bill Discounts'),
  voidOrRefundBill('voidOrRefundBill', 'Void Bills & Approve Refunds'),
  editInventoryStock('editInventoryStock', 'Edit Stock Counts & Adjustments'),
  manageCashDrawer('manageCashDrawer', 'Open/Close Cash Register & Handover'),
  approveExpenses('approveExpenses', 'Approve Expenses & Budgets'),
  exportReports('exportReports', 'Export Excel, CSV & PDF Reports'),
  managePrintersAndSync('managePrintersAndSync', 'Configure Printers, Backup & Sync');

  const KallahFeaturePermission(this.id, this.label);

  final String id;
  final String label;
}

@immutable
class RoleAccessPolicy {
  const RoleAccessPolicy({
    required this.modules,
    required this.features,
  });

  /// Module ID -> allowed (e.g. `'sales': true`, `'administration': false`).
  final Map<String, bool> modules;

  /// Feature permission -> allowed.
  final Map<KallahFeaturePermission, bool> features;

  bool canViewModule(String moduleId) => modules[moduleId] ?? false;

  bool canUseFeature(KallahFeaturePermission permission) =>
      features[permission] ?? false;

  RoleAccessPolicy copyWith({
    Map<String, bool>? modules,
    Map<KallahFeaturePermission, bool>? features,
  }) {
    return RoleAccessPolicy(
      modules: modules ?? this.modules,
      features: features ?? this.features,
    );
  }

  Map<String, dynamic> toJson() => {
    'modules': modules,
    'features': {for (final e in features.entries) e.key.id: e.value},
  };

  factory RoleAccessPolicy.fromJson(
    Map<String, dynamic>? json, {
    required RoleAccessPolicy fallback,
  }) {
    if (json == null) return fallback;
    final rawMods = json['modules'];
    final rawFeats = json['features'];
    final mergedModules = Map<String, bool>.from(fallback.modules);
    if (rawMods is Map) {
      for (final entry in rawMods.entries) {
        if (entry.value is bool) {
          mergedModules[entry.key.toString()] = entry.value as bool;
        }
      }
    }
    final mergedFeatures = Map<KallahFeaturePermission, bool>.from(fallback.features);
    if (rawFeats is Map) {
      for (final perm in KallahFeaturePermission.values) {
        final v = rawFeats[perm.id];
        if (v is bool) mergedFeatures[perm] = v;
      }
    }
    return RoleAccessPolicy(modules: mergedModules, features: mergedFeatures);
  }
}

/// Default RBAC matrix covering all 16 Work 1 POS modules across all 4 roles.
Map<KallahUserRole, RoleAccessPolicy> buildDefaultRbacMatrix() {
  const allModulesTrue = <String, bool>{
    'dashboard': true,
    'inventory': true,
    'sales': true,
    'orders': true,
    'purchase': true,
    'returns': true,
    'cash': true,
    'expenses': true,
    'credit_dues': true,
    'customers': true,
    'suppliers': true,
    'employees': true,
    'branches': true,
    'assets': true,
    'reports': true,
    'administration': true,
  };

  return {
    KallahUserRole.owner: RoleAccessPolicy(
      modules: Map<String, bool>.from(allModulesTrue),
      features: {for (final p in KallahFeaturePermission.values) p: true},
    ),
    KallahUserRole.manager: const RoleAccessPolicy(
      modules: {
        'dashboard': true,
        'inventory': true,
        'sales': true,
        'orders': true,
        'purchase': true,
        'returns': true,
        'cash': true,
        'expenses': true,
        'credit_dues': true,
        'customers': true,
        'suppliers': true,
        'employees': true,
        'branches': true,
        'assets': true,
        'reports': true,
        'administration': true,
      },
      features: {
        KallahFeaturePermission.manageRbacPolicy: false,
        KallahFeaturePermission.viewProfitMargins: true,
        KallahFeaturePermission.applyDiscounts: true,
        KallahFeaturePermission.voidOrRefundBill: true,
        KallahFeaturePermission.editInventoryStock: true,
        KallahFeaturePermission.manageCashDrawer: true,
        KallahFeaturePermission.approveExpenses: true,
        KallahFeaturePermission.exportReports: true,
        KallahFeaturePermission.managePrintersAndSync: true,
      },
    ),
    KallahUserRole.seniorEmployee: const RoleAccessPolicy(
      modules: {
        'dashboard': true,
        'inventory': true,
        'sales': true,
        'orders': true,
        'purchase': false,
        'returns': true,
        'cash': true,
        'expenses': false,
        'credit_dues': true,
        'customers': true,
        'suppliers': false,
        'employees': false,
        'branches': false,
        'assets': false,
        'reports': false,
        'administration': false,
      },
      features: {
        KallahFeaturePermission.manageRbacPolicy: false,
        KallahFeaturePermission.viewProfitMargins: false,
        KallahFeaturePermission.applyDiscounts: true,
        KallahFeaturePermission.voidOrRefundBill: true,
        KallahFeaturePermission.editInventoryStock: false,
        KallahFeaturePermission.manageCashDrawer: true,
        KallahFeaturePermission.approveExpenses: false,
        KallahFeaturePermission.exportReports: false,
        KallahFeaturePermission.managePrintersAndSync: false,
      },
    ),
    KallahUserRole.employee: const RoleAccessPolicy(
      modules: {
        'dashboard': true,
        'inventory': false,
        'sales': true,
        'orders': true,
        'purchase': false,
        'returns': false,
        'cash': false,
        'expenses': false,
        'credit_dues': false,
        'customers': true,
        'suppliers': false,
        'employees': false,
        'branches': false,
        'assets': false,
        'reports': false,
        'administration': false,
      },
      features: {
        KallahFeaturePermission.manageRbacPolicy: false,
        KallahFeaturePermission.viewProfitMargins: false,
        KallahFeaturePermission.applyDiscounts: false,
        KallahFeaturePermission.voidOrRefundBill: false,
        KallahFeaturePermission.editInventoryStock: false,
        KallahFeaturePermission.manageCashDrawer: false,
        KallahFeaturePermission.approveExpenses: false,
        KallahFeaturePermission.exportReports: false,
        KallahFeaturePermission.managePrintersAndSync: false,
      },
    ),
  };
}
