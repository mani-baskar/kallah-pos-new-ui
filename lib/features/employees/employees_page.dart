import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'employees_service.dart';

class EmployeesPage extends StatefulWidget {
  const EmployeesPage({super.key, required this.database, this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage> {
  late final EmployeesService _service = EmployeesService(
    widget.database,
    controller: widget.controller,
  );
  late Future<EmployeesSnapshot> _snapshot = _service.load();
  String _selectedId = 'overview';
  StreamSubscription<void>? _sub;

  static const _tabs = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', icon: Icons.dashboard_outlined),
    UiItem(id: 'staff', title: 'Staff', icon: Icons.people_outline),
    UiItem(
      id: 'attendance',
      title: 'Attendance',
      icon: Icons.access_time_outlined,
    ),
    UiItem(id: 'leave', title: 'Leave', icon: Icons.event_outlined),
    UiItem(id: 'payroll', title: 'Payroll', icon: Icons.payments_outlined),
    UiItem(
      id: 'incentives',
      title: 'Incentives',
      icon: Icons.emoji_events_outlined,
    ),
    UiItem(id: 'documents', title: 'Documents', icon: Icons.folder_shared_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _sub = AppDataProvider.shared.catalogChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _snapshot = _service.load();
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  List<UiItem<void>> _visibleTabs(ModulePolicySnapshot p) => [
    if (p.canAny([
      EmployeesFunctionKeys.branchStaffCount,
      EmployeesFunctionKeys.staffingAvailability,
      EmployeesFunctionKeys.presentAbsentToday,
      EmployeesFunctionKeys.onDutyNow,
      EmployeesFunctionKeys.attendanceAttention,
      EmployeesFunctionKeys.pendingLeaveRequests,
      EmployeesFunctionKeys.payrollReadiness,
      EmployeesFunctionKeys.incentiveSnapshot,
    ]))
      _tabs[0],
    if (p.canAny([
      EmployeesFunctionKeys.employeeProfileView,
      EmployeesFunctionKeys.employeeProfileCreate,
      EmployeesFunctionKeys.employeeProfileDeactivate,
      EmployeesFunctionKeys.assignmentRoleBadge,
    ]))
      _tabs[1],
    if (p.canAny([
      EmployeesFunctionKeys.todayAttendanceBoard,
      EmployeesFunctionKeys.clockIn,
      EmployeesFunctionKeys.qrPinAttendance,
      EmployeesFunctionKeys.attendancePeriodSummary,
    ]))
      _tabs[2],
    if (p.canAny([
      EmployeesFunctionKeys.leaveBalance,
      EmployeesFunctionKeys.leaveApproval,
      EmployeesFunctionKeys.leaveAccrual,
    ]))
      _tabs[3],
    if (p.isSupervisor &&
        p.canAny([
          EmployeesFunctionKeys.salaryStructureEdit,
          EmployeesFunctionKeys.payrollDraftPreview,
          EmployeesFunctionKeys.salaryAdvanceRequest,
          EmployeesFunctionKeys.payrollFinalizeLock,
          EmployeesFunctionKeys.payrollPaymentStatus,
          EmployeesFunctionKeys.bonusApproval,
        ]))
      _tabs[4],
    if (p.canAny([
      EmployeesFunctionKeys.commissionCalculation,
      EmployeesFunctionKeys.salesAttributionReview,
      EmployeesFunctionKeys.targetAchievement,
      EmployeesFunctionKeys.bonusApproval,
      EmployeesFunctionKeys.returnCommissionAdjustment,
    ]))
      _tabs[5],
    if (p.canAny([
      EmployeesFunctionKeys.documentIndex,
      EmployeesFunctionKeys.employmentTimeline,
      EmployeesFunctionKeys.offboardingChecklist,
      EmployeesFunctionKeys.exitClearanceStatus,
      EmployeesFunctionKeys.fullFinalSettlement,
    ]))
      _tabs[6],
  ];

  List<Map<String, Object?>> _eligibleUsers(
    ModulePolicySnapshot p,
    List<Map<String, Object?>> users,
  ) => p.isSupervisor
      ? users
      : users.where((u) => u['user_id'] == p.actorUserId).toList();

  Future<void> _punch(String staffUid, String kind) async {
    try {
      await _service.recordPunch(staffUid: staffUid, punchKind: kind);
      _refresh();
      _snack(kind == 'IN' ? 'Clocked in.' : 'Clocked out.');
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _openQrPinDialog(
    ModulePolicySnapshot p,
    List<Map<String, Object?>> users,
  ) async {
    final eligible = _eligibleUsers(p, users);
    if (eligible.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _QrPinPunchDialog(users: eligible, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('QR / PIN attendance recorded.');
    }
  }

  Future<void> _openProfileDialog(
    Map<String, Object?> user,
    Map<String, Object?>? profile,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _StaffProfileDialog(
        user: user,
        profile: profile,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Staff profile saved.');
    }
  }

  Future<void> _openDeactivateDialog(
    Map<String, Object?> user,
    bool currentlyActive,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _DeactivateStaffDialog(
        staffUid: '${user['user_uid']}',
        staffName: '${user['full_name']}',
        targetActive: !currentlyActive,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(
        currentlyActive ? 'Staff profile deactivated.' : 'Staff profile reactivated.',
      );
    }
  }

  Future<void> _openStaffSheet(
    EmployeesSnapshot data,
    Map<String, Object?> user,
  ) async {
    final p = data.policy;
    final uid = '${user['user_uid']}';
    final profile = data.profilesByUid[uid];
    final isActive =
        profile == null || '${profile['employment_state']}' != 'INACTIVE';
    final displayName =
        (profile?['display_name'] as String?)?.trim().isNotEmpty == true
        ? '${profile!['display_name']}'
        : '${user['full_name']}';
    final phone = '${profile?['phone'] ?? ''}';
    final empType = '${profile?['employment_type'] ?? 'FULL_TIME'}';
    final roleCode = '${user['role_code'] ?? 'employee'}'.toUpperCase();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  EntityImageAvatar(entityKind: 'employee', label: displayName),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                        Text(
                          '$uid · ${isActive ? 'ACTIVE' : 'INACTIVE'}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (p.can(EmployeesFunctionKeys.assignmentRoleBadge))
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _StatusChip(label: roleCode, color: Colors.indigo),
                    _StatusChip(label: empType, color: Colors.teal),
                    _StatusChip(
                      label: isActive ? 'ACTIVE' : 'INACTIVE',
                      color: isActive ? Colors.green : Colors.red,
                    ),
                  ],
                ),
              if (phone.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Phone: $phone'),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (p.isSupervisor &&
                      p.can(EmployeesFunctionKeys.employeeProfileCreate))
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openProfileDialog(user, profile);
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit Profile'),
                    ),
                  if (p.isSupervisor &&
                      p.can(EmployeesFunctionKeys.employeeProfileDeactivate))
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openDeactivateDialog(user, isActive);
                      },
                      icon: Icon(
                        isActive
                            ? Icons.person_off_outlined
                            : Icons.person_add_alt_1_outlined,
                      ),
                      label: Text(isActive ? 'Deactivate' : 'Reactivate'),
                    ),
                  if (p.can(EmployeesFunctionKeys.clockIn) &&
                      (p.isSupervisor || user['user_id'] == p.actorUserId))
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _punch(uid, 'IN');
                      },
                      icon: const Icon(Icons.login),
                      label: const Text('Clock In'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLeaveDialog(
    ModulePolicySnapshot p,
    List<Map<String, Object?>> users,
  ) async {
    final eligible = _eligibleUsers(p, users);
    if (eligible.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LeaveDialog(users: eligible, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Leave request submitted.');
    }
  }

  Future<void> _openAccrualDialog(List<Map<String, Object?>> users) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _LeaveAccrualDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Leave accrual credited.');
    }
  }

  Future<void> _openReviewLeaveDialog(
    Map<String, Object?> leave,
    bool approve,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReviewLeaveDialog(
        leaveUid: '${leave['record_uid']}',
        approve: approve,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(approve ? 'Leave approved.' : 'Leave rejected.');
    }
  }

  Future<void> _openSalaryDialog(
    ModulePolicySnapshot p,
    List<Map<String, Object?>> users, {
    String? initialKind,
  }) async {
    if (users.isEmpty) return;
    final allowedKinds = <String>[
      if (p.can(EmployeesFunctionKeys.salaryStructureEdit)) 'SALARY',
      if (p.can(EmployeesFunctionKeys.bonusApproval)) 'INCENTIVE',
      if (p.can(EmployeesFunctionKeys.salaryAdvanceRequest)) 'ADVANCE',
    ];
    if (allowedKinds.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SalaryDialog(
        users: users,
        allowedKinds: allowedKinds,
        initialKind:
            initialKind != null && allowedKinds.contains(initialKind)
            ? initialKind
            : allowedKinds.first,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Payroll component saved.');
    }
  }

  Future<void> _openFinalizePayDialog(
    ModulePolicySnapshot p,
    Map<String, Object?> line,
  ) async {
    final isSelfDraft = '${line['requested_by'] ?? ''}' == '${p.actorUserId}';
    final isOwner = p.actorRoleCode.toUpperCase() == 'OWNER';
    final allowOwnerOverride = isSelfDraft && isOwner;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _FinalizePayrollDialog(
        line: line,
        allowOwnerOverride: allowOwnerOverride,
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack(
        allowOwnerOverride
            ? 'Payroll finalized (Owner Override).'
            : 'Payroll component finalized.',
      );
    }
  }

  Future<void> _openMarkPaidDialog(Map<String, Object?> line) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _MarkPayrollPaidDialog(
        payLineUid: '${line['record_uid']}',
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Payroll marked PAID.');
    }
  }

  Future<void> _openCommissionDialog(List<Map<String, Object?>> users) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CommissionDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Commission calculated.');
    }
  }

  Future<void> _openVerifyAttributionDialog(Map<String, Object?> comm) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _VerifyAttributionDialog(
        commissionUid: '${comm['record_uid']}',
        service: _service,
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Sales attribution verified.');
    }
  }

