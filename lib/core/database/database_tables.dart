import 'package:sqflite_common/sqlite_api.dart';

import '../common/sync/sync_policy.dart';

// KALLAH POS — Approved hybrid SQLite schema, Version 9.
//
// The 25 legacy business tables keep the v1 capture contract. Version 6
// adds isolated workflow, authorization and replication foundations.
// DB path, connection, migration lifecycle -> app_database.dart.
// Image files DB-க்குள் இல்லை; med_assets.relative_path மட்டுமே DB-ல்.
//
// அனைத்து tables-லுமுள்ள common columns:
//   last_updated : UTC epoch MILLISECONDS; INSERT-ல் current time.
//   sync_status  : default NOT_SYNCED; business change -> NOT_SYNCED.
//   row_version  : default 1; ஒவ்வொரு business update-க்கும் +1.
//   deleted_at_ms: soft delete; DELETE statement வேண்டாம்.
// Sync success ACK மட்டும் sync_status=SYNCED; version-match safeguard
// app_database.dart-இல். Changing a field while sync is inflight will
// mark NOT_SYNCED again. Server clock vs device clock drift காரணமாக
// last_updated மட்டும் நம்பாமல் status + row_version compare செய்ய வேண்டும்.
//
// "குறைந்த tables" என்பது goal அல்ல; correctly indexed data relationship,
// sales/purchase தனித்தனி high-volume storage, future modules reuse தான் goal.
//
// IMPORTANT: இந்த table definitions மட்டும் app startup-ல் invoke ஆகாது.
// Android/Windows SQLite DatabaseFactory + app-data directory path approved
// wiring பிறகுதான் runtime DB create ஆகும். API sync இங்கே இல்லை.

class DatabaseTables {
  DatabaseTables._();

  static const int version = 11;
  static const String suggestedFileName = 'kallah.db';

  // Version 7: approved three-letter table prefixes. The map is also used
  // to migrate pending v1 outbox table_name values without losing queued work.
  static const Map<String, String> version7TableRenames = <String, String>{
    'asset_agreements': 'ops_asset_agreements',
    'asset_events': 'ops_asset_events',
    'asset_jobs': 'ops_asset_jobs',
    'cash_entries': 'fin_cash_entries',
    'credit_allocations': 'crd_allocations',
    'credit_obligations': 'crd_obligations',
    'media_assets': 'med_assets',
    'media_links': 'med_links',
    'party_contacts': 'mst_party_contacts',
    'party_terms': 'mst_party_terms',
    'policy_leases': 'sys_policy_leases',
    'replica_checkpoints': 'syn_replica_checkpoints',
    'replica_commands': 'syn_replica_commands',
    'replica_identity': 'syn_replica_identity',
    'report_definitions': 'rpt_definitions',
    'staff_leave_entries': 'hrm_staff_leave_entries',
    'staff_pay_lines': 'hrm_staff_pay_lines',
    'staff_profiles': 'hrm_staff_profiles',
    'staff_punches': 'hrm_staff_punches',
    'staff_shifts': 'hrm_staff_shifts',
    'stock_cost_entries': 'inv_stock_cost_entries',
    'stock_reservations': 'inv_stock_reservations',
    'supplier_catalog_lines': 'sup_catalog_lines',
    'sync_queue': 'syn_queue',
    'unit_conversions': 'mst_unit_conversions',
  };

