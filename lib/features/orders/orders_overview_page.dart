import 'package:flutter/material.dart';

import 'orders_service.dart';

class OrdersOverviewPage extends StatelessWidget {
  const OrdersOverviewPage({
    super.key,
    required this.snapshot,
    required this.onOpen,
  });

  final OrdersSnapshot snapshot;
  final ValueChanged<String> onOpen;

  Color _stageColor(ColorScheme colors, String stage) => switch (stage) {
    'PREPARING' => const Color(0xFFD97706),
    'READY' => const Color(0xFF15803D),
    'SERVED' => colors.outline,
    _ => colors.primary,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = snapshot.policy;
    final total = snapshot.open.fold<int>(
      0,
      (sum, row) => sum + OrdersService.number(row['total_paise']),
    );
    final occupied = snapshot.occupiedTables;
    final available = (snapshot.activeTables - occupied).clamp(0, 999999);
    final breakdown = snapshot.pendingBreakdown;
    final delayed = snapshot.delayedOrders();

    final tiles = <(String, String, String, IconData, Color, String)>[
      if (p.can(OrdersFunctionKeys.overviewOpen))
        (
          'Running orders',
          snapshot.open.length.toString(),
          'Active tickets',
          Icons.receipt_long_rounded,
          colors.primary,
          'live',
        ),
      if (p.can(OrdersFunctionKeys.overviewOccupiedTables))
        (
          'Occupied tables',
          occupied.toString(),
          '$available free · dining now',
          Icons.table_restaurant_rounded,
          const Color(0xFFDC2626),
          'tables',
        ),
      if (p.can(OrdersFunctionKeys.overviewPendingBreakdown))
        (
          'Pending KOTs',
          '${(breakdown['NEW'] ?? 0) + (breakdown['PREPARING'] ?? 0)}',
          'New ${breakdown['NEW'] ?? 0} · Prep ${breakdown['PREPARING'] ?? 0} · Ready ${breakdown['READY'] ?? 0}',
          Icons.soup_kitchen_rounded,
          const Color(0xFFD97706),
          'kitchen',
        ),
      if (p.can(OrdersFunctionKeys.overviewDelayedAlert))
        (
          'Delayed alerts',
          '${delayed.length}',
          delayed.isEmpty ? 'All on time (<20m)' : 'Open >20m · Check KOT',
          Icons.timer_outlined,
          delayed.isEmpty ? const Color(0xFF15803D) : const Color(0xFFDC2626),
          'kitchen',
        )
      else if (p.can(OrdersFunctionKeys.overviewOpen))
        (
          'Open value',
          OrdersService.money(total),
          'Unbilled total',
          Icons.currency_rupee_rounded,
          const Color(0xFFD97706),
          'live',
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Quick action strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: () => onOpen('new'),
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                label: const Text('New Order'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => onOpen('kitchen'),
                icon: const Icon(Icons.soup_kitchen_outlined, size: 18),
                label: const Text('Kitchen / KOT'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => onOpen('tables'),
                icon: const Icon(Icons.table_restaurant_outlined, size: 18),
                label: const Text('Tables'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // KPI Grid
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth < 500
                ? (constraints.maxWidth - 10) / 2
                : (constraints.maxWidth - 30) / 4;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final tile in tiles)
                  SizedBox(
                    width: itemWidth,
                    child: Material(
                      color: colors.surfaceContainerLowest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onOpen(tile.$6),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: tile.$5.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      tile.$4,
                                      size: 19,
                                      color: tile.$5,
                                    ),
                                  ),
                                  const Spacer(),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                tile.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tile.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                tile.$3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        // Recent running orders header
        Row(
          children: [
            Icon(Icons.room_service_rounded, size: 19, color: colors.primary),
            const SizedBox(width: 8),
            Text(
              'Recent running orders',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (snapshot.open.isNotEmpty)
              TextButton(
                onPressed: () => onOpen('live'),
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: 6),

        if (snapshot.open.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.room_service_outlined,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No active orders right now',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Start a dine-in or parcel ticket from New Order.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          for (final order in snapshot.open.take(6)) ...[
            Builder(
              builder: (_) {
                final code = OrdersService.shortOrderCode(order);
                final tableName =
                    order['table_name']?.toString() ?? 'Parcel / takeaway';
                final isDineIn = order['table_name'] != null;
                final stage = snapshot.kotStageFor(order);
                final stageColor = _stageColor(colors, stage);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: colors.surfaceContainerLowest,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: 0.55),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onOpen('live'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: stageColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                isDineIn
                                    ? Icons.table_restaurant_rounded
                                    : Icons.takeout_dining_rounded,
                                size: 20,
                                color: stageColor,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        code,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: stageColor.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          stage,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: stageColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tableName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              OrdersService.money(
                                OrdersService.number(order['total_paise']),
                              ),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
      ],
    );
  }
}
