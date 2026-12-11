import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'customers_service.dart';

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key, required this.database, this.controller});

  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  late final CustomersService _service = CustomersService(
    widget.database,
    controller: widget.controller,
  );
  late Future<CustomersSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  String _search = '';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(id: 'directory', title: 'Directory', icon: Icons.people_outline),
    UiItem(id: 'groups', title: 'Groups', icon: Icons.workspaces_outline),
    UiItem(id: 'loyalty', title: 'Loyalty', icon: Icons.card_giftcard_outlined),
    UiItem(
      id: 'credit',
      title: 'Credit & Dues',
      icon: Icons.account_balance_wallet_outlined,
    ),
    UiItem(id: 'engagement', title: 'Engagement', icon: Icons.forum_outlined),
    UiItem(id: 'feedback', title: 'Feedback', icon: Icons.star_outline),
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

  List<UiItem<void>> _visibleTabs(CustomersSnapshot data) => [
    if (data.policy.can(CustomersFunctionKeys.overviewLanding)) _tabs[0],
    if (data.policy.canAny([
      CustomersFunctionKeys.customerProfileView,
      CustomersFunctionKeys.nameAndPhoneSearch,
      CustomersFunctionKeys.addCustomer,
      CustomersFunctionKeys.customerPreferences,
      CustomersFunctionKeys.reviewedProfileMerge,
    ]))
      _tabs[1],
    if (data.policy.canAny([
      CustomersFunctionKeys.createGroup,
      CustomersFunctionKeys.assignGroup,
      CustomersFunctionKeys.retailAndWholesaleClassification,
    ]))
      _tabs[2],
    if (data.policy.canAny([
      CustomersFunctionKeys.loyaltyProgramRules,
      CustomersFunctionKeys.earnPointsOnEligibleSale,
      CustomersFunctionKeys.redeemPoints,
      CustomersFunctionKeys.reversePointsForReturnOrVoid,
      CustomersFunctionKeys.customerSpecificOfferEligibility,
    ]))
      _tabs[3],
    if (data.creditAvailable) _tabs[4],
    if (data.policy.canAny([
      CustomersFunctionKeys.manualWhatsappSharing,
      CustomersFunctionKeys.recordCommunicationConsent,
      CustomersFunctionKeys.greetingTemplateManagement,
    ]))
      _tabs[5],
    if (data.policy.canAny([
      CustomersFunctionKeys.recordCustomerFeedback,
      CustomersFunctionKeys.createComplaint,
      CustomersFunctionKeys.customerVisitFrequency,
      CustomersFunctionKeys.customerRetentionSummary,
    ]))
      _tabs[6],
  ];

  Color _stateColor(ColorScheme cs, String state) => switch (state) {
    'GRANTED' || 'RESOLVED' || 'ACTIVE' || 'EARN' => const Color(0xFF15803D),
    'OPEN' || 'ADJUSTMENT' || 'MEDIUM' => const Color(0xFFB45309),
    'REVOKED' || 'REVERSAL' || 'HIGH' => cs.error,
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

  Future<void> _openCustomerDialog([Map<String, Object?>? existing]) async {
    try {
      await _service.foundation.authorize(CustomersFunctionKeys.addCustomer);
      final policy = await _service.foundation.loadPolicy();
      final uid =
          existing?['party_uid'] as String? ??
          await _service.foundation.newUid(
            await widget.database.open(),
            'cust',
          );
      if (!mounted) return;
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) => _CustomerDialog(
          existing: existing,
          service: _service,
          partyUid: uid,
          policy: policy,
        ),
      );
      if (saved == true && mounted) {
        _snack(existing == null ? 'Customer added.' : 'Customer updated.');
        _refresh();
      }
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openPreferencesDialog(
    String partyUid,
    String partyName,
    String current,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PreferencesDialog(
        service: _service,
        partyUid: partyUid,
        partyName: partyName,
        initial: current,
      ),
    );
    if (saved == true && mounted) {
      _snack('Customer preferences saved.');
      _refresh();
    }
  }

  Future<void> _openMergeDialog(CustomersSnapshot data) async {
    if (data.customers.length < 2) {
      _snack('At least two customers are required for profile merge.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _MergeProfilesDialog(service: _service, customers: data.customers),
    );
    if (saved == true && mounted) {
      _snack('Duplicate customer profile merged.');
      _refresh();
    }
  }

  Future<void> _openGroupDialog(ModulePolicySnapshot policy) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _GroupDialog(service: _service, policy: policy),
    );
    if (saved == true && mounted) {
      _snack('Customer group created.');
      _refresh();
    }
  }

  Future<void> _openAssignGroupDialog(CustomersSnapshot data) async {
    if (data.groups.isEmpty || data.customers.isEmpty) {
      _snack('Create at least one customer and one group first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AssignGroupDialog(
        service: _service,
        groups: data.groups,
        customers: data.customers,
      ),
    );
    if (saved == true && mounted) {
      _snack('Customer assigned to group.');
      _refresh();
    }
  }

  Future<void> _openLoyaltyRuleDialog(CustomersSnapshot data) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LoyaltyRuleDialog(
        service: _service,
        initialPtsPer100: data.pointsPerHundredRupees,
        initialSummary: data.loyaltyRuleSummary,
      ),
    );
    if (saved == true && mounted) {
      _snack('Loyalty program rule updated.');
      _refresh();
    }
  }

  Future<void> _openEarnPointsDialog(CustomersSnapshot data) async {
    if (data.customers.isEmpty) {
      _snack('Add a customer first before awarding points.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EarnPointsDialog(
        service: _service,
        customers: data.customers,
        pointsPer100: data.pointsPerHundredRupees,
      ),
    );
    if (saved == true && mounted) {
      _snack('Loyalty points awarded.');
      _refresh();
    }
  }

  Future<void> _openRewardDialog(List<Map<String, Object?>> customers) async {
    if (customers.isEmpty) {
      _snack('An active branch customer is required.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RewardDialog(customers: customers, service: _service),
    );
    if (saved == true && mounted) {
      _snack('Loyalty adjustment posted.');
      _refresh();
    }
  }

  Future<void> _reverseReward(Map<String, Object?> entry) async {
    final decision = await showModuleDecision(
      context,
      title: 'Reverse ${entry['points_delta']} pts (${ModuleFoundation.documentLabel(entry, fallback: 'Reward')})',
      confirmLabel: 'Reverse Points',
      fieldLabel: 'Return / void bill reason *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.reverseRewardEntry(
        originalEntryUid: '${entry['record_uid']}',
        reason: decision.reason,
      );
      _snack('Loyalty points reversed.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openConsentDialog(List<Map<String, Object?>> customers) async {
    if (customers.isEmpty) {
      _snack('Add a customer first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ConsentDialog(service: _service, customers: customers),
    );
    if (saved == true && mounted) {
      _snack('Communication consent recorded.');
      _refresh();
    }
  }

  Future<void> _openTemplateDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _GreetingTemplateDialog(service: _service),
    );
    if (saved == true && mounted) {
      _snack('Greeting template saved.');
      _refresh();
    }
  }

  Future<void> _shareTemplateViaWhatsapp(
    CustomersSnapshot data,
    Map<String, Object?> tpl,
  ) async {
    if (data.customers.isEmpty) {
      _snack('Add a customer first.');
      return;
    }
    final cust = data.customers.first;
    final body = '${tpl['note'] ?? ''}';
    await Clipboard.setData(ClipboardData(text: body));
    try {
      await _service.logInteraction(
        partyUid: '${cust['party_uid']}',
        kind: 'WHATSAPP',
        summary: '[${tpl['document_no']}] ${tpl['counterparty_ref']}: $body',
      );
      _snack('WhatsApp greeting copied & logged for ${cust['party_name']}.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openInteractionDialog(
    List<Map<String, Object?>> customers, {
    required bool feedback,
  }) async {
    if (customers.isEmpty) {
      _snack('An active branch customer is required.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _InteractionDialog(
        customers: customers,
        service: _service,
        feedback: feedback,
      ),
    );
    if (saved == true && mounted) {
      _snack(feedback ? 'Customer feedback saved.' : 'Engagement logged.');
      _refresh();
    }
  }

  Future<void> _openComplaintDialog(List<Map<String, Object?>> customers) async {
    if (customers.isEmpty) {
      _snack('Add a customer first.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ComplaintDialog(service: _service, customers: customers),
    );
    if (saved == true && mounted) {
      _snack('Customer complaint logged.');
      _refresh();
    }
  }

  Future<void> _resolveComplaint(Map<String, Object?> c) async {
    final decision = await showModuleDecision(
      context,
      title: 'Resolve Customer Complaint',
      confirmLabel: 'Mark Resolved',
      fieldLabel: 'Resolution action taken *',
    );
    if (decision == null || !mounted) return;
    try {
      await _service.resolveComplaint(
        complaintUid: '${c['record_uid']}',
        resolutionNote: decision.reason,
      );
      _snack('Complaint marked RESOLVED.');
      _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  void _showCustomerProfile(CustomersSnapshot data, Map<String, Object?> c) {
    final p = data.policy;
    if (!p.can(CustomersFunctionKeys.customerProfileView)) {
      _snack('Detailed profile view is restricted by policy.');
      return;
    }
    final uid = '${c['party_uid']}';
    final name = '${c['party_name']}';
    final pref = data.preferencesByParty[uid] ?? '';
    final grps = data.groupsForParty(uid);
    final pts = data.loyaltyPointsByParty[uid] ?? 0;
    final visits = data.visitCountByParty[uid] ?? 0;
    final consent = data.consentByParty[uid] ?? 'Not recorded';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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
                    entityKind: 'customer',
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
                          '${c['phone'] ?? 'No phone'}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (p.can(CustomersFunctionKeys.customerSpecificOfferEligibility))
                    _badge(
                      ctx,
                      data.offerEligibilityLabel(uid),
                      Theme.of(ctx).colorScheme.primary,
                    ),
                ],
              ),
              const Divider(height: 20),
              if (p.can(CustomersFunctionKeys.taxIdentity))
                _detailRow('Tax / GSTIN', '${c['tax_number'] ?? '-'}'),
              if (p.can(CustomersFunctionKeys.addressesAndPreferredAddress))
                _detailRow('Preferred Address', '${c['address_json'] ?? '-'}'),
              _detailRow('Groups', grps.isEmpty ? 'None' : grps.join(', ')),
              _detailRow('Loyalty Balance', '$pts pts'),
              _detailRow('Posted Visits', '$visits'),
              _detailRow('Comm. Consent', consent),
              if (p.can(CustomersFunctionKeys.customerPreferences))
                _detailRow('Preferences', pref.isEmpty ? 'Not set' : pref),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (p.can(CustomersFunctionKeys.customerPreferences))
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openPreferencesDialog(uid, name, pref);
                      },
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Preferences'),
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
          width: 132,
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
  Widget build(BuildContext context) => FutureBuilder<CustomersSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load Customers: ${result.error}'),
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
        return const Center(child: Text('No Customers submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('customers-submodules'),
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

  Widget _buildTab(CustomersSnapshot data, String id) => switch (id) {
    'overview' => _buildOverviewTab(data),
    'directory' => _buildDirectoryTab(data),
    'groups' => _buildGroupsTab(data),
    'loyalty' => _buildLoyaltyTab(data),
    'credit' => _buildCreditTab(data),
    'engagement' => _buildEngagementTab(data),
    'feedback' => _buildFeedbackTab(data),
    _ => const SizedBox.shrink(),
  };

  // ── 1. OVERVIEW TAB ───────────────────────────────────────────────────────

  Widget _buildOverviewTab(CustomersSnapshot data) {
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
                  'Customers & Loyalty',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  '${p.branchName} · ${p.planName} · Directory, groups, rewards & engagement',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (p.can(CustomersFunctionKeys.addCustomer))
                      FilledButton.icon(
                        onPressed: () => _openCustomerDialog(),
                        icon: const Icon(
                          Icons.person_add_alt_1_outlined,
                          size: 18,
                        ),
                        label: const Text('Add Customer'),
                      ),
                    if (p.can(CustomersFunctionKeys.createGroup))
                      FilledButton.tonalIcon(
                        onPressed: () => _openGroupDialog(p),
                        icon: const Icon(Icons.workspaces_outline, size: 18),
                        label: const Text('Create Group'),
                      ),
                    if (p.can(CustomersFunctionKeys.earnPointsOnEligibleSale))
                      OutlinedButton.icon(
                        onPressed: () => _openEarnPointsDialog(data),
                        icon: const Icon(
                          Icons.card_giftcard_outlined,
                          size: 18,
                        ),
                        label: const Text('Award Points'),
                      ),
                    if (p.can(CustomersFunctionKeys.recordCustomerFeedback))
                      OutlinedButton.icon(
                        onPressed: () => _openInteractionDialog(
                          data.customers,
                          feedback: true,
                        ),
                        icon: const Icon(Icons.star_outline, size: 18),
                        label: const Text('Feedback'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          UiOverviewGrid(
            children: [
              if (p.can(CustomersFunctionKeys.customerCount))
                _kpiTile(
                  context,
                  title: 'Total Customers',
                  value: '${data.customerCount}',
                  subtitle: '${data.groups.length} active groups',
                  icon: Icons.people_outline,
                  tint: cs.primary,
                  onTap: () => setState(() => _selectedId = 'directory'),
                ),
              if (p.can(CustomersFunctionKeys.newCustomerCount))
                _kpiTile(
                  context,
                  title: 'New (30 Days)',
                  value: '+${data.newCustomerCount}',
                  subtitle: 'Recently added profiles',
                  icon: Icons.person_add_outlined,
                  tint: const Color(0xFF15803D),
                  onTap: () => setState(() => _selectedId = 'directory'),
                ),
              if (p.can(CustomersFunctionKeys.repeatCustomerRate))
                _kpiTile(
                  context,
                  title: 'Repeat Rate',
                  value:
                      '${data.repeatCustomerRatePct.toStringAsFixed(0)}%',
                  subtitle: 'Returning billed buyers',
                  icon: Icons.repeat_rounded,
                  tint: const Color(0xFF0369A1),
                  onTap: () => setState(() => _selectedId = 'feedback'),
                ),
              if (p.can(CustomersFunctionKeys.loyaltyProgramRules))
                _kpiTile(
                  context,
                  title: 'Loyalty Points',
                  value: '${data.totalLoyaltyPoints}',
                  subtitle: '${data.rewards.length} reward entries',
                  icon: Icons.card_giftcard_outlined,
                  tint: const Color(0xFFB45309),
                  onTap: () => setState(() => _selectedId = 'loyalty'),
                ),
              if (data.creditAvailable)
                _kpiTile(
                  context,
                  title: 'Receivables',
                  value: ModuleFoundation.rupees(data.totalReceivablePaise),
                  subtitle: '${data.obligations.length} open dues',
                  icon: Icons.account_balance_wallet_outlined,
                  tint: data.totalReceivablePaise > 0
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

  Widget _buildDirectoryTab(CustomersSnapshot data) {
    final p = data.policy;
    final filtered = data.customers.where((c) {
      final q = p.can(CustomersFunctionKeys.nameAndPhoneSearch)
          ? _search.trim().toLowerCase()
          : '';
      return q.isEmpty ||
          '${c['party_name']} ${c['phone'] ?? ''} ${c['tax_number'] ?? ''}'
              .toLowerCase()
              .contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      enabled: p.can(CustomersFunctionKeys.nameAndPhoneSearch),
                      onChanged: (v) => setState(() => _search = v),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search name / phone / GST',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (p.can(CustomersFunctionKeys.addCustomer))
                    FilledButton.icon(
                      onPressed: () => _openCustomerDialog(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Customer'),
                    ),
                ],
              ),
              if (p.isSupervisor &&
                  p.can(CustomersFunctionKeys.reviewedProfileMerge) &&
                  data.customers.length >= 2) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => _openMergeDialog(data),
                    icon: const Icon(Icons.merge_type_rounded, size: 18),
                    label: const Text('Merge Duplicate Profiles'),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No customers found.'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final c = filtered[i];
                    final uid = '${c['party_uid']}';
                    final pts = data.loyaltyPointsByParty[uid] ?? 0;
                    final grps = data.groupsForParty(uid);
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        onTap: () => _showCustomerProfile(data, c),
                        leading: EntityImageAvatar(
                          entityKind: 'customer',
                          entityUid: uid,
                          label: '${c['party_name'] ?? ''}',
                        ),
                        title: Text(
                          '${c['party_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${c['phone'] ?? 'No phone'}'
                          '${c['tax_number'] != null ? ' · GST ${c['tax_number']}' : ''}'
                          '${grps.isNotEmpty ? '\nGroups: ${grps.join(', ')}' : ''}'
                          '${pts > 0 ? ' · $pts pts' : ''}',
                        ),
                        isThreeLine: grps.isNotEmpty,
                        trailing:
                            p.can(CustomersFunctionKeys.addCustomer) &&
                                c['branch_id'] == p.branchId
                            ? IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _openCustomerDialog(c),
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

  // ── 3. GROUPS TAB ─────────────────────────────────────────────────────────

  Widget _buildGroupsTab(CustomersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final retailGroups = data.groups
        .where((g) => '${g['group_kind']}'.toUpperCase() == 'RETAIL')
        .length;
    final wholesaleGroups = data.groups
        .where((g) => '${g['group_kind']}'.toUpperCase() == 'WHOLESALE')
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CustomersFunctionKeys.createGroup))
              FilledButton.icon(
                onPressed: () => _openGroupDialog(p),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Create Group'),
              ),
            if (p.can(CustomersFunctionKeys.assignGroup))
              FilledButton.tonalIcon(
                onPressed: () => _openAssignGroupDialog(data),
                icon: const Icon(Icons.group_add_outlined, size: 18),
                label: const Text('Assign Customer'),
              ),
          ],
        ),
        if (p.can(CustomersFunctionKeys.retailAndWholesaleClassification)) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Text(
                  'Retail Groups: $retailGroups',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Wholesale Groups: $wholesaleGroups',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (data.groups.isEmpty)
          _emptyCard('No customer groups created yet.')
        else
          for (final g in data.groups)
            Builder(
              builder: (context) {
                final members = data.groupMembers
                    .where((m) => '${m['group_uid']}' == '${g['record_uid']}')
                    .map((m) => data.partyName('${m['party_uid']}'))
                    .toList();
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
                                '${g['name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            _badge(context, '${g['group_kind']}', cs.primary),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${g['group_code']} · ${members.length} members',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        if (members.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final m in members.take(6))
                                Chip(
                                  label: Text(m),
                                  visualDensity: VisualDensity.compact,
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
      ],
    );
  }

  // ── 4. LOYALTY & REWARDS TAB ──────────────────────────────────────────────

  Widget _buildLoyaltyTab(CustomersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final reversedIds = {
      for (final r in data.rewards)
        if (r['reversal_of'] != null) '${r['reversal_of']}',
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        if (p.can(CustomersFunctionKeys.loyaltyProgramRules))
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Loyalty Program Rules',
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (p.isSupervisor)
                        TextButton(
                          onPressed: () => _openLoyaltyRuleDialog(data),
                          child: const Text('Edit Rule'),
                        ),
                    ],
                  ),
                  Text(
                    data.loyaltyRuleSummary,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Total Active Branch Balance: ${data.totalLoyaltyPoints} pts',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CustomersFunctionKeys.earnPointsOnEligibleSale))
              FilledButton.icon(
                onPressed: () => _openEarnPointsDialog(data),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Award Sale Points'),
              ),
            if (p.isSupervisor && p.can(CustomersFunctionKeys.redeemPoints))
              FilledButton.tonalIcon(
                onPressed: () => _openRewardDialog(data.customers),
                icon: const Icon(Icons.redeem_outlined, size: 18),
                label: const Text('Redeem / Adjust'),
              ),
          ],
        ),
        if (p.can(CustomersFunctionKeys.customerSpecificOfferEligibility) &&
            data.customers.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Customer Offer Eligibility',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final c in data.customers.take(4))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text(
                  '${c['party_name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${data.loyaltyPointsByParty['${c['party_uid']}'] ?? 0} pts',
                ),
                trailing: _badge(
                  context,
                  data.offerEligibilityLabel('${c['party_uid']}'),
                  cs.primary,
                ),
              ),
            ),
        ],
        const SizedBox(height: 14),
        Text(
          'Points Ledger (${data.rewards.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (data.rewards.isEmpty)
          _emptyCard('No loyalty transactions yet.')
        else
          for (final r in data.rewards)
            Builder(
              builder: (context) {
                final delta = ModuleFoundation.number(r['points_delta']);
                final kind = '${r['entry_kind']}';
                final canReverse =
                    kind == 'EARN' &&
                    !reversedIds.contains('${r['record_uid']}') &&
                    p.can(CustomersFunctionKeys.reversePointsForReturnOrVoid);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: _stateColor(cs, kind).withValues(alpha: 0.14),
                      child: Icon(
                        delta >= 0 ? Icons.add_rounded : Icons.remove_rounded,
                        color: _stateColor(cs, kind),
                      ),
                    ),
                    title: Text(
                      '${data.partyName('${r['party_uid']}')} · ${delta >= 0 ? '+$delta' : '$delta'} pts',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '$kind · ${ModuleFoundation.documentLabel(r, fallback: 'Reward')}\n'
                      '${ModuleFoundation.formatDate(ModuleFoundation.number(r['event_ms']))}',
                    ),
                    isThreeLine: true,
                    trailing: canReverse
                        ? TextButton(
                            onPressed: () => _reverseReward(r),
                            child: const Text('Reverse'),
                          )
                        : _badge(context, kind, _stateColor(cs, kind)),
                  ),
                );
              },
            ),
      ],
    );
  }

  // ── 5. CREDIT & DUES TAB ──────────────────────────────────────────────────

  Widget _buildCreditTab(CustomersSnapshot data) => ListView(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
    children: [
      Text(
        'Customer Receivables (${ModuleFoundation.rupees(data.totalReceivablePaise)})',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 8),
      if (data.obligations.isEmpty)
        _emptyCard('No open customer credit dues.')
      else
        for (final o in data.obligations)
          Card(
            child: ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(ModuleFoundation.documentLabel(o)),
              subtitle: Text('State: ${o['state']}'),
              trailing: Text(
                ModuleFoundation.rupees(
                  ModuleFoundation.number(o['outstanding_paise']),
                ),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
    ],
  );

  // ── 6. ENGAGEMENT TAB ─────────────────────────────────────────────────────

  Widget _buildEngagementTab(CustomersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final logs = data.interactions.where((i) {
      final k = '${i['interaction_kind']}';
      return k == 'NOTE' || k == 'CONSENT';
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CustomersFunctionKeys.recordCommunicationConsent))
              FilledButton.icon(
                onPressed: () => _openConsentDialog(data.customers),
                icon: const Icon(Icons.verified_user_outlined, size: 18),
                label: const Text('Record Consent'),
              ),
            if (p.can(CustomersFunctionKeys.greetingTemplateManagement))
              FilledButton.tonalIcon(
                onPressed: _openTemplateDialog,
                icon: const Icon(Icons.article_outlined, size: 18),
                label: const Text('Add Template'),
              ),
            if (p.can(CustomersFunctionKeys.manualWhatsappSharing))
              OutlinedButton.icon(
                onPressed: () =>
                    _openInteractionDialog(data.customers, feedback: false),
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: const Text('Log WhatsApp'),
              ),
          ],
        ),
        if (p.can(CustomersFunctionKeys.greetingTemplateManagement)) ...[
          const SizedBox(height: 14),
          Text(
            'Greeting Templates (${data.templates.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          if (data.templates.isEmpty)
            _emptyCard('Create birthday, festival, or order-ready templates.')
          else
            for (final t in data.templates)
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
                              '${t['document_no']} · ${t['counterparty_ref']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (p.can(CustomersFunctionKeys.manualWhatsappSharing))
                            FilledButton.tonal(
                              onPressed: () => _shareTemplateViaWhatsapp(data, t),
                              child: const Text('Share WhatsApp'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${t['note'] ?? ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
        ],
        const SizedBox(height: 14),
        Text(
          'Consent & Share Logs (${logs.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (logs.isEmpty)
          _emptyCard('No consent or WhatsApp sharing logs yet.')
        else
          for (final item in logs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(
                  item['interaction_kind'] == 'CONSENT'
                      ? Icons.verified_user_outlined
                      : Icons.forum_outlined,
                  color: _stateColor(cs, '${item['state']}'),
                ),
                title: Text(
                  '${data.partyName('${item['party_uid']}')} · ${item['channel']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${item['note'] ?? ''}\n'
                  '${ModuleFoundation.formatDate(ModuleFoundation.number(item['event_ms']))}',
                ),
                isThreeLine: true,
                trailing: _badge(
                  context,
                  '${item['state']}',
                  _stateColor(cs, '${item['state']}'),
                ),
              ),
            ),
      ],
    );
  }

  // ── 7. FEEDBACK & INSIGHTS TAB ────────────────────────────────────────────

  Widget _buildFeedbackTab(CustomersSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final feedbacks = data.interactions
        .where((i) => i['interaction_kind'] == 'FEEDBACK')
        .toList();
    final complaints = data.interactions
        .where((i) => i['interaction_kind'] == 'COMPLAINT')
        .toList();
    final topVisitors = data.visitCountByParty.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        if (p.can(CustomersFunctionKeys.customerRetentionSummary))
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _miniStat(
                    'Avg Rating',
                    data.averageRating == 0
                        ? '-'
                        : '${data.averageRating.toStringAsFixed(1)} ★',
                    const Color(0xFFB45309),
                  ),
                  _miniStat(
                    'Repeat Rate',
                    '${data.repeatCustomerRatePct.toStringAsFixed(0)}%',
                    const Color(0xFF15803D),
                  ),
                  _miniStat(
                    'Open Issues',
                    '${data.openComplaintsCount}',
                    data.openComplaintsCount > 0 ? cs.error : cs.primary,
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.can(CustomersFunctionKeys.recordCustomerFeedback))
              FilledButton.icon(
                onPressed: () =>
                    _openInteractionDialog(data.customers, feedback: true),
                icon: const Icon(Icons.star_outline, size: 18),
                label: const Text('Record Feedback'),
              ),
            if (p.can(CustomersFunctionKeys.createComplaint))
              OutlinedButton.icon(
                onPressed: () => _openComplaintDialog(data.customers),
                icon: const Icon(Icons.report_problem_outlined, size: 18),
                label: const Text('Log Complaint'),
              ),
          ],
        ),
        if (p.can(CustomersFunctionKeys.customerVisitFrequency) &&
            topVisitors.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Top Frequent Visitors',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final v in topVisitors.take(4))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.trending_up_rounded),
                title: Text(
                  data.partyName(v.key),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: _badge(context, '${v.value} visits', cs.primary),
              ),
            ),
        ],
        if (complaints.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Customer Complaints (${complaints.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final c in complaints)
            Builder(
              builder: (context) {
                Map<String, Object?> meta = const {};
                try {
                  final d = jsonDecode('${c['note'] ?? '{}'}');
                  if (d is Map) meta = d.map((k, v) => MapEntry('$k', v));
                } catch (_) {}
                final state = '${c['state']}';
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
                                '${meta['subject'] ?? 'Complaint'} · ${data.partyName('${c['party_uid']}')}',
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
                          '${meta['details'] ?? ''}'
                          '${meta['resolution'] != null ? '\nResolution: ${meta['resolution']}' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (state == 'OPEN' &&
                            p.can(CustomersFunctionKeys.createComplaint)) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonal(
                              onPressed: () => _resolveComplaint(c),
                              child: const Text('Resolve'),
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
        const SizedBox(height: 14),
        Text(
          'Customer Feedback (${feedbacks.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (feedbacks.isEmpty)
          _emptyCard('No customer feedback recorded yet.')
        else
          for (final f in feedbacks)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x20B45309),
                  child: Icon(Icons.star_rounded, color: Color(0xFFB45309)),
                ),
                title: Text(
                  '${data.partyName('${f['party_uid']}')} · ${f['score'] ?? '-'} / 5 ★',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${f['note'] ?? ''}\n'
                  '${ModuleFoundation.formatDate(ModuleFoundation.number(f['event_ms']))}',
                ),
                isThreeLine: true,
              ),
            ),
      ],
    );
  }

  Widget _miniStat(String label, String value, Color color) => Column(
    children: [
      Text(
        value,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );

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

class _CustomerDialog extends StatefulWidget {
  const _CustomerDialog({
    required this.existing,
    required this.service,
    required this.partyUid,
    required this.policy,
  });
  final Map<String, Object?>? existing;
  final CustomersService service;
  final String partyUid;
  final ModulePolicySnapshot policy;

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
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

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveCustomer(
        partyId: widget.existing?['party_id'] as int?,
        newPartyUid: widget.partyUid,
        expectedRowVersion: widget.existing?['row_version'] as int?,
        name: _name.text,
        phone: _phone.text,
        taxNumber: _gst.text,
        address: _addr.text,
        isActive: _active,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Add Customer' : 'Edit Customer'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SmartSuggestionField(
              controller: _name,
              kind: 'customer',
              labelText: 'Customer name *',
              autofocus: true,
            ),
            const SizedBox(height: 10),
            EntityImagePickerField(
              entityKind: 'customer',
              entityUid: widget.partyUid,
              authorize: () => widget.service.foundation.authorize(
                CustomersFunctionKeys.addCustomer,
              ),
              label: _name.text,
              labelController: _name,
              onChanged: (_) {},
            ),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone number'),
            ),
            TextField(
              controller: _gst,
              enabled: widget.policy.can(CustomersFunctionKeys.taxIdentity),
              decoration: const InputDecoration(
                labelText: 'GSTIN / Tax ID (optional)',
              ),
            ),
            TextField(
              controller: _addr,
              enabled: widget.policy.can(
                CustomersFunctionKeys.addressesAndPreferredAddress,
              ),
              decoration: const InputDecoration(
                labelText: 'Preferred Address (optional)',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active'),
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
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving...' : 'Save'),
      ),
    ],
  );
}

class _PreferencesDialog extends StatefulWidget {
  const _PreferencesDialog({
    required this.service,
    required this.partyUid,
    required this.partyName,
    required this.initial,
  });
  final CustomersService service;
  final String partyUid;
  final String partyName;
  final String initial;

  @override
  State<_PreferencesDialog> createState() => _PreferencesDialogState();
}

class _PreferencesDialogState extends State<_PreferencesDialog> {
  late final _pref = TextEditingController(
    text: widget.initial.isEmpty
        ? 'Eggless cakes preferred, WhatsApp bills'
        : widget.initial,
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Preferences · ${widget.partyName}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _pref,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Customer Preferences *',
          ),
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
                  await widget.service.saveCustomerPreferences(
                    partyUid: widget.partyUid,
                    preferences: _pref.text,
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
        child: const Text('Save Preferences'),
      ),
    ],
  );
}

