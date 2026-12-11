import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 18 canonical `branches.*` function keys matching Hosting SQL catalog.
abstract final class BranchesFunctionKeys {
  static const currentBranchIdentity =
      'branches.overview.current_branch_identity';
  static const contactSummary = 'branches.overview.contact_summary';
  static const profileView = 'branches.branch_management.profile_view';
  static const branchCodeReadonly =
      'branches.branch_management.branch_code_readonly';
  static const currentRoster = 'branches.staff_allocation.current_roster';
  static const temporaryTransferRequest =
      'branches.staff_allocation.temporary_transfer_request';
  static const openingHours = 'branches.branch_configuration.opening_hours';
  static const receiptBranding =
      'branches.branch_configuration.receipt_branding';
  static const invoicePrefix = 'branches.branch_configuration.invoice_prefix';
  static const printerBinding = 'branches.branch_configuration.printer_binding';
  static const allowedPaymentMethods =
      'branches.branch_configuration.allowed_payment_methods';
  static const serviceMode = 'branches.branch_configuration.service_mode';
  static const statusTimeline = 'branches.stock_transfer.status_timeline';
  static const inboundInbox = 'branches.stock_transfer.inbound_inbox';
  static const receiptDiscrepancy =
      'branches.stock_transfer.receipt_discrepancy';
  static const confirmDispatch = 'branches.stock_transfer.confirm_dispatch';
  static const confirmReceipt = 'branches.stock_transfer.confirm_receipt';
  static const operationalReadiness =
      'branches.branch_performance.operational_readiness';

  static const all = <String>[
    currentBranchIdentity,
    contactSummary,
    profileView,
    branchCodeReadonly,
    currentRoster,
    temporaryTransferRequest,
    openingHours,
    receiptBranding,
    invoicePrefix,
    printerBinding,
    allowedPaymentMethods,
    serviceMode,
    statusTimeline,
    inboundInbox,
    receiptDiscrepancy,
    confirmDispatch,
    confirmReceipt,
    operationalReadiness,
  ];
}

class ReadinessCheckItem {
  const ReadinessCheckItem({
    required this.label,
    required this.ready,
    required this.detail,
  });

  final String label;
  final bool ready;
  final String detail;
}

