import 'dart:convert';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/database/app_database.dart';

/// All 25 canonical `suppliers.*` function keys matching Hosting SQL catalog.
abstract final class SuppliersFunctionKeys {
  static const overviewOpen = 'suppliers.overview.open';
  static const supplierCount = 'suppliers.overview.supplier_count';
  static const supplierStatusSummary =
      'suppliers.overview.supplier_status_summary';
  static const deliveryAttention = 'suppliers.overview.delivery_attention';
  static const performanceSnapshot = 'suppliers.overview.performance_snapshot';
  static const searchSupplier = 'suppliers.supplier_directory.search_supplier';
  static const createSupplier = 'suppliers.supplier_directory.create_supplier';
  static const relationshipTerms =
      'suppliers.supplier_directory.relationship_terms';
  static const branchEligibility =
      'suppliers.supplier_directory.branch_eligibility';
  static const linkProduct = 'suppliers.supplier_catalog.link_product';
  static const minimumOrderQuantity =
      'suppliers.supplier_catalog.minimum_order_quantity';
  static const supplierPrice = 'suppliers.supplier_catalog.supplier_price';
  static const inboundCatalogReview =
      'suppliers.supplier_catalog.inbound_catalog_review';
  static const prepareRfq = 'suppliers.quotations_comparison.prepare_rfq';
  static const priceComparison =
      'suppliers.quotations_comparison.price_comparison';
  static const estimatedLandedCost =
      'suppliers.quotations_comparison.estimated_landed_cost';
  static const selectOffer = 'suppliers.quotations_comparison.select_offer';
  static const requestConfirmation =
      'suppliers.purchase_coordination.request_confirmation';
  static const recordAcknowledgement =
      'suppliers.purchase_coordination.record_acknowledgement';
  static const deliveryCommitment =
      'suppliers.purchase_coordination.delivery_commitment';
  static const dispatchReference =
      'suppliers.purchase_coordination.dispatch_reference';
  static const creditLedgerOpen = 'suppliers.supplier_credit_ledger.open';
  static const qualityScore =
      'suppliers.supplier_connect_performance.quality_score';
  static const connectionRequest =
      'suppliers.supplier_connect_performance.connection_request';
  static const shipmentProposal =
      'suppliers.supplier_connect_performance.shipment_proposal';

  static const all = <String>[
    overviewOpen,
    supplierCount,
    supplierStatusSummary,
    deliveryAttention,
    performanceSnapshot,
    searchSupplier,
    createSupplier,
    relationshipTerms,
    branchEligibility,
    linkProduct,
    minimumOrderQuantity,
    supplierPrice,
    inboundCatalogReview,
    prepareRfq,
    priceComparison,
    estimatedLandedCost,
    selectOffer,
    requestConfirmation,
    recordAcknowledgement,
    deliveryCommitment,
    dispatchReference,
    creditLedgerOpen,
    qualityScore,
    connectionRequest,
    shipmentProposal,
  ];
}

class SuppliersSnapshot {
  const SuppliersSnapshot({
    required this.policy,
    required this.suppliers,
    required this.catalogLines,
    required this.items,
    required this.payables,
    required this.totalPayablePaise,
    required this.supplierCount,
    required this.creditAvailable,
    this.activeSuppliersCount = 0,
    this.termsByParty = const {},
    this.inboundProposals = const [],
    this.rfqs = const [],
    this.selectedOffers = const [],
    this.coordinations = const [],
    this.qualityScores = const [],
    this.connections = const [],
    this.shipmentProposals = const [],
    this.avgQualityScore = 0.0,
    this.deliveryAttentionCount = 0,
  });

  final ModulePolicySnapshot policy;
  final List<Map<String, Object?>> suppliers;
  final List<Map<String, Object?>> catalogLines;
  final List<Map<String, Object?>> items;
  final List<Map<String, Object?>> payables;
  final int totalPayablePaise;
  final int supplierCount;
  final bool creditAvailable;
  final int activeSuppliersCount;
  final Map<String, Map<String, Object?>> termsByParty;
  final List<Map<String, Object?>> inboundProposals;
  final List<Map<String, Object?>> rfqs;
  final List<Map<String, Object?>> selectedOffers;
  final List<Map<String, Object?>> coordinations;
  final List<Map<String, Object?>> qualityScores;
  final List<Map<String, Object?>> connections;
  final List<Map<String, Object?>> shipmentProposals;
  final double avgQualityScore;
  final int deliveryAttentionCount;