  static const _tables = <_TableSpec>[
    // ஒரு tenant-ன் branches. tenant_uid server identity; branch_id local FK, branch_uid sync identity.
    // PK branch_id; branch_uid என்பது device-களுக்கிடையே ஒரே அடையாளம்.
    // org_user_branches, mst_branch_items, sales/purchase/returns/payments அனைத்தும் branch FK மூலம் தொடர்பு.
    // tenant_uid remote tenant scope; separate tenants table இந்த 25-table scope-ல் இல்லை.
    _TableSpec(
      name: "org_branches", primaryKey: "branch_id",
      columns: [
        "branch_id INTEGER PRIMARY KEY",
        "branch_uid TEXT NOT NULL UNIQUE",
        "tenant_uid TEXT NOT NULL",
        "branch_code TEXT NOT NULL",
        "name TEXT NOT NULL",
        "business_type TEXT NOT NULL",
        "address_json TEXT",
        "is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))",
      ],
      constraints: [
        "UNIQUE (tenant_uid,branch_code)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_branches_tenant ON org_branches(tenant_uid,is_active)",
      ],
    ),
    // Employee/Owner/Manager login identity. Password/token secrets இங்கு plain text வைக்கக்கூடாது.
    // PK user_id; org_user_branches மற்றும் cash sessions actor FK மூலம் connect ஆகின்றன.
    // Plain password/token வைக்கக் கூடாது; role/permission server policy பின்னர் இணைக்க வேண்டும்.
    _TableSpec(
      name: "org_users", primaryKey: "user_id",
      columns: [
        "user_id INTEGER PRIMARY KEY",
        "user_uid TEXT NOT NULL UNIQUE",
        "tenant_uid TEXT NOT NULL",
        "display_name TEXT NOT NULL",
        "login_name TEXT",
        "credential_reference TEXT",
        "status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','DISABLED'))",
      ],
      constraints: [
        "UNIQUE (tenant_uid,login_name)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_users_tenant ON org_users(tenant_uid,status)",
      ],
    ),
    // User ↔ Branch mapping, role. 4 current roles; branch scope permission later providerல் verify.
    // user_id -> org_users; branch_id -> org_branches, இரண்டுக்கும் FK.
    // ஒவ்வொரு branch/user pairing-க்கும் ஒரு active role; role மாற்றங்களை audit-ல் பதிவு செய்.
    _TableSpec(
      name: "org_user_branches", primaryKey: "user_branch_id",
      columns: [
        "user_branch_id INTEGER PRIMARY KEY",
        "user_branch_uid TEXT NOT NULL UNIQUE",
        "user_id INTEGER NOT NULL REFERENCES org_users(user_id)",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "role_code TEXT NOT NULL CHECK (role_code IN ('OWNER','MANAGER','SENIOR_EMPLOYEE','EMPLOYEE'))",
        "valid_from_ms INTEGER",
        "valid_to_ms INTEGER",
      ],
      constraints: [
        "UNIQUE (user_id,branch_id)",
        "CHECK (valid_to_ms IS NULL OR valid_from_ms IS NULL OR valid_to_ms >= valid_from_ms)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_user_branches_branch ON org_user_branches(branch_id,role_code)",
      ],
    ),
    // Dashboard/Sales/Purchase போன்ற module registry. 15→20 ஆனால் புதிய row, புதிய table அவசியமில்லை.
    // module_key (dashboard/sales...) UI JSON id-ஐ match செய்யும் stable key.
    // app_features.module_id FK; புதிய module 20/30 வந்தாலும் registry-ல் row மட்டும்.
    _TableSpec(
      name: "app_modules", primaryKey: "module_id",
      columns: [
        "module_id INTEGER PRIMARY KEY",
        "module_uid TEXT NOT NULL UNIQUE",
        "module_key TEXT NOT NULL UNIQUE",
        "title TEXT NOT NULL",
        "group_key TEXT NOT NULL",
        "icon_key TEXT NOT NULL",
        "display_order INTEGER NOT NULL DEFAULT 0",
        "enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0,1))",
      ],
      constraints: [

      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_modules_menu ON app_modules(enabled,group_key,display_order)",
      ],
    ),
    // ஒரு module-ன் feature toggles. branch_id NULL=global default; otherwise branch override.
    // module_id -> app_modules, optional branch_id -> org_branches FK.
    // Global + branch override-களுக்கு separate partial unique indexes; feature enable = permission அல்ல.
    _TableSpec(
      name: "app_features", primaryKey: "feature_id",
      columns: [
        "feature_id INTEGER PRIMARY KEY",
        "feature_uid TEXT NOT NULL UNIQUE",
        "module_id INTEGER NOT NULL REFERENCES app_modules(module_id)",
        "branch_id INTEGER REFERENCES org_branches(branch_id)",
        "feature_key TEXT NOT NULL",
        "enabled INTEGER NOT NULL DEFAULT 0 CHECK (enabled IN (0,1))",
        "config_json TEXT",
      ],
      constraints: [

      ],
      indexes: [
        "CREATE UNIQUE INDEX IF NOT EXISTS uq_features_global ON app_features(module_id,feature_key) WHERE branch_id IS NULL",
        "CREATE UNIQUE INDEX IF NOT EXISTS uq_features_branch ON app_features(module_id,branch_id,feature_key) WHERE branch_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_features_branch ON app_features(branch_id,module_id)",
      ],
    ),
    // Scope அடிப்படையிலான config. Theme/icon preference தற்போது SharedPreferences-ல் இருப்பதால் silent migration இல்லை.
    // scope_type + scope_uid + setting_key UNIQUE; settings JSON value-க்கு.
    // Scope polymorphic என்பதால் scope_uid direct FK இல்லை; AppDataProvider validate செய்ய வேண்டும்.
    _TableSpec(
      name: "app_settings", primaryKey: "setting_id",
      columns: [
        "setting_id INTEGER PRIMARY KEY",
        "setting_uid TEXT NOT NULL UNIQUE",
        "scope_type TEXT NOT NULL CHECK (scope_type IN ('APP','TENANT','BRANCH','USER'))",
        "scope_uid TEXT NOT NULL DEFAULT ''",
        "setting_key TEXT NOT NULL",
        "value_json TEXT NOT NULL",
      ],
      constraints: [
        "UNIQUE (scope_type,scope_uid,setting_key)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_settings_scope ON app_settings(scope_type,scope_uid)",
      ],
    ),
    // Categories மற்றும் parent-subcategory tree. tenant_uid மூலம் catalog scope.
    // parent_category_id -> இதே mst_categories table (self FK).
    // mst_items.category_id மூலம் item/category link; tenant scope-ஐ validate செய்.
    _TableSpec(
      name: "mst_categories", primaryKey: "category_id",
      columns: [
        "category_id INTEGER PRIMARY KEY",
        "category_uid TEXT NOT NULL UNIQUE",
        "tenant_uid TEXT NOT NULL",
        "category_code TEXT NOT NULL",
        "name TEXT NOT NULL",
        "parent_category_id INTEGER REFERENCES mst_categories(category_id)",
        "sort_order INTEGER NOT NULL DEFAULT 0",
        "is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))",
      ],
      constraints: [
        "UNIQUE (tenant_uid,category_code)",
        "CHECK (parent_category_id IS NULL OR parent_category_id <> category_id)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_categories_parent ON mst_categories(tenant_uid,parent_category_id,sort_order)",
      ],
    ),
    // Piece/KG/Litre போன்ற units. precision; qty_milli தற்போதைய default fixed 3 decimals.
    // unit_code UNIQUE; mst_items.unit_id -> இங்கு FK.
    // qty_milli fixed scale; unit precision மற்றும் conversions future approved migration.
    _TableSpec(
      name: "mst_units", primaryKey: "unit_id",
      columns: [
        "unit_id INTEGER PRIMARY KEY",
        "unit_uid TEXT NOT NULL UNIQUE",
        "unit_code TEXT NOT NULL UNIQUE",
        "unit_name TEXT NOT NULL",
        "decimal_precision INTEGER NOT NULL DEFAULT 3 CHECK (decimal_precision BETWEEN 0 AND 3)",
        "is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))",
      ],
      constraints: [

      ],
      indexes: [

      ],
    ),
    // Shared Product/Service master. item_id local join; item_uid global sync. Image bytes இங்கே இல்லை.
    // category_id -> mst_categories; unit_id -> mst_units FK.
    // mst_branch_items விலை/availability; sale/purchase/stock lines item_id FK.
    // item_uid stable global sync ID; product images med_links மூலம்; image blob இல்லை.
    _TableSpec(
      name: "mst_items", primaryKey: "item_id",
      columns: [
        "item_id INTEGER PRIMARY KEY",
        "item_uid TEXT NOT NULL UNIQUE",
        "tenant_uid TEXT NOT NULL",
        "item_code TEXT NOT NULL",
        "item_type TEXT NOT NULL CHECK (item_type IN ('PRODUCT','SERVICE'))",
        "item_name TEXT NOT NULL",
        "category_id INTEGER REFERENCES mst_categories(category_id)",
        "unit_id INTEGER NOT NULL REFERENCES mst_units(unit_id)",
        "barcode TEXT",
        "description TEXT",
        "is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))",
      ],
      constraints: [
        "UNIQUE (tenant_uid,item_code)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_items_category ON mst_items(tenant_uid,category_id,is_active)",
        "CREATE INDEX IF NOT EXISTS idx_items_barcode ON mst_items(tenant_uid,barcode) WHERE barcode IS NOT NULL",
      ],
    ),
    // Branch-specific price/availability. ஒரு Item பல branches-க்கு கிடைக்கும்.
    // branch_id -> org_branches; item_id -> mst_items; pair UNIQUE.
    // inv_stock_movements (branch_id,item_id) இந்த pair-ஐ composite FK மூலம் reference செய்கிறது.
    // இதனால்தான் branch ஒன்றின் stock/price வேறு branch-ல் கலக்காமல் validation செய்யலாம்.
    _TableSpec(
      name: "mst_branch_items", primaryKey: "branch_item_id",
      columns: [
        "branch_item_id INTEGER PRIMARY KEY",
        "branch_item_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "item_id INTEGER NOT NULL REFERENCES mst_items(item_id)",
        "selling_price_paise INTEGER NOT NULL DEFAULT 0 CHECK (selling_price_paise >= 0)",
        "cost_price_paise INTEGER NOT NULL DEFAULT 0 CHECK (cost_price_paise >= 0)",
        "reorder_level_milli INTEGER NOT NULL DEFAULT 0 CHECK (reorder_level_milli >= 0)",
        "is_available INTEGER NOT NULL DEFAULT 1 CHECK (is_available IN (0,1))",
      ],
      constraints: [
        "UNIQUE (branch_id,item_id)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_branch_items_item ON mst_branch_items(item_id,branch_id)",
      ],
    ),
    // Customer/Supplier/Both. Employee login user table-ல்; party photo med_links மூலம்.
    // party_type CUSTOMER/SUPPLIER/BOTH; optional branch_id -> org_branches.
    // Sales.customer_id, Purchases.supplier_id, Expenses.party_id மற்றும் med_links FK.
    _TableSpec(
      name: "mst_parties", primaryKey: "party_id",
      columns: [
        "party_id INTEGER PRIMARY KEY",
        "party_uid TEXT NOT NULL UNIQUE",
        "tenant_uid TEXT NOT NULL",
        "branch_id INTEGER REFERENCES org_branches(branch_id)",
        "party_type TEXT NOT NULL CHECK (party_type IN ('CUSTOMER','SUPPLIER','BOTH'))",
        "party_name TEXT NOT NULL",
        "phone TEXT",
        "tax_number TEXT",
        "address_json TEXT",
        "is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))",
      ],
      constraints: [

      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_parties_tenant_type ON mst_parties(tenant_uid,party_type,party_name)",
        "CREATE INDEX IF NOT EXISTS idx_parties_phone ON mst_parties(tenant_uid,phone)",
      ],
    ),
    // Restaurant TABLE / EQUIPMENT / ASSET resource. Linked orders மற்றும் photos support.
    // branch_id -> org_branches; resource_type TABLE/EQUIPMENT/ASSET.
    // pos_sales.resource_id, med_links.resource_id மூலம் restaurant/table/photo reuse.
    _TableSpec(
      name: "biz_resources", primaryKey: "resource_id",
      columns: [
        "resource_id INTEGER PRIMARY KEY",
        "resource_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "resource_type TEXT NOT NULL CHECK (resource_type IN ('TABLE','EQUIPMENT','ASSET'))",
        "resource_code TEXT NOT NULL",
        "resource_name TEXT NOT NULL",
        "status TEXT NOT NULL DEFAULT 'ACTIVE'",
        "details_json TEXT",
      ],
      constraints: [
        "UNIQUE (branch_id,resource_type,resource_code)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_resources_branch ON biz_resources(branch_id,resource_type,status)",
      ],
    ),
    // Sales header/restaurant open order. Draft/OPEN/POSTED/VOID; posted bill history hard delete கூடாது.
    // branch_id -> org_branches; customer_id -> mst_parties; resource_id -> biz_resources.
    // pos_sale_lines, pos_returns, fin_payments, med_links இந்த Sale-க்கு FK.
    // POSTED bill amount snapshot; high-volume Sale query branch/status/date index.
    _TableSpec(
      name: "pos_sales", primaryKey: "sale_id",
      columns: [
        "sale_id INTEGER PRIMARY KEY",
        "sale_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "customer_id INTEGER REFERENCES mst_parties(party_id)",
        "resource_id INTEGER REFERENCES biz_resources(resource_id)",
        "sale_no TEXT NOT NULL",
        "status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','OPEN','POSTED','VOID'))",
        "sub_total_paise INTEGER NOT NULL DEFAULT 0 CHECK (sub_total_paise >= 0)",
        "discount_paise INTEGER NOT NULL DEFAULT 0 CHECK (discount_paise >= 0)",
        "tax_paise INTEGER NOT NULL DEFAULT 0 CHECK (tax_paise >= 0)",
        "total_paise INTEGER NOT NULL DEFAULT 0 CHECK (total_paise >= 0)",
        "created_at_ms INTEGER NOT NULL",
        "posted_at_ms INTEGER",
      ],
      constraints: [
        "UNIQUE (branch_id,sale_no)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_sales_branch_date ON pos_sales(branch_id,status,posted_at_ms DESC)",
        "CREATE INDEX IF NOT EXISTS idx_sales_customer ON pos_sales(customer_id,created_at_ms DESC)",
      ],
    ),
    // Sales details: item price/name snapshot மாற்றமில்லாமல் bill history-ல் காக்க.
    // sale_id -> pos_sales; item_id -> mst_items FK.
    // pos_return_lines.sale_line_id, inv_stock_movements.sale_line_id இங்கே link.
    // item_name_snapshot/unit_code_snapshot வைத்தால் பின்னர் product rename receipt-ஐ மாற்றாது.
    _TableSpec(
      name: "pos_sale_lines", primaryKey: "sale_line_id",
      columns: [
        "sale_line_id INTEGER PRIMARY KEY",
        "sale_line_uid TEXT NOT NULL UNIQUE",
        "sale_id INTEGER NOT NULL REFERENCES pos_sales(sale_id)",
        "line_no INTEGER NOT NULL",
        "item_id INTEGER NOT NULL REFERENCES mst_items(item_id)",
        "item_name_snapshot TEXT NOT NULL",
        "unit_code_snapshot TEXT NOT NULL",
        "qty_milli INTEGER NOT NULL CHECK (qty_milli > 0)",
        "unit_price_paise INTEGER NOT NULL CHECK (unit_price_paise >= 0)",
        "customer_price_override INTEGER NOT NULL DEFAULT 0 CHECK (customer_price_override IN (0,1))",
        "customer_price_version INTEGER NOT NULL DEFAULT 0 CHECK (customer_price_version >= 0)",
        "discount_paise INTEGER NOT NULL DEFAULT 0 CHECK (discount_paise >= 0)",
        "tax_paise INTEGER NOT NULL DEFAULT 0 CHECK (tax_paise >= 0)",
        "line_total_paise INTEGER NOT NULL CHECK (line_total_paise >= 0)",
      ],
      constraints: [
        "UNIQUE (sale_id,line_no)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_sale_lines_item ON pos_sale_lines(item_id,sale_id)",
      ],
    ),
    // Supplier purchase header; Sales-இல் இருந்து தனியாக இருப்பதால் indexes மற்றும் reads வேகமாக.
    // branch_id -> org_branches; supplier_id -> mst_parties.
    // pos_purchase_lines, pos_returns, fin_payments, med_links FK.
    // Sales table-இல் இருந்து தனி storage; branch/status/received_date indexes.
    _TableSpec(
      name: "pos_purchases", primaryKey: "purchase_id",
      columns: [
        "purchase_id INTEGER PRIMARY KEY",
        "purchase_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "supplier_id INTEGER REFERENCES mst_parties(party_id)",
        "purchase_no TEXT NOT NULL",
        "status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','POSTED','VOID'))",
        "total_paise INTEGER NOT NULL DEFAULT 0 CHECK (total_paise >= 0)",
        "created_at_ms INTEGER NOT NULL",
        "received_at_ms INTEGER",
      ],
      constraints: [
        "UNIQUE (branch_id,purchase_no)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_purchases_branch_date ON pos_purchases(branch_id,status,received_at_ms DESC)",
        "CREATE INDEX IF NOT EXISTS idx_purchases_supplier ON pos_purchases(supplier_id,created_at_ms DESC)",
      ],
    ),
    // Purchase line quantities/cost snapshot; posted purchase stock IN movement-க்கு source.
    // purchase_id -> pos_purchases; item_id -> mst_items FK.
    // Return lines மற்றும் stock movement purchase_line_id மூலம் original source-ஐக் கண்டுபிடிக்கும்.
    _TableSpec(
      name: "pos_purchase_lines", primaryKey: "purchase_line_id",
      columns: [
        "purchase_line_id INTEGER PRIMARY KEY",
        "purchase_line_uid TEXT NOT NULL UNIQUE",
        "purchase_id INTEGER NOT NULL REFERENCES pos_purchases(purchase_id)",
        "line_no INTEGER NOT NULL",
        "item_id INTEGER NOT NULL REFERENCES mst_items(item_id)",
        "qty_milli INTEGER NOT NULL CHECK (qty_milli > 0)",
        "unit_cost_paise INTEGER NOT NULL CHECK (unit_cost_paise >= 0)",
        "discount_paise INTEGER NOT NULL DEFAULT 0 CHECK (discount_paise >= 0)",
        "tax_paise INTEGER NOT NULL DEFAULT 0 CHECK (tax_paise >= 0)",
        "line_total_paise INTEGER NOT NULL CHECK (line_total_paise >= 0)",
      ],
      constraints: [
        "UNIQUE (purchase_id,line_no)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_purchase_lines_item ON pos_purchase_lines(item_id,purchase_id)",
      ],
    ),
    // Sales return/Purchase return header, original bill FK exact one. Refund post தனி process.
    // sale_id -> pos_sales அல்லது purchase_id -> pos_purchases (exactly one).
    // pos_return_lines, fin_payments, med_links இங்கே FK; return_type CHECK.
    _TableSpec(
      name: "pos_returns", primaryKey: "return_id",
      columns: [
        "return_id INTEGER PRIMARY KEY",
        "return_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "sale_id INTEGER REFERENCES pos_sales(sale_id)",
        "purchase_id INTEGER REFERENCES pos_purchases(purchase_id)",
        "return_no TEXT NOT NULL",
        "return_type TEXT NOT NULL CHECK (return_type IN ('SALE_RETURN','PURCHASE_RETURN'))",
        "status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','POSTED','VOID'))",
        "total_paise INTEGER NOT NULL DEFAULT 0 CHECK (total_paise >= 0)",
        "created_at_ms INTEGER NOT NULL",
        "posted_at_ms INTEGER",
      ],
      constraints: [
        "UNIQUE (branch_id,return_no)",
        "CHECK ((return_type = 'SALE_RETURN' AND sale_id IS NOT NULL AND purchase_id IS NULL) OR (return_type = 'PURCHASE_RETURN' AND purchase_id IS NOT NULL AND sale_id IS NULL))",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_returns_branch_date ON pos_returns(branch_id,return_type,posted_at_ms DESC)",
        "CREATE INDEX IF NOT EXISTS idx_returns_sale ON pos_returns(sale_id)",
        "CREATE INDEX IF NOT EXISTS idx_returns_purchase ON pos_returns(purchase_id)",
      ],
    ),
    // Return details; original sale/purchase line-க்கு explicit FK; parent type app validation-ல்.
    // return_id -> pos_returns; item_id -> mst_items.
    // sale_line_id அல்லது purchase_line_id ஒரே ஒன்று FK; stock movements return_line_id link.
    // Original source/branch validation transaction service-ல் கூடுதலாக செய்ய வேண்டும்.
    _TableSpec(
      name: "pos_return_lines", primaryKey: "return_line_id",
      columns: [
        "return_line_id INTEGER PRIMARY KEY",
        "return_line_uid TEXT NOT NULL UNIQUE",
        "return_id INTEGER NOT NULL REFERENCES pos_returns(return_id)",
        "line_no INTEGER NOT NULL",
        "item_id INTEGER NOT NULL REFERENCES mst_items(item_id)",
        "sale_line_id INTEGER REFERENCES pos_sale_lines(sale_line_id)",
        "purchase_line_id INTEGER REFERENCES pos_purchase_lines(purchase_line_id)",
        "qty_milli INTEGER NOT NULL CHECK (qty_milli > 0)",
        "unit_refund_paise INTEGER NOT NULL CHECK (unit_refund_paise >= 0)",
        "line_total_paise INTEGER NOT NULL CHECK (line_total_paise >= 0)",
      ],
      constraints: [
        "UNIQUE (return_id,line_no)",
        "CHECK ((sale_line_id IS NOT NULL AND purchase_line_id IS NULL) OR (sale_line_id IS NULL AND purchase_line_id IS NOT NULL))",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_return_lines_sale ON pos_return_lines(sale_line_id)",
        "CREATE INDEX IF NOT EXISTS idx_return_lines_purchase ON pos_return_lines(purchase_line_id)",
      ],
    ),
    // Expenses document; approved expense மற்றும் payment தனித்தனி record.
    // branch_id -> org_branches; party_id -> mst_parties FK.
    // fin_payments.expense_id மூலம் payout; med_links.expense_id மூலம் receipts.
    _TableSpec(
      name: "fin_expenses", primaryKey: "expense_id",
      columns: [
        "expense_id INTEGER PRIMARY KEY",
        "expense_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "party_id INTEGER REFERENCES mst_parties(party_id)",
        "expense_no TEXT NOT NULL",
        "category_name TEXT NOT NULL",
        "description TEXT",
        "amount_paise INTEGER NOT NULL CHECK (amount_paise >= 0)",
        "status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','POSTED','VOID'))",
        "occurred_at_ms INTEGER NOT NULL",
      ],
      constraints: [
        "UNIQUE (branch_id,expense_no)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_expenses_branch_date ON fin_expenses(branch_id,status,occurred_at_ms DESC)",
      ],
    ),
    // Cash drawer opening/closing session; multiple counters future-க்கு.
    // branch_id -> org_branches; opened_by/closed_by -> org_users FK.
    // fin_payments.cash_session_id மூலம் cash drawer collection/payout reference.
    _TableSpec(
      name: "fin_cash_sessions", primaryKey: "cash_session_id",
      columns: [
        "cash_session_id INTEGER PRIMARY KEY",
        "cash_session_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "opened_by_user_id INTEGER REFERENCES org_users(user_id)",
        "closed_by_user_id INTEGER REFERENCES org_users(user_id)",
        "opening_paise INTEGER NOT NULL DEFAULT 0",
        "closing_paise INTEGER",
        "opened_at_ms INTEGER NOT NULL",
        "closed_at_ms INTEGER",
        "status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','CLOSED'))",
      ],
      constraints: [
        "CHECK (closed_at_ms IS NULL OR closed_at_ms >= opened_at_ms)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_cash_sessions_branch ON fin_cash_sessions(branch_id,status,opened_at_ms DESC)",
      ],
    ),
    // Cash/UPI/Card. ஒவ்வொரு payment-க்கும் Sale/Purchase/Return/Expense ஒரே source FK. Pending UPI confirmed அல்ல.
    // branch_id -> org_branches; Sale/Purchase/Return/Expense-ல் exactly one FK.
    // cash_session_id -> fin_cash_sessions optional; UPI PENDING != CONFIRMED.
    // Payment amount + status indexes; posted document மற்றும் payment வேறு records.
    _TableSpec(
      name: "fin_payments", primaryKey: "payment_id",
      columns: [
        "payment_id INTEGER PRIMARY KEY",
        "payment_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "sale_id INTEGER REFERENCES pos_sales(sale_id)",
        "purchase_id INTEGER REFERENCES pos_purchases(purchase_id)",
        "return_id INTEGER REFERENCES pos_returns(return_id)",
        "expense_id INTEGER REFERENCES fin_expenses(expense_id)",
        "cash_session_id INTEGER REFERENCES fin_cash_sessions(cash_session_id)",
        "method TEXT NOT NULL CHECK (method IN ('CASH','UPI','CARD','BANK','OTHER'))",
        "direction TEXT NOT NULL CHECK (direction IN ('IN','OUT'))",
        "amount_paise INTEGER NOT NULL CHECK (amount_paise > 0)",
        "payment_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (payment_status IN ('PENDING','CONFIRMED','FAILED','CANCELLED'))",
        "reference_code TEXT",
        "occurred_at_ms INTEGER NOT NULL",
      ],
      constraints: [
        "CHECK ((sale_id IS NOT NULL) + (purchase_id IS NOT NULL) + (return_id IS NOT NULL) + (expense_id IS NOT NULL) = 1)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_payments_branch_date ON fin_payments(branch_id,payment_status,occurred_at_ms DESC)",
        "CREATE INDEX IF NOT EXISTS idx_payments_sale ON fin_payments(sale_id)",
        "CREATE INDEX IF NOT EXISTS idx_payments_purchase ON fin_payments(purchase_id)",
        "CREATE INDEX IF NOT EXISTS idx_payments_return ON fin_payments(return_id)",
        "CREATE INDEX IF NOT EXISTS idx_payments_expense ON fin_payments(expense_id)",
        "CREATE INDEX IF NOT EXISTS idx_payments_cash_session ON fin_payments(cash_session_id)",
      ],
    ),
    // Immutable-style stock ledger: plus=IN minus=OUT; source-line FK helps avoid duplicate depletion.
    // branch_id+item_id -> mst_branch_items composite FK; line sources தனி FK.
    // SALE out (-), PURCHASE in (+), RETURNS sign CHECK; ADJUSTMENT/OPENING separate.
    // Stock balance view movement SUM; immutable transaction history-க்கு soft-delete + audit.
    _TableSpec(
      name: "inv_stock_movements", primaryKey: "movement_id",
      columns: [
        "movement_id INTEGER PRIMARY KEY",
        "movement_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id)",
        "item_id INTEGER NOT NULL REFERENCES mst_items(item_id)",
        "sale_line_id INTEGER REFERENCES pos_sale_lines(sale_line_id)",
        "purchase_line_id INTEGER REFERENCES pos_purchase_lines(purchase_line_id)",
        "return_line_id INTEGER REFERENCES pos_return_lines(return_line_id)",
        "reason TEXT NOT NULL CHECK (reason IN ('SALE','PURCHASE','SALE_RETURN','PURCHASE_RETURN','ADJUSTMENT','OPENING'))",
        "qty_delta_milli INTEGER NOT NULL CHECK (qty_delta_milli <> 0)",
        "movement_at_ms INTEGER NOT NULL",
        "notes TEXT",
      ],
      constraints: [
        "FOREIGN KEY (branch_id,item_id) REFERENCES mst_branch_items(branch_id,item_id)",
        "CHECK ((reason='SALE' AND sale_line_id IS NOT NULL AND purchase_line_id IS NULL AND return_line_id IS NULL AND qty_delta_milli < 0) OR (reason='PURCHASE' AND purchase_line_id IS NOT NULL AND sale_line_id IS NULL AND return_line_id IS NULL AND qty_delta_milli > 0) OR (reason IN ('SALE_RETURN','PURCHASE_RETURN') AND return_line_id IS NOT NULL AND sale_line_id IS NULL AND purchase_line_id IS NULL AND ((reason='SALE_RETURN' AND qty_delta_milli > 0) OR (reason='PURCHASE_RETURN' AND qty_delta_milli < 0))) OR (reason IN ('ADJUSTMENT','OPENING') AND sale_line_id IS NULL AND purchase_line_id IS NULL AND return_line_id IS NULL AND (reason='ADJUSTMENT' OR qty_delta_milli > 0)))",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_stock_item_date ON inv_stock_movements(branch_id,item_id,movement_at_ms DESC)",
        "CREATE UNIQUE INDEX IF NOT EXISTS uq_stock_sale_line ON inv_stock_movements(sale_line_id) WHERE sale_line_id IS NOT NULL",
        "CREATE UNIQUE INDEX IF NOT EXISTS uq_stock_purchase_line ON inv_stock_movements(purchase_line_id) WHERE purchase_line_id IS NOT NULL",
        "CREATE UNIQUE INDEX IF NOT EXISTS uq_stock_return_line ON inv_stock_movements(return_line_id) WHERE return_line_id IS NOT NULL",
      ],
    ),
    // Local photo bytes SQLite-ல் கிடையாது; relative path/thumbnail/checksum மட்டும். File + DB atomic அல்ல.
    // media_uid UNIQUE; relative_path app-local relative file path, bytes file system-ல்.
    // med_links.media_id மூலம் Product/Branch/Person/Asset/Receipt-க்கு link.
    // File/DB atomic அல்ல; file copy+cleanup/recovery future media service-ல் செய்ய வேண்டும்.
    _TableSpec(
      name: "med_assets", primaryKey: "media_id",
      columns: [
        "media_id INTEGER PRIMARY KEY",
        "media_uid TEXT NOT NULL UNIQUE",
        "relative_path TEXT NOT NULL UNIQUE",
        "thumbnail_path TEXT",
        "mime_type TEXT NOT NULL",
        "width_px INTEGER CHECK (width_px IS NULL OR width_px > 0)",
        "height_px INTEGER CHECK (height_px IS NULL OR height_px > 0)",
        "byte_count INTEGER NOT NULL DEFAULT 0 CHECK (byte_count >= 0)",
        "sha256 TEXT",
        "file_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (file_status IN ('PENDING','READY','MISSING'))",
      ],
      constraints: [

      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_media_checksum ON med_assets(sha256) WHERE sha256 IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_file_status ON med_assets(file_status)",
      ],
    ),
    // Product/Branch/Person/Asset/Bill attachment: exactly one owner FK; polymorphic unvalidated ID இல்லை.
    // media_id -> med_assets; ஒவ்வொரு row-க்கும் owner FK exactly ONE.
    // item/branch/party/user/resource/sale/purchase/return/expense IDs explicit FK.
    // ஒவ்வொரு owner type-க்கும் index; future new entity தேவையென்றால் migration தேவை.
    _TableSpec(
      name: "med_links", primaryKey: "media_link_id",
      columns: [
        "media_link_id INTEGER PRIMARY KEY",
        "media_link_uid TEXT NOT NULL UNIQUE",
        "media_id INTEGER NOT NULL REFERENCES med_assets(media_id)",
        "item_id INTEGER REFERENCES mst_items(item_id)",
        "branch_id INTEGER REFERENCES org_branches(branch_id)",
        "party_id INTEGER REFERENCES mst_parties(party_id)",
        "user_id INTEGER REFERENCES org_users(user_id)",
        "resource_id INTEGER REFERENCES biz_resources(resource_id)",
        "sale_id INTEGER REFERENCES pos_sales(sale_id)",
        "purchase_id INTEGER REFERENCES pos_purchases(purchase_id)",
        "return_id INTEGER REFERENCES pos_returns(return_id)",
        "expense_id INTEGER REFERENCES fin_expenses(expense_id)",
        "purpose TEXT NOT NULL DEFAULT 'GALLERY'",
        "display_order INTEGER NOT NULL DEFAULT 0",
        "is_primary INTEGER NOT NULL DEFAULT 0 CHECK (is_primary IN (0,1))",
      ],
      constraints: [
        "CHECK ((item_id IS NOT NULL) + (branch_id IS NOT NULL) + (party_id IS NOT NULL) + (user_id IS NOT NULL) + (resource_id IS NOT NULL) + (sale_id IS NOT NULL) + (purchase_id IS NOT NULL) + (return_id IS NOT NULL) + (expense_id IS NOT NULL) = 1)",
      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_media_links_item ON med_links(item_id,display_order) WHERE item_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_branch ON med_links(branch_id,display_order) WHERE branch_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_party ON med_links(party_id,display_order) WHERE party_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_user ON med_links(user_id) WHERE user_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_resource ON med_links(resource_id) WHERE resource_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_sale ON med_links(sale_id) WHERE sale_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_purchase ON med_links(purchase_id) WHERE purchase_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_return ON med_links(return_id) WHERE return_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_expense ON med_links(expense_id) WHERE expense_id IS NOT NULL",
        "CREATE INDEX IF NOT EXISTS idx_media_links_media ON med_links(media_id)",
      ],
    ),
    // Append-only audit: actor/branch FK; entity_type + entity_uid deliberate generic audit reference.
    // actor_user_id -> org_users; branch_id -> org_branches FK.
    // entity_type + entity_uid generic audit link; அனைத்து business tables-ஐ direct FK செய்யவில்லை.
    // Audit append-only policy application-ல் enforce செய்ய வேண்டும்; update-க்கு dirty trigger இருக்கிறது.
    _TableSpec(
      name: "sys_audit_events", primaryKey: "audit_id",
      columns: [
        "audit_id INTEGER PRIMARY KEY",
        "audit_uid TEXT NOT NULL UNIQUE",
        "branch_id INTEGER REFERENCES org_branches(branch_id)",
        "actor_user_id INTEGER REFERENCES org_users(user_id)",
        "device_id INTEGER",
        "entity_type TEXT NOT NULL",
        "entity_uid TEXT NOT NULL",
        "action TEXT NOT NULL",
        "event_at_ms INTEGER NOT NULL",
        "details_json TEXT",
      ],
      constraints: [

      ],
      indexes: [
        "CREATE INDEX IF NOT EXISTS idx_audit_entity ON sys_audit_events(entity_type,entity_uid,event_at_ms DESC)",
        "CREATE INDEX IF NOT EXISTS idx_audit_branch_date ON sys_audit_events(branch_id,event_at_ms DESC)",
        "CREATE INDEX IF NOT EXISTS idx_audit_device_date ON sys_audit_events(device_id,event_at_ms DESC)",
      ],
    ),
  ];