  Future<void> _openTargetDialog(List<Map<String, Object?>> users) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TargetDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Sales target saved.');
    }
  }

  Future<void> _openReturnAdjustDialog(List<Map<String, Object?>> users) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ReturnAdjustDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Return commission adjustment logged.');
    }
  }

  Future<void> _openDocumentDialog(
    ModulePolicySnapshot p,
    List<Map<String, Object?>> users,
  ) async {
    final eligible = _eligibleUsers(p, users);
    if (eligible.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _DocumentDialog(users: eligible, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Document indexed.');
    }
  }

  Future<void> _openOffboardingDialog(List<Map<String, Object?>> users) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OffboardingDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Offboarding checklist task logged.');
    }
  }

  Future<void> _openExitClearanceDialog(
    List<Map<String, Object?>> users,
  ) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ExitClearanceDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Exit clearance status updated.');
    }
  }

  Future<void> _openFnfDialog(List<Map<String, Object?>> users) async {
    if (users.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _FnfSettlementDialog(users: users, service: _service),
    );
    if (saved == true && mounted) {
      _refresh();
      _snack('Full & final settlement posted.');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<EmployeesSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load workspace: ${result.error}'),
              TextButton(onPressed: _refresh, child: const Text('Retry')),
            ],
          ),
        );
      }
      if (result.connectionState != ConnectionState.done || !result.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = result.requireData;
      final p = data.policy;
      if (p.deviceLocked || !p.moduleEnabled || p.accessError != null) {
        return ModuleBlockedView(policy: p, onRetry: _refresh);
      }
      final visible = _visibleTabs(p);
      if (visible.isEmpty) {
        return const Center(child: Text('No Employees submodules enabled.'));
      }
      final activeId = visible.any((t) => t.id == _selectedId)
          ? _selectedId
          : visible.first.id;
      return LayoutBuilder(
        builder: (context, c) => UiSubModuleNavigation<void>(
          key: const ValueKey('employees-submodules'),
          items: visible,
          style: UiSubModuleStyle.compactPills,
          selectedId: activeId,
          contentHeight: c.maxHeight.isFinite
              ? (c.maxHeight - 56).clamp(1.0, 3000.0).toDouble()
              : 480.0,
          onChanged: (tab) => setState(() => _selectedId = tab.id),
          pageBuilder: (_, tab) => _buildTab(data, tab.id),
        ),
      );
    },
  );

  Widget _buildTab(EmployeesSnapshot data, String id) {
    switch (id) {
      case 'overview':
        return _buildOverviewTab(data);
      case 'staff':
        return _buildStaffTab(data);
      case 'attendance':
        return _buildAttendanceTab(data);
      case 'leave':
        return _buildLeaveTab(data);
      case 'payroll':
        return _buildPayrollTab(data);
      case 'incentives':
        return _buildIncentivesTab(data);
      case 'documents':
        return _buildDocumentsTab(data);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildOverviewTab(EmployeesSnapshot data) {
    final p = data.policy;
    final cs = Theme.of(context).colorScheme;
    final absentToday =
        (data.activeStaffCount - data.presentTodayCount).clamp(0, 9999);
    final kpis = <Widget>[
      if (p.can(EmployeesFunctionKeys.branchStaffCount))
        _KpiTile(
          title: 'Branch Staff',
          value: '${data.staffCount}',
          subtitle: p.branchName,
          icon: Icons.badge_outlined,
          tint: Colors.indigo,
          onTap: () => setState(() => _selectedId = 'staff'),
        ),
      if (p.can(EmployeesFunctionKeys.staffingAvailability))
        _KpiTile(
          title: 'Availability',
          value: '${data.activeStaffCount}/${data.users.length}',
          subtitle: 'Active branch staff',
          icon: Icons.verified_user_outlined,
          tint: Colors.teal,
          onTap: () => setState(() => _selectedId = 'staff'),
        ),
      if (p.can(EmployeesFunctionKeys.presentAbsentToday))
        _KpiTile(
          title: 'Present / Absent',
          value: '${data.presentTodayCount} / $absentToday',
          subtitle: 'Today attendance',
          icon: Icons.how_to_reg_outlined,
          tint: Colors.green,
          onTap: () => setState(() => _selectedId = 'attendance'),
        ),
      if (p.can(EmployeesFunctionKeys.onDutyNow))
        _KpiTile(
          title: 'On Duty Now',
          value: '${data.onDutyNowCount}',
          subtitle: 'Open shifts active',
          icon: Icons.work_history_outlined,
          tint: Colors.blue,
          onTap: () => setState(() => _selectedId = 'attendance'),
        ),
      if (p.can(EmployeesFunctionKeys.attendanceAttention))
        _KpiTile(
          title: 'Attention',
          value: '${data.attentionCount}',
          subtitle: 'Open >12h shifts',
          icon: Icons.warning_amber_outlined,
          tint: data.attentionCount > 0 ? Colors.red : Colors.amber,
          onTap: () => setState(() => _selectedId = 'attendance'),
        ),
      if (p.can(EmployeesFunctionKeys.pendingLeaveRequests))
        _KpiTile(
          title: 'Pending Leaves',
          value: '${data.pendingLeavesCount}',
          subtitle: '${data.leaves.length} total requests',
          icon: Icons.event_busy_outlined,
          tint: Colors.deepOrange,
          onTap: () => setState(() => _selectedId = 'leave'),
        ),
      if (p.isSupervisor && p.can(EmployeesFunctionKeys.payrollReadiness))
        _KpiTile(
          title: 'Payroll Ready',
          value: '${data.finalizedPayCount}/${data.payLines.length}',
          subtitle: 'Finalized / Paid lines',
          icon: Icons.payments_outlined,
          tint: Colors.purple,
          onTap: () => setState(() => _selectedId = 'payroll'),
        ),
      if (p.can(EmployeesFunctionKeys.incentiveSnapshot))
        _KpiTile(
          title: 'Incentives',
          value: ModuleFoundation.rupees(data.totalIncentivesPaise),
          subtitle: 'Net commissions & bonus',
          icon: Icons.emoji_events_outlined,
          tint: Colors.amber.shade800,
          onTap: () => setState(() => _selectedId = 'incentives'),
        ),
    ];

    final selfStaff = _eligibleUsers(p, data.users);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          color: cs.primaryContainer.withValues(alpha: 0.45),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.groups_2_outlined, color: cs.primary, size: 26),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Employees & Workforce',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${p.branchName} · ${p.actorRoleCode.toUpperCase()}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (p.can(EmployeesFunctionKeys.clockIn) &&
                        selfStaff.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () =>
                            _punch('${selfStaff.first['user_uid']}', 'IN'),
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Clock In'),
                      ),
                    if (p.can(EmployeesFunctionKeys.qrPinAttendance) &&
                        selfStaff.isNotEmpty)
                      FilledButton.tonalIcon(
                        onPressed: () => _openQrPinDialog(p, data.users),
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: const Text('QR / PIN'),
                      ),
                    if (p.can(EmployeesFunctionKeys.leaveApproval) &&
                        selfStaff.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _openLeaveDialog(p, data.users),
                        icon: const Icon(Icons.event_outlined, size: 18),
                        label: const Text('Request Leave'),
                      ),
                    if (p.isSupervisor &&
                        p.canAny([
                          EmployeesFunctionKeys.salaryStructureEdit,
                          EmployeesFunctionKeys.bonusApproval,
                          EmployeesFunctionKeys.salaryAdvanceRequest,
                        ]) &&
                        data.users.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _openSalaryDialog(p, data.users),
                        icon: const Icon(Icons.payments_outlined, size: 18),
                        label: const Text('Draft Payroll'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (kpis.isEmpty)
          const Card(
            child: ListTile(
              title: Text('No overview KPI widgets enabled for this role.'),
            ),
          )
        else
          UiOverviewGrid(
            children: kpis,
          ),
      ],
    );
  }

  Widget _buildStaffTab(EmployeesSnapshot data) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Staff Directory (${data.users.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${data.activeStaffCount} active',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (data.users.isEmpty)
          const Card(child: ListTile(title: Text('No staff members visible.')))
        else
          for (final u in data.users) _buildStaffCard(data, u),
      ],
    );
  }

  Widget _buildStaffCard(EmployeesSnapshot data, Map<String, Object?> u) {
    final p = data.policy;
    final uid = '${u['user_uid']}';
    final profile = data.profilesByUid[uid];
    final displayName =
        (profile?['display_name'] as String?)?.trim().isNotEmpty == true
        ? '${profile!['display_name']}'
        : '${u['full_name']}';
    final isActive =
        profile == null || '${profile['employment_state']}' != 'INACTIVE';
    final roleCode = '${u['role_code'] ?? 'employee'}'.toUpperCase();
    final empType = '${profile?['employment_type'] ?? 'FULL_TIME'}';
    final canPunchThis =
        p.can(EmployeesFunctionKeys.clockIn) &&
        (p.isSupervisor || u['user_id'] == p.actorUserId);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: p.can(EmployeesFunctionKeys.employeeProfileView)
            ? () => _openStaffSheet(data, u)
            : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  EntityImageAvatar(entityKind: 'employee', label: displayName),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '$uid${profile?['phone'] != null ? ' · ${profile!['phone']}' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (p.isSupervisor &&
                      p.can(EmployeesFunctionKeys.employeeProfileCreate))
                    IconButton(
                      tooltip: 'Edit Profile',
                      onPressed: () => _openProfileDialog(u, profile),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (p.can(EmployeesFunctionKeys.assignmentRoleBadge)) ...[
                    _StatusChip(label: roleCode, color: Colors.indigo),
                    _StatusChip(label: empType, color: Colors.teal),
                    _StatusChip(
                      label: isActive ? 'ACTIVE' : 'INACTIVE',
                      color: isActive ? Colors.green : Colors.red,
                    ),
                  ],
                  if (canPunchThis) ...[
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _punch(uid, 'IN'),
                      child: const Text('In'),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _punch(uid, 'OUT'),
                      child: const Text('Out'),
                    ),
                  ],
                  if (p.isSupervisor &&
                      p.can(EmployeesFunctionKeys.employeeProfileDeactivate))
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _openDeactivateDialog(u, isActive),
                      child: Text(isActive ? 'Deactivate' : 'Reactivate'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAttendanceTab(EmployeesSnapshot data) {
    final p = data.policy;
    final closedCount = data.punches.where((x) => x['state'] == 'CLOSED').length;
    final hours = (data.totalWorkedMinutes / 60.0).toStringAsFixed(1);
    final eligible = _eligibleUsers(p, data.users);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Attendance & Shifts',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                if (p.can(EmployeesFunctionKeys.clockIn) && eligible.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        _punch('${eligible.first['user_uid']}', 'IN'),
                    icon: const Icon(Icons.login, size: 18),
                    label: const Text('In'),
                  ),
                if (p.can(EmployeesFunctionKeys.clockIn) && eligible.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () =>
                        _punch('${eligible.first['user_uid']}', 'OUT'),
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Out'),
                  ),
                if (p.can(EmployeesFunctionKeys.qrPinAttendance) &&
                    eligible.isNotEmpty)
                  FilledButton.icon(
                    onPressed: () => _openQrPinDialog(p, data.users),
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: const Text('QR / PIN'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (p.can(EmployeesFunctionKeys.attendancePeriodSummary))
          Card(
            elevation: 0,
            color: Colors.blue.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MiniStat(label: 'Punches', value: '${data.punches.length}'),
                  _MiniStat(label: 'On Duty', value: '${data.onDutyNowCount}'),
                  _MiniStat(label: 'Closed', value: '$closedCount'),
                  _MiniStat(label: 'Hours', value: '${hours}h'),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        if (p.can(EmployeesFunctionKeys.todayAttendanceBoard)) ...[
          Text(
            'Attendance Board (${data.punches.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.punches.isEmpty)
            const Card(
              child: ListTile(title: Text('No attendance punches recorded yet.')),
            )
          else
            for (final punch in data.punches)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    punch['method'] == 'QR_PIN'
                        ? Icons.qr_code_2_outlined
                        : Icons.fingerprint_outlined,
                    color: punch['state'] == 'OPEN'
                        ? Colors.green
                        : Colors.blueGrey,
                  ),
                  title: Text(
                    '${data.staffName('${punch['user_uid']}')} · ${punch['method']}',
                  ),
                  subtitle: Text(
                    'In: ${ModuleFoundation.formatDate(ModuleFoundation.number(punch['clock_in_ms']))}'
                    '${punch['clock_out_ms'] != null ? ' → Out: ${ModuleFoundation.formatDate(ModuleFoundation.number(punch['clock_out_ms']))}' : ' · Active shift'}'
                    '${punch['proof_ref'] != null ? ' · Ref: ${punch['proof_ref']}' : ''}',
                  ),
                  trailing: _StatusChip(
                    label: '${punch['state']}',
                    color: punch['state'] == 'OPEN' ? Colors.green : Colors.grey,
                  ),
                ),
              ),
        ],
      ],
    );
  }

  Widget _buildLeaveTab(EmployeesSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Leave Management',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                if (p.isSupervisor &&
                    p.can(EmployeesFunctionKeys.leaveAccrual) &&
                    data.users.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _openAccrualDialog(data.users),
                    icon: const Icon(Icons.add_circle_outline, size: 18),
                    label: const Text('Credit Accrual'),
                  ),
                if (p.can(EmployeesFunctionKeys.leaveApproval) &&
                    data.users.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () => _openLeaveDialog(p, data.users),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Request Leave'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (p.can(EmployeesFunctionKeys.leaveBalance) &&
            data.users.isNotEmpty) ...[
          Text(
            'Leave Balances',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final u in _eligibleUsers(p, data.users))
            Builder(
              builder: (_) {
                final uid = '${u['user_uid']}';
                final balMins = data.leaveBalanceMinutes(uid);
                final balDays = (balMins / 480.0).toStringAsFixed(1);
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: Text('${u['full_name']}'),
                    subtitle: Text('Net balance (${balMins}m)'),
                    trailing: _StatusChip(
                      label: '$balDays days',
                      color: balMins >= 0 ? Colors.teal : Colors.red,
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
        ],
        Text(
          'Leave Requests (${data.leaves.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.leaves.isEmpty)
          const Card(child: ListTile(title: Text('No leave requests yet.')))
        else
          for (final l in data.leaves)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.event_busy_outlined, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${data.staffName('${l['user_uid']}')} · ${l['leave_kind']}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        _StatusChip(
                          label: '${l['state']}',
                          color: l['state'] == 'APPROVED'
                              ? Colors.green
                              : l['state'] == 'REJECTED'
                              ? Colors.red
                              : Colors.orange,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${ModuleFoundation.formatDate(ModuleFoundation.number(l['start_ms']))}'
                      ' · ${(ModuleFoundation.number(l['minutes_delta']) / 480.0).toStringAsFixed(1)}d',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (l['state'] == 'PENDING' &&
                        p.isSupervisor &&
                        p.can(EmployeesFunctionKeys.leaveApproval)) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _openReviewLeaveDialog(l, true),
                            child: const Text('Approve'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openReviewLeaveDialog(l, false),
                            child: const Text('Reject'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildPayrollTab(EmployeesSnapshot data) {
    final p = data.policy;
    var draftTotal = 0;
    var postedTotal = 0;
    var paidTotal = 0;
    for (final pl in data.payLines) {
      final amt = ModuleFoundation.number(pl['amount_paise']);
      if (pl['state'] == 'PAID') {
        paidTotal += amt;
      } else if (pl['state'] == 'POSTED') {
        postedTotal += amt;
      } else {
        draftTotal += amt;
      }
    }

    final canDraftAny =
        p.isSupervisor &&
        p.canAny([
          EmployeesFunctionKeys.salaryStructureEdit,
          EmployeesFunctionKeys.bonusApproval,
          EmployeesFunctionKeys.salaryAdvanceRequest,
        ]);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Salary & Payroll (${data.payLines.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (canDraftAny && data.users.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _openSalaryDialog(p, data.users),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Draft Component'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (p.can(EmployeesFunctionKeys.payrollDraftPreview))
          Card(
            elevation: 0,
            color: Colors.purple.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MiniStat(
                    label: 'Draft',
                    value: ModuleFoundation.rupees(draftTotal),
                  ),
                  _MiniStat(
                    label: 'Finalized',
                    value: ModuleFoundation.rupees(postedTotal),
                  ),
                  _MiniStat(
                    label: 'Paid',
                    value: ModuleFoundation.rupees(paidTotal),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        if (data.payLines.isEmpty)
          const Card(child: ListTile(title: Text('No payroll lines posted yet.')))
        else
          for (final pl in data.payLines) _buildPayLineCard(data, pl),
      ],
    );
  }

  Widget _buildPayLineCard(EmployeesSnapshot data, Map<String, Object?> pl) {
    final p = data.policy;
    final state = '${pl['state']}';
    final isSelfDraft = '${pl['requested_by'] ?? ''}' == '${p.actorUserId}';
    final isOwner = p.actorRoleCode.toUpperCase() == 'OWNER';
    final canFinalize =
        state == 'DRAFT' &&
        p.isSupervisor &&
        p.can(EmployeesFunctionKeys.payrollFinalizeLock) &&
        (!isSelfDraft || isOwner);
    final canMarkPaid =
        (state == 'POSTED' || state == 'REQUESTED') &&
        p.isSupervisor &&
        p.can(EmployeesFunctionKeys.payrollPaymentStatus);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.payments_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${data.staffName('${pl['user_uid']}')} · ${pl['component']} (${pl['period_key']})',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(
                  ModuleFoundation.rupees(
                    ModuleFoundation.number(pl['amount_paise']),
                  ),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _StatusChip(
                  label: state,
                  color: state == 'PAID'
                      ? Colors.green
                      : state == 'POSTED'
                      ? Colors.indigo
                      : Colors.orange,
                ),
                if (pl['paid_ref'] != null && '${pl['paid_ref']}'.isNotEmpty)
                  Text(
                    'Ref: ${pl['paid_ref']}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (canFinalize)
                  FilledButton.tonal(
                    onPressed: () => _openFinalizePayDialog(p, pl),
                    child: Text(
                      isSelfDraft && isOwner ? 'Owner Override' : 'Finalize',
                    ),
                  ),
                if (canMarkPaid)
                  FilledButton(
                    onPressed: () => _openMarkPaidDialog(pl),
                    child: const Text('Mark Paid'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncentivesTab(EmployeesSnapshot data) {
    final p = data.policy;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Incentives & Performance',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (p.isSupervisor && data.users.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.can(EmployeesFunctionKeys.commissionCalculation))
                FilledButton.tonalIcon(
                  onPressed: () => _openCommissionDialog(data.users),
                  icon: const Icon(Icons.percent, size: 18),
                  label: const Text('Commission'),
                ),
              if (p.can(EmployeesFunctionKeys.targetAchievement))
                OutlinedButton.icon(
                  onPressed: () => _openTargetDialog(data.users),
                  icon: const Icon(Icons.track_changes, size: 18),
                  label: const Text('Set Target'),
                ),
              if (p.can(EmployeesFunctionKeys.bonusApproval))
                OutlinedButton.icon(
                  onPressed: () => _openSalaryDialog(
                    p,
                    data.users,
                    initialKind: 'INCENTIVE',
                  ),
                  icon: const Icon(Icons.card_giftcard, size: 18),
                  label: const Text('Award Bonus'),
                ),
              if (p.can(EmployeesFunctionKeys.returnCommissionAdjustment))
                OutlinedButton.icon(
                  onPressed: () => _openReturnAdjustDialog(data.users),
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                  label: const Text('Return Clawback'),
                ),
            ],
          ),
        const SizedBox(height: 12),
        if (p.can(EmployeesFunctionKeys.targetAchievement)) ...[
          Text(
            'Target Achievement (${data.targets.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.targets.isEmpty)
            const Card(child: ListTile(title: Text('No sales targets set yet.')))
          else
            for (final t in data.targets) _buildTargetCard(data, t),
          const SizedBox(height: 12),
        ],
        Text(
          'Commissions & Adjustments (${data.commissions.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (data.commissions.isEmpty)
          const Card(
            child: ListTile(
              title: Text('No commissions or adjustments recorded yet.'),
            ),
          )
        else
          for (final c in data.commissions) _buildCommissionCard(data, c),
      ],
    );
  }

  Widget _buildTargetCard(EmployeesSnapshot data, Map<String, Object?> t) {
    var targetPaise = ModuleFoundation.number(t['charge_paise']);
    var achievedPaise = 0;
    try {
      final decoded = jsonDecode('${t['note'] ?? '{}'}') as Map<String, dynamic>;
      targetPaise = ModuleFoundation.number(decoded['target_paise']);
      achievedPaise = ModuleFoundation.number(decoded['achieved_paise']);
    } catch (_) {}
    final ratio = targetPaise > 0
        ? (achievedPaise / targetPaise).clamp(0.0, 1.0)
        : 0.0;
    final pct = targetPaise > 0 ? ((achievedPaise * 100) ~/ targetPaise) : 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${data.staffName('${t['staff_uid']}')} · ${t['counterparty_ref'] ?? ''}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                _StatusChip(
                  label: '$pct% · ${t['state']}',
                  color: t['state'] == 'ACHIEVED' ? Colors.green : Colors.blue,
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: ratio),
            const SizedBox(height: 4),
            Text(
              '${ModuleFoundation.rupees(achievedPaise)} / ${ModuleFoundation.rupees(targetPaise)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCommissionCard(EmployeesSnapshot data, Map<String, Object?> c) {
    final p = data.policy;
    final isAdj = c['step_kind'] == 'HRM_COMM_ADJUST';
    final amt = ModuleFoundation.number(c['charge_paise']);
    final canVerify =
        !isAdj &&
        c['state'] == 'CALCULATED' &&
        p.isSupervisor &&
        p.can(EmployeesFunctionKeys.salesAttributionReview);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isAdj ? Icons.remove_circle_outline : Icons.monetization_on_outlined,
                  color: isAdj ? Colors.red : Colors.teal,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${c['document_no'] ?? ''} · ${data.staffName('${c['staff_uid']}')}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(
                  '${isAdj ? '-' : '+'}${ModuleFoundation.rupees(amt)}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isAdj ? Colors.red : Colors.teal.shade700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${c['counterparty_ref'] ?? ''} · ${c['note'] ?? ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _StatusChip(
                  label: '${c['state']}',
                  color: c['state'] == 'ATTRIBUTED'
                      ? Colors.green
                      : isAdj
                      ? Colors.red
                      : Colors.amber.shade800,
                ),
                if (canVerify)
                  FilledButton.tonal(
                    onPressed: () => _openVerifyAttributionDialog(c),
                    child: const Text('Verify Attribution'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentsTab(EmployeesSnapshot data) {
    final p = data.policy;
    final timeline = <_TimelineEvent>[];
    if (p.can(EmployeesFunctionKeys.employmentTimeline)) {
      for (final d in data.documents) {
        timeline.add(
          _TimelineEvent(
            ms: ModuleFoundation.number(d['occurred_at_ms']),
            title: 'Document: ${d['counterparty_ref']}',
            subtitle: '${data.staffName('${d['staff_uid']}')} · ${d['note'] ?? ''}',
            icon: Icons.description_outlined,
          ),
        );
      }
      for (final o in data.offboarding) {
        timeline.add(
          _TimelineEvent(
            ms: ModuleFoundation.number(o['occurred_at_ms']),
            title: '${o['counterparty_ref']} (${o['state']})',
            subtitle: '${data.staffName('${o['staff_uid']}')} · ${o['note'] ?? ''}',
            icon: o['step_kind'] == 'HRM_EXIT_CLEARANCE'
                ? Icons.verified_outlined
                : Icons.checklist_outlined,
          ),
        );
      }
      for (final s in data.settlements) {
        timeline.add(
          _TimelineEvent(
            ms: ModuleFoundation.number(s['occurred_at_ms']),
            title:
                'F&F Settlement ${ModuleFoundation.rupees(ModuleFoundation.number(s['charge_paise']))}',
            subtitle:
                '${data.staffName('${s['staff_uid']}')} · ${s['counterparty_ref'] ?? ''}',
            icon: Icons.receipt_long_outlined,
          ),
        );
      }
      for (final l in data.leaves) {
        timeline.add(
          _TimelineEvent(
            ms: ModuleFoundation.number(l['start_ms']),
            title: 'Leave ${l['leave_kind']} (${l['state']})',
            subtitle: data.staffName('${l['user_uid']}'),
            icon: Icons.event_outlined,
          ),
        );
      }
      timeline.sort((a, b) => b.ms.compareTo(a.ms));
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          'Documents & History',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (data.users.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p.can(EmployeesFunctionKeys.documentIndex))
                FilledButton.tonalIcon(
                  onPressed: () => _openDocumentDialog(p, data.users),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Add Document'),
                ),
              if (p.isSupervisor &&
                  p.can(EmployeesFunctionKeys.offboardingChecklist))
                OutlinedButton.icon(
                  onPressed: () => _openOffboardingDialog(data.users),
                  icon: const Icon(Icons.checklist, size: 18),
                  label: const Text('Offboarding'),
                ),
              if (p.isSupervisor &&
                  p.can(EmployeesFunctionKeys.exitClearanceStatus))
                OutlinedButton.icon(
                  onPressed: () => _openExitClearanceDialog(data.users),
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Exit Clearance'),
                ),
              if (p.isSupervisor &&
                  p.can(EmployeesFunctionKeys.fullFinalSettlement))
                OutlinedButton.icon(
                  onPressed: () => _openFnfDialog(data.users),
                  icon: const Icon(Icons.account_balance_outlined, size: 18),
                  label: const Text('F&F Settlement'),
                ),
            ],
          ),
        const SizedBox(height: 12),
        if (p.can(EmployeesFunctionKeys.documentIndex)) ...[
          Text(
            'Indexed Documents (${data.documents.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.documents.isEmpty)
            const Card(child: ListTile(title: Text('No HR documents indexed yet.')))
          else
            for (final d in data.documents)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(
                    '${d['document_no'] ?? ''} · ${d['counterparty_ref']} · ${data.staffName('${d['staff_uid']}')}',
                  ),
                  subtitle: Text('${d['note'] ?? ''}'),
                  trailing: _StatusChip(label: '${d['state']}', color: Colors.teal),
                ),
              ),
          const SizedBox(height: 10),
        ],
        if (p.canAny([
          EmployeesFunctionKeys.offboardingChecklist,
          EmployeesFunctionKeys.exitClearanceStatus,
        ])) ...[
          Text(
            'Offboarding & Exit Clearance (${data.offboarding.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.offboarding.isEmpty)
            const Card(
              child: ListTile(title: Text('No offboarding or clearance entries.')),
            )
          else
            for (final o in data.offboarding)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: Icon(
                    o['step_kind'] == 'HRM_EXIT_CLEARANCE'
                        ? Icons.fact_check_outlined
                        : Icons.checklist_outlined,
                  ),
                  title: Text(
                    '${o['counterparty_ref']} · ${data.staffName('${o['staff_uid']}')}',
                  ),
                  subtitle: Text('${o['note'] ?? o['document_no'] ?? ''}'),
                  trailing: _StatusChip(
                    label: '${o['state']}',
                    color: o['state'] == 'CLEARED' || o['state'] == 'COMPLETED'
                        ? Colors.green
                        : o['state'] == 'HOLD'
                        ? Colors.red
                        : Colors.orange,
                  ),
                ),
              ),
          const SizedBox(height: 10),
        ],
        if (p.can(EmployeesFunctionKeys.fullFinalSettlement)) ...[
          Text(
            'Full & Final Settlements (${data.settlements.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (data.settlements.isEmpty)
            const Card(child: ListTile(title: Text('No F&F settlements posted.')))
          else
            for (final s in data.settlements)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text(
                    '${s['document_no'] ?? ''} · ${data.staffName('${s['staff_uid']}')}',
                  ),
                  subtitle: Text(
                    'Ref: ${s['counterparty_ref'] ?? ''} · ${s['note'] ?? ''}',
                  ),
                  trailing: Text(
                    ModuleFoundation.rupees(
                      ModuleFoundation.number(s['charge_paise']),
                    ),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 10),
        ],
        if (p.can(EmployeesFunctionKeys.employmentTimeline)) ...[
          Text(
            'Employment Timeline (${timeline.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          if (timeline.isEmpty)
            const Card(child: ListTile(title: Text('No timeline activity yet.')))
          else
            for (final ev in timeline.take(25))
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(ev.icon, size: 18),
                  title: Text(ev.title),
                  subtitle: Text(
                    '${ev.subtitle} · ${ModuleFoundation.formatDate(ev.ms)}',
                  ),
                ),
              ),
        ],
      ],
    );
  }
}

class _TimelineEvent {
  const _TimelineEvent({
    required this.ms,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
  final int ms;
  final String title;
  final String subtitle;
  final IconData icon;
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.tint,
    this.onTap,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    elevation: 0,
    color: tint.withValues(alpha: 0.08),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: tint.withValues(alpha: 0.24)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: tint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: tint,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

// ============================================================================
// Dialogs (All StatefulWidget so TextEditingController disposes safely)
// ============================================================================

class _StaffProfileDialog extends StatefulWidget {
  const _StaffProfileDialog({
    required this.user,
    required this.profile,
    required this.service,
  });
  final Map<String, Object?> user;
  final Map<String, Object?>? profile;
  final EmployeesService service;

  @override
  State<_StaffProfileDialog> createState() => _StaffProfileDialogState();
}

class _StaffProfileDialogState extends State<_StaffProfileDialog> {
  late final _name = TextEditingController(
    text:
        (widget.profile?['display_name'] as String?) ??
        '${widget.user['full_name'] ?? ''}',
  );
  late final _phone = TextEditingController(
    text: '${widget.profile?['phone'] ?? ''}',
  );
  late String _empType =
      '${widget.profile?['employment_type'] ?? 'FULL_TIME'}';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit Staff Profile'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Display Name *'),
          ),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone'),
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _empType,
            decoration: const InputDecoration(labelText: 'Employment Type'),
            items: const [
              DropdownMenuItem(value: 'FULL_TIME', child: Text('Full Time')),
              DropdownMenuItem(value: 'PART_TIME', child: Text('Part Time')),
              DropdownMenuItem(value: 'CONTRACT', child: Text('Contract')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _empType = v);
            },
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.saveStaffProfile(
                    staffUid: '${widget.user['user_uid']}',
                    displayName: _name.text,
                    phone: _phone.text,
                    employmentType: _empType,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Save'),
      ),
    ],
  );
}

class _DeactivateStaffDialog extends StatefulWidget {
  const _DeactivateStaffDialog({
    required this.staffUid,
    required this.staffName,
    required this.targetActive,
    required this.service,
  });
  final String staffUid;
  final String staffName;
  final bool targetActive;
  final EmployeesService service;

  @override
  State<_DeactivateStaffDialog> createState() => _DeactivateStaffDialogState();
}

class _DeactivateStaffDialogState extends State<_DeactivateStaffDialog> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.targetActive
          ? 'Reactivate ${widget.staffName}'
          : 'Deactivate ${widget.staffName}',
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Reason *'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.setStaffProfileActive(
                    staffUid: widget.staffUid,
                    active: widget.targetActive,
                    reason: _reason.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: Text(widget.targetActive ? 'Reactivate' : 'Deactivate'),
      ),
    ],
  );
}

class _QrPinPunchDialog extends StatefulWidget {
  const _QrPinPunchDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_QrPinPunchDialog> createState() => _QrPinPunchDialogState();
}

class _QrPinPunchDialogState extends State<_QrPinPunchDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  String _kind = 'IN';
  final _proof = TextEditingController(text: 'PIN-1234');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _proof.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('QR / PIN Kiosk Punch'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Punch Direction'),
            items: const [
              DropdownMenuItem(value: 'IN', child: Text('Clock In')),
              DropdownMenuItem(value: 'OUT', child: Text('Clock Out')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          ),
          TextField(
            controller: _proof,
            decoration: const InputDecoration(labelText: 'QR Token / PIN Ref *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  final ref = ModuleFoundation.requiredNote(
                    _proof.text,
                    label: 'QR/PIN reference',
                    max: 60,
                  );
                  await widget.service.recordPunch(
                    staffUid: _staffUid,
                    punchKind: _kind,
                    method: 'QR_PIN',
                    proofRef: ref,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Record'),
      ),
    ],
  );
}

class _LeaveDialog extends StatefulWidget {
  const _LeaveDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;
  @override
  State<_LeaveDialog> createState() => _LeaveDialogState();
}

class _LeaveDialogState extends State<_LeaveDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  String _kind = 'CASUAL';
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request Leave'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Leave Type'),
            items: const [
              DropdownMenuItem(value: 'CASUAL', child: Text('Casual')),
              DropdownMenuItem(value: 'SICK', child: Text('Sick')),
              DropdownMenuItem(value: 'PAID', child: Text('Paid')),
              DropdownMenuItem(value: 'UNPAID', child: Text('Unpaid')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          ),
          TextField(
            controller: _reason,
            maxLength: 2000,
            decoration: const InputDecoration(labelText: 'Reason *'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.applyLeave(
                    staffUid: _staffUid,
                    leaveKind: _kind,
                    reason: _reason.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Submit'),
      ),
    ],
  );
}

class _LeaveAccrualDialog extends StatefulWidget {
  const _LeaveAccrualDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_LeaveAccrualDialog> createState() => _LeaveAccrualDialogState();
}

class _LeaveAccrualDialogState extends State<_LeaveAccrualDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  String _kind = 'PAID';
  final _days = TextEditingController(text: '2');
  final _note = TextEditingController(text: 'Monthly leave accrual');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _days.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Credit Leave Accrual'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Leave Bucket'),
            items: const [
              DropdownMenuItem(value: 'PAID', child: Text('Paid')),
              DropdownMenuItem(value: 'CASUAL', child: Text('Casual')),
              DropdownMenuItem(value: 'SICK', child: Text('Sick')),
              DropdownMenuItem(value: 'ANNUAL', child: Text('Annual')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          ),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Days (1-60) *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  final days = int.tryParse(_days.text.trim()) ?? 0;
                  await widget.service.accrueLeave(
                    staffUid: _staffUid,
                    leaveKind: _kind,
                    days: days,
                    note: _note.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Credit'),
      ),
    ],
  );
}

class _ReviewLeaveDialog extends StatefulWidget {
  const _ReviewLeaveDialog({
    required this.leaveUid,
    required this.approve,
    required this.service,
  });
  final String leaveUid;
  final bool approve;
  final EmployeesService service;

  @override
  State<_ReviewLeaveDialog> createState() => _ReviewLeaveDialogState();
}

class _ReviewLeaveDialogState extends State<_ReviewLeaveDialog> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.approve ? 'Approve Leave' : 'Reject Leave'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Decision Note *'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.reviewLeaveRequest(
                    leaveUid: widget.leaveUid,
                    approve: widget.approve,
                    reason: _reason.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: Text(widget.approve ? 'Approve' : 'Reject'),
      ),
    ],
  );
}

