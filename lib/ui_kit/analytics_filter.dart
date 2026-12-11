import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared date range presets usable across Sales, Inventory, Cash, Expenses,
/// Purchase, and Reports overview screens.
enum AnalyticsDatePreset {
  today,
  yesterday,
  last7Days,
  last1Month,
  last1Year,
  allTime;

  String get label => switch (this) {
    AnalyticsDatePreset.today => 'Today',
    AnalyticsDatePreset.yesterday => 'Yesterday',
    AnalyticsDatePreset.last7Days => 'Last 7 Days',
    AnalyticsDatePreset.last1Month => 'Last 1 Month',
    AnalyticsDatePreset.last1Year => 'Last 1 Year',
    AnalyticsDatePreset.allTime => 'All Time',
  };

  String get shortLabel => switch (this) {
    AnalyticsDatePreset.today => 'Today',
    AnalyticsDatePreset.yesterday => 'Yesterday',
    AnalyticsDatePreset.last7Days => '7 Days',
    AnalyticsDatePreset.last1Month => '1 Month',
    AnalyticsDatePreset.last1Year => '1 Year',
    AnalyticsDatePreset.allTime => 'All',
  };

  ({int? fromMs, int? toMs}) bounds([DateTime? nowOverride]) {
    final now = nowOverride ?? DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final endOfToday = startOfToday
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1));
    return switch (this) {
      AnalyticsDatePreset.today => (
        fromMs: startOfToday.millisecondsSinceEpoch,
        toMs: endOfToday.millisecondsSinceEpoch,
      ),
      AnalyticsDatePreset.yesterday => (
        fromMs: startOfToday
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch,
        toMs: startOfToday
            .subtract(const Duration(milliseconds: 1))
            .millisecondsSinceEpoch,
      ),
      AnalyticsDatePreset.last7Days => (
        fromMs: startOfToday
            .subtract(const Duration(days: 6))
            .millisecondsSinceEpoch,
        toMs: endOfToday.millisecondsSinceEpoch,
      ),
      AnalyticsDatePreset.last1Month => (
        fromMs: DateTime(now.year, now.month - 1, now.day)
            .millisecondsSinceEpoch,
        toMs: endOfToday.millisecondsSinceEpoch,
      ),
      AnalyticsDatePreset.last1Year => (
        fromMs: DateTime(now.year - 1, now.month, now.day)
            .millisecondsSinceEpoch,
        toMs: endOfToday.millisecondsSinceEpoch,
      ),
      AnalyticsDatePreset.allTime => (fromMs: null, toMs: null),
    };
  }
}

class AnalyticsFilterOption {
  const AnalyticsFilterOption({
    required this.id,
    required this.label,
    this.subtitle,
  });

  final String id;
  final String label;
  final String? subtitle;
}

class AnalyticsFilterGroup {
  const AnalyticsFilterGroup({
    required this.key,
    required this.label,
    required this.icon,
    required this.options,
  });

  final String key;
  final String label;
  final IconData icon;
  final List<AnalyticsFilterOption> options;
}

class AnalyticsFilterSelection {
  const AnalyticsFilterSelection({
    this.datePreset = AnalyticsDatePreset.today,
    this.selectedByGroup = const {},
  });

  final AnalyticsDatePreset datePreset;
  final Map<String, Set<String>> selectedByGroup;

  Set<String> selectedFor(String groupKey) =>
      selectedByGroup[groupKey] ?? const {};

  int get activeFilterCount {
    var count = datePreset == AnalyticsDatePreset.today ? 0 : 1;
    for (final set in selectedByGroup.values) {
      if (set.isNotEmpty) count += set.length;
    }
    return count;
  }

  AnalyticsFilterSelection copyWith({
    AnalyticsDatePreset? datePreset,
    Map<String, Set<String>>? selectedByGroup,
  }) => AnalyticsFilterSelection(
    datePreset: datePreset ?? this.datePreset,
    selectedByGroup: selectedByGroup ?? this.selectedByGroup,
  );
}

/// Reusable multi-dimension Filter Page (Date Preset + one/multi-select
/// Products, Categories, Customers, Payment Modes, or any module's groups).
class AnalyticsFilterPage extends StatefulWidget {
  const AnalyticsFilterPage({
    super.key,
    required this.title,
    required this.groups,
    required this.initial,
  });

  final String title;
  final List<AnalyticsFilterGroup> groups;
  final AnalyticsFilterSelection initial;

  @override
  State<AnalyticsFilterPage> createState() => _AnalyticsFilterPageState();
}

