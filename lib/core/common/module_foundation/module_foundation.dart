import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../../database/app_database.dart';
import '../controlling/controlling_engine.dart';
import '../sync/business_transaction/business_transaction_engine.dart';
import '../sync/sync_policy.dart';

/// Strict Control-First policy snapshot shared by all 14+ KALLAH POS modules.
///
/// Enforces EVERY local SQLite control rule — **including on Primary Owner devices**:
/// 1. Device lock / suspension (`org_devices`) blocks all access immediately.
/// 2. Module enablement (`org_modules` / `org_features`) gates module entry.
/// 3. Exact 3-part canonical feature key disablement (`org_features.is_enabled = 0`)
///    is **strictly fail-closed even for the Primary Owner** so plan discounts /
///    feature reductions always take effect identically on every device!
/// 4. Offline write lease (`sys_policy_leases`) + expiry validation.
/// 5. Dynamic plan limits (`app_settings` `plan.import_limits`).
class ModulePolicySnapshot {
  const ModulePolicySnapshot({
    required this.moduleCode,
    required this.tenantUid,
    required this.branchId,
    required this.branchUid,
    required this.branchName,
    required this.branchCode,
    required this.deviceId,
    required this.deviceLocked,
    required this.moduleEnabled,
    required this.actorUserId,
    required this.actorRoleCode,
    required this.planName,
    required this.hasWriteLease,
    required this.writeLeaseExpired,
    required this.writeLeasePolicyRevision,
    required this.writeLeaseInstallationUid,
    required this.writeLeaseFunctions,
    required this.enabledFeatures,
    required this.disabledFeatures,
    required this.planLimits,
    required this.hasCanonicalKeysSeeded,
    this.accessError,
  });

  final String moduleCode;
  final String tenantUid;
  final int branchId;
  final String branchUid;
  final String branchName;
  final String branchCode;
  final int deviceId;
  final bool deviceLocked;
  final bool moduleEnabled;
  final int? actorUserId;
  final String actorRoleCode;
  final String planName;
  final bool hasWriteLease;
  final bool writeLeaseExpired;
  final String? writeLeasePolicyRevision;
  final String? writeLeaseInstallationUid;
  final Set<String> writeLeaseFunctions;
  final Set<String> enabledFeatures;
  final Set<String> disabledFeatures;
  final Map<String, int> planLimits;
  final bool hasCanonicalKeysSeeded;
  final String? accessError;

  bool get isSupervisor {
    final r = actorRoleCode.toUpperCase();
    return r == 'OWNER' || r == 'ADMIN' || r == 'MANAGER' || r == 'SUPERVISOR';
  }

  /// Strict fail-closed feature check — **even Primary Owner is blocked** if
  /// [canonicalKey] is explicitly disabled (`is_enabled = 0`) in local SQLite!
  bool can(String canonicalKey) {
    if (deviceLocked || !moduleEnabled || accessError != null) return false;
    final key = canonicalKey.trim().toLowerCase();
    // Explicit disable ALWAYS wins — even for Owner!
    if (disabledFeatures.contains(key)) return false;
    final parts = key.split('.');
    if (parts.length != 3) return false;
    final sub = '${parts[0]}.${parts[1]}';
    if (disabledFeatures.contains(sub)) {
      return false;
    }
    // Legacy 1-part feature rows (e.g., stale 'credit' = PLAN_ENTITLEMENT_REQUIRED)
    // only block when canonical 3-part keys are not seeded; when canonical keys ARE
    // seeded, module-level enablement is governed by `app_modules.enabled` above.
    if (!hasCanonicalKeysSeeded && disabledFeatures.contains(parts[0])) {
      return false;
    }
    if (enabledFeatures.contains(key)) return true;
    // Legacy catalog fallback ONLY when canonical 3-part keys haven't been seeded
    // for this module yet on Hosting; still respects explicit disables above.
    if (!hasCanonicalKeysSeeded) {
      final effectiveCode = moduleCode == 'credit_dues'
          ? 'credit'
          : moduleCode.toLowerCase();
      if (enabledFeatures.contains('$effectiveCode.manage') ||
          enabledFeatures.contains('$effectiveCode.view') ||
          enabledFeatures.contains(effectiveCode)) {
        return true;
      }
    }
    return false;
  }

  bool canAny(Iterable<String> keys) => keys.any(can);

  String? resolveLeaseFunction(String canonicalKey, String domain) {
    if (writeLeaseFunctions.contains(canonicalKey)) return canonicalKey;
    return null;
  }
}

/// Shared backend foundation for all KALLAH POS business modules:
/// - Control-first SQLite policy loader
/// - Fixed-point money (`paise`) and quantity (`milli`) helpers
/// - Dynamic sequential code generator (`CUS001`, `SUP001`, `EXP001`, `AST001`, ...)
/// - Offline-first atomic SQLite + `sys_audit_events` + `syn_replica_commands` committer
///   (zero v1 `syn_queue` double-capture!)
/// - CSV export helper
class ModuleFoundation {
  const ModuleFoundation(
    this.database, {
    required this.moduleCode,
    this.controller,
  });

  final AppDatabase database;
  final String moduleCode;
  final ControllingEngine? controller;

  static int number(Object? value) => value is int
      ? value
      : value is num
      ? value.toInt()
      : int.tryParse('$value') ?? 0;

