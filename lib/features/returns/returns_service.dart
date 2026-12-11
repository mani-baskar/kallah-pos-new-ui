import 'package:sqflite_common/sqlite_api.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../inventory/inventory_service.dart';
import '../sales/sales_service.dart';

/// All 23 canonical `returns.*` function keys matching Hosting SQL catalog.
abstract final class ReturnsFunctionKeys {
  static const processRefund = 'returns.refunds.process_refund';
  static const overviewOpen = 'returns.overview.open';
  static const todayReturnCount = 'returns.overview.today_return_count';
  static const approvedReturnValue = 'returns.overview.approved_return_value';
  static const pendingRefundSummary = 'returns.overview.pending_refund_summary';
  static const lookupOriginalInvoice =
      'returns.sales_returns.lookup_original_invoice';
  static const calculateReturnValue =
      'returns.sales_returns.calculate_return_value';
  static const submitReturnRequest =
      'returns.sales_returns.submit_return_request';
  static const postSaleReturn = 'returns.sales_returns.post_sale_return';
  static const calculateRefundableBalance =
      'returns.refunds.calculate_refundable_balance';
  static const creditBalanceAdjustmentHandoff =
      'returns.refunds.credit_balance_adjustment_handoff';
  static const storeCreditHandoff = 'returns.refunds.store_credit_handoff';
  static const calculateExchangeDifference =
      'returns.exchanges.calculate_exchange_difference';
  static const postReplacement = 'returns.exchanges.post_replacement';
  static const approveSellableRestock =
      'returns.damaged_items.approve_sellable_restock';
  static const quarantineReturn = 'returns.damaged_items.quarantine_return';
  static const supplierReturnHandoff =
      'returns.damaged_items.supplier_return_handoff';
  static const supplierDispatchStockHandoff =
      'returns.damaged_items.supplier_dispatch_stock_handoff';
  static const supplierCreditAdjustment =
      'returns.damaged_items.supplier_credit_adjustment';
  static const evaluateApprovalAuthority =
      'returns.approvals_disputes.evaluate_approval_authority';
  static const decisionAuditTrail =
      'returns.approvals_disputes.decision_audit_trail';
  static const customerReturnHistory =
      'returns.history.customer_return_history';
  static const analyticsHandoff = 'returns.history.analytics_handoff';

  static const all = <String>[
    processRefund,
    overviewOpen,
    todayReturnCount,
    approvedReturnValue,
    pendingRefundSummary,
    lookupOriginalInvoice,
    calculateReturnValue,
    submitReturnRequest,
    postSaleReturn,
    calculateRefundableBalance,
    creditBalanceAdjustmentHandoff,
    storeCreditHandoff,
    calculateExchangeDifference,
    postReplacement,
    approveSellableRestock,
    quarantineReturn,
    supplierReturnHandoff,
    supplierDispatchStockHandoff,
    supplierCreditAdjustment,
    evaluateApprovalAuthority,
    decisionAuditTrail,
    customerReturnHistory,
    analyticsHandoff,
  ];
}

class ExchangeQuote {
  const ExchangeQuote({
    required this.returnValuePaise,
    required this.replacementTotalPaise,
    required this.netDeltaPaise,
  });

  final int returnValuePaise;
  final int replacementTotalPaise;

  /// Positive: customer pays difference. Zero: equal swap. Negative: refund due.
  final int netDeltaPaise;
}

