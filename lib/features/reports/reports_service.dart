import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 23 canonical `reports.*` function keys enforced fail-closed (including Primary Owner).
abstract final class ReportsFunctionKeys {
  // 1. Overview (3)
  static const overviewOpen = 'reports.overview.open';
  static const overviewBranchNavigation =
      'reports.overview.branch_reports_navigation';
  static const overviewSourceCoverageNotice =
      'reports.overview.source_coverage_notice';

  // 2. Sales & Profit (3)
  static const salesReturnAdjustedRevenue =
      'reports.sales_profit.return_adjusted_revenue';
  static const salesProfit = 'reports.sales_profit.invoice_profit_detail';
  static const salesPeriodVariance =
      'reports.sales_profit.period_sales_variance';

  // 3. Inventory & Purchase (4)
  static const inventoryPurchase =
      'reports.inventory_purchase.stock_valuation_bridge';
  static const inventoryStockAgeing = 'reports.inventory_purchase.stock_ageing';
  static const inventoryPurchasePriceVariance =
      'reports.inventory_purchase.purchase_price_variance';
  static const inventorySupplierPerformance =
      'reports.inventory_purchase.supplier_performance_report';

  // 4. Financial & Tax (3)
  static const financialTax = 'reports.financial_tax.branch_profit_loss';
  static const financialCashIncomeBridge =
      'reports.financial_tax.cash_movement_income_bridge';
  static const financialTaxSummary = 'reports.financial_tax.tax_summary';

  // 5. Customers & People (3)
  static const customersReport =
      'reports.customers.customer_retention_analysis';
  static const customersEmployeeProductivity =
      'reports.customers.employee_sales_productivity';
  static const customersSupplierReliability =
      'reports.customers.supplier_delivery_reliability';

  // 6. Orders & Trends (3)
  static const ordersReport = 'reports.orders.fulfillment_analysis';
  static const ordersPeakHourAnalysis = 'reports.orders.peak_hour_analysis';
  static const ordersSalesForecast = 'reports.orders.sales_forecast';

  // 7. Report Studio (4)
  static const studioManage = 'reports.report_studio.open';
  static const studioPivotTable = 'reports.report_studio.pivot_table';
  static const studioExport = 'reports.report_studio.export_pdf';
  static const studioScheduledReports =
      'reports.report_studio.scheduled_reports';

  static const all = <String>[
    overviewOpen,
    overviewBranchNavigation,
    overviewSourceCoverageNotice,
    salesReturnAdjustedRevenue,
    salesProfit,
    salesPeriodVariance,
    inventoryPurchase,
    inventoryStockAgeing,
    inventoryPurchasePriceVariance,
    inventorySupplierPerformance,
    financialTax,
    financialCashIncomeBridge,
    financialTaxSummary,
    customersReport,
    customersEmployeeProductivity,
    customersSupplierReliability,
    ordersReport,
    ordersPeakHourAnalysis,
    ordersSalesForecast,
    studioManage,
    studioPivotTable,
    studioExport,
    studioScheduledReports,
  ];
}

class ReportsPeriod {
  const ReportsPeriod({
    required this.id,
    required this.label,
    required this.days,
  });

  final String id;
  final String label;
  final int? days; // null = all time

  static const d7 = ReportsPeriod(id: '7d', label: '7 Days', days: 7);
  static const d30 = ReportsPeriod(id: '30d', label: '30 Days', days: 30);
  static const d90 = ReportsPeriod(id: '90d', label: '90 Days', days: 90);
  static const all = ReportsPeriod(id: 'all', label: 'All Time', days: null);

  static const presets = <ReportsPeriod>[d7, d30, d90, all];
}

class ReportsPivotRow {
  const ReportsPivotRow({
    required this.groupLabel,
    required this.recordCount,
    required this.totalPaise,
    required this.secondaryLabel,
  });

  final String groupLabel;
  final int recordCount;
  final int totalPaise;
  final String secondaryLabel;
}

class ReportsSnapshot {
  const ReportsSnapshot({
    required this.policy,
    required this.period,
    required this.generatedAtMs,
    // Source coverage
    required this.missingCostItemCount,
    required this.pendingPaymentCount,
    required this.unsyncedOutboxCount,
    // Sales & Profit
    required this.salesTotalPaise,
    required this.salesCount,
    required this.discountTotalPaise,
    required this.saleReturnsPaise,
    required this.saleReturnsCount,
    required this.estimatedCogsPaise,
    required this.priorPeriodSalesPaise,
    required this.invoiceMargins,
    required this.paymentMix,
    // Inventory & Purchase
    required this.purchaseTotalPaise,
    required this.purchaseCount,
    required this.stockValuePaise,
    required this.negativeStockCount,
    required this.movementBreakdown,
    required this.stockAgeingBands,
    required this.purchasePriceVariances,
    required this.supplierPerformance,
    // Financial & Tax
    required this.expenseTotalPaise,
    required this.expenseByCategory,
    required this.taxTotalPaise,
    required this.inputTaxPaise,
    required this.cashInPaise,
    required this.digitalConfirmedPaise,
    required this.pendingDigitalPaise,
    required this.cashOutPaise,
    required this.openReceivablesPaise,
    required this.openPayablesPaise,
    // Customers & People
    required this.customerCount,
    required this.repeatCustomerCount,
    required this.topCustomers,
    required this.staffCount,
    required this.staffPayrollPaise,
    required this.payrollMasked,
    required this.staffProductivity,
    required this.supplierReliability,
    // Orders & Trends
    required this.ordersOpenCount,
    required this.ordersCompletedCount,
    required this.ordersVoidCount,
    required this.ordersChannelMix,
    required this.avgFulfillmentMinutes,
    required this.occupiedTablesCount,
    required this.totalTablesCount,
    required this.peakHours,
    required this.forecastActiveDays,
    required this.forecastDailyAvgPaise,
    required this.forecastNext7DaysPaise,
    // Report Studio
    required this.savedReports,
    required this.scheduledReports,
  });

  final ModulePolicySnapshot policy;
  final ReportsPeriod period;
  final int generatedAtMs;

  // Source coverage
  final int missingCostItemCount;
  final int pendingPaymentCount;
  final int unsyncedOutboxCount;

  // Sales & Profit
  final int salesTotalPaise;
  final int salesCount;
  final int discountTotalPaise;
  final int saleReturnsPaise;
  final int saleReturnsCount;
  final int estimatedCogsPaise;
  final int priorPeriodSalesPaise;
  final List<Map<String, Object?>> invoiceMargins;
  final Map<String, int> paymentMix;

  // Inventory & Purchase
  final int purchaseTotalPaise;
  final int purchaseCount;
  final int stockValuePaise;
  final int negativeStockCount;
  final Map<String, int> movementBreakdown;
  final Map<String, ({int items, int valuePaise})> stockAgeingBands;
  final List<Map<String, Object?>> purchasePriceVariances;
  final List<Map<String, Object?>> supplierPerformance;

  // Financial & Tax
  final int expenseTotalPaise;
  final List<Map<String, Object?>> expenseByCategory;
  final int taxTotalPaise;
  final int inputTaxPaise;
  final int cashInPaise;
  final int digitalConfirmedPaise;
  final int pendingDigitalPaise;
  final int cashOutPaise;
  final int openReceivablesPaise;
  final int openPayablesPaise;

