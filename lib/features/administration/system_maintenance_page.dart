import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../activation/activation_service.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';

/// Administration System & Maintenance submodule:
/// - Module & Feature Catalog viewer (with reason codes & Owner change request)
/// - App Version, Update Availability & Notice history
/// - System Health, Storage metrics, Failed Queue diagnostics & Safe Temp Cache Cleanup
class SystemMaintenancePage extends StatefulWidget {
  const SystemMaintenancePage({
    super.key,
    this.database,
    this.api,
    this.controller,
    this.notices = const <SystemNotice>[],
    this.appVersion,
    this.onInstallUpdate,
  });

  final AppDatabase? database;
  final ActivationService? api;
  final ControllingEngine? controller;
  final List<SystemNotice> notices;
  final String? appVersion;
  final Future<void> Function(SystemNotice notice)? onInstallUpdate;

  @override
  State<SystemMaintenancePage> createState() => _SystemMaintenancePageState();
}

class _SystemMaintenancePageState extends State<SystemMaintenancePage> {
  Map<String, Object?>? _snapshot;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  String? _message;
  String _featureFilter = '';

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
      final snap = await service.loadSystemMaintenanceSnapshot(
        controller: widget.controller,
        notices: widget.notices,
        appVersion: widget.appVersion,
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

  Future<void> _cleanTempCache() async {
    final service = _service;
    if (service == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final preview = await service.previewTempCacheCleanup();
      if (!mounted) return;
      setState(() => _busy = false);
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm Safe Temp Cache Cleanup'),
          content: Text(
            'Found ${preview.filePaths.length} KALLAH temp/APK/scratch file(s) '
            '(${_formatBytes(preview.totalBytes)}).\n\n'
            'Your encrypted database, settings, backups, and sync queues will '
            'NOT be touched.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: preview.filePaths.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: const Text('Clean Temp Files'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      setState(() => _busy = true);
      final freed = await service.executeTempCacheCleanup();
      await _load();
      if (mounted) {
        setState(
          () => _message =
              'Safe temp cache cleanup finished (freed ${_formatBytes(freed)}).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestModuleChange(Map<String, Object?> module) async {
    final moduleKey = module['module_key'].toString();
    final currentlyEnabled =
        module['enabled'] == 1 || module['enabled'] == true;
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Request ${currentlyEnabled ? 'Disable' : 'Enable'} $moduleKey',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Module availability is governed centrally by Hosting. This '
              'stages a governed catalog change request for your branch.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason (required)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Stage Request'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final uid = await _service!.requestCatalogChange(
        moduleKey: moduleKey,
        desiredEnabled: !currentlyEnabled,
        reason: reasonCtrl.text,
      );
      if (mounted) {
        setState(
          () => _message =
              'Catalog change request $uid staged (PENDING_HOSTING_SYNC).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String? _windowsDownloadUrl(SystemNotice notice) {
    final raw = (notice.condition['windows_download_url'] ??
            notice.condition['download_url'] ??
            notice.condition['url'])
        ?.toString()
        .trim();
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    return raw;
  }

  /// VS Code-style Windows in-place update:
  /// Downloads the single KALLAH POS Setup .exe, verifies SHA-256 via Windows
  /// certutil, closes encrypted SQLite cleanly, launches the silent installer
  /// detached, and exits so KALLAH POS auto-reopens on the new version.
  Future<void> _installWindowsUpdate(SystemNotice notice) async {
    final url = _windowsDownloadUrl(notice);
    if (url == null) {
      if (widget.onInstallUpdate != null) {
        await widget.onInstallUpdate!(notice);
      }
      return;
    }
    final expectedSha256 = (notice.condition['windows_sha256'] ??
            notice.condition['sha256'])
        ?.toString()
        .trim()
        .toLowerCase();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update & Restart (${notice.title})'),
        content: const Text(
          'KALLAH POS will download the verified Windows installer, close '
          'briefly to apply the update, and automatically reopen.\n\n'
          'Your encrypted database and device activation will remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Later'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.system_update_alt_rounded, size: 18),
            label: const Text('Update & Restart'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
      _message = 'Downloading KALLAH POS Windows update...';
    });

    File? installerFile;
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(minutes: 5));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('Update download failed (HTTP ${response.statusCode})');
      }
      final tempDir = await getTemporaryDirectory();
      final updateDir = Directory(p.join(tempDir.path, 'kallah_update'));
      await updateDir.create(recursive: true);
      installerFile = File(p.join(updateDir.path, 'KALLAH_POS_Update.exe'));
      await installerFile.writeAsBytes(response.bodyBytes, flush: true);

      if (expectedSha256 != null && expectedSha256.length == 64) {
        if (mounted) {
          setState(() => _message = 'Verifying installer SHA-256 checksum...');
        }
        final hashProc = await Process.run('certutil', [
          '-hashfile',
          installerFile.path,
          'SHA256',
        ]);
        if (hashProc.exitCode != 0) {
          throw StateError('Could not verify installer checksum via certutil');
        }
        final lines = hashProc.stdout
            .toString()
            .split(RegExp(r'\r?\n'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        final actualSha256 = lines.length >= 2
            ? lines[1].replaceAll(RegExp(r'\s+'), '').toLowerCase()
            : '';
        if (actualSha256 != expectedSha256) {
          await installerFile.delete();
          throw StateError(
            'Installer SHA-256 mismatch! Update aborted for security.',
          );
        }
      }

      if (mounted) {
        setState(() => _message = 'Applying update & restarting KALLAH POS...');
      }
      await widget.database?.close();
      await Process.start(
        installerFile.path,
        const [
          '/VERYSILENT',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          '/CLOSEAPPLICATIONS',
        ],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } catch (e) {
      if (installerFile != null && await installerFile.exists()) {
        try {
          await installerFile.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Windows update failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snap = _snapshot;
    final activated = snap?['activated'] == true;
    final policy = snap?['policy'] as AdminPolicySnapshot?;

    if (!activated || snap == null || policy == null) {
      return ListView(
        key: const ValueKey('admin-system-maintenance-page'),
        padding: const EdgeInsets.all(18),
        children: [
          Text('System & Maintenance', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Activate this POS device to inspect the synced module/feature '
            'catalog, app updates, storage health, and safe temp cleanup.',
          ),
          const SizedBox(height: 14),
          const Card(
            child: ListTile(
              leading: Icon(Icons.view_module_outlined),
              title: Text('Modules & features'),
              subtitle: Text('Synced catalog availability and reason codes'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.system_update_outlined),
              title: Text('App updates'),
              subtitle: Text('Installed version and Hosting update notices'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.bug_report_outlined),
              title: Text('Diagnostics & cache cleanup'),
              subtitle: Text(
                'Database health, storage metrics, and temp cleanup',
              ),
            ),
          ),
        ],
      );
    }

    final actor = policy.actor;
    final modules =
        (snap['modules'] as List<Map<String, Object?>>?) ?? const [];
    final features =
        (snap['features'] as List<AdminFeatureRecord>?) ?? const [];
    final integrity = snap['integrity'] as AdminIntegrityResult?;
    final notices = (snap['notices'] as List<SystemNotice>?) ?? const [];
    final failedQueue =
        (snap['failed_queue'] as List<Map<String, Object?>>?) ?? const [];
    final filteredFeatures =
        features
            .where(
              (f) =>
                  _featureFilter.isEmpty ||
                  f.featureKey.toLowerCase().contains(
                    _featureFilter.toLowerCase(),
                  ) ||
                  f.reasonCode.toLowerCase().contains(
                    _featureFilter.toLowerCase(),
                  ),
            )
            .toList()
          ..sort((a, b) => a.featureKey.compareTo(b.featureKey));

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
      ),
      child: ListView(
        key: const ValueKey('admin-system-maintenance-page'),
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
              child: Icon(Icons.settings_suggest_outlined, color: accent, size: 25),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                'System & Maintenance',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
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

        // 1. App Version & Update Availability
        if (policy.canUse(
          AdminFunctionKeys.systemMaintenanceUpdateAvailability,
        )) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 47, height: 47,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.layers_outlined, color: accent, size: 27),
                  ),
                  const SizedBox(width: 11),
                  Expanded(child: Text('App Version & Updates',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  )),
                ]),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      avatar: Icon(Icons.inventory_2_outlined, color: accent, size: 18),
                      label: Text('Version: v${snap['app_version']} (build ${snap['build_number']})'),
                    ),
                    Chip(
                      avatar: Icon(Icons.phone_android_outlined, color: accent, size: 18),
                      label: Text('Platform: ${snap['platform']}'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Builder(
                  builder: (context) {
                    final rawRev = (snap['catalog_revision'] ?? 'Synced').toString();
                    final shortRev = rawRev.length > 16
                        ? '${rawRev.substring(0, 8)}…${rawRev.substring(rawRev.length - 6)}'
                        : rawRev;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.20),
                        ),
                      ),
                      child: Text(
                        'Catalog Rev: $shortRev',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  },
                ),
                if (notices.isEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('App is up to date; no active Hosting notices.'),
                ] else ...[
                  const SizedBox(height: 8),
                  for (final n in notices)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        n.kind == 'app_update'
                            ? Icons.system_update_outlined
                            : Icons.notifications_outlined,
                      ),
                      title: Text(n.title),
                      subtitle: Text(n.message),
                      trailing:
                          n.kind == 'app_update' &&
                              (Platform.isWindows ||
                                  widget.onInstallUpdate != null)
                          ? FilledButton(
                              onPressed: _busy
                                  ? null
                                  : () => (n.isR2Update &&
                                            widget.onInstallUpdate != null)
                                        ? widget.onInstallUpdate!(n)
                                        : (Platform.isWindows
                                              ? _installWindowsUpdate(n)
                                              : widget.onInstallUpdate!(n)),
                              child: Text(
                                Platform.isWindows
                                    ? 'Update & Restart'
                                    : 'Update',
                              ),
                            )
                          : null,
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ],

        // 2. App Health, Storage & Safe Temp Cache Cleanup
        if (policy.canUse(AdminFunctionKeys.systemMaintenanceAppHealth)) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 47, height: 47,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.storage_outlined, color: accent, size: 27),
                  ),
                  const SizedBox(width: 11),
                  Expanded(child: Text('System Health & Storage Diagnostics',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  )),
                ]),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: [
                    Chip(
                      avatar: Icon(
                        integrity?.ok == true ? Icons.verified_outlined : Icons.info_outline,
                        color: integrity?.ok == true
                            ? Colors.green : theme.colorScheme.error, size: 18,
                      ),
                      label: Text('Database Integrity: ${integrity?.ok == true ? 'OK' : integrity?.integrityMessage ?? 'Unknown'}'),
                    ),
                    Chip(label: Text('FK violations: ${integrity?.foreignKeyViolations ?? 0}')),
                    Chip(label: Text('Journal: ${integrity?.journalMode ?? '-'}')),
                    Chip(label: Text('Schema v${integrity?.schemaVersion ?? '-'}')),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(color: accent.withValues(alpha: 0.18), height: 1),
                const SizedBox(height: 12),
                Row(children: [
                  Icon(Icons.lock_outline, color: accent, size: 19),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Encrypted DB Size: ${_formatBytes((snap['db_bytes'] as int?) ?? 0)}',
                    style: theme.textTheme.bodySmall)),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Icon(Icons.backup_outlined, color: accent, size: 19),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Local Backups (${snap['backup_count']}): ${_formatBytes((snap['backup_bytes'] as int?) ?? 0)}',
                    style: theme.textTheme.bodySmall)),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Icon(Icons.cleaning_services_outlined, color: accent, size: 19),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Cleanable Temp Files (${snap['temp_cache_count']}): ${_formatBytes((snap['temp_cache_bytes'] as int?) ?? 0)}',
                    style: theme.textTheme.bodySmall)),
                ]),
                const SizedBox(height: 14),
                if (policy.canUse(
                  AdminFunctionKeys.systemMaintenanceSafeCacheCleanup,
                  write: true,
                  requireManagerOrOwner: true,
                ))
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: (_busy || !actor.isManagerOrOwner)
                          ? null
                          : _cleanTempCache,
                      icon: const Icon(Icons.cleaning_services_outlined),
                      label: const Text('Clean Temp Cache'),
                    ),
                  ),
                if (failedQueue.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Failed Sync Queue Entries (${failedQueue.length}):',
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  for (final f in failedQueue.take(10))
                    Text(
                      '• #${f['id']} ${f['table_name']} (${f['status']})',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        ],

        // 3. Module Catalog Viewer
        if (policy.canUse(
          AdminFunctionKeys.systemMaintenanceModuleCatalogStatus,
        )) ...[
        Row(children: [
          Icon(Icons.grid_view_outlined, color: accent, size: 25),
          const SizedBox(width: 9),
          Expanded(child: Text('Module Catalog Status',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final m in modules)
                ListTile(
                  dense: true,
                  leading: Icon(
                    (m['enabled'] == 1 || m['enabled'] == true)
                        ? Icons.check_circle_outline
                        : Icons.cancel_outlined,
                    color: (m['enabled'] == 1 || m['enabled'] == true)
                        ? Colors.green[700]
                        : theme.colorScheme.outline,
                  ),
                  title: Text('${m['title'] ?? m['module_key']}'),
                  subtitle: Text('Key: ${m['module_key']}'),
                  trailing: actor.isOwnerDevice
                      ? TextButton(
                          onPressed: () => _requestModuleChange(m),
                          child: const Text('Request Change'),
                        )
                      : Chip(
                          label: Text(
                            (m['enabled'] == 1 || m['enabled'] == true)
                                ? 'ENABLED'
                                : 'DISABLED',
                            style: const TextStyle(fontSize: 10),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ],

        // 4. Feature Catalog Viewer
        if (policy.canUse(
          AdminFunctionKeys.systemMaintenanceFeatureCatalogStatus,
        )) ...[
        Text(
          'Feature Catalog & Reason Codes (${features.length})',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search feature key or reason code',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _featureFilter = v),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final f in filteredFeatures.take(30))
                ListTile(
                  dense: true,
                  leading: Icon(
                    f.enabled ? Icons.check_circle_outline : Icons.lock_outline,
                    size: 18,
                    color: f.enabled
                        ? Colors.green[700]
                        : theme.colorScheme.error,
                  ),
                  title: Text(
                    f.featureKey,
                    style: const TextStyle(fontSize: 12),
                  ),
                  subtitle: Text(
                    AdminPolicySnapshot.explainReasonCode(f.reasonCode),
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: Text(
                    f.reasonCode,
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              if (filteredFeatures.length > 30)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Showing 30 of ${filteredFeatures.length} features. Filter above to find specific keys.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        ],
      ],
      ),
    );
  }
}