class _MergeProfilesDialog extends StatefulWidget {
  const _MergeProfilesDialog({required this.service, required this.customers});
  final CustomersService service;
  final List<Map<String, Object?>> customers;

  @override
  State<_MergeProfilesDialog> createState() => _MergeProfilesDialogState();
}

class _MergeProfilesDialogState extends State<_MergeProfilesDialog> {
  late String _primary = '${widget.customers.first['party_uid']}';
  late String _duplicate = '${widget.customers[1]['party_uid']}';
  final _reason = TextEditingController(text: 'Merged duplicate phone entry');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Merge Duplicate Profiles'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _primary,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Keep Primary *'),
            items: [
              for (final c in widget.customers)
                DropdownMenuItem(
                  value: '${c['party_uid']}',
                  child: Text('${c['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _primary = v);
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _duplicate,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Archive Duplicate *',
            ),
            items: [
              for (final c in widget.customers)
                DropdownMenuItem(
                  value: '${c['party_uid']}',
                  child: Text('${c['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _duplicate = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Review Reason *'),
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
                  await widget.service.mergeCustomerProfiles(
                    primaryPartyUid: _primary,
                    duplicatePartyUid: _duplicate,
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
        child: const Text('Confirm Merge'),
      ),
    ],
  );
}

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({required this.service, required this.policy});
  final CustomersService service;
  final ModulePolicySnapshot policy;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  final _name = TextEditingController(text: 'VIP Bakery Club');
  String _type = 'VIP';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allowClass = widget.policy.can(
      CustomersFunctionKeys.retailAndWholesaleClassification,
    );
    return AlertDialog(
      title: const Text('Create Customer Group'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Group Name *'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Classification'),
            items: [
              const DropdownMenuItem(value: 'VIP', child: Text('VIP')),
              const DropdownMenuItem(value: 'SEGMENT', child: Text('Segment')),
              if (allowClass)
                const DropdownMenuItem(value: 'RETAIL', child: Text('Retail')),
              if (allowClass)
                const DropdownMenuItem(
                  value: 'WHOLESALE',
                  child: Text('Wholesale'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _type = v);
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
                    await widget.service.saveGroup(
                      groupName: _name.text,
                      groupType: _type,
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
          child: const Text('Save Group'),
        ),
      ],
    );
  }
}

