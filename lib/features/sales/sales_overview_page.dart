import 'package:flutter/material.dart';

import '../../ui_kit/ui_kit.dart';
import 'sales_service.dart';

class SalesOverviewPage extends StatefulWidget {
  const SalesOverviewPage({
    super.key,
    required this.snapshot,
    required this.onOpen,
    this.service,
  });

  final SalesSnapshot snapshot;
  final ValueChanged<String> onOpen;
  final SalesService? service;

  @override
  State<SalesOverviewPage> createState() => _SalesOverviewPageState();
}

class _SalesOverviewPageState extends State<SalesOverviewPage> {
  AnalyticsFilterSelection _filter = const AnalyticsFilterSelection(
    datePreset: AnalyticsDatePreset.today,
  );
  SalesOverviewAnalytics? _analytics;
  bool _loading = false;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _reloadAnalytics();
  }

  @override
  void didUpdateWidget(covariant SalesOverviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.snapshot, widget.snapshot)) {
      _reloadAnalytics();
    }
  }

  List<AnalyticsFilterGroup> _buildFilterGroups() {
    final productOptions = <AnalyticsFilterOption>[
      for (final p in widget.snapshot.products)
        AnalyticsFilterOption(
          id: '${SalesService.integer(p['item_id'])}',
          label: '${p['item_name'] ?? ''}'.trim(),
          subtitle: '${p['category_name'] ?? p['unit_code'] ?? ''}'.trim(),
        ),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

    final categoryOptions = <AnalyticsFilterOption>[
      for (final c in widget.snapshot.categories)
        AnalyticsFilterOption(
          id: '${SalesService.integer(c['category_id'])}',
          label: '${c['name'] ?? ''}'.trim(),
        ),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

    final customerOptions = <AnalyticsFilterOption>[
      for (final c in widget.snapshot.customers)
        AnalyticsFilterOption(
          id: '${SalesService.integer(c['party_id'])}',
          label: '${c['party_name'] ?? ''}'.trim(),
          subtitle: '${c['phone'] ?? ''}'.trim(),
        ),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

    return [
      AnalyticsFilterGroup(
        key: 'product',
        label: 'Products',
        icon: Icons.inventory_2_outlined,
        options: productOptions,
      ),
      AnalyticsFilterGroup(
        key: 'category',
        label: 'Categories',
        icon: Icons.category_outlined,
        options: categoryOptions,
      ),
      AnalyticsFilterGroup(
        key: 'customer',
        label: 'Customers',
        icon: Icons.person_outline,
        options: customerOptions,
      ),
      const AnalyticsFilterGroup(
        key: 'payment',
        label: 'Payment Mode',
        icon: Icons.payments_outlined,
        options: [
          AnalyticsFilterOption(id: 'CASH', label: 'Cash'),
          AnalyticsFilterOption(id: 'UPI', label: 'UPI'),
          AnalyticsFilterOption(id: 'CREDIT', label: 'Credit'),
        ],
      ),
    ];
  }

  Future<void> _reloadAnalytics() async {
    final svc = widget.service;
    if (svc == null) return;
    final seq = ++_loadSeq;
    setState(() => _loading = true);
    try {
      final bounds = _filter.datePreset.bounds();
      final itemIds = _filter
          .selectedFor('product')
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      final categoryIds = _filter
          .selectedFor('category')
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      final customerIds = _filter
          .selectedFor('customer')
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      final paymentModes = _filter.selectedFor('payment');
      final result = await svc.queryOverviewAnalytics(
        fromMs: bounds.fromMs,
        toMs: bounds.toMs,
        itemIds: itemIds,
        categoryIds: categoryIds,
        customerIds: customerIds,
        paymentModes: paymentModes,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _analytics = result;
        _loading = false;
      });
    } catch (_) {
      if (mounted && seq == _loadSeq) setState(() => _loading = false);
    }
  }

  Future<void> _openFilterPage() async {
    final updated = await Navigator.of(context).push<AnalyticsFilterSelection>(
      MaterialPageRoute(
        builder: (_) => AnalyticsFilterPage(
          title: 'Sales Overview Filters',
          groups: _buildFilterGroups(),
          initial: _filter,
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _filter = updated);
      await _reloadAnalytics();
    }
  }

  void _selectDatePreset(AnalyticsDatePreset preset) {
    if (_filter.datePreset == preset) return;
    setState(() => _filter = _filter.copyWith(datePreset: preset));
    _reloadAnalytics();
  }

  void _clearDimension(String groupKey) {
    final next = Map<String, Set<String>>.of(_filter.selectedByGroup)
      ..remove(groupKey);
    setState(() => _filter = _filter.copyWith(selectedByGroup: next));
    _reloadAnalytics();
  }

  String _compactMoney(int paise) {
    final rs = paise / 100.0;
    if (rs >= 100000) return '₹${(rs / 100000).toStringAsFixed(1)}L';
    if (rs >= 1000) return '₹${(rs / 1000).toStringAsFixed(1)}k';
    return '₹${rs.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final policy = widget.snapshot.policy;
    final analytics = _analytics;

    final salesAmount = analytics != null
        ? analytics.totalSalesPaise
        : widget.snapshot.todayTotal;
    final billCount = analytics != null
        ? analytics.billCount
        : widget.snapshot.todayCount;
    final totalQtyMilli = analytics?.totalQtyMilli ?? 0;
    final collected = analytics != null
        ? analytics.collectedPaise
        : widget.snapshot.posted.fold<int>(
            0,
            (sum, bill) => sum + SalesService.integer(bill['paid_paise']),
          );
    final dueAmount = analytics != null
        ? analytics.duePaise
        : widget.snapshot.outstanding;
    final avgBill = analytics?.avgBillPaise ?? 0;

    final kpis = <(String, String, String, IconData, Color, String)>[
      if (policy.canAny([
        SalesFunctionKeys.overviewTodayPostedSales,
        SalesFunctionKeys.overviewTodayPostedBillCount,
      ]))
        (
          _filter.datePreset == AnalyticsDatePreset.today
              ? "Today's Sales"
              : '${_filter.datePreset.shortLabel} Sales',
          policy.can(SalesFunctionKeys.overviewTodayPostedSales)
              ? SalesService.money(salesAmount)
              : '—',
          policy.can(SalesFunctionKeys.overviewTodayPostedBillCount)
              ? '$billCount ${billCount == 1 ? 'bill' : 'bills'} · Avg ${SalesService.money(avgBill)}'
              : 'Posted summary',
          Icons.currency_rupee_outlined,
          colors.primary,
          'history',
        ),
      (
        'Quantity Sold',
        analytics != null ? SalesService.qty(totalQtyMilli) : '—',
        '$billCount matching ${billCount == 1 ? 'bill' : 'bills'}',
        Icons.inventory_2_outlined,
        const Color(0xFF00796B),
        'history',
      ),
      if (policy.canAny([
        SalesFunctionKeys.overviewAccuratePeriodTotals,
        SalesFunctionKeys.paymentsList,
      ]))
        (
          'Collected',
          SalesService.money(collected),
          'Confirmed cash / UPI',
          Icons.payments_outlined,
          const Color(0xFF2E7D32),
          'payments',
        ),
      if (policy.can(SalesFunctionKeys.overviewRecentUnpaidAmount))
        (
          'Pending / Due',
          SalesService.money(dueAmount),
          '${widget.snapshot.pendingPayments.length} unverified · credit',
          Icons.pending_actions_outlined,
          Colors.orange.shade800,
          'payments',
        ),
    ];

    final matchingBills = analytics != null
        ? analytics.matchingBills
        : widget.snapshot.posted.take(8).toList(growable: false);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
      children: [
        // 1. Date Presets + Multi-Dimension Filter Button
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final preset in AnalyticsDatePreset.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: ValueKey('sales-overview-date-${preset.name}'),
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            preset.shortLabel,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: _filter.datePreset == preset,
                          onSelected: (_) => _selectDatePreset(preset),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              key: const ValueKey('sales-overview-filter-btn'),
              onPressed: _openFilterPage,
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: Text(
                _filter.activeFilterCount > 0
                    ? 'Filters (${_filter.activeFilterCount})'
                    : 'Filters',
              ),
            ),
          ],
        ),

        // Active dimension filter chips
        if (_filter.selectedByGroup.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in _filter.selectedByGroup.entries)
                if (entry.value.isNotEmpty)
                  InputChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${entry.key[0].toUpperCase()}${entry.key.substring(1)}: ${entry.value.length} selected',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onDeleted: () => _clearDimension(entry.key),
                  ),
            ],
          ),
        ],

        if (_loading) ...[
          const SizedBox(height: 6),
          const LinearProgressIndicator(minHeight: 2),
        ],
        const SizedBox(height: 10),

        // 2. Filtered KPI Grid
        if (kpis.isNotEmpty)
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 760 ? 4 : 2;
              final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14)
                  .clamp(1.0, 1.4);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: kpis.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisExtent: (104 * textScale).ceilToDouble(),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (_, i) {
                  final card = kpis[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => widget.onOpen(card.$6),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            colors.surface,
                            card.$5.withValues(alpha: 0.1),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: card.$5.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: card.$5.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(card.$4, size: 16, color: card.$5),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  card.$1,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            card.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            card.$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),

        // 3. Sales Trend Chart & Payment Breakdown
        if (analytics != null) ...[
          const SizedBox(height: 12),
          AnalyticsBarChartCard(
            title: 'Sales Trend (${_filter.datePreset.label})',
            subtitle: SalesService.money(analytics.totalSalesPaise),
            points: [
              for (final b in analytics.trend)
                AnalyticsChartPoint(
                  label: b.label,
                  value: b.amountPaise / 100.0,
                  formattedValue: _compactMoney(b.amountPaise),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _PaymentBreakdownCard(analytics: analytics),
        ],

        // 4. Top Filtered Products Breakdown
        if (analytics != null && analytics.topItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.85),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Item Breakdown (${analytics.topItems.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in analytics.topItems)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${SalesService.qty(item.qtyMilli)} ${item.unit} · ${SalesService.money(item.amountPaise)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            minHeight: 5,
                            value: analytics.totalSalesPaise > 0
                                ? (item.amountPaise / analytics.totalSalesPaise)
                                      .clamp(0.0, 1.0)
                                : 0,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],

        // 5. Filtered Bills List
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                _filter.activeFilterCount == 0
                    ? 'Recent Posted Bills'
                    : 'Matching Bills (${matchingBills.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: () => widget.onOpen('history'),
              child: const Text('View History'),
            ),
          ],
        ),
        if (matchingBills.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const Center(
              child: Text('No bills match the active filters.'),
            ),
          )
        else
          for (final bill in matchingBills.take(10))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              elevation: 0.4,
              child: ListTile(
                dense: true,
                onTap: () => widget.onOpen('history'),
                leading: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    SalesService.shortBillCode(bill),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 11.5,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
                title: Text(
                  ('${bill['customer_name'] ?? ''}'.trim().isEmpty)
                      ? 'Walk-in Customer'
                      : '${bill['customer_name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: Text(
                  SalesService.money(SalesService.integer(bill['total_paise'])),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
      ],
    );
  }
}

class _PaymentBreakdownCard extends StatelessWidget {
  const _PaymentBreakdownCard({required this.analytics});
  final SalesOverviewAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final total =
        analytics.cashPaise + analytics.upiPaise + analytics.creditPaise;
    final modes = [
      ('Cash', analytics.cashPaise, const Color(0xFF2E7D32)),
      ('UPI', analytics.upiPaise, const Color(0xFF1565C0)),
      ('Credit', analytics.creditPaise, const Color(0xFF995019)),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Payment Split',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final m in modes)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: m.$3.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.$1,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: m.$3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          SalesService.money(m.$2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                        if (total > 0)
                          Text(
                            '${((m.$2 / total) * 100).round()}%',
                            style: TextStyle(
                              fontSize: 10,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
