import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'suppliers_service.dart';

class SuppliersPage extends StatefulWidget {
  const SuppliersPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends State<SuppliersPage> {
  late final SuppliersService _service = SuppliersService(
    widget.database,
    controller: widget.controller,
  );
  late Future<SuppliersSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  String _search = '';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'directory',
      title: 'Directory',
      icon: Icons.local_shipping_outlined,
    ),
    UiItem(id: 'catalog', title: 'Catalog', icon: Icons.list_alt_outlined),
    UiItem(
      id: 'quotes',
      title: 'Quotes',
      icon: Icons.compare_arrows_outlined,
    ),
    UiItem(
      id: 'coordination',
      title: 'Coordination',
      icon: Icons.assignment_turned_in_outlined,
    ),
    UiItem(
      id: 'credit',
      title: 'Payables',
      icon: Icons.account_balance_wallet_outlined,
    ),
    UiItem(
      id: 'performance',
      title: 'Connect',
      icon: Icons.handshake_outlined,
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

  List<UiItem<void>> _visibleTabs(SuppliersSnapshot data) => [
    if (data.policy.can(SuppliersFunctionKeys.overviewOpen)) _tabs[0],
    if (data.policy.canAny([
      SuppliersFunctionKeys.searchSupplier,
      SuppliersFunctionKeys.createSupplier,
      SuppliersFunctionKeys.relationshipTerms,
      SuppliersFunctionKeys.branchEligibility,
    ]))
      _tabs[1],
    if (data.policy.canAny([
      SuppliersFunctionKeys.linkProduct,
      SuppliersFunctionKeys.inboundCatalogReview,
    ]))
      _tabs[2],
    if (data.policy.canAny([
      SuppliersFunctionKeys.prepareRfq,
      SuppliersFunctionKeys.priceComparison,
      SuppliersFunctionKeys.estimatedLandedCost,
      SuppliersFunctionKeys.selectOffer,
    ]))
      _tabs[3],
    if (data.policy.canAny([
      SuppliersFunctionKeys.requestConfirmation,
      SuppliersFunctionKeys.recordAcknowledgement,
      SuppliersFunctionKeys.deliveryCommitment,
      SuppliersFunctionKeys.dispatchReference,
    ]))
      _tabs[4],
    if (data.creditAvailable) _tabs[5],
    if (data.policy.canAny([
      SuppliersFunctionKeys.qualityScore,
      SuppliersFunctionKeys.connectionRequest,
      SuppliersFunctionKeys.shipmentProposal,
    ]))
      _tabs[6],
  ];

  Color _stateColor(ColorScheme cs, String state) => switch (state) {
    'APPROVED' ||
    'SELECTED' ||
    'DISPATCHED' ||
    'CONNECTED' ||
    'ACCEPTED' ||
    'ON_TIME' ||
    'ACTIVE' =>
      const Color(0xFF15803D),
    'PENDING' || 'REQUESTED' || 'ACKNOWLEDGED' || 'COMMITTED' || 'PROPOSED' || 'OPEN' =>
      const Color(0xFFB45309),
    'REJECTED' || 'DELAYED' => cs.error,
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

  // ── Dialog Launchers & Actions ────────────────────────────────────────────

  Future<void> _openSupplierDialog([Map<String, Object?>? existing]) async {
    try {
      await _service.foundation.authorize(SuppliersFunctionKeys.createSupplier);
      final uid =
          existing?['party_uid'] as String? ??
          await _service.foundation.newUid(await widget.database.open(), 'sup');
      if (!mounted) return;
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) => _SupplierDialog(
          existing: existing,
          service: _service,
          partyUid: uid,
        ),
      );
      if (saved == true && mounted) {
        _snack(existing == null ? 'Supplier added.' : 'Supplier updated.');
        _refresh();
      }
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openTermsDialog(
    String supUid,
    String supName,
    Map<String, Object?>? current,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RelationshipTermsDialog(
        service: _service,
        supplierUid: supUid,
        supplierName: supName,
        current: current,
      ),
    );
    if (saved == true && mounted) {
      _snack('Relationship terms saved.');
      _refresh();
    }
  }

  Future<void> _openOfferDialog(SuppliersSnapshot data) async {
    if (data.suppliers.isEmpty || data.items.isEmpty) {
      _snack('Add an active supplier and branch-assigned product first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OfferDialog(
        suppliers: data.suppliers,
        items: data.items,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _snack('Supplier catalog offer added.');
      _refresh();
    }
  }

  Future<void> _openInboundProposalDialog(SuppliersSnapshot data) async {
    if (data.suppliers.isEmpty || data.items.isEmpty) {
      _snack('Add a supplier and branch product first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _InboundCatalogDialog(
        suppliers: data.suppliers,
        items: data.items,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _snack('Inbound catalog proposal queued for review.');
      _refresh();
    }
  }

  Future<void> _reviewInboundProposal(
    Map<String, Object?> prop, {
    required bool approve,
  }) async {
    final decision = await showModuleDecision(
      context,
      title: approve
          ? 'Approve ${prop['document_no'] ?? 'Proposal'}'
          : 'Reject ${prop['document_no'] ?? 'Proposal'}',
      confirmLabel: approve ? 'Approve & Publish' : 'Reject',
      fieldLabel: 'Review note *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.reviewInboundCatalogProposal(
        proposalUid: '${prop['record_uid']}',
        approve: approve,
        reason: decision.reason,
      );
      _snack(
        approve
            ? 'Inbound catalog approved & added to active offers.'
            : 'Proposal rejected.',
      );
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openRfqDialog(SuppliersSnapshot data) async {
    if (data.items.isEmpty) {
      _snack('Assign a product to this branch first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PrepareRfqDialog(service: _service, items: data.items),
    );
    if (saved == true && mounted) {
      _snack('RFQ prepared.');
      _refresh();
    }
  }

  Future<void> _selectOffer(Map<String, Object?> offer) async {
    final decision = await showModuleDecision(
      context,
      title: 'Select Offer · ${offer['supplier_name']}',
      confirmLabel: 'Select Winning Offer',
      fieldLabel: 'Selection reason *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.selectCatalogOffer(
        offerUid: '${offer['record_uid']}',
        reason: decision.reason,
      );
      _snack('Offer selected for Purchase PO handoff.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openCoordRequestDialog(SuppliersSnapshot data) async {
    if (data.suppliers.isEmpty) {
      _snack('Add a supplier first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RequestConfirmationDialog(
        service: _service,
        suppliers: data.suppliers,
      ),
    );
    if (saved == true && mounted) {
      _snack('Order confirmation requested.');
      _refresh();
    }
  }

  Future<void> _recordAck(Map<String, Object?> coord) async {
    final decision = await showModuleDecision(
      context,
      title: 'Acknowledge ${coord['document_no'] ?? ''}',
      confirmLabel: 'Save Ack',
      fieldLabel: 'Supplier acknowledgement ref *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.recordSupplierAcknowledgement(
        coordUid: '${coord['record_uid']}',
        supplierAckRef: decision.reason,
      );
      _snack('Supplier acknowledgement recorded.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _recordCommitment(Map<String, Object?> coord) async {
    final decision = await showModuleDecision(
      context,
      title: 'Delivery Commitment · ${coord['document_no'] ?? ''}',
      confirmLabel: 'Save Commitment',
      fieldLabel: 'Promised delivery schedule note *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.recordDeliveryCommitment(
        coordUid: '${coord['record_uid']}',
        promisedDeliveryMs: DateTime.now()
            .add(const Duration(days: 2))
            .millisecondsSinceEpoch,
        note: decision.reason,
      );
      _snack('Delivery commitment date recorded.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _recordDispatch(Map<String, Object?> coord) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _DispatchRefDialog(service: _service, coord: coord),
    );
    if (saved == true && mounted) {
      _snack('Dispatch tracking reference recorded.');
      _refresh();
    }
  }

  Future<void> _openQualityScoreDialog(SuppliersSnapshot data) async {
    if (data.suppliers.isEmpty) {
      _snack('Add a supplier first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _QualityScoreDialog(
        service: _service,
        suppliers: data.suppliers,
      ),
    );
    if (saved == true && mounted) {
      _snack('Supplier quality score logged.');
      _refresh();
    }
  }

  Future<void> _openConnectionDialog(SuppliersSnapshot data) async {
    if (data.suppliers.isEmpty) {
      _snack('Add a supplier first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ConnectionRequestDialog(
        service: _service,
        suppliers: data.suppliers,
      ),
    );
    if (saved == true && mounted) {
      _snack('Supplier B2B connection established.');
      _refresh();
    }
  }

  Future<void> _openShipmentProposalDialog(SuppliersSnapshot data) async {
    if (data.suppliers.isEmpty) {
      _snack('Add a supplier first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ShipmentProposalDialog(
        service: _service,
        suppliers: data.suppliers,
      ),
    );
    if (saved == true && mounted) {
      _snack('Shipment proposal logged.');
      _refresh();
    }
  }

  Future<void> _acceptShipment(Map<String, Object?> prop) async {
    final decision = await showModuleDecision(
      context,
      title: 'Accept Shipment ${prop['document_no'] ?? ''}',
      confirmLabel: 'Accept Shipment',
      fieldLabel: 'Dock / receiving note *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.acceptShipmentProposal(
        proposalUid: '${prop['record_uid']}',
        note: decision.reason,
      );
      _snack('Shipment proposal accepted.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  void _showSupplierSheet(SuppliersSnapshot data, Map<String, Object?> s) {
    final p = data.policy;
    final uid = '${s['party_uid']}';
    final name = '${s['party_name']}';
    final terms = data.termsByParty[uid];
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
                  EntityImageAvatar(
                    entityKind: 'supplier',
                    entityUid: uid,
                    label: name,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${s['phone'] ?? 'No phone'}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (p.can(SuppliersFunctionKeys.branchEligibility))
                    _badge(
                      ctx,
                      ModuleFoundation.number(s['is_active']) == 1
                          ? 'ELIGIBLE'
                          : 'INACTIVE',
                      const Color(0xFF15803D),
                    ),
                ],
              ),
              const Divider(height: 20),
              _detailRow('GSTIN', '${s['tax_number'] ?? '-'}'),
              _detailRow('Address', '${s['address_json'] ?? '-'}'),
              if (p.can(SuppliersFunctionKeys.relationshipTerms)) ...[
                _detailRow(
                  'Payment Terms',
                  '${terms?['payment_terms'] ?? 'Not configured'}',
                ),
                _detailRow(
                  'Credit Limit',
                  terms?['credit_limit_paise'] != null
                      ? ModuleFoundation.rupees(
                          ModuleFoundation.number(terms!['credit_limit_paise']),
                        )
                      : '-',
                ),
                _detailRow(
                  'Return Policy',
                  '${terms?['return_policy'] ?? '-'}',
                ),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (p.can(SuppliersFunctionKeys.relationshipTerms))
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openTermsDialog(uid, name, terms);
                      },
                      icon: const Icon(Icons.gavel_outlined, size: 18),
                      label: const Text('Terms'),
                    ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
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
          width: 124,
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
  Widget build(BuildContext context) => FutureBuilder<SuppliersSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load Suppliers: ${result.error}'),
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
      final visible = _visibleTabs(data);
      if (visible.isEmpty) {
        return const Center(child: Text('No Suppliers submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('suppliers-submodules'),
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

  Widget _buildTab(SuppliersSnapshot data, String id) => switch (id) {
    'overview' => _buildOverviewTab(data),
    'directory' => _buildDirectoryTab(data),
    'catalog' => _buildCatalogTab(data),
    'quotes' => _buildQuotesTab(data),
    'coordination' => _buildCoordinationTab(data),
    'credit' => _buildCreditTab(data),
    'performance' => _buildPerformanceTab(data),
    _ => const SizedBox.shrink(),
  };

  // ── 1. OVERVIEW TAB ───────────────────────────────────────────────────────

  Widget _buildOverviewTab(SuppliersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;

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
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Suppliers & Sourcing',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  '${p.branchName} · Catalog offers, RFQs, PO coordination & quality scores',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (p.can(SuppliersFunctionKeys.createSupplier))
                      FilledButton.icon(
                        onPressed: () => _openSupplierDialog(),
                        icon: const Icon(Icons.add_business_outlined, size: 18),
                        label: const Text('Add Supplier'),
                      ),
                    if (p.can(SuppliersFunctionKeys.linkProduct) &&
                        p.can(SuppliersFunctionKeys.supplierPrice) &&
                        p.can(SuppliersFunctionKeys.minimumOrderQuantity) &&
                        p.can(SuppliersFunctionKeys.branchEligibility))
                      FilledButton.tonalIcon(
                        onPressed: () => _openOfferDialog(data),
                        icon: const Icon(Icons.local_offer_outlined, size: 18),
                        label: const Text('Add Offer'),
                      ),
                    if (p.can(SuppliersFunctionKeys.prepareRfq))
                      OutlinedButton.icon(
                        onPressed: () => _openRfqDialog(data),
                        icon: const Icon(
                          Icons.request_quote_outlined,
                          size: 18,
                        ),
                        label: const Text('Prepare RFQ'),
                      ),
                    if (p.can(SuppliersFunctionKeys.requestConfirmation))
                      OutlinedButton.icon(
                        onPressed: () => _openCoordRequestDialog(data),
                        icon: const Icon(
                          Icons.local_shipping_outlined,
                          size: 18,
                        ),
                        label: const Text('Coordinate PO'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          UiOverviewGrid(
            children: [
              if (p.can(SuppliersFunctionKeys.supplierCount))
                _kpiTile(
                  context,
                  title: 'Total Suppliers',
                  value: '${data.supplierCount}',
                  subtitle: '${data.catalogLines.length} active offers',
                  icon: Icons.local_shipping_outlined,
                  tint: cs.primary,
                  onTap: () => setState(() => _selectedId = 'directory'),
                ),
              if (p.can(SuppliersFunctionKeys.supplierStatusSummary))
                _kpiTile(
                  context,
                  title: 'Active Eligible',
                  value: '${data.activeSuppliersCount}',
                  subtitle: 'Branch sourcing ready',
                  icon: Icons.verified_outlined,
                  tint: const Color(0xFF15803D),
                  onTap: () => setState(() => _selectedId = 'directory'),
                ),
              if (p.can(SuppliersFunctionKeys.deliveryAttention))
                _kpiTile(
                  context,
                  title: 'Delivery Attention',
                  value: '${data.deliveryAttentionCount}',
                  subtitle: 'Open POs & proposals',
                  icon: Icons.pending_actions_rounded,
                  tint: data.deliveryAttentionCount > 0
                      ? const Color(0xFFB45309)
                      : const Color(0xFF15803D),
                  onTap: () => setState(() => _selectedId = 'coordination'),
                ),
              if (p.can(SuppliersFunctionKeys.performanceSnapshot))
                _kpiTile(
                  context,
                  title: 'Quality Score',
                  value: data.avgQualityScore == 0
                      ? '-'
                      : '${data.avgQualityScore.toStringAsFixed(1)} ★',
                  subtitle: '${data.qualityScores.length} ratings logged',
                  icon: Icons.star_outline,
                  tint: const Color(0xFF0369A1),
                  onTap: () => setState(() => _selectedId = 'performance'),
                ),
              if (data.creditAvailable)
                _kpiTile(
                  context,
                  title: 'Payables',
                  value: ModuleFoundation.rupees(data.totalPayablePaise),
                  subtitle: '${data.payables.length} open bills',
                  icon: Icons.account_balance_wallet_outlined,
                  tint: data.totalPayablePaise > 0
                      ? cs.error
                      : const Color(0xFF15803D),
                  onTap: () => setState(() => _selectedId = 'credit'),
                ),
            ],
          ),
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
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800, color: tint),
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

  // ── 2. DIRECTORY TAB ──────────────────────────────────────────────────────

  Widget _buildDirectoryTab(SuppliersSnapshot data) {
    final p = data.policy;
    final list = data.suppliers.where((s) {
      final q = _search.trim().toLowerCase();
      return q.isEmpty ||
          '${s['party_name']} ${s['phone'] ?? ''} ${s['tax_number'] ?? ''}'
              .toLowerCase()
              .contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  enabled: p.can(SuppliersFunctionKeys.searchSupplier),
                  onChanged: (v) => setState(() => _search = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search suppliers / phone / GST',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (p.can(SuppliersFunctionKeys.createSupplier))
                FilledButton.icon(
                  onPressed: () => _openSupplierDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Supplier'),
                ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('No suppliers yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final s = list[i];
                    final uid = '${s['party_uid']}';
                    final terms = data.termsByParty[uid];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        onTap: () => _showSupplierSheet(data, s),
                        leading: EntityImageAvatar(
                          entityKind: 'supplier',
                          entityUid: uid,
                          label: '${s['party_name'] ?? ''}',
                        ),
                        title: Text(
                          '${s['party_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${s['phone'] ?? 'No phone'}'
                          '${s['tax_number'] != null ? ' · GST ${s['tax_number']}' : ''}'
                          '${terms != null ? '\nTerms: ${terms['payment_terms']}' : ''}',
                        ),
                        isThreeLine: terms != null,
                        trailing:
                            p.can(SuppliersFunctionKeys.createSupplier) &&
                                s['branch_id'] == p.branchId
                            ? IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _openSupplierDialog(s),
                              )
                            : const Icon(Icons.chevron_right_rounded),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ── 3. CATALOG TAB ────────────────────────────────────────────────────────

  Widget _buildCatalogTab(SuppliersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final canCreateOffer =
        p.can(SuppliersFunctionKeys.linkProduct) &&
        p.can(SuppliersFunctionKeys.supplierPrice) &&
        p.can(SuppliersFunctionKeys.minimumOrderQuantity) &&
        p.can(SuppliersFunctionKeys.branchEligibility);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (canCreateOffer)
              FilledButton.icon(
                onPressed: () => _openOfferDialog(data),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Offer'),
              ),
            if (p.can(SuppliersFunctionKeys.inboundCatalogReview))
              OutlinedButton.icon(
                onPressed: () => _openInboundProposalDialog(data),
                icon: const Icon(Icons.inbox_outlined, size: 18),
                label: const Text('Inbound Proposal'),
              ),
          ],
        ),
        if (p.can(SuppliersFunctionKeys.inboundCatalogReview) &&
            data.inboundProposals.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Inbound Catalog Review (${data.inboundProposals.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final prop in data.inboundProposals)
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
                            '${prop['document_no']} · ${data.itemName('${prop['source_uid']}')}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        _badge(
                          context,
                          '${prop['state']}',
                          _stateColor(cs, '${prop['state']}'),
                        ),
                      ],
                    ),
                    Text(
                      '${data.supplierName('${prop['party_uid']}')} · Proposed ${ModuleFoundation.rupees(ModuleFoundation.number(prop['charge_paise']))}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (prop['state'] == 'PENDING' && p.isSupervisor) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () =>
                                _reviewInboundProposal(prop, approve: false),
                            child: const Text('Reject'),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.tonal(
                            onPressed: () =>
                                _reviewInboundProposal(prop, approve: true),
                            child: const Text('Approve'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 14),
        Text(
          'Active Supplier Catalog (${data.catalogLines.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.catalogLines.isEmpty)
          _emptyCard('No supplier catalog offers linked yet.')
        else
          for (final line in data.catalogLines)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.local_offer_outlined, size: 20),
                ),
                title: Text(
                  '${ModuleFoundation.displayReference(line['item_name'], fallback: 'Item')} · ${line['supplier_name'] ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'MOQ ${ModuleFoundation.quantity(ModuleFoundation.number(line['min_milli']))} · Lead ${line['lead_days']}d',
                ),
                trailing: Text(
                  line['unit_price_paise'] == null
                      ? 'Restricted'
                      : ModuleFoundation.rupees(
                          ModuleFoundation.number(line['unit_price_paise']),
                        ),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
      ],
    );
  }

  // ── 4. QUOTES & LANDED COST COMPARISON TAB ────────────────────────────────

  Widget _buildQuotesTab(SuppliersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final bestByItem = <String, int>{};
    for (final o in data.catalogLines) {
      if (o['unit_price_paise'] == null) continue;
      final itemUid = '${o['item_uid']}';
      final landed = SuppliersSnapshot.landedCostPaise(o);
      if (!bestByItem.containsKey(itemUid) || landed < bestByItem[itemUid]!) {
        bestByItem[itemUid] = landed;
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Quotations & Price Compare',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(SuppliersFunctionKeys.prepareRfq))
              FilledButton.icon(
                onPressed: () => _openRfqDialog(data),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Prepare RFQ'),
              ),
          ],
        ),
        if (data.rfqs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Open RFQs (${data.rfqs.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final r in data.rfqs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.request_quote_outlined),
                title: Text(
                  '${r['document_no']} · ${data.itemName('${r['source_uid']}')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Qty ${ModuleFoundation.quantity(ModuleFoundation.number(r['charge_paise']))} · ${r['note'] ?? ''}',
                ),
                trailing: _badge(context, '${r['state']}', const Color(0xFFB45309)),
              ),
            ),
        ],
        const SizedBox(height: 12),
        Text(
          'Offer Comparison (Est. Landed Cost)',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.catalogLines.isEmpty)
          _emptyCard('Add supplier offers in Catalog to compare landed costs.')
        else
          for (final o in data.catalogLines)
            Builder(
              builder: (context) {
                final landed = SuppliersSnapshot.landedCostPaise(o);
                final isBest =
                    o['unit_price_paise'] != null &&
                    bestByItem['${o['item_uid']}'] == landed;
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
                                '${o['item_name']} · ${o['supplier_name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (isBest)
                              _badge(context, 'BEST RATE', const Color(0xFF15803D)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        if (o['unit_price_paise'] != null &&
                            p.can(SuppliersFunctionKeys.estimatedLandedCost))
                          Text(
                            'Base ${ModuleFoundation.rupees(ModuleFoundation.number(o['unit_price_paise']))} '
                            '+ Freight ${ModuleFoundation.rupees(ModuleFoundation.number(o['freight_paise']))} '
                            '+ Tax ${ModuleFoundation.rupees(ModuleFoundation.number(o['tax_paise']))} '
                            '= Landed ${ModuleFoundation.rupees(landed)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (p.can(SuppliersFunctionKeys.selectOffer)) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonal(
                              onPressed: () => _selectOffer(o),
                              child: const Text('Select Offer'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        if (data.selectedOffers.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Selected Offers (${data.selectedOffers.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final s in data.selectedOffers)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text(
                  '${s['document_no']} · ${data.supplierName('${s['party_uid']}')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${data.itemName('${s['counterparty_ref']}')} · ${s['note'] ?? ''}',
                ),
                trailing: _badge(
                  context,
                  ModuleFoundation.rupees(ModuleFoundation.number(s['charge_paise'])),
                  cs.primary,
                ),
              ),
            ),
        ],
      ],
    );
  }

  // ── 5. PURCHASE COORDINATION TAB ──────────────────────────────────────────

  Widget _buildCoordinationTab(SuppliersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'PO Delivery Coordination',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (p.can(SuppliersFunctionKeys.requestConfirmation))
              FilledButton.icon(
                onPressed: () => _openCoordRequestDialog(data),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Request PO'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (data.coordinations.isEmpty)
          _emptyCard('No PO confirmations or dispatch tracking logged yet.')
        else
          for (final c in data.coordinations)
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
                              child: Text(
                                '${c['document_no']} · ${c['counterparty_ref']} (${data.supplierName('${c['party_uid']}')})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            _badge(context, state, _stateColor(cs, state)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${meta['request_note'] ?? ''}'
                          '${meta['ack_ref'] != null ? '\nAck: ${meta['ack_ref']}' : ''}'
                          '${c['due_at_ms'] != null ? '\nPromised: ${ModuleFoundation.formatDate(ModuleFoundation.number(c['due_at_ms']))}' : ''}'
                          '${meta['dispatch_ref'] != null ? '\nDispatch: ${meta['dispatch_ref']} (${meta['carrier'] ?? ''})' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.end,
                          children: [
                            if (state == 'REQUESTED' &&
                                p.can(SuppliersFunctionKeys.recordAcknowledgement))
                              FilledButton.tonal(
                                onPressed: () => _recordAck(c),
                                child: const Text('Record Ack'),
                              ),
                            if ((state == 'REQUESTED' || state == 'ACKNOWLEDGED') &&
                                p.can(SuppliersFunctionKeys.deliveryCommitment))
                              OutlinedButton(
                                onPressed: () => _recordCommitment(c),
                                child: const Text('Delivery Date'),
                              ),
                            if (state != 'DISPATCHED' &&
                                p.can(SuppliersFunctionKeys.dispatchReference))
                              FilledButton(
                                onPressed: () => _recordDispatch(c),
                                child: const Text('Record Dispatch'),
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

  // ── 6. CREDIT LEDGER (PAYABLES) TAB ───────────────────────────────────────

  Widget _buildCreditTab(SuppliersSnapshot data) => ListView(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
    children: [
      Text(
        'Supplier Payables (${ModuleFoundation.rupees(data.totalPayablePaise)})',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 8),
      if (data.payables.isEmpty)
        _emptyCard('No open supplier payables.')
      else
        for (final pay in data.payables)
          Card(
            child: ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(ModuleFoundation.documentLabel(pay)),
              subtitle: Text('State: ${pay['state']}'),
              trailing: Text(
                ModuleFoundation.rupees(
                  ModuleFoundation.number(pay['outstanding_paise']),
                ),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
    ],
  );

  // ── 7. CONNECT & PERFORMANCE TAB ──────────────────────────────────────────

  Widget _buildPerformanceTab(SuppliersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(SuppliersFunctionKeys.qualityScore))
              FilledButton.icon(
                onPressed: () => _openQualityScoreDialog(data),
                icon: const Icon(Icons.star_outline, size: 18),
                label: const Text('Rate Quality'),
              ),
            if (p.can(SuppliersFunctionKeys.connectionRequest))
              FilledButton.tonalIcon(
                onPressed: () => _openConnectionDialog(data),
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text('Connect B2B'),
              ),
            if (p.can(SuppliersFunctionKeys.shipmentProposal))
              OutlinedButton.icon(
                onPressed: () => _openShipmentProposalDialog(data),
                icon: const Icon(Icons.local_shipping_outlined, size: 18),
                label: const Text('Shipment Proposal'),
              ),
          ],
        ),
        if (data.connections.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Connected Suppliers (${data.connections.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final c in data.connections)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.link_rounded, color: Color(0xFF15803D)),
                title: Text(
                  '${c['document_no']} · ${data.supplierName('${c['party_uid']}')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('ID: ${c['counterparty_ref']} · ${c['note'] ?? ''}'),
                trailing: _badge(context, '${c['state']}', const Color(0xFF15803D)),
              ),
            ),
        ],
        if (data.shipmentProposals.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Shipment Proposals (${data.shipmentProposals.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final sp in data.shipmentProposals)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  '${sp['document_no']} · ${data.supplierName('${sp['party_uid']}')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${sp['note'] ?? ''}\nETA: ${ModuleFoundation.formatDate(ModuleFoundation.number(sp['due_at_ms']))}',
                ),
                isThreeLine: true,
                trailing: sp['state'] == 'PROPOSED' &&
                        p.can(SuppliersFunctionKeys.shipmentProposal)
                    ? FilledButton.tonal(
                        onPressed: () => _acceptShipment(sp),
                        child: const Text('Accept'),
                      )
                    : _badge(
                        context,
                        '${sp['state']}',
                        _stateColor(cs, '${sp['state']}'),
                      ),
              ),
            ),
        ],
        const SizedBox(height: 14),
        Text(
          'Supplier Quality Scorecards (${data.qualityScores.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.qualityScores.isEmpty)
          _emptyCard('No quality scorecards recorded yet.')
        else
          for (final q in data.qualityScores)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x20B45309),
                  child: Icon(Icons.star_rounded, color: Color(0xFFB45309)),
                ),
                title: Text(
                  '${data.supplierName('${q['party_uid']}')} · ${q['charge_paise']}/5 ★',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${q['note'] ?? ''}'),
                trailing: _badge(
                  context,
                  '${q['state']}',
                  _stateColor(cs, '${q['state']}'),
                ),
              ),
            ),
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

class _SupplierDialog extends StatefulWidget {
  const _SupplierDialog({
    required this.existing,
    required this.service,
    required this.partyUid,
  });
  final Map<String, Object?>? existing;
  final SuppliersService service;
  final String partyUid;

  @override
  State<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<_SupplierDialog> {
  late final _name = TextEditingController(
    text: '${widget.existing?['party_name'] ?? ''}',
  );
  late final _phone = TextEditingController(
    text: '${widget.existing?['phone'] ?? ''}',
  );
  late final _gst = TextEditingController(
    text: '${widget.existing?['tax_number'] ?? ''}',
  );
  late final _addr = TextEditingController(
    text: '${widget.existing?['address_json'] ?? ''}',
  );
  late bool _active =
      ModuleFoundation.number(widget.existing?['is_active'] ?? 1) == 1;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _gst.dispose();
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Add Supplier' : 'Edit Supplier'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SmartSuggestionField(
              controller: _name,
              kind: 'supplier',
              labelText: 'Supplier name *',
              autofocus: true,
            ),
            const SizedBox(height: 10),
            EntityImagePickerField(
              entityKind: 'supplier',
              entityUid: widget.partyUid,
              authorize: () => widget.service.foundation.authorize(
                SuppliersFunctionKeys.createSupplier,
              ),
              label: _name.text,
              labelController: _name,
              onChanged: (_) {},
            ),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            TextField(
              controller: _gst,
              decoration: const InputDecoration(labelText: 'GSTIN (optional)'),
            ),
            TextField(
              controller: _addr,
              decoration: const InputDecoration(
                labelText: 'Address (optional)',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active & Branch Eligible'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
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
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.saveSupplier(
                    partyId: widget.existing?['party_id'] as int?,
                    newPartyUid: widget.partyUid,
                    expectedRowVersion: widget.existing?['row_version'] as int?,
                    name: _name.text,
                    phone: _phone.text,
                    taxNumber: _gst.text,
                    address: _addr.text,
                    isActive: _active,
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
        child: Text(_saving ? 'Saving...' : 'Save'),
      ),
    ],
  );
}

class _RelationshipTermsDialog extends StatefulWidget {
  const _RelationshipTermsDialog({
    required this.service,
    required this.supplierUid,
    required this.supplierName,
    this.current,
  });
  final SuppliersService service;
  final String supplierUid;
  final String supplierName;
  final Map<String, Object?>? current;

  @override
  State<_RelationshipTermsDialog> createState() =>
      _RelationshipTermsDialogState();
}

class _RelationshipTermsDialogState extends State<_RelationshipTermsDialog> {
  late final _terms = TextEditingController(
    text: '${widget.current?['payment_terms'] ?? 'Net 15 Days'}',
  );
  late final _limit = TextEditingController(
    text: widget.current?['credit_limit_paise'] != null
        ? (ModuleFoundation.number(widget.current!['credit_limit_paise']) / 100)
              .toStringAsFixed(0)
        : '50000',
  );
  late final _policy = TextEditingController(
    text: '${widget.current?['return_policy'] ?? '7-day damaged replacement'}',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _terms.dispose();
    _limit.dispose();
    _policy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Terms · ${widget.supplierName}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _terms,
          decoration: const InputDecoration(labelText: 'Payment Terms *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _limit,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Credit Limit ₹ *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _policy,
          decoration: const InputDecoration(labelText: 'Return Policy'),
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
                  await widget.service.saveRelationshipTerms(
                    supplierUid: widget.supplierUid,
                    paymentTerms: _terms.text,
                    creditLimitPaise: ModuleFoundation.parsePaise(_limit.text),
                    returnPolicy: _policy.text,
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
        child: const Text('Save Terms'),
      ),
    ],
  );
}

class _OfferDialog extends StatefulWidget {
  const _OfferDialog({
    required this.suppliers,
    required this.items,
    required this.service,
  });
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> items;
  final SuppliersService service;

  @override
  State<_OfferDialog> createState() => _OfferDialogState();
}

class _OfferDialogState extends State<_OfferDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  late String _itemUid = '${widget.items.first['item_uid']}';
  final _price = TextEditingController(text: '95');
  final _freight = TextEditingController(text: '5');
  final _tax = TextEditingController(text: '4.75');
  final _moq = TextEditingController(text: '10');
  final _lead = TextEditingController(text: '2');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _freight.dispose();
    _tax.dispose();
    _moq.dispose();
    _lead.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Supplier Catalog Offer'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _supUid,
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
              if (v != null) setState(() => _supUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: _itemUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Product *'),
            items: [
              for (final i in widget.items)
                DropdownMenuItem(
                  value: '${i['item_uid']}',
                  child: Text('${i['item_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _itemUid = v);
            },
          ),
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Base Price ₹ *'),
          ),
          TextField(
            controller: _freight,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Est. Freight ₹'),
          ),
          TextField(
            controller: _tax,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Est. Tax ₹'),
          ),
          TextField(
            controller: _moq,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Minimum Order Qty *'),
          ),
          TextField(
            controller: _lead,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Lead Days'),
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
                  final moqUnits = int.parse(_moq.text.trim());
                  await widget.service.saveCatalogOffer(
                    supplierUid: _supUid,
                    itemUid: _itemUid,
                    unitPricePaise: ModuleFoundation.parsePaise(_price.text),
                    freightPaise: ModuleFoundation.parsePaise(_freight.text),
                    taxPaise: ModuleFoundation.parsePaise(_tax.text),
                    minMilli: moqUnits * 1000,
                    leadDays: int.parse(_lead.text.trim()),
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
        child: const Text('Save Offer'),
      ),
    ],
  );
}

class _InboundCatalogDialog extends StatefulWidget {
  const _InboundCatalogDialog({
    required this.suppliers,
    required this.items,
    required this.service,
  });
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> items;
  final SuppliersService service;

  @override
  State<_InboundCatalogDialog> createState() => _InboundCatalogDialogState();
}

class _InboundCatalogDialogState extends State<_InboundCatalogDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  late String _itemUid = '${widget.items.first['item_uid']}';
  final _price = TextEditingController(text: '92');
  final _note = TextEditingController(text: 'Revised seasonal wholesale rate');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Inbound Catalog Proposal'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _supUid,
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
              if (v != null) setState(() => _supUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: _itemUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Product *'),
            items: [
              for (final i in widget.items)
                DropdownMenuItem(
                  value: '${i['item_uid']}',
                  child: Text('${i['item_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _itemUid = v);
            },
          ),
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Proposed Rate ₹ *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Proposal Note'),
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
                  await widget.service.submitInboundCatalogProposal(
                    supplierUid: _supUid,
                    itemUid: _itemUid,
                    proposedPricePaise: ModuleFoundation.parsePaise(_price.text),
                    minMilli: 5000,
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
        child: const Text('Submit Proposal'),
      ),
    ],
  );
}

class _PrepareRfqDialog extends StatefulWidget {
  const _PrepareRfqDialog({required this.service, required this.items});
  final SuppliersService service;
  final List<Map<String, Object?>> items;

  @override
  State<_PrepareRfqDialog> createState() => _PrepareRfqDialogState();
}

class _PrepareRfqDialogState extends State<_PrepareRfqDialog> {
  late String _itemUid = '${widget.items.first['item_uid']}';
  final _qty = TextEditingController(text: '25');
  final _note = TextEditingController(text: 'Weekly bakery restock quotation');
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
    title: const Text('Prepare RFQ'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _itemUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Product *'),
          items: [
            for (final i in widget.items)
              DropdownMenuItem(
                value: '${i['item_uid']}',
                child: Text('${i['item_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _itemUid = v);
          },
        ),
        TextField(
          controller: _qty,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Required Qty *'),
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'RFQ Notes *'),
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
                  await widget.service.prepareRfq(
                    itemUid: _itemUid,
                    qtyMilli: ModuleFoundation.parseMilli(_qty.text),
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
        child: const Text('Create RFQ'),
      ),
    ],
  );
}

class _RequestConfirmationDialog extends StatefulWidget {
  const _RequestConfirmationDialog({
    required this.service,
    required this.suppliers,
  });
  final SuppliersService service;
  final List<Map<String, Object?>> suppliers;

  @override
  State<_RequestConfirmationDialog> createState() =>
      _RequestConfirmationDialogState();
}

class _RequestConfirmationDialogState
    extends State<_RequestConfirmationDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  final _poRef = TextEditingController(text: 'PO-2026-01');
  final _note = TextEditingController(text: 'Confirm stock & delivery slot');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _poRef.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request PO Confirmation'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _supUid,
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
            if (v != null) setState(() => _supUid = v);
          },
        ),
        TextField(
          controller: _poRef,
          decoration: const InputDecoration(labelText: 'PO Reference *'),
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Request Note *'),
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
                  await widget.service.requestOrderConfirmation(
                    supplierUid: _supUid,
                    poReference: _poRef.text,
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
        child: const Text('Send Request'),
      ),
    ],
  );
}

class _DispatchRefDialog extends StatefulWidget {
  const _DispatchRefDialog({required this.service, required this.coord});
  final SuppliersService service;
  final Map<String, Object?> coord;

  @override
  State<_DispatchRefDialog> createState() => _DispatchRefDialogState();
}

class _DispatchRefDialogState extends State<_DispatchRefDialog> {
  final _ref = TextEditingController(text: 'LR-TN38-9021');
  final _carrier = TextEditingController(text: 'Mini Van TN-38-AB-1234');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ref.dispose();
    _carrier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Dispatch · ${widget.coord['document_no'] ?? ''}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _ref,
          decoration: const InputDecoration(labelText: 'LR / Dispatch Ref *'),
        ),
        TextField(
          controller: _carrier,
          decoration: const InputDecoration(labelText: 'Vehicle / Courier *'),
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
                  await widget.service.recordDispatchReference(
                    coordUid: '${widget.coord['record_uid']}',
                    dispatchRef: _ref.text,
                    vehicleOrCourier: _carrier.text,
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
        child: const Text('Save Dispatch'),
      ),
    ],
  );
}

class _QualityScoreDialog extends StatefulWidget {
  const _QualityScoreDialog({required this.service, required this.suppliers});
  final SuppliersService service;
  final List<Map<String, Object?>> suppliers;

  @override
  State<_QualityScoreDialog> createState() => _QualityScoreDialogState();
}

class _QualityScoreDialogState extends State<_QualityScoreDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  int _score = 5;
  bool _onTime = true;
  final _remarks = TextEditingController(
    text: 'Fresh flour bags delivered on schedule',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rate Supplier Quality'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _supUid,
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
              if (v != null) setState(() => _supUid = v);
            },
          ),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _score,
            decoration: const InputDecoration(labelText: 'Quality Rating (1–5)'),
            items: [
              for (var r = 5; r >= 1; r--)
                DropdownMenuItem(value: r, child: Text('$r ★')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _score = v);
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Delivered On Time'),
            value: _onTime,
            onChanged: (v) => setState(() => _onTime = v),
          ),
          TextField(
            controller: _remarks,
            decoration: const InputDecoration(labelText: 'Remarks *'),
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
                  await widget.service.recordQualityScore(
                    supplierUid: _supUid,
                    scoreOutOf5: _score,
                    onTimeDelivery: _onTime,
                    remarks: _remarks.text,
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
        child: const Text('Save Score'),
      ),
    ],
  );
}

class _ConnectionRequestDialog extends StatefulWidget {
  const _ConnectionRequestDialog({
    required this.service,
    required this.suppliers,
  });
  final SuppliersService service;
  final List<Map<String, Object?>> suppliers;

  @override
  State<_ConnectionRequestDialog> createState() =>
      _ConnectionRequestDialogState();
}

class _ConnectionRequestDialogState extends State<_ConnectionRequestDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  final _code = TextEditingController(text: 'KALLAH-SUP-889');
  final _note = TextEditingController(text: 'Direct B2B catalog sync enabled');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('B2B Supplier Connection'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _supUid,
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
            if (v != null) setState(() => _supUid = v);
          },
        ),
        TextField(
          controller: _code,
          decoration: const InputDecoration(labelText: 'Connect ID / Phone *'),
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
                  await widget.service.sendConnectionRequest(
                    supplierUid: _supUid,
                    connectCode: _code.text,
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
        child: const Text('Connect'),
      ),
    ],
  );
}

class _ShipmentProposalDialog extends StatefulWidget {
  const _ShipmentProposalDialog({
    required this.service,
    required this.suppliers,
  });
  final SuppliersService service;
  final List<Map<String, Object?>> suppliers;

  @override
  State<_ShipmentProposalDialog> createState() =>
      _ShipmentProposalDialogState();
}

class _ShipmentProposalDialogState extends State<_ShipmentProposalDialog> {
  late String _supUid = '${widget.suppliers.first['party_uid']}';
  final _summary = TextEditingController(
    text: '10 bags Maida + 5 tins Ghee morning dispatch',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _summary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Log Shipment Proposal'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _supUid,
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
            if (v != null) setState(() => _supUid = v);
          },
        ),
        TextField(
          controller: _summary,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Shipment Details *'),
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
                  await widget.service.createShipmentProposal(
                    supplierUid: _supUid,
                    summary: _summary.text,
                    expectedArrivalMs: DateTime.now()
                        .add(const Duration(days: 1))
                        .millisecondsSinceEpoch,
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
        child: const Text('Log Proposal'),
      ),
    ],
  );
}