  static List<String> get tableNames =>
      List<String>.unmodifiable(_tables.map((t) => t.name));

  static String primaryKeyFor(String table) {
    for (final spec in _tables) {
      if (spec.name == table) return spec.primaryKey;
    }
    throw ArgumentError.value(table, 'table', 'Unknown KALLAH table');
  }

// Single device-local outbox/inbox: ten columns and no additional folder.
  // Server-owned branch devices. Only the hosted identity and UI label are
  // stored; credentials/install keys/sessions are never cached in SQLite.
  // Intentionally NOT in _tables: it must never create outbound PUSH events.
  static Future<void> createSystemDevices(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS org_devices ('
      'device_id INTEGER PRIMARY KEY, '
        'assigned_user_id INTEGER REFERENCES org_users(user_id), '
      'branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id), '
      'device_label TEXT NOT NULL, '
      "platform TEXT NOT NULL CHECK(platform IN ('android','windows','web')), "
      "status TEXT NOT NULL CHECK(status IN ('active','disabled'))"
      ')',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_org_devices_branch '
      'ON org_devices(branch_id)',
    );
  }

  static Future<void> createSyncQueue(Database db) async {
    await db.execute(
      "CREATE TABLE IF NOT EXISTS syn_queue ("
      "id INTEGER PRIMARY KEY AUTOINCREMENT, "
      "event_uid TEXT NOT NULL UNIQUE, "
      "direction TEXT NOT NULL CHECK(direction IN ('PUSH','PULL')), "
      "table_name TEXT NOT NULL, "
      "record_uid TEXT NOT NULL, "
      "changes_json TEXT NOT NULL, "
      "device_uid TEXT NOT NULL, "
      "branch_uid TEXT NOT NULL, "
      "created_at INTEGER NOT NULL, "
      "status TEXT NOT NULL DEFAULT 'PENDING' "
      "CHECK(status IN ('PENDING','APPLYING','SYNCED','CONFLICT'))"
      ")",
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_queue_pending '
      'ON syn_queue(direction,status,id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_queue_record '
      'ON syn_queue(table_name,record_uid,direction,status)',
    );
  }

