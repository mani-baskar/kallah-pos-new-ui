import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'sales_bulk_import_page.dart';
import 'sales_history_page.dart';
import 'sales_hold_recurring_page.dart';
import 'sales_new_bill_page.dart';
import 'sales_overview_page.dart';
import 'sales_payments_page.dart';
import 'sales_quotation_orders_page.dart';
import 'sales_service.dart';

class SalesPage extends StatefulWidget {
  const SalesPage({
    super.key,
    required this.database,
    this.controller,
    this.isFullscreen = false,
    this.onFullscreenChanged,
  });
  final AppDatabase database;
  final ControllingEngine? controller;
  final bool isFullscreen;
  final ValueChanged<bool>? onFullscreenChanged;

  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends State<SalesPage> {
  late final SalesService _service = SalesService(
    widget.database,
    controller: widget.controller,
  );
  late Future<SalesSnapshot> _snapshot = _service.load();
  SalesSnapshot? _lastData;
  String _selected = 'overview';
  int? _resumeId;
  Map<String, Object?>? _pendingQuotation;
  int _billRevision = 0;
  bool _billingFullscreen = false;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(id: 'billing', title: 'New Billing', icon: Icons.point_of_sale),
    UiItem(
      id: 'quotation',
      title: 'Quotations & Orders',
      icon: Icons.request_quote_outlined,
    ),
    UiItem(
      id: 'hold',
      title: 'Hold & Recurring',
      icon: Icons.pause_circle_outline,
    ),
    UiItem(
      id: 'history',
      title: 'Bill History',
      icon: Icons.receipt_long_outlined,
    ),
    UiItem(
      id: 'payments',
      title: 'Payments & Credit',
      icon: Icons.payments_outlined,
    ),
    UiItem(
      id: 'import',
      title: 'Bulk Import',
      icon: Icons.upload_file_outlined,
    ),
  ];
  List<UiItem<void>> _order = List.of(_tabs);
  StreamSubscription<void>? _catalogSubscription;

  @override
  void initState() {
    super.initState();
    _catalogSubscription = AppDataProvider.shared.catalogChanges.listen(
      (_) => _refresh(),
    );
    _restoreOrder();
  }

  bool get _effectiveFullscreen => widget.onFullscreenChanged != null
      ? widget.isFullscreen
      : _billingFullscreen;

  void _setFullscreen(bool value) {
    if (widget.onFullscreenChanged != null) {
      widget.onFullscreenChanged!(value);
    } else {
      setState(() => _billingFullscreen = value);
    }
  }

  @override
  void dispose() {
    _catalogSubscription?.cancel();
    super.dispose();
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
    for (final tab in _order)
      if (_tabAllowed(p, tab.id)) tab,
  ];

  bool _tabAllowed(ModulePolicySnapshot p, String id) => switch (id) {
    'overview' => p.can(SalesFunctionKeys.overviewOpen),
    'billing' => p.canAny([
      SalesFunctionKeys.billingOpen,
      SalesFunctionKeys.billingCreate,
      SalesFunctionKeys.billingHold,
      SalesFunctionKeys.billingAddCartItem,
    ]),
    'quotation' => p.canAny([
      SalesFunctionKeys.quotationsList,
      SalesFunctionKeys.quotationsConvert,
    ]),
    'hold' => p.canAny([
      SalesFunctionKeys.holdList,
      SalesFunctionKeys.recurringManage,
    ]),
    'history' => p.canAny([
      SalesFunctionKeys.historyList,
      SalesFunctionKeys.historyCustomerPurchaseHistory,
      SalesFunctionKeys.historyOpenReturns,
      SalesFunctionKeys.shareReceipt,
      SalesFunctionKeys.sharePdf,
    ]),
    'payments' => p.canAny([
      SalesFunctionKeys.paymentsList,
      SalesFunctionKeys.paymentsCollect,
      SalesFunctionKeys.paymentsRecordPendingNonCash,
      SalesFunctionKeys.paymentsVerifyExternal,
    ]),
    'import' => p.canAny([
      SalesFunctionKeys.bulkImport,
      SalesFunctionKeys.importReconcilePayments,
    ]),
    _ => false,
  };

  Future<void> _restoreOrder() async {
    try {
      final ids = await AppDataProvider.shared.read('ui.sales.tabs');
      if (!mounted || ids is! List<String>) return;
      final byId = {for (final tab in _tabs) tab.id: tab};
      final next = <UiItem<void>>[
        for (final id in ids)
          if (byId.containsKey(id)) byId[id]!,
        for (final tab in _tabs)
          if (!ids.contains(tab.id)) tab,
      ];
      setState(() => _order = next);
    } catch (_) {
      // Local UI preferences must never block billing.
    }
  }

