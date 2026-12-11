import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/barcode/barcode_engine.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'assets_service.dart';

class AssetsPage extends StatefulWidget {
  const AssetsPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<AssetsPage> createState() => _AssetsPageState();
}

class _AssetsPageState extends State<AssetsPage> {
  late final AssetsService _service = AssetsService(
    widget.database,
    controller: widget.controller,
  );
  late Future<AssetsSnapshot> _snapshot = _service.load();
  AssetsSnapshot? _lastData;
  String _selectedId = 'overview';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'register',
      title: 'Register',
      icon: Icons.precision_manufacturing_outlined,
    ),
    UiItem(
      id: 'assignment',
      title: 'Assignments',
      icon: Icons.assignment_ind_outlined,
    ),
    UiItem(id: 'maintenance', title: 'Maintenance', icon: Icons.build_outlined),
    UiItem(
      id: 'warranty',
      title: 'Warranty/AMC',
      icon: Icons.verified_user_outlined,
    ),
    UiItem(id: 'lifecycle', title: 'Lifecycle', icon: Icons.autorenew_outlined),
    UiItem(
      id: 'reports_alerts',
      title: 'Alerts',
      icon: Icons.notifications_active_outlined,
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
      AssetsFunctionKeys.overviewOpen,
      AssetsFunctionKeys.assetCount,
      AssetsFunctionKeys.branchAssetHealth,
      AssetsFunctionKeys.maintenanceDueSummary,
      AssetsFunctionKeys.coverageDueSummary,
    ]))
      _tabs[0],
    if (p.canAny([
      AssetsFunctionKeys.registerList,
      AssetsFunctionKeys.registerCreate,
      AssetsFunctionKeys.purchaseReference,
      AssetsFunctionKeys.supplierReference,
      AssetsFunctionKeys.qrLabel,
    ]))
      _tabs[1],
    if (p.canAny([
      AssetsFunctionKeys.assignmentList,
      AssetsFunctionKeys.assignCustodian,
      AssetsFunctionKeys.returnAsset,
      AssetsFunctionKeys.interBranchTransferRequest,
      AssetsFunctionKeys.offboardingAssetClearance,
    ]))
      _tabs[2],
    if (p.canAny([
      AssetsFunctionKeys.maintenanceList,
      AssetsFunctionKeys.reportFault,
      AssetsFunctionKeys.maintenanceCreate,
      AssetsFunctionKeys.assignTechnician,
      AssetsFunctionKeys.preventivePlan,
      AssetsFunctionKeys.downtimeTracking,
      AssetsFunctionKeys.maintenanceChargeSource,
      AssetsFunctionKeys.expenseSourceHandoff,
      AssetsFunctionKeys.partsInventoryHandoff,
    ]))
      _tabs[3],
    if (p.canAny([
      AssetsFunctionKeys.warrantyList,
      AssetsFunctionKeys.coverageEligibility,
      AssetsFunctionKeys.createWarrantyClaim,
      AssetsFunctionKeys.warrantyCreate,
      AssetsFunctionKeys.amcRenewalDecision,
    ]))
      _tabs[4],
    if (p.canAny([
      AssetsFunctionKeys.lifecycleList,
      AssetsFunctionKeys.depreciationPolicy,
      AssetsFunctionKeys.totalOwnershipCost,
      AssetsFunctionKeys.replacementRequest,
      AssetsFunctionKeys.retirementRequest,
      AssetsFunctionKeys.assetSaleHandoff,
    ]))
      _tabs[5],
    if (p.canAny([
      AssetsFunctionKeys.reportsAlerts,
      AssetsFunctionKeys.outOfServiceAlert,
      AssetsFunctionKeys.acknowledgeAlert,
      AssetsFunctionKeys.localNotificationHandoff,
      AssetsFunctionKeys.reportsNavigation,
    ]))
      _tabs[6],
  ];

  // ============================================================================
  // Dialog Launchers
  // ============================================================================

  Future<void> _openAssetDialog(AssetsSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AssetDialog(
        policy: data.policy,
        suppliers: data.suppliers,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Asset registered.');
    }
  }

  Future<void> _assetLabel(Map<String, Object?> asset) async {
    Future<void> authorize() async {
      final policy = await _service.foundation.loadPolicy();
      if (!policy.can(AssetsFunctionKeys.qrLabel)) {
        throw StateError('Asset label access denied');
      }
    }

    try {
      await authorize();
      if (!mounted) return;
      await BarcodeEngine.previewLabel(
        context: context,
        value: '${asset['resource_uid']}',
        title: '${asset['resource_code']}',
        initialFormat: CodeFormat.qr,
        authorize: authorize,
      );
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openAssignDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty || data.staff.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AssignCustodianDialog(
        assets: data.assets,
        staff: data.staff,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Custodian assigned.');
    }
  }

  Future<void> _openReturnDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ReturnAssetDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Asset return recorded.');
    }
  }

  Future<void> _openTransferDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _TransferAssetDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Inter-branch transfer requested.');
    }
  }

  Future<void> _openOffboardClearDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty || data.staff.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OffboardClearDialog(
        assets: data.assets,
        staff: data.staff,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Offboarding asset clearance logged.');
    }
  }

  Future<void> _openFaultDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _FaultDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Fault reported.');
    }
  }

  Future<void> _openWorkOrderDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _MaintenanceDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Work order scheduled.');
    }
  }

  Future<void> _openPreventiveDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _PreventivePlanDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Preventive maintenance plan created.');
    }
  }

  Future<void> _openAssignTechDialog(
    Map<String, Object?> job,
    List<Map<String, Object?>> staff,
  ) async {
    if (staff.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AssignTechDialog(
        jobUid: '${job['record_uid']}',
        staff: staff,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Technician assigned.');
    }
  }

  Future<void> _openCompleteJobDialog(Map<String, Object?> job) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CompleteJobDialog(
        jobUid: '${job['record_uid']}',
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Maintenance job completed.');
    }
  }

  Future<void> _openChargeSourceDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ChargeSourceDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Maintenance charge source recorded.');
    }
  }

  Future<void> _openExpenseHandoffDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ExpenseHandoffDialog(
        assets: data.assets,
        jobs: data.jobs,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Expense handoff recorded.');
    }
  }

  Future<void> _openPartsHandoffDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _PartsHandoffDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Spare parts handoff logged.');
    }
  }

  Future<void> _openAgreementDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AgreementDialog(
        assets: data.assets,
        suppliers: data.suppliers,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Warranty / AMC contract saved.');
    }
  }

  Future<void> _openWarrantyClaimDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _WarrantyClaimDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Warranty claim logged.');
    }
  }

  Future<void> _renewDecision(Map<String, Object?> ag, bool renew) async {
    try {
      await _service.recordAmcRenewalDecision(
        agreementUid: '${ag['record_uid']}',
        renew: renew,
      );
      _refresh();
      _snack(renew ? 'AMC renewed (+1 year).' : 'AMC renewal declined.');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openDepreciationDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _DepreciationDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Depreciation policy saved.');
    }
  }

  Future<void> _openLifecycleReqDialog(
    AssetsSnapshot data,
    String kind,
  ) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LifecycleReqDialog(
        assets: data.assets,
        kind: kind,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('${kind == 'REPLACEMENT' ? 'Replacement' : 'Retirement'} requested.');
    }
  }

  Future<void> _openSaleHandoffDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _SaleHandoffDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Asset sale handoff recorded.');
    }
  }

  Future<void> _openOosAlertDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OosAlertDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Out-of-Service alert raised.');
    }
  }

  Future<void> _openNotifyHandoffDialog(AssetsSnapshot data) async {
    if (data.assets.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _NotifyHandoffDialog(assets: data.assets, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Local notification alert dispatched.');
    }
  }

  Future<void> _openNoteDialog({
    required String title,
    required String confirmLabel,
    required String initialText,
    required Future<void> Function(String note) onSubmit,
    required String successMsg,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _NoteActionDialog(
        title: title,
        confirmLabel: confirmLabel,
        initialText: initialText,
        onSubmit: onSubmit,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(successMsg);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AssetsSnapshot>(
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
      if (result.hasData) _lastData = result.requireData;
      final data = result.data ?? _lastData;
      if (data == null) return const Center(child: CircularProgressIndicator());
      final p = data.policy;
      if (p.deviceLocked || !p.moduleEnabled || p.accessError != null) {
        return ModuleBlockedView(policy: p, onRetry: _refresh);
      }
      final visible = _visibleTabs(p);
      if (visible.isEmpty) {
        return const Center(child: Text('No Assets submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('assets-submodules'),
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

  Widget _buildTab(AssetsSnapshot data, String id) {
    switch (id) {
      case 'overview':
        return _buildOverviewTab(data);
      case 'register':
        return _buildRegisterTab(data);
      case 'assignment':
        return _buildAssignmentTab(data);
      case 'maintenance':
        return _buildMaintenanceTab(data);
      case 'warranty':
        return _buildWarrantyTab(data);
      case 'lifecycle':
        return _buildLifecycleTab(data);
      case 'reports_alerts':
        return _buildReportsAlertsTab(data);
      default:
        return const SizedBox.shrink();
    }
  }

  // ============================================================================
  // Tab 1: Overview (5 keys)
  // ============================================================================
  Widget _buildOverviewTab(AssetsSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final kpis = <Widget>[
      if (p.can(AssetsFunctionKeys.assetCount))
        _KpiTile(
          title: 'Total Assets',
          value: '${data.assets.length}',
          subtitle: '${data.activeAssetsCount} active in branch',
          icon: Icons.precision_manufacturing_outlined,
          tint: Colors.indigo,
          onTap: () => setState(() => _selectedId = 'register'),
        ),
      if (p.can(AssetsFunctionKeys.branchAssetHealth))
        _KpiTile(
          title: 'Branch Health',
          value: '${data.healthPercent}%',
          subtitle: '${data.outOfServiceCount} out of service',
          icon: Icons.health_and_safety_outlined,
          tint: data.outOfServiceCount > 0 ? Colors.red : Colors.green,
          onTap: () => setState(() => _selectedId = 'reports_alerts'),
        ),
      if (p.can(AssetsFunctionKeys.maintenanceDueSummary))
        _KpiTile(
          title: 'Maintenance Due',
          value: '${data.openJobsCount}',
          subtitle: '${data.jobs.length} total work orders',
          icon: Icons.build_outlined,
          tint: Colors.deepOrange,
          onTap: () => setState(() => _selectedId = 'maintenance'),
        ),
      if (p.can(AssetsFunctionKeys.coverageDueSummary))
        _KpiTile(
          title: 'Coverage / AMC',
          value: '${data.warrantyAmcContracts.length}',
          subtitle: '${data.expiringCoverageCount} expiring ≤30d',
          icon: Icons.verified_user_outlined,
          tint: Colors.teal,
          onTap: () => setState(() => _selectedId = 'warranty'),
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
                      Icons.precision_manufacturing_outlined,
                      color: cs.primary,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Assets & Maintenance',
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
                    if (p.isSupervisor && p.can(AssetsFunctionKeys.registerCreate))
                      FilledButton.icon(
                        onPressed: () => _openAssetDialog(data),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add Asset'),
                      ),
                    if (p.can(AssetsFunctionKeys.reportFault) &&
                        data.assets.isNotEmpty)
                      FilledButton.tonalIcon(
                        onPressed: () => _openFaultDialog(data),
                        icon: const Icon(Icons.report_problem_outlined, size: 18),
                        label: const Text('Report Fault'),
                      ),
                    if (p.can(AssetsFunctionKeys.maintenanceCreate) &&
                        data.assets.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _openWorkOrderDialog(data),
                        icon: const Icon(Icons.build_outlined, size: 18),
                        label: const Text('Work Order'),
                      ),
                    if (p.isSupervisor &&
                        p.can(AssetsFunctionKeys.warrantyCreate) &&
                        data.assets.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _openAgreementDialog(data),
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: const Text('Add AMC'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (kpis.isNotEmpty)
          UiOverviewGrid(
            children: kpis,
          ),
      ],
    );
  }

  // ============================================================================
  // Tab 2: Asset Register (5 keys)
  // ============================================================================
  Widget _buildRegisterTab(AssetsSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Asset Register (${data.assets.length})',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (p.isSupervisor && p.can(AssetsFunctionKeys.registerCreate))
              FilledButton.icon(
                onPressed: () => _openAssetDialog(data),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Asset'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (data.assets.isEmpty)
          const Card(
            child: ListTile(title: Text('No assets registered yet.')),
          )
        else
          for (final a in data.assets)
            Builder(
              builder: (_) {
                final meta = AssetsSnapshot.parseDetails(a);
                final cost = ModuleFoundation.number(meta['purchase_cost_paise']);
                final pRef = '${meta['purchase_ref'] ?? ''}';
                final sUid = '${meta['supplier_uid'] ?? ''}';
                final st = '${a['status']}';
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            EntityImageAvatar(
                              entityKind: 'asset',
                              entityUid: '${a['resource_uid']}',
                              label: '${a['resource_name']}',
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${a['resource_name']} (${a['resource_code']})',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    '${a['resource_type']}${cost > 0 ? ' · ${ModuleFoundation.rupees(cost)}' : ''}${meta['notes'] != null && '${meta['notes']}'.isNotEmpty ? ' · ${meta['notes']}' : ''}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (p.can(AssetsFunctionKeys.qrLabel))
                              IconButton(
                                tooltip: 'Asset QR label',
                                icon: const Icon(Icons.qr_code_2),
                                onPressed: () => _assetLabel(a),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _StatusChip(
                              label: st,
                              color: st == 'ACTIVE'
                                  ? Colors.green
                                  : st == 'OUT_OF_SERVICE'
                                  ? Colors.red
                                  : Colors.grey,
                            ),
                            if (p.can(AssetsFunctionKeys.purchaseReference) &&
                                pRef.isNotEmpty)
                              _StatusChip(label: 'Bill: $pRef', color: Colors.indigo),
                            if (p.can(AssetsFunctionKeys.supplierReference) &&
                                sUid.isNotEmpty)
                              _StatusChip(
                                label: 'Sup: ${data.supplierName(sUid)}',
                                color: Colors.teal,
                              ),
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

  // ============================================================================
  // Tab 3: Asset Assignments (5 keys)
  // ============================================================================
  Widget _buildAssignmentTab(AssetsSnapshot data) {
    final p = data.policy;
    final clearEvents = data.events
        .where((e) => '${e['event_kind']}' == 'OFFBOARD_CLEAR')
        .toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Asset Assignments & Custody',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (data.assets.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.isSupervisor &&
                  p.can(AssetsFunctionKeys.assignCustodian) &&
                  data.staff.isNotEmpty)
                FilledButton.tonalIcon(
                  onPressed: () => _openAssignDialog(data),
                  icon: const Icon(Icons.person_add_outlined, size: 18),
                  label: const Text('Assign'),
                ),
              if (p.can(AssetsFunctionKeys.returnAsset))
                OutlinedButton.icon(
                  onPressed: () => _openReturnDialog(data),
                  icon: const Icon(Icons.assignment_return_outlined, size: 18),
                  label: const Text('Return'),
                ),
              if (p.can(AssetsFunctionKeys.interBranchTransferRequest))
                OutlinedButton.icon(
                  onPressed: () => _openTransferDialog(data),
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('Transfer'),
                ),
              if (p.isSupervisor &&
                  p.can(AssetsFunctionKeys.offboardingAssetClearance) &&
                  data.staff.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => _openOffboardClearDialog(data),
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Clearance'),
                ),
            ],
          ),
        const SizedBox(height: 12),
        Text(
          'Current Asset Custodians (${data.assets.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.assets.isEmpty)
          const Card(child: ListTile(title: Text('Register assets first.')))
        else
          for (final a in data.assets)
            Builder(
              builder: (_) {
                final cust = data.currentCustodianUid('${a['resource_uid']}');
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.assignment_ind_outlined),
                    title: Text(
                      '${a['resource_name']} (${a['resource_code']})',
                    ),
                    subtitle: Text(
                      cust != null
                          ? 'Custodian: ${data.staffName(cust)}'
                          : 'Unassigned · In branch pool',
                    ),
                    trailing: _StatusChip(
                      label: cust != null ? 'ASSIGNED' : 'IN POOL',
                      color: cust != null ? Colors.indigo : Colors.teal,
                    ),
                  ),
                );
              },
            ),
        if (p.can(AssetsFunctionKeys.interBranchTransferRequest) &&
            data.transferRequests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Inter-Branch Asset Transfers (${data.transferRequests.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final r in data.transferRequests)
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
                            '${data.assetName('${r['source_uid']}')} → ${r['peer_branch_ref'] ?? ''}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${r['state']}',
                          color: r['state'] == 'APPROVED'
                              ? Colors.green
                              : r['state'] == 'REJECTED'
                              ? Colors.red
                              : Colors.orange,
                        ),
                      ],
                    ),
                    Text(
                      '${r['reason'] ?? ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (r['state'] == 'REQUESTED' && p.isSupervisor) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _openNoteDialog(
                              title: 'Approve Asset Transfer',
                              confirmLabel: 'Approve',
                              initialText: 'Approved for branch transfer',
                              onSubmit: (n) =>
                                  _service.reviewInterBranchTransfer(
                                    requestUid: '${r['record_uid']}',
                                    approve: true,
                                    note: n,
                                  ),
                              successMsg: 'Asset transfer approved.',
                            ),
                            child: const Text('Approve'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openNoteDialog(
                              title: 'Reject Asset Transfer',
                              confirmLabel: 'Reject',
                              initialText: 'Needed in current branch',
                              onSubmit: (n) =>
                                  _service.reviewInterBranchTransfer(
                                    requestUid: '${r['record_uid']}',
                                    approve: false,
                                    note: n,
                                  ),
                              successMsg: 'Asset transfer rejected.',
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
        if (p.can(AssetsFunctionKeys.offboardingAssetClearance) &&
            clearEvents.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Offboarding Asset Clearances (${clearEvents.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final c in clearEvents)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.fact_check_outlined, color: Colors.green),
                title: Text(
                  '${data.assetName('${c['resource_uid']}')} · ${data.staffName('${c['custodian_uid'] ?? ''}')}',
                ),
                subtitle: Text('${c['note'] ?? ''}'),
                trailing: const _StatusChip(label: 'CLEARED', color: Colors.green),
              ),
            ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 4: Maintenance (9 keys)
  // ============================================================================
  Widget _buildMaintenanceTab(AssetsSnapshot data) {
    final p = data.policy;
    final costEvents = data.events
        .where(
          (e) => const {
            'CHARGE_SOURCE',
            'EXPENSE_HANDOFF',
            'PARTS_HANDOFF',
          }.contains('${e['event_kind']}'),
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Maintenance & Repairs (${data.jobs.length})',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (data.assets.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.can(AssetsFunctionKeys.reportFault))
                FilledButton.tonalIcon(
                  onPressed: () => _openFaultDialog(data),
                  icon: const Icon(Icons.report_problem_outlined, size: 18),
                  label: const Text('Report Fault'),
                ),
              if (p.can(AssetsFunctionKeys.maintenanceCreate))
                OutlinedButton.icon(
                  onPressed: () => _openWorkOrderDialog(data),
                  icon: const Icon(Icons.build_outlined, size: 18),
                  label: const Text('Work Order'),
                ),
              if (p.isSupervisor && p.can(AssetsFunctionKeys.preventivePlan))
                OutlinedButton.icon(
                  onPressed: () => _openPreventiveDialog(data),
                  icon: const Icon(Icons.event_repeat_outlined, size: 18),
                  label: const Text('Preventive'),
                ),
              if (p.isSupervisor &&
                  p.can(AssetsFunctionKeys.maintenanceChargeSource))
                OutlinedButton.icon(
                  onPressed: () => _openChargeSourceDialog(data),
                  icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                  label: const Text('Charge Source'),
                ),
              if (p.isSupervisor &&
                  p.can(AssetsFunctionKeys.expenseSourceHandoff))
                OutlinedButton.icon(
                  onPressed: () => _openExpenseHandoffDialog(data),
                  icon: const Icon(Icons.receipt_outlined, size: 18),
                  label: const Text('Expense Handoff'),
                ),
              if (p.can(AssetsFunctionKeys.partsInventoryHandoff))
                OutlinedButton.icon(
                  onPressed: () => _openPartsHandoffDialog(data),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Parts Issue'),
                ),
            ],
          ),
        const SizedBox(height: 12),
        if (data.jobs.isEmpty)
          const Card(
            child: ListTile(title: Text('No maintenance jobs or faults yet.')),
          )
        else
          for (final j in data.jobs)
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
                            '${j['job_kind']} · ${data.assetName('${j['resource_uid']}')}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${j['state']}',
                          color: j['state'] == 'COMPLETED'
                              ? Colors.green
                              : j['state'] == 'IN_PROGRESS'
                              ? Colors.blue
                              : Colors.orange,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${j['note'] ?? ''}'
                      '${j['technician_uid'] != null ? '\nTech: ${data.staffName('${j['technician_uid']}')}' : ''}'
                      '${j['downtime_ms'] != null ? ' · Downtime: ${ModuleFoundation.number(j['downtime_ms']) ~/ 60000}m' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (j['state'] != 'COMPLETED') ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (p.isSupervisor &&
                              p.can(AssetsFunctionKeys.assignTechnician) &&
                              data.staff.isNotEmpty)
                            OutlinedButton(
                              onPressed: () =>
                                  _openAssignTechDialog(j, data.staff),
                              child: const Text('Assign Tech'),
                            ),
                          if (p.can(AssetsFunctionKeys.downtimeTracking))
                            FilledButton.tonal(
                              onPressed: () => _openCompleteJobDialog(j),
                              child: const Text('Complete'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
        if (costEvents.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Charges, Expense & Parts Handoffs (${costEvents.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final c in costEvents)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.receipt_long_outlined, size: 18),
                title: Text(
                  '${c['event_kind']} · ${data.assetName('${c['resource_uid']}')}',
                ),
                subtitle: Text('${c['note'] ?? ''}'),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(c['amount_paise']),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 5: Warranty & AMC (5 keys)
  // ============================================================================
  Widget _buildWarrantyTab(AssetsSnapshot data) {
    final p = data.policy;
    final contracts = data.warrantyAmcContracts;
    final claims = data.events
        .where((e) => '${e['event_kind']}' == 'WARRANTY_CLAIM')
        .toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Warranty & AMC Contracts (${contracts.length})',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (data.assets.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.isSupervisor && p.can(AssetsFunctionKeys.warrantyCreate))
                FilledButton.tonalIcon(
                  onPressed: () => _openAgreementDialog(data),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Contract'),
                ),
              if (p.can(AssetsFunctionKeys.createWarrantyClaim))
                OutlinedButton.icon(
                  onPressed: () => _openWarrantyClaimDialog(data),
                  icon: const Icon(Icons.shield_outlined, size: 18),
                  label: const Text('Warranty Claim'),
                ),
            ],
          ),
        if (p.can(AssetsFunctionKeys.coverageEligibility) &&
            data.assets.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Coverage Eligibility',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final a in data.assets)
            Builder(
              builder: (_) {
                final cov = data.coverageStatus('${a['resource_uid']}');
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text(
                      '${a['resource_name']} (${a['resource_code']})',
                    ),
                    trailing: _StatusChip(
                      label: cov,
                      color: cov.startsWith('COVERED')
                          ? Colors.green
                          : cov.startsWith('EXPIRING')
                          ? Colors.orange
                          : Colors.grey,
                    ),
                  ),
                );
              },
            ),
        ],
        const SizedBox(height: 12),
        Text(
          'Contracts (${contracts.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (contracts.isEmpty)
          const Card(
            child: ListTile(title: Text('No warranty/AMC contracts yet.')),
          )
        else
          for (final ag in contracts)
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
                            '${ag['agreement_kind']} · ${data.assetName('${ag['resource_uid']}')}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${ag['state']}',
                          color: ag['state'] == 'RENEWED' ||
                                  ag['state'] == 'ACTIVE'
                              ? Colors.green
                              : Colors.red,
                        ),
                      ],
                    ),
                    Text(
                      'Ref: ${ag['contract_ref'] ?? ''} · Cost: ${ModuleFoundation.rupees(ModuleFoundation.number(ag['cost_paise']))} · Ends: ${ModuleFoundation.formatDate(ModuleFoundation.number(ag['end_ms']))}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (p.isSupervisor &&
                        p.can(AssetsFunctionKeys.amcRenewalDecision) &&
                        ag['state'] == 'ACTIVE') ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _renewDecision(ag, true),
                            child: const Text('Renew +1yr'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _renewDecision(ag, false),
                            child: const Text('Decline'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
        if (claims.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Warranty Claims (${claims.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final cl in claims)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.shield_outlined),
                title: Text(data.assetName('${cl['resource_uid']}')),
                subtitle: Text('${cl['note'] ?? ''}'),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(cl['amount_paise']),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 6: Asset Lifecycle (6 keys)
  // ============================================================================
  Widget _buildLifecycleTab(AssetsSnapshot data) {
    final p = data.policy;
    final deps = data.depreciationPolicies;
    final sales = data.events
        .where((e) => '${e['event_kind']}' == 'SALE_HANDOFF')
        .toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Asset Lifecycle & Ownership Cost',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (data.assets.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.isSupervisor &&
                  p.can(AssetsFunctionKeys.depreciationPolicy))
                FilledButton.tonalIcon(
                  onPressed: () => _openDepreciationDialog(data),
                  icon: const Icon(Icons.trending_down, size: 18),
                  label: const Text('Depreciation'),
                ),
              if (p.can(AssetsFunctionKeys.replacementRequest))
                OutlinedButton.icon(
                  onPressed: () => _openLifecycleReqDialog(data, 'REPLACEMENT'),
                  icon: const Icon(Icons.autorenew, size: 18),
                  label: const Text('Replacement'),
                ),
              if (p.can(AssetsFunctionKeys.retirementRequest))
                OutlinedButton.icon(
                  onPressed: () => _openLifecycleReqDialog(data, 'RETIREMENT'),
                  icon: const Icon(Icons.archive_outlined, size: 18),
                  label: const Text('Retirement'),
                ),
              if (p.isSupervisor && p.can(AssetsFunctionKeys.assetSaleHandoff))
                OutlinedButton.icon(
                  onPressed: () => _openSaleHandoffDialog(data),
                  icon: const Icon(Icons.sell_outlined, size: 18),
                  label: const Text('Sale Handoff'),
                ),
            ],
          ),
        if (p.can(AssetsFunctionKeys.totalOwnershipCost) &&
            data.assets.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Total Ownership Cost (TCO)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final a in data.assets)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.calculate_outlined),
                title: Text('${a['resource_name']} (${a['resource_code']})'),
                subtitle: Text('Status: ${a['status']}'),
                trailing: Text(
                  ModuleFoundation.rupees(
                    data.totalOwnershipCostPaise('${a['resource_uid']}'),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
        if (p.can(AssetsFunctionKeys.depreciationPolicy) &&
            deps.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Depreciation Policies (${deps.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final d in deps)
            Builder(
              builder: (_) {
                final cost = ModuleFoundation.number(d['cost_paise']);
                final res = ModuleFoundation.number(d['residual_paise']);
                final months = ModuleFoundation.number(d['useful_months']);
                final monthly = months > 0 ? ((cost - res) ~/ months) : 0;
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.trending_down),
                    title: Text(data.assetName('${d['resource_uid']}')),
                    subtitle: Text(
                      'Cost: ${ModuleFoundation.rupees(cost)} · Residual: ${ModuleFoundation.rupees(res)} · ${months}m',
                    ),
                    trailing: Text(
                      '${ModuleFoundation.rupees(monthly)}/mo',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                );
              },
            ),
        ],
        if (data.lifecycleRequests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Replacement & Retirement Requests (${data.lifecycleRequests.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final r in data.lifecycleRequests)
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
                            '${r['action_code']} · ${data.assetName('${r['source_uid']}')}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${r['state']}',
                          color: r['state'] == 'APPROVED'
                              ? Colors.green
                              : r['state'] == 'REJECTED'
                              ? Colors.red
                              : Colors.orange,
                        ),
                      ],
                    ),
                    Text(
                      '${r['reason'] ?? ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (r['state'] == 'REQUESTED' && p.isSupervisor) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _openNoteDialog(
                              title: 'Approve ${r['action_code']}',
                              confirmLabel: 'Approve',
                              initialText: 'Approved by owner',
                              onSubmit: (n) => _service.reviewLifecycleRequest(
                                requestUid: '${r['record_uid']}',
                                kind: '${r['action_code']}',
                                approve: true,
                                note: n,
                              ),
                              successMsg: 'Lifecycle request approved.',
                            ),
                            child: const Text('Approve'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openNoteDialog(
                              title: 'Reject ${r['action_code']}',
                              confirmLabel: 'Reject',
                              initialText: 'Deferred',
                              onSubmit: (n) => _service.reviewLifecycleRequest(
                                requestUid: '${r['record_uid']}',
                                kind: '${r['action_code']}',
                                approve: false,
                                note: n,
                              ),
                              successMsg: 'Lifecycle request rejected.',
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
        if (sales.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Asset Sale Handoffs (${sales.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final s in sales)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.sell_outlined, color: Colors.teal),
                title: Text(data.assetName('${s['resource_uid']}')),
                subtitle: Text('${s['note'] ?? ''}'),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(s['amount_paise']),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ],
    );
  }

  // ============================================================================
  // Tab 7: Reports & Alerts (5 keys)
  // ============================================================================
  Widget _buildReportsAlertsTab(AssetsSnapshot data) {
    final p = data.policy;
    final alerts = data.alerts;
    final ackSet = data.acknowledgedAlertUids;
    final notices = data.events
        .where((e) => '${e['event_kind']}' == 'NOTIFY_HANDOFF')
        .toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Asset Alerts & Reporting',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (data.assets.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.can(AssetsFunctionKeys.outOfServiceAlert))
                FilledButton.tonalIcon(
                  onPressed: () => _openOosAlertDialog(data),
                  icon: const Icon(Icons.warning_amber_outlined, size: 18),
                  label: const Text('Raise OOS Alert'),
                ),
              if (p.can(AssetsFunctionKeys.localNotificationHandoff))
                OutlinedButton.icon(
                  onPressed: () => _openNotifyHandoffDialog(data),
                  icon: const Icon(Icons.notifications_outlined, size: 18),
                  label: const Text('Send Alert Notice'),
                ),
            ],
          ),
        if (p.can(AssetsFunctionKeys.reportsNavigation)) ...[
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            color: Colors.indigo.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Asset Reports & Shortcuts',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: Text('Register (${data.assets.length})'),
                        onPressed: () => setState(() => _selectedId = 'register'),
                      ),
                      ActionChip(
                        label: Text('Jobs (${data.jobs.length})'),
                        onPressed: () =>
                            setState(() => _selectedId = 'maintenance'),
                      ),
                      ActionChip(
                        label: Text(
                          'Contracts (${data.warrantyAmcContracts.length})',
                        ),
                        onPressed: () => setState(() => _selectedId = 'warranty'),
                      ),
                      ActionChip(
                        label: const Text('TCO & Lifecycle'),
                        onPressed: () =>
                            setState(() => _selectedId = 'lifecycle'),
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
          'Out-of-Service & Asset Alerts (${alerts.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (alerts.isEmpty)
          const Card(child: ListTile(title: Text('No asset alerts raised.')))
        else
          for (final al in alerts)
            Builder(
              builder: (_) {
                final src = '${al['source_uid']}';
                final acked = ackSet.contains(src);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              acked
                                  ? Icons.check_circle_outline
                                  : Icons.warning_amber_outlined,
                              color: acked ? Colors.green : Colors.red,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                data.assetName('${al['resource_uid']}'),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            _StatusChip(
                              label: acked ? 'ACKNOWLEDGED' : 'OPEN',
                              color: acked ? Colors.green : Colors.red,
                            ),
                          ],
                        ),
                        Text(
                          '${al['note'] ?? ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (!acked &&
                            p.can(AssetsFunctionKeys.acknowledgeAlert)) ...[
                          const SizedBox(height: 6),
                          FilledButton.tonal(
                            onPressed: () => _openNoteDialog(
                              title: 'Acknowledge Alert',
                              confirmLabel: 'Acknowledge',
                              initialText: 'Technician dispatched',
                              onSubmit: (n) => _service.acknowledgeAlert(
                                assetUid: '${al['resource_uid']}',
                                alertSourceUid: src,
                                note: n,
                              ),
                              successMsg: 'Alert acknowledged.',
                            ),
                            child: const Text('Acknowledge'),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        if (notices.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Dispatched Local Notifications (${notices.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final n in notices)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.notifications_active_outlined),
                title: Text(data.assetName('${n['resource_uid']}')),
                subtitle: Text('${n['note'] ?? ''}'),
              ),
            ),
        ],
      ],
    );
  }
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

class _AssetDialog extends StatefulWidget {
  const _AssetDialog({
    required this.policy,
    required this.suppliers,
    required this.service,
  });
  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> suppliers;
  final AssetsService service;

  @override
  State<_AssetDialog> createState() => _AssetDialogState();
}

class _AssetDialogState extends State<_AssetDialog> {
  final _name = TextEditingController(text: 'Deck Bakery Oven 2-Tier');
  String _type = 'EQUIPMENT';
  final _details = TextEditingController(text: 'SN-OVN-902 · Baking Kitchen');
  final _cost = TextEditingController(text: '85000');
  final _purchaseRef = TextEditingController(text: 'PO-OVN-2026');
  String? _supplierUid;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.suppliers.isNotEmpty) {
      _supplierUid = '${widget.suppliers.first['party_uid']}';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _details.dispose();
    _cost.dispose();
    _purchaseRef.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Register Asset / Equipment'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SmartSuggestionField(
            controller: _name,
            kind: 'asset',
            labelText: 'Asset Name *',
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Resource Type'),
            items: const [
              DropdownMenuItem(value: 'EQUIPMENT', child: Text('Equipment')),
              DropdownMenuItem(value: 'ASSET', child: Text('Fixed Asset')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _type = v);
            },
          ),
          TextField(
            controller: _cost,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Purchase Cost ₹'),
          ),
          if (widget.policy.can(AssetsFunctionKeys.purchaseReference))
            TextField(
              controller: _purchaseRef,
              decoration: const InputDecoration(labelText: 'Purchase Bill Ref'),
            ),
          if (widget.policy.can(AssetsFunctionKeys.supplierReference) &&
              widget.suppliers.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _supplierUid,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Supplier'),
              items: [
                for (final s in widget.suppliers)
                  DropdownMenuItem(
                    value: '${s['party_uid']}',
                    child: Text('${s['party_name']}'),
                  ),
              ],
              onChanged: (v) => setState(() => _supplierUid = v),
            ),
          TextField(
            controller: _details,
            decoration: const InputDecoration(
              labelText: 'Serial / Model / Location',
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
                  await widget.service.saveAsset(
                    name: _name.text,
                    resourceType: _type,
                    details: _details.text,
                    purchaseCostPaise: ModuleFoundation.parsePaise(_cost.text),
                    purchaseRef:
                        widget.policy.can(AssetsFunctionKeys.purchaseReference)
                        ? _purchaseRef.text
                        : null,
                    supplierUid:
                        widget.policy.can(AssetsFunctionKeys.supplierReference)
                        ? _supplierUid
                        : null,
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

class _AssignCustodianDialog extends StatefulWidget {
  const _AssignCustodianDialog({
    required this.assets,
    required this.staff,
    required this.service,
  });
  final List<Map<String, Object?>> assets;
  final List<Map<String, Object?>> staff;
  final AssetsService service;

  @override
  State<_AssignCustodianDialog> createState() => _AssignCustodianDialogState();
}

class _AssignCustodianDialogState extends State<_AssignCustodianDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  late String _staffUid = '${widget.staff.first['user_uid']}';
  final _note = TextEditingController(text: 'Primary kitchen operator');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Assign Custodian'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _assetUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Asset *'),
            items: [
              for (final a in widget.assets)
                DropdownMenuItem(
                  value: '${a['resource_uid']}',
                  child: Text('${a['resource_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _assetUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff Custodian *'),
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
            controller: _note,
            decoration: const InputDecoration(labelText: 'Handover Note'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.assignCustodian(
                    assetUid: _assetUid,
                    custodianUid: _staffUid,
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

class _ReturnAssetDialog extends StatefulWidget {
  const _ReturnAssetDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_ReturnAssetDialog> createState() => _ReturnAssetDialogState();
}

class _ReturnAssetDialogState extends State<_ReturnAssetDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _note = TextEditingController(text: 'Returned in working condition');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Return Asset'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Condition Note *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.returnAsset(
                    assetUid: _assetUid,
                    conditionNote: _note.text,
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
        child: const Text('Return'),
      ),
    ],
  );
}

class _TransferAssetDialog extends StatefulWidget {
  const _TransferAssetDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_TransferAssetDialog> createState() => _TransferAssetDialogState();
}

class _TransferAssetDialogState extends State<_TransferAssetDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _target = TextEditingController(text: 'B35');
  final _reason = TextEditingController(text: 'New counter setup at B35');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _target.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Inter-Branch Asset Transfer'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _target,
          decoration: const InputDecoration(labelText: 'Target Branch Code *'),
        ),
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Reason *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.requestInterBranchTransfer(
                    assetUid: _assetUid,
                    targetBranchCode: _target.text,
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

class _OffboardClearDialog extends StatefulWidget {
  const _OffboardClearDialog({
    required this.assets,
    required this.staff,
    required this.service,
  });
  final List<Map<String, Object?>> assets;
  final List<Map<String, Object?>> staff;
  final AssetsService service;

  @override
  State<_OffboardClearDialog> createState() => _OffboardClearDialogState();
}

class _OffboardClearDialogState extends State<_OffboardClearDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  late String _staffUid = '${widget.staff.first['user_uid']}';
  final _note = TextEditingController(text: 'Exit handover verified intact');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Offboarding Asset Clearance'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        DropdownButtonFormField<String>(
          initialValue: _staffUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Departing Staff *'),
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
          controller: _note,
          decoration: const InputDecoration(labelText: 'Clearance Note *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.recordOffboardingClearance(
                    assetUid: _assetUid,
                    staffUid: _staffUid,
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
        child: const Text('Clear'),
      ),
    ],
  );
}

class _FaultDialog extends StatefulWidget {
  const _FaultDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_FaultDialog> createState() => _FaultDialogState();
}

class _FaultDialogState extends State<_FaultDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _summary = TextEditingController(text: 'Thermostat overheating alarm');
  bool _oos = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _summary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Report Asset Fault'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _summary,
          decoration: const InputDecoration(labelText: 'Fault Summary *'),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mark Out of Service'),
          value: _oos,
          onChanged: (v) => setState(() => _oos = v ?? true),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.reportFault(
                    assetUid: _assetUid,
                    faultSummary: _summary.text,
                    markOutOfService: _oos,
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
        child: const Text('Report'),
      ),
    ],
  );
}

class _MaintenanceDialog extends StatefulWidget {
  const _MaintenanceDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_MaintenanceDialog> createState() => _MaintenanceDialogState();
}

class _MaintenanceDialogState extends State<_MaintenanceDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _summary = TextEditingController(text: 'Coil calibration & cleaning');
  final _cost = TextEditingController(text: '1200');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _summary.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create Work Order'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _summary,
          decoration: const InputDecoration(labelText: 'Work Order Task *'),
        ),
        TextField(
          controller: _cost,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Estimated Cost ₹'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.scheduleMaintenance(
                    assetUid: _assetUid,
                    title: _summary.text,
                    costPaise: ModuleFoundation.parsePaise(_cost.text),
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
        child: const Text('Schedule'),
      ),
    ],
  );
}

class _PreventivePlanDialog extends StatefulWidget {
  const _PreventivePlanDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_PreventivePlanDialog> createState() => _PreventivePlanDialogState();
}

class _PreventivePlanDialogState extends State<_PreventivePlanDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _title = TextEditingController(text: 'Monthly burner inspection');
  final _days = TextEditingController(text: '30');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _days.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Preventive Maintenance Plan'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'Plan Title *'),
        ),
        TextField(
          controller: _days,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Interval Days *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.createPreventivePlan(
                    assetUid: _assetUid,
                    planTitle: _title.text,
                    intervalDays: int.tryParse(_days.text.trim()) ?? 0,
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
        child: const Text('Create Plan'),
      ),
    ],
  );
}