  // Customers & People
  final int customerCount;
  final int repeatCustomerCount;
  final List<Map<String, Object?>> topCustomers;
  final int staffCount;
  final int staffPayrollPaise;
  final bool payrollMasked;
  final List<Map<String, Object?>> staffProductivity;
  final List<Map<String, Object?>> supplierReliability;

  // Orders & Trends
  final int ordersOpenCount;
  final int ordersCompletedCount;
  final int ordersVoidCount;
  final Map<String, int> ordersChannelMix;
  final int avgFulfillmentMinutes;
  final int occupiedTablesCount;
  final int totalTablesCount;
  final List<({int hour, int count, int totalPaise})> peakHours;
  final int forecastActiveDays;
  final int forecastDailyAvgPaise;
  final int forecastNext7DaysPaise;

  // Report Studio
  final List<Map<String, Object?>> savedReports;
  final List<Map<String, Object?>> scheduledReports;

  int get netSalesPaise =>
      (salesTotalPaise - saleReturnsPaise).clamp(0, 1 << 62).toInt();

  int get grossProfitPaise => netSalesPaise - estimatedCogsPaise;

  int get netOperatingProfitPaise => grossProfitPaise - expenseTotalPaise;

  /// Legacy alias kept for compatibility with summary views.
  int get netProfitPaise =>
      salesTotalPaise - purchaseTotalPaise - expenseTotalPaise;

  int get netTaxPayablePaise => taxTotalPaise - inputTaxPaise;

  /// Percentage change vs prior equivalent window, or `null` when prior denominator is 0.
  double? get periodSalesVariancePct {
    if (priorPeriodSalesPaise <= 0) return null;
    return ((salesTotalPaise - priorPeriodSalesPaise) * 100.0) /
        priorPeriodSalesPaise;
  }

  bool get hasForecastSufficiency => forecastActiveDays >= 3;

  double get repeatCustomerRatePct =>
      customerCount <= 0 ? 0.0 : (repeatCustomerCount * 100.0) / customerCount;
}

class ReportsService {
  ReportsService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'reports',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  static String _safeCsvCell(Object? raw) {
    final s = '${raw ?? ''}';
    if (s.isNotEmpty && const {'=', '+', '-', '@'}.contains(s[0])) {
      return "'$s";
    }
    return s;
  }

  /// Resolves active-branch filter handoff (`reports.overview.branch_reports_navigation`).
  /// Foreign branch IDs are strictly rejected per active-branch isolation rules.
  Future<({String targetTab, ReportsPeriod period})> resolveReportNavigation({
    required String targetTab,
    ReportsPeriod period = ReportsPeriod.d30,
    int? requestedBranchId,
  }) async {
    final policy = await foundation.loadPolicy();
    if (!policy.can(ReportsFunctionKeys.overviewBranchNavigation)) {
      throw StateError('Branch report navigation is not enabled.');
    }
    if (requestedBranchId != null && requestedBranchId != policy.branchId) {
      throw StateError(
        'Cross-branch reporting is blocked. Only the active branch can be queried.',
      );
    }
    const allowedTabs = <String>{
      'overview',
      'sales',
      'inventory',
      'financial',
      'people',
      'orders',
      'studio',
    };
    final cleanTab = allowedTabs.contains(targetTab) ? targetTab : 'overview';
    return (targetTab: cleanTab, period: period);
  }

