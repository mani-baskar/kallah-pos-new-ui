import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import 'sales_service.dart';

class _QuoteDraftLine {
  _QuoteDraftLine({
    required this.itemId,
    required this.itemUid,
    required this.itemCode,
    required this.itemName,
    required this.unitCode,
    required this.unitPricePaise,
  });

  final int itemId;
  final String itemUid;
  final String itemCode;
  final String itemName;
  final String unitCode;
  int unitPricePaise;
  int qtyMilli = 1000;

  int get lineTotalPaise => SalesService.lineBase(qtyMilli, unitPricePaise);

  Map<String, Object?> toJson() => <String, Object?>{
    'item_id': itemId,
    'item_uid': itemUid,
    'item_code': itemCode,
    'item_name': itemName,
    'unit_code': unitCode,
    'qty_milli': qtyMilli,
    'unit_price_paise': unitPricePaise,
    'line_total_paise': lineTotalPaise,
  };
}

/// Dedicated full-page Product-Based Quotation & Proforma Builder.
/// Uses the catalog read-only without disturbing `SalesNewBillPage`.
class SalesQuotationBuilderPage extends StatefulWidget {
  const SalesQuotationBuilderPage({
    super.key,
    required this.service,
    required this.snapshot,
    this.initialKind = 'QUOTATION',
  });

  final SalesService service;
  final SalesSnapshot snapshot;
  final String initialKind;

  @override
  State<SalesQuotationBuilderPage> createState() =>
      _SalesQuotationBuilderPageState();
}

class _SalesQuotationBuilderPageState extends State<SalesQuotationBuilderPage> {
  late String _kind = widget.initialKind.toUpperCase() == 'PROFORMA'
      ? 'PROFORMA'
      : 'QUOTATION';
  final _customer = TextEditingController();
  final _validDays = TextEditingController(text: '7');
  final _notes = TextEditingController();
  String? _customerUid;
  String _search = '';
  String _categoryFilter = '';
  bool _compact = false;
  int? _userColumns;
  bool _saving = false;
  String? _error;

  final List<_QuoteDraftLine> _lines = <_QuoteDraftLine>[];

  @override
  void dispose() {
    _customer.dispose();
    _validDays.dispose();
    _notes.dispose();
    super.dispose();
  }

  int get _grandTotalPaise =>
      _lines.fold<int>(0, (sum, l) => sum + l.lineTotalPaise);

  int _qtyForItem(int itemId) {
    for (final l in _lines) {
      if (l.itemId == itemId) return l.qtyMilli;
    }
    return 0;
  }

  void _addProduct(Map<String, Object?> product) {
    final itemId = SalesService.integer(product['item_id']);
    final idx = _lines.indexWhere((l) => l.itemId == itemId);
    setState(() {
      _error = null;
      if (idx >= 0) {
        _lines[idx].qtyMilli += 1000;
      } else {
        _lines.add(
          _QuoteDraftLine(
            itemId: itemId,
            itemUid: '${product['item_uid'] ?? ''}',
            itemCode: '${product['item_code'] ?? ''}',
            itemName: '${product['item_name'] ?? ''}',
            unitCode: '${product['unit_code'] ?? 'PCS'}',
            unitPricePaise: SalesService.integer(product['selling_price_paise']),
          ),
        );
      }
    });
  }

  void _stepQty(_QuoteDraftLine line, int deltaMilli) {
    setState(() {
      final next = line.qtyMilli + deltaMilli;
      if (next <= 0) {
        _lines.remove(line);
      } else {
        line.qtyMilli = next;
      }
    });
  }

