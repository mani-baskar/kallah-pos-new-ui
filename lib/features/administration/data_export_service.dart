import '../../core/common/regional_name_service.dart';
import '../../core/common/sync/sync_policy.dart';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../../core/database/app_database.dart';
import 'data_import_service.dart';

/// Local, branch-scoped projections into the customer onboarding workbook.
/// This is a data snapshot, not a replacement for the encrypted database backup.
class DataExportService {
  DataExportService(this.database);

  final AppDatabase database;

  static List<String> get sheets =>
      List.unmodifiable(DataImportService.onboardingSheets);

  static final Map<String, List<String>> headers =
      Map<String, List<String>>.unmodifiable({
        '01_SHOP_BRANCH': const [
          'row_action*',
          'branch_name*',
          'shop_display_name*',
          'legal_name',
          'business_type*',
          'owner_name*',
          'phone_e164*',
          'email*',
          'gstin',
          'address_line*',
          'area',
          'city_district*',
          'state*',
          'pincode*',
          'opening_time',
          'closing_time',
          'service_modes',
          'payment_methods',
          'invoice_prefix',
          'financial_year_start',
          'default_gst_pct',
          'return_window_days',
          'receipt_header',
          'receipt_footer',
          'existing_branch_code',
          'notes',
        ],
        '02_STAFF_TEAM': const [
          'row_action*',
          'branch_name*',
          'full_name*',
          'phone_e164*',
          'email*',
          'role*',
          'employment_type',
          'joining_date',
          'shift_start',
          'shift_end',
          'monthly_salary_inr',
          'incentive_pct',
          'active_status',
          'notes',
        ],
        '03_CATEGORIES_UNITS': List<String>.unmodifiable(
          {...DataImportService.onboardingMasterColumns, ...DataImportService.regionalColumns}.map(
            (c) => {'row_action', 'record_type', 'display_name'}.contains(c)
                ? '$c*'
                : c,
          ),
        ),
        '04_PRODUCTS_PRICING': List<String>.unmodifiable(
          {...DataImportService.onboardingProductColumns, ...DataImportService.regionalColumns}.map(
            (c) =>
                {
                  'row_action',
                  'branch_name',
                  'product_name',
                  'product_type',
                  'category_name',
                  'unit_name',
                  'selling_price_inr',
                }.contains(c)
                ? '$c*'
                : c,
          ),
        ),
        '05_OPENING_STOCK': const [
          'row_action*',
          'branch_name*',
          'product_name*',
          'as_of_date*',
          'opening_qty*',
          'unit_cost_inr',
          'batch_no',
          'mfg_date',
          'expiry_date',
          'rack_location',
          'notes',
        ],
        '06_CUSTOMERS_GROUPS': const [
          'row_action*',
          'branch_name*',
          'customer_name*',
          'group_name',
          'contact_person',
          'phone_e164*',
          'email',
          'date_of_birth',
          'gstin',
          'address_line',
          'credit_limit_inr',
          'marketing_opt_in',
          'active_status',
          'existing_customer_code',
          'notes',
          'regional_name',
          'regional_language',
        ],
        '07_SUPPLIERS': const [
          'row_action*',
          'supplier_name*',
          'contact_person',
          'phone_e164*',
          'email',
          'gstin',
          'address_line',
          'city_state',
          'payment_terms_days',
          'credit_limit_inr',
          'active_status',
          'existing_supplier_code',
          'notes',
          'regional_name',
          'regional_language',
        ],
        '08_OPENING_DUES': const [
          'row_action*',
          'branch_name*',
          'balance_type*',
          'party_name*',
          'as_of_date*',
          'opening_amount_inr*',
          'reference_invoice',
          'due_date',
          'notes',
        ],
        '09_TABLES_RESOURCES': const [
          'row_action*',
          'branch_name*',
          'resource_kind*',
          'resource_name*',
          'floor_or_zone',
          'seating_capacity',
          'active_status',
          'existing_resource_code',
          'notes',
        ],
        '10_CASH_EXPENSES': const [
          'row_action*',
          'branch_name*',
          'entry_type*',
          'name_or_category*',
          'opening_float_or_amount_inr*',
          'cash_alert_limit_inr',
          'frequency',
          'due_day_of_month',
          'payment_mode',
          'active_status',
          'notes',
        ],
        '11_DISCOUNTS_OFFERS': const [
          'row_action*',
          'branch_name*',
          'offer_name*',
          'promo_code',
          'discount_type*',
          'discount_value*',
          'min_bill_inr',
          'max_discount_inr',
          'valid_from',
          'valid_until',
          'active_status',
          'notes',
        ],
        '12_ASSETS_EQUIPMENT': const [
          'row_action*',
          'branch_name*',
          'asset_name*',
          'asset_category*',
          'serial_number',
          'supplier_name',
          'custodian_staff_name',
          'purchased_on',
          'purchase_cost_inr',
          'warranty_until',
          'amc_provider',
          'amc_until',
          'maintenance_interval_days',
          'next_service_date',
          'asset_status',
          'existing_asset_code',
          'notes',
        ],
      });

