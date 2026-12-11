import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_page.dart';
import 'data_import_service.dart';
import 'data_export_service.dart';

enum _DataTab { importData, exportHistory, qualityReview, v2Onboarding }

/// Administration Data Management submodule:
/// - Import (reuses validated Excel/CSV DataImportPage)
/// - Redacted Export & Import/Export Job History
/// - Non-destructive Data Quality Review
/// - v2 Onboarding Mapping status
class DataManagementPage extends StatefulWidget {
  const DataManagementPage({
    super.key,
    required this.database,
    this.controller,
  });

  final ControllingEngine? controller;

  final AppDatabase database;

  @override
  State<DataManagementPage> createState() => _DataManagementPageState();
}

class _DataManagementPageState extends State<DataManagementPage> {
  _DataTab _tab = _DataTab.importData;
  String? _exportSheet;
  bool _busy = false;
  String? _statusMessage;
  String? _error;

  AdminPolicySnapshot? _policy;
  List<Map<String, Object?>> _history = const [];
  List<AdminDataQualityIssue>? _qualityIssues;

  AdministrationService get _service => AdministrationService(widget.database);

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    if (!_service.isActivated) return;
    try {
      final policy = await _service.loadPolicy();
      final history = await _service.loadDataJobHistory();
      if (!mounted) return;
      setState(() {
        _policy = policy;
        _history = history;
      });
    } catch (_) {}
  }

  Future<void> _runExport() async {
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final result = await DataExportService(widget.database)
          .exportWorkbook(sheetName: _exportSheet);
      if (!mounted) return;
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Save ${result.datasetTitle} export',
        fileName: result.fileName,
        bytes: result.bytes,
      );
      final history = await _service.loadDataJobHistory();
      if (!mounted) return;
      setState(() {
        _history = history;
        _statusMessage = savedUri != null
            ? 'Exported ${result.rowCount} ${result.datasetTitle.toLowerCase()} row(s) (${result.fileName}).'
            : 'Export cancelled (${result.rowCount} row(s) prepared).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runQualityScan() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final issues = await _service.scanDataQuality();
      if (!mounted) return;
      setState(() => _qualityIssues = issues);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Column(
      key: const ValueKey('admin-data-management-page'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 9),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Color.lerp(theme.colorScheme.surface, primary, 0.04),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: primary.withValues(alpha: 0.18)),
            ),
            padding: const EdgeInsets.all(4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<_DataTab>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  side: const WidgetStatePropertyAll(BorderSide.none),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
                segments: const [
                  ButtonSegment(
                    value: _DataTab.importData,
                    icon: Icon(Icons.upload_file_outlined, size: 17),
                    label: Text('Import'),
                  ),
                  ButtonSegment(
                    value: _DataTab.exportHistory,
                    icon: Icon(Icons.download_outlined, size: 17),
                    label: Text('Export'),
                  ),
                  ButtonSegment(
                    value: _DataTab.qualityReview,
                    icon: Icon(Icons.fact_check_outlined, size: 17),
                    label: Text('Quality'),
                  ),
                  ButtonSegment(
                    value: _DataTab.v2Onboarding,
                    icon: Icon(Icons.schema_outlined, size: 17),
                    label: Text('v2 Map'),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (sel) {
                  setState(() {
                    _tab = sel.first;
                    _error = null;
                    _statusMessage = null;
                  });
                  if (_tab == _DataTab.exportHistory) _loadMeta();
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            _DataTab.importData => DataImportPage(
              database: widget.database,
              controller: widget.controller,
              policy: _policy,
              recentJobs:
                  _policy?.canUse(
                        AdminFunctionKeys.dataManagementExportBusinessData,
                      ) ==
                      true
                  ? _history
                  : const [],
              showRecentJobs:
                  _policy?.canUse(
                    AdminFunctionKeys.dataManagementExportBusinessData,
                  ) ==
                  true,
              onViewHistory:
                  _policy?.canUse(
                        AdminFunctionKeys.dataManagementExportBusinessData,
                      ) ==
                      true
                  ? () {
                      setState(() {
                        _tab = _DataTab.exportHistory;
                        _error = null;
                        _statusMessage = null;
                      });
                      _loadMeta();
                    }
                  : null,
            ),
            _DataTab.exportHistory => _buildExportAndHistory(theme),
            _DataTab.qualityReview => _buildQualityReview(theme),
            _DataTab.v2Onboarding => _buildV2Onboarding(theme),
          },
        ),
      ],
    );
  }

  Widget _buildExportAndHistory(ThemeData theme) {
    final canExport =
        _policy == null ||
        _policy!.canUse(AdminFunctionKeys.dataManagementExportBusinessData);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Export Business Data', style: theme.textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          'Download local SQLite data in the same sheet and column format as '
          'the onboarding Excel workbook. Choose all pages or just one page.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (!_service.isActivated)
          const Card(
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Device not activated'),
              subtitle: Text(
                'Activate this POS device to export local branch data.',
              ),
            ),
          )
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _exportSheet ?? 'ALL',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Excel pages',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'ALL',
                        child: Text('Complete workbook · All 12 pages'),
                      ),
                      for (final name in DataExportService.sheets)
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(
                                () => _exportSheet = v == 'ALL' ? null : v,
                              );
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: (_busy || !canExport) ? null : _runExport,
                        icon: const Icon(Icons.download_outlined),
                        label: Text(
                          _busy
                              ? 'Preparing Excel...'
                              : 'Download Excel (.xlsx)',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Includes an instructions page and the selected data pages. '
                    'Missing values stay blank; stock and dues show current balances. '
                    'Rows use SKIP for review: read the instructions before re-importing. '
                    'This workbook does not replace the full database backup.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (!canExport) ...[
                    const SizedBox(height: 8),
                    Text(
                      AdminPolicySnapshot.explainReasonCode(
                        _policy?.denialReasonCode(
                              AdminFunctionKeys
                                  .dataManagementExportBusinessData,
                            ) ??
                            'ROLE_DENIED',
                      ),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _statusMessage!,
                      style: TextStyle(color: theme.colorScheme.primary),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent Import & Export History',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Refresh history',
                onPressed: _loadMeta,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_history.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.history_outlined),
                title: Text('No data jobs recorded yet'),
                subtitle: Text(
                  'Committed imports and exports will appear here with redacted metadata.',
                ),
              ),
            )
          else
            for (final row in _history)
              Card(
                child: ListTile(
                  leading: Icon(
                    row['entity_type'] == 'data_import'
                        ? Icons.upload_file_outlined
                        : Icons.download_done_outlined,
                  ),
                  title: Text('${row['action']} · ${row['entity_uid']}'),
                  subtitle: Text(
                    '${DateTime.fromMillisecondsSinceEpoch((row['event_at_ms'] as int?) ?? 0).toLocal()}',
                  ),
                ),
              ),
        ],
      ],
    );
  }

  Widget _buildQualityReview(ThemeData theme) {
    final canReview =
        _policy == null ||
        (_policy!.canUse(AdminFunctionKeys.dataManagementDataQualityReview) &&
            _policy!.canUse(
              AdminFunctionKeys.dataManagementDuplicateRecordCheck,
            ));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Non-Destructive Data Quality Review',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Scans local branch master records for duplicate phone numbers, '
          'duplicate product barcodes, and unpriced active products. No '
          'records are deleted or mutated automatically.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (!_service.isActivated)
          const Card(
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Device not activated'),
              subtitle: Text(
                'Activate this POS device to run data quality checks.',
              ),
            ),
          )
        else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: (_busy || !canReview) ? null : _runQualityScan,
              icon: const Icon(Icons.search_outlined),
              label: Text(_busy ? 'Scanning...' : 'Run Quality Scan'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 12),
          if (_qualityIssues == null)
            const Card(
              child: ListTile(
                leading: Icon(Icons.fact_check_outlined),
                title: Text('Ready to scan'),
                subtitle: Text(
                  'Tap "Run Quality Scan" to inspect branch data.',
                ),
              ),
            )
          else if (_qualityIssues!.isEmpty)
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.check_circle_outline,
                  color: Colors.green[700],
                ),
                title: const Text('No data quality issues detected'),
                subtitle: const Text(
                  'All active barcodes, party phone numbers, and branch item prices look clean.',
                ),
              ),
            )
          else
            for (final issue in _qualityIssues!)
              Card(
                child: ListTile(
                  leading: Icon(
                    issue.severity == 'error'
                        ? Icons.error_outline
                        : issue.severity == 'warning'
                        ? Icons.warning_amber_rounded
                        : Icons.info_outline,
                    color: issue.severity == 'error'
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                  title: Text('${issue.category}: ${issue.title}'),
                  subtitle: Text(
                    '${issue.detail}\nOwner: ${issue.owningModule}',
                  ),
                  isThreeLine: true,
                ),
              ),
        ],
      ],
    );
  }

  Widget _buildV2Onboarding(ThemeData theme) {
    final canV2 =
        _policy == null ||
        _policy!.canUse(AdminFunctionKeys.dataManagementV2OnboardingMapping);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'v2 Onboarding Mapping Status',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (!canV2)
          const Card(
            child: ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('v2 Onboarding Mapping restricted'),
              subtitle: Text(
                'Enable admin.data_management.v2_onboarding_mapping to view onboarding pipeline mapping.',
              ),
            ),
          )
        else
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Supported Onboarding Mapping',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Legacy eight-sheet Excel/CSV remains supported.\n'
                    'Numbered v3 onboarding supports categories, units, products and branch prices '
                    'through existing Inventory v2 writers in one local transaction.\n'
                    'DEMO rows are skipped. Other UPSERT datasets and populated unmapped fields '
                    'block the import with a validation error.\n'
                    'Local save queues pending commands; it does not confirm Hosting acceptance.',
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
