import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/common/image_process/image_process_engine.dart';
import 'inventory_category_detail_page.dart';
import 'inventory_service.dart';

/// Categories, Units & Rational Unit Conversions covering all 4 canonical
/// `inventory.categories_units.*` functions: list_categories, list_units,
/// master_lookup, and unit_conversion.
class InventoryCategoriesUnitsPage extends StatefulWidget {
  const InventoryCategoriesUnitsPage({
    super.key,
    required this.snapshot,
    required this.service,
    required this.onSaved,
  });

  final InventorySnapshot snapshot;
  final InventoryService service;
  final VoidCallback onSaved;

  @override
  State<InventoryCategoriesUnitsPage> createState() =>
      _InventoryCategoriesUnitsPageState();
}

class _InventoryCategoriesUnitsPageState
    extends State<InventoryCategoriesUnitsPage> {
  String _section = 'categories'; // 'categories' | 'units' | 'conversions'
  String _lookupQuery = '';
  String _statusFilter = 'active'; // 'active' | 'inactive' | 'all'
  String _hierarchyFilter = 'all'; // 'all' | 'top' | 'sub'
  String _unitPrecisionFilter = 'all'; // 'all' | 'whole' | 'decimal'
  bool _compact = false;
  int? _userColumns;

  Future<void> _openCategoryPage(
    Map<String, Object?>? category, {
    bool initialEditMode = false,
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InventoryCategoryDetailPage(
          snapshot: widget.snapshot,
          service: widget.service,
          category: category,
          initialEditMode: initialEditMode,
        ),
      ),
    );
    if (changed == true && mounted) {
      widget.onSaved();
    }
  }

  Future<void> _editUnit([Map<String, Object?>? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _UnitDialog(existing: existing, service: widget.service),
    );
    if (saved == true && mounted) {
      widget.onSaved();
    }
  }

  Future<void> _addConversion() async {
    if (widget.snapshot.products.isEmpty || widget.snapshot.units.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Need at least 1 product and 2 units for conversions.',
          ),
        ),
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ConversionDialog(
        products: widget.snapshot.products,
        units: widget.snapshot.units,
        service: widget.service,
      ),
    );
    if (saved == true && mounted) {
      widget.onSaved();
    }
  }

  Future<void> _archiveConversion(Map<String, Object?> conv) async {
    try {
      await widget.service.saveUnitConversion(
        recordUid: '${conv['record_uid']}',
        itemId: InventoryService.number(conv['item_id']),
        fromUnitUid: '${conv['from_unit_uid']}',
        toUnitUid: '${conv['to_unit_uid']}',
        numerator: InventoryService.number(conv['numerator']),
        denominator: InventoryService.number(conv['denominator']),
        archive: true,
      );
      widget.onSaved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not archive rule: $e')));
    }
  }

  Map<int, int> _buildCategoryProductCounts() {
    final counts = <int, int>{};
    for (final p in widget.snapshot.products) {
      final rawId = p['category_id'];
      if (rawId == null) continue;
      final id = InventoryService.number(rawId);
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  Map<int, int> _buildUnitProductCounts() {
    final counts = <int, int>{};
    for (final p in widget.snapshot.products) {
      final rawId = p['unit_id'];
      if (rawId == null) continue;
      final id = InventoryService.number(rawId);
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final policy = widget.snapshot.policy;
    final canCat = policy.can(InventoryFunctionKeys.categoriesList);
    final canUnit = policy.can(InventoryFunctionKeys.unitsList);
    final canConv = policy.can(InventoryFunctionKeys.unitConversion);
    final canLookup = policy.can(InventoryFunctionKeys.masterLookup);

    // Determine effective active section based on feature-key permissions.
    final allowedSections = <String>[
      if (canCat) 'categories',
      if (canUnit) 'units',
      if (canConv) 'conversions',
    ];
    if (allowedSections.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No Categories & Units permissions enabled for this role.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    final activeSection = allowedSections.contains(_section)
        ? _section
        : allowedSections.first;

    final q = _lookupQuery.trim().toLowerCase();
    final productCounts = _buildCategoryProductCounts();
    final unitProductCounts = _buildUnitProductCounts();

    // Filter Categories by status -> hierarchy -> search
    final statusCategories = widget.snapshot.categories.where((c) {
      final isActive = InventoryService.number(c['is_active'] ?? 1) == 1;
      if (_statusFilter == 'active' && !isActive) return false;
      if (_statusFilter == 'inactive' && isActive) return false;
      return true;
    }).toList();

    final topCount = statusCategories
        .where((c) => c['parent_category_id'] == null)
        .length;
    final subCount = statusCategories.length - topCount;

    final filteredCategories = statusCategories.where((c) {
      final hasParent = c['parent_category_id'] != null;
      if (_hierarchyFilter == 'top' && hasParent) return false;
      if (_hierarchyFilter == 'sub' && !hasParent) return false;
      if (q.isEmpty) return true;
      return '${c['name']} ${c['category_code']} ${c['parent_name'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    // Filter Units by status -> precision -> search
    final statusUnits = widget.snapshot.units.where((u) {
      final isActive = InventoryService.number(u['is_active'] ?? 1) == 1;
      if (_statusFilter == 'active' && !isActive) return false;
      if (_statusFilter == 'inactive' && isActive) return false;
      return true;
    }).toList();
    final wholeUnitsCount = statusUnits
        .where((u) => InventoryService.number(u['decimal_precision']) == 0)
        .length;
    final decimalUnitsCount = statusUnits.length - wholeUnitsCount;

    final filteredUnits = statusUnits.where((u) {
      final dec = InventoryService.number(u['decimal_precision']);
      if (_unitPrecisionFilter == 'whole' && dec != 0) return false;
      if (_unitPrecisionFilter == 'decimal' && dec == 0) return false;
      if (q.isEmpty) return true;
      return '${u['unit_name']} ${u['unit_code']}'.toLowerCase().contains(q);
    }).toList();

    // Filter Conversions by search
    final filteredConversions = widget.snapshot.unitConversions.where((conv) {
      if (q.isEmpty) return true;
      return '${conv['item_name']} ${conv['item_code']} ${conv['from_unit_code']} ${conv['to_unit_code']}'
          .toLowerCase()
          .contains(q);
    }).toList();

    final addTooltip = activeSection == 'categories'
        ? 'Add Category'
        : activeSection == 'units'
        ? 'Add Unit'
        : 'Add Conversion Rule';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact Search + Add (matching Products 40px compact row)
              Row(
                children: [
                  if (canLookup)
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          key: const ValueKey('categories-search-field'),
                          onChanged: (v) => setState(() => _lookupQuery = v),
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
                            hintText: activeSection == 'categories'
                                ? 'Search category name / code'
                                : activeSection == 'units'
                                ? 'Search unit name / symbol'
                                : 'Search product / unit rule',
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
                    )
                  else
                    const Spacer(),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 86,
                    height: 40,
                    child: Tooltip(
                      message: addTooltip,
                      child: FilledButton.icon(
                        key: const ValueKey('categories-add-btn'),
                        onPressed: activeSection == 'categories'
                            ? () =>
                                  _openCategoryPage(null, initialEditMode: true)
                            : activeSection == 'units'
                            ? () => _editUnit()
                            : _addConversion,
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
                  ),
                ],
              ),

              // Row 2: Section Pills (Categories / Units / Conversions) — feature-key gated
              if (allowedSections.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      if (canCat) ...[
                        _MasterPillButton(
                          key: const ValueKey('section-tab-categories'),
                          icon: Icons.category_outlined,
                          label: 'Categories (${widget.snapshot.categories.length})',
                          selected: activeSection == 'categories',
                          onTap: () => setState(() => _section = 'categories'),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (canUnit) ...[
                        _MasterPillButton(
                          key: const ValueKey('section-tab-units'),
                          icon: Icons.straighten_outlined,
                          label: 'Units (${widget.snapshot.units.length})',
                          selected: activeSection == 'units',
                          onTap: () => setState(() => _section = 'units'),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (canConv)
                        _MasterPillButton(
                          key: const ValueKey('section-tab-conversions'),
                          icon: Icons.swap_horiz,
                          label:
                              'Conversions (${widget.snapshot.unitConversions.length})',
                          selected: activeSection == 'conversions',
                          onTap: () => setState(() => _section = 'conversions'),
                        ),
                    ],
                  ),
                ),
              ],

              // Row 3: Active / Inactive / All (for Categories & Units)
              if (activeSection == 'categories' || activeSection == 'units') ...[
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
                          key: ValueKey('categories-status-${opt.$1}'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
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
                            _hierarchyFilter = 'all';
                          }),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],

              // Row 4 (ALL sections): Sub-filter Pills + Frozen Right-Side Grid Columns & Compact Toggle
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          if (activeSection == 'categories') ...[
                            _MasterPillButton(
                              key: const ValueKey('categories-hier-all'),
                              label: 'All (${statusCategories.length})',
                              selected: _hierarchyFilter == 'all',
                              onTap: () =>
                                  setState(() => _hierarchyFilter = 'all'),
                            ),
                            const SizedBox(width: 6),
                            _MasterPillButton(
                              key: const ValueKey('categories-hier-top'),
                              label: 'Top-level ($topCount)',
                              selected: _hierarchyFilter == 'top',
                              onTap: () =>
                                  setState(() => _hierarchyFilter = 'top'),
                            ),
                            if (subCount > 0) ...[
                              const SizedBox(width: 6),
                              _MasterPillButton(
                                key: const ValueKey('categories-hier-sub'),
                                label: 'Sub-categories ($subCount)',
                                selected: _hierarchyFilter == 'sub',
                                onTap: () =>
                                    setState(() => _hierarchyFilter = 'sub'),
                              ),
                            ],
                          ] else if (activeSection == 'units') ...[
                            _MasterPillButton(
                              key: const ValueKey('units-prec-all'),
                              label: 'All (${statusUnits.length})',
                              selected: _unitPrecisionFilter == 'all',
                              onTap: () =>
                                  setState(() => _unitPrecisionFilter = 'all'),
                            ),
                            const SizedBox(width: 6),
                            _MasterPillButton(
                              key: const ValueKey('units-prec-whole'),
                              label: 'Whole ($wholeUnitsCount)',
                              selected: _unitPrecisionFilter == 'whole',
                              onTap: () => setState(
                                () => _unitPrecisionFilter = 'whole',
                              ),
                            ),
                            const SizedBox(width: 6),
                            _MasterPillButton(
                              key: const ValueKey('units-prec-decimal'),
                              label: 'Decimal ($decimalUnitsCount)',
                              selected: _unitPrecisionFilter == 'decimal',
                              onTap: () => setState(
                                () => _unitPrecisionFilter = 'decimal',
                              ),
                            ),
                          ] else ...[
                            _MasterPillButton(
                              key: const ValueKey('conv-rules-all'),
                              label: 'All Rules (${filteredConversions.length})',
                              selected: true,
                              onTap: () {},
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Frozen right-side controls matching Products & Sales Billing
                    PopupMenuButton<int>(
                      key: const ValueKey('categories-grid-columns'),
                      tooltip: 'Grid columns',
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
                              key: ValueKey('categories-grid-col-$col'),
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
                      key: const ValueKey('categories-result-density'),
                      tooltip: _compact ? 'Expand grid cards' : 'Compact list',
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

        // Main Content Area
        Expanded(
          child: activeSection == 'categories'
              ? _buildCategoriesBody(
                  colors: colors,
                  categories: filteredCategories,
                  productCounts: productCounts,
                )
              : activeSection == 'units'
              ? _buildUnitsBody(
                  theme: theme,
                  colors: colors,
                  units: filteredUnits,
                  unitProductCounts: unitProductCounts,
                )
              : _buildConversionsBody(
                  theme: theme,
                  colors: colors,
                  conversions: filteredConversions,
                ),
        ),
      ],
    );
  }

  Widget _buildCategoriesBody({
    required ColorScheme colors,
    required List<Map<String, Object?>> categories,
    required Map<int, int> productCounts,
  }) {
    if (categories.isEmpty) {
      return _EmptyMasterBox(
        icon: Icons.category_outlined,
        message: 'No matching categories found.',
      );
    }
    if (_compact) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final row = categories[index];
          final id = InventoryService.number(row['category_id']);
          return _InventoryCompactCategoryRow(
            key: ValueKey('inventory-category-card-$id'),
            category: row,
            productCount: productCounts[id] ?? 0,
            onTap: () => _openCategoryPage(row),
          );
        },
      );
    }
    return LayoutBuilder(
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
        final tileWidth = ((width - 24 - (cols - 1) * 10) / cols).clamp(
          80.0,
          320.0,
        );
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        // Exact 1:1 square image box matching 480x480 / 512x512 square thumbs.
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
          itemCount: categories.length,
          itemBuilder: (context, index) {
            final row = categories[index];
            final id = InventoryService.number(row['category_id']);
            return _InventoryCategoryGridCard(
              key: ValueKey('inventory-category-card-$id'),
              category: row,
              productCount: productCounts[id] ?? 0,
              onTap: () => _openCategoryPage(row),
            );
          },
        );
      },
    );
  }

  Widget _buildUnitsBody({
    required ThemeData theme,
    required ColorScheme colors,
    required List<Map<String, Object?>> units,
    required Map<int, int> unitProductCounts,
  }) {
    if (units.isEmpty) {
      return const _EmptyMasterBox(
        icon: Icons.straighten_outlined,
        message: 'No matching units found.',
      );
    }
    if (_compact) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
        itemCount: units.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final unit = units[index];
          final id = InventoryService.number(unit['unit_id']);
          final isActive = InventoryService.number(unit['is_active'] ?? 1) == 1;
          final count = unitProductCounts[id] ?? 0;
          return Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.85),
              ),
            ),
            child: ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              onTap: () => _editUnit(unit),
              leading: EntityImageAvatar(
                entityKind: 'unit',
                entityUid: '${unit['unit_uid'] ?? ''}',
                label: '${unit['unit_name'] ?? ''}',
                size: 40,
                inactive: !isActive,
              ),
              title: Text(
                '${unit['unit_name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '${unit['unit_code']} · ${unit['decimal_precision']} dec${isActive ? '' : ' · Inactive'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isActive ? colors.onSurfaceVariant : colors.error,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$count ${count == 1 ? 'item' : 'items'}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ),
          );
        },
      );
    }
    return LayoutBuilder(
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
        final tileWidth = ((width - 24 - (cols - 1) * 10) / cols).clamp(
          80.0,
          320.0,
        );
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        // Exact 1:1 square image box matching Products & Categories HD cards.
        final imageHeight = tileWidth;
        final footerHeight = (54.0 * textScale).clamp(52.0, 84.0);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisExtent: imageHeight + footerHeight,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: units.length,
          itemBuilder: (context, index) {
            final unit = units[index];
            final id = InventoryService.number(unit['unit_id']);
            return _InventoryUnitGridCard(
              key: ValueKey('inventory-unit-card-$id'),
              unit: unit,
              productCount: unitProductCounts[id] ?? 0,
              onTap: () => _editUnit(unit),
            );
          },
        );
      },
    );
  }

  Widget _buildConversionsBody({
    required ThemeData theme,
    required ColorScheme colors,
    required List<Map<String, Object?>> conversions,
  }) {
    if (conversions.isEmpty) {
      return const _EmptyMasterBox(
        icon: Icons.compare_arrows_outlined,
        message: 'No unit conversion rules configured yet.',
      );
    }
    if (_compact) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
        itemCount: conversions.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final conv = conversions[index];
          return Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.85),
              ),
            ),
            child: ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.compare_arrows_outlined,
                  color: colors.secondary,
                  size: 20,
                ),
              ),
              title: Text(
                '${conv['item_name']} (${conv['item_code']})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                '1 ${conv['from_unit_code']} = ${conv['numerator']}/${conv['denominator']} ${conv['to_unit_code']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              trailing: IconButton(
                tooltip: 'Archive conversion rule',
                icon: Icon(Icons.delete_outline, color: colors.error, size: 19),
                onPressed: () => _archiveConversion(conv),
              ),
            ),
          );
        },
      );
    }
    return LayoutBuilder(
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
        final tileWidth = ((width - 24 - (cols - 1) * 10) / cols).clamp(
          80.0,
          320.0,
        );
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final heroHeight = (tileWidth * 0.72).clamp(108.0, 210.0);
        final footerHeight = (56.0 * textScale).clamp(54.0, 86.0);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisExtent: heroHeight + footerHeight,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: conversions.length,
          itemBuilder: (context, index) {
            final conv = conversions[index];
            final converted = InventoryService.quantity(
              InventoryService.convertQuantityMilli(
                qtyMilli: 1000,
                numerator: InventoryService.number(conv['numerator']),
                denominator: InventoryService.number(conv['denominator']),
              ),
            );
            return Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              elevation: 1,
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.85),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                colors.surfaceContainerHighest.withValues(
                                  alpha: 0.5,
                                ),
                                colors.secondaryContainer.withValues(
                                  alpha: 0.55,
                                ),
                              ],
                            ),
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '1 ${conv['from_unit_code']}',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w900,
                                          color: colors.primary,
                                        ),
                                  ),
                                  Icon(
                                    Icons.swap_vert_rounded,
                                    size: 18,
                                    color: colors.secondary,
                                  ),
                                  Text(
                                    '$converted ${conv['to_unit_code']}',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w900,
                                          color: colors.secondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IconButton(
                            tooltip: 'Archive conversion rule',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: colors.surface.withValues(
                                alpha: 0.9,
                              ),
                            ),
                            icon: Icon(
                              Icons.delete_outline,
                              color: colors.error,
                              size: 17,
                            ),
                            onPressed: () => _archiveConversion(conv),
                          ),
                        ),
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
                              '${conv['numerator']}/${conv['denominator']}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: colors.secondary,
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
                          '${conv['item_name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${conv['item_code']} · ${conv['from_unit_code']} → ${conv['to_unit_code']}',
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
            );
          },
        );
      },
    );
  }
}

