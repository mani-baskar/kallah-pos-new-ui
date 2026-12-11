import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sqflite_common/sqlite_api.dart';

/// SQLite-ல் உள்ள டேபிள்களை மொபைலில் பார்க்கும் Debug பக்கம்.
///
/// ஏற்கெனவே திறந்திருக்கும் database connection-ஐ மட்டும் பயன்படுத்தும்.
/// Database உருவாக்குவது அல்லது JSON data inject செய்வது இந்தப் பக்கத்தின் வேலை அல்ல.
///
/// பயன்படுத்தும் இடத்தில்:
/// SQLiteTableViewer(database: alreadyOpenedDatabase)
class SQLiteTableViewer extends StatefulWidget {
  const SQLiteTableViewer({
    super.key,
    required this.database,
  });

  final Database database;

  @override
  State<SQLiteTableViewer> createState() => _SQLiteTableViewerState();
}

class _SQLiteTableViewerState extends State<SQLiteTableViewer> {
  // பெரிய டேபிளை ஒரே நேரத்தில் load செய்து மொபைலை slow ஆக்காமல்,
  // ஒவ்வொரு முறையும் 100 வரிகளை மட்டும் வாசிக்கிறோம்.
  static const int _pageSize = 100;
  static const double _columnWidth = 170;

  final ScrollController _verticalController = ScrollController();

  List<String> _tables = <String>[];
  List<String> _columns = <String>[];
  List<Map<String, Object?>> _rows = <Map<String, Object?>>[];

  String? _selectedTable;
  String? _openedTable;
  String? _error;
  String _orderBy = 'rowid';

  bool _loadingTables = false;
  bool _loadingTable = false;
  bool _loadingRows = false;
  bool _hasMore = false;

  // பழைய query தாமதமாக முடிந்தாலும் புதிய table data-வை மாற்றக்கூடாது.
  int _requestVersion = 0;

  @override
  void initState() {
    super.initState();
    _verticalController.addListener(_loadWhenNearBottom);
    _loadTableNames();
  }

  @override
  void dispose() {
    _verticalController.dispose();
    super.dispose();
  }

  // SQLite-ல் உண்மையாக உள்ள user tables மட்டும் dropdown-க்கு எடுக்கப்படும்.
  // எந்த table name-யும் code-ல் hardcode செய்யவில்லை.
  Future<void> _loadTableNames() async {
    final int request = ++_requestVersion;
    setState(() {
      _loadingTables = true;
      _loadingTable = false;
      _loadingRows = false;
      _openedTable = null;
      _columns = <String>[];
      _rows = <Map<String, Object?>>[];
      _hasMore = false;
      _error = null;
    });

    try {
      final result = await widget.database.rawQuery(
        "SELECT name FROM sqlite_master "
        "WHERE type = 'table' AND name NOT GLOB 'sqlite_*' "
        "ORDER BY name COLLATE NOCASE",
      );

      if (!mounted || request != _requestVersion) return;

      final names = result
          .map((row) => row['name'] as String)
          .toList(growable: false);

      setState(() {
        _tables = names;
        if (!names.contains(_selectedTable)) {
          _selectedTable = names.isEmpty ? null : names.first;
        }
        _loadingTables = false;
      });
    } catch (error) {
      if (!mounted || request != _requestVersion) return;
      setState(() {
        _loadingTables = false;
        _error = 'டேபிள் பட்டியல் எடுக்க முடியவில்லை: $error';
      });
    }
  }

  // Dropdown-ல் வேறு table select செய்தால் பழைய data-வை காட்டக்கூடாது.
  void _selectTable(String? value) {
    ++_requestVersion;
    setState(() {
      _selectedTable = value;
      _openedTable = null;
      _columns = <String>[];
      _rows = <Map<String, Object?>>[];
      _hasMore = false;
      _loadingTable = false;
      _loadingRows = false;
      _error = null;
    });
  }

