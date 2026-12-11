import 'package:flutter/material.dart';

import '../../database/app_database.dart';
import '../image_process/image_process_engine.dart';

/// A single suggestion item shown in Google-style autocomplete dropdowns.
class SuggestionOption {
  const SuggestionOption({
    required this.label,
    this.subtitle,
    this.valueId,
    this.valueCode,
    this.icon,
    this.imagePath,
    this.fromDatabase = false,
  });

  final String label;
  final String? subtitle;
  final int? valueId;
  final String? valueCode;
  final IconData? icon;
  final String? imagePath;
  final bool fromDatabase;
}

/// Centralized Google-search-style autocomplete suggestion engine
/// (`lib/core/common/dropdown_suggestion/`).
///
/// Combines:
/// 1. Curated built-in master suggestions with default icons (categories,
///    products, units, expense heads, asset categories, return reasons) so
///    businesses get clean standardized names right away.
/// 2. Live SQLite table suggestions (customers, suppliers, products,
///    categories, units, staff, branches, assets) so existing records appear
///    as the user types.
/// 3. Free-text entry is ALWAYS accepted — never forces picking from the list.
class DropdownSuggestionEngine {
  DropdownSuggestionEngine._();

  static const Map<String, List<String>> _curatedDefaults = {
    'category': [
      'Bakery & Cakes',
      'Beverages & Tea',
      'Dairy & Milk',
      'Snacks & Savouries',
      'Sweets & Mithai',
      'Bread & Buns',
      'Groceries & Staples',
      'Fruits & Vegetables',
      'Chocolates & Ice Cream',
      'Spices & Masala',
      'Personal Care',
      'Household & Cleaning',
      'Stationery & Packaging',
      'Electronics & Accessories',
      'Pharmacy & Healthcare',
    ],
    'product': [
      'Sweet Bread',
      'Milk Bread',
      'Butter Bun',
      'Cream Bun',
      'Veg Puff',
      'Egg Puff',
      'Samosa',
      'Masala Tea',
      'Filter Coffee',
      'Cold Milk',
      'Badam Milk',
      'Black Forest Cake',
      'Plum Cake',
      'Butter Biscuit',
      'Salt Biscuit',
      'Mixture',
      'Murukku',
      'Laddu',
      'Mysore Pak',
      'Curd 500ml',
      'Fresh Paneer',
      'Mineral Water 1L',
    ],
    'unit': [
      'Pieces',
      'Kilogram',
      'Gram',
      'Litre',
      'Millilitre',
      'Box',
      'Packet',
      'Dozen',
      'Bottle',
      'Tray',
      'Bag',
      'Tin',
    ],
    'expense': [
      'Shop Rent',
      'Electricity Bill',
      'Staff Salary & Wages',
      'Gas & Fuel',
      'Transport & Delivery',
      'Packaging Material',
      'Equipment Maintenance',
      'Internet & Phone',
      'Cleaning & Supplies',
      'Tea & Refreshments',
      'Printing & Stationery',
      'Miscellaneous',
    ],
    'asset': [
      'POS Billing Terminal',
      'Thermal Receipt Printer',
      'Barcode Scanner',
      'Cash Drawer',
      'Display Refrigerator',
      'Deep Freezer',
      'Bakery Deck Oven',
      'Dough Mixer',
      'Air Conditioner',
      'CCTV Camera System',
      'Inverter & Battery',
      'Delivery Vehicle',
    ],
    'return_reason': [
      'Damaged / Defective',
      'Expired / Near Expiry',
      'Wrong Item Supplied',
      'Customer Changed Mind',
      'Quality Issue',
      'Billing Error',
    ],
  };

  /// Returns curated default suggestions filtered by [query].
  static List<SuggestionOption> defaultSuggestions(
    String kind, {
    String query = '',
  }) {
    final list = _curatedDefaults[kind.toLowerCase()] ?? const <String>[];
    final q = query.trim().toLowerCase();
    return [
      for (final item in list)
        if (q.isEmpty || item.toLowerCase().contains(q))
          SuggestionOption(
            label: item,
            subtitle: 'Suggested default',
            icon: ImageProcessEngine.defaultIconFor(
              entityKind: kind,
              label: item,
            ),
          ),
    ];
  }