  /// Null selects the complete workbook; a name selects one data sheet plus
  /// its instructions. Policy and all reads share one SQLite snapshot.
  Future<AdminExportResult> exportWorkbook({String? sheetName}) async {
    if (sheetName != null && !headers.containsKey(sheetName)) {
      throw ArgumentError.value(
        sheetName,
        'sheetName',
        'Unknown onboarding sheet',
      );
    }
    final snapshot = await database.transaction((txn) async {
      final policy = await AdministrationService(database).loadPolicy(txn);
      policy.requireFunction(
        AdminFunctionKeys.dataManagementExportBusinessData,
        write: false,
        requireManagerOrOwner: true,
      );
      final branches = await txn.query(
        'org_branches',
        columns: [
          'branch_id',
          'branch_code',
          'name',
          'business_type',
          'address_json',
        ],
        where: 'tenant_uid=? AND branch_uid=? AND is_active=1 AND deleted_at_ms IS NULL',
        whereArgs: [database.tenantUid, database.branchUid],
      );
      if (branches.length != 1) {
        throw StateError('Active local branch not found.');
      }
      final branch = branches.single;
      final branchId = branch['branch_id'] as int;
      final now = DateTime.now().toUtc();
      final reader = _ExportReader(txn, database.tenantUid!, branch, now);
      final pages = <String, List<Map<String, Object?>>>{};
      for (final name in sheetName == null ? sheets : [sheetName]) {
        pages[name] = await reader.read(name);
      }
      return (
        payload: _WorkbookSnapshot('${branch['name']}', now, pages),
        branchId: branchId,
        actorId: policy.actor.userId,
      );
    });
    // Only plain snapshot data crosses the isolate boundary, never SQLite/UI.
    final bytes = await Isolate.run(snapshot.payload.encode);
    final timestamp = snapshot.payload.at.toIso8601String().replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    final fileName =
        'KALLAH_${sheetName ?? 'Customer_Onboarding'}_$timestamp.xlsx';
    final rowCount = snapshot.payload.pages.values.fold<int>(
      0,
      (n, rows) => n + rows.length,
    );
    await database.recordAuditEvent(
      auditUid: 'export:${snapshot.branchId}:$timestamp',
      branchId: snapshot.branchId,
      actorUserId: snapshot.actorId,
      entityType: 'data_export',
      entityUid: fileName,
      action: 'EXPORT',
      details: {
        'format': 'xlsx',
        'sheets': snapshot.payload.pages.keys.toList(),
        'row_count': rowCount,
        'redacted': true,
        'state': 'PREPARED',
      },
    );
    return AdminExportResult(
      fileName: fileName,
      bytes: bytes,
      rowCount: rowCount,
      datasetTitle: sheetName ?? 'Complete onboarding workbook',
    );
  }
}

class _WorkbookSnapshot {
  const _WorkbookSnapshot(this.branch, this.at, this.pages);
  final String branch;
  final DateTime at;
  final Map<String, List<Map<String, Object?>>> pages;

