import '../../core/common/regional_name_service.dart';
import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/sync/business_transaction/business_transaction_engine.dart';
import '../../core/common/sync/sync_policy.dart';
import '../../core/database/app_database.dart';
import '../administration/data_import_service.dart';
import '../inventory/inventory_service.dart';

/// All 27 canonical `sales.*` function keys enforced strictly (including on Primary Owner).
abstract final class SalesFunctionKeys {
  // 1. Overview (6)
  static const overviewOpen = 'sales.overview.open';
  static const overviewTodayPostedSales = 'sales.overview.today_posted_sales';
  static const overviewTodayPostedBillCount =
      'sales.overview.today_posted_bill_count';
  static const overviewRecentUnpaidAmount =
      'sales.overview.recent_unpaid_amount';
  static const overviewAccuratePeriodTotals =
      'sales.overview.accurate_period_totals';
  static const paymentsList = 'sales.overview.payment_method_summary_link';

  // 2. Billing (7)
  static const billingOpen = 'sales.billing.open';
  static const billingAddCartItem = 'sales.billing.add_cart_item';
  static const billingSelectCustomer = 'sales.billing.select_existing_customer';
  static const billingDiscount = 'sales.billing.apply_bill_discount';
  static const billingCheckoutCash = 'sales.billing.checkout_cash';
  static const billingCreateCreditBill = 'sales.billing.create_credit_bill';
  static const billingCreate = 'sales.billing.post_bill';

  // 3. Quotation (2)
  static const quotationsList = 'sales.quotation.create_quotation';
  static const quotationsCreate = 'sales.quotation.create_quotation';
  static const quotationsConvert =
      'sales.quotation.convert_proforma_to_invoice';

  // 4. Hold & Recurring (2)
  static const billingHold = 'sales.hold.resume_held_bill';
  static const holdList = 'sales.hold.resume_held_bill';
  static const holdVoid = 'sales.hold.resume_held_bill';
  static const recurringManage = 'sales.hold.create_recurring_schedule';

  // 5. History (5)
  static const historyList = 'sales.history.preserve_invoice_snapshot';
  static const historyCustomerPurchaseHistory =
      'sales.history.customer_purchase_history';
  static const shareReceipt = 'sales.history.share_text_invoice';
  static const sharePdf = 'sales.history.share_whatsapp_pdf';
  static const historyOpenReturns = 'sales.history.open_returns_for_invoice';

  // 6. Payments (3)
  static const paymentsCollect = 'sales.payments.record_cash_collection';
  static const paymentsRecordPendingNonCash =
      'sales.payments.record_pending_non_cash';
  static const paymentsVerifyExternal =
      'sales.payments.verify_external_payment';

  // 7. Import (2)
  static const bulkImport = 'sales.import.confirm_local_history_import';
  static const importReconcilePayments =
      'sales.import.reconcile_imported_payments';

  static const all = <String>[
    overviewOpen,
    overviewTodayPostedSales,
    overviewTodayPostedBillCount,
    overviewRecentUnpaidAmount,
    overviewAccuratePeriodTotals,
    paymentsList,
    billingOpen,
    billingAddCartItem,
    billingSelectCustomer,
    billingDiscount,
    billingCheckoutCash,
    billingCreateCreditBill,
    billingCreate,
    quotationsCreate,
    quotationsConvert,
    billingHold,
    recurringManage,
    historyList,
    historyCustomerPurchaseHistory,
    shareReceipt,
    sharePdf,
    historyOpenReturns,
    paymentsCollect,
    paymentsRecordPendingNonCash,
    paymentsVerifyExternal,
    bulkImport,
    importReconcilePayments,
  ];
}

/// Money is integer paise; quantities are integer thousandths throughout.
class SalesLineInput {
  const SalesLineInput({
    required this.itemId,
    required this.qtyMilli,
    this.discountPaise = 0,
    this.taxPaise = 0,
    this.unitPricePaise,
    this.priceCustomerId,
    this.rememberCustomerPrice = false,
    this.customerPriceVersion = 0,
  });
  final int itemId;
  final int qtyMilli;
  final int discountPaise;
  final int taxPaise;
  final int? unitPricePaise;
  final int? priceCustomerId;
  final bool rememberCustomerPrice;
  final int customerPriceVersion;
}

class SalesPaymentInput {
  const SalesPaymentInput({
    required this.method,
    required this.amountPaise,
    this.referenceCode,
  });
  final String method;
  final int amountPaise;
  final String? referenceCode;
}