class _AssignTechDialog extends StatefulWidget {
  const _AssignTechDialog({
    required this.jobUid,
    required this.staff,
    required this.service,
  });
  final String jobUid;
  final List<Map<String, Object?>> staff;
  final AssetsService service;

  @override
  State<_AssignTechDialog> createState() => _AssignTechDialogState();
}

class _AssignTechDialogState extends State<_AssignTechDialog> {
  late String _techUid = '${widget.staff.first['user_uid']}';
  bool _saving = false;
  String? _error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Assign Technician'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _techUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Technician *'),
          items: [
            for (final s in widget.staff)
              DropdownMenuItem(
                value: '${s['user_uid']}',
                child: Text('${s['full_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _techUid = v);
          },
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.assignTechnician(
                    jobUid: widget.jobUid,
                    technicianUid: _techUid,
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

class _CompleteJobDialog extends StatefulWidget {
  const _CompleteJobDialog({required this.jobUid, required this.service});
  final String jobUid;
  final AssetsService service;

  @override
  State<_CompleteJobDialog> createState() => _CompleteJobDialogState();
}

class _CompleteJobDialogState extends State<_CompleteJobDialog> {
  final _mins = TextEditingController(text: '45');
  final _note = TextEditingController(text: 'Thermostat sensor replaced');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _mins.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Complete & Log Downtime'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _mins,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Downtime Minutes *'),
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Completion Note *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.completeJobWithDowntime(
                    jobUid: widget.jobUid,
                    downtimeMinutes: int.tryParse(_mins.text.trim()) ?? -1,
                    completionNote: _note.text,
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
        child: const Text('Complete'),
      ),
    ],
  );
}