  Uint8List encode() {
    final book = Excel.createExcel();
    final intro = book['00_START_HERE'];
    final instructions = <List<Object?>>[
      [
        'KALLAH POS | Local data export',
        'Onboarding workbook v3 sheet/column format',
      ],
      ['Branch', branch],
      ['Snapshot (UTC)', at.toIso8601String()],
      [
        'Scope',
        'Current branch and shared tenant masters; non-deleted records, including inactive records.',
      ],
      [
        'Blank cells',
        'No stored value or approved mapping. No demo/example data is generated.',
      ],
      [
        'Re-import',
        'Rows start with SKIP to prevent accidental changes. Only 03_CATEGORIES_UNITS and 04_PRODUCTS_PRICING support UPSERT; review required fields and active status before changing row_action.',
      ],
      [
        'Product identity',
        'Existing codes preserve local identities; SKU uses the stored item code. Original external SKU is not stored separately.',
      ],
      [
        'Stock and dues',
        '05 and 08 contain CURRENT balances at snapshot time, not historical opening entries. Review-only; do not re-post these balances.',
      ],
      [
        'Cash and expenses',
        '10 includes cash session openings, posted expenses and recurring expense schedules. These are separate record types, not amounts to total together.',
      ],
      [
        'Workbook coverage',
        'Only fields represented in these onboarding sheets. Sales invoices, payment history, attachments and security settings require their own reports/database backup.',
      ],
      [
        'Security',
        'Credentials, login names, tokens, device secrets and raw JSON are excluded.',
      ],
      ['Sheet', 'Exported data rows'],
      for (final page in pages.entries) [page.key, page.value.length],
      if (pages.containsKey('11_DISCOUNTS_OFFERS'))
        [
          '11_DISCOUNTS_OFFERS',
          'No persistent offer/promo master exists in the current SQLite schema. Header only; applied invoice discounts are not offers.',
        ],
    ];
    for (final row in instructions) {
      intro.appendRow(row.map(_cell).toList());
    }
    intro.setColumnWidth(0, 30);
    intro.setColumnWidth(1, 100);
    for (final entry in pages.entries) {
      final columns = DataExportService.headers[entry.key]!;
      // Fail clearly instead of silently truncating Excel's row limit.
      if (entry.value.length >= 1048576) {
        throw StateError('${entry.key} exceeds Excel row capacity.');
      }
      final sheet = book[entry.key];
      sheet.appendRow(columns.map(TextCellValue.new).toList());
      sheet.setDefaultColumnWidth(24);
      sheet.setRowHeight(0, 32);
      for (var c = 0; c < columns.length; c++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .cellStyle = CellStyle(
          bold: true,
          textWrapping: TextWrapping.WrapText,
          backgroundColorHex: ExcelColor.fromHexString('#243746'),
          fontColorHex: ExcelColor.white,
        );
      }
      for (final row in entry.value) {
        sheet.appendRow(
          columns.map((c) => _cell(row[c.replaceAll('*', '')])).toList(),
        );
      }
    }
    book.delete('Sheet1');
    book.setDefaultSheet('00_START_HERE');
    final encoded = book.encode();
    if (encoded == null || encoded.isEmpty) {
      throw StateError('Unable to create Excel workbook.');
    }
    return Uint8List.fromList(encoded);
  }

  static CellValue? _cell(Object? value) {
    if (value == null) return null;
    if (value is int) return IntCellValue(value);
    if (value is double) return DoubleCellValue(value);
    final text = '$value';
    if (text.length > 32767) {
      throw StateError('A value exceeds Excel cell capacity.');
    }
    // TextCellValue preserves zero-prefixed identifiers and prevents formulas.
    return TextCellValue(text);
  }
}

class _ExportReader {
  _ExportReader(this.db, this.tenant, this.branch, this.at);
  final Transaction db;
  final String tenant;
  final Map<String, Object?> branch;
  final DateTime at;
  int get branchId => branch['branch_id'] as int;
  String get branchName => '${branch['name']}';
  String get date => at.toIso8601String().substring(0, 10);
  int get now => at.millisecondsSinceEpoch;

  Map<String, Object?> row(Map<String, Object?> values) => {
    'row_action': 'SKIP',
    'branch_name': branchName,
    ...values,
  };
  static Object? scaled(Object? value, int divisor) =>
      value is num ? value / divisor : null;
  static String? day(Object? ms) => ms is int
      ? DateTime.fromMillisecondsSinceEpoch(
          ms,
          isUtc: true,
        ).toIso8601String().substring(0, 10)
      : null;
  static Map<String, Object?> json(Object? raw) {
    if (raw == null || '$raw'.isEmpty) return {};
    try {
      final value = jsonDecode('$raw');
      if (value is Map) return Map<String, Object?>.from(value);
    } catch (_) {
      /* Some address fields are plain text. */
    }
    return {};
  }

  static Object? address(Object? raw) {
    final decoded = json(raw);
    if (decoded.isNotEmpty) {
      return decoded['address_line'] ?? decoded['address'];
    }
    // Do not leak an unrecognized JSON document as an address.
    if (raw is String &&
        !raw.trimLeft().startsWith('{') &&
        !raw.trimLeft().startsWith('[')) {
      return raw;
    }
    return null;
  }

  Future<List<Map<String, Object?>>> read(String name) async {
    switch (name) {
      case '01_SHOP_BRANCH':
        return shop();
      case '02_STAFF_TEAM':
        return staff();
      case '03_CATEGORIES_UNITS':
        return masters();
      case '04_PRODUCTS_PRICING':
        return products();
      case '05_OPENING_STOCK':
        return stock();
      case '06_CUSTOMERS_GROUPS':
        return parties('CUSTOMER');
      case '07_SUPPLIERS':
        return parties('SUPPLIER');
      case '08_OPENING_DUES':
        return dues();
      case '09_TABLES_RESOURCES':
        return resources(false);
      case '10_CASH_EXPENSES':
        return cashExpenses();
      case '11_DISCOUNTS_OFFERS':
        return []; // No offer master in approved schema.
      case '12_ASSETS_EQUIPMENT':
        return resources(true);
      default:
        throw ArgumentError.value(name);
    }
  }