class BranchesSnapshot {
  const BranchesSnapshot({
    required this.policy,
    required this.branches,
    required this.transfers,
    required this.staffCount,
    this.staff = const [],
    this.staffTransferRequests = const [],
    this.configs = const {},
    this.contactSummary = const {},
    this.deviceCount = 0,
    this.openRegisterCount = 0,
    this.activeCatalogCount = 0,
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> branches;
  final List<Map<String, Object?>> transfers;
  final int staffCount;
  final List<Map<String, Object?>> staff;
  final List<Map<String, Object?>> staffTransferRequests;
  final Map<String, Map<String, dynamic>> configs;
  final Map<String, dynamic> contactSummary;
  final int deviceCount;
  final int openRegisterCount;
  final int activeCatalogCount;

  Map<String, Object?>? get currentBranch => branches.firstOrNull;

  List<Map<String, Object?>> get inboundTransfers => transfers
      .where(
        (t) =>
            '${t['state']}' == 'INBOUND' ||
            '${t['counterparty_ref'] ?? ''}'.startsWith('IN <-'),
      )
      .toList();

  int get discrepancyCount =>
      transfers.where((t) => '${t['state']}' == 'DISCREPANCY').length;

  int get pendingStaffTransfersCount => staffTransferRequests
      .where((r) => '${r['state']}' == 'REQUESTED')
      .length;

  String staffName(String userUid) {
    for (final s in staff) {
      if ('${s['user_uid']}' == userUid) return '${s['full_name']}';
    }
    return userUid.trim().isEmpty ? '' : 'Staff member';
  }

  List<ReadinessCheckItem> get readinessChecks => [
    ReadinessCheckItem(
      label: 'Branch Identity & License',
      ready: currentBranch != null && !policy.deviceLocked,
      detail: '${policy.branchName} · ${policy.planName}',
    ),
    ReadinessCheckItem(
      label: 'Staff Roster Assigned',
      ready: staffCount > 0,
      detail: '$staffCount active branch staff',
    ),
    ReadinessCheckItem(
      label: 'Opening Hours Configured',
      ready: configs.containsKey('opening_hours'),
      detail: configs.containsKey('opening_hours')
          ? '${configs['opening_hours']!['open']} - ${configs['opening_hours']!['close']}'
          : 'Not configured',
    ),
    ReadinessCheckItem(
      label: 'Invoice Prefix & Branding',
      ready:
          configs.containsKey('invoice_prefix') &&
          configs.containsKey('receipt_branding'),
      detail: configs.containsKey('invoice_prefix')
          ? 'Prefix: ${configs['invoice_prefix']!['prefix']}'
          : 'Prefix or branding missing',
    ),
    ReadinessCheckItem(
      label: 'Printer & Payment Methods',
      ready:
          configs.containsKey('printer_binding') &&
          configs.containsKey('allowed_payment_methods'),
      detail: configs.containsKey('printer_binding')
          ? '${configs['printer_binding']!['printer_name']}'
          : 'Configure printer & payments',
    ),
    ReadinessCheckItem(
      label: 'Service Mode Selected',
      ready: configs.containsKey('service_mode'),
      detail: configs.containsKey('service_mode')
          ? '${configs['service_mode']!['mode']}'
          : 'Not configured',
    ),
    ReadinessCheckItem(
      label: 'Stock Transfer Discrepancies',
      ready: discrepancyCount == 0,
      detail: discrepancyCount == 0
          ? 'No open discrepancies'
          : '$discrepancyCount discrepancy flagged',
    ),
  ];

  int get readinessPercent {
    final checks = readinessChecks;
    if (checks.isEmpty) return 0;
    final passed = checks.where((c) => c.ready).length;
    return ((passed * 100) / checks.length).round();
  }
}

class BranchesService {
  BranchesService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'branches',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  Future<BranchesSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final branches =
        p.canAny([
          BranchesFunctionKeys.currentBranchIdentity,
          BranchesFunctionKeys.profileView,
          BranchesFunctionKeys.branchCodeReadonly,
          BranchesFunctionKeys.contactSummary,
          BranchesFunctionKeys.operationalReadiness,
        ])
        ? await txn.query(
            'org_branches',
            where: 'branch_id=? AND tenant_uid=? AND deleted_at_ms IS NULL',
            whereArgs: [p.branchId, p.tenantUid],
          )
        : <Map<String, Object?>>[];

    final transfers =
        p.canAny([
          BranchesFunctionKeys.statusTimeline,
          BranchesFunctionKeys.inboundInbox,
          BranchesFunctionKeys.receiptDiscrepancy,
          BranchesFunctionKeys.confirmDispatch,
          BranchesFunctionKeys.confirmReceipt,
          BranchesFunctionKeys.operationalReadiness,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='TRANSFER' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC,record_uid',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final employees = await ModuleFoundation(
      database,
      moduleCode: 'employees',
    ).loadPolicyInTransaction(txn);
    final staff =
        p.canAny([
              BranchesFunctionKeys.currentRoster,
              BranchesFunctionKeys.temporaryTransferRequest,
              BranchesFunctionKeys.operationalReadiness,
            ]) &&
            employees.can('employees.overview.branch_staff_count')
        ? await ModuleFoundation.branchStaff(txn, p)
        : <Map<String, Object?>>[];

    final staffTransferRequests =
        p.can(BranchesFunctionKeys.temporaryTransferRequest)
        ? await txn.query(
            'ops_work_items',
            where:
                "branch_id=? AND source_kind='STAFF_TEMP_TRANSFER' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'modified_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final configRows =
        p.canAny([
          BranchesFunctionKeys.openingHours,
          BranchesFunctionKeys.receiptBranding,
          BranchesFunctionKeys.invoicePrefix,
          BranchesFunctionKeys.printerBinding,
          BranchesFunctionKeys.allowedPaymentMethods,
          BranchesFunctionKeys.serviceMode,
          BranchesFunctionKeys.contactSummary,
          BranchesFunctionKeys.operationalReadiness,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind IN ('BR_CONFIG','BR_CONTACT') AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms ASC',
          )
        : <Map<String, Object?>>[];

    final configs = <String, Map<String, dynamic>>{};
    var contact = <String, dynamic>{};
    for (final row in configRows) {
      try {
        final decoded =
            jsonDecode('${row['note'] ?? '{}'}') as Map<String, dynamic>;
        if (row['step_kind'] == 'BR_CONTACT') {
          contact = decoded;
        } else {
          final key = '${row['counterparty_ref'] ?? ''}';
          if (key.isNotEmpty) configs[key] = decoded;
        }
      } catch (_) {}
    }

    var deviceCount = 0;
    var openRegisterCount = 0;
    var activeCatalogCount = 0;
    if (p.canAny([
      BranchesFunctionKeys.profileView,
      BranchesFunctionKeys.operationalReadiness,
    ])) {
      deviceCount = ModuleFoundation.number(
        (await txn.rawQuery(
          "SELECT COUNT(*) AS n FROM org_devices WHERE branch_id=? AND status='active'",
          [p.branchId],
        )).single['n'],
      );
      openRegisterCount = ModuleFoundation.number(
        (await txn.rawQuery(
          "SELECT COUNT(*) AS n FROM fin_cash_sessions WHERE branch_id=? AND status='OPEN' AND deleted_at_ms IS NULL",
          [p.branchId],
        )).single['n'],
      );
      activeCatalogCount = ModuleFoundation.number(
        (await txn.rawQuery(
          'SELECT COUNT(*) AS n FROM mst_branch_items WHERE branch_id=? AND is_available=1 AND deleted_at_ms IS NULL',
          [p.branchId],
        )).single['n'],
      );
    }

    return BranchesSnapshot(
      policy: p,
      branches: branches,
      transfers: transfers,
      staffCount: staff.length,
      staff: staff,
      staffTransferRequests: staffTransferRequests,
      configs: configs,
      contactSummary: contact,
      deviceCount: deviceCount,
      openRegisterCount: openRegisterCount,
      activeCatalogCount: activeCatalogCount,
    );
  });

  /// Preserves strict Inventory transfer ownership contract tested in `common_engines_test.dart`.
  Future<void> createTransferRequest({
    required String targetBranchCode,
    required String notes,
  }) async {
    throw UnsupportedError(
      'Use the approved addressed Inventory transfer workflow.',
    );
  }

  /// Updates branch contact summary (`branches.overview.contact_summary`).
  Future<void> saveContactSummary({
    required String phone,
    required String email,
    required String managerName,
    required String address,
  }) async {
    final cleanPhone = ModuleFoundation.requiredNote(
      phone,
      label: 'Branch phone',
      max: 30,
    );
    final cleanAddr = ModuleFoundation.requiredNote(
      address,
      label: 'Branch address',
      max: 240,
    );
    final uid = await foundation.newUid(await database.open(), 'bct');
    final now = DateTime.now().millisecondsSinceEpoch;
    final payload = {
      'phone': cleanPhone,
      'email': email.trim(),
      'manager': managerName.trim(),
      'address': cleanAddr,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.contactSummary,
      domain: 'branch_ops',
      aggregateUid: uid,
      auditAction: 'UPDATE_BRANCH_CONTACT',
      commandBody: {'action': 'contact_summary', 'fields': payload},
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to update branch contact details.',
          );
        }
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'BR_CONTACT',
          'counterparty_ref': 'contact_summary',
          'state': 'ACTIVE',
          'request_key': 'br-ct:$uid',
          'occurred_at_ms': now,
          'note': jsonEncode(payload),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  Future<void> _saveConfig({
    required String canonicalKey,
    required String configKey,
    required String auditAction,
    required Map<String, dynamic> payload,
  }) async {
    final uid = await foundation.newUid(await database.open(), 'bcfg');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: canonicalKey,
      domain: 'branch_ops',
      aggregateUid: uid,
      auditAction: auditAction,
      commandBody: {'action': configKey, 'fields': payload},
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to change branch configuration.',
          );
        }
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'BR_CONFIG',
          'counterparty_ref': configKey,
          'state': 'ACTIVE',
          'request_key': 'br-cfg:$uid',
          'occurred_at_ms': now,
          'note': jsonEncode(payload),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Configures branch opening hours (`branches.branch_configuration.opening_hours`).
  Future<void> saveOpeningHours({
    required String openTime,
    required String closeTime,
    String closedDays = 'None',
  }) async {
    final open = ModuleFoundation.requiredNote(openTime, label: 'Open time', max: 20);
    final close = ModuleFoundation.requiredNote(closeTime, label: 'Close time', max: 20);
    await _saveConfig(
      canonicalKey: BranchesFunctionKeys.openingHours,
      configKey: 'opening_hours',
      auditAction: 'SAVE_OPENING_HOURS',
      payload: {
        'open': open,
        'close': close,
        'closed_days': closedDays.trim().isEmpty ? 'None' : closedDays.trim(),
      },
    );
  }

  /// Configures receipt header/footer branding (`branches.branch_configuration.receipt_branding`).
  Future<void> saveReceiptBranding({
    required String headerTitle,
    String tagline = '',
    String footerNote = 'Thank you! Visit again.',
  }) async {
    final header = ModuleFoundation.requiredNote(
      headerTitle,
      label: 'Receipt header',
      max: 80,
    );
    await _saveConfig(
      canonicalKey: BranchesFunctionKeys.receiptBranding,
      configKey: 'receipt_branding',
      auditAction: 'SAVE_RECEIPT_BRANDING',
      payload: {
        'header': header,
        'tagline': tagline.trim(),
        'footer': footerNote.trim(),
      },
    );
  }

  /// Configures branch invoice prefix (`branches.branch_configuration.invoice_prefix`).
  Future<void> saveInvoicePrefix({required String prefix}) async {
    final clean = prefix.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9-]{2,14}$').hasMatch(clean)) {
      throw const FormatException(
        'Prefix must be 2-14 uppercase letters, digits, or hyphens.',
      );
    }
    await _saveConfig(
      canonicalKey: BranchesFunctionKeys.invoicePrefix,
      configKey: 'invoice_prefix',
      auditAction: 'SAVE_INVOICE_PREFIX',
      payload: {'prefix': clean},
    );
  }

