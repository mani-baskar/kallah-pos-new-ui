import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'branches_service.dart';

class BranchesPage extends StatefulWidget {
  const BranchesPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<BranchesPage> createState() => _BranchesPageState();
}

class _BranchesPageState extends State<BranchesPage> {
  late final BranchesService _service = BranchesService(
    widget.database,
    controller: widget.controller,
  );
  late Future<BranchesSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(id: 'profile', title: 'Profile', icon: Icons.store_outlined),
    UiItem(id: 'config', title: 'Config', icon: Icons.tune_outlined),
    UiItem(id: 'staff', title: 'Staff', icon: Icons.groups_outlined),
    UiItem(
      id: 'transfers',
      title: 'Transfers',
      icon: Icons.local_shipping_outlined,
    ),
    UiItem(
      id: 'readiness',
      title: 'Readiness',
      icon: Icons.verified_outlined,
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
      BranchesFunctionKeys.currentBranchIdentity,
      BranchesFunctionKeys.contactSummary,
    ]))
      _tabs[0],
    if (p.canAny([
      BranchesFunctionKeys.profileView,
      BranchesFunctionKeys.branchCodeReadonly,
    ]))
      _tabs[1],
    if (p.canAny([
      BranchesFunctionKeys.openingHours,
      BranchesFunctionKeys.receiptBranding,
      BranchesFunctionKeys.invoicePrefix,
      BranchesFunctionKeys.printerBinding,
      BranchesFunctionKeys.allowedPaymentMethods,
      BranchesFunctionKeys.serviceMode,
    ]))
      _tabs[2],
    if (p.canAny([
      BranchesFunctionKeys.currentRoster,
      BranchesFunctionKeys.temporaryTransferRequest,
    ]))
      _tabs[3],
    if (p.canAny([
      BranchesFunctionKeys.statusTimeline,
      BranchesFunctionKeys.inboundInbox,
      BranchesFunctionKeys.receiptDiscrepancy,
      BranchesFunctionKeys.confirmDispatch,
      BranchesFunctionKeys.confirmReceipt,
    ]))
      _tabs[4],
    if (p.can(BranchesFunctionKeys.operationalReadiness)) _tabs[5],
  ];

  // ============================================================================
  // Action Dialogs
  // ============================================================================

  Future<void> _openContactDialog(Map<String, dynamic> current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ContactDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Branch contact summary saved.');
    }
  }

  Future<void> _openHoursDialog(Map<String, dynamic>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _HoursDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Opening hours saved.');
    }
  }

  Future<void> _openBrandingDialog(Map<String, dynamic>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _BrandingDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Receipt branding saved.');
    }
  }

  Future<void> _openPrefixDialog(Map<String, dynamic>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PrefixDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Invoice prefix saved.');
    }
  }

  Future<void> _openPrinterDialog(Map<String, dynamic>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PrinterDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Printer binding saved.');
    }
  }

  Future<void> _openPaymentsDialog(Map<String, dynamic>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PaymentsDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Allowed payment methods saved.');
    }
  }

  Future<void> _openServiceModeDialog(Map<String, dynamic>? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ServiceModeDialog(current: current, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Service mode saved.');
    }
  }

  Future<void> _openStaffTransferDialog(List<Map<String, Object?>> staff) async {
    if (staff.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _StaffTransferDialog(staff: staff, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Temporary staff transfer requested.');
    }
  }

  Future<void> _openReviewStaffTransferDialog(
    Map<String, Object?> req,
    bool approve,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _NoteActionDialog(
        title: approve ? 'Approve Staff Transfer' : 'Reject Staff Transfer',
        confirmLabel: approve ? 'Approve' : 'Reject',
        initialNote: approve ? 'Approved for peer branch support' : 'Needed here',
        onSubmit: (note) => _service.reviewStaffTransfer(
          requestUid: '${req['record_uid']}',
          approve: approve,
          note: note,
        ),
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(approve ? 'Staff transfer approved.' : 'Staff transfer rejected.');
    }
  }

  Future<void> _openDispatchDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _DispatchDialog(service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Stock transfer dispatch confirmed.');
    }
  }

  Future<void> _openInboundDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _InboundDialog(service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Inbound consignment added to inbox.');
    }
  }

  Future<void> _openConfirmReceiptDialog(Map<String, Object?> transfer) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ConfirmReceiptDialog(transfer: transfer, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Transfer receipt confirmed.');
    }
  }

  Future<void> _openDiscrepancyDialog(Map<String, Object?> transfer) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _DiscrepancyDialog(transfer: transfer, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Receipt discrepancy flagged.');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<BranchesSnapshot>(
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
        return const Center(child: Text('No Branches submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('branches-submodules'),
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

  Widget _buildTab(BranchesSnapshot data, String id) {
    switch (id) {
      case 'overview':
        return _buildOverviewTab(data);
      case 'profile':
        return _buildProfileTab(data);
      case 'config':
        return _buildConfigTab(data);
      case 'staff':
        return _buildStaffTab(data);
      case 'transfers':
        return _buildTransfersTab(data);
      case 'readiness':
        return _buildReadinessTab(data);
      default:
        return const SizedBox.shrink();
    }
  }

  // ============================================================================
  // Tab 1: Overview (2 keys + cross-tab KPI rollups)
  // ============================================================================
  Widget _buildOverviewTab(BranchesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final b = data.currentBranch;
    final branchCode = '${b?['branch_code'] ?? p.branchUid}';
    final bizType = '${b?['business_type'] ?? 'retail'}'.toUpperCase();
    final contact = data.contactSummary;

    final kpis = <Widget>[
      if (p.can(BranchesFunctionKeys.profileView))
        _KpiTile(
          title: 'Branch Code',
          value: branchCode,
          subtitle: 'Hosting-managed',
          icon: Icons.store_outlined,
          tint: Colors.indigo,
          onTap: () => setState(() => _selectedId = 'profile'),
        ),
      if (p.can(BranchesFunctionKeys.currentRoster))
        _KpiTile(
          title: 'Staff Roster',
          value: '${data.staffCount}',
          subtitle: '${data.pendingStaffTransfersCount} pending transfers',
          icon: Icons.groups_outlined,
          tint: Colors.teal,
          onTap: () => setState(() => _selectedId = 'staff'),
        ),
      if (p.canAny([
        BranchesFunctionKeys.statusTimeline,
        BranchesFunctionKeys.inboundInbox,
      ]))
        _KpiTile(
          title: 'Stock Transfers',
          value: '${data.transfers.length}',
          subtitle: '${data.inboundTransfers.length} inbound · ${data.discrepancyCount} issues',
          icon: Icons.local_shipping_outlined,
          tint: Colors.deepOrange,
          onTap: () => setState(() => _selectedId = 'transfers'),
        ),
      if (p.can(BranchesFunctionKeys.operationalReadiness))
        _KpiTile(
          title: 'Readiness',
          value: '${data.readinessPercent}%',
          subtitle: '${data.configs.length}/6 settings configured',
          icon: Icons.verified_outlined,
          tint: data.readinessPercent >= 80 ? Colors.green : Colors.amber.shade800,
          onTap: () => setState(() => _selectedId = 'readiness'),
        ),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (p.can(BranchesFunctionKeys.currentBranchIdentity))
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
                      EntityImageAvatar(
                        entityKind: 'branch',
                        label: p.branchName,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.branchName,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '$branchCode · $bizType · ${p.planName}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const _StatusChip(label: 'ACTIVE', color: Colors.green),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (p.isSupervisor &&
                          p.can(BranchesFunctionKeys.contactSummary))
                        FilledButton.tonalIcon(
                          onPressed: () => _openContactDialog(contact),
                          icon: const Icon(Icons.contact_phone_outlined, size: 18),
                          label: const Text('Edit Contact'),
                        ),
                      if (p.can(BranchesFunctionKeys.openingHours))
                        OutlinedButton.icon(
                          onPressed: () => setState(() => _selectedId = 'config'),
                          icon: const Icon(Icons.tune_outlined, size: 18),
                          label: const Text('Configure'),
                        ),
                      if (p.can(BranchesFunctionKeys.confirmDispatch) &&
                          p.isSupervisor)
                        OutlinedButton.icon(
                          onPressed: _openDispatchDialog,
                          icon: const Icon(Icons.outbox_outlined, size: 18),
                          label: const Text('Dispatch Stock'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (p.can(BranchesFunctionKeys.contactSummary)) ...[
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Icon(Icons.contact_mail_outlined),
              title: Text(
                contact['phone'] != null
                    ? '${contact['phone']}${contact['manager'] != null && '${contact['manager']}'.isNotEmpty ? ' · ${contact['manager']}' : ''}'
                    : 'Branch Contact Summary',
              ),
              subtitle: Text(
                contact['address'] != null
                    ? '${contact['address']}${contact['email'] != null && '${contact['email']}'.isNotEmpty ? '\n${contact['email']}' : ''}'
                    : 'Tap Edit Contact to set branch phone, manager, email & address.',
              ),
              trailing: p.isSupervisor
                  ? IconButton(
                      tooltip: 'Edit Contact',
                      onPressed: () => _openContactDialog(contact),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                    )
                  : null,
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (kpis.isNotEmpty)
          UiOverviewGrid(
            children: kpis,
          ),
      ],
    );
  }

  // ============================================================================
  // Tab 2: Branch Profile (2 keys)
  // ============================================================================
  Widget _buildProfileTab(BranchesSnapshot data) {
    final p = data.policy;
    final b = data.currentBranch;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Current Branch Profile',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (b == null)
          const Card(child: ListTile(title: Text('Branch profile not loaded.')))
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      EntityImageAvatar(
                        entityKind: 'branch',
                        label: '${b['name'] ?? ''}',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${b['name']}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${b['business_type'] ?? ''}'.replaceAll('_', ' '),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      _StatusChip(
                        label: ModuleFoundation.number(b['is_active'] ?? 1) == 1
                            ? 'ACTIVE'
                            : 'INACTIVE',
                        color: Colors.green,
                      ),
                    ],
                  ),
                  if (p.can(BranchesFunctionKeys.branchCodeReadonly)) ...[
                    const Divider(height: 22),
                    Row(
                      children: [
                        const Icon(Icons.lock_outline, size: 18, color: Colors.indigo),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Branch Code: ${b['branch_code']}',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const _StatusChip(
                          label: 'READ-ONLY · HOSTING',
                          color: Colors.indigo,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your branch code is managed by your administrator.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (p.can(BranchesFunctionKeys.profileView)) ...[
                    const Divider(height: 22),
                    _DetailLine(label: 'Plan', value: p.planName),
                    _DetailLine(
                      label: 'Active Devices',
                      value: '${data.deviceCount}',
                    ),
                    _DetailLine(
                      label: 'Active Products',
                      value: '${data.activeCatalogCount}',
                    ),
                    _DetailLine(
                      label: 'Open Registers',
                      value: '${data.openRegisterCount}',
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 3: Branch Configuration (6 keys)
  // ============================================================================
  Widget _buildConfigTab(BranchesSnapshot data) {
    final p = data.policy;
    final hours = data.configs['opening_hours'];
    final brand = data.configs['receipt_branding'];
    final prefix = data.configs['invoice_prefix'];
    final printer = data.configs['printer_binding'];
    final pays = data.configs['allowed_payment_methods'];
    final mode = data.configs['service_mode'];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Branch Configuration',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (p.can(BranchesFunctionKeys.openingHours))
          _ConfigCard(
            icon: Icons.schedule_outlined,
            title: 'Opening Hours',
            value: hours != null
                ? '${hours['open']} – ${hours['close']} (Closed: ${hours['closed_days']})'
                : 'Not configured',
            configured: hours != null,
            canEdit: p.isSupervisor,
            onEdit: () => _openHoursDialog(hours),
          ),
        if (p.can(BranchesFunctionKeys.receiptBranding))
          _ConfigCard(
            icon: Icons.receipt_long_outlined,
            title: 'Receipt Branding',
            value: brand != null
                ? '${brand['header']}${brand['tagline'] != null && '${brand['tagline']}'.isNotEmpty ? ' · ${brand['tagline']}' : ''}'
                : 'Not configured',
            configured: brand != null,
            canEdit: p.isSupervisor,
            onEdit: () => _openBrandingDialog(brand),
          ),
        if (p.can(BranchesFunctionKeys.invoicePrefix))
          _ConfigCard(
            icon: Icons.tag_outlined,
            title: 'Invoice Prefix',
            value: prefix != null ? '${prefix['prefix']}' : 'Not configured',
            configured: prefix != null,
            canEdit: p.isSupervisor,
            onEdit: () => _openPrefixDialog(prefix),
          ),
        if (p.can(BranchesFunctionKeys.printerBinding))
          _ConfigCard(
            icon: Icons.print_outlined,
            title: 'Printer Binding',
            value: printer != null
                ? '${printer['printer_name']} · ${printer['connection']} (${printer['paper_mm']}mm)'
                : 'Not configured',
            configured: printer != null,
            canEdit: p.isSupervisor,
            onEdit: () => _openPrinterDialog(printer),
          ),
        if (p.can(BranchesFunctionKeys.allowedPaymentMethods))
          _ConfigCard(
            icon: Icons.payments_outlined,
            title: 'Allowed Payment Methods',
            value: pays != null && pays['methods'] is List
                ? (pays['methods'] as List).join(', ')
                : 'Not configured',
            configured: pays != null,
            canEdit: p.isSupervisor,
            onEdit: () => _openPaymentsDialog(pays),
          ),
        if (p.can(BranchesFunctionKeys.serviceMode))
          _ConfigCard(
            icon: Icons.storefront_outlined,
            title: 'Service Mode',
            value: mode != null ? '${mode['mode']}' : 'Not configured',
            configured: mode != null,
            canEdit: p.isSupervisor,
            onEdit: () => _openServiceModeDialog(mode),
          ),
      ],
    );
  }

  // ============================================================================
  // Tab 4: Staff Allocation (2 keys)
  // ============================================================================
  Widget _buildStaffTab(BranchesSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Branch Staff Allocation (${data.staff.length})',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (p.can(BranchesFunctionKeys.temporaryTransferRequest) &&
                data.staff.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _openStaffTransferDialog(data.staff),
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: const Text('Temp Transfer'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (p.can(BranchesFunctionKeys.currentRoster)) ...[
          Text(
            'Current Branch Roster (${data.staff.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.staff.isEmpty)
            const Card(
              child: ListTile(title: Text('No staff visible in branch roster.')),
            )
          else
            for (final s in data.staff)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: EntityImageAvatar(
                    entityKind: 'employee',
                    label: '${s['full_name'] ?? ''}',
                  ),
                  title: Text('${s['full_name']}'),
                  subtitle: Text('${s['role_code'] ?? 'Staff member'}'.replaceAll('_', ' ')),
                  trailing: _StatusChip(
                    label: '${s['role_code'] ?? 'employee'}'.toUpperCase(),
                    color: Colors.indigo,
                  ),
                ),
              ),
        ],
        if (p.can(BranchesFunctionKeys.temporaryTransferRequest)) ...[
          const SizedBox(height: 12),
          Text(
            'Temporary Transfer Requests (${data.staffTransferRequests.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.staffTransferRequests.isEmpty)
            const Card(
              child: ListTile(title: Text('No temporary transfer requests.')),
            )
          else
            for (final req in data.staffTransferRequests)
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
                              '${data.staffName('${req['source_uid']}')} → ${req['peer_branch_ref'] ?? ''}',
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
                      Text(
                        '${req['reason'] ?? ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (req['state'] == 'REQUESTED' && p.isSupervisor) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            FilledButton.tonal(
                              onPressed: () =>
                                  _openReviewStaffTransferDialog(req, true),
                              child: const Text('Approve'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () =>
                                  _openReviewStaffTransferDialog(req, false),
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
      ],
    );
  }

  // ============================================================================
  // Tab 5: Stock Transfers (5 keys)
  // ============================================================================
  Widget _buildTransfersTab(BranchesSnapshot data) {
    final p = data.policy;
    final inbound = data.inboundTransfers;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Inter-Branch Stock Transfers',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.isSupervisor && p.can(BranchesFunctionKeys.confirmDispatch))
              FilledButton.tonalIcon(
                onPressed: _openDispatchDialog,
                icon: const Icon(Icons.outbox_outlined, size: 18),
                label: const Text('Confirm Dispatch'),
              ),
            if (p.can(BranchesFunctionKeys.inboundInbox))
              OutlinedButton.icon(
                onPressed: _openInboundDialog,
                icon: const Icon(Icons.move_to_inbox_outlined, size: 18),
                label: const Text('Log Inbound'),
              ),
          ],
        ),
        if (p.can(BranchesFunctionKeys.inboundInbox)) ...[
          const SizedBox(height: 12),
          Text(
            'Inbound Inbox (${inbound.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (inbound.isEmpty)
            const Card(
              child: ListTile(title: Text('No inbound stock consignments.')),
            )
          else
            for (final t in inbound)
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
                              '${t['document_no'] ?? ''} · ${t['counterparty_ref'] ?? ''}',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          _StatusChip(
                            label: '${t['state']}',
                            color: t['state'] == 'RECEIVED'
                                ? Colors.green
                                : t['state'] == 'DISCREPANCY'
                                ? Colors.red
                                : Colors.blue,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${t['note'] ?? ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (t['state'] == 'INBOUND') ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (p.isSupervisor &&
                                p.can(BranchesFunctionKeys.confirmReceipt))
                              FilledButton.tonal(
                                onPressed: () => _openConfirmReceiptDialog(t),
                                child: const Text('Confirm Receipt'),
                              ),
                            if (p.can(BranchesFunctionKeys.receiptDiscrepancy))
                              OutlinedButton(
                                onPressed: () => _openDiscrepancyDialog(t),
                                child: const Text('Flag Discrepancy'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ],
        if (p.can(BranchesFunctionKeys.statusTimeline)) ...[
          const SizedBox(height: 12),
          Text(
            'Transfer Status Timeline (${data.transfers.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.transfers.isEmpty)
            const Card(
              child: ListTile(title: Text('No inter-branch transfers yet.')),
            )
          else
            for (final t in data.transfers)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    t['state'] == 'DISCREPANCY'
                        ? Icons.report_problem_outlined
                        : t['state'] == 'RECEIVED'
                        ? Icons.check_circle_outline
                        : Icons.local_shipping_outlined,
                    color: t['state'] == 'DISCREPANCY'
                        ? Colors.red
                        : t['state'] == 'RECEIVED'
                        ? Colors.green
                        : Colors.indigo,
                  ),
                  title: Text(
                    '${t['document_no'] ?? ''} · ${t['counterparty_ref'] ?? ''}',
                  ),
                  subtitle: Text(
                    '${t['note'] ?? ''}\n${ModuleFoundation.formatDate(ModuleFoundation.number(t['occurred_at_ms']))}',
                  ),
                  isThreeLine: true,
                  trailing: _StatusChip(
                    label: '${t['state']}',
                    color: t['state'] == 'RECEIVED'
                        ? Colors.green
                        : t['state'] == 'DISCREPANCY'
                        ? Colors.red
                        : Colors.orange,
                  ),
                ),
              ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 6: Operational Readiness (1 key)
  // ============================================================================
  Widget _buildReadinessTab(BranchesSnapshot data) {
    final pct = data.readinessPercent;
    final checks = data.readinessChecks;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          color: (pct >= 80 ? Colors.green : Colors.amber).withValues(alpha: 0.1),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      color: pct >= 80 ? Colors.green : Colors.amber.shade800,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Operational Readiness: $pct%',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: (pct / 100.0).clamp(0.0, 1.0),
                ),
                const SizedBox(height: 6),
                Text(
                  '${checks.where((c) => c.ready).length} of ${checks.length} operational checks passed · ${data.deviceCount} active devices · ${data.activeCatalogCount} catalog items',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (final c in checks)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              leading: Icon(
                c.ready ? Icons.check_circle : Icons.radio_button_unchecked,
                color: c.ready ? Colors.green : Colors.amber.shade800,
              ),
              title: Text(c.label),
              subtitle: Text(c.detail),
              trailing: _StatusChip(
                label: c.ready ? 'READY' : 'PENDING',
                color: c.ready ? Colors.green : Colors.orange,
              ),
            ),
          ),
      ],
    );
  }
}

class _ConfigCard extends StatelessWidget {
  const _ConfigCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.configured,
    required this.canEdit,
    required this.onEdit,
  });

  final IconData icon;
  final String title;
  final String value;
  final bool configured;
  final bool canEdit;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: Icon(icon, color: configured ? Colors.teal : Colors.grey),
      title: Text(title),
      subtitle: Text(value),
      trailing: canEdit
          ? OutlinedButton(
              onPressed: onEdit,
              child: Text(configured ? 'Edit' : 'Set'),
            )
          : _StatusChip(
              label: configured ? 'SET' : 'UNSET',
              color: configured ? Colors.teal : Colors.grey,
            ),
    ),
  );
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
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

// ============================================================================
// Dialogs (All StatefulWidget so TextEditingController disposes safely)
// ============================================================================

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({required this.current, required this.service});
  final Map<String, dynamic> current;
  final BranchesService service;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  late final _phone = TextEditingController(
    text: '${widget.current['phone'] ?? '9842212345'}',
  );
  late final _email = TextEditingController(
    text: '${widget.current['email'] ?? 'lingamnagar@ponmalar.in'}',
  );
  late final _manager = TextEditingController(
    text: '${widget.current['manager'] ?? 'Ponmalar Branch Lead'}',
  );
  late final _addr = TextEditingController(
    text: '${widget.current['address'] ?? '14 Lingam Nagar Main Rd, Trichy'}',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _email.dispose();
    _manager.dispose();
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Branch Contact Summary'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone *'),
          ),
          TextField(
            controller: _email,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          TextField(
            controller: _manager,
            decoration: const InputDecoration(labelText: 'Branch Manager'),
          ),
          TextField(
            controller: _addr,
            decoration: const InputDecoration(labelText: 'Address *'),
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
                  await widget.service.saveContactSummary(
                    phone: _phone.text,
                    email: _email.text,
                    managerName: _manager.text,
                    address: _addr.text,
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

class _HoursDialog extends StatefulWidget {
  const _HoursDialog({required this.current, required this.service});
  final Map<String, dynamic>? current;
  final BranchesService service;

  @override
  State<_HoursDialog> createState() => _HoursDialogState();
}

class _HoursDialogState extends State<_HoursDialog> {
  late final _open = TextEditingController(
    text: '${widget.current?['open'] ?? '07:00'}',
  );
  late final _close = TextEditingController(
    text: '${widget.current?['close'] ?? '22:00'}',
  );
  late final _closed = TextEditingController(
    text: '${widget.current?['closed_days'] ?? 'None'}',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _open.dispose();
    _close.dispose();
    _closed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Opening Hours'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _open,
            decoration: const InputDecoration(labelText: 'Open Time *'),
          ),
          TextField(
            controller: _close,
            decoration: const InputDecoration(labelText: 'Close Time *'),
          ),
          TextField(
            controller: _closed,
            decoration: const InputDecoration(labelText: 'Weekly Off'),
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
                  await widget.service.saveOpeningHours(
                    openTime: _open.text,
                    closeTime: _close.text,
                    closedDays: _closed.text,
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

class _BrandingDialog extends StatefulWidget {
  const _BrandingDialog({required this.current, required this.service});
  final Map<String, dynamic>? current;
  final BranchesService service;

  @override
  State<_BrandingDialog> createState() => _BrandingDialogState();
}

class _BrandingDialogState extends State<_BrandingDialog> {
  late final _header = TextEditingController(
    text: '${widget.current?['header'] ?? 'Ponmalar Bakery · Lingam Nagar'}',
  );
  late final _tagline = TextEditingController(
    text: '${widget.current?['tagline'] ?? 'Fresh Bakes Every Hour'}',
  );
  late final _footer = TextEditingController(
    text: '${widget.current?['footer'] ?? 'Thank you! Visit again.'}',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _header.dispose();
    _tagline.dispose();
    _footer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Receipt Branding'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _header,
            decoration: const InputDecoration(labelText: 'Receipt Header *'),
          ),
          TextField(
            controller: _tagline,
            decoration: const InputDecoration(labelText: 'Tagline'),
          ),
          TextField(
            controller: _footer,
            decoration: const InputDecoration(labelText: 'Footer Message'),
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
                  await widget.service.saveReceiptBranding(
                    headerTitle: _header.text,
                    tagline: _tagline.text,
                    footerNote: _footer.text,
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

class _PrefixDialog extends StatefulWidget {
  const _PrefixDialog({required this.current, required this.service});
  final Map<String, dynamic>? current;
  final BranchesService service;

  @override
  State<_PrefixDialog> createState() => _PrefixDialogState();
}

class _PrefixDialogState extends State<_PrefixDialog> {
  late final _prefix = TextEditingController(
    text: '${widget.current?['prefix'] ?? 'B34-INV-'}',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _prefix.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Invoice Prefix'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _prefix,
          decoration: const InputDecoration(labelText: 'Prefix (e.g. B34-INV-) *'),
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
                  await widget.service.saveInvoicePrefix(prefix: _prefix.text);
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

class _PrinterDialog extends StatefulWidget {
  const _PrinterDialog({required this.current, required this.service});
  final Map<String, dynamic>? current;
  final BranchesService service;

  @override
  State<_PrinterDialog> createState() => _PrinterDialogState();
}

class _PrinterDialogState extends State<_PrinterDialog> {
  late final _name = TextEditingController(
    text: '${widget.current?['printer_name'] ?? 'Epson TM-T82 Thermal'}',
  );
  late String _conn = '${widget.current?['connection'] ?? 'BLUETOOTH'}';
  late int _paper = (widget.current?['paper_mm'] as num?)?.toInt() ?? 80;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Printer Binding'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Printer Name *'),
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _conn,
            decoration: const InputDecoration(labelText: 'Connection'),
            items: const [
              DropdownMenuItem(value: 'BLUETOOTH', child: Text('Bluetooth')),
              DropdownMenuItem(value: 'USB', child: Text('USB')),
              DropdownMenuItem(value: 'LAN', child: Text('LAN / Ethernet')),
              DropdownMenuItem(value: 'WIFI', child: Text('Wi-Fi')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _conn = v);
            },
          ),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _paper,
            decoration: const InputDecoration(labelText: 'Paper Width'),
            items: const [
              DropdownMenuItem(value: 80, child: Text('80 mm')),
              DropdownMenuItem(value: 58, child: Text('58 mm')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _paper = v);
            },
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
                  await widget.service.savePrinterBinding(
                    printerName: _name.text,
                    connectionType: _conn,
                    paperWidthMm: _paper,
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

class _PaymentsDialog extends StatefulWidget {
  const _PaymentsDialog({required this.current, required this.service});
  final Map<String, dynamic>? current;
  final BranchesService service;

  @override
  State<_PaymentsDialog> createState() => _PaymentsDialogState();
}

class _PaymentsDialogState extends State<_PaymentsDialog> {
  static const _all = ['CASH', 'UPI', 'CARD', 'BANK', 'CREDIT'];
  late final Set<String> _selected = {
    if (widget.current?['methods'] is List)
      for (final m in widget.current!['methods'] as List) '$m'
    else ...['CASH', 'UPI', 'CARD'],
  };
  bool _saving = false;
  String? _error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Allowed Payment Methods'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in _all)
              FilterChip(
                label: Text(m),
                selected: _selected.contains(m),
                onSelected: (on) => setState(() {
                  if (on) {
                    _selected.add(m);
                  } else {
                    _selected.remove(m);
                  }
                }),
              ),
          ],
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
                  await widget.service.saveAllowedPaymentMethods(
                    methods: _selected.toList(),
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

class _ServiceModeDialog extends StatefulWidget {
  const _ServiceModeDialog({required this.current, required this.service});
  final Map<String, dynamic>? current;
  final BranchesService service;

  @override
  State<_ServiceModeDialog> createState() => _ServiceModeDialogState();
}

class _ServiceModeDialogState extends State<_ServiceModeDialog> {
  late String _mode = '${widget.current?['mode'] ?? 'HYBRID'}';
  bool _saving = false;
  String? _error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Branch Service Mode'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _mode,
          decoration: const InputDecoration(labelText: 'Service Mode'),
          items: const [
            DropdownMenuItem(value: 'COUNTER', child: Text('Counter / Takeaway')),
            DropdownMenuItem(value: 'DINE_IN', child: Text('Dine-In')),
            DropdownMenuItem(value: 'DELIVERY', child: Text('Delivery Only')),
            DropdownMenuItem(value: 'HYBRID', child: Text('Hybrid (All)')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _mode = v);
          },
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
                  await widget.service.saveServiceMode(mode: _mode);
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

class _StaffTransferDialog extends StatefulWidget {
  const _StaffTransferDialog({required this.staff, required this.service});
  final List<Map<String, Object?>> staff;
  final BranchesService service;

  @override
  State<_StaffTransferDialog> createState() => _StaffTransferDialogState();
}

class _StaffTransferDialogState extends State<_StaffTransferDialog> {
  late String _staffUid = '${widget.staff.first['user_uid']}';
  final _target = TextEditingController(text: 'B35');
  final _days = TextEditingController(text: '5');
  final _reason = TextEditingController(text: 'Festival peak counter support');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _target.dispose();
    _days.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Temporary Staff Transfer'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final s in widget.staff)
                DropdownMenuItem(
                  value: '${s['user_uid']}',
                  child: Text('${s['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _target,
            decoration: const InputDecoration(labelText: 'Target Branch Code *'),
          ),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Duration Days (1-90) *'),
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
                  await widget.service.requestStaffTransfer(
                    staffUid: _staffUid,
                    targetBranchCode: _target.text,
                    durationDays: int.tryParse(_days.text.trim()) ?? 0,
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

class _DispatchDialog extends StatefulWidget {
  const _DispatchDialog({required this.service});
  final BranchesService service;

  @override
  State<_DispatchDialog> createState() => _DispatchDialogState();
}

class _DispatchDialogState extends State<_DispatchDialog> {
  final _target = TextEditingController(text: 'B35');
  final _items = TextEditingController(text: 'Butter Bun & Cream Cakes');
  final _qty = TextEditingController(text: '24');
  final _note = TextEditingController(text: 'Dispatched via morning van');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _target.dispose();
    _items.dispose();
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Confirm Stock Dispatch'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _target,
            decoration: const InputDecoration(labelText: 'Destination Branch *'),
          ),
          TextField(
            controller: _items,
            decoration: const InputDecoration(labelText: 'Items Summary *'),
          ),
          TextField(
            controller: _qty,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Total Units *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Dispatch Note'),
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
                  await widget.service.confirmTransferDispatch(
                    targetBranchCode: _target.text,
                    itemSummary: _items.text,
                    qtyCount: int.tryParse(_qty.text.trim()) ?? 0,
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
        child: const Text('Dispatch'),
      ),
    ],
  );
}

class _InboundDialog extends StatefulWidget {
  const _InboundDialog({required this.service});
  final BranchesService service;

  @override
  State<_InboundDialog> createState() => _InboundDialogState();
}

class _InboundDialogState extends State<_InboundDialog> {
  final _source = TextEditingController(text: 'B31');
  final _items = TextEditingController(text: 'Maida 25kg Bags');
  final _qty = TextEditingController(text: '10');
  final _ref = TextEditingController(text: 'TRN-B31-09');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _source.dispose();
    _items.dispose();
    _qty.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Log Inbound Consignment'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _source,
            decoration: const InputDecoration(labelText: 'Source Branch *'),
          ),
          TextField(
            controller: _items,
            decoration: const InputDecoration(labelText: 'Items Summary *'),
          ),
          TextField(
            controller: _qty,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Expected Qty *'),
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Dispatch Ref'),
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
                  await widget.service.logInboundTransfer(
                    sourceBranchCode: _source.text,
                    itemSummary: _items.text,
                    expectedQty: int.tryParse(_qty.text.trim()) ?? 0,
                    dispatchRef: _ref.text,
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
        child: const Text('Add to Inbox'),
      ),
    ],
  );
}

class _ConfirmReceiptDialog extends StatefulWidget {
  const _ConfirmReceiptDialog({required this.transfer, required this.service});
  final Map<String, Object?> transfer;
  final BranchesService service;

  @override
  State<_ConfirmReceiptDialog> createState() => _ConfirmReceiptDialogState();
}

class _ConfirmReceiptDialogState extends State<_ConfirmReceiptDialog> {
  late final _qty = TextEditingController(
    text: '${ModuleFoundation.number(widget.transfer['charge_paise'] ?? 1)}',
  );
  final _note = TextEditingController(text: 'Count verified & stock received');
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
    title: const Text('Confirm Transfer Receipt'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _qty,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Received Qty *'),
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Receipt Note *'),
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
                  await widget.service.confirmTransferReceipt(
                    transferUid: '${widget.transfer['record_uid']}',
                    receivedQty: int.tryParse(_qty.text.trim()) ?? 0,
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
        child: const Text('Confirm'),
      ),
    ],
  );
}

class _DiscrepancyDialog extends StatefulWidget {
  const _DiscrepancyDialog({required this.transfer, required this.service});
  final Map<String, Object?> transfer;
  final BranchesService service;

  @override
  State<_DiscrepancyDialog> createState() => _DiscrepancyDialogState();
}

class _DiscrepancyDialogState extends State<_DiscrepancyDialog> {
  final _qty = TextEditingController(text: '8');
  final _reason = TextEditingController(text: '2 bags torn during transit');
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
    title: const Text('Flag Receipt Discrepancy'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _qty,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Actual Received Qty *'),
        ),
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Discrepancy Reason *'),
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
                  await widget.service.reportTransferDiscrepancy(
                    transferUid: '${widget.transfer['record_uid']}',
                    receivedQty: int.tryParse(_qty.text.trim()) ?? -1,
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
        child: const Text('Flag'),
      ),
    ],
  );
}

class _NoteActionDialog extends StatefulWidget {
  const _NoteActionDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialNote,
    required this.onSubmit,
  });
  final String title;
  final String confirmLabel;
  final String initialNote;
  final Future<void> Function(String note) onSubmit;

  @override
  State<_NoteActionDialog> createState() => _NoteActionDialogState();
}

class _NoteActionDialogState extends State<_NoteActionDialog> {
  late final _note = TextEditingController(text: widget.initialNote);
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
          decoration: const InputDecoration(labelText: 'Decision Note *'),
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