class _AnalyticsFilterPageState extends State<AnalyticsFilterPage> {
  late AnalyticsDatePreset _datePreset = widget.initial.datePreset;
  late final Map<String, Set<String>> _selected = {
    for (final g in widget.groups)
      g.key: Set<String>.of(widget.initial.selectedFor(g.key)),
  };
  late String _activeGroupKey =
      widget.groups.isNotEmpty ? widget.groups.first.key : '';
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  AnalyticsFilterGroup? get _activeGroup {
    for (final g in widget.groups) {
      if (g.key == _activeGroupKey) return g;
    }
    return widget.groups.isNotEmpty ? widget.groups.first : null;
  }

  void _resetAll() {
    setState(() {
      _datePreset = AnalyticsDatePreset.today;
      for (final g in widget.groups) {
        _selected[g.key] = <String>{};
      }
      _search.clear();
    });
  }

  void _submit() {
    Navigator.pop(
      context,
      AnalyticsFilterSelection(
        datePreset: _datePreset,
        selectedByGroup: {
          for (final e in _selected.entries)
            if (e.value.isNotEmpty) e.key: Set<String>.unmodifiable(e.value),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final group = _activeGroup;
    final q = _search.text.trim().toLowerCase();
    final options = group == null
        ? const <AnalyticsFilterOption>[]
        : group.options.where((o) {
            if (q.isEmpty) return true;
            return o.label.toLowerCase().contains(q) ||
                (o.subtitle ?? '').toLowerCase().contains(q);
          }).toList(growable: false);
    final activeSet = group == null ? const <String>{} : (_selected[group.key] ?? const <String>{});

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(
            key: const ValueKey('analytics-filter-reset'),
            onPressed: _resetAll,
            child: const Text('Reset'),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Date Range Presets
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Text(
              'Period',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final preset in AnalyticsDatePreset.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('filter-date-${preset.name}'),
                      label: Text(preset.label),
                      selected: _datePreset == preset,
                      onSelected: (_) => setState(() => _datePreset = preset),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 18),

          // 2. Dimension Selector (Product, Category, Customer, Payment Mode, etc.)
          if (widget.groups.isNotEmpty) ...[
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final g in widget.groups)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        key: ValueKey('filter-group-${g.key}'),
                        avatar: Icon(g.icon, size: 16),
                        label: Text(
                          (_selected[g.key]?.isNotEmpty ?? false)
                              ? '${g.label} (${_selected[g.key]!.length})'
                              : g.label,
                        ),
                        selected: _activeGroupKey == g.key,
                        onSelected: (_) => setState(() {
                          _activeGroupKey = g.key;
                          _search.clear();
                        }),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: 'Search ${group?.label.toLowerCase() ?? ''}...',
                        border: const OutlineInputBorder(),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () =>
                                    setState(() => _search.clear()),
                              ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (group != null && activeSet.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () =>
                          setState(() => _selected[group.key] = <String>{}),
                      child: const Text('Clear'),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: options.isEmpty
                  ? Center(
                      child: Text(
                        'No matching ${group?.label.toLowerCase() ?? 'items'}.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: options.length,
                      itemBuilder: (_, index) {
                        final opt = options[index];
                        final checked = activeSet.contains(opt.id);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          title: Text(
                            opt.label,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: opt.subtitle == null || opt.subtitle!.isEmpty
                              ? null
                              : Text(opt.subtitle!),
                          onChanged: (v) {
                            if (group == null) return;
                            setState(() {
                              final set = _selected.putIfAbsent(
                                group.key,
                                () => <String>{},
                              );
                              if (v == true) {
                                set.add(opt.id);
                              } else {
                                set.remove(opt.id);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: FilledButton.icon(
            key: const ValueKey('analytics-filter-submit'),
            onPressed: _submit,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Apply Filter'),
          ),
        ),
      ),
    );
  }
}

class AnalyticsChartPoint {
  const AnalyticsChartPoint({
    required this.label,
    required this.value,
    required this.formattedValue,
  });

  final String label;
  final double value;
  final String formattedValue;
}

/// Lightweight responsive vertical bar chart card usable across Overview pages.
class AnalyticsBarChartCard extends StatelessWidget {
  const AnalyticsBarChartCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.points,
    this.barColor,
  });

  final String title;
  final String subtitle;
  final List<AnalyticsChartPoint> points;
  final Color? barColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = barColor ?? colors.primary;
    final maxVal = points.fold<double>(
      0,
      (m, p) => p.value > m ? p.value : m,
    );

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
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, size: 18, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                subtitle,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (points.isEmpty || maxVal <= 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  'No data for the selected filter.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 136,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final p in points)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Tooltip(
                          message: '${p.label}: ${p.formattedValue}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                p.formattedValue,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: math.max(
                                  4,
                                  (p.value / maxVal) * 86,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      accent,
                                      accent.withValues(alpha: 0.55),
                                    ],
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                p.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
