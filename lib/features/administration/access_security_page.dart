import 'dart:async';

import 'package:flutter/material.dart';

import '../../activation/activation_service.dart';
import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';

/// Administration Access & Security submodule:
/// - Role & Function Permission Matrix (read + Owner-governed live updates)
/// - Session Timeout & Step-Up Authentication Policy
/// - Pending Critical Change Approvals & Recovery handoff
/// - Redacted Audit & Activity Log Viewer
class AccessSecurityPage extends StatefulWidget {
  const AccessSecurityPage({
    super.key,
    this.database,
    this.api,
    this.controller,
    this.onRequestRecovery,
  });

  final AppDatabase? database;
  final ActivationService? api;
  final ControllingEngine? controller;
  final VoidCallback? onRequestRecovery;

  @override
  State<AccessSecurityPage> createState() => _AccessSecurityPageState();
}

class _AccessSecurityPageState extends State<AccessSecurityPage> {
  Map<String, Object?>? _snapshot;
  List<Map<String, Object?>> _auditLogs = const [];
  bool _loading = false;
  bool _saving = false;
  String? _error;
  String? _message;

  AdminSessionSecurityPolicy _sessionPolicy =
      const AdminSessionSecurityPolicy();
  String _auditEntityFilter = 'ALL';
  String _auditSearch = '';
  String _featureSearch = '';
  StreamSubscription<void>? _catalogSub;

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
    _catalogSub = AppDataProvider.shared.catalogChanges.listen((_) {
      if (mounted && _service?.isActivated == true) _load();
    });
    if (_service?.isActivated == true) _load();
  }

  @override
  void dispose() {
    _catalogSub?.cancel();
    super.dispose();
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
      final snap = await service.loadAccessSecuritySnapshot();
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _sessionPolicy =
            (snap['session_policy'] as AdminSessionSecurityPolicy?) ??
            const AdminSessionSecurityPolicy();
        _auditLogs =
            (snap['audit_logs'] as List<Map<String, Object?>>?) ?? const [];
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

  Future<void> _refreshAudits() async {
    final service = _service;
    if (service == null || !service.isActivated) return;
    try {
      final logs = await service.loadAuditLogs(
        entityType: _auditEntityFilter,
        search: _auditSearch,
      );
      if (mounted) setState(() => _auditLogs = logs);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _saveSessionPolicy() async {
    final service = _service;
    if (service == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      await service.saveSessionSecurityPolicy(_sessionPolicy);
      await _load();
      if (mounted) {
        setState(() => _message = 'Session security policy saved and audited.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openPolicyRequestDialog(
    AdminPolicySnapshot policy,
    List<Map<String, Object?>> users,
  ) async {
    final service = _service;
    if (service == null) return;
    String targetRole = 'SENIOR_EMPLOYEE';
    int? targetUserId;
    final reasonCtrl = TextEditingController();
    final changes = <String, bool>{};
    String dialogFilter = '';
    bool loadingMatrix = false;
    String? matrixNote;

    List<Map<String, Object?>> buildLocalItems() {
      final list = policy.features.values.toList()
        ..sort((a, b) => a.featureKey.compareTo(b.featureKey));
      return [
        for (final f in list)
          {
            'feature_key': f.featureKey,
            'feature_name': f.featureName,
            'module_key': f.moduleKey,
            'enabled': f.enabled,
            // Owner can only grant/modify features that Owner themselves can access.
            'ceiling_allowed': f.enabled,
            'reason_code': f.reasonCode,
          },
      ];
    }

    var matrixItems = buildLocalItems();

    Future<void> loadRemoteMatrix(
      void Function(void Function()) setDialogState,
    ) async {
      if (widget.api == null) {
        matrixNote = 'Offline mode: staging policy request locally.';
        return;
      }
      setDialogState(() {
        loadingMatrix = true;
        matrixNote = null;
      });
      try {
        final data = await service.fetchHostingRolePermissions(
          roleCode: targetRole,
          userId: targetUserId ?? 0,
        );
        final raw = (data['features'] as List?) ?? const [];
        final parsed =
            raw
                .whereType<Map>()
                .map((m) {
                  final map = Map<String, Object?>.from(m);
                  final fk =
                      (map['feature_key'] ?? map['feature_code'])
                          ?.toString() ??
                      '';
                  final fn = map['feature_name']?.toString() ?? fk;
                  final mk =
                      (map['module_key'] ?? map['module_code'])?.toString() ??
                      '';
                  final en =
                      map['enabled'] == true || map['allowed'] == true;
                  final ceil =
                      map['ceiling_allowed'] != null
                          ? map['ceiling_allowed'] == true
                          : (map['eligible'] != false);
                  return <String, Object?>{
                    ...map,
                    'feature_key': fk,
                    'feature_name': fn,
                    'module_key': mk,
                    'enabled': en,
                    'ceiling_allowed': ceil,
                  };
                })
                .where((m) => (m['feature_key'] as String).isNotEmpty)
                .toList()
              ..sort(
                (a, b) => (a['feature_key']?.toString() ?? '').compareTo(
                  b['feature_key']?.toString() ?? '',
                ),
              );
        setDialogState(() {
          if (parsed.isNotEmpty) {
            matrixItems = parsed;
          }
          changes.clear();
          loadingMatrix = false;
          matrixNote = 'Loaded live Hosting permissions for $targetRole.';
        });
      } catch (e) {
        setDialogState(() {
          loadingMatrix = false;
          matrixItems = buildLocalItems();
          matrixNote = 'Using local catalog ($e)';
        });
      }
    }

    var initialized = false;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (!initialized) {
            initialized = true;
            if (widget.api != null) {
              Future.microtask(() => loadRemoteMatrix(setDialogState));
            }
          }
          // Only expose features within Owner's own effective access.
          final ownerAccessibleItems = matrixItems
              .where((item) => item['ceiling_allowed'] == true)
              .toList();
          final visibleItems = ownerAccessibleItems.where((item) {
            if (dialogFilter.trim().isEmpty) return true;
            final q = dialogFilter.trim().toLowerCase();
            return (item['feature_key']?.toString().toLowerCase() ?? '')
                    .contains(q) ||
                (item['feature_name']?.toString().toLowerCase() ?? '').contains(
                  q,
                ) ||
                (item['module_key']?.toString().toLowerCase() ?? '').contains(
                  q,
                );
          }).toList();

          // Group into Module -> Submodule -> Functions
          final modTree =
              <String, Map<String, List<Map<String, Object?>>>>{};
          for (final item in visibleItems) {
            final fk = item['feature_key']?.toString() ?? '';
            final parts = fk.split('.');
            final mod = (item['module_key']?.toString() ?? '').isNotEmpty
                ? item['module_key']!.toString()
                : (parts.isNotEmpty ? parts.first : 'other');
            final sub = parts.length >= 2 ? '${parts[0]}.${parts[1]}' : fk;
            modTree
                .putIfAbsent(mod, () => {})
                .putIfAbsent(sub, () => [])
                .add(item);
          }

          void setGroupState(
            List<Map<String, Object?>> groupItems,
            bool next,
          ) {
            setDialogState(() {
              for (final it in groupItems) {
                final k = it['feature_key']?.toString() ?? '';
                if (k.isEmpty) continue;
                final base = it['enabled'] == true;
                if (next == base) {
                  changes.remove(k);
                } else {
                  changes[k] = next;
                }
              }
            });
          }

          return AlertDialog(
            title: Text(
              widget.api != null
                  ? 'Manage Staff Role / Function Permissions'
                  : 'Request Role / Function Permission Policy',
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.api != null
                          ? 'Designated Owner Device updates staff role permissions '
                                'directly on Hosting within your branch plan ceiling. '
                                'Staff devices enforce changes on their next System Sync.'
                          : 'Designated Owner Device can stage staff role/function grants '
                                'within the active branch plan ceiling.',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: targetRole,
                      decoration: const InputDecoration(
                        labelText: 'Target Role',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'EMPLOYEE',
                          child: Text('Employee'),
                        ),
                        DropdownMenuItem(
                          value: 'SENIOR_EMPLOYEE',
                          child: Text('Senior Employee'),
                        ),
                        DropdownMenuItem(
                          value: 'MANAGER',
                          child: Text('Manager'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null && v != targetRole) {
                          setDialogState(() {
                            targetRole = v;
                            changes.clear();
                          });
                          loadRemoteMatrix(setDialogState);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      isExpanded: true,
                      initialValue: targetUserId,
                      decoration: const InputDecoration(
                        labelText: 'Specific Staff Member (optional)',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('All users with selected role'),
                        ),
                        for (final u in users)
                          if (u['user_id'] is int)
                            DropdownMenuItem<int?>(
                              value: u['user_id'] as int,
                              child: Text(
                                '${u['display_name'] ?? 'User'} (${u['role_code'] ?? ''})',
                              ),
                            ),
                      ],
                      onChanged: (v) {
                        setDialogState(() {
                          targetUserId = v;
                          changes.clear();
                        });
                        loadRemoteMatrix(setDialogState);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Reason (required)',
                        hintText: 'e.g. Grant stock import & backup access to senior staff',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Filter functions by key or module',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setDialogState(() => dialogFilter = v),
                    ),
                    const SizedBox(height: 6),
                    if (loadingMatrix) const LinearProgressIndicator(),
                    if (matrixNote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          matrixNote!,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    Text(
                      'Module → Submodule → Functions (${changes.length} pending, within Owner access only):',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 280,
                      child: modTree.isEmpty
                          ? const Center(
                              child: Text(
                                'No accessible features match this filter.',
                                style: TextStyle(fontSize: 12),
                              ),
                            )
                          : ListView(
                              children: [
                                for (final modEntry in modTree.entries)
                                  Builder(
                                    builder: (_) {
                                      final modItems = [
                                        for (final list
                                            in modEntry.value.values)
                                          ...list,
                                      ];
                                      final modAllOn =
                                          modItems.isNotEmpty &&
                                          modItems.every(
                                            (it) =>
                                                changes[it['feature_key']
                                                        ?.toString() ??
                                                    ''] ??
                                                (it['enabled'] == true),
                                          );
                                      return ExpansionTile(
                                        dense: true,
                                        tilePadding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                        ),
                                        title: Row(
                                          children: [
                                            Checkbox(
                                              value: modAllOn,
                                              onChanged: (v) => setGroupState(
                                                modItems,
                                                v == true,
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                '${modEntry.key.toUpperCase()} (${modEntry.value.length} sub)',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        children: [
                                          for (final subEntry
                                              in modEntry.value.entries)
                                            Builder(
                                              builder: (_) {
                                                final subItems = subEntry.value;
                                                final subAllOn =
                                                    subItems.isNotEmpty &&
                                                    subItems.every(
                                                      (it) =>
                                                          changes[it['feature_key']
                                                                  ?.toString() ??
                                                              ''] ??
                                                          (it['enabled'] ==
                                                              true),
                                                    );
                                                final subLeafs = subItems
                                                    .where(
                                                      (it) =>
                                                          it['feature_key']
                                                              ?.toString() !=
                                                          subEntry.key,
                                                    )
                                                    .toList();
                                                final displayLeafs =
                                                    subLeafs.isNotEmpty
                                                    ? subLeafs
                                                    : subItems;
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        left: 12,
                                                      ),
                                                  child: ExpansionTile(
                                                    dense: true,
                                                    tilePadding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                        ),
                                                    title: Row(
                                                      children: [
                                                        Checkbox(
                                                          value: subAllOn,
                                                          onChanged: (v) =>
                                                              setGroupState(
                                                                subItems,
                                                                v == true,
                                                              ),
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            subEntry.key
                                                                .split('.')
                                                                .last
                                                                .replaceAll(
                                                                  '_',
                                                                  ' ',
                                                                ),
                                                            style:
                                                                const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  fontSize: 12,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    children: [
                                                      for (final item
                                                          in displayLeafs)
                                                        Builder(
                                                          builder: (_) {
                                                            final key =
                                                                item['feature_key']
                                                                    ?.toString() ??
                                                                '';
                                                            final name =
                                                                item['feature_name']
                                                                    ?.toString() ??
                                                                key;
                                                            final baseEnabled =
                                                                item['enabled'] ==
                                                                true;
                                                            final effective =
                                                                changes[key] ??
                                                                baseEnabled;
                                                            return CheckboxListTile(
                                                              dense: true,
                                                              contentPadding:
                                                                  const EdgeInsets.only(
                                                                    left: 24,
                                                                    right: 8,
                                                                  ),
                                                              value: effective,
                                                              onChanged: (v) =>
                                                                  setDialogState(
                                                                    () {
                                                                      final next =
                                                                          v ==
                                                                          true;
                                                                      if (next ==
                                                                          baseEnabled) {
                                                                        changes.remove(
                                                                          key,
                                                                        );
                                                                      } else {
                                                                        changes[key] =
                                                                            next;
                                                                      }
                                                                    },
                                                                  ),
                                                              title: Text(
                                                                name,
                                                                style:
                                                                    const TextStyle(
                                                                      fontSize:
                                                                          12,
                                                                    ),
                                                              ),
                                                              subtitle: Text(
                                                                key,
                                                                style:
                                                                    const TextStyle(
                                                                      fontSize:
                                                                          10,
                                                                    ),
                                                              ),
                                                            );
                                                          },
                                                        ),
                                                    ],
                                                  ),
                                                );
                                              },
                                            ),
                                        ],
                                      );
                                    },
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: changes.isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                child: Text(
                  widget.api != null
                      ? 'Apply to Hosting (${changes.length})'
                      : 'Stage Policy Request',
                ),
              ),
            ],
          );
        },
      ),
    );

    if (submitted != true || !mounted) return;
    try {
      final uid = await service.submitRolePermissionPolicyRequest(
        targetRole: targetRole,
        targetUserId: targetUserId,
        requestedGrants: changes,
        reason: reasonCtrl.text,
      );
      await widget.controller?.refreshAll();
      await _load();
      if (mounted) {
        setState(
          () => _message = widget.api != null
              ? 'Role permissions updated on Hosting ($uid) and synced.'
              : 'Permission policy request $uid staged (PENDING_HOSTING_SYNC).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _cancelWorkItem(String recordUid) async {
    try {
      await _service!.cancelPendingWorkItem(recordUid, 'Cancelled by Owner');
      await _load();
      if (mounted) {
        setState(() => _message = 'Cancelled pending request $recordUid.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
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
        key: const ValueKey('admin-access-security-page'),
        padding: const EdgeInsets.all(18),
        children: [
          Text('Access & Security', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Activate this POS device to inspect verified roles, function '
            'permissions, session policies, and redacted audit logs.',
          ),
          const SizedBox(height: 14),
          const Card(
            child: ListTile(
              leading: Icon(Icons.manage_accounts_outlined),
              title: Text('User roles & permissions'),
              subtitle: Text('Synced branch roster and function policy matrix'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('Login & session security'),
              subtitle: Text(
                'Inactivity timeout and OS step-up authentication',
              ),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.history_outlined),
              title: Text('Audit & activity logs'),
              subtitle: Text('Secret-redacted administrative event trail'),
            ),
          ),
        ],
      );
    }

    final roster = (snap['roster'] as Map<String, Object?>?) ?? const {};
    final users = ((roster['users'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, Object?>.from(m))
        .toList();
    final workItems =
        (snap['work_items'] as List<Map<String, Object?>>?) ?? const [];
    final actor = policy.actor;
    final filteredFeatures =
        policy.features.values
            .where(
              (f) =>
                  _featureSearch.isEmpty ||
                  f.featureKey.toLowerCase().contains(
                    _featureSearch.toLowerCase(),
                  ) ||
                  f.featureName.toLowerCase().contains(
                    _featureSearch.toLowerCase(),
                  ),
            )
            .toList()
          ..sort((a, b) => a.featureKey.compareTo(b.featureKey));

    final accent = theme.colorScheme.primary;
    return Theme(
      data: theme.copyWith(
        cardTheme: CardThemeData(
          margin: const EdgeInsets.symmetric(vertical: 6),
          elevation: 2,
          color: Color.lerp(theme.colorScheme.surface, accent, 0.075),
          shadowColor: accent.withValues(alpha: 0.14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: accent.withValues(alpha: 0.25)),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: accent.withValues(alpha: 0.10),
          shape: StadiumBorder(side: BorderSide(color: accent.withValues(alpha: 0.35))),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13)),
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
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent, width: 1.5),
          ),
        ),
      ),
      child: ListView(
        key: const ValueKey('admin-access-security-page'),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Access & Security',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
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
        // Verified actor + lease posture
        Card(
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 60, height: 60,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(colors: [
                      accent.withValues(alpha: 0.26),
                      accent.withValues(alpha: 0.075),
                    ]),
                    border: Border.all(color: accent.withValues(alpha: 0.34)),
                  ),
                  child: Icon(
                    actor.isOwnerDevice ? Icons.verified_user_outlined : Icons.shield_outlined,
                    color: accent, size: 34,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      actor.verified
                          ? '${actor.displayName} · ${actor.roleCode}'
                          : 'Unverified Actor',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(actor.ownerDeviceReason, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 10),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(actor.leaseValid ? Icons.check_circle : Icons.info_outline,
                        color: actor.leaseValid ? Colors.green : theme.colorScheme.error,
                        size: 18),
                      const SizedBox(width: 7),
                      Expanded(child: Text(
                        'Write Lease: ${actor.leaseValid ? 'Verified (${actor.leaseKeyId ?? 'active'})' : 'Not active / read-safe'}',
                        style: theme.textTheme.bodySmall,
                      )),
                    ]),
                  ],
                )),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 1. Role & Function Permission Matrix
        if (policy.canUse(
          AdminFunctionKeys.accessSecurityRolePermissionMatrix,
        )) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                'Branch Users & Role Matrix',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            if (policy.canUse(
              AdminFunctionKeys.accessSecurityFunctionPermissionPolicy,
              write: true,
              requireOwnerDevice: true,
            ))
              FilledButton.icon(
                onPressed: actor.isOwnerDevice
                    ? () => _openPolicyRequestDialog(policy, users)
                    : null,
                icon: const Icon(Icons.tune_outlined),
                label: const Text('Request Policy Change'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (users.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.people_outline),
              title: Text('No synced branch users found'),
              subtitle: Text('Run System Sync to refresh the branch roster.'),
            ),
          )
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < users.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 66,
                      endIndent: 16,
                      color: accent.withValues(alpha: 0.14),
                    ),
                  Builder(
                    builder: (context) {
                      final u = users[i];
                      final rawRole = '${u['role_code'] ?? 'EMPLOYEE'}';
                      final prettyRole = rawRole
                          .split('_')
                          .where((s) => s.isNotEmpty)
                          .map((s) => s[0].toUpperCase() + s.substring(1).toLowerCase())
                          .join(' ');
                      return ListTile(
                        dense: true,
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.person_outline, color: accent, size: 20),
                        ),
                        title: Text(
                          '${u['display_name'] ?? 'User'}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Status: ${u['status'] ?? 'ACTIVE'}',
                          style: theme.textTheme.bodySmall,
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.30),
                            ),
                          ),
                          child: Text(
                            prettyRole,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
        if (policy.canUse(
          AdminFunctionKeys.accessSecurityAccessDeniedFeedback,
        )) ...[
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Filter effective function permissions',
            isDense: true,
          ),
          onChanged: (v) => setState(() => _featureSearch = v),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < filteredFeatures.take(25).length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 52,
                    endIndent: 16,
                    color: accent.withValues(alpha: 0.12),
                  ),
                Builder(
                  builder: (context) {
                    final f = filteredFeatures[i];
                    final statusColor = f.enabled
                        ? Colors.green.shade700
                        : theme.colorScheme.error;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              f.enabled
                                  ? Icons.check_circle_outline
                                  : Icons.block_outlined,
                              size: 20,
                              color: statusColor,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.featureKey,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${f.moduleKey} · ${AdminPolicySnapshot.explainReasonCode(f.reasonCode)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontSize: 11.5,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    f.reasonCode,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (filteredFeatures.length > 25)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Showing 25 of ${filteredFeatures.length} features. Use filter above to narrow.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        ],

        const SizedBox(height: 18),
        // 2. Session Timeout & Step-Up Auth
        Text(
          'Session & Step-Up Authentication Policy',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _sessionPolicy.inactivityMinutes,
                  decoration: const InputDecoration(
                    labelText: 'Inactivity Lock Timeout',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('Disabled')),
                    DropdownMenuItem(value: 5, child: Text('5 minutes')),
                    DropdownMenuItem(value: 15, child: Text('15 minutes')),
                    DropdownMenuItem(value: 30, child: Text('30 minutes')),
                    DropdownMenuItem(value: 60, child: Text('60 minutes')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(
                        () => _sessionPolicy = _sessionPolicy.copyWith(
                          inactivityMinutes: v,
                        ),
                      );
                    }
                  },
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _sessionPolicy.requireStepUpAuth,
                  onChanged: (v) => setState(
                    () => _sessionPolicy = _sessionPolicy.copyWith(
                      requireStepUpAuth: v,
                    ),
                  ),
                  title: const Text('Require OS biometric / PIN step-up'),
                  subtitle: const Text(
                    'Prompt OS authentication before device revocation, backup restore, or critical security actions.',
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: (_saving || !actor.isManagerOrOwner)
                      ? null
                      : _saveSessionPolicy,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving...' : 'Save Session Policy'),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 18),
        // 3. Pending Critical Change Approvals & Recovery
        Row(
          children: [
            Expanded(
              child: Text(
                'Critical Change Approvals & Recovery',
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (widget.onRequestRecovery != null)
              OutlinedButton.icon(
                onPressed: widget.onRequestRecovery,
                icon: const Icon(Icons.key_outlined),
                label: const Text('Admin OTP Recovery'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (workItems.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.verified_outlined),
              title: Text('No pending critical change requests'),
              subtitle: Text(
                'Owner device enrollment, permission policy, and catalog requests appear here.',
              ),
            ),
          )
        else
          for (final item in workItems)
            Card(
              child: ListTile(
                leading: const Icon(Icons.pending_actions_outlined),
                title: Text('${item['action_code']} · ${item['source_kind']}'),
                subtitle: Text(
                  'State: ${item['state']} · Requested by: ${item['requested_by']}\n'
                  'Target: ${item['source_uid']}',
                ),
                isThreeLine: true,
                trailing:
                    item['state'] == 'PENDING_HOSTING_SYNC' &&
                        actor.isOwnerDevice
                    ? TextButton(
                        onPressed: () =>
                            _cancelWorkItem(item['record_uid'].toString()),
                        child: const Text('Cancel'),
                      )
                    : Chip(
                        label: Text(
                          '${item['state']}',
                          style: const TextStyle(fontSize: 10),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
              ),
            ),

        const SizedBox(height: 18),
        // 4. Audit & Activity Logs
        Text(
          'Audit & Activity Logs (Secret-Redacted)',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _auditEntityFilter,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All Events')),
                  DropdownMenuItem(
                    value: 'data_import',
                    child: Text('Data Import'),
                  ),
                  DropdownMenuItem(
                    value: 'data_export',
                    child: Text('Data Export'),
                  ),
                  DropdownMenuItem(
                    value: 'business_settings',
                    child: Text('Business Settings'),
                  ),
                  DropdownMenuItem(
                    value: 'security_policy',
                    child: Text('Security Policy'),
                  ),
                  DropdownMenuItem(
                    value: 'role_permission_policy',
                    child: Text('Role Permissions'),
                  ),
                  DropdownMenuItem(
                    value: 'device_enrollment',
                    child: Text('Device Enrollment'),
                  ),
                  DropdownMenuItem(
                    value: 'device_reassignment',
                    child: Text('Device Reassignment'),
                  ),
                  DropdownMenuItem(
                    value: 'device_revocation',
                    child: Text('Device Revocation'),
                  ),
                  DropdownMenuItem(value: 'backup', child: Text('Backups')),
                  DropdownMenuItem(
                    value: 'system_maintenance',
                    child: Text('System Maintenance'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _auditEntityFilter = v);
                    _refreshAudits();
                  }
                },
              ),
            ),
            SizedBox(
              width: 260,
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search action or entity',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) {
                  _auditSearch = v;
                  _refreshAudits();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_auditLogs.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.history_outlined),
              title: Text('No matching audit logs'),
            ),
          )
        else
          for (final log in _auditLogs.take(40))
            Card(
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.receipt_long_outlined, size: 18),
                title: Text('${log['action']} · ${log['entity_type']}'),
                subtitle: Text(
                  'Actor: ${log['actor_name'] ?? 'System'} · '
                  '${DateTime.fromMillisecondsSinceEpoch((log['event_at_ms'] as int?) ?? 0).toLocal()}',
                ),
                trailing: const Icon(Icons.visibility_outlined, size: 18),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('${log['action']} (${log['entity_type']})'),
                    content: SingleChildScrollView(
                      child: SelectableText(
                        'Audit UID: ${log['audit_uid']}\n'
                        'Entity UID: ${log['entity_uid']}\n'
                        'Device ID: ${log['device_id']}\n\n'
                        '${log['details_redacted']}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
      ),
    );
  }
}
