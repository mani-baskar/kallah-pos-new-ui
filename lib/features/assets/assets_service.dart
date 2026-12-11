import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 40 canonical `assets.*` function keys matching Hosting SQL catalog.
abstract final class AssetsFunctionKeys {
  static const overviewOpen = 'assets.overview.open';
  static const assetCount = 'assets.overview.asset_count';
  static const branchAssetHealth = 'assets.overview.branch_asset_health';
  static const maintenanceDueSummary =
      'assets.overview.maintenance_due_summary';
  static const coverageDueSummary = 'assets.overview.coverage_due_summary';

  static const registerList = 'assets.asset_register.list_assets';
  static const registerCreate = 'assets.asset_register.register_asset';
  static const purchaseReference = 'assets.asset_register.purchase_reference';
  static const supplierReference = 'assets.asset_register.supplier_reference';
  static const qrLabel = 'assets.asset_register.qr_label';

  static const assignmentList = 'assets.asset_assignment.open';
  static const assignCustodian = 'assets.asset_assignment.assign_custodian';
  static const returnAsset = 'assets.asset_assignment.return_asset';
  static const interBranchTransferRequest =
      'assets.asset_assignment.inter_branch_transfer_request';
  static const offboardingAssetClearance =
      'assets.asset_assignment.offboarding_asset_clearance';

  static const maintenanceList = 'assets.maintenance.open';
  static const reportFault = 'assets.maintenance.report_fault';
  static const maintenanceCreate = 'assets.maintenance.create_work_order';
  static const assignTechnician = 'assets.maintenance.assign_technician';
  static const preventivePlan = 'assets.maintenance.preventive_plan';
  static const downtimeTracking = 'assets.maintenance.downtime_tracking';
  static const maintenanceChargeSource =
      'assets.maintenance.maintenance_charge_source';
  static const expenseSourceHandoff =
      'assets.maintenance.expense_source_handoff';
  static const partsInventoryHandoff =
      'assets.maintenance.parts_inventory_handoff';

  static const warrantyList = 'assets.warranty_amc.open';
  static const coverageEligibility =
      'assets.warranty_amc.coverage_eligibility';
  static const createWarrantyClaim =
      'assets.warranty_amc.create_warranty_claim';
  static const warrantyCreate = 'assets.warranty_amc.amc_contract';
  static const amcRenewalDecision =
      'assets.warranty_amc.amc_renewal_decision';

  static const lifecycleList = 'assets.asset_lifecycle.open';
  static const depreciationPolicy =
      'assets.asset_lifecycle.depreciation_policy';
  static const totalOwnershipCost =
      'assets.asset_lifecycle.total_ownership_cost';
  static const replacementRequest =
      'assets.asset_lifecycle.replacement_request';
  static const retirementRequest =
      'assets.asset_lifecycle.retirement_request';
  static const assetSaleHandoff = 'assets.asset_lifecycle.asset_sale_handoff';

  static const reportsAlerts = 'assets.reports_alerts.open';
  static const outOfServiceAlert =
      'assets.reports_alerts.out_of_service_alert';
  static const acknowledgeAlert = 'assets.reports_alerts.acknowledge_alert';
  static const localNotificationHandoff =
      'assets.reports_alerts.local_notification_handoff';
  static const reportsNavigation = 'assets.reports_alerts.reports_navigation';

  static const all = <String>[
    overviewOpen,
    assetCount,
    branchAssetHealth,
    maintenanceDueSummary,
    coverageDueSummary,
    registerList,
    registerCreate,
    purchaseReference,
    supplierReference,
    qrLabel,
    assignmentList,
    assignCustodian,
    returnAsset,
    interBranchTransferRequest,
    offboardingAssetClearance,
    maintenanceList,
    reportFault,
    maintenanceCreate,
    assignTechnician,
    preventivePlan,
    downtimeTracking,
    maintenanceChargeSource,
    expenseSourceHandoff,
    partsInventoryHandoff,
    warrantyList,
    coverageEligibility,
    createWarrantyClaim,
    warrantyCreate,
    amcRenewalDecision,
    lifecycleList,
    depreciationPolicy,
    totalOwnershipCost,
    replacementRequest,
    retirementRequest,
    assetSaleHandoff,
    reportsAlerts,
    outOfServiceAlert,
    acknowledgeAlert,
    localNotificationHandoff,
    reportsNavigation,
  ];
}

