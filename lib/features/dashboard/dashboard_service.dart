import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// Canonical feature keys for the Dashboard module.
///
/// Mirrors the exact 9 `dashboard.*` entries seeded in the controlling catalog
/// (`dnatechy_kallah_hosting_database.sql`).
abstract final class DashboardFunctionKeys {
  static const open = 'dashboard.overview.open';
  static const applyFeatureVisibility =
      'dashboard.overview.apply_feature_visibility';
  static const branchSalesKpi = 'dashboard.overview.branch_sales_kpi';
  static const selectPeriod = 'dashboard.overview.select_period';
  static const kpiDrilldown = 'dashboard.overview.kpi_drilldown';
  static const financialPrivacyGuard =
      'dashboard.overview.financial_privacy_guard';
  static const presentAttentionStrip =
      'dashboard.overview.present_attention_strip';
  static const presentProfitPreview =
      'dashboard.overview.present_profit_preview';
  static const renderPaymentPie = 'dashboard.overview.render_payment_pie';

  static const all = <String>[
    open,
    applyFeatureVisibility,
    branchSalesKpi,
    selectPeriod,
    kpiDrilldown,
    financialPrivacyGuard,
    presentAttentionStrip,
    presentProfitPreview,
    renderPaymentPie,
  ];
}

/// Severity classification for actionable items in the Attention Strip.
enum DashboardAttentionSeverity { critical, warning, info }

/// Actionable alert rendered inside the Dashboard Attention Strip.
class DashboardAttentionItem {
  const DashboardAttentionItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.severity,
    required this.moduleId,
    required this.actionId,
    this.count = 0,
  });

  final String id;
  final String title;
  final String subtitle;
  final DashboardAttentionSeverity severity;
  final String moduleId;
  final String actionId;
  final int count;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'severity': severity.name,
        'moduleId': moduleId,
        'actionId': actionId,
        'count': count,
      };
}

/// Branch-scoped profit preview for a dashboard period.
class DashboardProfitPreview {
  const DashboardProfitPreview({
    required this.grossSalesPaise,
    required this.saleReturnsPaise,
    required this.estimatedCogsPaise,
    required this.operatingExpensesPaise,
    required this.missingCostLines,
    required this.salesCount,
  });

  final int grossSalesPaise;
  final int saleReturnsPaise;
  final int estimatedCogsPaise;
  final int operatingExpensesPaise;
  final int missingCostLines;
  final int salesCount;

  int get netSalesPaise =>
      (grossSalesPaise - saleReturnsPaise).clamp(0, 1 << 62).toInt();

  int get grossProfitPaise => netSalesPaise - estimatedCogsPaise;

  int get netProfitPaise => grossProfitPaise - operatingExpensesPaise;

  double? get netMarginPct =>
      netSalesPaise <= 0 ? null : (netProfitPaise * 100.0) / netSalesPaise;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'grossSalesPaise': grossSalesPaise,
        'saleReturnsPaise': saleReturnsPaise,
        'netSalesPaise': netSalesPaise,
        'estimatedCogsPaise': estimatedCogsPaise,
        'operatingExpensesPaise': operatingExpensesPaise,
        'grossProfitPaise': grossProfitPaise,
        'netProfitPaise': netProfitPaise,
        'netMarginPct': netMarginPct,
        'missingCostLines': missingCostLines,
        'salesCount': salesCount,
      };
}

/// One slice of the payment-method breakdown donut chart.
class DashboardPaymentSlice {
  const DashboardPaymentSlice({
    required this.code,
    required this.label,
    required this.amountPaise,
    required this.count,
    this.confirmed = true,
  });

  final String code;
  final String label;
  final int amountPaise;
  final int count;
  final bool confirmed;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'code': code,
        'label': label,
        'amountPaise': amountPaise,
        'count': count,
        'confirmed': confirmed,
      };
}

/// Per-period supplemental metrics loaded from local branch SQLite tables.
class DashboardPeriodMetrics {
  const DashboardPeriodMetrics({
    required this.periodKey,
    required this.label,
    required this.days,
    this.profitPreview,
    this.paymentSlices = const <DashboardPaymentSlice>[],
  });

  final String periodKey;
  final String label;
  final int days;
  final DashboardProfitPreview? profitPreview;
  final List<DashboardPaymentSlice> paymentSlices;
}

/// Authorized read-only dashboard snapshot covering policy and supplemental
/// period analytics (profit preview, payment breakdown, attention signals).
class DashboardSupplementalSnapshot {
  const DashboardSupplementalSnapshot({
    required this.policy,
    required this.periods,
    required this.pendingDigitalCount,
    required this.pendingDigitalPaise,
  });

  final ModulePolicySnapshot policy;
  final Map<String, DashboardPeriodMetrics> periods;
  final int pendingDigitalCount;
  final int pendingDigitalPaise;
}