class _EmptyMasterBox extends StatelessWidget {
  const _EmptyMasterBox({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.all(14),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
        width: double.infinity,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: 0.22),
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: colors.primary),
            const SizedBox(height: 10),
            Text(message),
          ],
        ),
      ),
    );
  }
}

class _MasterPillButton extends StatelessWidget {
  const _MasterPillButton({
    super.key,
    this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData? icon;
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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: selected ? colors.onPrimary : colors.primary,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? colors.onPrimary : colors.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InventoryCategoryGridCard extends StatefulWidget {
  const _InventoryCategoryGridCard({
    super.key,
    required this.category,
    required this.productCount,
    required this.onTap,
  });

  final Map<String, Object?> category;
  final int productCount;
  final VoidCallback onTap;

  @override
  State<_InventoryCategoryGridCard> createState() =>
      _InventoryCategoryGridCardState();
}

class _InventoryCategoryGridCardState
    extends State<_InventoryCategoryGridCard> {
  String? _resolvedPath;
  int _req = 0;

  String get _uid => '${widget.category['category_uid'] ?? ''}'.trim();

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant _InventoryCategoryGridCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ('${oldWidget.category['category_uid'] ?? ''}' != _uid) {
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
    if (engine.hasCached('category', _uid)) {
      _resolvedPath = engine.cachedPathSync('category', _uid);
      return;
    }
    engine.resolveExisting(entityKind: 'category', entityUid: _uid).then((res) {
      if (!mounted || req != _req) return;
      final next = res?.preferredThumbPath;
      if (next != _resolvedPath) setState(() => _resolvedPath = next);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final row = widget.category;
    final isActive = InventoryService.number(row['is_active'] ?? 1) == 1;
    final name = '${row['name'] ?? ''}';
    final code = '${row['category_code'] ?? ''}';
    final parentName = row['parent_name']?.toString().trim() ?? '';

    final statusBg = isActive
        ? colors.surface.withValues(alpha: 0.92)
        : colors.errorContainer;
    final statusFg = isActive ? colors.onSurface : colors.onErrorContainer;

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
                          _uid.isNotEmpty && engine.hasCached('category', _uid)
                          ? engine.cachedPathSync('category', _uid)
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
                            errorBuilder: (_, _, _) =>
                                _fallback(colors, name, isActive),
                          ),
                        );
                      }
                      return _fallback(colors, name, isActive);
                    },
                  ),
                  // Top-left Active / Inactive pill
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
                        isActive ? 'Active' : 'Inactive',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: statusFg,
                        ),
                      ),
                    ),
                  ),
                  // Bottom-left Product Count pill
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
                        '${widget.productCount} ${widget.productCount == 1 ? 'item' : 'items'}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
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
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    parentName.isEmpty ? '$code · Top-level' : '$code · $parentName',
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

  Widget _fallback(ColorScheme colors, String name, bool isActive) => Container(
    color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
    child: Center(
      child: Icon(
        ImageProcessEngine.defaultIconFor(
          entityKind: 'category',
          label: name,
        ),
        size: 38,
        color: isActive ? colors.primary : colors.outline,
      ),
    ),
  );
}