  void _reorder(List<UiItem<void>> items, List<UiItem<void>> visibleTabs) {
    final visibleIds = visibleTabs.map((tab) => tab.id).toSet();
    var next = 0;
    final reordered = <UiItem<void>>[
      for (final current in _order)
        if (visibleIds.contains(current.id)) items[next++] else current,
    ];
    setState(() => _order = reordered);
    AppDataProvider.shared
        .write('ui.sales.tabs', data: reordered.map((e) => e.id).toList())
        .catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Tab order not saved: $error')),
            );
          }
        });
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _snapshot = _service.load();
    });
  }

  void _billSaved() => setState(() {
    if (_resumeId != null || _pendingQuotation != null) {
      _resumeId = null;
      _pendingQuotation = null;
      _billRevision++;
    }
    _snapshot = _service.load();
  });

  void _resume(int id) => setState(() {
    _resumeId = id;
    _pendingQuotation = null;
    _billRevision++;
    _selected = 'billing';
  });

  void _convertQuotation(Map<String, Object?> doc) => setState(() {
    _pendingQuotation = doc;
    _resumeId = null;
    _billRevision++;
    _selected = 'billing';
  });

  Widget _content(SalesSnapshot data, UiItem<void> item) => switch (item.id) {
    'overview' => SalesOverviewPage(
      service: _service,
      snapshot: data,
      onOpen: (id) => setState(() => _selected = id),
    ),
    'billing' => SalesNewBillPage(
      key: ValueKey('sales-bill-$_billRevision'),
      service: _service,
      snapshot: data,
      draftSaleId: _resumeId,
      initialQuotation: _pendingQuotation,
      onSaved: _billSaved,
      isFullscreen: _effectiveFullscreen,
      onToggleFullscreen: () => _setFullscreen(!_effectiveFullscreen),
      onResetDraft: _resumeId == null && _pendingQuotation == null
          ? null
          : () => setState(() {
              _resumeId = null;
              _pendingQuotation = null;
              _billRevision++;
            }),
    ),
    'quotation' => SalesQuotationOrdersPage(
      service: _service,
      snapshot: data,
      onSaved: _refresh,
      onConvertToBill: _convertQuotation,
    ),
    'hold' => SalesHoldRecurringPage(
      service: _service,
      snapshot: data,
      onResume: _resume,
      onSaved: _refresh,
    ),
    'history' => SalesHistoryPage(
      service: _service,
      snapshot: data,
      onChanged: _refresh,
    ),
    'payments' => SalesPaymentsPage(
      service: _service,
      snapshot: data,
      onSaved: _refresh,
    ),
    'import' => SalesBulkImportPage(
      database: widget.database,
      service: _service,
      onSaved: _refresh,
    ),
    _ => const Center(child: Text('Unknown Sales tab')),
  };

  @override
  Widget build(BuildContext context) => FutureBuilder<SalesSnapshot>(
    future: _snapshot,
    builder: (context, state) {
      if (state.hasData) _lastData = state.requireData;
      final data = state.data ?? _lastData;
      if (state.hasError && data == null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.warning_amber_outlined, size: 35),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Sales unavailable: ${state.error}'),
              ),
              OutlinedButton.icon(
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
          child: Text('No Sales & Billing submodules enabled.'),
        );
      }
      final activeId = visibleTabs.any((t) => t.id == _selected)
          ? _selected
          : visibleTabs.first.id;
      if (_effectiveFullscreen && activeId == 'billing') {
        final billingTab = visibleTabs.firstWhere((t) => t.id == 'billing');
        return _content(data, billingTab);
      }
      return LayoutBuilder(
        builder: (context, box) => UiSubModuleNavigation<void>(
          key: const ValueKey('sales-submodules'),
          items: visibleTabs,
          style: UiSubModuleStyle.compactPills,
          contentHeight: box.maxHeight.isFinite
              ? (box.maxHeight - 56).clamp(160.0, 3000.0).toDouble()
              : 480.0,
          selectedId: activeId,
          onChanged: (item) {
            setState(() => _selected = item.id);
            if (item.id != 'billing' && _effectiveFullscreen) {
              _setFullscreen(false);
            }
          },
          onReorder: (items) => _reorder(items, visibleTabs),
          pageBuilder: (_, tab) => _content(data, tab),
        ),
      );
    },
  );
}