class _SalaryDialog extends StatefulWidget {
  const _SalaryDialog({
    required this.users,
    required this.allowedKinds,
    required this.initialKind,
    required this.service,
  });
  final List<Map<String, Object?>> users;
  final List<String> allowedKinds;
  final String initialKind;
  final EmployeesService service;
  @override
  State<_SalaryDialog> createState() => _SalaryDialogState();
}

class _SalaryDialogState extends State<_SalaryDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  late String _kind = widget.initialKind;
  final _amt = TextEditingController(text: '15000');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Draft Payroll Component'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Component'),
            items: [
              for (final k in widget.allowedKinds)
                DropdownMenuItem(
                  value: k,
                  child: Text(
                    k == 'SALARY'
                        ? 'Salary'
                        : k == 'INCENTIVE'
                        ? 'Incentive / Bonus'
                        : 'Salary Advance',
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _kind = v);
            },
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount ₹ *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.postSalaryLine(
                    staffUid: _staffUid,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    payKind: _kind,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Post'),
      ),
    ],
  );
}

class _FinalizePayrollDialog extends StatefulWidget {
  const _FinalizePayrollDialog({
    required this.line,
    required this.allowOwnerOverride,
    required this.service,
  });
  final Map<String, Object?> line;
  final bool allowOwnerOverride;
  final EmployeesService service;

