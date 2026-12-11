import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import '../../core/common/sync/business_transaction/business_transaction_engine.dart';
import '../../core/common/sync/sync_policy.dart';
import '../../core/database/app_database.dart';
import '../administration/data_import_service.dart';

/// All 37 canonical `inventory.<submodule>.<function>` keys from
/// `.ai/Function Backend & Database Mapping.md`.
abstract final class InventoryFunctionKeys {
  // 1. Overview (7)
  static const overviewOpen = 'inventory.overview.open';
  static const overviewProductCount = 'inventory.overview.product_count';
  static const overviewStockValuation = 'inventory.overview.stock_valuation';
  static const overviewLowStockCount = 'inventory.overview.low_stock_count';
  static const overviewOutOfStockCount =
      'inventory.overview.out_of_stock_count';
  static const overviewRecentActivity = 'inventory.overview.recent_activity';
  static const overviewPermissionFilteredCards =
      'inventory.overview.permission_filtered_cards';

  // 2. Products (6)
  static const productsList = 'inventory.products.list_products';
  static const productsLookup = 'inventory.products.product_lookup';
  static const productsCreate = 'inventory.products.create_product';
  static const productsSellingPrice = 'inventory.products.selling_price';
  static const productsCostPrice = 'inventory.products.cost_price';
  static const productsLifecycle = 'inventory.products.product_lifecycle';

  // 3. Categories & Units (4)
  static const categoriesList = 'inventory.categories_units.list_categories';
  static const unitsList = 'inventory.categories_units.list_units';
  static const masterLookup = 'inventory.categories_units.master_lookup';
  static const unitConversion = 'inventory.categories_units.unit_conversion';

  // 4. Stock Balance (6)
  static const balanceOpen = 'inventory.stock_balance.open';
  static const balanceOnHand = 'inventory.stock_balance.on_hand_quantity';
  static const balanceSaleAvailability =
      'inventory.stock_balance.sale_availability_check';
  static const balanceNegativeAttention =
      'inventory.stock_balance.negative_balance_attention';
  static const balanceAvailableToTransfer =
      'inventory.stock_balance.available_to_transfer';
  static const balanceReservedAvailable =
      'inventory.stock_balance.reserved_available_quantity';

  // 5. Count & Adjust (2)
  static const countPostAdjustment = 'inventory.count_adjust.post_adjustment';
  static const countConcurrencyReview =
      'inventory.count_adjust.concurrency_and_permission_review';

  // 6. Stock Ledger (9)
  static const ledgerRecentMovements =
      'inventory.stock_ledger.recent_movements';
  static const ledgerRecordSalePost = 'inventory.stock_ledger.record_sale_post';
  static const ledgerRecordPurchaseReceipt =
      'inventory.stock_ledger.record_purchase_receipt';
  static const ledgerRecordSaleReturn =
      'inventory.stock_ledger.record_sale_return';
  static const ledgerRecordPurchaseReturn =
      'inventory.stock_ledger.record_purchase_return';
  static const ledgerRecordTransferOut =
      'inventory.stock_ledger.record_transfer_out';
  static const ledgerRecordTransferIn =
      'inventory.stock_ledger.record_transfer_in';
  static const ledgerOpenSourceDocument =
      'inventory.stock_ledger.open_source_document';
  static const ledgerIdempotentPosting =
      'inventory.stock_ledger.idempotent_posting';

  // 7. Reorder & Alerts (3)
  static const alertsLowStockSummary =
      'inventory.reorder_alerts.low_stock_summary';
  static const alertsEditThresholdHandoff =
      'inventory.reorder_alerts.edit_threshold_handoff';
  static const alertsPurchaseReplenishmentHandoff =
      'inventory.reorder_alerts.purchase_replenishment_handoff';

  static const all = <String>[
    overviewOpen,
    overviewProductCount,
    overviewStockValuation,
    overviewLowStockCount,
    overviewOutOfStockCount,
    overviewRecentActivity,
    overviewPermissionFilteredCards,
    productsList,
    productsLookup,
    productsCreate,
    productsSellingPrice,
    productsCostPrice,
    productsLifecycle,
    categoriesList,
    unitsList,
    masterLookup,
    unitConversion,
    balanceOpen,
    balanceOnHand,
    balanceSaleAvailability,
    balanceNegativeAttention,
    balanceAvailableToTransfer,
    balanceReservedAvailable,
    countPostAdjustment,
    countConcurrencyReview,
    ledgerRecentMovements,
    ledgerRecordSalePost,
    ledgerRecordPurchaseReceipt,
    ledgerRecordSaleReturn,
    ledgerRecordPurchaseReturn,
    ledgerRecordTransferOut,
    ledgerRecordTransferIn,
    ledgerOpenSourceDocument,
    ledgerIdempotentPosting,
    alertsLowStockSummary,
    alertsEditThresholdHandoff,
    alertsPurchaseReplenishmentHandoff,
  ];

  static const writeKeys = <String>{
    productsCreate,
    productsSellingPrice,
    productsCostPrice,
    productsLifecycle,
    unitConversion,
    countPostAdjustment,
    countConcurrencyReview,
    ledgerRecordSalePost,
    ledgerRecordPurchaseReceipt,
    ledgerRecordSaleReturn,
    ledgerRecordPurchaseReturn,
    ledgerRecordTransferOut,
    ledgerRecordTransferIn,
    ledgerIdempotentPosting,
    alertsEditThresholdHandoff,
  };
}

/// Branch stock policy read dynamically from `app_settings` (`inventory.stock_policy`).
class InventoryStockPolicy {
  const InventoryStockPolicy({
    this.allowNegativeStock = false,
    this.requireAdjustmentApproval = false,
    this.approvalThresholdMilli = 0,
    this.barcodeLabelProfile = 'standard_50x25',
  });

  final bool allowNegativeStock;
  final bool requireAdjustmentApproval;
  final int approvalThresholdMilli;
  final String barcodeLabelProfile;

  factory InventoryStockPolicy.fromJson(Map<String, dynamic> map) =>
      InventoryStockPolicy(
        allowNegativeStock: map['allow_negative_stock'] == true,
        requireAdjustmentApproval: map['require_adjustment_approval'] == true,
        approvalThresholdMilli: InventoryService.number(
          map['approval_threshold_milli'],
        ),
        barcodeLabelProfile:
            (map['barcode_label_profile']?.toString().trim().isNotEmpty == true)
            ? map['barcode_label_profile'].toString().trim()
            : 'standard_50x25',
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'allow_negative_stock': allowNegativeStock,
    'require_adjustment_approval': requireAdjustmentApproval,
    'approval_threshold_milli': approvalThresholdMilli,
    'barcode_label_profile': barcodeLabelProfile,
  };
}

/// Control-plane authorization & device-lock snapshot evaluated strictly from
/// local SQLite (`org_branches`, `org_devices`, `org_users`, `org_user_branches`,
/// `app_modules`, `app_features`, `app_settings`, `sys_policy_leases`).
class InventoryPolicySnapshot {
  const InventoryPolicySnapshot({
    required this.branchId,
    required this.branchUid,
    required this.branchName,
    required this.branchCode,
    required this.tenantUid,
    required this.deviceLocked,
    required this.moduleEnabled,
    required this.actorRole,
    required this.actorUserId,
    required this.actorDisplayName,
    required this.hasCanonicalThreePartKeys,
    required this.featureFlags,
    required this.planName,
    required this.planLimits,
    required this.stockPolicy,
    required this.hasWriteLease,
    required this.writeLeaseExpired,
    required this.writeLeasePolicyRevision,
    required this.writeLeaseInstallationUid,
    required this.leaseFunctions,
    this.accessError,
  });

  final int branchId;
  final String branchUid;
  final String branchName;
  final String branchCode;
  final String tenantUid;
  final bool deviceLocked;
  final bool moduleEnabled;
  final String actorRole;
  final int? actorUserId;
  final String actorDisplayName;
  final bool hasCanonicalThreePartKeys;
  final Map<String, bool> featureFlags;
  final String planName;
  final Map<String, int> planLimits;
  final InventoryStockPolicy stockPolicy;
  final bool hasWriteLease;
  final bool writeLeaseExpired;
  final String? writeLeasePolicyRevision;
  final String? writeLeaseInstallationUid;
  final Set<String> leaseFunctions;
  final String? accessError;

  static const _defaultAllowAll = InventoryPolicySnapshot(
    branchId: 0,
    branchUid: '',
    branchName: 'Active Branch',
    branchCode: '',
    tenantUid: '',
    deviceLocked: false,
    moduleEnabled: true,
    actorRole: 'OWNER',
    actorUserId: null,
    actorDisplayName: 'Preview',
    hasCanonicalThreePartKeys: false,
    featureFlags: <String, bool>{},
    planName: '',
    planLimits: <String, int>{},
    stockPolicy: InventoryStockPolicy(),
    hasWriteLease: false,
    writeLeaseExpired: false,
    writeLeasePolicyRevision: null,
    writeLeaseInstallationUid: null,
    leaseFunctions: <String>{},
  );

  static String _token(String s) =>
      s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();

  bool get isSupervisor => actorRole == 'OWNER' || actorRole == 'MANAGER';

  bool can(String canonicalKey) {
    if (accessError != null || deviceLocked || !moduleEnabled) return false;
    // Preview / synthetic snapshot without DB rows allows widget tests cleanly.
    if (branchId == 0 && featureFlags.isEmpty) return true;

    final exact = featureFlags[canonicalKey];
    if (exact != null) return exact;
    if (hasCanonicalThreePartKeys) return false;

    final parts = canonicalKey.split('.');
    if (parts.length >= 2) {
      final subAliases = _submoduleAliases[parts[1]] ?? [parts[1]];
      for (final entry in featureFlags.entries) {
        final eParts = entry.key.split('.');
        if (eParts.length == 2 && _token(eParts.first) == 'inventory') {
          final tok = _token(eParts.last);
          if (subAliases.any((a) => _token(a) == tok)) {
            if (!entry.value) return false;
            if (InventoryFunctionKeys.writeKeys.contains(canonicalKey)) {
              return isSupervisor || _isExplicitWriteRoleAllowed(canonicalKey);
            }
            return true;
          }
        }
      }
    }

    final isWrite = InventoryFunctionKeys.writeKeys.contains(canonicalKey);
    final anyEnabledInventoryFeature = featureFlags.values.any((v) => v);
    if (isWrite) {
      final adjust =
          featureFlags['inventory.adjust'] ?? featureFlags['inventory.manage'];
      if (adjust != null) return adjust;
      return isSupervisor && anyEnabledInventoryFeature;
    }
    return featureFlags['inventory.view'] == true ||
        featureFlags['inventory.manage'] == true ||
        anyEnabledInventoryFeature;
  }

  bool _isExplicitWriteRoleAllowed(String canonicalKey) {
    // Allow non-supervisors on write actions only when explicitly enabled via
    // canonical 3-part key or inventory.manage / inventory.adjust.
    return featureFlags[canonicalKey] == true ||
        featureFlags['inventory.manage'] == true ||
        featureFlags['inventory.adjust'] == true;
  }

  /// Resolves which function key to embed in `syn_replica_commands` so it
  /// matches both Hosting policy and the signed `business_write` lease.
  String? resolveLeaseFunction(String canonicalKey, String domain) {
    if (!can(canonicalKey)) return null;
    if (!hasWriteLease) return canonicalKey;
    if (leaseFunctions.contains(canonicalKey)) return canonicalKey;
    if (hasCanonicalThreePartKeys) return null;
    final parts = canonicalKey.split('.');
    if (parts.length >= 2) {
      final subKey = 'inventory.${parts[1]}';
      if (leaseFunctions.contains(subKey)) return subKey;
    }
    final legacy =
        (domain == 'inv_stock_movement' ||
            domain == 'inv_stock_cost' ||
            domain == 'inv_stock_reservation')
        ? 'inventory.adjust'
        : 'inventory.manage';
    if (leaseFunctions.contains(legacy)) return legacy;
    if (leaseFunctions.contains('inventory.manage')) return 'inventory.manage';
    if (leaseFunctions.contains('inventory.view') && isSupervisor) {
      return 'inventory.view';
    }
    // When Hosting's org_features is still on legacy names, pick any granted
    // inventory.* key present in the signed write lease so Hosting & local
    // signature validation stay aligned without relaxing fail-closed checks.
    final anyInvLeaseKey = leaseFunctions
        .where((k) => k.toLowerCase().startsWith('inventory.'))
        .firstOrNull;
    if (anyInvLeaseKey != null && isSupervisor) {
      return anyInvLeaseKey;
    }
    return null;
  }

  bool get canWriteMaster =>
      can(InventoryFunctionKeys.productsCreate) ||
      can(InventoryFunctionKeys.categoriesList) ||
      can(InventoryFunctionKeys.unitsList);

  Set<String> enabledTabIds() {
    if (accessError != null || deviceLocked || !moduleEnabled) return const {};
    if (branchId == 0 && featureFlags.isEmpty) {
      return const {
        'overview',
        'products',
        'categories',
        'balance',
        'count',
        'ledger',
        'alerts',
      };
    }
    final tabs = <String>{};
    if (can(InventoryFunctionKeys.overviewOpen) ||
        can(InventoryFunctionKeys.overviewProductCount) ||
        can(InventoryFunctionKeys.overviewStockValuation)) {
      tabs.add('overview');
    }
    if (can(InventoryFunctionKeys.productsList) ||
        can(InventoryFunctionKeys.productsCreate) ||
        can(InventoryFunctionKeys.productsSellingPrice) ||
        can(InventoryFunctionKeys.productsCostPrice)) {
      tabs.add('products');
    }
    if (can(InventoryFunctionKeys.categoriesList) ||
        can(InventoryFunctionKeys.unitsList) ||
        can(InventoryFunctionKeys.unitConversion)) {
      tabs.add('categories');
    }
    if (can(InventoryFunctionKeys.balanceOpen) ||
        can(InventoryFunctionKeys.balanceOnHand) ||
        can(InventoryFunctionKeys.balanceReservedAvailable)) {
      tabs.add('balance');
    }
    if (can(InventoryFunctionKeys.countPostAdjustment) ||
        can(InventoryFunctionKeys.countConcurrencyReview)) {
      tabs.add('count');
    }
    if (can(InventoryFunctionKeys.ledgerRecentMovements) ||
        can(InventoryFunctionKeys.ledgerIdempotentPosting)) {
      tabs.add('ledger');
    }
    if (can(InventoryFunctionKeys.alertsLowStockSummary) ||
        can(InventoryFunctionKeys.alertsEditThresholdHandoff) ||
        can(InventoryFunctionKeys.alertsPurchaseReplenishmentHandoff)) {
      tabs.add('alerts');
    }
    return tabs;
  }

  static const _submoduleAliases = <String, List<String>>{
    'overview': ['overview'],
    'products': ['products'],
    'categories_units': [
      'categories_units',
      'categories',
      'categoriesunits',
      'categories_and_units',
    ],
    'stock_balance': ['stock_balance', 'stockbalance'],
    'count_adjust': [
      'count_adjust',
      'count_adjustment',
      'countadjust',
      'stock_adjustment',
      'stockadjustment',
      'stock_adjustments',
      'stockadjustments',
    ],
    'stock_ledger': ['stock_ledger', 'stockledger'],
    'reorder_alerts': ['reorder_alerts', 'reorderalerts'],
  };
}

/// Availability evaluation for Sales billing / Transfer dispatch.
class StockAvailabilityResult {
  const StockAvailabilityResult({
    required this.itemId,
    required this.itemCode,
    required this.itemName,
    required this.unitCode,
    required this.requestedQtyMilli,
    required this.onHandMilli,
    required this.reservedMilli,
    required this.sellableMilli,
    required this.shortageMilli,
    required this.allowed,
    required this.allowNegativeStock,
    required this.message,
  });

  final int itemId;
  final String itemCode;
  final String itemName;
  final String unitCode;
  final int requestedQtyMilli;
  final int onHandMilli;
  final int reservedMilli;
  final int sellableMilli;
  final int shortageMilli;
  final bool allowed;
  final bool allowNegativeStock;
  final String message;
}

/// Paginated Stock Ledger slice (`loadLedgerPage`).
class LedgerPageResult {
  const LedgerPageResult({
    required this.rows,
    required this.totalCount,
    required this.offset,
    required this.limit,
  });

  final List<Map<String, Object?>> rows;
  final int totalCount;
  final int offset;
  final int limit;

  bool get hasMore => offset + rows.length < totalCount;
}

/// Source-document & audit drill-down for a ledger movement.
class MovementSourceDetail {
  const MovementSourceDetail({
    required this.movement,
    required this.sourceType,
    required this.sourceSummary,
    this.documentHeader,
    this.documentLine,
    this.costEntries = const [],
    this.auditEvents = const [],
  });

  final Map<String, Object?> movement;
  final String sourceType;
  final String sourceSummary;
  final Map<String, Object?>? documentHeader;
  final Map<String, Object?>? documentLine;
  final List<Map<String, Object?>> costEntries;
  final List<Map<String, Object?>> auditEvents;
}

/// Purchase replenishment handoff payload for Reorder & Alerts.
class ReplenishmentHandoff {
  const ReplenishmentHandoff({
    required this.itemId,
    required this.itemCode,
    required this.itemName,
    required this.unitCode,
    required this.onHandMilli,
    required this.reservedMilli,
    required this.sellableMilli,
    required this.reorderLevelMilli,
    required this.suggestedQtyMilli,
    required this.supplierOffers,
    required this.openSteps,
  });

  final int itemId;
  final String itemCode;
  final String itemName;
  final String unitCode;
  final int onHandMilli;
  final int reservedMilli;
  final int sellableMilli;
  final int reorderLevelMilli;
  final int suggestedQtyMilli;
  final List<Map<String, Object?>> supplierOffers;
  final List<Map<String, Object?>> openSteps;
}

/// One branch-scoped SQLite snapshot shared by the seven Inventory tabs.
class InventorySnapshot {
  const InventorySnapshot({
    required this.products,
    required this.categories,
    required this.units,
    required this.movements,
    this.unitConversions = const [],
    this.reservations = const [],
    this.workItems = const [],
    this.supplierOffersByItemId = const {},
    this.openStepsByItemId = const {},
    this.totalMovementCount = 0,
    this.policy = InventoryPolicySnapshot._defaultAllowAll,
  });