  String supplierName(String partyUid) {
    for (final s in suppliers) {
      if ('${s['party_uid']}' == partyUid) return '${s['party_name']}';
    }
    return partyUid.trim().isEmpty ? '' : 'Supplier';
  }

  String itemName(String itemUid) {
    for (final i in items) {
      if ('${i['item_uid']}' == itemUid) return '${i['item_name']}';
    }
    return itemUid.trim().isEmpty ? '' : 'Item';
  }

  static int landedCostPaise(Map<String, Object?> offer) {
    if (offer['unit_price_paise'] == null) return 0;
    return ModuleFoundation.number(offer['unit_price_paise']) +
        ModuleFoundation.number(offer['freight_paise']) +
        ModuleFoundation.number(offer['tax_paise']);
  }
}

class SuppliersService {
  SuppliersService(this.database, {this.controller})
    : foundation = ModuleFoundation(
        database,
        moduleCode: 'suppliers',
        controller: controller,
      );

  final AppDatabase database;
  final ControllingEngine? controller;
  final ModuleFoundation foundation;

  Future<SuppliersSnapshot> load() => database.transaction((txn) async {
    final p = await foundation.loadPolicyInTransaction(txn);
    final credit = await ModuleFoundation(
      database,
      moduleCode: 'credit_dues',
    ).loadPolicyInTransaction(txn);
    final suppliers = p.can(SuppliersFunctionKeys.searchSupplier)
        ? await txn.rawQuery(
            'SELECT p.* FROM mst_parties p WHERE ${ModuleFoundation.partyScope('SUPPLIER')} '
            'ORDER BY p.party_name,p.party_uid',
            ModuleFoundation.partyScopeArgs(p),
          )
        : <Map<String, Object?>>[];
    final count = p.can(SuppliersFunctionKeys.supplierCount)
        ? ModuleFoundation.number(
            (await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM mst_parties p '
              'WHERE ${ModuleFoundation.partyScope('SUPPLIER')}',
              ModuleFoundation.partyScopeArgs(p),
            )).single['n'],
          )
        : 0;
    final activeCount = p.can(SuppliersFunctionKeys.supplierStatusSummary)
        ? ModuleFoundation.number(
            (await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM mst_parties p '
              'WHERE ${ModuleFoundation.partyScope('SUPPLIER')} AND p.is_active=1',
              ModuleFoundation.partyScopeArgs(p),
            )).single['n'],
          )
        : 0;

    final mayReadCatalog = p.canAny([
      SuppliersFunctionKeys.linkProduct,
      SuppliersFunctionKeys.priceComparison,
      SuppliersFunctionKeys.estimatedLandedCost,
      SuppliersFunctionKeys.selectOffer,
    ]);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final catalogLines = mayReadCatalog
        ? await txn.rawQuery(
            'SELECT scl.*,p.party_name AS supplier_name,i.item_name '
            'FROM sup_catalog_lines scl JOIN mst_parties p ON p.party_uid=scl.party_uid '
            'JOIN mst_items i ON i.item_uid=scl.item_uid '
            'JOIN mst_branch_items bi ON bi.item_id=i.item_id AND bi.branch_id=scl.branch_id '
            'WHERE scl.branch_id=? AND scl.deleted_at_ms IS NULL '
            "AND scl.state='ACTIVE' AND scl.valid_from_ms<=? "
            'AND (scl.valid_to_ms IS NULL OR scl.valid_to_ms>?) '
            'AND ${ModuleFoundation.partyScope('SUPPLIER')} AND p.is_active=1 '
            'AND i.tenant_uid=? AND i.is_active=1 AND i.deleted_at_ms IS NULL '
            'AND bi.is_available=1 AND bi.deleted_at_ms IS NULL '
            'ORDER BY i.item_uid,(scl.unit_price_paise+COALESCE(scl.freight_paise,0)+COALESCE(scl.tax_paise,0)),scl.record_uid',
            [
              p.branchId,
              now,
              now,
              ...ModuleFoundation.partyScopeArgs(p),
              p.tenantUid,
            ],
          )
        : <Map<String, Object?>>[];
    final safeCatalog =
        p.canAny([
          SuppliersFunctionKeys.supplierPrice,
          SuppliersFunctionKeys.priceComparison,
          SuppliersFunctionKeys.estimatedLandedCost,
        ])
        ? catalogLines
        : catalogLines
              .map(
                (r) => Map<String, Object?>.from(r)
                  ..remove('unit_price_paise')
                  ..remove('freight_paise')
                  ..remove('tax_paise'),
              )
              .toList();