  // Kept outside _tables: the current row transport cannot encode aggregate
  // commands or authorize these domains. Future writers opt in explicitly.
  static Future<void> createVersion6Foundations(Database db) async {
    for (final statement in _version6Statements) {
      await db.execute(statement);
    }
  }

  static const _version6Statements = <String>[
    'ALTER TABLE fin_cash_sessions ADD COLUMN drawer_code TEXT',
    'ALTER TABLE fin_expenses ADD COLUMN tax_paise INTEGER CHECK (tax_paise >= 0)',
    'ALTER TABLE pos_sale_lines ADD COLUMN tax_rate_milli_pct INTEGER CHECK (tax_rate_milli_pct >= 0)',
    'CREATE UNIQUE INDEX ux_biz_resources_branch_uid ON biz_resources (branch_id, resource_uid)',
    'CREATE UNIQUE INDEX ux_fin_cash_sessions_branch_uid ON fin_cash_sessions (branch_id, cash_session_uid)',
    'CREATE UNIQUE INDEX ux_inv_stock_movements_branch_uid ON inv_stock_movements (branch_id, movement_uid)',
    'CREATE UNIQUE INDEX ux_pos_sales_branch_uid ON pos_sales (branch_id, sale_uid)',
    '''
CREATE TABLE ops_work_items (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  source_kind TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  action_code TEXT NOT NULL,
  state TEXT NOT NULL,
  requested_by TEXT NOT NULL,
  assignee_uid TEXT,
  peer_branch_ref TEXT,
  previous_uid TEXT,
  reason TEXT,
  due_at_ms INTEGER,
  decided_by TEXT,
  decided_at_ms INTEGER,
  amount_paise INTEGER CHECK (amount_paise >= 0),
  request_key TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, request_key),
  FOREIGN KEY (branch_id, previous_uid) REFERENCES ops_work_items(branch_id, record_uid),
  CHECK (decided_by IS NULL OR decided_by <> requested_by)
)
''',
    'CREATE INDEX ix_ops_work_items_1 ON ops_work_items (branch_id, source_kind, source_uid)',
    'CREATE INDEX ix_ops_work_items_2 ON ops_work_items (branch_id, state, due_at_ms)',
    '''
CREATE TABLE ops_schedules (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  source_kind TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  cadence TEXT NOT NULL,
  timezone_name TEXT NOT NULL,
  start_ms INTEGER NOT NULL,
  next_due_ms INTEGER NOT NULL,
  end_ms INTEGER,
  last_cycle_key TEXT,
  state TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  CHECK (end_ms IS NULL OR end_ms >= start_ms)
)
''',
    'CREATE INDEX ix_ops_schedules_1 ON ops_schedules (branch_id, state, next_due_ms)',
    'CREATE INDEX ix_ops_schedules_2 ON ops_schedules (branch_id, source_kind, source_uid)',
    '''
CREATE TABLE ops_document_steps (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  step_kind TEXT NOT NULL,
  source_uid TEXT,
  previous_uid TEXT,
  party_uid TEXT,
  resource_uid TEXT,
  staff_uid TEXT,
  counterparty_ref TEXT,
  state TEXT NOT NULL,
  document_no TEXT,
  request_key TEXT NOT NULL,
  occurred_at_ms INTEGER NOT NULL,
  due_at_ms INTEGER,
  completed_at_ms INTEGER,
  charge_paise INTEGER CHECK (charge_paise >= 0),
  note TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, request_key),
  FOREIGN KEY (branch_id, previous_uid) REFERENCES ops_document_steps(branch_id, record_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  FOREIGN KEY (branch_id, resource_uid) REFERENCES biz_resources(branch_id, resource_uid)
)
''',
    'CREATE INDEX ix_ops_document_steps_1 ON ops_document_steps (branch_id, step_kind, state, occurred_at_ms)',
    'CREATE INDEX ix_ops_document_steps_2 ON ops_document_steps (branch_id, source_uid)',
    '''
CREATE TABLE ops_step_lines (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  step_uid TEXT NOT NULL,
  line_no INTEGER NOT NULL CHECK (line_no > 0),
  item_uid TEXT NOT NULL,
  source_line_uid TEXT,
  qty_milli INTEGER NOT NULL CHECK (qty_milli > 0),
  accepted_milli INTEGER CHECK (accepted_milli >= 0),
  rejected_milli INTEGER CHECK (rejected_milli >= 0),
  unit_price_paise INTEGER CHECK (unit_price_paise >= 0),
  charge_paise INTEGER CHECK (charge_paise >= 0),
  tax_paise INTEGER CHECK (tax_paise >= 0),
  line_state TEXT,
  instruction TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, step_uid, line_no),
  FOREIGN KEY (branch_id, step_uid) REFERENCES ops_document_steps(branch_id, record_uid),
  FOREIGN KEY (item_uid) REFERENCES mst_items(item_uid),
  CHECK (COALESCE(accepted_milli,0) + COALESCE(rejected_milli,0) <= qty_milli)
)
''',
    'CREATE INDEX ix_ops_step_lines_1 ON ops_step_lines (branch_id, item_uid)',
    'CREATE INDEX ix_ops_step_lines_2 ON ops_step_lines (branch_id, source_line_uid)',
    '''
CREATE TABLE ops_bookings (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  resource_uid TEXT NOT NULL,
  party_uid TEXT,
  order_uid TEXT,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER NOT NULL,
  covers INTEGER NOT NULL CHECK (covers > 0),
  state TEXT NOT NULL,
  contact_ref TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  FOREIGN KEY (branch_id, resource_uid) REFERENCES biz_resources(branch_id, resource_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  FOREIGN KEY (branch_id, order_uid) REFERENCES pos_sales(branch_id, sale_uid),
  CHECK (end_ms > start_ms)
)
''',
    'CREATE INDEX ix_ops_bookings_1 ON ops_bookings (branch_id, resource_uid, start_ms)',
    'CREATE INDEX ix_ops_bookings_2 ON ops_bookings (branch_id, state, start_ms)',
    '''
CREATE TABLE sup_catalog_lines (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL,
  item_uid TEXT NOT NULL,
  offer_ref TEXT NOT NULL,
  pack_milli INTEGER NOT NULL CHECK (pack_milli > 0),
  min_milli INTEGER NOT NULL CHECK (min_milli > 0),
  unit_price_paise INTEGER NOT NULL CHECK (unit_price_paise >= 0),
  freight_paise INTEGER CHECK (freight_paise >= 0),
  tax_paise INTEGER CHECK (tax_paise >= 0),
  lead_days INTEGER CHECK (lead_days >= 0),
  valid_from_ms INTEGER NOT NULL,
  valid_to_ms INTEGER,
  state TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, party_uid, item_uid, offer_ref),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  FOREIGN KEY (item_uid) REFERENCES mst_items(item_uid),
  CHECK (valid_to_ms IS NULL OR valid_to_ms >= valid_from_ms)
)
''',
    'CREATE INDEX ix_supplier_catalog_lines_1 ON sup_catalog_lines (branch_id, item_uid, state)',
    'CREATE INDEX ix_supplier_catalog_lines_2 ON sup_catalog_lines (branch_id, party_uid, valid_from_ms)',
    '''
CREATE TABLE mst_party_terms (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL,
  side TEXT NOT NULL,
  valid_from_ms INTEGER NOT NULL,
  terms_days INTEGER CHECK (terms_days >= 0),
  limit_paise INTEGER CHECK (limit_paise >= 0),
  state TEXT NOT NULL,
  tier TEXT,
  preferred_contact_uid TEXT,
  approval_uid TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, party_uid, side, valid_from_ms),
  FOREIGN KEY (branch_id, approval_uid) REFERENCES ops_work_items(branch_id, record_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  CHECK (side IN ('CUSTOMER','SUPPLIER'))
)
''',
    'CREATE INDEX ix_party_terms_1 ON mst_party_terms (branch_id, side, state)',
    '''
CREATE TABLE mst_party_contacts (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL,
  contact_kind TEXT NOT NULL,
  label TEXT,
  phone TEXT,
  email TEXT,
  address_text TEXT,
  tax_ref TEXT,
  valid_from_ms INTEGER NOT NULL,
  valid_to_ms INTEGER,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  CHECK (valid_to_ms IS NULL OR valid_to_ms >= valid_from_ms)
)
''',
    'CREATE INDEX ix_party_contacts_1 ON mst_party_contacts (branch_id, party_uid, contact_kind)',
    '''
CREATE TABLE crm_groups (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  group_code TEXT NOT NULL,
  name TEXT NOT NULL,
  group_kind TEXT NOT NULL,
  state TEXT NOT NULL,
  rule_ref TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, group_code)
)
''',
    'CREATE INDEX ix_crm_groups_1 ON crm_groups (branch_id, group_kind, state)',
    '''
CREATE TABLE crm_group_members (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  group_uid TEXT NOT NULL,
  party_uid TEXT NOT NULL,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, group_uid, party_uid, start_ms),
  FOREIGN KEY (branch_id, group_uid) REFERENCES crm_groups(branch_id, record_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  CHECK (end_ms IS NULL OR end_ms >= start_ms)
)
''',
    'CREATE INDEX ix_crm_group_members_1 ON crm_group_members (branch_id, party_uid, end_ms)',
    '''
CREATE TABLE crm_interactions (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL,
  interaction_kind TEXT NOT NULL,
  source_uid TEXT,
  channel TEXT,
  state TEXT NOT NULL,
  actor_uid TEXT NOT NULL,
  event_ms INTEGER NOT NULL,
  due_ms INTEGER,
  score INTEGER CHECK (score >= 0),
  amount_paise INTEGER CHECK (amount_paise >= 0),
  evidence_ref TEXT,
  note TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid)
)
''',
    'CREATE INDEX ix_crm_interactions_1 ON crm_interactions (branch_id, party_uid, event_ms)',
    'CREATE INDEX ix_crm_interactions_2 ON crm_interactions (branch_id, interaction_kind, state, due_ms)',
    '''
CREATE TABLE crm_reward_entries (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL,
  program_uid TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  entry_kind TEXT NOT NULL,
  points_delta INTEGER NOT NULL,
  event_ms INTEGER NOT NULL,
  expires_ms INTEGER,
  reversal_of TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, program_uid, party_uid, source_uid, entry_kind),
  FOREIGN KEY (branch_id, reversal_of) REFERENCES crm_reward_entries(branch_id, record_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  CHECK (points_delta <> 0)
)
''',
    'CREATE INDEX ix_crm_reward_entries_1 ON crm_reward_entries (branch_id, party_uid, program_uid, event_ms)',
    '''
CREATE TABLE crd_obligations (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL,
  side TEXT NOT NULL,
  source_kind TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  principal_paise INTEGER NOT NULL CHECK (principal_paise > 0),
  issue_ms INTEGER NOT NULL,
  due_ms INTEGER,
  original_due_ms INTEGER,
  currency TEXT NOT NULL,
  state TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, side, source_kind, source_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  CHECK (side IN ('RECEIVABLE','PAYABLE'))
)
''',
    'CREATE INDEX ix_credit_obligations_1 ON crd_obligations (branch_id, party_uid, due_ms)',
    'CREATE INDEX ix_credit_obligations_2 ON crd_obligations (branch_id, state, due_ms)',
    '''
CREATE TABLE crd_allocations (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  obligation_uid TEXT NOT NULL,
  evidence_kind TEXT NOT NULL,
  evidence_uid TEXT NOT NULL,
  leg_no INTEGER NOT NULL CHECK (leg_no > 0),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  direction TEXT NOT NULL,
  effective_ms INTEGER NOT NULL,
  reversal_of TEXT,
  approval_uid TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, evidence_kind, evidence_uid, leg_no),
  FOREIGN KEY (branch_id, obligation_uid) REFERENCES crd_obligations(branch_id, record_uid),
  FOREIGN KEY (branch_id, reversal_of) REFERENCES crd_allocations(branch_id, record_uid),
  FOREIGN KEY (branch_id, approval_uid) REFERENCES ops_work_items(branch_id, record_uid),
  CHECK (direction IN ('APPLY','REVERSE'))
)
''',
    'CREATE INDEX ix_credit_allocations_1 ON crd_allocations (branch_id, obligation_uid, effective_ms)',
    '''
CREATE TABLE fin_cash_entries (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  session_uid TEXT NOT NULL,
  source_kind TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  leg_no INTEGER NOT NULL CHECK (leg_no > 0),
  direction TEXT NOT NULL,
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  actor_uid TEXT NOT NULL,
  event_ms INTEGER NOT NULL,
  note TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, source_kind, source_uid, leg_no),
  FOREIGN KEY (branch_id, session_uid) REFERENCES fin_cash_sessions(branch_id, cash_session_uid),
  CHECK (direction IN ('IN','OUT'))
)
''',
    'CREATE INDEX ix_cash_entries_1 ON fin_cash_entries (branch_id, session_uid, event_ms)',
    '''
CREATE TABLE hrm_staff_shifts (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  user_uid TEXT NOT NULL,
  shift_kind TEXT NOT NULL,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER NOT NULL,
  state TEXT NOT NULL,
  parent_uid TEXT,
  request_uid TEXT,
  paid INTEGER CHECK (paid IN (0,1)),
  timezone_name TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  FOREIGN KEY (branch_id, parent_uid) REFERENCES hrm_staff_shifts(branch_id, record_uid),
  FOREIGN KEY (branch_id, request_uid) REFERENCES ops_work_items(branch_id, record_uid),
  FOREIGN KEY (user_uid) REFERENCES org_users(user_uid),
  CHECK (end_ms > start_ms)
)
''',
    'CREATE INDEX ix_staff_shifts_1 ON hrm_staff_shifts (branch_id, user_uid, start_ms)',
    'CREATE INDEX ix_staff_shifts_2 ON hrm_staff_shifts (branch_id, state, start_ms)',
    '''
CREATE TABLE hrm_staff_punches (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  user_uid TEXT NOT NULL,
  shift_uid TEXT,
  clock_in_ms INTEGER NOT NULL,
  clock_out_ms INTEGER,
  method TEXT NOT NULL,
  state TEXT NOT NULL,
  proof_ref TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, user_uid, clock_in_ms),
  FOREIGN KEY (branch_id, shift_uid) REFERENCES hrm_staff_shifts(branch_id, record_uid),
  FOREIGN KEY (user_uid) REFERENCES org_users(user_uid),
  CHECK (clock_out_ms IS NULL OR clock_out_ms >= clock_in_ms)
)
''',
    'CREATE INDEX ix_staff_punches_1 ON hrm_staff_punches (branch_id, user_uid, state)',
    '''
CREATE TABLE hrm_staff_leave_entries (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  user_uid TEXT NOT NULL,
  leave_kind TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  entry_kind TEXT NOT NULL,
  minutes_delta INTEGER NOT NULL,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER,
  state TEXT NOT NULL,
  approval_uid TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, user_uid, leave_kind, source_uid, entry_kind),
  FOREIGN KEY (branch_id, approval_uid) REFERENCES ops_work_items(branch_id, record_uid),
  FOREIGN KEY (user_uid) REFERENCES org_users(user_uid)
)
''',
    'CREATE INDEX ix_staff_leave_entries_1 ON hrm_staff_leave_entries (branch_id, user_uid, start_ms)',
    '''
CREATE TABLE hrm_staff_pay_lines (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  user_uid TEXT NOT NULL,
  period_key TEXT NOT NULL,
  component TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  effective_ms INTEGER NOT NULL,
  quantity_milli INTEGER,
  rate_paise INTEGER,
  amount_paise INTEGER NOT NULL,
  state TEXT NOT NULL,
  paid_ref TEXT,
  approval_uid TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, user_uid, period_key, component, source_uid),
  FOREIGN KEY (branch_id, approval_uid) REFERENCES ops_work_items(branch_id, record_uid),
  FOREIGN KEY (user_uid) REFERENCES org_users(user_uid)
)
''',
    'CREATE INDEX ix_staff_pay_lines_1 ON hrm_staff_pay_lines (branch_id, period_key, state)',
    'CREATE INDEX ix_staff_pay_lines_2 ON hrm_staff_pay_lines (branch_id, user_uid, effective_ms)',
    '''
CREATE TABLE ops_asset_jobs (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  resource_uid TEXT NOT NULL,
  job_kind TEXT NOT NULL,
  state TEXT NOT NULL,
  technician_uid TEXT,
  planned_ms INTEGER,
  opened_ms INTEGER NOT NULL,
  completed_ms INTEGER,
  expense_uid TEXT,
  work_uid TEXT,
  downtime_ms INTEGER CHECK (downtime_ms >= 0),
  note TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  FOREIGN KEY (branch_id, work_uid) REFERENCES ops_work_items(branch_id, record_uid),
  FOREIGN KEY (branch_id, resource_uid) REFERENCES biz_resources(branch_id, resource_uid),
  FOREIGN KEY (technician_uid) REFERENCES org_users(user_uid),
  CHECK (completed_ms IS NULL OR completed_ms >= opened_ms)
)
''',
    'CREATE INDEX ix_asset_jobs_1 ON ops_asset_jobs (branch_id, resource_uid, opened_ms)',
    'CREATE INDEX ix_asset_jobs_2 ON ops_asset_jobs (branch_id, state, planned_ms)',
    '''
CREATE TABLE ops_asset_agreements (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  resource_uid TEXT NOT NULL,
  agreement_kind TEXT NOT NULL,
  party_uid TEXT,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER NOT NULL,
  cost_paise INTEGER CHECK (cost_paise >= 0),
  residual_paise INTEGER CHECK (residual_paise >= 0),
  useful_months INTEGER CHECK (useful_months > 0),
  contract_ref TEXT,
  state TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  FOREIGN KEY (branch_id, resource_uid) REFERENCES biz_resources(branch_id, resource_uid),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  CHECK (end_ms >= start_ms)
)
''',
    'CREATE INDEX ix_asset_agreements_1 ON ops_asset_agreements (branch_id, resource_uid, end_ms)',
    'CREATE INDEX ix_asset_agreements_2 ON ops_asset_agreements (branch_id, state, end_ms)',
    '''
CREATE TABLE ops_asset_events (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  resource_uid TEXT NOT NULL,
  event_kind TEXT NOT NULL,
  actor_uid TEXT NOT NULL,
  custodian_uid TEXT,
  source_uid TEXT NOT NULL,
  event_ms INTEGER NOT NULL,
  amount_paise INTEGER CHECK (amount_paise >= 0),
  approval_uid TEXT,
  note TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, resource_uid, event_kind, source_uid),
  FOREIGN KEY (branch_id, approval_uid) REFERENCES ops_work_items(branch_id, record_uid),
  FOREIGN KEY (branch_id, resource_uid) REFERENCES biz_resources(branch_id, resource_uid),
  FOREIGN KEY (custodian_uid) REFERENCES org_users(user_uid)
)
''',
    'CREATE INDEX ix_asset_events_1 ON ops_asset_events (branch_id, custodian_uid, event_ms)',
    'CREATE INDEX ix_asset_events_2 ON ops_asset_events (branch_id, resource_uid, event_ms)',
    '''
CREATE TABLE fin_budgets (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  category_code TEXT NOT NULL,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER NOT NULL,
  amount_paise INTEGER NOT NULL CHECK (amount_paise >= 0),
  state TEXT NOT NULL,
  approval_uid TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, category_code, start_ms, end_ms),
  FOREIGN KEY (branch_id, approval_uid) REFERENCES ops_work_items(branch_id, record_uid),
  CHECK (end_ms > start_ms)
)
''',
    'CREATE INDEX ix_fin_budgets_1 ON fin_budgets (branch_id, start_ms, end_ms)',
    '''
CREATE TABLE inv_stock_reservations (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  item_uid TEXT NOT NULL,
  source_line_uid TEXT NOT NULL,
  bucket TEXT NOT NULL,
  qty_milli INTEGER NOT NULL CHECK (qty_milli > 0),
  state TEXT NOT NULL,
  expires_ms INTEGER,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, source_line_uid, bucket),
  FOREIGN KEY (item_uid) REFERENCES mst_items(item_uid)
)
''',
    'CREATE INDEX ix_stock_reservations_1 ON inv_stock_reservations (branch_id, item_uid, state)',
    '''
CREATE TABLE mst_unit_conversions (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  item_uid TEXT NOT NULL,
  from_unit_uid TEXT NOT NULL,
  to_unit_uid TEXT NOT NULL,
  numerator INTEGER NOT NULL CHECK (numerator > 0),
  denominator INTEGER NOT NULL CHECK (denominator > 0),
  effective_ms INTEGER NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, item_uid, from_unit_uid, to_unit_uid, effective_ms),
  FOREIGN KEY (item_uid) REFERENCES mst_items(item_uid),
  FOREIGN KEY (from_unit_uid) REFERENCES mst_units(unit_uid),
  FOREIGN KEY (to_unit_uid) REFERENCES mst_units(unit_uid),
  CHECK (from_unit_uid <> to_unit_uid)
)
''',
    'CREATE INDEX ix_unit_conversions_1 ON mst_unit_conversions (branch_id, from_unit_uid, to_unit_uid)',
    '''
CREATE TABLE inv_stock_cost_entries (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  movement_uid TEXT NOT NULL,
  layer_ref TEXT NOT NULL,
  item_uid TEXT NOT NULL,
  qty_delta_milli INTEGER NOT NULL,
  value_delta_paise INTEGER NOT NULL,
  event_ms INTEGER NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, movement_uid, layer_ref),
  FOREIGN KEY (branch_id, movement_uid) REFERENCES inv_stock_movements(branch_id, movement_uid),
  FOREIGN KEY (item_uid) REFERENCES mst_items(item_uid),
  CHECK (qty_delta_milli <> 0)
)
''',
    'CREATE INDEX ix_stock_cost_entries_1 ON inv_stock_cost_entries (branch_id, item_uid, event_ms)',
    'CREATE INDEX ix_stock_cost_entries_2 ON inv_stock_cost_entries (branch_id, layer_ref, event_ms)',
    '''
CREATE TABLE rpt_definitions (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  owner_uid TEXT NOT NULL,
  name TEXT NOT NULL,
  spec_version INTEGER NOT NULL CHECK (spec_version > 0),
  definition_json TEXT NOT NULL,
  state TEXT NOT NULL,
  output_format TEXT NOT NULL,
  schedule_uid TEXT,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, owner_uid, name),
  FOREIGN KEY (branch_id, schedule_uid) REFERENCES ops_schedules(branch_id, record_uid)
)
''',
    'CREATE INDEX ix_report_definitions_1 ON rpt_definitions (branch_id, owner_uid, state)',
    '''
CREATE TABLE hrm_staff_profiles (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  user_uid TEXT NOT NULL,
  display_name TEXT NOT NULL,
  phone TEXT,
  joined_ms INTEGER,
  employment_type TEXT NOT NULL,
  employment_state TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, user_uid),
  FOREIGN KEY (user_uid) REFERENCES org_users(user_uid)
)
''',
    'CREATE INDEX ix_staff_profiles_1 ON hrm_staff_profiles (branch_id, employment_state)',
    '''
CREATE TABLE syn_replica_identity (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  entity_kind TEXT NOT NULL,
  entity_uid TEXT NOT NULL,
  host_key TEXT,
  server_revision INTEGER NOT NULL CHECK (server_revision >= 0),
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, entity_kind, entity_uid),
  UNIQUE (branch_id, entity_kind, host_key)
)
''',
    'CREATE INDEX ix_replica_identity_1 ON syn_replica_identity (branch_id, entity_kind, server_revision)',
    '''
CREATE TABLE syn_replica_checkpoints (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  installation_uid TEXT NOT NULL,
  stream_key TEXT NOT NULL,
  filter_version INTEGER NOT NULL CHECK (filter_version > 0),
  epoch TEXT NOT NULL,
  applied_seq INTEGER NOT NULL CHECK (applied_seq >= 0),
  snapshot_uid TEXT,
  confirmed_ms INTEGER,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, installation_uid, stream_key, filter_version)
)
''',
    'CREATE INDEX ix_replica_checkpoints_1 ON syn_replica_checkpoints (branch_id, stream_key, applied_seq)',
    '''
CREATE TABLE syn_replica_commands (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  installation_uid TEXT NOT NULL,
  local_seq INTEGER NOT NULL CHECK (local_seq > 0),
  aggregate_kind TEXT NOT NULL,
  aggregate_uid TEXT NOT NULL,
  base_revision INTEGER NOT NULL CHECK (base_revision >= 0),
  actor_uid TEXT NOT NULL,
  policy_revision TEXT NOT NULL,
  function_key TEXT NOT NULL,
  command_body TEXT NOT NULL,
  request_hash TEXT NOT NULL,
  state TEXT NOT NULL,
  next_attempt_ms INTEGER,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, installation_uid, local_seq)
)
''',
    'CREATE INDEX ix_replica_commands_1 ON syn_replica_commands (branch_id, state, next_attempt_ms)',
    'CREATE INDEX ix_replica_commands_2 ON syn_replica_commands (branch_id, aggregate_kind, aggregate_uid)',
    '''
CREATE TABLE sys_policy_leases (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  installation_uid TEXT NOT NULL,
  actor_uid TEXT NOT NULL,
  purpose TEXT NOT NULL,
  policy_revision TEXT NOT NULL,
  issued_ms INTEGER NOT NULL,
  expires_ms INTEGER NOT NULL,
  verified_server_ms INTEGER NOT NULL,
  key_id TEXT NOT NULL,
  signed_envelope TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, installation_uid, actor_uid, purpose),
  CHECK (expires_ms > issued_ms)
)
''',
    'CREATE INDEX ix_policy_leases_1 ON sys_policy_leases (branch_id, expires_ms)',
    '''
CREATE TABLE fin_standalone_settlements (
  branch_id INTEGER NOT NULL,
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  source_kind TEXT NOT NULL,
  source_uid TEXT NOT NULL,
  leg_no INTEGER NOT NULL CHECK (leg_no > 0),
  party_uid TEXT,
  user_uid TEXT,
  method TEXT NOT NULL,
  direction TEXT NOT NULL,
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
  state TEXT NOT NULL,
  reference_code TEXT,
  confirmed_ms INTEGER,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  FOREIGN KEY (branch_id) REFERENCES org_branches(branch_id),
  UNIQUE (branch_id, source_kind, source_uid, leg_no),
  FOREIGN KEY (party_uid) REFERENCES mst_parties(party_uid),
  FOREIGN KEY (user_uid) REFERENCES org_users(user_uid),
  CHECK (direction IN ('IN','OUT')),
  CHECK (state IN ('PENDING','CONFIRMED','FAILED','VOID'))
)
''',
    'CREATE INDEX ix_fin_standalone_settlements_1 ON fin_standalone_settlements (branch_id, state, confirmed_ms)',
    'CREATE INDEX ix_fin_standalone_settlements_2 ON fin_standalone_settlements (branch_id, party_uid, confirmed_ms)',
  ];

