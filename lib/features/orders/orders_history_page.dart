import 'package:flutter/material.dart';

import 'orders_service.dart';

class OrdersHistoryPage extends StatefulWidget {
  const OrdersHistoryPage({
    super.key,
    required this.snapshot,
    required this.service,
  });

  final OrdersSnapshot snapshot;
  final OrdersService service;

  @override
  State<OrdersHistoryPage> createState() => _OrdersHistoryPageState();
}

class _OrdersHistoryPageState extends State<OrdersHistoryPage> {
  String _statusFilter = 'ALL';

  Color _statusColor(ColorScheme colors, String status) => switch (status) {
    'POSTED' => const Color(0xFF15803D),
    'DRAFT' => const Color(0xFFD97706),
    'VOID' => const Color(0xFFDC2626),
    _ => colors.outline,
  };

  Future<void> _inspect(
    BuildContext context,
    Map<String, Object?> row,
  ) async {
    final code = OrdersService.shortOrderCode(row);
    final total = OrdersService.money(
      OrdersService.number(row['total_paise']),
    );
    final p = widget.snapshot.policy;
    final canTimeline = p.can(OrdersFunctionKeys.historyLifecycleTimeline);
    final canReturns =
        p.can(OrdersFunctionKeys.historyReturnsHandoff) &&
        '${row['status'] ?? ''}'.toUpperCase() == 'POSTED';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text('Order $code'),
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
        content: SizedBox(
          width: 450,
          child: FutureBuilder<
            ({
              List<Map<String, Object?>> lines,
              List<Map<String, Object?>> timeline,
            })
          >(
            future: () async {
              final lines = await widget.service.orderLines(
                OrdersService.number(row['sale_id']),
              );
              final timeline = canTimeline
                  ? await widget.service.orderLifecycleTimeline(
                      '${row['sale_uid'] ?? ''}',
                    )
                  : const <Map<String, Object?>>[];
              return (lines: lines, timeline: timeline);
            }(),
            builder: (context, result) {
              if (result.hasError) return Text(result.error.toString());
              if (!result.hasData) {
                return const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final lines = result.requireData.lines;
              final timeline = result.requireData.timeline;
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in lines)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${line['item_name_snapshot']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${OrdersService.quantity(OrdersService.number(line['qty_milli']))} ${line['unit_code_snapshot'] ?? ''}',
                        ),
                        trailing: Text(
                          OrdersService.money(
                            OrdersService.number(line['line_total_paise']),
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (canTimeline && timeline.isNotEmpty) ...[
                      const Divider(),
                      const Text(
                        'Lifecycle Timeline',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      for (final step in timeline)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${step['step_kind']} (${step['state']})'
                            '${'${step['counterparty_ref'] ?? ''}'.isEmpty ? '' : ' · ${step['counterparty_ref']}'}',
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          if (canReturns)
            OutlinedButton.icon(
              onPressed: () async {
                final nav = Navigator.of(ctx);
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final handoff = await widget.service.returnsHandoff(
                    OrdersService.number(row['sale_id']),
                  );
                  nav.pop();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        'Returns handoff ready for $code (${handoff.lines.length} line(s)).',
                      ),
                    ),
                  );
                } catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text('$e')));
                }
              },
              icon: const Icon(Icons.assignment_return_outlined, size: 16),
              label: const Text('Returns Handoff'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final allHistory = widget.snapshot.history;
    final filtered = _statusFilter == 'ALL'
        ? allHistory
        : allHistory
              .where((r) => '${r['status'] ?? ''}'.toUpperCase() == _statusFilter)
              .toList();

    int countStatus(String s) => s == 'ALL'
        ? allHistory.length
        : allHistory
              .where((r) => '${r['status'] ?? ''}'.toUpperCase() == s)
              .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Order History',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (widget.snapshot.policy.can(
              OrdersFunctionKeys.historyReportsHandoff,
            ))
              OutlinedButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    final summary = await widget.service.reportsSummary();
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Orders summary: ${summary['posted_count']} completed (${OrdersService.money(summary['posted_paise'] ?? 0)}) · ${summary['open_count']} open · ${summary['void_count']} void',
                        ),
                      ),
                    );
                  } catch (e) {
                    messenger.showSnackBar(SnackBar(content: Text('$e')));
                  }
                },
                icon: const Icon(Icons.bar_chart_outlined, size: 17),
                label: const Text('Reports'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in const [
                ('ALL', 'All'),
                ('POSTED', 'Completed'),
                ('DRAFT', 'Draft'),
                ('VOID', 'Void'),
              ]) ...[
                ChoiceChip(
                  label: Text('${entry.$2} (${countStatus(entry.$1)})'),
                  selected: _statusFilter == entry.$1,
                  onSelected: (_) => setState(() => _statusFilter = entry.$1),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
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
                Icon(Icons.history_rounded, color: colors.primary),
                const SizedBox(width: 12),
                const Text('No past orders in this filter'),
              ],
            ),
          ),
        for (final row in filtered)
          Builder(
            builder: (_) {
              final code = OrdersService.shortOrderCode(row);
              final status = '${row['status'] ?? ''}'.toUpperCase();
              final statusColor = _statusColor(colors, status);
              final tableLabel = row['table_name']?.toString() ?? 'Parcel';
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
                    onTap: () => _inspect(context, row),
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
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              status == 'POSTED'
                                  ? Icons.check_circle_outline_rounded
                                  : status == 'VOID'
                                  ? Icons.cancel_outlined
                                  : Icons.receipt_long_outlined,
                              color: statusColor,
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
                                        color: statusColor.withValues(
                                          alpha: 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        status,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: statusColor,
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
    );
  }
}