  Future<List<Map<String, Object?>>> shop() async {
    final configRows = await db.rawQuery(
      "SELECT step_kind,counterparty_ref,note FROM ops_document_steps WHERE branch_id=? AND step_kind IN ('BR_CONFIG','BR_CONTACT') AND deleted_at_ms IS NULL ORDER BY occurred_at_ms,record_uid",
      [branchId],
    );
    final configs = <String, Map<String, Object?>>{};
    var contact = <String, Object?>{};
    for (final r in configRows) {
      if (r['step_kind'] == 'BR_CONTACT') {
        contact = json(r['note']);
      } else {
        configs['${r['counterparty_ref']}'] = json(r['note']);
      }
    }
    final settings = await db.query(
      'app_settings',
      columns: ['setting_key', 'value_json'],
      where: "scope_type='BRANCH' AND scope_uid=? AND setting_key IN (?,?,?,?) AND deleted_at_ms IS NULL",
      whereArgs: [
        await _branchUid(),
        'admin.business.tax_defaults',
        'admin.business.financial_period',
        'admin.business.invoice_numbering',
        'admin.business.receipt_template',
      ],
    );
    final values = {
      for (final r in settings) '${r['setting_key']}': json(r['value_json']),
    };
    final owners = await db.rawQuery(
      "SELECT u.display_name FROM org_user_branches ub JOIN org_users u ON u.user_id=ub.user_id AND u.tenant_uid=? WHERE ub.branch_id=? AND ub.role_code='OWNER' AND ub.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL AND u.status='ACTIVE' AND (ub.valid_from_ms IS NULL OR ub.valid_from_ms<=?) AND (ub.valid_to_ms IS NULL OR ub.valid_to_ms>?) ORDER BY u.user_id",
      [tenant, branchId, now, now],
    );
    final addr = json(branch['address_json']);
    return [
      row({
        'shop_display_name':
            configs['receipt_branding']?['header'] ?? branchName,
        'business_type': branch['business_type'],
        'owner_name': owners.map((r) => r['display_name']).join('; '),
        'phone_e164': contact['phone'],
        'email': contact['email'],
        'address_line': contact['address'] ?? address(branch['address_json']),
        for (final key in ['area', 'state', 'pincode']) key: addr[key],
        'city_district': addr['city_district'] ?? addr['city'],
        'opening_time': configs['opening_hours']?['open'],
        'closing_time': configs['opening_hours']?['close'],
        'service_modes': configs['service_mode']?['mode'],
        'payment_methods':
            (configs['allowed_payment_methods']?['methods'] as List?)?.join(
              '; ',
            ),
        'invoice_prefix':
            configs['invoice_prefix']?['prefix'] ??
            values['admin.business.invoice_numbering']?['prefix'],
        'financial_year_start':
            values['admin.business.financial_period']?['fy_start_month'],
        'default_gst_pct':
            values['admin.business.tax_defaults']?['default_gst_percent'],
        'receipt_header':
            configs['receipt_branding']?['header'] ??
            values['admin.business.receipt_template']?['header_note'],
        'receipt_footer':
            configs['receipt_branding']?['footer'] ??
            values['admin.business.receipt_template']?['footer_note'],
        'existing_branch_code': branch['branch_code'],
        'notes': 'financial_year_start is the configured start month (1-12), when available.',
      }),
    ];
  }

  Future<String> _branchUid() async =>
      '${(await db.query('org_branches', columns: ['branch_uid'], where: 'branch_id=? AND tenant_uid=?', whereArgs: [branchId, tenant])).single['branch_uid']}';

  Future<List<Map<String, Object?>>> staff() async {
    final rows = await db.rawQuery(
      '''SELECT u.display_name,u.status,ub.role_code,
      p.phone,p.joined_ms,p.employment_type,p.employment_state
      FROM org_user_branches ub JOIN org_users u ON u.user_id=ub.user_id
      LEFT JOIN hrm_staff_profiles p ON p.branch_id=ub.branch_id AND p.user_uid=u.user_uid AND p.deleted_at_ms IS NULL
      WHERE ub.branch_id=? AND u.tenant_uid=? AND ub.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL
      AND (ub.valid_from_ms IS NULL OR ub.valid_from_ms<=?) AND (ub.valid_to_ms IS NULL OR ub.valid_to_ms>?)
      ORDER BY u.display_name,u.user_id''',
      [branchId, tenant, now, now],
    );
    return [
      for (final r in rows)
        row({
          'full_name': r['display_name'],
          'role': r['role_code'],
          'phone_e164': r['phone'],
          'joining_date': day(r['joined_ms']),
          'employment_type': r['employment_type'],
          'active_status': r['status'] == 'ACTIVE'
              ? (r['employment_state'] ?? 'ACTIVE')
              : 'INACTIVE',
        }),
    ];
  }