  static Future<void> refreshDirtyTriggers(Database db) async {
    for (final table in _tables) {
      await db.execute('DROP TRIGGER IF EXISTS trg_${table.name}_dirty');
      await db.execute(table.trackUpdateSql);
    }
  }

  static String recordUidColumnFor(String table) {
    return primaryKeyFor(table).replaceFirst(RegExp(r'_id$'), '_uid');
  }

  // The verified activation identity is embedded in capture triggers on open.
  // SQL literals are escaped; no credentials or database keys are persisted.
  static Future<void> installSyncCaptureTriggers(
    Database db, {
    required int deviceId,
    required String branchUid,
  }) async {
    if (deviceId <= 0 || branchUid.trim().isEmpty) {
      throw ArgumentError('Verified device ID and branch UID required');
    }
    final deviceSql = "'${deviceId.toString()}'";
    final branchSql = "'${branchUid.replaceAll("'", "''")}'";
    await db.transaction((txn) async {
      await txn.execute(
        'CREATE INDEX IF NOT EXISTS idx_queue_device_health '
        'ON syn_queue(branch_uid,device_uid,direction,status,created_at)',
      );
      for (final table in _tables) {
        // These two tables are Hosting-owned catalog caches. Refresh their
        // guards on existing installations without changing schema version.
        if (table.name == 'app_modules' || table.name == 'app_features') {
          await txn.execute(
            'DROP TRIGGER IF EXISTS trg_${table.name}_no_delete',
          );
          await txn.execute(table.preventHardDeleteSql);
        }
        await txn.execute(
          'DROP TRIGGER IF EXISTS trg_${table.name}_sync_insert',
        );
        await txn.execute(
          'DROP TRIGGER IF EXISTS trg_${table.name}_sync_update',
        );
        if (!SyncPolicy.capturesLegacyTable(table.name)) continue;
        await txn.execute(table.syncInsertSql(deviceSql, branchSql));
        await txn.execute(table.syncUpdateSql(deviceSql, branchSql));
        // v2 records written before the outbox existed need initial snapshots.
        await txn.execute(table.syncBackfillSql(deviceSql, branchSql));
      }
    });
  }