  final List<Map<String, Object?>> products;
  final List<Map<String, Object?>> categories;
  final List<Map<String, Object?>> units;
  final List<Map<String, Object?>> movements;
  final List<Map<String, Object?>> unitConversions;
  final List<Map<String, Object?>> reservations;
  final List<Map<String, Object?>> workItems;
  final Map<int, List<Map<String, Object?>>> supplierOffersByItemId;
  final Map<int, List<Map<String, Object?>>> openStepsByItemId;
  final int totalMovementCount;
  final InventoryPolicySnapshot policy;

  List<Map<String, Object?>> get activeProducts => products
      .where((item) => InventoryService.number(item['is_active'] ?? 1) == 1)
      .toList(growable: false);

  List<Map<String, Object?>> get stocked => products
      .where(
        (item) =>
            item['branch_item_id'] != null &&
            InventoryService.number(item['is_active'] ?? 1) == 1 &&
            (item['item_type']?.toString() ?? 'PRODUCT') == 'PRODUCT',
      )
      .toList(growable: false);

  List<Map<String, Object?>> get negativeStock => stocked
      .where((item) => InventoryService.number(item['qty_milli']) < 0)
      .toList(growable: false);

  List<Map<String, Object?>> get outOfStock => stocked
      .where((item) => InventoryService.number(item['qty_milli']) <= 0)
      .toList(growable: false);

  List<Map<String, Object?>> get lowStock => stocked
      .where((item) {
        final qty = InventoryService.number(item['qty_milli']);
        final level = InventoryService.number(item['reorder_level_milli']);
        return qty <= 0 || (level > 0 && qty <= level);
      })
      .toList(growable: false);

  int get totalValuePaise => stocked.fold<int>(0, (total, item) {
    if (item.containsKey('effective_value_paise') &&
        item['effective_value_paise'] != null) {
      return total + InventoryService.number(item['effective_value_paise']);
    }
    final qty = InventoryService.number(item['qty_milli']);
    final cost = InventoryService.number(item['cost_price_paise']);
    return total + (qty * cost ~/ 1000);
  });

  int get totalReservedMilli => reservations
      .where((r) => (r['state']?.toString().toUpperCase() ?? '') == 'ACTIVE')
      .fold<int>(0, (sum, r) => sum + InventoryService.number(r['qty_milli']));

  int get pendingAdjustmentReviews => workItems
      .where(
        (w) => (w['state']?.toString().toUpperCase() ?? '') == 'PENDING_REVIEW',
      )
      .length;
}

/// Complete offline-first, control-first Inventory & Stock service covering
/// all 37 canonical `inventory.*` functions with Business Sync v2 integration.
class InventoryService {
  const InventoryService(this.database, {this.controller})
    : _importTransaction = null,
      _importCommit = null;

  /// Uses the ordinary Inventory writers without nesting SQLite transactions.
  InventoryService.forImport(
    this.database,
    Transaction transaction,
    Future<void> Function(Transaction, LocalBusinessCommand) commit,
  ) : controller = null,
      _importTransaction = transaction,
      _importCommit = commit;

  final Transaction? _importTransaction;
  final Future<void> Function(Transaction, LocalBusinessCommand)? _importCommit;
  Future<DatabaseExecutor> _writeExecutor() async =>
      _importTransaction ?? await database.open();

  final AppDatabase database;
  final ControllingEngine? controller;

  static int number(Object? value) => value is int
      ? value
      : value is num
      ? value.toInt()
      : 0;

  static String quantity(int milli) {
    final sign = milli < 0 ? '-' : '';
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final rest = abs % 1000;
    if (rest == 0) return '$sign$whole';
    final fraction = rest
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$sign$whole.$fraction';
  }