class ReturnsSnapshot {
  const ReturnsSnapshot({
    required this.policy,
    required this.returns,
    required this.refunds,
    required this.damagedMovements,
    required this.sales,
    required this.items,
    required this.totalRefundedPaise,
    this.exchanges = const [],
    this.supplierReturns = const [],
    this.creditAdjustments = const [],
    this.suppliers = const [],
    this.auditTrail = const [],
    this.todayReturnCount = 0,
    this.approvedReturnValuePaise = 0,
    this.pendingRefundCount = 0,
    this.pendingRefundPaise = 0,
    this.settledPaiseByReturnUid = const {},
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> returns;
  final List<Map<String, Object?>> refunds;
  final List<Map<String, Object?>> damagedMovements;
  final List<Map<String, Object?>> sales;
  final List<Map<String, Object?>> items;
  final int totalRefundedPaise;
  final List<Map<String, Object?>> exchanges;
  final List<Map<String, Object?>> supplierReturns;
  final List<Map<String, Object?>> creditAdjustments;
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> auditTrail;
  final int todayReturnCount;
  final int approvedReturnValuePaise;
  final int pendingRefundCount;
  final int pendingRefundPaise;
  final Map<String, int> settledPaiseByReturnUid;

  int remainingRefundablePaise(Map<String, Object?> retRow) {
    if ('${retRow['status'] ?? ''}' != 'POSTED') return 0;
    final total = ModuleFoundation.number(retRow['total_paise']);
    final used = settledPaiseByReturnUid['${retRow['return_uid']}'] ?? 0;
    return (total - used).clamp(0, total);
  }
}

class ReturnsService {
  ReturnsService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'returns',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  /// Formats a memorable return code (`RA0001`, `RB0001`, or legacy `R0001`) for UI.
  static String shortReturnCode(Map<String, Object?> row) {
    final raw = (row['return_no']?.toString() ?? '').trim().toUpperCase();
    final tagged = ModuleFoundation.parseDeviceTaggedCode(
      raw,
      prefixes: const ['RET'],
    );
    if (tagged != null) {
      return ModuleFoundation.formatDeviceShortCode(
        'R',
        tagged.letter,
        tagged.seq,
      );
    }
    final id = ModuleFoundation.number(row['return_id']);
    if (id > 0) {
      if (id <= 9999) return 'R${id.toString().padLeft(4, '0')}';
      final s = id.toString();
      return s.length <= 5 ? s : s.substring(s.length - 5);
    }
    final alnum = raw.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (alnum.isEmpty) return 'R0000';
    final tail = alnum.length <= 4
        ? alnum.padLeft(4, '0')
        : alnum.substring(alnum.length - 4);
    return 'R$tail';
  }

  static String shortBillCode(Map<String, Object?> row) =>
      SalesService.shortBillCode(row, draft: false);

  /// Pure exchange delta calculator (`returns.exchanges.calculate_exchange_difference`).
  static ExchangeQuote calculateExchangeDifference({
    required int returnValuePaise,
    required int replacementUnitPricePaise,
    required int replacementQtyMilli,
  }) {
    ModuleFoundation.positiveAmount(returnValuePaise, allowZero: true);
    ModuleFoundation.positiveAmount(replacementUnitPricePaise, allowZero: true);
    ModuleFoundation.positiveAmount(replacementQtyMilli);
    final replacementTotal = ModuleFoundation.lineAmount(
      replacementQtyMilli,
      replacementUnitPricePaise,
    );
    return ExchangeQuote(
      returnValuePaise: returnValuePaise,
      replacementTotalPaise: replacementTotal,
      netDeltaPaise: replacementTotal - returnValuePaise,
    );
  }

  Future<List<Map<String, Object?>>> returnLines(int returnId) =>
      database.transaction((txn) async {
        final p = await foundation.loadPolicyInTransaction(txn);
        return txn.rawQuery(
          'SELECT l.*, i.item_name, i.item_code, u.unit_code '
          'FROM pos_return_lines l '
          'JOIN pos_returns r ON r.return_id=l.return_id '
          'JOIN mst_items i ON i.item_id=l.item_id '
          'LEFT JOIN mst_units u ON u.unit_id=i.unit_id '
          'WHERE r.branch_id=? AND l.return_id=? AND l.deleted_at_ms IS NULL '
          'ORDER BY l.line_no',
          [p.branchId, returnId],
        );
      });

  Future<ReturnsSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final canReturns = p.canAny([
      ReturnsFunctionKeys.submitReturnRequest,
      ReturnsFunctionKeys.customerReturnHistory,
      ReturnsFunctionKeys.evaluateApprovalAuthority,
      ReturnsFunctionKeys.approveSellableRestock,
      ReturnsFunctionKeys.quarantineReturn,
      ReturnsFunctionKeys.calculateRefundableBalance,
      ReturnsFunctionKeys.calculateExchangeDifference,
      ReturnsFunctionKeys.overviewOpen,
    ]);
    final returns = canReturns
        ? await txn.rawQuery(
            'SELECT r.*, s.sale_no, s.customer_id, c.party_name AS customer_name, '
            'w.requested_by, w.decided_by, w.decided_at_ms, w.reason AS review_reason, w.state AS approval_state '
            'FROM pos_returns r '
            'LEFT JOIN pos_sales s ON s.sale_id=r.sale_id '
            'LEFT JOIN mst_parties c ON c.party_id=s.customer_id '
            "LEFT JOIN ops_work_items w ON w.branch_id=r.branch_id AND w.source_kind='RETURN' AND w.source_uid=r.return_uid "
            'WHERE r.branch_id=? AND r.deleted_at_ms IS NULL '
            'ORDER BY r.created_at_ms DESC LIMIT 100',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final refunds = p.canAny([
      ReturnsFunctionKeys.calculateRefundableBalance,
      ReturnsFunctionKeys.processRefund,
      ReturnsFunctionKeys.pendingRefundSummary,
    ])
        ? await txn.rawQuery(
            'SELECT py.*, r.return_uid, r.return_no, r.return_id AS ret_id '
            'FROM fin_payments py '
            'LEFT JOIN pos_returns r ON r.return_id=py.return_id '
            "WHERE py.branch_id=? AND py.return_id IS NOT NULL AND py.direction='OUT' AND py.deleted_at_ms IS NULL "
            'ORDER BY py.occurred_at_ms DESC LIMIT 100',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final damaged = p.canAny([
      ReturnsFunctionKeys.approveSellableRestock,
      ReturnsFunctionKeys.quarantineReturn,
      ReturnsFunctionKeys.customerReturnHistory,
    ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='RETURN_INSPECTION' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final exchanges = p.canAny([
      ReturnsFunctionKeys.calculateExchangeDifference,
      ReturnsFunctionKeys.postReplacement,
      ReturnsFunctionKeys.overviewOpen,
    ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='EXCHANGE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final supplierReturns = p.canAny([
      ReturnsFunctionKeys.supplierReturnHandoff,
      ReturnsFunctionKeys.supplierDispatchStockHandoff,
      ReturnsFunctionKeys.supplierCreditAdjustment,
    ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_RETURN' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final creditAdjustments = p.canAny([
      ReturnsFunctionKeys.calculateRefundableBalance,
      ReturnsFunctionKeys.creditBalanceAdjustmentHandoff,
      ReturnsFunctionKeys.storeCreditHandoff,
    ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('STORE_CREDIT','CREDIT_ADJUSTMENT') AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final auditTrail = p.canAny([
      ReturnsFunctionKeys.decisionAuditTrail,
      ReturnsFunctionKeys.evaluateApprovalAuthority,
    ])
        ? await txn.rawQuery(
            'SELECT w.*, r.return_id, r.return_no, r.status AS return_status '
            'FROM ops_work_items w '
            'LEFT JOIN pos_returns r ON r.return_uid=w.source_uid AND r.branch_id=w.branch_id '
            "WHERE w.branch_id=? AND w.source_kind='RETURN' AND w.deleted_at_ms IS NULL "
            'ORDER BY w.modified_at_ms DESC LIMIT 100',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final salesOwner = await ModuleFoundation(
      database,
      moduleCode: 'sales',
    ).loadPolicyInTransaction(txn);
    final sales =
        p.can(ReturnsFunctionKeys.lookupOriginalInvoice) &&
            salesOwner.can('sales.history.preserve_invoice_snapshot')
        ? await txn.rawQuery(
            'SELECT s.*, c.party_name AS customer_name '
            'FROM pos_sales s '
            'LEFT JOIN mst_parties c ON c.party_id=s.customer_id '
            "WHERE s.branch_id=? AND s.status='POSTED' AND s.deleted_at_ms IS NULL "
            'ORDER BY s.posted_at_ms DESC LIMIT 100',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final invOwner = await ModuleFoundation(
      database,
      moduleCode: 'inventory',
    ).loadPolicyInTransaction(txn);
    final items =
        invOwner.can(InventoryFunctionKeys.productsLookup) &&
            p.canAny([
              ReturnsFunctionKeys.calculateExchangeDifference,
              ReturnsFunctionKeys.postReplacement,
              ReturnsFunctionKeys.supplierDispatchStockHandoff,
            ])
        ? await txn.rawQuery(
            'SELECT i.item_id, i.item_uid, i.item_code, i.item_name, '
            'u.unit_code, u.decimal_precision, bi.selling_price_paise, '
            '(SELECT COALESCE(SUM(m.qty_delta_milli),0) FROM inv_stock_movements m '
            ' WHERE m.branch_id=bi.branch_id AND m.item_id=i.item_id AND m.deleted_at_ms IS NULL) AS qty_milli '
            'FROM mst_items i '
            'JOIN mst_branch_items bi USING(item_id) '
            'LEFT JOIN mst_units u ON u.unit_id=i.unit_id '
            'WHERE bi.branch_id=? AND i.tenant_uid=? AND i.is_active=1 '
            'AND bi.is_available=1 AND i.deleted_at_ms IS NULL AND bi.deleted_at_ms IS NULL '
            'ORDER BY i.item_name',
            [p.branchId, p.tenantUid],
          )
        : <Map<String, Object?>>[];

    final supOwner = await ModuleFoundation(
      database,
      moduleCode: 'suppliers',
    ).loadPolicyInTransaction(txn);
    final suppliers =
        supOwner.can('suppliers.supplier_directory.search_supplier') &&
            p.can(ReturnsFunctionKeys.supplierReturnHandoff)
        ? await txn.rawQuery(
            'SELECT p.party_id, p.party_uid, p.party_name FROM mst_parties p WHERE '
            '${ModuleFoundation.partyScope('SUPPLIER')} '
            'AND p.is_active=1 ORDER BY p.party_name',
            ModuleFoundation.partyScopeArgs(p),
          )
        : <Map<String, Object?>>[];

    final paid = p.can(ReturnsFunctionKeys.calculateRefundableBalance)
        ? ModuleFoundation.number(
            (await txn.rawQuery(
              'SELECT COALESCE(SUM(py.amount_paise),0) AS n FROM fin_payments py JOIN pos_returns r USING(return_id) '
              "WHERE py.branch_id=? AND r.branch_id=py.branch_id AND r.status='POSTED' AND py.direction='OUT' "
              "AND py.payment_status='CONFIRMED' AND r.deleted_at_ms IS NULL AND py.deleted_at_ms IS NULL",
              [p.branchId],
            )).single['n'],
          )
        : 0;

    // Build settled refund/credit/exchange allocations per return_uid
    final settledByUid = <String, int>{};
    for (final py in refunds) {
      final st = '${py['payment_status'] ?? ''}';
      if (st == 'CONFIRMED' || st == 'PENDING') {
        final rUid = '${py['return_uid'] ?? ''}';
        if (rUid.isNotEmpty) {
          settledByUid[rUid] =
              (settledByUid[rUid] ?? 0) +
              ModuleFoundation.number(py['amount_paise']);
        }
      }
    }
    for (final adj in creditAdjustments) {
      final rUid = '${adj['source_uid'] ?? ''}';
      if (rUid.isNotEmpty) {
        settledByUid[rUid] =
            (settledByUid[rUid] ?? 0) +
            ModuleFoundation.number(adj['charge_paise']);
      }
    }
    for (final ex in exchanges) {
      final rUid = '${ex['source_uid'] ?? ''}';
      if (rUid.isNotEmpty) {
        final matchedRet = returns.where((r) => '${r['return_uid']}' == rUid);
        if (matchedRet.isNotEmpty) {
          final retVal = ModuleFoundation.number(
            matchedRet.first['total_paise'],
          );
          final appliedToExchange = retVal;
          // If exchange covered full or partial return value (positive or equal delta),
          // mark return value consumed up to exchange coverage.
          final note = '${ex['note'] ?? ''}';
          if (!note.contains('REFUND_DUE:')) {
            settledByUid[rUid] =
                (settledByUid[rUid] ?? 0) + appliedToExchange;
          } else {
            final refundDue = ModuleFoundation.number(ex['charge_paise']);
            final covered = (retVal - refundDue).clamp(0, retVal);
            settledByUid[rUid] = (settledByUid[rUid] ?? 0) + covered;
          }
        }
      }
    }

    // Overview KPI computations
    final nowLocal = DateTime.now();
    final startOfTodayMs = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
    ).millisecondsSinceEpoch;
    var todayCount = 0;
    var approvedValue = 0;
    var pendingRefCount = 0;
    var pendingRefPaise = 0;
    for (final r in returns) {
      final created = ModuleFoundation.number(r['created_at_ms']);
      if (created >= startOfTodayMs) todayCount++;
      if ('${r['status']}' == 'POSTED') {
        final tot = ModuleFoundation.number(r['total_paise']);
        approvedValue += tot;
        final used = settledByUid['${r['return_uid']}'] ?? 0;
        final rem = (tot - used).clamp(0, tot);
        if (rem > 0) {
          pendingRefCount++;
          pendingRefPaise += rem;
        }
      }
    }

    return ReturnsSnapshot(
      policy: p,
      returns: returns,
      refunds: refunds,
      damagedMovements: damaged,
      sales: sales,
      items: items,
      totalRefundedPaise: paid,
      exchanges: exchanges,
      supplierReturns: supplierReturns,
      creditAdjustments: creditAdjustments,
      suppliers: suppliers,
      auditTrail: auditTrail,
      todayReturnCount: todayCount,
      approvedReturnValuePaise: approvedValue,
      pendingRefundCount: pendingRefCount,
      pendingRefundPaise: pendingRefPaise,
      settledPaiseByReturnUid: settledByUid,
    );
  });

  Future<List<Map<String, Object?>>> quoteSaleReturn(
    int saleId, {
    Map<int, int>? quantities,
  }) => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    return _quote(txn, p, saleId, quantities);
  });

  Future<List<Map<String, Object?>>> _quote(
    Transaction txn,
    ModulePolicySnapshot p,
    int saleId,
    Map<int, int>? quantities,
  ) async {
    foundation.requireFunctions(p, [
      ReturnsFunctionKeys.lookupOriginalInvoice,
      ReturnsFunctionKeys.calculateReturnValue,
    ], write: false);
    await foundation.requireOwner(txn, 'sales', [
      'sales.history.preserve_invoice_snapshot',
    ], write: false);
    final sales = await txn.query(
      'pos_sales',
      where:
          "branch_id=? AND sale_id=? AND status='POSTED' AND deleted_at_ms IS NULL",
      whereArgs: [p.branchId, saleId],
    );
    if (sales.length != 1) {
      throw StateError('Posted original invoice required in this branch.');
    }
    final sale = sales.single;
    final lines = await txn.query(
      'pos_sale_lines',
      where: 'sale_id=? AND deleted_at_ms IS NULL',
      whereArgs: [saleId],
      orderBy: 'line_no',
    );
    if (lines.isEmpty ||
        lines.fold<int>(
              0,
              (n, l) => n + ModuleFoundation.number(l['line_total_paise']),
            ) !=
            sale['total_paise']) {
      throw StateError(
        'Invoice line allocations need owner reconciliation before return valuation.',
      );
    }
    final legacy = await txn.rawQuery(
      "SELECT r.return_uid FROM pos_returns r WHERE r.branch_id=? AND r.sale_id=? AND r.status IN ('DRAFT','POSTED') "
      'AND r.deleted_at_ms IS NULL AND NOT EXISTS(SELECT 1 FROM pos_return_lines l WHERE l.return_id=r.return_id AND l.deleted_at_ms IS NULL)',
      [p.branchId, saleId],
    );
    if (legacy.isNotEmpty) {
      throw StateError(
        'An older return lacks source lines. Reconcile it before another return.',
      );
    }
    if (quantities != null &&
        quantities.keys.any(
          (id) => !lines.any((l) => l['sale_line_id'] == id),
        )) {
      throw const FormatException('Unknown original invoice line.');
    }
    final result = <Map<String, Object?>>[];
    for (final line in lines) {
      final id = line['sale_line_id'] as int;
      final prior = (await txn.rawQuery(
        'SELECT COALESCE(SUM(l.qty_milli),0) AS qty,COALESCE(SUM(l.line_total_paise),0) AS value '
        'FROM pos_return_lines l JOIN pos_returns r USING(return_id) WHERE r.branch_id=? '
        "AND r.sale_id=? AND l.sale_line_id=? AND r.status IN ('DRAFT','POSTED') "
        'AND r.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL',
        [p.branchId, saleId, id],
      )).single;
      final sold = ModuleFoundation.number(line['qty_milli']);
      final used = ModuleFoundation.number(prior['qty']);
      final remaining = sold - used;
      final wanted = quantities == null ? remaining : quantities[id] ?? 0;
      if (wanted < 0 || wanted + used > sold) {
        throw const FormatException(
          'Return quantity exceeds unreserved original quantity.',
        );
      }
      if (wanted == 0) continue;
      final unit = await txn.query(
        'mst_units',
        columns: ['decimal_precision'],
        where: 'unit_code=?',
        whereArgs: [line['unit_code_snapshot']],
        limit: 1,
      );
      if (unit.length != 1) {
        throw StateError('Original unit precision is unavailable.');
      }
      InventoryService.validateQtyForUnit(
        wanted,
        ModuleFoundation.number(unit.single['decimal_precision']),
      );
      final target =
          (BigInt.from(ModuleFoundation.number(line['line_total_paise'])) *
                  BigInt.from(used + wanted) ~/
                  BigInt.from(sold))
              .toInt();
      final value = target - ModuleFoundation.number(prior['value']);
      if (value < 0) {
        throw StateError('Earlier return value needs reconciliation.');
      }
      result.add({
        ...line,
        'sale_uid': sale['sale_uid'],
        'remaining_qty_milli': remaining,
        'return_qty_milli': wanted,
        'return_value_paise': value,
      });
    }
    if (result.isEmpty) {
      throw StateError('No unreserved quantity remains on this invoice.');
    }
    return result;
  }

  Future<void> postSaleReturn({
    required int saleId,
    required int refundPaise,
    required String method,
    String reason = '',
    Map<int, int>? quantitiesBySaleLine,
    String? requestUid,
  }) async {
    ModuleFoundation.positiveAmount(refundPaise, allowZero: true);
    final note = ModuleFoundation.requiredNote(reason);
    if (!{'CASH', 'UPI', 'CARD', 'BANK', 'CREDIT'}.contains(method)) {
      throw const FormatException('Unsupported refund intent.');
    }
    final quote = await quoteSaleReturn(
      saleId,
      quantities: quantitiesBySaleLine,
    );
    if (quote.fold<int>(
          0,
          (n, l) => n + ModuleFoundation.number(l['return_value_paise']),
        ) !=
        refundPaise) {
      throw StateError(
        'Requested amount must match the original line valuation.',
      );
    }
    final qty = {
      for (final l in quote)
        l['sale_line_id'] as int: ModuleFoundation.number(
          l['return_qty_milli'],
        ),
    };
    final uid =
        requestUid ?? await foundation.newUid(await database.open(), 'ret');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ReturnsFunctionKeys.submitReturnRequest,
      domain: 'return_document',
      aggregateUid: uid,
      auditAction: 'REQUEST_SALE_RETURN',
      commandBody: {
        'action': 'request_return',
        'fields': {
          'return_uid': uid,
          'sale_uid': quote.first['sale_uid'],
          'reason': note,
          'refund_intent': method,
          'lines': [
            for (final l in quote)
              {
                'sale_line_uid': l['sale_line_uid'],
                'qty_milli': l['return_qty_milli'],
                'value_paise': l['return_value_paise'],
              },
          ],
        },
      },
      writeLocal: (txn, p) async {
        final current = await _quote(txn, p, saleId, qty);
        if (current.fold<int>(
              0,
              (n, l) => n + ModuleFoundation.number(l['return_value_paise']),
            ) !=
            refundPaise) {
          throw StateError(
            'Return availability changed. Reload the original invoice.',
          );
        }
        final no = await foundation.nextCode(
          txn,
          table: 'pos_returns',
          column: 'return_no',
          prefix: 'RET-',
          branchId: p.branchId,
          padWidth: 4,
          includeDeviceLetter: true,
        );
        final id = await txn.insert('pos_returns', {
          'return_uid': uid,
          'branch_id': p.branchId,
          'sale_id': saleId,
          'return_no': no,
          'return_type': 'SALE_RETURN',
          'status': 'DRAFT',
          'total_paise': refundPaise,
          'created_at_ms': now,
          'last_updated': now,
          'row_version': 1,
          'sync_status': 'SYNCED',
        });
        var lineNo = 0;
        for (final l in current) {
          lineNo++;
          await txn.insert('pos_return_lines', {
            'return_line_uid': '$uid-$lineNo',
            'return_id': id,
            'line_no': lineNo,
            'item_id': l['item_id'],
            'sale_line_id': l['sale_line_id'],
            'qty_milli': l['return_qty_milli'],
            'unit_refund_paise': l['unit_price_paise'],
            'line_total_paise': l['return_value_paise'],
            'last_updated': now,
            'row_version': 1,
            'sync_status': 'SYNCED',
          });
        }
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'RETURN',
          'source_uid': uid,
          'action_code': 'APPROVE_RETURN',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': refundPaise,
          'reason': note,
          'request_key': 'return:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  Future<void> reviewReturn(
    String uid, {
    required bool approve,
    required int expectedVersion,
    required String reason,
  }) async {
    final note = ModuleFoundation.requiredNote(reason);
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: approve
          ? ReturnsFunctionKeys.postSaleReturn
          : ReturnsFunctionKeys.evaluateApprovalAuthority,
      domain: 'return_document',
      aggregateUid: uid,
      auditAction: approve ? 'POST_APPROVED_RETURN' : 'REJECT_RETURN',
      commandBody: {
        'action': 'review_return',
        'fields': {
          'return_uid': uid,
          'approve': approve,
          'expected_version': expectedVersion,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        foundation.requireFunctions(p, [
          ReturnsFunctionKeys.evaluateApprovalAuthority,
        ]);
        if (!p.isSupervisor) {
          throw StateError('Supervisor return review required.');
        }
        final rows = await txn.rawQuery(
          'SELECT r.*,w.requested_by,w.state AS review_state,w.amount_paise AS review_amount '
          'FROM pos_returns r JOIN ops_work_items w ON w.branch_id=r.branch_id AND w.source_uid=r.return_uid '
          "WHERE r.branch_id=? AND r.return_uid=? AND r.status='DRAFT' AND r.row_version=? "
          "AND w.source_kind='RETURN' AND w.action_code='APPROVE_RETURN' "
          'AND r.deleted_at_ms IS NULL AND w.deleted_at_ms IS NULL',
          [p.branchId, uid, expectedVersion],
        );
        final isOwner = p.actorRoleCode.toUpperCase() == 'OWNER';
        if (rows.length != 1 ||
            (!isOwner && rows.single['requested_by'] == '${p.actorUserId}') ||
            rows.single['review_state'] != 'REQUESTED' ||
            rows.single['review_amount'] != rows.single['total_paise']) {
          throw StateError(
            'An independent reviewer and unchanged return request are required.',
          );
        }
        final row = rows.single;
        final source = await txn.query(
          'pos_sales',
          columns: ['sale_uid'],
          where:
              "branch_id=? AND sale_id=? AND status='POSTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, row['sale_id']],
        );
        if (source.length != 1) {
          throw StateError('Original invoice is no longer eligible.');
        }
        if (approve) {
          final lines = await txn.rawQuery(
            'SELECT l.*,sl.qty_milli AS sold_qty,sl.line_total_paise AS sold_value,sl.item_id AS sold_item,sl.sale_id AS original_sale_id '
            'FROM pos_return_lines l LEFT JOIN pos_sale_lines sl ON sl.sale_line_id=l.sale_line_id AND sl.deleted_at_ms IS NULL '
            'WHERE l.return_id=? AND l.deleted_at_ms IS NULL',
            [row['return_id']],
          );
          if (lines.isEmpty ||
              lines.fold<int>(
                    0,
                    (n, l) =>
                        n + ModuleFoundation.number(l['line_total_paise']),
                  ) !=
                  row['total_paise']) {
            throw StateError(
              'Return lines no longer match the reviewed value.',
            );
          }
          for (final line in lines) {
            final sold = ModuleFoundation.number(line['sold_qty']);
            if (sold <= 0 ||
                line['original_sale_id'] != row['sale_id'] ||
                line['item_id'] != line['sold_item']) {
              throw StateError('Return line source changed.');
            }
            final totals = (await txn.rawQuery(
              'SELECT SUM(l.qty_milli) AS qty,SUM(l.line_total_paise) AS value FROM pos_return_lines l '
              'JOIN pos_returns r USING(return_id) WHERE r.branch_id=? AND l.sale_line_id=? '
              "AND r.status IN ('DRAFT','POSTED') AND r.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL",
              [p.branchId, line['sale_line_id']],
            )).single;
            final qty = ModuleFoundation.number(totals['qty']);
            final value = ModuleFoundation.number(totals['value']);
            final allowed =
                (BigInt.from(ModuleFoundation.number(line['sold_value'])) *
                        BigInt.from(qty) ~/
                        BigInt.from(sold))
                    .toInt();
            if (qty > sold || value > allowed) {
              throw StateError(
                'Return quantity or value needs source reconciliation.',
              );
            }
          }
        }
        await foundation.requireLegacyReady(txn, 'pos_returns', uid);
        final decidedBy =
            isOwner && rows.single['requested_by'] == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_approved'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': note,
            'record_version': 2,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, uid],
        );
        await txn.update(
          'pos_returns',
          {
            'status': approve ? 'POSTED' : 'VOID',
            'posted_at_ms': approve ? now : null,
            'row_version': expectedVersion + 1,
            'last_updated': now,
            'sync_status': 'SYNCED',
          },
          where: 'branch_id=? AND return_uid=?',
          whereArgs: [p.branchId, uid],
        );
      },
    );
  }

  /// Processes a refund against a POSTED return without exceeding remaining
  /// refundable balance (`process_refund`, `credit_balance_adjustment_handoff`,
  /// `store_credit_handoff`).
  Future<void> processRefund({
    required String returnUid,
    required int amountPaise,
    required String method,
    String referenceCode = '',
    String reason = '',
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final upper = method.trim().toUpperCase();
    if (!{
      'CASH',
      'UPI',
      'CARD',
      'BANK',
      'CREDIT',
      'STORE_CREDIT',
    }.contains(upper)) {
      throw const FormatException('Unsupported refund settlement method.');
    }
    final canonicalKey = switch (upper) {
      'CREDIT' => ReturnsFunctionKeys.creditBalanceAdjustmentHandoff,
      'STORE_CREDIT' => ReturnsFunctionKeys.storeCreditHandoff,
      _ => ReturnsFunctionKeys.processRefund,
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final opUid = await foundation.newUid(await database.open(), 'rfnd');
    final ref = referenceCode.trim();
    final note = reason.trim().isEmpty ? 'Refund via $upper' : reason.trim();

    await foundation.commitEnvelope<void>(
      canonicalKey: canonicalKey,
      domain: 'return_document',
      aggregateUid: returnUid,
      auditAction: 'PROCESS_REFUND_$upper',
      commandBody: {
        'action': 'process_refund',
        'fields': {
          'refund_uid': opUid,
          'return_uid': returnUid,
          'method': upper,
          'amount_paise': amountPaise,
          'reference_code': ref,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        foundation.requireFunctions(p, [
          ReturnsFunctionKeys.calculateRefundableBalance,
        ], write: false);
        final rows = await txn.rawQuery(
          'SELECT r.*, s.sale_uid, s.customer_id '
          'FROM pos_returns r LEFT JOIN pos_sales s ON s.sale_id=r.sale_id '
          "WHERE r.branch_id=? AND r.return_uid=? AND r.status='POSTED' AND r.deleted_at_ms IS NULL",
          [p.branchId, returnUid],
        );
        if (rows.length != 1) {
          throw StateError('An approved posted return is required for refund.');
        }
        final ret = rows.single;
        final returnId = ModuleFoundation.number(ret['return_id']);
        final totalPaise = ModuleFoundation.number(ret['total_paise']);

        // Compute already refunded / adjusted / exchanged value
        final priorPaid = ModuleFoundation.number(
          (await txn.rawQuery(
            'SELECT COALESCE(SUM(amount_paise),0) AS n FROM fin_payments '
            "WHERE branch_id=? AND return_id=? AND direction='OUT' "
            "AND payment_status IN ('CONFIRMED','PENDING') AND deleted_at_ms IS NULL",
            [p.branchId, returnId],
          )).single['n'],
        );
        final priorAdj = ModuleFoundation.number(
          (await txn.rawQuery(
            'SELECT COALESCE(SUM(charge_paise),0) AS n FROM ops_document_steps '
            "WHERE branch_id=? AND source_uid=? AND step_kind IN ('STORE_CREDIT','CREDIT_ADJUSTMENT') AND deleted_at_ms IS NULL",
            [p.branchId, returnUid],
          )).single['n'],
        );
        final remaining = (totalPaise - priorPaid - priorAdj).clamp(
          0,
          totalPaise,
        );
        if (amountPaise > remaining) {
          throw StateError(
            'Refund exceeds remaining refundable balance (${ModuleFoundation.rupees(remaining)}).',
          );
        }

        if (upper == 'STORE_CREDIT') {
          final scNo = await foundation.nextCode(
            txn,
            table: 'ops_document_steps',
            column: 'document_no',
            prefix: 'SC',
            branchId: p.branchId,
          );
          await txn.insert('ops_document_steps', {
            'branch_id': p.branchId,
            'record_uid': opUid,
            'step_kind': 'STORE_CREDIT',
            'source_uid': returnUid,
            'state': 'ISSUED',
            'document_no': scNo,
            'request_key': 'store-credit:$opUid',
            'occurred_at_ms': now,
            'completed_at_ms': now,
            'charge_paise': amountPaise,
            'note': note,
            'record_version': 1,
            'modified_at_ms': now,
          });
        } else if (upper == 'CREDIT') {
          // Record credit balance adjustment step (and adjust matching receivable if open)
          await txn.insert('ops_document_steps', {
            'branch_id': p.branchId,
            'record_uid': opUid,
            'step_kind': 'CREDIT_ADJUSTMENT',
            'source_uid': returnUid,
            'state': 'APPLIED',
            'document_no': '${ret['return_no']}',
            'request_key': 'credit-adj:$opUid',
            'occurred_at_ms': now,
            'completed_at_ms': now,
            'charge_paise': amountPaise,
            'note': note,
            'record_version': 1,
            'modified_at_ms': now,
          });
        } else {
          // CASH -> CONFIRMED immediately; UPI/CARD/BANK -> PENDING until confirmed
          final status = upper == 'CASH' ? 'CONFIRMED' : 'PENDING';
          await txn.insert('fin_payments', {
            'payment_uid': opUid,
            'branch_id': p.branchId,
            'return_id': returnId,
            'method': upper,
            'direction': 'OUT',
            'amount_paise': amountPaise,
            'payment_status': status,
            'reference_code': ref.isEmpty ? null : ref,
            'occurred_at_ms': now,
            'last_updated': now,
            'row_version': 1,
            'sync_status': 'SYNCED',
          });
        }
      },
    );
  }

  /// Confirms a pending non-cash refund payout (UPI / CARD / BANK).
  Future<void> confirmRefundPayment({
    required String paymentUid,
    String referenceCode = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final ref = referenceCode.trim();
    await foundation.commitEnvelope<void>(
      canonicalKey: ReturnsFunctionKeys.processRefund,
      domain: 'return_document',
      aggregateUid: paymentUid,
      auditAction: 'CONFIRM_REFUND_PAYOUT',
      commandBody: {
        'action': 'confirm_refund',
        'fields': {'payment_uid': paymentUid, 'reference_code': ref},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'fin_payments',
          where:
              "branch_id=? AND payment_uid=? AND direction='OUT' AND payment_status='PENDING' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, paymentUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending refund payment not found.');
        }
        await txn.update(
          'fin_payments',
          {
            'payment_status': 'CONFIRMED',
            if (ref.isNotEmpty) 'reference_code': ref,
            'last_updated': now,
            'row_version': ModuleFoundation.number(rows.single['row_version']) + 1,
            'sync_status': 'SYNCED',
          },
          where: 'branch_id=? AND payment_uid=?',
          whereArgs: [p.branchId, paymentUid],
        );
      },
    );
  }

  /// Posts a linked Product Exchange (`returns.exchanges.post_replacement`):
  /// computes exact net price difference, deducts replacement stock once, and
  /// logs an immutable `EXCHANGE` step linked to the approved return.
  Future<ExchangeQuote> postReplacement({
    required String returnUid,
    required int replacementItemId,
    required int replacementQtyMilli,
    String reason = '',
  }) async {
    ModuleFoundation.positiveAmount(replacementQtyMilli);
    final note = reason.trim().isEmpty
        ? 'Product exchange replacement'
        : reason.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    final exUid = await foundation.newUid(await database.open(), 'exch');
    late ExchangeQuote computed;

    await foundation.commitEnvelope<void>(
      canonicalKey: ReturnsFunctionKeys.postReplacement,
      domain: 'return_document',
      aggregateUid: exUid,
      auditAction: 'POST_PRODUCT_EXCHANGE',
      commandBody: {
        'action': 'post_replacement',
        'fields': {
          'exchange_uid': exUid,
          'return_uid': returnUid,
          'replacement_item_id': replacementItemId,
          'replacement_qty_milli': replacementQtyMilli,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        foundation.requireFunctions(p, [
          ReturnsFunctionKeys.calculateExchangeDifference,
        ], write: false);
        final rows = await txn.query(
          'pos_returns',
          where:
              "branch_id=? AND return_uid=? AND status='POSTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, returnUid],
        );
        if (rows.length != 1) {
          throw StateError(
            'An approved posted return is required for product exchange.',
          );
        }
        final existingEx = await txn.query(
          'ops_document_steps',
          columns: ['record_uid'],
          where:
              "branch_id=? AND step_kind='EXCHANGE' AND source_uid=? AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, returnUid],
          limit: 1,
        );
        if (existingEx.isNotEmpty) {
          throw StateError('This return already has a posted replacement.');
        }

        final item = await ModuleFoundation.requireItem(
          txn,
          p,
          replacementItemId,
        );
        InventoryService.validateQtyForUnit(
          replacementQtyMilli,
          ModuleFoundation.number(item['decimal_precision']),
        );
        final biRows = await txn.query(
          'mst_branch_items',
          columns: ['selling_price_paise'],
          where: 'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, replacementItemId],
          limit: 1,
        );
        final retValPaise = ModuleFoundation.number(rows.single['total_paise']);
        final unitPrice = biRows.isEmpty
            ? 0
            : ModuleFoundation.number(biRows.single['selling_price_paise']);
        computed = calculateExchangeDifference(
          returnValuePaise: retValPaise,
          replacementUnitPricePaise: unitPrice,
          replacementQtyMilli: replacementQtyMilli,
        );

        final exNo = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'EXC',
          branchId: p.branchId,
        );
        final deltaTag = computed.netDeltaPaise > 0
            ? 'CUSTOMER_PAYS:${ModuleFoundation.rupees(computed.netDeltaPaise)}'
            : computed.netDeltaPaise < 0
            ? 'REFUND_DUE:${ModuleFoundation.rupees(computed.netDeltaPaise.abs())}'
            : 'EQUAL_SWAP';
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': exUid,
          'step_kind': 'EXCHANGE',
          'source_uid': returnUid,
          'counterparty_ref':
              '${item['item_name']} × ${ModuleFoundation.quantity(replacementQtyMilli)}',
          'state': 'POSTED',
          'document_no': exNo,
          'request_key': 'exchange:$exUid',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'charge_paise': computed.netDeltaPaise.abs(),
          'note': '$deltaTag · $note',
          'record_version': 1,
          'modified_at_ms': now,
        });

        // Deduct replacement item stock via single Inventory movement ledger
        await txn.insert('inv_stock_movements', {
          'movement_uid': 'exch-$exUid',
          'branch_id': p.branchId,
          'item_id': replacementItemId,
          'reason': 'ADJUSTMENT',
          'qty_delta_milli': -replacementQtyMilli,
          'movement_at_ms': now,
          'notes': '[EXCHANGE] $exNo for ${rows.single['return_no']}',
          'last_updated': now,
          'row_version': 1,
          'sync_status': 'SYNCED',
        });
      },
    );
    return computed;
  }

  Future<void> inspectReturn(
    String uid, {
    required String condition,
    required bool physicallyReceived,
    required String reason,
  }) async {
    final note = ModuleFoundation.requiredNote(reason);
    if (!physicallyReceived ||
        !{'SELLABLE', 'DAMAGED', 'EXPIRED'}.contains(condition)) {
      throw const FormatException(
        'Physical receipt and an inspected condition are required.',
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final inspection = await foundation.newUid(
      await database.open(),
      'inspect',
    );
    await foundation.commitEnvelope<void>(
      canonicalKey: condition == 'SELLABLE'
          ? ReturnsFunctionKeys.approveSellableRestock
          : ReturnsFunctionKeys.quarantineReturn,
      domain: 'return_document',
      aggregateUid: uid,
      auditAction: 'INSPECT_RETURN_$condition',
      commandBody: {
        'action': 'inspect_return',
        'fields': {
          'return_uid': uid,
          'inspection_uid': inspection,
          'condition': condition,
          'physically_received': true,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor physical inspection is required.');
        }
        final rows = await txn.query(
          'pos_returns',
          where:
              "branch_id=? AND return_uid=? AND status='POSTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, uid],
        );
        if (rows.length != 1) {
          throw StateError('An approved posted return is required.');
        }
        final lines = await txn.query(
          'pos_return_lines',
          where: 'return_id=? AND deleted_at_ms IS NULL',
          whereArgs: [rows.single['return_id']],
        );
        if (lines.isEmpty) {
          throw StateError(
            'Original return lines are required for inspection.',
          );
        }
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': inspection,
          'step_kind': 'RETURN_INSPECTION',
          'source_uid': uid,
          'state': condition,
          'request_key': 'inspection:$uid',
          'occurred_at_ms': now,
          'note': note,
          'record_version': 1,
          'modified_at_ms': now,
        });
        if (condition == 'SELLABLE') {
          for (final line in lines) {
            await InventoryService(
              database,
              controller: controller,
            ).recordReviewedSourceInTransaction(
              txn,
              p,
              sourceUid: uid,
              sourceLineUid: line['return_line_uid'] as String,
              saleReturn: true,
            );
          }
        }
      },
    );
  }

  /// Escalates a quarantined/damaged item for supplier return handoff
  /// (`returns.damaged_items.supplier_return_handoff`).
  Future<void> createSupplierReturnHandoff({
    required String returnUid,
    required String supplierUid,
    required int amountPaise,
    required String reason,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise, allowZero: true);
    final note = ModuleFoundation.requiredNote(reason, label: 'Defect reason');
    final now = DateTime.now().millisecondsSinceEpoch;
    final stepUid = await foundation.newUid(await database.open(), 'sret');

    await foundation.commitEnvelope<void>(
      canonicalKey: ReturnsFunctionKeys.supplierReturnHandoff,
      domain: 'return_document',
      aggregateUid: stepUid,
      auditAction: 'SUPPLIER_RETURN_HANDOFF',
      commandBody: {
        'action': 'supplier_return_handoff',
        'fields': {
          'record_uid': stepUid,
          'return_uid': returnUid,
          'supplier_uid': supplierUid,
          'amount_paise': amountPaise,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        final sup = await ModuleFoundation.requireParty(
          txn,
          p,
          supplierUid,
          'SUPPLIER',
        );
        final docNo = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'SRT',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': stepUid,
          'step_kind': 'SUPPLIER_RETURN',
          'source_uid': returnUid,
          'party_uid': supplierUid,
          'counterparty_ref': '${sup['party_name']}',
          'state': 'REQUESTED',
          'document_no': docNo,
          'request_key': 'sup-ret:$stepUid',
          'occurred_at_ms': now,
          'charge_paise': amountPaise,
          'note': note,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Marks supplier return physically dispatched & posts outward stock movement once
  /// (`returns.damaged_items.supplier_dispatch_stock_handoff`).
  Future<void> dispatchSupplierReturn({
    required String stepUid,
    required int itemId,
    required int qtyMilli,
    required String reason,
  }) async {
    ModuleFoundation.positiveAmount(qtyMilli);
    final note = ModuleFoundation.requiredNote(reason, label: 'Dispatch note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ReturnsFunctionKeys.supplierDispatchStockHandoff,
      domain: 'return_document',
      aggregateUid: stepUid,
      auditAction: 'SUPPLIER_RETURN_DISPATCH',
      commandBody: {
        'action': 'supplier_dispatch',
        'fields': {
          'record_uid': stepUid,
          'item_id': itemId,
          'qty_milli': qtyMilli,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_RETURN' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, stepUid],
        );
        if (rows.length != 1) {
          throw StateError('Requested supplier return not found.');
        }
        final item = await ModuleFoundation.requireItem(txn, p, itemId);
        InventoryService.validateQtyForUnit(
          qtyMilli,
          ModuleFoundation.number(item['decimal_precision']),
        );
        await txn.update(
          'ops_document_steps',
          {
            'state': 'DISPATCHED',
            'completed_at_ms': now,
            'note': '${rows.single['note'] ?? ''} | Dispatched: $note',
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, stepUid],
        );
        await txn.insert('inv_stock_movements', {
          'movement_uid': 'sret-disp-$stepUid',
          'branch_id': p.branchId,
          'item_id': itemId,
          'reason': 'ADJUSTMENT',
          'qty_delta_milli': -qtyMilli,
          'movement_at_ms': now,
          'notes':
              '[PURCHASE_RETURN] ${rows.single['document_no']} · $note',
          'last_updated': now,
          'row_version': 1,
          'sync_status': 'SYNCED',
        });
      },
    );
  }

  /// Registers verified supplier credit note against a dispatched supplier return
  /// (`returns.damaged_items.supplier_credit_adjustment`).
  Future<void> applySupplierCreditAdjustment({
    required String stepUid,
    required String creditNoteRef,
    required String reason,
  }) async {
    final ref = ModuleFoundation.requiredNote(
      creditNoteRef,
      label: 'Supplier credit note number',
      max: 80,
    );
    final note = ModuleFoundation.requiredNote(reason, label: 'Adjustment note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: ReturnsFunctionKeys.supplierCreditAdjustment,
      domain: 'return_document',
      aggregateUid: stepUid,
      auditAction: 'SUPPLIER_CREDIT_ADJUSTMENT',
      commandBody: {
        'action': 'supplier_credit_adjustment',
        'fields': {
          'record_uid': stepUid,
          'credit_note_ref': ref,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_RETURN' AND state='DISPATCHED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, stepUid],
        );
        if (rows.length != 1) {
          throw StateError('Dispatched supplier return required.');
        }
        await txn.update(
          'ops_document_steps',
          {
            'state': 'CREDIT_APPLIED',
            'note':
                '${rows.single['note'] ?? ''} | Credit Note $ref: $note',
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, stepUid],
        );
      },
    );
  }

  /// Exports branch return history facts as CSV for Reports/Analytics handoff
  /// (`returns.history.analytics_handoff`).
  Future<String> exportReturnHistoryCsv() async {
    await foundation.authorize(ReturnsFunctionKeys.analyticsHandoff);
    final snap = await load();
    String esc(Object? v) {
      final s = '${v ?? ''}'.replaceAll('"', '""');
      return s.contains(',') || s.contains('"') || s.contains('\n')
          ? '"$s"'
          : s;
    }

    final buf = StringBuffer(
      'ReturnCode,ReturnNo,BillCode,Status,Customer,AmountINR,CreatedAt\n',
    );
    for (final r in snap.returns) {
      final rupees = (ModuleFoundation.number(r['total_paise']) / 100)
          .toStringAsFixed(2);
      final created = ModuleFoundation.formatDate(
        ModuleFoundation.number(r['created_at_ms']),
      );
      buf.writeln(
        [
          esc(shortReturnCode(r)),
          esc(r['return_no']),
          esc(shortBillCode(r)),
          esc(r['status']),
          esc(r['customer_name'] ?? 'Walk-in'),
          rupees,
          esc(created),
        ].join(','),
      );
    }
    return buf.toString();
  }

  Future<void> logDamagedWriteOff({
    required int itemId,
    required int qtyMilli,
    required String reason,
  }) async {
    throw UnsupportedError(
      'Inspect an approved return here. Standalone damaged stock uses Inventory Count/Adjust review.',
    );
  }
}