  // புதிய database உருவான முதல் version-ல் மட்டும் create செய்யவும்.
  // sqflite onCreate callback ஒரு transaction-ல் இயங்குகிறது.
  static Future<void> create(Database db) async {
    await createLegacySchema(db);
    await createVersion6Foundations(db);
    await createVersion8Notifications(db);
    await createVersion9NativeNotifications(db);
    await createVersion10CustomerPrices(db);
    await createVersion11RegionalNames(db);
  }

  static Future<void> createVersion11RegionalNames(Database db) async {
    for (final table in ['pos_sale_lines', 'pos_purchase_lines']) {
      final cols = await db.rawQuery('PRAGMA table_info($table)');
      if (!cols.any((c) => c['name'] == 'regional_names_snapshot_json')) {
        await db.execute('ALTER TABLE $table ADD COLUMN regional_names_snapshot_json TEXT');
      }
    }

    final purchaseColumns = await db.rawQuery('PRAGMA table_info(pos_purchase_lines)');
    if (!purchaseColumns.any((c) => c['name'] == 'item_name_snapshot')) {
      await db.execute('ALTER TABLE pos_purchase_lines ADD COLUMN item_name_snapshot TEXT');
    }
    await db.execute("""
CREATE TABLE IF NOT EXISTS mst_regional_names (
  tenant_uid TEXT NOT NULL,
  branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id),
  record_uid TEXT NOT NULL CHECK(length(record_uid) BETWEEN 1 AND 128),
  entity_type TEXT NOT NULL,
  entity_uid TEXT NOT NULL,
  name_field TEXT NOT NULL DEFAULT 'name',
  name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 180),
  regional_name TEXT NOT NULL CHECK(length(regional_name) BETWEEN 1 AND 180),
  regional_language TEXT NOT NULL,
  source_name_hash TEXT NOT NULL CHECK(length(source_name_hash)=64),
  translation_origin TEXT NOT NULL CHECK(translation_origin IN ('MANUAL','AUTO')),
  actor_uid TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK(record_version>0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  sync_status TEXT NOT NULL DEFAULT 'NOT_SYNCED' CHECK(sync_status IN ('NOT_SYNCED','SYNCED')),
  row_version INTEGER NOT NULL DEFAULT 1,
  last_updated INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(branch_id,record_uid),
  UNIQUE(tenant_uid,branch_id,entity_type,entity_uid,name_field,regional_language)
)
""");
    await db.execute('CREATE INDEX IF NOT EXISTS idx_regional_names_lookup '
      'ON mst_regional_names(tenant_uid,branch_id,entity_type,entity_uid,regional_language)');
    await db.execute("CREATE TRIGGER IF NOT EXISTS trg_regional_names_no_delete "
      "BEFORE DELETE ON mst_regional_names BEGIN "
      "SELECT RAISE(ABORT,'Regional names require soft delete'); END");
  }