class _AssignGroupDialog extends StatefulWidget {
  const _AssignGroupDialog({
    required this.service,
    required this.groups,
    required this.customers,
  });
  final CustomersService service;
  final List<Map<String, Object?>> groups;
  final List<Map<String, Object?>> customers;

  @override
  State<_AssignGroupDialog> createState() => _AssignGroupDialogState();
}

class _AssignGroupDialogState extends State<_AssignGroupDialog> {
  late String _groupUid = '${widget.groups.first['record_uid']}';
  late String _partyUid = '${widget.customers.first['party_uid']}';
  bool _saving = false;
  String? _error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Assign Customer to Group'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _groupUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Group *'),
          items: [
            for (final g in widget.groups)
              DropdownMenuItem(
                value: '${g['record_uid']}',
                child: Text('${g['name']} (${g['group_kind']})'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _groupUid = v);
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _partyUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Customer *'),
          items: [
            for (final c in widget.customers)
              DropdownMenuItem(
                value: '${c['party_uid']}',
                child: Text('${c['party_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _partyUid = v);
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
                  await widget.service.assignCustomerToGroup(
                    groupUid: _groupUid,
                    partyUid: _partyUid,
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

class _LoyaltyRuleDialog extends StatefulWidget {
  const _LoyaltyRuleDialog({
    required this.service,
    required this.initialPtsPer100,
    required this.initialSummary,
  });
  final CustomersService service;
  final int initialPtsPer100;
  final String initialSummary;

  @override
  State<_LoyaltyRuleDialog> createState() => _LoyaltyRuleDialogState();
}

class _LoyaltyRuleDialogState extends State<_LoyaltyRuleDialog> {
  late final _pts = TextEditingController(text: '${widget.initialPtsPer100}');
  late final _desc = TextEditingController(text: widget.initialSummary);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pts.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Loyalty Program Rule'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _pts,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Points per ₹100 *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _desc,
          decoration: const InputDecoration(labelText: 'Rule Summary *'),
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
                  await widget.service.saveLoyaltyRule(
                    pointsPerHundredRupees: int.parse(_pts.text.trim()),
                    description: _desc.text,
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
        child: const Text('Save Rule'),
      ),
    ],
  );
}

class _EarnPointsDialog extends StatefulWidget {
  const _EarnPointsDialog({
    required this.service,
    required this.customers,
    required this.pointsPer100,
  });
  final CustomersService service;
  final List<Map<String, Object?>> customers;
  final int pointsPer100;

  @override
  State<_EarnPointsDialog> createState() => _EarnPointsDialogState();
}

class _EarnPointsDialogState extends State<_EarnPointsDialog> {
  late String _partyUid = '${widget.customers.first['party_uid']}';
  final _saleRef = TextEditingController(text: 'INV-2026-01');
  final _amt = TextEditingController(text: '1500');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _saleRef.dispose();
    _amt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Award Sale Loyalty Points'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _partyUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Customer *'),
          items: [
            for (final c in widget.customers)
              DropdownMenuItem(
                value: '${c['party_uid']}',
                child: Text('${c['party_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _partyUid = v);
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _saleRef,
          decoration: const InputDecoration(labelText: 'Eligible Bill No *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amt,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Eligible Sale Amount ₹ *',
            helperText: 'Earns ${widget.pointsPer100} pt per ₹100',
          ),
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
                  await widget.service.earnPointsOnSale(
                    partyUid: _partyUid,
                    saleReference: _saleRef.text,
                    saleAmountPaise: ModuleFoundation.parsePaise(_amt.text),
                    pointsPerHundredRupees: widget.pointsPer100,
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
        child: const Text('Award Points'),
      ),
    ],
  );
}

class _RewardDialog extends StatefulWidget {
  const _RewardDialog({required this.customers, required this.service});
  final List<Map<String, Object?>> customers;
  final CustomersService service;

  @override
  State<_RewardDialog> createState() => _RewardDialogState();
}

class _RewardDialogState extends State<_RewardDialog> {
  late String _partyUid = '${widget.customers.first['party_uid']}';
  final _pts = TextEditingController(text: '25');
  final _reason = TextEditingController(text: 'Festive bonus points');
  final _requestUid = 'adjust-${DateTime.now().microsecondsSinceEpoch}';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pts.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Loyalty Redeem / Adjustment'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _partyUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Customer *'),
          items: [
            for (final c in widget.customers)
              DropdownMenuItem(
                value: '${c['party_uid']}',
                child: Text('${c['party_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _partyUid = v);
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pts,
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(labelText: 'Points (+/-) *'),
        ),
        const SizedBox(height: 8),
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
                  await widget.service.postRewardPoints(
                    partyUid: _partyUid,
                    pointsDelta: int.parse(_pts.text.trim()),
                    reason: _reason.text,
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

class _ConsentDialog extends StatefulWidget {
  const _ConsentDialog({required this.service, required this.customers});
  final CustomersService service;
  final List<Map<String, Object?>> customers;

  @override
  State<_ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends State<_ConsentDialog> {
  late String _partyUid = '${widget.customers.first['party_uid']}';
  String _channel = 'WHATSAPP';
  bool _granted = true;
  final _note = TextEditingController(text: 'Opted in at billing counter');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record Communication Consent'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer *'),
            items: [
              for (final c in widget.customers)
                DropdownMenuItem(
                  value: '${c['party_uid']}',
                  child: Text('${c['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _channel,
            decoration: const InputDecoration(labelText: 'Channel'),
            items: const [
              DropdownMenuItem(value: 'WHATSAPP', child: Text('WhatsApp')),
              DropdownMenuItem(value: 'SMS', child: Text('SMS')),
              DropdownMenuItem(value: 'PHONE', child: Text('Phone Call')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _channel = v);
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Consent Granted'),
            value: _granted,
            onChanged: (v) => setState(() => _granted = v),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Consent Note *'),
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
                  await widget.service.recordConsent(
                    partyUid: _partyUid,
                    channel: _channel,
                    granted: _granted,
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
        child: const Text('Save Consent'),
      ),
    ],
  );
}

class _GreetingTemplateDialog extends StatefulWidget {
  const _GreetingTemplateDialog({required this.service});
  final CustomersService service;

  @override
  State<_GreetingTemplateDialog> createState() =>
      _GreetingTemplateDialogState();
}

class _GreetingTemplateDialogState extends State<_GreetingTemplateDialog> {
  final _title = TextEditingController(text: 'Birthday Cake Offer');
  final _body = TextEditingController(
    text: 'Happy Birthday from Ponmalar Bakery! Enjoy 10% off your celebration cake today.',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Greeting Template'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'Template Title *'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _body,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Message Text *'),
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
                  await widget.service.saveGreetingTemplate(
                    title: _title.text,
                    messageBody: _body.text,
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
        child: const Text('Save Template'),
      ),
    ],
  );
}

class _InteractionDialog extends StatefulWidget {
  const _InteractionDialog({
    required this.customers,
    required this.service,
    required this.feedback,
  });
  final List<Map<String, Object?>> customers;
  final CustomersService service;
  final bool feedback;

  @override
  State<_InteractionDialog> createState() => _InteractionDialogState();
}

class _InteractionDialogState extends State<_InteractionDialog> {
  late String _partyUid = '${widget.customers.first['party_uid']}';
  late String _kind = widget.feedback ? 'FEEDBACK' : 'WHATSAPP';
  int _rating = 5;
  late final _summary = TextEditingController(
    text: widget.feedback
        ? 'Fresh puffs and fast counter service'
        : 'Shared festive menu on WhatsApp',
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
    title: Text(widget.feedback ? 'Record Feedback' : 'Log Engagement'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _partyUid,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Customer *'),
          items: [
            for (final c in widget.customers)
              DropdownMenuItem(
                value: '${c['party_uid']}',
                child: Text('${c['party_name']}'),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _partyUid = v);
          },
        ),
        if (!widget.feedback)
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Channel'),
            items: const [
              DropdownMenuItem(value: 'WHATSAPP', child: Text('WhatsApp')),
              DropdownMenuItem(value: 'SMS', child: Text('SMS')),
              DropdownMenuItem(value: 'PHONE', child: Text('Phone')),
              DropdownMenuItem(value: 'IN_PERSON', child: Text('In Person')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          )
        else
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _rating,
            decoration: const InputDecoration(labelText: 'Rating (1–5)'),
            items: [
              for (var r = 5; r >= 1; r--)
                DropdownMenuItem(value: r, child: Text('$r ★')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _rating = v);
            },
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _summary,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Summary *'),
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
                  await widget.service.logInteraction(
                    partyUid: _partyUid,
                    kind: _kind,
                    summary: _summary.text,
                    rating: widget.feedback ? _rating : null,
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

class _ComplaintDialog extends StatefulWidget {
  const _ComplaintDialog({required this.service, required this.customers});
  final CustomersService service;
  final List<Map<String, Object?>> customers;

  @override
  State<_ComplaintDialog> createState() => _ComplaintDialogState();
}

class _ComplaintDialogState extends State<_ComplaintDialog> {
  late String _partyUid = '${widget.customers.first['party_uid']}';
  String _severity = 'MEDIUM';
  final _subject = TextEditingController(text: 'Cake box damaged');
  final _details = TextEditingController(
    text: 'Corner of box bent during parcel packing',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Log Customer Complaint'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _partyUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer *'),
            items: [
              for (final c in widget.customers)
                DropdownMenuItem(
                  value: '${c['party_uid']}',
                  child: Text('${c['party_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _partyUid = v);
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _severity,
            decoration: const InputDecoration(labelText: 'Severity'),
            items: const [
              DropdownMenuItem(value: 'LOW', child: Text('Low')),
              DropdownMenuItem(value: 'MEDIUM', child: Text('Medium')),
              DropdownMenuItem(value: 'HIGH', child: Text('High')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _severity = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _subject,
            decoration: const InputDecoration(labelText: 'Subject *'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _details,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Details *'),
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
                  await widget.service.createComplaint(
                    partyUid: _partyUid,
                    subject: _subject.text,
                    details: _details.text,
                    severity: _severity,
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
        child: const Text('Submit Complaint'),
      ),
    ],
  );
}