  static String rupees(int paise) {
    final neg = paise < 0;
    final abs = paise.abs();
    return '${neg ? '-' : ''}₹${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  static int parsePaise(String raw) => _parseFixed(raw.replaceAll('₹', ''), 2);

  static int _parseFixed(String raw, int precision) {
    final value = raw.trim().replaceAll(',', '');
    if (value.isEmpty) return 0;
    final match = RegExp(r'^(-?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(value);
    if (match == null || (match.group(3)?.length ?? 0) > precision) {
      throw FormatException(
        'Enter a decimal with at most $precision fractional digits',
      );
    }
    final magnitude =
        BigInt.parse(match.group(2)!) * BigInt.from(10).pow(precision) +
        BigInt.parse((match.group(3) ?? '').padRight(precision, '0'));
    if (magnitude > BigInt.from(9007199254740991)) {
      throw const FormatException('Value exceeds supported precision');
    }
    return (match.group(1) == '-' ? -magnitude : magnitude).toInt();
  }

  static String quantity(int milli) {
    final neg = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    if (frac == 0) return '${neg ? '-' : ''}$whole';
    final s = frac.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${neg ? '-' : ''}$whole.$s';
  }

  static int parseMilli(String raw) => _parseFixed(raw, 3);

  /// Presentation only: business references are readable; replica identities stay internal.
  static String displayReference(Object? value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty || text == 'null') return fallback;
    for (final entry in const {
      'POS': 'B',
      'ORD': 'O',
      'RET': 'R',
      'PUR': 'P',
      'CS': 'S',
    }.entries) {
      final tagged = parseDeviceTaggedCode(text, prefixes: [entry.key]);
      if (tagged != null) {
        return formatDeviceShortCode(entry.value, tagged.letter, tagged.seq);
      }
    }
    if (RegExp(
          r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
          caseSensitive: false,
        ).hasMatch(text) ||
        RegExp(
          r'(?:^|[-_:])[0-9a-f]{24,}(?:$|[-_:])',
          caseSensitive: false,
        ).hasMatch(text) ||
        text.startsWith('system:user:') ||
        text.startsWith('system:device:')) {
      return fallback;
    }
    return text;
  }

  static String documentLabel(
    Map<String, Object?> row, {
    String fallback = 'Bill',
  }) => displayReference(
    row['display_reference'] ??
        row['document_no'] ??
        row['sale_no'] ??
        row['purchase_no'] ??
        row['return_no'] ??
        row['source_uid'],
    fallback: fallback,
  );

  static String formatDate(int? ms) {
    if (ms == null || ms <= 0) return '-';
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/'
        '${d.year} '
        '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }

  /// Converts a 0-based device index to a compact device tag (`A`, `B`, `C`, ..., `Z`, `AA`, ...).
  static String deviceIndexLetter(int index) {
    if (index < 0) return 'A';
    var n = index;
    final out = StringBuffer();
    while (true) {
      out.writeCharCode(65 + (n % 26));
      n = (n ~/ 26) - 1;
      if (n < 0) break;
    }
    return out.toString().split('').reversed.join();
  }

  /// Resolves the stable device letter (`A`, `B`, `C`, ...) for the active device
  /// within [branchId] ordered by `device_id ASC` so every synced terminal
  /// derives the exact same letter for the same device.
  Future<String> deviceLetter(DatabaseExecutor db, int branchId) async {
    final deviceId = database.deviceId;
    if (deviceId == null || deviceId <= 0 || branchId <= 0) return 'A';
    final rows = await db.query(
      'org_devices',
      columns: ['device_id'],
      where: 'branch_id=?',
      whereArgs: [branchId],
      orderBy: 'device_id ASC',
    );
    for (var i = 0; i < rows.length; i++) {
      if (number(rows[i]['device_id']) == deviceId) {
        return deviceIndexLetter(i);
      }
    }
    return 'A';
  }

  /// Extracts `(letter, seq)` from a device-tagged technical code such as
  /// `POS-B0001-9f2e84`, `ORD-A0012-abc123`, `RET-B0003`, `QB0001`, or `PB0001`.
  static ({String letter, int seq})? parseDeviceTaggedCode(
    String? raw, {
    required List<String> prefixes,
  }) {
    final text = (raw ?? '').trim().toUpperCase();
    if (text.isEmpty) return null;
    for (final p in prefixes) {
      final m = RegExp(
        '^${RegExp.escape(p.toUpperCase())}-?([A-Z]+)(\\d+)(?:-|\$)',
      ).firstMatch(text);
      if (m != null) {
        final seq = int.tryParse(m.group(2)!) ?? 0;
        if (seq > 0) return (letter: m.group(1)!, seq: seq);
      }
    }
    return null;
  }

  /// Formats `<uiPrefix><letter><4-digit seq>` (e.g., `BA0001`, `BB0001`).
  static String formatDeviceShortCode(String uiPrefix, String letter, int seq) {
    final digits = seq <= 9999 ? seq.toString().padLeft(4, '0') : seq.toString();
    return '$uiPrefix$letter$digits';
  }

  /// Generates a globally unique, device-tagged document number such as
  /// `POS-B0001-a1b2c3` or `ORD-A0004-9f8e7d`, keeping per-device sequence numbers
  /// monotonic even offline.
  Future<String> nextDeviceUniqueNumber(
    DatabaseExecutor db, {
    required String table,
    required String column,
    required String prefix,
    required int branchId,
  }) async {
    final letter = await deviceLetter(db, branchId);
    final rows = await db.query(
      table,
      columns: [column],
      where: 'branch_id=?',
      whereArgs: [branchId],
    );
    var maxNum = 0;
    final pat = RegExp(
      '^${RegExp.escape(prefix.toUpperCase())}-${RegExp.escape(letter)}(\\d+)(?:-|\$)',
    );
    for (final r in rows) {
      final v = (r[column]?.toString() ?? '').toUpperCase();
      final m = pat.firstMatch(v);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    final next = maxNum + 1;
    final seqStr = next <= 9999 ? next.toString().padLeft(4, '0') : next.toString();
    final suffix = (await newUid(db, '')).replaceAll('-', '');
    final tail = suffix.length >= 6 ? suffix.substring(suffix.length - 6) : suffix;
    return '$prefix-$letter$seqStr-$tail';
  }

  /// Generates next unique sequential code (e.g. `CUS001`, `SUP001`, `EXP001`, or `QA0001`).
  Future<String> nextCode(
    DatabaseExecutor db, {
    required String table,
    required String column,
    required String prefix,
    String? tenantUid,
    int? branchId,
    int padWidth = 3,
    bool includeDeviceLetter = false,
  }) async {
    final effectivePrefix = (includeDeviceLetter && branchId != null)
        ? '$prefix${await deviceLetter(db, branchId)}'
        : prefix;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (tenantUid != null) {
      whereParts.add('tenant_uid=?');
      args.add(tenantUid);
    }
    if (branchId != null) {
      whereParts.add('branch_id=?');
      args.add(branchId);
    }
    final rows = await db.query(
      table,
      columns: [column],
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
    );
    final existing = <String>{};
    var maxNum = 0;
    final re = RegExp(
      '^${RegExp.escape(effectivePrefix)}(\\d+)\$',
      caseSensitive: false,
    );
    for (final row in rows) {
      final v = (row[column]?.toString() ?? '').trim();
      if (v.isEmpty) continue;
      existing.add(v.toUpperCase());
      final m = re.firstMatch(v);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    var next = maxNum + 1;
    while (true) {
      final candidate = '$effectivePrefix${next.toString().padLeft(padWidth, '0')}';
      if (!existing.contains(candidate.toUpperCase())) return candidate;
      next++;
    }
  }

  /// Loads strict local SQLite control policy for [moduleCode].
  Future<ModulePolicySnapshot> loadPolicy() =>
      database.transaction(loadPolicyInTransaction);

  Future<ModulePolicySnapshot> loadPolicyInTransaction(Transaction db) async {
    final tenantUid = database.tenantUid ?? '';
    final branchUid = database.branchUid ?? '';
    final deviceId = database.deviceId ?? 0;

    final branchRows = await db.query(
      'org_branches',
      where: 'tenant_uid=? AND branch_uid=?',
      whereArgs: [tenantUid, branchUid],
      limit: 1,
    );
    final branchRow = branchRows.isEmpty ? null : branchRows.single;
    final branchId = number(branchRow?['branch_id']);
    final branchName = '${branchRow?['name'] ?? 'Branch'}';
    final branchCode = '${branchRow?['branch_code'] ?? 'BR'}';

    final devRows = await db.query(
      'org_devices',
      where: 'device_id=? AND branch_id=?',
      whereArgs: [deviceId, branchId],
      limit: 1,
    );
    final devRow = devRows.isEmpty ? null : devRows.single;
    final devStatus = (devRow?['status']?.toString() ?? 'missing')
        .toUpperCase();
    final deviceLocked = devRow == null || devStatus != 'ACTIVE';

    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final actorUserId = database.userId;
    var actorRole = '';
    final actors = await db.rawQuery(
      'SELECT ub.role_code FROM org_users u JOIN org_user_branches ub USING(user_id) '
      "WHERE u.tenant_uid=? AND u.user_id=? AND ub.branch_id=? AND u.status='ACTIVE' "
      'AND u.deleted_at_ms IS NULL AND ub.deleted_at_ms IS NULL '
      'AND (ub.valid_from_ms IS NULL OR ub.valid_from_ms<=?) '
      'AND (ub.valid_to_ms IS NULL OR ub.valid_to_ms>?)',
      [tenantUid, actorUserId, branchId, now, now],
    );
    if (actors.length == 1) actorRole = actors.single['role_code'] as String;
    // Module enabled check (app_modules)
    final modRows = await db.query(
      'app_modules',
      columns: ['module_id', 'enabled'],
      where: 'LOWER(module_key)=? AND deleted_at_ms IS NULL',
      whereArgs: [
        moduleCode == 'credit_dues' ? 'credit' : moduleCode.toLowerCase(),
      ],
      limit: 1,
    );
    final moduleEnabled =
        modRows.isNotEmpty && number(modRows.single['enabled']) == 1;

    // Feature keys (app_features — strictly honors disabled keys EVEN FOR OWNER!)
    final featRows = await db.rawQuery(
      'SELECT f.feature_key, f.enabled, m.enabled AS owner_enabled '
      'FROM app_features f JOIN app_modules m ON m.module_id=f.module_id '
      'WHERE (f.branch_id=? OR f.branch_id IS NULL) AND f.deleted_at_ms IS NULL '
      'ORDER BY CASE WHEN f.branch_id IS NULL THEN 0 ELSE 1 END ASC',
      [branchId],
    );
    final enabledFeatures = <String>{};
    final disabledFeatures = <String>{};
    var canonicalForModule = 0;
    for (final f in featRows) {
      final code = (f['feature_key']?.toString() ?? '').trim().toLowerCase();
      if (code.isEmpty) continue;
      final on = f['enabled'] == 1 && f['owner_enabled'] == 1;
      if (on) {
        disabledFeatures.remove(code);
        enabledFeatures.add(code);
      } else {
        enabledFeatures.remove(code);
        disabledFeatures.add(code);
      }
      if (code.startsWith(
            '${moduleCode == 'credit_dues' ? 'credit' : moduleCode}.',
          ) &&
          code.split('.').length >= 3) {
        canonicalForModule++;
      }
    }

    // Plan name & limits (app_settings.value_json)
    String planName = 'Standard';
    final planLimits = <String, int>{};
    final settings = await db.query(
      'app_settings',
      columns: ['setting_key', 'value_json'],
      where:
          "scope_type='BRANCH' AND scope_uid=? AND deleted_at_ms IS NULL "
          "AND setting_key IN ('plan.current','plan.import_limits')",
      whereArgs: [branchUid],
    );
    for (final s in settings) {
      final k = '${s['setting_key']}';
      final v = '${s['value_json'] ?? ''}';
      if (v.isEmpty) continue;
      try {
        final parsed = jsonDecode(v);
        if (k == 'plan.current' && parsed is Map) {
          final name = parsed['plan_name'] ?? parsed['name'];
          if (name != null && '$name'.isNotEmpty) planName = '$name';
        }
        if (k == 'plan.import_limits' && parsed is Map) {
          parsed.forEach((mk, mv) {
            if (mv is num) planLimits['$mk'] = mv.toInt();
          });
        }
      } catch (_) {}
    }

    // Write lease check
    final leaseRows = await db.query(
      'sys_policy_leases',
      where: "branch_id=? AND actor_uid=? AND purpose='business_write' AND deleted_at_ms IS NULL",
      whereArgs: [branchId, actorUserId?.toString()],
      orderBy: 'expires_ms DESC',
      limit: 1,
    );
    var hasLease = false;
    var leaseExpired = false;
    String? leaseRev;
    String? leaseInst;
    final leaseFns = <String>{};
    if (leaseRows.isNotEmpty) {
      final lr = leaseRows.single;
      hasLease = true;
      final exp = number(lr['expires_ms']);
      leaseExpired = exp <= DateTime.now().toUtc().millisecondsSinceEpoch;
      leaseRev = lr['policy_revision']?.toString();
      leaseInst = lr['installation_uid']?.toString();
      final parts = (lr['signed_envelope']?.toString() ?? '').split('.');
      if (parts.length == 3) {
        try {
          final payload = jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
          );
          if (payload is Map && payload['functions'] is List) {
            leaseFns.addAll((payload['functions'] as List).whereType<String>());
          }
        } on FormatException {
          // Actual writes validate the pinned signature in the controller.
        }
      }
    }

    String? accessError;
    if (deviceLocked) {
      accessError =
          'This device is locked ($devStatus) in local branch policy.';
    } else if (!moduleEnabled) {
      accessError = 'Module "$moduleCode" is disabled in local SQLite policy.';
    } else if (actorRole.isEmpty) {
      accessError = 'Current user has no active branch assignment.';
    } else if (branchId == 0 ||
        branchRow?['is_active'] != 1 ||
        branchRow?['deleted_at_ms'] != null) {
      accessError = 'No active branch found in local SQLite.';
    }

    return ModulePolicySnapshot(
      moduleCode: moduleCode,
      tenantUid: tenantUid,
      branchId: branchId,
      branchUid: branchUid,
      branchName: branchName,
      branchCode: branchCode,
      deviceId: deviceId,
      deviceLocked: deviceLocked,
      moduleEnabled: moduleEnabled,
      actorUserId: actorUserId,
      actorRoleCode: actorRole,
      planName: planName,
      hasWriteLease: hasLease,
      writeLeaseExpired: leaseExpired,
      writeLeasePolicyRevision: leaseRev,
      writeLeaseInstallationUid: leaseInst,
      writeLeaseFunctions: leaseFns,
      enabledFeatures: enabledFeatures,
      disabledFeatures: disabledFeatures,
      planLimits: planLimits,
      hasCanonicalKeysSeeded: canonicalForModule > 0,
      accessError: accessError,
    );
  }

  /// Generates a random hex UID with [prefix].
  Future<String> newUid(DatabaseExecutor db, String prefix) async {
    final hex = (await db.rawQuery('SELECT lower(hex(randomblob(16))) AS uid'))
        .single['uid'];
    return '$prefix-$hex';
  }

  Future<void> authorize(String key) async {
    if (!(await loadPolicy()).can(key)) {
      throw StateError('Permission denied for $key.');
    }
  }

  void requireFunctions(
    ModulePolicySnapshot policy,
    Iterable<String> keys, {
    bool write = true,
  }) {
    for (final key in keys) {
      if (!policy.can(key) ||
          (write &&
              controller != null &&
              (!policy.hasWriteLease ||
                  policy.writeLeaseExpired ||
                  !policy.writeLeaseFunctions.contains(key)))) {
        throw StateError('Permission or write lease denied for $key.');
      }
    }
  }

  Future<ModulePolicySnapshot> requireOwner(
    Transaction txn,
    String owner,
    Iterable<String> keys, {
    bool write = true,
  }) async {
    final policy = await ModuleFoundation(
      database,
      moduleCode: owner,
      controller: controller,
    ).loadPolicyInTransaction(txn);
    requireFunctions(policy, keys, write: write);
    return policy;
  }

  static String requiredNote(
    String value, {
    String label = 'Reason',
    int max = 2000,
  }) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > max) {
      throw FormatException('$label must contain 1–$max characters.');
    }
    return clean;
  }

  static void positiveAmount(int value, {bool allowZero = false}) {
    if (value < (allowZero ? 0 : 1) || value > 9007199254740991) {
      throw const FormatException(
        'Amount or quantity is outside the supported range.',
      );
    }
  }

  static int lineAmount(int qtyMilli, int unitPricePaise) {
    positiveAmount(qtyMilli);
    positiveAmount(unitPricePaise, allowZero: true);
    final result =
        (BigInt.from(qtyMilli) * BigInt.from(unitPricePaise) +
            BigInt.from(500)) ~/
        BigInt.from(1000);
    if (result > BigInt.from(9007199254740991)) {
      throw const FormatException('Line amount exceeds supported precision.');
    }
    return result.toInt();
  }

  static Future<List<Map<String, Object?>>> branchStaff(
    DatabaseExecutor txn,
    ModulePolicySnapshot p, {
    String? uid,
  }) => txn.rawQuery(
    'SELECT u.user_id,u.user_uid,u.display_name AS full_name,u.status,ub.role_code '
    'FROM org_users u JOIN org_user_branches ub USING(user_id) '
    "WHERE u.tenant_uid=? AND ub.branch_id=? AND u.status='ACTIVE' "
    'AND u.deleted_at_ms IS NULL AND ub.deleted_at_ms IS NULL '
    'AND (ub.valid_from_ms IS NULL OR ub.valid_from_ms<=?) '
    'AND (ub.valid_to_ms IS NULL OR ub.valid_to_ms>?) '
    '${uid == null ? "" : "AND u.user_uid=?"} ORDER BY u.display_name,u.user_uid',
    [
      p.tenantUid,
      p.branchId,
      DateTime.now().millisecondsSinceEpoch,
      DateTime.now().millisecondsSinceEpoch,
      if (uid != null) uid,
    ],
  );

  static Future<Map<String, Object?>> requireStaff(
    DatabaseExecutor txn,
    ModulePolicySnapshot p,
    String uid,
  ) async {
    final rows = await branchStaff(txn, p, uid: uid);
    if (rows.length != 1)
      throw StateError('Staff member is not active in this branch.');
    return rows.single;
  }

  static Future<Map<String, Object?>> requireItem(
    DatabaseExecutor txn,
    ModulePolicySnapshot p,
    int id,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT i.*,u.decimal_precision,u.unit_code,bi.cost_price_paise,bi.branch_item_uid '
      'FROM mst_items i JOIN mst_units u USING(unit_id) '
      'JOIN mst_branch_items bi USING(item_id) WHERE i.item_id=? AND i.tenant_uid=? '
      'AND bi.branch_id=? AND i.is_active=1 AND bi.is_available=1 AND u.is_active=1 '
      'AND i.deleted_at_ms IS NULL AND u.deleted_at_ms IS NULL AND bi.deleted_at_ms IS NULL',
      [id, p.tenantUid, p.branchId],
    );
    if (rows.length != 1)
      throw StateError('Product is not available in this branch.');
    return rows.single;
  }

