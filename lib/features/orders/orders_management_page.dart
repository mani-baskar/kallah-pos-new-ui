import 'package:flutter/material.dart';

import 'orders_service.dart';

/// Complete Order Management: Table Transfer, Merge Open Orders, and Audited Cancel.
class OrdersManagementPage extends StatefulWidget {
  const OrdersManagementPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onChanged,
  });

  final OrdersSnapshot snapshot;
  final OrdersService service;
  final VoidCallback onChanged;

  @override
  State<OrdersManagementPage> createState() => _OrdersManagementPageState();
}

class _OrdersManagementPageState extends State<OrdersManagementPage> {
  bool _busy = false;

  Future<void> _transfer(Map<String, Object?> order) async {
    final options = widget.snapshot.tables
        .where(
          (table) =>
              table['status'] == 'ACTIVE' &&
              (table['open_sale_id'] == null ||
                  table['resource_id'] == order['resource_id']),
        )
        .toList();
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Transfer / unassign table'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, -1),
            child: const Text('Parcel / no table'),
          ),
          for (final table in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(
                ctx,
                OrdersService.number(table['resource_id']),
              ),
              child: Text(
                '${table['resource_name']} • ${OrdersService.tableArea(table)}',
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.transferOrder(
        orderId: OrdersService.number(order['sale_id']),
        expectedVersion: OrdersService.number(order['row_version']),
        tableId: selected == -1 ? null : selected,
      );
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Table transfer saved & queued for sync.'),
          ),
        );
      }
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

  Future<void> _merge(Map<String, Object?> sourceOrder) async {
    final srcId = OrdersService.number(sourceOrder['sale_id']);
    final srcCode = OrdersService.shortOrderCode(sourceOrder);
    final targets = widget.snapshot.open
        .where((o) => OrdersService.number(o['sale_id']) != srcId)
        .toList();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Need at least two open orders to merge.'),
        ),
      );
      return;
    }
    final targetId = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Merge $srcCode into...'),
        children: [
          for (final t in targets)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.pop(ctx, OrdersService.number(t['sale_id'])),
              child: Text(
                '${OrdersService.shortOrderCode(t)} · ${t['table_name'] ?? 'Parcel'} '
                '(${OrdersService.money(OrdersService.number(t['total_paise']))})',
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (targetId == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.mergeOrders(
        sourceOrderId: srcId,
        targetOrderId: targetId,
      );
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Orders merged atomically with audit log.'),
          ),
        );
      }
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

  Future<void> _cancel(Map<String, Object?> order) async {
    final code = OrdersService.shortOrderCode(order);
    final done = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _CancelOrderDialog(order: order, service: widget.service),
    );
    if (done == true && mounted) {
      widget.onChanged();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$code cancelled with audit reason.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = widget.snapshot.policy;
    final canTransfer = p.can(OrdersFunctionKeys.mgmtTransfer);
    final canMerge = p.can(OrdersFunctionKeys.mgmtMerge);
    final canCancel = p.can(OrdersFunctionKeys.mgmtCancel);
    final canAssignWaiter = p.can(OrdersFunctionKeys.mgmtWaiterAssignment);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          'Order Management',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Transfer running orders between tables, merge open orders, or cancel with an audit reason.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        if (widget.snapshot.open.isEmpty)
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
                Icon(Icons.swap_horiz_rounded, color: colors.primary),
                const SizedBox(width: 12),
                const Text('No open orders to manage'),
              ],
            ),
          ),
        for (final order in widget.snapshot.open)
          Builder(
            builder: (_) {
              final code = OrdersService.shortOrderCode(order);
              final tableLabel =
                  order['table_name']?.toString() ?? 'Parcel / takeaway';
              final isDineIn = order['table_name'] != null;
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
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            isDineIn
                                ? Icons.table_restaurant_rounded
                                : Icons.takeout_dining_rounded,
                            color: colors.primary,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                code,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                widget.snapshot.waiterFor(order).isEmpty
                                    ? tableLabel
                                    : '$tableLabel · Waiter: ${widget.snapshot.waiterFor(order)}',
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
                        if (canAssignWaiter)
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () async {
                                    final messenger = ScaffoldMessenger.of(
                                      context,
                                    );
                                    final name = await showDialog<String>(
                                      context: context,
                                      builder: (_) => _AssignWaiterDialog(
                                        code: code,
                                        initialName: widget.snapshot.waiterFor(
                                          order,
                                        ),
                                      ),
                                    );
                                    if (name != null &&
                                        name.isNotEmpty &&
                                        mounted) {
                                      setState(() => _busy = true);
                                      try {
                                        await widget.service.assignWaiter(
                                          orderId: OrdersService.number(
                                            order['sale_id'],
                                          ),
                                          waiterName: name,
                                        );
                                        widget.onChanged();
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            SnackBar(content: Text('$e')),
                                          );
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() => _busy = false);
                                        }
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.person_outline, size: 17),
                            label: const Text('Assign Waiter'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        if (canTransfer)
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _transfer(order),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                            label: const Text('Transfer Table'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        if (canMerge && widget.snapshot.open.length >= 2)
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _merge(order),
                            icon: const Icon(Icons.merge_type_rounded, size: 17),
                            label: const Text('Merge'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        if (canCancel)
                          TextButton.icon(
                            onPressed: _busy ? null : () => _cancel(order),
                            icon: Icon(
                              Icons.cancel_outlined,
                              size: 17,
                              color: colors.error,
                            ),
                            label: Text(
                              'Cancel Order',
                              style: TextStyle(color: colors.error),
                            ),
                            style: TextButton.styleFrom(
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

class _CancelOrderDialog extends StatefulWidget {
  const _CancelOrderDialog({required this.order, required this.service});
  final Map<String, Object?> order;
  final OrdersService service;

  @override
  State<_CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends State<_CancelOrderDialog> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.cancelOrder(
        orderId: OrdersService.number(widget.order['sale_id']),
        reason: _reason.text,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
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
  Widget build(BuildContext context) {
    final code = OrdersService.shortOrderCode(widget.order);
    return AlertDialog(
      title: Text('Cancel $code?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _reason,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Cancellation reason *',
              hintText: 'e.g. Customer changed order',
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
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Keep Order'),
        ),
        FilledButton(
          onPressed: _saving ? null : _confirm,
          child: Text(_saving ? 'Cancelling...' : 'Confirm Cancel'),
        ),
      ],
    );
  }
}

class _AssignWaiterDialog extends StatefulWidget {
  const _AssignWaiterDialog({required this.code, required this.initialName});

  final String code;
  final String initialName;

  @override
  State<_AssignWaiterDialog> createState() => _AssignWaiterDialogState();
}

class _AssignWaiterDialogState extends State<_AssignWaiterDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Assign Waiter · ${widget.code}'),
    content: TextField(
      controller: _ctrl,
      autofocus: true,
      onSubmitted: (v) => Navigator.pop(context, v.trim()),
      decoration: const InputDecoration(
        labelText: 'Waiter / Server Name *',
        border: OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
        child: const Text('Assign'),
      ),
    ],
  );
}