  @override
  State<_FinalizePayrollDialog> createState() => _FinalizePayrollDialogState();
}

class _FinalizePayrollDialogState extends State<_FinalizePayrollDialog> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.allowOwnerOverride
          ? 'Finalize Payroll (Owner Override)'
          : 'Finalize Payroll Component',
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Approval Note *'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.finalizeSalaryLine(
                    '${widget.line['record_uid']}',
                    expectedVersion: ModuleFoundation.number(
                      widget.line['record_version'],
                    ),
                    reason: _reason.text,
                    allowOwnerOverride: widget.allowOwnerOverride,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Finalize'),
      ),
    ],
  );
}

class _MarkPayrollPaidDialog extends StatefulWidget {
  const _MarkPayrollPaidDialog({
    required this.payLineUid,
    required this.service,
  });
  final String payLineUid;
  final EmployeesService service;

  @override
  State<_MarkPayrollPaidDialog> createState() => _MarkPayrollPaidDialogState();
}

class _MarkPayrollPaidDialogState extends State<_MarkPayrollPaidDialog> {
  final _ref = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Mark Payroll Paid'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _ref,
          decoration: const InputDecoration(labelText: 'UTR / Voucher Ref *'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.markPayrollPaid(
                    payLineUid: widget.payLineUid,
                    paidRef: _ref.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Mark Paid'),
      ),
    ],
  );
}

