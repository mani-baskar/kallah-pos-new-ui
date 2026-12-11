import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../assets/assets_service.dart';
import '../branches/branches_service.dart';
import '../cash/cash_service.dart';
import '../credit_dues/credit_dues_service.dart';
import '../customers/customers_service.dart';
import '../employees/employees_service.dart';
import '../expenses/expenses_service.dart';
import '../inventory/inventory_service.dart';
import '../orders/orders_service.dart';
import '../purchase/purchase_service.dart';
import '../reports/reports_service.dart';
import '../returns/returns_service.dart';
import '../sales/sales_service.dart';
import '../suppliers/suppliers_service.dart';
import 'dashboard_service.dart';

/// A shortcut routes to its owning module, except the explicitly supported
/// Cash Register entry point. Business operations remain owner-owned.
class DashboardQuickAction {
  const DashboardQuickAction({
    required this.id,
    required this.moduleId,
    required this.functionKey,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String id;
  final String moduleId;
  final String functionKey;
  final String title;
  final String subtitle;
  final IconData icon;
}

class DashboardQuickAccessPage extends StatefulWidget {
  const DashboardQuickAccessPage({
    super.key,
    required this.database,
    required this.controller,
    required this.onAction,
  });

  final AppDatabase database;
  final ControllingEngine? controller;
  final void Function(String moduleId, String actionId) onAction;

  @override
  State<DashboardQuickAccessPage> createState() =>
      _DashboardQuickAccessPageState();
}

class _DashboardQuickAccessPageState extends State<DashboardQuickAccessPage> {
  static const _catalog = <DashboardQuickAction>[
    DashboardQuickAction(
      id: 'sales.open',
      moduleId: 'sales',
      functionKey: SalesFunctionKeys.overviewOpen,
      title: 'Sales & Billing',
      subtitle: 'Open sales workspace',
      icon: Icons.point_of_sale_rounded,
    ),
    DashboardQuickAction(
      id: 'orders.open',
      moduleId: 'orders',
      functionKey: OrdersFunctionKeys.overviewOpen,
      title: 'Orders',
      subtitle: 'Open order workspace',
      icon: Icons.shopping_bag_outlined,
    ),
    DashboardQuickAction(
      id: 'inventory.open',
      moduleId: 'inventory',
      functionKey: InventoryFunctionKeys.overviewOpen,
      title: 'Inventory',
      subtitle: 'Open stock workspace',
      icon: Icons.inventory_2_outlined,
    ),
    DashboardQuickAction(
      id: 'cash.open_register',
      moduleId: 'cash',
      functionKey: CashFunctionKeys.openRegister,
      title: 'Open Cash Drawer',
      subtitle: 'Start or view the register',
      icon: Icons.account_balance_wallet_outlined,
    ),
    DashboardQuickAction(
      id: 'customers.open',
      moduleId: 'customers',
      functionKey: CustomersFunctionKeys.overviewLanding,
      title: 'Customers',
      subtitle: 'Open customer directory',
      icon: Icons.people_alt_outlined,
    ),
    DashboardQuickAction(
      id: 'suppliers.open',
      moduleId: 'suppliers',
      functionKey: SuppliersFunctionKeys.overviewOpen,
      title: 'Suppliers',
      subtitle: 'Open supplier workspace',
      icon: Icons.local_shipping_outlined,
    ),
    DashboardQuickAction(
      id: 'purchase.open',
      moduleId: 'purchase',
      functionKey: PurchaseFunctionKeys.overviewOpen,
      title: 'Purchase',
      subtitle: 'Open purchase workspace',
      icon: Icons.shopping_cart_outlined,
    ),
    DashboardQuickAction(
      id: 'credit.open',
      moduleId: 'credit_dues',
      functionKey: CreditDuesFunctionKeys.overviewOpen,
      title: 'Credit & Dues',
      subtitle: 'Open due management',
      icon: Icons.credit_card_outlined,
    ),
    DashboardQuickAction(
      id: 'expenses.open',
      moduleId: 'expenses',
      functionKey: ExpensesFunctionKeys.overviewOpen,
      title: 'Expenses',
      subtitle: 'Open expense workspace',
      icon: Icons.receipt_long_outlined,
    ),
    DashboardQuickAction(
      id: 'returns.open',
      moduleId: 'returns',
      functionKey: ReturnsFunctionKeys.overviewOpen,
      title: 'Returns',
      subtitle: 'Open returns workspace',
      icon: Icons.assignment_return_outlined,
    ),
    DashboardQuickAction(
      id: 'employees.open',
      moduleId: 'employees',
      functionKey: EmployeesFunctionKeys.branchStaffCount,
      title: 'Employees',
      subtitle: 'Open branch staff workspace',
      icon: Icons.badge_outlined,
    ),
    DashboardQuickAction(
      id: 'assets.open',
      moduleId: 'assets',
      functionKey: AssetsFunctionKeys.overviewOpen,
      title: 'Assets',
      subtitle: 'Open asset workspace',
      icon: Icons.build_outlined,
    ),
    DashboardQuickAction(
      id: 'branches.transfers',
      moduleId: 'branches',
      functionKey: BranchesFunctionKeys.inboundInbox,
      title: 'Stock Transfers',
      subtitle: 'View addressed transfers only',
      icon: Icons.swap_horiz_rounded,
    ),
    DashboardQuickAction(
      id: 'reports.open',
      moduleId: 'reports',
      functionKey: ReportsFunctionKeys.overviewOpen,
      title: 'Reports & Analytics',
      subtitle: 'View P&L & branch analytics',
      icon: Icons.analytics_outlined,
    ),
  ];

  static const _defaultIds = <String>[
    'sales.open',
    'orders.open',
    'cash.open_register',
    'inventory.open',
    'credit.open',
    'expenses.open',
  ];

  final AppDataProvider _provider = AppDataProvider.shared;
  Map<String, Object?> get _scope => <String, Object?>{
    'branch_uid': widget.database.branchUid ?? '',
    'user_uid': widget.database.userId?.toString() ?? '',
  };
  final TextEditingController _search = TextEditingController();
  List<DashboardQuickAction> _available = const [];
  List<String> _selectedIds = const [];
  String _style = 'grid';
  String _branchName = '';
  bool _loading = true;
  bool _editing = false;
  bool _saving = false;
  StreamSubscription<void>? _catalogSubscription;

  @override
  void initState() {
    super.initState();
    _catalogSubscription =
        AppDataProvider.shared.catalogChanges.listen((_) => _load());
    _load();
  }

  @override
  void didUpdateWidget(covariant DashboardQuickAccessPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.database.branchUid != widget.database.branchUid ||
        oldWidget.database.userId != widget.database.userId) {
      _load();
    }
  }

  @override
  void dispose() {
    _catalogSubscription?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final dashboardPolicy = await DashboardService(
        widget.database,
        controller: widget.controller,
      ).loadAuthorizedPolicy();
      final canApplyVisibility =
          dashboardPolicy.can(DashboardFunctionKeys.applyFeatureVisibility);

      final moduleRows =
          await _provider.read('modules') as List<Map<String, dynamic>>;
      final enabledModules = <String>{
        for (final row in moduleRows)
          if (row['status'] == 'enable') (row['id']?.toString() ?? ''),
      };
      final moduleIds = canApplyVisibility
          ? _catalog
              .map((action) => action.moduleId)
              .where(enabledModules.contains)
              .toSet()
          : const <String>{};
      final policies = <String, ModulePolicySnapshot>{};
      await Future.wait([
        for (final moduleId in moduleIds)
          () async {
            try {
              policies[moduleId] = await ModuleFoundation(
                widget.database,
                moduleCode: moduleId,
                controller: widget.controller,
              ).loadPolicy();
            } catch (_) {
              // A missing or invalid local policy must not expose a shortcut.
            }
          }(),
      ]);

      final branchUid = widget.database.branchUid;
      final permitted = <DashboardQuickAction>[
        if (canApplyVisibility)
          for (final action in _catalog)
            if (policies[action.moduleId] != null)
              if (policies[action.moduleId]!.branchId > 0 &&
                  policies[action.moduleId]!.branchUid == branchUid &&
                  policies[action.moduleId]!.moduleEnabled &&
                  !policies[action.moduleId]!.deviceLocked &&
                  policies[action.moduleId]!.accessError == null &&
                  policies[action.moduleId]!.can(action.functionKey))
                action,
      ];

      final saved =
          await _provider.read('ui.dashboard.quick_access', params: _scope);
      final savedStyle = await _provider.read(
        'ui.dashboard.quick_access_style',
        params: _scope,
      );
      final allowedIds = permitted.map((action) => action.id).toSet();
      final savedIds = saved is List<String>
          ? saved.where(allowedIds.contains).toSet().toList()
          : null;
      final selected = savedIds ??
          _defaultIds.where(allowedIds.contains).toList(growable: false);
      String? branch = dashboardPolicy.branchName.trim().isNotEmpty
          ? dashboardPolicy.branchName
          : null;
      if (branch == null) {
        for (final policy in policies.values) {
          if (policy.branchName.trim().isNotEmpty) {
            branch = policy.branchName;
            break;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _available = permitted;
        _selectedIds = List<String>.of(selected);
        _style = savedStyle is String &&
                const {'grid', 'large_cards', 'compact'}.contains(savedStyle)
            ? savedStyle
            : 'grid';
        _branchName = branch ?? '';
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showMessage('Unable to load Quick Access: $error');
    }
  }

  Future<void> _saveLayout() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _provider.write(
        'ui.dashboard.quick_access',
        data: List<String>.of(_selectedIds),
        params: _scope,
      );
      await _provider.write('ui.dashboard.quick_access_style', data: _style, params: _scope);
    } catch (error) {
      _showMessage('Unable to save this layout: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetLayout() async {
    if (_saving) return;
    setState(() {
      _selectedIds = _defaultIds
          .where((id) => _available.any((action) => action.id == id))
          .toList();
      _style = 'grid';
    });
    await _saveLayout();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  DashboardQuickAction? _action(String id) {
    for (final action in _available) {
      if (action.id == id) return action;
    }
    return null;
  }

  void _openAction(DashboardQuickAction action) {
    widget.onAction(action.moduleId, action.id);
  }

  void _moveAction(String sourceId, String targetId) {
    final from = _selectedIds.indexOf(sourceId);
    final to = _selectedIds.indexOf(targetId);
    if (from < 0 || to < 0 || from == to) return;
    setState(() {
      final moved = _selectedIds.removeAt(from);
      _selectedIds.insert(to, moved);
    });
    _saveLayout();
  }

  void _addAction(String id) {
    if (_selectedIds.contains(id) || _selectedIds.length >= 12) return;
    setState(() => _selectedIds.add(id));
    _saveLayout();
  }

  void _removeAction(String id) {
    setState(() => _selectedIds.remove(id));
    _saveLayout();
  }

  void _setStyle(String style) {
    if (!const {'grid', 'large_cards', 'compact'}.contains(style)) return;
    setState(() => _style = style);
    _saveLayout();
  }

  Widget _actionTile(
    BuildContext context,
    DashboardQuickAction action, {
    required int index,
    bool highlighted = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final accent = switch (index % 3) {
      0 => scheme.primary,
      1 => scheme.tertiary,
      _ => scheme.secondary,
    };
    final large = _style == 'large_cards';
    final compact = _style == 'compact';
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: ValueKey('dashboard-quick-${action.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: _editing ? null : () => _openAction(action),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.all(compact ? 10 : 12),
          decoration: BoxDecoration(
            color: highlighted
                ? accent.withValues(alpha: 0.10)
                : scheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: highlighted
                  ? accent.withValues(alpha: 0.75)
                  : scheme.outlineVariant.withValues(alpha: 0.8),
              width: highlighted ? 1.7 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.035),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Stack(
            children: [
              Column(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: large ? 50 : (compact ? 38 : 42),
                    height: large ? 50 : (compact ? 38 : 42),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      action.icon,
                      color: accent,
                      size: large ? 27 : (compact ? 21 : 23),
                    ),
                  ),
                  SizedBox(height: compact ? 6 : 8),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          action.title,
                          maxLines: compact ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 11 : 12,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(height: 3),
                          Text(
                            action.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.2,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (_editing)
                Positioned(
                  right: -8,
                  top: -8,
                  child: IconButton(
                    tooltip: 'Remove ${action.title}',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _removeAction(action.id),
                    icon: Icon(
                      Icons.remove_circle,
                      color: scheme.error,
                      size: 21,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionTile(BuildContext context, String id, int index) {
    final action = _action(id);
    if (action == null) return const SizedBox.shrink();
    final tile = _actionTile(context, action, index: index);
    if (!_editing) return tile;
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != action.id,
      onAcceptWithDetails: (details) =>
          _moveAction(details.data, action.id),
      builder: (context, candidates, _) => LongPressDraggable<String>(
        data: action.id,
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: 126,
            height: 126,
            child: _actionTile(context, action, index: index),
          ),
        ),
        childWhenDragging: Opacity(
          opacity: 0.28,
          child: tile,
        ),
        child: candidates.isEmpty
            ? tile
            : _actionTile(
                context,
                action,
                index: index,
                highlighted: true,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final scheme = Theme.of(context).colorScheme;
    final query = _search.text.trim().toLowerCase();
    final availableToAdd = _available
        .where((action) => !_selectedIds.contains(action.id))
        .where((action) =>
            query.isEmpty ||
            action.title.toLowerCase().contains(query) ||
            action.subtitle.toLowerCase().contains(query))
        .toList(growable: false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1100
            ? 6
            : constraints.maxWidth >= 850
                ? 5
                : constraints.maxWidth >= 600
                    ? 4
                    : constraints.maxWidth >= 360
                        ? 3
                        : 2;
        final tileHeight = _style == 'large_cards'
            ? 162.0
            : _style == 'compact'
                ? 100.0
                : 136.0;
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            key: const ValueKey('dashboard-quick-access-list'),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(17),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primary.withValues(alpha: 0.13),
                      scheme.tertiary.withValues(alpha: 0.07),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.15),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        Icons.bolt_rounded,
                        color: scheme.primary,
                        size: 29,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick Access',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _branchName.isEmpty
                                ? 'Your frequently used functions'
                                : '$_branchName · Your frequently used functions',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Refresh Quick Access',
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  const Text(
                    'Your shortcuts',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 6,
                    children: [
                      PopupMenuButton<String>(
                        tooltip: 'Shortcut display style',
                        initialValue: _style,
                        onSelected: _setStyle,
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'grid',
                            child: Text('Icon & Label Grid'),
                          ),
                          PopupMenuItem(
                            value: 'large_cards',
                            child: Text('Large Cards'),
                          ),
                          PopupMenuItem(
                            value: 'compact',
                            child: Text('Compact Grid'),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.grid_view_rounded,
                                size: 18,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Layout',
                                style: TextStyle(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Icon(Icons.arrow_drop_down, color: scheme.primary),
                            ],
                          ),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving
                            ? null
                            : () async {
                                if (_editing) await _saveLayout();
                                if (mounted) setState(() => _editing = !_editing);
                              },
                        icon: Icon(
                          _editing ? Icons.check_rounded : Icons.tune_rounded,
                        ),
                        label: Text(_editing ? 'Done' : 'Customize'),
                      ),
                    ],
                  ),
                ],
              ),
              if (_editing) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Long-press and drag to rearrange. Use minus to remove.',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _saving ? null : _resetLayout,
                      icon: const Icon(Icons.restart_alt_rounded, size: 17),
                      label: const Text('Reset'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              if (_selectedIds.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: const Text(
                    'No shortcuts selected. Choose Customize and add the functions you use most.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _selectedIds.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 9,
                    crossAxisSpacing: 9,
                    mainAxisExtent: tileHeight,
                  ),
                  itemBuilder: (context, index) =>
                      _buildActionTile(context, _selectedIds[index], index),
                ),
              if (_editing) ...[
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Add shortcuts',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '${_selectedIds.length}/12',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'Search available functions',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                if (availableToAdd.isEmpty)
                  Text(
                    'No more permitted shortcuts are available.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  )
                else
                  for (final action in availableToAdd)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: scheme.primary.withValues(alpha: 0.10),
                        child: Icon(action.icon, color: scheme.primary),
                      ),
                      title: Text(
                        action.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(action.subtitle),
                      trailing: IconButton.filledTonal(
                        tooltip: 'Add ${action.title}',
                        onPressed: _selectedIds.length >= 12
                            ? null
                            : () => _addAction(action.id),
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ),
              ],
              const SizedBox(height: 18),
            ],
          ),
        );
      },
    );
  }
}