  Future<void> requireLegacyReady(
    Transaction txn,
    String table,
    String uid,
  ) async {
    if (controller == null) return;
    final pending = await txn.query(
      'syn_queue',
      columns: ['event_uid'],
      where: "table_name=? AND record_uid=? AND direction='PUSH' AND status<>'SYNCED'",
      whereArgs: [table, uid],
      limit: 1,
    );
    if (pending.isNotEmpty) {
      throw StateError(
        'Reconcile the earlier legacy operation before command sync.',
      );
    }
  }

  /// A tenant-wide master requires an explicit current-branch relationship.
  static String partyScope(String side, {String alias = 'p'}) {
    if (!{'CUSTOMER', 'SUPPLIER'}.contains(side) ||
        !RegExp(r'^[a-z]+$').hasMatch(alias)) {
      throw ArgumentError('Invalid party scope');
    }
    return "$alias.tenant_uid=? AND $alias.deleted_at_ms IS NULL "
        "AND $alias.party_type IN ('$side','BOTH') "
        "AND ($alias.branch_id=? OR ($alias.branch_id IS NULL AND EXISTS "
        "(SELECT 1 FROM mst_party_terms pt WHERE pt.party_uid=$alias.party_uid "
        "AND pt.branch_id=? AND pt.side='$side' AND pt.state='ACTIVE' "
        "AND pt.valid_from_ms<=? AND pt.deleted_at_ms IS NULL)))";
  }