class _ChargeSourceDialog extends StatefulWidget {
  const _ChargeSourceDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_ChargeSourceDialog> createState() => _ChargeSourceDialogState();
}

class _ChargeSourceDialogState extends State<_ChargeSourceDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  String _src = 'BRANCH_EXPENSE';
  final _amt = TextEditingController(text: '1500');
  final _note = TextEditingController(text: 'Service call labor charge');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Maintenance Charge Source'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _assetUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Asset *'),
            items: [
              for (final a in widget.assets)
                DropdownMenuItem(
                  value: '${a['resource_uid']}',
                  child: Text('${a['resource_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _assetUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _src,
            decoration: const InputDecoration(labelText: 'Charge Source'),
            items: const [
              DropdownMenuItem(value: 'BRANCH_EXPENSE', child: Text('Branch Expense')),
              DropdownMenuItem(value: 'AMC', child: Text('AMC Covered')),
              DropdownMenuItem(value: 'WARRANTY', child: Text('Warranty')),
              DropdownMenuItem(value: 'VENDOR', child: Text('Vendor Charge')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _src = v);
            },
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note *'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.recordMaintenanceChargeSource(
                    assetUid: _assetUid,
                    chargeSource: _src,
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
        child: const Text('Record'),
      ),
    ],
  );
}