/// Read-only branch-scoped query service for Dashboard policy, Profit Preview,
/// Payment Method Pie breakdown, and Attention Strip signals.
class DashboardService {
  DashboardService(this.database, {this.controller})
      : foundation = ModuleFoundation(
          database,
          moduleCode: 'dashboard',
          controller: controller,
        );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  /// Loads and validates the active branch policy for the Dashboard module.
  Future<ModulePolicySnapshot> loadAuthorizedPolicy() async {
    final policy = await foundation.loadPolicy();
    if (policy.deviceLocked ||
        !policy.moduleEnabled ||
        policy.accessError != null ||
        policy.branchId <= 0 ||
        policy.branchUid != database.branchUid) {
      throw StateError(
        policy.accessError ?? 'The active branch session is unavailable.',
      );
    }
    return policy;
  }

  /// Loads policy-gated Profit Preview, Payment Method Pie, and pending
  /// digital verification counts for `today`, `last7`, and `last30`.
  Future<DashboardSupplementalSnapshot> loadSupplemental({
    ModulePolicySnapshot? existingPolicy,
    DateTime? nowOverride,
  }) async {
    final policy = existingPolicy ?? await loadAuthorizedPolicy();
    final branchId = policy.branchId;
    final now = nowOverride ?? DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);

    final canProfit = policy.can(DashboardFunctionKeys.open) &&
        policy.can(DashboardFunctionKeys.presentProfitPreview);
    final canPaymentPie = policy.can(DashboardFunctionKeys.open) &&
        policy.can(DashboardFunctionKeys.renderPaymentPie);
    final canAttention = policy.can(DashboardFunctionKeys.open) &&
        policy.can(DashboardFunctionKeys.presentAttentionStrip);