    final items =
        p.canAny([
          SuppliersFunctionKeys.linkProduct,
          SuppliersFunctionKeys.prepareRfq,
          SuppliersFunctionKeys.inboundCatalogReview,
        ])
        ? await txn.rawQuery(
            'SELECT i.item_uid,i.item_name FROM mst_items i JOIN mst_branch_items bi USING(item_id) '
            'WHERE i.tenant_uid=? AND bi.branch_id=? AND i.is_active=1 '
            'AND i.deleted_at_ms IS NULL AND bi.is_available=1 AND bi.deleted_at_ms IS NULL '
            'ORDER BY i.item_name,i.item_uid',
            [p.tenantUid, p.branchId],
          )
        : <Map<String, Object?>>[];

    // Relationship terms
    final termsByParty = <String, Map<String, Object?>>{};
    if (p.can(SuppliersFunctionKeys.relationshipTerms)) {
      final termRows = await txn.query(
        'ops_document_steps',
        where:
            "branch_id=? AND step_kind='SUPPLIER_TERMS' AND deleted_at_ms IS NULL",
        whereArgs: [p.branchId],
        orderBy: 'occurred_at_ms DESC',
      );
      for (final tr in termRows) {
        final uid = '${tr['party_uid'] ?? ''}';
        if (uid.isNotEmpty && !termsByParty.containsKey(uid)) {
          termsByParty[uid] = _decodeMap('${tr['note'] ?? '{}'}');
        }
      }
    }