class _InventoryCompactCategoryRow extends StatelessWidget {
  const _InventoryCompactCategoryRow({
    super.key,
    required this.category,
    required this.productCount,
    required this.onTap,
  });

  final Map<String, Object?> category;
  final int productCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isActive = InventoryService.number(category['is_active'] ?? 1) == 1;
    final name = '${category['name'] ?? ''}';
    final code = '${category['category_code'] ?? ''}';
    final parentName = category['parent_name']?.toString().trim() ?? '';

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
          entityKind: 'category',
          entityUid: '${category['category_uid'] ?? ''}',
          label: name,
          size: 40,
          inactive: !isActive,
        ),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          '$code · ${parentName.isEmpty ? 'Top-level' : parentName}${isActive ? '' : ' · Inactive'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: isActive ? colors.onSurfaceVariant : colors.error,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$productCount ${productCount == 1 ? 'item' : 'items'}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }
}

class _InventoryUnitGridCard extends StatefulWidget {
  const _InventoryUnitGridCard({
    super.key,
    required this.unit,
    required this.productCount,
    required this.onTap,
  });

  final Map<String, Object?> unit;
  final int productCount;
  final VoidCallback onTap;

  @override
  State<_InventoryUnitGridCard> createState() => _InventoryUnitGridCardState();
}

