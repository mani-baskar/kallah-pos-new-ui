import 'package:flutter/material.dart';

import 'orders_service.dart';

class OrdersTablesPage extends StatefulWidget {
  const OrdersTablesPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onChanged,
  });

  final OrdersSnapshot snapshot;
  final OrdersService service;
  final VoidCallback onChanged;

  @override
  State<OrdersTablesPage> createState() => _OrdersTablesPageState();
}

class _OrdersTablesPageState extends State<OrdersTablesPage> {
  String _selectedArea = 'ALL';

  Future<void> _edit(
    BuildContext context, [
    Map<String, Object?>? table,
  ]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TableDialog(table: table, service: widget.service),
    );
    if (saved == true) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canManage = widget.snapshot.policy.can(
      OrdersFunctionKeys.tablesManage,
    );
    final canFloorPlan = widget.snapshot.policy.can(
      OrdersFunctionKeys.tablesFloorPlan,
    );
    final canReserve = widget.snapshot.policy.can(
      OrdersFunctionKeys.tablesReservations,
    );
    final areas = <String>{
      for (final t in widget.snapshot.tables) OrdersService.tableArea(t),
    }.toList()..sort();

    final visibleTables = _selectedArea == 'ALL'
        ? widget.snapshot.tables
        : widget.snapshot.tables
              .where((t) => OrdersService.tableArea(t) == _selectedArea)
              .toList();

    final occupied = widget.snapshot.occupiedTables;
    final free = (widget.snapshot.activeTables - occupied).clamp(0, 999999);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Header + Add Table button
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tables & Seating',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '$free free · $occupied occupied',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (canManage)
              FilledButton.icon(
                onPressed: () => _edit(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Table'),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Area / Floor Plan filter chips (`orders.tables.floor_plan`)
        if (canFloorPlan && areas.length > 1) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('All (${widget.snapshot.tables.length})'),
                  selected: _selectedArea == 'ALL',
                  onSelected: (_) => setState(() => _selectedArea = 'ALL'),
                ),
                for (final area in areas) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(area),
                    selected: _selectedArea == area,
                    onSelected: (_) => setState(() => _selectedArea = area),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (visibleTables.isEmpty)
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
                Icon(Icons.table_restaurant_outlined, color: colors.primary),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'No tables configured. Parcel orders work without tables.',
                  ),
                ),
              ],
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 700 ? 3 : 2;
              final width = (constraints.maxWidth - (cols - 1) * 10) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final table in visibleTables)
                    Builder(
                      builder: (_) {
                        final isInactive = table['status'] == 'INACTIVE';
                        final isOccupied = table['open_sale_id'] != null;
                        final statusLabel = isInactive
                            ? 'Inactive'
                            : isOccupied
                            ? 'Occupied'
                            : 'Free';
                        final statusColor = isInactive
                            ? colors.outline
                            : isOccupied
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF15803D);
                        final area = OrdersService.tableArea(table);
                        final seats = OrdersService.tableCapacity(table);
                        return SizedBox(
                          width: width,
                          child: Material(
                            color: colors.surfaceContainerLowest,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: isOccupied
                                    ? statusColor.withValues(alpha: 0.45)
                                    : colors.outlineVariant.withValues(
                                        alpha: 0.6,
                                      ),
                                width: isOccupied ? 1.4 : 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: canManage
                                  ? () => _edit(context, table)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: statusColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Icon(
                                            isOccupied
                                                ? Icons.event_seat_rounded
                                                : Icons.event_seat_outlined,
                                            color: statusColor,
                                            size: 20,
                                          ),
                                        ),
                                        const Spacer(),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: statusColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Text(
                                            statusLabel,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: statusColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      '${table['resource_name']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${table['resource_code']} · $area',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.people_outline_rounded,
                                          size: 15,
                                          color: colors.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '$seats seats',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                        const Spacer(),
                                        if (canManage)
                                          Icon(
                                            Icons.edit_outlined,
                                            size: 16,
                                            color: colors.onSurfaceVariant,
                                          ),
                                      ],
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
            },
          ),
        if (canReserve) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                'Table Reservations (${widget.snapshot.reservations.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              if (widget.snapshot.tables.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () async {
                    final activeTables = widget.snapshot.tables
                        .where((t) => t['status'] == 'ACTIVE')
                        .toList();
                    if (activeTables.isEmpty) return;
                    final firstId = OrdersService.number(
                      activeTables.first['resource_id'],
                    );
                    final guest = await showDialog<String>(
                      context: context,
                      builder: (_) => const _NewTableReservationDialog(),
                    );
                    if (guest != null && guest.isNotEmpty && context.mounted) {
                      try {
                        await widget.service.saveTableReservation(
                          tableId: firstId,
                          guestName: guest,
                          partySize: 2,
                          reservedForMs:
                              DateTime.now().toUtc().millisecondsSinceEpoch +
                              3600000,
                        );
                        widget.onChanged();
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$e')),
                          );
                        }
                      }
                    }
                  },
                  icon: const Icon(Icons.event_available_outlined, size: 16),
                  label: const Text('Reserve'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (widget.snapshot.reservations.isEmpty)
            Text(
              'No active reservations.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else
            for (final res in widget.snapshot.reservations)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  title: Text(
                    '${res['counterparty_ref']} (${res['document_no']})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('State: ${res['state']}'),
                  trailing: TextButton(
                    onPressed: () async {
                      await widget.service.updateTableReservationState(
                        reservationUid: '${res['record_uid']}',
                        nextState: 'CANCELLED',
                      );
                      widget.onChanged();
                    },
                    child: const Text('Cancel'),
                  ),
                ),
              ),
        ],
      ],
    );
  }
}

