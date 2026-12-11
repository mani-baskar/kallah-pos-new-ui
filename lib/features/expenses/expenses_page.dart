import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/print/print_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'expenses_service.dart';

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  late final ExpensesService _service = ExpensesService(
    widget.database,
    controller: widget.controller,
  );
  late Future<ExpensesSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  String _entryFilter = 'ALL';
  final TextEditingController _entrySearch = TextEditingController();
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'entries',
      title: 'Expenses',
      icon: Icons.receipt_long_outlined,
    ),
    UiItem(id: 'recurring', title: 'Recurring', icon: Icons.autorenew_outlined),
    UiItem(id: 'bills', title: 'Bills & Due', icon: Icons.request_quote_outlined),
    UiItem(id: 'claims', title: 'Claims', icon: Icons.badge_outlined),
    UiItem(
      id: 'approvals',
      title: 'Approvals',
      icon: Icons.fact_check_outlined,
    ),
    UiItem(id: 'budgets', title: 'Budgets', icon: Icons.pie_chart_outline),
  ];

  @override
  void initState() {
    super.initState();
    _sub = AppDataProvider.shared.catalogChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _entrySearch.dispose();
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
    if (p.can(ExpensesFunctionKeys.overviewOpen)) _tabs[0],
    if (p.canAny([
      ExpensesFunctionKeys.createExpense,
      ExpensesFunctionKeys.recognizeCost,
      ExpensesFunctionKeys.sourceCostLink,
      ExpensesFunctionKeys.ownershipClassification,
      ExpensesFunctionKeys.bulkImportExpenses,
    ]))
      _tabs[1],
    if (p.canAny([
      ExpensesFunctionKeys.createSchedule,
      ExpensesFunctionKeys.dueCalendar,
      ExpensesFunctionKeys.generateCycleDraft,
    ]))
      _tabs[2],
    if (p.canAny([
      ExpensesFunctionKeys.registerBill,
      ExpensesFunctionKeys.outstandingStatus,
      ExpensesFunctionKeys.paymentRequest,
    ]))
      _tabs[3],
    if (p.canAny([
      ExpensesFunctionKeys.submitClaim,
      ExpensesFunctionKeys.recognizeClaimCost,
    ]))
      _tabs[4],
    if (p.canAny([
      ExpensesFunctionKeys.approveExpense,
      ExpensesFunctionKeys.auditHistory,
    ]))
      _tabs[5],
    if (p.canAny([
      ExpensesFunctionKeys.createCategoryBudget,
      ExpensesFunctionKeys.actualVsBudget,
      ExpensesFunctionKeys.operatingScope,
      ExpensesFunctionKeys.reportsHandoff,
    ]))
      _tabs[6],
  ];

  Color _stateColor(ColorScheme cs, String state) => switch (state) {
    'POSTED' || 'APPROVED' || 'PAID' || 'RECOGNIZED' || 'ACTIVE' =>
      const Color(0xFF15803D),
    'DRAFT' || 'REQUESTED' || 'UNPAID' || 'SUBMITTED' || 'PAY_REQUESTED' =>
      const Color(0xFFB45309),
    'REJECTED' || 'VOID' || 'OVERDUE' => cs.error,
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

  // ── Actions & Dialog Launchers ────────────────────────────────────────────

  Future<void> _openExpenseDialog() async {
    try {
      await _service.foundation.authorize(ExpensesFunctionKeys.createExpense);
      final policy = await _service.foundation.loadPolicy();
      final uid = await _service.foundation.newUid(
        await widget.database.open(),
        'exp',
      );
      if (!mounted) return;
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) =>
            _ExpenseDialog(service: _service, expenseUid: uid, policy: policy),
      );
      if (saved == true && mounted) {
        _snack('Expense draft created & queued for review.');
        _refresh();
      }
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openBulkImportDialog() async {
    final saved = await showDialog<int>(
      context: context,
      builder: (_) => _BulkImportDialog(service: _service),
    );
    if (saved != null && saved > 0 && mounted) {
      _snack('Imported $saved operating expense drafts.');
      _refresh();
    }
  }

  Future<void> _recognize(String uid) async {
    try {
      await _service.recognizeExpense(uid);
      _snack('Operating expense recognized & posted.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _review(
    Map<String, Object?> request, {
    bool allowOwnerOverride = false,
  }) async {
    final result = await showDialog<({bool approve, String reason})>(
      context: context,
      builder: (_) => _ReviewExpenseDialog(
        expenseNo: '${request['expense_no']}',
        allowOwnerOverride: allowOwnerOverride,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await _service.reviewExpense(
        requestUid: '${request['record_uid']}',
        expectedVersion: ModuleFoundation.number(request['record_version']),
        approve: result.approve,
        reason: result.reason,
        allowOwnerOverride: allowOwnerOverride,
      );
      _snack(result.approve ? 'Expense approved.' : 'Expense rejected.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openScheduleDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RecurringScheduleDialog(service: _service),
    );
    if (saved == true && mounted) {
      _snack('Recurring expense schedule created.');
      _refresh();
    }
  }

  Future<void> _generateCycleDraft(String scheduleUid) async {
    try {
      await _service.generateCycleDraft(scheduleUid);
      _snack('Recurring cycle draft generated & queued for approval.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openRegisterBillDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RegisterBillDialog(service: _service),
    );
    if (saved == true && mounted) {
      _snack('Operating bill registered for due tracking.');
      _refresh();
    }
  }

  Future<void> _openBillPaymentRequestDialog(Map<String, Object?> bill) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _BillPaymentRequestDialog(service: _service, bill: bill),
    );
    if (saved == true && mounted) {
      _snack('Payment request submitted to Cash/Bank queue.');
      _refresh();
    }
  }

  Future<void> _markBillPaid(Map<String, Object?> bill) async {
    final decision = await showModuleDecision(
      context,
      title: 'Confirm settlement for ${bill['document_no'] ?? 'Bill'}',
      confirmLabel: 'Mark Paid',
      fieldLabel: 'Cash voucher / UTR reference *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.markBillSettled(
        billUid: '${bill['record_uid']}',
        settlementRef: decision.reason,
      );
      _snack('Bill marked PAID.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openSubmitClaimDialog(ExpensesSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SubmitClaimDialog(service: _service, staff: data.staff),
    );
    if (saved == true && mounted) {
      _snack('Staff reimbursement claim submitted.');
      _refresh();
    }
  }

  Future<void> _recognizeClaim(Map<String, Object?> claim) async {
    final decision = await showModuleDecision(
      context,
      title: 'Recognize claim ${claim['document_no'] ?? ''}',
      confirmLabel: 'Recognize Cost',
      fieldLabel: 'Supervisor verification note *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.recognizeReimbursementClaim(
        claimUid: '${claim['record_uid']}',
        reason: decision.reason,
      );
      _snack('Reimbursement cost recognized & posted.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openBudgetDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _BudgetDialog(service: _service),
    );
    if (saved == true && mounted) {
      _snack('Category budget saved.');
      _refresh();
    }
  }

  Future<void> _exportCsv() async {
    try {
      final csv = await _service.exportExpensesCsv();
      await Clipboard.setData(ClipboardData(text: csv));
      _snack('Expenses CSV copied to clipboard (${csv.split('\n').length - 2} rows).');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _printReport(ExpensesSnapshot data) async {
    try {
      final bytes = await PrintEngine.tablePdf(
        branding: (await BillPrinterConfig.resolveBusinessHeader(widget.database)).branding,
        title: 'Operating Expenses Report · ${data.policy.branchName}',
        details: [
          'Total Recognized: ${ModuleFoundation.rupees(data.totalPaise)}',
          'Today: ${ModuleFoundation.rupees(data.todayPaise)}  |  This Month: ${ModuleFoundation.rupees(data.monthPaise)}',
        ],
        headers: ['Code', 'Category', 'Status', 'Amount', 'Date'],
        rows: [
          for (final e in data.expenses)
            [
              '${e['expense_no']}',
              '${e['category_name']}',
              '${e['status']}',
              ModuleFoundation.rupees(ModuleFoundation.number(e['amount_paise'])),
              ModuleFoundation.formatDate(ModuleFoundation.number(e['occurred_at_ms'])),
            ],
        ],
      );
      await PrintEngine.printPdf(
        bytes: bytes,
        name: 'Operating_Expenses_Report',
        authorize: () =>
            _service.foundation.authorize(ExpensesFunctionKeys.reportsHandoff),
      );
    } catch (e) {
      _snack('$e');
    }
  }

  void _inspectExpenseSource(ExpensesSnapshot data, Map<String, Object?> e) {
    if (!data.policy.can(ExpensesFunctionKeys.sourceCostLink)) {
      _snack('Source cost link inspection is disabled by policy.');
      return;
    }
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
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Source Cost Link Inspector',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${e['expense_no']} · ${e['category_name']}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(e['amount_paise']),
                    ),
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Theme.of(ctx).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              _detailRow('Cost Scope', 'OPERATING (Branch Expense)'),
              _detailRow('Ledger Status', '${e['status']}'),
              _detailRow(
                'Approval State',
                '${e['approval_state'] ?? (e['status'] == 'POSTED' ? 'RECOGNIZED' : 'PENDING')}',
              ),
              if ('${e['decided_by'] ?? ''}'.isNotEmpty)
                _detailRow('Reviewed By', '${e['decided_by']}'),
              if ('${e['approval_reason'] ?? ''}'.isNotEmpty)
                _detailRow('Review Note', '${e['approval_reason']}'),
              _detailRow(
                'Timestamp',
                ModuleFoundation.formatDate(
                  ModuleFoundation.number(e['occurred_at_ms']),
                ),
              ),
              _detailRow(
                'Description',
                '${e['description'] ?? ''}'.isEmpty ? '-' : '${e['description']}',
              ),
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
          width: 120,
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
  Widget build(BuildContext context) => FutureBuilder<ExpensesSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load Expenses: ${result.error}'),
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
        return const Center(child: Text('No Expenses submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('expenses-submodules'),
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

  Widget _buildTab(ExpensesSnapshot data, String id) => switch (id) {
    'overview' => _buildOverviewTab(data),
    'entries' => _buildEntriesTab(data),
    'recurring' => _buildRecurringTab(data),
    'bills' => _buildBillsTab(data),
    'claims' => _buildClaimsTab(data),
    'approvals' => _buildApprovalsTab(data),
    'budgets' => _buildBudgetsTab(data),
    _ => const SizedBox.shrink(),
  };

  // ── 1. OVERVIEW TAB ───────────────────────────────────────────────────────

  Widget _buildOverviewTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final topCats = data.categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxCat = topCats.isEmpty ? 1 : topCats.first.value.clamp(1, 999999999);

    return RefreshIndicator(
      onRefresh: () async => _refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  cs.primaryContainer.withValues(alpha: 0.72),
                  cs.surfaceContainerLow,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Operating Expenses',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${p.branchName} · Controlled cost recognition (Cash confirms payouts)',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (p.can(ExpensesFunctionKeys.createExpense))
                      FilledButton.icon(
                        onPressed: _openExpenseDialog,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Expense'),
                      ),
                    if (p.can(ExpensesFunctionKeys.registerBill))
                      FilledButton.tonalIcon(
                        onPressed: _openRegisterBillDialog,
                        icon: const Icon(Icons.request_quote_outlined, size: 18),
                        label: const Text('Register Bill'),
                      ),
                    if (p.can(ExpensesFunctionKeys.submitClaim))
                      OutlinedButton.icon(
                        onPressed: () => _openSubmitClaimDialog(data),
                        icon: const Icon(Icons.badge_outlined, size: 18),
                        label: const Text('Submit Claim'),
                      ),
                    if (p.can(ExpensesFunctionKeys.createCategoryBudget))
                      OutlinedButton.icon(
                        onPressed: _openBudgetDialog,
                        icon: const Icon(Icons.pie_chart_outline, size: 18),
                        label: const Text('Set Budget'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          UiOverviewGrid(
            children: [
              if (p.can(ExpensesFunctionKeys.branchExpenseSummary))
                _kpiTile(
                  context,
                  title: 'Recognized Total',
                  value: ModuleFoundation.rupees(data.totalPaise),
                  subtitle: '${data.expenses.length} total entries',
                  icon: Icons.receipt_long_outlined,
                  tint: cs.primary,
                  onTap: () => setState(() => _selectedId = 'entries'),
                ),
              if (p.can(ExpensesFunctionKeys.dailyMonthlyTotals))
                _kpiTile(
                  context,
                  title: 'Today / Month',
                  value: ModuleFoundation.rupees(data.todayPaise),
                  subtitle: 'Month ${ModuleFoundation.rupees(data.monthPaise)}',
                  icon: Icons.calendar_today_outlined,
                  tint: const Color(0xFF0369A1),
                  onTap: () => setState(() => _selectedId = 'entries'),
                ),
              if (p.can(ExpensesFunctionKeys.pendingApprovals))
                _kpiTile(
                  context,
                  title: 'Pending Approvals',
                  value: '${data.totalPendingCount}',
                  subtitle:
                      '${data.approvals.length} drafts · ${data.pendingClaimsCount} claims',
                  icon: Icons.pending_actions_rounded,
                  tint: data.totalPendingCount > 0
                      ? const Color(0xFFB45309)
                      : const Color(0xFF15803D),
                  onTap: () => setState(
                    () => _selectedId = data.approvals.isNotEmpty
                        ? 'approvals'
                        : 'claims',
                  ),
                ),
              if (p.can(ExpensesFunctionKeys.outstandingStatus))
                _kpiTile(
                  context,
                  title: 'Outstanding Bills',
                  value: ModuleFoundation.rupees(data.outstandingBillsPaise),
                  subtitle: '${data.bills.length} tracked bills',
                  icon: Icons.request_quote_outlined,
                  tint: data.outstandingBillsPaise > 0
                      ? cs.error
                      : const Color(0xFF15803D),
                  onTap: () => setState(() => _selectedId = 'bills'),
                ),
            ],
          ),
          if (p.can(ExpensesFunctionKeys.categoryPreview)) ...[
            const SizedBox(height: 16),
            Text(
              'Top Spending Categories',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            if (topCats.isEmpty)
              _emptyCard('Recognize operating expenses to see category spend breakdown.')
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      for (final cat in topCats.take(5))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    cat.key,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    ModuleFoundation.rupees(cat.value),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                value: (cat.value / maxCat).clamp(0.05, 1.0),
                                minHeight: 7,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _kpiTile(
    BuildContext context, {
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color tint,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tint.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: tint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: tint,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    ),
  );

  // ── 2. EXPENSE ENTRY TAB ──────────────────────────────────────────────────

  Widget _buildEntriesTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final q = _entrySearch.text.trim().toLowerCase();
    final filtered = data.expenses.where((e) {
      if (_entryFilter != 'ALL' && e['status'] != _entryFilter) return false;
      if (q.isEmpty) return true;
      final hay =
          '${e['expense_no']} ${e['category_name']} ${e['description']}'.toLowerCase();
      return hay.contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (p.can(ExpensesFunctionKeys.createExpense))
              FilledButton.icon(
                onPressed: _openExpenseDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Expense'),
              ),
            if (p.can(ExpensesFunctionKeys.bulkImportExpenses))
              OutlinedButton.icon(
                onPressed: _openBulkImportDialog,
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('Bulk Import CSV'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _entrySearch,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Search code, category, notes...',
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final f in const ['ALL', 'DRAFT', 'POSTED'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f),
                  selected: _entryFilter == f,
                  onSelected: (_) => setState(() => _entryFilter = f),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          _emptyCard('No matching expenses recorded yet.')
        else
          for (final e in filtered)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _inspectExpenseSource(data, e),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (p.can(ExpensesFunctionKeys.attachReceipt))
                            EntityImageAvatar(
                              entityKind: 'expense',
                              entityUid: '${e['expense_uid'] ?? ''}',
                              label: '${e['category_name'] ?? ''}',
                            )
                          else
                            const CircleAvatar(
                              child: Icon(Icons.receipt_long_outlined),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${e['category_name']} · ${e['expense_no']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  ModuleFoundation.formatDate(
                                    ModuleFoundation.number(e['occurred_at_ms']),
                                  ),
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
                                  ModuleFoundation.number(e['amount_paise']),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              _badge(
                                context,
                                '${e['status']}',
                                _stateColor(cs, '${e['status']}'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if ('${e['description'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          '${e['description']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (e['status'] == 'DRAFT' &&
                          e['approval_state'] == 'APPROVED' &&
                          p.can(ExpensesFunctionKeys.recognizeCost)) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.tonalIcon(
                            onPressed: () => _recognize('${e['expense_uid']}'),
                            icon: const Icon(Icons.check_circle_outline, size: 18),
                            label: const Text('Recognize Cost'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  // ── 3. RECURRING EXPENSES TAB ─────────────────────────────────────────────

  Widget _buildRecurringTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now().millisecondsSinceEpoch;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Recurring Due Calendar',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(ExpensesFunctionKeys.createSchedule))
              FilledButton.icon(
                onPressed: _openScheduleDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Schedule'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (p.can(ExpensesFunctionKeys.dueCalendar))
          Text(
            'Scheduled rent, utility, and maintenance cycles sorted by next due date.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 12),
        if (data.schedules.isEmpty)
          _emptyCard('No recurring expense schedules configured yet.')
        else
          for (final s in data.schedules)
            Builder(
              builder: (context) {
                final meta = data.scheduleMetaByUid['${s['record_uid']}'];
                final dueMs = ModuleFoundation.number(s['next_due_ms']);
                final overdue = dueMs < now;
                final dueSoon =
                    !overdue && dueMs <= now + const Duration(days: 7).inMilliseconds;
                final dueLabel = overdue
                    ? 'OVERDUE'
                    : dueSoon
                    ? 'DUE SOON'
                    : 'SCHEDULED';
                final dueColor = overdue
                    ? cs.error
                    : dueSoon
                    ? const Color(0xFFB45309)
                    : const Color(0xFF15803D);
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${meta?['document_no'] ?? 'REC'} · ${s['source_uid']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${s['cadence']} · Next Due: ${ModuleFoundation.formatDate(dueMs)}',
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
                                    ModuleFoundation.number(meta?['charge_paise']),
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _badge(context, dueLabel, dueColor),
                              ],
                            ),
                          ],
                        ),
                        if ('${s['last_cycle_key'] ?? ''}'.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Last generated cycle: ${s['last_cycle_key']}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                        if (p.can(ExpensesFunctionKeys.generateCycleDraft)) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              onPressed: () =>
                                  _generateCycleDraft('${s['record_uid']}'),
                              icon: const Icon(Icons.bolt_rounded, size: 18),
                              label: const Text('Generate Cycle Draft'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }

  // ── 4. BILLS & DUE TRACKING TAB ───────────────────────────────────────────

  Widget _buildBillsTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now().millisecondsSinceEpoch;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Bills & Due Tracking',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(ExpensesFunctionKeys.registerBill))
              FilledButton.icon(
                onPressed: _openRegisterBillDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Register Bill'),
              ),
          ],
        ),
        if (p.can(ExpensesFunctionKeys.outstandingStatus)) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total Outstanding Payable',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  ModuleFoundation.rupees(data.outstandingBillsPaise),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: data.outstandingBillsPaise > 0
                        ? cs.error
                        : const Color(0xFF15803D),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (data.bills.isEmpty)
          _emptyCard('No operating vendor/utility bills registered yet.')
        else
          for (final b in data.bills)
            Builder(
              builder: (context) {
                Map<String, Object?> meta = const {};
                try {
                  final d = jsonDecode('${b['note'] ?? '{}'}');
                  if (d is Map) meta = d.map((k, v) => MapEntry('$k', v));
                } catch (_) {}
                final dueMs = ModuleFoundation.number(b['due_at_ms']);
                final state = '${b['state']}';
                final overdue = state != 'PAID' && dueMs > 0 && dueMs < now;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${b['document_no'] ?? 'BIL'} · ${b['counterparty_ref']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${meta['category'] ?? 'Operating'} · Due ${ModuleFoundation.formatDate(dueMs)}',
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
                                    ModuleFoundation.number(b['charge_paise']),
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _badge(
                                  context,
                                  overdue ? 'OVERDUE' : state,
                                  _stateColor(cs, overdue ? 'OVERDUE' : state),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if ('${meta['bill_ref'] ?? ''}'.isNotEmpty ||
                            '${meta['settlement_ref'] ?? ''}'.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${'${meta['bill_ref'] ?? ''}'.isNotEmpty ? 'Bill Ref: ${meta['bill_ref']}  ' : ''}'
                            '${'${meta['settlement_ref'] ?? ''}'.isNotEmpty ? 'Settled: ${meta['settlement_ref']}' : ''}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (state == 'UNPAID' &&
                                p.can(ExpensesFunctionKeys.paymentRequest))
                              OutlinedButton(
                                onPressed: () =>
                                    _openBillPaymentRequestDialog(b),
                                child: const Text('Request Payment'),
                              ),
                            if (state != 'PAID' &&
                                p.can(ExpensesFunctionKeys.outstandingStatus)) ...[
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: () => _markBillPaid(b),
                                child: const Text('Mark Paid'),
                              ),
                            ],
                          ],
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

  // ── 5. STAFF REIMBURSEMENTS TAB ───────────────────────────────────────────

  Widget _buildClaimsTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Staff Reimbursements',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(ExpensesFunctionKeys.submitClaim))
              FilledButton.icon(
                onPressed: () => _openSubmitClaimDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Submit Claim'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (data.claims.isEmpty)
          _emptyCard('No staff reimbursement claims submitted yet.')
        else
          for (final c in data.claims)
            Builder(
              builder: (context) {
                Map<String, Object?> meta = const {};
                try {
                  final d = jsonDecode('${c['note'] ?? '{}'}');
                  if (d is Map) meta = d.map((k, v) => MapEntry('$k', v));
                } catch (_) {}
                final state = '${c['state']}';
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${c['document_no'] ?? 'CLM'} · ${c['counterparty_ref']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${meta['category'] ?? ''} · ${ModuleFoundation.formatDate(ModuleFoundation.number(c['occurred_at_ms']))}',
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
                                    ModuleFoundation.number(c['charge_paise']),
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _badge(context, state, _stateColor(cs, state)),
                              ],
                            ),
                          ],
                        ),
                        if ('${meta['note'] ?? ''}'.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${meta['note']}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        if (state == 'SUBMITTED' &&
                            p.isSupervisor &&
                            p.can(ExpensesFunctionKeys.recognizeClaimCost)) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(
                              onPressed: () => _recognizeClaim(c),
                              child: const Text('Recognize Claim Cost'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }

  // ── 6. APPROVALS & AUDIT HISTORY TAB ──────────────────────────────────────

  Widget _buildApprovalsTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final isOwner = p.actorRoleCode.toUpperCase() == 'OWNER';

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Text(
          'Pending Expense Reviews (${data.approvals.length})',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Approval recognizes operating cost eligibility only — Cash Handling owns physical settlement.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        if (data.approvals.isEmpty)
          _emptyCard('No pending expense reviews.')
        else
          for (final req in data.approvals)
            Builder(
              builder: (context) {
                final isSelf = req['requested_by'] == '${p.actorUserId}';
                final canApprove = p.can(ExpensesFunctionKeys.approveExpense);
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${req['expense_no']} · ${req['category_name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              ModuleFoundation.rupees(
                                ModuleFoundation.number(req['amount_paise']),
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        if ('${req['description'] ?? ''}'.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '${req['description']}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (canApprove && p.isSupervisor && !isSelf)
                              FilledButton(
                                onPressed: () => _review(req),
                                child: const Text('Review'),
                              )
                            else if (canApprove && isOwner && isSelf)
                              FilledButton.tonalIcon(
                                onPressed: () =>
                                    _review(req, allowOwnerOverride: true),
                                icon: const Icon(
                                  Icons.verified_user_outlined,
                                  size: 18,
                                ),
                                label: const Text('Owner Override'),
                              )
                            else
                              Text(
                                'Awaiting another supervisor',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        if (p.can(ExpensesFunctionKeys.auditHistory)) ...[
          const SizedBox(height: 16),
          Text(
            'Decision Audit Trail (${data.auditLog.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (data.auditLog.isEmpty)
            _emptyCard('Approved and rejected review decisions appear here.')
          else
            for (final a in data.auditLog)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    '${a['expense_no']} · ${a['category_name']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'By ${a['decided_by'] ?? '-'} · ${a['reason'] ?? ''}\n'
                    '${ModuleFoundation.formatDate(ModuleFoundation.number(a['decided_at_ms'] ?? a['modified_at_ms']))}',
                  ),
                  isThreeLine: true,
                  trailing: _badge(
                    context,
                    '${a['state']}',
                    _stateColor(cs, '${a['state']}'),
                  ),
                ),
              ),
        ],
      ],
    );
  }

  // ── 7. BUDGETS & REPORTS TAB ──────────────────────────────────────────────

  Widget _buildBudgetsTab(ExpensesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Budgets & Controls',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(ExpensesFunctionKeys.reportsHandoff)) ...[
              IconButton.filledTonal(
                tooltip: 'Export CSV',
                onPressed: _exportCsv,
                icon: const Icon(Icons.download_outlined, size: 20),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Print Report',
                onPressed: () => _printReport(data),
                icon: const Icon(Icons.print_outlined, size: 20),
              ),
              const SizedBox(width: 6),
            ],
            if (p.can(ExpensesFunctionKeys.createCategoryBudget))
              FilledButton.icon(
                onPressed: _openBudgetDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Set Budget'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (data.budgets.isEmpty)
          _emptyCard('No monthly category budgets configured yet.')
        else
          for (final b in data.budgets)
            Builder(
              builder: (context) {
                final limit = ModuleFoundation.number(b['amount_paise']);
                final actual = b['actual_paise'] != null
                    ? ModuleFoundation.number(b['actual_paise'])
                    : null;
                final ratio = (actual != null && limit > 0)
                    ? (actual / limit)
                    : 0.0;
                final barColor = ratio >= 1.0
                    ? cs.error
                    : ratio >= 0.8
                    ? const Color(0xFFB45309)
                    : const Color(0xFF15803D);
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${b['category_code']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Limit ${ModuleFoundation.rupees(limit)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${ModuleFoundation.formatDate(ModuleFoundation.number(b['start_ms']))} – '
                          '${ModuleFoundation.formatDate(ModuleFoundation.number(b['end_ms']))}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        if (actual != null &&
                            p.can(ExpensesFunctionKeys.actualVsBudget)) ...[
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: ratio.clamp(0.0, 1.0),
                            color: barColor,
                            backgroundColor: barColor.withValues(alpha: 0.14),
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Actual: ${ModuleFoundation.rupees(actual)} (${(ratio * 100).toStringAsFixed(0)}%)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: barColor,
                                ),
                              ),
                              Text(
                                actual <= limit
                                    ? 'Left ${ModuleFoundation.rupees(limit - actual)}'
                                    : 'Over by ${ModuleFoundation.rupees(actual - limit)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        if (p.can(ExpensesFunctionKeys.operatingScope)) ...[
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.policy_outlined, color: cs.primary, size: 20),
                      const SizedBox(width: 8),
                      const Text(
                        'Operating Scope Boundary Policy',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Included: Rent, Electricity, Utilities, Packaging, Maintenance, Marketing, Delivery.\n'
                    'Excluded (owned by dedicated modules): Stock Purchase → Purchase, Payroll/Salary → Staff, '
                    'Asset Acquisition → Assets, Refunds → Returns, Transfers/Drawings → Cash Handling.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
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

class _ExpenseDialog extends StatefulWidget {
  const _ExpenseDialog({
    required this.service,
    required this.expenseUid,
    required this.policy,
  });
  final ExpensesService service;
  final String expenseUid;
  final ModulePolicySnapshot policy;

  @override
  State<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<_ExpenseDialog> {
  final _cat = TextEditingController();
  final _amt = TextEditingController();
  final _desc = TextEditingController();
  String _method = 'CASH';
  String _scope = 'OPERATING';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _cat.dispose();
    _amt.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Operating Expense'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SmartSuggestionField(
              controller: _cat,
              kind: 'expense',
              labelText: 'Expense category *',
              autofocus: true,
            ),
            const SizedBox(height: 8),
            if (widget.policy.can(ExpensesFunctionKeys.ownershipClassification))
              DropdownButtonFormField<String>(
                initialValue: _scope,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Cost Ownership Classification',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'OPERATING',
                    child: Text('Operating Branch Expense (Allowed)'),
                  ),
                  DropdownMenuItem(
                    value: 'PURCHASE',
                    child: Text('Stock Purchase (Redirect to Purchase)'),
                  ),
                  DropdownMenuItem(
                    value: 'PAYROLL',
                    child: Text('Staff Payroll (Redirect to Staff)'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _scope = v);
                },
              ),
            const SizedBox(height: 8),
            if (widget.policy.can(ExpensesFunctionKeys.attachReceipt))
              EntityImagePickerField(
                entityKind: 'expense',
                entityUid: widget.expenseUid,
                authorize: () => widget.service.foundation.authorize(
                  ExpensesFunctionKeys.attachReceipt,
                ),
                label: _cat.text,
                labelController: _cat,
                onChanged: (_) {},
              ),
            TextField(
              controller: _amt,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount ₹ *'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _method,
              decoration: const InputDecoration(
                labelText: 'Intended payment route',
              ),
              items: const [
                DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                DropdownMenuItem(value: 'BANK', child: Text('Bank')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _method = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _desc,
              decoration: const InputDecoration(labelText: 'Notes / Bill Ref'),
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
                  await widget.service.saveExpense(
                    categoryName: _cat.text,
                    expenseUid: widget.expenseUid,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    description: _desc.text,
                    method: _method,
                    sourceKind: _scope,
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
        child: const Text('Save Draft'),
      ),
    ],
  );
}

class _BulkImportDialog extends StatefulWidget {
  const _BulkImportDialog({required this.service});
  final ExpensesService service;

  @override
  State<_BulkImportDialog> createState() => _BulkImportDialogState();
}

class _BulkImportDialogState extends State<_BulkImportDialog> {
  final _csv = TextEditingController(
    text:
        'Electricity,1250,UPI,TNEB monthly bill\nPackaging & Supplies,420,CASH,Cake boxes',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Bulk Import Expenses (CSV)'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'One expense per line: Category,Amount,Method,Notes',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _csv,
            maxLines: 5,
            decoration: const InputDecoration(border: OutlineInputBorder()),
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
        onPressed: _saving ? null : () => Navigator.pop(context),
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
                  final count = await widget.service.bulkImportExpensesCsv(
                    _csv.text,
                  );
                  if (context.mounted) Navigator.pop(context, count);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Import Drafts'),
      ),
    ],
  );
}

class _RecurringScheduleDialog extends StatefulWidget {
  const _RecurringScheduleDialog({required this.service});
  final ExpensesService service;

  @override
  State<_RecurringScheduleDialog> createState() =>
      _RecurringScheduleDialogState();
}

class _RecurringScheduleDialogState extends State<_RecurringScheduleDialog> {
  final _cat = TextEditingController(text: 'Rent');
  final _amt = TextEditingController(text: '15000');
  final _note = TextEditingController(text: 'Shop monthly rent');
  String _cadence = 'MONTHLY';
  String _method = 'BANK';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _cat.dispose();
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Recurring Schedule'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _cat,
            decoration: const InputDecoration(labelText: 'Category *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _cadence,
            decoration: const InputDecoration(labelText: 'Cadence *'),
            items: const [
              DropdownMenuItem(value: 'WEEKLY', child: Text('Weekly')),
              DropdownMenuItem(value: 'MONTHLY', child: Text('Monthly')),
              DropdownMenuItem(value: 'QUARTERLY', child: Text('Quarterly')),
              DropdownMenuItem(value: 'YEARLY', child: Text('Yearly')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _cadence = v);
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _method,
            decoration: const InputDecoration(labelText: 'Payment Route'),
            items: const [
              DropdownMenuItem(value: 'BANK', child: Text('Bank')),
              DropdownMenuItem(value: 'UPI', child: Text('UPI')),
              DropdownMenuItem(value: 'CASH', child: Text('Cash')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _method = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Notes'),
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
                  await widget.service.createRecurringSchedule(
                    categoryName: _cat.text,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    cadence: _cadence,
                    nextDueMs: DateTime.now()
                        .add(const Duration(days: 3))
                        .millisecondsSinceEpoch,
                    method: _method,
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
        child: const Text('Create Schedule'),
      ),
    ],
  );
}

class _RegisterBillDialog extends StatefulWidget {
  const _RegisterBillDialog({required this.service});
  final ExpensesService service;

  @override
  State<_RegisterBillDialog> createState() => _RegisterBillDialogState();
}

class _RegisterBillDialogState extends State<_RegisterBillDialog> {
  final _vendor = TextEditingController(text: 'TNEB Power Board');
  final _cat = TextEditingController(text: 'Electricity');
  final _amt = TextEditingController(text: '2400');
  final _ref = TextEditingController(text: 'EB-2026-12');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _vendor.dispose();
    _cat.dispose();
    _amt.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Register Operating Bill'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _vendor,
            decoration: const InputDecoration(labelText: 'Vendor / Biller *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cat,
            decoration: const InputDecoration(labelText: 'Category *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Bill Amount ₹ *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Bill / Invoice No'),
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
                  await widget.service.registerBill(
                    vendorName: _vendor.text,
                    categoryName: _cat.text,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    dueAtMs: DateTime.now()
                        .add(const Duration(days: 5))
                        .millisecondsSinceEpoch,
                    billRef: _ref.text,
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
        child: const Text('Register Bill'),
      ),
    ],
  );
}

class _BillPaymentRequestDialog extends StatefulWidget {
  const _BillPaymentRequestDialog({required this.service, required this.bill});
  final ExpensesService service;
  final Map<String, Object?> bill;

  @override
  State<_BillPaymentRequestDialog> createState() =>
      _BillPaymentRequestDialogState();
}

class _BillPaymentRequestDialogState extends State<_BillPaymentRequestDialog> {
  String _method = 'UPI';
  final _note = TextEditingController(text: 'Approved for bill settlement');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Payment Request · ${widget.bill['document_no'] ?? ''}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _method,
          decoration: const InputDecoration(labelText: 'Payment Route'),
          items: const [
            DropdownMenuItem(value: 'UPI', child: Text('UPI')),
            DropdownMenuItem(value: 'BANK', child: Text('Bank Transfer')),
            DropdownMenuItem(value: 'CASH', child: Text('Cash Drawer')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _method = v);
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Request Note *'),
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
                  await widget.service.requestBillPayment(
                    billUid: '${widget.bill['record_uid']}',
                    method: _method,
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
        child: const Text('Submit Request'),
      ),
    ],
  );
}

class _SubmitClaimDialog extends StatefulWidget {
  const _SubmitClaimDialog({required this.service, required this.staff});
  final ExpensesService service;
  final List<Map<String, Object?>> staff;

  @override
  State<_SubmitClaimDialog> createState() => _SubmitClaimDialogState();
}

class _SubmitClaimDialogState extends State<_SubmitClaimDialog> {
  final _staffName = TextEditingController();
  final _cat = TextEditingController(text: 'Delivery & Fuel');
  final _amt = TextEditingController(text: '350');
  final _note = TextEditingController(text: 'Cake delivery petrol bill');
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _staffName.text = widget.staff.isNotEmpty
        ? '${widget.staff.first['display_name']}'
        : 'Delivery Staff';
  }

  @override
  void dispose() {
    _staffName.dispose();
    _cat.dispose();
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Submit Staff Reimbursement'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _staffName,
            decoration: const InputDecoration(labelText: 'Staff Name *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cat,
            decoration: const InputDecoration(labelText: 'Operating Category *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Claim Amount ₹ *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Bill / Claim Details *'),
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
                  await widget.service.submitReimbursementClaim(
                    staffName: _staffName.text,
                    categoryName: _cat.text,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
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
        child: const Text('Submit Claim'),
      ),
    ],
  );
}

class _ReviewExpenseDialog extends StatefulWidget {
  const _ReviewExpenseDialog({
    required this.expenseNo,
    required this.allowOwnerOverride,
  });
  final String expenseNo;
  final bool allowOwnerOverride;

  @override
  State<_ReviewExpenseDialog> createState() => _ReviewExpenseDialogState();
}

class _ReviewExpenseDialogState extends State<_ReviewExpenseDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.allowOwnerOverride
          ? 'Owner Override · ${widget.expenseNo}'
          : 'Review ${widget.expenseNo}',
    ),
    content: TextField(
      controller: _reason,
      autofocus: true,
      maxLength: 1000,
      decoration: const InputDecoration(labelText: 'Review reason *'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(
          context,
          (approve: false, reason: _reason.text),
        ),
        child: const Text('Reject'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          (approve: true, reason: _reason.text),
        ),
        child: Text(
          widget.allowOwnerOverride ? 'Approve Override' : 'Approve',
        ),
      ),
    ],
  );
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({required this.service});
  final ExpensesService service;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  final _cat = TextEditingController(text: 'Electricity');
  final _limit = TextEditingController(text: '5000');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _cat.dispose();
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Set Monthly Budget'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SmartSuggestionField(
          controller: _cat,
          kind: 'expense',
          labelText: 'Category *',
          autofocus: true,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _limit,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Monthly Limit ₹ *'),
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
                  await widget.service.saveBudget(
                    categoryName: _cat.text,
                    limitPaise: ModuleFoundation.parsePaise(_limit.text),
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
        child: const Text('Save'),
      ),
    ],
  );
}