class SalesSnapshot {
  const SalesSnapshot({
    required this.policy,
    required this.products,
    required this.bills,
    this.categories = const [],
    this.quotations = const [],
    this.recurringSchedules = const [],
    this.customers = const [],
    this.pendingPayments = const [],
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> products;
  final List<Map<String, Object?>> bills;
  final List<Map<String, Object?>> categories;
  final List<Map<String, Object?>> quotations;
  final List<Map<String, Object?>> recurringSchedules;
  final List<Map<String, Object?>> customers;
  final List<Map<String, Object?>> pendingPayments;

  List<Map<String, Object?>> get posted =>
      bills.where((row) => row['status'] == 'POSTED').toList(growable: false);
  List<Map<String, Object?>> get drafts =>
      bills.where((row) => row['status'] == 'DRAFT').toList(growable: false);

  int get todayCount => posted
      .where(
        (row) =>
            SalesService.integer(row['posted_at_ms']) >=
            SalesService.istTodayStartMs,
      )
      .length;
  int get todayTotal => posted
      .where(
        (row) =>
            SalesService.integer(row['posted_at_ms']) >=
            SalesService.istTodayStartMs,
      )
      .fold(
        0,
        (int value, row) => value + SalesService.integer(row['total_paise']),
      );
  int get outstanding => posted.fold(
    0,
    (int value, row) =>
        value +
        (SalesService.integer(row['total_paise']) -
                SalesService.integer(row['paid_paise']))
            .clamp(0, 1 << 62)
            .toInt(),
  );
}

class SalesService {
  SalesService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'sales',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;
  final Random _random = Random.secure();

  static int integer(Object? value) =>
      value is int ? value : (value is num ? value.toInt() : 0);

  static int parsePaise(String input) {
    final value = input.trim();
    if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(value)) {
      throw const FormatException(
        'Amount must be a positive rupee value with at most 2 decimals.',
      );
    }
    final parts = value.split('.');
    return int.parse(parts[0]) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
  }

  static int parseQty(String input) => InventoryService.parseMilli(input);
  static String qty(int value) => InventoryService.quantity(value);
  static String money(int value) => InventoryService.rupees(value);
  static int lineBase(int quantityMilli, int pricePaise) =>
      (quantityMilli * pricePaise + 500) ~/ 1000;

  /// Formats a memorable display code for a bill or held draft
  /// (e.g. `BA0001` / `BB0001` for posted bills, `HA0001` / `HB0001` for held drafts),
  /// while keeping the full unique technical `sale_no` / `sale_uid` intact for sync & DB.
  static String shortBillCode(Map<String, Object?> row, {bool? draft}) {
    final isDraft =
        draft ?? ((row['status']?.toString().toUpperCase() ?? '') == 'DRAFT');
    final prefix = isDraft ? 'H' : 'B';
    final raw = '${row['sale_no'] ?? ''}'.trim();
    final tagged = ModuleFoundation.parseDeviceTaggedCode(
      raw,
      prefixes: const ['POS'],
    );
    if (tagged != null) {
      return ModuleFoundation.formatDeviceShortCode(
        prefix,
        tagged.letter,
        tagged.seq,
      );
    }
    final saleId = integer(row['sale_id']);
    if (saleId > 0) {
      if (saleId <= 9999) {
        return '$prefix${saleId.toString().padLeft(4, '0')}';
      }
      final s = saleId.toString();
      return s.length <= 5 ? s : s.substring(s.length - 5);
    }
    if (raw.isEmpty) return '${prefix}0000';
    final compact = raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (compact.length <= 5) return compact.toUpperCase();
    return '$prefix${compact.substring(compact.length - 4).toUpperCase()}';
  }

  /// Formats a memorable display code for a Quotation (`QA0001`, `QB0001`)
  /// or Proforma Invoice (`PA0001`, `PB0001`).
  static String shortDocCode(Map<String, Object?> doc) {
    final isProforma =
        (doc['step_kind']?.toString().toUpperCase() ?? '') == 'PROFORMA';
    final prefix = isProforma ? 'P' : 'Q';
    final raw = '${doc['document_no'] ?? ''}'.trim().toUpperCase();
    final tagged = RegExp('^$prefix([A-Z]{1,2})(\\d{4,})\$').firstMatch(raw);
    if (tagged != null) {
      final seq = int.tryParse(tagged.group(2)!) ?? 0;
      if (seq > 0) {
        return ModuleFoundation.formatDeviceShortCode(
          prefix,
          tagged.group(1)!,
          seq,
        );
      }
    }
    final digits = RegExp(r'(\d+)$').firstMatch(raw)?.group(1);
    if (digits != null && digits.isNotEmpty) {
      final numVal = int.tryParse(digits) ?? 0;
      if (numVal > 0 && numVal <= 9999) {
        return '$prefix${numVal.toString().padLeft(4, '0')}';
      }
      return digits.length <= 5 ? digits : digits.substring(digits.length - 5);
    }
    final id = integer(doc['step_id']);
    if (id > 0) {
      return '$prefix${(id % 10000).toString().padLeft(4, '0')}';
    }
    return '${prefix}0001';
  }

  /// Decodes a Quotation / Proforma `note` field into optional plain text +
  /// itemized product lines (backward compatible with legacy plain-text notes).
  static ({String note, List<Map<String, dynamic>> lines}) decodeQuotationNote(
    Object? raw,
  ) {
    final text = (raw?.toString() ?? '').trim();
    if (text.isEmpty) {
      return (note: '', lines: const <Map<String, dynamic>>[]);
    }
    if (text.startsWith('{')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          final rawLines = decoded['lines'];
          final lines = rawLines is List
              ? rawLines
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList(growable: false)
              : const <Map<String, dynamic>>[];
          final noteText = (decoded['note']?.toString() ?? '').trim();
          return (note: noteText, lines: lines);
        }
      } catch (_) {}
    }
    return (note: text, lines: const <Map<String, dynamic>>[]);
  }

  static int get istTodayStartMs {
    final local = DateTime.now().toUtc().add(const Duration(minutes: 330));
    return DateTime.utc(
      local.year,
      local.month,
      local.day,
    ).subtract(const Duration(minutes: 330)).millisecondsSinceEpoch;
  }

  String _uid() => List<int>.generate(
    16,
    (_) => _random.nextInt(256),
  ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();

  String _saleNumber() =>
      'POS-${DateTime.now().toUtc().microsecondsSinceEpoch}-${_uid().substring(0, 6)}';

  Future<int> _branchId(Transaction txn) async {
    final tenant = database.tenantUid;
    final branch = database.branchUid;
    final device = database.deviceId;
    if (tenant == null ||
        tenant.isEmpty ||
        branch == null ||
        branch.isEmpty ||
        device == null ||
        device <= 0) {
      throw StateError('Activate a verified branch and device before billing.');
    }
    final rows = await txn.rawQuery(
      'SELECT b.branch_id FROM org_branches b '
      'JOIN org_devices d ON d.branch_id=b.branch_id '
      'WHERE b.tenant_uid=? AND b.branch_uid=? AND b.is_active=1 '
      "AND b.deleted_at_ms IS NULL AND d.device_id=? AND d.status='active' "
      'LIMIT 1',
      [tenant, branch, device],
    );
    if (rows.length != 1) {
      throw StateError('Verified device is not active in this local branch.');
    }
    final modules = await txn.query(
      'app_modules',
      columns: ['module_id'],
      where: "module_key='sales' AND enabled=1 AND deleted_at_ms IS NULL",
      limit: 1,
    );
    if (modules.length != 1) {
      throw StateError('Sales & Billing module is disabled.');
    }
    return rows.single['branch_id'] as int;
  }

  Future<SalesSnapshot> load() async {
    final policy = await foundation.loadPolicy();
    if (policy.deviceLocked ||
        !policy.moduleEnabled ||
        policy.accessError != null) {
      return SalesSnapshot(policy: policy, products: const [], bills: const []);
    }
    return database.transaction((txn) async {
      final branchId = policy.branchId;
      final products = await txn.rawQuery(
        'SELECT i.item_id, i.item_uid, i.item_code, i.item_name, i.item_type, '
        'i.barcode, i.category_id, u.unit_code, u.decimal_precision, '
        'COALESCE(bi.selling_price_paise, 0) AS selling_price_paise, '
        'COALESCE(bi.is_available, 0) AS is_available, '
        'bi.branch_item_id, '
        'c.category_uid, c.category_code, c.name AS category_name, '
        'COALESCE(v.balance_milli, 0) AS stock_milli '
        'FROM mst_items i '
        'JOIN mst_units u ON u.unit_id=i.unit_id AND u.deleted_at_ms IS NULL '
        'LEFT JOIN mst_branch_items bi ON bi.item_id=i.item_id '
        'AND bi.branch_id=? AND bi.deleted_at_ms IS NULL '
        'LEFT JOIN mst_categories c ON c.category_id=i.category_id AND c.deleted_at_ms IS NULL '
        'LEFT JOIN vw_branch_stock_balance v ON v.item_id=i.item_id '
        'AND v.branch_id=? '
        'WHERE i.tenant_uid=? AND i.is_active=1 AND i.deleted_at_ms IS NULL '
        'ORDER BY i.item_name COLLATE NOCASE',
        [branchId, branchId, policy.tenantUid],
      );
      final categories = await txn.rawQuery(
        'SELECT c.category_id, c.category_uid, c.category_code, c.name, '
        'c.parent_category_id, c.sort_order '
        'FROM mst_categories c '
        'WHERE c.tenant_uid=? AND c.is_active=1 AND c.deleted_at_ms IS NULL '
        'ORDER BY c.sort_order ASC, c.name COLLATE NOCASE',
        [policy.tenantUid],
      );
      final bills = await txn.rawQuery(
        'SELECT s.sale_id, s.sale_uid, s.sale_no, s.customer_id, s.status, '
        's.created_at_ms, s.posted_at_ms, s.total_paise, s.sub_total_paise, '
        's.discount_paise, s.tax_paise, '
        '(SELECT mp.party_name FROM mst_parties mp WHERE mp.party_id=s.customer_id) AS customer_name, '
        '(SELECT COALESCE(SUM(p.amount_paise),0) FROM fin_payments p '
        "WHERE p.sale_id=s.sale_id AND p.payment_status='CONFIRMED' "
        "AND p.direction='IN' AND p.deleted_at_ms IS NULL) AS paid_paise, "
        '(SELECT COALESCE(SUM(p.amount_paise),0) FROM fin_payments p '
        "WHERE p.sale_id=s.sale_id AND p.payment_status='PENDING' "
        "AND p.direction='IN' AND p.deleted_at_ms IS NULL) AS pending_paise "
        'FROM pos_sales s '
        'WHERE s.branch_id=? AND s.deleted_at_ms IS NULL '
        "AND s.status IN ('DRAFT','POSTED') "
        'ORDER BY s.created_at_ms DESC LIMIT 500',
        [branchId],
      );
      final pendingPayments = await txn.rawQuery(
        'SELECT p.payment_id, p.payment_uid, p.sale_id, p.method, '
        'p.amount_paise, p.reference_code, p.occurred_at_ms, '
        's.sale_no, s.total_paise, '
        '(SELECT mp.party_name FROM mst_parties mp WHERE mp.party_id=s.customer_id) AS customer_name '
        'FROM fin_payments p '
        'JOIN pos_sales s ON s.sale_id=p.sale_id AND s.deleted_at_ms IS NULL '
        "WHERE p.branch_id=? AND p.direction='IN' AND p.payment_status='PENDING' "
        'AND p.deleted_at_ms IS NULL '
        'ORDER BY p.occurred_at_ms DESC LIMIT 200',
        [branchId],
      );
      final quotations = await txn.query(
        'ops_document_steps',
        where: "branch_id=? AND step_kind IN ('QUOTATION','PROFORMA') AND deleted_at_ms IS NULL",
        whereArgs: [branchId],
        orderBy: 'occurred_at_ms DESC',
        limit: 100,
      );
      final recurringSchedules = await txn.query(
        'ops_schedules',
        where: "branch_id=? AND source_kind='SALES_RECURRING' AND deleted_at_ms IS NULL",
        whereArgs: [branchId],
        orderBy: 'next_due_ms ASC',
        limit: 100,
      );
      final customerRows = await txn.query(
        'mst_parties',
        columns: ['party_id', 'party_uid', 'party_name', 'phone'],
        where:
            "tenant_uid=? AND party_type IN ('CUSTOMER','BOTH') "
            'AND (branch_id IS NULL OR branch_id=?) AND is_active=1 '
            'AND deleted_at_ms IS NULL',
        whereArgs: [policy.tenantUid, branchId],
        orderBy: 'party_name COLLATE NOCASE',
        limit: 200,
      );
      return SalesSnapshot(
        policy: policy,
        products: products,
        bills: bills,
        categories: categories,
        quotations: quotations,
        recurringSchedules: recurringSchedules,
        customers: customerRows,
        pendingPayments: pendingPayments,
      );
    });
  }

  Future<List<Map<String, Object?>>> customers() =>
      database.transaction((txn) async {
        final branchId = await _branchId(txn);
        return txn.query(
          'mst_parties',
          columns: ['party_id', 'party_uid', 'party_name', 'phone'],
          where:
              "tenant_uid=? AND party_type IN ('CUSTOMER','BOTH') "
              'AND (branch_id IS NULL OR branch_id=?) AND is_active=1 '
              'AND deleted_at_ms IS NULL',
          whereArgs: [database.tenantUid, branchId],
          orderBy: 'party_name COLLATE NOCASE',
          limit: 200,
        );
      });

  Future<void> authorizeOutput(String key) async {
    final policy = await foundation.loadPolicy();
    if (!policy.can(key)) throw StateError('Permission denied for $key');
  }

  /// Saved rates are scoped by active branch and stable customer/product UIDs.
  /// Reading a rate never needs Hosting or changes the product master price.
  Future<Map<int, ({int pricePaise, int version})>> customerPrices(
    int customerId,
  ) => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    if (!p.can(SalesFunctionKeys.billingOpen) ||
        !p.can(SalesFunctionKeys.billingSelectCustomer)) {
      throw StateError('Selecting a customer on bills is not enabled.');
    }
    final customer = await _customerRecord(txn, customerId, p.branchId);
    if (customer == null) throw StateError('Select an existing customer.');
    final rows = await txn.rawQuery(
      '''SELECT i.item_id,cp.record_version,
          CASE WHEN cp.deleted_at_ms IS NULL THEN cp.unit_price_paise ELSE bi.selling_price_paise END AS unit_price_paise
          FROM mst_customer_item_prices cp JOIN mst_items i ON i.item_uid=cp.item_uid AND i.tenant_uid=?
          JOIN mst_branch_items bi ON bi.item_id=i.item_id AND bi.branch_id=cp.branch_id AND bi.deleted_at_ms IS NULL
          WHERE cp.branch_id=? AND cp.party_uid=? AND i.deleted_at_ms IS NULL''',
      [p.tenantUid, p.branchId, customer['party_uid']],
    );
    return {
      for (final r in rows)
        r['item_id'] as int: (
          pricePaise: r['unit_price_paise'] as int,
          version: r['record_version'] as int,
        ),
    };
  });

  Future<({Map<String, Object?> sale, List<Map<String, Object?>> lines})>
  invoiceForOutput(int saleId, String key) => database.transaction((txn) async {
    final policy = await foundation.loadPolicyInTransaction(txn);
    if (!policy.can(key)) throw StateError('Permission denied for $key');
    final sale = await _sale(txn, saleId, policy.branchId);
    if (sale['status'] != 'POSTED') {
      throw StateError('Only posted invoices can be issued');
    }
    final lines = await txn.query(
      'pos_sale_lines',
      where: 'sale_id=? AND deleted_at_ms IS NULL',
      whereArgs: [saleId],
      orderBy: 'line_no',
    );
    return (sale: sale, lines: lines);
  });

  Future<List<Map<String, Object?>>> billLines(int saleId) =>
      database.transaction((txn) async {
        final branchId = await _branchId(txn);
        await _sale(txn, saleId, branchId);
        return txn.query(
          'pos_sale_lines',
          where: 'sale_id=? AND deleted_at_ms IS NULL',
          whereArgs: [saleId],
          orderBy: 'line_no',
        );
      });

  Future<List<Map<String, Object?>>> billPayments(int saleId) =>
      database.transaction((txn) async {
        final branchId = await _branchId(txn);
        await _sale(txn, saleId, branchId);
        return txn.query(
          'fin_payments',
          where: 'sale_id=? AND deleted_at_ms IS NULL',
          whereArgs: [saleId],
          orderBy: 'occurred_at_ms DESC',
        );
      });

  Future<Map<String, Object?>> _sale(
    Transaction txn,
    int saleId,
    int branchId,
  ) async {
    final rows = await txn.query(
      'pos_sales',
      where: 'sale_id=? AND branch_id=? AND deleted_at_ms IS NULL',
      whereArgs: [saleId, branchId],
      limit: 1,
    );
    if (rows.length != 1) throw StateError('Bill not found in your branch.');
    return rows.single;
  }

  Future<Map<String, Object?>?> _customerRecord(
    Transaction txn,
    int? id,
    int branchId,
  ) async {
    if (id == null) return null;
    final rows = await txn.query(
      'mst_parties',
      columns: ['party_id', 'party_uid', 'party_name', 'branch_id'],
      where:
          "party_id=? AND tenant_uid=? AND party_type IN ('CUSTOMER','BOTH') "
          'AND (branch_id IS NULL OR branch_id=?) AND is_active=1 '
          'AND deleted_at_ms IS NULL',
      whereArgs: [id, database.tenantUid, branchId],
      limit: 1,
    );
    if (rows.length != 1) {
      throw StateError('Customer is not valid for this branch.');
    }
    return rows.single;
  }

  Future<int?> _activeCashSessionId(Transaction txn, int branchId) async {
    final sessions = await txn.query(
      'fin_cash_sessions',
      columns: ['cash_session_id', 'cash_session_uid'],
      where: "branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
      whereArgs: [branchId],
      orderBy: 'opened_at_ms DESC',
      limit: 1,
    );
    if (sessions.isEmpty) return null;
    final session = sessions.single;
    final frozen = await txn.query(
      'ops_work_items',
      columns: ['record_uid'],
      where:
          "branch_id=? AND source_kind='CASH_SESSION' AND source_uid=? "
          "AND action_code='CLOSE_COUNT' AND state='REQUESTED' AND deleted_at_ms IS NULL",
      whereArgs: [branchId, session['cash_session_uid']],
      limit: 1,
    );
    if (frozen.isNotEmpty) {
      throw StateError(
        'Active cash register is frozen for blind closing count. Complete reconciliation in Cash module first.',
      );
    }
    return session['cash_session_id'] as int;
  }

  Future<void> _applyPaymentToSaleReceivable(
    Transaction txn, {
    required int branchId,
    required String saleUid,
    required String paymentUid,
    required int amountPaise,
    required int effectiveMs,
  }) async {
    final obligations = await txn.query(
      'crd_obligations',
      where:
          "branch_id=? AND side='RECEIVABLE' AND source_kind='SALE' "
          'AND source_uid=? AND deleted_at_ms IS NULL',
      whereArgs: [branchId, saleUid],
      limit: 1,
    );
    if (obligations.isEmpty) return;
    final ob = obligations.single;
    final obUid = '${ob['record_uid']}';
    final alreadyApplied = integer(
      (await txn.rawQuery(
        "SELECT COALESCE(SUM(CASE direction WHEN 'APPLY' THEN amount_paise ELSE -amount_paise END),0) AS n "
        'FROM crd_allocations WHERE branch_id=? AND obligation_uid=? AND deleted_at_ms IS NULL',
        [branchId, obUid],
      )).single['n'],
    );
    final principal = integer(ob['principal_paise']);
    final openBefore = (principal - alreadyApplied).clamp(0, principal);
    final applyAmount = amountPaise < openBefore ? amountPaise : openBefore;
    if (applyAmount <= 0) return;
    await txn.insert('crd_allocations', {
      'branch_id': branchId,
      'record_uid': _uid(),
      'obligation_uid': obUid,
      'evidence_kind': 'PAYMENT',
      'evidence_uid': paymentUid,
      'leg_no': 1,
      'amount_paise': applyAmount,
      'direction': 'APPLY',
      'effective_ms': effectiveMs,
      'record_version': 1,
      'modified_at_ms': effectiveMs,
    });
    final nextState = (alreadyApplied + applyAmount) >= principal
        ? 'SETTLED'
        : 'PARTIAL';
    await txn.update(
      'crd_obligations',
      {
        'state': nextState,
        'record_version': integer(ob['record_version']) + 1,
        'modified_at_ms': effectiveMs,
      },
      where: 'branch_id=? AND record_uid=?',
      whereArgs: [branchId, obUid],
    );
  }

  Future<int> saveBill({
    required List<SalesLineInput> lines,
    required bool post,
    List<SalesPaymentInput> payments = const [],
    int? draftSaleId,
    int? customerId,
  }) async {
    if (lines.isEmpty || lines.length > 500) {
      throw StateError('A bill must contain 1–500 lines.');
    }
    if (!post && payments.isNotEmpty) {
      throw StateError('Hold bills cannot collect payment.');
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    var targetSaleUid = _uid();
    var targetSaleNo = '';
    final db = await database.open();
    if (draftSaleId != null) {
      final existingDraft = await db.query(
        'pos_sales',
        columns: ['sale_uid', 'sale_no'],
        where: 'sale_id=? AND deleted_at_ms IS NULL',
        whereArgs: [draftSaleId],
        limit: 1,
      );
      if (existingDraft.length == 1) {
        final uid = '${existingDraft.single['sale_uid'] ?? ''}'.trim();
        final no = '${existingDraft.single['sale_no'] ?? ''}'.trim();
        if (uid.isNotEmpty) targetSaleUid = uid;
        if (no.isNotEmpty) targetSaleNo = no;
      }
    }
    if (targetSaleNo.isEmpty) {
      try {
        final branchId = await database.transaction(_branchId);
        targetSaleNo = await foundation.nextDeviceUniqueNumber(
          db,
          table: 'pos_sales',
          column: 'sale_no',
          prefix: 'POS',
          branchId: branchId,
        );
      } catch (_) {
        targetSaleNo = _saleNumber();
      }
    }
    final key = post
        ? SalesFunctionKeys.billingCreate
        : SalesFunctionKeys.billingHold;
    String? createdTermUid;

    final savedSaleId = await foundation.commitEnvelope<int>(
      canonicalKey: key,
      domain: 'sales_document',
      aggregateUid: targetSaleUid,
      auditAction: post ? 'POST_SALE_BILL' : 'HOLD_SALE_DRAFT',
      captureLocal: (txn, p) async => [
        if (createdTermUid != null)
          ...await _captureSource(txn, p, 'mst_party_terms', createdTermUid!),
        ...await _captureSaleGraph(txn, p, saleUid: targetSaleUid),
      ],
      commandBody: {
        'action': post ? 'post' : 'upsert',
        'fields': {
          'table': 'pos_sales',
          'uid_col': 'sale_uid',
          'uid_val': targetSaleUid,
          'row': {
            'sale_uid': targetSaleUid,
            'sale_no': targetSaleNo,
            'status': post ? 'POSTED' : 'DRAFT',
            'created_at_ms': now,
            'posted_at_ms': post ? now : null,
            'modified_at_ms': now,
          },
        },
      },
      writeLocal: (txn, policy) async {
        final branchId = policy.branchId;
        if (!policy.can(SalesFunctionKeys.billingAddCartItem)) {
          throw StateError('Adding cart items is not enabled.');
        }
        if (customerId != null &&
            !policy.can(SalesFunctionKeys.billingSelectCustomer)) {
          throw StateError('Selecting a customer on bills is not enabled.');
        }
        final customerRow = await _customerRecord(txn, customerId, branchId);
        final heldPrices = <int, Map<String, Object?>>{};
        if (draftSaleId != null) {
          final held = await _sale(txn, draftSaleId, branchId);
          if (held['status'] != 'DRAFT')
            throw StateError('Only held draft bills can be resumed.');
          if (held['customer_id'] == customerId) {
            for (final l in await txn.query(
              'pos_sale_lines',
              where: 'sale_id=? AND deleted_at_ms IS NULL',
              whereArgs: [draftSaleId],
            )) {
              heldPrices[l['item_id'] as int] = l;
            }
          }
        }
        final remember = <String, ({int price, int version})>{};
        final resolved = <Map<String, Object?>>[];
        final requiredStock = <int, int>{};
        final itemMeta = <int, (String, String)>{};
        var subtotal = 0, discount = 0, tax = 0;
        for (final line in lines) {
          if (line.itemId <= 0 ||
              line.qtyMilli <= 0 ||
              line.discountPaise < 0 ||
              line.taxPaise < 0) {
            throw StateError('Invalid item quantity, discount or tax.');
          }
          if (line.discountPaise > 0 &&
              !policy.can(SalesFunctionKeys.billingDiscount)) {
            throw StateError('Applying bill discounts is not enabled.');
          }
          final items = await txn.rawQuery(
            'SELECT i.item_id, i.item_uid, i.item_name, i.item_type, u.unit_code, '
            'bi.selling_price_paise FROM mst_items i '
            'JOIN mst_units u ON u.unit_id=i.unit_id AND u.deleted_at_ms IS NULL '
            'JOIN mst_branch_items bi ON bi.item_id=i.item_id '
            'AND bi.branch_id=? AND bi.is_available=1 AND bi.deleted_at_ms IS NULL '
            'WHERE i.item_id=? AND i.tenant_uid=? AND i.is_active=1 '
            'AND i.deleted_at_ms IS NULL LIMIT 1',
            [branchId, line.itemId, policy.tenantUid],
          );
          if (items.length != 1) {
            throw StateError(
              'Product is inactive or unavailable in this branch.',
            );
          }
          final item = items.single;
          final rates = customerRow == null
              ? <Map<String, Object?>>[]
              : await txn.query(
                  'mst_customer_item_prices',
                  where: 'branch_id=? AND party_uid=? AND item_uid=?',
                  whereArgs: [
                    branchId,
                    customerRow['party_uid'],
                    item['item_uid'],
                  ],
                );
          final rate = rates.firstOrNull;
          final rateVersion = integer(rate?['record_version']);
          final standardPrice = rate != null && rate['deleted_at_ms'] == null
              ? integer(rate['unit_price_paise'])
              : integer(item['selling_price_paise']);
          var unitPrice = standardPrice;
          final held = heldPrices[line.itemId];
          if (line.unitPricePaise != null) {
            if (line.unitPricePaise! < 0 ||
                line.unitPricePaise! > 999999999999 ||
                (customerRow != null && line.priceCustomerId != customerId)) {
              throw StateError(
                'The price does not belong to the selected customer.',
              );
            }
            final sameHeldPrice =
                held != null && held['unit_price_paise'] == line.unitPricePaise;
            if (line.rememberCustomerPrice) {
              final approvedHeld =
                  sameHeldPrice &&
                  held['customer_price_override'] == 1 &&
                  held['customer_price_version'] == line.customerPriceVersion;
              if (customerRow == null ||
                  line.unitPricePaise! <= 0 ||
                  (!policy.isSupervisor && !approvedHeld)) {
                throw StateError(
                  'Only an Owner or Manager can set a saved customer price.',
                );
              }
              if (line.customerPriceVersion != rateVersion) {
                throw StateError(
                  'This customer price changed. Select the customer again and review the price.',
                );
              }
              final previous = remember['${item['item_uid']}'];
              if (previous != null && previous.price != line.unitPricePaise) {
                throw StateError(
                  'One product cannot remember two different customer prices in one bill.',
                );
              }
              remember['${item['item_uid']}'] = (
                price: line.unitPricePaise!,
                version: rateVersion,
              );
            } else if (line.unitPricePaise != standardPrice && !sameHeldPrice) {
              throw StateError(
                'The selling price changed. Select the customer again before checkout.',
              );
            }
            unitPrice = line.unitPricePaise!;
          } else if (line.rememberCustomerPrice) {
            throw StateError('A customer unit price is required.');
          }
          final base = lineBase(line.qtyMilli, unitPrice);
          if (line.discountPaise > base) {
            throw StateError('Item discount exceeds its price.');
          }
          final total = base - line.discountPaise + line.taxPaise;
          subtotal += base;
          discount += line.discountPaise;
          tax += line.taxPaise;
          resolved.add({
            'item_id': line.itemId,
            'item_name_snapshot': item['item_name'],
            'regional_names_snapshot_json': await RegionalNameService.snapshot(txn, branchId, database.tenantUid!, RegionalEntity.product, item['item_uid'] as String, item['item_name'] as String),
            'unit_code_snapshot': item['unit_code'],
            'qty_milli': line.qtyMilli,
            'unit_price_paise': unitPrice,
            'customer_price_override': line.rememberCustomerPrice ? 1 : 0,
            'customer_price_version': line.customerPriceVersion,
            'discount_paise': line.discountPaise,
            'tax_paise': line.taxPaise,
            'line_total_paise': total,
          });
          if (post && item['item_type'] == 'PRODUCT') {
            itemMeta[line.itemId] = (
              '${item['item_name']}',
              '${item['unit_code']}',
            );
            requiredStock.update(
              line.itemId,
              (value) => value + line.qtyMilli,
              ifAbsent: () => line.qtyMilli,
            );
          }
        }
        final grandTotal = subtotal - discount + tax;
        var paymentTotal = 0;
        var confirmedPaid = 0;
        for (final payment in payments) {
          _validatePayment(payment);
          paymentTotal += payment.amountPaise;
          if (payment.method == 'CASH') {
            if (post && !policy.can(SalesFunctionKeys.billingCheckoutCash)) {
              throw StateError('Cash checkout is not enabled.');
            }
            confirmedPaid += payment.amountPaise;
          } else if (post &&
              !policy.can(SalesFunctionKeys.paymentsRecordPendingNonCash)) {
            throw StateError(
              'Recording pending non-cash payments is not enabled.',
            );
          }
        }
        if (paymentTotal > grandTotal) {
          throw StateError('Payments cannot exceed bill amount.');
        }
        final unpaidCreditPaise = grandTotal - paymentTotal;
        if (post && unpaidCreditPaise > 0) {
          if (!policy.can(SalesFunctionKeys.billingCreateCreditBill)) {
            throw StateError('Creating credit bills is not enabled.');
          }
          if (customerRow == null) {
            throw StateError(
              'Select a customer before posting a Credit bill, or use Hold.',
            );
          }
        }

        // Enforce customer credit limit (if configured in mst_party_terms) & resolve due date.
        var dueMs = now;
        if (post && unpaidCreditPaise > 0 && customerRow != null) {
          final partyUid = '${customerRow['party_uid']}';
          final termsRows = await txn.query(
            'mst_party_terms',
            where:
                "branch_id=? AND party_uid=? AND side='CUSTOMER' AND state='ACTIVE' "
                'AND valid_from_ms<=? AND deleted_at_ms IS NULL',
            whereArgs: [branchId, partyUid, now],
            orderBy: 'valid_from_ms DESC',
            limit: 1,
          );
          if (termsRows.isNotEmpty) {
            final term = termsRows.single;
            final days = integer(term['terms_days']);
            if (days > 0) dueMs = now + days * 86400000;
            final limitPaise = term['limit_paise'] as int?;
            if (limitPaise != null && limitPaise > 0) {
              final existingDue = integer(
                (await txn.rawQuery(
                  "SELECT COALESCE(SUM(MAX(0, o.principal_paise - COALESCE(("
                  "SELECT SUM(CASE a.direction WHEN 'APPLY' THEN a.amount_paise ELSE -a.amount_paise END) "
                  'FROM crd_allocations a WHERE a.branch_id=o.branch_id AND a.obligation_uid=o.record_uid '
                  'AND a.deleted_at_ms IS NULL), 0))), 0) AS due '
                  "FROM crd_obligations o WHERE o.branch_id=? AND o.party_uid=? AND o.side='RECEIVABLE' "
                  "AND o.state IN ('OPEN','PARTIAL','OVERDUE','DISPUTED','HELD') AND o.deleted_at_ms IS NULL",
                  [branchId, partyUid],
                )).single['due'],
              );
              if (existingDue + unpaidCreditPaise > limitPaise) {
                throw StateError(
                  'Credit limit exceeded for ${customerRow['party_name']} '
                  '(limit ${money(limitPaise)}, current due ${money(existingDue)}).',
                );
              }
            }
          } else if (customerRow['branch_id'] == null) {
            // Ensure tenant-wide customer has an active branch relationship so Credit & Dues lists it.
            createdTermUid = _uid();
            await txn.insert('mst_party_terms', {
              'branch_id': branchId,
              'record_uid': createdTermUid,
              'party_uid': partyUid,
              'side': 'CUSTOMER',
              'valid_from_ms': now,
              'terms_days': 0,
              'state': 'ACTIVE',
              'record_version': 1,
              'modified_at_ms': now,
            });
          }
        }

        if (post) {
          for (final entry in requiredStock.entries) {
            final quantity = await txn.rawQuery(
              'SELECT COALESCE(SUM(qty_delta_milli),0) AS qty '
              'FROM inv_stock_movements '
              'WHERE branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
              [branchId, entry.key],
            );
            final availableMilli = integer(quantity.single['qty']);
            if (availableMilli < entry.value) {
              final meta = itemMeta[entry.key];
              final label = meta?.$1 ?? 'item #${entry.key}';
              final unit = meta?.$2 ?? '';
              throw StateError(
                'Not enough stock for $label (available: ${qty(availableMilli)} $unit, '
                'required: ${qty(entry.value)} $unit). Update Inventory first.',
              );
            }
          }
        }
        int saleId;
        var effectiveSaleUid = targetSaleUid;
        var nextLine = 1;
        if (draftSaleId == null) {
          saleId = await txn.insert('pos_sales', {
            'sale_uid': targetSaleUid,
            'branch_id': branchId,
            'customer_id': customerId,
            'sale_no': targetSaleNo,
            'status': post ? 'POSTED' : 'DRAFT',
            'sub_total_paise': subtotal,
            'discount_paise': discount,
            'tax_paise': tax,
            'total_paise': grandTotal,
            'created_at_ms': now,
            'posted_at_ms': post ? now : null,
          });
        } else {
          final old = await _sale(txn, draftSaleId, branchId);
          if (old['status'] != 'DRAFT') {
            throw StateError('Only held draft bills can be resumed.');
          }
          effectiveSaleUid = '${old['sale_uid'] ?? targetSaleUid}';
          saleId = draftSaleId;
          final n = await txn.rawQuery(
            'SELECT COALESCE(MAX(line_no),0) AS n '
            'FROM pos_sale_lines WHERE sale_id=?',
            [saleId],
          );
          nextLine = integer(n.single['n']) + 1;
          await txn.update(
            'pos_sale_lines',
            {'deleted_at_ms': now},
            where: 'sale_id=? AND deleted_at_ms IS NULL',
            whereArgs: [saleId],
          );
          await txn.update(
            'pos_sales',
            {
              'status': post ? 'POSTED' : 'DRAFT',
              'customer_id': customerId,
              'sub_total_paise': subtotal,
              'discount_paise': discount,
              'tax_paise': tax,
              'total_paise': grandTotal,
              'posted_at_ms': post ? now : null,
            },
            where: 'sale_id=?',
            whereArgs: [saleId],
          );
        }
        for (final line in resolved) {
          final id = await txn.insert('pos_sale_lines', {
            ...line,
            'sale_line_uid': _uid(),
            'sale_id': saleId,
            'line_no': nextLine++,
          });
          if (post && requiredStock.containsKey(line['item_id'])) {
            await txn.insert('inv_stock_movements', {
              'movement_uid': _uid(),
              'branch_id': branchId,
              'item_id': line['item_id'],
              'sale_line_id': id,
              'reason': 'SALE',
              'qty_delta_milli': -integer(line['qty_milli']),
              'movement_at_ms': now,
            });
          }
        }

        final insertedCashPayments = <(String, int)>[];
        if (post) {
          for (final payment in payments) {
            final payUid = await _insertPayment(
              txn,
              branchId,
              saleId,
              now,
              payment,
            );
            if (payment.method == 'CASH') {
              insertedCashPayments.add((payUid, payment.amountPaise));
            }
          }

          // Automatically record Customer Receivable in crd_obligations for Credit / partial-credit bills
          if (unpaidCreditPaise > 0 && customerRow != null && grandTotal > 0) {
            final partyUid = '${customerRow['party_uid']}';
            final obUid = _uid();
            await txn.insert('crd_obligations', {
              'branch_id': branchId,
              'record_uid': obUid,
              'party_uid': partyUid,
              'side': 'RECEIVABLE',
              'source_kind': 'SALE',
              'source_uid': effectiveSaleUid,
              'principal_paise': grandTotal,
              'issue_ms': now,
              'due_ms': dueMs,
              'original_due_ms': dueMs,
              'currency': 'INR',
              'state': confirmedPaid == 0 ? 'OPEN' : 'PARTIAL',
              'record_version': 1,
              'modified_at_ms': now,
            });
            for (final cp in insertedCashPayments) {
              await txn.insert('crd_allocations', {
                'branch_id': branchId,
                'record_uid': _uid(),
                'obligation_uid': obUid,
                'evidence_kind': 'PAYMENT',
                'evidence_uid': cp.$1,
                'leg_no': 1,
                'amount_paise': cp.$2,
                'direction': 'APPLY',
                'effective_ms': now,
                'record_version': 1,
                'modified_at_ms': now,
              });
            }
          }
        }
        if (post && remember.isNotEmpty && customerRow != null) {
          final actor = (await txn.query(
            'org_users',
            columns: ['user_uid'],
            where: 'user_id=? AND tenant_uid=?',
            whereArgs: [policy.actorUserId, policy.tenantUid],
          )).single['user_uid'];
          for (final entry in remember.entries) {
            final uid =
                'cprice:${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([policy.tenantUid, policy.branchUid, customerRow['party_uid'], entry.key])))}';
            final value = <String, Object?>{
              'unit_price_paise': entry.value.price,
              'source_sale_uid': effectiveSaleUid,
              'actor_uid': actor,
              'record_version': entry.value.version + 1,
              'modified_at_ms': now,
              'deleted_at_ms': null,
            };
            if (entry.value.version == 0) {
              await txn.insert('mst_customer_item_prices', {
                ...value,
                'branch_id': branchId,
                'record_uid': uid,
                'party_uid': customerRow['party_uid'],
                'item_uid': entry.key,
              });
            } else {
              final count = await txn.update(
                'mst_customer_item_prices',
                value,
                where: 'branch_id=? AND record_uid=? AND record_version=?',
                whereArgs: [branchId, uid, entry.value.version],
              );
              if (count != 1)
                throw StateError('Customer price changed before save.');
            }
          }
        }
        return saleId;
      },
    );
    AppDataProvider.shared.notifyCatalogChanged();
    return savedSaleId;
  }

  void _validatePayment(SalesPaymentInput payment) {
    if (!const {
          'CASH',
          'UPI',
          'CARD',
          'BANK',
          'OTHER',
        }.contains(payment.method) ||
        payment.amountPaise <= 0) {
      throw StateError('Invalid payment method or amount.');
    }
    if (payment.referenceCode != null && payment.referenceCode!.length > 150) {
      throw StateError('Payment reference too long.');
    }
  }

  Future<String> _insertPayment(
    Transaction txn,
    int branchId,
    int saleId,
    int atMs,
    SalesPaymentInput payment, {
    bool linkCashSession = true,
  }) async {
    final payUid = _uid();
    final cashSessionId = payment.method == 'CASH' && linkCashSession
        ? await _activeCashSessionId(txn, branchId)
        : null;
    await txn.insert('fin_payments', {
      'payment_uid': payUid,
      'branch_id': branchId,
      'sale_id': saleId,
      'cash_session_id': cashSessionId,
      'method': payment.method,
      'direction': 'IN',
      'amount_paise': payment.amountPaise,
      'payment_status': payment.method == 'CASH' ? 'CONFIRMED' : 'PENDING',
      'reference_code': payment.referenceCode,
      'occurred_at_ms': atMs,
    });
    return payUid;
  }

  Future<void> collect(int saleId, SalesPaymentInput payment) async {
    _validatePayment(payment);
    final payUid = _uid();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final key = payment.method == 'CASH'
        ? SalesFunctionKeys.paymentsCollect
        : SalesFunctionKeys.paymentsRecordPendingNonCash;
    await foundation.commitEnvelope<void>(
      canonicalKey: key,
      domain: 'sales_document',
      aggregateUid: payUid,
      auditAction: 'COLLECT_SALE_PAYMENT',
      captureLocal: (txn, p) => _captureSaleGraph(txn, p, saleId: saleId),
      commandBody: {
        'action': 'post',
        'fields': {
          'table': 'fin_payments',
          'uid_col': 'payment_uid',
          'uid_val': payUid,
          'row': {
            'payment_uid': payUid,
            'method': payment.method,
            'direction': 'IN',
            'amount_paise': payment.amountPaise,
            'payment_status': payment.method == 'CASH'
                ? 'CONFIRMED'
                : 'PENDING',
            'reference_code': payment.referenceCode,
            'occurred_at_ms': now,
            'modified_at_ms': now,
          },
        },
      },
      writeLocal: (txn, policy) async {
        final branchId = policy.branchId;
        final sale = await _sale(txn, saleId, branchId);
        if (sale['status'] != 'POSTED') {
          throw StateError('Payments require a posted invoice.');
        }
        final payments = await txn.rawQuery(
          'SELECT COALESCE(SUM(amount_paise),0) AS amount FROM fin_payments '
          'WHERE sale_id=? AND direction=? AND deleted_at_ms IS NULL '
          "AND payment_status IN ('PENDING','CONFIRMED')",
          [saleId, 'IN'],
        );
        final remaining =
            integer(sale['total_paise']) - integer(payments.single['amount']);
        if (payment.amountPaise > remaining) {
          throw StateError('Payment exceeds available unpaid amount.');
        }
        final cashSessionId = payment.method == 'CASH'
            ? await _activeCashSessionId(txn, branchId)
            : null;
        await txn.insert('fin_payments', {
          'payment_uid': payUid,
          'branch_id': branchId,
          'sale_id': saleId,
          'cash_session_id': cashSessionId,
          'method': payment.method,
          'direction': 'IN',
          'amount_paise': payment.amountPaise,
          'payment_status': payment.method == 'CASH' ? 'CONFIRMED' : 'PENDING',
          'reference_code': payment.referenceCode,
          'occurred_at_ms': now,
        });
        if (payment.method == 'CASH') {
          await _applyPaymentToSaleReceivable(
            txn,
            branchId: branchId,
            saleUid: '${sale['sale_uid']}',
            paymentUid: payUid,
            amountPaise: payment.amountPaise,
            effectiveMs: now,
          );
        }
      },
    );
    AppDataProvider.shared.notifyCatalogChanged();
  }

  /// Confirms a pending digital payment (e.g. UPI / Card / Bank) after verification.
  Future<void> confirmPendingPayment(
    int paymentId, {
    String? referenceCode,
  }) async {
    final cleanRef = (referenceCode ?? '').trim();
    if (cleanRef.length > 150) {
      throw const FormatException('Payment reference must be <= 150 chars.');
    }
    final db = await database.open();
    final rows = await db.query(
      'fin_payments',
      columns: ['payment_uid'],
      where: 'payment_id=? AND deleted_at_ms IS NULL',
      whereArgs: [paymentId],
      limit: 1,
    );
    if (rows.length != 1) throw StateError('Pending payment not found.');
    final payUid = '${rows.single['payment_uid']}';
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.paymentsVerifyExternal,
      domain: 'sales_document',
      aggregateUid: payUid,
      auditAction: 'CONFIRM_SALE_PAYMENT',
      captureLocal: (txn, p) => _captureSaleGraph(txn, p, paymentUid: payUid),
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'fin_payments',
          'uid_col': 'payment_uid',
          'uid_val': payUid,
          'row': {
            'payment_uid': payUid,
            'payment_status': 'CONFIRMED',
            if (cleanRef.isNotEmpty) 'reference_code': cleanRef,
            'modified_at_ms': now,
          },
        },
      },
      writeLocal: (txn, policy) async {
        final branchId = policy.branchId;
        final found = await txn.query(
          'fin_payments',
          where:
              "payment_id=? AND branch_id=? AND direction='IN' "
              'AND sale_id IS NOT NULL AND deleted_at_ms IS NULL',
          whereArgs: [paymentId, branchId],
          limit: 1,
        );
        if (found.length != 1) throw StateError('Payment not found in branch.');
        final pay = found.single;
        if (pay['payment_status'] != 'PENDING') {
          throw StateError('Only PENDING payments can be confirmed.');
        }
        final sale = await _sale(txn, integer(pay['sale_id']), branchId);
        await txn.update(
          'fin_payments',
          {
            'payment_status': 'CONFIRMED',
            if (cleanRef.isNotEmpty) 'reference_code': cleanRef,
          },
          where: 'payment_id=?',
          whereArgs: [paymentId],
        );
        await _applyPaymentToSaleReceivable(
          txn,
          branchId: branchId,
          saleUid: '${sale['sale_uid']}',
          paymentUid: payUid,
          amountPaise: integer(pay['amount_paise']),
          effectiveMs: now,
        );
      },
    );
    AppDataProvider.shared.notifyCatalogChanged();
  }

  /// Cancels an unreceived pending digital payment so another method can be collected.
  Future<void> cancelPendingPayment(int paymentId) async {
    final db = await database.open();
    final rows = await db.query(
      'fin_payments',
      columns: ['payment_uid'],
      where: 'payment_id=? AND deleted_at_ms IS NULL',
      whereArgs: [paymentId],
      limit: 1,
    );
    if (rows.length != 1) throw StateError('Pending payment not found.');
    final payUid = '${rows.single['payment_uid']}';
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.paymentsVerifyExternal,
      domain: 'sales_document',
      aggregateUid: payUid,
      auditAction: 'CANCEL_PENDING_SALE_PAYMENT',
      captureLocal: (txn, p) => _captureSaleGraph(txn, p, paymentUid: payUid),
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'fin_payments',
          'uid_col': 'payment_uid',
          'uid_val': payUid,
          'row': {
            'payment_uid': payUid,
            'payment_status': 'CANCELLED',
            'modified_at_ms': now,
          },
        },
      },
      writeLocal: (txn, policy) async {
        final branchId = policy.branchId;
        final found = await txn.query(
          'fin_payments',
          where:
              "payment_id=? AND branch_id=? AND direction='IN' "
              'AND sale_id IS NOT NULL AND deleted_at_ms IS NULL',
          whereArgs: [paymentId, branchId],
          limit: 1,
        );
        if (found.length != 1) throw StateError('Payment not found in branch.');
        final pay = found.single;
        if (pay['payment_status'] != 'PENDING') {
          throw StateError('Only PENDING payments can be cancelled.');
        }
        await txn.update(
          'fin_payments',
          {'payment_status': 'CANCELLED'},
          where: 'payment_id=?',
          whereArgs: [paymentId],
        );
      },
    );
    AppDataProvider.shared.notifyCatalogChanged();
  }

  Future<void> voidDraft(int saleId) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final db = await database.open();
    final rows = await db.query(
      'pos_sales',
      columns: ['sale_uid'],
      where: 'sale_id=?',
      whereArgs: [saleId],
      limit: 1,
    );
    final saleUid = rows.isNotEmpty
        ? '${rows.single['sale_uid'] ?? saleId}'
        : '$saleId';
    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.holdVoid,
      domain: 'sales_document',
      aggregateUid: saleUid,
      auditAction: 'VOID_SALE_DRAFT',
      captureLocal: (txn, p) => _captureSaleGraph(txn, p, saleUid: saleUid),
      commandBody: {
        'action': 'void',
        'fields': {
          'table': 'pos_sales',
          'uid_col': 'sale_uid',
          'uid_val': saleUid,
          'row': {'sale_uid': saleUid, 'status': 'VOID', 'modified_at_ms': now},
        },
      },
      writeLocal: (txn, policy) async {
        final sale = await _sale(txn, saleId, policy.branchId);
        if (sale['status'] != 'DRAFT') {
          throw StateError('Posted bills need the Returns & Refunds process.');
        }
        await txn.update(
          'pos_sales',
          {'status': 'VOID'},
          where: 'sale_id=?',
          whereArgs: [saleId],
        );
      },
    );
  }

  /// Creates a durable Quotation or Proforma Invoice in `ops_document_steps`
  /// (never alters stock or posted revenue until converted into a bill).
  Future<void> saveQuotation({
    required String kind, // 'QUOTATION' or 'PROFORMA'
    required String customerName,
    String? customerUid,
    required int amountPaise,
    required String notes,
    int validDays = 7,
    List<Map<String, Object?>> lines = const <Map<String, Object?>>[],
  }) async {
    final cleanKind = kind.toUpperCase() == 'PROFORMA'
        ? 'PROFORMA'
        : 'QUOTATION';
    final cleanCust = customerName.trim();
    if (cleanCust.isEmpty) {
      throw const FormatException('Customer / party name is required.');
    }
    if (amountPaise <= 0) {
      throw const FormatException('Estimated amount must be positive.');
    }
    final db = await database.open();
    final policy = await foundation.loadPolicy();
    final uid = await foundation.newUid(
      db,
      cleanKind == 'PROFORMA' ? 'prf' : 'quo',
    );
    final docNo = await foundation.nextCode(
      db,
      table: 'ops_document_steps',
      column: 'document_no',
      prefix: cleanKind == 'PROFORMA' ? 'P' : 'Q',
      branchId: policy.branchId,
      padWidth: 4,
      includeDeviceLetter: true,
    );
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final dueMs = now + validDays.clamp(1, 365) * 86400000;
    final encodedNote = lines.isEmpty
        ? notes.trim()
        : jsonEncode(<String, Object?>{'note': notes.trim(), 'lines': lines});
    final row = <String, Object?>{
      'branch_id': policy.branchId,
      'record_uid': uid,
      'request_key': 'req-$uid',
      'step_kind': cleanKind,
      'party_uid': (customerUid ?? '').trim().isEmpty
          ? null
          : customerUid!.trim(),
      'counterparty_ref': cleanCust,
      'state': 'OPEN',
      'document_no': docNo,
      'occurred_at_ms': now,
      'due_at_ms': dueMs,
      'charge_paise': amountPaise,
      'note': encodedNote,
      'record_version': 1,
      'modified_at_ms': now,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.quotationsCreate,
      domain: 'sales_document',
      aggregateUid: uid,
      auditAction: 'CREATE_$cleanKind',
      captureLocal: (txn, p) =>
          _captureSource(txn, p, 'ops_document_steps', uid),
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'ops_document_steps',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': row,
        },
      },
      writeLocal: (txn, _) async {
        await txn.insert('ops_document_steps', row);
      },
    );
  }

  /// Marks a Quotation / Proforma as CONVERTED or VOID.
  Future<void> updateQuotationState({
    required String recordUid,
    required String nextState,
  }) async {
    final clean = nextState.toUpperCase();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.quotationsConvert,
      domain: 'sales_document',
      aggregateUid: recordUid,
      auditAction: 'QUOTATION_$clean',
      captureLocal: (txn, p) =>
          _captureSource(txn, p, 'ops_document_steps', recordUid),
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'ops_document_steps',
          'uid_col': 'record_uid',
          'uid_val': recordUid,
          'row': {
            'record_uid': recordUid,
            'state': clean,
            'completed_at_ms': clean == 'CONVERTED' ? now : null,
            'modified_at_ms': now,
          },
        },
      },
      writeLocal: (txn, policy) async {
        await txn.update(
          'ops_document_steps',
          {
            'state': clean,
            'completed_at_ms': clean == 'CONVERTED' ? now : null,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [policy.branchId, recordUid],
        );
      },
    );
  }

  /// Creates a durable Recurring Billing schedule in `ops_schedules`.
  Future<void> saveRecurringSchedule({
    required String customerName,
    required String cadence, // DAILY, WEEKLY, MONTHLY
    required int amountPaise,
    String? notes,
  }) async {
    final cleanName = customerName.trim();
    if (cleanName.isEmpty) {
      throw const FormatException('Customer / schedule title is required.');
    }
    if (amountPaise <= 0) {
      throw const FormatException('Recurring amount must be positive.');
    }
    final cleanCadence = cadence.toUpperCase();
    final db = await database.open();
    final policy = await foundation.loadPolicy();
    final uid = await foundation.newUid(db, 'rec');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final days = cleanCadence == 'DAILY'
        ? 1
        : (cleanCadence == 'WEEKLY' ? 7 : 30);
    final payload = jsonEncode({
      'customer_name': cleanName,
      'amount_paise': amountPaise,
      'notes': (notes ?? '').trim(),
    });
    final row = <String, Object?>{
      'branch_id': policy.branchId,
      'record_uid': uid,
      'source_kind': 'SALES_RECURRING',
      'source_uid': payload,
      'cadence': cleanCadence,
      'timezone_name': 'Asia/Kolkata',
      'start_ms': now,
      'next_due_ms': now + days * 86400000,
      'state': 'ACTIVE',
      'record_version': 1,
      'modified_at_ms': now,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.recurringManage,
      domain: 'sales_document',
      aggregateUid: uid,
      auditAction: 'CREATE_RECURRING_BILL',
      captureLocal: (txn, p) => _captureSource(txn, p, 'ops_schedules', uid),
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'ops_schedules',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': row,
        },
      },
      writeLocal: (txn, _) async {
        await txn.insert('ops_schedules', row);
      },
    );
  }

  /// Toggles a recurring billing schedule between ACTIVE and PAUSED.
  Future<void> toggleRecurringSchedule({
    required String recordUid,
    required bool active,
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextState = active ? 'ACTIVE' : 'PAUSED';
    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.recurringManage,
      domain: 'sales_document',
      aggregateUid: recordUid,
      auditAction: active ? 'RESUME_RECURRING_BILL' : 'PAUSE_RECURRING_BILL',
      captureLocal: (txn, p) =>
          _captureSource(txn, p, 'ops_schedules', recordUid),
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'ops_schedules',
          'uid_col': 'record_uid',
          'uid_val': recordUid,
          'row': {
            'record_uid': recordUid,
            'state': nextState,
            'modified_at_ms': now,
          },
        },
      },
      writeLocal: (txn, policy) async {
        await txn.update(
          'ops_schedules',
          {'state': nextState, 'modified_at_ms': now},
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [policy.branchId, recordUid],
        );
      },
    );
  }

  /// Customer purchase history lookup (`sales.history.customer_purchase_history`).
  Future<List<Map<String, Object?>>> customerPurchaseHistory(int customerId) =>
      database.transaction((txn) async {
        final policy = await foundation.loadPolicyInTransaction(txn);
        if (!policy.can(SalesFunctionKeys.historyCustomerPurchaseHistory)) {
          throw StateError('Customer purchase history is not enabled.');
        }
        await _customerRecord(txn, customerId, policy.branchId);
        return txn.rawQuery(
          'SELECT s.sale_id, s.sale_uid, s.sale_no, s.status, s.total_paise, '
          's.posted_at_ms, s.created_at_ms, '
          '(SELECT COALESCE(SUM(p.amount_paise),0) FROM fin_payments p '
          "WHERE p.sale_id=s.sale_id AND p.payment_status='CONFIRMED' "
          "AND p.direction='IN' AND p.deleted_at_ms IS NULL) AS paid_paise "
          'FROM pos_sales s '
          "WHERE s.branch_id=? AND s.customer_id=? AND s.status='POSTED' "
          'AND s.deleted_at_ms IS NULL ORDER BY s.posted_at_ms DESC LIMIT 200',
          [policy.branchId, customerId],
        );
      });

  /// Builds a verified returns handoff payload for a posted invoice
  /// (`sales.history.open_returns_for_invoice`).
  Future<({Map<String, Object?> sale, List<Map<String, Object?>> lines})>
  returnsHandoffForInvoice(int saleId) => database.transaction((txn) async {
    final policy = await foundation.loadPolicyInTransaction(txn);
    if (!policy.can(SalesFunctionKeys.historyOpenReturns)) {
      throw StateError('Opening returns for an invoice is not enabled.');
    }
    final sale = await _sale(txn, saleId, policy.branchId);
    if (sale['status'] != 'POSTED') {
      throw StateError('Only posted invoices can be handed off to returns.');
    }
    final lines = await txn.query(
      'pos_sale_lines',
      where: 'sale_id=? AND deleted_at_ms IS NULL',
      whereArgs: [saleId],
      orderBy: 'line_no',
    );
    return (sale: sale, lines: lines);
  });

  Future<List<Map<String, Object?>>> _captureSource(
    Transaction txn,
    ModulePolicySnapshot policy,
    String table,
    String uid,
  ) => ModuleDomainAdapter.captureRows(
    txn,
    branch: policy.branchId,
    tenantUid: policy.tenantUid,
    domain: 'sales_document',
    table: table,
    where: 'branch_id=? AND record_uid=?',
    whereArgs: [policy.branchId, uid],
  );

  Future<List<Map<String, Object?>>> _captureSaleGraph(
    Transaction txn,
    ModulePolicySnapshot policy, {
    String? saleUid,
    int? saleId,
    String? paymentUid,
  }) async {
    final branch = policy.branchId;
    if (paymentUid != null) {
      final payment = await txn.query(
        'fin_payments',
        columns: ['sale_id'],
        where: 'branch_id=? AND payment_uid=?',
        whereArgs: [branch, paymentUid],
        limit: 1,
      );
      if (payment.length != 1)
        throw StateError('Saved payment source missing.');
      saleId = payment.single['sale_id'] as int;
    }
    final sales = await txn.query(
      'pos_sales',
      where: saleId != null
          ? 'branch_id=? AND sale_id=?'
          : 'branch_id=? AND sale_uid=?',
      whereArgs: [branch, saleId ?? saleUid],
      limit: 1,
    );
    if (sales.length != 1) throw StateError('Saved sale source missing.');
    final sale = sales.single;
    final id = sale['sale_id'] as int;
    final uid = sale['sale_uid'] as String;
    Future<List<Map<String, Object?>>> read(
      String table,
      String where,
      List<Object?> args,
    ) => ModuleDomainAdapter.captureRows(
      txn,
      branch: branch,
      tenantUid: policy.tenantUid,
      domain: 'sales_document',
      table: table,
      where: where,
      whereArgs: args,
    );
    // Parent first, then complete saved lines/payment evidence and their
    // immutable stock/receivable legs. Tombstoned draft lines stay explicit.
    return [
      ...await read(
        'fin_cash_sessions',
        'branch_id=? AND cash_session_id IN (SELECT cash_session_id '
            'FROM fin_payments WHERE branch_id=? AND sale_id=? '
            'AND cash_session_id IS NOT NULL)',
        [branch, branch, id],
      ),
      ...await read('pos_sales', 'branch_id=? AND sale_id=?', [branch, id]),
      ...await read('pos_sale_lines', 'sale_id=?', [id]),
      ...await read('fin_payments', 'branch_id=? AND sale_id=?', [branch, id]),
      ...await read(
        'inv_stock_movements',
        'branch_id=? AND sale_line_id IN '
            '(SELECT sale_line_id FROM pos_sale_lines WHERE sale_id=?)',
        [branch, id],
      ),
      ...await read(
        'crd_obligations',
        "branch_id=? AND source_kind='SALE' AND source_uid=?",
        [branch, uid],
      ),
      ...await read(
        'crd_allocations',
        'branch_id=? AND obligation_uid IN (SELECT record_uid FROM crd_obligations '
            "WHERE branch_id=? AND source_kind='SALE' AND source_uid=?)",
        [branch, branch, uid],
      ),
      ...await read(
        'mst_customer_item_prices',
        'branch_id=? AND source_sale_uid=?',
        [branch, uid],
      ),
    ];
  }

  /// Queries dynamic Sales Overview analytics filtered by date range,
  /// products, categories, customers, and payment modes.
  Future<SalesOverviewAnalytics> queryOverviewAnalytics({
    int? fromMs,
    int? toMs,
    Set<int> itemIds = const {},
    Set<int> categoryIds = const {},
    Set<int> customerIds = const {},
    Set<String> paymentModes = const {},
  }) => database.transaction((txn) async {
    final policy = await foundation.loadPolicyInTransaction(txn);
    final branchId = policy.branchId;
    final where = <String>[
      's.branch_id=?',
      "s.status='POSTED'",
      's.deleted_at_ms IS NULL',
    ];
    final args = <Object?>[branchId];
    if (fromMs != null) {
      where.add('COALESCE(s.posted_at_ms, s.created_at_ms)>=?');
      args.add(fromMs);
    }
    if (toMs != null) {
      where.add('COALESCE(s.posted_at_ms, s.created_at_ms)<=?');
      args.add(toMs);
    }
    if (customerIds.isNotEmpty) {
      final ph = List.filled(customerIds.length, '?').join(',');
      where.add('s.customer_id IN ($ph)');
      args.addAll(customerIds);
    }

    final billRows = await txn.rawQuery(
      'SELECT s.sale_id, s.sale_uid, s.sale_no, s.customer_id, s.status, '
      's.total_paise, s.created_at_ms, s.posted_at_ms, '
      '(SELECT mp.party_name FROM mst_parties mp WHERE mp.party_id=s.customer_id) AS customer_name, '
      '(SELECT COALESCE(SUM(p.amount_paise),0) FROM fin_payments p '
      "WHERE p.sale_id=s.sale_id AND p.payment_status='CONFIRMED' "
      "AND p.direction='IN' AND p.deleted_at_ms IS NULL) AS paid_paise, "
      '(SELECT COALESCE(SUM(p.amount_paise),0) FROM fin_payments p '
      "WHERE p.sale_id=s.sale_id AND p.payment_status='PENDING' "
      "AND p.direction='IN' AND p.deleted_at_ms IS NULL) AS pending_paise, "
      '(SELECT GROUP_CONCAT(DISTINCT UPPER(p.method)) FROM fin_payments p '
      "WHERE p.sale_id=s.sale_id AND p.direction='IN' AND p.deleted_at_ms IS NULL) AS payment_methods "
      'FROM pos_sales s '
      'WHERE ${where.join(' AND ')} '
      'ORDER BY COALESCE(s.posted_at_ms, s.created_at_ms) DESC',
      args,
    );

    if (billRows.isEmpty) {
      return const SalesOverviewAnalytics();
    }

    // Filter by payment mode if selected (CASH / UPI / CREDIT)
    final filteredBills = <Map<String, Object?>>[];
    for (final b in billRows) {
      final methodsRaw = '${b['payment_methods'] ?? ''}'.toUpperCase();
      final methods = methodsRaw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      final totalP = integer(b['total_paise']);
      final paidP = integer(b['paid_paise']);
      final pendingP = integer(b['pending_paise']);
      if (methods.isEmpty || (totalP - paidP - pendingP) > 0) {
        methods.add('CREDIT');
      }
      if (paymentModes.isNotEmpty &&
          !paymentModes.any((m) => methods.contains(m.toUpperCase()))) {
        continue;
      }
      filteredBills.add(b);
    }

    if (filteredBills.isEmpty) {
      return const SalesOverviewAnalytics();
    }

    final saleIds = filteredBills.map((b) => integer(b['sale_id'])).toList();
    final phSales = List.filled(saleIds.length, '?').join(',');
    final lineWhere = <String>[
      'l.sale_id IN ($phSales)',
      'l.deleted_at_ms IS NULL',
    ];
    final lineArgs = <Object?>[...saleIds];
    if (itemIds.isNotEmpty) {
      final ph = List.filled(itemIds.length, '?').join(',');
      lineWhere.add('l.item_id IN ($ph)');
      lineArgs.addAll(itemIds);
    }
    if (categoryIds.isNotEmpty) {
      final ph = List.filled(categoryIds.length, '?').join(',');
      lineWhere.add('i.category_id IN ($ph)');
      lineArgs.addAll(categoryIds);
    }

    final lineRows = await txn.rawQuery(
      'SELECT l.sale_id, l.item_id, l.item_name_snapshot, l.unit_code_snapshot, '
      'l.qty_milli, l.line_total_paise, i.category_id, c.name AS category_name '
      'FROM pos_sale_lines l '
      'LEFT JOIN mst_items i ON i.item_id=l.item_id '
      'LEFT JOIN mst_categories c ON c.category_id=i.category_id '
      'WHERE ${lineWhere.join(' AND ')}',
      lineArgs,
    );

    final hasItemOrCatFilter = itemIds.isNotEmpty || categoryIds.isNotEmpty;
    final billById = {for (final b in filteredBills) integer(b['sale_id']): b};
    final matchedSaleIds = hasItemOrCatFilter
        ? lineRows.map((l) => integer(l['sale_id'])).toSet()
        : billById.keys.toSet();

    final matchingBills = [
      for (final b in filteredBills)
        if (matchedSaleIds.contains(integer(b['sale_id']))) b,
    ];

    var totalSalesPaise = 0;
    var totalQtyMilli = 0;
    var collectedPaise = 0;
    var duePaise = 0;
    var cashPaise = 0;
    var upiPaise = 0;
    var creditPaise = 0;

    final itemTotals = <int, ({String name, String unit, int qtyMilli, int amountPaise, int count})>{};
    final billMatchedAmount = <int, int>{};

    for (final l in lineRows) {
      final sid = integer(l['sale_id']);
      if (!matchedSaleIds.contains(sid)) continue;
      final iid = integer(l['item_id']);
      final name = '${l['item_name_snapshot'] ?? 'Item #$iid'}';
      final unit = '${l['unit_code_snapshot'] ?? ''}';
      final q = integer(l['qty_milli']);
      final amt = integer(l['line_total_paise']);
      totalQtyMilli += q;
      billMatchedAmount.update(sid, (v) => v + amt, ifAbsent: () => amt);
      final prev = itemTotals[iid];
      itemTotals[iid] = (
        name: name,
        unit: unit,
        qtyMilli: (prev?.qtyMilli ?? 0) + q,
        amountPaise: (prev?.amountPaise ?? 0) + amt,
        count: (prev?.count ?? 0) + 1,
      );
    }

    final spanDays = (fromMs != null && toMs != null)
        ? ((toMs - fromMs) / 86400000.0)
        : 365.0;
    final trendBuckets = <String, ({String label, int sortKey, int amountPaise})>{};

    for (final b in matchingBills) {
      final sid = integer(b['sale_id']);
      final fullTotal = integer(b['total_paise']);
      final effAmount = hasItemOrCatFilter
          ? (billMatchedAmount[sid] ?? 0)
          : fullTotal;
      totalSalesPaise += effAmount;
      final paidP = integer(b['paid_paise']);
      final pendingP = integer(b['pending_paise']);
      final billDue = (fullTotal - paidP - pendingP).clamp(0, fullTotal);
      if (!hasItemOrCatFilter) {
        collectedPaise += paidP;
        duePaise += billDue + pendingP;
      } else {
        final ratio = fullTotal > 0 ? effAmount / fullTotal : 0.0;
        collectedPaise += (paidP * ratio).round();
        duePaise += ((billDue + pendingP) * ratio).round();
      }
      final methodsRaw = '${b['payment_methods'] ?? ''}'.toUpperCase();
      if (methodsRaw.contains('CASH')) {
        cashPaise += effAmount;
      } else if (methodsRaw.contains('UPI')) {
        upiPaise += effAmount;
      } else {
        creditPaise += effAmount;
      }

      final ms = integer(b['posted_at_ms'] ?? b['created_at_ms']);
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      final String key;
      final String label;
      final int sortKey;
      if (spanDays <= 2) {
        final bucketHr = (dt.hour ~/ 3) * 3;
        key = 'h_$bucketHr';
        label = '${bucketHr.toString().padLeft(2, '0')}h';
        sortKey = bucketHr;
      } else if (spanDays <= 35) {
        key = '${dt.year}-${dt.month}-${dt.day}';
        label = '${dt.day}/${dt.month}';
        sortKey = dt.year * 10000 + dt.month * 100 + dt.day;
      } else {
        const months = [
          'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
          'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
        ];
        key = '${dt.year}-${dt.month}';
        label = months[dt.month - 1];
        sortKey = dt.year * 100 + dt.month;
      }
      final prev = trendBuckets[key];
      trendBuckets[key] = (
        label: label,
        sortKey: sortKey,
        amountPaise: (prev?.amountPaise ?? 0) + effAmount,
      );
    }

    final sortedTrend = trendBuckets.values.toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    final trimmedTrend = sortedTrend.length > 10
        ? sortedTrend.sublist(sortedTrend.length - 10)
        : sortedTrend;

    final topItems = itemTotals.entries
        .map(
          (e) => SalesAnalyticsItemSummary(
            itemId: e.key,
            name: e.value.name,
            unit: e.value.unit,
            qtyMilli: e.value.qtyMilli,
            amountPaise: e.value.amountPaise,
            lineCount: e.value.count,
          ),
        )
        .toList()
      ..sort((a, b) => b.amountPaise.compareTo(a.amountPaise));

    return SalesOverviewAnalytics(
      billCount: matchingBills.length,
      totalSalesPaise: totalSalesPaise,
      totalQtyMilli: totalQtyMilli,
      collectedPaise: collectedPaise,
      duePaise: duePaise,
      cashPaise: cashPaise,
      upiPaise: upiPaise,
      creditPaise: creditPaise,
      trend: [
        for (final t in trimmedTrend)
          SalesTrendBucket(label: t.label, amountPaise: t.amountPaise),
      ],
      topItems: topItems.take(8).toList(growable: false),
      matchingBills: matchingBills.take(25).toList(growable: false),
    );
  });

  /// Soft-deletes a posted bill by changing its status to `VOID` and setting
  /// `deleted_at_ms` while preserving the row in SQLite and syncing via v2 graph.
  Future<void> voidPostedBill(int saleId, {String? reason}) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cleanReason = (reason ?? '').trim();
    final meta = await database.transaction((txn) async {
      final policy = await foundation.loadPolicyInTransaction(txn);
      final sale = await _sale(txn, saleId, policy.branchId);
      if (sale['status'] != 'POSTED') {
        throw StateError('Only posted bills can be deleted from history.');
      }
      return (saleUid: '${sale['sale_uid']}', saleNo: '${sale['sale_no']}');
    });
    await foundation.commitEnvelope<void>(
      canonicalKey: SalesFunctionKeys.historyList,
      domain: 'sales_document',
      aggregateUid: meta.saleUid,
      auditAction: 'VOID_BILL',
      commandBody: {
        'action': 'void_bill',
        'sale_uid': meta.saleUid,
        'sale_no': meta.saleNo,
        if (cleanReason.isNotEmpty) 'reason': cleanReason,
        'deleted_at_ms': now,
      },
      captureLocal: (txn, p) => _captureSaleGraph(
        txn,
        p,
        saleId: saleId,
        saleUid: meta.saleUid,
      ),
      writeLocal: (txn, p) async {
        final sale = await _sale(txn, saleId, p.branchId);
        if (sale['status'] != 'POSTED') {
          throw StateError('Bill is no longer active.');
        }
        await txn.update(
          'pos_sales',
          {
            'status': 'VOID',
            'deleted_at_ms': now,
            'last_updated': now,
            'row_version': integer(sale['row_version']) + 1,
          },
          where: 'sale_id=? AND branch_id=? AND deleted_at_ms IS NULL',
          whereArgs: [saleId, p.branchId],
        );
        await txn.update(
          'fin_payments',
          {'deleted_at_ms': now, 'last_updated': now},
          where: 'sale_id=? AND branch_id=? AND deleted_at_ms IS NULL',
          whereArgs: [saleId, p.branchId],
        );
        await txn.rawUpdate(
          'UPDATE inv_stock_movements SET deleted_at_ms=?, last_updated=? '
          'WHERE branch_id=? AND deleted_at_ms IS NULL '
          'AND sale_line_id IN (SELECT sale_line_id FROM pos_sale_lines WHERE sale_id=?)',
          [now, now, p.branchId, saleId],
        );
        await txn.rawUpdate(
          'UPDATE crd_allocations SET deleted_at_ms=?, modified_at_ms=? '
          'WHERE branch_id=? AND deleted_at_ms IS NULL '
          'AND obligation_uid IN (SELECT record_uid FROM crd_obligations '
          "WHERE branch_id=? AND source_kind='SALE' AND source_uid=?)",
          [now, now, p.branchId, p.branchId, meta.saleUid],
        );
        await txn.update(
          'crd_obligations',
          {'deleted_at_ms': now, 'modified_at_ms': now},
          where:
              "branch_id=? AND source_kind='SALE' AND source_uid=? AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, meta.saleUid],
        );
      },
    );
  }

  /// Reconciles imported external statement rows against pending non-cash
  /// payments (`sales.import.reconcile_imported_payments`).
  Future<int> reconcileImportedPayments(
    List<({String referenceCode, int amountPaise})> entries,
  ) async {
    if (entries.isEmpty) return 0;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final batchUid = 'rec-pay-${_uid().substring(0, 12)}';
    final changedSaleUids = <String>{};
    final matchedCount = await foundation.commitEnvelope<int>(
      canonicalKey: SalesFunctionKeys.importReconcilePayments,
      domain: 'sales_document',
      aggregateUid: batchUid,
      auditAction: 'RECONCILE_IMPORTED_PAYMENTS',
      captureLocal: (txn, p) async => [
        ...await _captureSource(txn, p, 'ops_document_steps', batchUid),
        for (final uid in changedSaleUids)
          ...await _captureSaleGraph(txn, p, saleUid: uid),
      ],
      commandBody: {
        'action': 'reconcile_payments',
        'fields': {'batch_uid': batchUid, 'entry_count': entries.length},
      },
      writeLocal: (txn, policy) async {
        final branchId = policy.branchId;
        var matched = 0;
        for (final entry in entries) {
          final cleanRef = entry.referenceCode.trim();
          if (cleanRef.isEmpty || entry.amountPaise <= 0) continue;
          final candidates = await txn.query(
            'fin_payments',
            where:
                "branch_id=? AND direction='IN' AND payment_status='PENDING' "
                'AND sale_id IS NOT NULL AND amount_paise=? AND deleted_at_ms IS NULL',
            whereArgs: [branchId, entry.amountPaise],
            orderBy: 'occurred_at_ms ASC',
            limit: 1,
          );
          if (candidates.isEmpty) continue;
          final pay = candidates.single;
          final sale = await _sale(txn, integer(pay['sale_id']), branchId);
          await txn.update(
            'fin_payments',
            {'payment_status': 'CONFIRMED', 'reference_code': cleanRef},
            where: 'payment_id=?',
            whereArgs: [pay['payment_id']],
          );
          await _applyPaymentToSaleReceivable(
            txn,
            branchId: branchId,
            saleUid: '${sale['sale_uid']}',
            paymentUid: '${pay['payment_uid']}',
            amountPaise: entry.amountPaise,
            effectiveMs: now,
          );
          matched++;
          changedSaleUids.add(sale['sale_uid'] as String);
        }
        await txn.insert('ops_document_steps', {
          'branch_id': branchId,
          'record_uid': batchUid,
          'request_key': batchUid,
          'step_kind': 'PAYMENT_RECONCILIATION',
          'state': 'DONE',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'note': jsonEncode({
            'entry_count': entries.length,
            'matched': matched,
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
        return matched;
      },
    );
    if (matchedCount > 0) AppDataProvider.shared.notifyCatalogChanged();
    return matchedCount;
  }

  /// Historical import writes bill snapshots only: NO stock adjustments.
  /// A historical invoice is never used to silently deplete today's stock.
  Future<int> importHistory(SalesHistoryDraft draft) async {
    if (!draft.valid) throw StateError('Validate the import file first.');
    final policy = await foundation.loadPolicy();
    if (!policy.can(SalesFunctionKeys.bulkImport)) {
      throw StateError('Local sales history import is not enabled.');
    }
    final access = await DataImportService(database).accessError();
    if (access != null) throw StateError(access);
    final groups = <String, List<Map<String, String>>>{};
    for (final row in draft.rows) {
      groups.putIfAbsent(row['sale_no']!, () => []).add(row);
    }
    const maxBillsPerBatch = 25;
    final allEntries = groups.entries.toList();
    if (allEntries.length > maxBillsPerBatch) {
      var totalImported = 0;
      for (var offset = 0; offset < allEntries.length; offset += maxBillsPerBatch) {
        final chunkEntries = allEntries.sublist(
          offset,
          offset + maxBillsPerBatch > allEntries.length
              ? allEntries.length
              : offset + maxBillsPerBatch,
        );
        final chunkRows = [for (final e in chunkEntries) ...e.value];
        totalImported += await importHistory(
          SalesHistoryDraft(draft.filename, chunkRows, const []),
        );
      }
      return totalImported;
    }
    final batchUid = 'history-${_uid()}';
    final savedSaleIds = <int>[];
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    return foundation.commitEnvelope<int>(
      canonicalKey: SalesFunctionKeys.bulkImport,
      domain: 'sales_document',
      aggregateUid: batchUid,
      auditAction: 'IMPORT_SALES_HISTORY',
      commandBody: {
        'action': 'import_history',
        'fields': {'batch_uid': batchUid},
      },
      captureLocal: (txn, p) async => [
        ...await _captureSource(txn, p, 'ops_document_steps', batchUid),
        for (final id in savedSaleIds)
          ...await _captureSaleGraph(txn, p, saleId: id),
      ],
      writeLocal: (txn, live) async {
        final branchId = live.branchId;
        final admin = await AdministrationService(database).loadPolicy(txn);
        admin.requireFunction(AdminFunctionKeys.dataManagementOpen);
        admin.requireFunction(
          AdminFunctionKeys.dataManagementVerifyImportAccess,
        );
        if (!live.isSupervisor) {
          throw StateError('Only Owner/Manager can import sales history.');
        }
        for (final entry in groups.entries) {
          final exists = await txn.query(
            'pos_sales',
            columns: ['sale_id'],
            where: 'branch_id=? AND sale_no=?',
            whereArgs: [branchId, entry.key],
            limit: 1,
          );
          if (exists.isNotEmpty) {
            throw StateError('Duplicate bill number: ${entry.key}');
          }
          final rows = entry.value;
          final dateText = rows.first['posted_date']!;
          final parts = dateText.split('-').map(int.parse).toList();
          final date = DateTime.utc(parts[0], parts[1], parts[2], 6, 30);
          if (date.year != parts[0] ||
              date.month != parts[1] ||
              date.day != parts[2] ||
              date.millisecondsSinceEpoch > now) {
            throw StateError('Invalid historical invoice date: $dateText');
          }
          final phone = rows.first['customer_phone']!.trim();
          int? customerId;
          if (phone.isNotEmpty) {
            final matches = await txn.query(
              'mst_parties',
              columns: ['party_id'],
              where:
                  "tenant_uid=? AND phone=? AND party_type IN ('CUSTOMER','BOTH') "
                  'AND (branch_id IS NULL OR branch_id=?) '
                  'AND deleted_at_ms IS NULL',
              whereArgs: [database.tenantUid, phone, branchId],
              limit: 2,
            );
            if (matches.length != 1) {
              throw StateError('Unknown or ambiguous customer phone: $phone');
            }
            customerId = matches.single['party_id'] as int;
          }
          var subtotal = 0, discount = 0, tax = 0, paid = 0;
          final resolved = <Map<String, Object?>>[];
          final paymentRows = <SalesPaymentInput>[];
          for (final row in rows) {
            if (row['posted_date'] != dateText ||
                row['customer_phone']!.trim() != phone) {
              throw StateError(
                'Inconsistent date/customer on bill ${entry.key}',
              );
            }
            final product = await txn.rawQuery(
              'SELECT i.item_id,i.item_name,u.unit_code FROM mst_items i '
              'JOIN mst_units u ON u.unit_id=i.unit_id '
              'WHERE i.tenant_uid=? AND i.item_code=? AND i.deleted_at_ms IS NULL '
              'LIMIT 1',
              [database.tenantUid, row['item_code']],
            );
            if (product.length != 1) {
              throw StateError('Unknown product ${row['item_code']}');
            }
            final q = parseQty(row['qty']!);
            if (q <= 0) {
              throw StateError(
                'Historical quantity must be greater than zero.',
              );
            }
            final unit = parsePaise(row['unit_price']!);
            final off = parsePaise(
              row['discount']!.isEmpty ? '0' : row['discount']!,
            );
            final gst = parsePaise(row['tax']!.isEmpty ? '0' : row['tax']!);
            final base = lineBase(q, unit);
            if (off > base) {
              throw StateError('Historical discount exceeds line amount.');
            }
            subtotal += base;
            discount += off;
            tax += gst;
            resolved.add({
              'item_id': product.single['item_id'],
              'item_name_snapshot': product.single['item_name'],
              'unit_code_snapshot': product.single['unit_code'],
              'qty_milli': q,
              'unit_price_paise': unit,
              'discount_paise': off,
              'tax_paise': gst,
              'line_total_paise': base - off + gst,
            });
            final method = row['payment_method']!.toUpperCase();
            final amountText = row['paid_amount']!;
            if (method.isNotEmpty || amountText.isNotEmpty) {
              final payment = SalesPaymentInput(
                method: method,
                amountPaise: parsePaise(amountText),
              );
              _validatePayment(payment);
              if (payment.method != 'CASH') {
                throw StateError(
                  'Historical confirmed non-cash payments require '
                  'separate payment verification. Import CASH or leave blank.',
                );
              }
              paymentRows.add(payment);
              paid += payment.amountPaise;
            }
          }
          final total = subtotal - discount + tax;
          if (paid > total) {
            throw StateError(
              'Historical payment exceeds amount for ${entry.key}',
            );
          }
          final saleId = await txn.insert('pos_sales', {
            'sale_uid': _uid(),
            'branch_id': branchId,
            'customer_id': customerId,
            'sale_no': entry.key,
            'status': 'POSTED',
            'sub_total_paise': subtotal,
            'discount_paise': discount,
            'tax_paise': tax,
            'total_paise': total,
            'created_at_ms': date.millisecondsSinceEpoch,
            'posted_at_ms': date.millisecondsSinceEpoch,
          });
          var number = 0;
          for (final line in resolved) {
            await txn.insert('pos_sale_lines', {
              ...line,
              'sale_line_uid': _uid(),
              'sale_id': saleId,
              'line_no': ++number,
            });
          }
          for (final p in paymentRows) {
            await _insertPayment(
              txn,
              branchId,
              saleId,
              date.millisecondsSinceEpoch,
              p,
              linkCashSession: false,
            );
          }
          savedSaleIds.add(saleId);
        }
        await txn.insert('ops_document_steps', {
          'branch_id': branchId,
          'record_uid': batchUid,
          'request_key': batchUid,
          'step_kind': 'SALE_HISTORY_IMPORT',
          'state': 'DONE',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'note': jsonEncode({
            'bill_count': groups.length,
            'stock_effect': false,
            'current_cash_effect': false,
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
        return groups.length;
      },
    );
  }
}

class SalesTrendBucket {
  const SalesTrendBucket({required this.label, required this.amountPaise});
  final String label;
  final int amountPaise;
}

class SalesAnalyticsItemSummary {
  const SalesAnalyticsItemSummary({
    required this.itemId,
    required this.name,
    required this.unit,
    required this.qtyMilli,
    required this.amountPaise,
    required this.lineCount,
  });

  final int itemId;
  final String name;
  final String unit;
  final int qtyMilli;
  final int amountPaise;
  final int lineCount;
}

class SalesOverviewAnalytics {
  const SalesOverviewAnalytics({
    this.billCount = 0,
    this.totalSalesPaise = 0,
    this.totalQtyMilli = 0,
    this.collectedPaise = 0,
    this.duePaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.creditPaise = 0,
    this.trend = const [],
    this.topItems = const [],
    this.matchingBills = const [],
  });

  final int billCount;
  final int totalSalesPaise;
  final int totalQtyMilli;
  final int collectedPaise;
  final int duePaise;
  final int cashPaise;
  final int upiPaise;
  final int creditPaise;
  final List<SalesTrendBucket> trend;
  final List<SalesAnalyticsItemSummary> topItems;
  final List<Map<String, Object?>> matchingBills;

  int get avgBillPaise => billCount > 0 ? totalSalesPaise ~/ billCount : 0;
}
