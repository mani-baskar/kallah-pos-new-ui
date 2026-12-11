import '../../core/common/module_foundation/module_foundation.dart';
import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import 'inventory_service.dart';

/// Reorder & Alerts covering all 3 canonical `inventory.reorder_alerts.*`
/// functions: low_stock_summary, edit_threshold_handoff, and
/// purchase_replenishment_handoff.
class InventoryReorderAlertsPage extends StatefulWidget {
  const InventoryReorderAlertsPage({
    super.key,
    required this.snapshot,
    this.service,
    this.onSaved,
    this.onEditThreshold,
  });

  final InventorySnapshot snapshot;
  final InventoryService? service;
  final VoidCallback? onSaved;
  final void Function(int itemId)? onEditThreshold;

  @override
  State<InventoryReorderAlertsPage> createState() =>
      _InventoryReorderAlertsPageState();
}

class _InventoryReorderAlertsPageState
    extends State<InventoryReorderAlertsPage> {
  String _search = '';
  String _filter = 'all'; // 'all' | 'out' | 'low' | 'negative'

  Future<void> _openReplenishmentHandoff(
    BuildContext context,
    int itemId,
  ) async {
    final svc = widget.service;
    if (svc == null) return;
    try {
      final handoff = await svc.buildReplenishmentHandoff(itemId);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Replenishment Handoff · ${handoff.itemName}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Item Code: ${handoff.itemCode}'),
                  Text(
                    'On-hand: ${InventoryService.quantity(handoff.onHandMilli)} · '
                    'Reserved: ${InventoryService.quantity(handoff.reservedMilli)} · '
                    'Sellable: ${InventoryService.quantity(handoff.sellableMilli)} ${handoff.unitCode}',
                  ),
                  Text(
                    'Minimum threshold: ${InventoryService.quantity(handoff.reorderLevelMilli)} · '
                    'Suggested replenishment: ${InventoryService.quantity(handoff.suggestedQtyMilli)} ${handoff.unitCode}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const Divider(),
                  Text(
                    'Supplier Offers (${handoff.supplierOffers.length})',
                    style: Theme.of(dialog).textTheme.titleSmall,
                  ),
                  if (handoff.supplierOffers.isEmpty)
                    const Text('No supplier catalog lines linked yet.')
                  else
                    for (final offer in handoff.supplierOffers)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${offer['supplier_name']} (${offer['offer_ref']})',
                        ),
                        subtitle: Text(
                          'Rate ${InventoryService.rupees(InventoryService.number(offer['unit_price_paise']))}'
                          ' · Min ${InventoryService.quantity(InventoryService.number(offer['min_milli']))}'
                          ' · Lead ${offer['lead_days'] ?? '-'} days',
                        ),
                      ),
                  const Divider(),
                  Text(
                    'Open Replenishment / PO Steps (${handoff.openSteps.length})',
                    style: Theme.of(dialog).textTheme.titleSmall,
                  ),
                  if (handoff.openSteps.isEmpty)
                    const Text('No open purchase steps for this item.')
                  else
                    for (final step in handoff.openSteps)
                      Text(
                        '· ${step['step_kind']} ${ModuleFoundation.documentLabel(step, fallback: 'Stock transfer')} '
                        '(${step['state']}) · Qty ${InventoryService.quantity(InventoryService.number(step['qty_milli']))}',
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Replenishment handoff failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = widget.snapshot.policy;
    final canEditThreshold = policy.can(
      InventoryFunctionKeys.alertsEditThresholdHandoff,
    );
    final canReplenish = policy.can(
      InventoryFunctionKeys.alertsPurchaseReplenishmentHandoff,
    );

    final allAlerts = widget.snapshot.lowStock.toList()
      ..sort((a, b) {
        final aQty = InventoryService.number(a['qty_milli']);
        final bQty = InventoryService.number(b['qty_milli']);
        return aQty.compareTo(bQty);
      });
    final negativeCount = allAlerts
        .where((i) => InventoryService.number(i['qty_milli']) < 0)
        .length;
    final outCount = allAlerts
        .where((i) => InventoryService.number(i['qty_milli']) == 0)
        .length;
    final lowCount = allAlerts
        .where((i) => InventoryService.number(i['qty_milli']) > 0)
        .length;

    final q = _search.trim().toLowerCase();
    final alerts = allAlerts.where((item) {
      final qty = InventoryService.number(item['qty_milli']);
      if (_filter == 'negative' && qty >= 0) return false;
      if (_filter == 'out' && qty != 0) return false;
      if (_filter == 'low' && qty <= 0) return false;
      if (q.isEmpty) return true;
      return '${item['item_name']} ${item['item_code']}'
          .toLowerCase()
          .contains(q);
    }).toList();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact 40px Search bar
              SizedBox(
                height: 40,
                child: TextField(
                  onChanged: (v) => setState(() => _search = v),
                  style: theme.textTheme.bodyMedium,
                  decoration: InputDecoration(
                    prefixIcon: Icon(
                      Icons.search,
                      size: 19,
                      color: colors.primary,
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 36),
                    hintText: 'Search reorder alerts by name / code',
                    isDense: true,
                    filled: true,
                    fillColor: colors.surfaceContainerLow,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Row 2: Compact Filter Pills (All / Out / Low / Negative)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in [
                      ('all', 'All (${allAlerts.length})'),
                      ('out', 'Out of Stock ($outCount)'),
                      ('low', 'Low Stock ($lowCount)'),
                      ('negative', 'Negative ($negativeCount)'),
                    ]) ...[
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(opt.$2),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        side: BorderSide(color: colors.outlineVariant),
                        selected: _filter == opt.$1,
                        onSelected: (_) => setState(() => _filter = opt.$1),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
            children: [
              if (alerts.isEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 28,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.verified_outlined,
                        size: 42,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 10),
                      const Text('No matching low-stock or out-of-stock items.'),
                    ],
                  ),
                ),
              for (final item in alerts)
                () {
                  final itemId = InventoryService.number(item['item_id']);
                  final qty = InventoryService.number(item['qty_milli']);
                  final reserved = InventoryService.number(
                    item['reserved_milli'],
                  );
                  final sellable = qty - reserved;
                  final reorder = InventoryService.number(
                    item['reorder_level_milli'],
                  );
                  final offers =
                      widget.snapshot.supplierOffersByItemId[itemId] ??
                      const [];
                  final openSteps =
                      widget.snapshot.openStepsByItemId[itemId] ?? const [];
                  final suggested = reorder > sellable ? reorder - sellable : 0;
                  final statusColor = qty <= 0
                      ? colors.error
                      : Colors.orange.shade800;
                  final statusLabel = qty < 0
                      ? 'Negative'
                      : qty == 0
                      ? 'Out of Stock'
                      : 'Low Stock';

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    elevation: 0.8,
                    color: colors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: statusColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              EntityImageAvatar(
                                entityKind: 'product',
                                entityUid: '${item['item_uid'] ?? ''}',
                                label: '${item['item_name'] ?? ''}',
                                size: 48,
                                inactive: qty <= 0,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item['item_name']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                    Text(
                                      '${item['item_code']} · On-hand ${InventoryService.quantity(qty)} · Min ${InventoryService.quantity(reorder)} ${item['unit_code']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                    if (offers.isNotEmpty ||
                                        openSteps.isNotEmpty)
                                      Text(
                                        '${offers.length} offer(s) · ${openSteps.length} open PO',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: colors.primary),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      statusLabel,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    reorder > 0
                                        ? '+${InventoryService.quantity(suggested)} add'
                                        : 'Set min',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: colors.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if ((canEditThreshold &&
                                  widget.onEditThreshold != null) ||
                              (canReplenish && widget.service != null)) ...[
                            const SizedBox(height: 9),
                            Row(
                              children: [
                                if (canEditThreshold &&
                                    widget.onEditThreshold != null)
                                  Expanded(
                                    child: SizedBox(
                                      height: 36,
                                      child: OutlinedButton.icon(
                                        onPressed: () =>
                                            widget.onEditThreshold!(itemId),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 15,
                                        ),
                                        label: const Text('Edit Threshold'),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (canEditThreshold &&
                                    widget.onEditThreshold != null &&
                                    canReplenish &&
                                    widget.service != null)
                                  const SizedBox(width: 8),
                                if (canReplenish && widget.service != null)
                                  Expanded(
                                    child: SizedBox(
                                      height: 36,
                                      child: FilledButton.tonalIcon(
                                        onPressed: () =>
                                            _openReplenishmentHandoff(
                                              context,
                                              itemId,
                                            ),
                                        icon: const Icon(
                                          Icons.shopping_cart_checkout_outlined,
                                          size: 15,
                                        ),
                                        label: const Text('Replenish'),
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }(),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Reorder alerts never auto-create purchases or mutate stock. Use Edit Threshold or Replenish.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
