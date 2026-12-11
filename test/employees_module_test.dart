import 'dart:convert';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/employees/employees_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, String ownerUid, String staffUid})>
_seedEmployeesFixture({
  List<String>? disabledKeys,
  int actorUserId = 1,
}) async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 51,
    userId: actorUserId,
  );
  addTearDown(db.close);
  await db.upsertHostedBranch(
    hostedTenantUid: 'T1',
    hostedBranchUid: 'B1',
    hostedBranchCode: 'B01',
    hostedBranchName: 'Lingam Nagar',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 51,
        'label': 'Emulator',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': actorUserId,
      },
    ],
    users: const [
      {
        'user_id': 1,
        'display_name': 'Mani Owner',
        'role_code': 'owner',
        'status': 'active',
      },
      {
        'user_id': 2,
        'display_name': 'Karthik Baker',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'employees', 'enabled': true},
    ],
    features: [
      for (final f in EmployeesFunctionKeys.all)
        {
          'module_key': 'employees',
          'feature_key': f,
          'enabled': !disabled.contains(f),
        },
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  final users = await raw.query('org_users', orderBy: 'user_id ASC');
  return (
    db: db,
    raw: raw,
    ownerUid: '${users[0]['user_uid']}',
    staffUid: '${users[1]['user_uid']}',
  );
}

