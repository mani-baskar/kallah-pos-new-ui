import '../../core/common/regional_name_service.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../../activation/activation_service.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/image_process/media_backup_bundle.dart';
import '../../core/common/print/printer_models.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/common/sync/infrastructure/infrastructure_engine.dart';
import '../../core/common/sync/sync_policy.dart';
import '../../core/common/sync/business_transaction/business_transaction_engine.dart';
import '../inventory/inventory_service.dart';
import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/database/app_database.dart';
import '../../core/database/database_tables.dart';

// No HTTP here: all checks and all writes use the activated SQLCipher DB.
// Legacy datasets retain trigger capture; v3 inventory reuses typed v2 writers.
enum ImportType {
  units, categories, products, prices, customers, suppliers, employees, staff;

  String get title => switch (this) {
    units => 'Units',
    categories => 'Categories',
    products => 'Products',
    prices => 'Stock & Prices',
    customers => 'Customers',
    suppliers => 'Suppliers',
    employees => 'Employees',
    staff => 'Staff',
  };

  List<String> get headers => switch (this) {
    units => const ['unit_code', 'unit_name'],
    categories => const ['category_code', 'category_name'],
    products => const ['item_code', 'item_name', 'unit_code', 'category_code', 'barcode'],
    prices => const ['item_code', 'selling_price', 'cost_price', 'reorder_level', 'opening_qty'],
    customers || suppliers => const ['name', 'phone', 'tax_number'],
    employees => const ['employee_code', 'name'],
    staff => const ['staff_code', 'name'],
  };

  String get keyColumn => switch (this) {
    units => 'unit_code',
    categories => 'category_code',
    products || prices => 'item_code',
    customers || suppliers => 'phone',
    employees => 'employee_code',
    staff => 'staff_code',
  };

  List<String> get example => switch (this) {
    units => const ['SAMPLE_UNIT', 'Piece'],
    categories => const ['SAMPLE_CATEGORY', 'General'],
    products => const ['SAMPLE_PRODUCT', 'Sample product', 'SAMPLE_UNIT', 'SAMPLE_CATEGORY', ''],
    prices => const ['SAMPLE_PRODUCT', '45.00', '32.00', '5', '10'],
    customers => const ['Sample customer', 'SAMPLE_PHONE', ''],
    suppliers => const ['Sample supplier', 'SAMPLE_PHONE', ''],
    employees => const ['SAMPLE_EMPLOYEE', 'Sample employee'],
    staff => const ['SAMPLE_STAFF', 'Sample staff'],
  };
}

class ImportRecord {
  const ImportRecord(this.type, this.line, this.data);
  final ImportType type;
  final int line;
  final Map<String, String> data;
  String get key => data[type.keyColumn]!.trim();
}

class ImportDraft {
  const ImportDraft(
    this.name,
    this.rows,
    this.errors, {
    this.onboarding = false,
    this.skipped = 0,
    this.skippedUnits = const [],
    this.skippedCategories = const [],
  });
  final bool onboarding;
  final int skipped;
  final List<ImportRecord> skippedUnits;
  final List<ImportRecord> skippedCategories;
  final String name;
  final List<ImportRecord> rows;
  final List<String> errors;
  bool get valid => errors.isEmpty && rows.isNotEmpty;
}

// A method tear-off transfers only this request. A closure created in the
// asynchronous service method can also capture its database/controller context.
class _ImportParseRequest {
  const _ImportParseRequest(this.fileName, this.bytes, this.csvType);

  final String fileName;
  final Uint8List bytes;
  final ImportType? csvType;

  ImportDraft call() => DataImportService._inspectBytes(
    fileName,
    bytes,
    csvType: csvType,
  );
}

class ImportSaved {
  const ImportSaved(this.added, this.updated);
  final int added;
  final int updated;
}

class ImportPreview {
  const ImportPreview(
    this.saved,
    this.branchName,
    this.branchCode,
    this.branchUid,
  );
  final ImportSaved saved;
  final String branchName, branchCode, branchUid;
}

class _ImportPreviewRollback implements Exception {
  const _ImportPreviewRollback(this.preview);
  final ImportPreview preview;
}

class DataImportService {
  DataImportService(this.database, {this.controller, this.commandWriter});
  final ControllingEngine? controller;
  final Future<void> Function(Transaction, LocalBusinessCommand)? commandWriter;

  final AppDatabase database;
  final Random _random = Random.secure();

  static const maxBytes = 12 * 1024 * 1024;
  static const maxRows = 10000;

  // Legacy device-policy key retained for compatibility. Authorization uses
  // the local roster; optional row caps use the cached plan snapshot only.
  static const devicePolicy = 'security.import_device_users';
  static const planPolicy = 'plan.import_limits';

  String _newUid() => List<int>.generate(16, (_) => _random.nextInt(256))
      .map((v) => v.toRadixString(16).padLeft(2, '0')).join();