class _TableDialog extends StatefulWidget {
  const _TableDialog({required this.table, required this.service});
  final Map<String, Object?>? table;
  final OrdersService service;

  @override
  State<_TableDialog> createState() => _TableDialogState();
}

class _TableDialogState extends State<_TableDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.table?['resource_name']?.toString() ?? '',
  );
  late final TextEditingController _area = TextEditingController(
    text: widget.table == null ? 'Main' : OrdersService.tableArea(widget.table!),
  );
  late final TextEditingController _capacity = TextEditingController(
    text: widget.table == null
        ? '4'
        : OrdersService.tableCapacity(widget.table!).toString(),
  );
  late bool _active = widget.table?['status'] != 'INACTIVE';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _area.dispose();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveTable(
        tableId: widget.table?['resource_id'] as int?,
        code: widget.table?['resource_code']?.toString() ?? '',
        name: _name.text,
        area: _area.text,
        capacity: int.tryParse(_capacity.text.trim()) ?? 4,
        active: _active,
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
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.table == null ? 'Add Table' : 'Edit Table'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Table name * (e.g. Table 1)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _area,
              decoration: const InputDecoration(
                labelText: 'Area / floor (e.g. Main, AC Hall)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Seats'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active table'),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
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
        child: Text(_saving ? 'Saving...' : 'Save'),
      ),
    ],
  );
}

class _NewTableReservationDialog extends StatefulWidget {
  const _NewTableReservationDialog();

  @override
  State<_NewTableReservationDialog> createState() =>
      _NewTableReservationDialogState();
}

class _NewTableReservationDialogState
    extends State<_NewTableReservationDialog> {
  final TextEditingController _guestCtrl = TextEditingController();

  @override
  void dispose() {
    _guestCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New Table Reservation'),
    content: TextField(
      controller: _guestCtrl,
      autofocus: true,
      onSubmitted: (v) => Navigator.pop(context, v.trim()),
      decoration: const InputDecoration(
        labelText: 'Guest name *',
        border: OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _guestCtrl.text.trim()),
        child: const Text('Reserve'),
      ),
    ],
  );
}