  static List<Object?> partyScopeArgs(ModulePolicySnapshot p) => [
    p.tenantUid,
    p.branchId,
    p.branchId,
    DateTime.now().toUtc().millisecondsSinceEpoch,
  ];

  static Future<Map<String, Object?>> requireParty(
    DatabaseExecutor txn,
    ModulePolicySnapshot p,
    String uid,
    String side, {
    bool active = true,
  }) async {
    final rows = await txn.rawQuery(
      'SELECT p.* FROM mst_parties p WHERE ${partyScope(side)} '
      'AND p.party_uid=? ${active ? "AND p.is_active=1" : ""}',
      [...partyScopeArgs(p), uid],
    );
    if (rows.length != 1) {
      throw StateError('Party is unavailable in the active branch.');
    }
    return rows.single;
  }

  static String? normalizePhone(String? raw) {
    final input = (raw ?? '').trim();
    if (input.isEmpty) return null;
    final phone = input.replaceAll(RegExp(r'[ ()-]'), '');
    if (!RegExp(r'^\+?[0-9]{10,15}$').hasMatch(phone)) {
      throw const FormatException(
        'Enter a phone with 10–15 digits and optional + country code.',
      );
    }
    final digits = phone.replaceFirst('+', '');
    if (digits.startsWith('0')) {
      throw const FormatException(
        'Use the country code without a leading trunk zero.',
      );
    }
    return phone.length == 10 ? '+91$phone' : '+$digits';
  }