  // Go அழுத்திய பிறகுதான் தேர்ந்தெடுத்த table-ஐ வாசிக்க ஆரம்பிப்போம்.
  Future<void> _showSelectedTable() async {
    final table = _selectedTable;
    if (table == null || _loadingTables) return;

    final int request = ++_requestVersion;
    setState(() {
      _openedTable = null;
      _columns = <String>[];
      _rows = <Map<String, Object?>>[];
      _hasMore = false;
      _loadingTable = true;
      _loadingRows = false;
      _error = null;
    });

    try {
      // Table-ல் ஒரு row கூட இல்லாவிட்டாலும் column headers தெரியும்.
      final info = await widget.database.rawQuery(
        'PRAGMA table_info(${_quoteName(table)})',
      );

      if (info.isEmpty) {
        throw StateError('டேபிளில் column விவரம் கிடைக்கவில்லை: $table');
      }

      final columns = info
          .map((column) => column['name'] as String)
          .toList(growable: false);

      // Pagination-க்கு வரிசை நிலையாக இருக்க primary key மூலம் sort.
      // Primary key இல்லாத சாதாரண SQLite table-ல் rowid பயன்படுத்தப்படும்.
      final primaryKeys = info
          .where((column) => (column['pk'] as int? ?? 0) > 0)
          .toList()
        ..sort(
          (first, second) =>
              (first['pk'] as int).compareTo(second['pk'] as int),
        );

      final orderBy = primaryKeys.isEmpty
          ? 'rowid'
          : primaryKeys
              .map((column) => _quoteName(column['name'] as String))
              .join(', ');

      if (!mounted || request != _requestVersion) return;

      setState(() {
        _openedTable = table;
        _columns = columns;
        _orderBy = orderBy;
        _hasMore = true;
        _loadingTable = false;
      });

      if (_verticalController.hasClients) {
        _verticalController.jumpTo(0);
      }
      await _loadMoreRows();
    } catch (error) {
      if (!mounted || request != _requestVersion) return;
      setState(() {
        _loadingTable = false;
        _error = 'டேபிள் திறக்க முடியவில்லை: $error';
      });
    }
  }

  // Scroll கீழே வரும்போது அடுத்த 100 rows-ஐ SQLite-லிருந்து எடுக்கிறோம்.
  Future<void> _loadMoreRows() async {
    final table = _openedTable;
    if (table == null || !_hasMore || _loadingRows || _loadingTable) return;

    final int request = _requestVersion;
    final int offset = _rows.length;
    setState(() => _loadingRows = true);

    try {
      final result = await widget.database.rawQuery(
        'SELECT * FROM ${_quoteName(table)} '
        'ORDER BY $_orderBy LIMIT ? OFFSET ?',
        <Object?>[_pageSize, offset],
      );

      if (!mounted || request != _requestVersion) return;
      setState(() {
        _rows.addAll(result);
        _hasMore = result.length == _pageSize;
        _loadingRows = false;
      });
    } catch (error) {
      if (!mounted || request != _requestVersion) return;
      setState(() {
        _loadingRows = false;
        _hasMore = false;
        _error = 'Rows எடுக்க முடியவில்லை: $error';
      });
    }
  }

  void _loadWhenNearBottom() {
    if (!_verticalController.hasClients) return;
    if (_verticalController.position.extentAfter < 250) {
      _loadMoreRows();
    }
  }

  // SQLite table/column பெயரில் quote இருந்தாலும் SQL சரியாக வேலை செய்யும்.
  // Table பெயர்கள் sqlite_master-லிருந்து மட்டுமே வருவதால் user SQL கிடையாது.
  String _quoteName(String name) => '"${name.replaceAll('"', '""')}"';

  String _displayValue(Object? value) {
    if (value == null) return 'NULL';
    if (value is Uint8List) return '[BLOB: ${value.length} bytes]';
    return value.toString();
  }