class _CommissionDialog extends StatefulWidget {
  const _CommissionDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_CommissionDialog> createState() => _CommissionDialogState();
}

class _CommissionDialogState extends State<_CommissionDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  final _sales = TextEditingController(text: '20000');
  final _rate = TextEditingController(text: '5');
  final _note = TextEditingController(text: 'Counter sales commission');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _sales.dispose();
    _rate.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Calculate Commission'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _sales,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Attributed Sales ₹ *'),
          ),
          TextField(
            controller: _rate,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Commission Rate % *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.recordCommission(
                    staffUid: _staffUid,
                    attributedSalesPaise: ModuleFoundation.parsePaise(
                      _sales.text,
                    ),
                    ratePercent: int.tryParse(_rate.text.trim()) ?? 0,
                    note: _note.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Calculate'),
      ),
    ],
  );
}

class _VerifyAttributionDialog extends StatefulWidget {
  const _VerifyAttributionDialog({
    required this.commissionUid,
    required this.service,
  });
  final String commissionUid;
  final EmployeesService service;

  @override
  State<_VerifyAttributionDialog> createState() =>
      _VerifyAttributionDialogState();
}

class _VerifyAttributionDialogState extends State<_VerifyAttributionDialog> {
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Verify Sales Attribution'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Verification Note *'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.reviewSalesAttribution(
                    commissionUid: widget.commissionUid,
                    note: _note.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Verify'),
      ),
    ],
  );
}

