import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 34 canonical `employees.*` function keys matching Hosting SQL catalog.
abstract final class EmployeesFunctionKeys {
  static const exitClearanceStatus =
      'employees.documents_history.exit_clearance_status';
  static const branchStaffCount = 'employees.overview.branch_staff_count';
  static const staffingAvailability =
      'employees.overview.staffing_availability';
  static const presentAbsentToday = 'employees.overview.present_absent_today';
  static const onDutyNow = 'employees.overview.on_duty_now';
  static const attendanceAttention = 'employees.overview.attendance_attention';
  static const pendingLeaveRequests =
      'employees.overview.pending_leave_requests';
  static const payrollReadiness = 'employees.overview.payroll_readiness';
  static const incentiveSnapshot = 'employees.overview.incentive_snapshot';
  static const employeeProfileView =
      'employees.staff_directory.employee_profile_view';
  static const employeeProfileCreate =
      'employees.staff_directory.employee_profile_create';
  static const employeeProfileDeactivate =
      'employees.staff_directory.employee_profile_deactivate';
  static const assignmentRoleBadge =
      'employees.staff_directory.assignment_role_badge';
  static const todayAttendanceBoard =
      'employees.attendance_shifts.today_attendance_board';
  static const clockIn = 'employees.attendance_shifts.clock_in';
  static const qrPinAttendance =
      'employees.attendance_shifts.qr_pin_attendance';
  static const attendancePeriodSummary =
      'employees.attendance_shifts.attendance_period_summary';
  static const leaveBalance = 'employees.leave_management.leave_balance';
  static const leaveApproval = 'employees.leave_management.leave_approval';
  static const leaveAccrual = 'employees.leave_management.leave_accrual';
  static const salaryStructureEdit =
      'employees.salary_payroll.salary_structure_edit';
  static const payrollDraftPreview =
      'employees.salary_payroll.payroll_draft_preview';
  static const salaryAdvanceRequest =
      'employees.salary_payroll.salary_advance_request';
  static const payrollFinalizeLock =
      'employees.salary_payroll.payroll_finalize_lock';
  static const payrollPaymentStatus =
      'employees.salary_payroll.payroll_payment_status';
  static const commissionCalculation =
      'employees.incentives_performance.commission_calculation';
  static const salesAttributionReview =
      'employees.incentives_performance.sales_attribution_review';
  static const targetAchievement =
      'employees.incentives_performance.target_achievement';
  static const bonusApproval =
      'employees.incentives_performance.bonus_approval';
  static const returnCommissionAdjustment =
      'employees.incentives_performance.return_commission_adjustment';
  static const documentIndex = 'employees.documents_history.document_index';
  static const employmentTimeline =
      'employees.documents_history.employment_timeline';
  static const offboardingChecklist =
      'employees.documents_history.offboarding_checklist';
  static const fullFinalSettlement =
      'employees.documents_history.full_final_settlement';

  static const all = <String>[
    exitClearanceStatus,
    branchStaffCount,
    staffingAvailability,
    presentAbsentToday,
    onDutyNow,
    attendanceAttention,
    pendingLeaveRequests,
    payrollReadiness,
    incentiveSnapshot,
    employeeProfileView,
    employeeProfileCreate,
    employeeProfileDeactivate,
    assignmentRoleBadge,
    todayAttendanceBoard,
    clockIn,
    qrPinAttendance,
    attendancePeriodSummary,
    leaveBalance,
    leaveApproval,
    leaveAccrual,
    salaryStructureEdit,
    payrollDraftPreview,
    salaryAdvanceRequest,
    payrollFinalizeLock,
    payrollPaymentStatus,
    commissionCalculation,
    salesAttributionReview,
    targetAchievement,
    bonusApproval,
    returnCommissionAdjustment,
    documentIndex,
    employmentTimeline,
    offboardingChecklist,
    fullFinalSettlement,
  ];
}