  // சின்ன cell-ல் முழு value தெரியாவிட்டால் tap செய்து பார்க்கலாம்.
  void _showFullValue(String column, Object? value) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(column),
        content: SingleChildScrollView(
          child: SelectableText(_displayValue(value)),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('மூடு'),
          ),
        ],
      ),
    );
  }

  // Column-ன் பெயரையும் row value-யும் ஒரே அகலத்தில் காட்டுகிறோம்.
  Widget _buildCell(String column, Object? value, {bool header = false}) {
    final colors = Theme.of(context).colorScheme;
    final text = header ? column : _displayValue(value);

    return SizedBox(
      width: _columnWidth,
      height: 58,
      child: Material(
        color: header ? colors.surfaceContainerHighest : Colors.transparent,
        child: InkWell(
          onTap: header ? null : () => _showFullValue(column, value),
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                right: BorderSide(color: colors.outlineVariant),
                bottom: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: header ? const TextStyle(fontWeight: FontWeight.bold) : null,
            ),
          ),
        ),
      ),
    );
  }

  // Horizontal scroll-க்கு முழு டேபிளும் ஒரே width-ல் இருக்கும்.
  // Vertical scroll-க்கு ListView.builder பயன்படுத்தி தேவையான rows மட்டும் வரையும்.
  Widget _buildGrid() {
    return LayoutBuilder(
      builder: (context, limits) {
        final tableWidth = _columns.length * _columnWidth;
        final width = tableWidth > limits.maxWidth
            ? tableWidth
            : limits.maxWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            height: limits.maxHeight,
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    for (final column in _columns)
                      _buildCell(column, null, header: true),
                  ],
                ),
                Expanded(
                  child: ListView.builder(
                    controller: _verticalController,
                    itemCount: _rows.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _rows.length) {
                        return const SizedBox(
                          height: 56,
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }

                      final row = _rows[index];
                      return ColoredBox(
                        color: index.isEven
                            ? Theme.of(context).colorScheme.surface
                            : Theme.of(context).colorScheme.surfaceContainerLow,
                        child: Row(
                          children: <Widget>[
                            for (final column in _columns)
                              _buildCell(column, row[column]),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final canGo = !_loadingTables &&
        !_loadingTable &&
        _selectedTable != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('SQLite Debug Viewer'),
        actions: <Widget>[
          IconButton(
            tooltip: 'டேபிள் பட்டியலை புதுப்பி',
            onPressed: _loadingTables ? null : _loadTableNames,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // மேலே table select + Go மட்டுமே இருக்கும்.
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(
                        'tables_${_tables.join("_")}_${_selectedTable ?? ""}',
                      ),
                      initialValue: _selectedTable,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'SQLite டேபிள்',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      hint: const Text('Table select பண்ணுங்க'),
                      items: <DropdownMenuItem<String>>[
                        for (final name in _tables)
                          DropdownMenuItem<String>(
                            value: name,
                            child: Text(name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: _loadingTables ? null : _selectTable,
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: canGo ? _showSelectedTable : null,
                    child: const Text('Go'),
                  ),
                ],
              ),
            ),
            if (_loadingTables || _loadingTable)
              const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_openedTable != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${_openedTable!}  •  ${_rows.length} rows'
                    '${_hasMore ? '  •  கீழே scroll செய்தால் மேலும் வரும்' : ''}',
                  ),
                ),
              ),
            Expanded(
              child: _openedTable != null && _columns.isNotEmpty
                  ? _buildGrid()
                  : Center(
                      child: Text(
                        _loadingTables
                            ? 'SQLite டேபிள்களை தேடுகிறது...'
                            : _loadingTable
                                ? 'டேபிள் data எடுக்கிறது...'
                                : _tables.isEmpty
                                    ? 'Database-ல் table இல்லை.'
                                    : 'டேபிளை select செய்து Go அழுத்துங்க.',
                        textAlign: TextAlign.center,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