class AssetsSnapshot {
  const AssetsSnapshot({
    required this.policy,
    required this.assets,
    required this.jobs,
    required this.agreements,
    this.events = const [],
    this.workItems = const [],
    this.staff = const [],
    this.suppliers = const [],
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> assets;
  final List<Map<String, Object?>> jobs;
  final List<Map<String, Object?>> agreements;
  final List<Map<String, Object?>> events;
  final List<Map<String, Object?>> workItems;
  final List<Map<String, Object?>> staff;
  final List<Map<String, Object?>> suppliers;

  int get activeAssetsCount =>
      assets.where((a) => '${a['status']}' == 'ACTIVE').length;

  int get outOfServiceCount =>
      assets.where((a) => '${a['status']}' == 'OUT_OF_SERVICE').length;

  int get openJobsCount => jobs
      .where((j) => '${j['state']}' != 'COMPLETED')
      .length;

  int get healthPercent => assets.isEmpty
      ? 100
      : ((activeAssetsCount * 100) / assets.length).round();

  List<Map<String, Object?>> get warrantyAmcContracts => agreements
      .where(
        (ag) =>
            '${ag['agreement_kind']}' == 'WARRANTY' ||
            '${ag['agreement_kind']}' == 'AMC',
      )
      .toList();

  List<Map<String, Object?>> get depreciationPolicies => agreements
      .where((ag) => '${ag['agreement_kind']}' == 'DEPRECIATION')
      .toList();

  int get expiringCoverageCount {
    final now = DateTime.now().millisecondsSinceEpoch;
    final in30d = now + (30 * 86400000);
    return warrantyAmcContracts.where((ag) {
      final end = ModuleFoundation.number(ag['end_ms']);
      final st = '${ag['state']}';
      return (st == 'ACTIVE' || st == 'RENEWED') && end <= in30d;
    }).length;
  }

  String assetName(String uid) {
    for (final a in assets) {
      if ('${a['resource_uid']}' == uid) {
        return '${a['resource_name']} (${a['resource_code']})';
      }
    }
    return uid.trim().isEmpty ? '' : 'Asset';
  }

  String staffName(String uid) {
    for (final s in staff) {
      if ('${s['user_uid']}' == uid) return '${s['full_name']}';
    }
    return uid.trim().isEmpty ? '' : 'Staff member';
  }

  String supplierName(String uid) {
    for (final s in suppliers) {
      if ('${s['party_uid']}' == uid) return '${s['party_name']}';
    }
    return uid.trim().isEmpty ? '' : 'Supplier';
  }

  static Map<String, dynamic> parseDetails(Map<String, Object?> asset) {
    final raw = '${asset['details_json'] ?? ''}'.trim();
    if (raw.startsWith('{')) {
      try {
        return jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {}
    }
    return {'notes': raw};
  }

  /// Current custodian UID for an asset (null if unassigned / returned).
  String? currentCustodianUid(String assetUid) {
    for (final ev in events) {
      if ('${ev['resource_uid']}' != assetUid) continue;
      final kind = '${ev['event_kind']}';
      if (kind == 'ASSIGN') return ev['custodian_uid'] as String?;
      if (kind == 'RETURN' || kind == 'OFFBOARD_CLEAR') return null;
    }
    return null;
  }

  /// Live coverage eligibility status for an asset.
  String coverageStatus(String assetUid) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final in30d = now + (30 * 86400000);
    for (final ag in warrantyAmcContracts) {
      if ('${ag['resource_uid']}' != assetUid) continue;
      final st = '${ag['state']}';
      if (st != 'ACTIVE' && st != 'RENEWED') continue;
      final end = ModuleFoundation.number(ag['end_ms']);
      if (end < now) continue;
      if (end <= in30d) return 'EXPIRING (${ag['agreement_kind']})';
      return 'COVERED (${ag['agreement_kind']})';
    }
    return 'UNCOVERED';
  }

  /// Total Ownership Cost (paise) = Purchase Cost + Maintenance/Parts Charges + AMC Cost.
  int totalOwnershipCostPaise(String assetUid) {
    var total = 0;
    for (final a in assets) {
      if ('${a['resource_uid']}' == assetUid) {
        final d = parseDetails(a);
        total += ModuleFoundation.number(d['purchase_cost_paise']);
      }
    }
    for (final ag in warrantyAmcContracts) {
      if ('${ag['resource_uid']}' == assetUid) {
        total += ModuleFoundation.number(ag['cost_paise']);
      }
    }
    for (final ev in events) {
      if ('${ev['resource_uid']}' == assetUid &&
          const {'CHARGE_SOURCE', 'EXPENSE_HANDOFF', 'PARTS_HANDOFF'}
              .contains('${ev['event_kind']}')) {
        total += ModuleFoundation.number(ev['amount_paise']);
      }
    }
    return total;
  }

  /// Unacknowledged alerts (`ALERT` events without a matching `ALERT_ACK` for same `source_uid`).
  List<Map<String, Object?>> get alerts =>
      events.where((e) => '${e['event_kind']}' == 'ALERT').toList();

  Set<String> get acknowledgedAlertUids => events
      .where((e) => '${e['event_kind']}' == 'ALERT_ACK')
      .map((e) => '${e['source_uid']}')
      .toSet();

  List<Map<String, Object?>> get transferRequests => workItems
      .where((w) => '${w['source_kind']}' == 'ASSET_TRANSFER')
      .toList();

  List<Map<String, Object?>> get lifecycleRequests => workItems
      .where(
        (w) =>
            '${w['source_kind']}' == 'ASSET_REPLACEMENT' ||
            '${w['source_kind']}' == 'ASSET_RETIREMENT',
      )
      .toList();
}

class AssetsService {
  AssetsService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'assets',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  Future<AssetsSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final assets =
        p.canAny([
          AssetsFunctionKeys.overviewOpen,
          AssetsFunctionKeys.assetCount,
          AssetsFunctionKeys.branchAssetHealth,
          AssetsFunctionKeys.registerList,
          AssetsFunctionKeys.assignmentList,
          AssetsFunctionKeys.maintenanceList,
          AssetsFunctionKeys.warrantyList,
          AssetsFunctionKeys.lifecycleList,
          AssetsFunctionKeys.reportsAlerts,
        ])
        ? await txn.query(
            'biz_resources',
            where:
                "branch_id=? AND resource_type IN ('ASSET','EQUIPMENT')",
            whereArgs: [p.branchId],
            orderBy: 'resource_name ASC',
          )
        : <Map<String, Object?>>[];

    final jobs =
        p.canAny([
          AssetsFunctionKeys.maintenanceList,
          AssetsFunctionKeys.maintenanceDueSummary,
          AssetsFunctionKeys.reportFault,
          AssetsFunctionKeys.maintenanceCreate,
          AssetsFunctionKeys.preventivePlan,
          AssetsFunctionKeys.downtimeTracking,
        ])
        ? await txn.query(
            'ops_asset_jobs',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'opened_ms DESC',
            limit: 150,
          )
        : <Map<String, Object?>>[];

    final agreements =
        p.canAny([
          AssetsFunctionKeys.warrantyList,
          AssetsFunctionKeys.coverageDueSummary,
          AssetsFunctionKeys.coverageEligibility,
          AssetsFunctionKeys.warrantyCreate,
          AssetsFunctionKeys.amcRenewalDecision,
          AssetsFunctionKeys.lifecycleList,
          AssetsFunctionKeys.depreciationPolicy,
          AssetsFunctionKeys.totalOwnershipCost,
        ])
        ? await txn.query(
            'ops_asset_agreements',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'end_ms ASC',
            limit: 150,
          )
        : <Map<String, Object?>>[];

    final events =
        p.canAny([
          AssetsFunctionKeys.assignmentList,
          AssetsFunctionKeys.assignCustodian,
          AssetsFunctionKeys.returnAsset,
          AssetsFunctionKeys.offboardingAssetClearance,
          AssetsFunctionKeys.maintenanceChargeSource,
          AssetsFunctionKeys.expenseSourceHandoff,
          AssetsFunctionKeys.partsInventoryHandoff,
          AssetsFunctionKeys.createWarrantyClaim,
          AssetsFunctionKeys.totalOwnershipCost,
          AssetsFunctionKeys.assetSaleHandoff,
          AssetsFunctionKeys.reportsAlerts,
          AssetsFunctionKeys.outOfServiceAlert,
          AssetsFunctionKeys.acknowledgeAlert,
          AssetsFunctionKeys.localNotificationHandoff,
        ])
        ? await txn.query(
            'ops_asset_events',
            where: 'branch_id=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId],
            orderBy: 'event_ms DESC',
            limit: 200,
          )
        : <Map<String, Object?>>[];

    final workItems =
        p.canAny([
          AssetsFunctionKeys.interBranchTransferRequest,
          AssetsFunctionKeys.replacementRequest,
          AssetsFunctionKeys.retirementRequest,
        ])
        ? await txn.query(
            'ops_work_items',
            where:
                "branch_id=? AND source_kind IN ('ASSET_TRANSFER','ASSET_REPLACEMENT','ASSET_RETIREMENT') AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final staff = await ModuleFoundation.branchStaff(txn, p);
    final suppliers = await txn.rawQuery(
      'SELECT p.party_uid, p.party_name FROM mst_parties p WHERE '
      '${ModuleFoundation.partyScope('SUPPLIER')} '
      'AND p.is_active=1 ORDER BY p.party_name',
      ModuleFoundation.partyScopeArgs(p),
    );

    return AssetsSnapshot(
      policy: p,
      assets: assets,
      jobs: jobs,
      agreements: agreements,
      events: events,
      workItems: workItems,
      staff: staff,
      suppliers: suppliers,
    );
  });

  /// Registers a new asset/equipment (`assets.asset_register.register_asset`,
  /// optionally storing `purchase_reference` and `supplier_reference`).
  Future<String> saveAsset({
    required String name,
    String resourceType = 'ASSET',
    String? details,
    int purchaseCostPaise = 0,
    String? purchaseRef,
    String? supplierUid,
  }) async {
    final clean = ModuleFoundation.requiredNote(
      name,
      label: 'Asset name',
      max: 120,
    );
    final type = resourceType.trim().toUpperCase();
    if (!{'ASSET', 'EQUIPMENT'}.contains(type)) {
      throw const FormatException('Type must be ASSET or EQUIPMENT.');
    }
    ModuleFoundation.positiveAmount(purchaseCostPaise, allowZero: true);
    final db = await database.open();
    final policy = await foundation.loadPolicy();
    final uid = await foundation.newUid(db, 'ast');
    final code = await foundation.nextCode(
      db,
      table: 'biz_resources',
      column: 'resource_code',
      prefix: 'AST',
      branchId: policy.branchId,
    );
    final meta = <String, dynamic>{
      'notes': (details ?? '').trim(),
      'purchase_cost_paise': purchaseCostPaise,
      if (purchaseRef != null && purchaseRef.trim().isNotEmpty)
        'purchase_ref': purchaseRef.trim(),
      if (supplierUid != null && supplierUid.trim().isNotEmpty)
        'supplier_uid': supplierUid.trim(),
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.registerCreate,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'CREATE_ASSET',
      commandBody: {
        'action': 'register_asset',
        'fields': {
          'resource_uid': uid,
          'resource_type': type,
          'resource_code': code,
          'resource_name': clean,
          'meta': meta,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to register assets.');
        }
        if (meta.containsKey('purchase_ref')) {
          foundation.requireFunctions(p, [AssetsFunctionKeys.purchaseReference]);
        }
        if (meta.containsKey('supplier_uid')) {
          foundation.requireFunctions(p, [AssetsFunctionKeys.supplierReference]);
        }
        await txn.insert('biz_resources', {
          'resource_uid': uid,
          'branch_id': p.branchId,
          'resource_type': type,
          'resource_code': code,
          'resource_name': clean,
          'status': 'ACTIVE',
          'details_json': jsonEncode(meta),
        });
      },
    );
    return uid;
  }

  Future<void> _requireAsset(
    dynamic txn,
    ModulePolicySnapshot p,
    String assetUid,
  ) async {
    final rows = await txn.query(
      'biz_resources',
      columns: ['resource_uid'],
      where: 'branch_id=? AND resource_uid=?',
      whereArgs: [p.branchId, assetUid],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Asset not found in this branch.');
  }

  /// Assigns an asset to a staff custodian (`assets.asset_assignment.assign_custodian`).
  Future<void> assignCustodian({
    required String assetUid,
    required String custodianUid,
    String note = '',
  }) async {
    final uid = await foundation.newUid(await database.open(), 'asg');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.assignCustodian,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'ASSIGN_ASSET_CUSTODIAN',
      commandBody: {
        'action': 'assign_custodian',
        'fields': {'resource_uid': assetUid, 'custodian_uid': custodianUid},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to assign custodians.');
        }
        await _requireAsset(txn, p, assetUid);
        await ModuleFoundation.requireStaff(txn, p, custodianUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'ASSIGN',
          'actor_uid': '${p.actorUserId}',
          'custodian_uid': custodianUid,
          'source_uid': uid,
          'event_ms': now,
          'note': note.trim().isEmpty ? 'Assigned to staff' : note.trim(),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Records return of an assigned asset (`assets.asset_assignment.return_asset`).
  Future<void> returnAsset({
    required String assetUid,
    required String conditionNote,
  }) async {
    final note = ModuleFoundation.requiredNote(
      conditionNote,
      label: 'Return condition note',
    );
    final uid = await foundation.newUid(await database.open(), 'ret');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.returnAsset,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'RETURN_ASSET',
      commandBody: {
        'action': 'return_asset',
        'fields': {'resource_uid': assetUid, 'note': note},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'RETURN',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'note': note,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Requests an inter-branch asset transfer (`assets.asset_assignment.inter_branch_transfer_request`).
  Future<String> requestInterBranchTransfer({
    required String assetUid,
    required String targetBranchCode,
    required String reason,
  }) async {
    final peer = ModuleFoundation.requiredNote(
      targetBranchCode,
      label: 'Target branch code',
      max: 30,
    ).toUpperCase();
    final cleanReason = ModuleFoundation.requiredNote(reason, label: 'Transfer reason');
    final uid = await foundation.newUid(await database.open(), 'atr');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.interBranchTransferRequest,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'REQUEST_ASSET_TRANSFER',
      commandBody: {
        'action': 'request_transfer',
        'fields': {'resource_uid': assetUid, 'target_branch': peer},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'ASSET_TRANSFER',
          'source_uid': assetUid,
          'action_code': 'TRANSFER_ASSET',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'peer_branch_ref': peer,
          'reason': cleanReason,
          'request_key': 'ast-tr:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Approves or rejects an inter-branch asset transfer request.
  Future<void> reviewInterBranchTransfer({
    required String requestUid,
    required bool approve,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Decision note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.interBranchTransferRequest,
      domain: 'asset_ops',
      aggregateUid: requestUid,
      auditAction: approve
          ? 'APPROVE_ASSET_TRANSFER'
          : 'REJECT_ASSET_TRANSFER',
      commandBody: {
        'action': 'review_transfer',
        'fields': {'request_uid': requestUid, 'approve': approve},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to review asset transfers.',
          );
        }
        final rows = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND record_uid=? AND source_kind='ASSET_TRANSFER' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, requestUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending asset transfer request not found.');
        }
        final wi = rows.single;
        final decidedBy = '${wi['requested_by']}' == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': '${wi['reason'] ?? ''} | $cleanNote',
            'record_version': ModuleFoundation.number(wi['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, requestUid],
        );
      },
    );
  }

  /// Records offboarding asset clearance (`assets.asset_assignment.offboarding_asset_clearance`).
  Future<void> recordOffboardingClearance({
    required String assetUid,
    required String staffUid,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Clearance note');
    final uid = await foundation.newUid(await database.open(), 'ocl');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.offboardingAssetClearance,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'OFFBOARDING_ASSET_CLEARANCE',
      commandBody: {
        'action': 'offboarding_clearance',
        'fields': {'resource_uid': assetUid, 'staff_uid': staffUid},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required for offboarding asset clearance.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'OFFBOARD_CLEAR',
          'actor_uid': '${p.actorUserId}',
          'custodian_uid': staffUid,
          'source_uid': uid,
          'event_ms': now,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Reports an equipment fault (`assets.maintenance.report_fault`) and optionally marks Out of Service.
  Future<String> reportFault({
    required String assetUid,
    required String faultSummary,
    bool markOutOfService = true,
  }) async {
    final summary = ModuleFoundation.requiredNote(
      faultSummary,
      label: 'Fault summary',
    );
    final uid = await foundation.newUid(await database.open(), 'flt');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.reportFault,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'REPORT_ASSET_FAULT',
      commandBody: {
        'action': 'report_fault',
        'fields': {
          'resource_uid': assetUid,
          'summary': summary,
          'out_of_service': markOutOfService,
        },
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_jobs', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'job_kind': 'FAULT',
          'state': 'OPEN',
          'opened_ms': now,
          'planned_ms': now,
          'note': summary,
          'record_version': 1,
          'modified_at_ms': now,
        });
        if (markOutOfService) {
          await txn.update(
            'biz_resources',
            {'status': 'OUT_OF_SERVICE'},
            where: 'branch_id=? AND resource_uid=?',
            whereArgs: [p.branchId, assetUid],
          );
          final alUid = await foundation.newUid(txn, 'alt');
          await txn.insert('ops_asset_events', {
            'branch_id': p.branchId,
            'record_uid': alUid,
            'resource_uid': assetUid,
            'event_kind': 'ALERT',
            'actor_uid': '${p.actorUserId}',
            'source_uid': uid,
            'event_ms': now,
            'note': 'OUT_OF_SERVICE: $summary',
            'record_version': 1,
            'modified_at_ms': now,
          });
        }
      },
    );
    return uid;
  }

  /// Creates a maintenance work order (`assets.maintenance.create_work_order`).
  Future<String> scheduleMaintenance({
    required String assetUid,
    required String title,
    int costPaise = 0,
    int inDays = 7,
  }) async {
    final cleanTitle = ModuleFoundation.requiredNote(
      title,
      label: 'Maintenance description',
    );
    final uid = await foundation.newUid(await database.open(), 'ajob');
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.maintenanceCreate,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'SCHEDULE_ASSET_MAINTENANCE',
      commandBody: {
        'action': 'create_work_order',
        'fields': {
          'record_uid': uid,
          'resource_uid': assetUid,
          'note': cleanTitle,
          'cost_paise': costPaise,
        },
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_jobs', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'job_kind': 'WORK_ORDER',
          'state': 'OPEN',
          'opened_ms': nowMs,
          'planned_ms': nowMs + (inDays * 86400000),
          'note': cleanTitle,
          'record_version': 1,
          'modified_at_ms': nowMs,
        });
      },
    );
    return uid;
  }

  /// Creates a preventive maintenance plan (`assets.maintenance.preventive_plan`).
  Future<String> createPreventivePlan({
    required String assetUid,
    required String planTitle,
    required int intervalDays,
  }) async {
    final clean = ModuleFoundation.requiredNote(
      planTitle,
      label: 'Preventive plan title',
    );
    if (intervalDays <= 0 || intervalDays > 365) {
      throw const FormatException('Interval days must be 1 to 365.');
    }
    final uid = await foundation.newUid(await database.open(), 'pmp');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.preventivePlan,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'CREATE_PREVENTIVE_PLAN',
      commandBody: {
        'action': 'preventive_plan',
        'fields': {
          'resource_uid': assetUid,
          'title': clean,
          'interval_days': intervalDays,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to create preventive plans.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_jobs', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'job_kind': 'PREVENTIVE',
          'state': 'OPEN',
          'opened_ms': now,
          'planned_ms': now + (intervalDays * 86400000),
          'note': '$clean (Every ${intervalDays}d)',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Assigns a technician to a maintenance job (`assets.maintenance.assign_technician`).
  Future<void> assignTechnician({
    required String jobUid,
    required String technicianUid,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.assignTechnician,
      domain: 'asset_ops',
      aggregateUid: jobUid,
      auditAction: 'ASSIGN_TECHNICIAN',
      commandBody: {
        'action': 'assign_technician',
        'fields': {'job_uid': jobUid, 'technician_uid': technicianUid},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor authority required to assign technicians.');
        }
        await ModuleFoundation.requireStaff(txn, p, technicianUid);
        final rows = await txn.query(
          'ops_asset_jobs',
          where:
              "branch_id=? AND record_uid=? AND state!='COMPLETED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, jobUid],
        );
        if (rows.length != 1) throw StateError('Open maintenance job not found.');
        await txn.update(
          'ops_asset_jobs',
          {
            'technician_uid': technicianUid,
            'state': 'IN_PROGRESS',
            'record_version':
                ModuleFoundation.number(rows.single['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, jobUid],
        );
      },
    );
  }

  /// Completes a maintenance job & tracks downtime (`assets.maintenance.downtime_tracking`).
  Future<void> completeJobWithDowntime({
    required String jobUid,
    required int downtimeMinutes,
    required String completionNote,
  }) async {
    if (downtimeMinutes < 0) {
      throw const FormatException('Downtime minutes cannot be negative.');
    }
    final note = ModuleFoundation.requiredNote(
      completionNote,
      label: 'Completion note',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.downtimeTracking,
      domain: 'asset_ops',
      aggregateUid: jobUid,
      auditAction: 'COMPLETE_MAINTENANCE_JOB',
      commandBody: {
        'action': 'complete_job',
        'fields': {'job_uid': jobUid, 'downtime_min': downtimeMinutes},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_asset_jobs',
          where:
              "branch_id=? AND record_uid=? AND state!='COMPLETED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, jobUid],
        );
        if (rows.length != 1) throw StateError('Open maintenance job not found.');
        final j = rows.single;
        await txn.update(
          'ops_asset_jobs',
          {
            'state': 'COMPLETED',
            'completed_ms': now,
            'downtime_ms': downtimeMinutes * 60000,
            'note': '${j['note'] ?? ''} | Done (${downtimeMinutes}m): $note',
            'record_version': ModuleFoundation.number(j['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, jobUid],
        );
        await txn.update(
          'biz_resources',
          {'status': 'ACTIVE'},
          where: "branch_id=? AND resource_uid=? AND status='OUT_OF_SERVICE'",
          whereArgs: [p.branchId, j['resource_uid']],
        );
      },
    );
  }

  /// Records maintenance charge source (`assets.maintenance.maintenance_charge_source`).
  Future<void> recordMaintenanceChargeSource({
    required String assetUid,
    required String chargeSource,
    required int amountPaise,
    required String note,
  }) async {
    final src = chargeSource.trim().toUpperCase();
    if (!{'WARRANTY', 'AMC', 'BRANCH_EXPENSE', 'VENDOR'}.contains(src)) {
      throw const FormatException(
        'Charge source must be WARRANTY, AMC, BRANCH_EXPENSE, or VENDOR.',
      );
    }
    ModuleFoundation.positiveAmount(amountPaise, allowZero: true);
    final clean = ModuleFoundation.requiredNote(note, label: 'Charge note');
    final uid = await foundation.newUid(await database.open(), 'chg');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.maintenanceChargeSource,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'RECORD_MAINTENANCE_CHARGE_SOURCE',
      commandBody: {
        'action': 'charge_source',
        'fields': {
          'resource_uid': assetUid,
          'source': src,
          'amount_paise': amountPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to assign maintenance charge source.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'CHARGE_SOURCE',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'amount_paise': amountPaise,
          'note': '$src · $clean',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Hands off a maintenance cost to Expenses (`assets.maintenance.expense_source_handoff`).
  Future<void> handoffMaintenanceExpense({
    required String assetUid,
    required int amountPaise,
    required String expenseRef,
    String? jobUid,
  }) async {
    ModuleFoundation.positiveAmount(amountPaise);
    final ref = ModuleFoundation.requiredNote(
      expenseRef,
      label: 'Expense reference',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'exh');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.expenseSourceHandoff,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'MAINTENANCE_EXPENSE_HANDOFF',
      commandBody: {
        'action': 'expense_handoff',
        'fields': {
          'resource_uid': assetUid,
          'amount_paise': amountPaise,
          'ref': ref,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required for expense handoffs.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'EXPENSE_HANDOFF',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'amount_paise': amountPaise,
          'note': 'Expense handoff: $ref',
          'record_version': 1,
          'modified_at_ms': now,
        });
        if (jobUid != null && jobUid.isNotEmpty) {
          await txn.update(
            'ops_asset_jobs',
            {'expense_uid': ref, 'modified_at_ms': now},
            where: 'branch_id=? AND record_uid=?',
            whereArgs: [p.branchId, jobUid],
          );
        }
      },
    );
  }

  /// Logs spare parts consumed from Inventory (`assets.maintenance.parts_inventory_handoff`).
  Future<void> handoffPartsFromInventory({
    required String assetUid,
    required String partSummary,
    required int costPaise,
  }) async {
    final part = ModuleFoundation.requiredNote(
      partSummary,
      label: 'Spare part summary',
    );
    ModuleFoundation.positiveAmount(costPaise, allowZero: true);
    final uid = await foundation.newUid(await database.open(), 'prt');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.partsInventoryHandoff,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'PARTS_INVENTORY_HANDOFF',
      commandBody: {
        'action': 'parts_handoff',
        'fields': {'resource_uid': assetUid, 'part': part, 'cost_paise': costPaise},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'PARTS_HANDOFF',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'amount_paise': costPaise,
          'note': 'Parts issue: $part',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Creates a Warranty or AMC contract (`assets.warranty_amc.amc_contract`).
  Future<String> saveAgreement({
    required String assetUid,
    required String agreementKind,
    required int durationMonths,
    required int costPaise,
    required String contractRef,
    String? supplierUid,
  }) async {
    final kind = agreementKind.trim().toUpperCase();
    if (!{'WARRANTY', 'AMC'}.contains(kind)) {
      throw const FormatException('Agreement kind must be WARRANTY or AMC.');
    }
    if (durationMonths <= 0 || durationMonths > 120) {
      throw const FormatException('Duration must be 1 to 120 months.');
    }
    ModuleFoundation.positiveAmount(costPaise, allowZero: true);
    final ref = ModuleFoundation.requiredNote(
      contractRef,
      label: 'Contract reference',
      max: 80,
    );
    final uid = await foundation.newUid(await database.open(), 'agr');
    final now = DateTime.now().millisecondsSinceEpoch;
    final endMs = now + (durationMonths * 30 * 86400000);
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.warrantyCreate,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'SAVE_ASSET_AGREEMENT',
      commandBody: {
        'action': 'save_agreement',
        'fields': {
          'resource_uid': assetUid,
          'kind': kind,
          'months': durationMonths,
          'cost_paise': costPaise,
          'ref': ref,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to register warranty/AMC contracts.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        if (supplierUid != null && supplierUid.trim().isNotEmpty) {
          await ModuleFoundation.requireParty(
            txn,
            p,
            supplierUid.trim(),
            'SUPPLIER',
          );
        }
        await txn.insert('ops_asset_agreements', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'agreement_kind': kind,
          'party_uid': supplierUid != null && supplierUid.trim().isNotEmpty
              ? supplierUid.trim()
              : null,
          'start_ms': now,
          'end_ms': endMs,
          'cost_paise': costPaise,
          'useful_months': durationMonths,
          'contract_ref': ref,
          'state': 'ACTIVE',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Creates a warranty claim (`assets.warranty_amc.create_warranty_claim`).
  Future<void> createWarrantyClaim({
    required String assetUid,
    required String claimRef,
    required int claimAmountPaise,
    required String issueNote,
  }) async {
    final ref = ModuleFoundation.requiredNote(
      claimRef,
      label: 'Claim reference',
      max: 60,
    );
    final note = ModuleFoundation.requiredNote(issueNote, label: 'Claim issue');
    ModuleFoundation.positiveAmount(claimAmountPaise, allowZero: true);
    final uid = await foundation.newUid(await database.open(), 'wcl');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.createWarrantyClaim,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'CREATE_WARRANTY_CLAIM',
      commandBody: {
        'action': 'warranty_claim',
        'fields': {'resource_uid': assetUid, 'ref': ref},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'WARRANTY_CLAIM',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'amount_paise': claimAmountPaise,
          'note': '$ref · $note',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Records AMC renewal decision (`assets.warranty_amc.amc_renewal_decision`).
  Future<void> recordAmcRenewalDecision({
    required String agreementUid,
    required bool renew,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.amcRenewalDecision,
      domain: 'asset_ops',
      aggregateUid: agreementUid,
      auditAction: renew ? 'RENEW_AMC_CONTRACT' : 'DECLINE_AMC_RENEWAL',
      commandBody: {
        'action': 'amc_renewal',
        'fields': {'agreement_uid': agreementUid, 'renew': renew},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required for AMC renewal decisions.',
          );
        }
        final rows = await txn.query(
          'ops_asset_agreements',
          where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
          whereArgs: [p.branchId, agreementUid],
        );
        if (rows.length != 1) throw StateError('AMC agreement not found.');
        final ag = rows.single;
        final currentEnd = ModuleFoundation.number(ag['end_ms']);
        await txn.update(
          'ops_asset_agreements',
          {
            'state': renew ? 'RENEWED' : 'DECLINED',
            if (renew) 'end_ms': currentEnd + (365 * 86400000),
            'record_version': ModuleFoundation.number(ag['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, agreementUid],
        );
      },
    );
  }

  /// Saves a straight-line depreciation policy (`assets.asset_lifecycle.depreciation_policy`).
  Future<void> saveDepreciationPolicy({
    required String assetUid,
    required int costPaise,
    required int residualPaise,
    required int usefulMonths,
  }) async {
    ModuleFoundation.positiveAmount(costPaise);
    ModuleFoundation.positiveAmount(residualPaise, allowZero: true);
    if (residualPaise > costPaise) {
      throw const FormatException('Residual value cannot exceed asset cost.');
    }
    if (usefulMonths <= 0 || usefulMonths > 360) {
      throw const FormatException('Useful life must be 1 to 360 months.');
    }
    final uid = await foundation.newUid(await database.open(), 'dep');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.depreciationPolicy,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'SAVE_DEPRECIATION_POLICY',
      commandBody: {
        'action': 'depreciation_policy',
        'fields': {
          'resource_uid': assetUid,
          'cost_paise': costPaise,
          'residual_paise': residualPaise,
          'useful_months': usefulMonths,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to configure depreciation policy.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_agreements', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'agreement_kind': 'DEPRECIATION',
          'start_ms': now,
          'end_ms': now + (usefulMonths * 30 * 86400000),
          'cost_paise': costPaise,
          'residual_paise': residualPaise,
          'useful_months': usefulMonths,
          'contract_ref': 'SLM-$usefulMonths',
          'state': 'ACTIVE',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Submits a replacement or retirement request
  /// (`assets.asset_lifecycle.replacement_request` / `assets.asset_lifecycle.retirement_request`).
  Future<String> requestLifecycleAction({
    required String assetUid,
    required String kind,
    required String reason,
    int estimatedPaise = 0,
  }) async {
    final k = kind.trim().toUpperCase();
    if (!{'REPLACEMENT', 'RETIREMENT'}.contains(k)) {
      throw const FormatException('Kind must be REPLACEMENT or RETIREMENT.');
    }
    final clean = ModuleFoundation.requiredNote(reason, label: 'Request reason');
    ModuleFoundation.positiveAmount(estimatedPaise, allowZero: true);
    final uid = await foundation.newUid(await database.open(), 'lcr');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: k == 'REPLACEMENT'
          ? AssetsFunctionKeys.replacementRequest
          : AssetsFunctionKeys.retirementRequest,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'REQUEST_ASSET_$k',
      commandBody: {
        'action': 'lifecycle_request',
        'fields': {'resource_uid': assetUid, 'kind': k, 'reason': clean},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'ASSET_$k',
          'source_uid': assetUid,
          'action_code': k,
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'amount_paise': estimatedPaise,
          'reason': clean,
          'request_key': 'ast-lc:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Approves or rejects a replacement/retirement request.
  Future<void> reviewLifecycleRequest({
    required String requestUid,
    required String kind,
    required bool approve,
    required String note,
  }) async {
    final k = kind.trim().toUpperCase();
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Decision note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: k == 'REPLACEMENT'
          ? AssetsFunctionKeys.replacementRequest
          : AssetsFunctionKeys.retirementRequest,
      domain: 'asset_ops',
      aggregateUid: requestUid,
      auditAction: approve ? 'APPROVE_ASSET_$k' : 'REJECT_ASSET_$k',
      commandBody: {
        'action': 'review_lifecycle',
        'fields': {'request_uid': requestUid, 'approve': approve},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to review lifecycle requests.',
          );
        }
        final rows = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND record_uid=? AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, requestUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending lifecycle request not found.');
        }
        final wi = rows.single;
        final decidedBy = '${wi['requested_by']}' == '${p.actorUserId}'
            ? '${p.actorUserId}:owner_override'
            : '${p.actorUserId}';
        await txn.update(
          'ops_work_items',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'decided_by': decidedBy,
            'decided_at_ms': now,
            'reason': '${wi['reason'] ?? ''} | $cleanNote',
            'record_version': ModuleFoundation.number(wi['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, requestUid],
        );
        if (approve && wi['source_kind'] == 'ASSET_RETIREMENT') {
          await txn.update(
            'biz_resources',
            {'status': 'RETIRED'},
            where: 'branch_id=? AND resource_uid=?',
            whereArgs: [p.branchId, wi['source_uid']],
          );
        }
      },
    );
  }

  /// Records asset sale / disposal handoff (`assets.asset_lifecycle.asset_sale_handoff`).
  Future<void> recordAssetSaleHandoff({
    required String assetUid,
    required String buyerName,
    required int saleAmountPaise,
    required String refNote,
  }) async {
    final buyer = ModuleFoundation.requiredNote(buyerName, label: 'Buyer name');
    ModuleFoundation.positiveAmount(saleAmountPaise, allowZero: true);
    final ref = ModuleFoundation.requiredNote(refNote, label: 'Sale reference');
    final uid = await foundation.newUid(await database.open(), 'asl');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.assetSaleHandoff,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'ASSET_SALE_HANDOFF',
      commandBody: {
        'action': 'sale_handoff',
        'fields': {
          'resource_uid': assetUid,
          'buyer': buyer,
          'amount_paise': saleAmountPaise,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required for asset sale handoffs.',
          );
        }
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'SALE_HANDOFF',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'amount_paise': saleAmountPaise,
          'note': 'Sold to $buyer · $ref',
          'record_version': 1,
          'modified_at_ms': now,
        });
        await txn.update(
          'biz_resources',
          {'status': 'SOLD'},
          where: 'branch_id=? AND resource_uid=?',
          whereArgs: [p.branchId, assetUid],
        );
      },
    );
  }

  /// Raises an Out-of-Service alert (`assets.reports_alerts.out_of_service_alert`).
  Future<String> raiseOutOfServiceAlert({
    required String assetUid,
    required String message,
  }) async {
    final msg = ModuleFoundation.requiredNote(message, label: 'Alert message');
    final uid = await foundation.newUid(await database.open(), 'oos');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.outOfServiceAlert,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'RAISE_OOS_ALERT',
      commandBody: {
        'action': 'oos_alert',
        'fields': {'resource_uid': assetUid, 'message': msg},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.update(
          'biz_resources',
          {'status': 'OUT_OF_SERVICE'},
          where: 'branch_id=? AND resource_uid=?',
          whereArgs: [p.branchId, assetUid],
        );
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'ALERT',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'note': msg,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Acknowledges an asset alert (`assets.reports_alerts.acknowledge_alert`).
  Future<void> acknowledgeAlert({
    required String assetUid,
    required String alertSourceUid,
    required String note,
  }) async {
    final clean = ModuleFoundation.requiredNote(note, label: 'Acknowledgement note');
    final uid = await foundation.newUid(await database.open(), 'ack');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.acknowledgeAlert,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'ACKNOWLEDGE_ASSET_ALERT',
      commandBody: {
        'action': 'acknowledge_alert',
        'fields': {'alert_source_uid': alertSourceUid, 'note': clean},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'ALERT_ACK',
          'actor_uid': '${p.actorUserId}',
          'source_uid': alertSourceUid,
          'event_ms': now,
          'note': clean,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Hands off an asset alert to local notifications (`assets.reports_alerts.local_notification_handoff`).
  Future<void> handoffLocalNotification({
    required String assetUid,
    required String title,
  }) async {
    final clean = ModuleFoundation.requiredNote(title, label: 'Notification title');
    final uid = await foundation.newUid(await database.open(), 'ntf');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: AssetsFunctionKeys.localNotificationHandoff,
      domain: 'asset_ops',
      aggregateUid: uid,
      auditAction: 'ASSET_LOCAL_NOTIFICATION_HANDOFF',
      commandBody: {
        'action': 'local_notification',
        'fields': {'resource_uid': assetUid, 'title': clean},
      },
      writeLocal: (txn, p) async {
        await _requireAsset(txn, p, assetUid);
        await txn.insert('ops_asset_events', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'resource_uid': assetUid,
          'event_kind': 'NOTIFY_HANDOFF',
          'actor_uid': '${p.actorUserId}',
          'source_uid': uid,
          'event_ms': now,
          'note': 'Local alert queued: $clean',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }
}