  /// Queries live local SQLite records for a domain and merges with curated
  /// defaults (DB records appear first, deduplicated case-insensitively).
  static Future<List<SuggestionOption>> querySuggestions({
    required AppDatabase? database,
    required String kind,
    String query = '',
    int limit = 25,
  }) async {
    final q = query.trim().toLowerCase();
    final results = <SuggestionOption>[];
    final seen = <String>{};

    if (database != null && database.tenantUid != null) {
      try {
        final db = await database.open();
        final tenant = database.tenantUid;
        final like = '%$q%';
        switch (kind.toLowerCase()) {
          case 'category':
            final rows = await db.query(
              'mst_categories',
              columns: ['category_id', 'category_code', 'name'],
              where: tenant != null
                  ? 'tenant_uid=? AND deleted_at_ms IS NULL AND LOWER(name) LIKE ?'
                  : 'deleted_at_ms IS NULL AND LOWER(name) LIKE ?',
              whereArgs: tenant != null ? [tenant, like] : [like],
              orderBy: 'sort_order ASC, name ASC',
              limit: limit,
            );
            for (final r in rows) {
              final label = '${r['name'] ?? ''}';
              if (seen.add(label.toLowerCase())) {
                results.add(SuggestionOption(
                  label: label,
                  subtitle: '${r['category_code'] ?? ''} · Saved',
                  valueId: r['category_id'] as int?,
                  valueCode: r['category_code']?.toString(),
                  icon: ImageProcessEngine.defaultIconFor(
                    entityKind: 'category',
                    label: label,
                  ),
                  fromDatabase: true,
                ));
              }
            }
          case 'product':
            final rows = await db.query(
              'mst_items',
              columns: ['item_id', 'item_code', 'item_name', 'barcode'],
              where: tenant != null
                  ? 'tenant_uid=? AND deleted_at_ms IS NULL AND (LOWER(item_name) LIKE ? OR LOWER(item_code) LIKE ?)'
                  : 'deleted_at_ms IS NULL AND (LOWER(item_name) LIKE ? OR LOWER(item_code) LIKE ?)',
              whereArgs: tenant != null ? [tenant, like, like] : [like, like],
              orderBy: 'item_name ASC',
              limit: limit,
            );
            for (final r in rows) {
              final label = '${r['item_name'] ?? ''}';
              if (seen.add(label.toLowerCase())) {
                results.add(SuggestionOption(
                  label: label,
                  subtitle: '${r['item_code'] ?? ''} · Saved',
                  valueId: r['item_id'] as int?,
                  valueCode: r['item_code']?.toString(),
                  icon: ImageProcessEngine.defaultIconFor(
                    entityKind: 'product',
                    label: label,
                  ),
                  fromDatabase: true,
                ));
              }
            }
          case 'customer':
          case 'supplier':
            final partyType = kind.toLowerCase() == 'customer'
                ? 'CUSTOMER'
                : 'SUPPLIER';
            final rows = await db.query(
              'mst_parties',
              columns: ['party_id', 'party_uid', 'party_name', 'phone'],
              where: tenant != null
                  ? 'tenant_uid=? AND party_type IN (?,\'BOTH\') AND deleted_at_ms IS NULL AND (LOWER(party_name) LIKE ? OR LOWER(COALESCE(phone, \'\')) LIKE ?)'
                  : 'party_type IN (?,\'BOTH\') AND deleted_at_ms IS NULL AND (LOWER(party_name) LIKE ? OR LOWER(COALESCE(phone, \'\')) LIKE ?)',
              whereArgs: tenant != null
                  ? [tenant, partyType, like, like]
                  : [partyType, like, like],
              orderBy: 'party_name ASC',
              limit: limit,
            );
            for (final r in rows) {
              final label = '${r['party_name'] ?? ''}';
              if (seen.add(label.toLowerCase())) {
                final phone = r['phone']?.toString() ?? '';
                results.add(SuggestionOption(
                  label: label,
                  subtitle: phone.isNotEmpty ? phone : partyType,
                  valueId: r['party_id'] as int?,
                  valueCode: r['party_uid']?.toString(),
                  icon: ImageProcessEngine.defaultIconFor(
                    entityKind: kind,
                    label: label,
                  ),
                  fromDatabase: true,
                ));
              }
            }
          case 'unit':
            final rows = await db.query(
              'mst_units',
              columns: ['unit_id', 'unit_code', 'unit_name'],
              where: 'deleted_at_ms IS NULL AND (LOWER(unit_name) LIKE ? OR LOWER(unit_code) LIKE ?)',
              whereArgs: [like, like],
              orderBy: 'unit_name ASC',
              limit: limit,
            );
            for (final r in rows) {
              final label = '${r['unit_name'] ?? ''}';
              if (seen.add(label.toLowerCase())) {
                results.add(SuggestionOption(
                  label: label,
                  subtitle: '${r['unit_code'] ?? ''} · Saved',
                  valueId: r['unit_id'] as int?,
                  valueCode: r['unit_code']?.toString(),
                  icon: Icons.straighten_outlined,
                  fromDatabase: true,
                ));
              }
            }
          case 'employee':
          case 'staff':
            final rows = await db.query(
              'org_users',
              columns: ['user_id', 'display_name', 'status'],
              where: 'deleted_at_ms IS NULL AND LOWER(display_name) LIKE ?',
              whereArgs: [like],
              orderBy: 'display_name ASC',
              limit: limit,
            );
            for (final r in rows) {
              final label = '${r['display_name'] ?? ''}';
              if (seen.add(label.toLowerCase())) {
                results.add(SuggestionOption(
                  label: label,
                  subtitle: '${r['status'] ?? ''}',
                  valueId: r['user_id'] as int?,
                  valueCode: '${r['user_id'] ?? ''}',
                  icon: Icons.badge_outlined,
                  fromDatabase: true,
                ));
              }
            }
        }
      } catch (_) {
        // Fallback smoothly to curated defaults if table not yet seeded.
      }
    }

    for (final def in defaultSuggestions(kind, query: query)) {
      if (seen.add(def.label.toLowerCase())) {
        results.add(def);
      }
    }
    return results.take(limit).toList(growable: false);
  }
}