    return database.transaction((db) async {
      var pendingDigitalCount = 0;
      var pendingDigitalPaise = 0;
      if (canAttention) {
        final pendingRow = (await db.rawQuery(
          'SELECT COUNT(1) AS cnt, COALESCE(SUM(amount_paise), 0) AS tot '
          'FROM fin_payments '
          "WHERE branch_id=? AND direction='IN' AND payment_status='PENDING' "
          'AND deleted_at_ms IS NULL',
          [branchId],
        ))
            .single;
        pendingDigitalCount = ModuleFoundation.number(pendingRow['cnt']);
        pendingDigitalPaise = ModuleFoundation.number(pendingRow['tot']);
      }

      const specs = <(String, String, int)>[
        ('today', 'Today', 1),
        ('last7', 'Last 7 Days', 7),
        ('last30', 'Last 30 Days', 30),
      ];

      final periods = <String, DashboardPeriodMetrics>{};
      for (final (key, label, days) in specs) {
        final startMs = todayStart
            .subtract(Duration(days: days - 1))
            .millisecondsSinceEpoch;
        DashboardProfitPreview? profit;
        if (canProfit) {
          profit = await _loadProfitPreview(db, branchId, startMs);
        }
        var slices = const <DashboardPaymentSlice>[];
        if (canPaymentPie) {
          slices = await _loadPaymentSlices(db, branchId, startMs);
        }
        periods[key] = DashboardPeriodMetrics(
          periodKey: key,
          label: label,
          days: days,
          profitPreview: profit,
          paymentSlices: slices,
        );
      }

      return DashboardSupplementalSnapshot(
        policy: policy,
        periods: periods,
        pendingDigitalCount: pendingDigitalCount,
        pendingDigitalPaise: pendingDigitalPaise,
      );
    });
  }

  Future<DashboardProfitPreview> _loadProfitPreview(
    dynamic db,
    int branchId,
    int startMs,
  ) async {
    final salesRow = (await db.rawQuery(
      'SELECT COUNT(1) AS cnt, COALESCE(SUM(total_paise), 0) AS tot '
      'FROM pos_sales '
      "WHERE branch_id=? AND status='POSTED' "
      'AND COALESCE(posted_at_ms, created_at_ms)>=? '
      'AND deleted_at_ms IS NULL',
      [branchId, startMs],
    ))
        .single as Map<String, Object?>;

    final retRow = (await db.rawQuery(
      'SELECT COALESCE(SUM(total_paise), 0) AS tot '
      'FROM pos_returns '
      "WHERE branch_id=? AND return_type='SALE_RETURN' AND status='POSTED' "
      'AND COALESCE(posted_at_ms, created_at_ms)>=? '
      'AND deleted_at_ms IS NULL',
      [branchId, startMs],
    ))
        .single as Map<String, Object?>;

    final cogsRow = (await db.rawQuery(
      'SELECT '
      'COALESCE(SUM((l.qty_milli * COALESCE(bi.cost_price_paise, 0) + 500) / 1000), 0) AS cogs, '
      'COALESCE(SUM(CASE WHEN COALESCE(bi.cost_price_paise, 0) <= 0 THEN 1 ELSE 0 END), 0) AS missing_cost '
      'FROM pos_sale_lines l '
      'JOIN pos_sales s ON s.sale_id=l.sale_id '
      'LEFT JOIN mst_branch_items bi '
      '  ON bi.branch_id=s.branch_id AND bi.item_id=l.item_id AND bi.deleted_at_ms IS NULL '
      "WHERE s.branch_id=? AND s.status='POSTED' "
      'AND COALESCE(s.posted_at_ms, s.created_at_ms)>=? '
      'AND s.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL',
      [branchId, startMs],
    ))
        .single as Map<String, Object?>;

    final expRow = (await db.rawQuery(
      'SELECT COALESCE(SUM(amount_paise), 0) AS tot '
      'FROM fin_expenses '
      "WHERE branch_id=? AND status='POSTED' "
      'AND occurred_at_ms>=? AND deleted_at_ms IS NULL',
      [branchId, startMs],
    ))
        .single as Map<String, Object?>;

    return DashboardProfitPreview(
      grossSalesPaise: ModuleFoundation.number(salesRow['tot']),
      saleReturnsPaise: ModuleFoundation.number(retRow['tot']),
      estimatedCogsPaise: ModuleFoundation.number(cogsRow['cogs']),
      operatingExpensesPaise: ModuleFoundation.number(expRow['tot']),
      missingCostLines: ModuleFoundation.number(cogsRow['missing_cost']),
      salesCount: ModuleFoundation.number(salesRow['cnt']),
    );
  }

  Future<List<DashboardPaymentSlice>> _loadPaymentSlices(
    dynamic db,
    int branchId,
    int startMs,
  ) async {
    final rows = await db.rawQuery(
      'SELECT method, payment_status, COUNT(1) AS cnt, '
      'COALESCE(SUM(amount_paise), 0) AS tot '
      'FROM fin_payments '
      "WHERE branch_id=? AND direction='IN' AND sale_id IS NOT NULL "
      "AND payment_status IN ('CONFIRMED','PENDING') "
      'AND occurred_at_ms>=? AND deleted_at_ms IS NULL '
      'GROUP BY method, payment_status '
      'ORDER BY tot DESC',
      [branchId, startMs],
    ) as List<Map<String, Object?>>;

    final merged = <String, ({String label, int amount, int count, bool confirmed})>{};
    for (final r in rows) {
      final amount = ModuleFoundation.number(r['tot']);
      if (amount <= 0) continue;
      final count = ModuleFoundation.number(r['cnt']);
      final status = (r['payment_status']?.toString() ?? 'CONFIRMED').toUpperCase();
      final rawMethod = (r['method']?.toString() ?? 'OTHER').toUpperCase();
      final isPending = status == 'PENDING';
      final code = isPending ? 'PENDING' : _normalizeMethod(rawMethod);
      final label = isPending ? 'Pending Verification' : _methodLabel(code);
      final prev = merged[code];
      merged[code] = (
        label: label,
        amount: (prev?.amount ?? 0) + amount,
        count: (prev?.count ?? 0) + count,
        confirmed: !isPending,
      );
    }

    // Unpaid / Credit balance on posted sales in this period.
    final creditRow = (await db.rawQuery(
      'SELECT COUNT(1) AS cnt, '
      'COALESCE(SUM(unpaid), 0) AS tot FROM ('
      '  SELECT s.sale_id, '
      '    (s.total_paise - COALESCE(('
      '      SELECT SUM(p.amount_paise) FROM fin_payments p '
      '      WHERE p.sale_id=s.sale_id AND p.direction=\'IN\' '
      "        AND p.payment_status IN ('CONFIRMED','PENDING') "
      '        AND p.deleted_at_ms IS NULL'
      '    ), 0)) AS unpaid '
      '  FROM pos_sales s '
      "  WHERE s.branch_id=? AND s.status='POSTED' "
      '    AND COALESCE(s.posted_at_ms, s.created_at_ms)>=? '
      '    AND s.deleted_at_ms IS NULL'
      ') t WHERE t.unpaid > 0',
      [branchId, startMs],
    ))
        .single as Map<String, Object?>;
    final creditPaise = ModuleFoundation.number(creditRow['tot']);
    final creditCount = ModuleFoundation.number(creditRow['cnt']);
    if (creditPaise > 0) {
      merged['CREDIT'] = (
        label: 'Credit / Unpaid',
        amount: creditPaise,
        count: creditCount,
        confirmed: false,
      );
    }

    final slices = <DashboardPaymentSlice>[
      for (final entry in merged.entries)
        DashboardPaymentSlice(
          code: entry.key,
          label: entry.value.label,
          amountPaise: entry.value.amount,
          count: entry.value.count,
          confirmed: entry.value.confirmed,
        ),
    ]..sort((a, b) => b.amountPaise.compareTo(a.amountPaise));
    return slices;
  }

  static String _normalizeMethod(String method) => switch (method) {
        'CASH' => 'CASH',
        'UPI' || 'QR' => 'UPI',
        'CARD' || 'DEBIT_CARD' || 'CREDIT_CARD' => 'CARD',
        'BANK' || 'BANK_TRANSFER' || 'NEFT' || 'IMPS' => 'BANK',
        'CHEQUE' => 'CHEQUE',
        _ => 'OTHER',
      };

  static String _methodLabel(String code) => switch (code) {
        'CASH' => 'Cash',
        'UPI' => 'UPI',
        'CARD' => 'Card',
        'BANK' => 'Bank Transfer',
        'CHEQUE' => 'Cheque',
        _ => 'Other',
      };
}
