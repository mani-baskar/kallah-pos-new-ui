import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../database/app_database.dart';
import 'controlling/controlling_engine.dart';
import 'module_foundation/module_foundation.dart';

/// Common extensible branch-scoped JSON feature store backed by `app_settings`
/// (`scope_type = 'BRANCH'`) and replicated via `branch_settings` v2 sync.
///
/// New features can store arbitrary structured JSON payloads under a namespaced
/// `setting_key` without adding dedicated SQLite/MySQL tables per feature.
abstract final class FeatureJsonStore {
  static const String extFeatureConfigKey = 'ext.feature_config';
  static const String printCategoriesKey = 'inventory.print_categories';
  static const String productPrintRulesKey = 'inventory.product_print_rules';

  static Future<Map<String, dynamic>> readBranchJson(
    AppDatabase database,
    String settingKey,
  ) async {
    final branchUid = (database.branchUid ?? '').trim();
    if (branchUid.isEmpty) return <String, dynamic>{};
    try {
      final db = await database.open();
      final rows = await db.query(
        'app_settings',
        columns: ['value_json'],
        where:
            "scope_type='BRANCH' AND scope_uid=? AND setting_key=? AND deleted_at_ms IS NULL",
        whereArgs: [branchUid, settingKey],
        limit: 1,
      );
      if (rows.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode('${rows.single['value_json']}');
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  static Future<void> writeBranchJson(
    AppDatabase database,
    String settingKey,
    Map<String, dynamic> payload, {
    ControllingEngine? controller,
  }) async {
    final branchUid = (database.branchUid ?? '').trim();
    if (branchUid.isEmpty) return;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final encoded = jsonEncode(payload);
    final settingUid = 'branch:$branchUid:$settingKey';

    Future<void> upsertLocal(Transaction txn) async {
      final existing = await txn.query(
        'app_settings',
        columns: ['setting_id', 'row_version'],
        where: "scope_type='BRANCH' AND scope_uid=? AND setting_key=?",
        whereArgs: [branchUid, settingKey],
        limit: 1,
      );
      if (existing.isEmpty) {
        await txn.insert('app_settings', {
          'setting_uid': settingUid,
          'scope_type': 'BRANCH',
          'scope_uid': branchUid,
          'setting_key': settingKey,
          'value_json': encoded,
          'row_version': 1,
          'last_updated': now,
          'deleted_at_ms': null,
          'sync_status': 'SYNCED',
        });
      } else {
        final nextVer = ((existing.single['row_version'] as int?) ?? 1) + 1;
        await txn.update(
          'app_settings',
          {
            'value_json': encoded,
            'row_version': nextVer,
            'last_updated': now,
            'deleted_at_ms': null,
            'sync_status': 'SYNCED',
          },
          where: 'setting_id=?',
          whereArgs: [existing.single['setting_id']],
        );
      }
    }

    if (controller != null && controller.canCommitBusiness) {
      try {
        final foundation = ModuleFoundation(
          database,
          moduleCode: 'inventory',
          controller: controller,
        );
        await foundation.commitEnvelope<void>(
          canonicalKey: 'inventory.products.update',
          domain: 'branch_settings',
          aggregateUid: settingUid,
          auditAction: 'SAVE_FEATURE_JSON',
          commandBody: {
            'action': 'upsert',
            'setting_code': settingKey,
            'value': payload,
          },
          writeLocal: (txn, _) => upsertLocal(txn),
        );
        return;
      } catch (_) {
        // Fallback to direct local SQLite persistence if lease/domain is unavailable.
      }
    }

    await database.transaction((txn) => upsertLocal(txn));
  }
}

class PrintCategory {
  const PrintCategory({required this.id, required this.name});

  final String id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  static PrintCategory? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    final name = '${raw['name'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty) return null;
    return PrintCategory(id: id, name: name);
  }
}

class ProductPrintRule {
  const ProductPrintRule({this.autoPrint = false, this.categoryId});

  final bool autoPrint;
  final String? categoryId;

  Map<String, dynamic> toJson() => {
    'auto_print': autoPrint,
    if (categoryId != null && categoryId!.trim().isNotEmpty)
      'category_id': categoryId!.trim(),
  };

  static ProductPrintRule fromJson(Object? raw) {
    if (raw is! Map) return const ProductPrintRule();
    final auto = raw['auto_print'] == true;
    final cat = '${raw['category_id'] ?? ''}'.trim();
    return ProductPrintRule(
      autoPrint: auto,
      categoryId: cat.isEmpty ? null : cat,
    );
  }
}

class PrintCategorySnapshot {
  const PrintCategorySnapshot({
    required this.categories,
    required this.rulesByItemUid,
  });

  final List<PrintCategory> categories;
  final Map<String, ProductPrintRule> rulesByItemUid;

  PrintCategory? categoryById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  ProductPrintRule ruleFor(String? itemUid) {
    if (itemUid == null || itemUid.isEmpty) return const ProductPrintRule();
    return rulesByItemUid[itemUid] ?? const ProductPrintRule();
  }
}

/// Manages branch Print Categories and per-product auto-print rules using
/// [FeatureJsonStore] (no extra schema tables needed).
abstract final class PrintCategoryStore {
  static const List<PrintCategory> defaultCategories = [
    PrintCategory(id: 'print_cat_1', name: 'Print Cat 1 (Tea / Hot)'),
    PrintCategory(id: 'print_cat_2', name: 'Print Cat 2 (Snacks / Parcel)'),
  ];

  static Future<PrintCategorySnapshot> load(AppDatabase database) async {
    final rawCats = await FeatureJsonStore.readBranchJson(
      database,
      FeatureJsonStore.printCategoriesKey,
    );
    final parsedCats = <PrintCategory>[];
    final items = rawCats['categories'];
    if (items is List) {
      for (final item in items) {
        final c = PrintCategory.fromJson(item);
        if (c != null) parsedCats.add(c);
      }
    }
    final categories = parsedCats.isEmpty ? defaultCategories : parsedCats;

    final rawRules = await FeatureJsonStore.readBranchJson(
      database,
      FeatureJsonStore.productPrintRulesKey,
    );
    final rules = <String, ProductPrintRule>{};
    final map = rawRules['items'];
    if (map is Map) {
      for (final entry in map.entries) {
        final uid = '${entry.key}'.trim();
        if (uid.isNotEmpty) {
          rules[uid] = ProductPrintRule.fromJson(entry.value);
        }
      }
    }
    return PrintCategorySnapshot(categories: categories, rulesByItemUid: rules);
  }

  static Future<List<PrintCategory>> addCategory(
    AppDatabase database,
    String name, {
    ControllingEngine? controller,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const FormatException('Category name is required.');
    final current = await load(database);
    final existing = current.categories.where(
      (c) => c.name.toLowerCase() == clean.toLowerCase(),
    );
    if (existing.isNotEmpty) return current.categories;
    final id = 'print_cat_${DateTime.now().millisecondsSinceEpoch}';
    final updated = [...current.categories, PrintCategory(id: id, name: clean)];
    await FeatureJsonStore.writeBranchJson(
      database,
      FeatureJsonStore.printCategoriesKey,
      {'categories': [for (final c in updated) c.toJson()]},
      controller: controller,
    );
    return updated;
  }

  static Future<void> saveProductRule(
    AppDatabase database, {
    required String itemUid,
    required bool autoPrint,
    String? categoryId,
    ControllingEngine? controller,
  }) async {
    final uid = itemUid.trim();
    if (uid.isEmpty) return;
    final current = await load(database);
    final next = Map<String, ProductPrintRule>.of(current.rulesByItemUid);
    if (!autoPrint) {
      next.remove(uid);
    } else {
      final resolvedCat = (categoryId ?? '').trim().isNotEmpty
          ? categoryId!.trim()
          : current.categories.first.id;
      next[uid] = ProductPrintRule(autoPrint: true, categoryId: resolvedCat);
    }
    await FeatureJsonStore.writeBranchJson(
      database,
      FeatureJsonStore.productPrintRulesKey,
      {
        'items': {for (final e in next.entries) e.key: e.value.toJson()},
      },
      controller: controller,
    );
  }
}