  Future<String?> accessError() async {
    if (database.tenantUid == null ||
        database.branchUid == null ||
        database.deviceId == null) {
      return 'Bad state: Activated local identity missing.';
    }
    try {
      await database.transaction((txn) async {
        await _requireAccess(
          txn,
          requiredFunctions: const [
            AdminFunctionKeys.dataManagementOpen,
            AdminFunctionKeys.dataManagementVerifyImportAccess,
          ],
        );
      });
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> _requireAccess(
    Transaction txn, {
    List<String> requiredFunctions = const [
      AdminFunctionKeys.dataManagementVerifyImportAccess,
    ],
    bool write = false,
  }) async {
    final tenant = database.tenantUid;
    final branch = database.branchUid;
    final device = database.deviceId;
    if (tenant == null || branch == null || device == null) {
      throw StateError('Activated local identity missing.');
    }
    final activeDevice = await txn.rawQuery(
      'SELECT d.device_id FROM org_devices d JOIN org_branches b '
      'ON d.branch_id=b.branch_id WHERE d.device_id=? '
      "AND d.status='active' AND b.branch_uid=? AND b.tenant_uid=? "
      'AND b.is_active=1', [device, branch, tenant]);
    if (activeDevice.length != 1) {
      throw StateError('This device is not active in local branch roster.');
    }
    final admin = await txn.query('app_modules', columns: ['module_id'],
        where: 'module_key=? AND enabled=1 AND deleted_at_ms IS NULL',
        whereArgs: ['administration'], limit: 1);
    if (admin.isEmpty) throw StateError('Administration module disabled.');

    final adminPolicy = await AdministrationService(database).loadPolicy(txn);
    for (final fn in requiredFunctions) {
      adminPolicy.requireFunction(fn, write: write);
    }

    if (!adminPolicy.actor.isManagerOrOwner) {
      throw StateError(
        'This device has no locally verified Owner/Manager role.',
      );
    }
  }

  /// Generates an Excel or CSV template after enforcing
  /// `admin.data_management.download_excel_template`.
  Future<Uint8List> downloadTemplateBytes({
    required bool bulk,
    ImportType? type,
  }) async {
    await database.transaction(
      (txn) => _requireAccess(
        txn,
        requiredFunctions: const [
          AdminFunctionKeys.dataManagementOpen,
          AdminFunctionKeys.dataManagementDownloadTemplate,
        ],
      ),
    );
    return bulk ? excelSample() : csvSample(type ?? ImportType.products);
  }

  /// Validates an uploaded Excel/CSV file and runs duplicate record checks
  /// after enforcing `admin.data_management.validate_import` and
  /// `admin.data_management.duplicate_record_check`.
  Future<ImportDraft> validateImportFile(
    String fileName,
    Uint8List bytes, {
    ImportType? csvType,
  }) async {
    await database.transaction(
      (txn) => _requireAccess(
        txn,
        requiredFunctions: const [
          AdminFunctionKeys.dataManagementOpen,
          AdminFunctionKeys.dataManagementValidateImport,
          AdminFunctionKeys.dataManagementDuplicateRecordCheck,
        ],
      ),
    );
    // Excel XML/ZIP parsing is CPU work; keep file validation off the UI isolate.
    return Isolate.run(
      _ImportParseRequest(fileName, bytes, csvType).call,
      debugName: 'kallah-import-parse',
    );
  }

  Future<Map<String, int>> _readLimits(Transaction txn) async {
    final branch = database.branchUid, tenant = database.tenantUid;
    for (final scope in [
      ['BRANCH', branch],
      ['TENANT', tenant],
    ]) {
      final rows = await txn.query(
        'app_settings',
        columns: ['value_json'],
        where:
            'scope_type=? AND scope_uid=? AND setting_key=? '
            'AND sync_status=? AND deleted_at_ms IS NULL',
        whereArgs: [scope.first, scope.last, planPolicy, 'SYNCED'],
        limit: 1,
      );
      if (rows.isEmpty) continue;
      final json = jsonDecode(rows.single['value_json'] as String);
      if (json is! Map ||
          json.entries.any(
            (entry) =>
                entry.key is! String || entry.value is! int || entry.value < 0,
          )) {
        throw const FormatException('Invalid local import limits.');
      }
      return {
        for (final entry in json.entries)
          entry.key as String: entry.value as int,
      };
    }
    // A missing row cap is not an import prerequisite. Role, branch, feature
    // and write-lease checks still apply independently in the same transaction.
    return {};
  }

  Uint8List csvSample(ImportType type) => Uint8List.fromList([
    0xEF, 0xBB, 0xBF,
    ...utf8.encode(const ListToCsvConverter().convert(
        [type.headers, type.example])),
  ]);

  Uint8List excelSample() {
    final book = Excel.createExcel();
    for (final type in ImportType.values) {
      final sheet = book[type.title];
      sheet.appendRow(type.headers.map(TextCellValue.new).toList());
      sheet.appendRow(type.example.map(TextCellValue.new).toList());
    }
    if (book.tables.containsKey('Sheet1')) book.delete('Sheet1');
    final result = book.save();
    if (result == null || result.isEmpty) {
      throw StateError('Excel sample could not be created.');
    }
    return Uint8List.fromList(result);
  }

  ImportDraft inspect(String filename, Uint8List bytes, {ImportType? csvType}) =>
      _inspectBytes(filename, bytes, csvType: csvType);

  static ImportDraft _inspectBytes(
    String filename,
    Uint8List bytes, {
    ImportType? csvType,
  }) {
    final errors = <String>[], records = <ImportRecord>[];
    if (bytes.isEmpty || bytes.length > maxBytes) {
      return ImportDraft(filename, const [], const ['File exceeds 12 MB or is empty.']);
    }
    try {
      if (filename.toLowerCase().endsWith('.csv') && csvType != null) {
        final csv = utf8
            .decode(bytes)
            .replaceFirst('\uFEFF', '')
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n');
        final parsed = const CsvToListConverter(
          eol: '\n',
          shouldParseNumbers: false,
        ).convert(csv);
        _append(csvType, parsed, records, errors);
      } else if (filename.toLowerCase().endsWith('.xlsx') && csvType == null) {
        final book = Excel.decodeBytes(bytes);
        if (book.tables.keys.any(
          (title) => RegExp(r'^\d{2}_').hasMatch(title),
        )) {
          return _inspectOnboarding(filename, book);
        }
        for (final title in book.tables.keys) {
          if (title == 'Sheet1' && book.tables[title]!.rows.isEmpty) continue;
          final matches = ImportType.values.where((e) => e.title == title);
          if (matches.isEmpty) {
            errors.add('Unsupported Excel sheet: $title');
            continue;
          }
          final rows = <List<dynamic>>[];
          for (final line in book.tables[title]!.rows) {
            if (line.any((cell) => cell?.value is FormulaCellValue)) {
              errors.add('$title: formula cells are not supported.');
            }
            rows.add(line.map((cell) => cell?.value?.toString() ?? '').toList());
          }
          _append(matches.first, rows, records, errors);
        }
      } else {
        errors.add('Only .xlsx bulk or selected-module .csv is supported.');
      }
    } catch (error) {
      errors.add('File read failed: $error');
    }
    if (records.length > maxRows) errors.add('Maximum 10,000 data rows.');
    if (records.isEmpty && errors.isEmpty)
      errors.add('No importable data rows.');
    return ImportDraft(
      filename,
      List.unmodifiable(records),
      List.unmodifiable(errors),
    );
  }

  static String _matchName(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static const onboardingSheets = {
    '01_SHOP_BRANCH',
    '02_STAFF_TEAM',
    '03_CATEGORIES_UNITS',
    '04_PRODUCTS_PRICING',
    '05_OPENING_STOCK',
    '06_CUSTOMERS_GROUPS',
    '07_SUPPLIERS',
    '08_OPENING_DUES',
    '09_TABLES_RESOURCES',
    '10_CASH_EXPENSES',
    '11_DISCOUNTS_OFFERS',
    '12_ASSETS_EQUIPMENT',
  };
  static const regionalColumns = {'regional_name', 'regional_language'};
  static const onboardingMasterColumns = {
    'row_action',
    'record_type',
    'display_name',
    'parent_category_name',
    'unit_symbol',
    'quantity_decimals',
    'active_status',
    'existing_code',
    'notes',
  };
  static const onboardingProductColumns = {
    'row_action',
    'branch_name',
    'product_name',
    'product_type',
    'category_name',
    'unit_name',
    'sku',
    'barcode',
    'hsn_code',
    'gst_rate_pct',
    'track_stock',
    'mrp_inr',
    'selling_price_inr',
    'cost_price_inr',
    'reorder_qty',
    'purchase_use',
    'preferred_supplier_name',
    'supplier_moq',
    'active_status',
    'existing_product_code',
    'description',
  };

  static ImportDraft _inspectOnboarding(String filename, Excel book) {
    final errors = <String>[];
    final records = <ImportRecord>[];
    final skippedUnits = <ImportRecord>[];
    final skippedCategories = <ImportRecord>[];
    final keys = <String>{}, productNames = <String>{}, barcodes = <String>{};
    final explicitCodes = <String>{}, skus = <String>{};
    var skipped = 0, inputRows = 0;
    for (final entry in book.tables.entries) {
      if (entry.key == '00_START_HERE')
        continue; // Instructions may contain formulas.
      final rows = entry.value.rows;
      if (rows.isEmpty) continue;
      if (!onboardingSheets.contains(entry.key)) {
        errors.add('Unsupported Excel sheet: ${entry.key}');
        continue;
      }
      final header = rows.first
          .map(
            (c) => (c?.value?.toString() ?? '')
                .trim()
                .toLowerCase()
                .replaceFirst(RegExp(r'\*$'), ''),
          )
          .toList();
      if (header.toSet().length != header.length ||
          !header.contains('row_action')) {
        errors.add(
          '${entry.key}: unique columns including row_action are required.',
        );
        continue;
      }
      final master = entry.key == '03_CATEGORIES_UNITS';
      final product = entry.key == '04_PRODUCTS_PRICING';
      final expected = master
          ? onboardingMasterColumns
          : product
          ? onboardingProductColumns
          : null;
      if (expected != null &&
          (!expected.every(header.contains) ||
              !header.every((key) => expected.contains(key) || regionalColumns.contains(key)))) {
        errors.add('${entry.key}: columns do not match the v3 template.');
        continue;
      }
      for (var i = 1; i < rows.length; i++) {
        final cells = rows[i];
        final values = cells
            .map((c) => (c?.value?.toString() ?? '').trim())
            .toList();
        if (values.every((v) => v.isEmpty)) continue;
        if (++inputRows > maxRows) {
          errors.add('Maximum 10,000 input rows.');
          return ImportDraft(
            filename,
            const [],
            errors,
            onboarding: true,
            skipped: skipped,
          );
        }
        final d = <String, String>{
          for (var j = 0; j < header.length; j++)
            header[j]: j < values.length ? values[j] : '',
        };
        final label = '${entry.key} row ${i + 1}';
        final action = d['row_action']?.toUpperCase();
        if (action == 'DEMO' || action == 'SKIP') {
          skipped++;
          if (action == 'SKIP' &&
              master &&
              d['record_type']?.toUpperCase() == 'UNIT') {
            skippedUnits.add(ImportRecord(ImportType.units, i + 1, d));
          }
          if (action == 'SKIP' &&
              master &&
              d['record_type']?.toUpperCase() == 'CATEGORY' &&
              d['existing_code']?.isNotEmpty == true) {
            skippedCategories.add(ImportRecord(ImportType.categories, i + 1, d));
          }
          continue;
        }
        try {
          if (d['row_action']?.toUpperCase() != 'UPSERT') {
            throw const FormatException(
              'Use UPSERT, SKIP or DEMO for each nonempty row.',
            );
          }
          if (!master && !product) {
            throw const FormatException(
              'This dataset is not mapped yet. No UPSERT rows can be saved from it.',
            );
          }
          final formulaIdx = cells.indexWhere((c) => c?.value is FormulaCellValue);
          if (formulaIdx >= 0) {
            final colName = formulaIdx < header.length
                ? header[formulaIdx]
                : 'column ${formulaIdx + 1}';
            throw FormatException(
              'Formula cells are not supported in UPSERT rows ($colName).',
            );
          }
          if (values.skip(header.length).any((v) => v.isNotEmpty) ||
              d.values.any((v) => v.length > 250)) {
            throw const FormatException(
              'Extra columns or a value longer than 250 characters.',
            );
          }
          _validateRegionalColumns(d);
          void requiredValue(String key, int max) {
            if (d[key]!.isEmpty || d[key]!.length > max) {
              throw FormatException(
                '$key is required (maximum $max characters).',
              );
            }
          }

          if (d['active_status']!.isNotEmpty &&
              d['active_status']!.toUpperCase() != 'ACTIVE') {
            throw const FormatException(
              'Only ACTIVE records are supported by this onboarding import.',
            );
          }
          late ImportType type;
          if (master) {
            final kind = d['record_type']!.toUpperCase();
            if (kind != 'CATEGORY' && kind != 'UNIT') {
              throw const FormatException(
                'record_type must be CATEGORY or UNIT.',
              );
            }
            type = kind == 'UNIT' ? ImportType.units : ImportType.categories;
            requiredValue('display_name', type == ImportType.units ? 60 : 120);
            if (d['existing_code']!.length >
                (type == ImportType.units ? 20 : 40)) {
              throw const FormatException('existing_code is too long.');
            }
            if (type == ImportType.units) {
              if (d['parent_category_name']!.isNotEmpty ||
                  d['unit_symbol']!.length > 20 ||
                  (d['quantity_decimals']!.isNotEmpty &&
                      !RegExp(r'^[0-3]$').hasMatch(d['quantity_decimals']!))) {
                throw const FormatException(
                  'Invalid unit symbol, quantity_decimals (0–3), or category parent on a unit.',
                );
              }
            } else if (d['unit_symbol']!.isNotEmpty ||
                d['quantity_decimals']!.isNotEmpty) {
              throw const FormatException(
                'Unit fields cannot be set on a category.',
              );
            }
            d[type.keyColumn] = d['existing_code']!.isEmpty
                ? d['display_name']!
                : d['existing_code']!;
          } else {
            type = ImportType.products;
            for (final key in [
              'branch_name',
              'product_name',
              'category_name',
              'unit_name',
            ]) {
              requiredValue(key, key == 'product_name' ? 180 : 120);
            }
            final pType = d['product_type']!.toUpperCase();
            if (pType != 'PRODUCT' && pType != 'SERVICE') {
              throw const FormatException(
                'product_type must be PRODUCT or SERVICE.',
              );
            }
            if (d['sku']!.isEmpty && d['existing_product_code']!.isEmpty) {
              throw const FormatException(
                'sku or existing_product_code is required for safe repeat imports.',
              );
            }
            if (d['sku']!.length > 100 ||
                d['existing_product_code']!.length > 50 ||
                d['barcode']!.length > 100) {
              throw const FormatException(
                'SKU, existing code or barcode is too long.',
              );
            }
            final trackRaw = d['track_stock']!.trim().toUpperCase();
            if (trackRaw.isNotEmpty &&
                !const {
                  'YES',
                  'TRUE',
                  '1',
                  'ON',
                  'NO',
                  'FALSE',
                  '0',
                  'OFF',
                }.contains(trackRaw)) {
              throw const FormatException(
                'track_stock must be YES, NO, or blank.',
              );
            }
            for (final key in [
              'hsn_code',
              'gst_rate_pct',
              'mrp_inr',
              'purchase_use',
              'preferred_supplier_name',
              'supplier_moq',
            ]) {
              if (d[key]!.isNotEmpty)
                throw FormatException(
                  '$key has no approved storage mapping. Clear it before importing.',
                );
            }
            InventoryService.parsePaise(d['selling_price_inr']!);
            if (d['cost_price_inr']!.isNotEmpty)
              InventoryService.parsePaise(d['cost_price_inr']!);
            if (d['reorder_qty']!.isNotEmpty)
              InventoryService.parseMilli(d['reorder_qty']!);
            if (!productNames.add(_matchName(d['product_name']!))) {
              throw const FormatException(
                'Duplicate product name; distinguish the variants.',
              );
            }
            if (d['barcode']!.isNotEmpty && !barcodes.add(d['barcode']!)) {
              throw const FormatException('Duplicate barcode.');
            }
            d['item_code'] = d['existing_product_code']!.isEmpty
                ? d['sku']!
                : d['existing_product_code']!;
          }
          final explicitCode = product
              ? d['existing_product_code']!
              : d['existing_code']!;
          if (explicitCode.isNotEmpty &&
              !explicitCodes.add('${type.name}:${_matchName(explicitCode)}')) {
            throw const FormatException('Duplicate existing code.');
          }
          if (product && d['sku']!.isNotEmpty && !skus.add(d['sku']!)) {
            throw const FormatException('Duplicate SKU.');
          }
          final key = product ? d['item_code']! : d['display_name']!;
          if (!keys.add('${type.name}:${_matchName(key)}')) {
            throw const FormatException('Duplicate import identity.');
          }
          records.add(ImportRecord(type, i + 1, Map.unmodifiable(d)));
        } catch (error) {
          errors.add('$label: $error');
        }
      }
    }
    if (records.isEmpty && errors.isEmpty)
      errors.add('No UPSERT rows. DEMO examples are never imported.');
    final branches = records
        .where((r) => r.type == ImportType.products)
        .map((r) => _matchName(r.data['branch_name']!))
        .toSet();
    if (branches.length > 1)
      errors.add('One workbook can target only one activated branch.');
    return ImportDraft(
      filename,
      List.unmodifiable(records),
      List.unmodifiable(errors),
      onboarding: true,
      skipped: skipped,
      skippedUnits: List.unmodifiable(skippedUnits),
      skippedCategories: List.unmodifiable(skippedCategories),
    );
  }

  String _sourceUid(String kind, String key) =>
      'ob-$kind-${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([database.tenantUid, kind, key]))).substring(0, 32)}';

  String _newCatalogCode(String prefix, String key) {
    final subject = jsonEncode([
      database.tenantUid,
      database.branchUid,
      prefix,
      key,
    ]);
    return '$prefix-${KallahCrypto.sha256Hex(utf8.encode(subject)).substring(0, 24)}';
  }

  Future<Map<String, Object?>?> _namedMaster(
    Transaction txn,
    ImportType type,
    String name, {
    String? code,
    String? fallbackCode,
  }) async {
    final unit = type == ImportType.units;
    final table = unit ? 'mst_units' : 'mst_categories';
    final rows = await txn.query(
      table,
      where: unit
          ? 'deleted_at_ms IS NULL'
          : 'tenant_uid=? AND deleted_at_ms IS NULL',
      whereArgs: unit ? null : [database.tenantUid],
    );
    final matches = rows
        .where(
          (r) => code?.isNotEmpty == true
              ? _matchName('${r[unit ? 'unit_code' : 'category_code']}') ==
                    _matchName(code!)
              : _matchName('${r[unit ? 'unit_name' : 'name']}') ==
                        _matchName(name) ||
                    (unit &&
                        fallbackCode?.isNotEmpty == true &&
                        _matchName('${r['unit_code']}') ==
                            _matchName(fallbackCode!)),
        )
        .toList();
    if (matches.length > 1)
      throw StateError(
        'Ambiguous ${type.title}: $name. Specify an existing code.',
      );
    if (code?.isNotEmpty == true && matches.isEmpty)
      throw StateError('Unknown existing ${type.title} code: $code');
    return matches.firstOrNull;
  }

  Future<Map<String, Object?>?> _productMaster(
    Transaction txn,
    ImportDraft draft,
    ImportType type,
    String name,
  ) async {
    final unit = type == ImportType.units;
    final kind = unit ? 'unit' : 'category';
    final label = unit ? 'Unit' : 'Category';
    final aliases = (unit ? draft.skippedUnits : draft.skippedCategories)
        .where(
          (row) =>
              _matchName(row.data['display_name'] ?? '') == _matchName(name),
        )
        .toList();
    if (aliases.isEmpty) {
      return _namedMaster(txn, type, name);
    }
    if (aliases.length > 1) {
      throw StateError('Ambiguous skipped $kind reference: $name.');
    }
    final d = aliases.single.data;
    final code = d['existing_code']?.isNotEmpty == true
        ? d['existing_code']!
        : (unit ? d['unit_symbol'] ?? '' : '');
    if (code.isEmpty) {
      throw StateError(
        'Skipped $kind $name needs an existing_code${unit ? ' or unit_symbol' : ''}.',
      );
    }
    final referenced = await _namedMaster(
      txn,
      type,
      name,
      code: code,
    );
    // Resolve the explicit code before checking names: seeded catalogues can
    // contain duplicate unit/category names. A code must not redirect a known
    // name to another master, while older workbook display aliases remain valid.
    final idColumn = unit ? 'unit_id' : 'category_id';
    final nameColumn = unit ? 'unit_name' : 'name';
    final masters = await txn.query(
      unit ? 'mst_units' : 'mst_categories',
      columns: [idColumn, nameColumn],
      where: unit
          ? 'deleted_at_ms IS NULL'
          : 'tenant_uid=? AND deleted_at_ms IS NULL',
      whereArgs: unit ? null : [database.tenantUid],
    );
    final named = masters.where(
      (master) => _matchName('${master[nameColumn]}') == _matchName(name),
    );
    if (named.isNotEmpty &&
        !named.any((master) => master[idColumn] == referenced?[idColumn])) {
      throw StateError(
        '$label name and skipped reference point to different ${unit ? 'units' : 'categories'}: $name.',
      );
    }
    return referenced;
  }

  Future<ImportPreview> preview(ImportDraft draft) async {
    if (!draft.onboarding) {
      throw StateError('Preview is available for v3 onboarding workbooks.');
    }
    try {
      await commit(draft, bindToActiveBranch: true, previewOnly: true);
      throw StateError('Onboarding preview did not roll back.');
    } on _ImportPreviewRollback catch (rollback) {
      return rollback.preview;
    }
  }

  Future<ImportSaved> _commitOnboarding(
    ImportDraft draft, {
    required bool bindToActiveBranch,
    required String? expectedBranchUid,
    required bool previewOnly,
  }) async {
    if (!draft.valid || draft.rows.length > maxRows)
      throw StateError('Resolve file errors before importing.');
    if (!bindToActiveBranch ||
        (!previewOnly && expectedBranchUid != database.branchUid)) {
      throw StateError(
        'Review and confirm the workbook mapping to the activated branch.',
      );
    }
    final writer = commandWriter ?? controller?.commitInTransaction;
    if (writer == null)
      throw StateError(
        'Start an active business session and run System Sync before onboarding.',
      );
    return database.transaction((txn) async {
      await _requireAccess(
        txn,
        requiredFunctions: const [
          AdminFunctionKeys.dataManagementOpen,
          AdminFunctionKeys.dataManagementVerifyImportAccess,
          AdminFunctionKeys.dataManagementConfirmLocalImport,
          AdminFunctionKeys.dataManagementDuplicateRecordCheck,
        ],
        write: true,
      );
      final limits = await _readLimits(txn);
      final counts = <String, int>{};
      var added = 0, updated = 0;
      Future<void> quota(ImportType type, bool existing) async {
        if (existing) {
          updated++;
          return;
        }
        await _checkLocalQuota(txn, type, limits, counts);
        added++;
      }

      final inventory = InventoryService.forImport(database, txn, writer);
      final unitRows = draft.rows.where((r) => r.type == ImportType.units);
      for (final row in unitRows) {
        final d = row.data;
        final old = await _namedMaster(
          txn,
          row.type,
          d['display_name']!,
          code: d['existing_code'],
          fallbackCode: d['unit_symbol'],
        );
        if (old != null &&
            d['unit_symbol']!.isNotEmpty &&
            _matchName(d['unit_symbol']!) !=
                _matchName('${old['unit_code']}')) {
          throw StateError(
            'Unit ${d['display_name']}: unit_symbol must match its existing unit code ${old['unit_code']}.',
          );
        }
        await quota(row.type, old != null);
        // Symbol is the existing unit code: the schema has no independent symbol column.
        await inventory.saveUnit(
          unitId: old?['unit_id'] as int?,
          newRecordUid: _sourceUid('unit', _matchName(d['display_name']!)),
          unitCode: old == null && d['unit_symbol']!.isNotEmpty
              ? d['unit_symbol']
              : null,
          unitName: d['display_name']!,
          decimalPrecision: d['quantity_decimals']!.isEmpty
              ? (old?['decimal_precision'] as int? ?? 3)
              : int.parse(d['quantity_decimals']!),
        );
      }
      final remaining = draft.rows
          .where((r) => r.type == ImportType.categories)
          .toList();
      while (remaining.isNotEmpty) {
        var progressed = false;
        for (final row in remaining.toList()) {
          final d = row.data, parentName = row.data['parent_category_name']!;
          if (parentName.isNotEmpty &&
              remaining.any(
                (r) =>
                    _matchName(r.data['display_name']!) ==
                    _matchName(parentName),
              ))
            continue;
          final parent = parentName.isEmpty
              ? null
              : await _namedMaster(txn, row.type, parentName);
          if (parentName.isNotEmpty && parent == null) {
            throw StateError('Unknown parent category: $parentName');
          }
          final old = await _namedMaster(
            txn,
            row.type,
            d['display_name']!,
            code: d['existing_code'],
          );
          await quota(row.type, old != null);
          final savedCategoryId = await inventory.saveCategory(
            categoryId: old?['category_id'] as int?,
            newRecordUid: _sourceUid('cat', _matchName(d['display_name']!)),
            categoryCode: old == null
                ? _newCatalogCode('CAT', _matchName(d['display_name']!))
                : null,
            name: d['display_name']!,
            parentCategoryId: parent?['category_id'] as int?,
          );
          if ((d['regional_name'] ?? '').isNotEmpty) {
            final parent = (await txn.query('mst_categories', where: 'category_id=?', whereArgs: [savedCategoryId])).single;
            await _saveRegionalImport(txn, ImportRecord(row.type, row.line, {...d, 'category_code': parent['category_code'] as String}));
          }
          remaining.remove(row);
          progressed = true;
        }
        if (!progressed)
          throw StateError('Circular category parent references.');
      }
      final targetProducts = <String>{};
      for (final row in draft.rows.where(
        (r) => r.type == ImportType.products,
      )) {
        final d = row.data;
        final unit = await _productMaster(
          txn,
          draft,
          ImportType.units,
          d['unit_name']!,
        );
        final category = await _productMaster(
          txn,
          draft,
          ImportType.categories,
          d['category_name']!,
        );
        if (unit == null ||
            category == null ||
            unit['is_active'] != 1 ||
            category['is_active'] != 1) {
          throw StateError(
            'Product row ${row.line}: active category/unit not found.',
          );
        }
        final uid = _sourceUid('item', d['sku']!);
        final code = d['existing_product_code']!;
        var old = await _get(
          txn,
          'mst_items',
          code.isEmpty
              ? 'tenant_uid=? AND item_uid=?'
              : 'tenant_uid=? AND item_code=?',
          [database.tenantUid, code.isEmpty ? uid : code],
        );
        if (code.isNotEmpty && old == null) {
          throw StateError('Unknown existing product code: $code');
        }
        final sameName = await txn.query(
          'mst_items',
          where: 'tenant_uid=? AND lower(trim(item_name))=? AND deleted_at_ms IS NULL',
          whereArgs: [
            database.tenantUid,
            d['product_name']!.trim().toLowerCase(),
          ],
        );
        // Manual/older imports may predate this workbook's SKU-derived UID.
        // Reuse a unique local name only when no explicit identity was supplied.
        if (old == null && code.isEmpty && sameName.length == 1) {
          old = sameName.single;
        }
        if (sameName.any((r) => r['item_id'] != old?['item_id'])) {
          throw StateError(
            'Product row ${row.line}: name already exists with another identity. Supply existing_product_code.',
          );
        }
        if (old?['deleted_at_ms'] != null ||
            (old != null &&
                old['item_type'] != 'PRODUCT' &&
                old['item_type'] != 'SERVICE')) {
          throw StateError(
            'Product row ${row.line}: archived identity or incompatible product type.',
          );
        }
        if (!targetProducts.add((old?['item_uid'] as String?) ?? uid)) {
          throw StateError(
            'Product row ${row.line}: multiple rows resolve to the same product.',
          );
        }
        final trackRaw = d['track_stock']!.trim().toUpperCase();
        final String resolvedItemType;
        if (const {'YES', 'TRUE', '1', 'ON'}.contains(trackRaw)) {
          resolvedItemType = 'PRODUCT';
        } else if (const {'NO', 'FALSE', '0', 'OFF'}.contains(trackRaw) ||
            d['product_type']!.toUpperCase() == 'SERVICE') {
          resolvedItemType = 'SERVICE';
        } else {
          // Default OFF ('SERVICE') for new bulk-imported products; preserve existing toggle on re-import.
          resolvedItemType = (old?['item_type'] as String?) ?? 'SERVICE';
        }
        await quota(ImportType.products, old != null);
        final id = await inventory.saveProduct(
          itemId: old?['item_id'] as int?,
          newRecordUid: uid,
          itemCode: old == null ? _newCatalogCode('PRD', d['sku']!) : null,
          itemName: d['product_name']!,
          itemType: resolvedItemType,
          unitCode: unit['unit_code']! as String,
          categoryCode: category['category_code']! as String,
          barcode: d['barcode']!.isEmpty
              ? (old?['barcode'] as String?)
              : d['barcode'],
          description: d['description']!.isEmpty
              ? (old?['description'] as String?)
              : d['description'],
        );
        final branchId = await _branchId(txn);
        final prior = await _get(
          txn,
          'mst_branch_items',
          'branch_id=? AND item_id=?',
          [branchId, id],
        );
        await quota(ImportType.prices, prior != null);
        await inventory.saveBranchPricing(
          itemId: id,
          sellingPricePaise: InventoryService.parsePaise(
            d['selling_price_inr']!,
          ),
          costPricePaise: d['cost_price_inr']!.isEmpty
              ? null
              : InventoryService.parsePaise(d['cost_price_inr']!),
          reorderLevelMilli: d['reorder_qty']!.isEmpty
              ? null
              : InventoryService.parseMilli(d['reorder_qty']!),
        );
        if ((d['regional_name'] ?? '').isNotEmpty) {
          final parent = (await txn.query('mst_items', where: 'item_id=?', whereArgs: [id])).single;
          await _saveRegionalImport(txn, ImportRecord(row.type, row.line, {...d, 'item_code': parent['item_code'] as String}));
        }
      }
      final branch = (await txn.query(
        'org_branches',
        where: 'tenant_uid=? AND branch_uid=?',
        whereArgs: [database.tenantUid, database.branchUid],
      )).single;
      final saved = ImportSaved(added, updated);
      if (previewOnly) {
        throw _ImportPreviewRollback(
          ImportPreview(
            saved,
            branch['name'] as String,
            branch['branch_code'] as String,
            database.branchUid!,
          ),
        );
      }
      final policy = await AdministrationService(database).loadPolicy(txn);
      await txn.insert('sys_audit_events', {
        'audit_uid': 'admin:import:${_newUid()}',
        'branch_id': branch['branch_id'],
        'actor_user_id': policy.actor.userId,
        'device_id': database.deviceId,
        'entity_type': 'data_import',
        'entity_uid': draft.name,
        'action': 'IMPORT_COMMIT',
        'event_at_ms': DateTime.now().millisecondsSinceEpoch,
        'sync_status': 'SYNCED',
        'details_json': jsonEncode({
          'format': 'onboarding_v3',
          'added': added,
          'updated': updated,
          'demo_skipped': draft.skipped,
          'total_rows': draft.rows.length,
        }),
      });
      return saved;
    });
  }

  static void _append(ImportType type, List<List<dynamic>> data,
      List<ImportRecord> out, List<String> errors) {
    if (data.isEmpty) return;
    final header = data.first.map((e) => e.toString().trim().toLowerCase()).toList();
    if (header.toSet().length != header.length ||
!type.headers.every(header.contains) ||
        !header.every((key) => type.headers.contains(key) || regionalColumns.contains(key))) {
      errors.add('${type.title}: wrong CSV/Excel columns. Download the sample.');
      return;
    }
    final seen = <String>{};
    for (var i = 1; i < data.length; i++) {
      final raw = data[i].map((e) => (e?.toString() ?? '').trim()).toList();
      if (raw.every((v) => v.isEmpty)) continue;
      if (raw.length > header.length &&
          raw.skip(header.length).any((e) => e.isNotEmpty)) {
        errors.add('${type.title} row ${i + 1}: too many fields.');
        continue;
      }
      final values = <String, String>{};
      for (var j = 0; j < header.length; j++) {
        values[header[j]] = j < raw.length ? raw[j] : '';
      }
      try { _validateRegionalColumns(values); }
      catch (e) { errors.add('${type.title} row ${i + 1}: $e'); continue; }
      final row = ImportRecord(type, i + 1, values);
      final key = row.key.toLowerCase();
      final label = '${type.title} row ${row.line}';
      if (key.isEmpty || key.startsWith('sample_')) {
        errors.add('$label: fill required key and replace sample values.');
      } else if (!seen.add(key)) {
        errors.add('$label: duplicate key in this sheet.');
      } else if (values.values.any((v) => v.length > 250)) {
        errors.add('$label: value too long (250 maximum).');
      } else if (type == ImportType.products &&
          (values['item_name']!.isEmpty || values['unit_code']!.isEmpty)) {
        errors.add('$label: item_name and unit_code are required.');
      } else if (type == ImportType.categories && values['category_name']!.isEmpty ||
          type == ImportType.units && values['unit_name']!.isEmpty ||
          type == ImportType.employees && values['name']!.isEmpty ||
          type == ImportType.staff && values['name']!.isEmpty) {
        errors.add('$label: name required.');
      } else if ((type == ImportType.customers ||
          type == ImportType.suppliers) &&
          (values['name']!.isEmpty ||
           !RegExp(r'^\+?[0-9]{7,15}$').hasMatch(key))) {
        errors.add('$label: valid name and phone required.');
      } else {
        out.add(row);
      }
    }
  }

  static void _validateRegionalColumns(Map<String, String> data) {
    final name = data['regional_name'] ?? '', code = data['regional_language'] ?? '';
    if (name.isEmpty && code.isEmpty) return;
    RegionalLanguage.parse(code);
    if (name.isEmpty || name.length > 180 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) {
      throw const FormatException('A regional name up to 180 characters and its language code are required.');
    }
  }

  Future<void> _saveRegionalImport(Transaction txn, ImportRecord row) async {
    if ((row.data['regional_name'] ?? '').isEmpty) return;
    final entity = switch(row.type) {
      ImportType.products => RegionalEntity.product, ImportType.categories => RegionalEntity.category,
      ImportType.customers => RegionalEntity.customer, ImportType.suppliers => RegionalEntity.supplier,
      _ => throw const FormatException('Regional names are supported for product, customer, category and supplier records.'),
    };
    final writer = commandWriter ?? controller?.commitInTransaction;
    final type = entity == RegionalEntity.product ? 'mst_items' : entity == RegionalEntity.category ? 'mst_categories' : 'mst_parties';
    final field = entity == RegionalEntity.product ? 'item_uid' : entity == RegionalEntity.category ? 'category_uid' : 'party_uid';
    final key = entity == RegionalEntity.product ? 'item_code' : entity == RegionalEntity.category ? 'category_code' : 'phone';
    final records = await txn.query(type, where: 'tenant_uid=? AND $key=? AND deleted_at_ms IS NULL', whereArgs: [database.tenantUid, row.key]);
    if (records.length != 1) throw StateError('Regional name parent is ambiguous: ${row.key}');
    final uid = records.single[field] as String;
    final source = await RegionalNameService.entityName(txn, await _branchId(txn), database.tenantUid!, entity, uid);
    if (source == null) throw StateError('Regional name parent is unavailable in this branch.');
    final language = RegionalLanguage.parse(row.data['regional_language']!);
    final service = RegionalNameService(database, controller: controller);
    await service.save(RegionalName(uid: service.recordUid(entity, uid, language), entity: entity, entityUid: uid,
      name: source.trim(), regionalName: row.data['regional_name']!, language: language), transaction: txn, writer: writer);
  }

  Future<Map<String, Object?>?> _get(Transaction txn, String table,
      String clause, List<Object?> args) async {
    final rows = await txn.query(table, where: clause, whereArgs: args, limit: 2);
    if (rows.length > 1) throw StateError('Ambiguous duplicate in $table');
    return rows.isEmpty ? null : rows.single;
  }

  Future<int> _branchId(Transaction txn) async {
    final row = await _get(txn, 'org_branches',
        'tenant_uid=? AND branch_uid=? AND is_active=1',
        [database.tenantUid, database.branchUid]);
    if (row == null) throw StateError('Branch not available in local SQLite.');
    return row['branch_id'] as int;
  }

  int _fixed(String raw, int digits, String field) {
    if (!RegExp(r'^[0-9]{1,12}(\.[0-9]{1,3})?$').hasMatch(raw)) {
      throw FormatException('$field: nonnegative number expected.');
    }
    final split = raw.split('.');
    if (split.length > 1 && split[1].length > digits) {
      throw FormatException('$field: too many decimal places.');
    }
    final scale = digits == 2 ? 100 : 1000;
    return int.parse(split[0]) * scale +
        (split.length == 1 ? 0 : int.parse(split[1].padRight(digits, '0')));
  }

  Future<int> _activeCount(Transaction txn, String quota) async {
    final tenant = database.tenantUid;
    final branchId = await _branchId(txn);
    late final String sql;
    late final List<Object?> args;
    switch (quota) {
      case 'units':
        sql = 'SELECT COUNT(*) AS n FROM mst_units WHERE is_active=1 AND deleted_at_ms IS NULL';
        args = [];
      case 'categories':
        sql = 'SELECT COUNT(*) AS n FROM mst_categories WHERE tenant_uid=? AND is_active=1 AND deleted_at_ms IS NULL';
        args = [tenant];
      case 'products':
        sql = 'SELECT COUNT(*) AS n FROM mst_items WHERE tenant_uid=? AND is_active=1 AND deleted_at_ms IS NULL';
        args = [tenant];
      case 'customers':
        sql = "SELECT COUNT(*) AS n FROM mst_parties WHERE tenant_uid=? AND is_active=1 AND deleted_at_ms IS NULL AND party_type IN ('CUSTOMER','BOTH')";
        args = [tenant];
      case 'suppliers':
        sql = "SELECT COUNT(*) AS n FROM mst_parties WHERE tenant_uid=? AND is_active=1 AND deleted_at_ms IS NULL AND party_type IN ('SUPPLIER','BOTH')";
        args = [tenant];
      case 'employees':
        sql = 'SELECT COUNT(*) AS n FROM org_user_branches ub JOIN org_users u ON u.user_id=ub.user_id WHERE ub.branch_id=? AND ub.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL AND u.status=?';
        args = [branchId, 'ACTIVE'];
      default:
        throw StateError('Unknown plan quota.');
    }
    final result = await txn.rawQuery(sql, args);
    return result.single['n'] as int;
  }

  String _quotaFor(ImportType type) =>
      type == ImportType.staff ? 'employees' : type.name;

  Future<void> _checkLocalQuota(
    Transaction txn,
    ImportType type,
    Map<String, int> limits,
    Map<String, int> counts,
  ) async {
    if (type == ImportType.prices) return;
    final key = _quotaFor(type);
    final max = limits[key];
    if (max == null) return;
    final count = counts[key] ??= await _activeCount(txn, key);
    if (count >= max) {
      throw StateError(
        'Local plan limit reached: $key ($count/$max). No rows have been saved.',
      );
    }
    counts[key] = count + 1;
  }

  Future<bool> _isExisting(Transaction txn, ImportRecord row) async {
    final tenant = database.tenantUid, value = row.key;
    switch (row.type) {
      case ImportType.units:
        return await _get(txn, 'mst_units', 'unit_code=? AND deleted_at_ms IS NULL', [value]) != null;
      case ImportType.categories:
        return await _get(txn, 'mst_categories',
            'tenant_uid=? AND category_code=? AND deleted_at_ms IS NULL',
            [tenant, value]) != null;
      case ImportType.products:
        return await _get(txn, 'mst_items',
            'tenant_uid=? AND item_code=? AND deleted_at_ms IS NULL',
            [tenant, value]) != null;
      case ImportType.prices:
        final item = await _get(txn, 'mst_items',
            'tenant_uid=? AND item_code=? AND deleted_at_ms IS NULL',
            [tenant, value]);
        if (item == null) throw StateError('Unknown product: $value');
        final currentPrice = await _get(txn, 'mst_branch_items',
            'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
            [await _branchId(txn), item['item_id']]);
        return currentPrice != null;
      case ImportType.customers:
      case ImportType.suppliers:
        final old = await _get(txn, 'mst_parties',
            'tenant_uid=? AND phone=? AND deleted_at_ms IS NULL',
            [tenant, value]);
        return old != null && (old['party_type'] == 'BOTH' ||
            old['party_type'] ==
                (row.type == ImportType.customers ? 'CUSTOMER' : 'SUPPLIER'));
      case ImportType.employees:
      case ImportType.staff:
        return await _get(txn, 'org_users',
            'tenant_uid=? AND user_uid=? AND deleted_at_ms IS NULL',
            [tenant, _profileUid(row)]) != null;
    }
  }

  String _profileUid(ImportRecord row) =>
      'import:${row.type.name}:${database.tenantUid!}:${row.key}';

  Future<ImportSaved> commit(
    ImportDraft draft, {
    bool bindToActiveBranch = false,
    String? expectedBranchUid,
    bool previewOnly = false,
  }) async {
    if (draft.onboarding) {
      return _commitOnboarding(
        draft,
        bindToActiveBranch: bindToActiveBranch,
        expectedBranchUid: expectedBranchUid,
        previewOnly: previewOnly,
      );
    }
    if (!draft.valid) throw StateError('Resolve file errors before importing.');
    return database.transaction((txn) async {
      await _requireAccess(
        txn,
        requiredFunctions: const [
          AdminFunctionKeys.dataManagementVerifyImportAccess,
          AdminFunctionKeys.dataManagementConfirmLocalImport,
          AdminFunctionKeys.dataManagementDuplicateRecordCheck,
        ],
        write: true,
      );
      final limits = await _readLimits(txn);
      final counts = <String, int>{};
      var added = 0, updated = 0;
      final sorted = List<ImportRecord>.from(draft.rows)
        ..sort((a, b) => a.type.index.compareTo(b.type.index));
      for (final row in sorted) {
        final existed = await _isExisting(txn, row);
        if (!existed) {
          await _checkLocalQuota(txn, row.type, limits, counts);
        }
        await _saveRow(txn, row);
        await _saveRegionalImport(txn, row);
        if (existed) { updated++; } else { added++; }
      }
      final branchId = await _branchId(txn);
      final datasets = sorted.map((r) => r.type.title).toSet().toList()..sort();
      int? verifiedActorId;
      if (database.userId != null) {
        final uRow = await txn.query(
          'org_users',
          columns: ['user_id'],
          where: 'user_id=?',
          whereArgs: [database.userId],
          limit: 1,
        );
        if (uRow.isNotEmpty) verifiedActorId = database.userId;
      }
      await txn.insert('sys_audit_events', {
        'audit_uid': 'admin:import:${_newUid()}',
        'branch_id': branchId,
        'actor_user_id': verifiedActorId,
        'device_id': database.deviceId,
        'entity_type': 'data_import',
        'entity_uid': draft.name,
        'action': 'IMPORT_COMMIT',
        'event_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
        'details_json': jsonEncode({
          'file': draft.name,
          'datasets': datasets,
          'added': added,
          'updated': updated,
          'total_rows': sorted.length,
        }),
        'sync_status': 'SYNCED',
      });
      return ImportSaved(added, updated);
    });
  }

  Future<void> _saveRow(Transaction txn, ImportRecord row) async {
    final d = row.data, tenant = database.tenantUid!;
    switch (row.type) {
      case ImportType.units:
        final old = await _get(txn, 'mst_units', 'unit_code=? AND deleted_at_ms IS NULL', [row.key]);
        if (old == null) {
          await txn.insert('mst_units', {
            'unit_uid': _newUid(), 'unit_code': row.key,
            'unit_name': d['unit_name'], 'is_active': 1,
          });
        } else {
          await txn.update('mst_units', {'unit_name': d['unit_name']},
              where: 'unit_id=?', whereArgs: [old['unit_id']]);
        }
      case ImportType.categories:
        final old = await _get(txn, 'mst_categories',
            'tenant_uid=? AND category_code=? AND deleted_at_ms IS NULL',
            [tenant, row.key]);
        if (old == null) {
          await txn.insert('mst_categories', {
            'category_uid': _newUid(), 'tenant_uid': tenant,
            'category_code': row.key, 'name': d['category_name'],
          });
        } else {
          await txn.update('mst_categories', {'name': d['category_name']},
              where: 'category_id=?', whereArgs: [old['category_id']]);
        }
      case ImportType.products:
        final unit = await _get(txn, 'mst_units',
            'unit_code=? AND is_active=1 AND deleted_at_ms IS NULL',
            [d['unit_code']]);
        if (unit == null) throw StateError('Unknown unit: ${d['unit_code']!}');
        Map<String, Object?>? category;
        final cat = d['category_code']!;
        if (cat.isNotEmpty) {
          category = await _get(txn, 'mst_categories',
              'tenant_uid=? AND category_code=? AND deleted_at_ms IS NULL',
              [tenant, cat]);
          if (category == null) throw StateError('Unknown category: $cat');
        }
        final barcode = d['barcode']!;
        if (barcode.isNotEmpty) {
          final clash = await txn.query('mst_items', columns: ['item_id'],
              where: 'tenant_uid=? AND barcode=? AND item_code!=? '
                  'AND deleted_at_ms IS NULL',
              whereArgs: [tenant, barcode, row.key], limit: 1);
          if (clash.isNotEmpty) throw StateError('Barcode conflict: $barcode');
        }
        final values = <String, Object?>{
          'item_name': d['item_name'], 'unit_id': unit['unit_id'],
          'category_id': category?['category_id'],
          'barcode': barcode.isEmpty ? null : barcode,
        };
        final old = await _get(txn, 'mst_items',
            'tenant_uid=? AND item_code=? AND deleted_at_ms IS NULL',
            [tenant, row.key]);
        if (old == null) {
          await txn.insert('mst_items', {
            ...values, 'item_uid': _newUid(), 'tenant_uid': tenant,
            'item_code': row.key, 'item_type': 'PRODUCT',
          });
        } else {
          if (old['item_type'] != 'PRODUCT') {
            throw StateError('Cannot replace service with product: ${row.key}');
          }
          await txn.update('mst_items', values,
              where: 'item_id=?', whereArgs: [old['item_id']]);
        }
      case ImportType.prices:
        final item = await _get(txn, 'mst_items',
            'tenant_uid=? AND item_code=? AND deleted_at_ms IS NULL',
            [tenant, row.key]);
        if (item == null) throw StateError('Unknown product in prices: ${row.key}');
        final branch = await _branchId(txn);
        final old = await _get(txn, 'mst_branch_items',
            'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
            [branch, item['item_id']]);
        final values = <String, Object?>{
          'selling_price_paise': _fixed(d['selling_price']!, 2, 'selling_price'),
          'cost_price_paise': _fixed(d['cost_price']!, 2, 'cost_price'),
          'reorder_level_milli': _fixed(d['reorder_level']!, 3, 'reorder_level'),
        };
        if (old == null) {
          await txn.insert('mst_branch_items', {
            ...values, 'branch_item_uid': _newUid(),
            'branch_id': branch, 'item_id': item['item_id'],
          });
        } else {
          await txn.update('mst_branch_items', values,
              where: 'branch_item_id=?', whereArgs: [old['branch_item_id']]);
        }
        final opening = d['opening_qty']!;
        if (opening.isNotEmpty) {
          final qty = _fixed(opening, 3, 'opening_qty');
          if (qty > 0) {
            final prior = await txn.query('inv_stock_movements',
                columns: ['movement_id'],
                where: 'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
                whereArgs: [branch, item['item_id']], limit: 1);
            if (prior.isNotEmpty) {
              throw StateError('Opening stock already exists for ${row.key}. Remove opening_qty when updating prices.');
            }
            await txn.insert('inv_stock_movements', {
              'movement_uid': _newUid(), 'branch_id': branch,
              'item_id': item['item_id'], 'reason': 'OPENING',
              'qty_delta_milli': qty,
              'movement_at_ms': DateTime.now().millisecondsSinceEpoch,
              'notes': 'Imported opening stock',
            });
          }
        }
      case ImportType.customers:
      case ImportType.suppliers:
        final old = await _get(txn, 'mst_parties',
            'tenant_uid=? AND phone=? AND deleted_at_ms IS NULL',
            [tenant, row.key]);
        final wanted = row.type == ImportType.customers ? 'CUSTOMER' : 'SUPPLIER';
        final partyType = old != null && old['party_type'] != wanted
            ? 'BOTH' : wanted;
        final values = <String, Object?>{
          'party_name': d['name'], 'phone': row.key,
          'tax_number': d['tax_number']!.isEmpty ? null : d['tax_number'],
          'party_type': partyType,
        };
        final partyUid = old == null ? _newUid() : old['party_uid'] as String;
        final branchId = await _branchId(txn);
        final v2Writer = commandWriter ?? controller?.commitInTransaction;
        if (v2Writer != null) {
          final domain = wanted == 'CUSTOMER' ? 'customer' : 'supplier';
          final fnKey = wanted == 'CUSTOMER'
              ? 'customers.customer_directory.add_customer'
              : 'suppliers.supplier_directory.create_supplier';
          final installation =
              controller?.infrastructure.serverInstallation ?? 'local-import';
          final actor = database.userId?.toString() ?? 'owner';
          final lease = await txn.query(
            'sys_policy_leases',
            columns: ['policy_revision'],
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [branchId],
            orderBy: 'issued_ms DESC',
            limit: 1,
          );
          final policyRev = lease.isEmpty
              ? 'local-import'
              : (lease.single['policy_revision']?.toString() ?? 'local-import');
          final baseRev = await BusinessTransactionEngine.nextCommandRevision(
            txn,
            branch: branchId,
            installation: installation,
            domain: domain,
            aggregate: partyUid,
          );
          final fields = wanted == 'CUSTOMER'
              ? <String, Object?>{
                  'customer_name': d['name'],
                  'phone_e164': row.key,
                  if (d['tax_number']!.isNotEmpty) 'gstin': d['tax_number'],
                  'status': 'active',
                }
              : <String, Object?>{
                  'supplier_name': d['name'],
                  'phone_e164': row.key,
                  if (d['tax_number']!.isNotEmpty) 'gstin': d['tax_number'],
                  'status': 'active',
                };
          await v2Writer(
            txn,
            InventoryBusinessCommand(
              operation: 'legacy-party-${_newUid()}',
              domain: domain,
              aggregate: partyUid,
              installation: installation,
              actor: actor,
              policyRevision: policyRev,
              function: fnKey,
              canonicalBody: jsonEncode({'action': 'upsert', 'fields': fields}),
              baseRevision: baseRev,
              onCheckPermission: (_, _) async {},
              onWrite: (wtxn, b) async {
                if (old == null) {
                  await wtxn.insert('mst_parties', {
                    ...values,
                    'party_uid': partyUid,
                    'tenant_uid': tenant,
                    'branch_id': b,
                  });
                } else {
                  await wtxn.update(
                    'mst_parties',
                    values,
                    where: 'party_id=?',
                    whereArgs: [old['party_id']],
                  );
                }
              },
            ),
          );
        } else if (old == null) {
          await txn.insert('mst_parties', {
            ...values, 'party_uid': partyUid, 'tenant_uid': tenant,
            'branch_id': branchId,
          });
        } else {
          await txn.update('mst_parties', values,
              where: 'party_id=?', whereArgs: [old['party_id']]);
        }
      case ImportType.employees:
      case ImportType.staff:
        // Profile import is not login provisioning or a role-granting API.
        final uid = _profileUid(row);
        final old = await _get(txn, 'org_users',
            'user_uid=? AND tenant_uid=? AND deleted_at_ms IS NULL',
            [uid, tenant]);
        late final int userId;
        if (old == null) {
          // Keep local profiles in a negative ID range. Hosting roster
          // reserves positive user IDs; a later system sync must not collide.
          final minima = await txn.rawQuery(
              'SELECT COALESCE(MIN(user_id),0) AS minimum FROM org_users');
          final smallest = minima.single['minimum'] as int;
          userId = smallest <= 0 ? smallest - 1 : -1;
          await txn.insert('org_users', {
            'user_id': userId,
            'user_uid': uid, 'tenant_uid': tenant,
            'display_name': d['name'], 'status': 'ACTIVE',
          });
        } else {
          userId = old['user_id'] as int;
          await txn.update('org_users', {'display_name': d['name']},
              where: 'user_id=?', whereArgs: [userId]);
        }
        final branch = await _branchId(txn);
        final membership = await _get(txn, 'org_user_branches',
            'user_id=? AND branch_id=? AND deleted_at_ms IS NULL',
            [userId, branch]);
        if (membership == null) {
          await txn.insert('org_user_branches', {
            'user_branch_uid': _newUid(),
            'user_id': userId, 'branch_id': branch, 'role_code': 'EMPLOYEE',
          });
        }
    }
  }
}


// Sales-only import contract. The existing Administration ImportType catalogue,
// shop-setup workbook and commit flow are deliberately unchanged.
class SalesHistoryDraft {
  const SalesHistoryDraft(this.filename, this.rows, this.errors);
  final String filename;
  final List<Map<String, String>> rows;
  final List<String> errors;
  bool get valid => rows.isNotEmpty && errors.isEmpty;
}

extension SalesHistoryImport on DataImportService {
  static const _headers = <String>[
    'sale_no', 'posted_date', 'item_code', 'qty', 'unit_price',
    'discount', 'tax', 'customer_phone', 'payment_method', 'paid_amount',
  ];

  Uint8List salesHistoryCsvSample() => Uint8List.fromList([
    0xEF, 0xBB, 0xBF,
    ...utf8.encode(const ListToCsvConverter().convert([
      _headers,
      ['BILL-001', '2026-01-10', 'SAMPLE_PRODUCT', '2', '15.00',
       '0', '0', '', 'CASH', '30.00'],
    ])),
  ]);

  /// No database writes. A user must review errors and explicitly confirm.
  /// Historical invoices have no stock movement on import.
  SalesHistoryDraft inspectSalesHistory(String filename, Uint8List bytes) {
    final errors = <String>[];
    final output = <Map<String, String>>[];
    if (bytes.isEmpty || bytes.length > DataImportService.maxBytes) {
      return SalesHistoryDraft(filename, const [], const [
        'File must be nonempty and at most 12 MB.',
      ]);
    }
    try {
      List<List<String>> table;
      if (filename.toLowerCase().endsWith('.csv')) {
        final csv = utf8
            .decode(bytes)
            .replaceFirst('\uFEFF', '')
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n');
        table = const CsvToListConverter(
          eol: '\n',
          shouldParseNumbers: false,
        )
            .convert(csv)
            .map((row) => row.map((cell) => cell.toString()).toList())
            .toList();
      } else if (filename.toLowerCase().endsWith('.xlsx')) {
        final workbook = Excel.decodeBytes(bytes);
        final sheet = workbook.tables['Sales History'];
        if (sheet == null) {
          return SalesHistoryDraft(filename, const [], const [
            'Excel requires a sheet named Sales History.',
          ]);
        }
        table = [];
        for (final row in sheet.rows) {
          if (row.any((cell) => cell?.value is FormulaCellValue)) {
            errors.add('Formula cells are not supported.');
          }
          table.add(row.map((cell) => cell?.value?.toString() ?? '').toList());
        }
      } else {
        errors.add('Only .csv and .xlsx files are supported.');
        return SalesHistoryDraft(filename, const [], errors);
      }
      if (table.isEmpty) {
        errors.add('The selected file has no rows.');
        return SalesHistoryDraft(filename, const [], errors);
      }
      final columns = table.first.map((value) =>
          value.trim().toLowerCase()).toList();
      if (columns.length != _headers.length ||
          columns.toSet().length != _headers.length ||
          !_headers.every(columns.contains)) {
        errors.add('Incorrect Sales History header. Download the CSV sample.');
        return SalesHistoryDraft(filename, const [], errors);
      }
      final amount = RegExp(r'^\d{1,10}(\.\d{1,2})?$');
      final qty = RegExp(r'^\d{1,9}(\.\d{1,3})?$');
      for (var i = 1; i < table.length; i++) {
        if (output.length >= DataImportService.maxRows) {
          errors.add('Maximum 10,000 sales lines per upload.');
          break;
        }
        final values = table[i].map((value) => value.trim()).toList();
        if (values.every((v) => v.isEmpty)) continue;
        if (values.length > columns.length &&
            values.skip(columns.length).any((v) => v.isNotEmpty)) {
          errors.add('Row ${i+1}: too many fields.');
          continue;
        }
        final row = <String, String>{
          for (var j = 0; j < columns.length; j++)
            columns[j]: j < values.length ? values[j] : '',
        };
        final prefix = 'Row ${i+1}: ';
        if (row['sale_no']!.isEmpty || row['sale_no']!.length > 90 ||
            row['item_code']!.isEmpty || row['item_code']!.length > 100) {
          errors.add('${prefix}sale_no and item_code are required.');
        } else if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
            .hasMatch(row['posted_date']!)) {
          errors.add('${prefix}posted_date must be YYYY-MM-DD.');
        } else if (!qty.hasMatch(row['qty']!) ||
            double.parse(row['qty']!) <= 0 ||
            !amount.hasMatch(row['unit_price']!) ||
            (row['discount']!.isNotEmpty &&
                !amount.hasMatch(row['discount']!)) ||
            (row['tax']!.isNotEmpty && !amount.hasMatch(row['tax']!))) {
          errors.add('${prefix}invalid quantity, price, discount or tax.');
        } else if (row['customer_phone']!.length > 30) {
          errors.add('${prefix}customer phone is too long.');
        } else if (row['payment_method']!.isNotEmpty &&
            row['payment_method']!.toUpperCase() != 'CASH') {
          errors.add('${prefix}only CASH can be imported as confirmed; leave non-cash collection blank and reconcile separately.');
        } else if ((row['payment_method']!.isEmpty) !=
            (row['paid_amount']!.isEmpty) ||
            (row['paid_amount']!.isNotEmpty &&
              (!amount.hasMatch(row['paid_amount']!) ||
               double.parse(row['paid_amount']!) <= 0))) {
          errors.add('${prefix}payment method/amount must both be filled or both blank.');
        } else {
          output.add(row);
        }
      }
    } catch (error) {
      errors.add('Cannot read sales import: $error');
    }
    if (output.isEmpty && errors.isEmpty) errors.add('No sales lines found.');
    return SalesHistoryDraft(filename, List.unmodifiable(output),
        List.unmodifiable(errors));
  }
}


// ============================================================================
// Administration Module Service Layer (49 canonical admin.* keys, zero new keys)
// Reuses existing AppDatabase, SQLCipher tables, ControllingEngine & local_auth.
// ============================================================================

/// All 49 canonical Administration function keys from Function Backend &
/// Database Mapping.md. No new keys, no duplicates, no consumer aliases.
abstract final class AdminFunctionKeys {
  // 1. Overview (5)
  static const overviewOpen = 'admin.overview.open';
  static const overviewSystemStatusSummary = 'admin.overview.system_status_summary';
  static const overviewSyncAttention = 'admin.overview.sync_attention';
  static const overviewLicenseAttention = 'admin.overview.license_attention';
  static const overviewPermissionFilteredShortcuts =
      'admin.overview.permission_filtered_shortcuts';

  // 2. Data Management (9)
  static const dataManagementOpen = 'admin.data_management.open';
  static const dataManagementDownloadTemplate =
      'admin.data_management.download_excel_template';
  static const dataManagementValidateImport =
      'admin.data_management.validate_import';
  static const dataManagementConfirmLocalImport =
      'admin.data_management.confirm_local_import';
  static const dataManagementVerifyImportAccess =
      'admin.data_management.verify_import_access';
  static const dataManagementDuplicateRecordCheck =
      'admin.data_management.duplicate_record_check';
  static const dataManagementExportBusinessData =
      'admin.data_management.export_business_data';
  static const dataManagementDataQualityReview =
      'admin.data_management.data_quality_review';
  static const dataManagementV2OnboardingMapping =
      'admin.data_management.v2_onboarding_mapping';

  // 3. Access & Security (7)
  static const accessSecurityOpen = 'admin.access_security.open';
  static const accessSecurityRolePermissionMatrix =
      'admin.access_security.role_permission_matrix';
  static const accessSecurityFunctionPermissionPolicy =
      'admin.access_security.function_permission_policy';
  static const accessSecurityAccessDeniedFeedback =
      'admin.access_security.access_denied_feedback';
  static const accessSecuritySessionTimeoutPolicy =
      'admin.access_security.session_timeout_policy';
  static const accessSecurityAuditLogView =
      'admin.access_security.audit_log_view';
  static const accessSecurityCriticalChangeApproval =
      'admin.access_security.critical_change_approval';

  // 4. License & Devices (7)
  static const licenseDevicesOpen = 'admin.license_devices.open';
  static const licenseDevicesPlanSummary = 'admin.license_devices.plan_summary';
  static const licenseDevicesDeviceQuota = 'admin.license_devices.device_quota';
  static const licenseDevicesDeviceList = 'admin.license_devices.device_list';
  static const licenseDevicesDeviceUserMapping =
      'admin.license_devices.device_user_mapping';
  static const licenseDevicesActivationHealth =
      'admin.license_devices.activation_health';
  static const licenseDevicesDeviceReassignmentRequest =
      'admin.license_devices.device_reassignment_request';

  // 5. Business Settings (8)
  static const businessSettingsOpen = 'admin.business_settings.open';
  static const businessSettingsTaxDefaults =
      'admin.business_settings.tax_defaults';
  static const businessSettingsFinancialPeriod =
      'admin.business_settings.financial_period';
  static const businessSettingsInvoiceNumbering =
      'admin.business_settings.invoice_numbering';
  static const businessSettingsReceiptTemplate =
      'admin.business_settings.receipt_template';
  static const businessSettingsPrinterSetup =
      'admin.business_settings.printer_setup';
  static const businessSettingsBarcodePrinterSetup =
      'admin.business_settings.barcode_printer_setup';
  static const businessSettingsValidation =
      'admin.business_settings.settings_validation';

  // 6. Backup & Sync (7)
  static const backupSyncOpen = 'admin.backup_sync.open';
  static const backupSyncCreateEncryptedBackup =
      'admin.backup_sync.create_encrypted_backup';
  static const backupSyncRestorePreview = 'admin.backup_sync.restore_preview';
  static const backupSyncBusinessSyncQueue =
      'admin.backup_sync.business_sync_queue';
  static const backupSyncRetryBusinessSync =
      'admin.backup_sync.retry_business_sync';
  static const backupSyncSystemSyncStatus =
      'admin.backup_sync.system_sync_status';
  static const backupSyncConflictReview =
      'admin.backup_sync.sync_conflict_review';

  // 7. System & Maintenance (6)
  static const systemMaintenanceOpen = 'admin.system_maintenance.open';
  static const systemMaintenanceModuleCatalogStatus =
      'admin.system_maintenance.module_catalog_status';
  static const systemMaintenanceFeatureCatalogStatus =
      'admin.system_maintenance.feature_catalog_status';
  static const systemMaintenanceSafeCacheCleanup =
      'admin.system_maintenance.safe_cache_cleanup';
  static const systemMaintenanceUpdateAvailability =
      'admin.system_maintenance.update_availability';
  static const systemMaintenanceAppHealth =
      'admin.system_maintenance.app_health';

  static const Set<String> all = <String>{
    overviewOpen,
    overviewSystemStatusSummary,
    overviewSyncAttention,
    overviewLicenseAttention,
    overviewPermissionFilteredShortcuts,
    dataManagementOpen,
    dataManagementDownloadTemplate,
    dataManagementValidateImport,
    dataManagementConfirmLocalImport,
    dataManagementVerifyImportAccess,
    dataManagementDuplicateRecordCheck,
    dataManagementExportBusinessData,
    dataManagementDataQualityReview,
    dataManagementV2OnboardingMapping,
    accessSecurityOpen,
    accessSecurityRolePermissionMatrix,
    accessSecurityFunctionPermissionPolicy,
    accessSecurityAccessDeniedFeedback,
    accessSecuritySessionTimeoutPolicy,
    accessSecurityAuditLogView,
    accessSecurityCriticalChangeApproval,
    licenseDevicesOpen,
    licenseDevicesPlanSummary,
    licenseDevicesDeviceQuota,
    licenseDevicesDeviceList,
    licenseDevicesDeviceUserMapping,
    licenseDevicesActivationHealth,
    licenseDevicesDeviceReassignmentRequest,
    businessSettingsOpen,
    businessSettingsTaxDefaults,
    businessSettingsFinancialPeriod,
    businessSettingsInvoiceNumbering,
    businessSettingsReceiptTemplate,
    businessSettingsPrinterSetup,
    businessSettingsBarcodePrinterSetup,
    businessSettingsValidation,
    backupSyncOpen,
    backupSyncCreateEncryptedBackup,
    backupSyncRestorePreview,
    backupSyncBusinessSyncQueue,
    backupSyncRetryBusinessSync,
    backupSyncSystemSyncStatus,
    backupSyncConflictReview,
    systemMaintenanceOpen,
    systemMaintenanceModuleCatalogStatus,
    systemMaintenanceFeatureCatalogStatus,
    systemMaintenanceSafeCacheCleanup,
    systemMaintenanceUpdateAvailability,
    systemMaintenanceAppHealth,
  };
}

class AdminAccessDeniedException implements Exception {
  const AdminAccessDeniedException({
    required this.functionKey,
    required this.reasonCode,
    required this.message,
    this.requiresPlanUpgrade = false,
  });

  final String functionKey;
  final String reasonCode;
  final String message;
  final bool requiresPlanUpgrade;

  @override
  String toString() => message;
}

class AdminFeatureRecord {
  const AdminFeatureRecord({
    required this.moduleKey,
    required this.featureKey,
    required this.enabled,
    required this.reasonCode,
    required this.featureName,
    required this.featureGroup,
  });

  final String moduleKey;
  final String featureKey;
  final bool enabled;
  final String reasonCode;
  final String featureName;
  final String featureGroup;
}

class AdminActorContext {
  const AdminActorContext({
    this.userId,
    this.userUid,
    this.displayName,
    this.roleCode,
    required this.verified,
    required this.isOwnerDevice,
    required this.ownerDeviceReason,
    this.ownerPolicyMode = 'single',
    this.primaryOwnerDeviceId,
    this.authorizedOwnerDeviceIds = const <int>[],
    this.leaseKeyId,
    this.leasePolicyRevision,
    this.leaseExpiresMs,
    this.leaseVerifiedServerMs,
    required this.leaseValid,
  });

  static const unverified = AdminActorContext(
    verified: false,
    isOwnerDevice: false,
    ownerDeviceReason: 'No locally verified Hosting user-to-device binding.',
    leaseValid: false,
  );

  final int? userId;
  final String? userUid;
  final String? displayName;
  final String? roleCode;
  final bool verified;
  final bool isOwnerDevice;
  final String ownerDeviceReason;
  final String ownerPolicyMode;
  final int? primaryOwnerDeviceId;
  final List<int> authorizedOwnerDeviceIds;
  final String? leaseKeyId;
  final String? leasePolicyRevision;
  final int? leaseExpiresMs;
  final int? leaseVerifiedServerMs;
  final bool leaseValid;

  bool get isOwner => verified && roleCode == 'OWNER';
  bool get isManagerOrOwner =>
      verified && (roleCode == 'OWNER' || roleCode == 'MANAGER');
}

class AdminPolicySnapshot {
  const AdminPolicySnapshot({
    required this.isActivated,
    required this.moduleEnabled,
    required this.enabledSubmodules,
    required this.features,
    required this.actor,
  });

  static const unactivated = AdminPolicySnapshot(
    isActivated: false,
    moduleEnabled: true,
    enabledSubmodules: <String>{
      'overview',
      'data_management',
      'access_security',
      'license_devices',
      'business_settings',
      'backup_sync',
      'system_maintenance',
    },
    features: <String, AdminFeatureRecord>{},
    actor: AdminActorContext.unverified,
  );

  final bool isActivated;
  final bool moduleEnabled;
  final Set<String> enabledSubmodules;
  final Map<String, AdminFeatureRecord> features;
  final AdminActorContext actor;

  static String _token(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();

  static String explainReasonCode(String reasonCode) => switch (reasonCode) {
    'OWNER_WITHIN_PLAN_BRANCH' => 'Allowed for Owner within active branch plan.',
    'ROLE_GRANTED' => 'Allowed for your assigned branch role.',
    'MANAGER_GRANTED' => 'Allowed for Manager role within branch plan.',
    'DEVICE_GRANTED' => 'Allowed for this authorized device.',
    'PLAN_TIER_DENIED' =>
      'This capability requires a higher KALLAH subscription tier. '
          'Upgrade your branch plan to unlock it.',
    'PLAN_ENTITLEMENT_REQUIRED' =>
      'This capability is not enabled in the active commercial plan entitlement.',
    'MODULE_DISABLED' =>
      'The Administration module is disabled for this branch.',
    'BRANCH_DISABLED' =>
      'This function has been disabled for the active branch.',
    'PARENT_FEATURE_DENIED' =>
      'Parent module or submodule access is restricted for this account.',
    'ROLE_DENIED' =>
      'Access is explicitly denied for your assigned branch role.',
    'ROLE_GRANT_REQUIRED' =>
      'Your assigned role does not have a branch permission grant for this function.',
    'OWNER_DEVICE_REQUIRED' =>
      'Only the authorized Owner device can prepare, reassign, revoke devices '
          'or stage role-permission policy changes.',
    'MANAGER_OR_OWNER_REQUIRED' =>
      'An active locally verified Owner or Manager role is required for this operation.',
    'DEVICE_INACTIVE' =>
      'This device is not active in the locally synced branch roster.',
    'UNACTIVATED' =>
      'Activate this POS device before running administrative writes.',
    _ => 'Access denied by effective branch policy ($reasonCode).',
  };

  static bool isPlanReason(String reasonCode) =>
      reasonCode == 'PLAN_TIER_DENIED' ||
      reasonCode == 'PLAN_ENTITLEMENT_REQUIRED';

  AdminFeatureRecord? _findFeature(String canonicalKey) {
    final direct = features[canonicalKey];
    if (direct != null) return direct;
    final targetToken = _token(canonicalKey);
    for (final entry in features.entries) {
      if (_token(entry.key) == targetToken) return entry.value;
    }
    return null;
  }

  /// Evaluates canonical `admin.<submodule>.<function>` against effective local
  /// catalog. Returns null if allowed, or the denial reason code.
  String? denialReasonCode(
    String functionKey, {
    bool write = false,
    bool requireManagerOrOwner = false,
    bool requireOwnerDevice = false,
  }) {
    if (!isActivated) {
      return write || requireManagerOrOwner || requireOwnerDevice
          ? 'UNACTIVATED'
          : null;
    }
    if (!moduleEnabled) return 'MODULE_DISABLED';

    final parts = functionKey.split('.');
    if (parts.length == 3 && parts.first == 'admin') {
      final submodule = parts[1];
      if (enabledSubmodules.isNotEmpty &&
          !enabledSubmodules.contains(submodule)) {
        return 'PARENT_FEATURE_DENIED';
      }
      final exact = _findFeature(functionKey);
      if (exact != null && !exact.enabled) {
        return exact.reasonCode.isEmpty ? 'ROLE_DENIED' : exact.reasonCode;
      }
      // Fail closed for protected writes when canonical 3-part admin.* keys
      // exist in the branch catalog and the requested function is missing.
      if (write && exact == null && features.isNotEmpty) {
        final hasCanonicalAdminKeys = features.keys.any(
          (k) => k.startsWith('admin.') && k.split('.').length == 3,
        );
        if (hasCanonicalAdminKeys) {
          return 'ROLE_GRANT_REQUIRED';
        }
        // In legacy catalogs (without 3-part admin.* keys), never authorize
        // non-Owner writes from broad admin.view alone; require admin.manage.
        if (actor.roleCode != 'OWNER') {
          final manage = _findFeature('admin.manage');
          if (manage == null || !manage.enabled) {
            return manage?.reasonCode.isNotEmpty == true
                ? manage!.reasonCode
                : 'ROLE_GRANT_REQUIRED';
          }
        }
      }
      // Also respect explicit two-part submodule denial if present.
      final parent = _findFeature('admin.$submodule') ??
          _findFeature('administration.$submodule');
      if (parent != null && !parent.enabled) {
        return parent.reasonCode.isEmpty
            ? 'PARENT_FEATURE_DENIED'
            : parent.reasonCode;
      }
    }

    if (requireOwnerDevice && !actor.isOwnerDevice) {
      return 'OWNER_DEVICE_REQUIRED';
    }
    if (requireManagerOrOwner && !actor.isManagerOrOwner) {
      return 'MANAGER_OR_OWNER_REQUIRED';
    }
    return null;
  }

  bool canUse(
    String functionKey, {
    bool write = false,
    bool requireManagerOrOwner = false,
    bool requireOwnerDevice = false,
  }) =>
      denialReasonCode(
        functionKey,
        write: write,
        requireManagerOrOwner: requireManagerOrOwner,
        requireOwnerDevice: requireOwnerDevice,
      ) ==
      null;

  void requireFunction(
    String functionKey, {
    bool write = false,
    bool requireManagerOrOwner = false,
    bool requireOwnerDevice = false,
  }) {
    final code = denialReasonCode(
      functionKey,
      write: write,
      requireManagerOrOwner: requireManagerOrOwner,
      requireOwnerDevice: requireOwnerDevice,
    );
    if (code != null) {
      throw AdminAccessDeniedException(
        functionKey: functionKey,
        reasonCode: code,
        message: explainReasonCode(code),
        requiresPlanUpgrade: isPlanReason(code),
      );
    }
  }
}

class AdminBusinessSettings {
  const AdminBusinessSettings({
    this.gstMode = 'GST_INCLUSIVE',
    this.defaultGstPercent = 18.0,
    this.currencyCode = 'INR',
    this.currencySymbol = '₹',
    this.priceDecimals = 2,
    this.roundingMode = 'NEAREST_RUPEE',
    this.fyStartMonth = 4,
    this.activeFyLabel = 'FY 2026-27',
    this.lockClosedPeriods = true,
    this.invoicePrefix = 'INV',
    this.invoiceSeparator = '-',
    this.invoicePadWidth = 4,
    this.invoiceResetYearly = true,
    this.receiptLayout = 'THERMAL_80MM',
    this.receiptShowLogo = true,
    this.receiptShowGstin = true,
    this.receiptShowTaxBreakup = true,
    this.receiptHeaderNote = '',
    this.receiptFooterNote = 'Thank you for shopping with us!',
    this.billPrinterType = 'NONE',
    this.billPrinterName = '',
    this.billPaperWidth = '80mm',
    this.billPrintCopies = 1,
    this.billAutoPrint = false,
    this.billOpenCashDrawer = false,
    this.barcodePrinterType = 'NONE',
    this.barcodePrinterName = '',
    this.barcodeLabelSize = '50x25mm',
    this.barcodeShowPrice = true,
    this.barcodeShowShopName = true,
    this.timezoneName = 'Asia/Kolkata',
    this.dateFormat = 'DD/MM/YYYY',
    this.numberFormat = 'INDIAN',
  });

  final String gstMode;
  final double defaultGstPercent;
  final String currencyCode;
  final String currencySymbol;
  final int priceDecimals;
  final String roundingMode;
  final int fyStartMonth;
  final String activeFyLabel;
  final bool lockClosedPeriods;
  final String invoicePrefix;
  final String invoiceSeparator;
  final int invoicePadWidth;
  final bool invoiceResetYearly;
  final String receiptLayout;
  final bool receiptShowLogo;
  final bool receiptShowGstin;
  final bool receiptShowTaxBreakup;
  final String receiptHeaderNote;
  final String receiptFooterNote;
  final String billPrinterType;
  final String billPrinterName;
  final String billPaperWidth;
  final int billPrintCopies;
  final bool billAutoPrint;
  final bool billOpenCashDrawer;
  final String barcodePrinterType;
  final String barcodePrinterName;
  final String barcodeLabelSize;
  final bool barcodeShowPrice;
  final bool barcodeShowShopName;
  final String timezoneName;
  final String dateFormat;
  final String numberFormat;

  String get invoicePreview {
    final fyShort = activeFyLabel.replaceAll(RegExp(r'[^0-9]'), '');
    final suffix = '1'.padLeft(invoicePadWidth.clamp(1, 8), '0');
    return invoiceResetYearly && fyShort.length >= 4
        ? '$invoicePrefix$invoiceSeparator${fyShort.substring(fyShort.length - 4)}$invoiceSeparator$suffix'
        : '$invoicePrefix$invoiceSeparator$suffix';
  }

  AdminBusinessSettings copyWith({
    String? gstMode,
    double? defaultGstPercent,
    String? currencyCode,
    String? currencySymbol,
    int? priceDecimals,
    String? roundingMode,
    int? fyStartMonth,
    String? activeFyLabel,
    bool? lockClosedPeriods,
    String? invoicePrefix,
    String? invoiceSeparator,
    int? invoicePadWidth,
    bool? invoiceResetYearly,
    String? receiptLayout,
    bool? receiptShowLogo,
    bool? receiptShowGstin,
    bool? receiptShowTaxBreakup,
    String? receiptHeaderNote,
    String? receiptFooterNote,
    String? billPrinterType,
    String? billPrinterName,
    String? billPaperWidth,
    int? billPrintCopies,
    bool? billAutoPrint,
    bool? billOpenCashDrawer,
    String? barcodePrinterType,
    String? barcodePrinterName,
    String? barcodeLabelSize,
    bool? barcodeShowPrice,
    bool? barcodeShowShopName,
    String? timezoneName,
    String? dateFormat,
    String? numberFormat,
  }) =>
      AdminBusinessSettings(
        gstMode: gstMode ?? this.gstMode,
        defaultGstPercent: defaultGstPercent ?? this.defaultGstPercent,
        currencyCode: currencyCode ?? this.currencyCode,
        currencySymbol: currencySymbol ?? this.currencySymbol,
        priceDecimals: priceDecimals ?? this.priceDecimals,
        roundingMode: roundingMode ?? this.roundingMode,
        fyStartMonth: fyStartMonth ?? this.fyStartMonth,
        activeFyLabel: activeFyLabel ?? this.activeFyLabel,
        lockClosedPeriods: lockClosedPeriods ?? this.lockClosedPeriods,
        invoicePrefix: invoicePrefix ?? this.invoicePrefix,
        invoiceSeparator: invoiceSeparator ?? this.invoiceSeparator,
        invoicePadWidth: invoicePadWidth ?? this.invoicePadWidth,
        invoiceResetYearly: invoiceResetYearly ?? this.invoiceResetYearly,
        receiptLayout: receiptLayout ?? this.receiptLayout,
        receiptShowLogo: receiptShowLogo ?? this.receiptShowLogo,
        receiptShowGstin: receiptShowGstin ?? this.receiptShowGstin,
        receiptShowTaxBreakup:
            receiptShowTaxBreakup ?? this.receiptShowTaxBreakup,
        receiptHeaderNote: receiptHeaderNote ?? this.receiptHeaderNote,
        receiptFooterNote: receiptFooterNote ?? this.receiptFooterNote,
        billPrinterType: billPrinterType ?? this.billPrinterType,
        billPrinterName: billPrinterName ?? this.billPrinterName,
        billPaperWidth: billPaperWidth ?? this.billPaperWidth,
        billPrintCopies: billPrintCopies ?? this.billPrintCopies,
        billAutoPrint: billAutoPrint ?? this.billAutoPrint,
        billOpenCashDrawer: billOpenCashDrawer ?? this.billOpenCashDrawer,
        barcodePrinterType: barcodePrinterType ?? this.barcodePrinterType,
        barcodePrinterName: barcodePrinterName ?? this.barcodePrinterName,
        barcodeLabelSize: barcodeLabelSize ?? this.barcodeLabelSize,
        barcodeShowPrice: barcodeShowPrice ?? this.barcodeShowPrice,
        barcodeShowShopName: barcodeShowShopName ?? this.barcodeShowShopName,
        timezoneName: timezoneName ?? this.timezoneName,
        dateFormat: dateFormat ?? this.dateFormat,
        numberFormat: numberFormat ?? this.numberFormat,
      );
}

class AdminSessionSecurityPolicy {
  const AdminSessionSecurityPolicy({
    this.inactivityMinutes = 15,
    this.requireStepUpAuth = true,
  });

  final int inactivityMinutes;
  final bool requireStepUpAuth;

  AdminSessionSecurityPolicy copyWith({
    int? inactivityMinutes,
    bool? requireStepUpAuth,
  }) =>
      AdminSessionSecurityPolicy(
        inactivityMinutes: inactivityMinutes ?? this.inactivityMinutes,
        requireStepUpAuth: requireStepUpAuth ?? this.requireStepUpAuth,
      );
}

class AdminBackupRecord {
  const AdminBackupRecord({
    required this.directoryPath,
    required this.filePath,
    required this.fileName,
    required this.tenantUid,
    required this.branchUid,
    required this.deviceId,
    required this.schemaVersion,
    required this.byteSize,
    required this.sha256,
    required this.createdAtMs,
    required this.integrity,
  });

  final String directoryPath;
  final String filePath;
  final String fileName;
  final String tenantUid;
  final String branchUid;
  final int deviceId;
  final int schemaVersion;
  final int byteSize;
  final String sha256;
  final int createdAtMs;
  final String integrity;
}

class AdminRestorePreviewResult {
  const AdminRestorePreviewResult({
    required this.eligible,
    required this.issues,
    required this.warnings,
    required this.sha256Verified,
    required this.bindingMatched,
    required this.schemaCompatible,
    required this.pendingLocalEvents,
    required this.pendingLocalCommands,
    this.backup,
  });

  final bool eligible;
  final List<String> issues;
  final List<String> warnings;
  final bool sha256Verified;
  final bool bindingMatched;
  final bool schemaCompatible;
  final int pendingLocalEvents;
  final int pendingLocalCommands;
  final AdminBackupRecord? backup;
}

class AdminDataQualityIssue {
  const AdminDataQualityIssue({
    required this.category,
    required this.severity,
    required this.title,
    required this.detail,
    required this.owningModule,
  });

  final String category;
  final String severity;
  final String title;
  final String detail;
  final String owningModule;
}

class AdminExportResult {
  const AdminExportResult({
    required this.fileName,
    required this.bytes,
    required this.rowCount,
    required this.datasetTitle,
  });

  final String fileName;
  final Uint8List bytes;
  final int rowCount;
  final String datasetTitle;
}

class AdminTempCachePreview {
  const AdminTempCachePreview({
    required this.filePaths,
    required this.totalBytes,
  });

  final List<String> filePaths;
  final int totalBytes;
}

class AdminIntegrityResult {
  const AdminIntegrityResult({
    required this.ok,
    required this.integrityMessage,
    required this.foreignKeyViolations,
    required this.journalMode,
    required this.schemaVersion,
    required this.tableCount,
    required this.checkedAtMs,
  });

  final bool ok;
  final String integrityMessage;
  final int foreignKeyViolations;
  final String journalMode;
  final int schemaVersion;
  final int tableCount;
  final int checkedAtMs;
}

/// Unified Administration service operating exclusively on the active branch's
/// encrypted SQLCipher database and existing core engines.
class AdministrationService {
  AdministrationService(
    this.database, {
    this.api,
    this.controller,
    this._stepUpAuthenticator,
  });

  final AppDatabase database;
  final ActivationService? api;
  final ControllingEngine? controller;
  final Future<bool> Function(String reason)? _stepUpAuthenticator;
  final Random _random = Random.secure();

  Future<Map<String, dynamic>?> _syncBranchSettingToHosting(
    String settingCode,
    Map<String, Object?> value,
  ) async {
    final client = api;
    if (client == null) return null;
    return client.authenticatedJson(
      'PUT',
      '/api/v1/devices/branch-settings',
      body: {'setting_code': settingCode, 'value': value},
      operation: 'Sync branch setting $settingCode',
    );
  }

  Future<void> _enqueueOfflineBranchSetting(
    String settingCode,
    Map<String, Object?> value,
    String functionKey,
  ) async {
    final engine = controller;
    if (engine == null) return;
    await database.transaction((txn) async {
      final branchId = await _activeBranchId(txn);
      final bUid = database.branchUid!;
      final aggUid = 'setting:$bUid:$settingCode';
      final installation =
          engine.infrastructure.serverInstallation ?? 'offline-settings';
      final actor = database.userId?.toString() ?? 'owner';
      final lease = await txn.query(
        'sys_policy_leases',
        columns: ['policy_revision'],
        where: 'branch_id=? AND deleted_at_ms IS NULL',
        whereArgs: [branchId],
        orderBy: 'issued_ms DESC',
        limit: 1,
      );
      final policyRev = lease.isEmpty
          ? 'offline-settings'
          : (lease.single['policy_revision']?.toString() ?? 'offline-settings');
      final baseRev = await BusinessTransactionEngine.nextCommandRevision(
        txn,
        branch: branchId,
        installation: installation,
        domain: 'branch_settings',
        aggregate: aggUid,
      );
      await engine.commitInTransaction(
        txn,
        InventoryBusinessCommand(
          operation: 'setting-${_uid()}',
          domain: 'branch_settings',
          aggregate: aggUid,
          installation: installation,
          actor: actor,
          policyRevision: policyRev,
          function: functionKey,
          canonicalBody: jsonEncode({
            'action': 'upsert',
            'setting_code': settingCode,
            'value': value,
          }),
          baseRevision: baseRev,
          onCheckPermission: (_, _) async {},
          onWrite: (_, _) async {},
        ),
      );
    });
  }

  Future<Map<String, dynamic>> fetchHostingRolePermissions({
    required String roleCode,
    int userId = 0,
  }) async {
    final client = api;
    if (client == null) {
      throw StateError('Live Hosting API client is not connected.');
    }
    return client.authenticatedJson(
      'GET',
      '/api/v1/devices/owner/permissions',
      query: {
        'role_code': roleCode.trim().toLowerCase(),
        'user_id': userId.toString(),
      },
      operation: 'Load branch role permissions',
    );
  }

  // Setting keys in existing app_settings table (no new tables!).
  static const _sessionPolicyKey = 'admin.security.session_policy';
  static const _ownerDeviceKey = 'security.owner_device_id';
  static const _taxDefaultsKey = 'admin.business.tax_defaults';
  static const _financialPeriodKey = 'admin.business.financial_period';
  static const _invoiceNumberingKey = 'admin.business.invoice_numbering';
  static const _receiptTemplateKey = 'admin.business.receipt_template';
  static const _localeDefaultsKey = 'admin.business.locale_defaults';
  static const _billPrinterKey = 'device.printer.bill';
  static const _printerLayoutsKey = 'device.printer.layouts';
  static const _barcodePrinterKey = 'device.printer.barcode';
  static const _backupRetentionKey = 'device.backup.retention_count';

  static const _sensitiveKeyPattern =
      r'(password|passwd|secret|token|key|otp|pin|hash|envelope|credential)';

  bool get isActivated =>
      database.tenantUid != null &&
      database.tenantUid!.trim().isNotEmpty &&
      database.branchUid != null &&
      database.branchUid!.trim().isNotEmpty &&
      database.deviceId != null &&
      database.deviceId! > 0;

  String _uid() => List<int>.generate(16, (_) => _random.nextInt(256))
      .map((v) => v.toRadixString(16).padLeft(2, '0'))
      .join();

  static Object? redactSecrets(Object? value) {
    final secretRe = RegExp(_sensitiveKeyPattern, caseSensitive: false);
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          entry.key.toString(): secretRe.hasMatch(entry.key.toString())
              ? '***REDACTED***'
              : redactSecrets(entry.value),
      };
    }
    if (value is List) {
      return value.map(redactSecrets).toList();
    }
    return value;
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<bool> authenticateStepUp(String reason) async {
    final override = _stepUpAuthenticator;
    if (override != null) return override(reason);
    try {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      final canCheck = await auth.canCheckBiometrics;
      if (!supported && !canCheck) return false;
      return await auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
      );
    } catch (_) {
      return false;
    }
  }

  Future<int> _activeBranchId(DatabaseExecutor db) async {
    final rows = await db.query(
      'org_branches',
      columns: ['branch_id'],
      where: 'tenant_uid=? AND branch_uid=? AND is_active=1 '
          'AND deleted_at_ms IS NULL',
      whereArgs: [database.tenantUid, database.branchUid],
      limit: 1,
    );
    if (rows.length != 1) {
      throw StateError('Active branch record not found in local SQLite.');
    }
    return rows.single['branch_id'] as int;
  }

  Future<void> _insertAudit(
    Transaction txn, {
    required int branchId,
    int? actorUserId,
    required String entityType,
    required String entityUid,
    required String action,
    required Map<String, Object?> details,
  }) async {
    int? safeActorId;
    if (actorUserId != null && actorUserId > 0) {
      final exists = await txn.query(
        'org_users',
        columns: ['user_id'],
        where: 'user_id=?',
        whereArgs: [actorUserId],
        limit: 1,
      );
      if (exists.isNotEmpty) safeActorId = actorUserId;
    }
    await txn.insert('sys_audit_events', {
      'audit_uid': 'admin:${_uid()}',
      'branch_id': branchId,
      'actor_user_id': safeActorId,
      'device_id': database.deviceId,
      'entity_type': entityType,
      'entity_uid': entityUid,
      'action': action,
      'event_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
      'details_json': jsonEncode(redactSecrets(details)),
      'sync_status': 'SYNCED',
    });
  }

  Future<Map<String, dynamic>?> _readSettingJson(
    DatabaseExecutor db, {
    required String scopeType,
    required String scopeUid,
    required String key,
    bool requireSynced = false,
  }) async {
    final where = requireSynced
        ? "scope_type=? AND scope_uid=? AND setting_key=? AND sync_status='SYNCED' AND deleted_at_ms IS NULL"
        : 'scope_type=? AND scope_uid=? AND setting_key=? AND deleted_at_ms IS NULL';
    final rows = await db.query(
      'app_settings',
      columns: ['value_json'],
      where: where,
      whereArgs: [scopeType, scopeUid, key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final decoded = jsonDecode(rows.single['value_json'] as String);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _upsertSettingJson(
    Transaction txn, {
    required String scopeType,
    required String scopeUid,
    required String key,
    required Map<String, Object?> value,
    required bool suppressPush,
    bool pending = false,
  }) async {
    String? markerUid;
    if (suppressPush) {
      markerUid = (await txn.rawQuery(
        'SELECT lower(hex(randomblob(16))) AS uid',
      )).single['uid'] as String;
      await txn.insert('syn_queue', {
        'event_uid': markerUid,
        'direction': 'PULL',
        'table_name': 'app_settings',
        'record_uid': database.branchUid ?? scopeUid,
        'changes_json': '{}',
        'device_uid': (database.deviceId ?? 0).toString(),
        'branch_uid': database.branchUid ?? '',
        'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'status': 'APPLYING',
      });
    }
    final existing = await txn.query(
      'app_settings',
      columns: ['setting_id'],
      where: 'scope_type=? AND scope_uid=? AND setting_key=?',
      whereArgs: [scopeType, scopeUid, key],
      limit: 1,
    );
    final settingUid = 'admin:$scopeType:$scopeUid:$key';
    final payload = <String, Object?>{
      'value_json': jsonEncode(value),
      'deleted_at_ms': null,
      if (suppressPush) 'sync_status': pending ? 'NOT_SYNCED' : 'SYNCED',
    };
    if (existing.isEmpty) {
      await txn.insert('app_settings', {
        ...payload,
        'setting_uid': settingUid,
        'scope_type': scopeType,
        'scope_uid': scopeUid,
        'setting_key': key,
      });
    } else {
      await txn.update(
        'app_settings',
        payload,
        where: 'setting_id=?',
        whereArgs: [existing.single['setting_id']],
      );
    }
    if (markerUid != null) {
      await txn.delete(
        'syn_queue',
        where: 'event_uid=?',
        whereArgs: [markerUid],
      );
    }
  }

  Future<AdminPolicySnapshot> loadPolicy([DatabaseExecutor? executor]) async {
    if (!isActivated) return AdminPolicySnapshot.unactivated;
    final db = executor ?? await database.open();
    final tenant = database.tenantUid!;
    final branch = database.branchUid!;
    final device = database.deviceId!;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    final branchRows = await db.query(
      'org_branches',
      columns: ['branch_id'],
      where: 'tenant_uid=? AND branch_uid=? AND is_active=1 '
          'AND deleted_at_ms IS NULL',
      whereArgs: [tenant, branch],
      limit: 1,
    );
    if (branchRows.length != 1) {
      return const AdminPolicySnapshot(
        isActivated: true,
        moduleEnabled: false,
        enabledSubmodules: <String>{},
        features: <String, AdminFeatureRecord>{},
        actor: AdminActorContext.unverified,
      );
    }
    final branchId = branchRows.single['branch_id'] as int;

    final deviceRows = await db.query(
      'org_devices',
      columns: ['device_id', 'assigned_user_id', 'status'],
      where: 'device_id=? AND branch_id=?',
      whereArgs: [device, branchId],
      limit: 1,
    );
    final deviceActive =
        deviceRows.length == 1 && deviceRows.single['status'] == 'active';

    final moduleRows = await db.query(
      'app_modules',
      columns: ['enabled'],
      where: 'module_key=? AND deleted_at_ms IS NULL',
      whereArgs: ['administration'],
      limit: 1,
    );
    final moduleEnabled =
        moduleRows.isNotEmpty && moduleRows.single['enabled'] == 1;

    final rawFeatures = await db.rawQuery(
      'SELECT f.feature_key, f.enabled, f.config_json, m.module_key '
      'FROM app_features f '
      'JOIN app_modules m ON m.module_id=f.module_id '
      'WHERE f.branch_id=? AND f.deleted_at_ms IS NULL '
      'ORDER BY m.module_key ASC, f.feature_key ASC',
      [branchId],
    );
    final features = <String, AdminFeatureRecord>{};
    final enabledSubmodules = <String>{};
    const subAliases = <String, List<String>>{
      'overview': ['overview'],
      'data_management': ['data_management', 'datamanagement'],
      'access_security': ['access_security', 'accesssecurity'],
      'license_devices': ['license_devices', 'licensedevices'],
      'business_settings': ['business_settings', 'businesssettings'],
      'backup_sync': ['backup_sync', 'backupsync'],
      'system_maintenance': ['system_maintenance', 'systemmaintenance'],
    };

    for (final row in rawFeatures) {
      final key = row['feature_key'] as String? ?? '';
      final mod = row['module_key'] as String? ?? '';
      final enabled = row['enabled'] == 1 || row['enabled'] == true;
      var reasonCode = '';
      var featureName = key;
      var featureGroup = mod;
      final cfg = row['config_json'];
      if (cfg is String && cfg.isNotEmpty) {
        try {
          final parsed = jsonDecode(cfg);
          if (parsed is Map) {
            reasonCode = parsed['reason_code']?.toString() ?? '';
            featureName = parsed['feature_name']?.toString() ?? key;
            featureGroup = parsed['feature_group']?.toString() ?? mod;
          }
        } catch (_) {}
      }
      features[key] = AdminFeatureRecord(
        moduleKey: mod,
        featureKey: key,
        enabled: enabled,
        reasonCode: reasonCode,
        featureName: featureName,
        featureGroup: featureGroup,
      );
      if (enabled && (mod == 'administration' || mod == 'admin')) {
        final parts = key.split('.');
        final prefixOk =
            parts.first.toLowerCase() == 'admin' ||
            parts.first.toLowerCase() == 'administration';
        final isSubOpen =
            parts.length == 2 ||
            (parts.length == 3 && parts[2].toLowerCase() == 'open');
        if (prefixOk && isSubOpen) {
          final tok = AdminPolicySnapshot._token(parts[1]);
          for (final e in subAliases.entries) {
            if (e.value.any((a) => AdminPolicySnapshot._token(a) == tok)) {
              enabledSubmodules.add(e.key);
            }
          }
        }
      }
    }

    // Resolve signed offline write lease (if cached by SystemSync).
    final leases = await db.query(
      'sys_policy_leases',
      where: 'branch_id=? AND purpose=? AND deleted_at_ms IS NULL',
      whereArgs: [branchId, 'business_write'],
      orderBy: 'verified_server_ms DESC',
      limit: 1,
    );
    int? leaseActorId;
    String? leaseKeyId;
    String? leasePolicyRevision;
    int? leaseExpiresMs;
    int? leaseVerifiedServerMs;
    var leaseValid = false;
    if (leases.isNotEmpty) {
      final l = leases.single;
      leaseKeyId = l['key_id'] as String?;
      leasePolicyRevision = l['policy_revision'] as String?;
      leaseExpiresMs = l['expires_ms'] as int?;
      leaseVerifiedServerMs = l['verified_server_ms'] as int?;
      leaseActorId = int.tryParse(l['actor_uid']?.toString() ?? '');
      leaseValid = leaseExpiresMs != null &&
          leaseVerifiedServerMs != null &&
          leaseExpiresMs > now &&
          leaseVerifiedServerMs <= now;
    }

    // Resolve authoritative bound actor from verified Hosting-synced sources:
    // 1. Valid signed write lease actor_uid
    // 2. org_devices.assigned_user_id
    // 3. Synced app_settings security.import_device_users
    // 4. Activated database.userId (validated against Hosting system:user:% row)
    int? candidateUserId;
    String actorSource = 'none';
    if (leaseValid && leaseActorId != null && leaseActorId > 0) {
      candidateUserId = leaseActorId;
      actorSource = 'signed_write_lease';
    } else if (deviceActive && deviceRows.single['assigned_user_id'] is int) {
      candidateUserId = deviceRows.single['assigned_user_id'] as int;
      actorSource = 'device_roster_assignment';
    } else {
      final importPolicy = await _readSettingJson(
        db,
        scopeType: 'BRANCH',
        scopeUid: branch,
        key: DataImportService.devicePolicy,
        requireSynced: true,
      );
      final map = importPolicy?['device_users'];
      if (map is Map && map[device.toString()] is int) {
        candidateUserId = map[device.toString()] as int;
        actorSource = 'synced_device_policy';
      } else if (database.userId != null && database.userId! > 0) {
        candidateUserId = database.userId;
        actorSource = 'authenticated_session';
      }
    }

    AdminActorContext actor = AdminActorContext.unverified;
    if (deviceActive && candidateUserId != null && candidateUserId > 0) {
      final userRows = await db.rawQuery(
        'SELECT u.user_id, u.user_uid, u.display_name, ub.role_code '
        'FROM org_user_branches ub '
        'JOIN org_users u ON u.user_id=ub.user_id '
        'WHERE u.user_id=? AND u.tenant_uid=? AND u.status=? '
        'AND u.user_uid LIKE ? AND u.deleted_at_ms IS NULL '
        'AND ub.branch_id=? AND ub.deleted_at_ms IS NULL '
        'AND (ub.valid_from_ms IS NULL OR ub.valid_from_ms<=?) '
        'AND (ub.valid_to_ms IS NULL OR ub.valid_to_ms>=?) '
        'LIMIT 1',
        [
          candidateUserId,
          tenant,
          'ACTIVE',
          'system:user:%',
          branchId,
          now,
          now,
        ],
      );
      if (userRows.length == 1) {
        final u = userRows.single;
        final role = u['role_code'] as String;
        // Designated Owner Device check (supports Single & Multiple modes):
        // Never treat Owner-role login alone as sufficient authority.
        var isOwnerDevice = false;
        var ownerPolicyMode = 'single';
        int? primaryOwnerDeviceId;
        var authorizedOwnerDeviceIds = const <int>[];
        var ownerDeviceReason =
            'Role is $role; Owner role required for device management.';
        final ownerSetting = await _readSettingJson(
          db,
          scopeType: 'BRANCH',
          scopeUid: branch,
          key: _ownerDeviceKey,
          requireSynced: true,
        );
        final designatedId = ownerSetting?['device_id'];
        if (designatedId is int && designatedId > 0) {
          primaryOwnerDeviceId = designatedId;
          ownerPolicyMode =
              (ownerSetting?['mode']?.toString().toLowerCase() == 'multiple')
                  ? 'multiple'
                  : 'single';
          final rawAuth = ownerSetting?['authorized_owner_device_ids'];
          final rawAdd = ownerSetting?['additional_owner_device_ids'];
          if (ownerPolicyMode == 'multiple') {
            final ids = <int>{designatedId};
            if (rawAuth is List) {
              for (final item in rawAuth) {
                if (item is int && item > 0) ids.add(item);
              }
            }
            if (rawAdd is List) {
              for (final item in rawAdd) {
                if (item is int && item > 0) ids.add(item);
              }
            }
            authorizedOwnerDeviceIds = ids.toList()..sort();
          } else {
            authorizedOwnerDeviceIds = <int>[designatedId];
          }
        }
        if (role == 'OWNER') {
          if (primaryOwnerDeviceId != null) {
            isOwnerDevice = authorizedOwnerDeviceIds.contains(device);
            if (isOwnerDevice) {
              ownerDeviceReason = device == primaryOwnerDeviceId
                  ? (ownerPolicyMode == 'multiple'
                      ? 'Verified Primary Owner device (Multiple Owner mode · Hosting policy).'
                      : 'Verified designated Owner device (Single Owner mode · Hosting policy).')
                  : 'Verified approved additional Owner device (Multiple Owner mode · Hosting policy).';
            } else {
              ownerDeviceReason = ownerPolicyMode == 'multiple'
                  ? 'This device is not in the Admin-approved Owner device list for this branch.'
                  : 'Another device (#$primaryOwnerDeviceId) is designated as the primary Owner device for this branch.';
            }
          } else {
            // If Hosting has not explicitly published security.owner_device_id,
            // verify this device is active, bound via verified Owner roster/lease,
            // and check whether another active device holds the earliest owner lock.
            final ownerDevices = await db.rawQuery(
              'SELECT d.device_id FROM org_devices d '
              'JOIN org_user_branches ub ON ub.user_id=d.assigned_user_id '
              'AND ub.branch_id=d.branch_id AND ub.deleted_at_ms IS NULL '
              "WHERE d.branch_id=? AND d.status='active' AND ub.role_code='OWNER' "
              'ORDER BY d.device_id ASC',
              [branchId],
            );
            if (ownerDevices.isEmpty ||
                ownerDevices.first['device_id'] == device) {
              isOwnerDevice = true;
              primaryOwnerDeviceId = device;
              authorizedOwnerDeviceIds = <int>[device];
              ownerDeviceReason =
                  'Verified active Owner device ($actorSource; central '
                  'designation sync pending).';
            } else {
              isOwnerDevice = false;
              primaryOwnerDeviceId = ownerDevices.first['device_id'] as int?;
              if (primaryOwnerDeviceId != null) {
                authorizedOwnerDeviceIds = <int>[primaryOwnerDeviceId];
              }
              ownerDeviceReason =
                  'Secondary Owner login detected; only the primary Owner '
                  'device can manage branch devices.';
            }
          }
        }
        actor = AdminActorContext(
          userId: u['user_id'] as int,
          userUid: u['user_uid'] as String,
          displayName: u['display_name'] as String,
          roleCode: role,
          verified: true,
          isOwnerDevice: isOwnerDevice,
          ownerDeviceReason: ownerDeviceReason,
          ownerPolicyMode: ownerPolicyMode,
          primaryOwnerDeviceId: primaryOwnerDeviceId,
          authorizedOwnerDeviceIds: List<int>.unmodifiable(
            authorizedOwnerDeviceIds,
          ),
          leaseKeyId: leaseKeyId,
          leasePolicyRevision: leasePolicyRevision,
          leaseExpiresMs: leaseExpiresMs,
          leaseVerifiedServerMs: leaseVerifiedServerMs,
          leaseValid: leaseValid,
        );
      }
    }

    return AdminPolicySnapshot(
      isActivated: true,
      moduleEnabled: moduleEnabled,
      enabledSubmodules: Set<String>.unmodifiable(enabledSubmodules),
      features: Map<String, AdminFeatureRecord>.unmodifiable(features),
      actor: actor,
    );
  }

  // --------------------------------------------------------------------------
  // 1. Overview Snapshot
  // --------------------------------------------------------------------------

  Future<Map<String, Object?>> loadOverviewSnapshot({
    ControllingEngine? controller,
    List<SystemNotice>? notices,
    String? appVersion,
  }) async {
    final policy = await loadPolicy();
    if (!isActivated) {
      return {
        'activated': false,
        'policy': policy,
        'app_version': appVersion ?? '1.0.0',
        'schema_version': DatabaseTables.version,
      };
    }
    policy.requireFunction(AdminFunctionKeys.overviewOpen);
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final branchRow = (await db.query(
      'org_branches',
      where: 'branch_id=?',
      whereArgs: [branchId],
      limit: 1,
    )).single;
    final tenantName = await database.readSystemBusinessName();
    final plan = await database.readSystemPlan('plan.current');
    final limits = await database.readSystemPlan('plan.import_limits');
    final devices = await db.query(
      'org_devices',
      where: "branch_id=? AND status='active'",
      whereArgs: [branchId],
    );
    final thisDevice = devices
        .where((d) => d['device_id'] == database.deviceId)
        .firstOrNull;
    final queueStats = await db.rawQuery(
      "SELECT status, COUNT(*) AS n FROM syn_queue "
      "WHERE branch_uid=? AND direction='PUSH' GROUP BY status",
      [database.branchUid],
    );
    var pendingQueue = 0;
    var failedQueue = 0;
    for (final row in queueStats) {
      final st = row['status']?.toString() ?? '';
      final n = (row['n'] as int?) ?? 0;
      if (st == 'PENDING') pendingQueue += n;
      if (st == 'FAILED' || st == 'ERROR') failedQueue += n;
    }
    final cmdStats = await db.rawQuery(
      'SELECT state, COUNT(*) AS n FROM syn_replica_commands '
      'WHERE branch_id=? AND deleted_at_ms IS NULL GROUP BY state',
      [branchId],
    );
    var pendingCommands = 0;
    var conflictCommands = 0;
    for (final row in cmdStats) {
      final st = row['state']?.toString() ?? '';
      final n = (row['n'] as int?) ?? 0;
      if (st == 'PENDING') pendingCommands += n;
      if (st == 'CONFLICT' || st == 'REJECTED') conflictCommands += n;
    }
    final pendingApprovals = (await db.rawQuery(
      'SELECT COUNT(*) AS n FROM ops_work_items '
      "WHERE branch_id=? AND state='PENDING_HOSTING_SYNC' AND deleted_at_ms IS NULL",
      [branchId],
    )).single['n'] as int;

    return {
      'activated': true,
      'policy': policy,
      'tenant_name': tenantName ?? branchRow['name'],
      'branch_name': branchRow['name'],
      'branch_code': branchRow['branch_code'],
      'business_type': branchRow['business_type'],
      'device_label': thisDevice?['device_label'] ?? 'POS Device',
      'device_platform': thisDevice?['platform'] ?? Platform.operatingSystem,
      'active_device_count': devices.length,
      'device_limit': limits?['devices'],
      'plan': plan,
      'pending_queue': pendingQueue,
      'failed_queue': failedQueue,
      'pending_commands': pendingCommands,
      'conflict_commands': conflictCommands,
      'pending_approvals': pendingApprovals,
      'readiness': controller?.infrastructure.readiness ?? ApiReadiness.unknown,
      'last_system_sync': controller?.lastSystemSyncAt,
      'catalog_revision': controller?.systemCatalogRevision,
      'notices': notices ?? controller?.cachedNotices ?? const <SystemNotice>[],
      'app_version': appVersion ?? controller?.installedVersion ?? '1.0.0',
      'schema_version': DatabaseTables.version,
    };
  }

  // --------------------------------------------------------------------------
  // 2. Data Management (Export, Job History & Data Quality Review)
  // --------------------------------------------------------------------------

  Future<AdminExportResult> exportDataset(
    ImportType type, {
    required bool asExcel,
  }) async {
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.dataManagementExportBusinessData,
        write: false,
        requireManagerOrOwner: true,
      );
      final tenant = database.tenantUid!;
      final branchId = await _activeBranchId(txn);
      late final List<String> headers;
      final dataRows = <List<String>>[];

      switch (type) {
        case ImportType.units:
          headers = const ['unit_code', 'unit_name', 'decimal_precision'];
          final rows = await txn.query(
            'mst_units',
            where: 'is_active=1 AND deleted_at_ms IS NULL',
            orderBy: 'unit_code ASC',
          );
          for (final r in rows) {
            dataRows.add([
              r['unit_code']?.toString() ?? '',
              r['unit_name']?.toString() ?? '',
              r['decimal_precision']?.toString() ?? '3',
            ]);
          }
        case ImportType.categories:
          headers = const ['category_code', 'category_name', 'sort_order'];
          final rows = await txn.query(
            'mst_categories',
            where: 'tenant_uid=? AND is_active=1 AND deleted_at_ms IS NULL',
            whereArgs: [tenant],
            orderBy: 'sort_order ASC, category_code ASC',
          );
          for (final r in rows) {
            dataRows.add([
              r['category_code']?.toString() ?? '',
              r['name']?.toString() ?? '',
              r['sort_order']?.toString() ?? '0',
            ]);
          }
        case ImportType.products:
          headers = const [
            'item_code',
            'item_name',
            'item_type',
            'unit_code',
            'category_code',
            'barcode',
          ];
          final rows = await txn.rawQuery(
            'SELECT i.item_code, i.item_name, i.item_type, i.barcode, '
            'u.unit_code, c.category_code '
            'FROM mst_items i '
            'JOIN mst_units u ON u.unit_id=i.unit_id '
            'LEFT JOIN mst_categories c ON c.category_id=i.category_id '
            'WHERE i.tenant_uid=? AND i.is_active=1 AND i.deleted_at_ms IS NULL '
            'ORDER BY i.item_code ASC',
            [tenant],
          );
          for (final r in rows) {
            dataRows.add([
              r['item_code']?.toString() ?? '',
              r['item_name']?.toString() ?? '',
              r['item_type']?.toString() ?? 'PRODUCT',
              r['unit_code']?.toString() ?? '',
              r['category_code']?.toString() ?? '',
              r['barcode']?.toString() ?? '',
            ]);
          }
        case ImportType.prices:
          headers = const [
            'item_code',
            'item_name',
            'selling_price',
            'cost_price',
            'reorder_level',
            'is_available',
          ];
          final rows = await txn.rawQuery(
            'SELECT i.item_code, i.item_name, bi.selling_price_paise, '
            'bi.cost_price_paise, bi.reorder_level_milli, bi.is_available '
            'FROM mst_branch_items bi '
            'JOIN mst_items i ON i.item_id=bi.item_id '
            'WHERE bi.branch_id=? AND bi.deleted_at_ms IS NULL '
            'AND i.deleted_at_ms IS NULL ORDER BY i.item_code ASC',
            [branchId],
          );
          for (final r in rows) {
            final sp = ((r['selling_price_paise'] as int?) ?? 0) / 100.0;
            final cp = ((r['cost_price_paise'] as int?) ?? 0) / 100.0;
            final rl = ((r['reorder_level_milli'] as int?) ?? 0) / 1000.0;
            dataRows.add([
              r['item_code']?.toString() ?? '',
              r['item_name']?.toString() ?? '',
              sp.toStringAsFixed(2),
              cp.toStringAsFixed(2),
              rl.toStringAsFixed(3),
              r['is_available'] == 1 ? 'YES' : 'NO',
            ]);
          }
        case ImportType.customers:
        case ImportType.suppliers:
          headers = const ['name', 'phone', 'tax_number', 'party_type'];
          final kind = type == ImportType.customers ? 'CUSTOMER' : 'SUPPLIER';
          final rows = await txn.query(
            'mst_parties',
            columns: ['party_name', 'phone', 'tax_number', 'party_type'],
            where:
                "tenant_uid=? AND (branch_id=? OR branch_id IS NULL) "
                "AND is_active=1 AND deleted_at_ms IS NULL "
                "AND party_type IN (?, 'BOTH')",
            whereArgs: [tenant, branchId, kind],
            orderBy: 'party_name ASC',
          );
          for (final r in rows) {
            dataRows.add([
              r['party_name']?.toString() ?? '',
              r['phone']?.toString() ?? '',
              r['tax_number']?.toString() ?? '',
              r['party_type']?.toString() ?? kind,
            ]);
          }
        case ImportType.employees:
        case ImportType.staff:
          // Strictly redacted: NEVER export credential_reference, passwords or keys.
          headers = const ['display_name', 'role_code', 'status'];
          final rows = await txn.rawQuery(
            'SELECT u.display_name, ub.role_code, u.status '
            'FROM org_user_branches ub '
            'JOIN org_users u ON u.user_id=ub.user_id '
            'WHERE ub.branch_id=? AND u.tenant_uid=? '
            'AND ub.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL '
            'ORDER BY u.display_name ASC',
            [branchId, tenant],
          );
          for (final r in rows) {
            dataRows.add([
              r['display_name']?.toString() ?? '',
              r['role_code']?.toString() ?? '',
              r['status']?.toString() ?? '',
            ]);
          }
      }

      late final Uint8List bytes;
      late final String fileName;
      if (asExcel) {
        final book = Excel.createExcel();
        final sheet = book[type.title];
        sheet.appendRow(headers.map(TextCellValue.new).toList());
        for (final row in dataRows) {
          sheet.appendRow(row.map(TextCellValue.new).toList());
        }
        if (book.tables.containsKey('Sheet1')) book.delete('Sheet1');
        final saved = book.save();
        if (saved == null || saved.isEmpty) {
          throw StateError('Unable to generate Excel export.');
        }
        bytes = Uint8List.fromList(saved);
        fileName = 'KALLAH_${type.name}_export.xlsx';
      } else {
        final csvText = const ListToCsvConverter().convert([
          headers,
          ...dataRows,
        ]);
        bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csvText)]);
        fileName = 'KALLAH_${type.name}_export.csv';
      }

      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'data_export',
        entityUid: fileName,
        action: 'EXPORT',
        details: {
          'dataset': type.title,
          'format': asExcel ? 'xlsx' : 'csv',
          'row_count': dataRows.length,
          'redacted': true,
        },
      );

