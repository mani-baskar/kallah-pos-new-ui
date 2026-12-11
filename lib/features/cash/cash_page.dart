import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/print/print_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'cash_service.dart';

class CashPage extends StatefulWidget {
  const CashPage({
    super.key,
    required this.database,
    this.controller,
    this.initialAction,
    this.onInitialActionHandled,
  });
  final AppDatabase database;
  final ControllingEngine? controller;
  final String? initialAction;
  final VoidCallback? onInitialActionHandled;

  @override
  State<CashPage> createState() => _CashPageState();
}

class _CashPageState extends State<CashPage> {
  late final CashService _service = CashService(
    widget.database,
    controller: widget.controller,
  );
  late Future<CashSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  bool _initialActionHandled = false;
  String _paymentFilter = 'ALL';
  String _auditMode = 'BOOK';
  String _bookDirFilter = 'ALL';
  final TextEditingController _bookSearch = TextEditingController();
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'register',
      title: 'Register',
      icon: Icons.point_of_sale_outlined,
    ),
    UiItem(id: 'payments', title: 'Payments', icon: Icons.payments_outlined),
    UiItem(id: 'shifts', title: 'Shifts', icon: Icons.schedule_outlined),
    UiItem(
      id: 'reconciliation',
      title: 'Reconciliation',
      icon: Icons.fact_check_outlined,
    ),
    UiItem(
      id: 'transfers',
      title: 'Transfers',
      icon: Icons.swap_horiz_outlined,
    ),
    UiItem(
      id: 'audit',
      title: 'Audit & Book',
      icon: Icons.menu_book_outlined,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _sub = AppDataProvider.shared.catalogChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _bookSearch.dispose();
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

  void _handleInitialAction(CashSnapshot data) {
    final action = widget.initialAction;
    if (_initialActionHandled || action == null) return;
    _initialActionHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onInitialActionHandled?.call();
      if (action != 'open_register') return;
      if (!data.policy.can(CashFunctionKeys.openRegister)) {
        _snack('Permission to open the cash register is unavailable.');
        return;
      }
      if (data.openSession != null) {
        setState(() => _selectedId = 'register');
        _snack('A cash register is already open. Showing the active register.');
        return;
      }
      _openRegisterDialog(data);
    });
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
    if (p.can(CashFunctionKeys.overviewOpen)) _tabs[0],
    if (p.canAny([
      CashFunctionKeys.registerOpen,
      CashFunctionKeys.openRegister,
      CashFunctionKeys.closeRegister,
      CashFunctionKeys.assignCashier,
      CashFunctionKeys.multipleDrawers,
      CashFunctionKeys.manualCashIn,
    ]))
      _tabs[1],
    if (p.canAny([
      CashFunctionKeys.paymentsOpen,
      CashFunctionKeys.manualCashIn,
      CashFunctionKeys.pettyCashPayout,
      CashFunctionKeys.recordSaleCollection,
      CashFunctionKeys.makeSupplierPayment,
      CashFunctionKeys.recordExpenseCashPayment,
      CashFunctionKeys.recordSalaryCashPayment,
      CashFunctionKeys.recordRefundCashPayout,
      CashFunctionKeys.recordCustomerAdvance,
    ]))
      _tabs[2],
    if (p.canAny([
      CashFunctionKeys.shiftsOpen,
      CashFunctionKeys.handoverReceiverAcceptance,
      CashFunctionKeys.shiftHandoverHistory,
      CashFunctionKeys.emergencyReassignment,
    ]))
      _tabs[3],
    if (p.canAny([
      CashFunctionKeys.reconciliationOpen,
      CashFunctionKeys.blindCashClosing,
      CashFunctionKeys.endOfDayCashClose,
      CashFunctionKeys.varianceApproval,
    ]))
      _tabs[4],
    if (p.canAny([
      CashFunctionKeys.drawerToManager,
      CashFunctionKeys.transferApproval,
      CashFunctionKeys.bankDepositRequest,
      CashFunctionKeys.bankSettlementVerification,
      CashFunctionKeys.interbranchCashHandoff,
    ]))
      _tabs[5],
    if (p.canAny([
      CashFunctionKeys.dailyCashBook,
      CashFunctionKeys.cashierStatement,
      CashFunctionKeys.sourceLinkNavigation,
      CashFunctionKeys.reportHandoff,
    ]))
      _tabs[6],
  ];

  Color _stateColor(ColorScheme cs, String state) => switch (state) {
    'OPEN' || 'APPROVED' || 'VERIFIED' || 'ACCEPTED' || 'CONFIRMED' || 'ACTIVE' =>
      const Color(0xFF15803D),
    'REQUESTED' || 'PENDING' => const Color(0xFFB45309),
    'REASSIGNED' || 'FROZEN' => cs.error,
    _ => cs.primary,
  };

  Widget _badge(BuildContext context, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  // ── Actions & Dialogs ─────────────────────────────────────────────────────

  Future<void> _openRegisterDialog(CashSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OpenRegisterDialog(service: _service, data: data),
    );
    if (saved == true && mounted) {
      _snack('Cash register opened.');
      _refresh();
    }
  }

  Future<void> _closeRegisterDialog(
    CashSnapshot data, {
    bool initialBlind = false,
  }) async {
    final open = data.openSession;
    if (open == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CloseRegisterDialog(
        service: _service,
        data: data,
        openSession: open,
        initialBlind: initialBlind,
      ),
    );
    if (saved == true && mounted) {
      _snack('Closing count submitted.');
      _refresh();
    }
  }

  Future<void> _openManualCashDialog(String kind, String direction) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _CashEntryDialog(service: _service, kind: kind, direction: direction),
    );
    if (saved == true && mounted) {
      _snack(direction == 'IN' ? 'Cash In recorded.' : 'Cash Out recorded.');
      _refresh();
    }
  }

  Future<void> _openOperationalCashDialog(CashSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _OperationalCashDialog(service: _service, policy: data.policy),
    );
    if (saved == true && mounted) {
      _snack('Operational cash transaction posted.');
      _refresh();
    }
  }

  Future<void> _openAssignCashierDialog(CashSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AssignCashierDialog(service: _service, staff: data.staff),
    );
    if (saved == true && mounted) {
      _snack('Cashier assigned to register.');
      _refresh();
    }
  }

  Future<void> _openAddDrawerDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AddDrawerDialog(service: _service),
    );
    if (saved == true && mounted) {
      _snack('New cash drawer registered.');
      _refresh();
    }
  }

  Future<void> _openShiftHandoverDialog(CashSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ShiftHandoverDialog(service: _service, data: data),
    );
    if (saved == true && mounted) {
      _snack('Shift handover requested.');
      _refresh();
    }
  }

  Future<void> _acceptHandover(Map<String, Object?> h) async {
    final decision = await showModuleDecision(
      context,
      title: 'Accept shift handover ${h['document_no'] ?? ''}',
      confirmLabel: 'Accept handover',
      fieldLabel: 'Cash verification / acceptance note *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.acceptShiftHandover(
        handoverUid: '${h['record_uid']}',
        note: decision.reason,
      );
      _snack('Shift handover accepted.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openEmergencyReassignDialog(CashSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _EmergencyReassignDialog(service: _service, staff: data.staff),
    );
    if (saved == true && mounted) {
      _snack('Emergency shift reassignment logged.');
      _refresh();
    }
  }

  Future<void> _approveCount(
    Map<String, Object?> count, {
    bool allowOwnerOverride = false,
  }) async {
    final decision = await showModuleDecision(
      context,
      title: allowOwnerOverride
          ? 'Owner Override · Approve Cash Variance'
          : 'Review Sealed Cash Variance',
      confirmLabel: allowOwnerOverride ? 'Approve Override' : 'Approve Count',
      fieldLabel: 'Variance reconciliation reason *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.approveVariance(
        count['record_uid'] as String,
        expectedVersion: ModuleFoundation.number(count['record_version']),
        reason: decision.reason,
        allowOwnerOverride: allowOwnerOverride,
      );
      _snack('Variance approved and shift closed.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openTransferDialog(CashSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TransferRequestDialog(service: _service, data: data),
    );
    if (saved == true && mounted) {
      _snack('Cash transfer request logged.');
      _refresh();
    }
  }

  Future<void> _approveTransfer(Map<String, Object?> trf) async {
    final decision = await showModuleDecision(
      context,
      title: 'Approve ${trf['document_no'] ?? 'Transfer'}',
      confirmLabel: 'Approve & Deduct Cash',
      fieldLabel: 'Supervisor approval note *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.approveTransfer(
        transferUid: '${trf['record_uid']}',
        reason: decision.reason,
      );
      _snack('Transfer approved and deducted from drawer.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _verifyBankDeposit(Map<String, Object?> trf) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _VerifyBankDepositDialog(service: _service, trf: trf),
    );
    if (saved == true && mounted) {
      _snack('Bank deposit settlement verified.');
      _refresh();
    }
  }

  Future<void> _exportCsv() async {
    try {
      final csv = await _service.exportDailyCashBookCsv();
      await Clipboard.setData(ClipboardData(text: csv));
      _snack('Daily Cash Book CSV copied to clipboard (${csv.split('\n').length - 2} rows).');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _printDailyBook(CashSnapshot data) async {
    try {
      final bytes = await PrintEngine.tablePdf(
        branding: (await BillPrinterConfig.resolveBusinessHeader(widget.database)).branding,
        title: 'Daily Cash Book · ${data.policy.branchName}',
        details: [
          'Active Drawer: ${data.activeDrawerName}',
          'Drawer Balance: ${ModuleFoundation.rupees(data.drawerBalancePaise)}',
          'Cash In: ${ModuleFoundation.rupees(data.totalCashInPaise)}  |  Cash Out: ${ModuleFoundation.rupees(data.totalCashOutPaise)}',
        ],
        headers: ['Time', 'Source', 'Dir', 'Amount', 'Note'],
        rows: [
          for (final e in data.entries)
            [
              ModuleFoundation.formatDate(ModuleFoundation.number(e['event_ms'])),
              '${e['source_kind']}',
              '${e['direction']}',
              ModuleFoundation.rupees(ModuleFoundation.number(e['amount_paise'])),
              '${e['note'] ?? ''}',
            ],
        ],
      );
      await PrintEngine.printPdf(
        bytes: bytes,
        name: 'Daily_Cash_Book',
        authorize: () => _service.foundation.authorize(
          CashFunctionKeys.reportHandoff,
        ),
      );
    } catch (e) {
      _snack('$e');
    }
  }

  void _inspectSourceLink(
    CashSnapshot data, {
    required String sourceKind,
    required String sourceUid,
    required String direction,
    required int amountPaise,
    required int eventMs,
    required String actor,
    required String note,
    String? sessionUid,
  }) {
    if (!data.policy.can(CashFunctionKeys.sourceLinkNavigation)) {
      _snack('Source link inspection is disabled by policy.');
      return;
    }
    final isIn = direction == 'IN';
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: (isIn
                            ? const Color(0xFF15803D)
                            : Theme.of(ctx).colorScheme.error)
                        .withValues(alpha: 0.14),
                    child: Icon(
                      isIn
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      color: isIn
                          ? const Color(0xFF15803D)
                          : Theme.of(ctx).colorScheme.error,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Transaction Details',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${_humanSourceLabel(sourceKind)} · ${direction == 'IN' ? 'Money received' : 'Money paid'}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${isIn ? '+' : '-'}${ModuleFoundation.rupees(amountPaise)}',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: isIn
                          ? const Color(0xFF15803D)
                          : Theme.of(ctx).colorScheme.error,
                    ),
                  ),
                ],
              ),
              const Divider(height: 22),
              _detailRow('Transaction', _humanSourceLabel(sourceKind)),
              if (_cashReference(data, sourceUid).isNotEmpty)
                _detailRow('Bill / Reference', _cashReference(data, sourceUid)),
              if (data.sessions.any((s) => s['cash_session_uid'] == sessionUid))
                _detailRow('Shift', CashService.shortSessionCode(data.sessions.firstWhere((s) => s['cash_session_uid'] == sessionUid))),
              _detailRow('Recorded By', actor),
              _detailRow('Timestamp', ModuleFoundation.formatDate(eventMs)),
              _detailRow('Narration', note.isEmpty ? '-' : note),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 128,
          child: Text(
            k,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );

  // ── Main Build ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => FutureBuilder<CashSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load Cash workspace: ${result.error}'),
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
        return const Center(child: Text('No Cash Handling submodules enabled.'));
      }
      _handleInitialAction(data);
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('cash-submodules'),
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

  Widget _buildTab(CashSnapshot data, String id) => switch (id) {
    'overview' => _buildOverviewTab(data),
    'register' => _buildRegisterTab(data),
    'payments' => _buildPaymentsTab(data),
    'shifts' => _buildShiftsTab(data),
    'reconciliation' => _buildReconciliationTab(data),
    'transfers' => _buildTransfersTab(data),
    'audit' => _buildAuditTab(data),
    _ => const SizedBox.shrink(),
  };

  // ── 1. OVERVIEW TAB ───────────────────────────────────────────────────────

  Widget _buildOverviewTab(CashSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final open = data.openSession;
    final shiftCode = open != null ? CashService.shortSessionCode(open) : 'CLOSED';
    const green = Color(0xFF15803D);
    const amber = Color(0xFFB45309);
    const slate = Color(0xFF475569);

    final kpiTiles = <Widget>[
      if (p.can(CashFunctionKeys.expectedBalance))
        _kpiTile(
          context,
          id: 'expected_balance',
          title: 'Expected Balance',
          value: ModuleFoundation.rupees(data.drawerBalancePaise),
          subtitle: open != null
              ? 'Limit ${ModuleFoundation.rupees(data.cashLimitPaise)}'
              : 'Open register to start',
          icon: Icons.account_balance_wallet_outlined,
          tint: open != null ? green : slate,
          valueColor: open != null ? green : cs.onSurface,
          onTap: () => setState(() => _selectedId = 'register'),
        ),
      if (p.can(CashFunctionKeys.cashInSummary))
        _kpiTile(
          context,
          id: 'cash_in_out',
          title: 'Cash In / Out',
          value: '+${ModuleFoundation.rupees(data.totalCashInPaise)}',
          subtitle:
              'Out -${ModuleFoundation.rupees(data.totalCashOutPaise)} · ${data.entries.length + data.payments.length} entries',
          icon: Icons.swap_vert_rounded,
          tint: green,
          valueColor: green,
          onTap: () => setState(() => _selectedId = 'payments'),
        ),
      if (p.can(CashFunctionKeys.currentShiftStatus))
        _kpiTile(
          context,
          id: 'current_shift',
          title: 'Current Shift',
          value: open != null ? shiftCode : 'Closed',
          subtitle: open != null
              ? '${data.activeDrawerName} · ${data.assignedCashierName ?? 'Active'}'
              : '${data.sessions.length} past shift${data.sessions.length == 1 ? '' : 's'}',
          icon: Icons.schedule_rounded,
          tint: const Color(0xFF0369A1),
          valueColor: cs.onSurface,
          onTap: () => setState(() => _selectedId = 'shifts'),
        ),
      if (p.can(CashFunctionKeys.pendingApprovals))
        _kpiTile(
          context,
          id: 'pending_approvals',
          title: 'Pending Approvals',
          value: '${data.totalPendingApprovals}',
          subtitle:
              '${data.pendingCounts.length} var · ${data.pendingTransfersCount} trf · ${data.pendingHandoversCount} shift',
          icon: Icons.pending_actions_rounded,
          tint: data.totalPendingApprovals > 0 ? amber : const Color(0xFF64748B),
          valueColor: data.totalPendingApprovals > 0 ? amber : cs.onSurface,
          onTap: () => setState(
            () => _selectedId = data.pendingCounts.isNotEmpty
                ? 'reconciliation'
                : data.pendingTransfersCount > 0
                ? 'transfers'
                : 'shifts',
          ),
        ),
      if (p.can(CashFunctionKeys.varianceSummary))
        _kpiTile(
          context,
          id: 'variance_summary',
          title: 'Variance Summary',
          value:
              '${data.totalVariancePaise > 0 ? '+' : ''}${ModuleFoundation.rupees(data.totalVariancePaise)}',
          subtitle: data.totalVariancePaise == 0
              ? 'Balanced drawer'
              : (data.totalVariancePaise > 0 ? 'Net overage' : 'Net shortage'),
          icon: Icons.fact_check_outlined,
          tint: data.totalVariancePaise == 0 ? green : cs.error,
          valueColor: data.totalVariancePaise == 0 ? cs.onSurface : cs.error,
          onTap: () => setState(() => _selectedId = 'reconciliation'),
        ),
    ];

    return LayoutBuilder(
      builder: (context, limits) {
        final isWide = limits.maxWidth >= 680;
        final isSplit = limits.maxWidth >= 900;
        final hPad = isWide ? 20.0 : 14.0;
        final kpiColumns = limits.maxWidth >= 1100
            ? (kpiTiles.length >= 5 ? 5 : (kpiTiles.length == 4 ? 4 : 3))
            : limits.maxWidth >= 700
            ? (kpiTiles.length == 4 ? 4 : 3)
            : 2;

        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 24),
            children: [
              _buildOverviewHero(data, isWide: isWide),
              if (p.can(CashFunctionKeys.cashLimitAlert) &&
                  data.cashLimitExceeded) ...[
                const SizedBox(height: 12),
                _buildCashLimitBanner(data),
              ],
              if (kpiTiles.isNotEmpty) ...[
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: kpiTiles.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: kpiColumns,
                    mainAxisExtent: 118,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemBuilder: (_, index) => kpiTiles[index],
                ),
              ],
              const SizedBox(height: 14),
              if (isSplit)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: _buildRecentActivityCard(data)),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          if (p.can(CashFunctionKeys.cashInSummary) ||
                              p.can(CashFunctionKeys.expectedBalance)) ...[
                            _buildCashFlowSummaryCard(data),
                            const SizedBox(height: 12),
                          ],
                          _buildWorkspacesCard(data),
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                if (p.can(CashFunctionKeys.cashInSummary) ||
                    p.can(CashFunctionKeys.expectedBalance)) ...[
                  _buildCashFlowSummaryCard(data),
                  const SizedBox(height: 12),
                ],
                _buildRecentActivityCard(data),
                const SizedBox(height: 12),
                _buildWorkspacesCard(data),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildOverviewHero(CashSnapshot data, {required bool isWide}) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final open = data.openSession;
    final shiftCode = open != null ? CashService.shortSessionCode(open) : 'CLOSED';
    const green = Color(0xFF15803D);
    final heroAccent = open != null
        ? (data.countFrozen ? cs.error : green)
        : cs.primary;
    final badgeColor = open != null
        ? (data.countFrozen ? cs.error : green)
        : cs.onSurfaceVariant;

    final infoWidget = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: heroAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: heroAccent.withValues(alpha: 0.22)),
          ),
          child: Icon(
            open != null
                ? Icons.point_of_sale_rounded
                : Icons.account_balance_wallet_outlined,
            color: heroAccent,
            size: 24,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    data.activeDrawerName,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  _badge(
                    context,
                    open != null
                        ? (data.countFrozen
                              ? '$shiftCode · FROZEN'
                              : '$shiftCode · OPEN')
                        : 'REGISTER CLOSED',
                    badgeColor,
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${p.branchName}'
                '${data.assignedCashierName != null ? ' · Cashier: ${data.assignedCashierName}' : ''}'
                '${open != null ? ' · Opened ${ModuleFoundation.formatDate(ModuleFoundation.number(open['opened_at_ms']))}' : ' · Open register to start shift float & cash tracking'}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );

    final actionsWidget = Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: isWide ? WrapAlignment.end : WrapAlignment.start,
      children: [
        if (open == null && p.can(CashFunctionKeys.openRegister))
          FilledButton.icon(
            onPressed: () => _openRegisterDialog(data),
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Open Register'),
          ),
        if (open == null && p.can(CashFunctionKeys.dailyCashBook))
          OutlinedButton.icon(
            onPressed: () => setState(() => _selectedId = 'audit'),
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            label: const Text('Cash Book'),
          ),
        if (open != null &&
            !data.countFrozen &&
            p.can(CashFunctionKeys.manualCashIn))
          FilledButton.tonalIcon(
            onPressed: () => _openManualCashDialog('CASH_IN', 'IN'),
            icon: const Icon(Icons.south_west_rounded, size: 18),
            label: const Text('Cash In'),
          ),
        if (open != null &&
            !data.countFrozen &&
            p.canAny([
              CashFunctionKeys.pettyCashPayout,
              CashFunctionKeys.recordSaleCollection,
              CashFunctionKeys.makeSupplierPayment,
              CashFunctionKeys.recordExpenseCashPayment,
              CashFunctionKeys.recordSalaryCashPayment,
              CashFunctionKeys.recordRefundCashPayout,
              CashFunctionKeys.recordCustomerAdvance,
            ]))
          FilledButton.tonalIcon(
            onPressed: () => _openOperationalCashDialog(data),
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: const Text('Record Payment'),
          ),
        if (open != null &&
            !data.countFrozen &&
            p.canAny([
              CashFunctionKeys.drawerToManager,
              CashFunctionKeys.bankDepositRequest,
              CashFunctionKeys.interbranchCashHandoff,
            ]))
          OutlinedButton.icon(
            onPressed: () => _openTransferDialog(data),
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('Transfer'),
          ),
        if (open != null &&
            !data.countFrozen &&
            p.can(CashFunctionKeys.closeRegister) &&
            p.can(CashFunctionKeys.endOfDayCashClose))
          OutlinedButton.icon(
            onPressed: () => _closeRegisterDialog(data),
            icon: const Icon(Icons.lock_outline_rounded, size: 18),
            label: const Text('Close Shift'),
          ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(heroAccent.withValues(alpha: 0.05), cs.surface),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.65)),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: infoWidget),
                const SizedBox(width: 16),
                Flexible(child: actionsWidget),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                infoWidget,
                const SizedBox(height: 12),
                actionsWidget,
              ],
            ),
    );
  }

  Widget _buildCashLimitBanner(CashSnapshot data) {
    final p = data.policy;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFB45309).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFB45309).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFB45309),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Cash Limit Alert: Drawer holds ${ModuleFoundation.rupees(data.drawerBalancePaise)} '
              '(threshold ${ModuleFoundation.rupees(data.cashLimitPaise)}). Transfer excess cash to safe or bank.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (p.canAny([
            CashFunctionKeys.drawerToManager,
            CashFunctionKeys.bankDepositRequest,
          ]))
            TextButton(
              onPressed: () => setState(() => _selectedId = 'transfers'),
              child: const Text('Transfer'),
            ),
        ],
      ),
    );
  }

  String _paymentTitle(Map<String, Object?> payment) =>
      payment['sale_id'] != null
      ? 'POS Cash Sale'
      : payment['purchase_id'] != null
      ? 'Supplier Payment'
      : payment['return_id'] != null
      ? 'Cash Refund'
      : 'Expense Payment';

  String _cashReference(CashSnapshot data, String uid) {
    for (final payment in data.payments) {
      if ('${payment['payment_uid']}' == uid) {
        return ModuleFoundation.documentLabel(payment, fallback: '');
      }
    }
    return ModuleFoundation.displayReference(uid);
  }

  String _humanSourceLabel(String sourceKind) => switch (sourceKind) {
    'CASH_IN' => 'Cash In',
    'CASH_OUT' => 'Cash Out',
    'PETTY_CASH' => 'Petty Cash',
    'SALE_COLLECTION' => 'Sale Collection',
    'CUSTOMER_ADVANCE' => 'Customer Advance',
    'SUPPLIER_PAYMENT' => 'Supplier Payment',
    'EXPENSE_PAYMENT' => 'Expense Payment',
    'SALARY_PAYMENT' => 'Salary Payment',
    'REFUND_PAYOUT' => 'Refund Payout',
    'POS_CASH_PAYMENT' => 'POS Cash Sale',
    _ => sourceKind
        .split('_')
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' '),
  };

  Widget _buildRecentActivityCard(CashSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    const green = Color(0xFF15803D);

    final items =
        <
          ({
            int timestampMs,
            String sourceKind,
            String sourceUid,
            String title,
            String subtitle,
            String direction,
            int amountPaise,
            String actor,
            String note,
            String? sessionUid,
          })
        >[
          for (final e in data.entries)
            (
              timestampMs: ModuleFoundation.number(e['event_ms']),
              sourceKind: '${e['source_kind'] ?? 'CASH_ENTRY'}',
              sourceUid: '${e['source_uid'] ?? e['record_uid'] ?? ''}',
              title: _humanSourceLabel('${e['source_kind'] ?? 'CASH_ENTRY'}'),
              subtitle: [
                if ('${e['note'] ?? ''}'.trim().isNotEmpty)
                  '${e['note']}'.trim(),
                ModuleFoundation.formatDate(
                  ModuleFoundation.number(e['event_ms']),
                ),
              ].join(' · '),
              direction: '${e['direction'] ?? 'IN'}',
              amountPaise: ModuleFoundation.number(e['amount_paise']),
              actor: data.staffName('${e['actor_uid'] ?? ''}'),
              note: '${e['note'] ?? ''}',
              sessionUid: '${e['session_uid'] ?? ''}',
            ),
          for (final py in data.payments)
            (
              timestampMs: ModuleFoundation.number(py['occurred_at_ms']),
              sourceKind: 'POS_CASH_PAYMENT',
              sourceUid: '${py['payment_uid'] ?? ''}',
              title: _paymentTitle(py),
              subtitle: [
                if (ModuleFoundation.documentLabel(py, fallback: '').isNotEmpty)
                  ModuleFoundation.documentLabel(py, fallback: ''),
                ModuleFoundation.formatDate(
                  ModuleFoundation.number(py['occurred_at_ms']),
                ),
              ].join(' · '),
              direction: '${py['direction'] ?? 'IN'}',
              amountPaise: ModuleFoundation.number(py['amount_paise']),
              actor: 'POS Counter',
              note: ModuleFoundation.documentLabel(py, fallback: _paymentTitle(py)),
              sessionUid: null,
            ),
        ]..sort((a, b) => b.timestampMs.compareTo(a.timestampMs));

    final visibleItems = items.take(8).toList(growable: false);

    return Material(
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
            child: Row(
              children: [
                Icon(Icons.receipt_long_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  'Recent Cash Activity',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
                if (items.isNotEmpty)
                  _badge(context, '${items.length}', cs.primary),
                const Spacer(),
                if (p.can(CashFunctionKeys.dailyCashBook))
                  TextButton(
                    onPressed: () => setState(() => _selectedId = 'audit'),
                    child: const Text('Full Cash Book'),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (visibleItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              child: Column(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 32,
                    color: cs.outline,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No cash movements yet',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'POS cash bills, Cash In floats, and payouts will appear here.',
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < visibleItems.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 62),
              Builder(
                builder: (_) {
                  final item = visibleItems[i];
                  final isIn = item.direction == 'IN';
                  final color = isIn ? green : cs.error;
                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2,
                    ),
                    onTap: () => _inspectSourceLink(
                      data,
                      sourceKind: item.sourceKind,
                      sourceUid: item.sourceUid,
                      direction: item.direction,
                      amountPaise: item.amountPaise,
                      eventMs: item.timestampMs,
                      actor: item.actor,
                      note: item.note,
                      sessionUid: item.sessionUid,
                    ),
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isIn
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                        color: color,
                        size: 18,
                      ),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    trailing: Text(
                      '${isIn ? '+' : '-'}${ModuleFoundation.rupees(item.amountPaise)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: color,
                      ),
                    ),
                  );
                },
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildCashFlowSummaryCard(CashSnapshot data) {
    final cs = Theme.of(context).colorScheme;
    final open = data.openSession;
    const green = Color(0xFF15803D);

    var posCashInPaise = 0;
    for (final py in data.payments) {
      if (py['direction'] == 'IN') {
        posCashInPaise += ModuleFoundation.number(py['amount_paise']);
      }
    }
    var manualCashInPaise = 0;
    var manualInCount = 0;
    for (final e in data.entries) {
      if (e['direction'] == 'IN') {
        manualCashInPaise += ModuleFoundation.number(e['amount_paise']);
        manualInCount++;
      }
    }
    final netFlowPaise = data.totalCashInPaise - data.totalCashOutPaise;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.analytics_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(
                'Cash Flow Breakdown',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          _flowMetricRow(
            'Opening Float',
            open != null
                ? ModuleFoundation.rupees(
                    ModuleFoundation.number(open['opening_paise']),
                  )
                : '— (Closed)',
            valueColor: cs.onSurfaceVariant,
          ),
          _flowMetricRow(
            'POS Cash Sales (${data.payments.length})',
            '+${ModuleFoundation.rupees(posCashInPaise)}',
            valueColor: posCashInPaise > 0 ? green : cs.onSurfaceVariant,
          ),
          _flowMetricRow(
            'Drawer Cash In ($manualInCount)',
            '+${ModuleFoundation.rupees(manualCashInPaise)}',
            valueColor: manualCashInPaise > 0 ? green : cs.onSurfaceVariant,
          ),
          _flowMetricRow(
            'Payouts & Transfers',
            '-${ModuleFoundation.rupees(data.totalCashOutPaise)}',
            valueColor:
                data.totalCashOutPaise > 0 ? cs.error : cs.onSurfaceVariant,
          ),
          const Divider(height: 16),
          _flowMetricRow(
            'Net Cash Flow',
            '${netFlowPaise >= 0 ? '+' : '-'}${ModuleFoundation.rupees(netFlowPaise.abs())}',
            valueColor: netFlowPaise >= 0 ? green : cs.error,
            bold: true,
          ),
        ],
      ),
    );
  }

  Widget _flowMetricRow(
    String label,
    String value, {
    required Color valueColor,
    bool bold = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: bold ? 13 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 14 : 12.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    ),
  );

  Widget _buildWorkspacesCard(CashSnapshot data) {
    final cs = Theme.of(context).colorScheme;
    final otherTabs = _visibleTabs(
      data.policy,
    ).where((t) => t.id != 'overview').toList(growable: false);
    if (otherTabs.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.grid_view_rounded, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(
                'Cash Workspaces',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tab in otherTabs)
                ActionChip(
                  avatar: Icon(tab.icon, size: 16, color: cs.primary),
                  label: Text(tab.title),
                  onPressed: () => setState(() => _selectedId = tab.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpiTile(
    BuildContext context, {
    required String id,
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color tint,
    Color? valueColor,
    VoidCallback? onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      key: ValueKey('cash-kpi-$id'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
        decoration: BoxDecoration(
          color: Color.alphaBlend(tint.withValues(alpha: 0.04), cs.surface),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tint.withValues(alpha: 0.22)),
          boxShadow: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 17, color: tint),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: cs.outline,
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: valueColor ?? tint,
                  fontSize: 21,
                ),
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 2. REGISTER TAB ───────────────────────────────────────────────────────

  Widget _buildRegisterTab(CashSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final open = data.openSession;
    final uniqueDrawers = <String, Map<String, Object?>>{};
    for (final d in data.drawers) {
      if (d['step_kind'] != 'CASH_DRAWER') continue;
      final name = '${d['counterparty_ref'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      final existing = uniqueDrawers[key];
      final hasDocNo = '${d['document_no'] ?? ''}'.isNotEmpty;
      final existingHasDocNo =
          existing != null && '${existing['document_no'] ?? ''}'.isNotEmpty;
      if (existing == null || (hasDocNo && !existingHasDocNo)) {
        uniqueDrawers[key] = d;
      }
    }
    final drawerRows = uniqueDrawers.values.toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        // Active register hero card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      open != null
                          ? Icons.point_of_sale_rounded
                          : Icons.lock_outline_rounded,
                      color: open != null ? const Color(0xFF15803D) : cs.outline,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            open != null
                                ? '${CashService.shortSessionCode(open)} · ${data.activeDrawerName}'
                                : 'Register Closed',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            open != null
                                ? 'Cashier: ${data.assignedCashierName ?? 'Active User'} · Opened ${ModuleFoundation.formatDate(ModuleFoundation.number(open['opened_at_ms']))}'
                                : 'Open a new register shift with opening float cash.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (open != null)
                      Text(
                        ModuleFoundation.rupees(data.drawerBalancePaise),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF15803D),
                        ),
                      ),
                  ],
                ),
                if (data.countFrozen) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.errorContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.ac_unit_rounded, color: cs.error, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Drawer is FROZEN at its sealed closing count. Review variance in Reconciliation tab to unlock.',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (open == null && p.can(CashFunctionKeys.openRegister))
                      FilledButton.icon(
                        onPressed: () => _openRegisterDialog(data),
                        icon: const Icon(Icons.lock_open_rounded, size: 18),
                        label: const Text('Open Register'),
                      ),
                    if (open != null &&
                        !data.countFrozen &&
                        p.can(CashFunctionKeys.closeRegister) &&
                        p.can(CashFunctionKeys.endOfDayCashClose))
                      FilledButton.icon(
                        onPressed: () => _closeRegisterDialog(data),
                        icon: const Icon(Icons.lock_outline_rounded, size: 18),
                        label: const Text('Close Register'),
                      ),
                    if (open != null &&
                        !data.countFrozen &&
                        p.can(CashFunctionKeys.manualCashIn))
                      FilledButton.tonalIcon(
                        onPressed: () => _openManualCashDialog('CASH_IN', 'IN'),
                        icon: const Icon(Icons.south_west_rounded, size: 18),
                        label: const Text('Cash In'),
                      ),
                    if (open != null &&
                        !data.countFrozen &&
                        p.isSupervisor &&
                        p.can(CashFunctionKeys.manualCashIn))
                      FilledButton.tonalIcon(
                        onPressed: () => _openManualCashDialog('CASH_OUT', 'OUT'),
                        icon: const Icon(Icons.north_east_rounded, size: 18),
                        label: const Text('Cash Out'),
                      ),
                    if (p.can(CashFunctionKeys.assignCashier))
                      OutlinedButton.icon(
                        onPressed: () => _openAssignCashierDialog(data),
                        icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                        label: const Text('Assign Cashier'),
                      ),
                    if (p.can(CashFunctionKeys.multipleDrawers))
                      OutlinedButton.icon(
                        onPressed: _openAddDrawerDialog,
                        icon: const Icon(Icons.add_business_outlined, size: 18),
                        label: const Text('Add Drawer'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Multiple Drawers strip
        if (p.can(CashFunctionKeys.multipleDrawers) && drawerRows.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Branch Cash Drawers (${drawerRows.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in drawerRows)
                Chip(
                  avatar: const Icon(Icons.storefront_outlined, size: 16),
                  label: Text(
                    '${d['document_no'] ?? 'DRW'} · ${d['counterparty_ref']}',
                  ),
                ),
            ],
          ),
        ],

        const SizedBox(height: 14),
        Text(
          'Drawer Entries (${data.entries.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.entries.isEmpty)
          _emptyCard('No cash drawer entries posted yet.')
        else
          for (final e in data.entries) _entryCard(data, e),
      ],
    );
  }

  // ── 3. PAYMENTS TAB ───────────────────────────────────────────────────────

  Widget _buildPaymentsTab(CashSnapshot data) {
    final p = data.policy;
    final canOperational = p.canAny([
      CashFunctionKeys.pettyCashPayout,
      CashFunctionKeys.recordSaleCollection,
      CashFunctionKeys.makeSupplierPayment,
      CashFunctionKeys.recordExpenseCashPayment,
      CashFunctionKeys.recordSalaryCashPayment,
      CashFunctionKeys.recordRefundCashPayout,
      CashFunctionKeys.recordCustomerAdvance,
    ]);

    final filteredEntries = data.entries.where((e) {
      if (_paymentFilter == 'IN') return e['direction'] == 'IN';
      if (_paymentFilter == 'OUT') return e['direction'] == 'OUT';
      if (_paymentFilter == 'POS') return false;
      return true;
    }).toList();

    final showPos = _paymentFilter == 'ALL' || _paymentFilter == 'POS' || _paymentFilter == 'IN';

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Cash Payments & Payouts',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (canOperational && data.openSession != null && !data.countFrozen)
              FilledButton.icon(
                onPressed: () => _openOperationalCashDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Record Payment'),
              ),
          ],
        ),
        if (data.openSession == null) ...[
          const SizedBox(height: 8),
          _emptyCard('Open a register shift first to record operational cash payments.'),
        ],
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in const [
                ('ALL', 'All'),
                ('IN', 'Inflows'),
                ('OUT', 'Payouts'),
                ('POS', 'POS Cash'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _paymentFilter == f.$1,
                    onSelected: (_) => setState(() => _paymentFilter = f.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filteredEntries.isNotEmpty) ...[
          Text(
            'Operational Cash Entries (${filteredEntries.length})',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final e in filteredEntries) _entryCard(data, e),
          const SizedBox(height: 12),
        ],
        if (showPos) ...[
          Text(
            'Confirmed POS Cash Tenders (${data.payments.length})',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          if (data.payments.isEmpty)
            _emptyCard('No confirmed POS cash tenders yet.')
          else
            for (final py in data.payments) _paymentCard(data, py),
        ],
      ],
    );
  }

  // ── 4. SHIFTS TAB ─────────────────────────────────────────────────────────

  Widget _buildShiftsTab(CashSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final pendingHandovers = data.handovers
        .where((h) => h['step_kind'] == 'SHIFT_HANDOVER' && h['state'] == 'PENDING')
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (data.openSession != null && p.can(CashFunctionKeys.shiftsOpen))
              FilledButton.icon(
                onPressed: () => _openShiftHandoverDialog(data),
                icon: const Icon(Icons.handshake_outlined, size: 18),
                label: const Text('Request Handover'),
              ),
            if (data.openSession != null &&
                p.isSupervisor &&
                p.can(CashFunctionKeys.emergencyReassignment))
              OutlinedButton.icon(
                onPressed: () => _openEmergencyReassignDialog(data),
                icon: Icon(Icons.warning_amber_rounded, size: 18, color: cs.error),
                label: const Text('Emergency Reassign'),
              ),
          ],
        ),

        if (pendingHandovers.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Pending Handover Acceptance (${pendingHandovers.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final h in pendingHandovers)
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x20B45309),
                  child: Icon(Icons.handshake_outlined, color: Color(0xFFB45309)),
                ),
                title: Text(
                  '${h['document_no'] ?? 'SHD'} · To ${h['counterparty_ref']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Cash ${ModuleFoundation.rupees(ModuleFoundation.number(h['charge_paise']))} · ${h['note'] ?? ''}',
                ),
                trailing: p.can(CashFunctionKeys.handoverReceiverAcceptance)
                    ? FilledButton.tonal(
                        onPressed: () => _acceptHandover(h),
                        child: const Text('Accept'),
                      )
                    : _badge(context, 'PENDING', const Color(0xFFB45309)),
              ),
            ),
        ],

        if (p.can(CashFunctionKeys.shiftHandoverHistory) &&
            data.handovers.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Handover & Reassignment History (${data.handovers.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final h in data.handovers)
            Card(
              child: ListTile(
                leading: Icon(
                  h['step_kind'] == 'EMERGENCY_REASSIGN'
                      ? Icons.emergency_outlined
                      : Icons.swap_horiz_rounded,
                  color: _stateColor(cs, '${h['state']}'),
                ),
                title: Text(
                  '${h['document_no'] ?? ''} · ${h['counterparty_ref'] ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${h['note'] ?? ''}\n${ModuleFoundation.formatDate(ModuleFoundation.number(h['occurred_at_ms']))}',
                ),
                isThreeLine: true,
                trailing: _badge(
                  context,
                  '${h['state']}',
                  _stateColor(cs, '${h['state']}'),
                ),
              ),
            ),
        ],

        const SizedBox(height: 14),
        Text(
          'Cashier Shifts (${data.sessions.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.sessions.isEmpty)
          _emptyCard('No cashier shifts opened yet.')
        else
          for (final s in data.sessions)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: _stateColor(cs, '${s['status']}').withValues(alpha: 0.14),
                  child: Text(
                    CashService.shortSessionCode(s).substring(0, 2),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _stateColor(cs, '${s['status']}'),
                    ),
                  ),
                ),
                title: Text(
                  '${CashService.shortSessionCode(s)} · Open ${ModuleFoundation.rupees(ModuleFoundation.number(s['opening_paise']))}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Opened ${ModuleFoundation.formatDate(ModuleFoundation.number(s['opened_at_ms']))}'
                  '${s['closing_paise'] != null ? ' · Closed ${ModuleFoundation.rupees(ModuleFoundation.number(s['closing_paise']))}' : ''}',
                ),
                trailing: _badge(
                  context,
                  '${s['status']}',
                  _stateColor(cs, '${s['status']}'),
                ),
              ),
            ),
      ],
    );
  }

  // ── 5. RECONCILIATION TAB ─────────────────────────────────────────────────

  Widget _buildReconciliationTab(CashSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final open = data.openSession;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'End-of-Day Cash Reconciliation',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Sealed counts with variance freeze the drawer until reviewed. Exact matches close automatically.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (open != null && !data.countFrozen) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (p.can(CashFunctionKeys.blindCashClosing) &&
                          p.can(CashFunctionKeys.closeRegister) &&
                          p.can(CashFunctionKeys.endOfDayCashClose))
                        FilledButton.icon(
                          onPressed: () =>
                              _closeRegisterDialog(data, initialBlind: true),
                          icon: const Icon(Icons.visibility_off_outlined, size: 18),
                          label: const Text('Start Blind Close'),
                        ),
                      if (p.can(CashFunctionKeys.endOfDayCashClose) &&
                          p.can(CashFunctionKeys.closeRegister))
                        OutlinedButton.icon(
                          onPressed: () =>
                              _closeRegisterDialog(data, initialBlind: false),
                          icon: const Icon(Icons.calculate_outlined, size: 18),
                          label: const Text('Standard EOD Close'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Pending Variance Queue (${data.pendingCounts.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.pendingCounts.isEmpty)
          _emptyCard('No pending variance counts. All sealed drawers are reconciled.')
        else
          for (final c in data.pendingCounts) _varianceCard(data, c, cs),
      ],
    );
  }

  Widget _varianceCard(CashSnapshot data, Map<String, Object?> c, ColorScheme cs) {
    final p = data.policy;
    var expected = 0;
    var counted = ModuleFoundation.number(c['amount_paise']);
    var isBlind = false;
    try {
      final ev = jsonDecode('${c['reason'] ?? '{}'}');
      if (ev is Map) {
        expected = ModuleFoundation.number(ev['expected_paise']);
        counted = ModuleFoundation.number(ev['counted_paise']);
        isBlind = ev['blind_close'] == true;
      }
    } catch (_) {}
    final variance = counted - expected;
    final isSelf = c['requested_by'] == '${p.actorUserId}';
    final isOwner = p.actorRoleCode.toUpperCase() == 'OWNER';
    final canApprove = p.can(CashFunctionKeys.varianceApproval);
    final matchedSession = data.sessions.where(
      (s) => '${s['cash_session_uid']}' == '${c['source_uid']}',
    );
    final sessionLabel = matchedSession.isNotEmpty
        ? CashService.shortSessionCode(matchedSession.first)
        : 'Shift';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sealed Count · $sessionLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (isBlind) _badge(context, 'BLIND', cs.primary),
                const SizedBox(width: 6),
                _badge(
                  context,
                  '${variance > 0 ? '+' : ''}${ModuleFoundation.rupees(variance)}',
                  cs.error,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Expected: ${ModuleFoundation.rupees(expected)}  ·  Counted: ${ModuleFoundation.rupees(counted)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (canApprove && p.isSupervisor && !isSelf)
                  FilledButton(
                    onPressed: () => _approveCount(c),
                    child: const Text('Review & Approve'),
                  )
                else if (canApprove && isOwner && isSelf)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        _approveCount(c, allowOwnerOverride: true),
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: const Text('Owner Override'),
                  )
                else
                  Text(
                    'Awaiting independent supervisor approval',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── 6. TRANSFERS TAB ──────────────────────────────────────────────────────

  Widget _buildTransfersTab(CashSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final canRequest = p.canAny([
      CashFunctionKeys.drawerToManager,
      CashFunctionKeys.bankDepositRequest,
      CashFunctionKeys.interbranchCashHandoff,
    ]);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Safe, Bank & Branch Transfers',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (canRequest && data.openSession != null && !data.countFrozen)
              FilledButton.icon(
                onPressed: () => _openTransferDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Transfer'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Bank and safe transfers require approval before cash leaves the drawer. Bank settlement is verified separately with UTR / deposit slip.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (data.transfers.isEmpty)
          _emptyCard('No cash transfers or bank deposits logged yet.')
        else
          for (final t in data.transfers)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          t['step_kind'] == 'BANK_DEPOSIT'
                              ? Icons.account_balance_outlined
                              : t['step_kind'] == 'INTERBRANCH_CASH'
                              ? Icons.store_mall_directory_outlined
                              : Icons.lock_person_outlined,
                          color: _stateColor(cs, '${t['state']}'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${t['document_no'] ?? ''} · ${t['counterparty_ref']}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${'${t['step_kind']}'.replaceAll('_', ' ')} · ${ModuleFoundation.formatDate(ModuleFoundation.number(t['occurred_at_ms']))}',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              ModuleFoundation.rupees(
                                ModuleFoundation.number(t['charge_paise']),
                              ),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            _badge(
                              context,
                              '${t['state']}',
                              _stateColor(cs, '${t['state']}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if ('${t['note'] ?? ''}'.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${t['note']}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (t['state'] == 'REQUESTED' &&
                            p.isSupervisor &&
                            p.can(CashFunctionKeys.transferApproval))
                          FilledButton(
                            onPressed: () => _approveTransfer(t),
                            child: const Text('Approve Transfer'),
                          ),
                        if (t['step_kind'] == 'BANK_DEPOSIT' &&
                            t['state'] == 'APPROVED' &&
                            p.can(CashFunctionKeys.bankSettlementVerification))
                          FilledButton.tonalIcon(
                            onPressed: () => _verifyBankDeposit(t),
                            icon: const Icon(Icons.verified_outlined, size: 18),
                            label: const Text('Verify Bank Slip'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // ── 7. AUDIT & DAILY BOOK TAB ─────────────────────────────────────────────

  Widget _buildAuditTab(CashSnapshot data) {
    final p = data.policy;
    final canBook = p.can(CashFunctionKeys.dailyCashBook);
    final canStmt = p.can(CashFunctionKeys.cashierStatement);
    final effectiveMode = (_auditMode == 'STATEMENT' && canStmt) || !canBook
        ? 'STATEMENT'
        : 'BOOK';

    final q = _bookSearch.text.trim().toLowerCase();
    final filteredBook = data.entries.where((e) {
      if (_bookDirFilter != 'ALL' && e['direction'] != _bookDirFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay =
          '${e['source_kind']} ${e['note']} ${e['actor_uid']}'.toLowerCase();
      return hay.contains(q);
    }).toList();

    // Group cashier statement by actor_uid
    final byActor = <String, ({int inP, int outP, int count})>{};
    for (final e in data.entries) {
      final actor = '${e['actor_uid'] ?? 'System'}';
      final cur = byActor[actor] ?? (inP: 0, outP: 0, count: 0);
      final amt = ModuleFoundation.number(e['amount_paise']);
      byActor[actor] = (
        inP: cur.inP + (e['direction'] == 'IN' ? amt : 0),
        outP: cur.outP + (e['direction'] == 'OUT' ? amt : 0),
        count: cur.count + 1,
      );
    }

    String staffLabel(String uid) {
      for (final s in data.staff) {
        if ('${s['user_id']}' == uid || '${s['user_uid']}' == uid) {
          return '${s['display_name']} (${s['role_code']})';
        }
      }
      return 'Cashier #$uid';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Audit & Daily Cash Book',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(CashFunctionKeys.reportHandoff)) ...[
              IconButton.filledTonal(
                tooltip: 'Export CSV',
                onPressed: _exportCsv,
                icon: const Icon(Icons.download_outlined, size: 20),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Print Daily Book',
                onPressed: () => _printDailyBook(data),
                icon: const Icon(Icons.print_outlined, size: 20),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            if (canBook)
              ChoiceChip(
                label: const Text('Daily Cash Book'),
                selected: effectiveMode == 'BOOK',
                onSelected: (_) => setState(() => _auditMode = 'BOOK'),
              ),
            if (canBook && canStmt) const SizedBox(width: 8),
            if (canStmt)
              ChoiceChip(
                label: const Text('Cashier Statement'),
                selected: effectiveMode == 'STATEMENT',
                onSelected: (_) => setState(() => _auditMode = 'STATEMENT'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (effectiveMode == 'BOOK') ...[
          TextField(
            controller: _bookSearch,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Search source, note, ref...',
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final d in const ['ALL', 'IN', 'OUT'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(d),
                    selected: _bookDirFilter == d,
                    onSelected: (_) => setState(() => _bookDirFilter = d),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (filteredBook.isEmpty)
            _emptyCard('No matching cash book records.')
          else
            for (final e in filteredBook) _entryCard(data, e),
        ] else ...[
          if (byActor.isEmpty)
            _emptyCard('No cashier movements recorded yet.')
          else
            for (final entry in byActor.entries)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            child: Icon(Icons.person_outline_rounded),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  staffLabel(entry.key),
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  '${entry.value.count} drawer entries',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                          Text(
                            'Net ${ModuleFoundation.rupees(entry.value.inP - entry.value.outP)}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const Divider(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Cash In: +${ModuleFoundation.rupees(entry.value.inP)}',
                            style: const TextStyle(
                              color: Color(0xFF15803D),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Cash Out: -${ModuleFoundation.rupees(entry.value.outP)}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ],
    );
  }

  // ── Shared Cards ──────────────────────────────────────────────────────────

  Widget _entryCard(CashSnapshot data, Map<String, Object?> e) {
    final isIn = e['direction'] == 'IN';
    final color = isIn
        ? const Color(0xFF15803D)
        : Theme.of(context).colorScheme.error;
    final amt = ModuleFoundation.number(e['amount_paise']);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _inspectSourceLink(
          data,
          sourceKind: '${e['source_kind']}',
          sourceUid: '${e['source_uid'] ?? e['record_uid']}',
          direction: '${e['direction']}',
          amountPaise: amt,
          eventMs: ModuleFoundation.number(e['event_ms']),
          actor: data.staffName('${e['actor_uid'] ?? ''}'),
          note: '${e['note'] ?? ''}',
          sessionUid: '${e['session_uid'] ?? ''}',
        ),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(
            isIn ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: color,
            size: 20,
          ),
        ),
        title: Text(
          '${e['source_kind']}'.replaceAll('_', ' '),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          '${e['note'] ?? ''}\n${ModuleFoundation.formatDate(ModuleFoundation.number(e['event_ms']))}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: true,
        trailing: Text(
          '${isIn ? '+' : '-'}${ModuleFoundation.rupees(amt)}',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
    );
  }

  Widget _paymentCard(CashSnapshot data, Map<String, Object?> py) {
    final isIn = py['direction'] == 'IN';
    final color = isIn
        ? const Color(0xFF15803D)
        : Theme.of(context).colorScheme.error;
    final amt = ModuleFoundation.number(py['amount_paise']);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _inspectSourceLink(
          data,
          sourceKind: 'POS_CASH_PAYMENT',
          sourceUid: '${py['payment_uid']}',
          direction: '${py['direction']}',
          amountPaise: amt,
          eventMs: ModuleFoundation.number(py['occurred_at_ms']),
          actor: 'POS Counter',
          note: ModuleFoundation.documentLabel(py, fallback: _paymentTitle(py)),
        ),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(
            isIn ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: color,
            size: 20,
          ),
        ),
        title: Text(
          '${_paymentTitle(py)} · ${py['payment_status']}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          '${ModuleFoundation.documentLabel(py, fallback: _paymentTitle(py))} · ${ModuleFoundation.formatDate(ModuleFoundation.number(py['occurred_at_ms']))}',
        ),
        trailing: Text(
          '${isIn ? '+' : '-'}${ModuleFoundation.rupees(amt)}',
          style: TextStyle(fontWeight: FontWeight.w800, color: color),
        ),
      ),
    );
  }

  Widget _emptyCard(String text) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ),
  );
}

// ── DIALOGS ─────────────────────────────────────────────────────────────────

class _OpenRegisterDialog extends StatefulWidget {
  const _OpenRegisterDialog({required this.service, required this.data});
  final CashService service;
  final CashSnapshot data;

  @override
  State<_OpenRegisterDialog> createState() => _OpenRegisterDialogState();
}

class _OpenRegisterDialogState extends State<_OpenRegisterDialog> {
  final _amt = TextEditingController(text: '2000');
  late String _drawerName = widget.data.activeDrawerName;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawers = <String>{
      'Main Counter',
      for (final d in widget.data.drawers)
        if (d['step_kind'] == 'CASH_DRAWER' &&
            '${d['counterparty_ref'] ?? ''}'.isNotEmpty)
          '${d['counterparty_ref']}',
    }.toList();
    if (!drawers.contains(_drawerName)) drawers.insert(0, _drawerName);

    return AlertDialog(
      title: const Text('Open Cash Register'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.data.policy.can(CashFunctionKeys.multipleDrawers))
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _drawerName,
              decoration: const InputDecoration(labelText: 'Cash Drawer'),
              items: [
                for (final d in drawers)
                  DropdownMenuItem(value: d, child: Text(d)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _drawerName = v);
              },
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _amt,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Opening Float ₹ *'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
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
                    await widget.service.openRegister(
                      openingPaise: ModuleFoundation.parsePaise(_amt.text),
                      drawerName: _drawerName,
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
          child: const Text('Open Shift'),
        ),
      ],
    );
  }
}

class _CloseRegisterDialog extends StatefulWidget {
  const _CloseRegisterDialog({
    required this.service,
    required this.data,
    required this.openSession,
    this.initialBlind = false,
  });
  final CashService service;
  final CashSnapshot data;
  final Map<String, Object?> openSession;
  final bool initialBlind;

  @override
  State<_CloseRegisterDialog> createState() => _CloseRegisterDialogState();
}

class _CloseRegisterDialogState extends State<_CloseRegisterDialog> {
  late bool _blind =
      widget.initialBlind &&
      widget.data.policy.can(CashFunctionKeys.blindCashClosing);
  final Map<int, TextEditingController> _ctrls = {
    for (final d in CashService.validDenominations)
      d: TextEditingController(text: '0'),
  };
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<int, int> _collectCounts() {
    final map = <int, int>{};
    for (final e in _ctrls.entries) {
      final qty = int.tryParse(e.value.text.trim()) ?? 0;
      if (qty > 0) map[e.key] = qty;
    }
    return map;
  }

  int _computedTotalPaise() {
    var sum = 0;
    for (final e in _ctrls.entries) {
      final qty = int.tryParse(e.value.text.trim()) ?? 0;
      if (qty > 0) sum += e.key * qty;
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    final counted = _computedTotalPaise();
    final expected = widget.data.drawerBalancePaise;
    final canBlind = widget.data.policy.can(CashFunctionKeys.blindCashClosing);

    return AlertDialog(
      title: Text(_blind ? 'Blind Cash Close' : 'Close Cash Register'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (canBlind)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Blind Close Mode'),
                  subtitle: const Text('Hide expected drawer balance while counting'),
                  value: _blind,
                  onChanged: (v) => setState(() => _blind = v),
                ),
              if (!_blind)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Expected Drawer Cash: ${ModuleFoundation.rupees(expected)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              const Text(
                'Enter Note / Coin Counts:',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 6),
              for (final d in CashService.validDenominations)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 68,
                        child: Text(
                          '₹${d ~/ 100}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const Text('×  '),
                      Expanded(
                        child: TextField(
                          controller: _ctrls[d],
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 86,
                        child: Text(
                          ModuleFoundation.rupees(
                            d * (int.tryParse(_ctrls[d]!.text.trim()) ?? 0),
                          ),
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Counted Total',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    ModuleFoundation.rupees(counted),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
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
          onPressed: _saving
              ? null
              : () async {
                  setState(() {
                    _saving = true;
                    _error = null;
                  });
                  try {
                    final counts = _collectCounts();
                    if (counts.isEmpty) {
                      counts[100] = 0; // Allow zero-cash count with explicit ₹1=0
                    }
                    await widget.service.closeRegister(
                      sessionId: ModuleFoundation.number(
                        widget.openSession['cash_session_id'],
                      ),
                      sessionUid: '${widget.openSession['cash_session_uid']}',
                      closingPaise: counted,
                      denominationCounts: counts,
                      blindClose: _blind,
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
          child: const Text('Submit Count'),
        ),
      ],
    );
  }
}

class _CashEntryDialog extends StatefulWidget {
  const _CashEntryDialog({
    required this.service,
    required this.kind,
    required this.direction,
  });
  final CashService service;
  final String kind;
  final String direction;

  @override
  State<_CashEntryDialog> createState() => _CashEntryDialogState();
}

class _CashEntryDialogState extends State<_CashEntryDialog> {
  final _amt = TextEditingController(text: '500');
  final _notes = TextEditingController();
  final _requestUid = 'cash-${DateTime.now().microsecondsSinceEpoch}';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.kind.replaceAll('_', ' ')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _amt,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Amount ₹ *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(labelText: 'Notes / Reference *'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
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
                  await widget.service.postCashEntry(
                    direction: widget.direction,
                    entryKind: widget.kind,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    notes: _notes.text,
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
        child: const Text('Post'),
      ),
    ],
  );
}

class _OperationalCashDialog extends StatefulWidget {
  const _OperationalCashDialog({required this.service, required this.policy});
  final CashService service;
  final ModulePolicySnapshot policy;

  @override
  State<_OperationalCashDialog> createState() => _OperationalCashDialogState();
}

class _OperationalCashDialogState extends State<_OperationalCashDialog> {
  late final List<(String code, String label)> _options = [
    if (widget.policy.can(CashFunctionKeys.pettyCashPayout))
      ('PETTY_CASH', 'Petty Cash Payout (OUT)'),
    if (widget.policy.can(CashFunctionKeys.recordSaleCollection))
      ('SALE_COLLECTION', 'Sale Collection (IN)'),
    if (widget.policy.can(CashFunctionKeys.recordCustomerAdvance))
      ('CUSTOMER_ADVANCE', 'Customer Advance (IN)'),
    if (widget.policy.can(CashFunctionKeys.makeSupplierPayment))
      ('SUPPLIER_PAYMENT', 'Supplier Cash Payment (OUT)'),
    if (widget.policy.can(CashFunctionKeys.recordExpenseCashPayment))
      ('EXPENSE_PAYMENT', 'Expense Cash Payment (OUT)'),
    if (widget.policy.can(CashFunctionKeys.recordSalaryCashPayment))
      ('SALARY_PAYMENT', 'Salary Cash Payment (OUT)'),
    if (widget.policy.can(CashFunctionKeys.recordRefundCashPayout))
      ('REFUND_PAYOUT', 'Refund Cash Payout (OUT)'),
  ];

  late String _category = _options.first.$1;
  final _amt = TextEditingController(text: '150');
  final _ref = TextEditingController();
  final _notes = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record Operational Cash'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category *'),
            items: [
              for (final o in _options)
                DropdownMenuItem(value: o.$1, child: Text(o.$2)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _category = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(
              labelText: 'Reference (Bill / Voucher / Staff)',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Narration / Reason *'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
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
                  await widget.service.postOperationalCash(
                    category: _category,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    notes: _notes.text,
                    reference: _ref.text,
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
        child: const Text('Record'),
      ),
    ],
  );
}

class _AssignCashierDialog extends StatefulWidget {
  const _AssignCashierDialog({required this.service, required this.staff});
  final CashService service;
  final List<Map<String, Object?>> staff;

  @override
  State<_AssignCashierDialog> createState() => _AssignCashierDialogState();
}

class _AssignCashierDialogState extends State<_AssignCashierDialog> {
  final _name = TextEditingController();
  final _note = TextEditingController(text: 'Assigned to counter shift');
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.staff.isNotEmpty) {
      _name.text = '${widget.staff.first['display_name']}';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Assign Cashier'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.staff.isNotEmpty)
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: '${widget.staff.first['display_name']}',
            decoration: const InputDecoration(labelText: 'Select Staff'),
            items: [
              for (final s in widget.staff)
                DropdownMenuItem(
                  value: '${s['display_name']}',
                  child: Text('${s['display_name']} (${s['role_code']})'),
                ),
            ],
            onChanged: (v) {
              if (v != null) _name.text = v;
            },
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Cashier Name *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Note'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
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
                  await widget.service.assignCashier(
                    cashierName: _name.text,
                    note: _note.text,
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
        child: const Text('Assign'),
      ),
    ],
  );
}

class _AddDrawerDialog extends StatefulWidget {
  const _AddDrawerDialog({required this.service});
  final CashService service;

  @override
  State<_AddDrawerDialog> createState() => _AddDrawerDialogState();
}

class _AddDrawerDialogState extends State<_AddDrawerDialog> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Cash Drawer'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Drawer / Counter Name *',
            hintText: 'Counter 2 / Express Till',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Location / Notes'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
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
                  await widget.service.addDrawer(
                    drawerName: _name.text,
                    note: _note.text,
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
        child: const Text('Add Drawer'),
      ),
    ],
  );
}

class _ShiftHandoverDialog extends StatefulWidget {
  const _ShiftHandoverDialog({required this.service, required this.data});
  final CashService service;
  final CashSnapshot data;

  @override
  State<_ShiftHandoverDialog> createState() => _ShiftHandoverDialogState();
}

class _ShiftHandoverDialogState extends State<_ShiftHandoverDialog> {
  final _receiver = TextEditingController(text: 'Evening Cashier');
  late final _amt = TextEditingController(
    text: (widget.data.drawerBalancePaise / 100).toStringAsFixed(2),
  );
  final _note = TextEditingController(text: 'Mid-day shift handover');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _receiver.dispose();
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request Shift Handover'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _receiver,
          decoration: const InputDecoration(labelText: 'Receiver Cashier *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amt,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Handed Over Cash ₹ *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Handover Note *'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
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
                  await widget.service.requestShiftHandover(
                    receiverName: _receiver.text,
                    handedOverPaise: ModuleFoundation.parsePaise(_amt.text),
                    note: _note.text,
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
        child: const Text('Submit Handover'),
      ),
    ],
  );
}

class _EmergencyReassignDialog extends StatefulWidget {
  const _EmergencyReassignDialog({required this.service, required this.staff});
  final CashService service;
  final List<Map<String, Object?>> staff;

  @override
  State<_EmergencyReassignDialog> createState() =>
      _EmergencyReassignDialogState();
}

class _EmergencyReassignDialogState extends State<_EmergencyReassignDialog> {
  final _custodian = TextEditingController(text: 'Branch Manager');
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _custodian.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Emergency Shift Reassignment'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _custodian,
          decoration: const InputDecoration(labelText: 'New Custodian Name *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _reason,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Emergency Reason *'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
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
                  await widget.service.emergencyReassignShift(
                    newCustodianName: _custodian.text,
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
        child: const Text('Reassign'),
      ),
    ],
  );
}

class _TransferRequestDialog extends StatefulWidget {
  const _TransferRequestDialog({required this.service, required this.data});
  final CashService service;
  final CashSnapshot data;

  @override
  State<_TransferRequestDialog> createState() => _TransferRequestDialogState();
}

class _TransferRequestDialogState extends State<_TransferRequestDialog> {
  late final List<(String code, String label)> _kinds = [
    if (widget.data.policy.can(CashFunctionKeys.drawerToManager))
      ('CASH_TRANSFER', 'Drawer → Manager / Safe'),
    if (widget.data.policy.can(CashFunctionKeys.bankDepositRequest))
      ('BANK_DEPOSIT', 'Bank Deposit Request'),
    if (widget.data.policy.can(CashFunctionKeys.interbranchCashHandoff))
      ('INTERBRANCH_CASH', 'Inter-Branch Cash Handoff'),
  ];

  late String _kind = _kinds.first.$1;
  final _amt = TextEditingController(text: '500');
  final _dest = TextEditingController(text: 'Main Safe / SBI Branch');
  final _note = TextEditingController(text: 'Excess cash drop');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _dest.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request Cash Transfer'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Transfer Type *'),
            items: [
              for (final k in _kinds)
                DropdownMenuItem(value: k.$1, child: Text(k.$2)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Amount ₹ *',
              helperText:
                  'Available: ${ModuleFoundation.rupees(widget.data.drawerBalancePaise)}',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _dest,
            decoration: const InputDecoration(
              labelText: 'Destination / Manager / Bank / Branch *',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Transfer Note *'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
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
                  await widget.service.requestTransfer(
                    kind: _kind,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    destination: _dest.text,
                    note: _note.text,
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
        child: const Text('Request Transfer'),
      ),
    ],
  );
}

class _VerifyBankDepositDialog extends StatefulWidget {
  const _VerifyBankDepositDialog({required this.service, required this.trf});
  final CashService service;
  final Map<String, Object?> trf;

  @override
  State<_VerifyBankDepositDialog> createState() =>
      _VerifyBankDepositDialogState();
}

class _VerifyBankDepositDialogState extends State<_VerifyBankDepositDialog> {
  final _utr = TextEditingController();
  final _note = TextEditingController(text: 'Bank deposit slip verified');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _utr.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Verify ${widget.trf['document_no'] ?? 'Bank Deposit'}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _utr,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Bank Slip / UTR Reference *',
            hintText: 'UTR-SBI-2026-001',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Verification Note *'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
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
                  await widget.service.verifyBankSettlement(
                    depositUid: '${widget.trf['record_uid']}',
                    bankReference: _utr.text,
                    note: _note.text,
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
        child: const Text('Mark Verified'),
      ),
    ],
  );
}