class _TargetDialog extends StatefulWidget {
  const _TargetDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_TargetDialog> createState() => _TargetDialogState();
}

class _TargetDialogState extends State<_TargetDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  final _target = TextEditingController(text: '50000');
  final _achieved = TextEditingController(text: '35000');
  final _period = TextEditingController(text: 'Current Month');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _target.dispose();
    _achieved.dispose();
    _period.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Set Sales Target'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _period,
            decoration: const InputDecoration(labelText: 'Period Label'),
          ),
          TextField(
            controller: _target,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Target ₹ *'),
          ),
          TextField(
            controller: _achieved,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Achieved ₹ *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.saveSalesTarget(
                    staffUid: _staffUid,
                    targetPaise: ModuleFoundation.parsePaise(_target.text),
                    achievedPaise: ModuleFoundation.parsePaise(_achieved.text),
                    periodLabel: _period.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Save'),
      ),
    ],
  );
}

class _ReturnAdjustDialog extends StatefulWidget {
  const _ReturnAdjustDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_ReturnAdjustDialog> createState() => _ReturnAdjustDialogState();
}

class _ReturnAdjustDialogState extends State<_ReturnAdjustDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  final _ref = TextEditingController(text: 'RET-101');
  final _deduct = TextEditingController(text: '250');
  final _reason = TextEditingController(text: 'Returned invoice clawback');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ref.dispose();
    _deduct.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Return Commission Clawback'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Return Invoice Ref *'),
          ),
          TextField(
            controller: _deduct,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Deduct Amount ₹ *'),
          ),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Reason *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.adjustReturnCommission(
                    staffUid: _staffUid,
                    returnRef: _ref.text,
                    deductPaise: ModuleFoundation.parsePaise(_deduct.text),
                    reason: _reason.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Post Adjustment'),
      ),
    ],
  );
}

