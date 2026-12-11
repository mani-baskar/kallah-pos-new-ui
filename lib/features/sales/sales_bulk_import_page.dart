import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../administration/data_import_service.dart';
import 'sales_service.dart';

/// Sales history import reuses Administration's file parsing, permission check
/// and upload size limits. Writes occur only on explicit confirmation.
class SalesBulkImportPage extends StatefulWidget {
  const SalesBulkImportPage({super.key, required this.database,
      required this.service, required this.onSaved});
  final AppDatabase database;
  final SalesService service;
  final VoidCallback onSaved;

  @override
  State<SalesBulkImportPage> createState() => _SalesBulkImportPageState();
}

class _SalesBulkImportPageState extends State<SalesBulkImportPage> {
  late final DataImportService _import = DataImportService(widget.database);
  SalesHistoryDraft? _draft;
  String? _accessProblem;
  String? _message;
  String? _upiStatementName;
  int? _upiStatementBytes;
  bool _checking = true;
  bool _busy = false;
  bool _canImport = false;
  bool _canReconcile = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    String? error;
    var canImport = false;
    var canReconcile = false;
    try {
      final policy = await widget.service.foundation.loadPolicy();
      canImport = policy.can(SalesFunctionKeys.bulkImport);
      canReconcile = policy.can(SalesFunctionKeys.importReconcilePayments);
      if (policy.deviceLocked) {
        error = 'This device is locked. Contact your owner/admin.';
      } else if (!policy.moduleEnabled) {
        error = 'Sales & Billing module is disabled for this branch.';
      } else if (policy.accessError != null) {
        error = policy.accessError;
      } else if (!canImport && !canReconcile) {
        error = 'Bulk Sales Import is not enabled for your role or plan.';
      }
    } catch (e) {
      error = await _import.accessError() ?? '$e';
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _canImport = canImport;
      _canReconcile = canReconcile;
      _accessProblem = error;
    });
  }

  Future<void> _sample() async {
    setState(() => _busy = true);
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save Sales History sample CSV',
        fileName: 'KALLAH_Sales_History_Sample.csv',
        bytes: _import.salesHistoryCsvSample(),
      );
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadUpiStatement() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final selection = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'xlsx', 'xls', 'pdf'],
      );
      if (selection == null) return;
      final length = await selection.length();
      if (length == null || length <= 0 || length > DataImportService.maxBytes) {
        throw StateError('Statement file must be nonempty and at most 12 MB.');
      }
      if (!mounted) return;
      setState(() {
        _upiStatementName = selection.name;
        _upiStatementBytes = length;
      });
    } catch (error) {
      if (mounted) setState(() => _message = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    setState(() {
      _busy = true;
      _draft = null;
      _message = null;
    });
    try {
      final selection = await FilePicker.pickFile(
        type: FileType.custom, allowedExtensions: const ['csv', 'xlsx']);
      if (selection == null) return;
      final length = await selection.length();
      if (length == null || length <= 0 ||
          length > DataImportService.maxBytes) {
        throw StateError('File must be nonempty and at most 12 MB.');
      }
      final bytes = await selection.readAsBytes();
      final inspected = _import.inspectSalesHistory(selection.name, bytes);
      if (!mounted) return;
      setState(() {
        _draft = inspected;
        _message = inspected.valid
            ? 'Preview only. Confirm to import these invoices locally.'
            : 'Validation failed. Nothing was saved.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commit() async {
    final draft = _draft;
    if (draft == null || !draft.valid) return;
    setState(() => _busy = true);
    try {
      final count = await widget.service.importHistory(draft);
      if (!mounted) return;
      setState(() {
        _draft = null;
        _message = 'Imported $count historical invoices locally.';
      });
      widget.onSaved();
    } catch (error) {
      if (mounted) {
        setState(() => _message = '$error · Transaction rolled back.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 92),
      children: [
        Card(
          elevation: 0,
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sales · Bulk History Import',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Import historical posted invoice lines and CASH collections from CSV or Excel ("Sales History"). History-only import never reduces current stock and rejects duplicate invoice numbers.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_checking)
          const LinearProgressIndicator(minHeight: 2)
        else if (_accessProblem != null) ...[
          Card(
            elevation: 0,
            color: colors.errorContainer.withValues(alpha: 0.4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colors.error.withValues(alpha: 0.4)),
            ),
            child: ListTile(
              leading: Icon(Icons.lock_outline, color: colors.error),
              title: const Text(
                'Sales import permission denied',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(_accessProblem!),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _checking = true);
              _check();
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Recheck permissions'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ] else ...[
          if (_canImport)
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _sample,
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('CSV Sample'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _upload,
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: const Text('Upload CSV'),
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_draft != null) ...[
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: colors.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _draft!.filename,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Lines: ${_draft!.rows.length} · Errors: ${_draft!.errors.length}',
                      style: theme.textTheme.bodySmall,
                    ),
                    for (final issue in _draft!.errors.take(20))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          issue,
                          style: TextStyle(color: colors.error, fontSize: 12),
                        ),
                      ),
                    if (_draft!.valid) ...[
                      const SizedBox(height: 9),
                      for (final row in _draft!.rows.take(4))
                        Text(
                          '${row['sale_no']} · ${row['item_code']} × ${row['qty']}',
                        ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy ? null : _commit,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Confirm Local Import'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (_canReconcile) ...[
            const SizedBox(height: 16),
            Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFF245A9C)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          color: Color(0xFF245A9C),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'UPI Payment Statement',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Upload UPI / Bank statement (CSV, Excel, or PDF) for reconciliation.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: OutlinedButton.icon(
                      key: const ValueKey('sales-upload-upi-statement-btn'),
                      onPressed: _busy ? null : _uploadUpiStatement,
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: Text(
                        _upiStatementName == null
                            ? 'Upload UPI Statement'
                            : 'Change Statement File',
                      ),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  if (_upiStatementName != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF245A9C).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.description_outlined,
                            size: 18,
                            color: Color(0xFF245A9C),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _upiStatementName!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                                Text(
                                  '${((_upiStatementBytes ?? 0) / 1024).toStringAsFixed(1)} KB · Statement attached (reconciliation ready to wire)',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove statement',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() {
                              _upiStatementName = null;
                              _upiStatementBytes = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              ),
            ),
          ],
        ],
        if (_message != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(_message!),
          ),
        ],
      ],
    );
  }
}