class _ExpenseHandoffDialog extends StatefulWidget {
  const _ExpenseHandoffDialog({
    required this.assets,
    required this.jobs,
    required this.service,
  });
  final List<Map<String, Object?>> assets;
  final List<Map<String, Object?>> jobs;
  final AssetsService service;

  @override
  State<_ExpenseHandoffDialog> createState() => _ExpenseHandoffDialogState();
}

class _ExpenseHandoffDialogState extends State<_ExpenseHandoffDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _amt = TextEditingController(text: '1200');
  final _ref = TextEditingController(text: 'EXP-MAINT-01');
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
    title: const Text('Expense Source Handoff'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _amt,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Amount ₹ *'),
        ),
        TextField(
          controller: _ref,
          decoration: const InputDecoration(labelText: 'Expense Ref *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.handoffMaintenanceExpense(
                    assetUid: _assetUid,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    expenseRef: _ref.text,
                    jobUid: widget.jobs.isNotEmpty
                        ? '${widget.jobs.first['record_uid']}'
                        : null,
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
        child: const Text('Handoff'),
      ),
    ],
  );
}

class _PartsHandoffDialog extends StatefulWidget {
  const _PartsHandoffDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_PartsHandoffDialog> createState() => _PartsHandoffDialogState();
}

class _PartsHandoffDialogState extends State<_PartsHandoffDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _part = TextEditingController(text: 'Heating Element Coil x1');
  final _cost = TextEditingController(text: '850');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _part.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Spare Parts Inventory Handoff'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _part,
          decoration: const InputDecoration(labelText: 'Spare Part & Qty *'),
        ),
        TextField(
          controller: _cost,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Parts Cost ₹'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.handoffPartsFromInventory(
                    assetUid: _assetUid,
                    partSummary: _part.text,
                    costPaise: ModuleFoundation.parsePaise(_cost.text),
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
        child: const Text('Issue Parts'),
      ),
    ],
  );
}