  /// Shared lifecycle preserves history and BOTH identity. The shown revision
  /// and duplicate candidates are checked under the actual writer lock.
  Future<int> saveBranchParty({
    required String side,
    required String canonicalKey,
    required String domain,
    required String name,
    required bool isActive,
    String? phone,
    String? taxNumber,
    String? address,
    int? partyId,
    int? expectedRowVersion,
    String? newPartyUid,
    String? addressKey,
    String? taxKey,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 200) {
      throw const FormatException('Name must contain 1–200 characters.');
    }
    final cleanPhone = normalizePhone(phone);
    final tax = (taxNumber ?? '').trim().toUpperCase();
    if (tax.isNotEmpty &&
        !RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$')
            .hasMatch(tax)) {
      throw const FormatException('Enter a valid 15-character GSTIN.');
    }
    final addr = (address ?? '').trim();
    if (addr.length > 2000) throw const FormatException('Address is too long.');
    final before = await database.transaction((txn) async {
      final p = await loadPolicyInTransaction(txn);
      if (!p.can(canonicalKey)) {
        throw StateError('Permission denied for $canonicalKey.');
      }
      if (partyId == null) return (policy: p, row: <String, Object?>{});
      final rows = await txn.rawQuery(
        'SELECT p.* FROM mst_parties p WHERE ${partyScope(side)} AND p.party_id=?',
        [...partyScopeArgs(p), partyId],
      );
      if (rows.length != 1 || rows.single['branch_id'] != p.branchId) {
        throw StateError('Only a master owned by this branch can be edited.');
      }
      return (policy: p, row: rows.single);
    });
    final original = before.row;
    final uid = partyId == null
        ? newPartyUid ??
              await newUid(
                await database.open(),
                side == 'CUSTOMER' ? 'cust' : 'sup',
              )
        : '${original['party_uid']}';
    if (uid.isEmpty || uid.length > 128) {
      throw const FormatException('Invalid party UID.');
    }
    final revision = expectedRowVersion ?? number(original['row_version']);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final row = <String, Object?>{
      'party_uid': uid,
      'party_type': original['party_type'] ?? side,
      'party_name': cleanName,
      'phone': cleanPhone,
      'tax_number': tax.isEmpty ? null : tax,
      'address_json': addr.isEmpty ? null : addr,
      'is_active': isActive ? 1 : 0,
      'row_version': partyId == null ? 1 : revision + 1,
      'last_updated': now,
      // This row belongs to the command outbox; prevent legacy reopen backfill.
      'sync_status': 'SYNCED',
    };
    void checkFields(ModulePolicySnapshot p, Map<String, Object?> old) {
      for (final field in {
        'address_json': addressKey,
        'tax_number': taxKey,
      }.entries) {
        final key = field.value;
        if (key != null &&
            row[field.key] != old[field.key] &&
            (!p.can(key) ||
                (controller != null && !p.writeLeaseFunctions.contains(key)))) {
          throw StateError('Permission or write lease denied for $key.');
        }
      }
    }

    checkFields(before.policy, original);
    return commitEnvelope<int>(
      canonicalKey: canonicalKey,
      domain: domain,
      aggregateUid: uid,
      auditAction: partyId == null ? 'CREATE_$side' : 'UPDATE_$side',
      commandBody: {
        'action': isActive ? 'upsert' : 'archive',
        'fields': {
          'table': 'mst_parties',
          'uid_col': 'party_uid',
          'uid_val': uid,
          if (side == 'CUSTOMER') ...{
            'customer_name': cleanName,
            'phone_e164': cleanPhone,
            'gstin': row['tax_number'],
            'address_line': row['address_json'],
            'status': isActive ? 'active' : 'inactive',
          },
          'row': row,
          'expected_row_version': revision,
        },
      },
      writeLocal: (txn, p) async {
        if (p.branchId != before.policy.branchId ||
            p.actorUserId != before.policy.actorUserId) {
          throw StateError(
            'Active branch or actor changed. Reopen the editor.',
          );
        }
        if (controller != null && partyId != null) {
          final pending = await txn.query(
            'syn_queue',
            columns: ['event_uid'],
            where: "table_name='mst_parties' AND record_uid=? AND direction='PUSH' AND status<>'SYNCED'",
            whereArgs: [uid],
            limit: 1,
          );
          if (pending.isNotEmpty) {
            throw StateError(
              'Reconcile the earlier legacy profile operation before switching this record to command sync.',
            );
          }
        }
        Map<String, Object?> old = {};
        if (partyId != null) {
          old = await requireParty(txn, p, uid, side, active: false);
          if (old['party_id'] != partyId ||
              old['branch_id'] != p.branchId ||
              number(old['row_version']) != revision) {
            throw StateError('Profile changed. Reload before saving.');
          }
        }
        checkFields(p, old);
        final candidates = await txn.rawQuery(
          'SELECT p.party_uid,p.phone,p.tax_number FROM mst_parties p '
          'WHERE ${partyScope(side)} AND p.party_uid<>?',
          [...partyScopeArgs(p), uid],
        );
        for (final other in candidates) {
          String? otherPhone;
          try {
            otherPhone = normalizePhone(other['phone'] as String?);
          } on FormatException {
            otherPhone = other['phone'] as String?;
          }
          if ((cleanPhone != null && cleanPhone == otherPhone) ||
              (side == 'SUPPLIER' &&
                  tax.isNotEmpty &&
                  tax == '${other['tax_number'] ?? ''}'.trim().toUpperCase())) {
            throw StateError(
              'A branch profile already uses this phone or GSTIN. Review the existing profile.',
            );
          }
        }
        if (partyId == null) {
          return txn.insert('mst_parties', {
            ...row,
            'tenant_uid': p.tenantUid,
            'branch_id': p.branchId,
          });
        }
        await txn.update(
          'mst_parties',
          row,
          where: 'party_id=? AND tenant_uid=? AND branch_id=?',
          whereArgs: [partyId, p.tenantUid, p.branchId],
        );
        return partyId;
      },
    );
  }