void main() {
  test('Employees full lifecycle covers all 7 submodules & 34 keys', () async {
    final fx = await _seedEmployeesFixture();
    final emp = EmployeesService(fx.db);

    // 1. Staff Directory: Upsert profile, deactivate & reactivate
    await emp.saveStaffProfile(
      staffUid: fx.staffUid,
      displayName: 'Karthik Senior Baker',
      phone: '9842299999',
      employmentType: 'FULL_TIME',
    );
    var snap = await emp.load();
    expect(snap.staffCount, 2);
    expect(snap.activeStaffCount, 2);
    expect(
      snap.profilesByUid[fx.staffUid]?['display_name'],
      'Karthik Senior Baker',
    );

    await emp.setStaffProfileActive(
      staffUid: fx.staffUid,
      active: false,
      reason: 'Seasonal break',
    );
    snap = await emp.load();
    expect(snap.activeStaffCount, 1);

    await emp.setStaffProfileActive(
      staffUid: fx.staffUid,
      active: true,
      reason: 'Returned to duty',
    );
    snap = await emp.load();
    expect(snap.activeStaffCount, 2);

    // 2. Attendance & Shifts: Manual In/Out + Double-IN block + QR/PIN Punch
    await emp.recordPunch(staffUid: fx.staffUid, punchKind: 'IN');
    await expectLater(
      emp.recordPunch(staffUid: fx.staffUid, punchKind: 'IN'),
      throwsStateError,
    );
    snap = await emp.load();
    expect(snap.presentTodayCount, 1);
    expect(snap.onDutyNowCount, 1);

    await emp.recordPunch(staffUid: fx.staffUid, punchKind: 'OUT');
    await expectLater(
      emp.recordPunch(staffUid: fx.staffUid, punchKind: 'OUT'),
      throwsStateError,
    );

    await emp.recordPunch(
      staffUid: fx.ownerUid,
      punchKind: 'IN',
      method: 'QR_PIN',
      proofRef: 'PIN-9090',
    );
    snap = await emp.load();
    expect(snap.presentTodayCount, 2);
    expect(snap.onDutyNowCount, 1);
    expect(
      snap.punches.any(
        (p) => p['method'] == 'QR_PIN' && p['proof_ref'] == 'PIN-9090',
      ),
      isTrue,
    );

    // 3. Leave Management: Accrual, Request, Overlap block, Approve, Balance
    await emp.accrueLeave(
      staffUid: fx.staffUid,
      leaveKind: 'PAID',
      days: 4,
      note: 'Q1 Paid Leave Credit',
    );
    final start = DateTime.now().millisecondsSinceEpoch;
    final end = start + 86400000;
    await emp.applyLeave(
      staffUid: fx.staffUid,
      leaveKind: 'CASUAL',
      reason: 'Family event',
      startMs: start,
      endMs: end,
      minutes: 480,
    );
    await expectLater(
      emp.applyLeave(
        staffUid: fx.staffUid,
        leaveKind: 'SICK',
        reason: 'Overlap check',
        startMs: start + 3600000,
        endMs: end,
        minutes: 240,
      ),
      throwsStateError,
    );

    snap = await emp.load();
    expect(snap.pendingLeavesCount, 1);
    final leaveUid = '${snap.leaves.first['record_uid']}';
    await emp.reviewLeaveRequest(
      leaveUid: leaveUid,
      approve: true,
      reason: 'Approved by owner',
    );
    snap = await emp.load();
    expect(snap.pendingLeavesCount, 0);
    // 4 accrued days (1920m) - 1 approved day (480m) = 1440m (3 days)
    expect(snap.leaveBalanceMinutes(fx.staffUid), 1440);

    // 4. Salary & Payroll: Salary + Bonus + Advance, Self-Finalize block, Owner Override, Mark Paid
    await emp.postSalaryLine(
      staffUid: fx.staffUid,
      amountPaise: 1800000,
      payKind: 'SALARY',
    );
    await emp.postSalaryLine(
      staffUid: fx.staffUid,
      amountPaise: 200000,
      payKind: 'INCENTIVE',
    );
    await emp.postSalaryLine(
      staffUid: fx.staffUid,
      amountPaise: 300000,
      payKind: 'ADVANCE',
    );

    snap = await emp.load();
    expect(snap.payLines.length, 3);
    final salLine = snap.payLines.firstWhere(
      (l) => l['component'] == 'SALARY',
    );
    // Strict default blocks self-approval
    await expectLater(
      emp.finalizeSalaryLine(
        '${salLine['record_uid']}',
        expectedVersion: 1,
        reason: 'Self check',
      ),
      throwsStateError,
    );
    // Owner override succeeds and locks POSTED
    await emp.finalizeSalaryLine(
      '${salLine['record_uid']}',
      expectedVersion: 1,
      reason: 'Owner finalized monthly salary',
      allowOwnerOverride: true,
    );
    await emp.markPayrollPaid(
      payLineUid: '${salLine['record_uid']}',
      paidRef: 'UTR-SAL-991',
    );
    snap = await emp.load();
    expect(snap.finalizedPayCount, 1);
    expect(
      snap.payLines.firstWhere((l) => l['component'] == 'SALARY')['state'],
      'PAID',
    );

    // 5. Incentives & Performance: Commission, Attribution Review, Return Clawback, Target
    final commUid = await emp.recordCommission(
      staffUid: fx.staffUid,
      attributedSalesPaise: 10000000,
      ratePercent: 5,
      note: 'Bakery counter festival sales',
    );
    await emp.reviewSalesAttribution(
      commissionUid: commUid,
      note: 'POS invoices cross-checked',
    );
    await emp.adjustReturnCommission(
      staffUid: fx.staffUid,
      returnRef: 'RET-88',
      deductPaise: 50000,
      reason: 'Cake order cancellation refund',
    );
    await emp.saveSalesTarget(
      staffUid: fx.staffUid,
      targetPaise: 10000000,
      achievedPaise: 10500000,
      periodLabel: 'Dec 2026',
    );
    snap = await emp.load();
    expect(snap.commissions.length, 2);
    expect(
      snap.commissions.any(
        (c) => c['record_uid'] == commUid && c['state'] == 'ATTRIBUTED',
      ),
      isTrue,
    );
    // Net incentives = +500000 (commission) - 50000 (clawback) + 200000 (bonus payLine) = 650000
    expect(snap.totalIncentivesPaise, 650000);
    expect(snap.targets.length, 1);
    expect(snap.targets.single['state'], 'ACHIEVED');

    // 6. Documents & History: Document Index, Offboarding, Exit Clearance, F&F Settlement
    await emp.addStaffDocument(
      staffUid: fx.staffUid,
      docType: 'Aadhaar KYC',
      docRef: 'KYC-7788',
      note: 'Verified copy on file',
    );
    await emp.addOffboardingTask(
      staffUid: fx.staffUid,
      taskTitle: 'Uniform & Locker Key Return',
      completed: true,
    );
    await emp.recordExitClearance(
      staffUid: fx.staffUid,
      status: 'CLEARED',
      note: 'No pending dues',
    );
    await emp.recordFullFinalSettlement(
      staffUid: fx.staffUid,
      amountPaise: 1250000,
      settlementRef: 'NEFT-FNF-07',
      note: 'Final settlement complete',
    );

    snap = await emp.load();
    expect(snap.documents.length, 1);
    expect(snap.offboarding.length, 2);
    expect(snap.settlements.length, 1);

    // 7. SQLite referential integrity clean
    final fkIssues = await fx.raw.rawQuery('PRAGMA foreign_key_check');
    expect(fkIssues, isEmpty);
  });

  test('Employees fail-closed feature gating blocks disabled keys even for OWNER', () async {
    final fx = await _seedEmployeesFixture(
      disabledKeys: const [
        EmployeesFunctionKeys.employeeProfileCreate,
        EmployeesFunctionKeys.qrPinAttendance,
        EmployeesFunctionKeys.leaveAccrual,
        EmployeesFunctionKeys.commissionCalculation,
        EmployeesFunctionKeys.fullFinalSettlement,
      ],
    );
    final emp = EmployeesService(fx.db);

    await expectLater(
      emp.saveStaffProfile(
        staffUid: fx.staffUid,
        displayName: 'Blocked Update',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.recordPunch(
        staffUid: fx.staffUid,
        punchKind: 'IN',
        method: 'QR_PIN',
        proofRef: 'PIN-1',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.accrueLeave(
        staffUid: fx.staffUid,
        leaveKind: 'PAID',
        days: 2,
        note: 'Blocked',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.recordCommission(
        staffUid: fx.staffUid,
        attributedSalesPaise: 500000,
        ratePercent: 5,
        note: 'Blocked',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.recordFullFinalSettlement(
        staffUid: fx.staffUid,
        amountPaise: 100000,
        settlementRef: 'FNF-1',
        note: 'Blocked',
      ),
      throwsStateError,
    );
  });

  test('Non-supervisor employee can act on self only and is blocked from supervisor actions', () async {
    final fx = await _seedEmployeesFixture(actorUserId: 2);
    final emp = EmployeesService(fx.db);

    // Self actions allowed
    await emp.recordPunch(staffUid: fx.staffUid, punchKind: 'IN');
    await emp.recordPunch(staffUid: fx.staffUid, punchKind: 'OUT');
    await emp.applyLeave(
      staffUid: fx.staffUid,
      leaveKind: 'CASUAL',
      reason: 'Personal errand',
    );
    await emp.addStaffDocument(
      staffUid: fx.staffUid,
      docType: 'PAN Card',
      docRef: 'PAN-SELF-1',
    );

    final snap = await emp.load();
    expect(snap.policy.isSupervisor, isFalse);
    expect(snap.punches.length, 1);
    expect(snap.leaves.length, 1);
    expect(snap.payLines, isEmpty);
    expect(snap.documents.length, 1);

    // Acting on another employee or supervisor actions blocked
    await expectLater(
      emp.recordPunch(staffUid: fx.ownerUid, punchKind: 'IN'),
      throwsStateError,
    );
    await expectLater(
      emp.applyLeave(
        staffUid: fx.ownerUid,
        leaveKind: 'CASUAL',
        reason: 'Not mine',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.saveStaffProfile(staffUid: fx.staffUid, displayName: 'Self Edit'),
      throwsStateError,
    );
    await expectLater(
      emp.accrueLeave(
        staffUid: fx.staffUid,
        leaveKind: 'PAID',
        days: 5,
        note: 'Self credit',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.reviewLeaveRequest(
        leaveUid: '${snap.leaves.first['record_uid']}',
        approve: true,
        reason: 'Self approve',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.postSalaryLine(
        staffUid: fx.staffUid,
        amountPaise: 500000,
        payKind: 'SALARY',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.recordCommission(
        staffUid: fx.staffUid,
        attributedSalesPaise: 1000000,
        ratePercent: 5,
        note: 'Self comm',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.addStaffDocument(
        staffUid: fx.ownerUid,
        docType: 'ID',
        docRef: 'OTHER-1',
      ),
      throwsStateError,
    );
    await expectLater(
      emp.addOffboardingTask(
        staffUid: fx.staffUid,
        taskTitle: 'Self offboard',
      ),
      throwsStateError,
    );
  });
}