class _AgreementDialog extends StatefulWidget {
  const _AgreementDialog({
    required this.assets,
    required this.suppliers,
    required this.service,
  });
  final List<Map<String, Object?>> assets;
  final List<Map<String, Object?>> suppliers;
  final AssetsService service;

  @override
  State<_AgreementDialog> createState() => _AgreementDialogState();
}

class _AgreementDialogState extends State<_AgreementDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  String _kind = 'AMC';
  final _months = TextEditingController(text: '12');
  final _cost = TextEditingController(text: '6000');
  final _ref = TextEditingController(text: 'AMC-OVN-2026');
  String? _supplierUid;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.suppliers.isNotEmpty) {
      _supplierUid = '${widget.suppliers.first['party_uid']}';
    }
  }

  @override
  void dispose() {
    _months.dispose();
    _cost.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Warranty / AMC Contract'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _assetUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Asset *'),
            items: [
              for (final a in widget.assets)
                DropdownMenuItem(
                  value: '${a['resource_uid']}',
                  child: Text('${a['resource_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _assetUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Type'),
            items: const [
              DropdownMenuItem(value: 'AMC', child: Text('AMC Contract')),
              DropdownMenuItem(value: 'WARRANTY', child: Text('OEM Warranty')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          ),
          TextField(
            controller: _months,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Duration Months *'),
          ),
          TextField(
            controller: _cost,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Contract Cost ₹'),
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Contract Ref *'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.saveAgreement(
                    assetUid: _assetUid,
                    agreementKind: _kind,
                    durationMonths: int.tryParse(_months.text.trim()) ?? 0,
                    costPaise: ModuleFoundation.parsePaise(_cost.text),
                    contractRef: _ref.text,
                    supplierUid: _supplierUid,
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

class _WarrantyClaimDialog extends StatefulWidget {
  const _WarrantyClaimDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_WarrantyClaimDialog> createState() => _WarrantyClaimDialogState();
}

class _WarrantyClaimDialogState extends State<_WarrantyClaimDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _ref = TextEditingController(text: 'CLM-OEM-01');
  final _amt = TextEditingController(text: '2500');
  final _note = TextEditingController(text: 'Temperature controller replacement');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ref.dispose();
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create Warranty Claim'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _ref,
          decoration: const InputDecoration(labelText: 'Claim Ref *'),
        ),
        TextField(
          controller: _amt,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Claim Amount ₹'),
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Issue Details *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.createWarrantyClaim(
                    assetUid: _assetUid,
                    claimRef: _ref.text,
                    claimAmountPaise: ModuleFoundation.parsePaise(_amt.text),
                    issueNote: _note.text,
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

class _DepreciationDialog extends StatefulWidget {
  const _DepreciationDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_DepreciationDialog> createState() => _DepreciationDialogState();
}

class _DepreciationDialogState extends State<_DepreciationDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _cost = TextEditingController(text: '85000');
  final _res = TextEditingController(text: '13000');
  final _months = TextEditingController(text: '60');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _cost.dispose();
    _res.dispose();
    _months.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Depreciation Policy (SLM)'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _cost,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Asset Cost ₹ *'),
        ),
        TextField(
          controller: _res,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Residual Value ₹ *'),
        ),
        TextField(
          controller: _months,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Useful Life Months *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.saveDepreciationPolicy(
                    assetUid: _assetUid,
                    costPaise: ModuleFoundation.parsePaise(_cost.text),
                    residualPaise: ModuleFoundation.parsePaise(_res.text),
                    usefulMonths: int.tryParse(_months.text.trim()) ?? 0,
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

class _LifecycleReqDialog extends StatefulWidget {
  const _LifecycleReqDialog({
    required this.assets,
    required this.kind,
    required this.service,
  });
  final List<Map<String, Object?>> assets;
  final String kind;
  final AssetsService service;

  @override
  State<_LifecycleReqDialog> createState() => _LifecycleReqDialogState();
}

class _LifecycleReqDialogState extends State<_LifecycleReqDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _reason = TextEditingController(text: 'Capacity upgrade required');
  final _est = TextEditingController(text: '95000');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    _est.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.kind == 'REPLACEMENT'
          ? 'Replacement Request'
          : 'Retirement Request',
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Reason *'),
        ),
        TextField(
          controller: _est,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Estimated Value ₹'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.requestLifecycleAction(
                    assetUid: _assetUid,
                    kind: widget.kind,
                    reason: _reason.text,
                    estimatedPaise: ModuleFoundation.parsePaise(_est.text),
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

class _SaleHandoffDialog extends StatefulWidget {
  const _SaleHandoffDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_SaleHandoffDialog> createState() => _SaleHandoffDialogState();
}

class _SaleHandoffDialogState extends State<_SaleHandoffDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _buyer = TextEditingController(text: 'Kovai Kitchen Equipment Resale');
  final _amt = TextEditingController(text: '35000');
  final _ref = TextEditingController(text: 'SALE-INV-AST-01');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _buyer.dispose();
    _amt.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Asset Sale Handoff'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _buyer,
          decoration: const InputDecoration(labelText: 'Buyer Name *'),
        ),
        TextField(
          controller: _amt,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Sale Proceeds ₹ *'),
        ),
        TextField(
          controller: _ref,
          decoration: const InputDecoration(labelText: 'Sale Reference *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.recordAssetSaleHandoff(
                    assetUid: _assetUid,
                    buyerName: _buyer.text,
                    saleAmountPaise: ModuleFoundation.parsePaise(_amt.text),
                    refNote: _ref.text,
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
        child: const Text('Record Sale'),
      ),
    ],
  );
}

class _OosAlertDialog extends StatefulWidget {
  const _OosAlertDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_OosAlertDialog> createState() => _OosAlertDialogState();
}

class _OosAlertDialogState extends State<_OosAlertDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _msg = TextEditingController(text: 'Safety interlock tripped — halted');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Raise Out-of-Service Alert'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _msg,
          decoration: const InputDecoration(labelText: 'Alert Message *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.raiseOutOfServiceAlert(
                    assetUid: _assetUid,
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
        child: const Text('Raise Alert'),
      ),
    ],
  );
}

class _NotifyHandoffDialog extends StatefulWidget {
  const _NotifyHandoffDialog({required this.assets, required this.service});
  final List<Map<String, Object?>> assets;
  final AssetsService service;

  @override
  State<_NotifyHandoffDialog> createState() => _NotifyHandoffDialogState();
}

class _NotifyHandoffDialogState extends State<_NotifyHandoffDialog> {
  late String _assetUid = '${widget.assets.first['resource_uid']}';
  final _title = TextEditingController(text: 'AMC inspection due tomorrow');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Local Notification Handoff'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _assetUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asset *'),
          items: [
            for (final a in widget.assets)
              DropdownMenuItem(
                value: '${a['resource_uid']}',
                child: Text('${a['resource_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _assetUid = v);
          },
        ),
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'Notification Title *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  await widget.service.handoffLocalNotification(
                    assetUid: _assetUid,
                    title: _title.text,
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
        child: const Text('Send Notice'),
      ),
    ],
  );
}

class _NoteActionDialog extends StatefulWidget {
  const _NoteActionDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialText,
    required this.onSubmit,
  });
  final String title;
  final String confirmLabel;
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
          decoration: const InputDecoration(labelText: 'Note *'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
