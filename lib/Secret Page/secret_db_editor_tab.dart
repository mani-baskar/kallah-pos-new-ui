import 'dart:convert';

import 'package:flutter/material.dart';

import 'secret_db_service.dart';

class SecretDbEditorTab extends StatefulWidget {
  const SecretDbEditorTab({
    super.key, required this.service, required this.table,
    required this.originalRow, required this.onSaved,
    required this.onCancel,
    this.onActivity,
  });
  final SecretDbService service;
  final SecretTable? table;
  final Map<String, Object?>? originalRow;
  final VoidCallback onSaved;
  final VoidCallback onCancel;
  final VoidCallback? onActivity;
  @override
  State<SecretDbEditorTab> createState() => _SecretDbEditorTabState();
}

class _SecretDbEditorTabState extends State<SecretDbEditorTab> {
  final fields = <String, TextEditingController>{};
  final _referenceLabels = <String, String>{};
  bool inserting = true;
  bool busy = false;
  String? error;

  @override
  void initState() { super.initState(); _initialize(); }

  @override
  void didUpdateWidget(covariant SecretDbEditorTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.table?.name != widget.table?.name ||
        !identical(oldWidget.originalRow, widget.originalRow)) {
      _initialize();
    }
  }

  void _initialize() {
    for (final controller in fields.values) { controller.dispose(); }
    fields.clear();
    _referenceLabels.clear();
    inserting = widget.originalRow == null;
    final table = widget.table;
    if (table == null) return;
    for (final column in table.columns) {
      final value = widget.originalRow?[column.name];
      fields[column.name] = TextEditingController(
        text: value is List<int> ? base64Encode(value) : (value?.toString() ?? ''),
      );
    }
    error = null;
    if (table.canEdit && widget.originalRow != null) {
      final selectedTable = table;
      for (final reference in table.foreignKeys) {
        final id = widget.originalRow?[reference.column];
        if (id == null) continue;
        widget.service.referenceOptions(
          table,
          reference,
          selectedId: id,
          limit: 1,
        ).then((options) {
          if (!mounted || widget.table != selectedTable ||
              fields[reference.column]?.text != id.toString()) {
            return;
          }
          for (final option in options) {
            if (option.id.toString() == id.toString()) {
              setState(() {
                _referenceLabels[reference.column] = option.display;
              });
              break;
            }
          }
        }).catchError((Object _) {
          // The referenced table may not be readable in an old schema.
          // Do not make up an option or silently rewrite the FK.
        });
      }
    }
  }

  Future<void> _chooseReference(SecretForeignKey reference) async {
    final table = widget.table;
    if (table == null || !table.canEdit || busy ||
        (!inserting && widget.originalRow == null)) {
      return;
    }
    final controller = fields[reference.column]!;
    widget.onActivity?.call();
    Future<List<SecretReferenceChoice>> results =
        widget.service.referenceOptions(
          table,
          reference,
          selectedId: controller.text.isEmpty ? null : controller.text,
        );
    final choice = await showModalBottomSheet<SecretReferenceChoice>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final height = MediaQuery.sizeOf(sheetContext).height;
            return Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => widget.onActivity?.call(),
              child: SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
                child: SizedBox(
                  height: height * 0.62,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Select ${reference.column}',
                              style: Theme.of(sheetContext).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${reference.table} • ${reference.referencedColumn}',
                              style: Theme.of(sheetContext).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              autofocus: false,
                              decoration: const InputDecoration(
                                labelText: 'Search ID or name',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (value) {
                                widget.onActivity?.call();
                                setSheetState(() {
                                  results = widget.service.referenceOptions(
                                    table,
                                    reference,
                                    search: value,
                                    selectedId: controller.text.isEmpty
                                        ? null
                                        : controller.text,
                                  );
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: FutureBuilder<List<SecretReferenceChoice>>(
                          future: results,
                          builder: (sheetContext, snapshot) {
                            if (snapshot.hasError) {
                              return Center(
                                child: Text('Cannot load referenced IDs: '
                                    '${snapshot.error}'),
                              );
                            }
                            if (!snapshot.hasData) {
                              return const Center(
                                  child: CircularProgressIndicator());
                            }
                            final choices = snapshot.requireData;
                            return ListView(
                              children: [
                                if (!table.columns.firstWhere(
                                  (column) => column.name == reference.column,
                                ).notNull)
                                  ListTile(
                                    title: const Text('None / NULL'),
                                    onTap: () => Navigator.pop(
                                      sheetContext,
                                      const SecretReferenceChoice(
                                          id: null, label: ''),
                                    ),
                                  ),
                                for (final entry in choices)
                                  ListTile(
                                    key: ValueKey(
                                        'secret-reference-choice-${entry.id}'),
                                    title: Text(entry.display),
                                    onTap: () =>
                                        Navigator.pop(sheetContext, entry),
                                  ),
                                if (choices.isEmpty)
                                  const ListTile(
                                    title: Text('No matching IDs'),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ),
            );
          },
        ),
      );
      if (choice == null || !mounted) return;
      setState(() {
        controller.text = choice.id?.toString() ?? '';
        _referenceLabels[reference.column] =
            choice.id == null ? 'None / NULL' : choice.display;
      });
  }

  @override
  void dispose() {
    for (final controller in fields.values) { controller.dispose(); }
    super.dispose();
  }

  Object? _value(SecretColumn column) {
    final value = fields[column.name]!.text.trim();
    if (value.isEmpty) return null;
    if (column.blob) return base64Decode(value);
    if (column.integer) {
      final parsed = int.tryParse(value);
      if (parsed == null) throw FormatException('${column.name} must be an integer');
      return parsed;
    }
    if (column.numeric) {
      final parsed = double.tryParse(value);
      if (parsed == null) throw FormatException('${column.name} must be numeric');
      return parsed;
    }
    return value;
  }

  Map<String, Object?> _changes() {
    final result = <String, Object?>{};
    for (final column in widget.table!.columns) {
      if (SecretDbService.reservedColumns.contains(column.name)) continue;
      if (!inserting && column.primary) continue;
      final text = fields[column.name]!.text.trim();
      if (inserting && text.isEmpty && (column.primary || column.defaultValue != null)) {
        continue;
      }
      if (inserting && text.isEmpty && column.notNull) {
        throw FormatException('${column.name} is required');
      }
      final next = _value(column);
      final previous = widget.originalRow?[column.name];
      if (!inserting) {
        if (previous is List<int> &&
            next is List<int> &&
            base64Encode(previous) == base64Encode(next)) {
          continue;
        }
        if (next == previous) continue;
      }
      result[column.name] = next;
    }
    return result;
  }

  Future<void> _save() async {
    final table = widget.table;
    if (table == null || !table.canEdit || busy) return;
    setState(() { busy = true; error = null; });
    try {
      final values = _changes();
      if (values.isEmpty) throw StateError('Nothing to save');
      if (inserting) {
        await widget.service.insert(table.name, values);
      } else {
        await widget.service.update(table.name, widget.originalRow!, values);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(inserting ? 'Record added and audited' : 'Record updated and audited'),
      ));
      widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final table = widget.table;
    final row = widget.originalRow;
    if (table == null || row == null || !table.canEdit || busy) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Soft-delete selected record?'),
        content: Text('Table: ${table.name}\n'
            'This updates deleted_at_ms. The existing sync trigger will mark it pending.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (accepted != true) return;
    setState(() { busy = true; error = null; });
    try {
      await widget.service.delete(table.name, row);
      if (mounted) widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    if (table == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Choose a record or tap Add under Tables'),
            TextButton(
              onPressed: widget.onCancel,
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Record Editor', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      Text('${table.name} • ${table.canEdit ? 'Safe master-table edits' : 'Protected view only'}'),
      const SizedBox(height: 12),
      if (table.canEdit && widget.originalRow != null)
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Insert New')),
            ButtonSegment(value: false, label: Text('Update')),
          ],
          selected: {inserting},
          onSelectionChanged: (value) => setState(() {
            inserting = value.first;
            if (inserting) {
              for (final field in fields.values) { field.clear(); }
              _referenceLabels.clear();
            } else {
              _initialize();
            }
          }),
        ),
      const SizedBox(height: 10),
      for (final column in table.columns) ...[
        if (column.primary)
          InputDecorator(
            key: ValueKey('secret-primary-${column.name}'),
            decoration: InputDecoration(
              labelText: column.name,
              helperText: 'PRIMARY KEY • ${inserting ? 'Auto-generated' : 'Locked'}',
              border: const OutlineInputBorder(),
            ),
            child: Text(
              inserting ? 'Auto-generated on insert' :
                  (fields[column.name]?.text ?? ''),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          )
        else if (table.foreignKeyFor(column.name) != null &&
            table.canEdit)
          InkWell(
            key: ValueKey('secret-reference-${column.name}'),
            onTap: busy ? null : () =>
                _chooseReference(table.foreignKeyFor(column.name)!),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: column.name,
                helperText: 'FOREIGN KEY • '
                    '${table.foreignKeyFor(column.name)!.table}',
                border: const OutlineInputBorder(),
                suffixIcon: const Icon(Icons.arrow_drop_down),
              ),
              child: Text(
                _referenceLabels[column.name] ??
                    (fields[column.name]!.text.isEmpty
                        ? 'Select ID • Name'
                        : '${fields[column.name]!.text} • Tap to choose'),
              ),
            ),
          )
        else
          TextField(
            key: ValueKey('secret-column-${column.name}'),
            controller: fields[column.name],
            readOnly: busy || !table.canEdit ||
                SecretDbService.reservedColumns.contains(column.name) ||
                (!inserting && column.name.endsWith('_uid')),
            maxLines: column.blob ? 3 : 1,
            keyboardType: column.integer || column.numeric
                ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: column.name,
              helperText: '${column.type.isEmpty ? 'TEXT' : column.type}'
                  '${column.blob ? ' • Base64' : ''}',
              border: const OutlineInputBorder(),
            ),
          ),
        const SizedBox(height: 12),
      ],
      if (error != null)
        Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const Text(
        'Financial, stock ledger, authentication and audit tables are read-only. '
        'Master-table edits are transactional, device-audited and version-checked.',
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 12),
      if (busy) const LinearProgressIndicator(),
      if (table.canEdit)
        Wrap(spacing: 8, children: [
          FilledButton.icon(
            onPressed: busy ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(inserting ? 'Insert' : 'Update'),
          ),
          if (!inserting && widget.originalRow != null)
            OutlinedButton.icon(
              onPressed: busy ? null : _delete,
              icon: const Icon(Icons.delete_outline), label: const Text('Delete'),
            ),
          TextButton.icon(
            onPressed: busy ? null : () {
              for (final field in fields.values) { field.clear(); }
              setState(() => _referenceLabels.clear());
            },
            icon: const Icon(Icons.clear), label: const Text('Clear'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('secret-editor-cancel'),
            onPressed: busy ? null : widget.onCancel,
            icon: const Icon(Icons.close),
            label: const Text('Cancel'),
          ),
        ])
      else
        OutlinedButton.icon(
          key: const ValueKey('secret-editor-cancel'),
          onPressed: widget.onCancel,
          icon: const Icon(Icons.arrow_back),
          label: const Text('Cancel'),
        ),
    ]);
  }
}
