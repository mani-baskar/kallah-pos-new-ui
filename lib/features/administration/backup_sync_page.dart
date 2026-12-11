import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../activation/activation_service.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/image_process/media_sync_service.dart';
import '../../core/common/sync/infrastructure/infrastructure_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';

/// Administration Backup & Sync submodule:
/// - Encrypted SQLCipher local backup creation, verification, retention & export
/// - Safe Restore Eligibility Preview & Controlled Encrypted Restore
/// - Business Sync Queue & Checkpoints diagnostics + Retry via ControllingEngine
/// - SystemSync Status & Sync Conflict Review
class BackupSyncPage extends StatefulWidget {
  const BackupSyncPage({super.key, this.database, this.api, this.controller});

  final AppDatabase? database;
  final ActivationService? api;
  final ControllingEngine? controller;

  @override
  State<BackupSyncPage> createState() => _BackupSyncPageState();
}

class _BackupSyncPageState extends State<BackupSyncPage> {
  Map<String, Object?>? _snapshot;
  AdminIntegrityResult? _integrity;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  String? _message;

  AdministrationService? get _service => widget.database == null
      ? null
      : AdministrationService(
          widget.database!,
          api: widget.api,
          controller: widget.controller,
        );

  @override
  void initState() {
    super.initState();
    if (_service?.isActivated == true) _load();
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null || !service.isActivated) {
      if (mounted) setState(() => _snapshot = null);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final snap = await service.loadBackupSyncSnapshot(
        controller: widget.controller,
      );
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _createBackup() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final rec = await _service!.createEncryptedBackup();
      await _load();
      if (mounted) {
        setState(
          () => _message =
              'Encrypted backup created (${_formatBytes(rec.byteSize)}, SHA-256 ${rec.sha256.substring(0, 12)}...).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runIntegrityCheck() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await _service!.runDatabaseIntegrityCheck();
      if (mounted) setState(() => _integrity = res);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewRestore(AdminBackupRecord backup) async {
    final service = _service;
    if (service == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final preview = await service.previewBackupRestore(backup);
      if (!mounted) return;
      setState(() => _busy = false);
      final policy = _snapshot?['policy'] as AdminPolicySnapshot?;
      final canRestore =
          preview.eligible && (policy?.actor.isManagerOrOwner ?? false);
      final hasPending =
          preview.pendingLocalEvents > 0 || preview.pendingLocalCommands > 0;
      var confirmPendingOverride = !hasPending;

      final decision = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              preview.eligible
                  ? 'Backup Eligible for Restore'
                  : 'Restore Blocked',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('File: ${backup.fileName}'),
                  Text(
                    'SHA-256 Verified: ${preview.sha256Verified ? 'YES' : 'NO'}',
                  ),
                  Text(
                    'Scope Binding Match: ${preview.bindingMatched ? 'YES' : 'NO'}',
                  ),
                  Text(
                    'Schema Compatible: ${preview.schemaCompatible ? 'YES' : 'NO'}',
                  ),
                  Text(
                    'Unsynced Queue: ${preview.pendingLocalEvents} · '
                    'Pending Commands: ${preview.pendingLocalCommands}',
                  ),
                  if (preview.issues.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Blocking Issues:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final i in preview.issues) Text('• $i'),
                  ],
                  if (preview.warnings.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Warnings:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final w in preview.warnings) Text('• $w'),
                  ],
                  const SizedBox(height: 10),
                  const Text(
                    'Safe restore creates an automatic pre-restore safety backup, '
                    'pauses sync, checkpoints & swaps the encrypted SQLCipher file, '
                    'verifies PRAGMA integrity_check and foreign_key_check, and '
                    'automatically rolls back if verification fails.',
                    style: TextStyle(fontSize: 12),
                  ),
                  if (canRestore && hasPending) ...[
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: confirmPendingOverride,
                      onChanged: (v) => setDialogState(
                        () => confirmPendingOverride = v == true,
                      ),
                      title: const Text(
                        'Confirm restore despite unsynced local changes',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Close'),
              ),
              if (canRestore)
                FilledButton.icon(
                  onPressed: confirmPendingOverride
                      ? () => Navigator.of(ctx).pop(true)
                      : null,
                  icon: const Icon(Icons.restore_outlined),
                  label: const Text('Restore This Backup'),
                ),
            ],
          ),
        ),
      );
      if (decision != true || !mounted) return;
      final verified = await service.authenticateStepUp(
        'Confirm restoring encrypted POS database backup',
      );
      if (!verified) {
        if (mounted) {
          setState(() => _error = 'Step-up authentication cancelled.');
        }
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
        _message = null;
      });
      final integrity = await service.restoreEncryptedBackup(
        backup,
        allowWithPendingSync: hasPending,
      );
      await widget.controller?.refreshAll();
      await _load();
      if (mounted) {
        setState(() {
          _integrity = integrity;
          _message =
              'Restored ${backup.fileName} cleanly (integrity: ${integrity.integrityMessage}, '
              'FK violations: ${integrity.foreignKeyViolations}). '
              'Pre-restore safety backup created.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _exportBackupCopy(AdminBackupRecord backup) async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final bytes = await _service!.exportBackupBundle(backup);
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Export encrypted backup with all local photos',
        fileName: 'kallah_backup_${backup.createdAtMs}.kallahbackup',
        bytes: bytes,
      );
      if (saved != null && mounted) {
        setState(
          () => _message =
              'Exported encrypted backup + local photos (${_formatBytes(bytes.length)}; encryption key is NOT included).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackupCopy() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final res = await _service!.importBackupBundle(bytes);
      await _load();
      if (mounted) {
        setState(
          () => _message =
              'Imported backup bundle (${res.mediaFilesCount} local photo file(s) included). Tap "Preview Restore" to apply.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retrySync() async {
    final ctrl = widget.controller;
    if (ctrl == null) {
      setState(
        () => _error = 'Controlling engine is not attached in this view. Use the top bar sync action.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final ok = await _service!.retryBusinessSync(engine: ctrl);
      final mediaSummary = await MediaSyncService.instance.syncNow();
      await _load();
      if (mounted) {
        final mediaInfo =
            mediaSummary.uploadedCount > 0 || mediaSummary.pulledCount > 0
            ? ' Photos synced: ↑${mediaSummary.uploadedCount} ↓${mediaSummary.pulledCount}.'
            : '';
        setState(
          () => _message = ok
              ? 'Sync retry completed.$mediaInfo'
              : 'Sync retry queued; automatic backoff will retry if Hosting is unreachable.$mediaInfo',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatDt(DateTime? dt) {
    if (dt == null) return 'Not recorded';
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snap = _snapshot;
    final activated = snap?['activated'] == true;
    final policy = snap?['policy'] as AdminPolicySnapshot?;

    if (!activated || snap == null || policy == null) {
      return ListView(
        key: const ValueKey('admin-backup-sync-page'),
        padding: const EdgeInsets.all(18),
        children: [
          Text('Backup & Sync', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Activate this POS device to create encrypted SQLCipher backups, '
            'verify restore eligibility, and monitor BusinessSync & SystemSync.',
          ),
          const SizedBox(height: 14),
          const Card(
            child: ListTile(
              leading: Icon(Icons.backup_outlined),
              title: Text('Encrypted backup'),
              subtitle: Text(
                'Create and verify SHA-256 encrypted local snapshots',
              ),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.restore_outlined),
              title: Text('Safe restore preview'),
              subtitle: Text('Scope binding, schema, and pending sync checks'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.sync_outlined),
              title: Text('Sync status & retry'),
              subtitle: Text(
                'Monitor syn_queue, replica commands, and conflicts',
              ),
            ),
          ),
        ],
      );
    }

    final actor = policy.actor;
    final backups = (snap['backups'] as List<AdminBackupRecord>?) ?? const [];
    final retention = (snap['retention_count'] as int?) ?? 5;
    final queueByStatus =
        (snap['queue_by_status'] as Map<String, int>?) ?? const {};
    final queueByTable =
        (snap['queue_by_table'] as List<Map<String, Object?>>?) ?? const [];
    final commandsByState =
        (snap['commands_by_state'] as Map<String, int>?) ?? const {};
    final conflicts =
        (snap['conflicts'] as List<Map<String, Object?>>?) ?? const [];
    final checkpoints =
        (snap['checkpoints'] as List<Map<String, Object?>>?) ?? const [];
    final readiness =
        (snap['readiness'] as ApiReadiness?) ?? ApiReadiness.unknown;
    final domains = (snap['server_domains'] as Set<String>?) ?? const {};

    final accent = theme.colorScheme.primary;
    return Theme(
      data: theme.copyWith(
        cardTheme: CardThemeData(
          elevation: 2,
          margin: const EdgeInsets.symmetric(vertical: 6),
          color: Color.lerp(theme.colorScheme.surface, accent, 0.075),
          shadowColor: accent.withValues(alpha: 0.15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: accent.withValues(alpha: 0.26)),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: accent.withValues(alpha: 0.09),
          shape: StadiumBorder(side: BorderSide(color: accent.withValues(alpha: 0.34))),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: theme.colorScheme.surface.withValues(alpha: 0.8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent.withValues(alpha: 0.28)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent.withValues(alpha: 0.24)),
          ),
        ),
      ),
      child: ListView(
        key: const ValueKey('admin-backup-sync-page'),
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 104),
      children: [
        Row(
          children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(Icons.backup_outlined, color: accent, size: 25),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text('Backup & Sync', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: (_loading || _busy) ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_loading || _busy) const LinearProgressIndicator(),
        if (_message != null) ...[
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: Text(_message!),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(
                Icons.error_outline,
                color: theme.colorScheme.onErrorContainer,
              ),
              title: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),

        // 1. Encrypted Local Backup & Integrity
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 59, height: 59,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(colors: [
                          accent.withValues(alpha: 0.29),
                          accent.withValues(alpha: 0.075),
                        ]),
                        border: Border.all(color: accent.withValues(alpha: 0.32)),
                      ),
                      child: Icon(Icons.enhanced_encryption_outlined,
                        color: accent, size: 34),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Text('Encrypted Local Backups',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Copies the WAL-checkpointed SQLCipher database directly without '
                  'creating plaintext intermediates or exporting encryption keys.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                if (policy.canUse(
                  AdminFunctionKeys.backupSyncCreateEncryptedBackup,
                  write: true,
                  requireManagerOrOwner: true,
                ))
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: (_busy || !actor.isManagerOrOwner)
                          ? null
                          : _createBackup,
                      icon: const Icon(Icons.backup_outlined),
                      label: const Text('Create Encrypted Backup'),
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _runIntegrityCheck,
                      icon: const Icon(Icons.verified_outlined, size: 18),
                      label: const Text('Verify DB Integrity'),
                    ),
                    if (policy.canUse(
                      AdminFunctionKeys.backupSyncRestorePreview,
                    ))
                      OutlinedButton.icon(
                        onPressed: (_busy || !actor.isManagerOrOwner)
                            ? null
                            : _importBackupCopy,
                        icon: const Icon(Icons.upload_file_outlined, size: 18),
                        label: const Text('Import'),
                      ),
                    SizedBox(
                      width: 150,
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue: const {3, 5, 10, 20}.contains(retention)
                            ? retention
                            : 5,
                        decoration: const InputDecoration(
                          labelText: 'Keep Copies',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 3,
                            child: Text('Keep last 3'),
                          ),
                          DropdownMenuItem(
                            value: 5,
                            child: Text('Keep last 5'),
                          ),
                          DropdownMenuItem(
                            value: 10,
                            child: Text('Keep last 10'),
                          ),
                          DropdownMenuItem(
                            value: 20,
                            child: Text('Keep last 20'),
                          ),
                        ],
                        onChanged: (!actor.isManagerOrOwner || _busy)
                            ? null
                            : (v) async {
                                if (v == null) return;
                                try {
                                  final pruned = await _service!
                                      .saveBackupRetentionAndPrune(v);
                                  await _load();
                                  if (mounted) {
                                    setState(
                                      () => _message =
                                          'Retention set to $v copies (pruned $pruned old backup(s)).',
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => _error = e.toString());
                                  }
                                }
                              },
                      ),
                    ),
                  ],
                ),
                if (_integrity != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Integrity: ${_integrity!.integrityMessage} · '
                    'FK issues: ${_integrity!.foreignKeyViolations} · '
                    'Journal: ${_integrity!.journalMode} · '
                    'Schema v${_integrity!.schemaVersion} (${_integrity!.tableCount} tables)',
                    style: TextStyle(
                      color: _integrity!.ok
                          ? Colors.green[700]
                          : theme.colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (backups.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.folder_outlined),
              title: Text('No local encrypted backups yet'),
              subtitle: Text(
                'Create a backup above to generate a verified snapshot.',
              ),
            ),
          )
        else
          for (final b in backups)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.lock_outline, color: accent, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${b.fileName} (${_formatBytes(b.byteSize)})',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _formatDt(DateTime.fromMillisecondsSinceEpoch(b.createdAtMs)),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Schema v${b.schemaVersion} · SHA-256: ${b.sha256.length >= 12 ? b.sha256.substring(0, 12) : b.sha256}...',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : () => _previewRestore(b),
                            icon: const Icon(Icons.restore_outlined, size: 17),
                            label: const Text('Preview Restore'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _exportBackupCopy(b),
                          icon: const Icon(Icons.download_outlined, size: 17),
                          label: const Text('Export'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

        const SizedBox(height: 16),
        // 2. Business Sync Queue & Retry
        if (policy.canUse(AdminFunctionKeys.backupSyncBusinessSyncQueue) ||
            policy.canUse(AdminFunctionKeys.backupSyncSystemSyncStatus)) ...[
        Row(
          children: [
            Icon(Icons.layers_outlined, color: accent, size: 25),
            const SizedBox(width: 9),
            Expanded(child: Text('Business Sync Queue & Checkpoints',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            )),
          ],
        ),
        const SizedBox(height: 8),
        if (policy.canUse(
          AdminFunctionKeys.backupSyncRetryBusinessSync,
          write: true,
          requireManagerOrOwner: true,
        ))
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _retrySync,
              icon: const Icon(Icons.sync_outlined),
              label: const Text('Retry Sync'),
            ),
          ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (policy.canUse(
                  AdminFunctionKeys.backupSyncSystemSyncStatus,
                )) ...[
                Row(children: [
                  Container(
                    width: 47, height: 47,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.dns_outlined, color: accent, size: 27),
                  ),
                  const SizedBox(width: 11),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hosting Readiness: ${readiness.name.toUpperCase()}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        )),
                      const SizedBox(height: 4),
                      Text(
                        'Contract: ${snap['server_contract'] ?? 'n/a'} · '
                        'v2 Business Writes: ${snap['business_writes'] == true ? 'Enabled' : 'Disabled'}',
                        style: theme.textTheme.bodySmall),
                    ],
                  )),
                ]),
                const SizedBox(height: 13),
                Divider(color: accent.withValues(alpha: 0.18), height: 1),
                const SizedBox(height: 13),
                Text('Compatibility: ${widget.controller?.infrastructure.capabilityStatus ?? 'Not checked'}'),
                Text('Enabled v2 Domains:',
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(domains.isEmpty ? 'None reported' : domains.join(', '),
                  style: theme.textTheme.bodySmall),
                const SizedBox(height: 11),
                ],
                if (policy.canUse(
                  AdminFunctionKeys.backupSyncBusinessSyncQueue,
                )) ...[
                Text('syn_queue (PUSH): $queueByStatus',
                  style: theme.textTheme.bodySmall),
                const SizedBox(height: 5),
                Text('syn_replica_commands: $commandsByState',
                  style: theme.textTheme.bodySmall),
                if (widget.controller?.infrastructure.lastHold?.isNotEmpty == true) ...[
                  const SizedBox(height: 5),
                  Text('Sync Hold: ${widget.controller!.infrastructure.lastHold}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    )),
                ],
                const SizedBox(height: 12),
                Divider(color: accent.withValues(alpha: 0.18), height: 1),
                const SizedBox(height: 10),
                ],
                if (policy.canUse(
                  AdminFunctionKeys.backupSyncSystemSyncStatus,
                )) ...[
                Row(children: [
                  Icon(Icons.sync_outlined, color: accent, size: 19),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Last SystemSync: ${_formatDt(snap['last_system_sync'] as DateTime?)}',
                    style: theme.textTheme.bodySmall,
                  )),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Icon(Icons.monitor_heart_outlined, color: accent, size: 19),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Last Heartbeat: ${_formatDt(snap['last_heartbeat'] as DateTime?)}',
                    style: theme.textTheme.bodySmall,
                  )),
                ]),
                ],
                if (snap['last_hold'] != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Active Sync Hold: ${snap['last_hold']}',
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (queueByTable.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final t in queueByTable)
                        Chip(
                          label: Text(
                            '${t['table_name']}: ${t['n']}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
                if (checkpoints.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Replica Checkpoints:',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                  for (final cp in checkpoints)
                    Text(
                      '• ${cp['stream_key']}: seq ${cp['applied_seq'] ?? cp['last_server_seq'] ?? 0} '
                      '(epoch ${cp['epoch'] ?? 'v2'})',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
        ),
        ],

        if (policy.canUse(AdminFunctionKeys.backupSyncConflictReview)) ...[
        const SizedBox(height: 16),
        // 3. Sync Conflict Review
        Row(children: [
          Icon(Icons.shield_outlined, color: accent, size: 24),
          const SizedBox(width: 9),
          Expanded(child: Text('Sync Conflict Review',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 8),
        if (conflicts.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.check_circle_outline),
              title: Text('No sync conflicts or rejected replica commands'),
            ),
          )
        else
          for (final c in conflicts)
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.warning_amber_rounded,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  '${c['aggregate_kind']} · ${c['aggregate_uid']} (${c['state']})',
                ),
                subtitle: Text(
                  'Function: ${c['function_key']} · Base Rev: ${c['base_revision']}',
                ),
              ),
            ),
        ],
      ],
      ),
    );
  }
}
