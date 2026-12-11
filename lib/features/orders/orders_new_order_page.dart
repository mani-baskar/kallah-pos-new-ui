import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import 'orders_service.dart';

class OrdersNewOrderPage extends StatefulWidget {
  const OrdersNewOrderPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onSaved,
    required this.onCancelEdit,
    this.editingOrderId,
    this.editingVersion,
    this.editingTableId,
  });

  final OrdersSnapshot snapshot;
  final OrdersService service;
  final int? editingOrderId;
  final int? editingVersion;
  final int? editingTableId;
  final VoidCallback onSaved;
  final VoidCallback onCancelEdit;

  @override
  State<OrdersNewOrderPage> createState() => _OrdersNewOrderPageState();
}

class _OrdersNewOrderPageState extends State<OrdersNewOrderPage> {
  final Map<int, int> _quantities = {};
  final TextEditingController _search = TextEditingController();
  final TextEditingController _instructions = TextEditingController();
  final TextEditingController _deliveryAddress = TextEditingController();
  int? _tableId;
  String _fulfillmentMode = 'PARCEL'; // 'DINE_IN' | 'PARCEL' | 'DELIVERY'
  bool _busy = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _tableId = widget.editingTableId;
    if (_tableId != null) _fulfillmentMode = 'DINE_IN';
    if (widget.editingOrderId != null) _loadExisting();
  }

  Future<void> _loadExisting() async {
    setState(() => _loading = true);
    try {
      final lines = await widget.service.orderLines(widget.editingOrderId!);
      if (!mounted) return;
      setState(() {
        for (final line in lines) {
          final id = OrdersService.number(line['item_id']);
          final quantity = OrdersService.number(line['qty_milli']);
          _quantities[id] = (_quantities[id] ?? 0) + quantity;
        }
      });
    } catch (e) {
      if (mounted) _message(e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _instructions.dispose();
    _deliveryAddress.dispose();
    super.dispose();
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  void _change(int itemId, int deltaMilli) {
    if (!widget.snapshot.policy.can(OrdersFunctionKeys.newOrderSelectProduct)) {
      _message('Product selection is not enabled for your role.');
      return;
    }
    setState(() {
      final value = (_quantities[itemId] ?? 0) + deltaMilli;
      if (value <= 0) {
        _quantities.remove(itemId);
      } else {
        _quantities[itemId] = value;
      }
    });
  }

  Future<void> _save() async {
    if (_quantities.isEmpty) {
      _message('Choose at least one item.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.service.saveOrder(
        items: [
          for (final entry in _quantities.entries)
            OrderItemInput(itemId: entry.key, quantityMilli: entry.value),
        ],
        tableId: _fulfillmentMode == 'DINE_IN' ? _tableId : null,
        orderId: widget.editingOrderId,
        expectedVersion: widget.editingVersion,
        fulfillmentMode: _fulfillmentMode,
        deliveryAddress: _fulfillmentMode == 'DELIVERY'
            ? _deliveryAddress.text.trim()
            : null,
        orderInstructions: _instructions.text.trim().isEmpty
            ? null
            : _instructions.text.trim(),
      );
      if (!mounted) return;
      _message('Running order saved locally.');
      widget.onSaved();
    } catch (e) {
      if (mounted) _message(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final availableTables = widget.snapshot.tables
        .where(
          (table) =>
              table['status'] == 'ACTIVE' &&
              (table['open_sale_id'] == null ||
                  table['resource_id'] == widget.editingTableId),
        )
        .toList();
    final searchText = _search.text.trim().toLowerCase();
    final products = widget.snapshot.products
        .where(
          (product) =>
              searchText.isEmpty ||
              product['item_name'].toString().toLowerCase().contains(
                searchText,
              ) ||
              product['item_code'].toString().toLowerCase().contains(
                searchText,
              ),
        )
        .toList();

    var total = 0;
    var totalUnits = 0;
    for (final item in widget.snapshot.products) {
      final qtyMilli = _quantities[OrdersService.number(item['item_id'])] ?? 0;
      if (qtyMilli > 0) {
        total +=
            ((OrdersService.number(item['selling_price_paise']) * qtyMilli) +
                500) ~/
            1000;
        totalUnits += qtyMilli;
      }
    }

    return Column(
      children: [
        // Top controls: Table selector chips + search
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.editingOrderId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Editing Order O${widget.editingOrderId!.toString().padLeft(4, '0')}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _busy ? null : widget.onCancelEdit,
                        child: const Text('Cancel edit'),
                      ),
                    ],
                  ),
                ),

              // Horizontal Table / Parcel / Delivery pills
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      avatar: Icon(
                        Icons.takeout_dining_outlined,
                        size: 16,
                        color: _fulfillmentMode == 'PARCEL'
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                      label: const Text('Parcel'),
                      selected: _fulfillmentMode == 'PARCEL',
                      onSelected: _busy
                          ? null
                          : (_) => setState(() {
                              _tableId = null;
                              _fulfillmentMode = 'PARCEL';
                            }),
                    ),
                    if (widget.snapshot.policy.can(
                      OrdersFunctionKeys.newOrderDeliveryFulfillment,
                    )) ...[
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.delivery_dining_outlined,
                          size: 16,
                          color: _fulfillmentMode == 'DELIVERY'
                              ? colors.onPrimaryContainer
                              : colors.primary,
                        ),
                        label: const Text('Delivery'),
                        selected: _fulfillmentMode == 'DELIVERY',
                        onSelected: _busy
                            ? null
                            : (_) => setState(() {
                                _tableId = null;
                                _fulfillmentMode = 'DELIVERY';
                              }),
                      ),
                    ],
                    if (widget.snapshot.policy.can(
                      OrdersFunctionKeys.newOrderSelectTable,
                    ))
                      for (final table in availableTables) ...[
                        const SizedBox(width: 8),
                        Builder(
                          builder: (_) {
                            final id = OrdersService.number(
                              table['resource_id'],
                            );
                            final selected =
                                _fulfillmentMode == 'DINE_IN' && _tableId == id;
                            return ChoiceChip(
                              avatar: Icon(
                                Icons.table_restaurant_outlined,
                                size: 16,
                                color: selected
                                    ? colors.onPrimaryContainer
                                    : const Color(0xFF15803D),
                              ),
                              label: Text(
                                '${table['resource_name']} (${OrdersService.tableCapacity(table)})',
                              ),
                              selected: selected,
                              onSelected: _busy
                                  ? null
                                  : (_) => setState(() {
                                      _tableId = id;
                                      _fulfillmentMode = 'DINE_IN';
                                    }),
                            );
                          },
                        ),
                      ],
                  ],
                ),
              ),
              if (_fulfillmentMode == 'DELIVERY' &&
                  widget.snapshot.policy.can(
                    OrdersFunctionKeys.newOrderDeliveryFulfillment,
                  )) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 40,
                  child: TextField(
                    controller: _deliveryAddress,
                    decoration: const InputDecoration(
                      hintText: 'Delivery address / phone note...',
                      prefixIcon: Icon(Icons.location_on_outlined, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
              if (widget.snapshot.policy.can(
                OrdersFunctionKeys.newOrderItemInstructions,
              )) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 40,
                  child: TextField(
                    controller: _instructions,
                    decoration: const InputDecoration(
                      hintText: 'Kitchen / item instructions (optional)...',
                      prefixIcon: Icon(Icons.edit_note_outlined, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),

              // Compact Search field
              SizedBox(
                height: 42,
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search products by name or code...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                          ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    filled: true,
                    fillColor: colors.surfaceContainerLowest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),

        // Product catalog grid
        Expanded(
          child: products.isEmpty
              ? Center(
                  child: Text(
                    'No matching products',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 700
                        ? 4
                        : constraints.maxWidth >= 480
                        ? 3
                        : 2;
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.78,
                      ),
                      itemCount: products.length,
                      itemBuilder: (context, index) {
                        final product = products[index];
                        final itemId = OrdersService.number(product['item_id']);
                        final qtyMilli = _quantities[itemId] ?? 0;
                        final selected = qtyMilli > 0;
                        final price = OrdersService.money(
                          OrdersService.number(product['selling_price_paise']),
                        );
                        final unit = '${product['unit_code'] ?? ''}';
                        return Material(
                          color: colors.surfaceContainerLowest,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: selected
                                  ? colors.primary
                                  : colors.outlineVariant.withValues(
                                      alpha: 0.55,
                                    ),
                              width: selected ? 1.8 : 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _busy ? null : () => _change(itemId, 1000),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: EntityImageAvatar(
                                            entityKind: 'product',
                                            entityUid:
                                                '${product['item_uid'] ?? ''}',
                                            label:
                                                '${product['item_name'] ?? ''} ${product['category_name'] ?? ''}',
                                            size: 96,
                                          ),
                                        ),
                                        if (selected)
                                          Positioned(
                                            top: 6,
                                            right: 6,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: colors.primary,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                OrdersService.quantity(
                                                  qtyMilli,
                                                ),
                                                style: TextStyle(
                                                  color: colors.onPrimary,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${product['item_name']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '$price / $unit',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      _QtyStepBtn(
                                        icon: Icons.remove_rounded,
                                        tooltip: 'Remove one',
                                        enabled: !_busy && qtyMilli > 0,
                                        onTap: () => _change(itemId, -1000),
                                      ),
                                      Text(
                                        OrdersService.quantity(qtyMilli),
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                              color: selected
                                                  ? colors.primary
                                                  : colors.onSurfaceVariant,
                                            ),
                                      ),
                                      _QtyStepBtn(
                                        icon: Icons.add_rounded,
                                        tooltip: 'Add one',
                                        enabled: !_busy,
                                        highlighted: true,
                                        onTap: () => _change(itemId, 1000),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),

        // Sticky bottom Order Summary Bar
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${_quantities.length} item${_quantities.length == 1 ? '' : 's'} · ${OrdersService.quantity(totalUnits)} qty',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      OrdersService.money(total),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _busy || _loading ? null : _save,
                icon: const Icon(Icons.save_rounded, size: 18),
                label: Text(
                  widget.editingOrderId == null
                      ? 'Save Open Order'
                      : 'Update Order',
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QtyStepBtn extends StatelessWidget {
  const _QtyStepBtn({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: highlighted && enabled
            ? colors.primary.withValues(alpha: 0.14)
            : colors.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 32,
            height: 30,
            child: Icon(
              icon,
              size: 18,
              color: !enabled
                  ? colors.onSurfaceVariant.withValues(alpha: 0.35)
                  : highlighted
                  ? colors.primary
                  : colors.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
