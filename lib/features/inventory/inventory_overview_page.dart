import 'package:flutter/material.dart';

import 'inventory_service.dart';

/// Inventory Overview covering all 7 canonical `inventory.overview.*` functions:
/// open, product_count, stock_valuation, low_stock_count, out_of_stock_count,
/// recent_activity, and permission_filtered_cards.
class InventoryOverviewPage extends StatefulWidget {
  const InventoryOverviewPage({
    super.key,
    required this.snapshot,
    this.onNavigateTab,
  });

  final InventorySnapshot snapshot;
  final void Function(String tabId)? onNavigateTab;

  @override
  State<InventoryOverviewPage> createState() => _InventoryOverviewPageState();
}

class _InventoryOverviewPageState extends State<InventoryOverviewPage> {
  String _window = 'all';

  List<Map<String, Object?>> _filteredMovements() {
    if (_window == 'all') return widget.snapshot.movements;
    final now = DateTime.now();
    final cutoffMs = switch (_window) {
      'today' => DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
      '7d' => now.subtract(const Duration(days: 7)).millisecondsSinceEpoch,
      '30d' => now.subtract(const Duration(days: 30)).millisecondsSinceEpoch,
      _ => 0,
    };
    return widget.snapshot.movements
        .where((m) => InventoryService.number(m['movement_at_ms']) >= cutoffMs)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final policy = snapshot.policy;
    final stocked = snapshot.stocked;
    final out = stocked
        .where((p) => InventoryService.number(p['qty_milli']) <= 0)
        .length;
    final neg = snapshot.negativeStock.length;
    final low = stocked.where((p) {
      final qty = InventoryService.number(p['qty_milli']);
      final level = InventoryService.number(p['reorder_level_milli']);
      return qty > 0 && level > 0 && qty <= level;
    }).length;

    // Permission-filtered KPI cards (`inventory.overview.permission_filtered_cards`)
    final showCards = policy.can(
      InventoryFunctionKeys.overviewPermissionFilteredCards,
    );
    final cards = <(String, String, String, IconData, String?)>[
      if (showCards && policy.can(InventoryFunctionKeys.overviewProductCount))
        (
          'Products',
          '${snapshot.activeProducts.length}',
          '${stocked.length} stocked · ${snapshot.products.length - snapshot.activeProducts.length} inactive',
          Icons.inventory_2_outlined,
          'products',
        ),
      if (showCards && policy.can(InventoryFunctionKeys.overviewStockValuation))
        (
          'Stock Value',
          InventoryService.rupees(snapshot.totalValuePaise),
          snapshot.totalReservedMilli > 0
              ? 'Reserved: ${InventoryService.quantity(snapshot.totalReservedMilli)}'
              : 'Cost-layer & unit-cost basis',
          Icons.payments_outlined,
          'balance',
        ),
      if (showCards && policy.can(InventoryFunctionKeys.overviewLowStockCount))
        (
          'Low Stock',
          '$low',
          'At or below reorder level',
          Icons.warning_amber_outlined,
          'alerts',
        ),
      if (showCards && policy.can(InventoryFunctionKeys.overviewOutOfStockCount))
        (
          'Out of Stock',
          '$out',
          neg > 0 ? '$neg negative attention' : 'Zero balance items',
          Icons.remove_shopping_cart_outlined,
          'balance',
        ),
    ];

    final recent = _filteredMovements();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 30),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Inventory overview',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            if (policy.branchName.isNotEmpty)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  '${policy.branchName}'
                  '${policy.branchCode.isEmpty ? '' : ' (${policy.branchCode})'}',
                ),
              ),
            if (policy.planName.isNotEmpty)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text('Plan: ${policy.planName}'),
              ),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text('Role: ${policy.actorRole}'),
            ),
            if (policy.hasWriteLease)
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  policy.writeLeaseExpired
                      ? Icons.error_outline
                      : Icons.verified_user_outlined,
                  size: 16,
                ),
                label: Text(
                  policy.writeLeaseExpired
                      ? 'Offline Lease Expired'
                      : 'Offline Write Lease Active',
                ),
              ),
            if (snapshot.pendingAdjustmentReviews > 0)
              ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.pending_actions_outlined, size: 16),
                label: Text(
                  '${snapshot.pendingAdjustmentReviews} pending count review(s)',
                ),
                onPressed: widget.onNavigateTab == null
                    ? null
                    : () => widget.onNavigateTab!('count'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Offline-first local encrypted stock · ${snapshot.totalMovementCount} total ledger entries',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 20),
        if (cards.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No overview KPI cards are granted for your role.'),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, size) {
              final columns = size.maxWidth < 320
                  ? 1
                  : size.maxWidth < 780
                      ? 2
                      : size.maxWidth < 1100
                          ? 3
                          : 4;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: cards.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 158,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemBuilder: (_, i) {
                  final card = cards[i];
                  final accent = switch (i) {
                    1 => colors.tertiary,
                    2 => colors.secondary,
                    3 => colors.error,
                    _ => colors.primary,
                  };
                  final tint = switch (i) {
                    1 => colors.tertiaryContainer,
                    2 => colors.secondaryContainer,
                    3 => colors.errorContainer,
                    _ => colors.primaryContainer,
                  };
                  return Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          colors.surface,
                          tint.withValues(alpha: 0.45),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(21),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.18),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colors.shadow.withValues(alpha: 0.07),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(21),
                        onTap: (widget.onNavigateTab != null && card.$5 != null)
                            ? () => widget.onNavigateTab!(card.$5!)
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 39,
                                    height: 39,
                                    decoration: BoxDecoration(
                                      color: tint.withValues(alpha: 0.8),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(card.$4, color: accent, size: 22),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      card.$1,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                              Text(
                                card.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                card.$3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        if (policy.can(InventoryFunctionKeys.overviewRecentActivity)) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recent stock activity',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final opt in const [
                  ('all', 'All'),
                  ('today', 'Today'),
                  ('7d', '7d'),
                  ('30d', '30d'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(opt.$2),
                      selected: _window == opt.$1,
                      onSelected: (_) => setState(() => _window = opt.$1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (recent.isEmpty)
            Container(
              constraints: const BoxConstraints(minHeight: 148),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.surfaceContainerLow,
                    colors.primaryContainer.withValues(alpha: 0.4),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    color: colors.primary,
                    size: 43,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No stock movements recorded for this window.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final movement in recent.take(8))
              () {
                final reason = (movement['reason']?.toString() ?? '')
                    .trim()
                    .toUpperCase();
                final notes = (movement['notes']?.toString() ?? '').trim();
                final delta = InventoryService.number(
                  movement['qty_delta_milli'],
                );
                final visual = _movementVisual(reason, notes, delta, colors);
                final deltaColor = delta >= 0
                    ? const Color(0xFF2E7D32)
                    : colors.error;
                return Card(
                  margin: const EdgeInsets.only(bottom: 7),
                  elevation: 0.6,
                  color: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: 0.85),
                    ),
                  ),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    leading: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: visual.color.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        visual.icon,
                        color: visual.color,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      '${movement['item_name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      '$reason · ${movement['item_code']}'
                      '${notes.isEmpty ? '' : ' · $notes'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: deltaColor.withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${delta > 0 ? '+' : ''}${InventoryService.quantity(delta)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                          color: deltaColor,
                        ),
                      ),
                    ),
                  ),
                );
              }(),
        ],
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Stock value uses inv_stock_cost_entries layers when posted, falling back to current quantity × saved cost price.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  ({IconData icon, Color color}) _movementVisual(
    String reason,
    String notes,
    int delta,
    ColorScheme colors,
  ) {
    final isStockIn = delta >= 0;
    return isStockIn
        ? (icon: Icons.south_west_rounded, color: const Color(0xFF2E7D32))
        : (icon: Icons.north_east_rounded, color: colors.error);
  }
}
