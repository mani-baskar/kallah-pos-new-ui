import '../../core/common/regional_name_service.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/common/print/printer_models.dart';
import '../../core/common/print/printer_service.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'purchase_service.dart';

class PurchasePage extends StatefulWidget {
  const PurchasePage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<PurchasePage> createState() => _PurchasePageState();
}

class _PurchasePageState extends State<PurchasePage> {
  late final PurchaseService _service = PurchaseService(
    widget.database,
    controller: widget.controller,
  );
  late Future<PurchaseSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  String _grnFilter = 'ALL';
  String _invoiceFilter = 'ALL';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'planning',
      title: 'Planning',
      icon: Icons.playlist_add_check_outlined,
    ),
    UiItem(
      id: 'orders',
      title: 'Purchase Orders',
      icon: Icons.description_outlined,
    ),
    UiItem(
      id: 'receipts',
      title: 'Receipts (GRN)',
      icon: Icons.inventory_outlined,
    ),
    UiItem(
      id: 'invoices',
      title: 'Supplier Invoices',
      icon: Icons.receipt_long_outlined,
    ),
    UiItem(id: 'history', title: 'History', icon: Icons.history_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _sub = AppDataProvider.shared.catalogChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _snapshot = _service.load();
    });
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
    if (p.can(PurchaseFunctionKeys.overviewOpen)) _tabs[0],
    if (p.canAny([
      PurchaseFunctionKeys.createPurchaseRequest,
      PurchaseFunctionKeys.approveOrRejectRequest,
    ]))
      _tabs[1],
    if (p.canAny([
      PurchaseFunctionKeys.createPurchaseOrder,
      PurchaseFunctionKeys.purchaseOrderDetail,
      PurchaseFunctionKeys.amendOrCancelOrder,
      PurchaseFunctionKeys.pendingSupplierOrders,
    ]))
      _tabs[2],
    if (p.canAny([
      PurchaseFunctionKeys.createGoodsReceipt,
      PurchaseFunctionKeys.partialReceiptStatus,
      PurchaseFunctionKeys.approveOrRejectReceipt,
    ]))
      _tabs[3],
    if (p.canAny([
      PurchaseFunctionKeys.captureSupplierInvoice,
      PurchaseFunctionKeys.supplierInvoiceHistory,
      PurchaseFunctionKeys.captureAdditionalCharges,
      PurchaseFunctionKeys.approveAndPostInvoice,
    ]))
      _tabs[4],
    if (p.canAny([
      PurchaseFunctionKeys.historyOpen,
      PurchaseFunctionKeys.approvalHistory,
    ]))
      _tabs[5],
  ];

  Color _statusColor(ColorScheme colors, String status) => switch (status) {
    'POSTED' || 'ACCEPTED' || 'APPROVED' => const Color(0xFF15803D),
    'DRAFT' || 'REQUESTED' || 'AMENDED' => const Color(0xFFD97706),
    'REJECTED' || 'VOID' || 'CANCELLED' => const Color(0xFFDC2626),
    _ => colors.outline,
  };

  Future<void> _openPoDialog(PurchaseSnapshot data) async {
    if (data.suppliers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add an active supplier in Suppliers module first.'),
        ),
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PoDialog(suppliers: data.suppliers, service: _service),
    );
    if (saved == true && mounted) _refresh();
  }

  Future<void> _openReceiptDialog(
    PurchaseSnapshot data, {
    int? initialItemId,
  }) async {
    if (data.suppliers.isEmpty || data.items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            data.suppliers.isEmpty
                ? 'Add an active supplier in Suppliers module first.'
                : 'Add an active product in Inventory first.',
          ),
        ),
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReceiptDialog(
        suppliers: data.suppliers,
        items: data.items,
        service: _service,
        initialItemId: initialItemId,
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  Future<void> _openPrDialog(
    PurchaseSnapshot data, {
    int? initialItemId,
  }) async {
    if (data.items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add an active product in Inventory first.'),
        ),
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PrDialog(
        items: data.items,
        service: _service,
        initialItemId: initialItemId,
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  Future<void> _reviewPr(
    Map<String, Object?> row, {
    required bool approve,
  }) async {
    final decision = await showModuleDecision(
      context,
      title: approve ? 'Approve purchase request' : 'Reject purchase request',
      confirmLabel: approve ? 'Approve request' : 'Reject request',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.reviewPurchaseRequest(
        row['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(row['record_version']),
        approve: approve,
        reason: decision.reason,
      );
      _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _amendOrCancelPo(
    Map<String, Object?> row, {
    required bool cancel,
  }) async {
    final decision = await showModuleDecision(
      context,
      title: cancel ? 'Cancel purchase order' : 'Amend purchase order',
      confirmLabel: cancel ? 'Cancel PO' : 'Save amendment',
      fieldLabel: cancel ? 'Cancellation reason *' : 'Updated PO details *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.amendOrCancelOrder(
        row['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(row['record_version']),
        reason: decision.reason,
        updatedNote: cancel ? null : decision.reason,
        cancel: cancel,
      );
      _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _inspectGrn(
    Map<String, Object?> row,
    ModulePolicySnapshot p, {
    bool accept = true,
  }) async {
    final canPartial =
        accept && p.can(PurchaseFunctionKeys.partialReceiptStatus);
    if (canPartial) {
      final qtyMilli = ModuleFoundation.number(row['qty_milli']);
      final result = await showDialog<({bool verified, int acceptedMilli, String reason})>(
        context: context,
        builder: (_) => _InspectGrnDialog(
          documentNo: '${row['document_no'] ?? row['record_uid']}',
          orderedMilli: qtyMilli,
        ),
      );
      if (result == null || !mounted) return;
      try {
        await _service.approveReceipt(
          row['record_uid'] as String,
          expectedVersion: ModuleFoundation.number(row['record_version']),
          physicallyReceived: result.verified,
          accept: true,
          acceptedMilli: result.acceptedMilli,
          reason: result.reason,
        );
        AppDataProvider.shared.notifyCatalogChanged();
        _refresh();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$e')));
        }
      }
      return;
    }
    final decision = await showModuleDecision(
      context,
      title: accept ? 'Inspect received goods' : 'Reject receipt',
      confirmLabel: accept ? 'Accept receipt' : 'Reject receipt',
      physical: accept,
    );
    if (decision == null || !mounted) return;
    try {
      await _service.approveReceipt(
        row['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(row['record_version']),
        physicallyReceived: decision.physicallyVerified,
        accept: accept,
        reason: decision.reason,
      );
      if (accept) AppDataProvider.shared.notifyCatalogChanged();
      _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _captureInvoice(
    Map<String, Object?> row,
    ModulePolicySnapshot p,
  ) async {
    final canCharges = p.can(PurchaseFunctionKeys.captureAdditionalCharges);
    final result = await showDialog<({String bill, int chargesPaise, String note})>(
      context: context,
      builder: (_) => _CaptureInvoiceDialog(
        documentNo: '${row['document_no'] ?? row['record_uid']}',
        allowAdditionalCharges: canCharges,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await _service.captureInvoice(
        row['record_uid'] as String,
        supplierBillNumber: result.bill,
        additionalChargesPaise: result.chargesPaise,
        chargeNote: result.note,
      );
      _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _approveInvoice(Map<String, Object?> row) async {
    final decision = await showModuleDecision(
      context,
      title: 'Review supplier invoice',
      confirmLabel: 'Approve and post',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.approveInvoice(
        row['purchase_uid'] as String,
        expectedVersion: ModuleFoundation.number(row['row_version']),
        reason: decision.reason,
      );
      _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PurchaseSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load workspace: ${result.error}'),
              TextButton(onPressed: _refresh, child: const Text('Retry')),
            ],
          ),
        );
      }
      if (result.connectionState != ConnectionState.done || !result.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = result.requireData;
      final p = data.policy;
      if (p.deviceLocked || !p.moduleEnabled || p.accessError != null) {
        return ModuleBlockedView(policy: p, onRetry: _refresh);
      }
      final visible = _visibleTabs(p);
      if (visible.isEmpty) {
        return const Center(child: Text('No Purchase submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('purchase-submodules'),
          items: visible,
          style: UiSubModuleStyle.compactPills,
          selectedId: activeId,
          contentHeight: c.maxHeight.isFinite
              ? (c.maxHeight - 56).clamp(1.0, 3000.0).toDouble()
              : 480.0,
          onChanged: (tab) => setState(() => _selectedId = tab.id),
          pageBuilder: (_, tab) => _buildTab(data, tab.id),
        ),
      );
    },
  );

  Widget _buildTab(PurchaseSnapshot data, String id) {
    switch (id) {
      case 'overview':
        return _buildOverview(data);
      case 'planning':
        return _buildPlanning(data);
      case 'orders':
        return _buildOrders(data);
      case 'receipts':
        return _buildReceipts(data);
      case 'invoices':
      case 'history':
        return _buildInvoices(data, isHistory: id == 'history');
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildOverview(PurchaseSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;

    final tiles = <(String, String, String, IconData, Color, String)>[
      if (p.can(PurchaseFunctionKeys.branchPurchaseStatus))
        (
          'Branch Spend',
          ModuleFoundation.rupees(data.totalSpendPaise),
          '${p.branchName} · ${data.purchases.length} bills',
          Icons.shopping_bag_rounded,
          const Color(0xFF15803D),
          'invoices',
        ),
      if (p.can(PurchaseFunctionKeys.openOrderCount))
        (
          'Open Orders',
          '${data.openOrderCount}',
          'Pending supplier POs',
          Icons.description_rounded,
          colors.primary,
          'orders',
        ),
      if (p.can(PurchaseFunctionKeys.expectedReceipts))
        (
          'Expected Receipts',
          '${data.expectedReceiptsCount}',
          'Open POs & draft GRNs',
          Icons.inventory_2_rounded,
          const Color(0xFFD97706),
          'receipts',
        ),
      if (p.can(PurchaseFunctionKeys.invoiceExceptionCount))
        (
          'Invoice Exceptions',
          '${data.invoiceExceptionCount}',
          'Draft bills & partial/rejected GRNs',
          Icons.warning_amber_rounded,
          data.invoiceExceptionCount == 0
              ? const Color(0xFF15803D)
              : const Color(0xFFDC2626),
          'invoices',
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Quick actions strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (p.can(PurchaseFunctionKeys.createGoodsReceipt)) ...[
                FilledButton.icon(
                  onPressed: () => _openReceiptDialog(data),
                  icon: const Icon(Icons.add_box_rounded, size: 18),
                  label: const Text('New GRN'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (p.can(PurchaseFunctionKeys.createPurchaseOrder)) ...[
                OutlinedButton.icon(
                  onPressed: () => _openPoDialog(data),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('New PO'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (p.can(PurchaseFunctionKeys.supplierInvoiceHistory))
                OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedId = 'invoices'),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('Invoices'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2x2 KPI Grid
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth < 500
                ? (constraints.maxWidth - 10) / 2
                : (constraints.maxWidth - 30) / 4;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final tile in tiles)
                  SizedBox(
                    width: itemWidth,
                    child: Material(
                      color: colors.surfaceContainerLowest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setState(() => _selectedId = tile.$6),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: tile.$5.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      tile.$4,
                                      size: 19,
                                      color: tile.$5,
                                    ),
                                  ),
                                  const Spacer(),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                tile.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tile.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                tile.$3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        // Recent invoices / receipts activity
        Row(
          children: [
            Icon(Icons.history_rounded, size: 19, color: colors.primary),
            const SizedBox(width: 8),
            Text(
              'Recent supplier invoices',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (data.purchases.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _selectedId = 'invoices'),
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (data.purchases.isEmpty)
          _EmptyCard(
            icon: Icons.receipt_long_outlined,
            title: 'No supplier invoices yet',
            subtitle:
                'Accept a Goods Receipt (GRN) and capture its supplier bill.',
          )
        else
          for (final inv in data.purchases.take(5))
            _buildInvoiceCard(
              inv,
              p,
              onTap: () => setState(() => _selectedId = 'invoices'),
            ),
      ],
    );
  }

  Widget _buildPlanning(PurchaseSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final canGrn = p.can(PurchaseFunctionKeys.createGoodsReceipt);
    final canCreatePr = p.can(PurchaseFunctionKeys.createPurchaseRequest);
    final canReviewPr = p.can(PurchaseFunctionKeys.approveOrRejectRequest);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    'Reorder Suggestions',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _CountBadge(
                    label: '${data.lowStockItems.length}',
                    color: data.lowStockItems.isEmpty
                        ? const Color(0xFF15803D)
                        : const Color(0xFFDC2626),
                  ),
                ],
              ),
            ),
            if (canCreatePr)
              FilledButton.icon(
                onPressed: () => _openPrDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New PR'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (data.lowStockItems.isEmpty)
          const _EmptyCard(
            icon: Icons.check_circle_outline_rounded,
            iconColor: Color(0xFF15803D),
            title: 'All stocked products are healthy',
            subtitle: 'Every tracked item is above its reorder threshold.',
          )
        else
          for (final item in data.lowStockItems)
            Builder(
              builder: (_) {
                final onHand = ModuleFoundation.number(item['qty_milli']);
                final min = ModuleFoundation.number(
                  item['reorder_level_milli'],
                );
                final deficit = (min - onHand).clamp(0, 999999999);
                final isZero = onHand <= 0;
                final accent = isZero
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFD97706);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item['item_name']}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'On-hand: ${ModuleFoundation.quantity(onHand)} · Min: ${ModuleFoundation.quantity(min)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            if (deficit > 0)
                              Text(
                                'Suggested restock: +${ModuleFoundation.quantity(deficit)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          if (canCreatePr)
                            OutlinedButton(
                              onPressed: () => _openPrDialog(
                                data,
                                initialItemId: ModuleFoundation.number(
                                  item['item_id'],
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Request'),
                            ),
                          if (canGrn)
                            FilledButton.tonal(
                              onPressed: () => _openReceiptDialog(
                                data,
                                initialItemId: ModuleFoundation.number(
                                  item['item_id'],
                                ),
                              ),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Receive'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        const SizedBox(height: 18),
        Row(
          children: [
            Text(
              'Purchase Requests',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            _CountBadge(label: '${data.requests.length}', color: colors.primary),
          ],
        ),
        const SizedBox(height: 10),
        if (data.requests.isEmpty)
          const _EmptyCard(
            icon: Icons.playlist_add_check_outlined,
            title: 'No purchase requests yet',
            subtitle: 'Submit a replenishment request for supervisor review.',
          )
        else
          for (final pr in data.requests)
            Builder(
              builder: (_) {
                final state = '${pr['state'] ?? 'DRAFT'}'.toUpperCase();
                final color = _statusColor(colors, state);
                final canAct =
                    state == 'DRAFT' &&
                    p.isSupervisor &&
                    (p.actorRoleCode.toUpperCase() == 'OWNER' ||
                        pr['requested_by'] != '${p.actorUserId}') &&
                    canReviewPr;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            ModuleFoundation.documentLabel(pr, fallback: 'Purchase document'),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StatusPill(label: state, color: color),
                          const Spacer(),
                          Text(
                            'Qty ${ModuleFoundation.quantity(ModuleFoundation.number(pr['qty_milli']))}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${pr['item_name'] ?? 'Item'} · ${pr['note'] ?? ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (canAct) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => _reviewPr(pr, approve: true),
                              icon: const Icon(Icons.check_circle_outline, size: 16),
                              label: const Text('Approve'),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _reviewPr(pr, approve: false),
                              icon: Icon(Icons.cancel_outlined, size: 16, color: colors.error),
                              label: Text('Reject', style: TextStyle(color: colors.error)),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
      ],
    );
  }

  Widget _buildOrders(PurchaseSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final pos = data.orders.where((r) => r['step_kind'] == 'PO').toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    'Purchase Orders',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _CountBadge(label: '${pos.length}', color: colors.primary),
                ],
              ),
            ),
            if (p.can(PurchaseFunctionKeys.createPurchaseOrder))
              FilledButton.icon(
                onPressed: () => _openPoDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New PO'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (pos.isEmpty)
          const _EmptyCard(
            icon: Icons.description_outlined,
            title: 'No purchase orders yet',
            subtitle: 'Create a PO draft for your supplier to plan restocks.',
          )
        else
          for (final o in pos)
              Builder(
              builder: (_) {
                final state = '${o['state'] ?? 'DRAFT'}'.toUpperCase();
                final color = _statusColor(colors, state);
                final canAmendCancel =
                    (state == 'DRAFT' || state == 'AMENDED' || state == 'OPEN') &&
                    p.can(PurchaseFunctionKeys.amendOrCancelOrder);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.description_rounded,
                              color: color,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      ModuleFoundation.documentLabel(o, fallback: 'Purchase document'),
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _StatusPill(label: state, color: color),
                                  ],
                                ),
                                if ('${o['note'] ?? ''}'.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    '${o['note']}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (canAmendCancel) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _amendOrCancelPo(o, cancel: false),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Amend'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _amendOrCancelPo(o, cancel: true),
                              icon: Icon(Icons.cancel_outlined, size: 16, color: colors.error),
                              label: Text('Cancel PO', style: TextStyle(color: colors.error)),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
      ],
    );
  }

  Widget _buildReceipts(PurchaseSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final allGrns = data.orders.where((r) => r['step_kind'] == 'GRN').toList();
    final filtered = _grnFilter == 'ALL'
        ? allGrns
        : allGrns
              .where((r) => '${r['state'] ?? ''}'.toUpperCase() == _grnFilter)
              .toList();

    int countState(String s) => s == 'ALL'
        ? allGrns.length
        : allGrns.where((r) => '${r['state'] ?? ''}'.toUpperCase() == s).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Goods Receipts (GRN)',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Accepting a GRN adds stock to Inventory.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (p.can(PurchaseFunctionKeys.createGoodsReceipt))
              FilledButton.icon(
                onPressed: () => _openReceiptDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New GRN draft'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in const [
                ('ALL', 'All'),
                ('DRAFT', 'Draft'),
                ('ACCEPTED', 'Accepted'),
                ('REJECTED', 'Rejected'),
              ]) ...[
                ChoiceChip(
                  label: Text('${entry.$2} (${countState(entry.$1)})'),
                  selected: _grnFilter == entry.$1,
                  onSelected: (_) => setState(() => _grnFilter = entry.$1),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const _EmptyCard(
            icon: Icons.inventory_2_outlined,
            title: 'No goods receipts',
            subtitle: 'Create a GRN draft when supplier stock arrives.',
          )
        else
          for (final r in filtered)
            Builder(
              builder: (_) {
                final state = '${r['state'] ?? 'DRAFT'}'.toUpperCase();
                final color = _statusColor(colors, state);
                final qtyMilli = ModuleFoundation.number(r['qty_milli']);
                final unitCost = ModuleFoundation.number(r['unit_price_paise']);
                final lineTotal = ModuleFoundation.lineAmount(
                  qtyMilli,
                  unitCost,
                );
                final canApprove =
                    state == 'DRAFT' &&
                    p.isSupervisor &&
                    (p.actorRoleCode.toUpperCase() == 'OWNER' ||
                        r['requested_by'] != '${p.actorUserId}') &&
                    p.can(PurchaseFunctionKeys.approveOrRejectReceipt);
                final canCapture =
                    state == 'ACCEPTED' &&
                    p.can(PurchaseFunctionKeys.captureSupplierInvoice);
                final acceptedMilli = ModuleFoundation.number(
                  r['accepted_milli'],
                );
                final rejectedMilli = ModuleFoundation.number(
                  r['rejected_milli'],
                );
                final isPartial =
                    state == 'ACCEPTED' &&
                    p.can(PurchaseFunctionKeys.partialReceiptStatus) &&
                    rejectedMilli > 0;

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: color.withValues(alpha: 0.4),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(width: 5, color: color),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        Icons.inventory_2_rounded,
                                        color: color,
                                        size: 19,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                '${r['document_no']}',
                                                style: theme
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                              ),
                                              const SizedBox(width: 8),
                                              _StatusPill(
                                                label: isPartial
                                                    ? 'PARTIAL'
                                                    : state,
                                                color: isPartial
                                                    ? const Color(0xFFD97706)
                                                    : color,
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            isPartial
                                                ? '${r['item_name'] ?? 'Item'} · Accepted ${ModuleFoundation.quantity(acceptedMilli)} / ${ModuleFoundation.quantity(qtyMilli)} (Rej ${ModuleFoundation.quantity(rejectedMilli)})'
                                                : '${r['item_name'] ?? 'Item'} · Qty ${ModuleFoundation.quantity(qtyMilli)}',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      ModuleFoundation.rupees(lineTotal),
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ],
                                ),
                                if (canApprove || canCapture) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      if (canApprove) ...[
                                        FilledButton.icon(
                                          onPressed: () => _inspectGrn(r, p),
                                          icon: const Icon(
                                            Icons.check_circle_outline_rounded,
                                            size: 17,
                                          ),
                                          label: const Text('Inspect / accept'),
                                          style: FilledButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _inspectGrn(
                                            r,
                                            p,
                                            accept: false,
                                          ),
                                          icon: Icon(
                                            Icons.cancel_outlined,
                                            size: 17,
                                            color: colors.error,
                                          ),
                                          label: Text(
                                            'Reject',
                                            style: TextStyle(
                                              color: colors.error,
                                            ),
                                          ),
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                        ),
                                      ],
                                      if (canCapture)
                                        FilledButton.tonalIcon(
                                          onPressed: () =>
                                              _captureInvoice(r, p),
                                          icon: const Icon(
                                            Icons.receipt_long_outlined,
                                            size: 17,
                                          ),
                                          label: const Text('Capture bill'),
                                          style: FilledButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }

  Widget _buildInvoices(PurchaseSnapshot data, {required bool isHistory}) {
    final theme = Theme.of(context);
    final p = data.policy;
    final all = data.purchases;
    final filtered = _invoiceFilter == 'ALL'
        ? all
        : all
              .where(
                (r) => '${r['status'] ?? ''}'.toUpperCase() == _invoiceFilter,
              )
              .toList();

    int countStatus(String s) => s == 'ALL'
        ? all.length
        : all.where((r) => '${r['status'] ?? ''}'.toUpperCase() == s).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          isHistory ? 'Purchase History' : 'Supplier Invoices',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in const [
                ('ALL', 'All'),
                ('DRAFT', 'Draft'),
                ('POSTED', 'Posted'),
              ]) ...[
                ChoiceChip(
                  label: Text('${entry.$2} (${countStatus(entry.$1)})'),
                  selected: _invoiceFilter == entry.$1,
                  onSelected: (_) => setState(() => _invoiceFilter = entry.$1),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const _EmptyCard(
            icon: Icons.receipt_long_outlined,
            title: 'No supplier invoices',
            subtitle: 'Capture a supplier bill from an accepted GRN.',
          )
        else
          for (final r in filtered) _buildInvoiceCard(r, p),
        if (isHistory && p.can(PurchaseFunctionKeys.approvalHistory)) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                'Approval History',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              _CountBadge(
                label: '${data.approvalHistory.length}',
                color: Theme.of(context).colorScheme.primary,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (data.approvalHistory.isEmpty)
            const _EmptyCard(
              icon: Icons.verified_user_outlined,
              title: 'No approval decisions yet',
              subtitle: 'Approved and rejected PRs, GRNs, and invoices appear here.',
            )
          else
            for (final h in data.approvalHistory)
              Builder(
                builder: (_) {
                  final colors = Theme.of(context).colorScheme;
                  final st = '${h['state'] ?? ''}'.toUpperCase();
                  final color = _statusColor(colors, st);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '${h['source_kind']} · ${ModuleFoundation.documentLabel(h, fallback: 'Purchase document')}',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _StatusPill(label: st, color: color),
                                ],
                              ),
                              if ('${h['reason'] ?? ''}'.isNotEmpty)
                                Text(
                                  '${h['reason']} · By ${h['decided_by'] ?? '-'}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
        ],
      ],
    );
  }

  Future<void> _printInvoice(Map<String, Object?> row) async {
    try {
      final snapshot = await _service.invoiceForOutput(
        ModuleFoundation.number(row['purchase_id']),
      );
      final invoice = snapshot.invoice;
      final charges = snapshot.lines.fold<int>(0,
        (sum, line) => sum + ModuleFoundation.number(line['tax_paise']));
      final settings = await BillPrinterConfig.load(database: widget.database);
      final header = await BillPrinterConfig.resolveBusinessHeader(
        widget.database,
      );
      final submitted = await PrinterService.printDocument(
        layout: settings.activeLayout,
        defaults: settings.profiles,
        branding: header.branding,
        name: 'Purchase_${invoice['purchase_no']}',
        authorize: _service.authorizeInvoiceOutput,
        template: const PrintTemplate(
          title: 'Purchase Invoice',
          headerFields: {
            'business': '',
            'reference': 'Invoice',
            'supplier': 'Supplier',
            'status': 'Status',
            'date': 'Date',
          },
          columns: [
            PrintColumn('item', 'Item', weight: 3),
            PrintColumn('qty', 'Qty', weight: 1.25, right: true),
            PrintColumn('rate', 'Rate', weight: 2, right: true),
            PrintColumn('amount', 'Amount', weight: 2, right: true),
          ],
          footerFields: {'charges': 'Additional charges', 'total': 'Total'},
        ),
        data: PrintDocumentData(
          fields: {
            'business': header.businessName,
            'reference': '${invoice['purchase_no']}',
            'supplier': '${invoice['supplier_name'] ?? 'Supplier'}',
            'status': '${invoice['status']}',
            'date': ModuleFoundation.formatDate(
              ModuleFoundation.number(invoice['created_at_ms']),
            ),
            'total': ModuleFoundation.rupees(
              ModuleFoundation.number(invoice['total_paise']),
            ),
            if (charges > 0) 'charges': ModuleFoundation.rupees(charges),
          },
          rows: [
            for (final line in snapshot.lines)
              {
                'item': RegionalNameService.snapshotDisplay('${line['item_name'] ?? 'Item'}', line['regional_names_snapshot_json'] as String?, header.branding?.language ?? RegionalLanguage.tamil, header.branding?.nameMode ?? NameDisplayMode.english),
                'qty': (ModuleFoundation.number(line['qty_milli']) / 1000)
                    .toStringAsFixed(3),
                'rate': (ModuleFoundation.number(line['unit_cost_paise']) / 100)
                    .toStringAsFixed(2),
                'amount':
                    ((ModuleFoundation.number(line['line_total_paise']) -
                        ModuleFoundation.number(line['tax_paise'])) / 100)
                        .toStringAsFixed(2),
              },
          ],
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              submitted
                  ? 'Purchase invoice sent to printer.'
                  : 'Print cancelled.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Widget _buildInvoiceCard(
    Map<String, Object?> r,
    ModulePolicySnapshot p, {
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = '${r['status'] ?? 'DRAFT'}'.toUpperCase();
    final color = _statusColor(colors, status);
    final canPost =
        status == 'DRAFT' &&
        p.isSupervisor &&
        (p.actorRoleCode.toUpperCase() == 'OWNER' ||
            r['requested_by'] != '${p.actorUserId}') &&
        p.can(PurchaseFunctionKeys.approveAndPostInvoice);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        status == 'POSTED'
                            ? Icons.check_circle_outline_rounded
                            : Icons.receipt_long_rounded,
                        color: color,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '${r['purchase_no']}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(width: 8),
                              _StatusPill(label: status, color: color),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${r['supplier_name'] ?? 'Supplier'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (p.canAny([PurchaseFunctionKeys.supplierInvoiceHistory,
                        PurchaseFunctionKeys.historyOpen]))
                      IconButton(onPressed: () => _printInvoice(r),
                        tooltip: 'Print purchase invoice', icon: const Icon(Icons.print_outlined)),
                    Text(
                      ModuleFoundation.rupees(
                        ModuleFoundation.number(r['total_paise']),
                      ),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                if (canPost) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: () => _approveInvoice(r),
                      icon: const Icon(Icons.verified_outlined, size: 17),
                      label: const Text('Review / post'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = iconColor ?? colors.primary;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: tint, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PoDialog extends StatefulWidget {
  const _PoDialog({required this.suppliers, required this.service});
  final List<Map<String, Object?>> suppliers;
  final PurchaseService service;
  @override
  State<_PoDialog> createState() => _PoDialogState();
}

class _PoDialogState extends State<_PoDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  final _notes = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create Purchase Order'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _supUid,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Supplier *',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final s in widget.suppliers)
              DropdownMenuItem(
                value: '${s['party_uid']}',
                child: Text('${s['party_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _supUid = v);
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Purchase request details *',
            hintText: 'e.g. Weekly Ghee Biscuit restock',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.createPurchaseOrder(
                    supplierUid: _supUid,
                    notes: _notes.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: Text(_saving ? 'Saving...' : 'Create PO'),
      ),
    ],
  );
}

class _ReceiptDialog extends StatefulWidget {
  const _ReceiptDialog({
    required this.suppliers,
    required this.items,
    required this.service,
    this.initialItemId,
  });
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> items;
  final PurchaseService service;
  final int? initialItemId;
  @override
  State<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends State<_ReceiptDialog> {
  late int _supId = ModuleFoundation.number(widget.suppliers.first['party_id']);
  late int _itemId =
      widget.initialItemId ??
      ModuleFoundation.number(widget.items.first['item_id']);
  final _qty = TextEditingController(text: '10');
  late final TextEditingController _cost = TextEditingController(
    text: _defaultCostFor(_itemId),
  );
  bool _saving = false;
  String? _error;

  String _defaultCostFor(int itemId) {
    final found = widget.items.where(
      (i) => ModuleFoundation.number(i['item_id']) == itemId,
    );
    if (found.isEmpty) return '50';
    final paise = ModuleFoundation.number(found.first['cost_price_paise']);
    if (paise <= 0) return '50';
    return (paise / 100).toStringAsFixed(paise % 100 == 0 ? 0 : 2);
  }

  int _estimatedTotalPaise() {
    try {
      final qtyMilli = ModuleFoundation.parseMilli(_qty.text);
      final costPaise = ModuleFoundation.parsePaise(_cost.text);
      return ModuleFoundation.lineAmount(qtyMilli, costPaise);
    } catch (_) {
      return 0;
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final est = _estimatedTotalPaise();
    return AlertDialog(
      title: const Text('Save Goods Receipt Draft'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _supId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Supplier *',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final s in widget.suppliers)
                  DropdownMenuItem(
                    value: ModuleFoundation.number(s['party_id']),
                    child: Text('${s['party_name']}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _supId = v);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _itemId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Product *',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final i in widget.items)
                  DropdownMenuItem(
                    value: ModuleFoundation.number(i['item_id']),
                    child: Text('${i['item_name']}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _itemId = v;
                    _cost.text = _defaultCostFor(v);
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qty,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Quantity *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _cost,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Unit Cost ₹ *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Text(
                    'Estimated total',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    ModuleFoundation.rupees(est),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: colors.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving
              ? null
              : () async {
                  setState(() {
                    _saving = true;
                    _error = null;
                  });
                  try {
                    await widget.service.postPurchaseReceipt(
                      supplierId: _supId,
                      itemId: _itemId,
                      qtyMilli: ModuleFoundation.parseMilli(_qty.text),
                      unitCostPaise: ModuleFoundation.parsePaise(_cost.text),
                    );
                    if (context.mounted) Navigator.pop(context, true);
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        _error = '$e';
                        _saving = false;
                      });
                    }
                  }
                },
          child: Text(_saving ? 'Saving...' : 'Save GRN draft'),
        ),
      ],
    );
  }
}

class _PrDialog extends StatefulWidget {
  const _PrDialog({
    required this.items,
    required this.service,
    this.initialItemId,
  });
  final List<Map<String, Object?>> items;
  final PurchaseService service;
  final int? initialItemId;

  @override
  State<_PrDialog> createState() => _PrDialogState();
}

class _PrDialogState extends State<_PrDialog> {
  late int _itemId =
      widget.initialItemId ??
      ModuleFoundation.number(widget.items.first['item_id']);
  final _qty = TextEditingController(text: '10');
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New Purchase Request'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _itemId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Product *',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final i in widget.items)
                DropdownMenuItem(
                  value: ModuleFoundation.number(i['item_id']),
                  child: Text('${i['item_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _itemId = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _qty,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Requested quantity *',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Reason *',
              hintText: 'e.g. Low stock replenishment',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.createPurchaseRequest(
                    itemId: _itemId,
                    qtyMilli: ModuleFoundation.parseMilli(_qty.text),
                    reason: _reason.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: Text(_saving ? 'Saving...' : 'Submit PR'),
      ),
    ],
  );
}

class _InspectGrnDialog extends StatefulWidget {
  const _InspectGrnDialog({
    required this.documentNo,
    required this.orderedMilli,
  });
  final String documentNo;
  final int orderedMilli;

  @override
  State<_InspectGrnDialog> createState() => _InspectGrnDialogState();
}

class _InspectGrnDialogState extends State<_InspectGrnDialog> {
  late final TextEditingController _accepted = TextEditingController(
    text: ModuleFoundation.quantity(widget.orderedMilli),
  );
  final _reason = TextEditingController(text: 'Physically verified at counter');
  bool _verified = true;
  String? _error;

  @override
  void dispose() {
    _accepted.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Inspect ${widget.documentNo}'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _verified,
            onChanged: (v) => setState(() => _verified = v ?? false),
            title: const Text('Goods physically inspected & verified'),
          ),
          TextField(
            controller: _accepted,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText:
                  'Accepted qty (max ${ModuleFoundation.quantity(widget.orderedMilli)}) *',
              helperText: 'Enter less than ordered for partial receipt',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Inspection note *',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          try {
            final acceptedMilli = ModuleFoundation.parseMilli(_accepted.text);
            if (acceptedMilli <= 0 || acceptedMilli > widget.orderedMilli) {
              setState(() => _error = 'Accepted qty must be between 1 and ordered qty.');
              return;
            }
            if (_reason.text.trim().isEmpty) {
              setState(() => _error = 'Inspection note is required.');
              return;
            }
            Navigator.pop(context, (
              verified: _verified,
              acceptedMilli: acceptedMilli,
              reason: _reason.text.trim(),
            ));
          } catch (e) {
            setState(() => _error = '$e');
          }
        },
        child: const Text('Accept receipt'),
      ),
    ],
  );
}

class _CaptureInvoiceDialog extends StatefulWidget {
  const _CaptureInvoiceDialog({
    required this.documentNo,
    required this.allowAdditionalCharges,
  });
  final String documentNo;
  final bool allowAdditionalCharges;

  @override
  State<_CaptureInvoiceDialog> createState() => _CaptureInvoiceDialogState();
}

class _CaptureInvoiceDialogState extends State<_CaptureInvoiceDialog> {
  final _bill = TextEditingController();
  final _charges = TextEditingController(text: '0');
  final _chargeNote = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _bill.dispose();
    _charges.dispose();
    _chargeNote.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Capture Invoice · ${widget.documentNo}'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _bill,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Supplier bill number *',
              hintText: 'e.g. SUP-INV-2026-01',
              border: OutlineInputBorder(),
            ),
          ),
          if (widget.allowAdditionalCharges) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _charges,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Additional charges ₹ (freight/packing)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _chargeNote,
              decoration: const InputDecoration(
                labelText: 'Charges note (optional)',
                hintText: 'e.g. Auto transport fee',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          try {
            if (_bill.text.trim().isEmpty) {
              setState(() => _error = 'Supplier bill number is required.');
              return;
            }
            final chargesPaise = widget.allowAdditionalCharges &&
                    _charges.text.trim().isNotEmpty
                ? ModuleFoundation.parsePaise(_charges.text)
                : 0;
            Navigator.pop(context, (
              bill: _bill.text.trim(),
              chargesPaise: chargesPaise,
              note: _chargeNote.text.trim(),
            ));
          } catch (e) {
            setState(() => _error = '$e');
          }
        },
        child: const Text('Save invoice draft'),
      ),
    ],
  );
}