  Future<ReportsSnapshot> load({
    ReportsPeriod period = ReportsPeriod.d30,
  }) => database.transaction((db) async {
    final policy = await foundation.loadPolicyInTransaction(db);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cutoffMs = period.days == null ? 0 : nowMs - period.days! * 86400000;
    final priorCutoffMs = period.days == null
        ? 0
        : nowMs - period.days! * 2 * 86400000;

    if (policy.deviceLocked ||
        !policy.moduleEnabled ||
        policy.accessError != null) {
      return _emptySnapshot(policy, period, nowMs);
    }

    final branchId = policy.branchId;
    final tenantUid = policy.tenantUid;

    // 1. Source coverage notice (`reports.overview.source_coverage_notice`)
    var missingCostItems = 0;
    var pendingPayCount = 0;
    var unsyncedOutbox = 0;
    if (policy.can(ReportsFunctionKeys.overviewSourceCoverageNotice)) {
      missingCostItems = ModuleFoundation.number(
        (await db.rawQuery(
          'SELECT COUNT(1) AS c FROM mst_branch_items '
          'WHERE branch_id=? AND cost_price_paise<=0 AND deleted_at_ms IS NULL',
          [branchId],
        )).single['c'],
      );
      pendingPayCount = ModuleFoundation.number(
        (await db.rawQuery(
          "SELECT COUNT(1) AS c FROM fin_payments "
          "WHERE branch_id=? AND payment_status='PENDING' AND deleted_at_ms IS NULL",
          [branchId],
        )).single['c'],
      );
      final outboxTables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='syn_outbox_events'",
      );
      if (outboxTables.isNotEmpty) {
        unsyncedOutbox = ModuleFoundation.number(
          (await db.rawQuery(
            "SELECT COUNT(1) AS c FROM syn_outbox_events WHERE branch_id=? AND state IN ('PENDING','RETRY','FAILED')",
            [branchId],
          )).single['c'],
        );
      }
    }

    // 2. Sales & Profit (`return_adjusted_revenue`, `invoice_profit_detail`, `period_sales_variance`)
    final canSalesRev = policy.can(
      ReportsFunctionKeys.salesReturnAdjustedRevenue,
    );
    final canSalesProfit = policy.can(ReportsFunctionKeys.salesProfit);
    final canSalesVar = policy.can(ReportsFunctionKeys.salesPeriodVariance);
    final canFinPnl = policy.can(ReportsFunctionKeys.financialTax);
    final canFinTax = policy.can(ReportsFunctionKeys.financialTaxSummary);
    final canFinCash = policy.can(ReportsFunctionKeys.financialCashIncomeBridge);

    var salesTotal = 0;
    var salesCount = 0;
    var discountTotal = 0;
    var taxTotal = 0;
    var saleReturnsPaise = 0;
    var saleReturnsCount = 0;
    var estimatedCogs = 0;
    var priorSales = 0;
    var invoiceMargins = <Map<String, Object?>>[];
    final paymentMix = <String, int>{};

    if (canSalesRev || canSalesProfit || canSalesVar || canFinPnl || canFinTax) {
      final salesRow = (await db.rawQuery(
        'SELECT COUNT(1) AS cnt, COALESCE(SUM(total_paise),0) AS tot, '
        'COALESCE(SUM(discount_paise),0) AS disc, COALESCE(SUM(tax_paise),0) AS tax '
        "FROM pos_sales WHERE branch_id=? AND status='POSTED' "
        'AND COALESCE(posted_at_ms, created_at_ms)>=? AND deleted_at_ms IS NULL',
        [branchId, cutoffMs],
      )).single;
      salesTotal = ModuleFoundation.number(salesRow['tot']);
      salesCount = ModuleFoundation.number(salesRow['cnt']);
      discountTotal = ModuleFoundation.number(salesRow['disc']);
      taxTotal = ModuleFoundation.number(salesRow['tax']);
    }

    if (canSalesRev || canFinPnl) {
      final retRow = (await db.rawQuery(
        'SELECT COUNT(1) AS cnt, COALESCE(SUM(total_paise),0) AS tot '
        "FROM pos_returns WHERE branch_id=? AND return_type='SALE_RETURN' "
        "AND status='POSTED' AND COALESCE(posted_at_ms, created_at_ms)>=? AND deleted_at_ms IS NULL",
        [branchId, cutoffMs],
      )).single;
      saleReturnsCount = ModuleFoundation.number(retRow['cnt']);
      saleReturnsPaise = ModuleFoundation.number(retRow['tot']);
    }

    if (canSalesProfit || canFinPnl) {
      final cogsRow = (await db.rawQuery(
        'SELECT COALESCE(SUM((l.qty_milli * COALESCE(bi.cost_price_paise, 0) + 500) / 1000), 0) AS cogs '
        'FROM pos_sale_lines l '
        'JOIN pos_sales s ON s.sale_id=l.sale_id '
        'LEFT JOIN mst_branch_items bi ON bi.branch_id=s.branch_id AND bi.item_id=l.item_id AND bi.deleted_at_ms IS NULL '
        "WHERE s.branch_id=? AND s.status='POSTED' "
        'AND COALESCE(s.posted_at_ms, s.created_at_ms)>=? '
        'AND s.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL',
        [branchId, cutoffMs],
      )).single;
      estimatedCogs = ModuleFoundation.number(cogsRow['cogs']);
    }

    if (canSalesProfit) {
      invoiceMargins = await db.rawQuery(
        'SELECT s.sale_id, s.sale_no, s.total_paise, s.discount_paise, '
        'COALESCE(s.posted_at_ms, s.created_at_ms) AS posted_at_ms, '
        '(SELECT mp.party_name FROM mst_parties mp WHERE mp.party_id=s.customer_id) AS customer_name, '
        'COALESCE(SUM((l.qty_milli * COALESCE(bi.cost_price_paise, 0) + 500) / 1000), 0) AS cogs_paise, '
        'SUM(CASE WHEN COALESCE(bi.cost_price_paise, 0) <= 0 THEN 1 ELSE 0 END) AS missing_cost_lines '
        'FROM pos_sales s '
        'JOIN pos_sale_lines l ON l.sale_id=s.sale_id AND l.deleted_at_ms IS NULL '
        'LEFT JOIN mst_branch_items bi ON bi.branch_id=s.branch_id AND bi.item_id=l.item_id AND bi.deleted_at_ms IS NULL '
        "WHERE s.branch_id=? AND s.status='POSTED' "
        'AND COALESCE(s.posted_at_ms, s.created_at_ms)>=? AND s.deleted_at_ms IS NULL '
        'GROUP BY s.sale_id ORDER BY COALESCE(s.posted_at_ms, s.created_at_ms) DESC LIMIT 25',
        [branchId, cutoffMs],
      );
    }

    if (canSalesVar) {
      if (period.days != null) {
        final priorRow = (await db.rawQuery(
          'SELECT COALESCE(SUM(total_paise),0) AS tot FROM pos_sales '
          "WHERE branch_id=? AND status='POSTED' "
          'AND COALESCE(posted_at_ms, created_at_ms)>=? '
          'AND COALESCE(posted_at_ms, created_at_ms)<? AND deleted_at_ms IS NULL',
          [branchId, priorCutoffMs, cutoffMs],
        )).single;
        priorSales = ModuleFoundation.number(priorRow['tot']);
      }
      final payRows = await db.rawQuery(
        'SELECT method, payment_status, COALESCE(SUM(amount_paise),0) AS tot '
        "FROM fin_payments WHERE branch_id=? AND direction='IN' AND sale_id IS NOT NULL "
        "AND payment_status IN ('CONFIRMED','PENDING') AND occurred_at_ms>=? AND deleted_at_ms IS NULL "
        'GROUP BY method, payment_status',
        [branchId, cutoffMs],
      );
      for (final r in payRows) {
        final key = '${r['method']} (${r['payment_status']})';
        paymentMix[key] = ModuleFoundation.number(r['tot']);
      }
    }

    // 3. Inventory & Purchase (`stock_valuation_bridge`, `stock_ageing`, `purchase_price_variance`, `supplier_performance_report`)
    final canStockBridge = policy.can(ReportsFunctionKeys.inventoryPurchase);
    final canStockAgeing = policy.can(ReportsFunctionKeys.inventoryStockAgeing);
    final canPpv = policy.can(
      ReportsFunctionKeys.inventoryPurchasePriceVariance,
    );
    final canSupPerf = policy.can(
      ReportsFunctionKeys.inventorySupplierPerformance,
    );

    var purchaseTotal = 0;
    var purchaseCount = 0;
    var stockValue = 0;
    var negativeStockCount = 0;
    final movementBreakdown = <String, int>{};
    final stockAgeingBands = <String, ({int items, int valuePaise})>{
      '0–30d': (items: 0, valuePaise: 0),
      '31–60d': (items: 0, valuePaise: 0),
      '61–90d': (items: 0, valuePaise: 0),
      '90+d': (items: 0, valuePaise: 0),
    };
    var ppvRows = <Map<String, Object?>>[];
    var supplierPerf = <Map<String, Object?>>[];

    if (canStockBridge || canPpv || canSupPerf || canFinTax) {
      final purRow = (await db.rawQuery(
        'SELECT COUNT(1) AS cnt, COALESCE(SUM(total_paise),0) AS tot '
        "FROM pos_purchases WHERE branch_id=? AND status='POSTED' "
        'AND created_at_ms>=? AND deleted_at_ms IS NULL',
        [branchId, cutoffMs],
      )).single;
      purchaseCount = ModuleFoundation.number(purRow['cnt']);
      purchaseTotal = ModuleFoundation.number(purRow['tot']);
    }

    if (canStockBridge || canStockAgeing) {
      final itemStockRows = await db.rawQuery(
        'SELECT bi.item_id, bi.cost_price_paise, i.item_name, '
        'COALESCE((SELECT SUM(m.qty_delta_milli) FROM inv_stock_movements m '
        '  WHERE m.branch_id=bi.branch_id AND m.item_id=bi.item_id AND m.deleted_at_ms IS NULL), 0) AS qty_milli, '
        '(SELECT MAX(m.movement_at_ms) FROM inv_stock_movements m '
        '  WHERE m.branch_id=bi.branch_id AND m.item_id=bi.item_id AND m.deleted_at_ms IS NULL) AS last_move_ms '
        'FROM mst_branch_items bi JOIN mst_items i ON i.item_id=bi.item_id '
        'WHERE bi.branch_id=? AND bi.deleted_at_ms IS NULL AND i.deleted_at_ms IS NULL',
        [branchId],
      );
      for (final r in itemStockRows) {
        final qty = ModuleFoundation.number(r['qty_milli']);
        final cost = ModuleFoundation.number(r['cost_price_paise']);
        final val = (qty * cost) ~/ 1000;
        if (canStockBridge) {
          stockValue += val;
          if (qty < 0) negativeStockCount++;
        }
        if (canStockAgeing && qty > 0) {
          final lastMs = ModuleFoundation.number(r['last_move_ms']);
          final ageDays = lastMs <= 0 ? 999 : ((nowMs - lastMs) ~/ 86400000);
          final band = ageDays <= 30
              ? '0–30d'
              : ageDays <= 60
              ? '31–60d'
              : ageDays <= 90
              ? '61–90d'
              : '90+d';
          final cur = stockAgeingBands[band]!;
          stockAgeingBands[band] = (
            items: cur.items + 1,
            valuePaise: cur.valuePaise + val,
          );
        }
      }
    }

    if (canStockBridge) {
      final mvRows = await db.rawQuery(
        'SELECT reason, COUNT(1) AS cnt FROM inv_stock_movements '
        'WHERE branch_id=? AND movement_at_ms>=? AND deleted_at_ms IS NULL '
        'GROUP BY reason',
        [branchId, cutoffMs],
      );
      for (final r in mvRows) {
        movementBreakdown['${r['reason']}'] = ModuleFoundation.number(r['cnt']);
      }
    }

    if (canPpv) {
      ppvRows = await db.rawQuery(
        'SELECT i.item_name, pl.unit_cost_paise AS billed_cost_paise, '
        'COALESCE(bi.cost_price_paise, 0) AS baseline_cost_paise, '
        '(pl.unit_cost_paise - COALESCE(bi.cost_price_paise, 0)) AS variance_paise, '
        'pl.qty_milli, p.purchase_no '
        'FROM pos_purchase_lines pl '
        'JOIN pos_purchases p ON p.purchase_id=pl.purchase_id '
        'JOIN mst_items i ON i.item_id=pl.item_id '
        'LEFT JOIN mst_branch_items bi ON bi.branch_id=p.branch_id AND bi.item_id=pl.item_id AND bi.deleted_at_ms IS NULL '
        "WHERE p.branch_id=? AND p.status='POSTED' AND p.created_at_ms>=? "
        'AND p.deleted_at_ms IS NULL AND pl.deleted_at_ms IS NULL '
        'ORDER BY ABS(pl.unit_cost_paise - COALESCE(bi.cost_price_paise, 0)) DESC LIMIT 20',
        [branchId, cutoffMs],
      );
    }

    if (canSupPerf) {
      supplierPerf = await db.rawQuery(
        'SELECT mp.party_name AS supplier_name, '
        'COUNT(DISTINCT p.purchase_id) AS invoice_count, '
        'COALESCE(SUM(p.total_paise), 0) AS total_spend_paise '
        'FROM mst_parties mp '
        "LEFT JOIN pos_purchases p ON p.supplier_id=mp.party_id AND p.branch_id=? AND p.status='POSTED' AND p.created_at_ms>=? AND p.deleted_at_ms IS NULL "
        "WHERE mp.tenant_uid=? AND (mp.branch_id=? OR mp.branch_id IS NULL) "
        "AND mp.party_type IN ('SUPPLIER','BOTH') AND mp.deleted_at_ms IS NULL "
        'GROUP BY mp.party_id ORDER BY total_spend_paise DESC LIMIT 20',
        [branchId, cutoffMs, tenantUid, branchId],
      );
    }

    // 4. Financial & Tax (`branch_profit_loss`, `cash_movement_income_bridge`, `tax_summary`)
    var expenseTotal = 0;
    var expenseByCategory = <Map<String, Object?>>[];
    var inputTaxPaise = 0;
    var cashInPaise = 0;
    var digitalConfirmedPaise = 0;
    var pendingDigitalPaise = 0;
    var cashOutPaise = 0;
    var openReceivables = 0;
    var openPayables = 0;

    if (canFinPnl) {
      final expRow = (await db.rawQuery(
        'SELECT COALESCE(SUM(amount_paise),0) AS tot FROM fin_expenses '
        "WHERE branch_id=? AND status='POSTED' AND occurred_at_ms>=? AND deleted_at_ms IS NULL",
        [branchId, cutoffMs],
      )).single;
      expenseTotal = ModuleFoundation.number(expRow['tot']);
      expenseByCategory = await db.rawQuery(
        'SELECT category_name, COUNT(1) AS cnt, COALESCE(SUM(amount_paise),0) AS tot '
        "FROM fin_expenses WHERE branch_id=? AND status='POSTED' "
        'AND occurred_at_ms>=? AND deleted_at_ms IS NULL '
        'GROUP BY category_name ORDER BY tot DESC LIMIT 20',
        [branchId, cutoffMs],
      );
    }

    if (canFinTax) {
      inputTaxPaise = ModuleFoundation.number(
        (await db.rawQuery(
          'SELECT COALESCE(SUM(pl.tax_paise),0) AS tax FROM pos_purchase_lines pl '
          'JOIN pos_purchases p ON p.purchase_id=pl.purchase_id '
          "WHERE p.branch_id=? AND p.status='POSTED' AND p.created_at_ms>=? "
          'AND p.deleted_at_ms IS NULL AND pl.deleted_at_ms IS NULL',
          [branchId, cutoffMs],
        )).single['tax'],
      );
    }

    if (canFinCash) {
      final cashFlowRows = await db.rawQuery(
        'SELECT direction, method, payment_status, COALESCE(SUM(amount_paise),0) AS tot '
        'FROM fin_payments WHERE branch_id=? AND occurred_at_ms>=? AND deleted_at_ms IS NULL '
        'GROUP BY direction, method, payment_status',
        [branchId, cutoffMs],
      );
      for (final r in cashFlowRows) {
        final dir = '${r['direction']}';
        final method = '${r['method']}';
        final status = '${r['payment_status']}';
        final amt = ModuleFoundation.number(r['tot']);
        if (dir == 'IN' && status == 'CONFIRMED' && method == 'CASH') {
          cashInPaise += amt;
        } else if (dir == 'IN' && status == 'CONFIRMED') {
          digitalConfirmedPaise += amt;
        } else if (dir == 'IN' && status == 'PENDING') {
          pendingDigitalPaise += amt;
        } else if (dir == 'OUT' && status == 'CONFIRMED') {
          cashOutPaise += amt;
        }
      }
      openReceivables = ModuleFoundation.number(
        (await db.rawQuery(
          "SELECT COALESCE(SUM(MAX(0, o.principal_paise - COALESCE(("
          "SELECT SUM(CASE a.direction WHEN 'APPLY' THEN a.amount_paise ELSE -a.amount_paise END) "
          'FROM crd_allocations a WHERE a.branch_id=o.branch_id AND a.obligation_uid=o.record_uid AND a.deleted_at_ms IS NULL),0))),0) AS due '
          "FROM crd_obligations o WHERE o.branch_id=? AND o.side='RECEIVABLE' "
          "AND o.state IN ('OPEN','PARTIAL','OVERDUE','DISPUTED','HELD') AND o.deleted_at_ms IS NULL",
          [branchId],
        )).single['due'],
      );
      openPayables = ModuleFoundation.number(
        (await db.rawQuery(
          "SELECT COALESCE(SUM(MAX(0, o.principal_paise - COALESCE(("
          "SELECT SUM(CASE a.direction WHEN 'APPLY' THEN a.amount_paise ELSE -a.amount_paise END) "
          'FROM crd_allocations a WHERE a.branch_id=o.branch_id AND a.obligation_uid=o.record_uid AND a.deleted_at_ms IS NULL),0))),0) AS due '
          "FROM crd_obligations o WHERE o.branch_id=? AND o.side='PAYABLE' "
          "AND o.state IN ('OPEN','PARTIAL','OVERDUE','DISPUTED','HELD') AND o.deleted_at_ms IS NULL",
          [branchId],
        )).single['due'],
      );
    }

    // 5. Customers & People (`customer_retention_analysis`, `employee_sales_productivity`, `supplier_delivery_reliability`)
    final canCustRet = policy.can(ReportsFunctionKeys.customersReport);
    final canEmpProd = policy.can(
      ReportsFunctionKeys.customersEmployeeProductivity,
    );
    final canSupRel = policy.can(
      ReportsFunctionKeys.customersSupplierReliability,
    );

    var customerCount = 0;
    var repeatCustomerCount = 0;
    var topCustomers = <Map<String, Object?>>[];
    var staffCount = 0;
    var staffPayrollPaise = 0;
    final payrollMasked = !policy.isSupervisor;
    var staffProductivity = <Map<String, Object?>>[];
    var supplierReliability = <Map<String, Object?>>[];

    if (canCustRet) {
      customerCount = ModuleFoundation.number(
        (await db.rawQuery(
          'SELECT COUNT(1) AS cnt FROM mst_parties '
          'WHERE tenant_uid=? AND (branch_id=? OR branch_id IS NULL) '
          "AND party_type IN ('CUSTOMER','BOTH') AND deleted_at_ms IS NULL",
          [tenantUid, branchId],
        )).single['cnt'],
      );
      topCustomers = await db.rawQuery(
        'SELECT mp.party_name, COUNT(s.sale_id) AS visit_count, '
        'COALESCE(SUM(s.total_paise), 0) AS lifetime_paise, '
        'MAX(COALESCE(s.posted_at_ms, s.created_at_ms)) AS last_visit_ms '
        'FROM mst_parties mp '
        "JOIN pos_sales s ON s.customer_id=mp.party_id AND s.branch_id=? AND s.status='POSTED' AND s.deleted_at_ms IS NULL "
        'WHERE mp.tenant_uid=? AND mp.deleted_at_ms IS NULL '
        'GROUP BY mp.party_id ORDER BY lifetime_paise DESC LIMIT 20',
        [branchId, tenantUid],
      );
      repeatCustomerCount = topCustomers
          .where((c) => ModuleFoundation.number(c['visit_count']) >= 2)
          .length;
    }

    if (canEmpProd) {
      final staffRows = await db.query(
        'hrm_staff_profiles',
        where: 'branch_id=? AND deleted_at_ms IS NULL',
        whereArgs: [branchId],
      );
      staffCount = staffRows.length;
      if (!payrollMasked) {
        staffPayrollPaise = ModuleFoundation.number(
          (await db.rawQuery(
            'SELECT COALESCE(SUM(amount_paise),0) AS tot FROM hrm_staff_pay_lines '
            "WHERE branch_id=? AND state IN ('APPROVED','PAID') AND deleted_at_ms IS NULL",
            [branchId],
          )).single['tot'],
        );
      }
      staffProductivity = await db.rawQuery(
        'SELECT sp.display_name, sp.employment_state, '
        '(SELECT COUNT(1) FROM hrm_staff_punches p WHERE p.branch_id=sp.branch_id AND p.user_uid=sp.user_uid AND p.deleted_at_ms IS NULL) AS punch_count '
        'FROM hrm_staff_profiles sp WHERE sp.branch_id=? AND sp.deleted_at_ms IS NULL '
        'ORDER BY punch_count DESC LIMIT 20',
        [branchId],
      );
    }

    if (canSupRel) {
      supplierReliability = await db.rawQuery(
        'SELECT COALESCE(mp.party_name, d.party_uid, \'Supplier\') AS supplier_name, '
        'COUNT(DISTINCT d.record_uid) AS grn_count, '
        'COALESCE(SUM(l.qty_milli), 0) AS ordered_milli, '
        'COALESCE(SUM(l.accepted_milli), 0) AS accepted_milli, '
        'COALESCE(SUM(l.rejected_milli), 0) AS rejected_milli '
        'FROM ops_document_steps d '
        'LEFT JOIN ops_step_lines l ON l.branch_id=d.branch_id AND l.step_uid=d.record_uid AND l.deleted_at_ms IS NULL '
        'LEFT JOIN mst_parties mp ON mp.party_uid=d.party_uid AND mp.tenant_uid=? '
        "WHERE d.branch_id=? AND d.step_kind='GRN' AND d.state IN ('ACCEPTED','REJECTED') "
        'AND d.occurred_at_ms>=? AND d.deleted_at_ms IS NULL '
        'GROUP BY d.party_uid ORDER BY grn_count DESC LIMIT 20',
        [tenantUid, branchId, cutoffMs],
      );
    }

    // 6. Orders & Trends (`fulfillment_analysis`, `peak_hour_analysis`, `sales_forecast`)
    final canOrdFul = policy.can(ReportsFunctionKeys.ordersReport);
    final canPeak = policy.can(ReportsFunctionKeys.ordersPeakHourAnalysis);
    final canForecast = policy.can(ReportsFunctionKeys.ordersSalesForecast);

    var ordersOpen = 0;
    var ordersCompleted = 0;
    var ordersVoid = 0;
    final ordersChannelMix = <String, int>{
      'DINE_IN': 0,
      'PARCEL': 0,
      'DELIVERY': 0,
    };
    var avgFulfillMins = 0;
    var occupiedTables = 0;
    var totalTables = 0;
    final peakHours = <({int hour, int count, int totalPaise})>[];
    var forecastActiveDays = 0;
    var forecastDailyAvg = 0;
    var forecastNext7 = 0;

    if (canOrdFul) {
      final ordRows = await db.rawQuery(
        'SELECT s.status, s.resource_id, s.created_at_ms, s.posted_at_ms, '
        "(SELECT k.note FROM ops_document_steps k WHERE k.branch_id=s.branch_id AND k.step_kind='KOT' AND k.source_uid=s.sale_uid AND k.deleted_at_ms IS NULL LIMIT 1) AS kot_note "
        "FROM pos_sales s WHERE s.branch_id=? AND s.sale_no LIKE 'ORD-%' "
        'AND s.created_at_ms>=? AND s.deleted_at_ms IS NULL',
        [branchId, cutoffMs],
      );
      var durationSumMs = 0;
      var durationCount = 0;
      for (final r in ordRows) {
        final st = '${r['status']}'.toUpperCase();
        if (st == 'OPEN') ordersOpen++;
        if (st == 'POSTED') {
          ordersCompleted++;
          final created = ModuleFoundation.number(r['created_at_ms']);
          final posted = ModuleFoundation.number(r['posted_at_ms']);
          if (posted > created && created > 0) {
            durationSumMs += (posted - created);
            durationCount++;
          }
        }
        if (st == 'VOID') ordersVoid++;
        var mode = r['resource_id'] != null ? 'DINE_IN' : 'PARCEL';
        final note = '${r['kot_note'] ?? ''}'.trim();
        if (note.startsWith('{')) {
          try {
            final m = jsonDecode(note);
            if (m is Map && m['fulfillment_mode'] is String) {
              final parsed = (m['fulfillment_mode'] as String).toUpperCase();
              if (ordersChannelMix.containsKey(parsed)) mode = parsed;
            }
          } catch (_) {}
        }
        ordersChannelMix[mode] = (ordersChannelMix[mode] ?? 0) + 1;
      }
      if (durationCount > 0) {
        avgFulfillMins = ((durationSumMs / durationCount) / 60000).round();
      }
      totalTables = ModuleFoundation.number(
        (await db.rawQuery(
          "SELECT COUNT(1) AS c FROM biz_resources WHERE branch_id=? AND resource_type='TABLE' AND status='ACTIVE' AND deleted_at_ms IS NULL",
          [branchId],
        )).single['c'],
      );
      occupiedTables = ModuleFoundation.number(
        (await db.rawQuery(
          "SELECT COUNT(DISTINCT resource_id) AS c FROM pos_sales WHERE branch_id=? AND status='OPEN' AND resource_id IS NOT NULL AND deleted_at_ms IS NULL",
          [branchId],
        )).single['c'],
      );
    }

    if (canPeak) {
      final tsRows = await db.rawQuery(
        'SELECT COALESCE(posted_at_ms, created_at_ms) AS ts, total_paise '
        "FROM pos_sales WHERE branch_id=? AND status='POSTED' "
        'AND COALESCE(posted_at_ms, created_at_ms)>=? AND deleted_at_ms IS NULL',
        [branchId, cutoffMs],
      );
      final byHour = <int, ({int count, int total})>{};
      for (final r in tsRows) {
        final ts = ModuleFoundation.number(r['ts']);
        if (ts <= 0) continue;
        final ist = DateTime.fromMillisecondsSinceEpoch(
          ts,
          isUtc: true,
        ).add(const Duration(minutes: 330));
        final cur = byHour[ist.hour] ?? (count: 0, total: 0);
        byHour[ist.hour] = (
          count: cur.count + 1,
          total: cur.total + ModuleFoundation.number(r['total_paise']),
        );
      }
      final sorted = byHour.entries.toList()
        ..sort((a, b) => b.value.total.compareTo(a.value.total));
      for (final e in sorted.take(6)) {
        peakHours.add((hour: e.key, count: e.value.count, totalPaise: e.value.total));
      }
    }

    if (canForecast) {
      final histRows = await db.rawQuery(
        'SELECT COALESCE(posted_at_ms, created_at_ms) AS ts, total_paise '
        "FROM pos_sales WHERE branch_id=? AND status='POSTED' "
        'AND COALESCE(posted_at_ms, created_at_ms)>=? AND deleted_at_ms IS NULL',
        [branchId, nowMs - 30 * 86400000],
      );
      final byDay = <String, int>{};
      for (final r in histRows) {
        final ts = ModuleFoundation.number(r['ts']);
        if (ts <= 0) continue;
        final ist = DateTime.fromMillisecondsSinceEpoch(
          ts,
          isUtc: true,
        ).add(const Duration(minutes: 330));
        final key = '${ist.year}-${ist.month}-${ist.day}';
        byDay[key] = (byDay[key] ?? 0) + ModuleFoundation.number(r['total_paise']);
      }
      forecastActiveDays = byDay.length;
      if (forecastActiveDays >= 3) {
        final sum = byDay.values.fold<int>(0, (a, b) => a + b);
        forecastDailyAvg = sum ~/ forecastActiveDays;
        forecastNext7 = forecastDailyAvg * 7;
      }
    }

    // 7. Report Studio (`open`, `scheduled_reports`)
    final savedReports = policy.can(ReportsFunctionKeys.studioManage)
        ? await db.query(
            'rpt_definitions',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [branchId],
            orderBy: 'modified_at_ms DESC',
          )
        : <Map<String, Object?>>[];
    final scheduledReports =
        policy.can(ReportsFunctionKeys.studioScheduledReports)
        ? await db.query(
            'ops_schedules',
            where:
                "branch_id=? AND source_kind='REPORT_SCHEDULE' AND deleted_at_ms IS NULL",
            whereArgs: [branchId],
            orderBy: 'next_due_ms ASC',
          )
        : <Map<String, Object?>>[];

    return ReportsSnapshot(
      policy: policy,
      period: period,
      generatedAtMs: nowMs,
      missingCostItemCount: missingCostItems,
      pendingPaymentCount: pendingPayCount,
      unsyncedOutboxCount: unsyncedOutbox,
      salesTotalPaise: salesTotal,
      salesCount: salesCount,
      discountTotalPaise: discountTotal,
      saleReturnsPaise: saleReturnsPaise,
      saleReturnsCount: saleReturnsCount,
      estimatedCogsPaise: estimatedCogs,
      priorPeriodSalesPaise: priorSales,
      invoiceMargins: invoiceMargins,
      paymentMix: paymentMix,
      purchaseTotalPaise: purchaseTotal,
      purchaseCount: purchaseCount,
      stockValuePaise: stockValue,
      negativeStockCount: negativeStockCount,
      movementBreakdown: movementBreakdown,
      stockAgeingBands: stockAgeingBands,
      purchasePriceVariances: ppvRows,
      supplierPerformance: supplierPerf,
      expenseTotalPaise: expenseTotal,
      expenseByCategory: expenseByCategory,
      taxTotalPaise: taxTotal,
      inputTaxPaise: inputTaxPaise,
      cashInPaise: cashInPaise,
      digitalConfirmedPaise: digitalConfirmedPaise,
      pendingDigitalPaise: pendingDigitalPaise,
      cashOutPaise: cashOutPaise,
      openReceivablesPaise: openReceivables,
      openPayablesPaise: openPayables,
      customerCount: customerCount,
      repeatCustomerCount: repeatCustomerCount,
      topCustomers: topCustomers,
      staffCount: staffCount,
      staffPayrollPaise: staffPayrollPaise,
      payrollMasked: payrollMasked,
      staffProductivity: staffProductivity,
      supplierReliability: supplierReliability,
      ordersOpenCount: ordersOpen,
      ordersCompletedCount: ordersCompleted,
      ordersVoidCount: ordersVoid,
      ordersChannelMix: ordersChannelMix,
      avgFulfillmentMinutes: avgFulfillMins,
      occupiedTablesCount: occupiedTables,
      totalTablesCount: totalTables,
      peakHours: peakHours,
      forecastActiveDays: forecastActiveDays,
      forecastDailyAvgPaise: forecastDailyAvg,
      forecastNext7DaysPaise: forecastNext7,
      savedReports: savedReports,
      scheduledReports: scheduledReports,
    );
  });

  ReportsSnapshot _emptySnapshot(
    ModulePolicySnapshot policy,
    ReportsPeriod period,
    int nowMs,
  ) => ReportsSnapshot(
    policy: policy,
    period: period,
    generatedAtMs: nowMs,
    missingCostItemCount: 0,
    pendingPaymentCount: 0,
    unsyncedOutboxCount: 0,
    salesTotalPaise: 0,
    salesCount: 0,
    discountTotalPaise: 0,
    saleReturnsPaise: 0,
    saleReturnsCount: 0,
    estimatedCogsPaise: 0,
    priorPeriodSalesPaise: 0,
    invoiceMargins: const [],
    paymentMix: const {},
    purchaseTotalPaise: 0,
    purchaseCount: 0,
    stockValuePaise: 0,
    negativeStockCount: 0,
    movementBreakdown: const {},
    stockAgeingBands: const {},
    purchasePriceVariances: const [],
    supplierPerformance: const [],
    expenseTotalPaise: 0,
    expenseByCategory: const [],
    taxTotalPaise: 0,
    inputTaxPaise: 0,
    cashInPaise: 0,
    digitalConfirmedPaise: 0,
    pendingDigitalPaise: 0,
    cashOutPaise: 0,
    openReceivablesPaise: 0,
    openPayablesPaise: 0,
    customerCount: 0,
    repeatCustomerCount: 0,
    topCustomers: const [],
    staffCount: 0,
    staffPayrollPaise: 0,
    payrollMasked: true,
    staffProductivity: const [],
    supplierReliability: const [],
    ordersOpenCount: 0,
    ordersCompletedCount: 0,
    ordersVoidCount: 0,
    ordersChannelMix: const {},
    avgFulfillmentMinutes: 0,
    occupiedTablesCount: 0,
    totalTablesCount: 0,
    peakHours: const [],
    forecastActiveDays: 0,
    forecastDailyAvgPaise: 0,
    forecastNext7DaysPaise: 0,
    savedReports: const [],
    scheduledReports: const [],
  );

  /// Runs a branch-scoped live pivot query (`reports.report_studio.pivot_table`).
  Future<List<ReportsPivotRow>> runPivotReport({
    required String dataset, // 'SALES' | 'EXPENSES' | 'PURCHASES' | 'INVENTORY'
    ReportsPeriod period = ReportsPeriod.d30,
  }) => database.transaction((db) async {
    final policy = await foundation.loadPolicyInTransaction(db);
    if (!policy.can(ReportsFunctionKeys.studioPivotTable)) {
      throw StateError('Report Studio pivot builder is not enabled.');
    }
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cutoffMs = period.days == null ? 0 : nowMs - period.days! * 86400000;
    final branchId = policy.branchId;
    switch (dataset.trim().toUpperCase()) {
      case 'SALES':
        final rows = await db.rawQuery(
          'SELECT COALESCE(c.name, \'Uncategorized\') AS grp, '
          'COUNT(DISTINCT s.sale_id) AS cnt, COALESCE(SUM(l.line_total_paise),0) AS tot '
          'FROM pos_sale_lines l '
          'JOIN pos_sales s ON s.sale_id=l.sale_id '
          'JOIN mst_items i ON i.item_id=l.item_id '
          'LEFT JOIN mst_categories c ON c.category_id=i.category_id '
          "WHERE s.branch_id=? AND s.status='POSTED' "
          'AND COALESCE(s.posted_at_ms, s.created_at_ms)>=? '
          'AND s.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL '
          'GROUP BY grp ORDER BY tot DESC LIMIT 50',
          [branchId, cutoffMs],
        );
        return [
          for (final r in rows)
            ReportsPivotRow(
              groupLabel: '${r['grp']}',
              recordCount: ModuleFoundation.number(r['cnt']),
              totalPaise: ModuleFoundation.number(r['tot']),
              secondaryLabel: '${ModuleFoundation.number(r['cnt'])} bill(s)',
            ),
        ];
      case 'EXPENSES':
        final rows = await db.rawQuery(
          'SELECT category_name AS grp, COUNT(1) AS cnt, COALESCE(SUM(amount_paise),0) AS tot '
          "FROM fin_expenses WHERE branch_id=? AND status='POSTED' "
          'AND occurred_at_ms>=? AND deleted_at_ms IS NULL '
          'GROUP BY category_name ORDER BY tot DESC LIMIT 50',
          [branchId, cutoffMs],
        );
        return [
          for (final r in rows)
            ReportsPivotRow(
              groupLabel: '${r['grp']}',
              recordCount: ModuleFoundation.number(r['cnt']),
              totalPaise: ModuleFoundation.number(r['tot']),
              secondaryLabel: '${ModuleFoundation.number(r['cnt'])} voucher(s)',
            ),
        ];
      case 'PURCHASES':
        final rows = await db.rawQuery(
          "SELECT COALESCE(mp.party_name, 'Supplier') AS grp, COUNT(1) AS cnt, COALESCE(SUM(p.total_paise),0) AS tot "
          'FROM pos_purchases p LEFT JOIN mst_parties mp ON mp.party_id=p.supplier_id '
          "WHERE p.branch_id=? AND p.status='POSTED' AND p.created_at_ms>=? AND p.deleted_at_ms IS NULL "
          'GROUP BY grp ORDER BY tot DESC LIMIT 50',
          [branchId, cutoffMs],
        );
        return [
          for (final r in rows)
            ReportsPivotRow(
              groupLabel: '${r['grp']}',
              recordCount: ModuleFoundation.number(r['cnt']),
              totalPaise: ModuleFoundation.number(r['tot']),
              secondaryLabel: '${ModuleFoundation.number(r['cnt'])} bill(s)',
            ),
        ];
      case 'INVENTORY':
        final rows = await db.rawQuery(
          'SELECT COALESCE(c.name, \'Uncategorized\') AS grp, COUNT(1) AS cnt, '
          'COALESCE(SUM(bi.cost_price_paise * COALESCE(('
          '  SELECT SUM(m.qty_delta_milli) FROM inv_stock_movements m '
          '  WHERE m.branch_id=bi.branch_id AND m.item_id=bi.item_id AND m.deleted_at_ms IS NULL'
          '), 0) / 1000), 0) AS tot '
          'FROM mst_branch_items bi JOIN mst_items i ON i.item_id=bi.item_id '
          'LEFT JOIN mst_categories c ON c.category_id=i.category_id '
          'WHERE bi.branch_id=? AND bi.deleted_at_ms IS NULL AND i.deleted_at_ms IS NULL '
          'GROUP BY grp ORDER BY tot DESC LIMIT 50',
          [branchId],
        );
        return [
          for (final r in rows)
            ReportsPivotRow(
              groupLabel: '${r['grp']}',
              recordCount: ModuleFoundation.number(r['cnt']),
              totalPaise: ModuleFoundation.number(r['tot']),
              secondaryLabel: '${ModuleFoundation.number(r['cnt'])} SKU(s)',
            ),
        ];
      default:
        throw const FormatException('Unsupported pivot dataset.');
    }
  });

  /// Saves a custom report definition into `rpt_definitions` using the exact
  /// SQLite schema (`owner_uid`, `name`, `spec_version`, `definition_json`,
  /// `state`, `output_format`) (`reports.report_studio.pivot_table`).
  Future<String> saveReportDefinition({
    required String title,
    required String reportKind,
    String outputFormat = 'PDF',
    Map<String, Object?> config = const {},
  }) async {
    final clean = title.trim();
    if (clean.isEmpty) throw const FormatException('Report title is required.');
    final cleanKind = reportKind.trim().toUpperCase();
    final cleanFmt = outputFormat.trim().toUpperCase();
    final db = await database.open();
    final uid = await foundation.newUid(db, 'rpt');
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final definitionJson = jsonEncode({
      'dataset': cleanKind,
      ...config,
    });
    await foundation.commitEnvelope<void>(
      canonicalKey: ReportsFunctionKeys.studioPivotTable,
      domain: 'report_def',
      aggregateUid: uid,
      auditAction: 'SAVE_REPORT_DEF',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'rpt_definitions',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': {
            'record_uid': uid,
            'name': clean,
            'spec_version': 1,
            'definition_json': definitionJson,
            'state': 'ACTIVE',
            'output_format': cleanFmt,
            'modified_at_ms': nowMs,
          },
        },
      },
      writeLocal: (txn, p) async {
        await txn.insert('rpt_definitions', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'owner_uid': '${p.actorUserId}',
          'name': clean,
          'spec_version': 1,
          'definition_json': definitionJson,
          'state': 'ACTIVE',
          'output_format': cleanFmt,
          'record_version': 1,
          'modified_at_ms': nowMs,
        });
      },
    );
    return uid;
  }

  /// Creates a device-local recurring schedule for a saved report definition
  /// in `ops_schedules` and links `rpt_definitions.schedule_uid`
  /// (`reports.report_studio.scheduled_reports`).
  Future<String> scheduleReport({
    required String reportUid,
    required String cadence, // 'DAILY' | 'WEEKLY' | 'MONTHLY'
  }) async {
    final cleanCadence = cadence.trim().toUpperCase();
    if (!const {'DAILY', 'WEEKLY', 'MONTHLY'}.contains(cleanCadence)) {
      throw const FormatException('Cadence must be DAILY, WEEKLY, or MONTHLY.');
    }
    final db = await database.open();
    final schedUid = await foundation.newUid(db, 'rsch');
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final stepDays = cleanCadence == 'DAILY'
        ? 1
        : cleanCadence == 'WEEKLY'
        ? 7
        : 30;
    await foundation.commitEnvelope<void>(
      canonicalKey: ReportsFunctionKeys.studioScheduledReports,
      domain: 'report_def',
      aggregateUid: schedUid,
      auditAction: 'SCHEDULE_REPORT',
      commandBody: {
        'action': 'schedule_report',
        'fields': {
          'schedule_uid': schedUid,
          'report_uid': reportUid,
          'cadence': cleanCadence,
        },
      },
      writeLocal: (txn, p) async {
        final defs = await txn.query(
          'rpt_definitions',
          where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, reportUid],
          limit: 1,
        );
        if (defs.length != 1) {
          throw StateError('Saved report definition not found in this branch.');
        }
        await txn.insert('ops_schedules', {
          'branch_id': p.branchId,
          'record_uid': schedUid,
          'source_kind': 'REPORT_SCHEDULE',
          'source_uid': reportUid,
          'cadence': cleanCadence,
          'timezone_name': 'Asia/Kolkata',
          'start_ms': nowMs,
          'next_due_ms': nowMs + stepDays * 86400000,
          'state': 'ACTIVE',
          'record_version': 1,
          'modified_at_ms': nowMs,
        });
        await txn.update(
          'rpt_definitions',
          {
            'schedule_uid': schedUid,
            'record_version':
                ModuleFoundation.number(defs.single['record_version']) + 1,
            'modified_at_ms': nowMs,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, reportUid],
        );
      },
    );
    return schedUid;
  }

  /// Pauses or resumes a local report schedule (`reports.report_studio.scheduled_reports`).
  Future<void> toggleReportSchedule({
    required String scheduleUid,
    required bool active,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextState = active ? 'ACTIVE' : 'PAUSED';
    await foundation.commitEnvelope<void>(
      canonicalKey: ReportsFunctionKeys.studioScheduledReports,
      domain: 'report_def',
      aggregateUid: scheduleUid,
      auditAction: active ? 'RESUME_REPORT_SCHEDULE' : 'PAUSE_REPORT_SCHEDULE',
      commandBody: {
        'action': 'toggle_schedule',
        'fields': {'schedule_uid': scheduleUid, 'state': nextState},
      },
      writeLocal: (txn, p) async {
        await txn.update(
          'ops_schedules',
          {'state': nextState, 'modified_at_ms': nowMs},
          where:
              "branch_id=? AND record_uid=? AND source_kind='REPORT_SCHEDULE'",
          whereArgs: [p.branchId, scheduleUid],
        );
      },
    );
  }

  /// Guarded CSV export with formula-injection protection (`reports.report_studio.export_pdf`).
  Future<String> exportSummaryCsv(
    ReportsSnapshot snap, {
    ReportsPeriod? period,
  }) async {
    final policy = await foundation.loadPolicy();
    if (!policy.can(ReportsFunctionKeys.studioExport)) {
      throw StateError(
        'Permission denied for ${ReportsFunctionKeys.studioExport}.',
      );
    }
    final fresh = await load(period: period ?? snap.period);
    return ModuleFoundation.exportCsv(
      filePrefix: 'kallah_summary_report',
      headers: const ['Metric', 'Value'],
      rows: [
        ['Branch', _safeCsvCell(fresh.policy.branchName)],
        ['Period', _safeCsvCell(fresh.period.label)],
        if (policy.can(ReportsFunctionKeys.salesReturnAdjustedRevenue)) ...[
          ['Gross Posted Sales', ModuleFoundation.rupees(fresh.salesTotalPaise)],
          ['Approved Sale Returns', ModuleFoundation.rupees(fresh.saleReturnsPaise)],
          ['Net Retained Sales', ModuleFoundation.rupees(fresh.netSalesPaise)],
        ],
        if (policy.can(ReportsFunctionKeys.salesProfit)) ...[
          ['Sales Bills', fresh.salesCount],
          ['Estimated COGS', ModuleFoundation.rupees(fresh.estimatedCogsPaise)],
          ['Estimated Gross Profit', ModuleFoundation.rupees(fresh.grossProfitPaise)],
        ],
        if (policy.can(ReportsFunctionKeys.inventoryPurchase)) ...[
          ['Purchase Spend', ModuleFoundation.rupees(fresh.purchaseTotalPaise)],
          ['Inventory Value', ModuleFoundation.rupees(fresh.stockValuePaise)],
        ],
        if (policy.can(ReportsFunctionKeys.financialTax)) ...[
          ['Operating Expenses', ModuleFoundation.rupees(fresh.expenseTotalPaise)],
          ['Net Operating Profit', ModuleFoundation.rupees(fresh.netOperatingProfitPaise)],
        ],
        if (policy.can(ReportsFunctionKeys.financialTaxSummary)) ...[
          ['Output Tax Collected', ModuleFoundation.rupees(fresh.taxTotalPaise)],
          ['Input Tax / Charges', ModuleFoundation.rupees(fresh.inputTaxPaise)],
          ['Net Tax Estimate', ModuleFoundation.rupees(fresh.netTaxPayablePaise)],
        ],
        if (policy.can(ReportsFunctionKeys.customersReport)) ...[
          ['Customers', fresh.customerCount],
          ['Repeat Customers', fresh.repeatCustomerCount],
        ],
        if (policy.can(ReportsFunctionKeys.ordersReport)) ...[
          ['Completed Orders', fresh.ordersCompletedCount],
          ['Open Orders', fresh.ordersOpenCount],
        ],
      ],
    );
  }
}
