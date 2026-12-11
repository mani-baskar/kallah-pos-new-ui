import 'dart:async';

import 'package:flutter/material.dart';

import '../core/config/app_environment.dart';
import 'secret_db_editor_tab.dart';
import 'secret_db_export_tab.dart';
import 'secret_db_service.dart';
import 'secret_db_tables_tab.dart';

/// Mount only after the existing Admin OTP verification has succeeded.
class SecretDbConsole extends StatefulWidget {
  const SecretDbConsole({
    super.key, required this.service, required this.onExit, this.now,
  });
  final SecretDbService service;
  final VoidCallback onExit;
  @visibleForTesting
  final DateTime Function()? now;

  @override
  State<SecretDbConsole> createState() => _SecretDbConsoleState();
}

class _SecretDbConsoleState extends State<SecretDbConsole>
    with WidgetsBindingObserver {
  late DateTime lastAction;
  DateTime? lastBack;
  Timer? timer;
  int tab = 0;
  int seconds = 30;
  int backs = 0;
  bool closed = false;
  SecretTable? editingTable;
  Map<String, Object?>? editingRow;
  String? selectedTable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lastAction = widget.now?.call() ?? DateTime.now();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _activity() {
    if (closed) return;
    lastAction = widget.now?.call() ?? DateTime.now();
    if (seconds != 30 && mounted) setState(() => seconds = 30);
  }

  void _tick() {
    if (!mounted || closed) return;
    final left = 30 - (widget.now?.call() ?? DateTime.now()).difference(lastAction).inSeconds;
    if (left <= 0) {
      _exit();
    } else if (left != seconds) {
      setState(() => seconds = left);
    }
  }

  void _back() {
    if (closed) return;
    _activity();
    final now = widget.now?.call() ?? DateTime.now();
    if (lastBack == null || now.difference(lastBack!) > const Duration(seconds: 5)) {
      backs = 0;
    }
    lastBack = now;
    backs += 1;
    if (backs >= 3) {
      _exit();
    } else {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 1),
        content: Text('Secret Page: ${3 - backs} more Back presses to exit'),
      ));
    }
  }

  void _exit() {
    if (closed || !mounted) return;
    closed = true;
    timer?.cancel();
    editingTable = null;
    editingRow = null;
    widget.onExit(); // revoke in-memory session before any route transition
    // removeRoute bypasses PopScope's required 3-back protection only here.
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route != null) navigator.removeRoute(route);
    // Also close an open Add/Delete/Export confirmation dialog.
    navigator.popUntil((item) => item.isFirst);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _exit();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  void _openTable(String name) {
    _activity();
    setState(() {
      selectedTable = name;
      tab = 1;
    });
  }

  void _returnToTable() {
    _activity();
    setState(() {
      selectedTable = editingTable?.name ?? selectedTable;
      editingTable = null;
      editingRow = null;
      tab = 1;
    });
  }

  void _openEditor(SecretTable table, Map<String, Object?>? row) {
    _activity();
    setState(() {
      selectedTable = table.name;
      editingTable = table;
      editingRow = row == null ? null : Map<String, Object?>.from(row);
      tab = 2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pages = <Widget>[
      SecretDbDashboardTab(
        service: widget.service,
        onTables: () => setState(() => tab = 1),
        onTableSelected: _openTable,
        onExport: () => setState(() => tab = 3),
      ),
      SecretDbTablesTab(
        service: widget.service,
        selectedTable: selectedTable,
        onTableChanged: (name) => selectedTable = name,
        onEdit: _openEditor,
      ),
      SecretDbEditorTab(
        service: widget.service,
        table: editingTable,
        originalRow: editingRow,
        onSaved: _returnToTable,
        onCancel: _returnToTable,
        onActivity: _activity,
      ),
      SecretDbExportTab(service: widget.service),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, _) {
          _activity();
          return KeyEventResult.ignored;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _activity(),
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) {
              _activity();
              return false;
            },
            child: Scaffold(
              key: const ValueKey('secret-page'),
              backgroundColor: colors.surface,
              appBar: AppBar(
                automaticallyImplyLeading: false,
                backgroundColor: colors.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                toolbarHeight: 90,
                titleSpacing: 14,
                title: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.storefront_outlined,
                            size: 18, color: colors.primary),
                        const SizedBox(width: 6),
                        Text(
                          'KALLAH POS',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Secret DB Console',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Local SQLCipher • Admin OTP verified',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                actions: [
                  Center(
                    child: ValueListenableBuilder<KallahDbEnv?>(
                      valueListenable: AppEnvironment.current,
                      builder: (context, activeEnv, _) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Chip(
                          avatar: const Icon(Icons.storage_outlined, size: 16),
                          label: Text(
                            activeEnv?.shortLabel ?? 'Default',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      key: const ValueKey('secret-console-countdown'),
                      margin: const EdgeInsets.only(right: 14),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Color.lerp(
                              colors.outlineVariant, colors.primary, 0.3)!,
                        ),
                        borderRadius: BorderRadius.circular(13),
                        color: Color.lerp(
                            colors.surface, colors.primary, 0.025),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.timer_outlined,
                              size: 18, color: colors.primary),
                          const SizedBox(width: 6),
                          Text(
                            '00:${seconds.toString().padLeft(2, '0')}',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              body: pages[tab],
              bottomNavigationBar: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                child: NavigationBarTheme(
                  data: NavigationBarThemeData(
                    indicatorColor: Color.lerp(
                        colors.surface, colors.primary, 0.14),
                    iconTheme: WidgetStateProperty.resolveWith((states) {
                      final selected =
                          states.contains(WidgetState.selected);
                      return IconThemeData(
                        color: selected
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        size: 23,
                      );
                    }),
                    labelTextStyle: WidgetStateProperty.resolveWith((states) {
                      final selected =
                          states.contains(WidgetState.selected);
                      return TextStyle(
                        color: selected
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      );
                    }),
                  ),
                  child: NavigationBar(
                    key: const ValueKey('secret-console-navigation'),
                    selectedIndex: tab,
                    height: 72,
                    backgroundColor: colors.surface,
                    surfaceTintColor: Colors.transparent,
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                    onDestinationSelected: (index) {
                      _activity();
                      setState(() => tab = index);
                    },
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.dashboard_outlined),
                        selectedIcon: Icon(Icons.dashboard),
                        label: 'Dashboard',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.table_rows_outlined),
                        selectedIcon: Icon(Icons.table_rows),
                        label: 'Tables',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.edit_note_outlined),
                        selectedIcon: Icon(Icons.edit_note),
                        label: 'Editor',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.download_outlined),
                        selectedIcon: Icon(Icons.download),
                        label: 'Export',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SecretDbDashboardTab extends StatefulWidget {
  const SecretDbDashboardTab({
    super.key, required this.service,
    required this.onTables, required this.onTableSelected,
    required this.onExport,
  });
  final SecretDbService service;
  final VoidCallback onTables;
  final ValueChanged<String> onTableSelected;
  final VoidCallback onExport;
  @override
  State<SecretDbDashboardTab> createState() => _SecretDbDashboardTabState();
}

class _SecretDbDashboardTabState extends State<SecretDbDashboardTab> {
  late Future<List<SecretTable>> summary;

  @override
  void initState() {
    super.initState();
    summary = widget.service.summary();
  }

  void _refresh() {
    setState(() => summary = widget.service.summary());
  }

  Widget _metric(
    BuildContext context,
    String label,
    int value,
    IconData icon,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      height: 86,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Color.lerp(colors.surface, colors.primary, 0.04),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: Color.lerp(colors.outlineVariant, colors.primary, 0.12)!,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 37,
            height: 37,
            decoration: BoxDecoration(
              color: Color.lerp(colors.surface, colors.primary, 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: colors.primary, size: 21),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SecretTable>>(
        future: summary,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text('Database read failed: ${snapshot.error}'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final data = snapshot.requireData;
          final populated = data.where((table) => table.count > 0).length;
          final total =
              data.fold<int>(0, (sum, table) => sum + table.count);
          final outline = colors.outlineVariant;

          return ListView(
            key: const ValueKey('secret-dashboard-overview'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            children: [
              Row(
                children: [
                  Icon(Icons.bar_chart_rounded,
                      size: 23, color: colors.primary),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Database Overview',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _refresh,
                    tooltip: 'Refresh table counts',
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _metric(context, 'Tables',
                        data.length, Icons.table_chart_outlined),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _metric(context, 'With Data',
                        populated, Icons.fact_check_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _metric(context, 'Empty',
                        data.length - populated, Icons.inbox_outlined),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _metric(context, 'Records',
                        total, Icons.storage_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 17),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: widget.onTables,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.table_rows, size: 18),
                      label: const Text(
                        'Browse Tables',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.onExport,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: const Text(
                        'Export CSV',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Icon(Icons.layers_outlined,
                      size: 21, color: colors.primary),
                  const SizedBox(width: 8),
                  Text(
                    'Records per Table',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: outline),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(17),
                  child: Column(
                    children: [
                      for (var index = 0; index < data.length; index++) ...[
                        if (index > 0)
                          Divider(
                            height: 1,
                            indent: 14,
                            endIndent: 14,
                            color: outline,
                          ),
                        InkWell(
                          key: ValueKey(
                              'secret-dashboard-table-${data[index].name}'),
                          onTap: () =>
                              widget.onTableSelected(data[index].name),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            child: Row(
                            children: [
                              Icon(
                                Icons.table_chart_outlined,
                                color: colors.onSurfaceVariant,
                                size: 23,
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      data[index].name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      data[index].canEdit
                                          ? 'Editable master table'
                                          : 'Read only / protected',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                constraints: const BoxConstraints(
                                    minWidth: 36, minHeight: 29),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Color.lerp(
                                      colors.surface, colors.primary, 0.08),
                                  borderRadius: BorderRadius.circular(30),
                                ),
                                child: Text(
                                  '${data[index].count}',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.chevron_right,
                                  size: 19, color: colors.onSurfaceVariant),
                            ],
                          ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
}
