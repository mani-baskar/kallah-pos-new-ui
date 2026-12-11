import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'orders_history_page.dart';
import 'orders_kitchen_page.dart';
import 'orders_live_orders_page.dart';
import 'orders_management_page.dart';
import 'orders_new_order_page.dart';
import 'orders_overview_page.dart';
import 'orders_service.dart';
import 'orders_tables_page.dart';

/// Orders has one entry point; the application's existing shell owns the menu.
class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  late final OrdersService _service = OrdersService(
    widget.database,
    controller: widget.controller,
  );
  late Future<OrdersSnapshot> _snapshot = _service.load();
  OrdersSnapshot? _lastData;
  String _selected = 'overview';
  int? _editingId;
  int? _editingVersion;
  int? _editingTable;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'new',
      title: 'New Order',
      icon: Icons.add_shopping_cart_outlined,
    ),
    UiItem(
      id: 'live',
      title: 'Live Orders',
      icon: Icons.receipt_long_outlined,
    ),
    UiItem(
      id: 'tables',
      title: 'Tables & Seating',
      icon: Icons.table_restaurant_outlined,
    ),
    UiItem(
      id: 'kitchen',
      title: 'Kitchen / KOT',
      icon: Icons.soup_kitchen_outlined,
    ),
    UiItem(
      id: 'management',
      title: 'Order Management',
      icon: Icons.swap_horiz_outlined,
    ),
    UiItem(id: 'history', title: 'Order History', icon: Icons.history_outlined),
  ];
  List<UiItem<void>> _ordered = List<UiItem<void>>.of(_tabs);
  StreamSubscription<void>? _catalogSubscription;

  @override
  void initState() {
    super.initState();
    _catalogSubscription =
        AppDataProvider.shared.catalogChanges.listen((_) => _refresh());
    _loadOrder();
  }

  @override
  void dispose() {
    _catalogSubscription?.cancel();
    super.dispose();
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
        for (final tab in _ordered)
          if (_tabAllowed(p, tab.id)) tab,
      ];

  bool _tabAllowed(ModulePolicySnapshot p, String id) => switch (id) {
        'overview' => p.canAny([
            OrdersFunctionKeys.overviewOpen,
            OrdersFunctionKeys.overviewPendingBreakdown,
            OrdersFunctionKeys.overviewDelayedAlert,
            OrdersFunctionKeys.overviewOccupiedTables,
          ]),
        'new' => p.canAny([
            OrdersFunctionKeys.newOrderCreate,
            OrdersFunctionKeys.newOrderSelectProduct,
            OrdersFunctionKeys.newOrderSelectTable,
            OrdersFunctionKeys.newOrderDeliveryFulfillment,
          ]),
        'live' => p.canAny([
            OrdersFunctionKeys.liveOrdersList,
            OrdersFunctionKeys.liveOrdersSearchFilter,
            OrdersFunctionKeys.liveOrdersHandoff,
          ]),
        'tables' => p.canAny([
            OrdersFunctionKeys.tablesList,
            OrdersFunctionKeys.tablesManage,
            OrdersFunctionKeys.tablesFloorPlan,
            OrdersFunctionKeys.tablesReservations,
          ]),
        'kitchen' => p.canAny([
            OrdersFunctionKeys.kitchenList,
            OrdersFunctionKeys.kitchenGenerateKot,
            OrdersFunctionKeys.kitchenStage,
          ]),
        'management' => p.canAny([
            OrdersFunctionKeys.mgmtTransfer,
            OrdersFunctionKeys.mgmtMerge,
            OrdersFunctionKeys.mgmtCancel,
            OrdersFunctionKeys.mgmtWaiterAssignment,
          ]),
        'history' => p.canAny([
            OrdersFunctionKeys.historyList,
            OrdersFunctionKeys.historyCustomerOrders,
            OrdersFunctionKeys.historyLifecycleTimeline,
            OrdersFunctionKeys.historyReturnsHandoff,
            OrdersFunctionKeys.historyReportsHandoff,
          ]),
        _ => false,
      };

  Future<void> _loadOrder() async {
    try {
      final stored = await AppDataProvider.shared.read('ui.orders.tabs');
      if (!mounted || stored is! List<String>) return;
      final byId = {for (final tab in _tabs) tab.id: tab};
      final ids = <String>['overview'];
      for (final id in stored) {
        if (id != 'overview' && byId.containsKey(id) && !ids.contains(id)) {
          ids.add(id);
        }
      }
      for (final tab in _tabs) {
        if (!ids.contains(tab.id)) ids.add(tab.id);
      }
      setState(() => _ordered = [for (final id in ids) byId[id]!]);
    } catch (_) {
      // Preferences cannot block local order entry.
    }
  }

  void _reorder(List<UiItem<void>> incoming, List<UiItem<void>> visibleTabs) {
    final visibleIds = visibleTabs.map((tab) => tab.id).toSet();
    final rest = incoming.where((item) => item.id != 'overview').toList();
    var next = 0;
    final reordered = <UiItem<void>>[
      for (final current in _ordered)
        if (current.id == 'overview')
          current
        else if (visibleIds.contains(current.id))
          rest[next++]
        else
          current,
    ];
    setState(() => _ordered = reordered);
    AppDataProvider.shared
        .write('ui.orders.tabs', data: reordered.map((tab) => tab.id).toList())
        .catchError((Object error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to save tab order: $error')),
      );
    });
  }

  void _refresh({String? tab}) {
    if (!mounted) return;
    setState(() {
      _snapshot = _service.load();
      if (tab != null) _selected = tab;
    });
  }

  void _edit(Map<String, Object?> order) {
    setState(() {
      _editingId = OrdersService.number(order['sale_id']);
      _editingVersion = OrdersService.number(order['row_version']);
      _editingTable = order['resource_id'] as int?;
      _selected = 'new';
    });
  }

  Widget _page(OrdersSnapshot data, UiItem<void> item) {
    switch (item.id) {
      case 'overview':
        return OrdersOverviewPage(
          snapshot: data,
          onOpen: (id) => setState(() => _selected = id),
        );
      case 'new':
        return OrdersNewOrderPage(
          key: ValueKey('orders-edit-${_editingId ?? 'new'}'),
          snapshot: data,
          service: _service,
          editingOrderId: _editingId,
          editingVersion: _editingVersion,
          editingTableId: _editingTable,
          onSaved: () {
            _editingId = null;
            _editingVersion = null;
            _editingTable = null;
            _refresh(tab: 'live');
          },
          onCancelEdit: () {
            setState(() {
              _editingId = null;
              _editingVersion = null;
              _editingTable = null;
              _selected = 'live';
            });
          },
        );
      case 'live':
        return OrdersLiveOrdersPage(
          snapshot: data,
          service: _service,
          onEdit: _edit,
          onChanged: () => _refresh(tab: 'live'),
        );
      case 'tables':
        return OrdersTablesPage(
          snapshot: data,
          service: _service,
          onChanged: () => _refresh(tab: 'tables'),
        );
      case 'kitchen':
        return OrdersKitchenPage(
          snapshot: data,
          service: _service,
          onChanged: () => _refresh(tab: 'kitchen'),
        );
      case 'management':
        return OrdersManagementPage(
          snapshot: data,
          service: _service,
          onChanged: () => _refresh(tab: 'management'),
        );
      case 'history':
        return OrdersHistoryPage(snapshot: data, service: _service);
      default:
        return const Center(child: Text('Unknown Orders section'));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<OrdersSnapshot>(
        future: _snapshot,
        builder: (context, result) {
          if (result.hasData) _lastData = result.requireData;
          final data = result.data ?? _lastData;
          if (result.hasError && data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 36),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Orders unavailable: ${result.error}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            );
          }
          if (data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final p = data.policy;
          if (p.deviceLocked || !p.moduleEnabled || p.accessError != null) {
            return ModuleBlockedView(policy: p, onRetry: _refresh);
          }
          final visibleTabs = _visibleTabs(p);
          if (visibleTabs.isEmpty) {
            return const Center(
              child: Text('No Orders & Tables submodules enabled.'),
            );
          }
          final activeId = visibleTabs.any((t) => t.id == _selected)
              ? _selected
              : visibleTabs.first.id;
          return LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight.isFinite
                  ? (constraints.maxHeight - 56).clamp(160.0, 3000.0).toDouble()
                  : 480.0;
              return UiSubModuleNavigation<void>(
                key: const ValueKey('orders-submodules'),
                items: visibleTabs,
                style: UiSubModuleStyle.compactPills,
                selectedId: activeId,
                contentHeight: height,
                onChanged: (tab) => setState(() => _selected = tab.id),
                onReorder: (items) => _reorder(items, visibleTabs),
                pageBuilder: (_, tab) => _page(data, tab),
              );
            },
          );
        },
      );
}
