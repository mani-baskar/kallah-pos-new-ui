import 'package:flutter/material.dart';

import 'orders_service.dart';

class OrdersLiveOrdersPage extends StatefulWidget {
  const OrdersLiveOrdersPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onEdit,
    required this.onChanged,
  });

  final OrdersSnapshot snapshot;
  final OrdersService service;
  final ValueChanged<Map<String, Object?>> onEdit;
  final VoidCallback onChanged;

  @override
  State<OrdersLiveOrdersPage> createState() => _OrdersLiveOrdersPageState();
}

class _OrdersLiveOrdersPageState extends State<OrdersLiveOrdersPage> {
  final TextEditingController _query = TextEditingController();
  String _channel = 'ALL'; // 'ALL' | 'DINE_IN' | 'PARCEL' | 'DELIVERY'

  OrdersSnapshot get snapshot => widget.snapshot;
  OrdersService get service => widget.service;
  ValueChanged<Map<String, Object?>> get onEdit => widget.onEdit;
  VoidCallback get onChanged => widget.onChanged;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Color _stageColor(ColorScheme colors, String stage) => switch (stage) {
    'PREPARING' => const Color(0xFFD97706),
    'READY' => const Color(0xFF15803D),
    'SERVED' => colors.outline,
    _ => colors.primary,
  };

  Future<void> _showLines(
    BuildContext context,
    Map<String, Object?> order,
  ) async {
    final code = OrdersService.shortOrderCode(order);
    final total = OrdersService.money(
      OrdersService.number(order['total_paise']),
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: service.orderLines(OrdersService.number(order['sale_id'])),
            builder: (context, result) {
              if (result.hasError) return Text(result.error.toString());
              if (!result.hasData) {
                return const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final lines = result.requireData;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Order $code · Items',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        total,
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Theme.of(ctx).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final line = lines[i];
                        final qty = OrdersService.quantity(
                          OrdersService.number(line['qty_milli']),
                        );
                        final unit = '${line['unit_code_snapshot'] ?? ''}';
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${line['item_name_snapshot']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text('$qty $unit'),
                          trailing: Text(
                            OrdersService.money(
                              OrdersService.number(line['line_total_paise']),
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _billing(
    BuildContext context,
    Map<String, Object?> row,
  ) async {
    final code = OrdersService.shortOrderCode(row);
    final okay = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Send $code to Sales & Billing?'),
        content: const Text(
          'The order becomes a held DRAFT bill. Complete payment and stock posting in Sales & Billing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (okay != true || !context.mounted) return;
    try {
      await service.sendToBilling(
        OrdersService.number(row['sale_id']),
        OrdersService.number(row['row_version']),
      );
      onChanged();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sent to Sales & Billing draft list.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canFilter = snapshot.policy.can(
      OrdersFunctionKeys.liveOrdersSearchFilter,
    );
    final q = _query.text.trim().toLowerCase();
    final filteredOpen = snapshot.open.where((row) {
      if (!canFilter) return true;
      if (_channel != 'ALL' && snapshot.fulfillmentModeFor(row) != _channel) {
        return false;
      }
      if (q.isEmpty) return true;
      final code = OrdersService.shortOrderCode(row).toLowerCase();
      final table = (row['table_name']?.toString() ?? 'parcel').toLowerCase();
      final no = '${row['sale_no'] ?? ''}'.toLowerCase();
      return code.contains(q) || table.contains(q) || no.contains(q);
    }).toList(growable: false);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Text(
              'Live Orders',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${filteredOpen.length} open',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (canFilter) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 40,
            child: TextField(
              controller: _query,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search by order code or table...',
                prefixIcon: Icon(Icons.search_rounded, size: 19),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final opt in const [
                  ('ALL', 'All'),
                  ('DINE_IN', 'Dine-in'),
                  ('PARCEL', 'Parcel'),
                  ('DELIVERY', 'Delivery'),
                ]) ...[
                  ChoiceChip(
                    label: Text(opt.$2),
                    selected: _channel == opt.$1,
                    onSelected: (_) => setState(() => _channel = opt.$1),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (filteredOpen.isEmpty)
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
                Icon(Icons.receipt_long_outlined, color: colors.primary),
                const SizedBox(width: 12),
                const Text('No running orders'),
              ],
            ),
          ),
        for (final row in filteredOpen)
          Builder(
            builder: (_) {
              final code = OrdersService.shortOrderCode(row);
              final isDineIn = row['table_name'] != null;
              final tableLabel =
                  row['table_name']?.toString() ?? 'Parcel / takeaway';
              final stage = snapshot.kotStageFor(row);
              final stageColor = _stageColor(colors, stage);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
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
                            color: stageColor,
                            size: 20,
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
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: stageColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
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
                                tableLabel,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          OrdersService.money(
                            OrdersService.number(row['total_paise']),
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _showLines(context, row),
                          icon: const Icon(Icons.visibility_outlined, size: 17),
                          label: const Text('Items'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => onEdit(row),
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text('Edit'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () => _billing(context, row),
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            size: 17,
                          ),
                          label: const Text('Send to Billing'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