      return AdminExportResult(
        fileName: fileName,
        bytes: bytes,
        rowCount: dataRows.length,
        datasetTitle: type.title,
      );
    });
  }

  Future<List<Map<String, Object?>>> loadDataJobHistory() async {
    if (!isActivated) return const [];
    final policy = await loadPolicy();
    policy.requireFunction(AdminFunctionKeys.dataManagementOpen);
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    return db.query(
      'sys_audit_events',
      where:
          "branch_id=? AND entity_type IN ('data_import','data_export') "
          'AND deleted_at_ms IS NULL',
      whereArgs: [branchId],
      orderBy: 'event_at_ms DESC',
      limit: 50,
    );
  }

  /// Returns v2 onboarding mapping status gated by
  /// `admin.data_management.v2_onboarding_mapping`.
  Future<Map<String, Object?>> loadV2OnboardingStatus() async {
    final policy = await loadPolicy();
    if (isActivated) {
      policy.requireFunction(AdminFunctionKeys.dataManagementV2OnboardingMapping);
    }
    return {
      'enabled': policy.canUse(
        AdminFunctionKeys.dataManagementV2OnboardingMapping,
      ),
      'v2_domains': const [
        'inv_unit',
        'inv_category',
        'inv_product',
        'inv_branch_item',
      ],
      'onboarding_sheets': const ['03_CATEGORIES_UNITS', '04_PRODUCTS_PRICING'],
      'v1_pipeline_datasets': ImportType.values.map((e) => e.name).toList(),
    };
  }

  Future<List<AdminDataQualityIssue>> scanDataQuality() async {
    if (!isActivated) return const [];
    final policy = await loadPolicy();
    policy.requireFunction(AdminFunctionKeys.dataManagementDataQualityReview);
    policy.requireFunction(AdminFunctionKeys.dataManagementDuplicateRecordCheck);
    final db = await database.open();
    final tenant = database.tenantUid!;
    final branchId = await _activeBranchId(db);
    final issues = <AdminDataQualityIssue>[];

    // 1. Potential duplicate parties by phone within active tenant/branch.
    final dupPhones = await db.rawQuery(
      'SELECT phone, COUNT(*) AS cnt FROM mst_parties '
      'WHERE tenant_uid=? AND (branch_id=? OR branch_id IS NULL) '
      "AND phone IS NOT NULL AND TRIM(phone) != '' "
      'AND is_active=1 AND deleted_at_ms IS NULL '
      'GROUP BY LOWER(TRIM(phone)) HAVING COUNT(*) > 1 LIMIT 25',
      [tenant, branchId],
    );
    for (final row in dupPhones) {
      issues.add(
        AdminDataQualityIssue(
          category: 'Duplicate Phone',
          severity: 'warning',
          title: 'Phone ${row['phone']} appears ${row['cnt']} times',
          detail:
              'Review in Customers or Suppliers module before merging or archiving.',
          owningModule: 'Customers / Suppliers',
        ),
      );
    }

    // 2. Duplicate barcodes across active products.
    final dupBarcodes = await db.rawQuery(
      'SELECT barcode, COUNT(*) AS cnt FROM mst_items '
      'WHERE tenant_uid=? AND barcode IS NOT NULL '
      "AND TRIM(barcode) != '' AND is_active=1 AND deleted_at_ms IS NULL "
      'GROUP BY TRIM(barcode) HAVING COUNT(*) > 1 LIMIT 25',
      [tenant],
    );
    for (final row in dupBarcodes) {
      issues.add(
        AdminDataQualityIssue(
          category: 'Duplicate Barcode',
          severity: 'error',
          title: 'Barcode ${row['barcode']} used by ${row['cnt']} items',
          detail:
              'Resolve duplicate product barcodes in Inventory & Stock to avoid billing scans hitting the wrong item.',
          owningModule: 'Inventory & Stock',
        ),
      );
    }

    // 3. Active products missing branch selling price.
    final unpriced = await db.rawQuery(
      'SELECT i.item_code, i.item_name FROM mst_items i '
      'LEFT JOIN mst_branch_items bi ON bi.item_id=i.item_id '
      'AND bi.branch_id=? AND bi.deleted_at_ms IS NULL '
      'WHERE i.tenant_uid=? AND i.is_active=1 AND i.deleted_at_ms IS NULL '
      'AND bi.branch_item_id IS NULL LIMIT 25',
      [branchId, tenant],
    );
    for (final row in unpriced) {
      issues.add(
        AdminDataQualityIssue(
          category: 'Missing Branch Price',
          severity: 'info',
          title: '${row['item_name']} (${row['item_code']}) has no branch price',
          detail:
              'Configure selling/cost price in Inventory & Stock or Stock & Prices CSV import.',
          owningModule: 'Inventory & Stock',
        ),
      );
    }
    return issues;
  }

  // --------------------------------------------------------------------------
  // 3. Access & Security
  // --------------------------------------------------------------------------

  Future<Map<String, Object?>> loadAccessSecuritySnapshot() async {
    final policy = await loadPolicy();
    if (!isActivated) {
      return {
        'activated': false,
        'policy': policy,
        'roster': const {'devices': <Object?>[], 'users': <Object?>[]},
        'session_policy': const AdminSessionSecurityPolicy(),
        'work_items': const <Map<String, Object?>>[],
        'audit_logs': const <Map<String, Object?>>[],
      };
    }
    policy.requireFunction(AdminFunctionKeys.accessSecurityOpen);
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final roster = policy.canUse(
          AdminFunctionKeys.accessSecurityRolePermissionMatrix,
        )
        ? (await database.readSystemRoster() ??
            const {'devices': <Object?>[], 'users': <Object?>[]})
        : const {'devices': <Object?>[], 'users': <Object?>[]};
    final sessionJson = await _readSettingJson(
      db,
      scopeType: 'BRANCH',
      scopeUid: database.branchUid!,
      key: _sessionPolicyKey,
    );
    final sessionPolicy = AdminSessionSecurityPolicy(
      inactivityMinutes: (sessionJson?['inactivity_minutes'] as int?) ?? 15,
      requireStepUpAuth: (sessionJson?['require_step_up_auth'] as bool?) ?? true,
    );
    final workItems = policy.canUse(
          AdminFunctionKeys.accessSecurityCriticalChangeApproval,
        )
        ? await db.query(
            'ops_work_items',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 50,
          )
        : const <Map<String, Object?>>[];
    final auditLogs = policy.canUse(AdminFunctionKeys.accessSecurityAuditLogView)
        ? await loadAuditLogs(limit: 50)
        : const <Map<String, Object?>>[];
    return {
      'activated': true,
      'policy': policy,
      'roster': roster,
      'session_policy': sessionPolicy,
      'work_items': workItems,
      'audit_logs': auditLogs,
      'can_role_matrix': policy.canUse(
        AdminFunctionKeys.accessSecurityRolePermissionMatrix,
      ),
      'can_access_denied_feedback': policy.canUse(
        AdminFunctionKeys.accessSecurityAccessDeniedFeedback,
      ),
    };
  }

  Future<void> saveSessionSecurityPolicy(
    AdminSessionSecurityPolicy next,
  ) async {
    const validMinutes = <int>{0, 5, 15, 30, 60};
    if (!validMinutes.contains(next.inactivityMinutes)) {
      throw ArgumentError('Inactivity timeout must be 0, 5, 15, 30 or 60 min.');
    }
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.accessSecuritySessionTimeoutPolicy,
        write: true,
        requireManagerOrOwner: true,
      );
      final branchId = await _activeBranchId(txn);
      final previous = await _readSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: database.branchUid!,
        key: _sessionPolicyKey,
      );
      final nextMap = <String, Object?>{
        'inactivity_minutes': next.inactivityMinutes,
        'require_step_up_auth': next.requireStepUpAuth,
      };
      await _upsertSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: database.branchUid!,
        key: _sessionPolicyKey,
        value: nextMap,
        suppressPush: false,
      );
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'security_policy',
        entityUid: _sessionPolicyKey,
        action: 'UPDATE',
        details: {'before': previous, 'after': nextMap},
      );
    });
    if (api != null) {
      await _syncBranchSettingToHosting(_sessionPolicyKey, {
        'inactivity_minutes': next.inactivityMinutes,
        'require_step_up_auth': next.requireStepUpAuth,
      });
      await controller?.refreshAll();
    }
  }

  Future<String> submitRolePermissionPolicyRequest({
    required String targetRole,
    int? targetUserId,
    required Map<String, bool> requestedGrants,
    required String reason,
  }) async {
    final normalizedRole = targetRole.trim().toUpperCase();
    if (!const {'EMPLOYEE', 'SENIOR_EMPLOYEE', 'MANAGER'}
        .contains(normalizedRole)) {
      throw ArgumentError(
        'Staff role must be EMPLOYEE, SENIOR_EMPLOYEE, or MANAGER.',
      );
    }
    if (requestedGrants.isEmpty) {
      throw ArgumentError('Select at least one module/function change.');
    }
    if (reason.trim().isEmpty || reason.trim().length > 240) {
      throw ArgumentError('Provide a concise reason (1-240 characters).');
    }
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.accessSecurityFunctionPermissionPolicy,
        write: true,
        requireOwnerDevice: true,
      );
      // Enforce plan/branch ceiling: cannot request enabling a feature that is
      // blocked by plan tier, missing plan entitlement, or branch disable.
      for (final entry in requestedGrants.entries) {
        if (!entry.value) continue;
        final existing = policy.features[entry.key];
        if (existing != null &&
            !existing.enabled &&
            (AdminPolicySnapshot.isPlanReason(existing.reasonCode) ||
                existing.reasonCode == 'BRANCH_DISABLED' ||
                existing.reasonCode == 'MODULE_DISABLED')) {
          throw AdminAccessDeniedException(
            functionKey: entry.key,
            reasonCode: existing.reasonCode,
            message:
                'Cannot grant ${entry.key}: ${AdminPolicySnapshot.explainReasonCode(existing.reasonCode)}',
            requiresPlanUpgrade:
                AdminPolicySnapshot.isPlanReason(existing.reasonCode),
          );
        }
      }
      final branchId = await _activeBranchId(txn);
      final recordUid = 'polreq:${_uid()}';
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final sourceUid = targetUserId != null
          ? 'user:$targetUserId'
          : 'role:$normalizedRole';
      final payload = jsonEncode({
        'target_role': normalizedRole,
        'target_user_id': ?targetUserId,
        'requested_grants': requestedGrants,
        'reason': reason.trim(),
      });
      final syncedLive = api != null;
      if (syncedLive) {
        await api!.authenticatedJson(
          'POST',
          '/api/v1/devices/owner/permissions',
          body: {
            'target_role': normalizedRole.toLowerCase(),
            'target_user_id': targetUserId ?? 0,
            'grants': requestedGrants,
            'reason': reason.trim(),
          },
          operation: 'Update branch role permissions',
        );
      }
      await txn.insert('ops_work_items', {
        'branch_id': branchId,
        'record_uid': recordUid,
        'source_kind': 'POLICY_CHANGE',
        'source_uid': sourceUid,
        'action_code': 'UPDATE_ROLE_PERMISSIONS',
        'state': syncedLive ? 'COMPLETED' : 'PENDING_HOSTING_SYNC',
        'requested_by': policy.actor.userUid ?? 'owner',
        'assignee_uid': targetUserId != null
            ? 'system:user:${database.tenantUid}:$targetUserId'
            : null,
        'reason': payload,
        'request_key': 'policy:$sourceUid:$now:${_uid().substring(0, 8)}',
        'record_version': 1,
        'modified_at_ms': now,
      });
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'role_permission_policy',
        entityUid: recordUid,
        action: syncedLive ? 'APPLIED_POLICY_UPDATE' : 'REQUEST_POLICY_UPDATE',
        details: {
          'target_role': normalizedRole,
          'target_user_id': targetUserId,
          'change_count': requestedGrants.length,
          'reason': reason.trim(),
          'synced_to_hosting': syncedLive,
        },
      );
      return recordUid;
    });
  }

  Future<void> cancelPendingWorkItem(String recordUid, String reason) async {
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.accessSecurityCriticalChangeApproval,
        write: true,
        requireOwnerDevice: true,
      );
      final branchId = await _activeBranchId(txn);
      final existing = await txn.query(
        'ops_work_items',
        where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
        whereArgs: [branchId, recordUid],
        limit: 1,
      );
      if (existing.isEmpty) {
        throw StateError('Pending request not found.');
      }
      if (existing.single['state'] != 'PENDING_HOSTING_SYNC') {
        throw StateError('Only pending requests can be cancelled.');
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await txn.update(
        'ops_work_items',
        {
          'state': 'CANCELLED',
          'record_version': (existing.single['record_version'] as int) + 1,
          'modified_at_ms': now,
        },
        where: 'branch_id=? AND record_uid=?',
        whereArgs: [branchId, recordUid],
      );
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'work_item',
        entityUid: recordUid,
        action: 'CANCEL_REQUEST',
        details: {'reason': reason.trim()},
      );
    });
  }

  Future<List<Map<String, Object?>>> loadAuditLogs({
    String? entityType,
    String? search,
    int limit = 100,
  }) async {
    if (!isActivated) return const [];
    final policy = await loadPolicy();
    policy.requireFunction(AdminFunctionKeys.accessSecurityAuditLogView);
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final whereParts = <String>['a.branch_id=?', 'a.deleted_at_ms IS NULL'];
    final args = <Object?>[branchId];
    if (entityType != null && entityType.isNotEmpty && entityType != 'ALL') {
      whereParts.add('a.entity_type=?');
      args.add(entityType);
    }
    if (search != null && search.trim().isNotEmpty) {
      whereParts.add(
        '(LOWER(a.action) LIKE ? OR LOWER(a.entity_type) LIKE ? OR LOWER(a.entity_uid) LIKE ?)',
      );
      final like = '%${search.trim().toLowerCase()}%';
      args.addAll([like, like, like]);
    }
    final rows = await db.rawQuery(
      'SELECT a.audit_id, a.audit_uid, a.actor_user_id, u.display_name AS actor_name, '
      'a.device_id, a.entity_type, a.entity_uid, a.action, a.event_at_ms, a.details_json '
      'FROM sys_audit_events a '
      'LEFT JOIN org_users u ON u.user_id=a.actor_user_id '
      'WHERE ${whereParts.join(' AND ')} '
      'ORDER BY a.event_at_ms DESC LIMIT ?',
      [...args, limit],
    );
    return [
      for (final row in rows)
        <String, Object?>{
          ...row,
          'details_redacted': _redactDetailsJson(row['details_json'] as String?),
        },
    ];
  }

  String _redactDetailsJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '{}';
    try {
      return const JsonEncoder.withIndent('  ')
          .convert(redactSecrets(jsonDecode(raw)));
    } catch (_) {
      return raw;
    }
  }

  // --------------------------------------------------------------------------
  // 4. License & Devices + Owner Device Management
  // --------------------------------------------------------------------------

  Future<Map<String, Object?>> loadLicenseDevicesSnapshot({
    List<SystemNotice>? notices,
  }) async {
    final policy = await loadPolicy();
    if (!isActivated) {
      return {
        'activated': false,
        'policy': policy,
        'plan': null,
        'limits': null,
        'devices': const <Map<String, Object?>>[],
        'users': const <Map<String, Object?>>[],
        'modules': const <Map<String, Object?>>[],
        'pending_device_requests': const <Map<String, Object?>>[],
        'notices': notices ?? const <SystemNotice>[],
      };
    }
    policy.requireFunction(AdminFunctionKeys.licenseDevicesOpen);
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final plan = await database.readSystemPlan('plan.current');
    final limits = await database.readSystemPlan('plan.import_limits');
    final roster = await database.readSystemRoster();
    final modules = await database.readSystemModules();
    final pendingRequests = await db.query(
      'ops_work_items',
      where:
          "branch_id=? AND state='PENDING_HOSTING_SYNC' "
          "AND source_kind IN ('DEVICE_ENROLLMENT','DEVICE_REASSIGNMENT','DEVICE_REVOCATION','LICENSE_ROTATION') "
          'AND deleted_at_ms IS NULL',
      whereArgs: [branchId],
      orderBy: 'modified_at_ms DESC',
    );
    final rawDevices = (roster?['devices'] as List?) ?? const [];
    final rawUsers = (roster?['users'] as List?) ?? const [];
    final activeDevices = rawDevices
        .whereType<Map>()
        .where((d) => d['status'] == 'active')
        .length;
    final pendingEnrollments = pendingRequests
        .where((r) => r['source_kind'] == 'DEVICE_ENROLLMENT')
        .length;
    final deviceLimit = limits?['devices'] as int?;

    final canPlan = policy.canUse(AdminFunctionKeys.licenseDevicesPlanSummary);
    final canQuota = policy.canUse(AdminFunctionKeys.licenseDevicesDeviceQuota);
    final canList = policy.canUse(AdminFunctionKeys.licenseDevicesDeviceList);
    final canMapping = policy.canUse(
      AdminFunctionKeys.licenseDevicesDeviceUserMapping,
    );
    final canHealth = policy.canUse(
      AdminFunctionKeys.licenseDevicesActivationHealth,
    );

    return {
      'activated': true,
      'policy': policy,
      'plan': canPlan ? plan : null,
      'limits': (canPlan || canQuota) ? limits : null,
      'active_device_count': canQuota || canList ? activeDevices : 0,
      'pending_enrollment_count': canQuota ? pendingEnrollments : 0,
      'device_limit': canQuota ? deviceLimit : null,
      'current_device_id': database.deviceId,
      'devices': canList
          ? [
              for (final d in rawDevices.whereType<Map>())
                Map<String, Object?>.from(d),
            ]
          : const <Map<String, Object?>>[],
      'users': canMapping
          ? [
              for (final u in rawUsers.whereType<Map>())
                Map<String, Object?>.from(u),
            ]
          : const <Map<String, Object?>>[],
      'modules': modules,
      'pending_device_requests': pendingRequests,
      'notices': notices ?? const <SystemNotice>[],
      'can_plan_summary': canPlan,
      'can_device_quota': canQuota,
      'can_device_list': canList,
      'can_device_user_mapping': canMapping,
      'can_activation_health': canHealth,
    };
  }

  /// Owner Device Management: Prepare an additional staff device within the
  /// dynamic plan device quota (`plan.import_limits['devices']`).
  /// Uses canonical key `admin.license_devices.device_reassignment_request`.
  Future<String> requestPrepareStaffDevice({
    required String deviceLabel,
    required String platform,
    required int staffUserId,
    required String roleCode,
    required List<String> allowedModules,
    required String reason,
  }) async {
    final trimmedLabel = deviceLabel.trim();
    final normalizedPlatform = platform.trim().toLowerCase();
    final normalizedRole = roleCode.trim().toUpperCase();
    if (trimmedLabel.isEmpty || trimmedLabel.length > 80) {
      throw ArgumentError('Device label must be 1 to 80 characters.');
    }
    if (!const {'android', 'windows'}.contains(normalizedPlatform)) {
      throw ArgumentError('Platform must be android or windows.');
    }
    if (!const {'EMPLOYEE', 'SENIOR_EMPLOYEE', 'MANAGER'}
        .contains(normalizedRole)) {
      throw ArgumentError(
        'Staff device role must be EMPLOYEE, SENIOR_EMPLOYEE, or MANAGER.',
      );
    }
    if (allowedModules.isEmpty) {
      throw ArgumentError('Select at least one enabled module for the staff device.');
    }
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
        write: true,
        requireOwnerDevice: true,
      );
      final branchId = await _activeBranchId(txn);
      final limits = await _readSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: database.branchUid!,
        key: DataImportService.planPolicy,
        requireSynced: true,
      );
      final deviceLimit = limits?['devices'];
      if (deviceLimit is! int || deviceLimit <= 0) {
        throw StateError(
          'Plan device limit is not synced locally. Run System Sync before preparing a device.',
        );
      }
      final activeCount = (await txn.rawQuery(
        "SELECT COUNT(*) AS n FROM org_devices WHERE branch_id=? AND status='active'",
        [branchId],
      )).single['n'] as int;
      final pendingCount = (await txn.rawQuery(
        'SELECT COUNT(*) AS n FROM ops_work_items '
        "WHERE branch_id=? AND source_kind='DEVICE_ENROLLMENT' "
        "AND state='PENDING_HOSTING_SYNC' AND deleted_at_ms IS NULL",
        [branchId],
      )).single['n'] as int;
      if (activeCount + pendingCount >= deviceLimit) {
        throw AdminAccessDeniedException(
          functionKey: AdminFunctionKeys.licenseDevicesDeviceQuota,
          reasonCode: 'PLAN_TIER_DENIED',
          message:
              'Device quota reached ($activeCount active + $pendingCount pending '
              'of $deviceLimit allowed by current plan). Upgrade plan or revoke an unused device.',
          requiresPlanUpgrade: true,
        );
      }

      // Verify staff user belongs to this active branch.
      final staff = await txn.rawQuery(
        'SELECT u.user_id, u.user_uid, u.display_name '
        'FROM org_user_branches ub JOIN org_users u ON u.user_id=ub.user_id '
        "WHERE u.user_id=? AND u.tenant_uid=? AND u.status='ACTIVE' "
        'AND ub.branch_id=? AND ub.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL '
        'LIMIT 1',
        [staffUserId, database.tenantUid, branchId],
      );
      if (staff.isEmpty) {
        throw StateError('Selected staff member is not active in this branch.');
      }

      // Enforce module ceiling: every requested module must be enabled in app_modules.
      final enabledModules = (await txn.query(
        'app_modules',
        columns: ['module_key'],
        where: 'enabled=1 AND deleted_at_ms IS NULL',
      )).map((r) => r['module_key'] as String).toSet();
      final disallowed =
          allowedModules.where((m) => !enabledModules.contains(m)).toList();
      if (disallowed.isNotEmpty) {
        throw AdminAccessDeniedException(
          functionKey: AdminFunctionKeys.accessSecurityFunctionPermissionPolicy,
          reasonCode: 'PLAN_ENTITLEMENT_REQUIRED',
          message:
              'Cannot grant modules unavailable on this branch: ${disallowed.join(', ')}',
          requiresPlanUpgrade: true,
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recordUid = 'devenroll:${_uid()}';
      final details = <String, Object?>{
        'device_label': trimmedLabel,
        'platform': normalizedPlatform,
        'staff_user_id': staffUserId,
        'staff_name': staff.single['display_name'],
        'role_code': normalizedRole,
        'allowed_modules': allowedModules,
        'quota_snapshot': {
          'active': activeCount,
          'pending': pendingCount,
          'limit': deviceLimit,
        },
        'reason': reason.trim().isEmpty
            ? 'Owner prepared staff device'
            : reason.trim(),
      };
      final syncedLive = api != null;
      Map<String, dynamic>? liveResp;
      if (syncedLive) {
        liveResp = await api!.authenticatedJson(
          'POST',
          '/api/v1/devices/owner/enroll',
          body: {
            'device_label': trimmedLabel,
            'platform': normalizedPlatform,
            'staff_user_id': staffUserId,
            'role_code': normalizedRole.toLowerCase(),
            'allowed_modules': allowedModules,
            'reason': details['reason'],
          },
          operation: 'Enroll staff device',
        );
        _lastOwnerApiResult = liveResp;
      }
      await txn.insert('ops_work_items', {
        'branch_id': branchId,
        'record_uid': recordUid,
        'source_kind': 'DEVICE_ENROLLMENT',
        'source_uid': liveResp != null
            ? 'device:${liveResp['device_id']}'
            : 'device:new:$trimmedLabel',
        'action_code': 'PREPARE_STAFF_DEVICE',
        'state': syncedLive ? 'COMPLETED' : 'PENDING_HOSTING_SYNC',
        'requested_by': policy.actor.userUid ?? 'owner',
        'assignee_uid': staff.single['user_uid'] as String,
        'reason': jsonEncode(details),
        'request_key': 'enroll:$branchId:$now:${_uid().substring(0, 8)}',
        'record_version': 1,
        'modified_at_ms': now,
      });
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'device_enrollment',
        entityUid: recordUid,
        action: 'PREPARE_STAFF_DEVICE',
        details: {
          ...details,
          'synced_to_hosting': syncedLive,
          if (liveResp?['device_id'] != null)
            'enrolled_device_id': liveResp!['device_id'],
        },
      );
      return recordUid;
    });
  }

  Map<String, dynamic>? _lastOwnerApiResult;

  /// Returns and clears the most recent live Hosting API response (e.g. containing
  /// one-time enrollment or rotated license key for single display to the Owner).
  Map<String, dynamic>? consumeLastOwnerApiResult() {
    final res = _lastOwnerApiResult;
    _lastOwnerApiResult = null;
    return res;
  }

  Future<String> requestDeviceReassignment({
    required int targetDeviceId,
    required int targetUserId,
    required String targetRoleCode,
    required String reason,
  }) async {
    final normalizedRole = targetRoleCode.trim().toUpperCase();
    if (!const {'EMPLOYEE', 'SENIOR_EMPLOYEE', 'MANAGER'}
        .contains(normalizedRole)) {
      throw ArgumentError('Role must be EMPLOYEE, SENIOR_EMPLOYEE, or MANAGER.');
    }
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
        write: true,
        requireOwnerDevice: true,
      );
      if (targetDeviceId == database.deviceId) {
        throw StateError(
          'Cannot reassign the primary Owner device locally. Use central recovery.',
        );
      }
      final branchId = await _activeBranchId(txn);
      final target = await txn.query(
        'org_devices',
        where: 'device_id=? AND branch_id=?',
        whereArgs: [targetDeviceId, branchId],
        limit: 1,
      );
      if (target.isEmpty) {
        throw StateError('Target device not found in this branch.');
      }
      final staff = await txn.rawQuery(
        'SELECT u.user_uid, u.display_name FROM org_user_branches ub '
        'JOIN org_users u ON u.user_id=ub.user_id '
        "WHERE u.user_id=? AND u.tenant_uid=? AND u.status='ACTIVE' "
        'AND ub.branch_id=? AND ub.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL '
        'LIMIT 1',
        [targetUserId, database.tenantUid, branchId],
      );
      if (staff.isEmpty) {
        throw StateError('Selected employee is not active in this branch.');
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recordUid = 'devreassign:${_uid()}';
      final details = <String, Object?>{
        'device_id': targetDeviceId,
        'device_label': target.single['device_label'],
        'target_user_id': targetUserId,
        'target_user_name': staff.single['display_name'],
        'target_role_code': normalizedRole,
        'reason': reason.trim().isEmpty ? 'Owner device reassignment' : reason.trim(),
      };
      final syncedLive = api != null;
      if (syncedLive) {
        await api!.authenticatedJson(
          'POST',
          '/api/v1/devices/owner/$targetDeviceId/assign',
          body: {
            'staff_user_id': targetUserId,
            'role_code': normalizedRole.toLowerCase(),
            'reason': details['reason'],
          },
          operation: 'Reassign staff device',
        );
      }
      await txn.insert('ops_work_items', {
        'branch_id': branchId,
        'record_uid': recordUid,
        'source_kind': 'DEVICE_REASSIGNMENT',
        'source_uid': 'device:$targetDeviceId',
        'action_code': 'REASSIGN_DEVICE',
        'state': syncedLive ? 'COMPLETED' : 'PENDING_HOSTING_SYNC',
        'requested_by': policy.actor.userUid ?? 'owner',
        'assignee_uid': staff.single['user_uid'] as String,
        'reason': jsonEncode(details),
        'request_key': 'reassign:$targetDeviceId:$now:${_uid().substring(0, 8)}',
        'record_version': 1,
        'modified_at_ms': now,
      });
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'device_reassignment',
        entityUid: recordUid,
        action: 'REASSIGN_DEVICE',
        details: {...details, 'synced_to_hosting': syncedLive},
      );
      return recordUid;
    });
  }

  Future<String> requestDeviceRevocation({
    required int targetDeviceId,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('Please provide a reason for revoking device access.');
    }
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
        write: true,
        requireOwnerDevice: true,
      );
      if (targetDeviceId == database.deviceId) {
        throw StateError(
          'Cannot revoke the primary Owner device from itself. Use central Admin recovery.',
        );
      }
      final branchId = await _activeBranchId(txn);
      final target = await txn.query(
        'org_devices',
        where: 'device_id=? AND branch_id=?',
        whereArgs: [targetDeviceId, branchId],
        limit: 1,
      );
      if (target.isEmpty) {
        throw StateError('Target device not found in this branch.');
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recordUid = 'devrevoke:${_uid()}';
      final details = <String, Object?>{
        'device_id': targetDeviceId,
        'device_label': target.single['device_label'],
        'reason': reason.trim(),
      };
      final syncedLive = api != null;
      if (syncedLive) {
        await api!.authenticatedJson(
          'POST',
          '/api/v1/devices/owner/$targetDeviceId/revoke',
          body: {'reason': reason.trim()},
          operation: 'Revoke staff device',
        );
      }
      await txn.insert('ops_work_items', {
        'branch_id': branchId,
        'record_uid': recordUid,
        'source_kind': 'DEVICE_REVOCATION',
        'source_uid': 'device:$targetDeviceId',
        'action_code': 'REVOKE_DEVICE',
        'state': syncedLive ? 'COMPLETED' : 'PENDING_HOSTING_SYNC',
        'requested_by': policy.actor.userUid ?? 'owner',
        'reason': jsonEncode(details),
        'request_key': 'revoke:$targetDeviceId:$now:${_uid().substring(0, 8)}',
        'record_version': 1,
        'modified_at_ms': now,
      });
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'device_revocation',
        entityUid: recordUid,
        action: 'REVOKE_DEVICE',
        details: {...details, 'synced_to_hosting': syncedLive},
      );
      return recordUid;
    });
  }

  Future<String> requestLicenseRotation({required String reason}) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('Provide a reason for license rotation.');
    }
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
        write: true,
        requireOwnerDevice: true,
      );
      final branchId = await _activeBranchId(txn);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recordUid = 'licrot:${_uid()}';
      final syncedLive = api != null;
      if (syncedLive) {
        _lastOwnerApiResult = await api!.authenticatedJson(
          'POST',
          '/api/v1/devices/owner/license-rotate',
          body: {'reason': reason.trim()},
          operation: 'Rotate branch license key',
        );
      }
      await txn.insert('ops_work_items', {
        'branch_id': branchId,
        'record_uid': recordUid,
        'source_kind': 'LICENSE_ROTATION',
        'source_uid': 'branch:${database.branchUid}',
        'action_code': 'ROTATE_LICENSE_KEY',
        'state': syncedLive ? 'COMPLETED' : 'PENDING_HOSTING_SYNC',
        'requested_by': policy.actor.userUid ?? 'owner',
        'reason': jsonEncode({'reason': reason.trim()}),
        'request_key': 'licrot:$branchId:$now:${_uid().substring(0, 8)}',
        'record_version': 1,
        'modified_at_ms': now,
      });
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'license_rotation',
        entityUid: recordUid,
        action: 'REQUEST_LICENSE_ROTATION',
        details: {'reason': reason.trim(), 'synced_to_hosting': syncedLive},
      );
      return recordUid;
    });
  }

  // --------------------------------------------------------------------------
  // 5. Business Settings
  // --------------------------------------------------------------------------

  Future<void> authorizePrinterSetup() async {
    if (!isActivated) throw StateError('Activate this device before printer setup');
    final policy = await loadPolicy();
    policy.requireFunction(AdminFunctionKeys.businessSettingsPrinterSetup);
  }

  Future<Map<PrinterLayout, PrinterProfile>> loadPrinterProfiles() async {
    await authorizePrinterSetup();
    final db = await database.open();
    final json = await _readSettingJson(db, scopeType: 'APP',
      scopeUid: 'device:${database.deviceId}', key: _printerLayoutsKey);
    final profiles = <PrinterLayout, PrinterProfile>{};
    for (final entry in (json ?? <String, dynamic>{}).entries) {
      if (entry.value is! Map) continue;
      try {
        final profile = PrinterProfile.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
        if (profile.layout.name == entry.key) profiles[profile.layout] = profile;
      } on Exception {
        // Ignore malformed preferences, not a permission failure.
      } on ArgumentError {
        // Invalid profiles must never be selected automatically.
      } on TypeError {
        // Ignore malformed JSON values.
      }
    }
    return profiles;
  }

  Future<void> savePrinterProfile(
    PrinterLayout layout, PrinterProfile? profile,
  ) async {
    if (!isActivated) throw StateError('Activate this device before printer setup');
    profile?.validate();
    if (profile != null && profile.layout != layout) {
      throw ArgumentError('Printer profile does not match layout');
    }
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(AdminFunctionKeys.businessSettingsPrinterSetup, write: true);
      final branchId = await _activeBranchId(txn);
      final scopeUid = 'device:${database.deviceId}';
      final existing = await _readSettingJson(txn,
        scopeType: 'APP', scopeUid: scopeUid, key: _printerLayoutsKey);
      final value = <String, Object?>{...?existing};
      if (profile == null) {
        value.remove(layout.name);
      } else {
        value[layout.name] = profile.toJson();
      }
      await _upsertSettingJson(txn, scopeType: 'APP', scopeUid: scopeUid,
        key: _printerLayoutsKey, value: value, suppressPush: true);
      await _insertAudit(txn, branchId: branchId, actorUserId: policy.actor.userId,
        entityType: 'business_settings',
        entityUid: AdminFunctionKeys.businessSettingsPrinterSetup,
        action: 'UPDATE',
        details: {'layout': layout.name, 'device_local': true,
          'transport': profile?.transport.name, 'removed': profile == null});
    });
  }

  Future<Map<String, Object?>> loadBusinessSettingsSnapshot() async {
    final policy = await loadPolicy();
    if (!isActivated) {
      return {
        'activated': false,
        'policy': policy,
        'tenant_name': 'Preview Business',
        'branch_name': 'Preview Branch',
        'branch_code': 'BR-01',
        'business_type': 'retail',
        'settings': const AdminBusinessSettings(),
      };
    }
    policy.requireFunction(AdminFunctionKeys.businessSettingsOpen);
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final branchRow = (await db.query(
      'org_branches',
      where: 'branch_id=?',
      whereArgs: [branchId],
      limit: 1,
    )).single;
    final tenantName = await database.readSystemBusinessName();
    final bUid = database.branchUid!;

    final tax = await _readSettingJson(
      db,
      scopeType: 'BRANCH',
      scopeUid: bUid,
      key: _taxDefaultsKey,
    );
    final fy = await _readSettingJson(
      db,
      scopeType: 'BRANCH',
      scopeUid: bUid,
      key: _financialPeriodKey,
    );
    final inv = await _readSettingJson(
      db,
      scopeType: 'BRANCH',
      scopeUid: bUid,
      key: _invoiceNumberingKey,
    );
    final rcpt = await _readSettingJson(
      db,
      scopeType: 'BRANCH',
      scopeUid: bUid,
      key: _receiptTemplateKey,
    );
    final loc = await _readSettingJson(
      db,
      scopeType: 'BRANCH',
      scopeUid: bUid,
      key: _localeDefaultsKey,
    );
    final billP = await _readSettingJson(
      db,
      scopeType: 'APP',
      scopeUid: 'device:${database.deviceId}',
      key: _billPrinterKey,
    );
    final barP = await _readSettingJson(
      db,
      scopeType: 'APP',
      scopeUid: 'device:${database.deviceId}',
      key: _barcodePrinterKey,
    );

    final settings = AdminBusinessSettings(
      gstMode: (tax?['gst_mode'] as String?) ?? 'GST_INCLUSIVE',
      defaultGstPercent: ((tax?['default_gst_percent'] as num?) ?? 18).toDouble(),
      currencyCode: (tax?['currency_code'] as String?) ?? 'INR',
      currencySymbol: (tax?['currency_symbol'] as String?) ?? '₹',
      priceDecimals: (tax?['price_decimals'] as int?) ?? 2,
      roundingMode: (tax?['rounding_mode'] as String?) ?? 'NEAREST_RUPEE',
      fyStartMonth: (fy?['fy_start_month'] as int?) ?? 4,
      activeFyLabel: (fy?['active_fy_label'] as String?) ?? 'FY 2026-27',
      lockClosedPeriods: (fy?['lock_closed_periods'] as bool?) ?? true,
      invoicePrefix: (inv?['prefix'] as String?) ?? 'INV',
      invoiceSeparator: (inv?['separator'] as String?) ?? '-',
      invoicePadWidth: (inv?['pad_width'] as int?) ?? 4,
      invoiceResetYearly: (inv?['reset_yearly'] as bool?) ?? true,
      receiptLayout: (rcpt?['layout'] as String?) ?? 'THERMAL_80MM',
      receiptShowLogo: (rcpt?['show_logo'] as bool?) ?? true,
      receiptShowGstin: (rcpt?['show_gstin'] as bool?) ?? true,
      receiptShowTaxBreakup: (rcpt?['show_tax_breakup'] as bool?) ?? true,
      receiptHeaderNote: (rcpt?['header_note'] as String?) ?? '',
      receiptFooterNote: (rcpt?['footer_note'] as String?) ??
          'Thank you for shopping with us!',
      billPrinterType: (billP?['type'] as String?) ?? 'NONE',
      billPrinterName: (billP?['name'] as String?) ?? '',
      billPaperWidth: (billP?['paper_width'] as String?) ?? '80mm',
      billPrintCopies: (billP?['copies'] as int?) ?? 1,
      billAutoPrint: (billP?['auto_print'] as bool?) ?? false,
      billOpenCashDrawer: (billP?['open_cash_drawer'] as bool?) ?? false,
      barcodePrinterType: (barP?['type'] as String?) ?? 'NONE',
      barcodePrinterName: (barP?['name'] as String?) ?? '',
      barcodeLabelSize: (barP?['label_size'] as String?) ?? '50x25mm',
      barcodeShowPrice: (barP?['show_price'] as bool?) ?? true,
      barcodeShowShopName: (barP?['show_shop_name'] as bool?) ?? true,
      timezoneName: (loc?['timezone_name'] as String?) ?? 'Asia/Kolkata',
      dateFormat: (loc?['date_format'] as String?) ?? 'DD/MM/YYYY',
      numberFormat: (loc?['number_format'] as String?) ?? 'INDIAN',
    );

    return {
      'activated': true,
      'policy': policy,
      'tenant_name': tenantName ?? branchRow['name'],
      'branch_name': branchRow['name'],
      'branch_code': branchRow['branch_code'],
      'business_type': branchRow['business_type'],
      'settings': settings,
    };
  }

  List<String> validateBusinessSettings(AdminBusinessSettings s) {
    final errors = <String>[];
    if (!const {'GST_INCLUSIVE', 'GST_EXCLUSIVE', 'NO_TAX'}
        .contains(s.gstMode)) {
      errors.add('Unsupported GST calculation mode.');
    }
    if (s.defaultGstPercent < 0 || s.defaultGstPercent > 28) {
      errors.add('Default GST percentage must be between 0% and 28%.');
    }
    if (s.currencySymbol.trim().isEmpty || s.currencySymbol.trim().length > 4) {
      errors.add('Currency symbol must be 1 to 4 characters.');
    }
    if (s.priceDecimals < 0 || s.priceDecimals > 2) {
      errors.add('Price decimal places must be 0, 1, or 2.');
    }
    if (s.fyStartMonth < 1 || s.fyStartMonth > 12) {
      errors.add('Financial year start month must be 1 to 12.');
    }
    if (s.activeFyLabel.trim().isEmpty || s.activeFyLabel.trim().length > 24) {
      errors.add('Financial year label is required (max 24 chars).');
    }
    if (!RegExp(r'^[A-Za-z0-9]{1,12}$').hasMatch(s.invoicePrefix.trim())) {
      errors.add('Invoice prefix must be 1 to 12 alphanumeric characters.');
    }
    if (!const {'-', '/', ''}.contains(s.invoiceSeparator)) {
      errors.add('Invoice separator must be "-", "/", or empty.');
    }
    if (s.invoicePadWidth < 4 || s.invoicePadWidth > 8) {
      errors.add('Invoice sequence width must be between 4 and 8 digits.');
    }
    if (s.receiptHeaderNote.length > 160) {
      errors.add('Receipt header note must be at most 160 characters.');
    }
    if (s.receiptFooterNote.length > 240) {
      errors.add('Receipt footer note must be at most 240 characters.');
    }
    if (s.billPrintCopies < 1 || s.billPrintCopies > 3) {
      errors.add('Bill print copies must be between 1 and 3.');
    }
    return errors;
  }

  Future<void> authorizeReceiptDesign() async {
    (await loadPolicy()).requireFunction(
      AdminFunctionKeys.businessSettingsReceiptTemplate,
      write: true,
      requireManagerOrOwner: true,
    );
  }

  Future<ReceiptBranding?> pickReceiptLogo(ReceiptBranding current) async {
    final uid = '${BillPrinterConfig.receiptLogoPrefix(database)}${_uid()}';
    final image = await ImageProcessEngine.instance.pickAndProcess(
      entityKind: 'branch',
      entityUid: uid,
      entityName: 'Receipt logo',
      authorize: authorizeReceiptDesign,
    );
    if (image == null) return null;
    final brand = ReceiptBranding(
      language: current.language, nameMode: current.nameMode,
      design: current.design,
      businessName: current.businessName,
      subtitle: current.subtitle,
      footer: current.footer,
      logoUid: uid,
      logoSha256: image.sha256,
      englishFont: current.englishFont,
      regionalFont: current.regionalFont,
      customFontUid: current.customFontUid,
      customFontSha256: current.customFontSha256,
      customFontName: current.customFontName,
      customFontBytes: current.customFontBytes,
    );
    return brand.withLogoBytes(
      await BillPrinterConfig.loadReceiptLogo(database, brand),
    );
  }

  Future<ReceiptBranding?> pickReceiptFont(ReceiptBranding current) async {
    await authorizeReceiptDesign();
    final scope = BillPrinterConfig.receiptFontPrefix(database);
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
      dialogTitle: 'Select a downloaded Unicode Tamil font',
    );
    if (file == null) return null;
    if (scope != BillPrinterConfig.receiptFontPrefix(database)) {
      throw StateError('Branch changed. Open printer settings again.');
    }
    if ((await file.length() ?? 0) > ReceiptFont.maxBytes) {
      throw const FormatException('Choose a font up to 5 MB.');
    }
    return importReceiptFont(current, await file.readAsBytes(), file.name);
  }

  Future<ReceiptBranding> importReceiptFont(
    ReceiptBranding current,
    Uint8List bytes,
    String filename,
  ) async {
    await authorizeReceiptDesign();
    ReceiptFont.validateBytes(bytes, requiredGlyph: ReceiptFont.forLanguage(current.language).scriptGlyph);
    var name = String.fromCharCodes(
      path
          .basenameWithoutExtension(filename)
          .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')
          .trim()
          .runes
          .take(60),
    );
    if (name.isEmpty) name = 'Regional Font';
    final uid = '${BillPrinterConfig.receiptFontPrefix(database)}${_uid()}';
    final media = await ImageProcessEngine.instance.processBytes(
      entityKind: 'receipt_font',
      entityUid: uid,
      entityName: name,
      bytes: bytes,
      extension: bytes[0] == 0x4f ? 'otf' : 'ttf',
    );
    return ReceiptBranding(
      language: current.language, nameMode: current.nameMode,
      design: current.design,
      businessName: current.businessName,
      subtitle: current.subtitle,
      footer: current.footer,
      logoUid: current.logoUid,
      logoSha256: current.logoSha256,
      logoBytes: current.logoBytes,
      englishFont: current.englishFont ?? ReceiptFont.roboto,
      regionalFont: current.regionalFont ?? ReceiptFont.notoSansTamil,
      customFontUid: uid,
      customFontSha256: media.sha256,
      customFontName: name,
      customFontBytes: bytes,
    );
  }

  Future<void> saveRegionalSettings(RegionalLanguage language, NameDisplayMode mode) =>
      _saveReceiptTemplatePatch({'regional_language': language.code, 'name_display_mode': mode.name});

  Future<void> saveReceiptBranding(ReceiptBranding brand) async {
    brand.validate();
    if (brand.customFontUid != null &&
        !brand.customFontUid!.startsWith(BillPrinterConfig.receiptFontPrefix(database))) {
      throw const FormatException('The receipt font belongs to another branch.');
    }
    if (brand.logoUid != null &&
        !brand.logoUid!.startsWith(
          BillPrinterConfig.receiptLogoPrefix(database),
        )) {
      throw const FormatException(
        'The receipt logo belongs to another branch.',
      );
    }
    await _saveReceiptTemplatePatch(brand.toTemplatePatch());
  }

  // The shared setting and durable outbox command commit together, including
  // offline saves. Printer endpoints never enter this branch payload.
  Future<void> _saveReceiptTemplatePatch(Map<String, Object?> patch) async {
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      const function = AdminFunctionKeys.businessSettingsReceiptTemplate;
      policy.requireFunction(
        function,
        write: true,
        requireManagerOrOwner: true,
      );
      final branchId = await _activeBranchId(txn);
      final branch = database.branchUid!;
      final previous = await _readSettingJson(txn, scopeType: 'BRANCH', scopeUid: branch, key: _receiptTemplateKey) ?? {};
      final value = <String, Object?>{...previous, ...patch};
      if (patch.containsKey('regional_language') && (previous['regional_language'] ?? 'ta') != value['regional_language'] && value['branding'] is Map) {
        final language = RegionalLanguage.parse(value['regional_language'] as String);
        value['branding'] = {...Map<String, Object?>.from(value['branding'] as Map),
          'regional_font': ReceiptFont.forLanguage(language).name,
          'font_uid': null, 'font_sha256': null, 'font_name': null};
      }
      if (value['branding'] != null) {
        ReceiptBranding.fromTemplate(value).validate();
      }
      Future<void> write(Transaction target) async {
        await _upsertSettingJson(
          target,
          scopeType: 'BRANCH',
          scopeUid: branch,
          key: _receiptTemplateKey,
          value: value,
          suppressPush: controller != null,
          pending: true,
        );
        await _insertAudit(
          target,
          branchId: branchId,
          actorUserId: policy.actor.userId,
          entityType: 'business_settings',
          entityUid: function,
          action: 'UPDATE',
          details: {'function_key': function, 'device_local': false},
        );
      }

      final engine = controller;
      if (engine == null) {
        await write(txn);
        return;
      }
      final installation = engine.replicaInstallationUid;
      if (installation == null || installation.isEmpty) {
        throw StateError(
          'Branch sync is not ready. Your design has not been saved.',
        );
      }
      final aggregate = 'setting:$branch:$_receiptTemplateKey';
      final leases = await txn.query(
        'sys_policy_leases',
        columns: ['policy_revision'],
        where: "branch_id=? AND installation_uid=? AND actor_uid=? AND purpose='business_write' AND deleted_at_ms IS NULL",
        whereArgs: [branchId, installation, '${database.userId}'],
        orderBy: 'issued_ms DESC',
        limit: 1,
      );
      final revision = await BusinessTransactionEngine.nextCommandRevision(
        txn,
        branch: branchId,
        installation: installation,
        domain: 'branch_settings',
        aggregate: aggregate,
      );
      await engine.commitInTransaction(
        txn,
        InventoryBusinessCommand(
          operation: 'setting-${_uid()}',
          domain: 'branch_settings',
          aggregate: aggregate,
          installation: installation,
          actor: database.userId?.toString() ?? 'owner',
          policyRevision: leases.isEmpty
              ? 'offline-settings'
              : '${leases.single['policy_revision']}',
          function: function,
          canonicalBody: jsonEncode({
            'action': 'upsert',
            'setting_code': _receiptTemplateKey,
            'value': value,
          }),
          baseRevision: revision,
          onCheckPermission: (target, _) async {
            (await loadPolicy(target)).requireFunction(
              function,
              write: true,
              requireManagerOrOwner: true,
            );
          },
          onWrite: (target, _) => write(target),
        ),
      );
    });
  }

  Future<void> saveBusinessSettings(
    AdminBusinessSettings next, {
    required String functionKey,
  }) async {
    final validationErrors = validateBusinessSettings(next);
    if (validationErrors.isNotEmpty) {
      throw FormatException(validationErrors.first);
    }
    if (functionKey == AdminFunctionKeys.businessSettingsReceiptTemplate) {
      await _saveReceiptTemplatePatch({
        'layout': next.receiptLayout, 'show_logo': next.receiptShowLogo,
        'show_gstin': next.receiptShowGstin, 'show_tax_breakup': next.receiptShowTaxBreakup,
        'header_note': next.receiptHeaderNote.trim(),
        'footer_note': next.receiptFooterNote.trim(),
      });
      return;
    }
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      final isDeviceLocal =
          functionKey == AdminFunctionKeys.businessSettingsPrinterSetup ||
              functionKey ==
                  AdminFunctionKeys.businessSettingsBarcodePrinterSetup;
      policy.requireFunction(
        functionKey,
        write: true,
        requireManagerOrOwner: !isDeviceLocal,
      );
      final branchId = await _activeBranchId(txn);
      final bUid = database.branchUid!;
      final dUid = 'device:${database.deviceId}';

      if (functionKey == AdminFunctionKeys.businessSettingsTaxDefaults) {
        await _upsertSettingJson(
          txn,
          scopeType: 'BRANCH',
          scopeUid: bUid,
          key: _taxDefaultsKey,
          value: {
            'gst_mode': next.gstMode,
            'default_gst_percent': next.defaultGstPercent,
            'currency_code': next.currencyCode.trim().toUpperCase(),
            'currency_symbol': next.currencySymbol.trim(),
            'price_decimals': next.priceDecimals,
            'rounding_mode': next.roundingMode,
          },
          suppressPush: false,
        );
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsFinancialPeriod) {
        await _upsertSettingJson(
          txn,
          scopeType: 'BRANCH',
          scopeUid: bUid,
          key: _financialPeriodKey,
          value: {
            'fy_start_month': next.fyStartMonth,
            'active_fy_label': next.activeFyLabel.trim(),
            'lock_closed_periods': next.lockClosedPeriods,
          },
          suppressPush: false,
        );
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsInvoiceNumbering) {
        await _upsertSettingJson(
          txn,
          scopeType: 'BRANCH',
          scopeUid: bUid,
          key: _invoiceNumberingKey,
          value: {
            'prefix': next.invoicePrefix.trim().toUpperCase(),
            'separator': next.invoiceSeparator,
            'pad_width': next.invoicePadWidth,
            'reset_yearly': next.invoiceResetYearly,
          },
          suppressPush: false,
        );
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsReceiptTemplate) {
        await _upsertSettingJson(
          txn,
          scopeType: 'BRANCH',
          scopeUid: bUid,
          key: _receiptTemplateKey,
          value: {
            'layout': next.receiptLayout,
            'show_logo': next.receiptShowLogo,
            'show_gstin': next.receiptShowGstin,
            'show_tax_breakup': next.receiptShowTaxBreakup,
            'header_note': next.receiptHeaderNote.trim(),
            'footer_note': next.receiptFooterNote.trim(),
          },
          suppressPush: false,
        );
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsPrinterSetup) {
        // Device-local only (never pushed across devices).
        await _upsertSettingJson(
          txn,
          scopeType: 'APP',
          scopeUid: dUid,
          key: _billPrinterKey,
          value: {
            'type': next.billPrinterType,
            'name': next.billPrinterName.trim(),
            'paper_width': next.billPaperWidth,
            'copies': next.billPrintCopies,
            'auto_print': next.billAutoPrint,
            'open_cash_drawer': next.billOpenCashDrawer,
          },
          suppressPush: true,
        );
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsBarcodePrinterSetup) {
        // Device-local only (never pushed across devices).
        await _upsertSettingJson(
          txn,
          scopeType: 'APP',
          scopeUid: dUid,
          key: _barcodePrinterKey,
          value: {
            'type': next.barcodePrinterType,
            'name': next.barcodePrinterName.trim(),
            'label_size': next.barcodeLabelSize,
            'show_price': next.barcodeShowPrice,
            'show_shop_name': next.barcodeShowShopName,
          },
          suppressPush: true,
        );
      } else if (functionKey == AdminFunctionKeys.businessSettingsValidation) {
        await _upsertSettingJson(
          txn,
          scopeType: 'BRANCH',
          scopeUid: bUid,
          key: _localeDefaultsKey,
          value: {
            'timezone_name': next.timezoneName,
            'date_format': next.dateFormat,
            'number_format': next.numberFormat,
          },
          suppressPush: false,
        );
      }

      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'business_settings',
        entityUid: functionKey,
        action: 'UPDATE',
        details: {'function_key': functionKey, 'device_local': isDeviceLocal},
      );
    });
    if (api != null) {
      String? syncKey;
      Map<String, Object?>? syncVal;
      if (functionKey == AdminFunctionKeys.businessSettingsTaxDefaults) {
        syncKey = _taxDefaultsKey;
        syncVal = {
          'gst_mode': next.gstMode,
          'default_gst_percent': next.defaultGstPercent,
          'currency_code': next.currencyCode.trim().toUpperCase(),
          'currency_symbol': next.currencySymbol.trim(),
          'price_decimals': next.priceDecimals,
          'rounding_mode': next.roundingMode,
        };
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsFinancialPeriod) {
        syncKey = _financialPeriodKey;
        syncVal = {
          'fy_start_month': next.fyStartMonth,
          'active_fy_label': next.activeFyLabel.trim(),
          'lock_closed_periods': next.lockClosedPeriods,
        };
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsInvoiceNumbering) {
        syncKey = _invoiceNumberingKey;
        syncVal = {
          'prefix': next.invoicePrefix.trim().toUpperCase(),
          'separator': next.invoiceSeparator,
          'pad_width': next.invoicePadWidth,
          'reset_yearly': next.invoiceResetYearly,
        };
      } else if (functionKey ==
          AdminFunctionKeys.businessSettingsReceiptTemplate) {
        syncKey = _receiptTemplateKey;
        syncVal = {
          'layout': next.receiptLayout,
          'show_logo': next.receiptShowLogo,
          'show_gstin': next.receiptShowGstin,
          'show_tax_breakup': next.receiptShowTaxBreakup,
          'header_note': next.receiptHeaderNote.trim(),
          'footer_note': next.receiptFooterNote.trim(),
        };
      } else if (functionKey == AdminFunctionKeys.businessSettingsValidation) {
        syncKey = _localeDefaultsKey;
        syncVal = {
          'timezone_name': next.timezoneName,
          'date_format': next.dateFormat,
          'number_format': next.numberFormat,
        };
      }
      if (syncKey != null && syncVal != null) {
        try {
          final resp = await _syncBranchSettingToHosting(syncKey, syncVal);
          if (resp == null) {
            await _enqueueOfflineBranchSetting(syncKey, syncVal, functionKey);
          } else {
            await controller?.refreshAll();
          }
        } catch (_) {
          // Offline-first: local SQLite already committed; queue v2 branch_settings
          // command so it converges automatically on reconnect.
          await _enqueueOfflineBranchSetting(syncKey, syncVal, functionKey);
        }
      }
    }
  }

  Future<void> restoreBusinessSettingsDefaults() async {
    const defaults = AdminBusinessSettings();
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.businessSettingsValidation,
        write: true,
        requireManagerOrOwner: true,
      );
      final branchId = await _activeBranchId(txn);
      final bUid = database.branchUid!;
      await _upsertSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: bUid,
        key: _taxDefaultsKey,
        value: {
          'gst_mode': defaults.gstMode,
          'default_gst_percent': defaults.defaultGstPercent,
          'currency_code': defaults.currencyCode,
          'currency_symbol': defaults.currencySymbol,
          'price_decimals': defaults.priceDecimals,
          'rounding_mode': defaults.roundingMode,
        },
        suppressPush: false,
      );
      await _upsertSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: bUid,
        key: _financialPeriodKey,
        value: {
          'fy_start_month': defaults.fyStartMonth,
          'active_fy_label': defaults.activeFyLabel,
          'lock_closed_periods': defaults.lockClosedPeriods,
        },
        suppressPush: false,
      );
      await _upsertSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: bUid,
        key: _invoiceNumberingKey,
        value: {
          'prefix': defaults.invoicePrefix,
          'separator': defaults.invoiceSeparator,
          'pad_width': defaults.invoicePadWidth,
          'reset_yearly': defaults.invoiceResetYearly,
        },
        suppressPush: false,
      );
      await _upsertSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: bUid,
        key: _receiptTemplateKey,
        value: {
          'layout': defaults.receiptLayout,
          'show_logo': defaults.receiptShowLogo,
          'show_gstin': defaults.receiptShowGstin,
          'show_tax_breakup': defaults.receiptShowTaxBreakup,
          'header_note': defaults.receiptHeaderNote,
          'footer_note': defaults.receiptFooterNote,
        },
        suppressPush: false,
      );
      await _upsertSettingJson(
        txn,
        scopeType: 'BRANCH',
        scopeUid: bUid,
        key: _localeDefaultsKey,
        value: {
          'timezone_name': defaults.timezoneName,
          'date_format': defaults.dateFormat,
          'number_format': defaults.numberFormat,
        },
        suppressPush: false,
      );
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'business_settings',
        entityUid: 'branch:$bUid',
        action: 'RESTORE_DEFAULTS',
        details: {'scope': 'BRANCH'},
      );
    });
    if (api != null) {
      await _syncBranchSettingToHosting(_taxDefaultsKey, {
        'gst_mode': defaults.gstMode,
        'default_gst_percent': defaults.defaultGstPercent,
        'currency_code': defaults.currencyCode,
        'currency_symbol': defaults.currencySymbol,
        'price_decimals': defaults.priceDecimals,
        'rounding_mode': defaults.roundingMode,
      });
      await _syncBranchSettingToHosting(_financialPeriodKey, {
        'fy_start_month': defaults.fyStartMonth,
        'active_fy_label': defaults.activeFyLabel,
        'lock_closed_periods': defaults.lockClosedPeriods,
      });
      await _syncBranchSettingToHosting(_invoiceNumberingKey, {
        'prefix': defaults.invoicePrefix,
        'separator': defaults.invoiceSeparator,
        'pad_width': defaults.invoicePadWidth,
        'reset_yearly': defaults.invoiceResetYearly,
      });
      await _syncBranchSettingToHosting(_receiptTemplateKey, {
        'layout': defaults.receiptLayout,
        'show_logo': defaults.receiptShowLogo,
        'show_gstin': defaults.receiptShowGstin,
        'show_tax_breakup': defaults.receiptShowTaxBreakup,
        'header_note': defaults.receiptHeaderNote,
        'footer_note': defaults.receiptFooterNote,
      });
      await _syncBranchSettingToHosting(_localeDefaultsKey, {
        'timezone_name': defaults.timezoneName,
        'date_format': defaults.dateFormat,
        'number_format': defaults.numberFormat,
      });
      await controller?.refreshAll();
    }
  }

  // --------------------------------------------------------------------------
  // 6. Backup & Sync
  // --------------------------------------------------------------------------

  Future<Directory> _resolveBackupDir({Directory? override}) async {
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    final dbPath = database.databasePath;
    final parent = dbPath == inMemoryDatabasePath
        ? await getTemporaryDirectory()
        : Directory(path.dirname(dbPath));
    final dir = Directory(path.join(parent.path, 'kallah_backups'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<List<AdminBackupRecord>> listLocalBackups({
    Directory? backupDirOverride,
  }) async {
    final dir = await _resolveBackupDir(override: backupDirOverride);
    if (!await dir.exists()) return const [];
    final records = <AdminBackupRecord>[];
    await for (final entity in dir.list()) {
      if (entity is! Directory) continue;
      final manifestFile = File(path.join(entity.path, 'manifest.json'));
      if (!await manifestFile.exists()) continue;
      try {
        final decoded = jsonDecode(await manifestFile.readAsString());
        if (decoded is! Map) continue;
        final fileName = decoded['file_name']?.toString() ?? '';
        final file = File(path.join(entity.path, fileName));
        if (fileName.isEmpty || !await file.exists()) continue;
        records.add(
          AdminBackupRecord(
            directoryPath: entity.path,
            filePath: file.path,
            fileName: fileName,
            tenantUid: decoded['tenant_uid']?.toString() ?? '',
            branchUid: decoded['branch_uid']?.toString() ?? '',
            deviceId: (decoded['device_id'] as int?) ?? 0,
            schemaVersion: (decoded['schema_version'] as int?) ?? 0,
            byteSize: (decoded['byte_size'] as int?) ?? await file.length(),
            sha256: decoded['sha256']?.toString() ?? '',
            createdAtMs: (decoded['created_at_ms'] as int?) ?? 0,
            integrity: decoded['integrity']?.toString() ?? 'unknown',
          ),
        );
      } catch (_) {}
    }
    records.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    return records;
  }

  Future<AdminIntegrityResult> runDatabaseIntegrityCheck() async {
    final db = await database.open();
    final integrity = await db.rawQuery('PRAGMA integrity_check(1)');
    final msg = integrity.isNotEmpty
        ? integrity.first.values.first?.toString() ?? 'unknown'
        : 'unknown';
    final fks = await db.rawQuery('PRAGMA foreign_key_check');
    final jm = await db.rawQuery('PRAGMA journal_mode');
    final journalMode = jm.isNotEmpty
        ? jm.first.values.first?.toString() ?? 'unknown'
        : 'unknown';
    final uv = await db.rawQuery('PRAGMA user_version');
    final schemaVersion = uv.isNotEmpty
        ? (uv.first.values.first as int? ?? DatabaseTables.version)
        : DatabaseTables.version;
    final tables = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
    );
    return AdminIntegrityResult(
      ok: msg == 'ok' && fks.isEmpty,
      integrityMessage: msg,
      foreignKeyViolations: fks.length,
      journalMode: journalMode,
      schemaVersion: schemaVersion,
      tableCount: (tables.single['n'] as int?) ?? 0,
      checkedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
  }

  /// Creates an encrypted SQLCipher backup snapshot directly from the encrypted
  /// database file (no plaintext intermediate, no key exported!).
  Future<AdminBackupRecord> createEncryptedBackup({
    Directory? backupDirOverride,
  }) async {
    final policy = await loadPolicy();
    policy.requireFunction(
      AdminFunctionKeys.backupSyncCreateEncryptedBackup,
      write: true,
      requireManagerOrOwner: true,
    );
    final dbPath = database.databasePath;
    if (dbPath == inMemoryDatabasePath) {
      throw StateError('In-memory database cannot be backed up to disk.');
    }
    final db = await database.open();
    await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    final check = await runDatabaseIntegrityCheck();
    if (!check.ok) {
      throw StateError(
        'Database integrity check failed (${check.integrityMessage}, '
        'FK issues: ${check.foreignKeyViolations}). Backup aborted.',
      );
    }

    final sourceFile = File(dbPath);
    if (!await sourceFile.exists()) {
      throw StateError('Encrypted database file is missing.');
    }
    final rootDir = await _resolveBackupDir(override: backupDirOverride);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final snapDir = Directory(path.join(rootDir.path, 'kallah_backup_$now'));
    await snapDir.create(recursive: true);

    try {
      final fileName = path.basename(dbPath);
      final destFile = await sourceFile.copy(path.join(snapDir.path, fileName));
      final bytes = await destFile.readAsBytes();
      final digest = KallahCrypto.sha256Hex(bytes);
      final record = AdminBackupRecord(
        directoryPath: snapDir.path,
        filePath: destFile.path,
        fileName: fileName,
        tenantUid: database.tenantUid!,
        branchUid: database.branchUid!,
        deviceId: database.deviceId!,
        schemaVersion: check.schemaVersion,
        byteSize: bytes.length,
        sha256: digest,
        createdAtMs: now,
        integrity: 'ok',
      );
      var mediaFilesCount = 0;
      try {
        final mediaRoot = await ImageProcessEngine.instance.mediaRootDirectory();
        mediaFilesCount = await MediaBackupBundle.packMediaOnly(
          mediaRoot: mediaRoot,
          destinationFile: File(path.join(snapDir.path, 'media_bundle.kmba')),
        );
      } catch (_) {
        // Optional media directory unavailable (e.g., headless test or no photos yet);
        // keep encrypted SQLCipher database backup intact.
      }
      await File(path.join(snapDir.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'tenant_uid': record.tenantUid,
          'branch_uid': record.branchUid,
          'device_id': record.deviceId,
          'schema_version': record.schemaVersion,
          'file_name': record.fileName,
          'byte_size': record.byteSize,
          'sha256': record.sha256,
          'created_at_ms': record.createdAtMs,
          'integrity': record.integrity,
          'encrypted': true,
          'media_files_count': mediaFilesCount,
        }),
        flush: true,
      );

      await database.transaction((txn) async {
        final branchId = await _activeBranchId(txn);
        await _insertAudit(
          txn,
          branchId: branchId,
          actorUserId: policy.actor.userId,
          entityType: 'backup',
          entityUid: 'kallah_backup_$now',
          action: 'CREATE_ENCRYPTED_BACKUP',
          details: {
            'file_name': record.fileName,
            'byte_size': record.byteSize,
            'sha256_prefix': digest.substring(0, 12),
            'schema_version': record.schemaVersion,
          },
        );
      });

      final retentionSetting = await _readSettingJson(
        db,
        scopeType: 'APP',
        scopeUid: 'device:${database.deviceId}',
        key: _backupRetentionKey,
      );
      final keepCount = (retentionSetting?['keep_count'] as int?) ?? 5;
      await _pruneExcessBackups(keepCount, backupDirOverride: backupDirOverride);

      return record;
    } catch (_) {
      if (await snapDir.exists()) {
        await snapDir.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<int> _pruneExcessBackups(
    int keepCount, {
    Directory? backupDirOverride,
  }) async {
    final all = await listLocalBackups(backupDirOverride: backupDirOverride);
    if (all.length <= keepCount) return 0;
    var removed = 0;
    for (final old in all.skip(keepCount)) {
      final dir = Directory(old.directoryPath);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        removed++;
      }
    }
    return removed;
  }

  Future<int> saveBackupRetentionAndPrune(
    int keepCount, {
    Directory? backupDirOverride,
  }) async {
    if (!const {3, 5, 10, 20}.contains(keepCount)) {
      throw ArgumentError('Retention count must be 3, 5, 10, or 20.');
    }
    await database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.backupSyncRestorePreview,
        write: true,
        requireManagerOrOwner: true,
      );
      final branchId = await _activeBranchId(txn);
      await _upsertSettingJson(
        txn,
        scopeType: 'APP',
        scopeUid: 'device:${database.deviceId}',
        key: _backupRetentionKey,
        value: {'keep_count': keepCount},
        suppressPush: true,
      );
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'backup_retention',
        entityUid: 'device:${database.deviceId}',
        action: 'UPDATE_RETENTION',
        details: {'keep_count': keepCount},
      );
    });
    return _pruneExcessBackups(keepCount, backupDirOverride: backupDirOverride);
  }

  Future<AdminRestorePreviewResult> previewBackupRestore(
    AdminBackupRecord candidate,
  ) async {
    final policy = await loadPolicy();
    policy.requireFunction(AdminFunctionKeys.backupSyncRestorePreview);
    final issues = <String>[];
    final warnings = <String>[];

    final file = File(candidate.filePath);
    var shaOk = false;
    if (!await file.exists()) {
      issues.add('Backup file does not exist on disk.');
    } else {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        issues.add('Backup file is empty.');
      } else {
        final actualSha = KallahCrypto.sha256Hex(bytes);
        shaOk = actualSha == candidate.sha256;
        if (!shaOk) {
          issues.add('SHA-256 integrity mismatch — backup file may be corrupted.');
        }
      }
    }

    final bindingMatched = candidate.tenantUid == database.tenantUid &&
        candidate.branchUid == database.branchUid &&
        candidate.deviceId == database.deviceId;
    if (!bindingMatched) {
      issues.add(
        'Scope mismatch: backup belongs to another tenant, branch, or device '
        'and cannot be restored here.',
      );
    }

    final schemaCompatible = candidate.schemaVersion > 0 &&
        candidate.schemaVersion <= DatabaseTables.version;
    if (!schemaCompatible) {
      issues.add(
        'Incompatible schema version v${candidate.schemaVersion} '
        '(supported up to v${DatabaseTables.version}).',
      );
    }

    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final pendingQueue = (await db.rawQuery(
      "SELECT COUNT(*) AS n FROM syn_queue "
      "WHERE branch_uid=? AND direction='PUSH' AND status='PENDING'",
      [database.branchUid],
    )).single['n'] as int;
    final pendingCommands = (await db.rawQuery(
      'SELECT COUNT(*) AS n FROM syn_replica_commands '
      "WHERE branch_id=? AND state='PENDING' AND deleted_at_ms IS NULL",
      [branchId],
    )).single['n'] as int;

    if (pendingQueue > 0 || pendingCommands > 0) {
      warnings.add(
        'You have $pendingQueue pending queue event(s) and $pendingCommands '
        'pending replica command(s). Sync or export pending work before restoring.',
      );
    }

    return AdminRestorePreviewResult(
      eligible: issues.isEmpty,
      issues: issues,
      warnings: warnings,
      sha256Verified: shaOk,
      bindingMatched: bindingMatched,
      schemaCompatible: schemaCompatible,
      pendingLocalEvents: pendingQueue,
      pendingLocalCommands: pendingCommands,
      backup: candidate,
    );
  }

  /// Safely restores a verified encrypted SQLCipher backup snapshot:
  /// 1. Verifies SHA-256, tenant/branch/device scope binding, and schema.
  /// 2. Creates an automatic pre-restore safety snapshot for rollback.
  /// 3. Pauses sync, closes SQLCipher DB, removes WAL/SHM/journal sidecars,
  ///    atomically swaps the encrypted DB file, reopens, and runs integrity + FK checks.
  /// 4. Automatically rolls back to the pre-restore file if reopen/integrity fails.
  Future<AdminIntegrityResult> restoreEncryptedBackup(
    AdminBackupRecord candidate, {
    bool allowWithPendingSync = false,
    Directory? backupDirOverride,
  }) async {
    final policy = await loadPolicy();
    policy.requireFunction(
      AdminFunctionKeys.backupSyncRestorePreview,
      write: true,
      requireManagerOrOwner: true,
    );
    final dbPath = database.databasePath;
    if (dbPath == inMemoryDatabasePath) {
      throw StateError('In-memory database cannot be restored from disk.');
    }
    final preview = await previewBackupRestore(candidate);
    if (!preview.eligible) {
      throw StateError(
        'Backup failed restore verification: ${preview.issues.join(' ')}',
      );
    }
    if (!allowWithPendingSync &&
        (preview.pendingLocalEvents > 0 || preview.pendingLocalCommands > 0)) {
      throw StateError(
        'Pending unsynced local work detected (${preview.pendingLocalEvents} queue, '
        '${preview.pendingLocalCommands} commands). Sync first or explicitly confirm.',
      );
    }

    // Create an automatic pre-restore safety backup first.
    final safetyBackup = await createEncryptedBackup(
      backupDirOverride: backupDirOverride,
    );

    final liveFile = File(dbPath);
    final rollbackFile = File('$dbPath.prerestore.bak');
    controller?.pause();
    try {
      final opened = await database.open();
      await opened.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      await database.close();

      if (await liveFile.exists()) {
        await liveFile.copy(rollbackFile.path);
      }
      for (final suffix in const ['-wal', '-shm', '-journal']) {
        final sidecar = File('$dbPath$suffix');
        if (await sidecar.exists()) await sidecar.delete();
      }

      await File(candidate.filePath).copy(dbPath);

      final check = await runDatabaseIntegrityCheck();
      if (!check.ok) {
        throw StateError(
          'Restored database failed integrity check (${check.integrityMessage}, '
          'FK violations: ${check.foreignKeyViolations}).',
        );
      }

      await database.transaction((txn) async {
        final branchId = await _activeBranchId(txn);
        await _insertAudit(
          txn,
          branchId: branchId,
          actorUserId: policy.actor.userId,
          entityType: 'backup',
          entityUid: path.basename(candidate.directoryPath),
          action: 'RESTORE_ENCRYPTED_BACKUP',
          details: {
            'restored_file': candidate.fileName,
            'sha256_prefix': candidate.sha256.substring(0, 12),
            'safety_backup_dir': path.basename(safetyBackup.directoryPath),
          },
        );
      });
      final mediaBundleFile = File(
        path.join(candidate.directoryPath, 'media_bundle.kmba'),
      );
      if (await mediaBundleFile.exists()) {
        final mediaRoot =
            await ImageProcessEngine.instance.mediaRootDirectory();
        await MediaBackupBundle.unpack(
          bundleBytes: await mediaBundleFile.readAsBytes(),
          mediaRoot: mediaRoot,
        );
        ImageProcessEngine.instance.reloadAllCaches();
      }
      if (await rollbackFile.exists()) await rollbackFile.delete();
      controller?.resume();
      return check;
    } catch (_) {
      await database.close();
      for (final suffix in const ['-wal', '-shm', '-journal']) {
        final sidecar = File('$dbPath$suffix');
        if (await sidecar.exists()) await sidecar.delete();
      }
      if (await rollbackFile.exists()) {
        await rollbackFile.copy(dbPath);
        await rollbackFile.delete();
      }
      await database.open();
      controller?.resume();
      rethrow;
    }
  }

  /// Packages an encrypted backup snapshot together with all local offline
  /// media (`kallah_media/`) into a single `.kallahbackup` export payload.
  Future<Uint8List> exportBackupBundle(AdminBackupRecord backup) async {
    final dbFile = File(backup.filePath);
    final manifestFile = File(path.join(backup.directoryPath, 'manifest.json'));
    final mediaBundleInSnap = File(
      path.join(backup.directoryPath, 'media_bundle.kmba'),
    );
    if (await mediaBundleInSnap.exists()) {
      // Unpack the snapshot's exact media state into a temp dir so the exported
      // bundle carries the exact photos captured with this backup.
      final tempDir = await Directory.systemTemp.createTemp('kallah_exp_');
      try {
        final tempMedia = Directory(path.join(tempDir.path, 'kallah_media'));
        await MediaBackupBundle.unpack(
          bundleBytes: await mediaBundleInSnap.readAsBytes(),
          mediaRoot: tempMedia,
        );
        return await MediaBackupBundle.pack(
          dbFile: dbFile,
          manifestFile: manifestFile,
          mediaRoot: tempMedia,
        );
      } finally {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    }
    final liveMediaRoot =
        await ImageProcessEngine.instance.mediaRootDirectory();
    return MediaBackupBundle.pack(
      dbFile: dbFile,
      manifestFile: manifestFile,
      mediaRoot: liveMediaRoot,
    );
  }

  /// Imports an exported `.kallahbackup` bundle (encrypted DB + local photos)
  /// into the local backups directory so it can be verified and restored.
  Future<({String directoryPath, int mediaFilesCount})> importBackupBundle(
    Uint8List bundleBytes, {
    Directory? backupDirOverride,
  }) async {
    if (!MediaBackupBundle.isBundleBytes(bundleBytes)) {
      throw const FormatException(
        'Selected file is not a valid KALLAH backup bundle (.kallahbackup).',
      );
    }
    final rootDir = await _resolveBackupDir(override: backupDirOverride);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final snapDir = Directory(
      path.join(rootDir.path, 'kallah_backup_import_$now'),
    );
    final tempMedia = Directory(path.join(snapDir.path, '_media_stage'));
    await snapDir.create(recursive: true);
    try {
      final manifestFile = File(path.join(snapDir.path, 'manifest.json'));
      final result = await MediaBackupBundle.unpack(
        bundleBytes: bundleBytes,
        mediaRoot: tempMedia,
        extractDbDir: snapDir,
        extractManifestTo: manifestFile,
      );
      if (result.dbFileName == null || !await manifestFile.exists()) {
        throw const FormatException(
          'Backup bundle is missing database or manifest.',
        );
      }
      var packedMedia = 0;
      if (result.mediaFilesRestored > 0 && await tempMedia.exists()) {
        packedMedia = await MediaBackupBundle.packMediaOnly(
          mediaRoot: tempMedia,
          destinationFile: File(path.join(snapDir.path, 'media_bundle.kmba')),
        );
      }
      if (await tempMedia.exists()) {
        await tempMedia.delete(recursive: true);
      }
      return (directoryPath: snapDir.path, mediaFilesCount: packedMedia);
    } catch (_) {
      if (await snapDir.exists()) await snapDir.delete(recursive: true);
      rethrow;
    }
  }

  Future<Map<String, Object?>> loadBackupSyncSnapshot({
    ControllingEngine? controller,
    Directory? backupDirOverride,
  }) async {
    final policy = await loadPolicy();
    if (!isActivated) {
      return {
        'activated': false,
        'policy': policy,
        'backups': const <AdminBackupRecord>[],
        'retention_count': 5,
        'queue_by_status': const <String, int>{},
        'queue_by_table': const <Map<String, Object?>>[],
        'commands_by_state': const <String, int>{},
        'conflicts': const <Map<String, Object?>>[],
        'checkpoints': const <Map<String, Object?>>[],
      };
    }
    policy.requireFunction(AdminFunctionKeys.backupSyncOpen);
    final canQueue = policy.canUse(AdminFunctionKeys.backupSyncBusinessSyncQueue);
    final canConflicts = policy.canUse(AdminFunctionKeys.backupSyncConflictReview);
    final canSystemSync = policy.canUse(
      AdminFunctionKeys.backupSyncSystemSyncStatus,
    );
    final db = await database.open();
    final branchId = await _activeBranchId(db);
    final queueStatusRows = canQueue
        ? await db.rawQuery(
            "SELECT status, COUNT(*) AS n, MIN(created_at) AS oldest_ms "
            "FROM syn_queue WHERE branch_uid=? AND direction='PUSH' GROUP BY status",
            [database.branchUid],
          )
        : const <Map<String, Object?>>[];
    final queueByStatus = <String, int>{};
    int? oldestPendingMs;
    for (final row in queueStatusRows) {
      final st = row['status']?.toString() ?? 'UNKNOWN';
      queueByStatus[st] = (row['n'] as int?) ?? 0;
      if (st == 'PENDING' && row['oldest_ms'] is int) {
        oldestPendingMs = row['oldest_ms'] as int;
      }
    }
    final queueByTable = canQueue
        ? await db.rawQuery(
            "SELECT table_name, COUNT(*) AS n FROM syn_queue "
            "WHERE branch_uid=? AND direction='PUSH' AND status='PENDING' "
            'GROUP BY table_name ORDER BY n DESC LIMIT 20',
            [database.branchUid],
          )
        : const <Map<String, Object?>>[];
    final cmdStateRows = canQueue
        ? await db.rawQuery(
            'SELECT state, COUNT(*) AS n FROM syn_replica_commands '
            'WHERE branch_id=? AND deleted_at_ms IS NULL GROUP BY state',
            [branchId],
          )
        : const <Map<String, Object?>>[];
    final commandsByState = <String, int>{
      for (final r in cmdStateRows)
        r['state']?.toString() ?? 'UNKNOWN': (r['n'] as int?) ?? 0,
    };
    final conflicts = canConflicts
        ? await db.query(
            'syn_replica_commands',
            columns: [
              'record_uid',
              'aggregate_kind',
              'aggregate_uid',
              'base_revision',
              'function_key',
              'state',
              'modified_at_ms',
            ],
            where:
                "branch_id=? AND state IN ('CONFLICT','REJECTED') AND deleted_at_ms IS NULL",
            whereArgs: [branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 50,
          )
        : const <Map<String, Object?>>[];
    final checkpoints = canQueue || canSystemSync
        ? await db.query(
            'syn_replica_checkpoints',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [branchId],
            orderBy: 'stream_key ASC',
          )
        : const <Map<String, Object?>>[];
    final backups = await listLocalBackups(backupDirOverride: backupDirOverride);
    final retSetting = await _readSettingJson(
      db,
      scopeType: 'APP',
      scopeUid: 'device:${database.deviceId}',
      key: _backupRetentionKey,
    );
    return {
      'activated': true,
      'policy': policy,
      'backups': backups,
      'retention_count': (retSetting?['keep_count'] as int?) ?? 5,
      'queue_by_status': queueByStatus,
      'oldest_pending_ms': oldestPendingMs,
      'queue_by_table': queueByTable,
      'commands_by_state': commandsByState,
      'conflicts': conflicts,
      'checkpoints': checkpoints,
      'readiness': canSystemSync
          ? (controller?.infrastructure.readiness ?? ApiReadiness.unknown)
          : ApiReadiness.unknown,
      'last_heartbeat': canSystemSync
          ? controller?.infrastructure.lastHeartbeat
          : null,
      'last_system_sync': canSystemSync ? controller?.lastSystemSyncAt : null,
      'last_general_recovery': canSystemSync
          ? controller?.infrastructure.lastGeneralRecovery
          : null,
      'last_page_sync': canSystemSync
          ? controller?.infrastructure.lastPageSync
          : null,
      'capability_status': canSystemSync
          ? controller?.infrastructure.capabilityStatus
          : null,
      'server_contract': canSystemSync
          ? controller?.infrastructure.serverContract
          : null,
      'server_domains': canSystemSync
          ? (controller?.infrastructure.serverDomains ?? const <String>{})
          : const <String>{},
      'business_writes': canSystemSync
          ? (controller?.infrastructure.businessWrites ?? false)
          : false,
      'device_commands': canSystemSync
          ? (controller?.infrastructure.deviceCommands ?? false)
          : false,
      'last_hold': canSystemSync ? controller?.infrastructure.lastHold : null,
      'can_queue': canQueue,
      'can_conflicts': canConflicts,
      'can_system_sync': canSystemSync,
      'can_retry_sync': policy.canUse(
        AdminFunctionKeys.backupSyncRetryBusinessSync,
        write: true,
        requireManagerOrOwner: true,
      ),
    };
  }

  /// Triggers a manual Business Sync retry after enforcing
  /// `admin.backup_sync.retry_business_sync`.
  Future<bool> retryBusinessSync({ControllingEngine? engine}) async {
    final policy = await loadPolicy();
    policy.requireFunction(
      AdminFunctionKeys.backupSyncRetryBusinessSync,
      write: true,
      requireManagerOrOwner: true,
    );
    final activeController = engine ?? controller;
    if (activeController == null) return false;
    activeController.request({SyncChannel.outbox, SyncChannel.recovery});
    return activeController.refreshAll();
  }

  // --------------------------------------------------------------------------
  // 7. System & Maintenance
  // --------------------------------------------------------------------------

  Future<AdminTempCachePreview> previewTempCacheCleanup({
    Directory? tempDirOverride,
  }) async {
    final policy = await loadPolicy();
    policy.requireFunction(AdminFunctionKeys.systemMaintenanceSafeCacheCleanup);
    final dir = tempDirOverride ?? await getTemporaryDirectory();
    if (!await dir.exists()) {
      return const AdminTempCachePreview(filePaths: [], totalBytes: 0);
    }
    final files = <String>[];
    var total = 0;
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final base = path.basename(entity.path).toLowerCase();
      // Only approve KALLAH-owned temp/APK/export scratch files.
      if (base.startsWith('kallah') ||
          base.endsWith('.apk') ||
          base.endsWith('.tmp')) {
        files.add(entity.path);
        total += await entity.length();
      }
    }
    return AdminTempCachePreview(filePaths: files, totalBytes: total);
  }

  Future<int> executeTempCacheCleanup({Directory? tempDirOverride}) async {
    final policy = await loadPolicy();
    policy.requireFunction(
      AdminFunctionKeys.systemMaintenanceSafeCacheCleanup,
      write: true,
      requireManagerOrOwner: true,
    );
    final preview =
        await previewTempCacheCleanup(tempDirOverride: tempDirOverride);
    var deletedBytes = 0;
    var deletedCount = 0;
    for (final filePath in preview.filePaths) {
      final file = File(filePath);
      if (await file.exists()) {
        final len = await file.length();
        await file.delete();
        deletedBytes += len;
        deletedCount++;
      }
    }
    await database.transaction((txn) async {
      final branchId = await _activeBranchId(txn);
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'system_maintenance',
        entityUid: 'temp_cache',
        action: 'CLEAN_TEMP_CACHE',
        details: {'deleted_files': deletedCount, 'freed_bytes': deletedBytes},
      );
    });
    return deletedBytes;
  }

  Future<String> requestCatalogChange({
    required String moduleKey,
    String? featureKey,
    required bool desiredEnabled,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('Provide a reason for requesting this catalog change.');
    }
    return database.transaction((txn) async {
      final policy = await loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.systemMaintenanceSafeCacheCleanup,
        write: true,
        requireOwnerDevice: true,
      );
      final branchId = await _activeBranchId(txn);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recordUid = 'catreq:${_uid()}';
      final details = <String, Object?>{
        'module_key': moduleKey,
        'feature_key': ?featureKey,
        'desired_enabled': desiredEnabled,
        'reason': reason.trim(),
      };
      final syncedLive = api != null;
      if (syncedLive) {
        await api!.authenticatedJson(
          'POST',
          '/api/v1/devices/owner/work-items',
          body: {
            'source_kind': 'CATALOG_CHANGE',
            'source_uid': featureKey ?? moduleKey,
            'action_code': 'REQUEST_CATALOG_CHANGE',
            'reason': reason.trim(),
          },
          operation: 'Submit catalog change request',
        );
      }
      await txn.insert('ops_work_items', {
        'branch_id': branchId,
        'record_uid': recordUid,
        'source_kind': 'CATALOG_CHANGE',
        'source_uid': featureKey ?? moduleKey,
        'action_code': 'REQUEST_CATALOG_CHANGE',
        'state': syncedLive ? 'PENDING_REVIEW' : 'PENDING_HOSTING_SYNC',
        'requested_by': policy.actor.userUid ?? 'owner',
        'reason': jsonEncode(details),
        'request_key': 'cat:$moduleKey:$now:${_uid().substring(0, 8)}',
        'record_version': 1,
        'modified_at_ms': now,
      });
      await _insertAudit(
        txn,
        branchId: branchId,
        actorUserId: policy.actor.userId,
        entityType: 'catalog_change_request',
        entityUid: recordUid,
        action: 'REQUEST_CATALOG_CHANGE',
        details: details,
      );
      return recordUid;
    });
  }

  Future<Map<String, Object?>> loadSystemMaintenanceSnapshot({
    ControllingEngine? controller,
    List<SystemNotice>? notices,
    String? appVersion,
    Directory? backupDirOverride,
    Directory? tempDirOverride,
  }) async {
    final policy = await loadPolicy();
    if (!isActivated) {
      return {
        'activated': false,
        'policy': policy,
        'modules': const <Map<String, Object?>>[],
        'features': const <AdminFeatureRecord>[],
        'app_version': appVersion ?? '1.0.0',
        'notices': notices ?? const <SystemNotice>[],
      };
    }
    policy.requireFunction(AdminFunctionKeys.systemMaintenanceOpen);
    final canAppHealth = policy.canUse(
      AdminFunctionKeys.systemMaintenanceAppHealth,
    );
    final canModules = policy.canUse(
      AdminFunctionKeys.systemMaintenanceModuleCatalogStatus,
    );
    final canFeatures = policy.canUse(
      AdminFunctionKeys.systemMaintenanceFeatureCatalogStatus,
    );
    final canUpdates = policy.canUse(
      AdminFunctionKeys.systemMaintenanceUpdateAvailability,
    );
    final canCleanup = policy.canUse(
      AdminFunctionKeys.systemMaintenanceSafeCacheCleanup,
    );
    final modules = canModules
        ? await database.readSystemModules()
        : const <Map<String, Object?>>[];
    final integrity = canAppHealth ? await runDatabaseIntegrityCheck() : null;
    var dbBytes = 0;
    final dbPath = database.databasePath;
    if (canAppHealth && dbPath != inMemoryDatabasePath) {
      for (final suffix in const ['', '-wal', '-shm', '-journal']) {
        final f = File('$dbPath$suffix');
        if (await f.exists()) dbBytes += await f.length();
      }
    }
    final backups = canAppHealth
        ? await listLocalBackups(backupDirOverride: backupDirOverride)
        : const <AdminBackupRecord>[];
    final backupBytes = backups.fold<int>(0, (sum, b) => sum + b.byteSize);
    final tempPreview = canCleanup
        ? await previewTempCacheCleanup(tempDirOverride: tempDirOverride)
        : null;
    final db = await database.open();
    final failedQueue = canAppHealth
        ? await db.query(
            'syn_queue',
            columns: ['id', 'table_name', 'record_uid', 'status', 'created_at'],
            where: "branch_uid=? AND status IN ('FAILED','ERROR')",
            whereArgs: [database.branchUid],
            orderBy: 'created_at DESC',
            limit: 20,
          )
        : const <Map<String, Object?>>[];
    return {
      'activated': true,
      'policy': policy,
      'modules': modules,
      'features': canFeatures
          ? policy.features.values.toList(growable: false)
          : const <AdminFeatureRecord>[],
      'integrity': integrity,
      'db_bytes': dbBytes,
      'backup_bytes': backupBytes,
      'backup_count': backups.length,
      'temp_cache_bytes': tempPreview?.totalBytes ?? 0,
      'temp_cache_count': tempPreview?.filePaths.length ?? 0,
      'failed_queue': failedQueue,
      'app_version': appVersion ?? controller?.installedVersion ?? '1.0.0',
      'build_number': controller?.installedBuildNumber ?? 0,
      'platform': Platform.operatingSystem,
      'notices': canUpdates
          ? (notices ?? controller?.cachedNotices ?? const <SystemNotice>[])
          : const <SystemNotice>[],
      'readiness': controller?.infrastructure.readiness ?? ApiReadiness.unknown,
      'last_system_sync': controller?.lastSystemSyncAt,
      'catalog_revision': controller?.systemCatalogRevision,
      'can_app_health': canAppHealth,
      'can_module_catalog': canModules,
      'can_feature_catalog': canFeatures,
      'can_update_availability': canUpdates,
      'can_safe_cleanup': canCleanup,
    };
  }
}