  Future<List<Map<String, Object?>>>? _regionalRows;
  Future<Map<String, Object?>> regional(RegionalEntity entity, String uid, String name) async {
    final settings = await db.query('app_settings', columns: ['value_json'],
      where: "scope_type='BRANCH' AND scope_uid=? AND setting_key='admin.business.receipt_template' AND deleted_at_ms IS NULL",
      whereArgs: [await _branchUid()], limit: 1);
    final language = settings.isEmpty ? 'ta' : json(settings.single['value_json'])['regional_language'] ?? 'ta';
    final rows = await (_regionalRows ??= db.query('mst_regional_names',
      where: 'tenant_uid=? AND branch_id=? AND deleted_at_ms IS NULL', whereArgs: [tenant, branchId]));
    final hash = KallahCrypto.sha256Hex(utf8.encode(name.trim()));
    final row = rows.where((r) => r['entity_type']==entity.code && r['entity_uid']==uid &&
      r['regional_language']==language && r['source_name_hash']==hash).firstOrNull;
    return row == null ? {} : {'regional_name':row['regional_name'],'regional_language':language};
  }

  Future<List<Map<String, Object?>>> masters() async {
    final categories = await db.rawQuery(
      '''SELECT c.category_uid,c.category_code,c.name,c.is_active,p.name AS parent_name
      FROM mst_categories c LEFT JOIN mst_categories p ON p.category_id=c.parent_category_id AND p.tenant_uid=c.tenant_uid AND p.deleted_at_ms IS NULL
      WHERE c.tenant_uid=? AND c.deleted_at_ms IS NULL ORDER BY c.sort_order,c.category_code''',
      [tenant],
    );
    final units = await db.query(
      'mst_units',
      columns: ['unit_code', 'unit_name', 'decimal_precision', 'is_active'],
      where: 'deleted_at_ms IS NULL',
      orderBy: 'unit_code',
    );
    return [
      for (final r in categories)
        row({
          ...await regional(RegionalEntity.category, r['category_uid'] as String, r['name'] as String),
          'record_type': 'CATEGORY',
          'display_name': r['name'],
          'parent_category_name': r['parent_name'],
          'existing_code': r['category_code'],
          'active_status': r['is_active'] == 1 ? 'ACTIVE' : 'INACTIVE',
        }),
      for (final r in units)
        row({
          'record_type': 'UNIT',
          'display_name': r['unit_name'],
          'unit_symbol': r['unit_code'],
          'quantity_decimals': r['decimal_precision'],
          'existing_code': r['unit_code'],
          'active_status': r['is_active'] == 1 ? 'ACTIVE' : 'INACTIVE',
        }),
    ];
  }

  Future<List<Map<String, Object?>>> products() async {
    final rows = await db.rawQuery(
      '''SELECT i.item_uid,i.item_code,i.item_name,i.item_type,i.barcode,i.description,i.is_active,
      u.unit_name,c.name AS category_name,bi.selling_price_paise,bi.cost_price_paise,bi.reorder_level_milli,bi.is_available
      FROM mst_branch_items bi JOIN mst_items i ON i.item_id=bi.item_id AND i.tenant_uid=?
      JOIN mst_units u ON u.unit_id=i.unit_id AND u.deleted_at_ms IS NULL
      LEFT JOIN mst_categories c ON c.category_id=i.category_id AND c.tenant_uid=i.tenant_uid AND c.deleted_at_ms IS NULL
      WHERE bi.branch_id=? AND bi.deleted_at_ms IS NULL AND i.deleted_at_ms IS NULL ORDER BY i.item_code''',
      [tenant, branchId],
    );
    return [
      for (final r in rows)
        row({
          ...await regional(RegionalEntity.product, r['item_uid'] as String, r['item_name'] as String),
          'product_name': r['item_name'],
          'product_type': r['item_type'],
          'category_name': r['category_name'],
          'unit_name': r['unit_name'],
          'sku': r['item_code'],
          'barcode': r['barcode'],
          'existing_product_code': r['item_code'],
          'description': r['description'],
          'selling_price_inr': scaled(r['selling_price_paise'], 100),
          'cost_price_inr': scaled(r['cost_price_paise'], 100),
          'reorder_qty': scaled(r['reorder_level_milli'], 1000),
          'active_status': r['is_active'] == 1 && r['is_available'] == 1
              ? 'ACTIVE'
              : 'INACTIVE',
        }),
    ];
  }