    // Inbound catalog review proposals
    final inboundProposals = p.can(SuppliersFunctionKeys.inboundCatalogReview)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_INBOUND_CATALOG' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    // RFQs & selected offers
    final rfqs =
        p.canAny([
          SuppliersFunctionKeys.prepareRfq,
          SuppliersFunctionKeys.priceComparison,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_RFQ' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final selectedOffers = p.can(SuppliersFunctionKeys.selectOffer)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_SELECTED_OFFER' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    // Purchase coordination records
    final coordinations =
        p.canAny([
          SuppliersFunctionKeys.requestConfirmation,
          SuppliersFunctionKeys.recordAcknowledgement,
          SuppliersFunctionKeys.deliveryCommitment,
          SuppliersFunctionKeys.dispatchReference,
          SuppliersFunctionKeys.deliveryAttention,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_PO_COORD' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    // Quality scores, B2B connections & shipment proposals
    final qualityScores =
        p.canAny([
          SuppliersFunctionKeys.qualityScore,
          SuppliersFunctionKeys.performanceSnapshot,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_QUALITY_SCORE' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 100,
          )
        : <Map<String, Object?>>[];

    final connections = p.can(SuppliersFunctionKeys.connectionRequest)
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_CONNECTION' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    final shipmentProposals =
        p.canAny([
          SuppliersFunctionKeys.shipmentProposal,
          SuppliersFunctionKeys.deliveryAttention,
        ])
        ? await txn.query(
            'ops_document_steps',
            where:
                "branch_id=? AND step_kind='SUPPLIER_SHIPMENT_PROP' AND deleted_at_ms IS NULL",
            whereArgs: [p.branchId],
            orderBy: 'occurred_at_ms DESC',
            limit: 50,
          )
        : <Map<String, Object?>>[];

    // Aggregate average quality score & delivery attention count
    var scoreSum = 0;
    for (final q in qualityScores) {
      scoreSum += ModuleFoundation.number(q['charge_paise']);
    }
    final avgQuality =
        qualityScores.isEmpty ? 0.0 : scoreSum / qualityScores.length;
    final attentionCount =
        coordinations.where((c) => '${c['state']}' != 'DISPATCHED').length +
        shipmentProposals.where((s) => '${s['state']}' == 'PROPOSED').length;

    final creditAvailable =
        p.can(SuppliersFunctionKeys.creditLedgerOpen) &&
        credit.can('credit.supplier_dues.supplier_outstanding');
    final payables = await ModuleFoundation.linkedOutstanding(
      txn,
      p,
      credit,
      consumerKey: SuppliersFunctionKeys.creditLedgerOpen,
      ownerKey: 'credit.supplier_dues.supplier_outstanding',
      side: 'PAYABLE',
    );

    return SuppliersSnapshot(
      policy: p,
      suppliers: suppliers,
      supplierCount: count,
      activeSuppliersCount: activeCount,
      catalogLines: safeCatalog,
      items: items,
      payables: payables,
      creditAvailable: creditAvailable,
      totalPayablePaise: payables.fold(
        0,
        (n, r) => n + ModuleFoundation.number(r['outstanding_paise']),
      ),
      termsByParty: termsByParty,
      inboundProposals: inboundProposals,
      rfqs: rfqs,
      selectedOffers: selectedOffers,
      coordinations: coordinations,
      qualityScores: qualityScores,
      connections: connections,
      shipmentProposals: shipmentProposals,
      avgQualityScore: avgQuality,
      deliveryAttentionCount: attentionCount,
    );
  });

  Future<int> saveSupplier({
    int? partyId,
    String? newPartyUid,
    int? expectedRowVersion,
    required String name,
    String? phone,
    String? taxNumber,
    String? address,
    bool isActive = true,
  }) => foundation.saveBranchParty(
    side: 'SUPPLIER',
    canonicalKey: SuppliersFunctionKeys.createSupplier,
    domain: 'supplier',
    name: name,
    phone: phone,
    taxNumber: taxNumber,
    address: address,
    isActive: isActive,
    partyId: partyId,
    newPartyUid: newPartyUid,
    expectedRowVersion: expectedRowVersion,
  );

  /// Saves supplier commercial relationship terms (`suppliers.supplier_directory.relationship_terms`).
  Future<void> saveRelationshipTerms({
    required String supplierUid,
    required String paymentTerms,
    required int creditLimitPaise,
    String returnPolicy = '7-day damaged replacement',
    String contactPerson = '',
  }) async {
    final cleanTerms = ModuleFoundation.requiredNote(
      paymentTerms,
      label: 'Payment terms',
      max: 80,
    );
    ModuleFoundation.positiveAmount(creditLimitPaise, allowZero: true);
    final uid = await foundation.newUid(await database.open(), 'trm');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.relationshipTerms,
      domain: 'supplier',
      aggregateUid: supplierUid,
      auditAction: 'SAVE_SUPPLIER_TERMS',
      commandBody: {
        'action': 'save_terms',
        'fields': {
          'party_uid': supplierUid,
          'payment_terms': cleanTerms,
          'credit_limit_paise': creditLimitPaise,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_TERMS',
          'party_uid': supplierUid,
          'state': 'ACTIVE',
          'request_key': 'sup-terms:$uid',
          'occurred_at_ms': now,
          'charge_paise': creditLimitPaise,
          'note': jsonEncode({
            'payment_terms': cleanTerms,
            'credit_limit_paise': creditLimitPaise,
            'return_policy': returnPolicy.trim(),
            'contact_person': contactPerson.trim(),
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  Future<void> saveCatalogOffer({
    required String supplierUid,
    required String itemUid,
    required int unitPricePaise,
    int freightPaise = 0,
    int taxPaise = 0,
    int minMilli = 1000,
    int leadDays = 2,
    int packMilli = 1000,
    int? validFromMs,
    int? validToMs,
  }) async {
    if (unitPricePaise < 0 ||
        unitPricePaise > 9007199254740991 ||
        freightPaise < 0 ||
        taxPaise < 0 ||
        minMilli <= 0 ||
        packMilli <= 0 ||
        minMilli % packMilli != 0 ||
        leadDays < 0 ||
        leadDays > 3650) {
      throw const FormatException(
        'Check price, freight/tax, positive whole-pack MOQ and lead days (0–3650).',
      );
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final from = validFromMs ?? now;
    if (from < 0 || (validToMs != null && validToMs <= from)) {
      throw const FormatException(
        'Offer expiry must follow its effective date.',
      );
    }
    final uid = await foundation.newUid(await database.open(), 'off');
    final row = <String, Object?>{
      'record_uid': uid,
      'party_uid': supplierUid,
      'item_uid': itemUid,
      'offer_ref': uid,
      'pack_milli': packMilli,
      'min_milli': minMilli,
      'unit_price_paise': unitPricePaise,
      'freight_paise': freightPaise,
      'tax_paise': taxPaise,
      'lead_days': leadDays,
      'valid_from_ms': from,
      'valid_to_ms': validToMs,
      'state': 'ACTIVE',
      'record_version': 1,
      'modified_at_ms': now,
    };
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.linkProduct,
      domain: 'supplier_catalog',
      aggregateUid: uid,
      auditAction: 'CREATE_SUPPLIER_OFFER',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'table': 'sup_catalog_lines',
          'uid_col': 'record_uid',
          'uid_val': uid,
          'row': row,
        },
      },
      writeLocal: (txn, p) async {
        if (controller != null &&
            !{
              SuppliersFunctionKeys.supplierPrice,
              SuppliersFunctionKeys.minimumOrderQuantity,
            }.every(p.writeLeaseFunctions.contains)) {
          throw StateError(
            'The signed write lease must allow price and MOQ changes.',
          );
        }
        if (!p.can(SuppliersFunctionKeys.supplierPrice) ||
            !p.can(SuppliersFunctionKeys.minimumOrderQuantity) ||
            !p.can(SuppliersFunctionKeys.branchEligibility)) {
          throw StateError(
            'Price, MOQ and branch eligibility permissions are required.',
          );
        }
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        final item = await txn.rawQuery(
          'SELECT i.item_uid FROM mst_items i JOIN mst_branch_items bi USING(item_id) '
          'WHERE i.item_uid=? AND i.tenant_uid=? AND bi.branch_id=? '
          'AND i.is_active=1 AND i.deleted_at_ms IS NULL '
          'AND bi.is_available=1 AND bi.deleted_at_ms IS NULL',
          [itemUid, p.tenantUid, p.branchId],
        );
        if (item.length != 1) {
          throw StateError('Product is not assigned to this branch.');
        }
        await txn.insert('sup_catalog_lines', {
          'branch_id': p.branchId,
          ...row,
        });
      },
    );
  }

  /// Logs an inbound supplier catalog update for review (`suppliers.supplier_catalog.inbound_catalog_review`).
  Future<String> submitInboundCatalogProposal({
    required String supplierUid,
    required String itemUid,
    required int proposedPricePaise,
    required int minMilli,
    String note = '',
  }) async {
    ModuleFoundation.positiveAmount(proposedPricePaise, allowZero: true);
    ModuleFoundation.positiveAmount(minMilli);
    final uid = await foundation.newUid(await database.open(), 'icp');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.inboundCatalogReview,
      domain: 'supplier_catalog',
      aggregateUid: uid,
      auditAction: 'SUBMIT_INBOUND_CATALOG',
      commandBody: {
        'action': 'submit_inbound_catalog',
        'fields': {
          'record_uid': uid,
          'supplier_uid': supplierUid,
          'item_uid': itemUid,
          'price_paise': proposedPricePaise,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'CAT',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_INBOUND_CATALOG',
          'party_uid': supplierUid,
          'source_uid': itemUid,
          'state': 'PENDING',
          'document_no': code,
          'request_key': 'inbound-cat:$uid',
          'occurred_at_ms': now,
          'charge_paise': proposedPricePaise,
          'note': jsonEncode({
            'min_milli': minMilli,
            'note': note.trim(),
          }),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Approves or rejects an inbound catalog proposal (`suppliers.supplier_catalog.inbound_catalog_review`).
  /// Approval promotes the rate directly into `sup_catalog_lines`.
  Future<void> reviewInboundCatalogProposal({
    required String proposalUid,
    required bool approve,
    required String reason,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Review note',
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final offUid = await foundation.newUid(await database.open(), 'off');
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.inboundCatalogReview,
      domain: 'supplier_catalog',
      aggregateUid: proposalUid,
      auditAction: approve ? 'APPROVE_INBOUND_CATALOG' : 'REJECT_INBOUND_CATALOG',
      commandBody: {
        'action': 'review_inbound_catalog',
        'fields': {
          'proposal_uid': proposalUid,
          'approve': approve,
          'reason': cleanReason,
        },
      },
      writeLocal: (txn, p) async {
        if (!p.isSupervisor) {
          throw StateError('Supervisor review required for inbound catalog.');
        }
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_INBOUND_CATALOG' AND state='PENDING' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, proposalUid],
        );
        if (rows.length != 1) throw StateError('Pending catalog proposal not found.');
        final prop = rows.single;
        final meta = _decodeMap('${prop['note'] ?? '{}'}');
        meta['review_note'] = cleanReason;
        await txn.update(
          'ops_document_steps',
          {
            'state': approve ? 'APPROVED' : 'REJECTED',
            'completed_at_ms': now,
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(prop['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, proposalUid],
        );
        if (approve) {
          final minMilli = ModuleFoundation.number(meta['min_milli'] ?? 1000)
              .clamp(1000, 1000000000);
          await txn.insert('sup_catalog_lines', {
            'branch_id': p.branchId,
            'record_uid': offUid,
            'party_uid': prop['party_uid'],
            'item_uid': prop['source_uid'],
            'offer_ref': '${prop['document_no'] ?? offUid}',
            'pack_milli': 1000,
            'min_milli': minMilli,
            'unit_price_paise': ModuleFoundation.number(prop['charge_paise']),
            'freight_paise': 0,
            'tax_paise': 0,
            'lead_days': 2,
            'valid_from_ms': now,
            'state': 'ACTIVE',
            'record_version': 1,
            'modified_at_ms': now,
          });
        }
      },
    );
  }

  /// Prepares an RFQ (`suppliers.quotations_comparison.prepare_rfq`).
  Future<String> prepareRfq({
    required String itemUid,
    required int qtyMilli,
    required String note,
  }) async {
    ModuleFoundation.positiveAmount(qtyMilli);
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'RFQ specification');
    final uid = await foundation.newUid(await database.open(), 'rfq');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.prepareRfq,
      domain: 'supplier_catalog',
      aggregateUid: uid,
      auditAction: 'PREPARE_SUPPLIER_RFQ',
      commandBody: {
        'action': 'prepare_rfq',
        'fields': {'record_uid': uid, 'item_uid': itemUid, 'qty_milli': qtyMilli},
      },
      writeLocal: (txn, p) async {
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'RFQ',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_RFQ',
          'source_uid': itemUid,
          'state': 'OPEN',
          'document_no': code,
          'request_key': 'rfq:$uid',
          'occurred_at_ms': now,
          'due_at_ms': now + const Duration(days: 3).inMilliseconds,
          'charge_paise': qtyMilli,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Selects a winning supplier offer for Purchase PO handoff
  /// (`suppliers.quotations_comparison.select_offer`).
  Future<void> selectCatalogOffer({
    required String offerUid,
    required String reason,
  }) async {
    final cleanReason = ModuleFoundation.requiredNote(
      reason,
      label: 'Selection reason',
    );
    final uid = await foundation.newUid(await database.open(), 'sel');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.selectOffer,
      domain: 'supplier_catalog',
      aggregateUid: offerUid,
      auditAction: 'SELECT_SUPPLIER_OFFER',
      commandBody: {
        'action': 'select_offer',
        'fields': {'offer_uid': offerUid, 'reason': cleanReason},
      },
      writeLocal: (txn, p) async {
        final offers = await txn.query(
          'sup_catalog_lines',
          where:
              "branch_id=? AND record_uid=? AND state='ACTIVE' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, offerUid],
        );
        if (offers.length != 1) throw StateError('Active catalog offer not found.');
        final off = offers.single;
        final landed = SuppliersSnapshot.landedCostPaise(off);
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'SEL',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_SELECTED_OFFER',
          'party_uid': off['party_uid'],
          'source_uid': offerUid,
          'counterparty_ref': '${off['item_uid']}',
          'state': 'SELECTED',
          'document_no': code,
          'request_key': 'sel-offer:$uid',
          'occurred_at_ms': now,
          'charge_paise': landed,
          'note': cleanReason,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// 1. Request supplier order confirmation (`suppliers.purchase_coordination.request_confirmation`).
  Future<String> requestOrderConfirmation({
    required String supplierUid,
    required String poReference,
    required String note,
  }) async {
    final poRef = ModuleFoundation.requiredNote(
      poReference,
      label: 'PO Reference',
      max: 60,
    );
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Coordination note');
    final uid = await foundation.newUid(await database.open(), 'crd');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.requestConfirmation,
      domain: 'supplier',
      aggregateUid: uid,
      auditAction: 'REQUEST_SUPPLIER_CONFIRMATION',
      commandBody: {
        'action': 'request_confirmation',
        'fields': {'record_uid': uid, 'supplier_uid': supplierUid, 'po_ref': poRef},
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        final code = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'CRD',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_PO_COORD',
          'party_uid': supplierUid,
          'counterparty_ref': poRef,
          'state': 'REQUESTED',
          'document_no': code,
          'request_key': 'po-coord:$uid',
          'occurred_at_ms': now,
          'note': jsonEncode({'request_note': cleanNote}),
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// 2. Record supplier acknowledgement (`suppliers.purchase_coordination.record_acknowledgement`).
  Future<void> recordSupplierAcknowledgement({
    required String coordUid,
    required String supplierAckRef,
  }) async {
    final ack = ModuleFoundation.requiredNote(
      supplierAckRef,
      label: 'Supplier acknowledgement ref',
      max: 80,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.recordAcknowledgement,
      domain: 'supplier',
      aggregateUid: coordUid,
      auditAction: 'RECORD_SUPPLIER_ACK',
      commandBody: {
        'action': 'record_ack',
        'fields': {'coord_uid': coordUid, 'ack_ref': ack},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_PO_COORD' AND state='REQUESTED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, coordUid],
        );
        if (rows.length != 1) throw StateError('Requested coordination not found.');
        final prev = rows.single;
        final meta = _decodeMap('${prev['note'] ?? '{}'}');
        meta['ack_ref'] = ack;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'ACKNOWLEDGED',
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(prev['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, coordUid],
        );
      },
    );
  }

  /// 3. Record delivery date commitment (`suppliers.purchase_coordination.delivery_commitment`).
  Future<void> recordDeliveryCommitment({
    required String coordUid,
    required int promisedDeliveryMs,
    required String note,
  }) async {
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Commitment note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.deliveryCommitment,
      domain: 'supplier',
      aggregateUid: coordUid,
      auditAction: 'RECORD_DELIVERY_COMMITMENT',
      commandBody: {
        'action': 'delivery_commitment',
        'fields': {
          'coord_uid': coordUid,
          'promised_ms': promisedDeliveryMs,
          'note': cleanNote,
        },
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_PO_COORD' AND state IN ('REQUESTED','ACKNOWLEDGED') AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, coordUid],
        );
        if (rows.length != 1) throw StateError('Open coordination record not found.');
        final prev = rows.single;
        final meta = _decodeMap('${prev['note'] ?? '{}'}');
        meta['commitment_note'] = cleanNote;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'COMMITTED',
            'due_at_ms': promisedDeliveryMs,
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(prev['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, coordUid],
        );
      },
    );
  }

  /// 4. Record supplier dispatch / LR reference (`suppliers.purchase_coordination.dispatch_reference`).
  Future<void> recordDispatchReference({
    required String coordUid,
    required String dispatchRef,
    required String vehicleOrCourier,
  }) async {
    final ref = ModuleFoundation.requiredNote(
      dispatchRef,
      label: 'Dispatch / LR reference',
      max: 80,
    );
    final carrier = ModuleFoundation.requiredNote(
      vehicleOrCourier,
      label: 'Vehicle / Courier',
      max: 80,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.dispatchReference,
      domain: 'supplier',
      aggregateUid: coordUid,
      auditAction: 'RECORD_DISPATCH_REF',
      commandBody: {
        'action': 'dispatch_ref',
        'fields': {'coord_uid': coordUid, 'dispatch_ref': ref, 'carrier': carrier},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_PO_COORD' AND state<>'DISPATCHED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, coordUid],
        );
        if (rows.length != 1) throw StateError('Coordination record unavailable.');
        final prev = rows.single;
        final meta = _decodeMap('${prev['note'] ?? '{}'}');
        meta['dispatch_ref'] = ref;
        meta['carrier'] = carrier;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'DISPATCHED',
            'completed_at_ms': now,
            'note': jsonEncode(meta),
            'record_version': ModuleFoundation.number(prev['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, coordUid],
        );
      },
    );
  }

  /// Logs a supplier quality score (`suppliers.supplier_connect_performance.quality_score`).
  Future<void> recordQualityScore({
    required String supplierUid,
    required int scoreOutOf5,
    required bool onTimeDelivery,
    required String remarks,
  }) async {
    if (scoreOutOf5 < 1 || scoreOutOf5 > 5) {
      throw const FormatException('Quality score must be between 1 and 5.');
    }
    final cleanRemarks = ModuleFoundation.requiredNote(remarks, label: 'Quality remarks');
    final uid = await foundation.newUid(await database.open(), 'qsc');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.qualityScore,
      domain: 'supplier',
      aggregateUid: uid,
      auditAction: 'RECORD_SUPPLIER_QUALITY_SCORE',
      commandBody: {
        'action': 'quality_score',
        'fields': {
          'supplier_uid': supplierUid,
          'score': scoreOutOf5,
          'on_time': onTimeDelivery,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_QUALITY_SCORE',
          'party_uid': supplierUid,
          'state': onTimeDelivery ? 'ON_TIME' : 'DELAYED',
          'request_key': 'qual:$uid',
          'occurred_at_ms': now,
          'charge_paise': scoreOutOf5,
          'note': cleanRemarks,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
  }

  /// Sends a B2B supplier connection request (`suppliers.supplier_connect_performance.connection_request`).
  Future<String> sendConnectionRequest({
    required String supplierUid,
    required String connectCode,
    required String note,
  }) async {
    final code = ModuleFoundation.requiredNote(
      connectCode,
      label: 'Supplier connect ID / phone',
      max: 80,
    );
    final cleanNote = ModuleFoundation.requiredNote(note, label: 'Connection note');
    final uid = await foundation.newUid(await database.open(), 'con');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.connectionRequest,
      domain: 'supplier',
      aggregateUid: uid,
      auditAction: 'SEND_SUPPLIER_CONNECTION',
      commandBody: {
        'action': 'connection_request',
        'fields': {'supplier_uid': supplierUid, 'connect_code': code},
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        final docNo = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'CON',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_CONNECTION',
          'party_uid': supplierUid,
          'counterparty_ref': code,
          'state': 'CONNECTED',
          'document_no': docNo,
          'request_key': 'sup-conn:$uid',
          'occurred_at_ms': now,
          'completed_at_ms': now,
          'note': cleanNote,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  /// Logs or accepts a supplier shipment proposal (`suppliers.supplier_connect_performance.shipment_proposal`).
  Future<String> createShipmentProposal({
    required String supplierUid,
    required String summary,
    required int expectedArrivalMs,
  }) async {
    final clean = ModuleFoundation.requiredNote(summary, label: 'Shipment summary');
    final uid = await foundation.newUid(await database.open(), 'shp');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.shipmentProposal,
      domain: 'supplier',
      aggregateUid: uid,
      auditAction: 'CREATE_SHIPMENT_PROPOSAL',
      commandBody: {
        'action': 'shipment_proposal',
        'fields': {
          'supplier_uid': supplierUid,
          'summary': clean,
          'expected_ms': expectedArrivalMs,
        },
      },
      writeLocal: (txn, p) async {
        await ModuleFoundation.requireParty(txn, p, supplierUid, 'SUPPLIER');
        final docNo = await foundation.nextCode(
          txn,
          table: 'ops_document_steps',
          column: 'document_no',
          prefix: 'SHP',
          branchId: p.branchId,
        );
        await txn.insert('ops_document_steps', {
          'branch_id': p.branchId,
          'record_uid': uid,
          'step_kind': 'SUPPLIER_SHIPMENT_PROP',
          'party_uid': supplierUid,
          'state': 'PROPOSED',
          'document_no': docNo,
          'request_key': 'ship-prop:$uid',
          'occurred_at_ms': now,
          'due_at_ms': expectedArrivalMs,
          'note': clean,
          'record_version': 1,
          'modified_at_ms': now,
        });
      },
    );
    return uid;
  }

  Future<void> acceptShipmentProposal({
    required String proposalUid,
    required String note,
  }) async {
    final clean = ModuleFoundation.requiredNote(note, label: 'Acceptance note');
    final now = DateTime.now().millisecondsSinceEpoch;
    await foundation.commitEnvelope<void>(
      canonicalKey: SuppliersFunctionKeys.shipmentProposal,
      domain: 'supplier',
      aggregateUid: proposalUid,
      auditAction: 'ACCEPT_SHIPMENT_PROPOSAL',
      commandBody: {
        'action': 'accept_shipment_proposal',
        'fields': {'proposal_uid': proposalUid, 'note': clean},
      },
      writeLocal: (txn, p) async {
        final rows = await txn.query(
          'ops_document_steps',
          where:
              "branch_id=? AND record_uid=? AND step_kind='SUPPLIER_SHIPMENT_PROP' AND state='PROPOSED' AND deleted_at_ms IS NULL",
          whereArgs: [p.branchId, proposalUid],
        );
        if (rows.length != 1) throw StateError('Proposed shipment not found.');
        final prev = rows.single;
        await txn.update(
          'ops_document_steps',
          {
            'state': 'ACCEPTED',
            'completed_at_ms': now,
            'note': '${prev['note'] ?? ''} | Accepted: $clean',
            'record_version': ModuleFoundation.number(prev['record_version']) + 1,
            'modified_at_ms': now,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [p.branchId, proposalUid],
        );
      },
    );
  }

  static Map<String, Object?> _decodeMap(String raw) {
    try {
      final d = jsonDecode(raw);
      if (d is Map) return d.map((k, v) => MapEntry('$k', v));
    } catch (_) {}
    return <String, Object?>{};
  }
}
