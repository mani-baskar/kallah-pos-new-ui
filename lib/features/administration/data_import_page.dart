import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';

// Administration is the only entry point. There is no More-menu import link.
class DataImportPage extends StatefulWidget {
  const DataImportPage({
    super.key,
    required this.database,
    this.policy,
    this.controller,
    this.recentJobs = const [],
    this.showRecentJobs = false,
    this.onViewHistory,
  });

  final AppDatabase database;
  final ControllingEngine? controller;
  final AdminPolicySnapshot? policy;
  // Existing parent audit snapshot, passed for presentation only.
  final List<Map<String, Object?>> recentJobs;
  final bool showRecentJobs;
  final VoidCallback? onViewHistory;

  @override
  State<DataImportPage> createState() => _DataImportPageState();
}

class _DataImportPageState extends State<DataImportPage> {
  late final DataImportService _import;
  bool _checking = true;
  bool _busy = false;
  bool _bulk = true;
  ImportType _selected = ImportType.products;
  String? _accessProblem;
  String? _message;
  ImportDraft? _draft;
  ImportPreview? _preview;
  bool _confirmBranch = false;

  @override
  void initState() {
    super.initState();
    _import = DataImportService(widget.database, controller: widget.controller);
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final problem = await _import.accessError();
    if (!mounted) return;
    setState(() {
      _accessProblem = problem;
      _checking = false;
    });
  }

  Future<void> _execute(Future<void> Function() operation) async {
    if (_checking || _busy || _accessProblem != null) return;
    setState(() { _busy = true; _message = null; });
    try {
      await operation();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadSample() => _execute(() async {
    final Uint8List bytes = await _import.downloadTemplateBytes(
      bulk: _bulk,
      type: _selected,
    );
    final name = _bulk
        ? 'KALLAH_Shop_Setup.xlsx'
        : 'KALLAH_${_selected.name}_sample.csv';
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save your KALLAH import sample',
      fileName: name,
      bytes: bytes,
    );
    if (!mounted) return;
    if (saved != null) {
      setState(() => _message = 'Sample saved. Replace example values before upload.');
    }
  });

  Future<void> _uploadAndValidate() => _execute(() async {
    final selected = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: _bulk ? const ['xlsx'] : const ['csv'],
    );
    if (selected == null) return;
    // file_picker 13 uses an asynchronous length() API, not .size.
    final length = await selected.length();
    if (length == null || length <= 0 ||
        length > DataImportService.maxBytes) {
      throw StateError('File must be nonempty and smaller than 12 MB.');
    }
    final bytes = await selected.readAsBytes();
    setState(() {
      _draft = null;
      _preview = null;
      _confirmBranch = false;
    });
    final draft = await _import.validateImportFile(
      selected.name,
      bytes,
      csvType: _bulk ? null : _selected,
    );
    final preview = draft.valid && draft.onboarding
        ? await _import.preview(draft)
        : null;
    if (!mounted) return;
    setState(() {
      _preview = preview;
      _draft = draft;
      _message = draft.valid
          ? 'File format is valid. Check the summary and confirm local save.'
          : 'File has errors. No rows have been saved.';
    });
  });

