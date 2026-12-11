import 'package:flutter/material.dart';

/// Four clean organizational groups matching Work 1 & Work 2's navigation rhythm.
enum PosModuleGroup {
  yourShop('YOUR SHOP', 'Your Shop'),
  dailyOperations('DAILY OPERATIONS', 'Daily Operations'),
  peopleAndPartners('PEOPLE & PARTNERS', 'People & Partners'),
  businessManagement('BUSINESS MANAGEMENT', 'Business Management');

  const PosModuleGroup(this.storageKey, this.label);

  final String storageKey;
  final String label;
}

@immutable
class PosModuleDefinition {
  const PosModuleDefinition({
    required this.id,
    required this.order,
    required this.title,
    required this.shortTitle,
    required this.group,
    required this.description,
    required this.icon,
    this.shortcutHint,
  });

  final String id;
  final int order;
  final String title;
  final String shortTitle;
  final PosModuleGroup group;
  final String description;
  final IconData icon;
  final String? shortcutHint;
}

/// Single source of truth for all 16 KALLAH POS operational modules.
/// Both Windows Desktop Sidebar / Multi-Tab Workspace and Android Bottom Nav /
/// Drawer derive from this registry, filtered dynamically by SQLite catalog
/// toggles and RBAC role policies.
const List<PosModuleDefinition> kallahModules = [
  // YOUR SHOP
  PosModuleDefinition(
    id: 'dashboard',
    order: 1,
    title: 'Dashboard',
    shortTitle: 'Home',
    group: PosModuleGroup.yourShop,
    description: 'Branch pulse, KPIs, biometric privacy guard, profit & quick actions',
    icon: Icons.dashboard_outlined,
  ),
  PosModuleDefinition(
    id: 'sales',
    order: 2,
    title: 'Sales & Billing',
    shortTitle: 'Billing',
    group: PosModuleGroup.yourShop,
    description: 'Fast POS checkout, quotations, held & recurring bills, payments',
    icon: Icons.point_of_sale_outlined,
    shortcutHint: 'F2',
  ),
  PosModuleDefinition(
    id: 'orders',
    order: 3,
    title: 'Orders & Tables',
    shortTitle: 'Orders',
    group: PosModuleGroup.yourShop,
    description: 'Floor tables, live orders, Kitchen KOT tickets & billing handoff',
    icon: Icons.restaurant_menu_outlined,
  ),
  PosModuleDefinition(
    id: 'inventory',
    order: 4,
    title: 'Inventory & Stock',
    shortTitle: 'Stock',
    group: PosModuleGroup.yourShop,
    description: 'Products, categories, unit conversions, stock counts & reorder alerts',
    icon: Icons.inventory_2_outlined,
  ),

  // DAILY OPERATIONS
  PosModuleDefinition(
    id: 'purchase',
    order: 5,
    title: 'Purchase',
    shortTitle: 'Purchase',
    group: PosModuleGroup.dailyOperations,
    description: 'Purchase orders, goods receiving (GRN), supplier bills & approvals',
    icon: Icons.shopping_bag_outlined,
  ),
  PosModuleDefinition(
    id: 'returns',
    order: 6,
    title: 'Returns & Refunds',
    shortTitle: 'Returns',
    group: PosModuleGroup.dailyOperations,
    description: 'Customer returns, exchanges, refunds & damaged stock tracking',
    icon: Icons.assignment_return_outlined,
  ),
  PosModuleDefinition(
    id: 'cash',
    order: 7,
    title: 'Cash Register',
    shortTitle: 'Cash',
    group: PosModuleGroup.dailyOperations,
    description: 'Drawer sessions, pay-in/pay-out, shift handovers & cash variance',
    icon: Icons.account_balance_wallet_outlined,
  ),
  PosModuleDefinition(
    id: 'expenses',
    order: 8,
    title: 'Expenses',
    shortTitle: 'Expenses',
    group: PosModuleGroup.dailyOperations,
    description: 'Operating expenses, budgets, scheduled bills & staff claims',
    icon: Icons.receipt_long_outlined,
  ),

  // PEOPLE & PARTNERS
  PosModuleDefinition(
    id: 'customers',
    order: 9,
    title: 'Customers',
    shortTitle: 'Customers',
    group: PosModuleGroup.peopleAndPartners,
    description: 'Customer directory, groups, loyalty rewards & feedback history',
    icon: Icons.people_outline_rounded,
  ),
  PosModuleDefinition(
    id: 'credit_dues',
    order: 10,
    title: 'Credit & Dues',
    shortTitle: 'Dues',
    group: PosModuleGroup.peopleAndPartners,
    description: 'Receivables, payables, aging buckets, collections & credit limits',
    icon: Icons.credit_score_outlined,
  ),
  PosModuleDefinition(
    id: 'suppliers',
    order: 11,
    title: 'Suppliers',
    shortTitle: 'Suppliers',
    group: PosModuleGroup.peopleAndPartners,
    description: 'Vendor directory, catalog pricing, RFQs & payables ledger',
    icon: Icons.local_shipping_outlined,
  ),
  PosModuleDefinition(
    id: 'employees',
    order: 12,
    title: 'Employees',
    shortTitle: 'Staff',
    group: PosModuleGroup.peopleAndPartners,
    description: 'Staff directory, attendance punches, leaves, targets & payroll',
    icon: Icons.badge_outlined,
  ),

  // BUSINESS MANAGEMENT
  PosModuleDefinition(
    id: 'reports',
    order: 13,
    title: 'Reports & Analytics',
    shortTitle: 'Reports',
    group: PosModuleGroup.businessManagement,
    description: 'Sales, GST/tax, stock valuation, profit summaries & exports',
    icon: Icons.bar_chart_rounded,
  ),
  PosModuleDefinition(
    id: 'branches',
    order: 14,
    title: 'Branches',
    shortTitle: 'Branches',
    group: PosModuleGroup.businessManagement,
    description: 'Multi-branch readiness, stock transfers & branch configurations',
    icon: Icons.storefront_outlined,
  ),
  PosModuleDefinition(
    id: 'assets',
    order: 15,
    title: 'Assets',
    shortTitle: 'Assets',
    group: PosModuleGroup.businessManagement,
    description: 'Equipment registry, service jobs, AMC agreements & upkeep',
    icon: Icons.handyman_outlined,
  ),
  PosModuleDefinition(
    id: 'administration',
    order: 16,
    title: 'Administration',
    shortTitle: 'Admin',
    group: PosModuleGroup.businessManagement,
    description: 'Business settings, RBAC security, printer setup, backup & sync',
    icon: Icons.settings_outlined,
  ),
];

PosModuleDefinition? findKallahModule(String id) {
  for (final mod in kallahModules) {
    if (mod.id == id) return mod;
  }
  return null;
}

const List<String> kDefaultMobileShortcuts = [
  'dashboard',
  'sales',
  'inventory',
  'customers',
];