/// Reusable Google-search-style autocomplete text field widget.
/// Accepts BOTH picked suggestions AND any custom free-text typed by the user.
class SmartSuggestionField extends StatefulWidget {
  const SmartSuggestionField({
    super.key,
    required this.controller,
    required this.kind,
    required this.labelText,
    this.database,
    this.hintText,
    this.autofocus = false,
    this.onSelected,
  });

  final TextEditingController controller;
  final String kind;
  final String labelText;
  final AppDatabase? database;
  final String? hintText;
  final bool autofocus;
  final ValueChanged<SuggestionOption>? onSelected;

  @override
  State<SmartSuggestionField> createState() => _SmartSuggestionFieldState();
}

class _SmartSuggestionFieldState extends State<SmartSuggestionField> {
  List<SuggestionOption> _options = const [];

  @override
  void initState() {
    super.initState();
    _load(widget.controller.text);
  }

  Future<void> _load(String query) async {
    final items = await DropdownSuggestionEngine.querySuggestions(
      database: widget.database,
      kind: widget.kind,
      query: query,
      limit: 12,
    );
    if (mounted) setState(() => _options = items);
  }

  @override
  Widget build(BuildContext context) {
    return Autocomplete<SuggestionOption>(
      initialValue: TextEditingValue(text: widget.controller.text),
      displayStringForOption: (opt) => opt.label,
      optionsBuilder: (textEditingValue) {
        final q = textEditingValue.text.trim().toLowerCase();
        if (q.isEmpty) return _options.take(8);
        return _options
            .where(
              (o) =>
                  o.label.toLowerCase().contains(q) ||
                  (o.subtitle?.toLowerCase().contains(q) ?? false),
            )
            .take(8);
      },
      onSelected: (opt) {
        widget.controller.text = opt.label;
        widget.onSelected?.call(opt);
      },
      fieldViewBuilder: (context, textController, focusNode, onFieldSubmitted) {
        return TextField(
          controller: textController,
          focusNode: focusNode,
          autofocus: widget.autofocus,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            suffixIcon: Icon(
              ImageProcessEngine.defaultIconFor(
                entityKind: widget.kind,
                label: textController.text,
              ),
              size: 18,
            ),
          ),
          onChanged: (val) {
            widget.controller.text = val;
            _load(val);
          },
          onSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 380),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: options.length,
              itemBuilder: (context, index) {
                final opt = options.elementAt(index);
                return ListTile(
                  dense: true,
                  leading: Icon(
                    opt.icon ??
                        ImageProcessEngine.defaultIconFor(
                          entityKind: widget.kind,
                          label: opt.label,
                        ),
                    size: 18,
                  ),
                  title: Text(opt.label),
                  subtitle: opt.subtitle == null ? null : Text(opt.subtitle!),
                  onTap: () => onSelected(opt),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