class EmployeesSnapshot {
  const EmployeesSnapshot({
    required this.policy,
    required this.users,
    required this.punches,
    required this.leaves,
    required this.payLines,
    required this.staffCount,
    this.profilesByUid = const {},
    this.leaveAccruals = const [],
    this.commissions = const [],
    this.targets = const [],
    this.documents = const [],
    this.offboarding = const [],
    this.settlements = const [],
    this.presentTodayCount = 0,
    this.onDutyNowCount = 0,
    this.attentionCount = 0,
    this.totalIncentivesPaise = 0,
    this.totalWorkedMinutes = 0,
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> users;
  final List<Map<String, Object?>> punches;
  final List<Map<String, Object?>> leaves;
  final List<Map<String, Object?>> payLines;
  final int staffCount;
  final Map<String, Map<String, Object?>> profilesByUid;
  final List<Map<String, Object?>> leaveAccruals;
  final List<Map<String, Object?>> commissions;
  final List<Map<String, Object?>> targets;
  final List<Map<String, Object?>> documents;
  final List<Map<String, Object?>> offboarding;
  final List<Map<String, Object?>> settlements;
  final int presentTodayCount;
  final int onDutyNowCount;
  final int attentionCount;
  final int totalIncentivesPaise;
  final int totalWorkedMinutes;

  int get pendingLeavesCount =>
      leaves.where((l) => '${l['state']}' == 'PENDING').length;

  int get finalizedPayCount => payLines
      .where((p) => '${p['state']}' == 'POSTED' || '${p['state']}' == 'PAID')
      .length;

  int get activeStaffCount => users.where((u) {
    final prof = profilesByUid['${u['user_uid']}'];
    return prof == null || '${prof['employment_state']}' != 'INACTIVE';
  }).length;

  String staffName(String userUid) {
    for (final u in users) {
      if ('${u['user_uid']}' == userUid) return '${u['full_name']}';
    }
    return userUid.trim().isEmpty ? '' : 'Staff member';
  }

  /// Remaining leave minutes for [userUid] = Accrued - Approved Requests.
  int leaveBalanceMinutes(String userUid) {
    var accrued = 0;
    for (final a in leaveAccruals) {
      if ('${a['user_uid']}' == userUid) {
        accrued += ModuleFoundation.number(a['minutes_delta']);
      }
    }
    var used = 0;
    for (final l in leaves) {
      if ('${l['user_uid']}' == userUid && '${l['state']}' == 'APPROVED') {
        used += ModuleFoundation.number(l['minutes_delta']);
      }
    }
    return accrued - used;
  }
}

class EmployeesService {
  EmployeesService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'employees',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  Future<EmployeesSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final roster = await ModuleFoundation.branchStaff(txn, p);
    final self = roster
        .where((r) => r['user_id'] == p.actorUserId)
        .firstOrNull?['user_uid'];
    final filter = p.isSupervisor ? '' : ' AND user_uid=?';
    final args = <Object?>[p.branchId, if (!p.isSupervisor) self];

    final users =
        p.canAny([
          EmployeesFunctionKeys.employeeProfileView,
          EmployeesFunctionKeys.employeeProfileCreate,
          EmployeesFunctionKeys.clockIn,
          EmployeesFunctionKeys.qrPinAttendance,
          EmployeesFunctionKeys.leaveApproval,
          EmployeesFunctionKeys.salaryStructureEdit,
          EmployeesFunctionKeys.commissionCalculation,
          EmployeesFunctionKeys.documentIndex,
        ])
        ? roster
        : <Map<String, Object?>>[];

    final profileRows =
        p.canAny([
          EmployeesFunctionKeys.employeeProfileView,
          EmployeesFunctionKeys.employeeProfileCreate,
          EmployeesFunctionKeys.employeeProfileDeactivate,
          EmployeesFunctionKeys.staffingAvailability,
        ])
        ? await txn.query(
            'hrm_staff_profiles',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
          )
        : <Map<String, Object?>>[];
    final profilesByUid = <String, Map<String, Object?>>{
      for (final pr in profileRows) '${pr['user_uid']}': pr,
    };

    final punches =
        p.canAny([
          EmployeesFunctionKeys.todayAttendanceBoard,
          EmployeesFunctionKeys.attendancePeriodSummary,
          EmployeesFunctionKeys.presentAbsentToday,
          EmployeesFunctionKeys.onDutyNow,
          EmployeesFunctionKeys.attendanceAttention,
        ])
        ? await txn.query(
            'hrm_staff_punches',
            where: 'branch_id=? AND deleted_at_ms IS NULL$filter',
            whereArgs: args,
            orderBy: 'clock_in_ms DESC',
            limit: 150,
          )
        : <Map<String, Object?>>[];

    final leaves =
        p.canAny([
          EmployeesFunctionKeys.leaveApproval,
          EmployeesFunctionKeys.leaveBalance,
          EmployeesFunctionKeys.pendingLeaveRequests,
        ])
        ? await txn.query(
            'hrm_staff_leave_entries',
            where:
                "branch_id=? AND entry_kind='REQUEST' AND deleted_at_ms IS NULL$filter",
            whereArgs: args,
            orderBy: 'start_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final leaveAccruals =
        p.canAny([
          EmployeesFunctionKeys.leaveAccrual,
          EmployeesFunctionKeys.leaveBalance,
        ])
        ? await txn.query(
            'hrm_staff_leave_entries',
            where:
                "branch_id=? AND entry_kind='ACCRUAL' AND deleted_at_ms IS NULL$filter",
            whereArgs: args,
            orderBy: 'start_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final payLines =
        p.isSupervisor &&
            p.canAny([
              EmployeesFunctionKeys.payrollDraftPreview,
              EmployeesFunctionKeys.salaryStructureEdit,
              EmployeesFunctionKeys.salaryAdvanceRequest,
              EmployeesFunctionKeys.bonusApproval,
              EmployeesFunctionKeys.payrollFinalizeLock,
              EmployeesFunctionKeys.payrollPaymentStatus,
              EmployeesFunctionKeys.payrollReadiness,
            ])
        ? await txn.rawQuery(
            'SELECT l.*, w.requested_by '
            'FROM hrm_staff_pay_lines l '
            'LEFT JOIN ops_work_items w ON w.branch_id=l.branch_id AND w.record_uid=l.approval_uid AND w.deleted_at_ms IS NULL '
            'WHERE l.branch_id=? AND l.deleted_at_ms IS NULL '
            'ORDER BY l.effective_ms DESC LIMIT 100',
            [p.branchId],
          )
        : <Map<String, Object?>>[];

    final staffFilter = p.isSupervisor ? '' : ' AND staff_uid=?';

    final commissions =
        p.canAny([
          EmployeesFunctionKeys.commissionCalculation,
          EmployeesFunctionKeys.salesAttributionReview,
          EmployeesFunctionKeys.returnCommissionAdjustment,
          EmployeesFunctionKeys.incentiveSnapshot,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('HRM_COMMISSION','HRM_COMM_ADJUST') AND deleted_at_ms IS NULL$staffFilter",
            whereArgs: args,
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final targets = p.can(EmployeesFunctionKeys.targetAchievement)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='HRM_TARGET' AND deleted_at_ms IS NULL$staffFilter",
            whereArgs: args,
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final documents =
        p.canAny([
          EmployeesFunctionKeys.documentIndex,
          EmployeesFunctionKeys.employmentTimeline,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='HRM_DOCUMENT' AND deleted_at_ms IS NULL$staffFilter",
            whereArgs: args,
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final offboarding =
        p.canAny([
          EmployeesFunctionKeys.offboardingChecklist,
          EmployeesFunctionKeys.exitClearanceStatus,
          EmployeesFunctionKeys.employmentTimeline,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('HRM_OFFBOARDING','HRM_EXIT_CLEARANCE') AND deleted_at_ms IS NULL$staffFilter",
            whereArgs: args,
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final settlements =
        p.canAny([
          EmployeesFunctionKeys.fullFinalSettlement,
          EmployeesFunctionKeys.employmentTimeline,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='HRM_FNF_SETTLEMENT' AND deleted_at_ms IS NULL$staffFilter",
            whereArgs: args,
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    // Compute live attendance metrics
    final nowDt = DateTime.now();
    final dayStart = DateTime(nowDt.year, nowDt.month, nowDt.day).millisecondsSinceEpoch;
    final twelveHrsAgo = nowDt.millisecondsSinceEpoch - const Duration(hours: 12).inMilliseconds;
    final presentUids = <String>{};
    var onDuty = 0;
    var attention = 0;
    var workedMinutes = 0;
    for (final pn in punches) {
      final inMs = ModuleFoundation.number(pn['clock_in_ms']);
      final outMs = pn['clock_out_ms'] != null
          ? ModuleFoundation.number(pn['clock_out_ms'])
          : null;
      if (inMs >= dayStart) presentUids.add('${pn['user_uid']}');
      if (pn['state'] == 'OPEN') {
        onDuty++;
        if (inMs < twelveHrsAgo) attention++;
      } else if (outMs != null && outMs >= inMs) {
        workedMinutes += (outMs - inMs) ~/ 60000;
      }
    }

    // Net incentive snapshot (commissions - return adjustments + bonus pay lines)
    var netIncentives = 0;
    for (final c in commissions) {
      final amt = ModuleFoundation.number(c['charge_paise']);
      if (c['step_kind'] == 'HRM_COMM_ADJUST') {
        netIncentives -= amt;
      } else {
        netIncentives += amt;
      }
    }
    for (final pl in payLines) {
      if (pl['component'] == 'INCENTIVE') {
        netIncentives += ModuleFoundation.number(pl['amount_paise']);
      }
    }

    return EmployeesSnapshot(
      policy: p,
      users: users,
      punches: punches,
      leaves: leaves,
      payLines: payLines,
      staffCount: p.can(EmployeesFunctionKeys.branchStaffCount)
          ? roster.length
          : 0,
      profilesByUid: profilesByUid,
      leaveAccruals: leaveAccruals,
      commissions: commissions,
      targets: targets,
      documents: documents,
      offboarding: offboarding,
      settlements: settlements,
      presentTodayCount: presentUids.length,
      onDutyNowCount: onDuty,
      attentionCount: attention,
      totalIncentivesPaise: netIncentives,
      totalWorkedMinutes: workedMinutes,
    );
  });

  /// Creates or updates a staff HR profile (`employees.staff_directory.employee_profile_create`).
  Future<void> saveStaffProfile({
    required String staffUid,
    required String displayName,
    String phone = '',
    String employmentType = 'FULL_TIME',
  }) async {
    final cleanName = ModuleFoundation.requiredNote(
      displayName,
      label: 'Display name',
      max: 120,
    );
    final empType = employmentType.trim().toUpperCase();
    if (!{'FULL_TIME', 'PART_TIME', 'CONTRACT'}.contains(empType)) {
      throw const FormatException('Select FULL_TIME, PART_TIME, or CONTRACT.');
    }
    final uid = await foundation.newUid(await database.open(), 'prf');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.employeeProfileCreate,
      domain: 'staff_hr',
      aggregateUid: staffUid,
      auditAction: 'UPSERT_STAFF_PROFILE',
      commandBody: {
        'action': 'upsert_profile',
        'fields': {
          'user_uid': staffUid,
          'display_name': cleanName,
          'phone': phone.trim(),
          'employment_type': empType,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor permission required to edit staff profiles.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        final existing = await txn.query(
          'hrm_staff_profiles',
          where: 'branch_id=? AND user_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, staffUid],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('hrm_staff_profiles', {
            'branch_id': p.branchId,
            'record_uid': uid,
            'user_uid': staffUid,
            'display_name': cleanName,
            'phone': phone.trim().isEmpty ? null : phone.trim(),
            'joined_ms': now,
            'employment_type': empType,
            'employment_state': 'ACTIVE',
            'record_version': 1,
            'modified_at_ms': now,
          });
        } else {
          await txn.update(
            'hrm_staff_profiles',
            {
              'display_name': cleanName,
              'phone': phone.trim().isEmpty ? null : phone.trim(),
              'employment_type': empType,
              'employment_state': 'ACTIVE',
              'record_version':
                  ModuleFoundation.number(existing.single['record_version']) + 1,
              'modified_at_ms': now,
            },
            where: 'branch_id=? AND record_uid=?',
            whereArgs: [p.branchId, existing.single['record_uid']],
          );
        }
      },
    );
  }

  /// Deactivates or reactivates a staff HR profile (`employees.staff_directory.employee_profile_deactivate`).
  Future<void> setStaffProfileActive({
    required String staffUid,
    required bool active,
    required String reason,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(reason, label: 'Reason');
    final uid = await foundation.newUid(await database.open(), 'prf');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.employeeProfileDeactivate,
      domain: 'staff_hr',
      aggregateUid: staffUid,
      auditAction: active ? 'REACTIVATE_STAFF_PROFILE' : 'DEACTIVATE_STAFF_PROFILE',
      commandBody: {
        'action': 'set_profile_state',
        'fields': {'user_uid': staffUid, 'active': active, 'reason': cleanReason},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to deactivate staff.');
        }
        final staff = await ModuleFoundation.requireStaff(txn, p, staffUid);
        final existing = await txn.query(
          'hrm_staff_profiles',
          where: 'branch_id=? AND user_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, staffUid],
          limit: 1,
        );
        final newState = active ? 'ACTIVE' : 'INACTIVE';
        if (existing.isEmpty) {
          await txn.insert('hrm_staff_profiles', {
            'branch_id': p.branchId,
            'record_uid': uid,
            'user_uid': staffUid,
            'display_name': '${staff['full_name']}',
            'joined_ms': now,
            'employment_type': 'FULL_TIME',
            'employment_state': newState,
            'record_version': 1,
            'modified_at_ms': now,
          });
        } else {
          await txn.update(
            'hrm_staff_profiles',
            {
              'employment_state': newState,
              'record_version':
                  ModuleFoundation.number(existing.single['record_version']) + 1,
              'modified_at_ms': now,
            },
            where: 'branch_id=? AND record_uid=?',
            whereArgs: [p.branchId, existing.single['record_uid']],
          );
        }
      },
    );
  }

  Future<void> recordPunch({
    required String staffUid,
    required String punchKind,
    String method = 'MANUAL',
    String? proofRef,
  }) async {
    final kind = punchKind.trim().toUpperCase();
    if (!{'IN', 'OUT'}.contains(kind)) {
      throw const FormatException('Select clock-in or clock-out.');
    }
    final cleanMethod = method.trim().toUpperCase();
    final isQrPin = cleanMethod == 'QR_PIN';
    final uid = await foundation.newUid(await database.open(), 'pnc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: isQrPin
          ? EmployeesFunctionKeys.qrPinAttendance
          : EmployeesFunctionKeys.clockIn,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'STAFF_PUNCH_$kind',
      commandBody: {
        'action': 'clock',
        'fields': {
          'user_uid': staffUid,
          'kind': kind,
          'method': cleanMethod,
          'event_ms': now,
          'request_uid': uid,
        },
      },
      writeLocal: (txn, p) async {
        final staff = await ModuleFoundation.requireStaff(txn, p, staffUid);
        if (!p.isSupervisor && staff['user_id'] != p.actorUserId) {
          throw StateError(
            'Only a supervisor can record another employee attendance.',
          );
        }
        final open = await txn.query(
          'hrm_staff_punches',
          where:
              "branch_id=? AND user_uid=? AND state='OPEN' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, staffUid],
        );
        if (kind == 'IN') {
          if (open.isNotEmpty) {
            throw StateError('This employee is already clocked in.');
          }
          await txn.insert('hrm_staff_punches', {
            'branch_id': p.branchId,
            'record_uid': uid,
            'user_uid': staffUid,
            'clock_in_ms': now,
            'method': cleanMethod,
            'proof_ref': proofRef,
            'state': 'OPEN',
            'record_version': 1,
            'modified_at_ms': now,
          });
        } else {
          if (open.length != 1 ||
              ModuleFoundation.number(open.single['clock_in_ms']) > now) {
            throw StateError(
              'An unambiguous open attendance interval is required.',
            );
          }
          await txn.update(
            'hrm_staff_punches',
            {
              'clock_out_ms': now,
              'state': 'CLOSED',
              'record_version':
                  ModuleFoundation.number(open.single['record_version']) + 1,
              'modified_at_ms': now,
            },
            where: "branch_id=? AND record_uid=? AND state='OPEN'",
            whereArgs: [p.branchId, open.single['record_uid']],
          );
        }
      },
    );
  }

  /// Credits leave accrual days for a staff member (`employees.leave_management.leave_accrual`).
  Future<void> accrueLeave({
    required String staffUid,
    required String leaveKind,
    required int days,
    required String note,
  }) async {
    if (days <= 0 || days > 60) {
      throw const FormatException('Accrual days must be between 1 and 60.');
    }
    final kind = leaveKind.trim().toUpperCase();
    if (!{'PAID', 'CASUAL', 'SICK', 'ANNUAL'}.contains(kind)) {
      throw const FormatException('Unsupported leave type for accrual.');
    }
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Accrual note');
    final uid = await foundation.newUid(await database.open(), 'acc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.leaveAccrual,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'ACCRUE_STAFF_LEAVE',
      commandBody: {
        'action': 'accrue_leave',
        'fields': {
          'user_uid': staffUid,
          'leave_kind': kind,
          'days': days,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to credit leave accrual.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        await txn.insert('hrm_staff_leave_entries', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'user_uid': staffUid,
          'leave_kind': kind,
          'source_uid': uid,
          'entry_kind': 'ACCRUAL',
          'minutes_delta': days * 480,
          'start_ms': now,
          'state': 'CREDITED',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  Future<void> applyLeave({
    required String staffUid,
    required String leaveKind,
    required String reason,
    int? startMs,
    int? endMs,
    int minutes = 480,
  }) async {
    final note = ModuleFoundation.requiredNote(reason);
    final kind = leaveKind.trim().toUpperCase();
    if (!{'PAID', 'UNPAID', 'CASUAL', 'SICK', 'ANNUAL'}.contains(kind)) {
      throw const FormatException('Unsupported leave type.');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final start = startMs ?? now;
    final end = endMs ?? start + 86400000;
    if (end <= start || minutes <= 0 || minutes > (end - start) ~/ 60000) {
      throw const FormatException(
        'Check leave interval and requested minutes.',
      );
    }
    final uid = await foundation.newUid(await database.open(), 'lv');
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.leaveApproval,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'REQUEST_LEAVE',
      commandBody: {
        'action': 'request_leave',
        'fields': {
          'record_uid': uid,
          'user_uid': staffUid,
          'leave_kind': kind,
          'start_ms': start,
          'end_ms': end,
          'minutes': minutes,
          'reason': note,
        },
      },
      writeLocal: (txn, p) async {
        final staff = await ModuleFoundation.requireStaff(txn, p, staffUid);
        if (!p.isSupervisor && staff['user_id'] != p.actorUserId) {
          throw StateError('Request leave only for yourself.');
        }
        final overlap = await txn.query(
          'hrm_staff_leave_entries',
          columns: ['record_uid'],
          where:
              "branch_id=? AND user_uid=? AND entry_kind='REQUEST' "
              "AND state IN ('PENDING','APPROVED') AND deleted_at_ms IS NULL AND start_ms<? AND end_ms>?",
          whereArgs: [p.branchId, staffUid, end, start],
          limit: 1,
        );
        if (overlap.isNotEmpty) {
          throw StateError(
            'A pending or approved leave overlaps this interval.',
          );
        }
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'LEAVE',
          'source_uid': uid,
          'action_code': 'APPROVE_LEAVE',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'reason': note,
          'request_key': 'leave:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.insert('hrm_staff_leave_entries', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'user_uid': staffUid,
          'leave_kind': kind,
          'source_uid': uid,
          'entry_kind': 'REQUEST',
          'minutes_delta': minutes,
          'start_ms': start,
          'end_ms': end,
          'state': 'PENDING',
          'approval_uid': uid,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Approves or rejects a pending leave request (`employees.leave_management.leave_approval`).
  Future<void> reviewLeaveRequest({
    required String leaveUid,
    required bool approve,
    required String reason,
  }) async {
    final note = ModuleFoundation.requiredNote(reason, label: 'Decision note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.leaveApproval,
      domain: 'staff_hr',
      aggregateUid: leaveUid,
      auditAction: approve ? 'APPROVE_LEAVE' : 'REJECT_LEAVE',
      commandBody: {
        'action': 'review_leave',
        'fields': {'leave_uid': leaveUid, 'approve': approve, 'reason': note},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor review required for leave decisions.');
        }
        final rows = await txn.query(
          'hrm_staff_leave_entries',
          where:
              "branch_id=? AND record_uid=? AND entry_kind='REQUEST' AND state='PENDING' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, leaveUid],
        );
        if (rows.length != 1) throw StateError('Pending leave request not found.');
        final lv = rows.single;
        final wi = await txn.query(
          'ops_work_items',
          where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, lv['approval_uid']],
        );
        final reqBy = wi.isEmpty ? '' : '${wi.single['requested_by']}';
        final decidedBy = reqBy == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'hrm_staff_leave_entries',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'record_version': ModuleFoundation.number(lv['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, leaveUid],
        );
        if (wi.isNotEmpty) {
          await txn.update(
            'ops_work_items',
            {
              'state': approve ? 'APPROVED' : 'REJECTED',
              'decided_by': decidedBy,
              'decided_at_ms': now,
              'reason': note,
              'record_version':
                  ModuleFoundation.number(wi.single['record_version']) + 1,
              'modified_at_ms': now,
            },
            where: 'branch_id=? AND record_uid=?',
            whereArgs: [p.branchId, lv['approval_uid']],
          );
        }
      },
    );
  }

  Future<void> postSalaryLine({
    required String staffUid,
    required int amountPaise,
    required String payKind,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final kind = payKind.trim().toUpperCase();
    if (!{'SALARY', 'INCENTIVE', 'ADVANCE'}.contains(kind)) {
      throw const FormatException('Unsupported pay component.');
    }
    final key = kind == 'ADVANCE'
        ? EmployeesFunctionKeys.salaryAdvanceRequest
        : kind == 'INCENTIVE'
        ? EmployeesFunctionKeys.bonusApproval
        : EmployeesFunctionKeys.salaryStructureEdit;
    final now = DateTime.now();
    final period = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final uid = await foundation.newUid(await database.open(), 'payl');
    await foundation.commitEnvelope<void>(
      canonicalKey: key,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'DRAFT_PAYROLL_COMPONENT',
      commandBody: {
        'action': 'draft_component',
        'fields': {
          'record_uid': uid,
          'user_uid': staffUid,
          'period_key': period,
          'component': kind,
          'amount_paise': amountPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Compensation entry requires a supervisor.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        final existing = await txn.query(
          'hrm_staff_pay_lines',
          columns: ['record_uid'],
          where:
              'branch_id=? AND user_uid=? AND period_key=? AND component=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, staffUid, period, kind],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          throw StateError(
            'This period component already exists. Review its draft or correction.',
          );
        }
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': kind == 'ADVANCE' ? 'SALARY_ADVANCE' : 'PAYROLL',
          'source_uid': uid,
          'action_code': kind == 'ADVANCE'
              ? 'REQUEST_ADVANCE'
              : 'FINALIZE_PAYROLL',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': amountPaise,
          'request_key': 'payroll:$uid',
          'record_version': 1,
          'modified_at_ms': now.millisecondsSinceEpoch,
        });
        await txn.insert('hrm_staff_pay_lines', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'user_uid': staffUid,
          'period_key': period,
          'component': kind,
          'source_uid': '$period:$kind',
          'effective_ms': now.millisecondsSinceEpoch,
          'quantity_milli': 1000,
          'rate_paise': amountPaise,
          'amount_paise': amountPaise,
          'state': kind == 'ADVANCE' ? 'REQUESTED' : 'DRAFT',
          'approval_uid': uid,
          'record_version': 1,
          'modified_at_ms': now.millisecondsSinceEpoch,
        });
      },
    );
  }

  /// Finalizes & locks a payroll draft (`employees.salary_payroll.payroll_finalize_lock`).
  /// Default (`allowOwnerOverride: false`) strictly requires an independent reviewer.
  Future<void> finalizeSalaryLine(
    String uid, {
    required int expectedVersion,
    required String reason,
    bool allowOwnerOverride = false,
  }) async {
    final note = ModuleFoundation.requiredNote(reason);
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.payrollFinalizeLock,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'FINALIZE_PAYROLL_COMPONENT',
      commandBody: {
        'action': 'finalize_component',
        'fields': {
          'record_uid': uid,
          'expected_version': expectedVersion,
          'reason': note,
          'owner_override': allowOwnerOverride,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor payroll review is required.');
        }
        final rows = await txn.rawQuery(
          'SELECT l.*,w.requested_by,w.state AS review_state,w.amount_paise AS review_amount '
          'FROM hrm_staff_pay_lines l JOIN ops_work_items w '
          'ON w.branch_id=l.branch_id AND w.record_uid=l.approval_uid '
          "WHERE l.branch_id=? AND l.record_uid=? AND l.state='DRAFT' AND w.source_kind='PAYROLL' "
          "AND w.action_code='FINALIZE_PAYROLL' AND l.record_version=? "
          'AND l.deleted_at_ms IS NULL AND w.deleted_at_ms IS NULL',
          [p.branchId, uid, expectedVersion],
        );
        final isOwnerOverride =
            allowOwnerOverride && p.actorRoleCode.toUpperCase() == 'OWNER';
        if (rows.length != 1 ||
            (!isOwnerOverride &&
                rows.single['requested_by'] == '${p.actorUserId}') ||
            rows.single['review_state'] != 'REQUESTED' ||
            rows.single['review_amount'] != rows.single['amount_paise']) {
          throw StateError(
            'An independent reviewer and unchanged payroll draft are required.',
          );
        }
        final r = rows.single;
        await ModuleFoundation.requireStaff(txn, p, r['user_uid'] as String);
        if (r['component'] == 'INCENTIVE') {
          foundation.requireFunctions(p, [EmployeesFunctionKeys.bonusApproval]);
        }
        final decidedBy =
            isOwnerOverride && r['requested_by'] == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': 'APPROVED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': note,
            'record_version': 2,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, r['approval_uid']],
        );
        await txn.update(
          'hrm_staff_pay_lines',
          {
            'state': 'POSTED',
            'record_version': expectedVersion + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, uid],
        );
      },
    );
  }

  /// Marks a finalized payroll or advance line PAID (`employees.salary_payroll.payroll_payment_status`).
  Future<void> markPayrollPaid({
    required String payLineUid,
    required String paidRef,
  }) async {
    final ref = ModuleFoundation.requiredNote(
      paidRef,
      label: 'Salary payment / UTR reference',
      max: 80,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.payrollPaymentStatus,
      domain: 'staff_hr',
      aggregateUid: payLineUid,
      auditAction: 'MARK_PAYROLL_PAID',
      commandBody: {
        'action': 'mark_paid',
        'fields': {'record_uid': payLineUid, 'paid_ref': ref},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to update payout status.');
        }
        final rows = await txn.query(
          'hrm_staff_pay_lines',
          where:
              "branch_id=? AND record_uid=? AND state IN ('POSTED','REQUESTED') AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, payLineUid],
        );
        if (rows.length != 1) {
          throw StateError('Finalized payroll line or advance request required.');
        }
        await txn.update(
          'hrm_staff_pay_lines',
          {
            'state': 'PAID',
            'paid_ref': ref,
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, payLineUid],
        );
      },
    );
  }

  /// Calculates & logs staff sales commission (`employees.incentives_performance.commission_calculation`).
  Future<String> recordCommission({
    required String staffUid,
    required int attributedSalesPaise,
    required int ratePercent,
    required String note,
  }) async {
    ModuleFoundation.positiveAmount(attributedSalesPaise);
    if (ratePercent <= 0 || ratePercent > 50) {
      throw const FormatException('Commission rate must be between 1% and 50%.');
    }
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Commission note');
    final commPaise = (attributedSalesPaise * ratePercent) ~/ 100;
    final uid = await foundation.newUid(await database.open(), 'com');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.commissionCalculation,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'CALCULATE_COMMISSION',
      commandBody: {
        'action': 'commission',
        'fields': {
          'user_uid': staffUid,
          'sales_paise': attributedSalesPaise,
          'rate_pct': ratePercent,
          'commission_paise': commPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to calculate commissions.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'COM',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_COMMISSION',
          'staff_uid': staffUid,
          'counterparty_ref': '$ratePercent% on ${ModuleFoundation.rupees(attributedSalesPaise)}',
          'state': 'CALCULATED',
          'document_no': code,
          'request_key': 'hrm-com:$uid',
          'occurred_at_ms': now,
          'charge_paise': commPaise,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Verifies staff sales attribution on a commission entry
  /// (`employees.incentives_performance.sales_attribution_review`).
  Future<void> reviewSalesAttribution({
    required String commissionUid,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(
      note,
      label: 'Attribution verification note',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.salesAttributionReview,
      domain: 'staff_hr',
      aggregateUid: commissionUid,
      auditAction: 'VERIFY_SALES_ATTRIBUTION',
      commandBody: {
        'action': 'verify_attribution',
        'fields': {'record_uid': commissionUid, 'note': cleanNote},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required for attribution review.');
        }
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='HRM_COMMISSION' AND state='CALCULATED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, commissionUid],
        );
        if (rows.length != 1) throw StateError('Commission entry not found.');
        await txn.update(
          'ops_document_steps',
          {
            'state': 'ATTRIBUTED',
            'completed_at_ms': now,
            'note': '${rows.single['note'] ?? ''} | Verified: $cleanNote',
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, commissionUid],
        );
      },
    );
  }

  /// Logs a commission deduction/clawback for returned sales
  /// (`employees.incentives_performance.return_commission_adjustment`).
  Future<void> adjustReturnCommission({
    required String staffUid,
    required String returnRef,
    required int deductPaise,
    required String reason,
  }) async {
    ModuleFoundation.positiveAmount(deductPaise);
    final ref = ModuleFoundation.requiredNote(returnRef, label: 'Return ref', max: 60);
    final cleanReason = ModuleFoundation.requiredNote(reason, label: 'Adjustment reason');
    final uid = await foundation.newUid(await database.open(), 'cad');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.returnCommissionAdjustment,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'ADJUST_RETURN_COMMISSION',
      commandBody: {
        'action': 'return_comm_adjust',
        'fields': {
          'user_uid': staffUid,
          'return_ref': ref,
          'deduct_paise': deductPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required for commission adjustment.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'CAD',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_COMM_ADJUST',
          'staff_uid': staffUid,
          'counterparty_ref': 'Return $ref',
          'state': 'ADJUSTED',
          'document_no': code,
          'request_key': 'hrm-cad:$uid',
          'occurred_at_ms': now,
          'charge_paise': deductPaise,
          'note': cleanReason,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Sets & tracks a staff sales target (`employees.incentives_performance.target_achievement`).
  Future<void> saveSalesTarget({
    required String staffUid,
    required int targetPaise,
    required int achievedPaise,
    String periodLabel = 'Current Month',
  }) async {
    ModuleFoundation.positiveAmount(targetPaise);
    ModuleFoundation.positiveAmount(achievedPaise, allowZero: true);
    final uid = await foundation.newUid(await database.open(), 'tgt');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.targetAchievement,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'SAVE_STAFF_TARGET',
      commandBody: {
        'action': 'save_target',
        'fields': {
          'user_uid': staffUid,
          'target_paise': targetPaise,
          'achieved_paise': achievedPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to set sales targets.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_TARGET',
          'staff_uid': staffUid,
          'counterparty_ref': periodLabel.trim(),
          'state': achievedPaise >= targetPaise ? 'ACHIEVED' : 'IN_PROGRESS',
          'request_key': 'hrm-tgt:$uid',
          'occurred_at_ms': now,
          'charge_paise': targetPaise,
          'note': jsonEncode({
            'target_paise': targetPaise,
            'achieved_paise': achievedPaise,
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Indexes a staff HR document (`employees.documents_history.document_index`).
  Future<void> addStaffDocument({
    required String staffUid,
    required String docType,
    required String docRef,
    String note = '',
  }) async {
    final cleanType = ModuleFoundation.requiredNote(docType, label: 'Document type', max: 60);
    final cleanRef = ModuleFoundation.requiredNote(docRef, label: 'Document reference', max: 80);
    final uid = await foundation.newUid(await database.open(), 'doc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.documentIndex,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'INDEX_STAFF_DOCUMENT',
      commandBody: {
        'action': 'index_doc',
        'fields': {'user_uid': staffUid, 'doc_type': cleanType, 'doc_ref': cleanRef},
      },
      writeLocal: (txn, p) async {
        final staff = await ModuleFoundation.requireStaff(txn, p, staffUid);
        if (!p.isSupervisor && staff['user_id'] != p.actorUserId) {
          throw StateError(
            'Only a supervisor can index documents for another employee.',
          );
        }
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'DOC',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_DOCUMENT',
          'staff_uid': staffUid,
          'counterparty_ref': cleanType,
          'state': 'VERIFIED',
          'document_no': code,
          'request_key': 'hrm-doc:$uid',
          'occurred_at_ms': now,
          'note': '$cleanRef${note.trim().isEmpty ? '' : ' · ${note.trim()}'}',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Logs an offboarding checklist task (`employees.documents_history.offboarding_checklist`).
  Future<void> addOffboardingTask({
    required String staffUid,
    required String taskTitle,
    bool completed = false,
  }) async {
    final title = ModuleFoundation.requiredNote(taskTitle, label: 'Checklist task', max: 120);
    final uid = await foundation.newUid(await database.open(), 'offb');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.offboardingChecklist,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'LOG_OFFBOARDING_TASK',
      commandBody: {
        'action': 'offboarding_task',
        'fields': {'user_uid': staffUid, 'task': title, 'completed': completed},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required for offboarding.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'OFF',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_OFFBOARDING',
          'staff_uid': staffUid,
          'counterparty_ref': title,
          'state': completed ? 'COMPLETED' : 'PENDING',
          'document_no': code,
          'request_key': 'hrm-off:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': completed ? now : null,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Updates exit clearance status (`employees.documents_history.exit_clearance_status`).
  Future<void> recordExitClearance({
    required String staffUid,
    required String status,
    required String note,
  }) async {
    final st = status.trim().toUpperCase();
    if (!{'IN_PROGRESS', 'CLEARED', 'HOLD'}.contains(st)) {
      throw const FormatException('Status must be IN_PROGRESS, CLEARED, or HOLD.');
    }
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Clearance note');
    final uid = await foundation.newUid(await database.open(), 'clr');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.exitClearanceStatus,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'RECORD_EXIT_CLEARANCE',
      commandBody: {
        'action': 'exit_clearance',
        'fields': {'user_uid': staffUid, 'status': st, 'note': cleanNote},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required for exit clearance.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_EXIT_CLEARANCE',
          'staff_uid': staffUid,
          'counterparty_ref': 'Exit Clearance',
          'state': st,
          'request_key': 'hrm-clr:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': st == 'CLEARED' ? now : null,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Posts Full & Final Settlement (`employees.documents_history.full_final_settlement`).
  Future<void> recordFullFinalSettlement({
    required String staffUid,
    required int amountPaise,
    required String settlementRef,
    required String note,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise, allowZero: true);
    final ref = ModuleFoundation.requiredNote(settlementRef, label: 'Settlement ref', max: 80);
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'F&F note');
    final uid = await foundation.newUid(await database.open(), 'fnf');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: EmployeesFunctionKeys.fullFinalSettlement,
      domain: 'staff_hr',
      aggregateUid: uid,
      auditAction: 'RECORD_FNF_SETTLEMENT',
      commandBody: {
        'action': 'fnf_settlement',
        'fields': {
          'user_uid': staffUid,
          'amount_paise': amountPaise,
          'ref': ref,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required for F&F settlement.');
        }
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'FNF',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'HRM_FNF_SETTLEMENT',
          'staff_uid': staffUid,
          'counterparty_ref': ref,
          'state': 'SETTLED',
          'document_no': code,
          'request_key': 'hrm-fnf:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'charge_paise': amountPaise,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }
}