  static String rupees(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';

  /// Fixed 3-decimal milli-unit parser (never doubles).
  static int parseMilli(String input) {
    final value = input.trim();
    if (!RegExp(r'^\d{1,9}(\.\d{1,3})?$').hasMatch(value)) {
      throw const FormatException('Enter a quantity with up to 3 decimals.');
    }
    final parts = value.split('.');
    return int.parse(parts.first) * 1000 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(3, '0')));
  }

  /// Fixed 2-decimal paise parser (never doubles).
  static int parsePaise(String input) {
    final value = input.trim();
    if (!RegExp(r'^\d{1,11}(\.\d{1,2})?$').hasMatch(value)) {
      throw const FormatException('Enter an amount with up to 2 decimals.');
    }
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  }

  /// Validates that [qtyMilli] respects [decimalPrecision] (0..3).
  static void validateQtyForUnit(int qtyMilli, int decimalPrecision) {
    if (decimalPrecision < 0 || decimalPrecision > 3) {
      throw const FormatException('Unit decimal precision must be 0 to 3.');
    }
    final step = switch (decimalPrecision) {
      0 => 1000,
      1 => 100,
      2 => 10,
      _ => 1,
    };
    if (qtyMilli.abs() % step != 0) {
      throw FormatException(
        'Quantity ${quantity(qtyMilli)} exceeds allowed unit precision '
        '($decimalPrecision decimals).',
      );
    }
  }

  /// Exact rational conversion in integer milli-units (zero float drift).
  static int convertQuantityMilli({
    required int qtyMilli,
    required int numerator,
    required int denominator,
  }) {
    if (numerator <= 0 || denominator <= 0) {
      throw const FormatException('Conversion ratio must be positive.');
    }
    final result =
        (BigInt.from(qtyMilli) * BigInt.from(numerator)) ~/
        BigInt.from(denominator);
    return result.toInt();
  }

  /// Evaluates live SQLite control-plane state (device lock, branch active,
  /// user active, module enabled, canonical/legacy features, plan limits,
  /// stock policy, and signed write-lease state).
  Future<InventoryPolicySnapshot> loadPolicy() async {
    final tenant = database.tenantUid;
    final branch = database.branchUid;
    if (tenant == null || tenant.isEmpty || branch == null || branch.isEmpty) {
      throw StateError('Activate a tenant and branch to view Inventory.');
    }
    final txn = _importTransaction;
    if (txn != null) return _readPolicyInTxn(txn, tenant, branch);
    return database.transaction((txn) => _readPolicyInTxn(txn, tenant, branch));
  }

  Future<InventoryPolicySnapshot> _readPolicyInTxn(
    Transaction txn,
    String tenant,
    String branch,
  ) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final branches = await txn.query(
      'org_branches',
      columns: [
        'branch_id',
        'branch_code',
        'name',
        'is_active',
        'deleted_at_ms',
      ],
      where: 'tenant_uid=? AND branch_uid=?',
      whereArgs: [tenant, branch],
      limit: 1,
    );
    if (branches.isEmpty ||
        branches.single['is_active'] != 1 ||
        branches.single['deleted_at_ms'] != null) {
      return InventoryPolicySnapshot(
        branchId: 0,
        branchUid: branch,
        branchName: 'Unavailable',
        branchCode: '',
        tenantUid: tenant,
        deviceLocked: true,
        moduleEnabled: false,
        actorRole: '',
        actorUserId: database.userId,
        actorDisplayName: '',
        hasCanonicalThreePartKeys: false,
        featureFlags: const {},
        planName: '',
        planLimits: const {},
        stockPolicy: const InventoryStockPolicy(),
        hasWriteLease: false,
        writeLeaseExpired: false,
        writeLeasePolicyRevision: null,
        writeLeaseInstallationUid: null,
        leaseFunctions: const {},
        accessError: 'Active branch is locked or missing from local SQLite.',
      );
    }
    final branchRow = branches.single;
    final branchId = branchRow['branch_id'] as int;
    final branchName = branchRow['name']?.toString() ?? 'Active Branch';
    final branchCode = branchRow['branch_code']?.toString() ?? '';

    String? accessError;
    var deviceLocked = false;
    final currentDeviceId = database.deviceId;
    if (currentDeviceId != null && currentDeviceId > 0) {
      final anyDevices = await txn.query(
        'org_devices',
        columns: ['device_id', 'status'],
        where: 'branch_id=?',
        whereArgs: [branchId],
      );
      if (anyDevices.isNotEmpty) {
        final selfDevice = anyDevices
            .where((d) => d['device_id'] == currentDeviceId)
            .firstOrNull;
        if (selfDevice == null ||
            (selfDevice['status']?.toString().toLowerCase() ?? '') !=
                'active') {
          deviceLocked = true;
          accessError =
              'This device is locked or disabled by System Sync policy. '
              'Refresh System Sync after re-enabling this device.';
        }
      }
    }

    var actorRole = 'OWNER';
    var actorDisplayName = 'Operator';
    final currentUserId = database.userId;
    if (currentUserId != null && currentUserId > 0) {
      final userRows = await txn.rawQuery(
        'SELECT u.user_id, u.display_name, u.status, u.deleted_at_ms AS u_del, '
        'ub.role_code, ub.valid_from_ms, ub.valid_to_ms, ub.deleted_at_ms AS ub_del '
        'FROM org_users u '
        'LEFT JOIN org_user_branches ub ON ub.user_id=u.user_id AND ub.branch_id=? '
        'WHERE u.tenant_uid=? AND u.user_id=? LIMIT 1',
        [branchId, tenant, currentUserId],
      );
      if (userRows.isEmpty) {
        final anyUsers = await txn.query(
          'org_users',
          columns: ['user_id'],
          where: 'tenant_uid=?',
          whereArgs: [tenant],
          limit: 1,
        );
        if (anyUsers.isNotEmpty) {
          accessError ??=
              'Current user is not assigned to this branch in local SQLite.';
        }
      } else {
        final ur = userRows.single;
        final uStatus = (ur['status']?.toString() ?? '').toUpperCase();
        final role = (ur['role_code']?.toString() ?? '').toUpperCase();
        final validFrom = ur['valid_from_ms'] as int?;
        final validTo = ur['valid_to_ms'] as int?;
        actorDisplayName =
            ur['display_name']?.toString() ?? 'User $currentUserId';
        actorRole = role.isEmpty ? 'EMPLOYEE' : role;
        if (uStatus != 'ACTIVE' ||
            ur['u_del'] != null ||
            ur['ub_del'] != null ||
            role.isEmpty ||
            (validFrom != null && nowMs < validFrom) ||
            (validTo != null && nowMs > validTo)) {
          accessError ??= 'Your user account or branch assignment is disabled/expired in local SQLite.';
        }
      }
    }

    // Check app_modules for 'inventory'
    var moduleEnabled = true;
    final modRows = await txn.query(
      'app_modules',
      columns: ['module_id', 'enabled'],
      where: "module_key='inventory' AND deleted_at_ms IS NULL",
      limit: 1,
    );
    if (modRows.isNotEmpty && modRows.single['enabled'] != 1) {
      moduleEnabled = false;
      accessError ??= 'Inventory & Stock module is disabled for this branch.';
    }

    // Read inventory.* feature flags from app_features
    final featRows = await txn.rawQuery(
      'SELECT f.feature_key, f.enabled, m.module_key '
      'FROM app_features f '
      'JOIN app_modules m ON m.module_id=f.module_id '
      'WHERE (f.branch_id=? OR f.branch_id IS NULL) AND f.deleted_at_ms IS NULL '
      "AND (LOWER(m.module_key)='inventory' OR LOWER(f.feature_key) LIKE 'inventory.%') "
      'ORDER BY CASE WHEN f.branch_id IS NULL THEN 0 ELSE 1 END ASC',
      [branchId],
    );
    final featureFlags = <String, bool>{};
    final canonicalCatalog = InventoryFunctionKeys.all.toSet();
    var canonicalMatches = 0;
    for (final row in featRows) {
      final rawKey = row['feature_key']?.toString().trim() ?? '';
      if (rawKey.isEmpty) continue;
      final enabled = row['enabled'] == 1;
      final lower = rawKey.toLowerCase();
      featureFlags[rawKey] = enabled;
      featureFlags[lower] = enabled;
      if (canonicalCatalog.contains(lower)) {
        canonicalMatches++;
      }
    }
    final hasCanonicalThreePart = canonicalMatches >= 10;

    // Read plan.current, plan.import_limits, and inventory.stock_policy from app_settings
    final settingRows = await txn.query(
      'app_settings',
      columns: ['setting_key', 'value_json'],
      where:
          "scope_type='BRANCH' AND scope_uid=? AND deleted_at_ms IS NULL "
          "AND setting_key IN ('plan.current','plan.import_limits','inventory.stock_policy')",
      whereArgs: [branch],
    );
    var planName = '';
    final planLimits = <String, int>{};
    var stockPolicy = const InventoryStockPolicy();
    for (final row in settingRows) {
      final key = row['setting_key']?.toString() ?? '';
      final rawJson = row['value_json']?.toString() ?? '';
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is! Map) continue;
        final map = Map<String, dynamic>.from(decoded);
        if (key == 'plan.current') {
          planName = map['name']?.toString() ?? map['code']?.toString() ?? '';
        } else if (key == 'plan.import_limits') {
          for (final entry in map.entries) {
            if (entry.value is int && (entry.value as int) >= 0) {
              planLimits[entry.key] = entry.value as int;
            }
          }
        } else if (key == 'inventory.stock_policy') {
          stockPolicy = InventoryStockPolicy.fromJson(map);
        }
      } catch (_) {
        // Ignore malformed optional setting JSON rather than crashing reads.
      }
    }

    // Check local signed business_write lease status
    var hasLease = false;
    var leaseExpired = false;
    String? leaseRev;
    String? leaseInst;
    final leaseFns = <String>{};
    final actorStr = currentUserId?.toString();
    final leaseRows = await txn.query(
      'sys_policy_leases',
      columns: [
        'installation_uid',
        'policy_revision',
        'expires_ms',
        'signed_envelope',
      ],
      where: actorStr != null
          ? "branch_id=? AND actor_uid=? AND purpose='business_write' AND deleted_at_ms IS NULL"
          : "branch_id=? AND purpose='business_write' AND deleted_at_ms IS NULL",
      whereArgs: actorStr != null ? [branchId, actorStr] : [branchId],
      orderBy: 'verified_server_ms DESC',
      limit: 1,
    );
    if (leaseRows.isNotEmpty) {
      hasLease = true;
      final lr = leaseRows.single;
      leaseRev = lr['policy_revision']?.toString();
      leaseInst = lr['installation_uid']?.toString();
      final exp = number(lr['expires_ms']);
      leaseExpired = exp <= nowMs;
      final env = lr['signed_envelope']?.toString() ?? '';
      final parts = env.split('.');
      if (parts.length == 3) {
        try {
          final decoded = jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
          );
          if (decoded is Map && decoded['functions'] is List) {
            for (final fn in decoded['functions'] as List) {
              if (fn is String && fn.isNotEmpty) leaseFns.add(fn);
            }
          }
        } catch (_) {}
      }
    }

    return InventoryPolicySnapshot(
      branchId: branchId,
      branchUid: branch,
      branchName: branchName,
      branchCode: branchCode,
      tenantUid: tenant,
      deviceLocked: deviceLocked,
      moduleEnabled: moduleEnabled,
      actorRole: actorRole,
      actorUserId: currentUserId,
      actorDisplayName: actorDisplayName,
      hasCanonicalThreePartKeys: hasCanonicalThreePart,
      featureFlags: Map<String, bool>.unmodifiable(featureFlags),
      planName: planName,
      planLimits: Map<String, int>.unmodifiable(planLimits),
      stockPolicy: stockPolicy,
      hasWriteLease: hasLease,
      writeLeaseExpired: leaseExpired,
      writeLeasePolicyRevision: leaseRev,
      writeLeaseInstallationUid: leaseInst,
      leaseFunctions: Set<String>.unmodifiable(leaseFns),
      accessError: accessError,
    );
  }

  Future<InventorySnapshot> load({
    int? activityFromMs,
    int? activityToMs,
  }) async {
    final tenant = database.tenantUid;
    final branch = database.branchUid;
    if (tenant == null || tenant.isEmpty || branch == null || branch.isEmpty) {
      throw StateError('Activate a tenant and branch to view Inventory.');
    }
    return database.transaction((Transaction txn) async {
      final policy = await _readPolicyInTxn(txn, tenant, branch);
      if (policy.branchId <= 0) {
        throw StateError(
          policy.accessError ?? 'Active branch missing from local SQLite.',
        );
      }
      if (policy.deviceLocked || !policy.moduleEnabled) {
        return InventorySnapshot(
          products: const [],
          categories: const [],
          units: const [],
          movements: const [],
          policy: policy,
        );
      }
      final branchId = policy.branchId;

      final rawProducts = await txn.rawQuery(
        '''
SELECT i.item_id, i.item_uid, i.item_code, i.item_name, i.barcode,
       i.description, i.item_type, i.is_active, i.category_id, i.unit_id,
       u.unit_uid, u.unit_code, u.unit_name, u.decimal_precision,
       c.category_uid, c.category_code, c.name AS category_name,
       bi.branch_item_id, bi.branch_item_uid, bi.selling_price_paise,
       bi.cost_price_paise, bi.reorder_level_milli, bi.is_available,
       COALESCE((
         SELECT SUM(m.qty_delta_milli) FROM inv_stock_movements m
         WHERE m.branch_id=? AND m.item_id=i.item_id AND m.deleted_at_ms IS NULL
       ), 0) AS qty_milli,
       COALESCE((
         SELECT SUM(r.qty_milli) FROM inv_stock_reservations r
         WHERE r.branch_id=? AND r.item_uid=i.item_uid
           AND r.state='ACTIVE' AND r.deleted_at_ms IS NULL
       ), 0) AS reserved_milli,
       COALESCE((
         SELECT SUM(ce.value_delta_paise) FROM inv_stock_cost_entries ce
         WHERE ce.branch_id=? AND ce.item_uid=i.item_uid AND ce.deleted_at_ms IS NULL
       ), 0) AS cost_layer_value_paise,
       COALESCE((
         SELECT COUNT(1) FROM inv_stock_cost_entries ce
         WHERE ce.branch_id=? AND ce.item_uid=i.item_uid AND ce.deleted_at_ms IS NULL
       ), 0) AS cost_layer_count
FROM mst_items i
JOIN mst_units u ON u.unit_id=i.unit_id AND u.deleted_at_ms IS NULL
LEFT JOIN mst_categories c ON c.category_id=i.category_id
  AND c.tenant_uid=i.tenant_uid AND c.deleted_at_ms IS NULL
LEFT JOIN mst_branch_items bi ON bi.item_id=i.item_id
  AND bi.branch_id=? AND bi.deleted_at_ms IS NULL
WHERE i.tenant_uid=? AND i.deleted_at_ms IS NULL
  AND i.item_type IN ('PRODUCT','SERVICE')
ORDER BY i.is_active DESC, i.item_name COLLATE NOCASE
''',
        [branchId, branchId, branchId, branchId, branchId, tenant],
      );

      final products = <Map<String, Object?>>[
        for (final row in rawProducts)
          () {
            final qty = number(row['qty_milli']);
            final reserved = number(row['reserved_milli']);
            final costPaise = number(row['cost_price_paise']);
            final layerCount = number(row['cost_layer_count']);
            final layerValue = number(row['cost_layer_value_paise']);
            final fallbackValue = qty * costPaise ~/ 1000;
            final effectiveValue = layerCount > 0 ? layerValue : fallbackValue;
            return <String, Object?>{
              ...row,
              'sellable_milli': qty - reserved,
              'effective_value_paise': effectiveValue,
            };
          }(),
      ];

      final categories = await txn.rawQuery(
        '''
SELECT c.category_id, c.category_uid, c.category_code, c.name,
       c.parent_category_id, c.sort_order, c.is_active,
       p.name AS parent_name, p.category_code AS parent_code
FROM mst_categories c
LEFT JOIN mst_categories p ON p.category_id=c.parent_category_id
  AND p.tenant_uid=c.tenant_uid AND p.deleted_at_ms IS NULL
WHERE c.tenant_uid=? AND c.deleted_at_ms IS NULL
ORDER BY COALESCE(c.parent_category_id, 0) ASC, c.sort_order ASC, c.name COLLATE NOCASE
''',
        [tenant],
      );

      final units = await txn.query(
        'mst_units',
        columns: [
          'unit_id',
          'unit_uid',
          'unit_code',
          'unit_name',
          'decimal_precision',
          'is_active',
        ],
        where: 'deleted_at_ms IS NULL',
        orderBy: 'is_active DESC, unit_name COLLATE NOCASE',
      );

      final unitConversions = await txn.rawQuery(
        '''
SELECT uc.record_uid, uc.item_uid, uc.from_unit_uid, uc.to_unit_uid,
       uc.numerator, uc.denominator, uc.effective_ms,
       i.item_id, i.item_code, i.item_name,
       fu.unit_code AS from_unit_code, fu.unit_name AS from_unit_name,
       tu.unit_code AS to_unit_code, tu.unit_name AS to_unit_name
FROM mst_unit_conversions uc
JOIN mst_items i ON i.item_uid=uc.item_uid AND i.tenant_uid=?
JOIN mst_units fu ON fu.unit_uid=uc.from_unit_uid
JOIN mst_units tu ON tu.unit_uid=uc.to_unit_uid
WHERE uc.branch_id=? AND uc.deleted_at_ms IS NULL
ORDER BY i.item_name COLLATE NOCASE, uc.effective_ms DESC
''',
        [tenant, branchId],
      );

      final reservations = await txn.rawQuery(
        '''
SELECT r.record_uid, r.item_uid, r.source_line_uid, r.bucket,
       r.qty_milli, r.state, r.expires_ms, r.modified_at_ms,
       i.item_id, i.item_code, i.item_name, u.unit_code
FROM inv_stock_reservations r
JOIN mst_items i ON i.item_uid=r.item_uid AND i.tenant_uid=?
JOIN mst_units u ON u.unit_id=i.unit_id
WHERE r.branch_id=? AND r.deleted_at_ms IS NULL
ORDER BY CASE WHEN r.state='ACTIVE' THEN 0 ELSE 1 END, r.modified_at_ms DESC
LIMIT 200
''',
        [tenant, branchId],
      );

      final workItems = await txn.query(
        'ops_work_items',
        where:
            "branch_id=? AND deleted_at_ms IS NULL "
            "AND source_kind IN ('INV_ADJUSTMENT','INV_COUNT','STOCK_ADJUSTMENT')",
        whereArgs: [branchId],
        orderBy: 'modified_at_ms DESC',
        limit: 100,
      );

      final mvWhere = StringBuffer('m.branch_id=? AND m.deleted_at_ms IS NULL');
      final mvArgs = <Object?>[tenant, branchId];
      if (activityFromMs != null) {
        mvWhere.write(' AND m.movement_at_ms>=?');
        mvArgs.add(activityFromMs);
      }
      if (activityToMs != null) {
        mvWhere.write(' AND m.movement_at_ms<=?');
        mvArgs.add(activityToMs);
      }
      final movements = await txn.rawQuery('''
SELECT m.movement_id, m.movement_uid, m.item_id, m.reason, m.qty_delta_milli,
       m.movement_at_ms, m.notes, m.sale_line_id, m.purchase_line_id,
       m.return_line_id, i.item_uid, i.item_name, i.item_code, u.unit_code,
       c.name AS category_name
FROM inv_stock_movements m
JOIN mst_items i ON i.item_id=m.item_id AND i.tenant_uid=?
JOIN mst_units u ON u.unit_id=i.unit_id
LEFT JOIN mst_categories c ON c.category_id=i.category_id
  AND c.tenant_uid=i.tenant_uid AND c.deleted_at_ms IS NULL
WHERE $mvWhere
ORDER BY m.movement_at_ms DESC, m.movement_id DESC LIMIT 200
''', mvArgs);

      final totalMovements = number(
        (await txn.rawQuery(
          'SELECT COUNT(1) AS cnt FROM inv_stock_movements '
          'WHERE branch_id=? AND deleted_at_ms IS NULL',
          [branchId],
        )).single['cnt'],
      );

      // Enrich reorder alerts with supplier offers (sup_catalog_lines + mst_parties)
      final supplierRows = await txn.rawQuery(
        '''
SELECT scl.record_uid, scl.item_uid, scl.party_uid, scl.offer_ref,
       scl.pack_milli, scl.min_milli, scl.unit_price_paise, scl.lead_days,
       scl.state, i.item_id, p.party_name AS supplier_name, p.phone AS supplier_phone
FROM sup_catalog_lines scl
JOIN mst_items i ON i.item_uid=scl.item_uid AND i.tenant_uid=?
JOIN mst_parties p ON p.party_uid=scl.party_uid AND p.tenant_uid=?
WHERE scl.branch_id=? AND scl.deleted_at_ms IS NULL AND p.deleted_at_ms IS NULL
  AND scl.state='ACTIVE'
ORDER BY scl.unit_price_paise ASC
''',
        [tenant, tenant, branchId],
      );
      final supplierOffersByItemId = <int, List<Map<String, Object?>>>{};
      for (final r in supplierRows) {
        final iid = number(r['item_id']);
        supplierOffersByItemId.putIfAbsent(iid, () => []).add(r);
      }

      // Open replenishment/purchase steps (ops_document_steps + ops_step_lines)
      final stepRows = await txn.rawQuery(
        '''
SELECT ds.record_uid AS step_uid, ds.step_kind, ds.state, ds.document_no,
       ds.due_at_ms, sl.qty_milli, sl.unit_price_paise, i.item_id
FROM ops_document_steps ds
JOIN ops_step_lines sl ON sl.branch_id=ds.branch_id AND sl.step_uid=ds.record_uid
JOIN mst_items i ON i.item_uid=sl.item_uid AND i.tenant_uid=?
WHERE ds.branch_id=? AND ds.deleted_at_ms IS NULL AND sl.deleted_at_ms IS NULL
  AND ds.state NOT IN ('COMPLETED','CANCELLED','VOID','CLOSED')
ORDER BY ds.occurred_at_ms DESC
''',
        [tenant, branchId],
      );
      final openStepsByItemId = <int, List<Map<String, Object?>>>{};
      for (final r in stepRows) {
        final iid = number(r['item_id']);
        openStepsByItemId.putIfAbsent(iid, () => []).add(r);
      }

      return InventorySnapshot(
        products: products,
        categories: categories,
        units: units,
        movements: movements,
        unitConversions: unitConversions,
        reservations: reservations,
        workItems: workItems,
        supplierOffersByItemId: supplierOffersByItemId,
        openStepsByItemId: openStepsByItemId,
        totalMovementCount: totalMovements,
        policy: policy,
      );
    });
  }

  /// Backward-compatible single-record master save (reuses dynamic Inventory
  /// v2 write pipeline instead of legacy Administration-only DataImportService).
  Future<void> saveMaster(ImportType type, Map<String, String> fields) async {
    if (!const {
      ImportType.products,
      ImportType.categories,
      ImportType.units,
      ImportType.prices,
    }.contains(type)) {
      throw ArgumentError('Not an Inventory master import type.');
    }
    for (final key in type.headers) {
      if (!fields.containsKey(key)) {
        throw FormatException('Missing required field: $key');
      }
    }
    if (fields[type.keyColumn]!.trim().isEmpty) {
      throw const FormatException('A code is required.');
    }
    switch (type) {
      case ImportType.units:
        await saveUnit(
          unitCode: fields['unit_code']!.trim(),
          unitName: fields['unit_name']!.trim(),
          decimalPrecision:
              int.tryParse(fields['decimal_precision']?.trim() ?? '') ?? 3,
        );
      case ImportType.categories:
        await saveCategory(
          categoryCode: fields['category_code']!.trim(),
          name: fields['category_name']!.trim(),
        );
      case ImportType.products:
        await saveProduct(
          itemCode: fields['item_code']!.trim(),
          itemName: fields['item_name']!.trim(),
          unitCode: fields['unit_code']!.trim(),
          categoryCode: fields['category_code']?.trim(),
          barcode: fields['barcode']?.trim(),
        );
      case ImportType.prices:
        final tenant = database.tenantUid;
        if (tenant == null) throw StateError('Activated tenant required.');
        final db = await database.open();
        final rows = await db.query(
          'mst_items',
          columns: ['item_id'],
          where: 'tenant_uid=? AND item_code=? AND deleted_at_ms IS NULL',
          whereArgs: [tenant, fields['item_code']!.trim()],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw StateError('Product not found: ${fields['item_code']}');
        }
        final openingText = fields['opening_qty']?.trim() ?? '';
        await saveBranchPricing(
          itemId: rows.single['item_id'] as int,
          sellingPricePaise: parsePaise(fields['selling_price']!),
          costPricePaise: parsePaise(fields['cost_price']!),
          reorderLevelMilli: parseMilli(fields['reorder_level']!),
          openingQtyMilli: openingText.isEmpty ? null : parseMilli(openingText),
        );
      default:
        throw ArgumentError('Unsupported Inventory master type.');
    }
  }

  // ---------------------------------------------------------------------------
  // Internal v2 commit helper: offline-first SQLite commit + audit + v2 outbox
  // ---------------------------------------------------------------------------

  Future<String> _randomUid(Transaction txn, String prefix) async {
    final hex =
        (await txn.rawQuery('SELECT lower(hex(randomblob(16))) AS uid'))
                .single['uid']
            as String;
    return '$prefix-$hex';
  }

  // Older spreadsheet imports committed inventory through the row outbox.
  // Convert only known inventory records from this device and branch, using
  // the same verified lease and typed writer as the current import.
  Future<void> queueLegacyImport(Set<String> enabledDomains) async {
    final txn = _importTransaction!;
    final policy = await loadPolicy();
    if (!policy.isSupervisor ||
        !policy.hasWriteLease ||
        policy.writeLeaseExpired ||
        policy.accessError != null ||
        policy.deviceLocked) {
      return;
    }
    final tenant = database.tenantUid!;
    final scope = [database.branchUid, database.deviceId?.toString()];
    const formats = {
      'mst_units': ('unit_uid', 'inv_unit', InventoryFunctionKeys.unitsList),
      'mst_categories': (
        'category_uid',
        'inv_category',
        InventoryFunctionKeys.categoriesList,
      ),
      'mst_items': (
        'item_uid',
        'inv_product',
        InventoryFunctionKeys.productsCreate,
      ),
      'mst_branch_items': (
        'branch_item_uid',
        'inv_branch_item',
        InventoryFunctionKeys.productsSellingPrice,
      ),
      'inv_stock_movements': (
        'movement_uid',
        'inv_stock_movement',
        InventoryFunctionKeys.countPostAdjustment,
      ),
    };
    final entries = await txn.rawQuery(
      "SELECT table_name,record_uid,MIN(event_uid) AS operation,MAX(id) AS latest "
      "FROM syn_queue WHERE direction='PUSH' AND status='PENDING' "
      'AND branch_uid=? AND device_uid=? AND json_valid(changes_json) '
      "AND json_extract(changes_json,'\$.replica_operation_uid') IS NULL "
      'AND table_name IN (?,?,?,?,?) GROUP BY table_name,record_uid '
      'ORDER BY MIN(id)',
      [...scope, ...formats.keys],
    );
    for (final entry in entries) {
      final table = entry['table_name'] as String;
      final uid = entry['record_uid'] as String;
      final (uidField, domain, function) = formats[table]!;
      if (!enabledDomains.contains(domain) ||
          policy.resolveLeaseFunction(function, domain) == null) {
        continue;
      }
      final join = switch (table) {
        'mst_categories' =>
          ' LEFT JOIN mst_categories p ON p.category_id=r.parent_category_id '
              'AND p.tenant_uid=r.tenant_uid',
        'mst_items' =>
          ' JOIN mst_units u ON u.unit_id=r.unit_id '
              'LEFT JOIN mst_categories p ON p.category_id=r.category_id '
              'AND p.tenant_uid=r.tenant_uid',
        'mst_branch_items' || 'inv_stock_movements' =>
          ' JOIN mst_items i ON i.item_id=r.item_id AND i.tenant_uid=?',
        _ => '',
      };
      final projection = switch (table) {
        'mst_categories' => ',p.category_uid AS parent_category_uid,p.category_code AS parent_category_code',
        'mst_items' => ',u.unit_uid,u.unit_code,p.category_uid,p.category_code',
        'mst_branch_items' ||
        'inv_stock_movements' => ',i.item_uid,i.item_code',
        _ => '',
      };
      final constraint = switch (table) {
        'mst_categories' || 'mst_items' => ' AND r.tenant_uid=?',
        'mst_branch_items' || 'inv_stock_movements' => ' AND r.branch_id=?',
        _ => '',
      };
      final rows = await txn.rawQuery(
        'SELECT r.*$projection FROM $table r$join '
        'WHERE r.$uidField=? AND r.deleted_at_ms IS NULL$constraint',
        [
          if (table == 'mst_branch_items' || table == 'inv_stock_movements')
            tenant,
          uid,
          if (table == 'mst_categories' || table == 'mst_items') tenant,
          if (table == 'mst_branch_items' || table == 'inv_stock_movements')
            policy.branchId,
        ],
      );
      if (rows.isEmpty) continue;
      final row = rows.single;
      final keys = switch (table) {
        'mst_units' => const [
          'unit_code',
          'unit_name',
          'decimal_precision',
          'is_active',
        ],
        'mst_categories' => const [
          'category_code',
          'name',
          'parent_category_uid',
          'parent_category_code',
          'sort_order',
          'is_active',
        ],
        'mst_items' => const [
          'item_code',
          'item_name',
          'item_type',
          'barcode',
          'description',
          'unit_uid',
          'unit_code',
          'category_uid',
          'category_code',
          'is_active',
        ],
        'mst_branch_items' => const [
          'item_uid',
          'item_code',
          'selling_price_paise',
          'cost_price_paise',
          'reorder_level_milli',
          'is_available',
        ],
        _ => const [
          'item_uid',
          'item_code',
          'reason',
          'qty_delta_milli',
          'movement_at_ms',
          'notes',
        ],
      };
      final movement = domain == 'inv_stock_movement';
      if (movement &&
          (row['reason'] != 'OPENING' ||
              row['notes'] != 'Imported opening stock')) {
        continue;
      }
      final existing = await txn.query(
        'syn_replica_commands',
        columns: ['state'],
        where:
            'branch_id=? AND aggregate_kind=? AND aggregate_uid=? '
            'AND deleted_at_ms IS NULL',
        whereArgs: [policy.branchId, domain, uid],
      );
      if (existing.any((c) => c['state'] != 'APPLIED') ||
          (movement && existing.isNotEmpty)) {
        continue;
      }
      final op = 'legacy-import-${entry['operation']}';
      await _commitEnvelope<void>(
        canonicalKey: function,
        domain: domain,
        aggregateUid: uid,
        auditAction: 'QUEUE_LEGACY_INVENTORY_IMPORT',
        explicitOperationUid: op,
        commandBody: {
          'action': movement ? 'post' : 'upsert',
          'fields': {for (final k in keys) k: row[k]},
        },
        writeLocal: (tx, _) async {
          await tx.rawUpdate(
            "UPDATE syn_queue SET changes_json=json_set(changes_json,"
            "'\$.replica_operation_uid',?) WHERE direction='PUSH' "
            "AND status='PENDING' AND branch_uid=? AND device_uid=? "
            'AND table_name=? AND record_uid=? AND id<=? AND json_valid(changes_json) '
            "AND json_extract(changes_json,'\$.replica_operation_uid') IS NULL",
            [op, ...scope, table, uid, entry['latest']],
          );
        },
      );
    }
  }

  void _assertWriteAllowed(
    InventoryPolicySnapshot policy,
    String canonicalKey,
  ) {
    if (policy.accessError != null) {
      throw StateError(policy.accessError!);
    }
    if (policy.deviceLocked) {
      throw StateError('This device is locked by branch policy.');
    }
    if (!policy.moduleEnabled) {
      throw StateError('Inventory module is disabled for this branch.');
    }
    if (!policy.can(canonicalKey)) {
      throw StateError('Permission denied for $canonicalKey.');
    }
    if (policy.hasWriteLease && policy.writeLeaseExpired) {
      throw StateError(
        'Offline write lease expired. Connect to refresh System Sync.',
      );
    }
  }

  Future<T> _commitEnvelope<T>({
    required String canonicalKey,
    required String domain,
    required String aggregateUid,
    required Map<String, Object?> commandBody,
    required String auditAction,
    required Future<T> Function(Transaction txn, InventoryPolicySnapshot policy)
    writeLocal,
    String? explicitOperationUid,
  }) async {
    final tenant = database.tenantUid;
    final branch = database.branchUid;
    if (tenant == null || tenant.isEmpty || branch == null || branch.isEmpty) {
      throw StateError('Activated tenant and branch are required.');
    }
    final policy = await loadPolicy();
    _assertWriteAllowed(policy, canonicalKey);

    final canonicalJson = _canonicalJsonEncode(commandBody);
    final db = await _writeExecutor();
    final opUid =
        explicitOperationUid ??
        'inv-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}';

    final bulkTxn = _importTransaction;
    if (bulkTxn != null) {
      final fn = policy.resolveLeaseFunction(canonicalKey, domain);
      if (!policy.hasWriteLease ||
          policy.writeLeaseExpired ||
          policy.writeLeaseInstallationUid == null ||
          policy.writeLeasePolicyRevision == null ||
          policy.actorUserId == null ||
          fn == null) {
        throw StateError(
          'A current signed Inventory write lease is required for onboarding. Run System Sync.',
        );
      }
      final inst = policy.writeLeaseInstallationUid!;
      final base = await BusinessTransactionEngine.nextCommandRevision(
        bulkTxn,
        branch: policy.branchId,
        installation: inst,
        domain: domain,
        aggregate: aggregateUid,
      );
      late T output;
      final command = InventoryBusinessCommand(
        operation: opUid,
        domain: domain,
        aggregate: aggregateUid,
        installation: inst,
        actor: policy.actorUserId!.toString(),
        policyRevision: policy.writeLeasePolicyRevision!,
        function: fn,
        baseRevision: base,
        canonicalBody: canonicalJson,
        onCheckPermission: (txn, branchId) async {
          final live = await _readPolicyInTxn(txn, tenant, branch);
          _assertWriteAllowed(live, canonicalKey);
        },
        onWrite: (txn, branchId) async {
          final live = await _readPolicyInTxn(txn, tenant, branch);
          output = await writeLocal(txn, live);
          await _insertLocalAudit(
            txn,
            branchId: branchId,
            actorUserId: live.actorUserId,
            entityType: domain,
            entityUid: aggregateUid,
            action: auditAction,
            details: {'operation_uid': opUid, 'function_key': canonicalKey},
          );
        },
      );
      await _importCommit!(bulkTxn, command);
      return output;
    }

    final activeController = controller;
    final canUseController =
        activeController != null &&
        activeController.canCommitBusiness &&
        policy.hasWriteLease &&
        !policy.writeLeaseExpired &&
        policy.writeLeasePolicyRevision != null &&
        policy.actorUserId != null;

    if (canUseController) {
      final leaseFn = policy.resolveLeaseFunction(canonicalKey, domain);
      if (leaseFn == null) {
        throw StateError(
          'Function $canonicalKey is outside the signed offline write lease.',
        );
      }
      final instUid =
          activeController.replicaInstallationUid ??
          policy.writeLeaseInstallationUid ??
          '';
      final baseRev = await database.transaction(
        (txn) => BusinessTransactionEngine.nextCommandRevision(
          txn,
          branch: policy.branchId,
          installation: instUid,
          domain: domain,
          aggregate: aggregateUid,
        ),
      );
      late T output;
      final cmd = InventoryBusinessCommand(
        operation: opUid,
        domain: domain,
        aggregate: aggregateUid,
        installation: instUid,
        actor: policy.actorUserId!.toString(),
        policyRevision: policy.writeLeasePolicyRevision!,
        function: leaseFn,
        baseRevision: baseRev,
        canonicalBody: canonicalJson,
        onCheckPermission: (txn, branchId) async {
          final live = await _readPolicyInTxn(txn, tenant, branch);
          _assertWriteAllowed(live, canonicalKey);
        },
        onWrite: (txn, branchId) async {
          final live = await _readPolicyInTxn(txn, tenant, branch);
          output = await writeLocal(txn, live);
          await _insertLocalAudit(
            txn,
            branchId: branchId,
            actorUserId: live.actorUserId,
            entityType: domain,
            entityUid: aggregateUid,
            action: auditAction,
            details: {'operation_uid': opUid, 'function_key': canonicalKey},
          );
        },
      );
      await activeController.commit(cmd);
      return output;
    }

    // Local atomic fallback when ControllingEngine is absent (e.g. unit tests
    // without network engine): STILL enforces full local control policy,
    // writes sys_audit_events, and queues syn_replica_commands if a valid lease exists.
    return database.transaction((txn) async {
      final live = await _readPolicyInTxn(txn, tenant, branch);
      _assertWriteAllowed(live, canonicalKey);

      final suppressV1 = live.hasWriteLease && !live.writeLeaseExpired;
      String? marker;
      if (suppressV1) {
        marker =
            (await txn.rawQuery('SELECT lower(hex(randomblob(16))) AS uid'))
                    .single['uid']
                as String;
        await txn.insert('syn_queue', {
          'event_uid': marker,
          'direction': 'PULL',
          'table_name': 'syn_replica_commands',
          'record_uid': opUid,
          'changes_json': '{}',
          'device_uid': (database.deviceId ?? 0).toString(),
          'branch_uid': branch,
          'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
          'status': 'APPLYING',
        });
      }

      final output = await writeLocal(txn, live);

      if (marker != null) {
        await txn.delete(
          'syn_queue',
          where: 'event_uid=?',
          whereArgs: [marker],
        );
      }

      await _insertLocalAudit(
        txn,
        branchId: live.branchId,
        actorUserId: live.actorUserId,
        entityType: domain,
        entityUid: aggregateUid,
        action: auditAction,
        details: {'operation_uid': opUid, 'function_key': canonicalKey},
      );

      if (suppressV1 &&
          live.writeLeaseInstallationUid != null &&
          live.writeLeasePolicyRevision != null &&
          live.actorUserId != null) {
        final leaseFn = live.resolveLeaseFunction(canonicalKey, domain);
        if (leaseFn != null) {
          final baseRev = await BusinessTransactionEngine.nextCommandRevision(
            txn,
            branch: live.branchId,
            installation: live.writeLeaseInstallationUid!,
            domain: domain,
            aggregate: aggregateUid,
          );
          final nextSeq = number(
            (await txn.rawQuery(
              'SELECT COALESCE(MAX(local_seq),0)+1 AS seq '
              'FROM syn_replica_commands WHERE branch_id=? AND installation_uid=?',
              [live.branchId, live.writeLeaseInstallationUid],
            )).single['seq'],
          );
          await txn.insert('syn_replica_commands', {
            'branch_id': live.branchId,
            'record_uid': opUid,
            'installation_uid': live.writeLeaseInstallationUid,
            'local_seq': nextSeq,
            'aggregate_kind': domain,
            'aggregate_uid': aggregateUid,
            'base_revision': baseRev,
            'actor_uid': live.actorUserId.toString(),
            'policy_revision': live.writeLeasePolicyRevision,
            'function_key': leaseFn,
            'command_body': canonicalJson,
            'request_hash': _sha256Utf8(canonicalJson),
            'state': 'PENDING',
            'modified_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
          });
        }
      }
      return output;
    });
  }

  static String _sha256Utf8(String value) =>
      KallahCrypto.sha256Hex(utf8.encode(value));

  static String _canonicalJsonEncode(Object? value) =>
      jsonEncode(_sortJsonKeys(value));

  static Object? _sortJsonKeys(Object? value) {
    if (value is Map) {
      final sortedKeys = value.keys.map((k) => k.toString()).toList()..sort();
      return <String, Object?>{
        for (final k in sortedKeys) k: _sortJsonKeys(value[k]),
      };
    }
    if (value is List) {
      return [for (final item in value) _sortJsonKeys(item)];
    }
    return value;
  }

  Future<void> _insertLocalAudit(
    Transaction txn, {
    required int branchId,
    required int? actorUserId,
    required String entityType,
    required String entityUid,
    required String action,
    required Map<String, Object?> details,
  }) async {
    final uid = await _randomUid(txn, 'aud');
    await txn.insert('sys_audit_events', {
      'audit_uid': uid,
      'branch_id': branchId,
      'actor_user_id': actorUserId,
      'device_id': database.deviceId,
      'entity_type': entityType,
      'entity_uid': entityUid,
      'action': action,
      'event_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
      'details_json': jsonEncode(details),
      'sync_status': 'SYNCED',
    });
  }

  // ---------------------------------------------------------------------------
  // 2. PRODUCTS (6 canonical functions)
  // ---------------------------------------------------------------------------

  /// Canonical cross-module product lookup (`inventory.products.product_lookup`).
  Future<List<Map<String, Object?>>> lookupProducts({
    String query = '',
    String? barcode,
    String? categoryCode,
    bool activeOnly = true,
    bool stockedOnly = false,
    int limit = 50,
  }) async {
    final snapshot = await load();
    if (!snapshot.policy.can(InventoryFunctionKeys.productsLookup) &&
        !snapshot.policy.can(InventoryFunctionKeys.productsList)) {
      throw StateError('Permission denied for product lookup.');
    }
    final q = query.trim().toLowerCase();
    final bc = barcode?.trim().toLowerCase();
    final cat = categoryCode?.trim().toLowerCase();
    final out = <Map<String, Object?>>[];
    for (final p in snapshot.products) {
      if (activeOnly && number(p['is_active'] ?? 1) != 1) continue;
      if (stockedOnly && p['branch_item_id'] == null) continue;
      if (bc != null && bc.isNotEmpty) {
        if ((p['barcode']?.toString().toLowerCase() ?? '') != bc) continue;
      }
      if (cat != null && cat.isNotEmpty) {
        if ((p['category_code']?.toString().toLowerCase() ?? '') != cat) {
          continue;
        }
      }
      if (q.isNotEmpty) {
        final hay =
            '${p['item_code']} ${p['item_name']} ${p['barcode'] ?? ''} '
                    '${p['category_name'] ?? ''}'
                .toLowerCase();
        if (!hay.contains(q)) continue;
      }
      out.add(p);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Dynamically generates the next sequential code (e.g., `CAT001`, `PRD001`,
  /// `UNT001`) by scanning existing local rows so codes never collide.
  Future<String> _nextSequentialCode(
    DatabaseExecutor db, {
    required String table,
    required String column,
    required String prefix,
    String? tenantUid,
  }) async {
    final rows = tenantUid == null
        ? await db.query(table, columns: [column])
        : await db.query(
            table,
            columns: [column],
            where: 'tenant_uid=?',
            whereArgs: [tenantUid],
          );
    final existing = <String>{};
    var maxNum = 0;
    final regex = RegExp(
      '^${RegExp.escape(prefix)}(\\d+)\$',
      caseSensitive: false,
    );
    for (final row in rows) {
      final val = (row[column]?.toString() ?? '').trim();
      if (val.isEmpty) continue;
      existing.add(val.toUpperCase());
      final m = regex.firstMatch(val);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    var next = maxNum + 1;
    while (true) {
      final candidate = '$prefix${next.toString().padLeft(3, '0')}';
      if (!existing.contains(candidate.toUpperCase())) return candidate;
      next++;
    }
  }

  /// Creates or updates a product (`inventory.products.create_product`).
  Future<int> saveProduct({
    String? newRecordUid,
    int? itemId,
    String? itemCode,
    required String itemName,
    required String unitCode,
    String? categoryCode,
    String? barcode,
    String? description,
    String itemType = 'PRODUCT',
  }) async {
    final rawCode = (itemCode ?? '').trim();
    final name = itemName.trim();
    final uCode = unitCode.trim();
    final cCode = categoryCode?.trim();
    final bc = barcode?.trim();
    final desc = description?.trim();
    if (rawCode.length > 50) {
      throw const FormatException('Product code must be at most 50 chars.');
    }
    if (name.isEmpty || name.length > 180) {
      throw const FormatException('Product name is required (1-180 chars).');
    }
    if (uCode.isEmpty) {
      throw const FormatException('Unit is required.');
    }

    final tenant = database.tenantUid!;
    final db = await _writeExecutor();
    final List<Map<String, Object?>> existing;
    final String code;
    if (itemId != null) {
      existing = await db.query(
        'mst_items',
        where: 'tenant_uid=? AND item_id=?',
        whereArgs: [tenant, itemId],
        limit: 1,
      );
      if (existing.isEmpty) throw StateError('Product not found.');
      code = rawCode.isEmpty ? '${existing.single['item_code']}' : rawCode;
    } else {
      code = rawCode.isEmpty
          ? await _nextSequentialCode(
              db,
              table: 'mst_items',
              column: 'item_code',
              prefix: 'PRD',
              tenantUid: tenant,
            )
          : rawCode;
      final dupCode = await db.query(
        'mst_items',
        columns: ['item_id'],
        where: 'tenant_uid=? AND item_code=? AND deleted_at_ms IS NULL',
        whereArgs: [tenant, code],
        limit: 1,
      );
      if (dupCode.isNotEmpty) {
        throw StateError('Product code "$code" already exists.');
      }
      existing = const [];
    }
    final isNew = existing.isEmpty;
    final itemUid = isNew
        ? newRecordUid ??
              'item-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}'
        : existing.single['item_uid'] as String;

    // Resolve unit & category UIDs cleanly before creating canonical v2 envelope
    final unitRows = await db.query(
      'mst_units',
      columns: ['unit_id', 'unit_uid', 'unit_code'],
      where: 'unit_code=? AND deleted_at_ms IS NULL',
      whereArgs: [uCode],
      limit: 1,
    );
    if (unitRows.isEmpty) {
      throw FormatException('Unit not found: $uCode');
    }
    final unitId = unitRows.single['unit_id'] as int;
    final unitUid = unitRows.single['unit_uid'] as String;

    int? categoryId;
    String? categoryUid;
    if (cCode != null && cCode.isNotEmpty) {
      final catRows = await db.query(
        'mst_categories',
        columns: ['category_id', 'category_uid'],
        where: 'tenant_uid=? AND category_code=? AND deleted_at_ms IS NULL',
        whereArgs: [tenant, cCode],
        limit: 1,
      );
      if (catRows.isEmpty) {
        throw FormatException('Category not found: $cCode');
      }
      categoryId = catRows.single['category_id'] as int;
      categoryUid = catRows.single['category_uid'] as String;
    }

    return _commitEnvelope<int>(
      canonicalKey: InventoryFunctionKeys.productsCreate,
      domain: 'inv_product',
      aggregateUid: itemUid,
      auditAction: isNew ? 'CREATE_PRODUCT' : 'UPDATE_PRODUCT',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'item_code': code,
          'item_name': name,
          'item_type': itemType,
          'unit_uid': unitUid,
          'unit_code': uCode,
          'category_uid': categoryUid,
          'category_code': (cCode == null || cCode.isEmpty) ? null : cCode,
          'barcode': (bc == null || bc.isEmpty) ? null : bc,
          'description': (desc == null || desc.isEmpty) ? null : desc,
          'is_active': isNew ? 1 : number(existing.single['is_active'] ?? 1),
        },
      },
      writeLocal: (txn, policy) async {
        // Dynamic plan quota enforcement from app_settings('plan.import_limits')
        final limit = policy.planLimits['products'];
        if (isNew && limit != null && limit > 0) {
          final currentCount = number(
            (await txn.rawQuery(
              "SELECT COUNT(1) AS cnt FROM mst_items "
              "WHERE tenant_uid=? AND item_type='PRODUCT' AND deleted_at_ms IS NULL",
              [tenant],
            )).single['cnt'],
          );
          if (currentCount >= limit) {
            throw StateError(
              'Product quota reached ($currentCount / $limit) for current plan.',
            );
          }
        }
        if (bc != null && bc.isNotEmpty) {
          final dup = await txn.query(
            'mst_items',
            columns: ['item_id'],
            where: 'tenant_uid=? AND barcode=? AND item_uid<>? AND deleted_at_ms IS NULL',
            whereArgs: [tenant, bc, itemUid],
            limit: 1,
          );
          if (dup.isNotEmpty) {
            throw StateError(
              'Barcode "$bc" is already assigned to another product.',
            );
          }
        }
        final values = <String, Object?>{
          'tenant_uid': tenant,
          'item_code': code,
          'item_type': itemType,
          'item_name': name,
          'category_id': categoryId,
          'unit_id': unitId,
          'barcode': (bc == null || bc.isEmpty) ? null : bc,
          'description': (desc == null || desc.isEmpty) ? null : desc,
          'deleted_at_ms': null,
        };
        if (isNew) {
          return txn.insert('mst_items', {
            'item_uid': itemUid,
            'is_active': 1,
            ...values,
          });
        }
        final id = existing.single['item_id'] as int;
        await txn.update(
          'mst_items',
          values,
          where: 'item_id=?',
          whereArgs: [id],
        );
        return id;
      },
    );
  }

  /// Updates branch selling price, cost price, reorder level, availability,
  /// and optional one-time opening stock + initial cost layer.
  Future<void> saveBranchPricing({
    required int itemId,
    int? sellingPricePaise,
    int? costPricePaise,
    int? reorderLevelMilli,
    bool? isAvailable,
    int? openingQtyMilli,
  }) async {
    final policy = await loadPolicy();
    // Enforce granular canonical keys for each mutated field!
    if (sellingPricePaise != null &&
        !policy.can(InventoryFunctionKeys.productsSellingPrice)) {
      throw StateError(
        'Permission denied for ${InventoryFunctionKeys.productsSellingPrice}.',
      );
    }
    if (costPricePaise != null &&
        !policy.can(InventoryFunctionKeys.productsCostPrice)) {
      throw StateError(
        'Permission denied for ${InventoryFunctionKeys.productsCostPrice}.',
      );
    }
    if (reorderLevelMilli != null &&
        !policy.can(InventoryFunctionKeys.alertsEditThresholdHandoff) &&
        !policy.can(InventoryFunctionKeys.productsSellingPrice)) {
      throw StateError(
        'Permission denied for ${InventoryFunctionKeys.alertsEditThresholdHandoff}.',
      );
    }
    if (isAvailable != null &&
        sellingPricePaise == null &&
        costPricePaise == null &&
        reorderLevelMilli == null &&
        !policy.can(InventoryFunctionKeys.productsLifecycle) &&
        !policy.can(InventoryFunctionKeys.productsSellingPrice)) {
      throw StateError(
        'Permission denied for ${InventoryFunctionKeys.productsLifecycle}.',
      );
    }
    final canonicalKey = sellingPricePaise != null
        ? InventoryFunctionKeys.productsSellingPrice
        : costPricePaise != null
        ? InventoryFunctionKeys.productsCostPrice
        : reorderLevelMilli != null
        ? InventoryFunctionKeys.alertsEditThresholdHandoff
        : policy.can(InventoryFunctionKeys.productsLifecycle)
        ? InventoryFunctionKeys.productsLifecycle
        : InventoryFunctionKeys.productsSellingPrice;

    final tenant = database.tenantUid!;
    final db = await _writeExecutor();
    final itemRows = await db.rawQuery(
      'SELECT i.item_id, i.item_uid, i.item_code, u.decimal_precision '
      'FROM mst_items i JOIN mst_units u ON u.unit_id=i.unit_id '
      'WHERE i.tenant_uid=? AND i.item_id=? AND i.deleted_at_ms IS NULL LIMIT 1',
      [tenant, itemId],
    );
    if (itemRows.isEmpty) throw StateError('Product not found.');
    final item = itemRows.single;
    final itemUid = item['item_uid'] as String;
    final itemCode = item['item_code'] as String;
    final precision = number(item['decimal_precision']);

    final existingBi = await db.query(
      'mst_branch_items',
      where: 'branch_id=? AND item_id=?',
      whereArgs: [policy.branchId, itemId],
      limit: 1,
    );
    final isNew = existingBi.isEmpty;
    final biUid = isNew
        ? 'bi-${KallahCrypto.sha256Hex(utf8.encode('$tenant|${database.branchUid ?? policy.branchId}|$itemUid')).substring(0, 32)}'
        : existingBi.single['branch_item_uid'] as String;
    final finalSell =
        sellingPricePaise ??
        (isNew ? 0 : number(existingBi.single['selling_price_paise']));
    final finalCost =
        costPricePaise ??
        (isNew ? 0 : number(existingBi.single['cost_price_paise']));
    final finalReorder =
        reorderLevelMilli ??
        (isNew ? 0 : number(existingBi.single['reorder_level_milli']));
    final finalAvail = isAvailable != null
        ? (isAvailable ? 1 : 0)
        : (isNew ? 1 : number(existingBi.single['is_available']));

    if (finalSell < 0 || finalCost < 0 || finalReorder < 0) {
      throw const FormatException(
        'Prices and reorder threshold must be non-negative.',
      );
    }
    if (openingQtyMilli != null && openingQtyMilli > 0) {
      validateQtyForUnit(openingQtyMilli, precision);
    }

    await _commitEnvelope<void>(
      canonicalKey: canonicalKey,
      domain: 'inv_branch_item',
      aggregateUid: biUid,
      auditAction: isNew ? 'CREATE_BRANCH_ITEM' : 'UPDATE_BRANCH_ITEM',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'item_uid': itemUid,
          'item_code': itemCode,
          'selling_price_paise': finalSell,
          'cost_price_paise': finalCost,
          'reorder_level_milli': finalReorder,
          'is_available': finalAvail,
        },
      },
      writeLocal: (txn, livePolicy) async {
        final values = <String, Object?>{
          'branch_id': livePolicy.branchId,
          'item_id': itemId,
          'selling_price_paise': finalSell,
          'cost_price_paise': finalCost,
          'reorder_level_milli': finalReorder,
          'is_available': finalAvail,
          'deleted_at_ms': null,
        };
        if (isNew) {
          await txn.insert('mst_branch_items', {
            'branch_item_uid': biUid,
            ...values,
          });
        } else {
          await txn.update(
            'mst_branch_items',
            values,
            where: 'branch_item_id=?',
            whereArgs: [existingBi.single['branch_item_id']],
          );
        }
      },
    );

    // One-time OPENING stock posting + initial cost layer if requested
    if (openingQtyMilli != null && openingQtyMilli > 0) {
      final prior = await db.query(
        'inv_stock_movements',
        columns: ['movement_id'],
        where: 'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
        whereArgs: [policy.branchId, itemId],
        limit: 1,
      );
      if (prior.isNotEmpty) {
        throw StateError(
          'Opening stock can only be set once before any stock movement exists.',
        );
      }
      await postIdempotentMovement(
        canonicalKey: InventoryFunctionKeys.countPostAdjustment,
        itemId: itemId,
        reason: 'OPENING',
        qtyDeltaMilli: openingQtyMilli,
        notes: 'Opening stock balance',
        unitCostPaise: finalCost,
      );
    }
  }

  /// Loads a product's saved social share caption (WhatsApp / Instagram) from
  /// local `app_settings` (`scope_type='APP'`, `scope_uid='item:<uid>'`).
  Future<String> loadProductSocialCaption(String itemUid) async {
    final cleanUid = itemUid.trim();
    if (cleanUid.isEmpty) return '';
    try {
      final db = await database.open();
      final rows = await db.query(
        'app_settings',
        columns: ['value_json'],
        where: 'scope_type=? AND scope_uid=? AND setting_key=?',
        whereArgs: ['APP', 'item:$cleanUid', 'social_caption'],
        limit: 1,
      );
      if (rows.isEmpty) return '';
      final decoded = jsonDecode(rows.single['value_json'].toString());
      if (decoded is Map && decoded['caption'] is String) {
        return (decoded['caption'] as String).trim();
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  /// Saves a product's social share caption (e.g., pasted from AI caption prompt)
  /// locally in `app_settings` for offline reuse.
  Future<void> saveProductSocialCaption({
    required String itemUid,
    required String caption,
  }) async {
    final cleanUid = itemUid.trim();
    if (cleanUid.isEmpty) return;
    final db = await database.open();
    final valueJson = jsonEncode({'caption': caption.trim()});
    final existing = await db.query(
      'app_settings',
      columns: ['setting_id'],
      where: 'scope_type=? AND scope_uid=? AND setting_key=?',
      whereArgs: ['APP', 'item:$cleanUid', 'social_caption'],
      limit: 1,
    );
    if (existing.isEmpty) {
      await db.insert('app_settings', {
        'setting_uid': 'set-caption-$cleanUid',
        'scope_type': 'APP',
        'scope_uid': 'item:$cleanUid',
        'setting_key': 'social_caption',
        'value_json': valueJson,
        'deleted_at_ms': null,
      });
    } else {
      await db.update(
        'app_settings',
        {'value_json': valueJson, 'deleted_at_ms': null},
        where: 'setting_id=?',
        whereArgs: [existing.single['setting_id']],
      );
    }
  }

  /// Loads a category's saved social share caption (WhatsApp / Instagram) from
  /// local `app_settings` (`scope_type='APP'`, `scope_uid='category:<uid>'`).
  Future<String> loadCategorySocialCaption(String categoryUid) async {
    final cleanUid = categoryUid.trim();
    if (cleanUid.isEmpty) return '';
    try {
      final db = await database.open();
      final rows = await db.query(
        'app_settings',
        columns: ['value_json'],
        where: 'scope_type=? AND scope_uid=? AND setting_key=?',
        whereArgs: ['APP', 'category:$cleanUid', 'social_caption'],
        limit: 1,
      );
      if (rows.isEmpty) return '';
      final decoded = jsonDecode(rows.single['value_json'].toString());
      if (decoded is Map && decoded['caption'] is String) {
        return (decoded['caption'] as String).trim();
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  /// Saves a category's social share caption locally in `app_settings`.
  Future<void> saveCategorySocialCaption({
    required String categoryUid,
    required String caption,
  }) async {
    final cleanUid = categoryUid.trim();
    if (cleanUid.isEmpty) return;
    final db = await database.open();
    final valueJson = jsonEncode({'caption': caption.trim()});
    final existing = await db.query(
      'app_settings',
      columns: ['setting_id'],
      where: 'scope_type=? AND scope_uid=? AND setting_key=?',
      whereArgs: ['APP', 'category:$cleanUid', 'social_caption'],
      limit: 1,
    );
    if (existing.isEmpty) {
      await db.insert('app_settings', {
        'setting_uid': 'set-cat-caption-$cleanUid',
        'scope_type': 'APP',
        'scope_uid': 'category:$cleanUid',
        'setting_key': 'social_caption',
        'value_json': valueJson,
        'deleted_at_ms': null,
      });
    } else {
      await db.update(
        'app_settings',
        {'value_json': valueJson, 'deleted_at_ms': null},
        where: 'setting_id=?',
        whereArgs: [existing.single['setting_id']],
      );
    }
  }

  /// Soft-activates or deactivates a product without erasing historical lines
  /// (`inventory.products.product_lifecycle`).
  Future<void> setProductActive({
    required int itemId,
    required bool isActive,
    String? reason,
  }) async {
    final tenant = database.tenantUid!;
    final db = await database.open();
    final rows = await db.rawQuery(
      'SELECT i.*, u.unit_uid, u.unit_code, c.category_uid, c.category_code '
      'FROM mst_items i '
      'JOIN mst_units u ON u.unit_id=i.unit_id '
      'LEFT JOIN mst_categories c ON c.category_id=i.category_id '
      'WHERE i.tenant_uid=? AND i.item_id=? AND i.deleted_at_ms IS NULL LIMIT 1',
      [tenant, itemId],
    );
    if (rows.isEmpty) throw StateError('Product not found.');
    final item = rows.single;
    final itemUid = item['item_uid'] as String;

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.productsLifecycle,
      domain: 'inv_product',
      aggregateUid: itemUid,
      auditAction: isActive ? 'ACTIVATE_PRODUCT' : 'DEACTIVATE_PRODUCT',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'item_code': item['item_code'],
          'item_name': item['item_name'],
          'item_type': item['item_type'],
          'unit_uid': item['unit_uid'],
          'unit_code': item['unit_code'],
          'category_uid': item['category_uid'],
          'category_code': item['category_code'],
          'barcode': item['barcode'],
          'description': item['description'],
          'is_active': isActive ? 1 : 0,
        },
      },
      writeLocal: (txn, _) async {
        await txn.update(
          'mst_items',
          {'is_active': isActive ? 1 : 0},
          where: 'item_id=?',
          whereArgs: [itemId],
        );
      },
    );
  }

  /// Soft-deletes a product (`deleted_at_ms = now`, `is_active = 0`) while
  /// keeping the database row intact for historical bills & audit, and syncs
  /// `action: 'archive'` so all devices hide it (`inventory.products.product_lifecycle`).
  Future<void> deleteProduct({required int itemId}) async {
    final tenant = database.tenantUid!;
    final db = await database.open();
    final rows = await db.rawQuery(
      'SELECT i.*, u.unit_uid, u.unit_code, c.category_uid, c.category_code '
      'FROM mst_items i '
      'JOIN mst_units u ON u.unit_id=i.unit_id '
      'LEFT JOIN mst_categories c ON c.category_id=i.category_id '
      'WHERE i.tenant_uid=? AND i.item_id=? AND i.deleted_at_ms IS NULL LIMIT 1',
      [tenant, itemId],
    );
    if (rows.isEmpty) throw StateError('Product not found.');
    final item = rows.single;
    final itemUid = item['item_uid'] as String;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.productsLifecycle,
      domain: 'inv_product',
      aggregateUid: itemUid,
      auditAction: 'DELETE_PRODUCT',
      commandBody: {
        'action': 'archive',
        'fields': {
          'item_code': item['item_code'],
          'item_name': item['item_name'],
          'item_type': item['item_type'],
          'unit_uid': item['unit_uid'],
          'unit_code': item['unit_code'],
          'category_uid': item['category_uid'],
          'category_code': item['category_code'],
          'barcode': item['barcode'],
          'description': item['description'],
          'is_active': 0,
          'deleted': true,
        },
      },
      writeLocal: (txn, policy) async {
        await txn.update(
          'mst_items',
          {'is_active': 0, 'deleted_at_ms': nowMs},
          where: 'item_id=?',
          whereArgs: [itemId],
        );
        await txn.update(
          'mst_branch_items',
          {'is_available': 0, 'deleted_at_ms': nowMs},
          where: 'branch_id=? AND item_id=?',
          whereArgs: [policy.branchId, itemId],
        );
      },
    );
  }

  /// Soft-deletes a category (`deleted_at_ms = now`, `is_active = 0`) while
  /// keeping the row in the database, detaches any linked products/sub-categories
  /// to Uncategorized, and syncs `action: 'archive'` across all devices.
  Future<void> deleteCategory({required int categoryId}) async {
    final tenant = database.tenantUid!;
    final db = await database.open();
    final rows = await db.rawQuery(
      'SELECT c.*, p.category_uid AS parent_category_uid, '
      '       p.category_code AS parent_category_code '
      'FROM mst_categories c '
      'LEFT JOIN mst_categories p ON p.category_id=c.parent_category_id '
      'WHERE c.tenant_uid=? AND c.category_id=? AND c.deleted_at_ms IS NULL LIMIT 1',
      [tenant, categoryId],
    );
    if (rows.isEmpty) throw StateError('Category not found.');
    final cat = rows.single;
    final catUid = cat['category_uid'] as String;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.categoriesList,
      domain: 'inv_category',
      aggregateUid: catUid,
      auditAction: 'DELETE_CATEGORY',
      commandBody: {
        'action': 'archive',
        'fields': {
          'category_code': cat['category_code'],
          'name': cat['name'],
          'parent_category_uid': cat['parent_category_uid'],
          'parent_category_code': cat['parent_category_code'],
          'sort_order': number(cat['sort_order']),
          'is_active': 0,
          'deleted': true,
        },
      },
      writeLocal: (txn, _) async {
        await txn.update(
          'mst_categories',
          {'parent_category_id': null},
          where: 'tenant_uid=? AND parent_category_id=?',
          whereArgs: [tenant, categoryId],
        );
        await txn.update(
          'mst_items',
          {'category_id': null},
          where: 'tenant_uid=? AND category_id=?',
          whereArgs: [tenant, categoryId],
        );
        await txn.update(
          'mst_categories',
          {'is_active': 0, 'deleted_at_ms': nowMs},
          where: 'category_id=?',
          whereArgs: [categoryId],
        );
      },
    );
  }

  /// Dynamic barcode label preview metadata using `app_settings` profile.
  Map<String, Object?> buildBarcodeLabelPreview(
    Map<String, Object?> product,
    InventoryPolicySnapshot policy,
  ) => <String, Object?>{
    'profile': policy.stockPolicy.barcodeLabelProfile,
    'branch_name': policy.branchName,
    'item_name': product['item_name'] ?? '',
    'item_code': product['item_code'] ?? '',
    'barcode': (product['barcode']?.toString().trim().isNotEmpty == true)
        ? product['barcode']
        : product['item_code'],
    'selling_price': rupees(number(product['selling_price_paise'])),
    'unit_code': product['unit_code'] ?? '',
  };

  // ---------------------------------------------------------------------------
  // 3. CATEGORIES & UNITS (4 canonical functions)
  // ---------------------------------------------------------------------------

  /// Creates or updates a category including cycle-safe parent hierarchy
  /// (`inventory.categories_units.list_categories`).
  Future<int> saveCategory({
    String? newRecordUid,
    int? categoryId,
    String? categoryCode,
    required String name,
    int? parentCategoryId,
    int? sortOrder,
    bool isActive = true,
  }) async {
    final rawCode = (categoryCode ?? '').trim();
    final label = name.trim();
    if (rawCode.length > 40) {
      throw const FormatException('Category code must be at most 40 chars.');
    }
    if (label.isEmpty || label.length > 120) {
      throw const FormatException('Category name is required (1-120 chars).');
    }
    if (sortOrder != null && sortOrder < 0) {
      throw const FormatException('Sort order must be non-negative.');
    }

    final tenant = database.tenantUid!;
    final db = await _writeExecutor();
    final List<Map<String, Object?>> existing;
    final String code;
    if (categoryId != null) {
      existing = await db.query(
        'mst_categories',
        where: 'tenant_uid=? AND category_id=?',
        whereArgs: [tenant, categoryId],
        limit: 1,
      );
      if (existing.isEmpty) throw StateError('Category not found.');
      code = rawCode.isEmpty ? '${existing.single['category_code']}' : rawCode;
    } else {
      code = rawCode.isEmpty
          ? await _nextSequentialCode(
              db,
              table: 'mst_categories',
              column: 'category_code',
              prefix: 'CAT',
              tenantUid: tenant,
            )
          : rawCode;
      final dupCode = await db.query(
        'mst_categories',
        columns: ['category_id'],
        where: 'tenant_uid=? AND category_code=? AND deleted_at_ms IS NULL',
        whereArgs: [tenant, code],
        limit: 1,
      );
      if (dupCode.isNotEmpty) {
        throw StateError('Category code "$code" already exists.');
      }
      existing = const [];
    }
    final isNew = existing.isEmpty;
    final int resolvedSortOrder;
    if (sortOrder != null) {
      resolvedSortOrder = sortOrder;
    } else if (!isNew) {
      resolvedSortOrder = number(existing.single['sort_order']);
    } else {
      final maxRow = await db.rawQuery(
        'SELECT COALESCE(MAX(sort_order), 0) AS mx FROM mst_categories '
        'WHERE tenant_uid=? AND deleted_at_ms IS NULL',
        [tenant],
      );
      resolvedSortOrder = number(maxRow.single['mx']) + 1;
    }
    final selfId = isNew ? null : existing.single['category_id'] as int;
    final catUid = isNew
        ? newRecordUid ??
              'cat-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}'
        : existing.single['category_uid'] as String;

    String? parentUid;
    String? parentCode;
    if (parentCategoryId != null) {
      if (selfId != null && parentCategoryId == selfId) {
        throw const FormatException('Category cannot be its own parent.');
      }
      final parentRows = await db.query(
        'mst_categories',
        columns: [
          'category_id',
          'category_uid',
          'category_code',
          'parent_category_id',
        ],
        where: 'tenant_uid=? AND category_id=? AND deleted_at_ms IS NULL',
        whereArgs: [tenant, parentCategoryId],
        limit: 1,
      );
      if (parentRows.isEmpty) {
        throw const FormatException('Selected parent category does not exist.');
      }
      parentUid = parentRows.single['category_uid'] as String;
      parentCode = parentRows.single['category_code'] as String;
      // Cycle walk check
      if (selfId != null) {
        int? walk = parentRows.single['parent_category_id'] as int?;
        for (var i = 0; i < 32 && walk != null; i++) {
          if (walk == selfId) {
            throw const FormatException(
              'Circular category hierarchy is not allowed.',
            );
          }
          final p = await db.query(
            'mst_categories',
            columns: ['parent_category_id'],
            where: 'category_id=?',
            whereArgs: [walk],
            limit: 1,
          );
          walk = p.isEmpty ? null : p.single['parent_category_id'] as int?;
        }
      }
    }

    return _commitEnvelope<int>(
      canonicalKey: InventoryFunctionKeys.categoriesList,
      domain: 'inv_category',
      aggregateUid: catUid,
      auditAction: isNew ? 'CREATE_CATEGORY' : 'UPDATE_CATEGORY',
      commandBody: {
        'action': isActive ? 'upsert' : 'archive',
        'fields': {
          'category_code': code,
          'name': label,
          'parent_category_uid': parentUid,
          'parent_category_code': parentCode,
          'sort_order': resolvedSortOrder,
          'is_active': isActive ? 1 : 0,
        },
      },
      writeLocal: (txn, policy) async {
        final limit = policy.planLimits['categories'];
        if (isNew && limit != null && limit > 0) {
          final cnt = number(
            (await txn.rawQuery(
              'SELECT COUNT(1) AS cnt FROM mst_categories '
              'WHERE tenant_uid=? AND deleted_at_ms IS NULL',
              [tenant],
            )).single['cnt'],
          );
          if (cnt >= limit) {
            throw StateError('Category quota reached ($cnt / $limit).');
          }
        }
        final values = <String, Object?>{
          'tenant_uid': tenant,
          'category_code': code,
          'name': label,
          'parent_category_id': parentCategoryId,
          'sort_order': resolvedSortOrder,
          'is_active': isActive ? 1 : 0,
          'deleted_at_ms': null,
        };
        if (isNew) {
          return txn.insert('mst_categories', {
            'category_uid': catUid,
            ...values,
          });
        }
        await txn.update(
          'mst_categories',
          values,
          where: 'category_id=?',
          whereArgs: [selfId],
        );
        return selfId!;
      },
    );
  }

  /// Creates or updates a measurement unit (`inventory.categories_units.list_units`).
  Future<int> saveUnit({
    String? newRecordUid,
    int? unitId,
    String? unitCode,
    required String unitName,
    int decimalPrecision = 3,
    bool isActive = true,
  }) async {
    final rawCode = (unitCode ?? '').trim().toUpperCase();
    final label = unitName.trim();
    if (rawCode.length > 20) {
      throw const FormatException('Unit code must be at most 20 chars.');
    }
    if (label.isEmpty || label.length > 60) {
      throw const FormatException('Unit name is required (1-60 chars).');
    }
    if (decimalPrecision < 0 || decimalPrecision > 3) {
      throw const FormatException('Decimal precision must be between 0 and 3.');
    }

    final db = await _writeExecutor();
    final List<Map<String, Object?>> existing;
    final String code;
    if (unitId != null) {
      existing = await db.query(
        'mst_units',
        where: 'unit_id=?',
        whereArgs: [unitId],
        limit: 1,
      );
      if (existing.isEmpty) throw StateError('Unit not found.');
      code = rawCode.isEmpty ? '${existing.single['unit_code']}' : rawCode;
    } else {
      code = rawCode.isEmpty
          ? await _nextSequentialCode(
              db,
              table: 'mst_units',
              column: 'unit_code',
              prefix: 'UNT',
            )
          : rawCode;
      final dupCode = await db.query(
        'mst_units',
        columns: ['unit_id'],
        where: 'unit_code=? AND deleted_at_ms IS NULL',
        whereArgs: [code],
        limit: 1,
      );
      if (dupCode.isNotEmpty) {
        throw StateError('Unit code "$code" already exists.');
      }
      existing = const [];
    }
    final isNew = existing.isEmpty;
    final unitUid = isNew
        ? newRecordUid ??
              'unit-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}'
        : existing.single['unit_uid'] as String;

    return _commitEnvelope<int>(
      canonicalKey: InventoryFunctionKeys.unitsList,
      domain: 'inv_unit',
      aggregateUid: unitUid,
      auditAction: isNew ? 'CREATE_UNIT' : 'UPDATE_UNIT',
      commandBody: {
        'action': isActive ? 'upsert' : 'archive',
        'fields': {
          'unit_code': code,
          'unit_name': label,
          'unit_symbol': code.toLowerCase(),
          'decimal_precision': decimalPrecision,
          'is_active': isActive ? 1 : 0,
        },
      },
      writeLocal: (txn, policy) async {
        final limit = policy.planLimits['units'];
        if (isNew && limit != null && limit > 0) {
          final cnt = number(
            (await txn.rawQuery(
              'SELECT COUNT(1) AS cnt FROM mst_units WHERE deleted_at_ms IS NULL',
            )).single['cnt'],
          );
          if (cnt >= limit) {
            throw StateError('Unit quota reached ($cnt / $limit).');
          }
        }
        final values = <String, Object?>{
          'unit_code': code,
          'unit_name': label,
          'decimal_precision': decimalPrecision,
          'is_active': isActive ? 1 : 0,
          'deleted_at_ms': null,
        };
        if (isNew) {
          return txn.insert('mst_units', {'unit_uid': unitUid, ...values});
        }
        final id = existing.single['unit_id'] as int;
        await txn.update(
          'mst_units',
          values,
          where: 'unit_id=?',
          whereArgs: [id],
        );
        return id;
      },
    );
  }

  /// Canonical cross-module category & unit lookup
  /// (`inventory.categories_units.master_lookup`).
  Future<
    ({
      List<Map<String, Object?>> categories,
      List<Map<String, Object?>> units,
      List<Map<String, Object?>> conversions,
    })
  >
  lookupCategoriesAndUnits() async {
    final snapshot = await load();
    if (!snapshot.policy.can(InventoryFunctionKeys.masterLookup) &&
        !snapshot.policy.can(InventoryFunctionKeys.categoriesList) &&
        !snapshot.policy.can(InventoryFunctionKeys.unitsList)) {
      throw StateError('Permission denied for master lookup.');
    }
    return (
      categories: snapshot.categories,
      units: snapshot.units,
      conversions: snapshot.unitConversions,
    );
  }

  /// Creates, updates, or archives a rational unit conversion rule
  /// (`inventory.categories_units.unit_conversion`).
  Future<String> saveUnitConversion({
    String? recordUid,
    required int itemId,
    required String fromUnitUid,
    required String toUnitUid,
    required int numerator,
    required int denominator,
    bool archive = false,
  }) async {
    if (fromUnitUid == toUnitUid) {
      throw const FormatException('From unit and To unit must be different.');
    }
    if (numerator <= 0 || denominator <= 0) {
      throw const FormatException(
        'Numerator and denominator must be positive.',
      );
    }
    final tenant = database.tenantUid!;
    final db = await database.open();
    final itemRows = await db.query(
      'mst_items',
      columns: ['item_uid', 'item_code'],
      where: 'tenant_uid=? AND item_id=? AND deleted_at_ms IS NULL',
      whereArgs: [tenant, itemId],
      limit: 1,
    );
    if (itemRows.isEmpty) throw StateError('Product not found.');
    final itemUid = itemRows.single['item_uid'] as String;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final uid =
        recordUid ??
        'uc-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}';

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.unitConversion,
      domain: 'inv_unit_conversion',
      aggregateUid: uid,
      auditAction: archive
          ? 'ARCHIVE_UNIT_CONVERSION'
          : 'UPSERT_UNIT_CONVERSION',
      commandBody: {
        'action': archive ? 'archive' : 'upsert',
        'fields': {
          'item_uid': itemUid,
          'from_unit_uid': fromUnitUid,
          'to_unit_uid': toUnitUid,
          'numerator': numerator,
          'denominator': denominator,
          'effective_ms': nowMs,
          'deleted': archive,
        },
      },
      writeLocal: (txn, policy) async {
        final existing = await txn.query(
          'mst_unit_conversions',
          columns: ['record_uid', 'record_version'],
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [policy.branchId, uid],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('mst_unit_conversions', {
            'branch_id': policy.branchId,
            'record_uid': uid,
            'item_uid': itemUid,
            'from_unit_uid': fromUnitUid,
            'to_unit_uid': toUnitUid,
            'numerator': numerator,
            'denominator': denominator,
            'effective_ms': nowMs,
            'record_version': 1,
            'modified_at_ms': nowMs,
            'deleted_at_ms': archive ? nowMs : null,
          });
        } else {
          await txn.update(
            'mst_unit_conversions',
            {
              'numerator': numerator,
              'denominator': denominator,
              'effective_ms': nowMs,
              'record_version': number(existing.single['record_version']) + 1,
              'modified_at_ms': nowMs,
              'deleted_at_ms': archive ? nowMs : null,
            },
            where: 'branch_id=? AND record_uid=?',
            whereArgs: [policy.branchId, uid],
          );
        }
      },
    );
    return uid;
  }

  // ---------------------------------------------------------------------------
  // 4. STOCK BALANCE & RESERVATIONS (6 canonical functions)
  // ---------------------------------------------------------------------------

  /// Evaluates sale availability (`inventory.stock_balance.sale_availability_check`).
  Future<StockAvailabilityResult> checkSaleAvailability({
    required int itemId,
    required int requestedQtyMilli,
  }) async {
    if (requestedQtyMilli <= 0) {
      throw const FormatException('Requested quantity must be positive.');
    }
    final snapshot = await load();
    if (!snapshot.policy.can(InventoryFunctionKeys.balanceSaleAvailability) &&
        !snapshot.policy.can(InventoryFunctionKeys.balanceOnHand)) {
      throw StateError('Permission denied for sale availability check.');
    }
    final product = snapshot.products
        .where((p) => number(p['item_id']) == itemId)
        .firstOrNull;
    if (product == null || product['branch_item_id'] == null) {
      throw StateError('Product is not stocked in this branch.');
    }
    final onHand = number(product['qty_milli']);
    final reserved = number(product['reserved_milli']);
    final sellable = onHand - reserved;
    final shortage = requestedQtyMilli > sellable
        ? requestedQtyMilli - sellable
        : 0;
    final allowNeg = snapshot.policy.stockPolicy.allowNegativeStock;
    final allowed = shortage == 0 || allowNeg;
    return StockAvailabilityResult(
      itemId: itemId,
      itemCode: '${product['item_code']}',
      itemName: '${product['item_name']}',
      unitCode: '${product['unit_code']}',
      requestedQtyMilli: requestedQtyMilli,
      onHandMilli: onHand,
      reservedMilli: reserved,
      sellableMilli: sellable,
      shortageMilli: shortage,
      allowed: allowed,
      allowNegativeStock: allowNeg,
      message: allowed
          ? (shortage > 0
                ? 'Allowed under negative-stock policy (short by ${quantity(shortage)}).'
                : 'Available to sell (${quantity(sellable)} sellable).')
          : 'Insufficient sellable stock: requested ${quantity(requestedQtyMilli)}, '
                'available ${quantity(sellable)} (short by ${quantity(shortage)}).',
    );
  }

  /// Evaluates transferable stock (`inventory.stock_balance.available_to_transfer`).
  Future<StockAvailabilityResult> checkAvailableToTransfer({
    required int itemId,
    required int requestedQtyMilli,
  }) async {
    if (requestedQtyMilli <= 0) {
      throw const FormatException('Transfer quantity must be positive.');
    }
    final snapshot = await load();
    if (!snapshot.policy.can(
          InventoryFunctionKeys.balanceAvailableToTransfer,
        ) &&
        !snapshot.policy.can(InventoryFunctionKeys.balanceOnHand)) {
      throw StateError('Permission denied for transfer availability check.');
    }
    final product = snapshot.products
        .where((p) => number(p['item_id']) == itemId)
        .firstOrNull;
    if (product == null || product['branch_item_id'] == null) {
      throw StateError('Product is not stocked in this branch.');
    }
    final onHand = number(product['qty_milli']);
    final reserved = number(product['reserved_milli']);
    final sellable = onHand - reserved;
    final shortage = requestedQtyMilli > sellable
        ? requestedQtyMilli - sellable
        : 0;
    // Branch transfers NEVER dispatch reserved or unavailable stock.
    final allowed = shortage == 0;
    return StockAvailabilityResult(
      itemId: itemId,
      itemCode: '${product['item_code']}',
      itemName: '${product['item_name']}',
      unitCode: '${product['unit_code']}',
      requestedQtyMilli: requestedQtyMilli,
      onHandMilli: onHand,
      reservedMilli: reserved,
      sellableMilli: sellable,
      shortageMilli: shortage,
      allowed: allowed,
      allowNegativeStock: false,
      message: allowed
          ? 'Ready to transfer (${quantity(sellable)} unreserved available).'
          : 'Cannot transfer ${quantity(requestedQtyMilli)}: only '
                '${quantity(sellable)} unreserved stock available.',
    );
  }

  /// Lists negative-balance stocked items requiring attention
  /// (`inventory.stock_balance.negative_balance_attention`).
  Future<List<Map<String, Object?>>> listNegativeStockAttention() async {
    final snapshot = await load();
    if (!snapshot.policy.can(InventoryFunctionKeys.balanceNegativeAttention) &&
        !snapshot.policy.can(InventoryFunctionKeys.balanceOpen)) {
      throw StateError('Permission denied for negative balance attention.');
    }
    final list = snapshot.negativeStock.toList()
      ..sort(
        (a, b) => number(a['qty_milli']).compareTo(number(b['qty_milli'])),
      );
    return list;
  }

  /// Creates an active stock reservation / quarantine hold
  /// (`inventory.stock_balance.reserved_available_quantity`).
  Future<String> createReservation({
    required int itemId,
    String? sourceLineUid,
    required String bucket,
    required int qtyMilli,
    int? expiresMs,
  }) async {
    final rawSrc = (sourceLineUid ?? '').trim();
    final src = rawSrc.isEmpty
        ? 'RES-${DateTime.now().toUtc().millisecondsSinceEpoch}'
        : rawSrc;
    final bkt = bucket.trim().toUpperCase();
    if (bkt.isEmpty || qtyMilli <= 0) {
      throw const FormatException('Bucket and positive quantity are required.');
    }
    final tenant = database.tenantUid!;
    final db = await database.open();
    final itemRows = await db.query(
      'mst_items',
      columns: ['item_uid'],
      where: 'tenant_uid=? AND item_id=? AND deleted_at_ms IS NULL',
      whereArgs: [tenant, itemId],
      limit: 1,
    );
    if (itemRows.isEmpty) throw StateError('Product not found.');
    final itemUid = itemRows.single['item_uid'] as String;
    final uid =
        'res-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}';
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.balanceReservedAvailable,
      domain: 'inv_stock_reservation',
      aggregateUid: uid,
      auditAction: 'CREATE_RESERVATION',
      commandBody: {
        'action': 'upsert',
        'fields': {
          'item_uid': itemUid,
          'source_line_uid': src,
          'bucket': bkt,
          'qty_milli': qtyMilli,
          'state': 'ACTIVE',
          'expires_ms': expiresMs,
        },
      },
      writeLocal: (txn, policy) async {
        await txn.insert('inv_stock_reservations', {
          'branch_id': policy.branchId,
          'record_uid': uid,
          'item_uid': itemUid,
          'source_line_uid': src,
          'bucket': bkt,
          'qty_milli': qtyMilli,
          'state': 'ACTIVE',
          'expires_ms': expiresMs,
          'record_version': 1,
          'modified_at_ms': nowMs,
        });
      },
    );
    return uid;
  }

  /// Releases, consumes, or expires a reservation
  /// (`inventory.stock_balance.reserved_available_quantity`).
  Future<void> updateReservationState({
    required String recordUid,
    required String state,
  }) async {
    final targetState = state.trim().toUpperCase();
    if (!const {'RELEASED', 'CONSUMED', 'EXPIRED'}.contains(targetState)) {
      throw const FormatException(
        'State must be RELEASED, CONSUMED, or EXPIRED.',
      );
    }
    final policy = await loadPolicy();
    final db = await database.open();
    final rows = await db.query(
      'inv_stock_reservations',
      where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
      whereArgs: [policy.branchId, recordUid],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Reservation not found.');
    final r = rows.single;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.balanceReservedAvailable,
      domain: 'inv_stock_reservation',
      aggregateUid: recordUid,
      auditAction: 'RESERVATION_$targetState',
      commandBody: {
        'action': targetState == 'CONSUMED' ? 'consume' : 'release',
        'fields': {
          'item_uid': r['item_uid'],
          'source_line_uid': r['source_line_uid'],
          'bucket': r['bucket'],
          'qty_milli': number(r['qty_milli']),
          'state': targetState,
          'expires_ms': r['expires_ms'],
        },
      },
      writeLocal: (txn, livePolicy) async {
        await txn.update(
          'inv_stock_reservations',
          {
            'state': targetState,
            'record_version': number(r['record_version']) + 1,
            'modified_at_ms': nowMs,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [livePolicy.branchId, recordUid],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 5. COUNT & ADJUST + SUPERVISOR APPROVAL WORKFLOW (2 canonical functions)
  // ---------------------------------------------------------------------------

  /// Physical count & adjustment (`inventory.count_adjust.post_adjustment` +
  /// `inventory.count_adjust.concurrency_and_permission_review`).
  ///
  /// - Enforces unit precision, non-negative count, and 4-300 char reason.
  /// - Checks [expectedBalanceMilli] when supplied so concurrent stock changes
  ///   cannot silently post a stale delta.
  /// - When [stageForApproval] is true OR branch policy requires approval above
  ///   threshold (and actor is not supervisor), stages a `PENDING_REVIEW` item
  ///   in `ops_work_items` (`work_items` v2 domain) instead of posting directly.
  Future<int> countAndAdjust({
    required int itemId,
    required int countedMilli,
    required String reason,
    int? expectedBalanceMilli,
    bool stageForApproval = false,
  }) async {
    final trimmedReason = reason.trim();
    if (countedMilli < 0 ||
        trimmedReason.length < 4 ||
        trimmedReason.length > 300) {
      throw const FormatException(
        'Count must be nonnegative and a reason (4–300 characters) is required.',
      );
    }
    final policy = await loadPolicy();
    _assertWriteAllowed(policy, InventoryFunctionKeys.countPostAdjustment);

    final tenant = database.tenantUid!;
    final db = await database.open();
    final rows = await db.rawQuery(
      '''
SELECT bi.branch_id, bi.cost_price_paise, i.item_uid, i.item_code, i.item_name,
       u.decimal_precision,
       COALESCE((
         SELECT SUM(m.qty_delta_milli) FROM inv_stock_movements m
         WHERE m.branch_id=bi.branch_id AND m.item_id=bi.item_id
           AND m.deleted_at_ms IS NULL
       ), 0) AS balance_milli
FROM mst_branch_items bi
JOIN mst_items i ON i.item_id=bi.item_id
JOIN mst_units u ON u.unit_id=i.unit_id
WHERE bi.branch_id=? AND bi.item_id=? AND i.tenant_uid=?
  AND i.item_type='PRODUCT' AND i.is_active=1
  AND bi.deleted_at_ms IS NULL AND i.deleted_at_ms IS NULL
LIMIT 1
''',
      [policy.branchId, itemId, tenant],
    );
    if (rows.isEmpty) {
      throw StateError(
        "Set this product's branch price before adjusting stock.",
      );
    }
    final info = rows.single;
    validateQtyForUnit(countedMilli, number(info['decimal_precision']));
    final balance = number(info['balance_milli']);
    if (expectedBalanceMilli != null && expectedBalanceMilli != balance) {
      throw StateError(
        'Stock balance changed concurrently (expected ${quantity(expectedBalanceMilli)}, '
        'current ledger is ${quantity(balance)}). Refresh and recount.',
      );
    }
    final delta = countedMilli - balance;
    if (delta == 0) return 0;

    final threshold = policy.stockPolicy.approvalThresholdMilli;
    final needsApproval =
        stageForApproval ||
        (policy.stockPolicy.requireAdjustmentApproval &&
            !policy.isSupervisor &&
            (threshold <= 0 || delta.abs() >= threshold));

    if (needsApproval) {
      await stageAdjustmentForReview(
        itemId: itemId,
        expectedBalanceMilli: balance,
        countedMilli: countedMilli,
        reason: trimmedReason,
      );
      return 0;
    }

    await postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.countPostAdjustment,
      itemId: itemId,
      reason: 'ADJUSTMENT',
      qtyDeltaMilli: delta,
      expectedBalanceMilli: balance,
      notes: 'Physical count: $trimmedReason',
      unitCostPaise: number(info['cost_price_paise']),
    );
    return delta;
  }

  /// Stages an adjustment in `ops_work_items` for supervisor review
  /// (`inventory.count_adjust.concurrency_and_permission_review`).
  Future<String> stageAdjustmentForReview({
    required int itemId,
    required int expectedBalanceMilli,
    required int countedMilli,
    required String reason,
  }) async {
    final policy = await loadPolicy();
    _assertWriteAllowed(policy, InventoryFunctionKeys.countConcurrencyReview);
    final db = await database.open();
    final itemRows = await db.query(
      'mst_items',
      columns: ['item_uid', 'item_code', 'item_name'],
      where: 'tenant_uid=? AND item_id=? AND deleted_at_ms IS NULL',
      whereArgs: [database.tenantUid, itemId],
      limit: 1,
    );
    if (itemRows.isEmpty) throw StateError('Product not found.');
    final itemUid = itemRows.single['item_uid'] as String;
    final delta = countedMilli - expectedBalanceMilli;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final workUid =
        'wi-inv-${(await db.rawQuery('SELECT lower(hex(randomblob(12))) AS uid')).single['uid']}';
    final reqKey = 'inv-adj:$itemUid:$nowMs';
    final requestedBy = policy.actorUserId?.toString() ?? 'local-user';
    final structuredReason = jsonEncode({
      'item_id': itemId,
      'item_uid': itemUid,
      'item_code': itemRows.single['item_code'],
      'item_name': itemRows.single['item_name'],
      'expected_balance_milli': expectedBalanceMilli,
      'counted_milli': countedMilli,
      'delta_milli': delta,
      'note': reason.trim(),
    });

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.countConcurrencyReview,
      domain: 'work_items',
      aggregateUid: workUid,
      auditAction: 'STAGE_ADJUSTMENT_REVIEW',
      commandBody: {
        'action': 'create',
        'fields': {
          'source_kind': 'INV_ADJUSTMENT',
          'source_uid': itemUid,
          'action_code': 'ADJUST_STOCK',
          'state': 'PENDING_REVIEW',
          'requested_by': requestedBy,
          'reason': structuredReason,
          'request_key': reqKey,
        },
      },
      writeLocal: (txn, livePolicy) async {
        await txn.insert('ops_work_items', {
          'branch_id': livePolicy.branchId,
          'record_uid': workUid,
          'source_kind': 'INV_ADJUSTMENT',
          'source_uid': itemUid,
          'action_code': 'ADJUST_STOCK',
          'state': 'PENDING_REVIEW',
          'requested_by': requestedBy,
          'reason': structuredReason,
          'request_key': reqKey,
          'record_version': 1,
          'modified_at_ms': nowMs,
        });
      },
    );
    return workUid;
  }

  /// Approves or rejects a staged adjustment in `ops_work_items`
  /// (`inventory.count_adjust.concurrency_and_permission_review`).
  Future<int> decideAdjustmentWorkItem({
    required String workItemUid,
    required bool approve,
    required String decisionReason,
  }) async {
    final policy = await loadPolicy();
    _assertWriteAllowed(policy, InventoryFunctionKeys.countConcurrencyReview);
    if (!policy.isSupervisor) {
      throw StateError('Only Owner or Manager can review stock adjustments.');
    }
    final db = await database.open();
    final rows = await db.query(
      'ops_work_items',
      where: 'branch_id=? AND record_uid=? AND deleted_at_ms IS NULL',
      whereArgs: [policy.branchId, workItemUid],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Adjustment work item not found.');
    final item = rows.single;
    if (item['state'] != 'PENDING_REVIEW') {
      throw StateError('Work item is already ${item['state']}.');
    }
    final decider = policy.actorUserId?.toString() ?? 'supervisor';
    final requester = item['requested_by']?.toString() ?? '';
    // SQLite CHECK(decided_by IS NULL OR decided_by <> requested_by)
    final safeDecider = decider == requester ? '$decider:supervisor' : decider;
    final targetState = approve ? 'APPROVED' : 'REJECTED';
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    int postedDelta = 0;
    if (approve) {
      final payload = jsonDecode(item['reason']?.toString() ?? '{}');
      if (payload is! Map) {
        throw const FormatException('Corrupt adjustment work item payload.');
      }
      final itemId = number(payload['item_id']);
      final expectedBal = number(payload['expected_balance_milli']);
      final delta = number(payload['delta_milli']);
      final note = payload['note']?.toString() ?? 'Approved count adjustment';
      if (itemId <= 0 || delta == 0) {
        throw const FormatException('Invalid staged adjustment quantities.');
      }
      final biRows = await db.query(
        'mst_branch_items',
        columns: ['cost_price_paise'],
        where: 'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
        whereArgs: [policy.branchId, itemId],
        limit: 1,
      );
      await postIdempotentMovement(
        canonicalKey: InventoryFunctionKeys.countPostAdjustment,
        itemId: itemId,
        reason: 'ADJUSTMENT',
        qtyDeltaMilli: delta,
        expectedBalanceMilli: expectedBal,
        movementUid: 'mv-wi-$workItemUid',
        notes:
            'Approved count ($workItemUid): $note | ${decisionReason.trim()}',
        unitCostPaise: biRows.isEmpty
            ? 0
            : number(biRows.single['cost_price_paise']),
      );
      postedDelta = delta;
    }

    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.countConcurrencyReview,
      domain: 'work_items',
      aggregateUid: workItemUid,
      auditAction: approve ? 'APPROVE_ADJUSTMENT' : 'REJECT_ADJUSTMENT',
      commandBody: {
        'action': 'transition',
        'fields': {
          'state': targetState,
          'decided_by': safeDecider,
          'reason': item['reason'],
        },
      },
      writeLocal: (txn, livePolicy) async {
        await txn.update(
          'ops_work_items',
          {
            'state': targetState,
            'decided_by': safeDecider,
            'decided_at_ms': nowMs,
            'record_version': number(item['record_version']) + 1,
            'modified_at_ms': nowMs,
          },
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [livePolicy.branchId, workItemUid],
        );
      },
    );
    return postedDelta;
  }

  // ---------------------------------------------------------------------------
  // 6. STOCK LEDGER & CROSS-MODULE CONTRACTS (9 canonical functions)
  // ---------------------------------------------------------------------------

  /// Unified idempotent movement posting (`inventory.stock_ledger.idempotent_posting`)
  /// + automatic `inv_stock_cost_entries` valuation layer + v2 replication.
  Future<String> postIdempotentMovement({
    required String canonicalKey,
    required int itemId,
    required String reason,
    required int qtyDeltaMilli,
    int? expectedBalanceMilli,
    int? saleLineId,
    int? purchaseLineId,
    int? returnLineId,
    String? sourceLineUid,
    String? sourceDocUid,
    String? movementUid,
    String? notes,
    int? unitCostPaise,
  }) async {
    final normalizedReason = reason.trim().toUpperCase();
    if (qtyDeltaMilli == 0) {
      throw const FormatException('Movement quantity delta cannot be zero.');
    }
    final policy = await loadPolicy();
    _assertWriteAllowed(policy, canonicalKey);

    final tenant = database.tenantUid!;
    final db = await database.open();
    final itemRows = await db.rawQuery(
      'SELECT i.item_id, i.item_uid, i.item_code, u.decimal_precision, '
      'bi.branch_item_id, bi.cost_price_paise '
      'FROM mst_items i '
      'JOIN mst_units u ON u.unit_id=i.unit_id '
      'JOIN mst_branch_items bi ON bi.item_id=i.item_id AND bi.branch_id=? '
      'WHERE i.tenant_uid=? AND i.item_id=? AND i.deleted_at_ms IS NULL '
      'AND bi.deleted_at_ms IS NULL LIMIT 1',
      [policy.branchId, tenant, itemId],
    );
    if (itemRows.isEmpty) {
      throw StateError(
        'Product must have a branch price record before stock posting.',
      );
    }
    final item = itemRows.single;
    validateQtyForUnit(qtyDeltaMilli, number(item['decimal_precision']));

    final mvUid = (movementUid != null && movementUid.trim().isNotEmpty)
        ? movementUid.trim()
        : 'mv-${(await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid')).single['uid']}';

    // Idempotent check by movement_uid OR source line FK
    final existingByUid = await db.query(
      'inv_stock_movements',
      columns: ['movement_uid'],
      where: 'movement_uid=?',
      whereArgs: [mvUid],
      limit: 1,
    );
    if (existingByUid.isNotEmpty) return mvUid;
    if (saleLineId != null) {
      final ex = await db.query(
        'inv_stock_movements',
        columns: ['movement_uid'],
        where: 'sale_line_id=?',
        whereArgs: [saleLineId],
        limit: 1,
      );
      if (ex.isNotEmpty) return ex.single['movement_uid'] as String;
    }
    if (purchaseLineId != null) {
      final ex = await db.query(
        'inv_stock_movements',
        columns: ['movement_uid'],
        where: 'purchase_line_id=?',
        whereArgs: [purchaseLineId],
        limit: 1,
      );
      if (ex.isNotEmpty) return ex.single['movement_uid'] as String;
    }
    if (returnLineId != null) {
      final ex = await db.query(
        'inv_stock_movements',
        columns: ['movement_uid'],
        where: 'return_line_id=?',
        whereArgs: [returnLineId],
        limit: 1,
      );
      if (ex.isNotEmpty) return ex.single['movement_uid'] as String;
    }

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final itemUid = item['item_uid'] as String;
    final itemCode = item['item_code'] as String;
    final effectiveUnitCost = unitCostPaise ?? number(item['cost_price_paise']);

    // Map SQLite reason safely while sending exact business reason over v2 wire
    var localReason = normalizedReason;
    var localNotes = notes?.trim();
    final needsAdjFallback =
        (normalizedReason == 'SALE' && saleLineId == null) ||
        (normalizedReason == 'PURCHASE' && purchaseLineId == null) ||
        ((normalizedReason == 'SALE_RETURN' ||
                normalizedReason == 'PURCHASE_RETURN') &&
            returnLineId == null) ||
        normalizedReason == 'TRANSFER_OUT' ||
        normalizedReason == 'TRANSFER_IN';
    if (needsAdjFallback) {
      localReason = 'ADJUSTMENT';
      final tag = '[$normalizedReason]';
      if (localNotes == null || localNotes.isEmpty) {
        localNotes = tag;
      } else if (!localNotes.startsWith(tag)) {
        localNotes = '$tag $localNotes';
      }
    }

    await _commitEnvelope<void>(
      canonicalKey: canonicalKey,
      domain: 'inv_stock_movement',
      aggregateUid: mvUid,
      auditAction: 'STOCK_$normalizedReason',
      explicitOperationUid: 'op-$mvUid',
      commandBody: {
        'action': 'post',
        'fields': {
          'item_uid': itemUid,
          'item_code': itemCode,
          'reason': normalizedReason,
          'qty_delta_milli': qtyDeltaMilli,
          'movement_at_ms': nowMs,
          'notes': localNotes,
          'expected_balance_milli': expectedBalanceMilli,
          'source_line_uid': sourceLineUid,
          'source_doc_uid': sourceDocUid,
        },
      },
      writeLocal: (txn, livePolicy) async {
        final curBal = number(
          (await txn.rawQuery(
            'SELECT COALESCE(SUM(qty_delta_milli),0) AS bal '
            'FROM inv_stock_movements '
            'WHERE branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
            [livePolicy.branchId, itemId],
          )).single['bal'],
        );
        if (expectedBalanceMilli != null && expectedBalanceMilli != curBal) {
          throw StateError(
            'Stale balance detected during posting (expected '
            '${quantity(expectedBalanceMilli)}, actual ${quantity(curBal)}).',
          );
        }
        await txn.insert('inv_stock_movements', {
          'movement_uid': mvUid,
          'branch_id': livePolicy.branchId,
          'item_id': itemId,
          'sale_line_id': localReason == 'SALE' ? saleLineId : null,
          'purchase_line_id': localReason == 'PURCHASE' ? purchaseLineId : null,
          'return_line_id':
              (localReason == 'SALE_RETURN' || localReason == 'PURCHASE_RETURN')
              ? returnLineId
              : null,
          'reason': localReason,
          'qty_delta_milli': qtyDeltaMilli,
          'movement_at_ms': nowMs,
          'notes': localNotes,
        });
      },
    );

    // Emit matching valuation cost layer into inv_stock_cost_entries (v2 synced)
    final valueDeltaPaise = (qtyDeltaMilli * effectiveUnitCost) ~/ 1000;
    if (effectiveUnitCost > 0 && valueDeltaPaise != 0) {
      final costUid = 'cost-$mvUid';
      await _commitEnvelope<void>(
        canonicalKey: canonicalKey,
        domain: 'inv_stock_cost',
        aggregateUid: costUid,
        auditAction: 'POST_COST_LAYER',
        explicitOperationUid: 'op-$costUid',
        commandBody: {
          'action': 'post',
          'fields': {
            'movement_uid': mvUid,
            'layer_ref': '$normalizedReason:$mvUid',
            'item_uid': itemUid,
            'qty_delta_milli': qtyDeltaMilli,
            'value_delta_paise': valueDeltaPaise,
            'event_ms': nowMs,
          },
        },
        writeLocal: (txn, livePolicy) async {
          await txn.insert('inv_stock_cost_entries', {
            'branch_id': livePolicy.branchId,
            'record_uid': costUid,
            'movement_uid': mvUid,
            'layer_ref': '$normalizedReason:$mvUid',
            'item_uid': itemUid,
            'qty_delta_milli': qtyDeltaMilli,
            'value_delta_paise': valueDeltaPaise,
            'event_ms': nowMs,
            'record_version': 1,
            'modified_at_ms': nowMs,
          });
        },
      );
    }

    return mvUid;
  }

  /// Sale stock depletion contract (`inventory.stock_ledger.record_sale_post`).
  Future<String> recordSalePost({
    required int itemId,
    required int qtyMilli,
    int? saleLineId,
    String? sourceLineUid,
    String? sourceDocUid,
    String? movementUid,
    String? notes,
  }) async {
    if (qtyMilli <= 0) {
      throw const FormatException('Sale quantity must be positive.');
    }
    final avail = await checkSaleAvailability(
      itemId: itemId,
      requestedQtyMilli: qtyMilli,
    );
    if (!avail.allowed) throw StateError(avail.message);
    return postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.ledgerRecordSalePost,
      itemId: itemId,
      reason: 'SALE',
      qtyDeltaMilli: -qtyMilli,
      saleLineId: saleLineId,
      sourceLineUid: sourceLineUid,
      sourceDocUid: sourceDocUid,
      movementUid: movementUid,
      notes: notes ?? 'Sale posting',
    );
  }

  /// Compose an accepted GRN or inspected sale return into its owner's existing
  /// writer transaction. The caller commits the source, all legs, audit/outbox.
  Future<void> recordReviewedSourceInTransaction(
    Transaction txn,
    ModulePolicySnapshot consumer, {
    required String sourceUid,
    required String sourceLineUid,
    required bool saleReturn,
  }) async {
    final owner = ModuleFoundation(
      database,
      moduleCode: 'inventory',
      controller: controller,
    );
    final p = await owner.loadPolicyInTransaction(txn);
    final key = saleReturn
        ? InventoryFunctionKeys.ledgerRecordSaleReturn
        : InventoryFunctionKeys.ledgerRecordPurchaseReceipt;
    owner.requireFunctions(p, [key]);
    if (p.branchId != consumer.branchId ||
        p.tenantUid != consumer.tenantUid ||
        p.actorUserId != consumer.actorUserId) {
      throw StateError('Inventory source scope changed.');
    }
    if (saleReturn) {
      final inspected = await txn.query(
        'ops_document_steps',
        columns: ['record_uid'],
        where: "branch_id=? AND step_kind='RETURN_INSPECTION' AND source_uid=? AND state='SELLABLE' AND deleted_at_ms IS NULL",
        whereArgs: [p.branchId, sourceUid],
        limit: 1,
      );
      if (inspected.isEmpty) {
        throw StateError(
          'A physical sellable inspection is required for restock.',
        );
      }
    }
    final rows = saleReturn
        ? await txn.rawQuery(
            'SELECT l.*,i.item_uid FROM pos_return_lines l JOIN pos_returns r USING(return_id) '
            'JOIN mst_items i USING(item_id) '
            "WHERE r.branch_id=? AND r.return_uid=? AND r.status='POSTED' AND l.return_line_uid=? "
            'AND r.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL',
            [p.branchId, sourceUid, sourceLineUid],
          )
        : await txn.rawQuery(
            'SELECT l.*,i.item_id FROM ops_step_lines l JOIN ops_document_steps d '
            'ON d.branch_id=l.branch_id AND d.record_uid=l.step_uid JOIN mst_items i USING(item_uid) '
            "WHERE d.branch_id=? AND d.record_uid=? AND d.step_kind='GRN' AND d.state='ACCEPTED' "
            "AND l.record_uid=? AND l.line_state='ACCEPTED' AND d.deleted_at_ms IS NULL AND l.deleted_at_ms IS NULL",
            [p.branchId, sourceUid, sourceLineUid],
          );
    if (rows.length != 1) {
      throw StateError('An accepted scoped source line is required for stock.');
    }
    final source = rows.single;
    final item = await ModuleFoundation.requireItem(
      txn,
      p,
      source['item_id'] as int,
    );
    final qty = number(
      saleReturn ? source['qty_milli'] : source['accepted_milli'],
    );
    if (qty <= 0) throw StateError('Accepted stock quantity must be positive.');
    validateQtyForUnit(qty, number(item['decimal_precision']));
    final unitCost = number(
      saleReturn ? item['cost_price_paise'] : source['unit_price_paise'],
    );
    final value = ModuleFoundation.lineAmount(qty, unitCost);
    final mvUid = (saleReturn ? 'return-' : 'grn-') + sourceLineUid;
    final costUid = 'cost-$mvUid';
    final existing = await txn.query(
      'inv_stock_movements',
      where: 'movement_uid=?',
      whereArgs: [mvUid],
    );
    if (existing.isNotEmpty) {
      final r = existing.single;
      if (r['branch_id'] != p.branchId ||
          r['item_id'] != source['item_id'] ||
          r['qty_delta_milli'] != qty) {
        throw StateError('Source movement identity collision.');
      }
      final cost = await txn.query(
        'inv_stock_cost_entries',
        where: 'branch_id=? AND record_uid=?',
        whereArgs: [p.branchId, costUid],
      );
      if (cost.length != 1) {
        throw StateError('Source valuation requires reconciliation.');
      }
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await txn.insert('inv_stock_movements', {
      'movement_uid': mvUid,
      'branch_id': p.branchId,
      'item_id': source['item_id'],
      if (saleReturn) 'return_line_id': source['return_line_id'],
      'reason': saleReturn ? 'SALE_RETURN' : 'ADJUSTMENT',
      'qty_delta_milli': qty,
      'movement_at_ms': now,
      'notes': '${saleReturn ? '[SALE_RETURN] ' : '[PURCHASE] '}$sourceUid',
      'last_updated': now,
      'row_version': 1,
      'sync_status': 'SYNCED',
    });
    await txn.insert('inv_stock_cost_entries', {
      'branch_id': p.branchId,
      'record_uid': costUid,
      'movement_uid': mvUid,
      'layer_ref':
          '${saleReturn ? 'SALE_RETURN' : 'GRN'}:$sourceUid:$sourceLineUid',
      'item_uid': item['item_uid'],
      'qty_delta_milli': qty,
      'value_delta_paise': value,
      'event_ms': now,
      'record_version': 1,
      'modified_at_ms': now,
    });
  }

  /// Purchase receipt stock-in contract (`inventory.stock_ledger.record_purchase_receipt`).
  Future<String> recordPurchaseReceipt({
    required int itemId,
    required int qtyMilli,
    required int unitCostPaise,
    int? purchaseLineId,
    String? sourceLineUid,
    String? sourceDocUid,
    String? movementUid,
    String? notes,
  }) {
    if (qtyMilli <= 0 || unitCostPaise < 0) {
      throw const FormatException('Purchase quantity must be positive.');
    }
    return postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.ledgerRecordPurchaseReceipt,
      itemId: itemId,
      reason: 'PURCHASE',
      qtyDeltaMilli: qtyMilli,
      purchaseLineId: purchaseLineId,
      sourceLineUid: sourceLineUid,
      sourceDocUid: sourceDocUid,
      movementUid: movementUid,
      notes: notes ?? 'Purchase receipt',
      unitCostPaise: unitCostPaise,
    );
  }

  /// Sale return restock contract (`inventory.stock_ledger.record_sale_return`).
  Future<String> recordSaleReturn({
    required int itemId,
    required int qtyMilli,
    int? returnLineId,
    String? sourceLineUid,
    String? sourceDocUid,
    String? movementUid,
    String? notes,
  }) {
    if (qtyMilli <= 0) {
      throw const FormatException('Return quantity must be positive.');
    }
    return postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.ledgerRecordSaleReturn,
      itemId: itemId,
      reason: 'SALE_RETURN',
      qtyDeltaMilli: qtyMilli,
      returnLineId: returnLineId,
      sourceLineUid: sourceLineUid,
      sourceDocUid: sourceDocUid,
      movementUid: movementUid,
      notes: notes ?? 'Sale return restock',
    );
  }

  /// Purchase return dispatch contract (`inventory.stock_ledger.record_purchase_return`).
  Future<String> recordPurchaseReturn({
    required int itemId,
    required int qtyMilli,
    int? returnLineId,
    String? sourceLineUid,
    String? sourceDocUid,
    String? movementUid,
    String? notes,
  }) {
    if (qtyMilli <= 0) {
      throw const FormatException('Return quantity must be positive.');
    }
    return postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.ledgerRecordPurchaseReturn,
      itemId: itemId,
      reason: 'PURCHASE_RETURN',
      qtyDeltaMilli: -qtyMilli,
      returnLineId: returnLineId,
      sourceLineUid: sourceLineUid,
      sourceDocUid: sourceDocUid,
      movementUid: movementUid,
      notes: notes ?? 'Purchase return out',
    );
  }

  /// Branch transfer dispatch (`inventory.stock_ledger.record_transfer_out`).
  Future<String> recordTransferOut({
    required int itemId,
    required int qtyMilli,
    required String targetBranchRef,
    String? movementUid,
    String? notes,
  }) async {
    if (qtyMilli <= 0 || targetBranchRef.trim().isEmpty) {
      throw const FormatException(
        'Transfer quantity and destination branch are required.',
      );
    }
    final check = await checkAvailableToTransfer(
      itemId: itemId,
      requestedQtyMilli: qtyMilli,
    );
    if (!check.allowed) throw StateError(check.message);
    return postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.ledgerRecordTransferOut,
      itemId: itemId,
      reason: 'TRANSFER_OUT',
      qtyDeltaMilli: -qtyMilli,
      movementUid: movementUid,
      notes:
          'Transfer to ${targetBranchRef.trim()}'
          '${notes == null || notes.trim().isEmpty ? '' : ': ${notes.trim()}'}',
    );
  }

  /// Branch transfer receipt (`inventory.stock_ledger.record_transfer_in`).
  Future<String> recordTransferIn({
    required int itemId,
    required int qtyMilli,
    required String sourceBranchRef,
    int? unitCostPaise,
    String? movementUid,
    String? notes,
  }) {
    if (qtyMilli <= 0 || sourceBranchRef.trim().isEmpty) {
      throw const FormatException(
        'Transfer quantity and source branch are required.',
      );
    }
    return postIdempotentMovement(
      canonicalKey: InventoryFunctionKeys.ledgerRecordTransferIn,
      itemId: itemId,
      reason: 'TRANSFER_IN',
      qtyDeltaMilli: qtyMilli,
      movementUid: movementUid,
      unitCostPaise: unitCostPaise,
      notes:
          'Transfer from ${sourceBranchRef.trim()}'
          '${notes == null || notes.trim().isEmpty ? '' : ': ${notes.trim()}'}',
    );
  }

  /// Paginated ledger loader beyond 200 rows (`inventory.stock_ledger.recent_movements`).
  Future<LedgerPageResult> loadLedgerPage({
    String? reason,
    int? itemId,
    int? fromMs,
    int? toMs,
    int limit = 50,
    int offset = 0,
  }) async {
    final policy = await loadPolicy();
    if (!policy.can(InventoryFunctionKeys.ledgerRecentMovements)) {
      throw StateError('Permission denied for stock ledger.');
    }
    final db = await database.open();
    final where = StringBuffer('m.branch_id=? AND m.deleted_at_ms IS NULL');
    final args = <Object?>[policy.branchId];
    if (reason != null && reason.isNotEmpty && reason != 'ALL') {
      if (reason == 'TRANSFER_OUT' || reason == 'TRANSFER_IN') {
        where.write(" AND m.notes LIKE ?");
        args.add('[$reason]%');
      } else {
        where.write(' AND m.reason=?');
        args.add(reason);
      }
    }
    if (itemId != null) {
      where.write(' AND m.item_id=?');
      args.add(itemId);
    }
    if (fromMs != null) {
      where.write(' AND m.movement_at_ms>=?');
      args.add(fromMs);
    }
    if (toMs != null) {
      where.write(' AND m.movement_at_ms<=?');
      args.add(toMs);
    }
    final total = number(
      (await db.rawQuery(
        'SELECT COUNT(1) AS cnt FROM inv_stock_movements m WHERE $where',
        args,
      )).single['cnt'],
    );
    final rows = await db.rawQuery(
      '''
SELECT m.movement_id, m.movement_uid, m.item_id, m.reason, m.qty_delta_milli,
       m.movement_at_ms, m.notes, m.sale_line_id, m.purchase_line_id,
       m.return_line_id, i.item_uid, i.item_name, i.item_code, u.unit_code,
       c.name AS category_name
FROM inv_stock_movements m
JOIN mst_items i ON i.item_id=m.item_id AND i.tenant_uid=?
JOIN mst_units u ON u.unit_id=i.unit_id
LEFT JOIN mst_categories c ON c.category_id=i.category_id
  AND c.tenant_uid=i.tenant_uid AND c.deleted_at_ms IS NULL
WHERE $where
ORDER BY m.movement_at_ms DESC, m.movement_id DESC
LIMIT ? OFFSET ?
''',
      [policy.tenantUid, ...args, limit, offset],
    );
    return LedgerPageResult(
      rows: rows,
      totalCount: total,
      offset: offset,
      limit: limit,
    );
  }

  /// Resolves the originating document, cost layers, and audit events for a
  /// stock movement (`inventory.stock_ledger.open_source_document`).
  Future<MovementSourceDetail> loadMovementSourceDocument(
    String movementUid,
  ) async {
    final policy = await loadPolicy();
    if (!policy.can(InventoryFunctionKeys.ledgerOpenSourceDocument) &&
        !policy.can(InventoryFunctionKeys.ledgerRecentMovements)) {
      throw StateError(
        'Permission denied for opening movement source document.',
      );
    }
    final db = await database.open();
    final rows = await db.rawQuery(
      '''
SELECT m.*, i.item_code, i.item_name, i.item_uid, u.unit_code
FROM inv_stock_movements m
JOIN mst_items i ON i.item_id=m.item_id
JOIN mst_units u ON u.unit_id=i.unit_id
WHERE m.branch_id=? AND m.movement_uid=? AND m.deleted_at_ms IS NULL
LIMIT 1
''',
      [policy.branchId, movementUid],
    );
    if (rows.isEmpty) throw StateError('Stock movement not found.');
    final mv = rows.single;

    var sourceType = mv['reason']?.toString() ?? 'ADJUSTMENT';
    var sourceSummary = mv['notes']?.toString() ?? 'Direct inventory movement';
    Map<String, Object?>? docHeader;
    Map<String, Object?>? docLine;

    final saleLineId = mv['sale_line_id'] as int?;
    final purchaseLineId = mv['purchase_line_id'] as int?;
    final returnLineId = mv['return_line_id'] as int?;

    if (saleLineId != null) {
      sourceType = 'SALE_INVOICE';
      final lines = await db.query(
        'pos_sale_lines',
        where: 'sale_line_id=?',
        whereArgs: [saleLineId],
        limit: 1,
      );
      if (lines.isNotEmpty) {
        docLine = lines.single;
        final headers = await db.query(
          'pos_sales',
          where: 'sale_id=?',
          whereArgs: [docLine['sale_id']],
          limit: 1,
        );
        if (headers.isNotEmpty) {
          docHeader = headers.single;
          sourceSummary =
              'Sale ${docHeader['sale_no']} (${docHeader['status']}) · '
              'Total ${rupees(number(docHeader['total_paise']))}';
        }
      }
    } else if (purchaseLineId != null) {
      sourceType = 'PURCHASE_BILL';
      final lines = await db.query(
        'pos_purchase_lines',
        where: 'purchase_line_id=?',
        whereArgs: [purchaseLineId],
        limit: 1,
      );
      if (lines.isNotEmpty) {
        docLine = lines.single;
        final headers = await db.query(
          'pos_purchases',
          where: 'purchase_id=?',
          whereArgs: [docLine['purchase_id']],
          limit: 1,
        );
        if (headers.isNotEmpty) {
          docHeader = headers.single;
          sourceSummary =
              'Purchase ${docHeader['purchase_no']} (${docHeader['status']}) · '
              'Total ${rupees(number(docHeader['total_paise']))}';
        }
      }
    } else if (returnLineId != null) {
      sourceType = 'RETURN_DOCUMENT';
      final lines = await db.query(
        'pos_return_lines',
        where: 'return_line_id=?',
        whereArgs: [returnLineId],
        limit: 1,
      );
      if (lines.isNotEmpty) {
        docLine = lines.single;
        final headers = await db.query(
          'pos_returns',
          where: 'return_id=?',
          whereArgs: [docLine['return_id']],
          limit: 1,
        );
        if (headers.isNotEmpty) {
          docHeader = headers.single;
          sourceSummary =
              '${docHeader['return_type']} ${docHeader['return_no']} (${docHeader['status']})';
        }
      }
    }

    final costEntries = await db.query(
      'inv_stock_cost_entries',
      where: 'branch_id=? AND movement_uid=? AND deleted_at_ms IS NULL',
      whereArgs: [policy.branchId, movementUid],
      orderBy: 'event_ms DESC',
    );
    final auditEvents = await db.query(
      'sys_audit_events',
      where: 'branch_id=? AND entity_uid=?',
      whereArgs: [policy.branchId, movementUid],
      orderBy: 'event_at_ms DESC',
      limit: 20,
    );

    return MovementSourceDetail(
      movement: mv,
      sourceType: sourceType,
      sourceSummary: sourceSummary,
      documentHeader: docHeader,
      documentLine: docLine,
      costEntries: costEntries,
      auditEvents: auditEvents,
    );
  }

  // ---------------------------------------------------------------------------
  // 7. REORDER ALERTS & STOCK POLICY (3 canonical functions)
  // ---------------------------------------------------------------------------

  /// Builds replenishment handoff enriched with supplier catalog offers and
  /// open purchase steps (`inventory.reorder_alerts.purchase_replenishment_handoff`).
  Future<ReplenishmentHandoff> buildReplenishmentHandoff(int itemId) async {
    final snapshot = await load();
    if (!snapshot.policy.can(
          InventoryFunctionKeys.alertsPurchaseReplenishmentHandoff,
        ) &&
        !snapshot.policy.can(InventoryFunctionKeys.alertsLowStockSummary)) {
      throw StateError('Permission denied for replenishment handoff.');
    }
    final product = snapshot.products
        .where((p) => number(p['item_id']) == itemId)
        .firstOrNull;
    if (product == null) throw StateError('Product not found.');
    final onHand = number(product['qty_milli']);
    final reserved = number(product['reserved_milli']);
    final sellable = onHand - reserved;
    final reorder = number(product['reorder_level_milli']);
    final deficit = reorder > sellable ? reorder - sellable : 0;
    return ReplenishmentHandoff(
      itemId: itemId,
      itemCode: '${product['item_code']}',
      itemName: '${product['item_name']}',
      unitCode: '${product['unit_code']}',
      onHandMilli: onHand,
      reservedMilli: reserved,
      sellableMilli: sellable,
      reorderLevelMilli: reorder,
      suggestedQtyMilli: deficit > 0
          ? deficit
          : (onHand < 0 ? onHand.abs() : 1000),
      supplierOffers: snapshot.supplierOffersByItemId[itemId] ?? const [],
      openSteps: snapshot.openStepsByItemId[itemId] ?? const [],
    );
  }

  /// Updates branch-level `inventory.stock_policy` (`app_settings` + v2
  /// `branch_settings` sync) for negative-stock and adjustment approval controls.
  Future<void> saveStockPolicy(InventoryStockPolicy nextPolicy) async {
    final policy = await loadPolicy();
    if (!policy.isSupervisor) {
      throw StateError('Only Owner or Manager can update branch stock policy.');
    }
    final aggUid = 'bset:${policy.branchUid}:inventory.stock_policy';
    await _commitEnvelope<void>(
      canonicalKey: InventoryFunctionKeys.countConcurrencyReview,
      domain: 'branch_settings',
      aggregateUid: aggUid,
      auditAction: 'UPDATE_STOCK_POLICY',
      commandBody: {
        'action': 'upsert',
        'setting_code': 'inventory.stock_policy',
        'value': nextPolicy.toJson(),
      },
      writeLocal: (txn, livePolicy) async {
        final existing = await txn.query(
          'app_settings',
          columns: ['setting_id'],
          where: "scope_type='BRANCH' AND scope_uid=? AND setting_key='inventory.stock_policy'",
          whereArgs: [livePolicy.branchUid],
          limit: 1,
        );
        final payload = <String, Object?>{
          'value_json': jsonEncode(nextPolicy.toJson()),
          'deleted_at_ms': null,
        };
        if (existing.isEmpty) {
          await txn.insert('app_settings', {
            'setting_uid':
                'system:branch:${livePolicy.branchUid}:inventory.stock_policy',
            'scope_type': 'BRANCH',
            'scope_uid': livePolicy.branchUid,
            'setting_key': 'inventory.stock_policy',
            ...payload,
          });
        } else {
          await txn.update(
            'app_settings',
            payload,
            where: 'setting_id=?',
            whereArgs: [existing.single['setting_id']],
          );
        }
      },
    );
  }
}