  /// Linked Credit projections require both consuming and exact owner gates.
  static Future<List<Map<String, Object?>>> linkedOutstanding(
    Transaction txn,
    ModulePolicySnapshot consumer,
    ModulePolicySnapshot owner, {
    required String consumerKey,
    required String ownerKey,
    required String side,
  }) async {
    if (!consumer.can(consumerKey) ||
        !owner.can(ownerKey) ||
        owner.branchId != consumer.branchId ||
        owner.tenantUid != consumer.tenantUid) {
      return [];
    }
    final partySide = side == 'RECEIVABLE' ? 'CUSTOMER' : 'SUPPLIER';
    return txn.rawQuery(
      "SELECT * FROM (SELECT o.*,p.party_name, "
      "COALESCE((SELECT s.sale_no FROM pos_sales s WHERE s.branch_id=o.branch_id "
      "AND s.sale_uid=o.source_uid AND o.source_kind='SALE'),"
      "(SELECT b.purchase_no FROM pos_purchases b WHERE b.branch_id=o.branch_id "
      "AND b.purchase_uid=o.source_uid AND o.source_kind='PURCHASE'),o.source_uid) AS display_reference, "
      "MAX(0,o.principal_paise-"
      "COALESCE((SELECT SUM(CASE a.direction WHEN 'APPLY' THEN a.amount_paise "
      "ELSE -a.amount_paise END) FROM crd_allocations a "
      "WHERE a.branch_id=o.branch_id AND a.obligation_uid=o.record_uid "
      "AND a.deleted_at_ms IS NULL),0)) AS outstanding_paise "
      "FROM crd_obligations o JOIN mst_parties p ON p.party_uid=o.party_uid "
      "WHERE o.branch_id=? AND o.side=? AND o.deleted_at_ms IS NULL "
      "AND o.state IN ('OPEN','PARTIAL','OVERDUE','DISPUTED','HELD') "
      "AND ${partyScope(partySide)}) WHERE outstanding_paise>0 "
      "ORDER BY due_ms,record_uid",
      [consumer.branchId, side, ...partyScopeArgs(consumer)],
    );
  }