class _InventoryUnitGridCardState extends State<_InventoryUnitGridCard> {
  String? _resolvedPath;
  int _req = 0;

  String get _uid => '${widget.unit['unit_uid'] ?? ''}'.trim();

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant _InventoryUnitGridCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ('${oldWidget.unit['unit_uid'] ?? ''}' != _uid) {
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
    if (engine.hasCached('unit', _uid)) {
      _resolvedPath = engine.cachedPathSync('unit', _uid);
      return;
    }
    engine.resolveExisting(entityKind: 'unit', entityUid: _uid).then((res) {
      if (!mounted || req != _req) return;
      final next = res?.preferredThumbPath;
      if (next != _resolvedPath) setState(() => _resolvedPath = next);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unit = widget.unit;
    final isActive = InventoryService.number(unit['is_active'] ?? 1) == 1;
    final code = '${unit['unit_code'] ?? ''}';
    final name = '${unit['unit_name'] ?? ''}';
    final dec = InventoryService.number(unit['decimal_precision']);
    final count = widget.productCount;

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
                          _uid.isNotEmpty && engine.hasCached('unit', _uid)
                          ? engine.cachedPathSync('unit', _uid)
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
                            errorBuilder: (_, _, _) =>
                                _monogramFallback(theme, colors, code, isActive),
                          ),
                        );
                      }
                      return _monogramFallback(theme, colors, code, isActive);
                    },
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? colors.surface.withValues(alpha: 0.92)
                            : colors.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isActive ? 'Active' : 'Inactive',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isActive
                              ? colors.onSurface
                              : colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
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
                        dec == 0 ? 'Whole' : '$dec dec',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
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
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$code · $count ${count == 1 ? 'item' : 'items'}',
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

  Widget _monogramFallback(
    ThemeData theme,
    ColorScheme colors,
    String code,
    bool isActive,
  ) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          colors.surfaceContainerHighest.withValues(alpha: 0.55),
          colors.primaryContainer.withValues(alpha: 0.42),
        ],
      ),
    ),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.straighten_outlined,
            size: 26,
            color: isActive
                ? colors.primary.withValues(alpha: 0.7)
                : colors.outline,
          ),
          const SizedBox(height: 2),
          Text(
            code,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              color: isActive ? colors.primary : colors.outline,
            ),
          ),
        ],
      ),
    ),
  );
}

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({required this.existing, required this.service});

  final Map<String, Object?>? existing;
  final InventoryService service;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late final TextEditingController _nameField = TextEditingController(
    text: '${widget.existing?['unit_name'] ?? ''}',
  );
  late final TextEditingController _codeField = TextEditingController(
    text: '${widget.existing?['unit_code'] ?? ''}',
  );
  late int _precision = InventoryService.number(
    widget.existing?['decimal_precision'] ?? 3,
  );
  late bool _isActive =
      InventoryService.number(widget.existing?['is_active'] ?? 1) == 1;
  late final String _imageUid =
      '${widget.existing?['unit_uid'] ?? 'draft_unit_${DateTime.now().microsecondsSinceEpoch}'}';
  bool _hasPickedImage = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameField.addListener(_onNameChanged);
  }

  void _onNameChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameField.removeListener(_onNameChanged);
    _nameField.dispose();
    _codeField.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final savedId = await widget.service.saveUnit(
        unitId: widget.existing == null
            ? null
            : InventoryService.number(widget.existing!['unit_id']),
        unitCode: _codeField.text.trim(),
        unitName: _nameField.text.trim(),
        decimalPrecision: _precision,
        isActive: _isActive,
      );
      if (_hasPickedImage && widget.existing == null) {
        final db = await widget.service.database.open();
        final rows = await db.query(
          'mst_units',
          columns: ['unit_uid'],
          where: 'unit_id=?',
          whereArgs: [savedId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final realUid = '${rows.single['unit_uid'] ?? ''}';
          if (realUid.isNotEmpty) {
            await ImageProcessEngine.instance.promoteDraft(
              entityKind: 'unit',
              fromUid: _imageUid,
              toUid: realUid,
              entityName: _nameField.text.trim(),
            );
          }
        }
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
    title: Text(widget.existing == null ? 'Add unit' : 'Edit unit'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 390,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameField,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Unit name * (e.g. Kilogram)',
              ),
            ),
            const SizedBox(height: 10),
            EntityImagePickerField(
              entityKind: 'unit',
              entityUid: _imageUid,
              label: _nameField.text,
              labelController: _nameField,
              onChanged: (img) => _hasPickedImage = img != null,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _codeField,
              readOnly: widget.existing != null,
              decoration: const InputDecoration(
                labelText: 'Short symbol (optional, e.g. KG)',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: _precision,
              decoration: const InputDecoration(
                labelText: 'Decimal precision (0–3)',
              ),
              items: const [
                DropdownMenuItem(value: 0, child: Text('0 (Whole units)')),
                DropdownMenuItem(value: 1, child: Text('1 decimal')),
                DropdownMenuItem(value: 2, child: Text('2 decimals')),
                DropdownMenuItem(value: 3, child: Text('3 decimals')),
              ],
              onChanged: (v) => setState(() => _precision = v ?? 3),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active'),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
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

class _ConversionDialog extends StatefulWidget {
  const _ConversionDialog({
    required this.products,
    required this.units,
    required this.service,
  });

  final List<Map<String, Object?>> products;
  final List<Map<String, Object?>> units;
  final InventoryService service;

  @override
  State<_ConversionDialog> createState() => _ConversionDialogState();
}

class _ConversionDialogState extends State<_ConversionDialog> {
  late int _itemId = InventoryService.number(widget.products.first['item_id']);
  late String _fromUid = '${widget.units.first['unit_uid']}';
  late String _toUid = '${widget.units[1]['unit_uid']}';
  final _numField = TextEditingController(text: '12');
  final _denField = TextEditingController(text: '1');
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _numField.dispose();
    _denField.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveUnitConversion(
        itemId: _itemId,
        fromUnitUid: _fromUid,
        toUnitUid: _toUid,
        numerator: int.parse(_numField.text.trim()),
        denominator: int.parse(_denField.text.trim()),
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
    title: const Text('Add unit conversion'),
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
                for (final p in widget.products)
                  DropdownMenuItem(
                    value: InventoryService.number(p['item_id']),
                    child: Text('${p['item_name']}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _itemId = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _fromUid,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'From unit (e.g. BOX) *',
              ),
              items: [
                for (final u in widget.units)
                  DropdownMenuItem(
                    value: '${u['unit_uid']}',
                    child: Text('${u['unit_name']} (${u['unit_code']})'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _fromUid = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _toUid,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'To base unit (e.g. PCS) *',
              ),
              items: [
                for (final u in widget.units)
                  DropdownMenuItem(
                    value: '${u['unit_uid']}',
                    child: Text('${u['unit_name']} (${u['unit_code']})'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _toUid = v);
              },
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _numField,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Numerator *'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _denField,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Denominator *',
                    ),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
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
        child: Text(_saving ? 'Saving...' : 'Save rule'),
      ),
    ],
  );
}
