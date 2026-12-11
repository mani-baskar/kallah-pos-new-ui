import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/document_share/document_share_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/print/print_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'reports_service.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late final ReportsService _service = ReportsService(
    widget.database,
    controller: widget.controller,
  );
  ReportsPeriod _period = ReportsPeriod.d30;
  late Future<ReportsSnapshot> _snapshot = _service.load(period: _period);
  ReportsSnapshot? _lastData;
  String _selectedId = 'overview';
  String _catalogQuery = '';
  String _pivotDataset = 'SALES';
  List<ReportsPivotRow>? _pivotRows;
  bool _loadingPivot = false;
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(
      id: 'sales',
      title: 'Sales & Profit',
      icon: Icons.trending_up_outlined,
    ),
    UiItem(
      id: 'inventory',
      title: 'Stock & Purchase',
      icon: Icons.inventory_2_outlined,
    ),
    UiItem(
      id: 'financial',
      title: 'Financial & Tax',
      icon: Icons.account_balance_outlined,
    ),
    UiItem(id: 'people', title: 'People', icon: Icons.groups_outlined),
    UiItem(
      id: 'orders',
      title: 'Orders & Trends',
      icon: Icons.schedule_outlined,
    ),
    UiItem(id: 'studio', title: 'Report Studio', icon: Icons.tune_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _sub = AppDataProvider.shared.catalogChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _refresh({ReportsPeriod? period}) {
    if (!mounted) return;
    setState(() {
      if (period != null) _period = period;
      _snapshot = _service.load(period: _period);
      _pivotRows = null;
    });
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
    if (p.canAny([
      ReportsFunctionKeys.overviewOpen,
      ReportsFunctionKeys.overviewBranchNavigation,
      ReportsFunctionKeys.overviewSourceCoverageNotice,
    ]))
      _tabs[0],
    if (p.canAny([
      ReportsFunctionKeys.salesReturnAdjustedRevenue,
      ReportsFunctionKeys.salesProfit,
      ReportsFunctionKeys.salesPeriodVariance,
    ]))
      _tabs[1],
    if (p.canAny([
      ReportsFunctionKeys.inventoryPurchase,
      ReportsFunctionKeys.inventoryStockAgeing,
      ReportsFunctionKeys.inventoryPurchasePriceVariance,
      ReportsFunctionKeys.inventorySupplierPerformance,
    ]))
      _tabs[2],
    if (p.canAny([
      ReportsFunctionKeys.financialTax,
      ReportsFunctionKeys.financialCashIncomeBridge,
      ReportsFunctionKeys.financialTaxSummary,
    ]))
      _tabs[3],
    if (p.canAny([
      ReportsFunctionKeys.customersReport,
      ReportsFunctionKeys.customersEmployeeProductivity,
      ReportsFunctionKeys.customersSupplierReliability,
    ]))
      _tabs[4],
    if (p.canAny([
      ReportsFunctionKeys.ordersReport,
      ReportsFunctionKeys.ordersPeakHourAnalysis,
      ReportsFunctionKeys.ordersSalesForecast,
    ]))
      _tabs[5],
    if (p.canAny([
      ReportsFunctionKeys.studioManage,
      ReportsFunctionKeys.studioPivotTable,
      ReportsFunctionKeys.studioExport,
      ReportsFunctionKeys.studioScheduledReports,
    ]))
      _tabs[6],
  ];

  Future<void> _navigateReportTab(String tabId) async {
    try {
      final nav = await _service.resolveReportNavigation(
        targetTab: tabId,
        period: _period,
      );
      if (!mounted) return;
      setState(() => _selectedId = nav.targetTab);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _runPivot(String dataset) async {
    setState(() {
      _pivotDataset = dataset;
      _loadingPivot = true;
    });
    try {
      final rows = await _service.runPivotReport(
        dataset: dataset,
        period: _period,
      );
      if (!mounted) return;
      setState(() {
        _pivotRows = rows;
        _loadingPivot = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingPivot = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _openSaveDefinitionDialog() async {
    final result =
        await showDialog<({String title, String dataset, String format})>(
          context: context,
          builder: (_) =>
              _SaveReportDefinitionDialog(initialDataset: _pivotDataset),
        );
    if (result == null || result.title.isEmpty || !mounted) return;
    final title = result.title;
    final dataset = result.dataset;
    final format = result.format;
    try {
      await _service.saveReportDefinition(
        title: title,
        reportKind: dataset,
        outputFormat: format,
        config: {'period': _period.id},
      );
      _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved report "$title" locally.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _scheduleDefinition(Map<String, Object?> def) async {
    var cadence = 'WEEKLY';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text('Schedule · ${def['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: cadence,
                decoration: const InputDecoration(
                  labelText: 'Cadence',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'DAILY', child: Text('Daily')),
                  DropdownMenuItem(value: 'WEEKLY', child: Text('Weekly')),
                  DropdownMenuItem(value: 'MONTHLY', child: Text('Monthly')),
                ],
                onChanged: (v) {
                  if (v != null) setDialog(() => cadence = v);
                },
              ),
              const SizedBox(height: 10),
              Text(
                'Device-local schedule: runs when this app is opened on or after due time (OS background restrictions apply).',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Schedule'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _service.scheduleReport(
        reportUid: '${def['record_uid']}',
        cadence: cadence,
      );
      _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Scheduled $cadence local run.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _exportCsv(ReportsSnapshot data) async {
    try {
      final path = await _service.exportSummaryCsv(data, period: _period);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('CSV saved: $path')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Future<void> _pdf({required bool share}) async {
    Future<void> authorize() async {
      final policy = await _service.foundation.loadPolicy();
      if (!policy.can(ReportsFunctionKeys.studioExport)) {
        throw StateError('Report export access denied');
      }
    }

    try {
      await authorize();
      final data = await _service.load(period: _period);
      final p = data.policy;
      final rows = <List<String>>[
        if (p.can(ReportsFunctionKeys.salesReturnAdjustedRevenue)) ...[
          [
            'Gross Posted Sales',
            ModuleFoundation.rupees(data.salesTotalPaise).replaceAll('₹', 'INR '),
          ],
          [
            'Net Retained Sales',
            ModuleFoundation.rupees(data.netSalesPaise).replaceAll('₹', 'INR '),
          ],
        ],
        if (p.can(ReportsFunctionKeys.salesProfit))
          [
            'Estimated Gross Profit',
            ModuleFoundation.rupees(data.grossProfitPaise).replaceAll('₹', 'INR '),
          ],
        if (p.can(ReportsFunctionKeys.inventoryPurchase))
          [
            'Stock Valuation',
            ModuleFoundation.rupees(data.stockValuePaise).replaceAll('₹', 'INR '),
          ],
        if (p.can(ReportsFunctionKeys.financialTax)) ...[
          [
            'Operating Expenses',
            ModuleFoundation.rupees(data.expenseTotalPaise).replaceAll('₹', 'INR '),
          ],
          [
            'Net Operating Profit',
            ModuleFoundation.rupees(data.netOperatingProfitPaise)
                .replaceAll('₹', 'INR '),
          ],
        ],
        if (p.can(ReportsFunctionKeys.financialTaxSummary))
          [
            'Net Tax Estimate',
            ModuleFoundation.rupees(data.netTaxPayablePaise).replaceAll('₹', 'INR '),
          ],
      ];
      final bytes = await PrintEngine.tablePdf(
        branding: (await BillPrinterConfig.resolveBusinessHeader(widget.database)).branding,
        title: '${p.branchName} · Reports (${data.period.label})',
        headers: const ['Metric', 'Value'],
        rows: rows,
        details: [
          'Active branch: ${p.branchName} (${p.branchCode})',
          'Window: ${data.period.label} · Local encrypted SQLite data',
        ],
      );
      if (share) {
        await DocumentShareEngine.share(
          bytes: bytes,
          name: 'KALLAH_Branch_Report',
          mimeType: 'application/pdf',
          destination: ShareDestination.system,
          authorize: authorize,
        );
      } else {
        if (!mounted) return;
        await PrintEngine.preview(
          context: context,
          bytes: bytes,
          name: 'Branch report',
          authorize: authorize,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ReportsSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasData) _lastData = result.requireData;
      final data = result.data ?? _lastData;
      if (result.hasError && data == null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load reports: ${result.error}'),
              TextButton(onPressed: _refresh, child: const Text('Retry')),
            ],
          ),
        );
      }
      if (data == null) return const Center(child: CircularProgressIndicator());
      final p = data.policy;
      if (p.deviceLocked || !p.moduleEnabled || p.accessError != null) {
        return ModuleBlockedView(policy: p, onRetry: _refresh);
      }
      final visible = _visibleTabs(p);
      if (visible.isEmpty) {
        return const Center(child: Text('No Reports submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('reports-submodules'),
          items: visible,
          style: UiSubModuleStyle.compactPills,
          selectedId: activeId,
          contentHeight: c.maxHeight.isFinite
              ? (c.maxHeight - 56).clamp(1.0, 3000.0).toDouble()
              : 480.0,
          onChanged: (tab) => setState(() => _selectedId = tab.id),
          pageBuilder: (_, tab) => _buildTab(data, tab.id),
        ),
      );
    },
  );

  Widget _periodHeader(ReportsSnapshot data) {
    final p = data.policy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              p.branchName,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(data.period.label),
            ),
            if (p.can(ReportsFunctionKeys.studioExport)) ...[
              IconButton(
                tooltip: 'PDF preview and print',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.print_outlined, size: 20),
                onPressed: () => _pdf(share: false),
              ),
              IconButton(
                tooltip: 'Share PDF',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.share_outlined, size: 20),
                onPressed: () => _pdf(share: true),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _exportCsv(data),
                icon: const Icon(Icons.download_outlined, size: 17),
                label: const Text('CSV'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final preset in ReportsPeriod.presets) ...[
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(preset.label),
                  selected: _period.id == preset.id,
                  onSelected: (_) => _refresh(period: preset),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTab(ReportsSnapshot data, String id) => switch (id) {
    'overview' => _buildOverview(data),
    'sales' => _buildSalesProfit(data),
    'inventory' => _buildInventoryPurchase(data),
    'financial' => _buildFinancialTax(data),
    'people' => _buildPeople(data),
    'orders' => _buildOrdersTrends(data),
    'studio' => _buildStudio(data),
    _ => const SizedBox.shrink(),
  };

  Widget _buildOverview(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canNav = p.can(ReportsFunctionKeys.overviewBranchNavigation);
    final catalog = <(String, String, String, IconData, bool)>[
      (
        'sales',
        'Sales & Profit Analysis',
        'Return-adjusted revenue, margins, period variance',
        Icons.trending_up_outlined,
        p.canAny([
          ReportsFunctionKeys.salesReturnAdjustedRevenue,
          ReportsFunctionKeys.salesProfit,
          ReportsFunctionKeys.salesPeriodVariance,
        ]),
      ),
      (
        'inventory',
        'Stock & Purchase Analysis',
        'Valuation bridge, ageing bands, PPV, supplier spend',
        Icons.inventory_2_outlined,
        p.canAny([
          ReportsFunctionKeys.inventoryPurchase,
          ReportsFunctionKeys.inventoryStockAgeing,
          ReportsFunctionKeys.inventoryPurchasePriceVariance,
          ReportsFunctionKeys.inventorySupplierPerformance,
        ]),
      ),
      (
        'financial',
        'Financial & Tax Reports',
        'Management P&L, cash-to-income bridge, GST summary',
        Icons.account_balance_outlined,
        p.canAny([
          ReportsFunctionKeys.financialTax,
          ReportsFunctionKeys.financialCashIncomeBridge,
          ReportsFunctionKeys.financialTaxSummary,
        ]),
      ),
      (
        'people',
        'People & Business Analysis',
        'Customer cohorts, staff productivity, supplier fill rate',
        Icons.groups_outlined,
        p.canAny([
          ReportsFunctionKeys.customersReport,
          ReportsFunctionKeys.customersEmployeeProductivity,
          ReportsFunctionKeys.customersSupplierReliability,
        ]),
      ),
      (
        'orders',
        'Orders, Trends & Forecast',
        'Fulfilment timing, peak hours, 7-day sales forecast',
        Icons.schedule_outlined,
        p.canAny([
          ReportsFunctionKeys.ordersReport,
          ReportsFunctionKeys.ordersPeakHourAnalysis,
          ReportsFunctionKeys.ordersSalesForecast,
        ]),
      ),
      (
        'studio',
        'Custom Report Studio',
        'Live pivot builder, saved views, local schedules & exports',
        Icons.tune_outlined,
        p.canAny([
          ReportsFunctionKeys.studioManage,
          ReportsFunctionKeys.studioPivotTable,
          ReportsFunctionKeys.studioScheduledReports,
          ReportsFunctionKeys.studioExport,
        ]),
      ),
    ];
    final q = _catalogQuery.trim().toLowerCase();
    final filteredCatalog = catalog.where((c) {
      if (!c.$5) return false;
      if (q.isEmpty) return true;
      return c.$2.toLowerCase().contains(q) || c.$3.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        if (p.can(ReportsFunctionKeys.overviewSourceCoverageNotice)) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.verified_outlined, color: colors.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Source coverage (${p.branchName} · single-branch local SQLite): '
                    '${data.salesCount} posted bills · ${data.missingCostItemCount} SKU(s) missing cost · '
                    '${data.pendingPaymentCount} pending digital payment(s) · '
                    '${data.unsyncedOutboxCount} pending sync event(s).',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: TextField(
            onChanged: (v) => setState(() => _catalogQuery = v),
            decoration: const InputDecoration(
              hintText: 'Search report categories...',
              prefixIcon: Icon(Icons.search_rounded, size: 19),
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final entry in filteredCatalog)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(entry.$4, color: colors.primary),
              title: Text(
                entry.$2,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(entry.$3),
              trailing: canNav
                  ? const Icon(Icons.chevron_right_rounded)
                  : null,
              onTap: canNav ? () => _navigateReportTab(entry.$1) : null,
            ),
          ),
      ],
    );
  }

  Widget _buildSalesProfit(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    final varPct = data.periodSalesVariancePct;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (p.can(ReportsFunctionKeys.salesReturnAdjustedRevenue)) ...[
              ModuleKpiCard(
                title: 'Gross Posted Sales',
                value: ModuleFoundation.rupees(data.salesTotalPaise),
                subtitle:
                    '${data.salesCount} bills · Disc ${ModuleFoundation.rupees(data.discountTotalPaise)}',
                icon: Icons.point_of_sale_outlined,
              ),
              ModuleKpiCard(
                title: 'Approved Returns',
                value: ModuleFoundation.rupees(data.saleReturnsPaise),
                subtitle: '${data.saleReturnsCount} posted sale return(s)',
                icon: Icons.assignment_return_outlined,
              ),
              ModuleKpiCard(
                title: 'Net Retained Sales',
                value: ModuleFoundation.rupees(data.netSalesPaise),
                subtitle: 'Gross sales minus approved returns',
                icon: Icons.trending_up_outlined,
              ),
            ],
            if (p.can(ReportsFunctionKeys.salesProfit))
              ModuleKpiCard(
                title: 'Est. Gross Profit',
                value: ModuleFoundation.rupees(data.grossProfitPaise),
                subtitle:
                    'Est. COGS ${ModuleFoundation.rupees(data.estimatedCogsPaise)}',
                icon: Icons.insights_outlined,
              ),
            if (p.can(ReportsFunctionKeys.salesPeriodVariance))
              ModuleKpiCard(
                title: 'Period Variance',
                value: varPct == null
                    ? 'N/A'
                    : '${varPct >= 0 ? '+' : ''}${varPct.toStringAsFixed(1)}%',
                subtitle:
                    'Prior window: ${ModuleFoundation.rupees(data.priorPeriodSalesPaise)}',
                icon: Icons.compare_arrows_outlined,
              ),
          ],
        ),
        if (p.can(ReportsFunctionKeys.salesPeriodVariance) &&
            data.paymentMix.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Payment Realization Mix',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          for (final entry in data.paymentMix.entries)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text(entry.key),
                trailing: Text(
                  ModuleFoundation.rupees(entry.value),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
        if (p.can(ReportsFunctionKeys.salesProfit)) ...[
          const SizedBox(height: 16),
          Text(
            'Invoice Margin Detail (${data.invoiceMargins.length})',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          if (data.invoiceMargins.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No posted invoices in this period.'),
              ),
            )
          else
            for (final inv in data.invoiceMargins)
              Builder(
                builder: (_) {
                  final total = ModuleFoundation.number(inv['total_paise']);
                  final cogs = ModuleFoundation.number(inv['cogs_paise']);
                  final missing = ModuleFoundation.number(
                    inv['missing_cost_lines'],
                  );
                  final margin = total - cogs;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text(
                        '${inv['sale_no']} · ${inv['customer_name'] ?? 'Walk-in'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        missing > 0
                            ? 'Est. margin ${ModuleFoundation.rupees(margin)} · ⚠ $missing line(s) missing cost'
                            : 'COGS ${ModuleFoundation.rupees(cogs)} · Margin ${ModuleFoundation.rupees(margin)}',
                      ),
                      trailing: Text(
                        ModuleFoundation.rupees(total),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  );
                },
              ),
        ],
      ],
    );
  }

  Widget _buildInventoryPurchase(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (p.can(ReportsFunctionKeys.inventoryPurchase)) ...[
              ModuleKpiCard(
                title: 'Stock Valuation',
                value: ModuleFoundation.rupees(data.stockValuePaise),
                subtitle: data.negativeStockCount > 0
                    ? '${data.negativeStockCount} negative balance item(s)'
                    : 'Branch on-hand cost basis',
                icon: Icons.inventory_2_outlined,
              ),
              ModuleKpiCard(
                title: 'Purchase Spend',
                value: ModuleFoundation.rupees(data.purchaseTotalPaise),
                subtitle: '${data.purchaseCount} posted invoice(s)',
                icon: Icons.shopping_bag_outlined,
              ),
            ],
          ],
        ),
        if (p.can(ReportsFunctionKeys.inventoryPurchase) &&
            data.movementBreakdown.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Stock Ledger Movements by Reason',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final e in data.movementBreakdown.entries)
                Chip(label: Text('${e.key}: ${e.value}')),
            ],
          ),
        ],
        if (p.can(ReportsFunctionKeys.inventoryStockAgeing)) ...[
          const SizedBox(height: 16),
          Text(
            'Stock Ageing Bands',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          for (final band in data.stockAgeingBands.entries)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text(band.key, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${band.value.items} SKU(s) with positive balance'),
                trailing: Text(
                  ModuleFoundation.rupees(band.value.valuePaise),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
        if (p.can(ReportsFunctionKeys.inventoryPurchasePriceVariance)) ...[
          const SizedBox(height: 16),
          Text(
            'Purchase Price Variance (PPV)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          if (data.purchasePriceVariances.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No posted purchase lines in this period.'),
              ),
            )
          else
            for (final row in data.purchasePriceVariances)
              Builder(
                builder: (_) {
                  final variance = ModuleFoundation.number(
                    row['variance_paise'],
                  );
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text('${row['item_name']} (${row['purchase_no']})'),
                      subtitle: Text(
                        'Billed ${ModuleFoundation.rupees(ModuleFoundation.number(row['billed_cost_paise']))} '
                        'vs Base ${ModuleFoundation.rupees(ModuleFoundation.number(row['baseline_cost_paise']))}',
                      ),
                      trailing: Text(
                        '${variance >= 0 ? '+' : ''}${ModuleFoundation.rupees(variance)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: variance > 0
                              ? Theme.of(context).colorScheme.error
                              : const Color(0xFF15803D),
                        ),
                      ),
                    ),
                  );
                },
              ),
        ],
        if (p.can(ReportsFunctionKeys.inventorySupplierPerformance)) ...[
          const SizedBox(height: 16),
          Text(
            'Supplier Procurement Summary',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          for (final s in data.supplierPerformance)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text('${s['supplier_name']}'),
                subtitle: Text('${s['invoice_count']} posted invoice(s)'),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(s['total_spend_paise']),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildFinancialTax(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        const SizedBox(height: 12),
        if (p.can(ReportsFunctionKeys.financialTax)) ...[
          Text(
            'Branch Management P&L (OPEX Scope)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ModuleKpiCard(
                title: 'Net Revenue',
                value: ModuleFoundation.rupees(data.netSalesPaise),
                subtitle: 'Return-adjusted posted sales',
                icon: Icons.trending_up_outlined,
              ),
              ModuleKpiCard(
                title: 'Operating Expenses',
                value: ModuleFoundation.rupees(data.expenseTotalPaise),
                subtitle: 'Posted OPEX vouchers only',
                icon: Icons.receipt_long_outlined,
              ),
              ModuleKpiCard(
                title: 'Net Operating Profit',
                value: ModuleFoundation.rupees(data.netOperatingProfitPaise),
                subtitle: 'Gross Profit − Operating Expenses',
                icon: Icons.account_balance_outlined,
              ),
            ],
          ),
          if (data.expenseByCategory.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final cat in data.expenseByCategory)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text('${cat['category_name']}'),
                  subtitle: Text('${cat['cnt']} voucher(s)'),
                  trailing: Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(cat['tot']),
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
          ],
        ],
        if (p.can(ReportsFunctionKeys.financialCashIncomeBridge)) ...[
          const SizedBox(height: 16),
          Text(
            'Cash Movement vs Income Bridge',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ModuleKpiCard(
                title: 'Cash Collected',
                value: ModuleFoundation.rupees(data.cashInPaise),
                subtitle: 'Confirmed cash IN',
                icon: Icons.payments_outlined,
              ),
              ModuleKpiCard(
                title: 'Digital Confirmed',
                value: ModuleFoundation.rupees(data.digitalConfirmedPaise),
                subtitle:
                    'Pending: ${ModuleFoundation.rupees(data.pendingDigitalPaise)}',
                icon: Icons.qr_code_2_outlined,
              ),
              ModuleKpiCard(
                title: 'Cash / Payouts Out',
                value: ModuleFoundation.rupees(data.cashOutPaise),
                subtitle: 'Confirmed OUT payments',
                icon: Icons.south_east_outlined,
              ),
              ModuleKpiCard(
                title: 'Open AR / AP',
                value: ModuleFoundation.rupees(data.openReceivablesPaise),
                subtitle:
                    'Payables: ${ModuleFoundation.rupees(data.openPayablesPaise)}',
                icon: Icons.balance_outlined,
              ),
            ],
          ),
        ],
        if (p.can(ReportsFunctionKeys.financialTaxSummary)) ...[
          const SizedBox(height: 16),
          Text(
            'Tax Summary (Output vs Input)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ModuleKpiCard(
                title: 'Output Tax',
                value: ModuleFoundation.rupees(data.taxTotalPaise),
                subtitle: 'Collected on posted bills',
                icon: Icons.percent_outlined,
              ),
              ModuleKpiCard(
                title: 'Input Tax / Charges',
                value: ModuleFoundation.rupees(data.inputTaxPaise),
                subtitle: 'Recorded on posted purchases',
                icon: Icons.receipt_outlined,
              ),
              ModuleKpiCard(
                title: 'Net Tax Estimate',
                value: ModuleFoundation.rupees(data.netTaxPayablePaise),
                subtitle: 'Output minus Input (non-filing)',
                icon: Icons.gavel_outlined,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildPeople(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        const SizedBox(height: 12),
        if (p.can(ReportsFunctionKeys.customersReport)) ...[
          Text(
            'Customer Retention & Cohorts',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ModuleKpiCard(
                title: 'Active Customers',
                value: '${data.customerCount}',
                subtitle: '${data.repeatCustomerCount} repeat buyers',
                icon: Icons.people_outline,
              ),
              ModuleKpiCard(
                title: 'Repeat Rate',
                value: '${data.repeatCustomerRatePct.toStringAsFixed(1)}%',
                subtitle: 'Customers with 2+ posted bills',
                icon: Icons.repeat_outlined,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final c in data.topCustomers.take(10))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text('${c['party_name']}'),
                subtitle: Text('${c['visit_count']} posted bill(s)'),
                trailing: Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(c['lifetime_paise']),
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
        if (p.can(ReportsFunctionKeys.customersEmployeeProductivity)) ...[
          const SizedBox(height: 16),
          Text(
            'Employee Productivity & Payroll Ratio',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ModuleKpiCard(
                title: 'Branch Staff',
                value: '${data.staffCount}',
                subtitle: 'Active staff profiles',
                icon: Icons.badge_outlined,
              ),
              ModuleKpiCard(
                title: 'Approved Payroll',
                value: data.payrollMasked
                    ? 'Protected'
                    : ModuleFoundation.rupees(data.staffPayrollPaise),
                subtitle: data.payrollMasked
                    ? 'Supervisor role required'
                    : 'Finalized branch payroll',
                icon: Icons.lock_outline,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final st in data.staffProductivity)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text('${st['display_name']}'),
                subtitle: Text('State: ${st['employment_state']}'),
                trailing: Text('${st['punch_count']} punch(es)'),
              ),
            ),
        ],
        if (p.can(ReportsFunctionKeys.customersSupplierReliability)) ...[
          const SizedBox(height: 16),
          Text(
            'Supplier Delivery Reliability (GRN Fill Rate)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          if (data.supplierReliability.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No reviewed GRN receipts in this period.'),
              ),
            )
          else
            for (final sr in data.supplierReliability)
              Builder(
                builder: (_) {
                  final ord = ModuleFoundation.number(sr['ordered_milli']);
                  final acc = ModuleFoundation.number(sr['accepted_milli']);
                  final pct = ord <= 0 ? 0.0 : (acc * 100.0) / ord;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text('${sr['supplier_name']}'),
                      subtitle: Text(
                        '${sr['grn_count']} GRN(s) · Accepted ${ModuleFoundation.quantity(acc)} / ${ModuleFoundation.quantity(ord)}',
                      ),
                      trailing: Text(
                        '${pct.toStringAsFixed(0)}%',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  );
                },
              ),
        ],
      ],
    );
  }

  Widget _buildOrdersTrends(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        const SizedBox(height: 12),
        if (p.can(ReportsFunctionKeys.ordersReport)) ...[
          Text(
            'Order Fulfilment & Table Utilization',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ModuleKpiCard(
                title: 'Completed Orders',
                value: '${data.ordersCompletedCount}',
                subtitle:
                    '${data.ordersOpenCount} open · ${data.ordersVoidCount} cancelled',
                icon: Icons.room_service_outlined,
              ),
              ModuleKpiCard(
                title: 'Avg Fulfilment',
                value: '${data.avgFulfillmentMinutes} min',
                subtitle:
                    'Tables: ${data.occupiedTablesCount}/${data.totalTablesCount} occupied',
                icon: Icons.timer_outlined,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final ch in data.ordersChannelMix.entries)
                Chip(label: Text('${ch.key}: ${ch.value}')),
            ],
          ),
        ],
        if (p.can(ReportsFunctionKeys.ordersPeakHourAnalysis)) ...[
          const SizedBox(height: 16),
          Text(
            'Peak Demand Hours (IST)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          if (data.peakHours.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No posted transactions for hourly ranking yet.'),
              ),
            )
          else
            for (final h in data.peakHours)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.schedule_outlined),
                  title: Text(
                    '${h.hour.toString().padLeft(2, '0')}:00 – ${(h.hour + 1).toString().padLeft(2, '0')}:00 IST',
                  ),
                  subtitle: Text('${h.count} posted bill(s)'),
                  trailing: Text(
                    ModuleFoundation.rupees(h.totalPaise),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
        ],
        if (p.can(ReportsFunctionKeys.ordersSalesForecast)) ...[
          const SizedBox(height: 16),
          Text(
            '7-Day Sales Forecast (Moving Average)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: data.hasForecastSufficiency
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Projected 7-day sales: ${ModuleFoundation.rupees(data.forecastNext7DaysPaise)}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Basis: ${data.forecastActiveDays} active sales day(s) in last 30d · '
                          'Daily average ${ModuleFoundation.rupees(data.forecastDailyAvgPaise)}. Estimate only.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    )
                  : Text(
                      'Insufficient history (${data.forecastActiveDays}/3 active sales days in last 30d). '
                      'Forecast is suppressed until at least 3 active sales days exist.',
                      style: theme.textTheme.bodySmall,
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStudio(ReportsSnapshot data) {
    final p = data.policy;
    final theme = Theme.of(context);
    final canPivot = p.can(ReportsFunctionKeys.studioPivotTable);
    final canSchedule = p.can(ReportsFunctionKeys.studioScheduledReports);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _periodHeader(data),
        if (canPivot) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Live Pivot Builder',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _openSaveDefinitionDialog,
                icon: const Icon(Icons.save_outlined, size: 17),
                label: const Text('Save View'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final ds in const [
                  ('SALES', 'Sales'),
                  ('EXPENSES', 'Expenses'),
                  ('PURCHASES', 'Purchases'),
                  ('INVENTORY', 'Inventory'),
                ]) ...[
                  ChoiceChip(
                    label: Text(ds.$2),
                    selected: _pivotDataset == ds.$1,
                    onSelected: (_) => _runPivot(ds.$1),
                  ),
                  const SizedBox(width: 8),
                ],
                OutlinedButton.icon(
                  onPressed: _loadingPivot
                      ? null
                      : () => _runPivot(_pivotDataset),
                  icon: const Icon(Icons.play_arrow_outlined, size: 17),
                  label: const Text('Run'),
                ),
              ],
            ),
          ),
          if (_loadingPivot)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_pivotRows != null) ...[
            const SizedBox(height: 8),
            if (_pivotRows!.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('No rows matched the current pivot dataset & period.'),
                ),
              )
            else
              for (final row in _pivotRows!)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text(
                      row.groupLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(row.secondaryLabel),
                    trailing: Text(
                      ModuleFoundation.rupees(row.totalPaise),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
          ],
        ],
        if (p.can(ReportsFunctionKeys.studioManage)) ...[
          const SizedBox(height: 16),
          Text(
            'Saved Report Views (${data.savedReports.length})',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          if (data.savedReports.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No saved custom reports yet. Use Save View above.'),
              ),
            )
          else
            for (final r in data.savedReports)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.tune_outlined),
                  title: Text('${r['name']}'),
                  subtitle: Text(
                    'Format: ${r['output_format']} · State: ${r['state']}',
                  ),
                  trailing: canSchedule
                      ? TextButton.icon(
                          onPressed: () => _scheduleDefinition(r),
                          icon: const Icon(Icons.schedule_outlined, size: 16),
                          label: const Text('Schedule'),
                        )
                      : null,
                ),
              ),
        ],
        if (canSchedule) ...[
          const SizedBox(height: 16),
          Text(
            'Local Scheduled Reports (${data.scheduledReports.length})',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          if (data.scheduledReports.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No local schedules configured yet.'),
              ),
            )
          else
            for (final s in data.scheduledReports)
              Builder(
                builder: (_) {
                  final active = '${s['state']}'.toUpperCase() == 'ACTIVE';
                  final savedReport = data.savedReports.where((r) => r['record_uid'] == s['source_uid']).firstOrNull;
                  final reportName = ModuleFoundation.displayReference(savedReport?['name'], fallback: 'Scheduled report');
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        active
                            ? Icons.event_repeat_outlined
                            : Icons.pause_circle_outline,
                      ),
                      title: Text('$reportName · ${s['cadence']}'),
                      subtitle: Text('State: ${s['state']} · Local device run'),
                      trailing: TextButton(
                        onPressed: () async {
                          await _service.toggleReportSchedule(
                            scheduleUid: '${s['record_uid']}',
                            active: !active,
                          );
                          _refresh();
                        },
                        child: Text(active ? 'Pause' : 'Resume'),
                      ),
                    ),
                  );
                },
              ),
        ],
      ],
    );
  }
}