class _DocumentDialog extends StatefulWidget {
  const _DocumentDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_DocumentDialog> createState() => _DocumentDialogState();
}

class _DocumentDialogState extends State<_DocumentDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  final _type = TextEditingController(text: 'ID Proof');
  final _ref = TextEditingController(text: 'AADHAAR-VERIFIED');
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _type.dispose();
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Index Staff Document'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _type,
            decoration: const InputDecoration(labelText: 'Document Type *'),
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Document Ref / ID *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.addStaffDocument(
                    staffUid: _staffUid,
                    docType: _type.text,
                    docRef: _ref.text,
                    note: _note.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Save'),
      ),
    ],
  );
}

class _OffboardingDialog extends StatefulWidget {
  const _OffboardingDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_OffboardingDialog> createState() => _OffboardingDialogState();
}

class _OffboardingDialogState extends State<_OffboardingDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  final _task = TextEditingController(text: 'POS device & key handover');
  bool _completed = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _task.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Offboarding Checklist Task'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _task,
            decoration: const InputDecoration(labelText: 'Checklist Item *'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mark Completed'),
            value: _completed,
            onChanged: (v) => setState(() => _completed = v ?? false),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.addOffboardingTask(
                    staffUid: _staffUid,
                    taskTitle: _task.text,
                    completed: _completed,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Save'),
      ),
    ],
  );
}

