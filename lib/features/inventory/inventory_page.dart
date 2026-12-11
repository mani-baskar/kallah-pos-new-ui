import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'inventory_categories_units_page.dart';
import 'inventory_count_adjustment_page.dart';
import 'inventory_overview_page.dart';
import 'inventory_products_page.dart';
import 'inventory_reorder_alerts_page.dart';
import 'inventory_service.dart';
import 'inventory_stock_balance_page.dart';
import 'inventory_stock_ledger_page.dart';

/// Inventory's single entry point. Reads control state strictly from local
/// SQLite and refreshes automatically whenever System Sync updates policy.
class InventoryPage extends StatefulWidget {
  const InventoryPage({
    super.key,
    required this.database,
    this.controller,
  });

  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  late final InventoryService _service = InventoryService(
    widget.database,
    controller: widget.controller,
  );
  late Future<InventorySnapshot> _snapshot = _service.load();
  InventorySnapshot? _lastData;
  String _selectedId = 'overview';
  int? _focusItemId;

  static const _tabs = <UiItem<void>>[
    UiItem(
      id: 'overview',
      title: 'Overview',
      icon: Icons.dashboard_outlined,
    ),
    UiItem(
      id: 'products',
      title: 'Products',
      icon: Icons.inventory_2_outlined,
    ),
    UiItem(
      id: 'categories',
      title: 'Categories & Units',
      icon: Icons.category_outlined,
    ),
    UiItem(
      id: 'balance',
      title: 'Stock Balance',
      icon: Icons.inventory_outlined,
    ),
    UiItem(
      id: 'count',
      title: 'Count & Adjust',
      icon: Icons.fact_check_outlined,
    ),
    UiItem(
      id: 'ledger',
      title: 'Stock Ledger',
      icon: Icons.history_outlined,
    ),
    UiItem(
      id: 'alerts',
      title: 'Reorder & Alerts',
      icon: Icons.notification_important_outlined,
    ),
  ];

  List<UiItem<void>> _ordered = List<UiItem<void>>.of(_tabs);
  StreamSubscription<void>? _catalogSubscription;

  List<UiItem<void>> _visibleTabsFor(InventorySnapshot data) {
    final policyTabs = data.policy.enabledTabIds();
    return _ordered
        .where((tab) => policyTabs.contains(tab.id))
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _catalogSubscription = AppDataProvider.shared.catalogChanges.listen((_) {
      _refresh();
    });
    _loadOrder();
  }

  @override
  void dispose() {
    _catalogSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadOrder() async {
    try {
      final saved = await AppDataProvider.shared.read('ui.inventory.tabs');
      if (!mounted || saved is! List<String>) return;
      final known = {for (final tab in _tabs) tab.id: tab};
      final ids = <String>[];
      for (final id in saved) {
        if (known.containsKey(id) && !ids.contains(id)) ids.add(id);
      }
      for (final tab in _tabs) {
        if (!ids.contains(tab.id)) ids.add(tab.id);
      }
      setState(() {
        _ordered = [for (final id in ids) known[id]!];
      });
    } catch (_) {
      // Corrupt/absent device preference must not block local stock work.
    }
  }

  void _reorder(List<UiItem<void>> tabs, List<UiItem<void>> visible) {
    final visibleIds = visible.map((tab) => tab.id).toSet();
    var next = 0;
    final reordered = <UiItem<void>>[
      for (final current in _ordered)
        if (visibleIds.contains(current.id)) tabs[next++] else current,
    ];
    setState(() => _ordered = reordered);
    AppDataProvider.shared
        .write(
          'ui.inventory.tabs',
          data: reordered.map((tab) => tab.id).toList(),
        )
        .catchError((Object error) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not save tab order: $error')),
          );
        });
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _snapshot = _service.load();
    });
  }

  void _navigateToTab(String tabId, {int? focusItemId}) {
    setState(() {
      _selectedId = tabId;
      _focusItemId = focusItemId;
    });
  }

  Widget _content(InventorySnapshot data, UiItem<void> tab) {
    switch (tab.id) {
      case 'overview':
        return InventoryOverviewPage(
          snapshot: data,
          onNavigateTab: (id) => _navigateToTab(id),
        );
      case 'products':
        return InventoryProductsPage(
          snapshot: data,
          service: _service,
          onSaved: _refresh,
          focusItemId: _focusItemId,
        );
      case 'categories':
        return InventoryCategoriesUnitsPage(
          snapshot: data,
          service: _service,
          onSaved: _refresh,
        );
      case 'balance':
        return InventoryStockBalancePage(
          snapshot: data,
          service: _service,
          onSaved: _refresh,
          onNavigateTab: (id, {int? itemId}) =>
              _navigateToTab(id, focusItemId: itemId),
        );
      case 'count':
        return InventoryCountAdjustmentPage(
          snapshot: data,
          service: _service,
          onSaved: _refresh,
          initialItemId: _focusItemId,
        );
      case 'ledger':
        return InventoryStockLedgerPage(
          snapshot: data,
          service: _service,
          onSaved: _refresh,
        );
      case 'alerts':
        return InventoryReorderAlertsPage(
          snapshot: data,
          service: _service,
          onSaved: _refresh,
          onEditThreshold: (itemId) =>
              _navigateToTab('products', focusItemId: itemId),
        );
      default:
        return const Center(child: Text('Unknown Inventory tab'));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<InventorySnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.warning_amber_outlined, size: 36),
                const SizedBox(height: 12),
                Text(
                  'Inventory unavailable: ${result.error}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        );
      }
      if (result.hasData) {
        _lastData = result.requireData;
      }
      final data = result.data ?? _lastData;
      if (data == null) {
        return const Center(child: CircularProgressIndicator());
      }
      final policy = data.policy;
      if (policy.deviceLocked ||
          !policy.moduleEnabled ||
          policy.accessError != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 42,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  policy.deviceLocked
                      ? 'Device Locked by Branch Policy'
                      : 'Inventory Access Restricted',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  policy.accessError ??
                      'Inventory is currently disabled in local SQLite policy.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Recheck SQLite Policy'),
                ),
              ],
            ),
          ),
        );
      }
      final visibleTabs = _visibleTabsFor(data);
      if (visibleTabs.isEmpty) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No Inventory submodules are enabled for your role in local policy.',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      final activeId = visibleTabs.any((t) => t.id == _selectedId)
          ? _selectedId
          : visibleTabs.first.id;
      return LayoutBuilder(
        builder: (context, constraints) {
          final contentHeight = constraints.maxHeight.isFinite
              ? (constraints.maxHeight - 56).clamp(1.0, 3000.0).toDouble()
              : 480.0;
          return UiSubModuleNavigation<void>(
            key: const ValueKey('inventory-submodules'),
            items: visibleTabs,
            style: UiSubModuleStyle.compactPills,
            selectedId: activeId,
            contentHeight: contentHeight,
            onChanged: (tab) => setState(() {
              _selectedId = tab.id;
              _focusItemId = null;
            }),
            onReorder: (tabs) => _reorder(tabs, visibleTabs),
            pageBuilder: (_, tab) => _content(data, tab),
          );
        },
      );
    },
  );
}
