import 'package:flutter/material.dart';

import '../../core/common/print/print_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import 'orders_service.dart';

/// Persistent Kitchen / KOT board backed by `ops_document_steps` (`step_kind='KOT'`)
/// with station routing (`Kitchen`, `Bakery`, `Beverage`) and live stage updates.
class OrdersKitchenPage extends StatefulWidget {
  const OrdersKitchenPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onChanged,
  });

  final OrdersSnapshot snapshot;
  final OrdersService service;
  final VoidCallback onChanged;

  @override
  State<OrdersKitchenPage> createState() => _OrdersKitchenPageState();
}

class _OrdersKitchenPageState extends State<OrdersKitchenPage> {
  String _stageFilter = 'ALL';
  bool _busy = false;

  Future<void> _setStage(
    Map<String, Object?> order,
    String stage, {
    String? station,
  }) async {
    setState(() => _busy = true);
    try {
      await widget.service.updateKotStage(
        saleUid: '${order['sale_uid']}',
        saleNo: '${order['sale_no']}',
        stage: stage,
        station: station ?? widget.snapshot.kotStationFor(order),
      );
      if (mounted) widget.onChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handoff(Map<String, Object?> order) async {
    final code = OrdersService.shortOrderCode(order);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Send $code for billing?'),
        content: const Text(
          'Send this order to Sales & Billing as a held draft bill?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send to Billing'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.sendToBilling(
        OrdersService.number(order['sale_id']),
        OrdersService.number(order['row_version']),
      );
      if (mounted) widget.onChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printOrder(Map<String, Object?> order) async {
    if (_busy) return;
    setState(() => _busy = true);
    Future<void> authorize() async {
      final policy = await widget.service.foundation.loadPolicy();
      if (!policy.can(OrdersFunctionKeys.kitchenGenerateKot)) {
        throw StateError('Kitchen printing access denied');
      }
    }

    try {
      await authorize();
      final lines = await widget.service.orderLines(
        OrdersService.number(order['sale_id']),
      );
      final code = OrdersService.shortOrderCode(order);
      final bytes = await PrintEngine.tablePdf(
        branding: (await BillPrinterConfig.resolveBusinessHeader(widget.service.database)).branding,
        title: 'Kitchen order $code',
        details: [
          'Station ${widget.snapshot.kotStationFor(order)}',
          'Current order copy',
        ],
        headers: ['Item', 'Quantity'],
        rows: [
          for (final line in lines)
            [
              line['item_name_snapshot'].toString(),
              OrdersService.quantity(OrdersService.number(line['qty_milli'])),
            ],
        ],
      );
      await PrintEngine.printPdf(
        bytes: bytes,
        name: 'Kitchen_$code',
        authorize: authorize,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
    final canStage = widget.snapshot.policy.can(
      OrdersFunctionKeys.kitchenStage,
    );
    final canHandoff = widget.snapshot.policy.can(
      OrdersFunctionKeys.liveOrdersHandoff,
    );
    final allOpen = widget.snapshot.open;
    final openOrders = allOpen.where((o) {
      if (_stageFilter == 'ALL') return true;
      return widget.snapshot.kotStageFor(o) == _stageFilter;
    }).toList();

    int countStage(String stage) => stage == 'ALL'
        ? allOpen.length
        : allOpen.where((o) => widget.snapshot.kotStageFor(o) == stage).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          'Kitchen / KOT Display',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final s in const [
                'ALL',
                'NEW',
                'PREPARING',
                'READY',
                'SERVED',
              ]) ...[
                ChoiceChip(
                  label: Text('$s (${countStage(s)})'),
                  selected: _stageFilter == s,
                  onSelected: (_) => setState(() => _stageFilter = s),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (openOrders.isEmpty)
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
                Icon(Icons.soup_kitchen_outlined, color: colors.primary),
                const SizedBox(width: 12),
                const Text('No kitchen tickets in this stage'),
              ],
            ),
          ),
        for (final order in openOrders)
          Builder(
            builder: (_) {
              final code = OrdersService.shortOrderCode(order);
              final stage = widget.snapshot.kotStageFor(order);
              final station = widget.snapshot.kotStationFor(order);
              final stageColor = _stageColor(colors, stage);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: stageColor.withValues(alpha: 0.4),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 5, color: stageColor),
                      Expanded(
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: stageColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.restaurant_rounded,
                              color: stageColor,
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Text(
                                code,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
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
                          subtitle: Text(
                            '${order['table_name'] ?? 'Parcel / takeaway'} · $station',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          children: [
                            const Divider(height: 1),
                            FutureBuilder<List<Map<String, Object?>>>(
                              future: widget.service.orderLines(
                                OrdersService.number(order['sale_id']),
                              ),
                              builder: (context, result) {
                                if (result.hasError) {
                                  return Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text('${result.error}'),
                                  );
                                }
                                if (!result.hasData) {
                                  return const LinearProgressIndicator(
                                    minHeight: 2,
                                  );
                                }
                                return Column(
                                  children: [
                                    for (final line in result.requireData)
                                      ListTile(
                                        dense: true,
                                        leading: Icon(
                                          Icons.soup_kitchen_outlined,
                                          size: 18,
                                          color: stageColor,
                                        ),
                                        title: Text(
                                          '${line['item_name_snapshot']}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        trailing: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors
                                                .surfaceContainerHighest
                                                .withValues(alpha: 0.7),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            '${OrdersService.quantity(OrdersService.number(line['qty_milli']))} '
                                            '${line['unit_code_snapshot']}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (canStage) ...[
                                    if (stage == 'NEW')
                                      OutlinedButton.icon(
                                        onPressed: _busy
                                            ? null
                                            : () =>
                                                  _setStage(order, 'PREPARING'),
                                        icon: const Icon(
                                          Icons.local_fire_department_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('Start Preparing'),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ),
                                    if (stage == 'NEW' || stage == 'PREPARING')
                                      FilledButton.tonalIcon(
                                        onPressed: _busy
                                            ? null
                                            : () => _setStage(order, 'READY'),
                                        icon: const Icon(
                                          Icons.check_circle_outline,
                                          size: 17,
                                        ),
                                        label: const Text('Mark Ready'),
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ),
                                    if (stage == 'READY')
                                      OutlinedButton.icon(
                                        onPressed: _busy
                                            ? null
                                            : () => _setStage(order, 'SERVED'),
                                        icon: const Icon(
                                          Icons.room_service_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('Mark Served'),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ),
                                    PopupMenuButton<String>(
                                      tooltip: 'Route Station',
                                      onSelected: (st) =>
                                          _setStage(order, stage, station: st),
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'Kitchen',
                                          child: Text('Station: Kitchen'),
                                        ),
                                        PopupMenuItem(
                                          value: 'Bakery',
                                          child: Text('Station: Bakery'),
                                        ),
                                        PopupMenuItem(
                                          value: 'Beverage',
                                          child: Text('Station: Beverage'),
                                        ),
                                      ],
                                      child: Chip(
                                        avatar: const Icon(
                                          Icons.route_outlined,
                                          size: 16,
                                        ),
                                        label: Text(station),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ),
                                  ],
                                  if (widget.snapshot.policy.can(
                                    'orders.kitchen.generate_kot',
                                  ))
                                    OutlinedButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _printOrder(order),
                                      icon: const Icon(
                                        Icons.print_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('Print KOT'),
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ),
                                  if (canHandoff)
                                    FilledButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _handoff(order),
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
                            ),
                          ],
                        ),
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
}
