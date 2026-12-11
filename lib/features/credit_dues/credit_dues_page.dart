import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'credit_dues_service.dart';

class CreditDuesPage extends StatefulWidget {
  const CreditDuesPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<CreditDuesPage> createState() => _CreditDuesPageState();
}

class _CreditDuesPageState extends State<CreditDuesPage> {
  late final CreditDuesService _service = CreditDuesService(
    widget.database,
    controller: widget.controller,
  );
  late Future<CreditDuesSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'accounts',
      title: 'Customer Dues',
      icon: Icons.call_received_outlined,
    ),
    UiItem(
      id: 'supplier_dues',
      title: 'Supplier Dues',
      icon: Icons.call_made_outlined,
    ),
    UiItem(
      id: 'collections',
      title: 'Collections',
      icon: Icons.account_balance_wallet_outlined,
    ),
    UiItem(
      id: 'due_management',
      title: 'Due Aging',
      icon: Icons.schedule_outlined,
    ),
    UiItem(
      id: 'follow_up',
      title: 'Follow-Up',
      icon: Icons.notifications_active_outlined,
    ),
    UiItem(
      id: 'settlements',
      title: 'Settlements',
      icon: Icons.check_circle_outline,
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
    if (p.canAny([
      CreditDuesFunctionKeys.overviewOpen,
      CreditDuesFunctionKeys.totalReceivables,
      CreditDuesFunctionKeys.totalPayables,
      CreditDuesFunctionKeys.dueToday,
      CreditDuesFunctionKeys.overdueSummary,
      CreditDuesFunctionKeys.pendingAcknowledgements,
    ]))
      _tabs[0],
    if (p.canAny([
      CreditDuesFunctionKeys.accountsOpen,
      CreditDuesFunctionKeys.customerOutstanding,
      CreditDuesFunctionKeys.customerCreditLimit,
      CreditDuesFunctionKeys.customerCreditStatus,
      CreditDuesFunctionKeys.customerDueAgeing,
      CreditDuesFunctionKeys.customerStatement,
      CreditDuesFunctionKeys.creditLimitChangeRequest,
    ]))
      _tabs[1],
    if (p.canAny([
      CreditDuesFunctionKeys.supplierDuesOpen,
      CreditDuesFunctionKeys.supplierOutstanding,
      CreditDuesFunctionKeys.supplierCreditLimit,
      CreditDuesFunctionKeys.supplierDueAgeing,
      CreditDuesFunctionKeys.supplierStatement,
      CreditDuesFunctionKeys.paymentClaimStatus,
    ]))
      _tabs[2],
    if (p.canAny([
      CreditDuesFunctionKeys.collectionsOpen,
      CreditDuesFunctionKeys.recordCustomerCollection,
      CreditDuesFunctionKeys.allocateCustomerPayment,
      CreditDuesFunctionKeys.allocateCustomerAdvance,
      CreditDuesFunctionKeys.settleCustomerDue,
    ]))
      _tabs[3],
    if (p.canAny([
      CreditDuesFunctionKeys.agingBuckets,
      CreditDuesFunctionKeys.overdueQueue,
      CreditDuesFunctionKeys.dueDateExtensionRequest,
    ]))
      _tabs[4],
    if (p.canAny([
      CreditDuesFunctionKeys.automaticReminders,
      CreditDuesFunctionKeys.customerDueReminder,
      CreditDuesFunctionKeys.supplierDueReminder,
      CreditDuesFunctionKeys.recordPaymentPromise,
      CreditDuesFunctionKeys.disputeCustomerDue,
    ]))
      _tabs[5],
    if (p.canAny([
      CreditDuesFunctionKeys.settlementsOpen,
      CreditDuesFunctionKeys.allocateSupplierPayment,
      CreditDuesFunctionKeys.supplierOwnerPaymentAcceptance,
      CreditDuesFunctionKeys.customerReturnCreditAdjustment,
      CreditDuesFunctionKeys.approveWriteOff,
    ]))
      _tabs[6],
  ];

  // ============================================================================
  // Action Dialog Launchers
  // ============================================================================

  Future<void> _openCaptureDialog(CreditDuesSnapshot data) async {
    if (data.parties.isEmpty && data.eligibleSales.isEmpty) {
      _snack('No active customers found in this branch.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ObligationDialog(
        parties: data.parties,
        eligibleSales: data.eligibleSales,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Customer receivable captured.');
    }
  }

  Future<void> _openCreditLimitDialog(
    List<Map<String, Object?>> parties,
    String side,
  ) async {
    if (parties.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CreditLimitDialog(
        parties: parties,
        side: side,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Credit limit updated.');
    }
  }

  Future<void> _openLimitChangeRequestDialog(
    List<Map<String, Object?>> parties,
  ) async {
    if (parties.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _LimitChangeRequestDialog(parties: parties, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Credit limit change requested.');
    }
  }

  Future<void> _openReviewWorkItemDialog({
    required String title,
    required String confirmLabel,
    required Future<void> Function(String note) onSubmit,
    required String successMsg,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _NoteActionDialog(
        title: title,
        confirmLabel: confirmLabel,
        fieldLabel: 'Decision Note *',
        initialText: 'Approved by supervisor',
        onSubmit: onSubmit,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(successMsg);
    }
  }

  Future<void> _openStatementSheet(
    CreditDuesSnapshot data, {
    required String partyUid,
    required String side,
  }) async {
    final partyName = data.partyName(partyUid);
    final obs = data.allObligations
        .where((o) => '${o['party_uid']}' == partyUid && '${o['side']}' == side)
        .toList();
    final allocs = data.allocations
        .where((a) => '${a['party_uid']}' == partyUid && '${a['side']}' == side)
        .toList();
    final claims = side == 'PAYABLE'
        ? data.supplierClaims
              .where((c) => '${c['party_uid']}' == partyUid)
              .toList()
        : const <Map<String, Object?>>[];
    final limit = data.creditLimitsByParty[partyUid];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, ctrl) => ListView(
          controller: ctrl,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${side == 'RECEIVABLE' ? 'Customer' : 'Supplier'} Statement',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '$partyName${limit != null ? ' · Limit: ${ModuleFoundation.rupees(limit)}' : ''}',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const Divider(height: 20),
            Text(
              'Obligations (${obs.length})',
              style: Theme.of(ctx).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            if (obs.isEmpty)
              const ListTile(dense: true, title: Text('No obligations yet.'))
            else
              for (final o in obs)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${ModuleFoundation.documentLabel(o)} · ${o['state']}'),
                  subtitle: Text(
                    'Due: ${ModuleFoundation.formatDate(ModuleFoundation.number(o['due_ms']))}',
                  ),
                  trailing: Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(o['principal_paise']),
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            const Divider(height: 20),
            Text(
              'Allocations & Adjustments (${allocs.length})',
              style: Theme.of(ctx).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            if (allocs.isEmpty)
              const ListTile(dense: true, title: Text('No allocations yet.'))
            else
              for (final a in allocs)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${a['evidence_kind']} · ${ModuleFoundation.documentLabel(a , fallback: 'Payment')}'),
                  subtitle: Text(
                    ModuleFoundation.formatDate(
                      ModuleFoundation.number(a['effective_ms']),
                    ),
                  ),
                  trailing: Text(
                    '-${ModuleFoundation.rupees(ModuleFoundation.number(a['amount_paise']))}',
                    style: const TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            if (claims.isNotEmpty) ...[
              const Divider(height: 20),
              Text(
                'Supplier Payment Claims (${claims.length})',
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              for (final c in claims)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${c['document_no'] ?? ''} · ${c['counterparty_ref']} (${c['state']})',
                  ),
                  trailing: Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(c['charge_paise']),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openSupplierClaimDialog(CreditDuesSnapshot data) async {
    if (data.suppliers.isEmpty) {
      _snack('No active suppliers in this branch.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierClaimDialog(
        suppliers: data.suppliers,
        payables: data.payables,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Supplier payment claim logged.');
    }
  }

  Future<void> _requestCollection(Map<String, Object?> ob) async {
    final open = ModuleFoundation.number(ob['outstanding_paise']);
    if (open <= 0) return;
    try {
      await _service.settleObligation(
        obligationUid: '${ob['record_uid']}',
        partyUid: '${ob['party_uid']}',
        direction: '${ob['side']}',
        amountPaise: open,
        method: 'CASH',
      );
      _refresh();
      _snack('Collection request queued for payment confirmation.');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openSettleDirectDialog(
    Map<String, Object?> ob, {
    required bool supplier,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SettleDirectDialog(
        obligation: ob,
        supplier: supplier,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(
        supplier ? 'Supplier payment settled.' : 'Customer due settled.',
      );
    }
  }

  Future<void> _openAllocateConfirmedDialog(
    Map<String, Object?> ob, {
    required bool supplier,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AllocateConfirmedDialog(
        obligation: ob,
        supplier: supplier,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Confirmed payment allocated.');
    }
  }

  Future<void> _openAdvanceDialog(List<Map<String, Object?>> receivables) async {
    if (receivables.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AdvanceAllocDialog(
        receivables: receivables,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Customer advance allocated.');
    }
  }

  Future<void> _openExtendDueDialog(List<Map<String, Object?>> obligations) async {
    if (obligations.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ExtendDueDialog(
        obligations: obligations,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Due date extension requested.');
    }
  }

  Future<void> _openReminderDialog(
    List<Map<String, Object?>> parties,
    String side,
  ) async {
    if (parties.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReminderDialog(
        parties: parties,
        side: side,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('${side == 'CUSTOMER' ? 'Customer' : 'Supplier'} reminder sent.');
    }
  }

  Future<void> _openPromiseDialog(List<Map<String, Object?>> parties) async {
    if (parties.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PromiseDialog(parties: parties, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Payment promise recorded.');
    }
  }

  Future<void> _openDisputeDialog(List<Map<String, Object?>> receivables) async {
    if (receivables.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _DisputeDialog(
        receivables: receivables,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Customer due dispute updated.');
    }
  }

  Future<void> _openAutoReminderDialog(Map<String, Object?>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AutoReminderDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Automatic reminder rules saved.');
    }
  }

  Future<void> _openReturnCreditDialog(
    List<Map<String, Object?>> receivables,
  ) async {
    if (receivables.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReturnCreditDialog(
        receivables: receivables,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Return credit adjustment applied.');
    }
  }

  Future<void> _openWriteOffDialog(
    List<Map<String, Object?>> receivables,
  ) async {
    if (receivables.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _WriteOffDialog(
        receivables: receivables,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Write-off approved & applied.');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<CreditDuesSnapshot>(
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
        return const Center(
          child: Text('No Credit & Dues submodules enabled.'),
        );
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('credit-submodules'),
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

  Widget _buildTab(CreditDuesSnapshot data, String id) {
    switch (id) {
      case 'overview':
        return _buildOverviewTab(data);
      case 'accounts':
        return _buildAccountsTab(data);
      case 'supplier_dues':
        return _buildSupplierDuesTab(data);
      case 'collections':
        return _buildCollectionsTab(data);
      case 'due_management':
        return _buildDueManagementTab(data);
      case 'follow_up':
        return _buildFollowUpTab(data);
      case 'settlements':
        return _buildSettlementsTab(data);
      default:
        return const SizedBox.shrink();
    }
  }

  // ============================================================================
  // Tab 1: Overview (6 keys)
  // ============================================================================
  Widget _buildOverviewTab(CreditDuesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final kpis = <Widget>[
      if (p.can(CreditDuesFunctionKeys.totalReceivables))
        _KpiTile(
          title: 'Receivables',
          value: ModuleFoundation.rupees(data.totalReceivablePaise),
          subtitle: '${data.receivables.length} open customer dues',
          icon: Icons.call_received_outlined,
          tint: Colors.green.shade700,
          onTap: () => setState(() => _selectedId = 'accounts'),
        ),
      if (p.can(CreditDuesFunctionKeys.totalPayables))
        _KpiTile(
          title: 'Payables',
          value: ModuleFoundation.rupees(data.totalPayablePaise),
          subtitle: '${data.payables.length} open supplier bills',
          icon: Icons.call_made_outlined,
          tint: Colors.deepOrange,
          onTap: () => setState(() => _selectedId = 'supplier_dues'),
        ),
      if (p.can(CreditDuesFunctionKeys.dueToday))
        _KpiTile(
          title: 'Due Today',
          value: ModuleFoundation.rupees(data.dueTodayPaise),
          subtitle: '${data.dueTodayCount} bills due today',
          icon: Icons.today_outlined,
          tint: Colors.blue,
          onTap: () => setState(() => _selectedId = 'due_management'),
        ),
      if (p.can(CreditDuesFunctionKeys.overdueSummary))
        _KpiTile(
          title: 'Overdue',
          value: ModuleFoundation.rupees(data.overduePaise),
          subtitle: '${data.overdueCount} past due',
          icon: Icons.warning_amber_outlined,
          tint: Colors.red,
          onTap: () => setState(() => _selectedId = 'due_management'),
        ),
      if (p.can(CreditDuesFunctionKeys.pendingAcknowledgements))
        _KpiTile(
          title: 'Pending Ack',
          value: '${data.pendingAckCount}',
          subtitle: 'Claims, limits & requests',
          icon: Icons.pending_actions_outlined,
          tint: Colors.purple,
          onTap: () => setState(() => _selectedId = 'settlements'),
        ),
      if (p.can(CreditDuesFunctionKeys.settlementsOpen))
        _KpiTile(
          title: 'Settlements',
          value: '${data.settlements.length}',
          subtitle: '${data.allocations.length} ledger allocations',
          icon: Icons.check_circle_outline,
          tint: Colors.teal,
          onTap: () => setState(() => _selectedId = 'settlements'),
        ),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          color: cs.primaryContainer.withValues(alpha: 0.45),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.account_balance_outlined,
                      color: cs.primary,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Credit & Dues Ledger',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${p.branchName} · ${p.actorRoleCode.toUpperCase()}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (p.can(CreditDuesFunctionKeys.accountsOpen) &&
                        (data.parties.isNotEmpty ||
                            data.eligibleSales.isNotEmpty))
                      FilledButton.icon(
                        onPressed: () => _openCaptureDialog(data),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Capture Due'),
                      ),
                    if (p.isSupervisor &&
                        p.can(CreditDuesFunctionKeys.customerCreditLimit) &&
                        data.parties.isNotEmpty)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _openCreditLimitDialog(data.parties, 'CUSTOMER'),
                        icon: const Icon(Icons.credit_score_outlined, size: 18),
                        label: const Text('Set Limit'),
                      ),
                    if (p.can(CreditDuesFunctionKeys.customerDueReminder) &&
                        data.parties.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () =>
                            _openReminderDialog(data.parties, 'CUSTOMER'),
                        icon: const Icon(Icons.send_outlined, size: 18),
                        label: const Text('Send Reminder'),
                      ),
                    if (p.can(CreditDuesFunctionKeys.paymentClaimStatus) &&
                        data.suppliers.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _openSupplierClaimDialog(data),
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: const Text('Log Claim'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (kpis.isEmpty)
          const Card(
            child: ListTile(title: Text('No overview KPIs enabled.')),
          )
        else
          UiOverviewGrid(
            children: kpis,
          ),
      ],
    );
  }

  // ============================================================================
  // Tab 2: Customer Dues / Accounts (7 keys)
  // ============================================================================
  Widget _buildAccountsTab(CreditDuesSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Customer Credit Accounts (${data.receivables.length})',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CreditDuesFunctionKeys.accountsOpen) &&
                (data.parties.isNotEmpty || data.eligibleSales.isNotEmpty))
              FilledButton.tonalIcon(
                onPressed: () => _openCaptureDialog(data),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Capture Due'),
              ),
            if (p.isSupervisor &&
                p.can(CreditDuesFunctionKeys.customerCreditLimit) &&
                data.parties.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () =>
                    _openCreditLimitDialog(data.parties, 'CUSTOMER'),
                icon: const Icon(Icons.credit_score_outlined, size: 18),
                label: const Text('Set Limit'),
              ),
            if (p.can(CreditDuesFunctionKeys.creditLimitChangeRequest) &&
                data.parties.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _openLimitChangeRequestDialog(data.parties),
                icon: const Icon(Icons.trending_up, size: 18),
                label: const Text('Limit Change'),
              ),
          ],
        ),
        if (p.canAny([
              CreditDuesFunctionKeys.customerCreditLimit,
              CreditDuesFunctionKeys.customerCreditStatus,
              CreditDuesFunctionKeys.customerStatement,
            ]) &&
            data.parties.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Customer Credit Standing',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final pt in data.parties.take(12))
            Builder(
              builder: (_) {
                final uid = '${pt['party_uid']}';
                final lim = data.creditLimitsByParty[uid];
                final status = data.customerCreditStatus(uid);
                final bal = data.receivables
                    .where((r) => '${r['party_uid']}' == uid)
                    .fold<int>(
                      0,
                      (n, r) =>
                          n + ModuleFoundation.number(r['outstanding_paise']),
                    );
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text('${pt['party_name']}'),
                    subtitle: Text(
                      'Due: ${ModuleFoundation.rupees(bal)}'
                      '${p.can(CreditDuesFunctionKeys.customerCreditLimit) && lim != null ? ' · Limit: ${ModuleFoundation.rupees(lim)}' : ''}',
                    ),
                    trailing: Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (p.can(CreditDuesFunctionKeys.customerCreditStatus))
                          _StatusChip(
                            label: status,
                            color: status == 'GOOD'
                                ? Colors.green
                                : status == 'NEAR_LIMIT'
                                ? Colors.orange
                                : Colors.red,
                          ),
                        if (p.can(CreditDuesFunctionKeys.customerStatement))
                          IconButton(
                            tooltip: 'Customer Statement',
                            onPressed: () => _openStatementSheet(
                              data,
                              partyUid: uid,
                              side: 'RECEIVABLE',
                            ),
                            icon: const Icon(Icons.article_outlined, size: 20),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
        if (p.can(CreditDuesFunctionKeys.creditLimitChangeRequest) &&
            data.limitChangeRequests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Limit Change Requests (${data.limitChangeRequests.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final req in data.limitChangeRequests)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${data.partyName('${req['source_uid']}')} → ${ModuleFoundation.rupees(ModuleFoundation.number(req['amount_paise']))}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${req['state']}',
                          color: req['state'] == 'APPROVED'
                              ? Colors.green
                              : req['state'] == 'REJECTED'
                              ? Colors.red
                              : Colors.orange,
                        ),
                      ],
                    ),
                    if (req['reason'] != null)
                      Text(
                        '${req['reason']}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (req['state'] == 'REQUESTED' && p.isSupervisor) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _openReviewWorkItemDialog(
                              title: 'Approve Credit Limit',
                              confirmLabel: 'Approve',
                              onSubmit: (note) =>
                                  _service.reviewCreditLimitChange(
                                    requestUid: '${req['record_uid']}',
                                    approve: true,
                                    note: note,
                                  ),
                              successMsg: 'Credit limit request approved.',
                            ),
                            child: const Text('Approve'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openReviewWorkItemDialog(
                              title: 'Reject Credit Limit',
                              confirmLabel: 'Reject',
                              onSubmit: (note) =>
                                  _service.reviewCreditLimitChange(
                                    requestUid: '${req['record_uid']}',
                                    approve: false,
                                    note: note,
                                  ),
                              successMsg: 'Credit limit request rejected.',
                            ),
                            child: const Text('Reject'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        if (p.can(CreditDuesFunctionKeys.customerOutstanding)) ...[
          Text(
            'Open Customer Receivables (${data.receivables.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.receivables.isEmpty)
            const Card(
              child: ListTile(title: Text('No open customer receivables.')),
            )
          else
            for (final ob in data.receivables)
              _buildObligationCard(data, ob, supplier: false),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 3: Supplier Dues (6 keys)
  // ============================================================================
  Widget _buildSupplierDuesTab(CreditDuesSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Supplier Dues (${data.payables.length})',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.isSupervisor &&
                p.can(CreditDuesFunctionKeys.supplierCreditLimit) &&
                data.suppliers.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () =>
                    _openCreditLimitDialog(data.suppliers, 'SUPPLIER'),
                icon: const Icon(Icons.credit_score_outlined, size: 18),
                label: const Text('Supplier Limit'),
              ),
            if (p.can(CreditDuesFunctionKeys.paymentClaimStatus) &&
                data.suppliers.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _openSupplierClaimDialog(data),
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                label: const Text('Log Claim'),
              ),
          ],
        ),
        if (p.canAny([
              CreditDuesFunctionKeys.supplierCreditLimit,
              CreditDuesFunctionKeys.supplierStatement,
            ]) &&
            data.suppliers.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Supplier Accounts',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final s in data.suppliers.take(12))
            Builder(
              builder: (_) {
                final uid = '${s['party_uid']}';
                final lim = data.creditLimitsByParty[uid];
                final bal = data.payables
                    .where((x) => '${x['party_uid']}' == uid)
                    .fold<int>(
                      0,
                      (n, x) =>
                          n + ModuleFoundation.number(x['outstanding_paise']),
                    );
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text('${s['party_name']}'),
                    subtitle: Text(
                      'Payable: ${ModuleFoundation.rupees(bal)}'
                      '${p.can(CreditDuesFunctionKeys.supplierCreditLimit) && lim != null ? ' · Limit: ${ModuleFoundation.rupees(lim)}' : ''}',
                    ),
                    trailing: p.can(CreditDuesFunctionKeys.supplierStatement)
                        ? IconButton(
                            tooltip: 'Supplier Statement',
                            onPressed: () => _openStatementSheet(
                              data,
                              partyUid: uid,
                              side: 'PAYABLE',
                            ),
                            icon: const Icon(Icons.article_outlined, size: 20),
                          )
                        : null,
                  ),
                );
              },
            ),
        ],
        if (p.can(CreditDuesFunctionKeys.paymentClaimStatus)) ...[
          const SizedBox(height: 12),
          Text(
            'Payment Claim Status (${data.supplierClaims.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.supplierClaims.isEmpty)
            const Card(
              child: ListTile(title: Text('No supplier payment claims logged.')),
            )
          else
            for (final c in data.supplierClaims)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(
                    '${c['document_no'] ?? ''} · ${data.partyName('${c['party_uid']}')}',
                  ),
                  subtitle: Text(
                    'Ref: ${c['counterparty_ref']} · ${c['note'] ?? ''}',
                  ),
                  trailing: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        ModuleFoundation.rupees(
                          ModuleFoundation.number(c['charge_paise']),
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      _StatusChip(
                        label: '${c['state']}',
                        color: c['state'] == 'ACCEPTED'
                            ? Colors.green
                            : c['state'] == 'DISPUTED'
                            ? Colors.red
                            : Colors.orange,
                      ),
                    ],
                  ),
                ),
              ),
        ],
        const SizedBox(height: 12),
        if (p.can(CreditDuesFunctionKeys.supplierOutstanding)) ...[
          Text(
            'Open Supplier Payables (${data.payables.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.payables.isEmpty)
            const Card(
              child: ListTile(title: Text('No open supplier payables.')),
            )
          else
            for (final ob in data.payables)
              _buildObligationCard(data, ob, supplier: true),
        ],
      ],
    );
  }

  Widget _buildObligationCard(
    CreditDuesSnapshot data,
    Map<String, Object?> ob, {
    required bool supplier,
  }) {
    final p = data.policy;
    final open = ModuleFoundation.number(ob['outstanding_paise']);
    final principal = ModuleFoundation.number(ob['principal_paise']);
    final ageDays = CreditDuesSnapshot.overdueDays(ob);
    final showAge = supplier
        ? p.can(CreditDuesFunctionKeys.supplierDueAgeing)
        : p.can(CreditDuesFunctionKeys.customerDueAgeing);
    final canAllocate = supplier
        ? p.can(CreditDuesFunctionKeys.allocateSupplierPayment)
        : p.can(CreditDuesFunctionKeys.allocateCustomerPayment);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${ob['party_name'] ?? data.partyName('${ob['party_uid']}')} · ${ModuleFoundation.documentLabel(ob)}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  ModuleFoundation.rupees(open),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: supplier ? Colors.deepOrange : Colors.green.shade700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Original: ${ModuleFoundation.rupees(principal)} · Due: ${ModuleFoundation.formatDate(ModuleFoundation.number(ob['due_ms']))}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _StatusChip(
                  label: '${ob['state']}',
                  color: ob['state'] == 'DISPUTED'
                      ? Colors.red
                      : ob['state'] == 'PARTIAL'
                      ? Colors.blue
                      : Colors.orange,
                ),
                if (showAge)
                  _StatusChip(
                    label: ageDays > 0 ? '${ageDays}d overdue' : 'Current',
                    color: ageDays > 0 ? Colors.red : Colors.teal,
                  ),
                if (!supplier &&
                    open > 0 &&
                    p.can(CreditDuesFunctionKeys.settleCustomerDue))
                  FilledButton.tonal(
                    onPressed: () =>
                        _openSettleDirectDialog(ob, supplier: false),
                    child: const Text('Settle'),
                  ),
                if (supplier &&
                    open > 0 &&
                    p.isSupervisor &&
                    p.can(CreditDuesFunctionKeys.allocateSupplierPayment))
                  FilledButton.tonal(
                    onPressed: () =>
                        _openSettleDirectDialog(ob, supplier: true),
                    child: const Text('Pay Supplier'),
                  ),
                if (!supplier &&
                    open > 0 &&
                    p.can(CreditDuesFunctionKeys.recordCustomerCollection))
                  OutlinedButton(
                    onPressed: () => _requestCollection(ob),
                    child: const Text('Collect Req'),
                  ),
                if (open > 0 && canAllocate)
                  OutlinedButton(
                    onPressed: () =>
                        _openAllocateConfirmedDialog(ob, supplier: supplier),
                    child: const Text('Allocate'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================================
  // Tab 4: Collections (5 keys)
  // ============================================================================
  Widget _buildCollectionsTab(CreditDuesSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Customer Collections',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CreditDuesFunctionKeys.allocateCustomerAdvance) &&
                data.receivables.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _openAdvanceDialog(data.receivables),
                icon: const Icon(Icons.savings_outlined, size: 18),
                label: const Text('Allocate Advance'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Receivables Ready to Collect (${data.receivables.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.receivables.isEmpty)
          const Card(
            child: ListTile(title: Text('No open receivables to collect.')),
          )
        else
          for (final ob in data.receivables)
            _buildObligationCard(data, ob, supplier: false),
        const SizedBox(height: 12),
        Text(
          'Collection Queue (${data.collectionRequests.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.collectionRequests.isEmpty)
          const Card(
            child: ListTile(title: Text('No collection requests queued.')),
          )
        else
          for (final w in data.collectionRequests)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: const Icon(Icons.pending_actions_outlined),
                title: Text(
                  '${ModuleFoundation.rupees(ModuleFoundation.number(w['amount_paise']))} · ${w['state']}',
                ),
                subtitle: Text(ModuleFoundation.displayReference(w['reason'], fallback: 'Balance adjustment')),
                trailing: _StatusChip(
                  label: '${w['state']}',
                  color: w['state'] == 'REQUESTED'
                      ? Colors.orange
                      : Colors.green,
                ),
              ),
            ),
      ],
    );
  }

  // ============================================================================
  // Tab 5: Due Management & Aging (3 keys)
  // ============================================================================
  Widget _buildDueManagementTab(CreditDuesSnapshot data) {
    final p = data.policy;
    final overdue = data.overdueList;
    final allOpen = [...data.receivables, ...data.payables];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Due Aging & Extensions',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (p.can(CreditDuesFunctionKeys.dueDateExtensionRequest) &&
                allOpen.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _openExtendDueDialog(allOpen),
                icon: const Icon(Icons.date_range_outlined, size: 18),
                label: const Text('Extend Due'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (p.can(CreditDuesFunctionKeys.agingBuckets)) ...[
          Text(
            'Receivables Aging Buckets',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          _AgingCard(summary: data.receivableAging, tint: Colors.green),
          const SizedBox(height: 8),
          Text(
            'Payables Aging Buckets',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          _AgingCard(summary: data.payableAging, tint: Colors.deepOrange),
          const SizedBox(height: 12),
        ],
        if (p.can(CreditDuesFunctionKeys.dueDateExtensionRequest) &&
            data.extensionRequests.isNotEmpty) ...[
          Text(
            'Due Date Extension Requests (${data.extensionRequests.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final ex in data.extensionRequests)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'New Due: ${ModuleFoundation.formatDate(ModuleFoundation.number(ex['due_at_ms']))}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${ex['state']}',
                          color: ex['state'] == 'APPROVED'
                              ? Colors.green
                              : ex['state'] == 'REJECTED'
                              ? Colors.red
                              : Colors.orange,
                        ),
                      ],
                    ),
                    Text(
                      '${ex['reason'] ?? ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (ex['state'] == 'REQUESTED' && p.isSupervisor) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _openReviewWorkItemDialog(
                              title: 'Approve Extension',
                              confirmLabel: 'Approve',
                              onSubmit: (note) =>
                                  _service.reviewDueDateExtension(
                                    requestUid: '${ex['record_uid']}',
                                    approve: true,
                                    note: note,
                                  ),
                              successMsg: 'Due date extension approved.',
                            ),
                            child: const Text('Approve'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openReviewWorkItemDialog(
                              title: 'Reject Extension',
                              confirmLabel: 'Reject',
                              onSubmit: (note) =>
                                  _service.reviewDueDateExtension(
                                    requestUid: '${ex['record_uid']}',
                                    approve: false,
                                    note: note,
                                  ),
                              successMsg: 'Due date extension rejected.',
                            ),
                            child: const Text('Reject'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (p.can(CreditDuesFunctionKeys.overdueQueue)) ...[
          Text(
            'Overdue Queue (${overdue.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (overdue.isEmpty)
            const Card(
              child: ListTile(title: Text('No overdue obligations right now.')),
            )
          else
            for (final ob in overdue)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: Icon(
                    ob['side'] == 'PAYABLE'
                        ? Icons.call_made_outlined
                        : Icons.call_received_outlined,
                    color: Colors.red,
                  ),
                  title: Text(
                    '${ob['party_name'] ?? data.partyName('${ob['party_uid']}')} · ${ModuleFoundation.documentLabel(ob)}',
                  ),
                  subtitle: Text(
                    '${CreditDuesSnapshot.overdueDays(ob)}d overdue · ${ob['side']}',
                  ),
                  trailing: Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(ob['outstanding_paise']),
                    ),
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 6: Follow-Up & Disputes (5 keys)
  // ============================================================================
  Widget _buildFollowUpTab(CreditDuesSnapshot data) {
    final p = data.policy;
    var autoEnabled = false;
    var autoDays = 3;
    var autoChannel = 'WHATSAPP';
    if (data.autoReminderConfig != null) {
      try {
        final m =
            jsonDecode('${data.autoReminderConfig!['note'] ?? '{}'}')
                as Map<String, dynamic>;
        autoEnabled = m['enabled'] == true;
        autoDays = ModuleFoundation.number(m['days_before_due']);
        autoChannel = '${m['channel'] ?? 'WHATSAPP'}';
      } catch (_) {}
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Follow-Up, Promises & Disputes',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CreditDuesFunctionKeys.customerDueReminder) &&
                data.parties.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _openReminderDialog(data.parties, 'CUSTOMER'),
                icon: const Icon(Icons.notifications_outlined, size: 18),
                label: const Text('Customer Reminder'),
              ),
            if (p.can(CreditDuesFunctionKeys.supplierDueReminder) &&
                data.suppliers.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () =>
                    _openReminderDialog(data.suppliers, 'SUPPLIER'),
                icon: const Icon(Icons.campaign_outlined, size: 18),
                label: const Text('Supplier Reminder'),
              ),
            if (p.can(CreditDuesFunctionKeys.recordPaymentPromise) &&
                data.parties.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _openPromiseDialog(data.parties),
                icon: const Icon(Icons.handshake_outlined, size: 18),
                label: const Text('Payment Promise'),
              ),
            if (p.can(CreditDuesFunctionKeys.disputeCustomerDue) &&
                data.receivables.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _openDisputeDialog(data.receivables),
                icon: const Icon(Icons.gavel_outlined, size: 18),
                label: const Text('Dispute Due'),
              ),
          ],
        ),
        if (p.can(CreditDuesFunctionKeys.automaticReminders)) ...[
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            color: Colors.indigo.withValues(alpha: 0.08),
            child: ListTile(
              leading: const Icon(Icons.auto_mode_outlined, color: Colors.indigo),
              title: Text(
                'Automatic Reminders · ${autoEnabled ? 'ENABLED' : 'OFF'}',
              ),
              subtitle: Text(
                autoEnabled
                    ? '$autoDays days before due via $autoChannel'
                    : 'Configure automated reminders for upcoming dues',
              ),
              trailing: p.isSupervisor
                  ? TextButton(
                      onPressed: () =>
                          _openAutoReminderDialog(data.autoReminderConfig),
                      child: const Text('Configure'),
                    )
                  : null,
            ),
          ),
        ],
        if (p.can(CreditDuesFunctionKeys.recordPaymentPromise)) ...[
          const SizedBox(height: 12),
          Text(
            'Payment Promises (${data.promises.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.promises.isEmpty)
            const Card(
              child: ListTile(title: Text('No payment promises recorded.')),
            )
          else
            for (final pr in data.promises)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.handshake_outlined),
                  title: Text(
                    '${pr['document_no'] ?? ''} · ${data.partyName('${pr['party_uid']}')}',
                  ),
                  subtitle: Text(
                    '${pr['counterparty_ref']} · ${pr['note'] ?? ''}',
                  ),
                  trailing: Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(pr['charge_paise']),
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
        ],
        if (p.can(CreditDuesFunctionKeys.disputeCustomerDue)) ...[
          const SizedBox(height: 12),
          Text(
            'Customer Disputes (${data.disputes.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.disputes.isEmpty)
            const Card(child: ListTile(title: Text('No disputes logged.')))
          else
            for (final d in data.disputes)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.gavel_outlined, color: Colors.red),
                  title: Text(
                    '${d['document_no'] ?? ''} · ${data.partyName('${d['party_uid']}')}',
                  ),
                  subtitle: Text('${d['counterparty_ref']} · ${d['note'] ?? ''}'),
                  trailing: _StatusChip(
                    label: '${d['state']}',
                    color: d['state'] == 'RESOLVED' ? Colors.green : Colors.red,
                  ),
                ),
              ),
        ],
        if (p.canAny([
          CreditDuesFunctionKeys.customerDueReminder,
          CreditDuesFunctionKeys.supplierDueReminder,
        ])) ...[
          const SizedBox(height: 12),
          Text(
            'Reminder Log (${data.reminders.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.reminders.isEmpty)
            const Card(child: ListTile(title: Text('No reminders sent yet.')))
          else
            for (final r in data.reminders)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.send_outlined, size: 18),
                  title: Text(
                    '${r['document_no'] ?? ''} · ${data.partyName('${r['party_uid']}')}',
                  ),
                  subtitle: Text('${r['counterparty_ref']} · ${r['note'] ?? ''}'),
                  trailing: _StatusChip(
                    label: '${r['state']}',
                    color: Colors.teal,
                  ),
                ),
              ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 7: Settlements, Adjustments & Write-Offs (5 keys)
  // ============================================================================
  Widget _buildSettlementsTab(CreditDuesSnapshot data) {
    final p = data.policy;
    final pendingClaims = data.supplierClaims
        .where((c) => c['state'] == 'CLAIMED')
        .toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Settlements & Adjustments',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.isSupervisor &&
                p.can(CreditDuesFunctionKeys.customerReturnCreditAdjustment) &&
                data.receivables.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _openReturnCreditDialog(data.receivables),
                icon: const Icon(Icons.assignment_return_outlined, size: 18),
                label: const Text('Return Credit'),
              ),
            if (p.isSupervisor &&
                p.can(CreditDuesFunctionKeys.approveWriteOff) &&
                data.receivables.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _openWriteOffDialog(data.receivables),
                icon: const Icon(Icons.money_off_outlined, size: 18),
                label: const Text('Write-Off'),
              ),
          ],
        ),
        if (p.isSupervisor &&
            p.can(CreditDuesFunctionKeys.supplierOwnerPaymentAcceptance) &&
            pendingClaims.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Supplier Claims Pending Acceptance (${pendingClaims.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final c in pendingClaims)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${c['document_no'] ?? ''} · ${data.partyName('${c['party_uid']}')}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        Text(
                          ModuleFoundation.rupees(
                            ModuleFoundation.number(c['charge_paise']),
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    Text(
                      'Ref: ${c['counterparty_ref']} · ${c['note'] ?? ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        FilledButton.tonal(
                          onPressed: () => _openReviewWorkItemDialog(
                            title: 'Accept Supplier Claim',
                            confirmLabel: 'Accept',
                            onSubmit: (note) =>
                                _service.reviewSupplierPaymentClaim(
                                  claimUid: '${c['record_uid']}',
                                  accept: true,
                                  note: note,
                                ),
                            successMsg: 'Supplier payment claim accepted.',
                          ),
                          child: const Text('Accept'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => _openReviewWorkItemDialog(
                            title: 'Dispute Supplier Claim',
                            confirmLabel: 'Dispute',
                            onSubmit: (note) =>
                                _service.reviewSupplierPaymentClaim(
                                  claimUid: '${c['record_uid']}',
                                  accept: false,
                                  note: note,
                                ),
                            successMsg: 'Supplier payment claim disputed.',
                          ),
                          child: const Text('Dispute'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        Text(
          'Settlement History (${data.settlements.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.settlements.isEmpty)
          const Card(child: ListTile(title: Text('No settlements yet.')))
        else
          for (final s in data.settlements)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: Icon(
                  s['direction'] == 'IN'
                      ? Icons.call_received_outlined
                      : Icons.call_made_outlined,
                  color: s['direction'] == 'IN'
                      ? Colors.green
                      : Colors.deepOrange,
                ),
                title: Text(
                  '${data.partyName('${s['party_uid'] ?? ''}')} · ${s['method']} (${s['direction']})',
                ),
                subtitle: Text(
                  'Ref: ${s['reference_code'] ?? ''} · ${ModuleFoundation.formatDate(ModuleFoundation.number(s['confirmed_ms']))}',
                ),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(s['amount_paise']),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        const SizedBox(height: 12),
        Text(
          'Ledger Allocations (${data.allocations.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.allocations.isEmpty)
          const Card(child: ListTile(title: Text('No allocations posted yet.')))
        else
          for (final a in data.allocations.take(25))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.link_outlined, size: 18),
                title: Text(
                  '${a['evidence_kind']} · ${data.partyName('${a['party_uid']}')}',
                ),
                subtitle: Text(
                  '${ModuleFoundation.documentLabel(a , fallback: 'Payment')} · ${ModuleFoundation.formatDate(ModuleFoundation.number(a['effective_ms']))}',
                ),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(a['amount_paise']),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
      ],
    );
  }
}

class _AgingCard extends StatelessWidget {
  const _AgingCard({required this.summary, required this.tint});
  final AgingBucketSummary summary;
  final Color tint;

  @override
  Widget build(BuildContext context) => Card(
    elevation: 0,
    color: tint.withValues(alpha: 0.08),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _MiniStat(
            label: 'Current',
            value: ModuleFoundation.rupees(summary.currentPaise),
          ),
          _MiniStat(
            label: '1-30d',
            value: ModuleFoundation.rupees(summary.days1To30Paise),
          ),
          _MiniStat(
            label: '31-60d',
            value: ModuleFoundation.rupees(summary.days31To60Paise),
          ),
          _MiniStat(
            label: '60+d',
            value: ModuleFoundation.rupees(summary.days60PlusPaise),
          ),
        ],
      ),
    ),
  );
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.tint,
    this.onTap,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    elevation: 0,
    color: tint.withValues(alpha: 0.08),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: tint.withValues(alpha: 0.24)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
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
                      color: tint,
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
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

// ============================================================================
// Dialogs (All StatefulWidget so TextEditingController disposes safely)
// ============================================================================

class _ObligationDialog extends StatefulWidget {
  const _ObligationDialog({
    required this.parties,
    required this.eligibleSales,
    required this.service,
  });
  final List<Map<String, Object?>> parties;
  final List<Map<String, Object?>> eligibleSales;
  final CreditDuesService service;

  @override
  State<_ObligationDialog> createState() => _ObligationDialogState();
}

class _ObligationDialogState extends State<_ObligationDialog> {
  late String _partyUid = widget.eligibleSales.isNotEmpty
      ? '${widget.eligibleSales.first['party_uid']}'
      : '${widget.parties.first['party_uid']}';
  late final _amt = TextEditingController(
    text: widget.eligibleSales.isNotEmpty
        ? (ModuleFoundation.number(widget.eligibleSales.first['total_paise']) /
                  100.0)
              .toStringAsFixed(2)
        : '500',
  );
  late final _ref = TextEditingController(
    text: widget.eligibleSales.isNotEmpty
        ? ModuleFoundation.documentLabel(widget.eligibleSales.first, fallback: 'Sale')
        : '',
  );
  String? _selectedSaleUid;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.eligibleSales.isNotEmpty) {
      _selectedSaleUid = '${widget.eligibleSales.first['sale_uid']}';
    }
  }

  @override
  void dispose() {
    _amt.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Capture Customer Due'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.eligibleSales.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _selectedSaleUid,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Posted Sales Invoice'),
              items: [
                for (final s in widget.eligibleSales)
                  DropdownMenuItem(
                    value: '${s['sale_uid']}',
                    child: Text(
                      '${ModuleFoundation.documentLabel(s, fallback: 'Sale')} · ${s['party_name']} (${ModuleFoundation.rupees(ModuleFoundation.number(s['total_paise']))})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v == null) return;
                final s = widget.eligibleSales.firstWhere(
                  (e) => '${e['sale_uid']}' == v,
                );
                setState(() {
                  _selectedSaleUid = v;
                  _partyUid = '${s['party_uid']}';
                  _ref.text = ModuleFoundation.documentLabel(s, fallback: 'Sale');
                  _amt.text =
                      (ModuleFoundation.number(s['total_paise']) / 100.0)
                          .toStringAsFixed(2);
                });
              },
            ),
          if (widget.parties.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _partyUid,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Customer *'),
              items: [
                for (final p in widget.parties)
                  DropdownMenuItem(
                    value: '${p['party_uid']}',
                    child: Text('${p['party_name']}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _partyUid = v);
              },
            ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Posted Sale No / UID *'),
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Invoice Amount ₹ *'),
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
                  final selectedSale = widget.eligibleSales.where(
                    (sale) => sale['sale_uid'] == _selectedSaleUid,
                  ).firstOrNull;
                  final sourceReference = selectedSale != null &&
                      _ref.text.trim() == ModuleFoundation.documentLabel(selectedSale, fallback: 'Sale')
                      ? '${selectedSale['sale_uid']}' : _ref.text;
                  await widget.service.createObligation(
                    partyUid: _partyUid,
                    direction: 'RECEIVABLE',
                    totalPaise: ModuleFoundation.parsePaise(_amt.text),
                    sourceRef: sourceReference,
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
        child: const Text('Capture'),
      ),
    ],
  );
}

class _CreditLimitDialog extends StatefulWidget {
  const _CreditLimitDialog({
    required this.parties,
    required this.side,
    required this.service,
  });
  final List<Map<String, Object?>> parties;
  final String side;
  final CreditDuesService service;

  @override
  State<_CreditLimitDialog> createState() => _CreditLimitDialogState();
}

class _CreditLimitDialogState extends State<_CreditLimitDialog> {
  late String _partyUid = '${widget.parties.first['party_uid']}';
  final _limit = TextEditingController(text: '25000');
  final _note = TextEditingController(text: 'Standard branch credit limit');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _limit.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.side == 'CUSTOMER'
          ? 'Set Customer Credit Limit'
          : 'Set Supplier Credit Limit',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Party *'),
            items: [
              for (final p in widget.parties)
                DropdownMenuItem(
                  value: '${p['party_uid']}',
                  child: Text('${p['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          TextField(
            controller: _limit,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Credit Limit ₹ *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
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
                  await widget.service.saveCreditLimit(
                    partyUid: _partyUid,
                    side: widget.side,
                    limitPaise: ModuleFoundation.parsePaise(_limit.text),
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
        child: const Text('Save Limit'),
      ),
    ],
  );
}

class _LimitChangeRequestDialog extends StatefulWidget {
  const _LimitChangeRequestDialog({
    required this.parties,
    required this.service,
  });
  final List<Map<String, Object?>> parties;
  final CreditDuesService service;

  @override
  State<_LimitChangeRequestDialog> createState() =>
      _LimitChangeRequestDialogState();
}

class _LimitChangeRequestDialogState extends State<_LimitChangeRequestDialog> {
  late String _partyUid = '${widget.parties.first['party_uid']}';
  final _limit = TextEditingController(text: '40000');
  final _reason = TextEditingController(text: 'Festival bulk bakery orders');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _limit.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request Credit Limit Change'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer *'),
            items: [
              for (final p in widget.parties)
                DropdownMenuItem(
                  value: '${p['party_uid']}',
                  child: Text('${p['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          TextField(
            controller: _limit,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Proposed Limit ₹ *'),
          ),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Reason *'),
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
                  await widget.service.requestCreditLimitChange(
                    partyUid: _partyUid,
                    proposedLimitPaise: ModuleFoundation.parsePaise(_limit.text),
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
        child: const Text('Submit'),
      ),
    ],
  );
}

class _SupplierClaimDialog extends StatefulWidget {
  const _SupplierClaimDialog({
    required this.suppliers,
    required this.payables,
    required this.service,
  });
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> payables;
  final CreditDuesService service;

  @override
  State<_SupplierClaimDialog> createState() => _SupplierClaimDialogState();
}

class _SupplierClaimDialogState extends State<_SupplierClaimDialog> {
  late String _partyUid = '${widget.suppliers.first['party_uid']}';
  final _amt = TextEditingController(text: '5000');
  final _ref = TextEditingController(text: 'UTR-SUP-501');
  final _note = TextEditingController(text: 'NEFT transfer submitted');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Log Supplier Payment Claim'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Supplier *'),
            items: [
              for (final s in widget.suppliers)
                DropdownMenuItem(
                  value: '${s['party_uid']}',
                  child: Text('${s['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Claim Amount ₹ *'),
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'UTR / Payment Ref *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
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
                  await widget.service.recordSupplierPaymentClaim(
                    partyUid: _partyUid,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    paymentRef: _ref.text,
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
        child: const Text('Log Claim'),
      ),
    ],
  );
}

class _SettleDirectDialog extends StatefulWidget {
  const _SettleDirectDialog({
    required this.obligation,
    required this.supplier,
    required this.service,
  });
  final Map<String, Object?> obligation;
  final bool supplier;
  final CreditDuesService service;

  @override
  State<_SettleDirectDialog> createState() => _SettleDirectDialogState();
}

class _SettleDirectDialogState extends State<_SettleDirectDialog> {
  late final _amt = TextEditingController(
    text:
        (ModuleFoundation.number(widget.obligation['outstanding_paise']) / 100.0)
            .toStringAsFixed(2),
  );
  String _method = 'UPI';
  final _ref = TextEditingController(text: 'STL-REF-01');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.supplier ? 'Settle Supplier Payable' : 'Settle Customer Due'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _method,
            decoration: const InputDecoration(labelText: 'Method'),
            items: const [
              DropdownMenuItem(value: 'CASH', child: Text('Cash')),
              DropdownMenuItem(value: 'UPI', child: Text('UPI')),
              DropdownMenuItem(value: 'CARD', child: Text('Card')),
              DropdownMenuItem(value: 'BANK', child: Text('Bank Transfer')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _method = v);
            },
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Receipt / UTR Ref *'),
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
                  await widget.service.settleDueDirect(
                    obligationUid: '${widget.obligation['record_uid']}',
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    method: _method,
                    referenceCode: _ref.text,
                    supplier: widget.supplier,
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
        child: const Text('Confirm'),
      ),
    ],
  );
}

class _AllocateConfirmedDialog extends StatefulWidget {
  const _AllocateConfirmedDialog({
    required this.obligation,
    required this.supplier,
    required this.service,
  });
  final Map<String, Object?> obligation;
  final bool supplier;
  final CreditDuesService service;

  @override
  State<_AllocateConfirmedDialog> createState() =>
      _AllocateConfirmedDialogState();
}

class _AllocateConfirmedDialogState extends State<_AllocateConfirmedDialog> {
  final _payUid = TextEditingController();
  late final _amt = TextEditingController(
    text:
        (ModuleFoundation.number(widget.obligation['outstanding_paise']) / 100.0)
            .toStringAsFixed(2),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _payUid.dispose();
    _amt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Allocate Confirmed Payment'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _payUid,
            decoration: const InputDecoration(
              labelText: 'Confirmed Payment UID *',
            ),
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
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
                  await widget.service.allocateConfirmedPayment(
                    obligationUid: '${widget.obligation['record_uid']}',
                    paymentUid: _payUid.text.trim(),
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    supplier: widget.supplier,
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
        child: const Text('Allocate'),
      ),
    ],
  );
}

class _AdvanceAllocDialog extends StatefulWidget {
  const _AdvanceAllocDialog({
    required this.receivables,
    required this.service,
  });
  final List<Map<String, Object?>> receivables;
  final CreditDuesService service;

  @override
  State<_AdvanceAllocDialog> createState() => _AdvanceAllocDialogState();
}

class _AdvanceAllocDialogState extends State<_AdvanceAllocDialog> {
  late String _obUid = '${widget.receivables.first['record_uid']}';
  final _ref = TextEditingController(text: 'ADV-WALLET-01');
  final _amt = TextEditingController(text: '100');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ref.dispose();
    _amt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Allocate Customer Advance'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _obUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Receivable *'),
            items: [
              for (final r in widget.receivables)
                DropdownMenuItem(
                  value: '${r['record_uid']}',
                  child: Text(
                    '${ModuleFoundation.displayReference(r['party_name'], fallback: 'Account')} · ${ModuleFoundation.documentLabel(r)} · ${ModuleFoundation.rupees(ModuleFoundation.number(r['outstanding_paise'] ?? r['principal_paise']))}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _obUid = v);
            },
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Advance Ref *'),
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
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
                  await widget.service.allocateCustomerAdvance(
                    obligationUid: _obUid,
                    advanceRef: _ref.text,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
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
        child: const Text('Apply'),
      ),
    ],
  );
}

class _ExtendDueDialog extends StatefulWidget {
  const _ExtendDueDialog({required this.obligations, required this.service});
  final List<Map<String, Object?>> obligations;
  final CreditDuesService service;

  @override
  State<_ExtendDueDialog> createState() => _ExtendDueDialogState();
}

class _ExtendDueDialogState extends State<_ExtendDueDialog> {
  late String _obUid = '${widget.obligations.first['record_uid']}';
  final _days = TextEditingController(text: '7');
  final _reason = TextEditingController(text: 'Customer requested 7d grace');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _days.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request Due Date Extension'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _obUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Obligation *'),
            items: [
              for (final o in widget.obligations)
                DropdownMenuItem(
                  value: '${o['record_uid']}',
                  child: Text(
                    '${ModuleFoundation.displayReference(o['party_name'], fallback: 'Account')} · ${ModuleFoundation.documentLabel(o)} · ${ModuleFoundation.rupees(ModuleFoundation.number(o['outstanding_paise'] ?? o['principal_paise']))}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _obUid = v);
            },
          ),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Extend Days (1-180) *'),
          ),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Reason *'),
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
                  await widget.service.requestDueDateExtension(
                    obligationUid: _obUid,
                    extendDays: int.tryParse(_days.text.trim()) ?? 0,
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
        child: const Text('Submit'),
      ),
    ],
  );
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog({
    required this.parties,
    required this.side,
    required this.service,
  });
  final List<Map<String, Object?>> parties;
  final String side;
  final CreditDuesService service;

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  late String _partyUid = '${widget.parties.first['party_uid']}';
  String _channel = 'WHATSAPP';
  final _msg = TextEditingController(
    text: 'Gentle reminder for upcoming due payment.',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.side == 'CUSTOMER'
          ? 'Send Customer Reminder'
          : 'Send Supplier Reminder',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Party *'),
            items: [
              for (final p in widget.parties)
                DropdownMenuItem(
                  value: '${p['party_uid']}',
                  child: Text('${p['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _channel,
            decoration: const InputDecoration(labelText: 'Channel'),
            items: const [
              DropdownMenuItem(value: 'WHATSAPP', child: Text('WhatsApp')),
              DropdownMenuItem(value: 'SMS', child: Text('SMS')),
              DropdownMenuItem(value: 'CALL', child: Text('Phone Call')),
              DropdownMenuItem(value: 'EMAIL', child: Text('Email')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _channel = v);
            },
          ),
          TextField(
            controller: _msg,
            decoration: const InputDecoration(labelText: 'Message / Note *'),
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
                  await widget.service.logDueReminder(
                    partyUid: _partyUid,
                    side: widget.side,
                    channel: _channel,
                    message: _msg.text,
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
        child: const Text('Send'),
      ),
    ],
  );
}

class _PromiseDialog extends StatefulWidget {
  const _PromiseDialog({required this.parties, required this.service});
  final List<Map<String, Object?>> parties;
  final CreditDuesService service;

  @override
  State<_PromiseDialog> createState() => _PromiseDialogState();
}

class _PromiseDialogState extends State<_PromiseDialog> {
  late String _partyUid = '${widget.parties.first['party_uid']}';
  final _amt = TextEditingController(text: '1500');
  final _days = TextEditingController(text: '3');
  final _note = TextEditingController(text: 'Promised UPI settlement by Friday');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _days.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record Payment Promise'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer *'),
            items: [
              for (final p in widget.parties)
                DropdownMenuItem(
                  value: '${p['party_uid']}',
                  child: Text('${p['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Promised Amount ₹ *'),
          ),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Expected In Days *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Promise Note *'),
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
                  await widget.service.recordPaymentPromise(
                    partyUid: _partyUid,
                    promisedPaise: ModuleFoundation.parsePaise(_amt.text),
                    promiseInDays: int.tryParse(_days.text.trim()) ?? 0,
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
        child: const Text('Record'),
      ),
    ],
  );
}

class _DisputeDialog extends StatefulWidget {
  const _DisputeDialog({required this.receivables, required this.service});
  final List<Map<String, Object?>> receivables;
  final CreditDuesService service;

  @override
  State<_DisputeDialog> createState() => _DisputeDialogState();
}

class _DisputeDialogState extends State<_DisputeDialog> {
  late String _obUid = '${widget.receivables.first['record_uid']}';
  bool _resolve = false;
  final _reason = TextEditingController(text: 'Rate discrepancy on cake bill');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Dispute Customer Due'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _obUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Receivable *'),
            items: [
              for (final r in widget.receivables)
                DropdownMenuItem(
                  value: '${r['record_uid']}',
                  child: Text(
                    '${ModuleFoundation.displayReference(r['party_name'], fallback: 'Account')} · ${ModuleFoundation.documentLabel(r)} · ${ModuleFoundation.rupees(ModuleFoundation.number(r['outstanding_paise'] ?? r['principal_paise']))}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _obUid = v);
            },
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mark Resolved'),
            value: _resolve,
            onChanged: (v) => setState(() => _resolve = v ?? false),
          ),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Reason / Resolution *'),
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
                  await widget.service.disputeCustomerDue(
                    obligationUid: _obUid,
                    reason: _reason.text,
                    resolve: _resolve,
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

class _AutoReminderDialog extends StatefulWidget {
  const _AutoReminderDialog({required this.current, required this.service});
  final Map<String, Object?>? current;
  final CreditDuesService service;

  @override
  State<_AutoReminderDialog> createState() => _AutoReminderDialogState();
}

class _AutoReminderDialogState extends State<_AutoReminderDialog> {
  bool _enabled = true;
  String _channel = 'WHATSAPP';
  final _days = TextEditingController(text: '3');
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.current != null) {
      try {
        final m =
            jsonDecode('${widget.current!['note'] ?? '{}'}')
                as Map<String, dynamic>;
        _enabled = m['enabled'] == true;
        _channel = '${m['channel'] ?? 'WHATSAPP'}';
        _days.text = '${ModuleFoundation.number(m['days_before_due'])}';
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Automatic Reminder Rules'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable Automatic Reminders'),
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _channel,
            decoration: const InputDecoration(labelText: 'Default Channel'),
            items: const [
              DropdownMenuItem(value: 'WHATSAPP', child: Text('WhatsApp')),
              DropdownMenuItem(value: 'SMS', child: Text('SMS')),
              DropdownMenuItem(value: 'EMAIL', child: Text('Email')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _channel = v);
            },
          ),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Days Before Due (0-30) *',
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
                  await widget.service.saveAutoReminderConfig(
                    enabled: _enabled,
                    daysBeforeDue: int.tryParse(_days.text.trim()) ?? 0,
                    channel: _channel,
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
        child: const Text('Save Rules'),
      ),
    ],
  );
}

class _ReturnCreditDialog extends StatefulWidget {
  const _ReturnCreditDialog({
    required this.receivables,
    required this.service,
  });
  final List<Map<String, Object?>> receivables;
  final CreditDuesService service;

  @override
  State<_ReturnCreditDialog> createState() => _ReturnCreditDialogState();
}

class _ReturnCreditDialogState extends State<_ReturnCreditDialog> {
  late String _obUid = '${widget.receivables.first['record_uid']}';
  final _ref = TextEditingController(text: 'RET-CRN-01');
  final _amt = TextEditingController(text: '50');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ref.dispose();
    _amt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Return Credit Adjustment'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _obUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Receivable *'),
            items: [
              for (final r in widget.receivables)
                DropdownMenuItem(
                  value: '${r['record_uid']}',
                  child: Text(
                    '${ModuleFoundation.displayReference(r['party_name'], fallback: 'Account')} · ${ModuleFoundation.documentLabel(r)} · ${ModuleFoundation.rupees(ModuleFoundation.number(r['outstanding_paise'] ?? r['principal_paise']))}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _obUid = v);
            },
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Return Credit Note *'),
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Credit Amount ₹ *'),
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
                  await widget.service.applyReturnCreditAdjustment(
                    obligationUid: _obUid,
                    returnRef: _ref.text,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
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
        child: const Text('Apply'),
      ),
    ],
  );
}

class _WriteOffDialog extends StatefulWidget {
  const _WriteOffDialog({required this.receivables, required this.service});
  final List<Map<String, Object?>> receivables;
  final CreditDuesService service;

  @override
  State<_WriteOffDialog> createState() => _WriteOffDialogState();
}

class _WriteOffDialogState extends State<_WriteOffDialog> {
  late String _obUid = '${widget.receivables.first['record_uid']}';
  final _amt = TextEditingController(text: '50');
  final _reason = TextEditingController(text: 'Uncollectible small balance');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Approve Bad-Debt Write-Off'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _obUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Receivable *'),
            items: [
              for (final r in widget.receivables)
                DropdownMenuItem(
                  value: '${r['record_uid']}',
                  child: Text(
                    '${ModuleFoundation.displayReference(r['party_name'], fallback: 'Account')} · ${ModuleFoundation.documentLabel(r)} · ${ModuleFoundation.rupees(ModuleFoundation.number(r['outstanding_paise'] ?? r['principal_paise']))}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _obUid = v);
            },
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Write-Off Amount ₹ *'),
          ),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Approval Reason *'),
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
                  await widget.service.approveWriteOff(
                    obligationUid: _obUid,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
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
        child: const Text('Approve Write-Off'),
      ),
    ],
  );
}

class _NoteActionDialog extends StatefulWidget {
  const _NoteActionDialog({
    required this.title,
    required this.confirmLabel,
    required this.fieldLabel,
    required this.initialText,
    required this.onSubmit,
  });
  final String title;
  final String confirmLabel;
  final String fieldLabel;
  final String initialText;
  final Future<void> Function(String note) onSubmit;

  @override
  State<_NoteActionDialog> createState() => _NoteActionDialogState();
}

class _NoteActionDialogState extends State<_NoteActionDialog> {
  late final _note = TextEditingController(text: widget.initialText);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _note,
          decoration: InputDecoration(labelText: widget.fieldLabel),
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
                  await widget.onSubmit(_note.text);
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
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}
