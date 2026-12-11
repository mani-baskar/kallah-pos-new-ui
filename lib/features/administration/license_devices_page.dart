import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../activation/activation_service.dart';
import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';

/// Administration License & Devices submodule + Owner Device Management.
/// Strictly uses dynamic synced plan limits (never hardcoded) and enforces
/// designated Owner Device authority.
class LicenseDevicesPage extends StatefulWidget {
  const LicenseDevicesPage({
    super.key,
    this.database,
    this.api,
    this.controller,
    this.notices = const <SystemNotice>[],
    this.onRequestRecovery,
  });

  final AppDatabase? database;
  final ActivationService? api;
  final ControllingEngine? controller;
  final List<SystemNotice> notices;
  final VoidCallback? onRequestRecovery;

  @override
  State<LicenseDevicesPage> createState() => _LicenseDevicesPageState();
}

class _LicenseDevicesPageState extends State<LicenseDevicesPage> {
  Map<String, Object?>? _snapshot;
  bool _loading = false;
  String? _error;
  String? _message;
  StreamSubscription<void>? _catalogSub;

  AdministrationService? get _service => widget.database == null
      ? null
      : AdministrationService(
          widget.database!,
          api: widget.api,
          controller: widget.controller,
        );

  Future<void> _showOneTimeKeyDialog({
    required String title,
    required String keyLabel,
    required String secretKey,
    required String subtitle,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            Text(
              keyLabel,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(ctx).colorScheme.primary),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                secretKey,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Security notice: This one-time key is shown only once and is NOT '
              'stored in plaintext on this device.',
              style: TextStyle(fontSize: 11),
            ),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: secretKey));
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(
                  content: Text('One-time key copied to clipboard.'),
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copy Key'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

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
      final snap = await service.loadLicenseDevicesSnapshot(
        notices: widget.notices,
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

  Future<void> _openPrepareStaffDeviceDialog(
    List<Map<String, Object?>> users,
    List<Map<String, Object?>> modules,
  ) async {
    final activeUsers = users
        .where(
          (u) =>
              u['user_id'] is int &&
              (u['status']?.toString().toUpperCase() ?? 'ACTIVE') == 'ACTIVE',
        )
        .toList();
    if (activeUsers.isEmpty) {
      setState(
        () => _error =
            'No active branch staff members found. Sync branch users first.',
      );
      return;
    }
    final enabledModules = modules
        .where((m) => m['enabled'] == 1 || m['enabled'] == true)
        .toList();

    final labelCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String platform = 'android';
    String roleCode = 'EMPLOYEE';
    int staffUserId = activeUsers.first['user_id'] as int;
    final selectedModules = <String>{
      for (final m in enabledModules)
        if (m['module_key'] != 'administration') m['module_key'].toString(),
    };

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Prepare Additional Staff Device'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Stages a governed staff device enrollment within your '
                    'active plan device quota. Provisioning keys are issued '
                    'by Hosting once Owner Device API sync completes.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Device Label (e.g. Counter 2 Billing)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: platform,
                    decoration: const InputDecoration(
                      labelText: 'Platform',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'android',
                        child: Text('Android'),
                      ),
                      DropdownMenuItem(
                        value: 'windows',
                        child: Text('Windows'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => platform = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: staffUserId,
                    decoration: const InputDecoration(
                      labelText: 'Assign Staff Member',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final u in activeUsers)
                        DropdownMenuItem<int>(
                          value: u['user_id'] as int,
                          child: Text(
                            '${u['display_name']} (${u['role_code'] ?? ''})',
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => staffUserId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: roleCode,
                    decoration: const InputDecoration(
                      labelText: 'Assigned Staff Role',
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
                      if (v != null) setDialogState(() => roleCode = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Allowed Modules (bounded by branch plan):',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                  for (final m in enabledModules)
                    CheckboxListTile(
                      dense: true,
                      value: selectedModules.contains(
                        m['module_key'].toString(),
                      ),
                      onChanged: (v) => setDialogState(() {
                        final key = m['module_key'].toString();
                        if (v == true) {
                          selectedModules.add(key);
                        } else {
                          selectedModules.remove(key);
                        }
                      }),
                      title: Text(
                        '${m['title'] ?? m['module_key']}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reason / Counter Note',
                      border: OutlineInputBorder(),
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
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Stage Staff Device'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    final service = _service;
    if (service == null) return;
    try {
      final uid = await service.requestPrepareStaffDevice(
        deviceLabel: labelCtrl.text,
        platform: platform,
        staffUserId: staffUserId,
        roleCode: roleCode,
        allowedModules: selectedModules.toList()..sort(),
        reason: reasonCtrl.text,
      );
      final liveResp = service.consumeLastOwnerApiResult();
      await widget.controller?.refreshAll();
      await _load();
      if (mounted) {
        final oneTimeKey = liveResp?['one_time_install_key']?.toString();
        setState(
          () => _message = widget.api != null
              ? 'Staff device enrolled on Hosting ($uid).'
              : 'Staff device enrollment $uid staged (PENDING_HOSTING_SYNC).',
        );
        if (oneTimeKey != null && oneTimeKey.isNotEmpty) {
          await _showOneTimeKeyDialog(
            title: 'Staff Device Enrollment Key',
            keyLabel: 'One-Time Device Install Key',
            secretKey: oneTimeKey,
            subtitle:
                'Use this one-time Device Key on "${labelCtrl.text.trim()}" '
                '(Device #${liveResp?['device_id'] ?? ''}) together with the '
                'branch License Key and assigned staff credentials.',
          );
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _openReassignDialog(
    Map<String, Object?> device,
    List<Map<String, Object?>> users,
  ) async {
    final activeUsers = users
        .where(
          (u) =>
              u['user_id'] is int &&
              (u['status']?.toString().toUpperCase() ?? 'ACTIVE') == 'ACTIVE',
        )
        .toList();
    if (activeUsers.isEmpty) return;

    int targetUserId = activeUsers.first['user_id'] as int;
    String targetRole = 'EMPLOYEE';
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Reassign ${device['device_label'] ?? 'Device'}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: targetUserId,
                decoration: const InputDecoration(
                  labelText: 'New Assigned Staff',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final u in activeUsers)
                    DropdownMenuItem<int>(
                      value: u['user_id'] as int,
                      child: Text('${u['display_name']}'),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => targetUserId = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: targetRole,
                decoration: const InputDecoration(
                  labelText: 'Role on Device',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'EMPLOYEE', child: Text('Employee')),
                  DropdownMenuItem(
                    value: 'SENIOR_EMPLOYEE',
                    child: Text('Senior Employee'),
                  ),
                  DropdownMenuItem(value: 'MANAGER', child: Text('Manager')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => targetRole = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason',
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
              child: const Text('Stage Reassignment'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final service = _service;
    if (service == null) return;
    try {
      final uid = await service.requestDeviceReassignment(
        targetDeviceId: device['device_id'] as int,
        targetUserId: targetUserId,
        targetRoleCode: targetRole,
        reason: reasonCtrl.text,
      );
      await widget.controller?.refreshAll();
      await _load();
      if (mounted) {
        setState(
          () => _message = widget.api != null
              ? 'Device reassigned on Hosting ($uid) and synced.'
              : 'Device reassignment $uid staged (PENDING_HOSTING_SYNC).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _openRevokeDialog(Map<String, Object?> device) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Revoke ${device['device_label'] ?? 'Device'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Revoking a staff device invalidates its Hosting sessions so '
              'the target device loses access on its next validation.',
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Revocation Reason (required)',
                hintText: 'e.g. Device lost or employee left branch',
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
            child: Text(
              widget.api != null ? 'Revoke Device' : 'Stage Revocation',
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final service = _service;
    if (service == null) return;
    try {
      final verified = await service.authenticateStepUp(
        'Confirm staff device revocation',
      );
      if (!verified) {
        if (mounted) {
          setState(() => _error = 'Step-up authentication cancelled.');
        }
        return;
      }
      final uid = await service.requestDeviceRevocation(
        targetDeviceId: device['device_id'] as int,
        reason: reasonCtrl.text,
      );
      await widget.controller?.refreshAll();
      await _load();
      if (mounted) {
        setState(
          () => _message = widget.api != null
              ? 'Device revoked on Hosting ($uid).'
              : 'Device revocation $uid staged (PENDING_HOSTING_SYNC).',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _openLicenseRotationDialog() async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rotate Branch License Key'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Reason (required)',
            hintText: 'e.g. Suspected exposure or scheduled security rotation',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              widget.api != null
                  ? 'Rotate License Key'
                  : 'Stage Rotation Request',
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final service = _service;
    if (service == null) return;
    try {
      final uid = await service.requestLicenseRotation(reason: reasonCtrl.text);
      final liveResp = service.consumeLastOwnerApiResult();
      await widget.controller?.refreshAll();
      await _load();
      if (mounted) {
        final rotatedKey = liveResp?['one_time_activation_key']?.toString();
        setState(
          () => _message = widget.api != null
              ? 'License key rotated on Hosting ($uid).'
              : 'License key rotation request $uid staged (PENDING_HOSTING_SYNC).',
        );
        if (rotatedKey != null && rotatedKey.isNotEmpty) {
          await _showOneTimeKeyDialog(
            title: 'New Branch License Key',
            keyLabel: 'One-Time Rotated License Activation Key',
            secretKey: rotatedKey,
            subtitle:
                'Store this new License Key securely. Previously issued keys '
                'will no longer activate new devices.',
          );
        }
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
        key: const ValueKey('admin-license-devices-page'),
        padding: const EdgeInsets.all(18),
        children: [
          Text('License & Devices', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Activate this POS device to view your synced subscription plan, '
            'dynamic device quota, authorized devices, and Owner device controls.',
          ),
          const SizedBox(height: 14),
          const Card(
            child: ListTile(
              leading: Icon(Icons.workspace_premium_outlined),
              title: Text('Subscription & plan'),
              subtitle: Text('Synced plan tier, expiry, and resource limits'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.devices_outlined),
              title: Text('Assigned devices & Owner device management'),
              subtitle: Text('Branch device quota and staff assignments'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.verified_user_outlined),
              title: Text('Activation & lease health'),
              subtitle: Text(
                'Local license and signed write-lease verification',
              ),
            ),
          ),
        ],
      );
    }

    final plan = snap['plan'] as Map<String, Object?>?;
    final limits = snap['limits'] as Map<String, Object?>?;
    final devices =
        (snap['devices'] as List<Map<String, Object?>>?) ?? const [];
    final users = (snap['users'] as List<Map<String, Object?>>?) ?? const [];
    final modules =
        (snap['modules'] as List<Map<String, Object?>>?) ?? const [];
    final pendingRequests =
        (snap['pending_device_requests'] as List<Map<String, Object?>>?) ??
        const [];
    final activeCount = (snap['active_device_count'] as int?) ?? 0;
    final pendingEnroll = (snap['pending_enrollment_count'] as int?) ?? 0;
    final deviceLimit = snap['device_limit'] as int?;
    final currentDeviceId = snap['current_device_id'] as int?;
    final actor = policy.actor;

    final userNames = <int, String>{
      for (final u in users)
        if (u['user_id'] is int)
          u['user_id'] as int:
              '${u['display_name'] ?? 'User'} (${u['role_code'] ?? ''})',
    };
    final usedTotal = activeCount + pendingEnroll;
    final quotaFull = deviceLimit == null || usedTotal >= deviceLimit;
    final quotaRatio = (deviceLimit != null && deviceLimit > 0)
        ? (usedTotal / deviceLimit).clamp(0.0, 1.0)
        : 0.0;

    final accent = theme.colorScheme.primary;
    return Theme(
      data: theme.copyWith(
        cardTheme: CardThemeData(
          elevation: 2,
          margin: const EdgeInsets.symmetric(vertical: 5),
          color: Color.lerp(theme.colorScheme.surface, accent, 0.065),
          shadowColor: accent.withValues(alpha: 0.14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: accent.withValues(alpha: 0.25)),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: accent.withValues(alpha: 0.095),
          shape: StadiumBorder(side: BorderSide(color: accent.withValues(alpha: 0.28))),
          labelStyle: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
            shape: const StadiumBorder(),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            side: BorderSide(color: accent.withValues(alpha: 0.42)),
            shape: const StadiumBorder(),
          ),
        ),
      ),
      child: ListView(
        key: const ValueKey('admin-license-devices-page'),
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 104),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'License & Devices',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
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

        // 1. Subscription & Plan Summary
        if (policy.canUse(AdminFunctionKeys.licenseDevicesPlanSummary)) ...[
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
                      width: 58, height: 58,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(colors: [
                          accent.withValues(alpha: 0.26),
                          accent.withValues(alpha: 0.07),
                        ]),
                        border: Border.all(color: accent.withValues(alpha: 0.26)),
                      ),
                      child: Icon(Icons.workspace_premium_rounded, color: accent, size: 32),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Plan: ${plan?['name'] ?? plan?['plan_name'] ?? plan?['code'] ?? 'Not synced'}',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 5),
                        Text('Current subscription',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          )),
                      ],
                    )),
                  ],
                ),
                const SizedBox(height: 10),
                Builder(
                  builder: (context) {
                    final rawExp =
                        (plan?['expires_at'] ?? plan?['valid_until'])?.toString();
                    var prettyExp = rawExp ?? 'Managed centrally';
                    if (rawExp != null) {
                      final parsed = DateTime.tryParse(rawExp)?.toLocal();
                      if (parsed != null) {
                        const months = [
                          'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                          'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
                        ];
                        prettyExp =
                            '${parsed.day.toString().padLeft(2, '0')} ${months[parsed.month - 1]} ${parsed.year}';
                      }
                    }
                    final statusStr = '${plan?['status'] ?? 'ACTIVE'}';
                    return Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Status: $statusStr',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.green.shade700,
                            ),
                          ),
                        ),
                        Text(
                          'Expires: $prettyExp',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (limits != null && limits.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final e in limits.entries)
                        Chip(
                          label: Text(
                            '${e.key}: ${e.value}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ],

        // 2. Dynamic Device Quota + Owner Device Management Actions
        if (policy.canUse(AdminFunctionKeys.licenseDevicesDeviceQuota)) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 45, height: 45,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.layers_outlined, color: accent),
                    ),
                    const SizedBox(width: 11),
                    Expanded(child: Text('Dynamic Device Quota & Owner Controls',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                  ],
                ),
                const SizedBox(height: 9),
                Chip(
                  avatar: Icon(Icons.groups_2_outlined, color: accent, size: 18),
                  label: Text(
                    deviceLimit == null
                        ? '$activeCount active (limit not synced)'
                        : '$activeCount active + $pendingEnroll pending / $deviceLimit max',
                    style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: quotaRatio, minHeight: 8,
                    backgroundColor: accent.withValues(alpha: 0.13),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Owner Policy: ${actor.ownerPolicyMode == 'multiple' ? 'Multiple Owner Devices' : 'Single Owner Device (Default)'}\n'
                  '${actor.ownerDeviceReason}',
                  style: theme.textTheme.bodySmall,
                ),
                if (quotaFull && deviceLimit != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Device limit reached for current plan ($usedTotal/$deviceLimit). '
                    'Upgrade your plan or revoke an unused device to add another.',
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (policy.canUse(
                  AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
                  write: true,
                  requireOwnerDevice: true,
                )) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (actor.isOwnerDevice && !quotaFull)
                        ? () => _openPrepareStaffDeviceDialog(users, modules)
                        : null,
                    icon: const Icon(Icons.add_to_queue_outlined),
                    label: const Text('Prepare Staff Device'),
                  ),
                ),
                const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (policy.canUse(
                      AdminFunctionKeys.licenseDevicesDeviceReassignmentRequest,
                      write: true,
                      requireOwnerDevice: true,
                    ))
                      OutlinedButton.icon(
                        onPressed: actor.isOwnerDevice
                            ? _openLicenseRotationDialog
                            : null,
                        icon: const Icon(Icons.vpn_key_outlined, size: 18),
                        label: const Text('Request License Rotation'),
                      ),
                    if (widget.onRequestRecovery != null)
                      OutlinedButton.icon(
                        onPressed: widget.onRequestRecovery,
                        icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
                        label: const Text('Central Recovery'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        ],

        // 3. Authorized Device List & User Mapping
        if (policy.canUse(AdminFunctionKeys.licenseDevicesDeviceList)) ...[
        Row(children: [
          Icon(Icons.account_tree_outlined, color: accent, size: 23),
          const SizedBox(width: 9),
          Expanded(child: Text('Authorized Branch Devices',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 8),
        if (devices.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.devices_outlined),
              title: Text('No synced devices found'),
              subtitle: Text('Run System Sync to refresh branch devices.'),
            ),
          )
        else
          for (final d in devices)
            Builder(
              builder: (context) {
                final dId = d['device_id'] as int?;
                final isSelf = dId != null && dId == currentDeviceId;
                final assignedId = d['assigned_user_id'] as int?;
                final assignedLabel = assignedId == null
                    ? 'Unassigned'
                    : (userNames[assignedId] ?? 'User #$assignedId');
                final showMapping = policy.canUse(
                  AdminFunctionKeys.licenseDevicesDeviceUserMapping,
                );
                return Card(
                  color: isSelf
                      ? Color.lerp(theme.colorScheme.surface, accent, 0.14)
                      : null,
                  shape: isSelf
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: accent.withValues(alpha: 0.65), width: 1.3,
                          ),
                        )
                      : null,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8,
                    ),
                    leading: Container(
                      width: 45, height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: accent.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        (d['platform']?.toString().toLowerCase() == 'windows')
                            ? Icons.desktop_windows_outlined
                            : Icons.smartphone_outlined,
                        color: isSelf ? accent : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    title: Text(
                      '${d['device_label'] ?? 'Device #$dId'}'
                      '${isSelf ? ' (This Device)' : ''}',
                    ),
                    subtitle: Text(
                      showMapping
                          ? 'Platform: ${d['platform']} · Status: ${d['status']}\n'
                              'Assigned Staff: $assignedLabel'
                          : 'Platform: ${d['platform']} · Status: ${d['status']}',
                    ),
                    isThreeLine: showMapping,
                    trailing: actor.isOwnerDevice &&
                            policy.canUse(
                              AdminFunctionKeys
                                  .licenseDevicesDeviceReassignmentRequest,
                              write: true,
                              requireOwnerDevice: true,
                            ) &&
                            !isSelf &&
                            dId != null &&
                            !actor.authorizedOwnerDeviceIds.contains(dId)
                        ? Wrap(
                            spacing: 4,
                            children: [
                              TextButton(
                                onPressed: () => _openReassignDialog(d, users),
                                child: const Text('Reassign'),
                              ),
                              TextButton(
                                onPressed: () => _openRevokeDialog(d),
                                child: Text(
                                  'Revoke',
                                  style: TextStyle(
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Chip(
                            label: Text(
                              dId != null && dId == actor.primaryOwnerDeviceId
                                  ? 'PRIMARY OWNER'
                                  : (dId != null &&
                                          actor.authorizedOwnerDeviceIds
                                              .contains(dId)
                                      ? 'AUTHORIZED OWNER'
                                      : '${d['status']}'),
                              style: const TextStyle(fontSize: 10),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                  ),
                );
              },
            ),
        const SizedBox(height: 16),
        ],

        // 4. Activation & Signed Write Lease Health
        if (policy.canUse(AdminFunctionKeys.licenseDevicesActivationHealth)) ...[
        Row(children: [
          Icon(Icons.verified_user_outlined, color: accent, size: 23),
          const SizedBox(width: 9),
          Expanded(child: Text('Activation & Lease Health',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: Icon(
              actor.leaseValid ? Icons.verified_outlined : Icons.info_outline,
              color: actor.leaseValid ? Colors.green[700] : null,
            ),
            title: Text(
              'Device #$currentDeviceId · ${actor.leaseValid ? 'Signed Lease Active' : 'Lease Pending Hosting Sync'}',
            ),
            subtitle: Text(
              'Tenant: ${widget.database?.tenantUid ?? '-'}\n'
              'Branch: ${widget.database?.branchUid ?? '-'}\n'
              'Key ID: ${actor.leaseKeyId ?? 'none'} · Policy Rev: ${actor.leasePolicyRevision ?? '-'}',
            ),
            isThreeLine: true,
          ),
        ),
        ],

        if (pendingRequests.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Pending Owner Device Requests',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final req in pendingRequests)
            Card(
              child: ListTile(
                leading: const Icon(Icons.hourglass_top_outlined),
                title: Text('${req['action_code']} · ${req['source_uid']}'),
                subtitle: Text(
                  'Status: ${req['state']} (Awaiting Hosting Owner API sync)',
                ),
                trailing: actor.isOwnerDevice
                    ? TextButton(
                        onPressed: () async {
                          try {
                            await _service!.cancelPendingWorkItem(
                              req['record_uid'].toString(),
                              'Cancelled by Owner',
                            );
                            await _load();
                          } catch (e) {
                            if (mounted) setState(() => _error = e.toString());
                          }
                        },
                        child: const Text('Cancel'),
                      )
                    : null,
              ),
            ),
        ],
      ],
      ),
    );
  }
}