  Future<void> _save() => _execute(() async {
    final draft = _draft;
    if (draft == null || !draft.valid) return;
    final saved = await _import.commit(
      draft,
      bindToActiveBranch: _confirmBranch,
      expectedBranchUid: _preview?.branchUid,
    );
    if (!mounted) return;
    setState(() {
      _draft = null;
      _preview = null;
      _confirmBranch = false;
      _message =
          'Saved locally: ${saved.added} inserted, ${saved.updated} updated. '
          'Pending sync is queued. Check Backup & Sync for Hosting acceptance.';
    });
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = !_checking && _accessProblem == null;
    return ListView(
      key: const ValueKey('admin-import-screen'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        Text(
          'Administration · Data Management',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          'Manage Excel/CSV imports, templates, validation and local data quality. '
          'All import changes are processed in the encrypted local SQLite database.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 18),
        _importControlCard(theme, ready),
        if (_checking || _accessProblem != null) ...[
          const SizedBox(height: 14),
          _importForm(theme),
        ],
        const SizedBox(height: 23),
        _sectionTitle(theme, Icons.layers_outlined, 'Import Datasets'),
        const SizedBox(height: 4),
        Text(
          'Eight supported datasets. Choose Bulk Excel or Single CSV below '
          'to prepare your local import.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 820
                ? 4
                : constraints.maxWidth >= 340
                    ? 2
                    : 1;
            const gap = 10.0;
            final tileWidth =
                (constraints.maxWidth - (columns - 1) * gap) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final dataset in ImportType.values)
                  SizedBox(
                    width: tileWidth,
                    child: _datasetCard(theme, dataset),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 23),
        _sectionTitle(theme, Icons.fact_check_outlined,
            'Templates & Validation'),
        const SizedBox(height: 5),
        Text(
          'Use the existing safe import flow: template, validate, preview, '
          'then confirm the local save.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 740
                ? 4
                : constraints.maxWidth >= 340
                    ? 2
                    : 1;
            const gap = 10.0;
            final tileWidth =
                (constraints.maxWidth - (columns - 1) * gap) / columns;
            final steps = [
              (Icons.download_outlined, '01', 'Get Template'),
              (Icons.verified_user_outlined, '02', 'Validate File'),
              (Icons.visibility_outlined, '03', 'Preview Changes'),
              (Icons.check_circle_outline, '04', 'Confirm Import'),
            ];
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final step in steps)
                  SizedBox(
                    width: tileWidth,
                    child: _stepCard(theme, step.$1, step.$2, step.$3),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 15),
        if (ready) _importForm(theme),
        if (widget.showRecentJobs) ...[
          const SizedBox(height: 23),
          _recentJobCards(theme),
        ],
      ],
    );
  }

  Widget _importControlCard(ThemeData theme, bool ready) {
    final primary = theme.colorScheme.primary;
    final warning = theme.colorScheme.error;
    final statusColor = ready ? Colors.green.shade700 : warning;
    final status = _checking
        ? 'Checking local access'
        : ready
            ? 'Local Import Access Available'
            : 'Local Import Access Restricted';
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(23),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(theme.colorScheme.surface, primary, 0.095)!,
            Color.lerp(theme.colorScheme.surface, primary, 0.03)!,
          ],
        ),
        border: Border.all(color: primary.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: primary.withValues(alpha: 0.12),
                ),
                child: Icon(Icons.storage_outlined, color: primary, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Import Control',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12, vertical: 9,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              color: statusColor.withValues(alpha: 0.11),
            ),
            child: Row(
              children: [
                Icon(
                  _checking
                      ? Icons.hourglass_top_outlined
                      : ready
                          ? Icons.check_circle_outline
                          : Icons.lock_outline_rounded,
                  color: statusColor,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 750
                  ? 3
                  : constraints.maxWidth >= 340
                      ? 2
                      : 1;
              const gap = 12.0;
              final width =
                  (constraints.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: width,
                    child: _controlMetric(
                      theme, Icons.person_outline,
                      'Role & Device',
                      _checking
                          ? 'Checking local identity'
                          : ready
                              ? 'Verified local access'
                              : 'Authorization required',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _controlMetric(
                      theme, Icons.shield_outlined,
                      'Validation',
                      'Offline SQLite checks',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _controlMetric(
                      theme, Icons.tune_outlined,
                      'Import Limits',
                      'Synced plan limits',
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _controlMetric(
    ThemeData theme, IconData icon, String label, String value,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  )),
              const SizedBox(height: 3),
              Text(value, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(
    ThemeData theme, IconData icon, String title,
  ) {
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _datasetCard(ThemeData theme, ImportType type) {
    final primary = theme.colorScheme.primary;
    final icon = switch (type) {
      ImportType.products => Icons.inventory_2_outlined,
      ImportType.categories => Icons.category_outlined,
      ImportType.units => Icons.straighten_outlined,
      ImportType.prices => Icons.price_change_outlined,
      ImportType.customers => Icons.groups_outlined,
      ImportType.suppliers => Icons.local_shipping_outlined,
      ImportType.employees => Icons.badge_outlined,
      ImportType.staff => Icons.work_outline,
    };
    return _whiteTile(
      theme,
      child: Row(
        children: [
          _tintedIcon(primary, icon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(type.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    )),
                const SizedBox(height: 4),
                Text(
                  'Excel / CSV · local save',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepCard(
    ThemeData theme, IconData icon, String number, String label,
  ) {
    final primary = theme.colorScheme.primary;
    return _whiteTile(
      theme,
      child: Row(
        children: [
          _tintedIcon(primary, icon),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(number,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: primary,
                      fontWeight: FontWeight.w800,
                    )),
                const SizedBox(height: 3),
                Text(label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _whiteTile(ThemeData theme, {required Widget child}) {
    final primary = theme.colorScheme.primary;
    return Container(
      constraints: const BoxConstraints(minHeight: 82),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Color.lerp(theme.colorScheme.surface, primary, 0.025),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: primary.withValues(alpha: 0.11)),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.045),
            blurRadius: 9,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _tintedIcon(Color primary, IconData icon) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.095),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 23, color: primary),
    );
  }

  Widget _importForm(ThemeData theme) {
    final primary = theme.colorScheme.primary;
    if (_checking) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_accessProblem != null) {
      return Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(17),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lock_outline,
                    color: theme.colorScheme.onErrorContainer),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Data import unavailable on this device',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Import requires a locally verified active Owner or Manager, enabled '
              'features and current branch/device permissions. Run System Sync if access is stale.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 10),
            SelectableText(
              _accessProblem!,
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () {
                setState(() => _checking = true);
                _checkPermission();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Recheck local access'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(theme, Icons.file_upload_outlined, 'Prepare Local Import'),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: true,
              label: Text('Bulk Excel'),
              icon: Icon(Icons.table_chart_outlined),
            ),
            ButtonSegment(
              value: false,
              label: Text('Single CSV'),
              icon: Icon(Icons.description_outlined),
            ),
          ],
          selected: {_bulk},
          onSelectionChanged: _busy
              ? null
              : (selection) {
                  setState(() {
                    _bulk = selection.first;
                    _draft = null;
                    _message = null;
                  });
                },
        ),
        const SizedBox(height: 13),
        if (_bulk)
          Text(
            'One XLSX workbook with Units, Categories, Products, '
            'Stock & Prices, Customers, Suppliers, Employees and Staff sheets. '
            'Clear unused sample rows. Numbered v3 workbooks support categories, units, '
            'products and branch prices; DEMO / SKIP rows are skipped.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          DropdownButtonFormField<ImportType>(
            isExpanded: true,
            initialValue: _selected,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Choose data to update',
            ),
            items: [
              for (final type in ImportType.values)
                DropdownMenuItem(value: type, child: Text(type.title)),
            ],
            onChanged: _busy
                ? null
                : (type) {
                    if (type != null) {
                      setState(() {
                        _selected = type;
                        _draft = null;
                        _message = null;
                      });
                    }
                  },
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (widget.policy == null ||
                widget.policy!.canUse(
                  AdminFunctionKeys.dataManagementDownloadTemplate,
                ))
              OutlinedButton.icon(
                onPressed: _busy ? null : _downloadSample,
                icon: const Icon(Icons.download_outlined),
                label: Text(
                  _bulk ? 'Download Excel Sample' : 'Download CSV Sample',
                ),
              ),
            if (widget.policy == null ||
                (widget.policy!.canUse(
                      AdminFunctionKeys.dataManagementValidateImport,
                    ) &&
                    widget.policy!.canUse(
                      AdminFunctionKeys.dataManagementDuplicateRecordCheck,
                    )))
              FilledButton.icon(
                onPressed: _busy ? null : _uploadAndValidate,
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Upload & Validate'),
              ),
          ],
        ),
        if (_busy) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
        ],
        if (_draft != null) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Color.lerp(theme.colorScheme.surface, primary, 0.045),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: primary.withValues(alpha: 0.14),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _draft!.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Rows: ${_draft!.rows.length} · Errors: ${_draft!.errors.length}',
                ),
                if (_draft!.onboarding) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Skipped (DEMO / SKIP): ${_draft!.skipped}. No opening stock is added by this import.',
                  ),
                  if (_preview != null) ...[
                    Text(
                      'Business records: ${_preview!.saved.added} new / '
                      '${_preview!.saved.updated} updates (includes branch prices).',
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _confirmBranch,
                      onChanged: _busy
                          ? null
                          : (value) =>
                                setState(() => _confirmBranch = value == true),
                      title: Text(
                        'Map workbook branch to ${_preview!.branchName} (${_preview!.branchCode})',
                      ),
                      subtitle: Text(
                        'Workbook: ${_draft!.rows.where((r) => r.type == ImportType.products).map((r) => r.data['branch_name']).toSet().join(', ')}. '
                        'Only this activated branch receives prices; no branch is created.',
                      ),
                    ),
                  ],
                ],
                if (_draft!.onboarding && _draft!.valid) ...[
                  const SizedBox(height: 8),
                  const Text('Product preview (first 20):'),
                  for (final row
                      in _draft!.rows
                          .where((r) => r.type == ImportType.products)
                          .take(20))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(row.data['product_name']!),
                      subtitle: Text(
                        '${row.data['category_name']} / ${row.data['unit_name']}',
                      ),
                      trailing: Text('INR ${row.data['selling_price_inr']}'),
                    ),
                ],
                for (final error in _draft!.errors.take(30))
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                if (_draft!.errors.length > 30)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'More than 30 errors. Review the source file.',
                    ),
                  ),
                const SizedBox(height: 12),
                if (widget.policy == null ||
                    (widget.policy!.canUse(
                          AdminFunctionKeys.dataManagementConfirmLocalImport,
                          write: true,
                        ) &&
                        widget.policy!.canUse(
                          AdminFunctionKeys.dataManagementVerifyImportAccess,
                        )))
                  FilledButton.icon(
                    onPressed:
                        _busy ||
                            !_draft!.valid ||
                            (_draft!.onboarding &&
                                (!_confirmBranch || _preview == null))
                        ? null
                        : _save,
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Confirm & Save to Local SQLite'),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 15),
        Text(
          'Duplicates update by code/phone. Employee and Staff imports '
          'create non-login profiles, never passwords or Owner/Manager roles. '
          'Failed validation rolls back all rows. Opening stock is inserted '
          'only when no previous movement exists.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          SelectableText(_message!),
        ],
      ],
    );
  }

  Widget _recentJobCards(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _sectionTitle(
                theme, Icons.history_outlined, 'Recent Jobs',
              ),
            ),
            if (widget.onViewHistory != null)
              TextButton.icon(
                onPressed: widget.onViewHistory,
                icon: const Icon(Icons.chevron_right),
                label: const Text('View History'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.recentJobs.isEmpty)
          _whiteTile(
            theme,
            child: Row(
              children: [
                Icon(Icons.receipt_long_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No import/export jobs recorded on this device yet.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
          Column(
            children: [
              for (final job in widget.recentJobs.take(3)) ...[
                _whiteTile(
                  theme,
                  child: Row(
                    children: [
                      Icon(
                        job['entity_type'] == 'data_import'
                            ? Icons.file_upload_outlined
                            : Icons.file_download_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (job['action'] ?? 'Data job').toString(),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              (job['entity_uid'] ?? '').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        DateTime.fromMillisecondsSinceEpoch(
                          (job['event_at_ms'] as int?) ?? 0,
                        ).toLocal().toString().split('.').first,
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
      ],
    );
  }
}