  static Future<void> createVersion10CustomerPrices(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(pos_sale_lines)');
    if (!columns.any((c) => c['name'] == 'customer_price_override')) {
      await db.execute(
        'ALTER TABLE pos_sale_lines ADD COLUMN '
        'customer_price_override INTEGER NOT NULL DEFAULT 0 '
        'CHECK (customer_price_override IN (0,1))',
      );
    }
    if (!columns.any((c) => c['name'] == 'customer_price_version')) {
      await db.execute(
        'ALTER TABLE pos_sale_lines ADD COLUMN '
        'customer_price_version INTEGER NOT NULL DEFAULT 0 CHECK (customer_price_version >= 0)',
      );
    }
    await db.execute('''
CREATE TABLE IF NOT EXISTS mst_customer_item_prices (
  branch_id INTEGER NOT NULL REFERENCES org_branches(branch_id),
  record_uid TEXT NOT NULL CHECK (length(record_uid) BETWEEN 1 AND 128),
  party_uid TEXT NOT NULL REFERENCES mst_parties(party_uid),
  item_uid TEXT NOT NULL REFERENCES mst_items(item_uid),
  unit_price_paise INTEGER NOT NULL CHECK (unit_price_paise > 0),
  source_sale_uid TEXT NOT NULL REFERENCES pos_sales(sale_uid),
  actor_uid TEXT NOT NULL,
  record_version INTEGER NOT NULL DEFAULT 1 CHECK (record_version > 0),
  modified_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  PRIMARY KEY (branch_id, record_uid),
  UNIQUE (branch_id, party_uid, item_uid)
)
''');
    await db.execute(
      "CREATE TRIGGER IF NOT EXISTS trg_customer_item_prices_no_delete "
      "BEFORE DELETE ON mst_customer_item_prices BEGIN "
      "SELECT RAISE(ABORT,'Customer prices require soft delete'); END",
    );
  }