  /// Configures branch thermal/POS printer binding (`branches.branch_configuration.printer_binding`).
  Future<void> savePrinterBinding({
    required String printerName,
    required String connectionType,
    int paperWidthMm = 80,
  }) async {
    final name = ModuleFoundation.requiredNote(
      printerName,
      label: 'Printer name',
      max: 60,
    );
    final conn = connectionType.trim().toUpperCase();
    if (!{'BLUETOOTH', 'USB', 'LAN', 'WIFI'}.contains(conn)) {
      throw const FormatException(
        'Connection type must be BLUETOOTH, USB, LAN, or WIFI.',
      );
    }
    if (!{58, 80}.contains(paperWidthMm)) {
      throw const FormatException('Paper width must be 58mm or 80mm.');
    }
    await _saveConfig(
      canonicalKey: BranchesFunctionKeys.printerBinding,
      configKey: 'printer_binding',
      auditAction: 'SAVE_PRINTER_BINDING',
      payload: {
        'printer_name': name,
        'connection': conn,
        'paper_mm': paperWidthMm,
      },
    );
  }

  /// Configures allowed branch payment methods (`branches.branch_configuration.allowed_payment_methods`).
  Future<void> saveAllowedPaymentMethods({required List<String> methods}) async {
    final clean = methods
        .map((m) => m.trim().toUpperCase())
        .where((m) => {'CASH', 'UPI', 'CARD', 'BANK', 'CREDIT'}.contains(m))
        .toSet()
        .toList();
    if (clean.isEmpty) {
      throw const FormatException('Enable at least one payment method.');
    }
    await _saveConfig(
      canonicalKey: BranchesFunctionKeys.allowedPaymentMethods,
      configKey: 'allowed_payment_methods',
      auditAction: 'SAVE_PAYMENT_METHODS',
      payload: {'methods': clean},
    );
  }

