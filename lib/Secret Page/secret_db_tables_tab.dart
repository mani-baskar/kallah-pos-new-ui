import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';

import 'secret_db_service.dart';

class SecretDbTablesTab extends StatefulWidget {
  const SecretDbTablesTab({
    super.key,
    required this.service,
    required this.onEdit,
    required this.onTableChanged,
    this.selectedTable,
  });
  final SecretDbService service;
  final String? selectedTable;
  final ValueChanged<String> onTableChanged;
  final void Function(SecretTable, Map<String, Object?>?) onEdit;
  @override
  State<SecretDbTablesTab> createState() => _SecretDbTablesTabState();
}

class _SecretDbTablesTabState extends State<SecretDbTablesTab> {
  late final Future<List<String>> tableList;
  final search = TextEditingController();
  final _horizontal = ScrollController();
  final _vertical = ScrollController();
  // Per-table widths survive paging, searches and switching between tables.
  final _columnWidths = <String, double>{};
  static const double _defaultColumnWidth = 150;
  static const double _minimumColumnWidth = 96;
  static const double _maximumColumnWidth = 1200;
  String? selected;
  SecretTable? current;
  SecretPageRows? result;
  String? error;
  int page = 0;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    tableList = widget.service.tableNames();
    selected = widget.selectedTable;
    if (selected != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    final table = selected;
    if (table == null || loading) return;
    if (reset) page = 0;
    setState(() { loading = true; error = null; });
    try {
      final info = await widget.service.table(table);
      final rows = await widget.service.browse(
        table, page: page, search: search.text, limit: 40,
      );
      if (!mounted || selected != table) return;
      setState(() { current = info; result = rows; });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget _emptyState(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasTable = selected != null;
    final searching = search.text.trim().isNotEmpty;
    final canAdd = current?.canEdit ?? false;
    final heading = !hasTable
        ? 'Choose a table'
        : searching
            ? 'No matching records'
            : 'No records found';
    final description = !hasTable
        ? 'Select a SQLite table above to browse its local records.'
        : searching
            ? 'No rows match your search. Try another keyword.'
            : 'The table "${selected!}" is empty.\n'
                'Add a new record to get started.';

    return Center(
      child: SingleChildScrollView(
        child: Container(
          key: const ValueKey('secret-tables-empty-state'),
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 12),
          padding: const EdgeInsets.fromLTRB(20, 25, 20, 25),
          decoration: BoxDecoration(
            color: Color.lerp(colors.surface, colors.primary, 0.035),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Color.lerp(
                  colors.outlineVariant, colors.primary, 0.12)!,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 91,
                height: 91,
                decoration: BoxDecoration(
                  color: Color.lerp(colors.surface, colors.primary, 0.09),
                  borderRadius: BorderRadius.circular(25),
                ),
                child: Icon(
                  hasTable
                      ? Icons.folder_open_outlined
                      : Icons.table_chart_outlined,
                  size: 54,
                  color: Color.lerp(
                      colors.surface, colors.primary, 0.52),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                heading,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              if (canAdd && !searching) ...[
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => widget.onEdit(current!, null),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Record'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _widthKey(String table, String column) => '$table::$column';

  double _columnWidth(String table, String column) =>
      _columnWidths[_widthKey(table, column)] ?? _defaultColumnWidth;

  void _resizeColumn(String table, String column, double delta) {
    if (delta == 0) return;
    setState(() {
      final key = _widthKey(table, column);
      _columnWidths[key] =
          (_columnWidth(table, column) + delta)
              .clamp(_minimumColumnWidth, _maximumColumnWidth)
              .toDouble();
    });
  }

  double _textWidth(BuildContext context, String text, TextStyle? style) {
    // The visual cap makes measuring very long TEXT/BLOB rows inexpensive.
    final displayed = text.length > 240 ? text.substring(0, 240) : text;
    final painter = TextPainter(
      text: TextSpan(text: displayed, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  void _autoFitColumn(
    BuildContext context,
    SecretTable table,
    SecretPageRows pageRows,
    String column,
  ) {
    final textStyle = Theme.of(context).textTheme.bodyMedium;
    var widest = _textWidth(context, column, textStyle);
    for (final row in pageRows.rows) {
      widest = math.max(
        widest,
        _textWidth(context, SecretDbService.display(row[column]), textStyle),
      );
    }
    setState(() {
      _columnWidths[_widthKey(table.name, column)] =
          (widest + 34).clamp(_minimumColumnWidth, 900).toDouble();
    });
  }

  Future<void> _showCellValue(String column, Object? rawValue) async {
    // Keep BLOBs lossless in the read-only detail view, without editing SQLite.
    final completeValue = rawValue is List<int>
        ? base64Encode(rawValue)
        : SecretDbService.display(rawValue);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(column, maxLines: 2),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.52,
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              completeValue,
              key: const ValueKey('secret-full-cell-value'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: completeValue));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            },
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  Widget _grid(BuildContext context, SecretTable table, SecretPageRows pageRows) {
    final colors = Theme.of(context).colorScheme;
    final columns = table.columns;
    const spacing = 12.0;
    const editColumnWidth = 56.0;
    final contentWidth = editColumnWidth +
        columns.fold<double>(
          0,
          (sum, column) => sum + _columnWidth(table.name, column.name),
        ) +
        (columns.length + 1) * spacing +
        24;
    return LayoutBuilder(
      builder: (context, bounds) {
        final tableWidth = math.max(bounds.maxWidth, contentWidth);
        return Scrollbar(
          controller: _horizontal,
          thumbVisibility: true,
          notificationPredicate: (notification) =>
              notification.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            key: const ValueKey('secret-grid-horizontal'),
            controller: _horizontal,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              height: bounds.maxHeight,
              width: tableWidth,
              child: Scrollbar(
                controller: _vertical,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  key: const ValueKey('secret-grid-vertical'),
                  controller: _vertical,
                  scrollDirection: Axis.vertical,
                  child: DataTable(
                    key: const ValueKey('secret-sqlite-data-grid'),
                    horizontalMargin: 12,
                    columnSpacing: spacing,
                    headingRowHeight: 46,
                    dataRowMinHeight: 44,
                    dataRowMaxHeight: 52,
                    border: TableBorder.all(
                      color: colors.outlineVariant,
                      width: 0.7,
                    ),
                    headingRowColor: WidgetStatePropertyAll(
                      Color.lerp(colors.surface, colors.primary, 0.11),
                    ),
                    columns: [
                      const DataColumn(
                        label: SizedBox(
                          width: editColumnWidth,
                          child: Text(
                            'Edit',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      for (final column in columns)
                        DataColumn(
                          label: SizedBox(
                            key: ValueKey('secret-column-header-${column.name}'),
                            width: _columnWidth(table.name, column.name),
                            child: Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    key: ValueKey(
                                        'secret-autofit-column-${column.name}'),
                                    behavior: HitTestBehavior.opaque,
                                    onDoubleTap: () => _autoFitColumn(
                                      context,
                                      table,
                                      pageRows,
                                      column.name,
                                    ),
                                    child: Tooltip(
                                      message: 'Double-tap to auto-fit ${column.name}',
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          column.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeLeftRight,
                                  child: GestureDetector(
                                    key: ValueKey(
                                        'secret-resize-column-${column.name}'),
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragUpdate: (details) =>
                                        _resizeColumn(
                                      table.name,
                                      column.name,
                                      details.delta.dx,
                                    ),
                                    child: SizedBox(
                                      width: 22,
                                      height: 46,
                                      child: Center(
                                        child: Container(
                                          width: 3,
                                          height: 23,
                                          decoration: BoxDecoration(
                                            color: colors.primary.withValues(
                                              alpha: 0.55,
                                            ),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                    rows: [
                      for (var i = 0; i < pageRows.rows.length; i++)
                        DataRow(
                          color: WidgetStatePropertyAll(
                            i.isEven
                                ? colors.surface
                                : Color.lerp(
                                    colors.surface, colors.primary, 0.025),
                          ),
                          cells: [
                            DataCell(
                              SizedBox(
                                width: editColumnWidth,
                                child: IconButton(
                                  key: ValueKey('secret-edit-row-$i'),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: table.canEdit
                                      ? 'Edit record'
                                      : 'View protected record',
                                  icon: Icon(
                                    table.canEdit
                                        ? Icons.edit_outlined
                                        : Icons.visibility_outlined,
                                    color: colors.primary,
                                    size: 21,
                                  ),
                                  onPressed: () =>
                                      widget.onEdit(table, pageRows.rows[i]),
                                ),
                              ),
                            ),
                            for (final column in columns)
                              DataCell(
                                SizedBox(
                                  width: _columnWidth(
                                      table.name, column.name),
                                  child: InkWell(
                                    key: ValueKey(
                                        'secret-cell-$i-${column.name}'),
                                    onTap: () => _showCellValue(
                                      column.name,
                                      pageRows.rows[i][column.name],
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        SecretDbService.display(
                                            pageRows.rows[i][column.name]),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        softWrap: false,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
        future: tableList,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Unable to read table names: ${snapshot.error}'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final names = snapshot.requireData;
          final rows = result?.rows;
          final hasRows = rows != null && rows.isNotEmpty;

          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.table_chart_outlined,
                        size: 23, color: colors.primary),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Table Explorer',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: selected == null || loading
                          ? null
                          : () => _load(),
                      tooltip: 'Reload records',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey(selected),
                  initialValue: selected,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Select SQLite Table',
                    filled: true,
                    fillColor: colors.surface,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 15, vertical: 13),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  items: names
                      .map(
                        (name) => DropdownMenuItem(
                          value: name,
                          child: Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: loading
                      ? null
                      : (name) {
                          if (name == null) return;
                          setState(() {
                            selected = name;
                            widget.onTableChanged(name);
                            current = null;
                            result = null;
                            page = 0;
                            search.clear();
                            error = null;
                          });
                          _load();
                        },
                ),
                const SizedBox(height: 11),
                TextField(
                  controller: search,
                  enabled: selected != null,
                  onSubmitted: (_) => _load(reset: true),
                  decoration: InputDecoration(
                    hintText: 'Search records',
                    filled: true,
                    fillColor: colors.surface,
                    prefixIcon: const Icon(Icons.search),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 13),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      tooltip: 'Search',
                      onPressed: selected == null || loading
                          ? null
                          : () => _load(reset: true),
                    ),
                  ),
                ),
                if (loading) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(color: colors.error),
                  ),
                ],
                if (selected != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${result?.total ?? 0} records • Page ${page + 1}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (current?.canEdit ?? false)
                        FilledButton.tonalIcon(
                          onPressed: loading
                              ? null
                              : () => widget.onEdit(current!, null),
                          style: FilledButton.styleFrom(
                            backgroundColor: Color.lerp(
                                colors.surface, colors.primary, 0.13),
                            foregroundColor: colors.primary,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.add, size: 19),
                          label: const Text('Add'),
                        )
                      else if (current != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_outline,
                                size: 15, color: colors.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Text(
                              'Read only',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
                if (hasRows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'Drag header edge to resize • Double-tap to auto-fit • Tap cell for full value',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                Expanded(
                  child: hasRows
                      ? _grid(context, current!, result!)
                      : _emptyState(context),
                ),
                if (hasRows)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: page > 0 && !loading
                            ? () {
                                page--;
                                _load();
                              }
                            : null,
                        child: const Text('Previous'),
                      ),
                      TextButton(
                        onPressed: result!.hasNext && !loading
                            ? () {
                                page++;
                                _load();
                              }
                            : null,
                        child: const Text('Next'),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      );
}