class _SaveReportDefinitionDialog extends StatefulWidget {
  const _SaveReportDefinitionDialog({required this.initialDataset});

  final String initialDataset;

  @override
  State<_SaveReportDefinitionDialog> createState() =>
      _SaveReportDefinitionDialogState();
}

class _SaveReportDefinitionDialogState
    extends State<_SaveReportDefinitionDialog> {
  final TextEditingController _titleCtrl = TextEditingController();
  late String _dataset = widget.initialDataset;
  String _format = 'PDF';

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Save Custom Report View'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _titleCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Report Title *',
              hintText: 'e.g. Monthly Category Sales',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _dataset,
            decoration: const InputDecoration(
              labelText: 'Dataset',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'SALES', child: Text('Sales by Category')),
              DropdownMenuItem(
                value: 'EXPENSES',
                child: Text('Expenses by Category'),
              ),
              DropdownMenuItem(
                value: 'PURCHASES',
                child: Text('Purchases by Supplier'),
              ),
              DropdownMenuItem(
                value: 'INVENTORY',
                child: Text('Inventory by Category'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _dataset = v);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _format,
            decoration: const InputDecoration(
              labelText: 'Default Export Format',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'PDF', child: Text('PDF')),
              DropdownMenuItem(value: 'CSV', child: Text('CSV')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _format = v);
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          title: _titleCtrl.text.trim(),
          dataset: _dataset,
          format: _format,
        )),
        child: const Text('Save'),
      ),
    ],
  );
}
