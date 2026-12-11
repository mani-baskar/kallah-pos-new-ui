import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import 'inventory_service.dart';

/// Stock Balance covering all 6 canonical `inventory.stock_balance.*` functions:
/// open, on_hand_quantity, sale_availability_check, negative_balance_attention,
/// available_to_transfer, and reserved_available_quantity.
class InventoryStockBalancePage extends StatefulWidget {
  const InventoryStockBalancePage({
    super.key,
    required this.snapshot,
    this.service,
    this.onSaved,
    this.onNavigateTab,
  });

  final InventorySnapshot snapshot;
  final InventoryService? service;
  final VoidCallback? onSaved;
  final void Function(String tabId, {int? itemId})? onNavigateTab;

  @override
  State<InventoryStockBalancePage> createState() =>
      _InventoryStockBalancePageState();
}

class _InventoryStockBalancePageState extends State<InventoryStockBalancePage> {
  String _search = '';
  String _filter = 'all';
  bool _compact = false;

  Future<void> _showAvailabilityCheck({required bool forTransfer}) async {
    final svc = widget.service;
    final stocked = widget.snapshot.stocked;
    if (svc == null || stocked.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _AvailabilityCheckDialog(
        forTransfer: forTransfer,
        stocked: stocked,
        service: svc,
      ),
    );
  }

  Future<void> _createReservation() async {
    final svc = widget.service;
    final stocked = widget.snapshot.stocked;
    if (svc == null || stocked.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReservationDialog(stocked: stocked, service: svc),
    );
    if (saved == true && mounted) {
      widget.onSaved?.call();
    }
  }

