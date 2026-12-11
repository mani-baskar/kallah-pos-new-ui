import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/scan/scan_engine.dart';
import 'inventory_product_detail_page.dart';
import 'inventory_service.dart';

/// Inventory Products covering all 6 canonical `inventory.products.*` functions:
/// list_products, product_lookup, create_product, selling_price, cost_price,
/// and product_lifecycle.
class InventoryProductsPage extends StatefulWidget {
  const InventoryProductsPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onSaved,
    this.focusItemId,
  });

  final InventorySnapshot snapshot;
  final InventoryService service;
  final VoidCallback onSaved;
  final int? focusItemId;

  @override
  State<InventoryProductsPage> createState() => _InventoryProductsPageState();
}

class _InventoryProductsPageState extends State<InventoryProductsPage> {
  String _search = '';
  String _statusFilter = 'active'; // 'active' | 'inactive' | 'all'
  String _categoryFilter = ''; // '' = All categories, '__uncat__' = Uncategorized
  bool _compact = false;
  int? _userColumns;
  final _barcodeLookup = TextEditingController();
  String? _lookupMessage;
  int? _handledFocusId;

  @override
  void dispose() {
    _barcodeLookup.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant InventoryProductsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeOpenFocusedProduct();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _maybeOpenFocusedProduct(),
    );
  }

  void _maybeOpenFocusedProduct() {
    final targetId = widget.focusItemId;
    if (targetId == null || targetId == _handledFocusId) return;
    final match = widget.snapshot.products
        .where((p) => InventoryService.number(p['item_id']) == targetId)
        .firstOrNull;
    if (match != null && mounted) {
      _handledFocusId = targetId;
      _openProductPage(match, initialEditMode: true);
    }
  }

  Future<void> _authorize(String key) async {
    final policy = await widget.service.loadPolicy();
    if (!policy.can(key)) throw StateError('Permission denied for $key');
  }

  Future<void> _runBarcodeLookup() async {
    final code = _barcodeLookup.text.trim();
    if (code.isEmpty) {
      setState(() => _lookupMessage = null);
      return;
    }
    try {
      final exact = await widget.service.lookupProducts(
        barcode: code,
        activeOnly: false,
      );
      final matches = exact.isNotEmpty
          ? exact
          : await widget.service.lookupProducts(query: code, activeOnly: false);
      if (!mounted) return;
      if (matches.isEmpty) {
        setState(() => _lookupMessage = 'No product matched "$code".');
      } else if (exact.length > 1) {
        setState(
          () => _lookupMessage =
              'Barcode matches multiple products. Review product assignments.',
        );
      } else {
        final top = matches.first;
        setState(() {
          _lookupMessage =
              'Found: ${top['item_name']} (${top['item_code']}) · '
              'Sell ${InventoryService.rupees(InventoryService.number(top['selling_price_paise']))}';
          _search = code;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _lookupMessage = 'Lookup error: $e');
    }
  }

  Future<void> _scan() async {
    try {
      final code = await ScanEngine.scan(
        context: context,
        authorize: () => _authorize(InventoryFunctionKeys.productsLookup),
      );
      if (code == null || !mounted) return;
      _barcodeLookup.text = code;
      await _runBarcodeLookup();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _openProductPage(
    Map<String, Object?>? product, {
    bool initialEditMode = false,
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InventoryProductDetailPage(
          snapshot: widget.snapshot,
          service: widget.service,
          product: product,
          initialEditMode: initialEditMode,
        ),
      ),
    );
    if (changed == true && mounted) {
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = widget.snapshot.policy;
    final canCreate = policy.can(InventoryFunctionKeys.productsCreate);
    final canSell = policy.can(InventoryFunctionKeys.productsSellingPrice);
    final canLookup = policy.can(InventoryFunctionKeys.productsLookup);
    final canViewOnHand = policy.can(InventoryFunctionKeys.balanceOnHand);
    final productLimit = policy.planLimits['products'];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    // 1. Filter by Active / Inactive / All first so category pills dynamically
    // reflect only categories containing products in the selected status.
    // Active = active AND available for billing; Inactive = deactivated OR Not available.
    final statusProducts = widget.snapshot.products.where((row) {
      final isActive = InventoryService.number(row['is_active'] ?? 1) == 1;
      final isAvailable = row['branch_item_id'] == null
          ? true
          : InventoryService.number(row['is_available'] ?? 1) == 1;
      final isEffectivelyActive = isActive && isAvailable;
      if (_statusFilter == 'active' && !isEffectivelyActive) return false;
      if (_statusFilter == 'inactive' && isEffectivelyActive) return false;
      return true;
    }).toList();

    // Build dynamic category pills matching the selected status filter.
    final categoryBuckets = <String, ({String label, int count})>{};
    var uncategorizedCount = 0;
    for (final row in statusProducts) {
      final code = '${row['category_code'] ?? ''}'.trim();
      final name = '${row['category_name'] ?? ''}'.trim();
      if (code.isEmpty) {
        uncategorizedCount++;
      } else {
        final existing = categoryBuckets[code];
        categoryBuckets[code] = (
          label: name.isEmpty ? code : name,
          count: (existing?.count ?? 0) + 1,
        );
      }
    }
    final categoryEntries = categoryBuckets.entries.toList()
      ..sort((a, b) => a.value.label.compareTo(b.value.label));

    // Reset stale category filter if no longer present in this status tab.
    final effectiveCategory =
        _categoryFilter.isEmpty ||
            (_categoryFilter == '__uncat__' && uncategorizedCount > 0) ||
            categoryBuckets.containsKey(_categoryFilter)
        ? _categoryFilter
        : '';

    final query = _search.trim().toLowerCase();
    final filteredProducts = statusProducts.where((row) {
      final code = '${row['category_code'] ?? ''}'.trim();
      if (effectiveCategory == '__uncat__' && code.isNotEmpty) return false;
      if (effectiveCategory.isNotEmpty &&
          effectiveCategory != '__uncat__' &&
          code != effectiveCategory) {
        return false;
      }
      if (query.isEmpty) return true;
      return '${row['item_name']} ${row['item_code']} ${row['barcode'] ?? ''} ${row['category_name'] ?? ''}'
          .toLowerCase()
          .contains(query);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact Search + Add (equal compact height: 40px)
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        key: const ValueKey('products-search-field'),
                        onChanged: (text) => setState(() => _search = text),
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
                          hintText: 'Search name / code / barcode',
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
                  if (canCreate) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 86,
                      height: 40,
                      child: FilledButton.icon(
                        key: const ValueKey('products-add-btn'),
                        onPressed: widget.snapshot.units.isEmpty
                            ? null
                            : () => _openProductPage(
                                null,
                                initialEditMode: true,
                              ),
                        icon: const Icon(Icons.add, size: 17),
                        label: const Text('Add'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              // Row 2: Compact Barcode Scan + Lookup (exact same 40px height & 86px button width)
              if (canLookup) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          key: const ValueKey('products-barcode-field'),
                          controller: _barcodeLookup,
                          onSubmitted: (_) => _runBarcodeLookup(),
                          style: theme.textTheme.bodyMedium,
                          decoration: InputDecoration(
                            prefixIcon: Icon(
                              Icons.qr_code_scanner_outlined,
                              size: 19,
                              color: colors.primary,
                            ),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 36,
                            ),
                            suffixIcon: IconButton(
                              tooltip: 'Scan barcode / QR',
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              onPressed: _scan,
                              icon: const Icon(
                                Icons.camera_alt_outlined,
                                size: 19,
                              ),
                            ),
                            hintText: 'Scan or enter barcode',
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
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 86,
                      height: 40,
                      child: OutlinedButton(
                        key: const ValueKey('products-lookup-btn'),
                        onPressed: _runBarcodeLookup,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Lookup'),
                      ),
                    ),
                  ],
                ),
                if (_lookupMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _lookupMessage!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],

              // Row 3: Active / Inactive / All ONLY
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in const [
                      ('active', 'Active'),
                      ('inactive', 'Inactive'),
                      ('all', 'All'),
                    ]) ...[
                      ChoiceChip(
                        key: ValueKey('products-status-${opt.$1}'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(opt.$2),
                        selected: _statusFilter == opt.$1,
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        side: BorderSide(color: colors.outlineVariant),
                        onSelected: (_) => setState(() {
                          _statusFilter = opt.$1;
                          _categoryFilter = '';
                        }),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (productLimit != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${widget.snapshot.products.length}/$productLimit',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Row 4: Sales-Style Horizontal Category Pills + Frozen Right-Side Grid/Compact Controls
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _CategoryPillButton(
                            key: const ValueKey('products-cat-all'),
                            label: 'All (${statusProducts.length})',
                            selected: effectiveCategory.isEmpty,
                            onTap: () => setState(() => _categoryFilter = ''),
                          ),
                          const SizedBox(width: 6),
                          for (final entry in categoryEntries) ...[
                            _CategoryPillButton(
                              key: ValueKey('products-cat-${entry.key}'),
                              label:
                                  '${entry.value.label} (${entry.value.count})',
                              selected: effectiveCategory == entry.key,
                              onTap: () =>
                                  setState(() => _categoryFilter = entry.key),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (uncategorizedCount > 0)
                            _CategoryPillButton(
                              key: const ValueKey('products-cat-uncat'),
                              label: 'Uncategorized ($uncategorizedCount)',
                              selected: effectiveCategory == '__uncat__',
                              onTap: () => setState(
                                () => _categoryFilter = '__uncat__',
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Frozen right-side controls matching Sales -> New Billing -> Products tab
                    PopupMenuButton<int>(
                      key: const ValueKey('products-grid-columns'),
                      tooltip: 'Product grid columns',
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      onSelected: (cols) => setState(() {
                        _compact = false;
                        _userColumns = cols;
                      }),
                      icon: const Icon(Icons.grid_view_rounded, size: 20),
                      itemBuilder: (context) {
                        final width = MediaQuery.sizeOf(context).width;
                        final allowedCols = width >= 820
                            ? const [2, 3, 4, 5]
                            : const [1, 2, 3, 4];
                        final defaultCols = width >= 1100
                            ? 5
                            : width >= 820
                            ? 4
                            : width >= 560
                            ? 3
                            : 2;
                        final activeCols = _userColumns ?? defaultCols;
                        return [
                          PopupMenuItem<int>(
                            enabled: false,
                            height: 30,
                            child: Text(
                              'Grid Columns',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          const PopupMenuDivider(height: 6),
                          for (final col in allowedCols)
                            PopupMenuItem<int>(
                              key: ValueKey('products-grid-col-$col'),
                              value: col,
                              child: Row(
                                children: [
                                  Icon(
                                    !_compact && activeCols == col
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off,
                                    size: 18,
                                    color: !_compact && activeCols == col
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    col == 1 ? '1 Column' : '$col Columns',
                                    style: TextStyle(
                                      fontWeight: !_compact && activeCols == col
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ];
                      },
                    ),
                    IconButton(
                      key: const ValueKey('products-result-density'),
                      tooltip: _compact
                          ? 'Expand product cards'
                          : 'Compact product list',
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

        if (widget.snapshot.units.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              'Create a Unit in Categories & Units before adding products.',
            ),
          ),

        // Sales-Style Visual HD Product Grid
        Expanded(
          child: filteredProducts.isEmpty
              ? Center(
                  child: Container(
                    margin: const EdgeInsets.all(14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 28,
                    ),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer.withValues(alpha: 0.22),
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(18),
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
                        const Text('No matching products found.'),
                      ],
                    ),
                  ),
                )
              : _compact
              ? ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
                  itemCount: filteredProducts.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final row = filteredProducts[index];
                    return _InventoryCompactProductRow(
                      key: ValueKey('inventory-product-card-${row['item_id']}'),
                      product: row,
                      canSell: canSell,
                      canViewOnHand: canViewOnHand,
                      onTap: () => _openProductPage(row),
                    );
                  },
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final defaultCols = width >= 1100
                        ? 5
                        : width >= 820
                        ? 4
                        : width >= 560
                        ? 3
                        : 2;
                    final cols = (_userColumns ?? defaultCols).clamp(1, 6);
                    final tileWidth =
                        ((width - 24 - (cols - 1) * 10) / cols).clamp(
                          80.0,
                          320.0,
                        );
                    final textScale =
                        MediaQuery.textScalerOf(context).scale(14) / 14;
                    // Exact 1:1 square image box matching 480x480 / 512x512
                    // square thumbnails so top ribbons & bottom labels never crop.
                    final imageHeight = tileWidth;
                    final footerHeight = (54.0 * textScale).clamp(52.0, 84.0);
                    final mainExtent = imageHeight + footerHeight;

                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisExtent: mainExtent,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: filteredProducts.length,
                      itemBuilder: (context, index) {
                        final row = filteredProducts[index];
                        return _InventoryProductGridCard(
                          key: ValueKey('inventory-product-card-${row['item_id']}'),
                          product: row,
                          canSell: canSell,
                          canViewOnHand: canViewOnHand,
                          onTap: () => _openProductPage(row),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _CategoryPillButton extends StatelessWidget {
  const _CategoryPillButton({
    super.key,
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
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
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

class _InventoryProductGridCard extends StatefulWidget {
  const _InventoryProductGridCard({
    super.key,
    required this.product,
    required this.canSell,
    required this.canViewOnHand,
    required this.onTap,
  });

  final Map<String, Object?> product;
  final bool canSell;
  final bool canViewOnHand;
  final VoidCallback onTap;

  @override
  State<_InventoryProductGridCard> createState() =>
      _InventoryProductGridCardState();
}

class _InventoryProductGridCardState extends State<_InventoryProductGridCard> {
  String? _resolvedPath;
  int _req = 0;

  String get _uid => '${widget.product['item_uid'] ?? ''}'.trim();

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant _InventoryProductGridCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ('${oldWidget.product['item_uid'] ?? ''}' != _uid) {
      _loadImage();
    }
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
    final row = widget.product;
    final isActive = InventoryService.number(row['is_active'] ?? 1) == 1;
    final isAvailable = row['branch_item_id'] == null
        ? true
        : InventoryService.number(row['is_available'] ?? 1) == 1;
    final isTracked =
        (row['item_type']?.toString() ?? 'PRODUCT').toUpperCase() == 'PRODUCT';
    final sellPaise = InventoryService.number(row['selling_price_paise']);
    final qtyMilli = InventoryService.number(row['qty_milli']);
    final unitCode = '${row['unit_code'] ?? ''}';
    final categoryName = '${row['category_name'] ?? 'Uncategorized'}';
    final itemName = '${row['item_name'] ?? ''}';

    final statusLabel = !isActive
        ? 'Inactive'
        : (isAvailable ? 'Available' : 'Not available');
    final statusBg = !isActive
        ? colors.errorContainer
        : (isAvailable
              ? colors.surface.withValues(alpha: 0.92)
              : colors.errorContainer.withValues(alpha: 0.92));
    final statusFg = !isActive || !isAvailable
        ? colors.onErrorContainer
        : colors.onSurface;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 1,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.85)),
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
                        return Opacity(
                          opacity: isActive ? 1.0 : 0.55,
                          child: Image.file(
                            File(resolved),
                            key: ValueKey('$resolved::$ver'),
                            fit: BoxFit.cover,
                            cacheWidth: ImageProcessEngine.windowsThumbSize,
                            filterQuality: FilterQuality.medium,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => _fallback(colors, itemName, categoryName, isActive),
                          ),
                        );
                      }
                      return _fallback(colors, itemName, categoryName, isActive);
                    },
                  ),
                  // Top-left Availability / Active pill (matching Sales Billing card style)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: statusFg,
                        ),
                      ),
                    ),
                  ),
                  if (!isTracked)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.teal.shade700.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'No Stock',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  // Bottom-left Selling Price pill (only if feature key allows)
                  if (widget.canSell && row['branch_item_id'] != null)
                    Positioned(
                      bottom: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          InventoryService.rupees(sellPaise),
                          style: TextStyle(
                            fontSize: 11.5,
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
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    itemName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isTracked && widget.canViewOnHand
                        ? '$categoryName · ${InventoryService.quantity(qtyMilli)} $unitCode'
                        : '$categoryName · $unitCode',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback(
    ColorScheme colors,
    String name,
    String category,
    bool isActive,
  ) => Container(
    color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
    child: Center(
      child: Icon(
        ImageProcessEngine.defaultIconFor(
          entityKind: 'product',
          label: '$name $category',
        ),
        size: 38,
        color: isActive ? colors.primary : colors.outline,
      ),
    ),
  );
}

class _InventoryCompactProductRow extends StatelessWidget {
  const _InventoryCompactProductRow({
    super.key,
    required this.product,
    required this.canSell,
    required this.canViewOnHand,
    required this.onTap,
  });

  final Map<String, Object?> product;
  final bool canSell;
  final bool canViewOnHand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isActive = InventoryService.number(product['is_active'] ?? 1) == 1;
    final isAvailable = product['branch_item_id'] == null
        ? true
        : InventoryService.number(product['is_available'] ?? 1) == 1;
    final isTracked =
        (product['item_type']?.toString() ?? 'PRODUCT').toUpperCase() ==
        'PRODUCT';
    final sellPaise = InventoryService.number(product['selling_price_paise']);
    final qtyMilli = InventoryService.number(product['qty_milli']);
    final unitCode = '${product['unit_code'] ?? ''}';
    final categoryName = '${product['category_name'] ?? 'Uncategorized'}';
    final itemName = '${product['item_name'] ?? ''}';

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.85)),
      ),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        onTap: onTap,
        leading: EntityImageAvatar(
          entityKind: 'product',
          entityUid: '${product['item_uid'] ?? ''}',
          label: '$itemName $categoryName',
          size: 40,
          inactive: !isActive || !isAvailable,
        ),
        title: Text(
          itemName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          '$categoryName · ${!isActive ? 'Inactive' : (!isAvailable ? 'Not available' : (isTracked && canViewOnHand ? '${InventoryService.quantity(qtyMilli)} $unitCode' : (isTracked ? unitCode : 'No Stock')))}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: !isActive || !isAvailable
                ? colors.error
                : colors.onSurfaceVariant,
          ),
        ),
        trailing: canSell && product['branch_item_id'] != null
            ? Text(
                InventoryService.rupees(sellPaise),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Colors.green.shade800,
                ),
              )
            : const Icon(Icons.chevron_right, size: 18),
      ),
    );
  }
}