  // Local-only, no sync capture triggers.
  static Future<void> createVersion8Notifications(Database db) async {
    await db.execute("""
CREATE TABLE IF NOT EXISTS sys_notifications (
 notification_uid TEXT PRIMARY KEY, tenant_uid TEXT NOT NULL, branch_uid TEXT NOT NULL,
 source_key TEXT NOT NULL, event_key TEXT NOT NULL, title TEXT NOT NULL, message TEXT NOT NULL,
 priority TEXT NOT NULL CHECK(priority IN ('info','success','warning','critical')),
 target_json TEXT NOT NULL, delivery_type TEXT NOT NULL CHECK(delivery_type IN ('inApp','popup','system')),
 action_key TEXT, payload_json TEXT NOT NULL, scheduled_at_ms INTEGER NOT NULL,
 expires_at_ms INTEGER, created_at_ms INTEGER NOT NULL,
 is_dismissible INTEGER NOT NULL CHECK(is_dismissible IN (0,1)), cancelled_at_ms INTEGER,
 UNIQUE(tenant_uid,branch_uid,source_key,event_key)
)
""");
    await db.execute("""
CREATE TABLE IF NOT EXISTS sys_notification_receipts (
 receipt_uid TEXT PRIMARY KEY,
 notification_uid TEXT NOT NULL REFERENCES sys_notifications(notification_uid) ON DELETE CASCADE,
 user_uid TEXT NOT NULL, device_uid TEXT NOT NULL, delivered_at_ms INTEGER,
 read_at_ms INTEGER, dismissed_at_ms INTEGER, action_at_ms INTEGER,
 UNIQUE(notification_uid,user_uid,device_uid)
)
""");
    await db.execute('CREATE INDEX IF NOT EXISTS ix_notifications_due ON sys_notifications(tenant_uid,branch_uid,scheduled_at_ms,expires_at_ms)');
    await db.execute('CREATE INDEX IF NOT EXISTS ix_notification_receipts_recipient ON sys_notification_receipts(user_uid,device_uid,notification_uid)');
  }

  // Native dispatch metadata is local to the recipient; no business capture.
  static Future<void> createVersion9NativeNotifications(Database db) async {
    final columns = (await db.rawQuery('PRAGMA table_info(sys_notification_receipts)'))
        .map((row) => row['name']).toSet();
    for (final column in const <String, String>{
      'native_id': 'INTEGER',
      'native_token': 'TEXT',
      'native_status': "TEXT NOT NULL DEFAULT 'none'",
      'native_settings': 'TEXT',
    }.entries) {
      if (!columns.contains(column.key)) {
        await db.execute('ALTER TABLE sys_notification_receipts ADD COLUMN ${column.key} ${column.value}');
      }
    }
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS ux_notification_native_id ON sys_notification_receipts(native_id)');
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS ux_notification_native_token ON sys_notification_receipts(native_token)');
  }

  static Future<void> createLegacySchema(Database db) async {
    // FK enforcement தனியாக app_database.dart onConfigure-ல் ON செய்யப்படும்.
    for (final table in _tables) {
      await db.execute(table.createSql);
    }
    await createSyncQueue(db);
    await createSystemDevices(db);
    for (final table in _tables) {
      for (final index in table.indexes) {
        await db.execute(index);
      }
      await db.execute(table.pendingIndexSql);
      await db.execute(table.trackUpdateSql);
      await db.execute(table.preventHardDeleteSql);
    }

    // Dashboard totals-க்கு முழு bill rows UI-க்கு load செய்ய வேண்டாம்.
    // UTC calendar aggregation வேண்டுமென்றால் future period-aware query பயன்படு.
    await db.execute(
      "CREATE VIEW IF NOT EXISTS vw_sales_posted_summary AS "
      "SELECT branch_id, COUNT(*) AS posted_bill_count, "
      "COALESCE(SUM(total_paise),0) AS posted_sales_paise "
      "FROM pos_sales WHERE status='POSTED' AND deleted_at_ms IS NULL "
      "GROUP BY branch_id",
    );
    // Movement ledger-லிருந்து மட்டும் stock balance; item table-ல்
    // redundant stock quantity update செய்ய வேண்டாம்.
    await db.execute(
      "CREATE VIEW IF NOT EXISTS vw_branch_stock_balance AS "
      "SELECT branch_id, item_id, SUM(qty_delta_milli) AS balance_milli "
      "FROM inv_stock_movements WHERE deleted_at_ms IS NULL "
      "GROUP BY branch_id, item_id",
    );
  }
}

class _TableSpec {
  const _TableSpec({
    required this.name,
    required this.primaryKey,
    required this.columns,
    this.constraints = const <String>[],
    this.indexes = const <String>[],
  });

  final String name;
  final String primaryKey;
  final List<String> columns;
  final List<String> constraints;
  final List<String> indexes;

  // Common sync columns ஒரு இடத்தில்; எந்த table-யும் மறக்க முடியாது.
  static const _utcMilliseconds =
      "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";
  static const _commonColumns = <String>[
    "last_updated INTEGER NOT NULL DEFAULT "
        "(CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER))",
    "sync_status TEXT NOT NULL DEFAULT 'NOT_SYNCED' "
        "CHECK (sync_status IN ('NOT_SYNCED','SYNCED'))",
    "row_version INTEGER NOT NULL DEFAULT 1 CHECK (row_version >= 1)",
    "deleted_at_ms INTEGER",
  ];

  String get createSql =>
      'CREATE TABLE IF NOT EXISTS $name (\n  ${[...columns, ..._commonColumns, ...constraints].join(',\n  ')}\n)';

  // Metadata acknowledgement (sync_status only) ஒரு business change அல்ல.
  // PK stable; பிற columns மற்றும் deleted_at_ms அனைத்தையும் track செய்.
  List<String> get trackedColumns => [
    ...columns.map((c) => c.split(' ').first).where((c) => c != primaryKey),
    'deleted_at_ms',
  ];

  String get pendingIndexSql =>
      'CREATE INDEX IF NOT EXISTS idx_${name}_pending ON $name (sync_status,last_updated)';

  // விலை/பெயர்/quantity/metadata-வில் சிறிய மாற்றம் செய்தாலும் auto DIRTY.
  // AFTER UPDATE OF business fields: sync_status மட்டும் ACK செய்தால்
  // இது trigger ஆகாது; recursively loop செய்யும் வாய்ப்பும் இல்லை.
  String get trackUpdateSql {
    final fields = trackedColumns;
    final changed = fields
        .map((column) => 'OLD.$column IS NOT NEW.$column')
        .join(' OR ');
    return 'CREATE TRIGGER IF NOT EXISTS trg_${name}_dirty '
        'AFTER UPDATE OF ${fields.join(', ')} ON $name '
        'FOR EACH ROW WHEN ($changed) AND NOT EXISTS ('
        "SELECT 1 FROM syn_queue WHERE direction='PULL' "
        "AND status='APPLYING') BEGIN "
        'UPDATE $name SET '
        "sync_status = 'NOT_SYNCED', "
        'row_version = OLD.row_version + 1, '
        'last_updated = MAX($_utcMilliseconds, OLD.last_updated + 1) '
        'WHERE $primaryKey = NEW.$primaryKey; '
        'END';
  }


  // Automatic per-row INSERT/UPDATE capture. A multi-column edit is one event.
  String snapshotJsonSql(String alias) {
    final fields = trackedColumns;
    return "json_object(${fields.expand((column) => ["'$column'", '$alias.$column']).join(', ')})";
  }

  String syncInsertSql(String deviceSql, String branchSql) {
    final uidField = primaryKey.replaceFirst(RegExp(r'_id$'), '_uid');
    return 'CREATE TRIGGER trg_${name}_sync_insert '
        'AFTER INSERT ON $name FOR EACH ROW '
        'WHEN NOT EXISTS (SELECT 1 FROM syn_queue '
        "WHERE direction='PULL' AND status='APPLYING') "
        'BEGIN INSERT INTO syn_queue '
        '(event_uid,direction,table_name,record_uid,changes_json,'
        'device_uid,branch_uid,created_at,status) VALUES '
        '(lower(hex(randomblob(16))),'
        "'PUSH','$name',NEW.$uidField,"
        "json_object('op','INSERT','new',${snapshotJsonSql('NEW')}),"
        "$deviceSql,$branchSql,$_utcMilliseconds,'PENDING'); END";
  }

  String syncUpdateSql(String deviceSql, String branchSql) {
    final uidField = primaryKey.replaceFirst(RegExp(r'_id$'), '_uid');
    final fields = trackedColumns;
    final changed = fields
        .map((column) => 'OLD.$column IS NOT NEW.$column')
        .join(' OR ');
    return 'CREATE TRIGGER trg_${name}_sync_update '
        'AFTER UPDATE OF ${fields.join(', ')} ON $name FOR EACH ROW '
        'WHEN ($changed) AND NOT EXISTS (SELECT 1 FROM syn_queue '
        "WHERE direction='PULL' AND status='APPLYING') "
        'BEGIN INSERT INTO syn_queue '
        '(event_uid,direction,table_name,record_uid,changes_json,'
        'device_uid,branch_uid,created_at,status) VALUES '
        '(lower(hex(randomblob(16))),'
        "'PUSH','$name',NEW.$uidField,"
        "json_object('op','UPDATE','old',${snapshotJsonSql('OLD')},"
        "'new',${snapshotJsonSql('NEW')}),"
        "$deviceSql,$branchSql,$_utcMilliseconds,'PENDING'); END";
  }

  String syncBackfillSql(String deviceSql, String branchSql) {
    final uidField = primaryKey.replaceFirst(RegExp(r'_id$'), '_uid');
    return 'INSERT INTO syn_queue '
        '(event_uid,direction,table_name,record_uid,changes_json,'
        'device_uid,branch_uid,created_at,status) '
        'SELECT lower(hex(randomblob(16))),'
        "'PUSH','$name',t.$uidField,"
        "json_object('op','INSERT','new',${snapshotJsonSql('t')}),"
        "$deviceSql,$branchSql,$_utcMilliseconds,'PENDING' "
        'FROM $name AS t WHERE t.sync_status = '
        "'NOT_SYNCED' AND NOT EXISTS (SELECT 1 FROM syn_queue AS q "
        "WHERE q.table_name='$name' AND q.record_uid=t.$uidField "
        "AND q.direction='PUSH') "
        'AND NOT EXISTS (SELECT 1 FROM syn_replica_commands AS c '
        'WHERE c.aggregate_uid=t.$uidField '
        "OR c.command_body LIKE '%' || t.$uidField || '%') "
        'AND NOT EXISTS (SELECT 1 FROM syn_replica_identity AS i '
        'WHERE i.entity_uid=t.$uidField)';
  }

  // Business records require soft deletion. Only the two Hosting-owned
  // catalog caches may be pruned during their scoped PULL transaction.
  String get preventHardDeleteSql {
    final catalog = name == 'app_modules' || name == 'app_features';
    final scope = name == 'app_features'
        ? ' AND (OLD.branch_id IS NULL OR EXISTS ('
              'SELECT 1 FROM org_branches b WHERE b.branch_id=OLD.branch_id '
              'AND b.branch_uid=q.branch_uid))'
        : '';
    final guard = catalog
        ? "WHEN NOT EXISTS (SELECT 1 FROM syn_queue q WHERE q.direction='PULL' "
              "AND q.status='APPLYING' AND q.table_name='app_modules'$scope) "
        : '';
    return 'CREATE TRIGGER IF NOT EXISTS trg_${name}_no_delete '
        'BEFORE DELETE ON $name FOR EACH ROW ${guard}BEGIN '
        "SELECT RAISE(ABORT, 'Hard delete not allowed; use deleted_at_ms'); "
        'END';
  }
}