  Future<List<Map<String, Object?>>> stock() async {
    final rows = await db.rawQuery(
      '''SELECT i.item_name,i.item_code,bi.cost_price_paise,COALESCE(SUM(m.qty_delta_milli),0) AS quantity
      FROM mst_branch_items bi JOIN mst_items i ON i.item_id=bi.item_id AND i.tenant_uid=?
      LEFT JOIN inv_stock_movements m ON m.branch_id=bi.branch_id AND m.item_id=bi.item_id AND m.deleted_at_ms IS NULL AND m.movement_at_ms<=?
      WHERE bi.branch_id=? AND bi.deleted_at_ms IS NULL AND i.deleted_at_ms IS NULL AND i.item_type='PRODUCT'
      GROUP BY bi.branch_item_id ORDER BY i.item_code''',
      [tenant, now, branchId],
    );
    return [
      for (final r in rows)
        row({
          'product_name': r['item_name'],
          'as_of_date': date,
          'opening_qty': scaled(r['quantity'], 1000),
          'unit_cost_inr': scaled(r['cost_price_paise'], 100),
          'notes':
              'CURRENT stock snapshot; not historical opening. Product code: ${r['item_code']}',
        }),
    ];
  }

  Future<List<Map<String, Object?>>> parties(String side) async {
    final rows = await db.rawQuery(
      '''SELECT p.party_uid,p.party_name,p.phone,p.tax_number,p.address_json,p.is_active,
      t.terms_days,t.limit_paise,
      (SELECT GROUP_CONCAT(g.name,'; ') FROM crm_group_members m JOIN crm_groups g ON g.branch_id=m.branch_id AND g.record_uid=m.group_uid AND g.deleted_at_ms IS NULL AND g.state='ACTIVE'
        WHERE m.branch_id=? AND m.party_uid=p.party_uid AND m.deleted_at_ms IS NULL AND m.start_ms<=? AND (m.end_ms IS NULL OR m.end_ms>?)) AS group_names,
      c.email,c.address_text,
      (SELECT x.note FROM ops_document_steps x WHERE x.branch_id=? AND x.party_uid=p.party_uid AND x.step_kind='SUPPLIER_TERMS' AND x.state='ACTIVE' AND x.deleted_at_ms IS NULL AND x.occurred_at_ms<=? ORDER BY x.occurred_at_ms DESC,x.record_uid DESC LIMIT 1) AS supplier_terms
      FROM mst_parties p
      LEFT JOIN mst_party_terms t ON t.branch_id=? AND t.party_uid=p.party_uid AND t.side=? AND t.record_uid=(SELECT x.record_uid FROM mst_party_terms x WHERE x.branch_id=? AND x.party_uid=p.party_uid AND x.side=? AND x.deleted_at_ms IS NULL AND x.state='ACTIVE' AND x.valid_from_ms<=? ORDER BY x.valid_from_ms DESC,x.record_uid DESC LIMIT 1)
      LEFT JOIN mst_party_contacts c ON c.branch_id=? AND c.party_uid=p.party_uid AND c.record_uid=(SELECT x.record_uid FROM mst_party_contacts x WHERE x.branch_id=? AND x.party_uid=p.party_uid AND x.deleted_at_ms IS NULL AND x.valid_from_ms<=? AND (x.valid_to_ms IS NULL OR x.valid_to_ms>?) ORDER BY x.valid_from_ms DESC,x.record_uid DESC LIMIT 1)
      WHERE p.tenant_uid=? AND (p.branch_id=? OR p.branch_id IS NULL) AND p.party_type IN (?,'BOTH') AND p.deleted_at_ms IS NULL ORDER BY p.party_name,p.party_uid''',
      [
        branchId,
        now,
        now,
        branchId,
        now,
        branchId,
        side,
        branchId,
        side,
        now,
        branchId,
        branchId,
        now,
        now,
        tenant,
        branchId,
        side,
      ],
    );
    return [
      for (final r in rows)
        row({
          ...await regional(side=='CUSTOMER' ? RegionalEntity.customer : RegionalEntity.supplier, r['party_uid'] as String, r['party_name'] as String),
          side == 'CUSTOMER' ? 'customer_name' : 'supplier_name':
              r['party_name'],
          'phone_e164': r['phone'],
          'gstin': r['tax_number'],
          'address_line': r['address_text'] ?? address(r['address_json']),
          'email': r['email'],
          'contact_person': side == 'SUPPLIER'
              ? json(r['supplier_terms'])['contact_person']
              : null,
          'group_name': side == 'CUSTOMER' ? r['group_names'] : null,
          'payment_terms_days': r['terms_days'],
          'credit_limit_inr': scaled(
            r['limit_paise'] ??
                (side == 'SUPPLIER'
                    ? json(r['supplier_terms'])['credit_limit_paise']
                    : null),
            100,
          ),
          'active_status': r['is_active'] == 1 ? 'ACTIVE' : 'INACTIVE',
          'notes':
              'Local party UID: ${r['party_uid']}. No separate onboarding customer/supplier code is stored.${side == 'SUPPLIER' && json(r['supplier_terms'])['payment_terms'] != null ? ' Payment terms: ${json(r['supplier_terms'])['payment_terms']}' : ''}',
        }),
    ];
  }