  /// Atomic offline-first write envelope:
  /// 1. Verifies Control-First policy (device lock, module, exact feature key, lease).
  /// 2. Executes [writeLocal] inside SQLite transaction.
  /// 3. Appends `sys_audit_events` row.
  /// 4. Queues immutable v2 command into `syn_replica_commands` (and triggers
  ///    instant background push via [ControllingEngine] without touching v1 `syn_queue`).
  Future<T> commitEnvelope<T>({
    required String canonicalKey,
    required String domain,
    required String aggregateUid,
    required String auditAction,
    required Map<String, Object?> commandBody,
    required Future<T> Function(Transaction txn, ModulePolicySnapshot policy)
    writeLocal,
    Future<List<Map<String, Object?>>> Function(
      Transaction txn,
      ModulePolicySnapshot policy,
    )?
    captureLocal,
  }) async {
    final policy = await loadPolicy();
    if (policy.deviceLocked) {
      throw StateError('Device is locked by branch policy.');
    }
    if (!policy.can(canonicalKey)) {
      throw StateError('Permission denied for $canonicalKey.');
    }
    if (policy.hasWriteLease && policy.writeLeaseExpired) {
      throw StateError(
        'Offline write lease has expired. Connect to sync and renew lease.',
      );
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
          'Function $canonicalKey is outside signed write lease.',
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
      final opUid = await database.transaction((txn) => newUid(txn, 'op'));
      late T output;
      final cmd = InventoryBusinessCommand(
        installation: instUid,
        operation: opUid,
        domain: domain,
        aggregate: aggregateUid,
        baseRevision: baseRev,
        actor: '${policy.actorUserId}',
        function: leaseFn,
        policyRevision: policy.writeLeasePolicyRevision!,
        canonicalBody: jsonEncode(commandBody),
        onCapture: captureLocal == null
            ? null
            : (txn, branch) async =>
                  captureLocal(txn, await loadPolicyInTransaction(txn)),
        onCheckPermission: (txn, branchId) async {
          final live = await loadPolicyInTransaction(txn);
          if (live.branchId != branchId ||
              live.branchId != policy.branchId ||
              live.tenantUid != policy.tenantUid ||
              live.actorUserId != policy.actorUserId ||
              live.deviceId != policy.deviceId ||
              !live.can(canonicalKey)) {
            throw StateError('Permission denied for $canonicalKey.');
          }
        },
        onWrite: (txn, branch) async {
          final live = await loadPolicyInTransaction(txn);
          output = await writeLocal(txn, live);
          await _writeAudit(
            txn,
            live,
            auditAction,
            domain,
            aggregateUid,
            commandBody,
          );
        },
      );
      await activeController.commit(cmd);
      return output;
    }

    if (controller != null) {
      throw StateError(
        'A verified business write lease and domain adapter are required.',
      );
    }
    // Local-only callers still validate current controls under the SQLite
    // writer lock. Durable pending commands never claim a verified installation.
    return database.transaction((txn) async {
      final live = await loadPolicyInTransaction(txn);
      if (!live.can(canonicalKey) ||
          live.branchId != policy.branchId ||
          live.tenantUid != policy.tenantUid ||
          live.actorUserId != policy.actorUserId ||
          live.deviceId != policy.deviceId ||
          (live.hasWriteLease && live.writeLeaseExpired)) {
        throw StateError('Permission or write lease changed before save.');
      }
      final marker = await newUid(txn, 'apply');
      await txn.insert('syn_queue', {
        'event_uid': marker,
        'direction': 'PULL',
        'table_name': 'syn_replica_commands',
        'record_uid': aggregateUid,
        'changes_json': '{}',
        'device_uid': '${live.deviceId}',
        'branch_uid': live.branchUid,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'status': 'APPLYING',
      });
      final result = await writeLocal(txn, live);
      await txn.delete('syn_queue', where: 'event_uid=?', whereArgs: [marker]);
      await _writeAudit(
        txn,
        live,
        auditAction,
        domain,
        aggregateUid,
        commandBody,
      );
      final uid = await newUid(txn, 'op');
      final sequence = (await txn.rawQuery(
        'SELECT COALESCE(MAX(local_seq),0)+1 AS seq FROM syn_replica_commands '
        'WHERE branch_id=? AND installation_uid=?',
        [live.branchId, 'local-unverified'],
      )).single['seq'];
      final body = captureLocal == null
          ? jsonEncode(commandBody)
          : InventoryBusinessCommand.capturedBody(
              jsonEncode(commandBody),
              await captureLocal(txn, live),
            );
      await txn.insert('syn_replica_commands', {
        'branch_id': live.branchId,
        'record_uid': uid,
        'installation_uid': 'local-unverified',
        'local_seq': sequence,
        'aggregate_kind': domain,
        'aggregate_uid': aggregateUid,
        'base_revision': 0,
        'actor_uid': '${live.actorUserId}',
        'policy_revision': 'unverified',
        'function_key': canonicalKey,
        'command_body': body,
        'request_hash': KallahCrypto.sha256Hex(utf8.encode(body)),
        'state': 'HELD',
        'modified_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
      });
      return result;
    });
  }