  /// Configures branch service mode (`branches.branch_configuration.service_mode`).
  Future<void> saveServiceMode({required String mode}) async {
    final clean = mode.trim().toUpperCase();
    if (!{'COUNTER', 'DINE_IN', 'DELIVERY', 'HYBRID'}.contains(clean)) {
      throw const FormatException(
        'Service mode must be COUNTER, DINE_IN, DELIVERY, or HYBRID.',
      );
    }
    await _saveConfig(
      canonicalKey: BranchesFunctionKeys.serviceMode,
      configKey: 'service_mode',
      auditAction: 'SAVE_SERVICE_MODE',
      payload: {'mode': clean},
    );
  }

  /// Requests a temporary staff transfer to another branch
  /// (`branches.staff_allocation.temporary_transfer_request`).
  Future<String> requestStaffTransfer({
    required String staffUid,
    required String targetBranchCode,
    required int durationDays,
    required String reason,
  }) async {
    final peer = ModuleFoundation.requiredNote(
      targetBranchCode,
      label: 'Target branch code',
      max: 30,
    ).toUpperCase();
    if (durationDays <= 0 || durationDays > 90) {
      throw const FormatException('Transfer duration must be 1 to 90 days.');
    }
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Transfer reason',
    );
    final uid = await foundation.newUid(await database.open(), 'stf');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.temporaryTransferRequest,
      domain: 'branch_ops',
      aggregateUid: uid,
      auditAction: 'REQUEST_STAFF_TEMP_TRANSFER',
      commandBody: {
        'action': 'request_staff_transfer',
        'fields': {
          'user_uid': staffUid,
          'target_branch': peer,
          'duration_days': durationDays,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireStaff(txn, p, staffUid);
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'source_kind': 'STAFF_TEMP_TRANSFER',
          'source_uid': staffUid,
          'action_code': 'TEMP_TRANSFER',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'peer_branch_ref': peer,
          'due_at_ms': now + (durationDays * 86400000),
          'reason': '${durationDays}d to $peer · $cleanReason',
          'request_key': 'br-stf:$uid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Approves or rejects a temporary staff transfer request
  /// (`branches.staff_allocation.temporary_transfer_request`).
  Future<void> reviewStaffTransfer({
    required String requestUid,
    required bool approve,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Decision note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.temporaryTransferRequest,
      domain: 'branch_ops',
      aggregateUid: requestUid,
      auditAction: approve
          ? 'APPROVE_STAFF_TEMP_TRANSFER'
          : 'REJECT_STAFF_TEMP_TRANSFER',
      commandBody: {
        'action': 'review_staff_transfer',
        'fields': {'request_uid': requestUid, 'approve': approve},
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to review staff transfers.',
          );
        }
        final rows = await txn.query(
          'ops_work_items',
          where:
              "branch_id=? AND record_uid=? AND source_kind='STAFF_TEMP_TRANSFER' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, requestUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending staff transfer request not found.');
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

  /// Confirms outbound stock transfer dispatch (`branches.stock_transfer.confirm_dispatch`).
  Future<String> confirmTransferDispatch({
    required String targetBranchCode,
    required String itemSummary,
    required int qtyCount,
    String note = '',
  }) async {
    final peer = ModuleFoundation.requiredNote(
      targetBranchCode,
      label: 'Destination branch code',
      max: 30,
    ).toUpperCase();
    final items = ModuleFoundation.requiredNote(
      itemSummary,
      label: 'Item summary',
      max: 120,
    );
    if (qtyCount <= 0) {
      throw const FormatException('Dispatch quantity must be greater than zero.');
    }
    final uid = await foundation.newUid(await database.open(), 'trn');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.confirmDispatch,
      domain: 'branch_ops',
      aggregateUid: uid,
      auditAction: 'CONFIRM_TRANSFER_DISPATCH',
      commandBody: {
        'action': 'confirm_dispatch',
        'fields': {
          'target_branch': peer,
          'items': items,
          'qty': qtyCount,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to confirm stock dispatch.',
          );
        }
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'TRN',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'TRANSFER',
          'counterparty_ref': 'OUT -> $peer',
          'state': 'DISPATCHED',
          'document_no': code,
          'request_key': 'br-trn:$uid',
          'occurred_at_ms': now,
          'charge_paise': qtyCount,
          'note': '$items (Qty: $qtyCount)${note.trim().isEmpty ? '' : ' · ${note.trim()}'}',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Records an incoming inter-branch consignment into Inbound Inbox
  /// (`branches.stock_transfer.inbound_inbox`).
  Future<String> logInboundTransfer({
    required String sourceBranchCode,
    required String itemSummary,
    required int expectedQty,
    String dispatchRef = '',
  }) async {
    final source = ModuleFoundation.requiredNote(
      sourceBranchCode,
      label: 'Source branch code',
      max: 30,
    ).toUpperCase();
    final items = ModuleFoundation.requiredNote(
      itemSummary,
      label: 'Consignment items',
      max: 120,
    );
    if (expectedQty <= 0) {
      throw const FormatException('Expected quantity must be greater than zero.');
    }
    final uid = await foundation.newUid(await database.open(), 'inb');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.inboundInbox,
      domain: 'branch_ops',
      aggregateUid: uid,
      auditAction: 'LOG_INBOUND_TRANSFER',
      commandBody: {
        'action': 'inbound_transfer',
        'fields': {
          'source_branch': source,
          'items': items,
          'expected_qty': expectedQty,
          'dispatch_ref': dispatchRef.trim(),
        },
      },
      writeLocal: (txn, p) async {
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'INB',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'TRANSFER',
          'counterparty_ref': 'IN <- $source',
          'state': 'INBOUND',
          'document_no': code,
          'request_key': 'br-inb:$uid',
          'occurred_at_ms': now,
          'charge_paise': expectedQty,
          'note':
              '$items (Expected: $expectedQty)${dispatchRef.trim().isEmpty ? '' : ' · Ref: ${dispatchRef.trim()}'}',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Confirms full receipt of an inbound transfer (`branches.stock_transfer.confirm_receipt`).
  Future<void> confirmTransferReceipt({
    required String transferUid,
    required int receivedQty,
    required String note,
  }) async {
    if (receivedQty <= 0) {
      throw const FormatException('Received quantity must be greater than zero.');
    }
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Receipt note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.confirmReceipt,
      domain: 'branch_ops',
      aggregateUid: transferUid,
      auditAction: 'CONFIRM_TRANSFER_RECEIPT',
      commandBody: {
        'action': 'confirm_receipt',
        'fields': {
          'transfer_uid': transferUid,
          'received_qty': receivedQty,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError(
            'Supervisor authority required to confirm stock receipt.',
          );
        }
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='TRANSFER' AND state IN ('INBOUND','DISPATCHED') AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, transferUid],
        );
        if (rows.length != 1) {
          throw StateError('Pending inbound transfer not found.');
        }
        final row = rows.single;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'RECEIVED',
            'completed_at_ms': now,
            'note': '${row['note'] ?? ''} | Received $receivedQty: $cleanNote',
            'record_version':
                ModuleFoundation.number(row['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, transferUid],
        );
      },
    );
  }

  /// Flags a shortage/damage discrepancy on an inbound transfer
  /// (`branches.stock_transfer.receipt_discrepancy`).
  Future<void> reportTransferDiscrepancy({
    required String transferUid,
    required int receivedQty,
    required String reason,
  }) async {
    if (receivedQty < 0) {
      throw const FormatException('Received quantity cannot be negative.');
    }
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Discrepancy reason',
    );
    final wiUid = await foundation.newUid(await database.open(), 'tdsc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: BranchesFunctionKeys.receiptDiscrepancy,
      domain: 'branch_ops',
      aggregateUid: transferUid,
      auditAction: 'REPORT_TRANSFER_DISCREPANCY',
      commandBody: {
        'action': 'receipt_discrepancy',
        'fields': {
          'transfer_uid': transferUid,
          'received_qty': receivedQty,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='TRANSFER' AND state IN ('INBOUND','DISPATCHED') AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, transferUid],
        );
        if (rows.length != 1) {
          throw StateError('Open transfer not found for discrepancy.');
        }
        final row = rows.single;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'DISCREPANCY',
            'completed_at_ms': now,
            'note':
                '${row['note'] ?? ''} | Discrepancy (Rec $receivedQty): $cleanReason',
            'record_version':
                ModuleFoundation.number(row['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, transferUid],
        );
        await txn.insert('ops_work_items', {
          'branch_id': p.branchId,
          'record_uid': wiUid,
          'source_kind': 'TRANSFER_DISCREPANCY',
          'source_uid': transferUid,
          'action_code': 'RESOLVE_DISCREPANCY',
          'state': 'REQUESTED',
          'requested_by': '${p.actorUserId}',
          'reason': 'Received $receivedQty · $cleanReason',
          'request_key': 'br-dsc:$wiUid',
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }
}