  Future<List<Map<String, Object?>>> dues() async {
    final rows = await db.rawQuery(
      '''SELECT p.party_name,o.side,o.source_kind,o.source_uid,o.due_ms,
      o.principal_paise-COALESCE((SELECT SUM(CASE a.direction WHEN 'APPLY' THEN a.amount_paise ELSE -a.amount_paise END) FROM crd_allocations a WHERE a.branch_id=o.branch_id AND a.obligation_uid=o.record_uid AND a.deleted_at_ms IS NULL AND a.effective_ms<=?),0) AS outstanding
      FROM crd_obligations o JOIN mst_parties p ON p.party_uid=o.party_uid AND p.tenant_uid=? AND (p.branch_id=? OR p.branch_id IS NULL) AND p.deleted_at_ms IS NULL
      WHERE o.branch_id=? AND o.deleted_at_ms IS NULL AND o.state NOT IN ('VOID','CANCELLED') AND o.issue_ms<=? ORDER BY p.party_name,o.issue_ms,o.record_uid''',
      [now, tenant, branchId, branchId, now],
    );
    return [
      for (final r in rows)
        if ((r['outstanding'] as num) > 0)
          row({
            'balance_type': r['side'],
            'party_name': r['party_name'],
            'as_of_date': date,
            'opening_amount_inr': scaled(r['outstanding'], 100),
            'due_date': day(r['due_ms']),
            'notes':
                'CURRENT outstanding snapshot, not opening. Source: ${r['source_kind']} / ${r['source_uid']}',
          }),
    ];
  }

  Future<List<Map<String, Object?>>> resources(bool assets) async {
    final rows = await db.query(
      'biz_resources',
      columns: [
        'resource_uid',
        'resource_code',
        'resource_type',
        'resource_name',
        'status',
        'details_json',
      ],
      where:
          "branch_id=? AND resource_type ${assets ? "IN ('ASSET','EQUIPMENT')" : "='TABLE'"} AND deleted_at_ms IS NULL",
      whereArgs: [branchId],
      orderBy: 'resource_code',
    );
    if (rows.isEmpty) return [];
    // Batch related asset reads rather than issuing queries per resource.
    final suppliers = assets
        ? await db.query(
            'mst_parties',
            columns: ['party_uid', 'party_name'],
            where: "tenant_uid=? AND (branch_id=? OR branch_id IS NULL) AND party_type IN ('SUPPLIER','BOTH') AND deleted_at_ms IS NULL",
            whereArgs: [tenant, branchId],
          )
        : <Map<String, Object?>>[];
    final supplierNames = {
      for (final p in suppliers) p['party_uid']: p['party_name'],
    };
    final coverage = assets
        ? await db.rawQuery(
            '''SELECT a.resource_uid,a.agreement_kind,a.end_ms,p.party_name FROM ops_asset_agreements a
      LEFT JOIN mst_parties p ON p.party_uid=a.party_uid AND p.tenant_uid=? AND (p.branch_id=? OR p.branch_id IS NULL) AND p.deleted_at_ms IS NULL
      WHERE a.branch_id=? AND a.deleted_at_ms IS NULL AND a.state IN ('ACTIVE','RENEWED') AND a.start_ms<=? ORDER BY a.end_ms DESC,a.record_uid''',
            [tenant, branchId, branchId, now],
          )
        : <Map<String, Object?>>[];
    final warranties = <Object?, Map<String, Object?>>{};
    final amcs = <Object?, Map<String, Object?>>{};
    for (final a in coverage) {
      if (a['agreement_kind'] == 'WARRANTY') {
        warranties.putIfAbsent(a['resource_uid'], () => a);
      }
      if (a['agreement_kind'] == 'AMC') {
        amcs.putIfAbsent(a['resource_uid'], () => a);
      }
    }
    final events = assets
        ? await db.rawQuery(
            '''SELECT e.resource_uid,e.event_kind,u.display_name FROM ops_asset_events e
      LEFT JOIN org_users u ON u.user_uid=e.custodian_uid AND u.tenant_uid=? AND u.deleted_at_ms IS NULL
      WHERE e.branch_id=? AND e.deleted_at_ms IS NULL AND e.event_kind IN ('ASSIGN','RETURN','OFFBOARD_CLEAR') AND e.event_ms<=? ORDER BY e.event_ms DESC,e.record_uid DESC''',
            [tenant, branchId, now],
          )
        : <Map<String, Object?>>[];
    final assignments = <Object?, Map<String, Object?>>{};
    for (final e in events) {
      assignments.putIfAbsent(e['resource_uid'], () => e);
    }
    final jobs = assets
        ? await db.query(
            'ops_asset_jobs',
            columns: ['resource_uid', 'planned_ms'],
            where: "branch_id=? AND deleted_at_ms IS NULL AND completed_ms IS NULL AND state NOT IN ('CANCELLED','VOID') AND planned_ms IS NOT NULL",
            whereArgs: [branchId],
            orderBy: 'planned_ms,record_uid',
          )
        : <Map<String, Object?>>[];
    final nextService = <Object?, Object?>{};
    for (final j in jobs) {
      nextService.putIfAbsent(j['resource_uid'], () => j['planned_ms']);
    }
    final results = <Map<String, Object?>>[];
    for (final r in rows) {
      final meta = json(r['details_json']);
      if (!assets) {
        results.add(
          row({
            'resource_kind': r['resource_type'],
            'resource_name': r['resource_name'],
            'floor_or_zone': meta['area'],
            'seating_capacity': meta['capacity'],
            'active_status': r['status'],
            'existing_resource_code': r['resource_code'],
          }),
        );
        continue;
      }
      final warranty = warranties[r['resource_uid']];
      final amc = amcs[r['resource_uid']];
      final assignment = assignments[r['resource_uid']];
      results.add(
        row({
          'asset_name': r['resource_name'],
          'asset_category': r['resource_type'],
          'supplier_name': supplierNames[meta['supplier_uid']],
          'custodian_staff_name':
              assignment != null && assignment['event_kind'] == 'ASSIGN'
              ? assignment['display_name']
              : null,
          'purchase_cost_inr': scaled(meta['purchase_cost_paise'], 100),
          'warranty_until': day(warranty?['end_ms']),
          'amc_provider': amc?['party_name'],
          'amc_until': day(amc?['end_ms']),
          'next_service_date': day(nextService[r['resource_uid']]),
          'asset_status': r['status'],
          'existing_asset_code': r['resource_code'],
          'notes': meta['notes'],
        }),
      );
    }
    return results;
  }