  Future<void> _updateReservation(String uid, String state) async {
    final svc = widget.service;
    if (svc == null) return;
    try {
      await svc.updateReservationState(recordUid: uid, state: state);
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Reservation update failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = widget.snapshot.policy;
    final canSaleCheck = policy.can(
      InventoryFunctionKeys.balanceSaleAvailability,
    );
    final canTransferCheck = policy.can(
      InventoryFunctionKeys.balanceAvailableToTransfer,
    );
    final canReserve = policy.can(
      InventoryFunctionKeys.balanceReservedAvailable,
    );
    final canNegative = policy.can(
      InventoryFunctionKeys.balanceNegativeAttention,
    );

    final negativeItems = widget.snapshot.negativeStock;
    final activeReservations = widget.snapshot.reservations
        .where((r) => (r['state']?.toString().toUpperCase() ?? '') == 'ACTIVE')
        .toList();

    final products = widget.snapshot.stocked.where((item) {
      final qty = InventoryService.number(item['qty_milli']);
      final level = InventoryService.number(item['reorder_level_milli']);
      final matches =
          '${item['item_code']} ${item['item_name']} ${item['barcode'] ?? ''}'
              .toLowerCase()
              .contains(_search.toLowerCase());
      return matches &&
          (switch (_filter) {
            'negative' => qty < 0,
            'out' => qty <= 0,
            'low' => qty > 0 && level > 0 && qty <= level,
            'available' => qty > 0,
            _ => true,
          });
    }).toList();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canSell = policy.can(InventoryFunctionKeys.productsSellingPrice);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact 40px Search + Reserve button (matching Products & Categories)
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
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
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 36,
                          ),
                          hintText: 'Search stock balance / barcode',
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceContainerLow,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: colors.outlineVariant,
                            ),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.service != null && canReserve) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 40,
                      child: FilledButton.icon(
                        onPressed: _createReservation,
                        icon: const Icon(Icons.lock_clock_outlined, size: 17),
                        label: const Text('Reserve'),
                        style: FilledButton.styleFrom(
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

              // Row 2: Compact Filter Chips (All / In stock / Low / Out / Negative)
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final option in [
                      ('all', 'All'),
                      ('available', 'In stock'),
                      ('low', 'Low'),
                      ('out', 'Out'),
                      if (canNegative)
                        ('negative', 'Negative (${negativeItems.length})'),
                    ]) ...[
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(option.$2),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        side: BorderSide(color: colors.outlineVariant),
                        selected: _filter == option.$1,
                        onSelected: (_) => setState(() => _filter = option.$1),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),

              // Row 3: Quick Check Pills + Frozen Right-Side Compact/Expand Toggle
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          if (widget.service != null && canSaleCheck) ...[
                            _BalanceActionPill(
                              icon: Icons.point_of_sale_outlined,
                              label: 'Sale Availability',
                              onTap: () =>
                                  _showAvailabilityCheck(forTransfer: false),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (widget.service != null && canTransferCheck) ...[
                            _BalanceActionPill(
                              icon: Icons.local_shipping_outlined,
                              label: 'Transfer Check',
                              onTap: () =>
                                  _showAvailabilityCheck(forTransfer: true),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (canReserve && activeReservations.isNotEmpty)
                            _BalanceActionPill(
                              icon: Icons.lock_outline,
                              label: 'Holds (${activeReservations.length})',
                              highlighted: true,
                              onTap: _createReservation,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _compact ? 'Expand cards' : 'Compact list',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      onPressed: () => setState(() => _compact = !_compact),
                      icon: Icon(
                        _compact ? Icons.unfold_more : Icons.unfold_less,
                        size: 21,
                      ),
                    ),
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
              if (canNegative && negativeItems.isNotEmpty) ...[
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  elevation: 0,
                  color: colors.errorContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.report_problem_outlined,
                      color: colors.onErrorContainer,
                    ),
                    title: Text(
                      '${negativeItems.length} item(s) have negative stock balance',
                      style: TextStyle(
                        color: colors.onErrorContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      'Reconcile via physical count or missing purchase receipts.',
                      style: TextStyle(color: colors.onErrorContainer),
                    ),
                    trailing: TextButton(
                      onPressed: () => setState(() => _filter = 'negative'),
                      child: const Text('View'),
                    ),
                  ),
                ),
              ],
              if (products.isEmpty)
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
                        Icons.inventory_2_outlined,
                        size: 42,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 10),
                      const Text('No matching stock in this branch.'),
                    ],
                  ),
                )
              else
                for (final row in products)
                  () {
                    final qty = InventoryService.number(row['qty_milli']);
                    final reserved = InventoryService.number(
                      row['reserved_milli'],
                    );
                    final sellable = qty - reserved;
                    final reorder = InventoryService.number(
                      row['reorder_level_milli'],
                    );
                    final alert = qty <= 0 || (reorder > 0 && qty <= reorder);
                    final statusLabel = qty < 0
                        ? 'Negative'
                        : qty == 0
                        ? 'Out'
                        : alert
                        ? 'Low'
                        : 'Sellable';
                    final statusColor = qty <= 0
                        ? colors.error
                        : alert
                        ? Colors.orange.shade800
                        : const Color(0xFF2E7D32);

                    if (_compact) {
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        elevation: 0,
                        color: colors.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: colors.outlineVariant.withValues(
                              alpha: 0.85,
                            ),
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: EntityImageAvatar(
                            entityKind: 'product',
                            entityUid: '${row['item_uid'] ?? ''}',
                            label: '${row['item_name'] ?? ''}',
                            size: 38,
                            inactive: qty <= 0,
                          ),
                          title: Text(
                            '${row['item_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          subtitle: Text(
                            'On-hand ${InventoryService.quantity(qty)} · Res ${InventoryService.quantity(reserved)} · Min ${InventoryService.quantity(reorder)} ${row['unit_code']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          trailing: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                InventoryService.quantity(sellable),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  color: statusColor,
                                ),
                              ),
                              Text(
                                statusLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      elevation: 0.8,
                      color: colors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: alert
                              ? statusColor.withValues(alpha: 0.35)
                              : colors.outlineVariant.withValues(alpha: 0.85),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(11),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            EntityImageAvatar(
                              entityKind: 'product',
                              entityUid: '${row['item_uid'] ?? ''}',
                              label: '${row['item_name'] ?? ''}',
                              size: 52,
                              inactive: qty <= 0,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${row['item_name']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${row['item_code']} · ${row['unit_code']} · Min ${InventoryService.quantity(reorder)}'
                                    '${canSell ? ' · ${InventoryService.rupees(InventoryService.number(row['selling_price_paise']))}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      _MetricChip(
                                        label:
                                            'On-hand ${InventoryService.quantity(qty)}',
                                      ),
                                      if (reserved > 0)
                                        _MetricChip(
                                          label:
                                              'Reserved ${InventoryService.quantity(reserved)}',
                                          accent: colors.primary,
                                        ),
                                      _MetricChip(
                                        label:
                                            'Sellable ${InventoryService.quantity(sellable)}',
                                        accent: statusColor,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  InventoryService.quantity(sellable),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    color: statusColor,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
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
                                if (qty < 0 && widget.onNavigateTab != null) ...[
                                  const SizedBox(height: 4),
                                  InkWell(
                                    onTap: () => widget.onNavigateTab!(
                                      'count',
                                      itemId: InventoryService.number(
                                        row['item_id'],
                                      ),
                                    ),
                                    child: Text(
                                      'Recount',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.primary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }(),
              if (canReserve && activeReservations.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Active Reservations & Holds (${activeReservations.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                for (final r in activeReservations)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    elevation: 0,
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.lock_outline, color: colors.primary),
                      title: Text(
                        '${r['item_name']} · ${InventoryService.quantity(InventoryService.number(r['qty_milli']))} ${r['unit_code']}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${r['bucket']}'.replaceAll('_', ' '),
                      ),
                      trailing: widget.service == null
                          ? null
                          : Wrap(
                              spacing: 4,
                              children: [
                                TextButton(
                                  onPressed: () => _updateReservation(
                                    '${r['record_uid']}',
                                    'RELEASED',
                                  ),
                                  child: const Text('Release'),
                                ),
                                TextButton(
                                  onPressed: () => _updateReservation(
                                    '${r['record_uid']}',
                                    'CONSUMED',
                                  ),
                                  child: const Text('Consume'),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _BalanceActionPill extends StatelessWidget {
  const _BalanceActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: highlighted
          ? colors.primaryContainer.withValues(alpha: 0.65)
          : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: highlighted ? colors.primary : colors.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: colors.primary),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label, this.accent});

  final String label;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = accent ?? colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _AvailabilityCheckDialog extends StatefulWidget {
  const _AvailabilityCheckDialog({
    required this.forTransfer,
    required this.stocked,
    required this.service,
  });

  final bool forTransfer;
  final List<Map<String, Object?>> stocked;
  final InventoryService service;

  @override
  State<_AvailabilityCheckDialog> createState() =>
      _AvailabilityCheckDialogState();
}

class _AvailabilityCheckDialogState extends State<_AvailabilityCheckDialog> {
  late int _itemId = InventoryService.number(widget.stocked.first['item_id']);
  final _qtyCtrl = TextEditingController(text: '1');
  StockAvailabilityResult? _result;
  String? _error;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _error = null;
      _result = null;
    });
    try {
      final qty = InventoryService.parseMilli(_qtyCtrl.text);
      final res = widget.forTransfer
          ? await widget.service.checkAvailableToTransfer(
              itemId: _itemId,
              requestedQtyMilli: qty,
            )
          : await widget.service.checkSaleAvailability(
              itemId: _itemId,
              requestedQtyMilli: qty,
            );
      if (!mounted) return;
      setState(() => _result = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.forTransfer
          ? 'Available-to-Transfer Check'
          : 'Sale Availability Check',
    ),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _itemId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Product *'),
              items: [
                for (final p in widget.stocked)
                  DropdownMenuItem(
                    value: InventoryService.number(p['item_id']),
                    child: Text(
                      '${p['item_name']} · '
                      'Sellable ${InventoryService.quantity(InventoryService.number(p['sellable_milli']))}',
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _itemId = v);
              },
            ),
            TextField(
              controller: _qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Requested quantity *',
              ),
            ),
            const SizedBox(height: 10),
            if (_result != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _result!.allowed ? 'ALLOWED' : 'BLOCKED',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _result!.allowed
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.error,
                        ),
                      ),
                      Text(_result!.message),
                      Text(
                        'On-hand: ${InventoryService.quantity(_result!.onHandMilli)} · '
                        'Reserved: ${InventoryService.quantity(_result!.reservedMilli)} · '
                        'Sellable: ${InventoryService.quantity(_result!.sellableMilli)} ${_result!.unitCode}',
                      ),
                    ],
                  ),
                ),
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
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      FilledButton(onPressed: _check, child: const Text('Check')),
    ],
  );
}

class _ReservationDialog extends StatefulWidget {
  const _ReservationDialog({required this.stocked, required this.service});

  final List<Map<String, Object?>> stocked;
  final InventoryService service;

  @override
  State<_ReservationDialog> createState() => _ReservationDialogState();
}

class _ReservationDialogState extends State<_ReservationDialog> {
  late int _itemId = InventoryService.number(widget.stocked.first['item_id']);
  String _bucket = 'ORDER_HOLD';
  final _qtyCtrl = TextEditingController(text: '1');
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.createReservation(
        itemId: _itemId,
        bucket: _bucket,
        qtyMilli: InventoryService.parseMilli(_qtyCtrl.text),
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
    title: const Text('Create Stock Reservation'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _itemId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Product *'),
              items: [
                for (final p in widget.stocked)
                  DropdownMenuItem(
                    value: InventoryService.number(p['item_id']),
                    child: Text('${p['item_name']}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _itemId = v);
              },
            ),
            DropdownButtonFormField<String>(
              initialValue: _bucket,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Bucket *'),
              items: const [
                DropdownMenuItem(value: 'ORDER_HOLD', child: Text('Order Hold')),
                DropdownMenuItem(
                  value: 'QUARANTINE',
                  child: Text('Quarantine / Damaged'),
                ),
                DropdownMenuItem(
                  value: 'TRANSFER_LOCK',
                  child: Text('Transfer Lock'),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _bucket = v);
              },
            ),
            TextField(
              controller: _qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Reserved quantity *',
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
        child: Text(_saving ? 'Saving...' : 'Reserve'),
      ),
    ],
  );
}