  Future<void> _editLine(_QuoteDraftLine line) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _EditQuoteLineDialog(
        itemName: line.itemName,
        unitCode: line.unitCode,
        initialQtyText: SalesService.qty(line.qtyMilli),
        initialPriceText: (line.unitPricePaise / 100).toStringAsFixed(2),
      ),
    );
    if (result != null && mounted) {
      try {
        final q = SalesService.parseQty(result.$1);
        final p = SalesService.parsePaise(result.$2);
        if (q > 0 && p >= 0) {
          setState(() {
            line.qtyMilli = q;
            line.unitPricePaise = p;
          });
        }
      } catch (_) {}
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_customer.text.trim().isEmpty) {
      setState(() => _error = 'Enter or select a customer name.');
      return;
    }
    if (_lines.isEmpty) {
      setState(() => _error = 'Tap at least 1 product below to add to quote.');
      return;
    }
    if (_grandTotalPaise <= 0) {
      setState(
        () => _error = 'Quoted total must be greater than ₹0.00 (tap a line to set rate).',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveQuotation(
        kind: _kind,
        customerName: _customer.text.trim(),
        customerUid: _customerUid,
        amountPaise: _grandTotalPaise,
        notes: _notes.text.trim(),
        validDays: int.tryParse(_validDays.text.trim()) ?? 7,
        lines: _lines.map((l) => l.toJson()).toList(growable: false),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${_kind == 'PROFORMA' ? 'Proforma' : 'Quotation'} saved for ${_customer.text.trim()} (${SalesService.money(_grandTotalPaise)}).',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst(
          RegExp(r'^(FormatException|StateError):\s*'),
          '',
        );
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final allProducts = widget.snapshot.products;

    // Build dynamic category pills
    final catMap = <String, ({String label, int count})>{};
    for (final p in allProducts) {
      final code = '${p['category_code'] ?? ''}'.trim();
      final name = '${p['category_name'] ?? ''}'.trim();
      if (code.isNotEmpty) {
        final cur = catMap[code];
        catMap[code] = (
          label: name.isEmpty ? code : name,
          count: (cur?.count ?? 0) + 1,
        );
      }
    }
    final catEntries = catMap.entries.toList()
      ..sort((a, b) => a.value.label.compareTo(b.value.label));

    final q = _search.trim().toLowerCase();
    final filteredProducts = allProducts.where((p) {
      final code = '${p['category_code'] ?? ''}'.trim();
      if (_categoryFilter.isNotEmpty && code != _categoryFilter) return false;
      if (q.isEmpty) return true;
      return '${p['item_name']} ${p['item_code']} ${p['category_name'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('quote-builder-back-btn'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: Text(
          _kind == 'PROFORMA' ? 'New Proforma' : 'New Quotation',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green.shade300),
              ),
              child: Text(
                SalesService.money(_grandTotalPaise),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: Colors.green.shade800,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Top compact Customer + Type + Validity strip
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Column(
              children: [
                Row(
                  children: [
                    for (final opt in const [
                      ('QUOTATION', 'Quotation'),
                      ('PROFORMA', 'Proforma'),
                    ]) ...[
                      ChoiceChip(
                        key: ValueKey('quote-kind-${opt.$1}'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(opt.$2),
                        selected: _kind == opt.$1,
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onSelected: (_) => setState(() => _kind = opt.$1),
                      ),
                      const SizedBox(width: 6),
                    ],
                    const Spacer(),
                    SizedBox(
                      width: 82,
                      height: 36,
                      child: TextField(
                        controller: _validDays,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Days',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: SmartSuggestionField(
                        key: const ValueKey('quote-customer-field'),
                        controller: _customer,
                        database: widget.service.database,
                        kind: 'customer',
                        labelText: 'Customer Name *',
                        onSelected: (item) => _customerUid = item.valueCode,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _notes,
                        style: theme.textTheme.bodySmall,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: colors.onErrorContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Selected Quoted Lines Summary (compact scrollable box)
          if (_lines.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 145),
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                itemCount: _lines.length,
                separatorBuilder: (_, _) => Divider(
                  height: 8,
                  color: colors.outlineVariant.withValues(alpha: 0.45),
                ),
                itemBuilder: (context, index) {
                  final line = _lines[index];
                  return InkWell(
                    onTap: () => _editLine(line),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.itemName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${SalesService.money(line.unitPricePaise)} / ${line.unitCode}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          icon: const Icon(
                            Icons.remove_circle_outline,
                            size: 19,
                          ),
                          onPressed: () => _stepQty(line, -1000),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            SalesService.qty(line.qtyMilli),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          icon: const Icon(Icons.add_circle_outline, size: 19),
                          onPressed: () => _stepQty(line, 1000),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 68,
                          child: Text(
                            SalesService.money(line.lineTotalPaise),
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Colors.green.shade800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

          // Product Search + Category Pills + Frozen Grid/Compact Controls
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Column(
              children: [
                SizedBox(
                  height: 38,
                  child: TextField(
                    onChanged: (v) => setState(() => _search = v),
                    style: theme.textTheme.bodyMedium,
                    decoration: InputDecoration(
                      prefixIcon: Icon(
                        Icons.search,
                        size: 18,
                        color: colors.primary,
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 34),
                      hintText: 'Tap products below to add to quote...',
                      isDense: true,
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.outlineVariant),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      Expanded(
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            _QuoteCatPill(
                              label: 'All (${allProducts.length})',
                              selected: _categoryFilter.isEmpty,
                              onTap: () => setState(() => _categoryFilter = ''),
                            ),
                            const SizedBox(width: 6),
                            for (final entry in catEntries) ...[
                              _QuoteCatPill(
                                label:
                                    '${entry.value.label} (${entry.value.count})',
                                selected: _categoryFilter == entry.key,
                                onTap: () =>
                                    setState(() => _categoryFilter = entry.key),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                      PopupMenuButton<int>(
                        tooltip: 'Grid columns',
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        onSelected: (cols) => setState(() {
                          _compact = false;
                          _userColumns = cols;
                        }),
                        icon: const Icon(Icons.grid_view_rounded, size: 19),
                        itemBuilder: (ctx) {
                          final width = MediaQuery.sizeOf(ctx).width;
                          final allowed = width >= 820
                              ? const [2, 3, 4, 5]
                              : const [2, 3, 4];
                          return [
                            for (final c in allowed)
                              PopupMenuItem<int>(
                                value: c,
                                child: Text('$c Columns'),
                              ),
                          ];
                        },
                      ),
                      IconButton(
                        tooltip: _compact ? 'Expand cards' : 'Compact list',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: () => setState(() => _compact = !_compact),
                        icon: Icon(
                          _compact ? Icons.unfold_more : Icons.unfold_less,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // HD Product Picker Grid / Compact List
          Expanded(
            child: filteredProducts.isEmpty
                ? const Center(child: Text('No matching products.'))
                : _compact
                ? ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                    itemCount: filteredProducts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, index) {
                      final p = filteredProducts[index];
                      final id = SalesService.integer(p['item_id']);
                      final addedQty = _qtyForItem(id);
                      return Card(
                        margin: EdgeInsets.zero,
                        elevation: 0,
                        color: addedQty > 0
                            ? colors.primaryContainer.withValues(alpha: 0.35)
                            : colors.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: addedQty > 0
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          onTap: () => _addProduct(p),
                          leading: EntityImageAvatar(
                            entityKind: 'product',
                            entityUid: '${p['item_uid'] ?? ''}',
                            label: '${p['item_name'] ?? ''}',
                            size: 38,
                          ),
                          title: Text(
                            '${p['item_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${p['category_name'] ?? 'General'} · ${p['unit_code']}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                SalesService.money(
                                  SalesService.integer(p['selling_price_paise']),
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Colors.green.shade800,
                                ),
                              ),
                              if (addedQty > 0) ...[
                                const SizedBox(width: 6),
                                CircleAvatar(
                                  radius: 11,
                                  backgroundColor: colors.primary,
                                  child: Text(
                                    SalesService.qty(addedQty),
                                    style: TextStyle(
                                      color: colors.onPrimary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      final defaultCols = width >= 900
                          ? 5
                          : width >= 620
                          ? 4
                          : 3;
                      final cols = (_userColumns ?? defaultCols).clamp(2, 5);
                      final tileWidth =
                          ((width - 24 - (cols - 1) * 8) / cols).clamp(
                            72.0,
                            240.0,
                          );
                      final footerHeight = 46.0;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisExtent: tileWidth + footerHeight,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: filteredProducts.length,
                        itemBuilder: (_, index) {
                          final p = filteredProducts[index];
                          final id = SalesService.integer(p['item_id']);
                          return _QuoteProductCard(
                            key: ValueKey('quote-prod-card-$id'),
                            product: p,
                            addedQtyMilli: _qtyForItem(id),
                            onTap: () => _addProduct(p),
                          );
                        },
                      );
                    },
                  ),
          ),

          // Bottom Save Bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: colors.outlineVariant)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_lines.length} ${_lines.length == 1 ? 'item' : 'items'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          SalesService.money(_grandTotalPaise),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w900,
                            color: Colors.green.shade800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('quote-builder-save-btn'),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline, size: 18),
                    label: Text(
                      _saving
                          ? 'Saving...'
                          : (_kind == 'PROFORMA'
                                ? 'Save Proforma'
                                : 'Save Quotation'),
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(168, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuoteCatPill extends StatelessWidget {
  const _QuoteCatPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? colors.primary : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? colors.onPrimary : colors.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuoteProductCard extends StatefulWidget {
  const _QuoteProductCard({
    super.key,
    required this.product,
    required this.addedQtyMilli,
    required this.onTap,
  });

  final Map<String, Object?> product;
  final int addedQtyMilli;
  final VoidCallback onTap;

  @override
  State<_QuoteProductCard> createState() => _QuoteProductCardState();
}

class _QuoteProductCardState extends State<_QuoteProductCard> {
  String? _resolvedPath;
  int _req = 0;

  String get _uid => '${widget.product['item_uid'] ?? ''}'.trim();

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant _QuoteProductCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ('${oldWidget.product['item_uid'] ?? ''}' != _uid) _loadImage();
  }

  void _loadImage() {
    final req = ++_req;
    if (_uid.isEmpty) {
      _resolvedPath = null;
      return;
    }
    final engine = ImageProcessEngine.instance;
    if (engine.hasCached('product', _uid)) {
      _resolvedPath = engine.cachedPathSync('product', _uid);
      return;
    }
    engine.resolveExisting(entityKind: 'product', entityUid: _uid).then((res) {
      if (!mounted || req != _req) return;
      final next = res?.preferredThumbPath;
      if (next != _resolvedPath) setState(() => _resolvedPath = next);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = widget.product;
    final name = '${p['item_name'] ?? ''}';
    final price = SalesService.integer(p['selling_price_paise']);
    final selected = widget.addedQtyMilli > 0;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: selected ? 2 : 0.8,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: ImageProcessEngine.instance.version,
                    builder: (_, ver, _) {
                      final engine = ImageProcessEngine.instance;
                      final raw =
                          _uid.isNotEmpty && engine.hasCached('product', _uid)
                          ? engine.cachedPathSync('product', _uid)
                          : _resolvedPath;
                      final resolved = ImageProcessEngine.resolvePlatformPath(
                        raw,
                      );
                      if (resolved != null) {
                        return Image.file(
                          File(resolved),
                          key: ValueKey('$resolved::$ver'),
                          fit: BoxFit.cover,
                          cacheWidth: ImageProcessEngine.windowsThumbSize,
                          filterQuality: FilterQuality.medium,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => _fallback(colors, name),
                        );
                      }
                      return _fallback(colors, name);
                    },
                  ),
                  if (selected)
                    Positioned(
                      top: 5,
                      right: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '×${SalesService.qty(widget.addedQtyMilli)}',
                          style: TextStyle(
                            color: colors.onPrimary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 5,
                    left: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        SalesService.money(price),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.green.shade800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
              child: Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback(ColorScheme colors, String name) => Container(
    color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
    child: Center(
      child: Icon(
        ImageProcessEngine.defaultIconFor(entityKind: 'product', label: name),
        size: 30,
        color: colors.primary,
      ),
    ),
  );
}

class _EditQuoteLineDialog extends StatefulWidget {
  const _EditQuoteLineDialog({
    required this.itemName,
    required this.unitCode,
    required this.initialQtyText,
    required this.initialPriceText,
  });

  final String itemName;
  final String unitCode;
  final String initialQtyText;
  final String initialPriceText;

  @override
  State<_EditQuoteLineDialog> createState() => _EditQuoteLineDialogState();
}

class _EditQuoteLineDialogState extends State<_EditQuoteLineDialog> {
  late final TextEditingController _qtyCtrl = TextEditingController(
    text: widget.initialQtyText,
  );
  late final TextEditingController _priceCtrl = TextEditingController(
    text: widget.initialPriceText,
  );

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.itemName),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _qtyCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Quantity (${widget.unitCode})',
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _priceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Quoted Rate (₹)',
            isDense: true,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (_qtyCtrl.text, _priceCtrl.text)),
        child: const Text('Update'),
      ),
    ],
  );
}