  Future<List<Map<String, Object?>>> cashExpenses() async {
    final sessions = await db.query(
      'fin_cash_sessions',
      columns: ['cash_session_uid', 'opening_paise', 'opened_at_ms', 'status'],
      where: 'branch_id=? AND deleted_at_ms IS NULL AND opened_at_ms<=?',
      whereArgs: [branchId, now],
      orderBy: 'opened_at_ms,cash_session_uid',
    );
    final expenses = await db.query(
      'fin_expenses',
      columns: [
        'expense_no',
        'category_name',
        'amount_paise',
        'occurred_at_ms',
        'description',
      ],
      where: "branch_id=? AND status='POSTED' AND deleted_at_ms IS NULL AND occurred_at_ms<=?",
      whereArgs: [branchId, now],
      orderBy: 'occurred_at_ms,expense_no',
    );
    final schedules = await db.rawQuery(
      '''SELECT s.source_uid,s.cadence,s.next_due_ms,s.state,m.charge_paise,m.state AS payment_mode FROM ops_schedules s
      LEFT JOIN ops_document_steps m ON m.branch_id=s.branch_id AND m.source_uid=s.record_uid AND m.step_kind='EXPENSE_SCHEDULE_META' AND m.deleted_at_ms IS NULL
      WHERE s.branch_id=? AND s.source_kind='EXPENSE' AND s.deleted_at_ms IS NULL ORDER BY s.record_uid''',
      [branchId],
    );
    return [
      for (final r in sessions)
        row({
          'entry_type': 'CASH_SESSION_OPENING',
          'name_or_category': r['cash_session_uid'],
          'opening_float_or_amount_inr': scaled(r['opening_paise'], 100),
          'active_status': r['status'],
          'notes':
              'Session opening on ${day(r['opened_at_ms'])}; not current cash balance.',
        }),
      for (final r in expenses)
        row({
          'entry_type': 'POSTED_EXPENSE',
          'name_or_category': r['category_name'],
          'opening_float_or_amount_inr': scaled(r['amount_paise'], 100),
          'active_status': 'POSTED',
          'notes':
              '${r['expense_no']} / ${day(r['occurred_at_ms'])}: ${r['description'] ?? ''}',
        }),
      for (final r in schedules)
        row({
          'entry_type': 'RECURRING_EXPENSE',
          'name_or_category': r['source_uid'],
          'opening_float_or_amount_inr': scaled(r['charge_paise'], 100),
          'frequency': r['cadence'],
          'payment_mode': r['payment_mode'],
          'active_status': r['state'],
          'notes':
              'Next due ${day(r['next_due_ms'])}. Scheduled amount, not posted expense.',
        }),
    ];
  }
}
