import '../../core/common/module_foundation/module_foundation.dart';
import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import 'inventory_service.dart';

/// Stock Ledger covering all 9 canonical `inventory.stock_ledger.*` functions:
/// recent_movements (with pagination beyond 200), record_sale_post,
/// record_purchase_receipt, record_sale_return, record_purchase_return,
/// record_transfer_out, record_transfer_in, open_source_document, and
/// idempotent_posting.
class InventoryStockLedgerPage extends StatefulWidget {
  const InventoryStockLedgerPage({
    super.key,
    required this.snapshot,
    this.service,
    this.onSaved,
  });

  final InventorySnapshot snapshot;
  final InventoryService? service;
  final VoidCallback? onSaved;

  @override
  State<InventoryStockLedgerPage> createState() =>
      _InventoryStockLedgerPageState();
}

class _InventoryStockLedgerPageState extends State<InventoryStockLedgerPage> {
  String _reason = 'ALL';
  int? _itemIdFilter;
  bool _compact = false;
  int _offset = 0;
  static const _pageSize = 50;
  LedgerPageResult? _paged;
  bool _loadingPage = false;

  Future<void> _fetchPage({int offset = 0}) async {
    final svc = widget.service;
    if (svc == null) return;
    setState(() => _loadingPage = true);
    try {
      final page = await svc.loadLedgerPage(
        reason: _reason,
        itemId: _itemIdFilter,
        limit: _pageSize,
        offset: offset,
      );
      if (mounted) {
        setState(() {
          _paged = page;
          _offset = offset;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ledger load failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingPage = false);
    }
  }

  Future<void> _openSourceDetail(String movementUid) async {
    final svc = widget.service;
    if (svc == null) return;
    try {
      final detail = await svc.loadMovementSourceDocument(movementUid);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Source Document · ${detail.sourceType}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Product: ${detail.movement['item_name']} (${detail.movement['item_code']})',
                  ),
                  Text('Summary: ${ModuleFoundation.displayReference(detail.sourceSummary, fallback: 'Stock movement')}'),
                  if (detail.documentHeader != null) ...[
                    const Divider(),
                    Text(
                      'Document: ${ModuleFoundation.documentLabel(detail.documentHeader!)}',
                      style: Theme.of(dialog).textTheme.bodySmall,
                    ),
                  ],
                  if (detail.costEntries.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Stock Cost Breakdown:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final c in detail.costEntries)
                      Text(
                        '· Qty ${InventoryService.quantity(InventoryService.number(c['qty_delta_milli']))}'
                        ' · Value ${InventoryService.rupees(InventoryService.number(c['value_delta_paise']))}',
                      ),
                  ],
                  if (detail.auditEvents.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Activity History:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final a in detail.auditEvents.take(5))
                      Text('· ${a['action']}'.replaceAll('_', ' ')),
                  ],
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open source document: $e')),
      );
    }
  }

  Future<void> _showPostMovementDialog() async {
    final svc = widget.service;
    final stocked = widget.snapshot.stocked;
    final policy = widget.snapshot.policy;
    if (svc == null || stocked.isEmpty) return;

    final allowedKinds = <(String, String)>[
      if (policy.can(InventoryFunctionKeys.ledgerRecordPurchaseReceipt))
        ('PURCHASE', 'Purchase Receipt (+)'),
      if (policy.can(InventoryFunctionKeys.ledgerRecordSalePost))
        ('SALE', 'Sale Post (-)'),
      if (policy.can(InventoryFunctionKeys.ledgerRecordSaleReturn))
        ('SALE_RETURN', 'Sale Return (+)'),
      if (policy.can(InventoryFunctionKeys.ledgerRecordPurchaseReturn))
        ('PURCHASE_RETURN', 'Purchase Return (-)'),
      if (policy.can(InventoryFunctionKeys.ledgerRecordTransferOut))
        ('TRANSFER_OUT', 'Branch Transfer Out (-)'),
      if (policy.can(InventoryFunctionKeys.ledgerRecordTransferIn))
        ('TRANSFER_IN', 'Branch Transfer In (+)'),
    ];
    if (allowedKinds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No ledger posting actions permitted.')),
      );
      return;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PostMovementDialog(
        allowedKinds: allowedKinds,
        stocked: stocked,
        service: svc,
      ),
    );
    if (saved == true && mounted) {
      setState(() => _paged = null);
      widget.onSaved?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = widget.snapshot.policy;
    final canOpenSource = policy.can(
      InventoryFunctionKeys.ledgerOpenSourceDocument,
    );
    final canPostAny = policy.can(InventoryFunctionKeys.ledgerRecordSalePost) ||
        policy.can(InventoryFunctionKeys.ledgerRecordPurchaseReceipt) ||
        policy.can(InventoryFunctionKeys.ledgerRecordSaleReturn) ||
        policy.can(InventoryFunctionKeys.ledgerRecordPurchaseReturn) ||
        policy.can(InventoryFunctionKeys.ledgerRecordTransferOut) ||
        policy.can(InventoryFunctionKeys.ledgerRecordTransferIn);

    final records = _paged != null
        ? _paged!.rows
        : widget.snapshot.movements.where((row) {
            if (_itemIdFilter != null &&
                InventoryService.number(row['item_id']) != _itemIdFilter) {
              return false;
            }
            if (_reason == 'ALL') return true;
            if (_reason == 'TRANSFER_OUT' || _reason == 'TRANSFER_IN') {
              return (row['notes']?.toString() ?? '').startsWith('[$_reason]');
            }
            return row['reason'] == _reason;
          }).toList();

    final totalCount = _paged?.totalCount ?? widget.snapshot.totalMovementCount;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact Product Filter + Post Movement button (40px height)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: _itemIdFilter,
                          isExpanded: true,
                          isDense: true,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(
                                'All products ($totalCount entries)',
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            for (final p in widget.snapshot.stocked)
                              DropdownMenuItem<int?>(
                                value: InventoryService.number(p['item_id']),
                                child: Text(
                                  '${p['item_name']} (${p['item_code']})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (id) {
                            setState(() {
                              _itemIdFilter = id;
                              _offset = 0;
                            });
                            if (widget.service != null) _fetchPage(offset: 0);
                          },
                        ),
                      ),
                    ),
                  ),
                  if (widget.service != null && canPostAny) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 40,
                      child: FilledButton.icon(
                        onPressed: widget.snapshot.stocked.isEmpty
                            ? null
                            : _showPostMovementDialog,
                        icon: const Icon(Icons.add, size: 17),
                        label: const Text('Post'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              // Row 2: Movement Type Pills + Frozen Right-Side Compact/Expand Toggle
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final opt in const [
                            ('ALL', 'All'),
                            ('OPENING', 'Opening'),
                            ('PURCHASE', 'Purchase'),
                            ('SALE', 'Sale'),
                            ('ADJUSTMENT', 'Adjustment'),
                            ('SALE_RETURN', 'Sale Return'),
                            ('PURCHASE_RETURN', 'Purchase Return'),
                            ('TRANSFER_OUT', 'Transfer Out'),
                            ('TRANSFER_IN', 'Transfer In'),
                          ]) ...[
                            Material(
                              color: _reason == opt.$1
                                  ? colors.primary
                                  : colors.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                                side: BorderSide(
                                  color: _reason == opt.$1
                                      ? colors.primary
                                      : colors.outlineVariant,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () {
                                  setState(() {
                                    _reason = opt.$1;
                                    _offset = 0;
                                  });
                                  if (widget.service != null) {
                                    _fetchPage(offset: 0);
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  child: Center(
                                    child: Text(
                                      opt.$2,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: _reason == opt.$1
                                            ? colors.onPrimary
                                            : colors.onSurface,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _compact ? 'Expand entries' : 'Compact list',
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
        if (_loadingPage) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: records.isEmpty
              ? Center(
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.all(14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer.withValues(alpha: 0.22),
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.history_outlined,
                          size: 42,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 10),
                        const Text('No stock movements for this filter.'),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
                  itemCount: records.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(height: _compact ? 6 : 8),
                  itemBuilder: (context, index) {
                    final row = records[index];
                    final delta = InventoryService.number(
                      row['qty_delta_milli'],
                    );
                    final isPositive = delta >= 0;
                    final accent = isPositive
                        ? const Color(0xFF2E7D32)
                        : colors.error;
                    final date = DateTime.fromMillisecondsSinceEpoch(
                      InventoryService.number(row['movement_at_ms']),
                    );
                    String two(int n) => n.toString().padLeft(2, '0');
                    final dateText =
                        '${two(date.day)}/${two(date.month)}/${date.year}'
                        ' ${two(date.hour)}:${two(date.minute)}';
                    return Card(
                      margin: EdgeInsets.zero,
                      elevation: _compact ? 0 : 0.8,
                      color: _compact
                          ? colors.surfaceContainerLow
                          : colors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          _compact ? 12 : 14,
                        ),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.85),
                        ),
                      ),
                      child: ListTile(
                        dense: _compact,
                        visualDensity: _compact
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: _compact ? 2 : 6,
                        ),
                        onTap: (canOpenSource && widget.service != null)
                            ? () => _openSourceDetail('${row['movement_uid']}')
                            : null,
                        leading: SizedBox(
                          width: _compact ? 40 : 48,
                          height: _compact ? 40 : 48,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              EntityImageAvatar(
                                entityKind: 'product',
                                entityUid: '${row['item_uid'] ?? ''}',
                                label:
                                    '${row['item_name'] ?? ''} ${row['category_name'] ?? ''}',
                                size: _compact ? 38 : 46,
                              ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: Container(
                                  width: 18,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: accent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: colors.surface,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Icon(
                                    isPositive ? Icons.add : Icons.remove,
                                    size: 11,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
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
                          () {
                            final cat =
                                '${row['category_name'] ?? ''}'.trim();
                            final catPrefix =
                                cat.isEmpty ? '' : '$cat · ';
                            if (_compact) {
                              return '$catPrefix${row['reason']} · $dateText';
                            }
                            return '$catPrefix${row['reason']} · $dateText'
                                '${row['notes'] == null ? '' : '\n${row['notes']}'}';
                          }(),
                          maxLines: _compact ? 1 : 2,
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
                              '${delta > 0 ? '+' : ''}${InventoryService.quantity(delta)} ${row['unit_code']}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                            if (canOpenSource && widget.service != null)
                              Text(
                                'Source →',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (widget.service != null && totalCount > _pageSize)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                OutlinedButton(
                  onPressed: _offset > 0 && !_loadingPage
                      ? () => _fetchPage(
                            offset: (_offset - _pageSize).clamp(0, totalCount),
                          )
                      : null,
                  child: const Text('Previous'),
                ),
                Text(
                  'Showing ${_offset + 1}–${(_offset + records.length).clamp(0, totalCount)} of $totalCount',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                OutlinedButton(
                  onPressed: (_offset + _pageSize < totalCount) && !_loadingPage
                      ? () => _fetchPage(offset: _offset + _pageSize)
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PostMovementDialog extends StatefulWidget {
  const _PostMovementDialog({
    required this.allowedKinds,
    required this.stocked,
    required this.service,
  });

  final List<(String, String)> allowedKinds;
  final List<Map<String, Object?>> stocked;
  final InventoryService service;

  @override
  State<_PostMovementDialog> createState() => _PostMovementDialogState();
}

class _PostMovementDialogState extends State<_PostMovementDialog> {
  late String _kind = widget.allowedKinds.first.$1;
  late int _itemId = InventoryService.number(widget.stocked.first['item_id']);
  final _qtyCtrl = TextEditingController(text: '1');
  final _costCtrl = TextEditingController(text: '0.00');
  final _peerCtrl = TextEditingController(text: 'BR-2');
  final _notesCtrl = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _costCtrl.dispose();
    _peerCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final qty = InventoryService.parseMilli(_qtyCtrl.text);
      final note = _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim();
      switch (_kind) {
        case 'PURCHASE':
          await widget.service.recordPurchaseReceipt(
            itemId: _itemId,
            qtyMilli: qty,
            unitCostPaise: InventoryService.parsePaise(
              _costCtrl.text.trim().isEmpty ? '0' : _costCtrl.text,
            ),
            notes: note,
          );
        case 'SALE':
          await widget.service.recordSalePost(
            itemId: _itemId,
            qtyMilli: qty,
            notes: note,
          );
        case 'SALE_RETURN':
          await widget.service.recordSaleReturn(
            itemId: _itemId,
            qtyMilli: qty,
            notes: note,
          );
        case 'PURCHASE_RETURN':
          await widget.service.recordPurchaseReturn(
            itemId: _itemId,
            qtyMilli: qty,
            notes: note,
          );
        case 'TRANSFER_OUT':
          await widget.service.recordTransferOut(
            itemId: _itemId,
            qtyMilli: qty,
            targetBranchRef: _peerCtrl.text.trim(),
            notes: note,
          );
        case 'TRANSFER_IN':
          await widget.service.recordTransferIn(
            itemId: _itemId,
            qtyMilli: qty,
            sourceBranchRef: _peerCtrl.text.trim(),
            unitCostPaise: InventoryService.parsePaise(
              _costCtrl.text.trim().isEmpty ? '0' : _costCtrl.text,
            ),
            notes: note,
          );
      }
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
    title: const Text('Post Stock Movement'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Movement Type *'),
              items: [
                for (final k in widget.allowedKinds)
                  DropdownMenuItem(value: k.$1, child: Text(k.$2)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _kind = v);
              },
            ),
            const SizedBox(height: 8),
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
            TextField(
              controller: _qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Quantity *'),
            ),
            if (_kind == 'PURCHASE' || _kind == 'TRANSFER_IN')
              TextField(
                controller: _costCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Unit cost ₹ (for cost layer)',
                ),
              ),
            if (_kind == 'TRANSFER_OUT' || _kind == 'TRANSFER_IN')
              TextField(
                controller: _peerCtrl,
                decoration: InputDecoration(
                  labelText: _kind == 'TRANSFER_OUT'
                      ? 'Destination branch code *'
                      : 'Source branch code *',
                ),
              ),
            TextField(
              controller: _notesCtrl,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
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
        onPressed: _saving ? null : _post,
        child: Text(_saving ? 'Posting...' : 'Post'),
      ),
    ],
  );
}
