import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/print/print_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'returns_service.dart';

class ReturnsPage extends StatefulWidget {
  const ReturnsPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<ReturnsPage> {
  late final ReturnsService _service = ReturnsService(
    widget.database,
    controller: widget.controller,
  );
  late Future<ReturnsSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  String _historyFilter = 'ALL';
  final TextEditingController _historySearch = TextEditingController();
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'returns',
      title: 'Sales Returns',
      icon: Icons.assignment_return_outlined,
    ),
    UiItem(
      id: 'refunds',
      title: 'Refunds',
      icon: Icons.currency_rupee_outlined,
    ),
    UiItem(
      id: 'exchanges',
      title: 'Exchanges',
      icon: Icons.swap_horiz_outlined,
    ),
    UiItem(
      id: 'damaged',
      title: 'Inspection',
      icon: Icons.inventory_outlined,
    ),
    UiItem(
      id: 'approvals',
      title: 'Approvals',
      icon: Icons.fact_check_outlined,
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
    _historySearch.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _snapshot = _service.load();
    });
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
    if (p.can(ReturnsFunctionKeys.overviewOpen)) _tabs[0],
    if (p.can(ReturnsFunctionKeys.submitReturnRequest)) _tabs[1],
    if (p.canAny([
      ReturnsFunctionKeys.calculateRefundableBalance,
      ReturnsFunctionKeys.processRefund,
      ReturnsFunctionKeys.creditBalanceAdjustmentHandoff,
      ReturnsFunctionKeys.storeCreditHandoff,
    ]))
      _tabs[2],
    if (p.canAny([
      ReturnsFunctionKeys.calculateExchangeDifference,
      ReturnsFunctionKeys.postReplacement,
    ]))
      _tabs[3],
    if (p.canAny([
      ReturnsFunctionKeys.approveSellableRestock,
      ReturnsFunctionKeys.quarantineReturn,
      ReturnsFunctionKeys.supplierReturnHandoff,
    ]))
      _tabs[4],
    if (p.canAny([
      ReturnsFunctionKeys.evaluateApprovalAuthority,
      ReturnsFunctionKeys.decisionAuditTrail,
    ]))
      _tabs[5],
    if (p.can(ReturnsFunctionKeys.customerReturnHistory)) _tabs[6],
  ];

  Color _statusColor(ColorScheme colors, String status) => switch (status) {
    'POSTED' ||
    'APPROVED' ||
    'CONFIRMED' ||
    'SELLABLE' ||
    'ISSUED' ||
    'APPLIED' ||
    'CREDIT_APPLIED' => const Color(0xFF15803D),
    'DRAFT' ||
    'REQUESTED' ||
    'PENDING' ||
    'EXPIRED' ||
    'DISPATCHED' => const Color(0xFFD97706),
    'REJECTED' || 'VOID' || 'DAMAGED' || 'FAILED' => const Color(0xFFDC2626),
    _ => colors.outline,
  };

  bool _canApproveRow(ModulePolicySnapshot p, Map<String, Object?> row) =>
      row['status'] == 'DRAFT' &&
      p.isSupervisor &&
      (p.actorRoleCode.toUpperCase() == 'OWNER' ||
          row['requested_by'] != '${p.actorUserId}') &&
      p.can(ReturnsFunctionKeys.evaluateApprovalAuthority);

  Future<void> _openReturnDialog(ReturnsSnapshot data) async {
    if (data.sales.isEmpty) {
      _snack('No posted Sales invoices found in this branch yet.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SaleReturnDialog(sales: data.sales, service: _service),
    );
    if (saved == true && mounted) {
      _snack('Return request saved.');
      _refresh();
    }
  }

  Future<void> _review(Map<String, Object?> row, bool approve) async {
    final code = ReturnsService.shortReturnCode(row);
    final decision = await showModuleDecision(
      context,
      title: approve ? 'Approve return $code' : 'Reject return $code',
      confirmLabel: approve ? 'Approve return' : 'Reject return',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.reviewReturn(
        row['return_uid'] as String,
        approve: approve,
        expectedVersion: ModuleFoundation.number(row['row_version']),
        reason: decision.reason,
      );
      _snack(approve ? '$code approved & posted.' : '$code rejected.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _inspect(Map<String, Object?> row, String condition) async {
    final code = ReturnsService.shortReturnCode(row);
    final decision = await showModuleDecision(
      context,
      title: 'Inspect $code: $condition',
      confirmLabel: 'Confirm inspection',
      physical: true,
    );
    if (decision == null || !mounted) return;
    try {
      await _service.inspectReturn(
        row['return_uid'] as String,
        condition: condition,
        physicallyReceived: decision.physicallyVerified,
        reason: decision.reason,
      );
      if (condition == 'SELLABLE') {
        AppDataProvider.shared.notifyCatalogChanged();
      }
      _snack(
        condition == 'SELLABLE'
            ? '$code inspected SELLABLE — stock restocked in Inventory.'
            : '$code marked $condition (quarantined).',
      );
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openRefundDialog(
    ReturnsSnapshot data,
    Map<String, Object?> retRow,
  ) async {
    final remaining = data.remainingRefundablePaise(retRow);
    if (remaining <= 0) {
      _snack('No remaining refundable balance on this return.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ProcessRefundDialog(
        returnRow: retRow,
        remainingPaise: remaining,
        policy: data.policy,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _snack('Refund settlement recorded.');
      _refresh();
    }
  }

  Future<void> _confirmPendingRefund(Map<String, Object?> py) async {
    final decision = await showModuleDecision(
      context,
      title: 'Confirm ${py['method']} refund',
      confirmLabel: 'Confirm settled',
      fieldLabel: 'UTR / Transaction reference *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.confirmRefundPayment(
        paymentUid: '${py['payment_uid']}',
        referenceCode: decision.reason,
      );
      _snack('Refund marked CONFIRMED.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openExchangeDialog(ReturnsSnapshot data) async {
    final exchangedUids = {
      for (final e in data.exchanges) '${e['source_uid'] ?? ''}',
    };
    final eligible = data.returns
        .where(
          (r) =>
              r['status'] == 'POSTED' &&
              !exchangedUids.contains('${r['return_uid']}'),
        )
        .toList();
    if (eligible.isEmpty) {
      _snack('Approve a return first before posting an exchange.');
      return;
    }
    if (data.items.isEmpty) {
      _snack('No active products available for replacement.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ExchangeDialog(
        eligibleReturns: eligible,
        items: data.items,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      AppDataProvider.shared.notifyCatalogChanged();
      _snack('Product exchange posted & replacement stock updated.');
      _refresh();
    }
  }

  Future<void> _openSupplierReturnDialog(
    ReturnsSnapshot data,
    Map<String, Object?> retRow,
  ) async {
    if (data.suppliers.isEmpty) {
      _snack('Add an active supplier in Suppliers module first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierReturnDialog(
        returnRow: retRow,
        suppliers: data.suppliers,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _snack('Supplier return escalation created.');
      _refresh();
    }
  }

  Future<void> _dispatchSupplierReturn(
    ReturnsSnapshot data,
    Map<String, Object?> step,
  ) async {
    if (data.items.isEmpty) {
      _snack('No items available to dispatch.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierDispatchDialog(
        step: step,
        items: data.items,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      AppDataProvider.shared.notifyCatalogChanged();
      _snack('Dispatched to supplier & outward stock logged.');
      _refresh();
    }
  }

  Future<void> _applySupplierCredit(Map<String, Object?> step) async {
    final decision = await showModuleDecision(
      context,
      title: 'Apply supplier credit note',
      confirmLabel: 'Apply credit note',
      fieldLabel: 'Supplier credit note number *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.applySupplierCreditAdjustment(
        stepUid: '${step['record_uid']}',
        creditNoteRef: decision.reason,
        reason: 'Verified supplier credit note',
      );
      _snack('Supplier credit note applied.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _printReturnSlip(Map<String, Object?> retRow) async {
    try {
      final code = ReturnsService.shortReturnCode(retRow);
      final lines = await _service.returnLines(
        ModuleFoundation.number(retRow['return_id']),
      );
      final bytes = await PrintEngine.tablePdf(
        branding: (await BillPrinterConfig.resolveBusinessHeader(widget.database)).branding,
        title: 'Return Credit Note $code',
        details: [
          'Status: ${retRow['status']}',
          'Original Bill: ${ReturnsService.shortBillCode(retRow)}',
          'Total: ${ModuleFoundation.rupees(ModuleFoundation.number(retRow['total_paise']))}',
        ],
        headers: ['Item', 'Qty', 'Refund'],
        rows: [
          for (final l in lines)
            [
              '${l['item_name'] ?? 'Item'}',
              '${ModuleFoundation.quantity(ModuleFoundation.number(l['qty_milli']))} ${l['unit_code'] ?? ''}',
              ModuleFoundation.rupees(
                ModuleFoundation.number(l['line_total_paise']),
              ),
            ],
        ],
      );
      await PrintEngine.printPdf(
        bytes: bytes,
        name: 'Return_$code',
        authorize: () async {
          final policy = await _service.foundation.loadPolicy();
          if (!policy.can(ReturnsFunctionKeys.customerReturnHistory)) {
            throw StateError('Return print access denied');
          }
        },
      );
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _showReturnDetails(
    ReturnsSnapshot data,
    Map<String, Object?> retRow,
  ) async {
    final code = ReturnsService.shortReturnCode(retRow);
    final total = ModuleFoundation.rupees(
      ModuleFoundation.number(retRow['total_paise']),
    );
    final insp = data.damagedMovements
        .where((i) => '${i['source_uid']}' == '${retRow['return_uid']}')
        .toList();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _service.returnLines(
              ModuleFoundation.number(retRow['return_id']),
            ),
            builder: (context, result) {
              if (result.hasError) return Text('${result.error}');
              if (!result.hasData) {
                return const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final lines = result.requireData;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Return $code · ${retRow['status']}',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        total,
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Theme.of(ctx).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Bill ${ReturnsService.shortBillCode(retRow)}'
                    '${insp.isNotEmpty ? ' · Inspection: ${insp.first['state']}' : ''}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final l = lines[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${l['item_name'] ?? 'Item'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${ModuleFoundation.quantity(ModuleFoundation.number(l['qty_milli']))} ${l['unit_code'] ?? ''}',
                          ),
                          trailing: Text(
                            ModuleFoundation.rupees(
                              ModuleFoundation.number(l['line_total_paise']),
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _printReturnSlip(retRow);
                      },
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text('Print Slip'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ReturnsSnapshot>(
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
        return const Center(child: Text('No Returns submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('returns-submodules'),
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

  Widget _buildTab(ReturnsSnapshot data, String id) => switch (id) {
    'overview' => _buildOverview(data),
    'returns' => _buildSalesReturns(data),
    'refunds' => _buildRefunds(data),
    'exchanges' => _buildExchanges(data),
    'damaged' => _buildInspection(data),
    'approvals' => _buildApprovals(data),
    'history' => _buildHistory(data),
    _ => const SizedBox.shrink(),
  };

  Widget _buildOverview(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final pendingApprovals = data.returns
        .where((r) => r['status'] == 'DRAFT')
        .length;

    final tiles = <(String, String, String, IconData, Color, String)>[
      if (p.can(ReturnsFunctionKeys.todayReturnCount))
        (
          'Today Returns',
          '${data.todayReturnCount}',
          '$pendingApprovals awaiting approval',
          Icons.assignment_return_rounded,
          colors.primary,
          'returns',
        ),
      if (p.can(ReturnsFunctionKeys.approvedReturnValue))
        (
          'Approved Value',
          ModuleFoundation.rupees(data.approvedReturnValuePaise),
          '${data.exchanges.length} exchanges',
          Icons.verified_rounded,
          const Color(0xFF15803D),
          'history',
        ),
      if (p.can(ReturnsFunctionKeys.pendingRefundSummary))
        (
          'Pending Refunds',
          ModuleFoundation.rupees(data.pendingRefundPaise),
          '${data.pendingRefundCount} open payouts',
          Icons.pending_actions_rounded,
          const Color(0xFFD97706),
          'refunds',
        ),
      if (p.can(ReturnsFunctionKeys.calculateRefundableBalance))
        (
          'Confirmed Paid',
          ModuleFoundation.rupees(data.totalRefundedPaise),
          'Verified payouts',
          Icons.payments_rounded,
          const Color(0xFF0284C7),
          'refunds',
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Quick action strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if ([
                ReturnsFunctionKeys.submitReturnRequest,
                ReturnsFunctionKeys.lookupOriginalInvoice,
                ReturnsFunctionKeys.calculateReturnValue,
              ].every(p.can)) ...[
                FilledButton.icon(
                  onPressed: () => _openReturnDialog(data),
                  icon: const Icon(Icons.assignment_return_rounded, size: 18),
                  label: const Text('Request Return'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (p.can(ReturnsFunctionKeys.postReplacement)) ...[
                OutlinedButton.icon(
                  onPressed: () => _openExchangeDialog(data),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('New Exchange'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (p.can(ReturnsFunctionKeys.calculateRefundableBalance))
                OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedId = 'refunds'),
                  icon: const Icon(Icons.currency_rupee_rounded, size: 18),
                  label: const Text('Refunds'),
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
            final w = constraints.maxWidth < 500
                ? (constraints.maxWidth - 10) / 2
                : (constraints.maxWidth - 30) / 4;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final t in tiles)
                  SizedBox(
                    width: w,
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
                        onTap: () => setState(() => _selectedId = t.$6),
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
                                      color: t.$5.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(t.$4, size: 19, color: t.$5),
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
                                t.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                t.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                t.$3,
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

        Row(
          children: [
            Icon(Icons.history_rounded, size: 19, color: colors.primary),
            const SizedBox(width: 8),
            Text(
              'Recent return cases',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (data.returns.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _selectedId = 'history'),
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (data.returns.isEmpty)
          const _EmptyStateCard(
            icon: Icons.assignment_return_outlined,
            title: 'No return cases yet',
            subtitle:
                'Request a return from any posted Sales invoice to begin.',
          )
        else
          for (final r in data.returns.take(5))
            _buildCompactReturnTile(data, r),
      ],
    );
  }

  Widget _buildSalesReturns(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final inspections = {
      for (final i in data.damagedMovements) '${i['source_uid']}': i,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    'Sales Returns',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _BadgePill(
                    label: '${data.returns.length}',
                    color: colors.primary,
                  ),
                ],
              ),
            ),
            if ([
              ReturnsFunctionKeys.submitReturnRequest,
              ReturnsFunctionKeys.lookupOriginalInvoice,
              ReturnsFunctionKeys.calculateReturnValue,
            ].every(p.can))
              FilledButton.icon(
                onPressed: () => _openReturnDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Request return'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (data.returns.isEmpty)
          const _EmptyStateCard(
            icon: Icons.assignment_return_outlined,
            title: 'No sales returns yet',
            subtitle:
                'Tap Request return to select full or partial items from a posted bill.',
          )
        else
          for (final r in data.returns)
            _buildReturnActionCard(
              data,
              r,
              inspection: inspections['${r['return_uid']}'],
            ),
      ],
    );
  }

  Widget _buildRefunds(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final pendingReturns = data.returns
        .where((r) => data.remainingRefundablePaise(r) > 0)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          'Refund Management',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Process Cash, UPI/Card/Bank, Credit Adjustment, or Store Credit payouts within approved return limits.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),

        // Pending refund entitlements
        Row(
          children: [
            Text(
              'Pending Refund Entitlements',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            _BadgePill(
              label: '${pendingReturns.length}',
              color: const Color(0xFFD97706),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (pendingReturns.isEmpty)
          const _EmptyStateCard(
            icon: Icons.check_circle_outline_rounded,
            iconColor: Color(0xFF15803D),
            title: 'All approved returns are settled',
            subtitle: 'Zero unpaid refund balances remaining.',
          )
        else
          for (final r in pendingReturns)
            Builder(
              builder: (_) {
                final code = ReturnsService.shortReturnCode(r);
                final rem = data.remainingRefundablePaise(r);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFD97706).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.currency_rupee_rounded,
                          color: Color(0xFFD97706),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$code · Bill ${ReturnsService.shortBillCode(r)}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Refundable balance: ${ModuleFoundation.rupees(rem)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (p.canAny([
                        ReturnsFunctionKeys.processRefund,
                        ReturnsFunctionKeys.creditBalanceAdjustmentHandoff,
                        ReturnsFunctionKeys.storeCreditHandoff,
                      ]))
                        FilledButton(
                          onPressed: () => _openRefundDialog(data, r),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('Process Refund'),
                        ),
                    ],
                  ),
                );
              },
            ),

        const SizedBox(height: 18),
        Text(
          'Settlement & Credit History',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (data.refunds.isEmpty && data.creditAdjustments.isEmpty)
          const _EmptyStateCard(
            icon: Icons.payments_outlined,
            title: 'No refund settlements recorded yet',
            subtitle: 'Processed payouts and store credits will appear here.',
          )
        else ...[
          for (final py in data.refunds)
            Builder(
              builder: (_) {
                final st = '${py['payment_status'] ?? 'PENDING'}'.toUpperCase();
                final color = _statusColor(colors, st);
                final isPending = st == 'PENDING';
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
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          isPending
                              ? Icons.schedule_rounded
                              : Icons.check_circle_outline_rounded,
                          color: color,
                          size: 19,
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
                                  '${py['method']} Refund',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _BadgePill(label: st, color: color),
                              ],
                            ),
                            Text(
                              '${py['return_no'] ?? ''}'
                              '${py['reference_code'] != null ? ' · Ref: ${py['reference_code']}' : ''}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            ModuleFoundation.rupees(
                              ModuleFoundation.number(py['amount_paise']),
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (isPending && p.can(ReturnsFunctionKeys.processRefund))
                            TextButton(
                              onPressed: () => _confirmPendingRefund(py),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ),
                              child: const Text('Confirm'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          for (final adj in data.creditAdjustments)
            Container(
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
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFF15803D).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.card_giftcard_rounded,
                      color: Color(0xFF15803D),
                      size: 19,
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
                              adj['step_kind'] == 'STORE_CREDIT'
                                  ? 'Store Credit ${adj['document_no']}'
                                  : 'Credit Adjustment',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _BadgePill(
                              label: '${adj['state']}',
                              color: const Color(0xFF15803D),
                            ),
                          ],
                        ),
                        Text(
                          '${adj['note'] ?? ''}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(adj['charge_paise']),
                    ),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildExchanges(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Text(
                    'Product Exchanges',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _BadgePill(
                    label: '${data.exchanges.length}',
                    color: colors.primary,
                  ),
                ],
              ),
            ),
            if (p.can(ReturnsFunctionKeys.postReplacement))
              FilledButton.icon(
                onPressed: () => _openExchangeDialog(data),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('New Exchange'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Replace returned goods with another product, calculate exact price difference, and update Inventory automatically.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        if (data.exchanges.isEmpty)
          const _EmptyStateCard(
            icon: Icons.swap_horiz_rounded,
            title: 'No product exchanges yet',
            subtitle:
                'Tap New Exchange on an approved return to post a replacement.',
          )
        else
          for (final ex in data.exchanges)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF15803D).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF15803D).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.swap_horiz_rounded,
                      color: Color(0xFF15803D),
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
                              '${ex['document_no']}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const _BadgePill(
                              label: 'POSTED',
                              color: Color(0xFF15803D),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Replacement: ${ex['counterparty_ref'] ?? ''}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${ex['note'] ?? ''}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(ex['charge_paise']),
                    ),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildInspection(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final inspections = {
      for (final i in data.damagedMovements) '${i['source_uid']}': i,
    };
    final postedReturns = data.returns
        .where((r) => r['status'] == 'POSTED')
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          'Physical Inspection & Damaged Goods',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Only SELLABLE inspected items restock Inventory. DAMAGED / EXPIRED items are quarantined and can be returned to supplier.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        if (postedReturns.isEmpty)
          const _EmptyStateCard(
            icon: Icons.inventory_2_outlined,
            title: 'No approved returns awaiting inspection',
            subtitle: 'Approve a return request to inspect physical condition.',
          )
        else
          for (final r in postedReturns)
            Builder(
              builder: (_) {
                final insp = inspections['${r['return_uid']}'];
                final inspState = insp?['state']?.toString();
                final isQuarantined =
                    inspState == 'DAMAGED' || inspState == 'EXPIRED';
                final hasSupRet = data.supplierReturns.any(
                  (s) => '${s['source_uid']}' == '${r['return_uid']}',
                );
                return _buildReturnActionCard(
                  data,
                  r,
                  inspection: insp,
                  extraActions: [
                    if (isQuarantined &&
                        !hasSupRet &&
                        p.can(ReturnsFunctionKeys.supplierReturnHandoff))
                      OutlinedButton.icon(
                        onPressed: () => _openSupplierReturnDialog(data, r),
                        icon: const Icon(Icons.local_shipping_outlined, size: 17),
                        label: const Text('Return to Supplier'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                );
              },
            ),

        if (data.supplierReturns.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Supplier Return Escalations',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (final s in data.supplierReturns)
            Builder(
              builder: (_) {
                final st = '${s['state'] ?? 'REQUESTED'}'.toUpperCase();
                final color = _statusColor(colors, st);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '${s['document_no']} · ${s['counterparty_ref'] ?? 'Supplier'}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          _BadgePill(label: st, color: color),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${s['note'] ?? ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (st == 'REQUESTED' &&
                              p.can(
                                ReturnsFunctionKeys
                                    .supplierDispatchStockHandoff,
                              ))
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _dispatchSupplierReturn(data, s),
                              icon: const Icon(
                                Icons.local_shipping_rounded,
                                size: 17,
                              ),
                              label: const Text('Dispatch Stock'),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          if (st == 'DISPATCHED' &&
                              p.can(
                                ReturnsFunctionKeys.supplierCreditAdjustment,
                              ))
                            FilledButton.icon(
                              onPressed: () => _applySupplierCredit(s),
                              icon: const Icon(
                                Icons.receipt_long_rounded,
                                size: 17,
                              ),
                              label: const Text('Apply Credit Note'),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                        ],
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

  Widget _buildApprovals(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final drafts = data.returns.where((r) => r['status'] == 'DRAFT').toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Text(
              'Approval Inbox',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            _BadgePill(
              label: '${drafts.length} pending',
              color: const Color(0xFFD97706),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (drafts.isEmpty)
          const _EmptyStateCard(
            icon: Icons.fact_check_outlined,
            iconColor: Color(0xFF15803D),
            title: 'No pending return approvals',
            subtitle: 'All submitted return requests have been reviewed.',
          )
        else
          for (final r in drafts) _buildReturnActionCard(data, r),

        if (p.can(ReturnsFunctionKeys.decisionAuditTrail)) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Icon(Icons.policy_outlined, size: 19, color: colors.primary),
              const SizedBox(width: 8),
              Text(
                'Decision Audit Trail',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (data.auditTrail.isEmpty)
            const _EmptyStateCard(
              icon: Icons.history_edu_outlined,
              title: 'No review decisions yet',
              subtitle: 'Actor, decision, and reason chronology appears here.',
            )
          else
            for (final a in data.auditTrail)
              Builder(
                builder: (_) {
                  final st = '${a['state'] ?? 'REQUESTED'}'.toUpperCase();
                  final color = _statusColor(colors, st);
                  final code = ReturnsService.shortReturnCode(a);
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              code,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _BadgePill(label: st, color: color),
                            const Spacer(),
                            Text(
                              ModuleFoundation.rupees(
                                ModuleFoundation.number(a['amount_paise']),
                              ),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Requested by #${a['requested_by']}'
                          '${a['decided_by'] != null ? ' · Decided by #${a['decided_by']}' : ''}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if ('${a['reason'] ?? ''}'.isNotEmpty)
                          Text(
                            'Reason: ${a['reason']}',
                            style: theme.textTheme.bodySmall,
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

  Future<void> _exportAnalyticsCsv() async {
    try {
      final csv = await _service.exportReturnHistoryCsv();
      await Clipboard.setData(ClipboardData(text: csv));
      _snack('Return analytics CSV copied to clipboard.');
    } catch (e) {
      _snack('$e');
    }
  }

  Widget _buildHistory(ReturnsSnapshot data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canAnalytics = data.policy.can(ReturnsFunctionKeys.analyticsHandoff);
    final q = _historySearch.text.trim().toLowerCase();
    final filtered = data.returns.where((r) {
      final st = '${r['status'] ?? ''}'.toUpperCase();
      if (_historyFilter != 'ALL' && st != _historyFilter) return false;
      if (q.isEmpty) return true;
      final code = ReturnsService.shortReturnCode(r).toLowerCase();
      final bill = ReturnsService.shortBillCode(r).toLowerCase();
      final cust = '${r['customer_name'] ?? ''}'.toLowerCase();
      return code.contains(q) ||
          bill.contains(q) ||
          cust.contains(q) ||
          '${r['return_no']}'.toLowerCase().contains(q);
    }).toList();

    int countStatus(String s) => s == 'ALL'
        ? data.returns.length
        : data.returns
              .where((r) => '${r['status'] ?? ''}'.toUpperCase() == s)
              .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Return History',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (canAnalytics)
              OutlinedButton.icon(
                onPressed: data.returns.isEmpty ? null : _exportAnalyticsCsv,
                icon: const Icon(Icons.download_outlined, size: 17),
                label: const Text('Export CSV'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        if (canAnalytics && data.returns.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Approved: ${ModuleFoundation.rupees(data.approvedReturnValuePaise)}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Refunded: ${ModuleFoundation.rupees(data.totalRefundedPaise)}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF15803D),
                  ),
                ),
                Text(
                  'Exchanges: ${data.exchanges.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: TextField(
            controller: _historySearch,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search by return code, bill or customer...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              isDense: true,
              filled: true,
              fillColor: colors.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final e in const [
                ('ALL', 'All'),
                ('DRAFT', 'Draft'),
                ('POSTED', 'Posted'),
                ('VOID', 'Rejected'),
              ]) ...[
                ChoiceChip(
                  label: Text('${e.$2} (${countStatus(e.$1)})'),
                  selected: _historyFilter == e.$1,
                  onSelected: (_) => setState(() => _historyFilter = e.$1),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const _EmptyStateCard(
            icon: Icons.history_rounded,
            title: 'No matching return records',
            subtitle: 'Try changing the status filter or search query.',
          )
        else
          for (final r in filtered) _buildCompactReturnTile(data, r),
      ],
    );
  }

  Widget _buildCompactReturnTile(
    ReturnsSnapshot data,
    Map<String, Object?> r,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = ReturnsService.shortReturnCode(r);
    final billCode = ReturnsService.shortBillCode(r);
    final st = '${r['status'] ?? 'DRAFT'}'.toUpperCase();
    final color = _statusColor(colors, st);
    final insp = data.damagedMovements
        .where((i) => '${i['source_uid']}' == '${r['return_uid']}')
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showReturnDetails(data, r),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    st == 'POSTED'
                        ? Icons.check_circle_outline_rounded
                        : st == 'VOID'
                        ? Icons.cancel_outlined
                        : Icons.assignment_return_rounded,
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
                            code,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _BadgePill(label: st, color: color),
                          if (insp.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            _BadgePill(
                              label: '${insp.first['state']}',
                              color: _statusColor(
                                colors,
                                '${insp.first['state']}',
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Bill $billCode'
                        '${r['customer_name'] != null ? ' · ${r['customer_name']}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(r['total_paise']),
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReturnActionCard(
    ReturnsSnapshot data,
    Map<String, Object?> r, {
    Map<String, Object?>? inspection,
    List<Widget> extraActions = const [],
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = data.policy;
    final code = ReturnsService.shortReturnCode(r);
    final billCode = ReturnsService.shortBillCode(r);
    final st = '${r['status'] ?? 'DRAFT'}'.toUpperCase();
    final color = _statusColor(colors, st);
    final rem = data.remainingRefundablePaise(r);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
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
                        Text(
                          code,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _BadgePill(label: st, color: color),
                        if (inspection != null) ...[
                          const SizedBox(width: 6),
                          _BadgePill(
                            label: '${inspection['state']}',
                            color: _statusColor(
                              colors,
                              '${inspection['state']}',
                            ),
                          ),
                        ],
                        const Spacer(),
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
                    const SizedBox(height: 3),
                    Text(
                      'Bill $billCode'
                      '${r['customer_name'] != null ? ' · ${r['customer_name']}' : ''}'
                      '${r['review_reason'] != null ? ' · ${r['review_reason']}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _showReturnDetails(data, r),
                          icon: const Icon(Icons.visibility_outlined, size: 16),
                          label: const Text('Items'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        if (_canApproveRow(p, r)) ...[
                          if (p.can(ReturnsFunctionKeys.postSaleReturn))
                            FilledButton.icon(
                              onPressed: () => _review(r, true),
                              icon: const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 16,
                              ),
                              label: const Text('Approve'),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          TextButton.icon(
                            onPressed: () => _review(r, false),
                            icon: Icon(
                              Icons.cancel_outlined,
                              size: 16,
                              color: colors.error,
                            ),
                            label: Text(
                              'Reject',
                              style: TextStyle(color: colors.error),
                            ),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                        if (st == 'POSTED' &&
                            inspection == null &&
                            p.isSupervisor) ...[
                          if (p.can(ReturnsFunctionKeys.approveSellableRestock))
                            FilledButton.tonalIcon(
                              onPressed: () => _inspect(r, 'SELLABLE'),
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                size: 16,
                              ),
                              label: const Text('Inspect sellable'),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          if (p.can(ReturnsFunctionKeys.quarantineReturn)) ...[
                            OutlinedButton(
                              onPressed: () => _inspect(r, 'DAMAGED'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Damaged'),
                            ),
                            OutlinedButton(
                              onPressed: () => _inspect(r, 'EXPIRED'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Expired'),
                            ),
                          ],
                        ],
                        if (st == 'POSTED' &&
                            rem > 0 &&
                            p.can(ReturnsFunctionKeys.processRefund))
                          FilledButton.icon(
                            onPressed: () => _openRefundDialog(data, r),
                            icon: const Icon(
                              Icons.currency_rupee_rounded,
                              size: 16,
                            ),
                            label: const Text('Refund'),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ...extraActions,
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({required this.label, required this.color});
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

class _EmptyStateCard extends StatelessWidget {
  const _EmptyStateCard({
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

/// Request Full or Partial Sale Return dialog with per-line qty steppers.
class _SaleReturnDialog extends StatefulWidget {
  const _SaleReturnDialog({required this.sales, required this.service});
  final List<Map<String, Object?>> sales;
  final ReturnsService service;

  @override
  State<_SaleReturnDialog> createState() => _SaleReturnDialogState();
}

class _SaleReturnDialogState extends State<_SaleReturnDialog> {
  late int _saleId = ModuleFoundation.number(widget.sales.first['sale_id']);
  List<Map<String, Object?>> _lines = const [];
  final Map<int, int> _selectedQty = {};
  String _intentMethod = 'CASH';
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _error;
  final _reason = TextEditingController();
  final _requestUid = 'ret-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    _loadQuote();
  }

  Future<void> _loadQuote() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _lines = const [];
      _selectedQty.clear();
    });
    try {
      final q = await widget.service.quoteSaleReturn(_saleId);
      if (!mounted) return;
      setState(() {
        _lines = q;
        for (final l in q) {
          final id = l['sale_line_id'] as int;
          _selectedQty[id] = ModuleFoundation.number(l['return_qty_milli']);
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _stepLine(Map<String, Object?> line, int delta) {
    final id = line['sale_line_id'] as int;
    final maxQty = ModuleFoundation.number(line['remaining_qty_milli']);
    final current = _selectedQty[id] ?? 0;
    final next = (current + delta).clamp(0, maxQty);
    setState(() => _selectedQty[id] = next);
  }

  int _estimatedValueFor(Map<String, Object?> line) {
    final id = line['sale_line_id'] as int;
    final wanted = _selectedQty[id] ?? 0;
    final maxQty = ModuleFoundation.number(line['remaining_qty_milli']);
    final maxVal = ModuleFoundation.number(line['return_value_paise']);
    if (wanted <= 0 || maxQty <= 0) return 0;
    if (wanted == maxQty) return maxVal;
    return (BigInt.from(maxVal) * BigInt.from(wanted) ~/ BigInt.from(maxQty))
        .toInt();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final totalSelected = _lines.fold<int>(
      0,
      (sum, l) => sum + _estimatedValueFor(l),
    );
    return AlertDialog(
      title: const Text('Request Sale Return'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<int>(
                initialValue: _saleId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Original posted bill *',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final s in widget.sales)
                    DropdownMenuItem(
                      value: ModuleFoundation.number(s['sale_id']),
                      child: Text(
                        '${ReturnsService.shortBillCode(s)} · '
                        '${ModuleFoundation.rupees(ModuleFoundation.number(s['total_paise']))}'
                        '${s['customer_name'] != null ? ' (${s['customer_name']})' : ''}',
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v != null) {
                          _saleId = v;
                          _loadQuote();
                        }
                      },
              ),
              const SizedBox(height: 12),
              if (_loading)
                const LinearProgressIndicator(minHeight: 2)
              else if (_loadError != null)
                Text(_loadError!, style: TextStyle(color: colors.error))
              else ...[
                Text(
                  'Select full or partial quantities:',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                for (final l in _lines)
                  Builder(
                    builder: (_) {
                      final id = l['sale_line_id'] as int;
                      final sel = _selectedQty[id] ?? 0;
                      final maxQty = ModuleFoundation.number(
                        l['remaining_qty_milli'],
                      );
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${l['item_name_snapshot']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Max ${ModuleFoundation.quantity(maxQty)} · '
                                    '${ModuleFoundation.rupees(_estimatedValueFor(l))}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Decrease return qty',
                              visualDensity: VisualDensity.compact,
                              onPressed: _saving || sel <= 0
                                  ? null
                                  : () => _stepLine(l, -1000),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            Text(
                              ModuleFoundation.quantity(sel),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Increase return qty',
                              visualDensity: VisualDensity.compact,
                              onPressed: _saving || sel >= maxQty
                                  ? null
                                  : () => _stepLine(l, 1000),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _intentMethod,
                  decoration: const InputDecoration(
                    labelText: 'Preferred refund method',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                    DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                    DropdownMenuItem(value: 'CARD', child: Text('Card')),
                    DropdownMenuItem(value: 'BANK', child: Text('Bank')),
                    DropdownMenuItem(
                      value: 'CREDIT',
                      child: Text('Credit Adjustment'),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) {
                          if (v != null) setState(() => _intentMethod = v);
                        },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _reason,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Return reason *',
                    hintText: 'e.g. Wrong item packed',
                    border: OutlineInputBorder(),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Text('Return Value'),
                      const Spacer(),
                      Text(
                        ModuleFoundation.rupees(totalSelected),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: TextStyle(color: colors.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving || _loading || _loadError != null
              ? null
              : () async {
                  final activeQty = {
                    for (final e in _selectedQty.entries)
                      if (e.value > 0) e.key: e.value,
                  };
                  if (activeQty.isEmpty) {
                    setState(
                      () => _error = 'Select at least one item quantity.',
                    );
                    return;
                  }
                  setState(() {
                    _saving = true;
                    _error = null;
                  });
                  try {
                    final exactQuote = await widget.service.quoteSaleReturn(
                      _saleId,
                      quantities: activeQty,
                    );
                    final exactPaise = exactQuote.fold<int>(
                      0,
                      (sum, l) =>
                          sum +
                          ModuleFoundation.number(l['return_value_paise']),
                    );
                    await widget.service.postSaleReturn(
                      saleId: _saleId,
                      refundPaise: exactPaise,
                      method: _intentMethod,
                      reason: _reason.text,
                      quantitiesBySaleLine: activeQty,
                      requestUid: _requestUid,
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
          child: Text(_saving ? 'Submitting...' : 'Submit request'),
        ),
      ],
    );
  }
}

class _ProcessRefundDialog extends StatefulWidget {
  const _ProcessRefundDialog({
    required this.returnRow,
    required this.remainingPaise,
    required this.policy,
    required this.service,
  });

  final Map<String, Object?> returnRow;
  final int remainingPaise;
  final ModulePolicySnapshot policy;
  final ReturnsService service;

  @override
  State<_ProcessRefundDialog> createState() => _ProcessRefundDialogState();
}

class _ProcessRefundDialogState extends State<_ProcessRefundDialog> {
  late String _method = widget.policy.can(ReturnsFunctionKeys.processRefund)
      ? 'CASH'
      : widget.policy.can(ReturnsFunctionKeys.storeCreditHandoff)
      ? 'STORE_CREDIT'
      : 'CREDIT';
  late final TextEditingController _amount = TextEditingController(
    text: (widget.remainingPaise / 100).toStringAsFixed(2),
  );
  final _ref = TextEditingController();
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = ReturnsService.shortReturnCode(widget.returnRow);
    final p = widget.policy;
    return AlertDialog(
      title: Text('Process Refund · $code'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _method,
              decoration: const InputDecoration(
                labelText: 'Settlement method *',
                border: OutlineInputBorder(),
              ),
              items: [
                if (p.can(ReturnsFunctionKeys.processRefund)) ...const [
                  DropdownMenuItem(value: 'CASH', child: Text('Cash (Immediate)')),
                  DropdownMenuItem(value: 'UPI', child: Text('UPI (Pending)')),
                  DropdownMenuItem(value: 'CARD', child: Text('Card (Pending)')),
                  DropdownMenuItem(value: 'BANK', child: Text('Bank (Pending)')),
                ],
                if (p.can(ReturnsFunctionKeys.storeCreditHandoff))
                  const DropdownMenuItem(
                    value: 'STORE_CREDIT',
                    child: Text('Store Credit Voucher'),
                  ),
                if (p.can(ReturnsFunctionKeys.creditBalanceAdjustmentHandoff))
                  const DropdownMenuItem(
                    value: 'CREDIT',
                    child: Text('Credit Balance Adjustment'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _method = v);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Amount ₹ *',
                helperText:
                    'Max ${ModuleFoundation.rupees(widget.remainingPaise)}',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _ref,
              decoration: const InputDecoration(
                labelText: 'Reference / UTR (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reason,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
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
                    await widget.service.processRefund(
                      returnUid: '${widget.returnRow['return_uid']}',
                      amountPaise: ModuleFoundation.parsePaise(_amount.text),
                      method: _method,
                      referenceCode: _ref.text,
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
          child: Text(_saving ? 'Processing...' : 'Confirm Refund'),
        ),
      ],
    );
  }
}

class _ExchangeDialog extends StatefulWidget {
  const _ExchangeDialog({
    required this.eligibleReturns,
    required this.items,
    required this.service,
  });

  final List<Map<String, Object?>> eligibleReturns;
  final List<Map<String, Object?>> items;
  final ReturnsService service;

  @override
  State<_ExchangeDialog> createState() => _ExchangeDialogState();
}

class _ExchangeDialogState extends State<_ExchangeDialog> {
  late String _returnUid = '${widget.eligibleReturns.first['return_uid']}';
  late int _itemId = ModuleFoundation.number(widget.items.first['item_id']);
  final _qty = TextEditingController(text: '1');
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    super.dispose();
  }

  Map<String, Object?> get _selectedReturn => widget.eligibleReturns.firstWhere(
    (r) => '${r['return_uid']}' == _returnUid,
  );

  Map<String, Object?> get _selectedItem => widget.items.firstWhere(
    (i) => ModuleFoundation.number(i['item_id']) == _itemId,
  );

  ExchangeQuote? _quote() {
    try {
      return ReturnsService.calculateExchangeDifference(
        returnValuePaise: ModuleFoundation.number(
          _selectedReturn['total_paise'],
        ),
        replacementUnitPricePaise: ModuleFoundation.number(
          _selectedItem['selling_price_paise'],
        ),
        replacementQtyMilli: ModuleFoundation.parseMilli(_qty.text),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final q = _quote();
    return AlertDialog(
      title: const Text('Post Product Exchange'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _returnUid,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Approved return *',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in widget.eligibleReturns)
                  DropdownMenuItem(
                    value: '${r['return_uid']}',
                    child: Text(
                      '${ReturnsService.shortReturnCode(r)} · '
                      '${ModuleFoundation.rupees(ModuleFoundation.number(r['total_paise']))}',
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _returnUid = v);
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: _itemId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Replacement product *',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final i in widget.items)
                  DropdownMenuItem(
                    value: ModuleFoundation.number(i['item_id']),
                    child: Text(
                      '${i['item_name']} (${ModuleFoundation.rupees(ModuleFoundation.number(i['selling_price_paise']))})',
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _itemId = v);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Replacement qty *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reason,
              decoration: const InputDecoration(
                labelText: 'Exchange note',
                hintText: 'e.g. Swapped for Ghee Biscuit',
                border: OutlineInputBorder(),
              ),
            ),
            if (q != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Text('Return credit'),
                        const Spacer(),
                        Text(ModuleFoundation.rupees(q.returnValuePaise)),
                      ],
                    ),
                    Row(
                      children: [
                        const Text('Replacement total'),
                        const Spacer(),
                        Text(ModuleFoundation.rupees(q.replacementTotalPaise)),
                      ],
                    ),
                    const Divider(height: 12),
                    Row(
                      children: [
                        Text(
                          q.netDeltaPaise > 0
                              ? 'Customer pays'
                              : q.netDeltaPaise < 0
                              ? 'Refund difference'
                              : 'Equal swap',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const Spacer(),
                        Text(
                          ModuleFoundation.rupees(q.netDeltaPaise.abs()),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: colors.error)),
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
                    await widget.service.postReplacement(
                      returnUid: _returnUid,
                      replacementItemId: _itemId,
                      replacementQtyMilli: ModuleFoundation.parseMilli(
                        _qty.text,
                      ),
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
          child: Text(_saving ? 'Posting...' : 'Post Exchange'),
        ),
      ],
    );
  }
}

class _SupplierReturnDialog extends StatefulWidget {
  const _SupplierReturnDialog({
    required this.returnRow,
    required this.suppliers,
    required this.service,
  });

  final Map<String, Object?> returnRow;
  final List<Map<String, Object?>> suppliers;
  final ReturnsService service;

  @override
  State<_SupplierReturnDialog> createState() => _SupplierReturnDialogState();
}

class _SupplierReturnDialogState extends State<_SupplierReturnDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Escalate to Supplier Return'),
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
        const SizedBox(height: 10),
        TextField(
          controller: _reason,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Defect / vendor escalation reason *',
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
                  await widget.service.createSupplierReturnHandoff(
                    returnUid: '${widget.returnRow['return_uid']}',
                    supplierUid: _supUid,
                    amountPaise: ModuleFoundation.number(
                      widget.returnRow['total_paise'],
                    ),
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
        child: Text(_saving ? 'Saving...' : 'Create Escalation'),
      ),
    ],
  );
}

class _SupplierDispatchDialog extends StatefulWidget {
  const _SupplierDispatchDialog({
    required this.step,
    required this.items,
    required this.service,
  });

  final Map<String, Object?> step;
  final List<Map<String, Object?>> items;
  final ReturnsService service;

  @override
  State<_SupplierDispatchDialog> createState() =>
      _SupplierDispatchDialogState();
}

class _SupplierDispatchDialogState extends State<_SupplierDispatchDialog> {
  late int _itemId = ModuleFoundation.number(widget.items.first['item_id']);
  final _qty = TextEditingController(text: '1');
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Dispatch ${widget.step['document_no']}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<int>(
          initialValue: _itemId,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Product dispatched *',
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
        const SizedBox(height: 10),
        TextField(
          controller: _qty,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Dispatched qty *',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _note,
          decoration: const InputDecoration(
            labelText: 'Dispatch note *',
            hintText: 'e.g. Returned via supplier van',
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
                  await widget.service.dispatchSupplierReturn(
                    stepUid: '${widget.step['record_uid']}',
                    itemId: _itemId,
                    qtyMilli: ModuleFoundation.parseMilli(_qty.text),
                    reason: _note.text,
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
        child: Text(_saving ? 'Dispatching...' : 'Confirm Dispatch'),
      ),
    ],
  );
}