  Future<void> _writeAudit(
    Transaction txn,
    ModulePolicySnapshot policy,
    String action,
    String entityKind,
    String entityUid,
    Map<String, Object?> payload,
  ) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final uid = await newUid(txn, 'aud');
    await txn.insert('sys_audit_events', {
      'audit_uid': uid,
      'branch_id': policy.branchId,
      'actor_user_id': policy.actorUserId,
      'device_id': policy.deviceId,
      'entity_type': entityKind,
      'entity_uid': entityUid,
      'action': action,
      'event_at_ms': nowMs,
      'details_json': jsonEncode(payload),
    });
  }

  /// Writes a CSV export file into `<app_docs>/kallah_exports/` and returns its path.
  static Future<String> exportCsv({
    required String filePrefix,
    required List<String> headers,
    required List<List<Object?>> rows,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'kallah_exports'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final safePrefix = filePrefix.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File(p.join(dir.path, '${safePrefix}_$ts.csv'));
    String esc(Object? v) {
      var s = '${v ?? ''}';
      // Spreadsheet applications must treat exported business text as text.
      if (s.trimLeft().startsWith(RegExp(r'[=+@-]')) ||
          s.startsWith('\t') ||
          s.startsWith('\r')) {
        s = "'$s";
      }
      if (s.contains(',') ||
          s.contains('"') ||
          s.contains('\n') ||
          s.contains('\r')) {
        return '"${s.replaceAll('"', '""')}"';
      }
      return s;
    }

    final buf = StringBuffer()..writeln(headers.map(esc).join(','));
    for (final row in rows) {
      buf.writeln(row.map(esc).join(','));
    }
    await file.writeAsString(buf.toString(), flush: true);
    return file.path;
  }
}

/// Reusable KPI card widget shared across all module Overview tabs.
class ModuleKpiCard extends StatelessWidget {
  const ModuleKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    this.onTap,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            width: 175,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.labelMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Standard policy restriction / device lock screen shared across all modules.
class ModuleBlockedView extends StatelessWidget {
  const ModuleBlockedView({
    super.key,
    required this.policy,
    required this.onRetry,
  });

  final ModulePolicySnapshot policy;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline,
            size: 42,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 12),
          Text(
            policy.deviceLocked
                ? 'Device Locked by Branch Policy'
                : 'Module Access Restricted',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            policy.accessError ?? 'Disabled in local SQLite policy.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Recheck SQLite Policy'),
          ),
        ],
      ),
    ),
  );
}

class ModuleDecision {
  const ModuleDecision(this.reason, this.physicallyVerified);
  final String reason;
  final bool physicallyVerified;
}

Future<ModuleDecision?> showModuleDecision(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  bool physical = false,
  String fieldLabel = 'Review reason *',
}) => showDialog<ModuleDecision>(
  context: context,
  builder: (_) => _ModuleDecisionDialog(
    title: title,
    confirmLabel: confirmLabel,
    physical: physical,
    fieldLabel: fieldLabel,
  ),
);

class _ModuleDecisionDialog extends StatefulWidget {
  const _ModuleDecisionDialog({
    required this.title,
    required this.confirmLabel,
    required this.physical,
    required this.fieldLabel,
  });
  final String title, confirmLabel, fieldLabel;
  final bool physical;
  @override
  State<_ModuleDecisionDialog> createState() => _ModuleDecisionDialogState();
}

class _ModuleDecisionDialogState extends State<_ModuleDecisionDialog> {
  final _reason = TextEditingController();
  bool _verified = false;
  String? _error;
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _reason,
          maxLength: 2000,
          decoration: InputDecoration(labelText: widget.fieldLabel),
        ),
        if (widget.physical)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'I physically received and inspected these goods',
            ),
            value: _verified,
            onChanged: (value) => setState(() => _verified = value ?? false),
          ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_reason.text.trim().isEmpty || (widget.physical && !_verified)) {
            setState(
              () => _error =
                  'A reason and required inspection confirmation are needed.',
            );
            return;
          }
          Navigator.pop(
            context,
            ModuleDecision(_reason.text.trim(), _verified),
          );
        },
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}