class _ExitClearanceDialog extends StatefulWidget {
  const _ExitClearanceDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_ExitClearanceDialog> createState() => _ExitClearanceDialogState();
}

class _ExitClearanceDialogState extends State<_ExitClearanceDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  String _status = 'CLEARED';
  final _note = TextEditingController(text: 'All assets and cash drawer cleared');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Exit Clearance Status'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Clearance Status'),
            items: const [
              DropdownMenuItem(
                value: 'IN_PROGRESS',
                child: Text('In Progress'),
              ),
              DropdownMenuItem(value: 'CLEARED', child: Text('Cleared')),
              DropdownMenuItem(value: 'HOLD', child: Text('Hold')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _status = v);
            },
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Clearance Note *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.recordExitClearance(
                    staffUid: _staffUid,
                    status: _status,
                    note: _note.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Update'),
      ),
    ],
  );
}

class _FnfSettlementDialog extends StatefulWidget {
  const _FnfSettlementDialog({required this.users, required this.service});
  final List<Map<String, Object?>> users;
  final EmployeesService service;

  @override
  State<_FnfSettlementDialog> createState() => _FnfSettlementDialogState();
}

class _FnfSettlementDialogState extends State<_FnfSettlementDialog> {
  late String _staffUid = '${widget.users.first['user_uid']}';
  final _amt = TextEditingController(text: '12500');
  final _ref = TextEditingController(text: 'FNF-NEFT-01');
  final _note = TextEditingController(text: 'Final dues & leave encashment');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amt.dispose();
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Full & Final Settlement'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _staffUid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff *'),
            items: [
              for (final u in widget.users)
                DropdownMenuItem(
                  value: '${u['user_uid']}',
                  child: Text('${u['full_name']}'),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _staffUid = v);
            },
          ),
          TextField(
            controller: _amt,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Settlement ₹ *'),
          ),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(labelText: 'Payment / Voucher Ref *'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Settlement Note *'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _error = null;
                });
                try {
                  await widget.service.recordFullFinalSettlement(
                    staffUid: _staffUid,
                    amountPaise: ModuleFoundation.parsePaise(_amt.text),
                    settlementRef: _ref.text,
                    note: _note.text,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _error = '$e';
                      _saving = false;
                    });
                  }
                }
              },
        child: const Text('Post Settlement'),
      ),
    ],
  );
}
