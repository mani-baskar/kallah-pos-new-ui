import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import 'inventory_service.dart';

/// Physical Count & Adjustment covering both canonical `inventory.count_adjust.*`
/// functions (`post_adjustment` and `concurrency_and_permission_review`),
/// including stale-balance concurrency protection, supervisor approval queue
/// (`ops_work_items`), and branch `inventory.stock_policy` settings.
class InventoryCountAdjustmentPage extends StatefulWidget {
  const InventoryCountAdjustmentPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onSaved,
    this.initialItemId,
  });

  final InventorySnapshot snapshot;
  final InventoryService service;
  final VoidCallback onSaved;
  final int? initialItemId;

  @override
  State<InventoryCountAdjustmentPage> createState() =>
      _InventoryCountAdjustmentPageState();
}

class _InventoryCountAdjustmentPageState
    extends State<InventoryCountAdjustmentPage> {
  final _count = TextEditingController();
  final _reason = TextEditingController();
  int? _selectedId;
  bool _stageForReview = false;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialItemId;
  }

  @override
  void didUpdateWidget(covariant InventoryCountAdjustmentPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialItemId != null &&
        widget.initialItemId != oldWidget.initialItemId) {
      _selectedId = widget.initialItemId;
    }
  }

  @override
  void dispose() {
    _count.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit(Map<String, Object?> selected) async {
    final id = _selectedId;
    if (id == null || _saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final counted = InventoryService.parseMilli(_count.text);
      final expectedBalance = InventoryService.number(selected['qty_milli']);
      final difference = await widget.service.countAndAdjust(
        itemId: id,
        countedMilli: counted,
        reason: _reason.text,
        expectedBalanceMilli: expectedBalance,
        stageForApproval: _stageForReview,
      );
      if (!mounted) return;
      final staged = _stageForReview ||
          (widget.snapshot.policy.stockPolicy.requireAdjustmentApproval &&
              !widget.snapshot.policy.isSupervisor);
      setState(() {
        _message = staged
            ? 'Staged adjustment for supervisor review in ops_work_items.'
            : difference == 0
            ? 'Count matches the ledger; nothing changed.'
            : 'Posted adjustment: ${difference > 0 ? '+' : ''}'
                  '${InventoryService.quantity(difference)}';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_message!)),
      );
      _count.clear();
      _reason.clear();
      widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _decideWorkItem(String uid, bool approve) async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final delta = await widget.service.decideAdjustmentWorkItem(
        workItemUid: uid,
        approve: approve,
        decisionReason: approve
            ? 'Approved by supervisor'
            : 'Rejected by supervisor',
      );
      if (!mounted) return;
      final msg = approve
          ? 'Approved and posted delta ${delta > 0 ? '+' : ''}${InventoryService.quantity(delta)}.'
          : 'Adjustment request rejected.';
      setState(() => _message = msg);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editStockPolicy() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _StockPolicyDialog(
        current: widget.snapshot.policy.stockPolicy,
        service: widget.service,
      ),
    );
    if (saved == true && mounted) {
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = widget.snapshot.policy;
    final canPost = policy.can(InventoryFunctionKeys.countPostAdjustment);
    final canReview = policy.can(InventoryFunctionKeys.countConcurrencyReview);
    final products = widget.snapshot.stocked;
    final validSelection = products.any(
      (item) => InventoryService.number(item['item_id']) == _selectedId,
    );
    final selectedId = validSelection ? _selectedId : null;
    final selected = selectedId == null
        ? null
        : products
              .where((item) => InventoryService.number(item['item_id']) == selectedId)
              .firstOrNull;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pendingReviews = widget.snapshot.workItems
        .where(
          (w) => (w['state']?.toString().toUpperCase() ?? '') == 'PENDING_REVIEW',
        )
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 92),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Physical Count & Adjust',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Stale-count concurrency lock verifies balance before posting',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (canReview && policy.isSupervisor) ...[
              const SizedBox(width: 8),
              SizedBox(
                height: 38,
                child: OutlinedButton.icon(
                  onPressed: _editStockPolicy,
                  icon: const Icon(Icons.tune, size: 17),
                  label: const Text('Policy'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (!canPost)
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Permission denied for posting stock adjustments.'),
            ),
          )
        else if (products.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 42,
                  color: colors.primary,
                ),
                const SizedBox(height: 10),
                Text(
                  'No tracked branch products yet.',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Open Products to set pricing and enable inventory tracking.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else ...[
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Count Details',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    key: const ValueKey('inventory-count-product'),
                    initialValue: selectedId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Select product *',
                      isDense: true,
                    ),
                    items: [
                      for (final item in products)
                        DropdownMenuItem(
                          value: InventoryService.number(item['item_id']),
                          child: Text(
                            '${item['item_name']} · ${item['item_code']}',
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (id) => setState(() => _selectedId = id),
                  ),
                  if (selected != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          EntityImageAvatar(
                            entityKind: 'product',
                            entityUid: '${selected['item_uid'] ?? ''}',
                            label: '${selected['item_name'] ?? ''}',
                            size: 42,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Current balance: '
                                  '${InventoryService.quantity(InventoryService.number(selected['qty_milli']))} '
                                  '${selected['unit_code']}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'Up to ${selected['decimal_precision']} decimals · Concurrency lock active',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _count,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Physically counted quantity *',
                      helperText: 'Example: 12 or 12.500',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reason,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Reason / notes *',
                      hintText: 'Physical count, damaged stock, wastage...',
                      isDense: true,
                    ),
                  ),
                  if (canReview) ...[
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Stage for supervisor review'),
                      subtitle: const Text(
                        'Queue adjustment in ops_work_items for approval',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _stageForReview,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _stageForReview = v),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _saving || selected == null
                ? null
                : () => _submit(selected),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.check_circle_outline),
            label: Text(
              _saving
                  ? 'Posting...'
                  : _stageForReview
                  ? 'Stage count for approval'
                  : 'Confirm count & adjust',
            ),
          ),
        ],
        if (_message != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _message!,
              style: TextStyle(
                color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        if (canReview && pendingReviews.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            'Pending Adjustment Reviews (${pendingReviews.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          for (final wi in pendingReviews)
            () {
              Map<String, dynamic> details = const {};
              try {
                final decoded = jsonDecode(wi['reason']?.toString() ?? '{}');
                if (decoded is Map) {
                  details = Map<String, dynamic>.from(decoded);
                }
              } catch (_) {}
              final delta = InventoryService.number(details['delta_milli']);
              return Card(
                 margin: const EdgeInsets.symmetric(vertical: 6),
                 elevation: 0,
                 color: colors.surfaceContainerLow,
                 shape: RoundedRectangleBorder(
                   borderRadius: BorderRadius.circular(20),
                   side: BorderSide(color: colors.outlineVariant),
                 ),
                 child: ListTile(
                   contentPadding: const EdgeInsets.symmetric(
                     horizontal: 15, vertical: 9,
                   ),
                   leading: Icon(Icons.pending_actions_outlined,
                       color: colors.primary),
                  title: Text(
                    '${details['item_name'] ?? 'Item'} · '
                    'Delta ${delta > 0 ? '+' : ''}${InventoryService.quantity(delta)}',
                  ),
                  subtitle: Text(
                    'Expected ${InventoryService.quantity(InventoryService.number(details['expected_balance_milli']))}'
                    ' → Counted ${InventoryService.quantity(InventoryService.number(details['counted_milli']))}'
                    '\nNote: ${details['note'] ?? wi['reason'] ?? ''}',
                  ),
                  isThreeLine: true,
                  trailing: policy.isSupervisor
                      ? Wrap(
                          spacing: 4,
                          children: [
                            TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => _decideWorkItem(
                                        '${wi['record_uid']}',
                                        false,
                                      ),
                              child: const Text('Reject'),
                            ),
                            FilledButton(
                              onPressed: _saving
                                  ? null
                                  : () => _decideWorkItem(
                                        '${wi['record_uid']}',
                                        true,
                                      ),
                              child: const Text('Approve'),
                            ),
                          ],
                        )
                      : const Text('Pending'),
                ),
              );
            }(),
        ],
      ],
    );
  }
}

class _StockPolicyDialog extends StatefulWidget {
  const _StockPolicyDialog({required this.current, required this.service});

  final InventoryStockPolicy current;
  final InventoryService service;

  @override
  State<_StockPolicyDialog> createState() => _StockPolicyDialogState();
}

class _StockPolicyDialogState extends State<_StockPolicyDialog> {
  late bool _allowNeg = widget.current.allowNegativeStock;
  late bool _reqApproval = widget.current.requireAdjustmentApproval;
  late final TextEditingController _thresholdCtrl = TextEditingController(
    text: InventoryService.quantity(widget.current.approvalThresholdMilli),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _thresholdCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveStockPolicy(
        InventoryStockPolicy(
          allowNegativeStock: _allowNeg,
          requireAdjustmentApproval: _reqApproval,
          approvalThresholdMilli: InventoryService.parseMilli(
            _thresholdCtrl.text.trim().isEmpty ? '0' : _thresholdCtrl.text,
          ),
          barcodeLabelProfile: widget.current.barcodeLabelProfile,
        ),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Branch Stock Policy'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Allow negative stock sales'),
              value: _allowNeg,
              onChanged: (v) => setState(() => _allowNeg = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Require supervisor approval for staff counts'),
              value: _reqApproval,
              onChanged: (v) => setState(() => _reqApproval = v),
            ),
            TextField(
              controller: _thresholdCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Approval variance threshold (0 = all)',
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
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving...' : 'Save policy'),
      ),
    ],
  );
}
