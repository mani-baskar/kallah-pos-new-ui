import 'package:flutter/material.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/sync/infrastructure/infrastructure_engine.dart';
import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'data_import_service.dart';

/// Administration overview: real local status summary, attention cards, and
/// permission-filtered shortcuts. Never displays fabricated metrics.
class OverviewPage extends StatefulWidget {
  const OverviewPage({
    super.key,
    required this.sections,
    required this.onOpenSection,
    this.database,
    this.controller,
    this.notices = const <SystemNotice>[],
    this.appVersion,
  });

  final List<UiItem<void>> sections;
  final ValueChanged<String> onOpenSection;
  final AppDatabase? database;
  final ControllingEngine? controller;
  final List<SystemNotice> notices;
  final String? appVersion;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  Map<String, Object?>? _snapshot;
  bool _loading = false;
  String? _error;

  AdministrationService? get _service =>
      widget.database == null ? null : AdministrationService(widget.database!);

  @override
  void initState() {
    super.initState();
    if (_service?.isActivated == true) _load();
  }

  @override
  void didUpdateWidget(covariant OverviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.database != widget.database ||
        oldWidget.notices != widget.notices ||
        oldWidget.appVersion != widget.appVersion) {
      _load();
    }
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null || !service.isActivated) {
      if (mounted) {
        setState(() {
          _snapshot = null;
          _loading = false;
          _error = null;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await service.loadOverviewSnapshot(
        controller: widget.controller,
        notices: widget.notices,
        appVersion: widget.appVersion,
      );
      if (!mounted) return;
      setState(() {
        _snapshot = data;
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

  bool _hasSection(String id) => widget.sections.any((s) => s.id == id);

  String _formatTime(DateTime? dt) {
    if (dt == null) return 'Not yet synced';
    final l = dt.toLocal();
    final hh = l.hour.toString().padLeft(2, '0');
    final mm = l.minute.toString().padLeft(2, '0');
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} $hh:$mm';
  }


  // Overview presentation only. Live data, permissions, refresh, and
  // navigation callbacks are supplied by the unchanged state above.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snap = _snapshot;
    final activated = snap?['activated'] == true;
    final policy = snap?['policy'] as AdminPolicySnapshot?;
    final primary = theme.colorScheme.primary;

    return ListView(
      key: const ValueKey('admin-overview-page'),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 104),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Administration Overview',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    activated
                        ? 'Live branch posture, sync alerts, license status, and quick access.'
                        : 'Open an administration area below. Live local metrics appear after device activation.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            if (activated) ...[
              const SizedBox(width: 10),
              Material(
                color: primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                child: IconButton(
                  tooltip: 'Refresh overview',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                  color: primary,
                ),
              ),
            ],
          ],
        ),
        if (_loading) ...[
          const SizedBox(height: 14),
          const LinearProgressIndicator(),
        ],
        if (_error != null) ...[
          const SizedBox(height: 14),
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(
                Icons.error_outline,
                color: theme.colorScheme.onErrorContainer,
              ),
              title: Text(
                'Unable to load overview summary',
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
              subtitle: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ),
        ],
        if (activated && snap != null && policy != null) ...[
          const SizedBox(height: 20),
          if (policy.canUse(AdminFunctionKeys.overviewOpen) &&
              policy.canUse(AdminFunctionKeys.overviewSystemStatusSummary))
            _buildSystemStatusCard(theme, snap, policy),
          const SizedBox(height: 14),
          if (policy.canUse(AdminFunctionKeys.overviewOpen))
            _buildAttentionCards(theme, snap, policy),
        ],
        if (policy == null ||
            policy.canUse(AdminFunctionKeys.overviewPermissionFilteredShortcuts)) ...[
          const SizedBox(height: 28),
          Row(
            children: [
              Icon(Icons.grid_view_rounded, color: primary, size: 23),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Administration Areas',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Manage data, access, licences, sync and system health.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 900
                  ? 3
                  : constraints.maxWidth >= 360
                      ? 2
                      : 1;
              const gap = 12.0;
              final width =
                  (constraints.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final section in widget.sections)
                    SizedBox(
                      width: width,
                      child: _buildAreaCard(theme, section),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  // A surface tint follows the selected app theme, including dark themes.
  Widget _softPanel(
    ThemeData theme, {
    required Widget child,
    Color? accent,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
    double radius = 22,
  }) {
    final surface = theme.colorScheme.surface;
    final tint = accent ?? theme.colorScheme.primary;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(surface, tint, 0.085)!,
            Color.lerp(surface, tint, 0.035)!,
          ],
        ),
        border: Border.all(
          color: tint.withValues(alpha: 0.13),
        ),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.065),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildSystemStatusCard(
    ThemeData theme,
    Map<String, Object?> snap,
    AdminPolicySnapshot policy,
  ) {
    final readiness =
        snap['readiness'] as ApiReadiness? ?? ApiReadiness.unknown;
    final actor = policy.actor;
    final roleLabel = (actor.verified ? actor.roleCode : null) ?? 'Unverified';
    final syncTime = _formatTime(snap['last_system_sync'] as DateTime?);
    final primary = theme.colorScheme.primary;
    final branchName =
        '${snap['tenant_name'] ?? 'Business'} — ${snap['branch_name'] ?? 'Branch'} (${snap['branch_code'] ?? '-'})';

    return _softPanel(
      theme,
      padding: EdgeInsets.zero,
      radius: 24,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Stack(
          children: [
            Positioned(
              top: -80,
              right: -72,
              child: IgnorePointer(
                child: Container(
                  width: 260,
                  height: 170,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(100),
                    gradient: LinearGradient(
                      colors: [
                        primary.withValues(alpha: 0.22),
                        primary.withValues(alpha: 0.025),
                      ],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 15,
              right: 15,
              child: IgnorePointer(
                child: Icon(
                  Icons.storefront_outlined,
                  size: 83,
                  color: primary.withValues(alpha: 0.07),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 55,
                        height: 55,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              primary.withValues(alpha: 0.19),
                              primary.withValues(alpha: 0.06),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: primary.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Icon(Icons.storefront_rounded,
                            color: primary, size: 32),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              branchName,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                height: 1.24,
                              ),
                            ),
                            const SizedBox(height: 9),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.11),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11, vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.person_outline,
                                        size: 15, color: primary),
                                    const SizedBox(width: 5),
                                    Text(
                                      actor.isOwnerDevice
                                          ? 'OWNER DEVICE'
                                          : roleLabel,
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        color: primary,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 17),
                  Divider(color: primary.withValues(alpha: 0.16), height: 1),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 330 ? 2 : 1;
                      const gap = 13.0;
                      final width =
                          (constraints.maxWidth - (columns - 1) * gap) /
                              columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: 16,
                        children: [
                          SizedBox(
                            width: width,
                            child: _heroMetric(
                              theme,
                              Icons.smartphone_outlined,
                              'Device',
                              '${snap['device_label'] ?? 'Unknown'} (${snap['device_platform'] ?? '-'})',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _heroMetric(
                              theme,
                              Icons.person_outline_rounded,
                              'Signed-in Actor',
                              actor.verified
                                  ? '${actor.displayName} ($roleLabel)'
                                  : 'Pending sync',
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 17),
                  Divider(color: primary.withValues(alpha: 0.16), height: 1),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 680
                          ? 3
                          : constraints.maxWidth >= 330
                              ? 2
                              : 1;
                      const gap = 13.0;
                      final width =
                          (constraints.maxWidth - (columns - 1) * gap) /
                              columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: 16,
                        children: [
                          SizedBox(
                            width: width,
                            child: _heroMetric(
                              theme, Icons.dns_outlined,
                              'Hosting Readiness',
                              readiness.name.toUpperCase(),
                              highlightReady: readiness == ApiReadiness.ready,
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _heroMetric(
                              theme, Icons.schedule_outlined,
                              'Last System Sync', syncTime,
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _heroMetric(
                              theme, Icons.layers_outlined,
                              'App / Schema',
                              'v${snap['app_version']} · DB v${snap['schema_version']}',
                            ),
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
    );
  }

  Widget _heroMetric(
    ThemeData theme,
    IconData icon,
    String label,
    String value, {
    bool highlightReady = false,
  }) {
    final primary = theme.colorScheme.primary;
    final goodColor = Colors.green.shade700;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: primary.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 18, color: primary),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              if (highlightReady)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, size: 14, color: goodColor),
                      const SizedBox(width: 5),
                      Text(
                        value,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: goodColor,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAttentionCards(
    ThemeData theme,
    Map<String, Object?> snap,
    AdminPolicySnapshot policy,
  ) {
    // Preserve the existing dynamic local snapshot and authorization logic.
    final pendingQueue = (snap['pending_queue'] as int?) ?? 0;
    final failedQueue = (snap['failed_queue'] as int?) ?? 0;
    final pendingCommands = (snap['pending_commands'] as int?) ?? 0;
    final conflicts = (snap['conflict_commands'] as int?) ?? 0;
    final pendingApprovals = (snap['pending_approvals'] as int?) ?? 0;
    final syncNeedsAttention =
        failedQueue > 0 ||
        conflicts > 0 ||
        pendingQueue > 0 ||
        pendingCommands > 0;

    final plan = snap['plan'] as Map<String, Object?>?;
    final planName =
        (plan?['name'] ?? plan?['plan_name'] ?? plan?['code'] ?? 'Synced Plan')
            .toString();
    final activeDevices = (snap['active_device_count'] as int?) ?? 0;
    final deviceLimit = snap['device_limit'] as int?;
    final notices = (snap['notices'] as List<SystemNotice>?) ?? const [];
    final licenseNotices = notices
        .where(
          (n) => n.kind == 'license_renewal' || n.kind == 'license_extended',
        )
        .toList();
    final deviceQuotaFull = deviceLimit != null && activeDevices >= deviceLimit;

    final cards = <Widget>[
      if (policy.canUse(AdminFunctionKeys.overviewSyncAttention))
        _attentionTile(
          theme,
          icon: syncNeedsAttention
              ? Icons.sync_problem_outlined
              : Icons.cloud_done_outlined,
          title: 'Sync Attention',
          details: [
            'Queue pending: $pendingQueue',
            'Failed: $failedQueue',
            'Replica commands pending: $pendingCommands',
            'Conflicts: $conflicts',
            'Pending Hosting work requests: $pendingApprovals',
          ],
          accent: (failedQueue > 0 || conflicts > 0)
              ? theme.colorScheme.error
              : theme.colorScheme.primary,
          onTap: _hasSection('backup_sync')
              ? () => widget.onOpenSection('backup_sync')
              : null,
        ),
      if (policy.canUse(AdminFunctionKeys.overviewLicenseAttention))
        _attentionTile(
          theme,
          icon: deviceQuotaFull || licenseNotices.isNotEmpty
              ? Icons.warning_amber_rounded
              : Icons.workspace_premium_outlined,
          title: 'License & Device Quota',
          details: [
            'Plan: $planName',
            'Devices: $activeDevices / ${deviceLimit ?? 'Not synced'}',
            licenseNotices.isNotEmpty
                ? licenseNotices.first.title
                : 'No urgent license alerts.',
          ],
          accent: deviceQuotaFull || licenseNotices.isNotEmpty
              ? theme.colorScheme.error
              : Colors.orange.shade800,
          onTap: _hasSection('license_devices')
              ? () => widget.onOpenSection('license_devices')
              : null,
        ),
      // Informational shortcut only: no fabricated security health status.
      if (_hasSection('access_security'))
        _attentionTile(
          theme,
          icon: Icons.shield_outlined,
          title: 'Access & Security',
          details: const [
            'Review permissions, security',
            'and audit logs',
          ],
          accent: theme.colorScheme.primary,
          onTap: () => widget.onOpenSection('access_security'),
        ),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 800
            ? 3
            : constraints.maxWidth >= 360
                ? 2
                : 1;
        const gap = 12.0;
        final width =
            (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < cards.length; i++)
              SizedBox(
                width: (columns == 2 &&
                        cards.length.isOdd &&
                        i == cards.length - 1)
                    ? constraints.maxWidth
                    : width,
                child: cards[i],
              ),
          ],
        );
      },
    );
  }

  Widget _attentionTile(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required List<String> details,
    required Color accent,
    required VoidCallback? onTap,
  }) {
    return _softPanel(
      theme,
      accent: accent,
      radius: 20,
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            constraints: const BoxConstraints(minHeight: 190),
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        gradient: LinearGradient(
                          colors: [
                            accent.withValues(alpha: 0.20),
                            accent.withValues(alpha: 0.075),
                          ],
                        ),
                      ),
                      child: Icon(icon, size: 24, color: accent),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.17,
                        ),
                      ),
                    ),
                    if (onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: accent,
                      ),
                  ],
                ),
                const SizedBox(height: 13),
                for (final detail in details) ...[
                  Builder(
                    builder: (context) {
                      final colon = detail.lastIndexOf(': ');
                      // Existing local snapshot numbers are styled only;
                      // the underlying count values remain unchanged.
                      final hasCount = colon > 0 &&
                          RegExp(r'^[0-9]+$')
                              .hasMatch(detail.substring(colon + 2));
                      if (!hasCount) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text(
                            detail,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.25,
                            ),
                          ),
                        );
                      }
                      final count = detail.substring(colon + 2);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                detail.substring(0, colon),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (count == '0'
                                        ? Colors.green
                                        : theme.colorScheme.error)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                count,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: count == '0'
                                      ? Colors.green.shade700
                                      : theme.colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAreaCard(ThemeData theme, UiItem<void> section) {
    final primary = theme.colorScheme.primary;
    return _softPanel(
      theme,
      padding: EdgeInsets.zero,
      radius: 19,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('admin-overview-open-${section.id}'),
          borderRadius: BorderRadius.circular(19),
          onTap: () => widget.onOpenSection(section.id),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 245;
              final iconBox = Container(
                width: compact ? 42 : 48,
                height: compact ? 42 : 48,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.105),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  section.icon,
                  color: primary,
                  size: compact ? 24 : 26,
                ),
              );
              final arrow = Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
                size: 20,
              );
              final label = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    section.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    section.subtitle ?? '',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.25,
                    ),
                  ),
                ],
              );
              return Container(
                constraints: const BoxConstraints(minHeight: 132),
                padding: const EdgeInsets.all(14),
                child: compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                            children: [iconBox, arrow],
                          ),
                          const SizedBox(height: 12),
                          label,
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          iconBox,
                          const SizedBox(width: 12),
                          Expanded(child: label),
                          const SizedBox(width: 3),
                          arrow,
                        ],
                      ),
              );
            },
          ),
        ),
      ),
    );
  }
}
