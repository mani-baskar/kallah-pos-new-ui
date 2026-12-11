import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';

import '../config/app_environment.dart';

import '../database/app_database.dart';
import 'controlling/controlling_engine.dart';
import 'module_foundation/module_foundation.dart';
import 'sync/business_transaction/business_transaction_engine.dart';
import 'sync/sync_policy.dart';

enum RegionalLanguage {
  tamil('ta', 'Tamil', 'NotoSansTamil'),
  hindi('hi', 'Hindi', 'NotoSansDevanagari'),
  malayalam('ml', 'Malayalam', 'NotoSansMalayalam'),
  telugu('te', 'Telugu', 'NotoSansTelugu'),
  kannada('kn', 'Kannada', 'NotoSansKannada'),
  marathi('mr', 'Marathi', 'NotoSansDevanagari'),
  bengali('bn', 'Bengali', 'NotoSansBengali');

  const RegionalLanguage(this.code, this.title, this.fontAsset);
  final String code, title, fontAsset;
  String get sample => switch (this) {
    tamil => 'தமிழ்',
    hindi => 'हिन्दी',
    malayalam => 'മലയാളം',
    telugu => 'తెలుగు',
    kannada => 'ಕನ್ನಡ',
    marathi => 'मराठी',
    bengali => 'বাংলা',
  };

  static RegionalLanguage parse(String code) => values.firstWhere(
    (value) => value.code == code,
    orElse: () => throw const FormatException('Unsupported regional language.'),
  );
}

enum NameDisplayMode { english, bilingual, regional }

/// One common contract, shared by product, customer, category and supplier names.
/// New entity types can be registered without adding another translation table.
enum RegionalEntity {
  product('PRODUCT', 'inventory', 'inventory.products.create_product'),
  customer(
    'CUSTOMER',
    'customers',
    'customers.customer_directory.add_customer',
  ),
  category(
    'CATEGORY',
    'inventory',
    'inventory.categories_units.list_categories',
  ),
  supplier(
    'SUPPLIER',
    'suppliers',
    'suppliers.supplier_directory.create_supplier',
  );

  const RegionalEntity(this.code, this.module, this.function);
  final String code, module, function;
  String get domain => 'regional_name_${code.toLowerCase()}';
  String get parentDomain => switch (this) {
    RegionalEntity.product => 'inv_product',
    RegionalEntity.category => 'inv_category',
    RegionalEntity.customer => 'customer',
    RegionalEntity.supplier => 'supplier',
  };
  static RegionalEntity parse(String code) => values.firstWhere(
    (value) => value.code == code,
    orElse: () => throw const FormatException('Unsupported name entity type.'),
  );
}

class RegionalName {
  const RegionalName({
    required this.uid,
    required this.entity,
    required this.entityUid,
    required this.name,
    required this.regionalName,
    required this.language,
    this.origin = 'MANUAL',
    this.deleted = false,
  });
  final String uid, entityUid, name, regionalName, origin;
  final RegionalEntity entity;
  final RegionalLanguage language;
  final bool deleted;
  String get sourceHash => KallahCrypto.sha256Hex(utf8.encode(name));

  Map<String, Object?> toJson() => {
    'entity_type': entity.code,
    'entity_uid': entityUid,
    'name_field': 'name',
    'name': name,
    'regional_name': regionalName,
    'regional_language': language.code,
    'source_name_hash': sourceHash,
    'translation_origin': origin,
  };

  static RegionalName fromJson(String uid, Map<String, Object?> row) {
    final value = RegionalName(
      uid: uid,
      entity: RegionalEntity.parse(row['entity_type'] as String),
      entityUid: row['entity_uid'] as String,
      name: row['name'] as String,
      regionalName: row['regional_name'] as String,
      language: RegionalLanguage.parse(row['regional_language'] as String),
      origin: row['translation_origin'] as String? ?? 'MANUAL',
      deleted: row['deleted'] == true || row['deleted_at_ms'] != null,
    );
    value.validate();
    if (row['name_field'] != 'name' ||
        row['source_name_hash'] != value.sourceHash) {
      throw const FormatException('Invalid regional name source binding.');
    }
    return value;
  }

  void validate() {
    final identifier = RegExp(r'^[A-Za-z0-9_.:-]{1,128}$');
    if (!identifier.hasMatch(uid) ||
        !identifier.hasMatch(entityUid) ||
        name.trim() != name ||
        name.isEmpty ||
        name.length > 180 ||
        regionalName.trim() != regionalName ||
        regionalName.isEmpty ||
        regionalName.length > 180 ||
        !{'MANUAL', 'AUTO'}.contains(origin) ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch('$name$regionalName')) {
      throw const FormatException(
        'Enter a valid name and regional name (up to 180 characters).',
      );
    }
  }
}

class RegionalNameService {
  const RegionalNameService(this.database, {this.controller});
  final AppDatabase database;
  final ControllingEngine? controller;

  static Future<({RegionalLanguage language, NameDisplayMode mode})> settings(
    AppDatabase database,
  ) async {
    final db = await database.open();
    final rows = await db.query(
      'app_settings',
      columns: ['value_json'],
      where: "scope_type='BRANCH' AND scope_uid=? AND setting_key='admin.business.receipt_template' AND deleted_at_ms IS NULL",
      whereArgs: [database.branchUid],
      limit: 1,
    );
    final value = rows.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(rows.single['value_json'] as String) as Map;
    return (
      language: RegionalLanguage.parse(
        value['regional_language'] as String? ?? 'ta',
      ),
      mode: NameDisplayMode.values.byName(
        value['name_display_mode'] as String? ?? 'english',
      ),
    );
  }

  /// Capture all currently saved languages inside the document's transaction.
  /// Reprints never consult a renamed master or an online translator.
  static Future<String> snapshot(
    DatabaseExecutor db,
    int branch,
    String tenant,
    RegionalEntity entity,
    String uid,
    String name,
  ) async {
    final rows = await db.query(
      'mst_regional_names',
      columns: ['regional_language', 'regional_name'],
      where: 'tenant_uid=? AND branch_id=? AND entity_type=? AND entity_uid=? AND source_name_hash=? AND deleted_at_ms IS NULL',
      whereArgs: [
        tenant,
        branch,
        entity.code,
        uid,
        KallahCrypto.sha256Hex(utf8.encode(name.trim())),
      ],
    );
    return jsonEncode({
      for (final row in rows)
        row['regional_language'] as String: row['regional_name'],
    });
  }

  static String snapshotDisplay(
    String name,
    String? json,
    RegionalLanguage language,
    NameDisplayMode mode,
  ) {
    if (json == null || mode == NameDisplayMode.english) return name;
    final names = jsonDecode(json);
    if (names is! Map ||
        names[language.code] != null && names[language.code] is! String) {
      throw const FormatException('Invalid saved regional names.');
    }
    return display(name, names[language.code] as String?, mode);
  }

  String recordUid(
    RegionalEntity entity,
    String entityUid,
    RegionalLanguage language,
  ) =>
      'rn-${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([database.tenantUid, database.branchUid, entity.code, entityUid, 'name', language.code])))}';

  static Future<String?> entityName(
    DatabaseExecutor db,
    int branch,
    String tenant,
    RegionalEntity entity,
    String uid,
  ) async {
    if (entity == RegionalEntity.product) {
      final rows = await db.rawQuery(
        'SELECT i.item_name FROM mst_items i '
        'JOIN mst_branch_items b ON b.item_id=i.item_id '
        'WHERE i.item_uid=? AND i.tenant_uid=? AND b.branch_id=? '
        'AND i.deleted_at_ms IS NULL AND b.deleted_at_ms IS NULL LIMIT 1',
        [uid, tenant, branch],
      );
      return rows.isEmpty ? null : rows.single['item_name'] as String;
    }
    final (
      String table,
      String uidColumn,
      String nameColumn,
    ) = switch (entity) {
      RegionalEntity.product => ('mst_items', 'item_uid', 'item_name'),
      RegionalEntity.category => ('mst_categories', 'category_uid', 'name'),
      _ => ('mst_parties', 'party_uid', 'party_name'),
    };
    final party =
        entity == RegionalEntity.customer || entity == RegionalEntity.supplier;
    final rows = await db.query(
      table,
      columns: [nameColumn],
      where:
          '$uidColumn=? AND tenant_uid=?' +
          (party ? ' AND branch_id=? AND party_type IN (?,?)' : '') +
          ' AND deleted_at_ms IS NULL',
      whereArgs: [
        uid,
        tenant,
        if (party) ...[branch, entity.code, 'BOTH'],
      ],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single[nameColumn] as String;
  }

  Future<RegionalName?> find(
    RegionalEntity entity,
    String entityUid,
    String name,
    RegionalLanguage language,
  ) async {
    final db = await database.open();
    final rows = await db.query(
      'mst_regional_names',
      where:
          'tenant_uid=? AND branch_id=? AND entity_type=? AND entity_uid=? '
          "AND name_field='name' AND regional_language=? AND source_name_hash=? AND deleted_at_ms IS NULL",
      whereArgs: [
        database.tenantUid,
        (await db.query(
          'org_branches',
          columns: ['branch_id'],
          where: 'tenant_uid=? AND branch_uid=?',
          whereArgs: [database.tenantUid, database.branchUid],
        )).single['branch_id'],
        entity.code,
        entityUid,
        language.code,
        KallahCrypto.sha256Hex(utf8.encode(name.trim())),
      ],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : RegionalName.fromJson(
            rows.single['record_uid'] as String,
            rows.single,
          );
  }

  Future<void> save(
    RegionalName name, {
    Transaction? transaction,
    Future<void> Function(Transaction, LocalBusinessCommand)? writer,
  }) async {
    name.validate();
    if (name.uid != recordUid(name.entity, name.entityUid, name.language)) {
      throw const FormatException('Regional name belongs to another scope.');
    }
    final foundation = ModuleFoundation(
      database,
      moduleCode: name.entity.module,
      controller: controller,
    );
    Future<void> writeLocal(
      Transaction txn,
      ModulePolicySnapshot policy,
    ) async {
      final actual = await entityName(
        txn,
        policy.branchId,
        policy.tenantUid,
        name.entity,
        name.entityUid,
      );
      if (!name.deleted && (actual == null || actual.trim() != name.name)) {
        throw StateError(
          'The name changed. Reopen this record before saving its regional name.',
        );
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final rows = await txn.query(
        'mst_regional_names',
        where: 'branch_id=? AND record_uid=?',
        whereArgs: [policy.branchId, name.uid],
      );
      final value = <String, Object?>{
        ...name.toJson(),
        'tenant_uid': policy.tenantUid,
        'branch_id': policy.branchId,
        'record_uid': name.uid,
        'actor_uid': '${policy.actorUserId}',
        'record_version': rows.isEmpty
            ? 1
            : (rows.single['record_version'] as int) + 1,
        'modified_at_ms': now,
        'deleted_at_ms': name.deleted ? now : null,
        'last_updated': now,
        'row_version': rows.isEmpty
            ? 1
            : (rows.single['row_version'] as int) + 1,
        'sync_status': 'NOT_SYNCED',
      };
      if (rows.isEmpty) {
        await txn.insert('mst_regional_names', value);
      } else {
        await txn.update(
          'mst_regional_names',
          value,
          where: 'branch_id=? AND record_uid=?',
          whereArgs: [policy.branchId, name.uid],
        );
      }
    }

    final action = name.deleted
        ? 'ARCHIVE_REGIONAL_NAME'
        : 'SAVE_REGIONAL_NAME';
    final body = {
      'action': name.deleted ? 'archive' : 'upsert',
      'fields': name.toJson(),
    };
    if (transaction == null) {
      await foundation.commitEnvelope<void>(
        canonicalKey: name.entity.function,
        domain: name.entity.domain,
        aggregateUid: name.uid,
        auditAction: action,
        commandBody: body,
        writeLocal: writeLocal,
      );
      return;
    }
    final policy = await foundation.loadPolicyInTransaction(transaction);
    if (!policy.can(name.entity.function) ||
        !policy.hasWriteLease ||
        policy.writeLeaseExpired ||
        policy.resolveLeaseFunction(name.entity.function, name.entity.domain) ==
            null ||
        policy.writeLeaseInstallationUid == null ||
        policy.writeLeasePolicyRevision == null ||
        writer == null) {
      throw StateError(
        'A current write lease for this name type is required. Run System Sync.',
      );
    }
    final operation = await foundation.newUid(transaction, 'regional');
    final revision = await BusinessTransactionEngine.nextCommandRevision(
      transaction,
      branch: policy.branchId,
      installation: policy.writeLeaseInstallationUid!,
      domain: name.entity.domain,
      aggregate: name.uid,
    );
    await writer(
      transaction,
      InventoryBusinessCommand(
        operation: operation,
        domain: name.entity.domain,
        aggregate: name.uid,
        installation: policy.writeLeaseInstallationUid!,
        actor: '${policy.actorUserId}',
        policyRevision: policy.writeLeasePolicyRevision!,
        function: name.entity.function,
        baseRevision: revision,
        canonicalBody: jsonEncode(body),
        onCheckPermission: (txn, _) async {
          final live = await foundation.loadPolicyInTransaction(txn);
          if (!live.can(name.entity.function) ||
              !live.hasWriteLease ||
              live.writeLeaseExpired) {
            throw StateError('Regional name write permission changed.');
          }
        },
        onWrite: (txn, _) async {
          await writeLocal(txn, await foundation.loadPolicyInTransaction(txn));
          await txn.insert('sys_audit_events', {
            'audit_uid': operation,
            'branch_id': policy.branchId,
            'actor_user_id': policy.actorUserId,
            'device_id': policy.deviceId,
            'entity_type': name.entity.domain,
            'entity_uid': name.uid,
            'action': action,
            'event_at_ms': DateTime.now().millisecondsSinceEpoch,
            'details_json': jsonEncode({'operation_uid': operation}),
          });
        },
      ),
    );
  }

  static String display(
    String name,
    String? regionalName,
    NameDisplayMode mode,
  ) =>
      regionalName == null ||
          regionalName.trim().isEmpty ||
          mode == NameDisplayMode.english
      ? name
      : mode == NameDisplayMode.regional
      ? regionalName
      : '$name\n$regionalName';

  /// Only the matched field/source is applied; no parent master is renamed here.
  static Future<void> applyChange(
    Transaction txn,
    int branch,
    ReplicaChange change,
  ) async {
    final name = RegionalName.fromJson(change.aggregateUid, change.aggregate);
    if (change.domain != name.entity.domain)
      throw const FormatException('Regional entity domain mismatch.');
    final actual = await entityName(
      txn,
      branch,
      change.tenantUid,
      name.entity,
      name.entityUid,
    );
    if (actual == null && !name.deleted)
      throw const ReplicaHold('missing_regional_name_parent');
    final value = <String, Object?>{
      ...name.toJson(),
      'record_uid': name.uid,
      'tenant_uid': change.tenantUid,
      'branch_id': branch,
      'actor_uid': change.aggregate['actor_uid'] ?? '',
      'record_version': change.revision,
      'modified_at_ms': change.aggregate['modified_at_ms'],
      'deleted_at_ms': change.aggregate['deleted_at_ms'],
      'sync_status': 'SYNCED',
      'row_version': change.revision,
      'last_updated': change.aggregate['modified_at_ms'],
    };
    if (value['modified_at_ms'] is! int || value['actor_uid'] is! String) {
      throw const FormatException('Invalid regional name revision metadata.');
    }
    final old = await txn.query(
      'mst_regional_names',
      where: 'branch_id=? AND record_uid=?',
      whereArgs: [branch, name.uid],
    );
    if (old.isNotEmpty && old.single['tenant_uid'] != change.tenantUid) {
      throw const FormatException('Regional name scope mismatch.');
    }
    if (change.revision < 1 ||
        (value['modified_at_ms'] as int) < 1 ||
        (value['actor_uid'] as String).isEmpty ||
        (value['deleted_at_ms'] != null && value['deleted_at_ms'] is! int)) {
      throw const FormatException('Invalid regional name metadata.');
    }
    if (old.isNotEmpty && old.single['sync_status'] == 'NOT_SYNCED') {
      throw const ReplicaHold('regional_name_local_edit_pending');
    }
    if (old.isNotEmpty &&
        (old.single['record_version'] as int) > change.revision)
      return;
    if (old.isEmpty) {
      await txn.insert('mst_regional_names', value);
    } else {
      await txn.update(
        'mst_regional_names',
        value,
        where: 'branch_id=? AND record_uid=?',
        whereArgs: [branch, name.uid],
      );
    }
  }
}

/// Keyless, bounded suggestions. Saved/manual names remain the source of truth.
/// Cache keys include environment, tenant, branch, language and exact source.
class RegionalTranslator {
  RegionalTranslator(this.database, {http.Client? client})
    : client = client ?? http.Client(),
      ownsClient = client == null;
  final AppDatabase database;
  final http.Client client;
  final bool ownsClient;
  final _inflight = <String, Future<String?>>{};

  Future<String?> suggest(String name, RegionalLanguage language) async {
    final clean = name.trim();
    if (clean.length < 2 ||
        clean.length > 180 ||
        utf8.encode(clean).length > 500)
      return null;
    final scope = [
      AppEnvironment.buildEnvironment.name,
      database.tenantUid,
      database.branchUid,
    ];
    final key =
        'regional.suggestion.${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([...scope, language.code, clean])))}';
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(key);
    if (cached != null) {
      try {
        final value = jsonDecode(cached);
        if (value is Map &&
            value['name'] == clean &&
            value['text'] is String &&
            (value['text'] as String).isNotEmpty &&
            (value['text'] as String).length <= 180) {
          return value['text'] as String;
        }
      } catch (_) {
        /* Ignore an incomplete cache entry. */
      }
    }
    return _inflight.putIfAbsent(key, () async {
      try {
        final uri = Uri.https('api.mymemory.translated.net', '/get', {
          'q': clean,
          'langpair': 'en|${language.code}',
        });
        final response = await client
            .send(http.Request('GET', uri))
            .timeout(const Duration(seconds: 7));
        if (response.statusCode != 200 || (response.contentLength ?? 0) > 65536)
          return null;
        final bytes = <int>[];
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 7),
        )) {
          if (bytes.length + chunk.length > 65536) return null;
          bytes.addAll(chunk);
        }
        final data = jsonDecode(utf8.decode(bytes));
        if (data is! Map ||
            data['responseStatus'] != 200 ||
            data['quotaFinished'] == true)
          return null;
        final translated = (data['responseData'] as Map?)?['translatedText'];
        if (translated is! String) return null;
        final text = translated.trim();
        if (text.isEmpty ||
            text.length > 180 ||
            text.toUpperCase().contains('MYMEMORY WARNING') ||
            RegExp(r'[\x00-\x1f\x7f]').hasMatch(text))
          return null;
        if (jsonEncode(scope) !=
            jsonEncode([
              AppEnvironment.buildEnvironment.name,
              database.tenantUid,
              database.branchUid,
            ]))
          return null;
        await prefs.setString(key, jsonEncode({'name': clean, 'text': text}));
        return text;
      } catch (_) {
        return null; // Offline/quota failures do not replace a name or stop billing.
      } finally {
        _inflight.remove(key);
      }
    });
  }

  void dispose() {
    if (ownsClient) client.close();
  }
}

/// One editor for all registered name types, on Android and Windows.
class RegionalNamesPage extends StatefulWidget {
  const RegionalNamesPage({
    super.key,
    required this.service,
    required this.language,
    required this.mode,
    required this.saveSettings,
    this.initialEntity,
    this.initialUid,
  });
  final RegionalNameService service;
  final RegionalLanguage language;
  final NameDisplayMode mode;
  final Future<void> Function(RegionalLanguage, NameDisplayMode) saveSettings;
  final RegionalEntity? initialEntity;
  final String? initialUid;
  @override
  State<RegionalNamesPage> createState() => _RegionalNamesPageState();
}

class _RegionalNamesPageState extends State<RegionalNamesPage> {
  late RegionalLanguage _language;
  late NameDisplayMode _mode;
  late RegionalEntity _entity;
  late RegionalTranslator _translator;
  final _regional = TextEditingController();
  final _search = TextEditingController();
  List<Map<String, Object?>> _records = [];
  String? _uid, _name, _message;
  bool _busy = false;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _language = widget.language;
    _mode = widget.mode;
    _entity = widget.initialEntity ?? RegionalEntity.product;
    _translator = RegionalTranslator(widget.service.database);
    _load();
  }

  @override
  void dispose() {
    _request++;
    _regional.dispose();
    _search.dispose();
    _translator.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _uid = null;
      _name = null;
      _records = [];
      _regional.clear();
    });
    try {
      final policy = await ModuleFoundation(
        widget.service.database,
        moduleCode: _entity.module,
        controller: widget.service.controller,
      ).loadPolicy();
      if (!policy.can(_entity.function))
        throw StateError('Access denied for ${_entity.code} names.');
      final db = await widget.service.database.open();
      final branches = await db.query(
        'org_branches',
        columns: ['branch_id'],
        where: 'tenant_uid=? AND branch_uid=?',
        whereArgs: [
          widget.service.database.tenantUid,
          widget.service.database.branchUid,
        ],
      );
      final branch = branches.single['branch_id'];
      final tenant = widget.service.database.tenantUid;
      final query = '%${_search.text.trim()}%';
      // Query only the current branch. The write policy is checked again on save.
      final List<Map<String, Object?>> records;
      if (_entity == RegionalEntity.product) {
        records = await db.rawQuery(
          'SELECT i.item_uid AS uid,i.item_name AS name FROM mst_items i '
          'JOIN mst_branch_items b ON b.item_id=i.item_id WHERE i.tenant_uid=? AND b.branch_id=? '
          'AND i.deleted_at_ms IS NULL AND b.deleted_at_ms IS NULL AND i.item_name LIKE ? ORDER BY i.item_name LIMIT 200',
          [tenant, branch, query],
        );
      } else if (_entity == RegionalEntity.category) {
        records = await db.rawQuery(
          'SELECT category_uid AS uid,name FROM mst_categories WHERE tenant_uid=? '
          'AND deleted_at_ms IS NULL AND name LIKE ? ORDER BY name LIMIT 200',
          [tenant, query],
        );
      } else {
        records = await db.rawQuery(
          'SELECT party_uid AS uid,party_name AS name FROM mst_parties '
          "WHERE tenant_uid=? AND branch_id=? AND party_type IN (?, 'BOTH') AND deleted_at_ms IS NULL "
          'AND party_name LIKE ? ORDER BY party_name LIMIT 200',
          [tenant, branch, _entity.code, query],
        );
      }
      if (!mounted || request != _request) return;
      setState(() => _records = records);
      final initial = records
          .where((r) => r['uid'] == widget.initialUid)
          .firstOrNull;
      if (initial != null) await _pick(initial);
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  Future<void> _pick(Map<String, Object?> row) async {
    final request = ++_request;
    final uid = row['uid'] as String, name = row['name'] as String;
    setState(() {
      _uid = uid;
      _name = name;
      _regional.clear();
      _message = null;
      _busy = false;
    });
    final value = await widget.service.find(_entity, uid, name, _language);
    if (mounted && request == _request)
      setState(() => _regional.text = value?.regionalName ?? '');
  }

  Future<void> _suggest() async {
    if (_name == null) return;
    final request = ++_request, previous = _regional.text;
    setState(() => _busy = true);
    final result = await _translator.suggest(_name!, _language);
    if (!mounted || request != _request) return;
    setState(() {
      _busy = false;
      // Never replace typing that occurred while the suggestion was downloading.
      if (result != null && _regional.text == previous) _regional.text = result;
      _message = result == null
          ? 'Suggestion unavailable. Enter the regional name manually.'
          : 'Suggestion ready. Review before saving.';
    });
  }

  Future<void> _save({bool archive = false}) async {
    if (_uid == null || _name == null) return;
    setState(() => _busy = true);
    try {
      await widget.service.save(
        RegionalName(
          uid: widget.service.recordUid(_entity, _uid!, _language),
          entity: _entity,
          entityUid: _uid!,
          name: _name!,
          regionalName: _regional.text.trim(),
          language: _language,
          deleted: archive,
        ),
      );
      if (mounted)
        setState(
          () => _message = archive
              ? 'Regional name archived; sync pending.'
              : 'Regional name saved; sync pending.',
        );
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Names & regional language')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<RegionalLanguage>(
          isExpanded: true,
          initialValue: _language,
          decoration: const InputDecoration(labelText: 'Regional language'),
          items: [
            for (final language in RegionalLanguage.values)
              DropdownMenuItem(value: language, child: Text(language.title)),
          ],
          onChanged: _busy
              ? null
              : (v) {
                  if (v != null) {
                    setState(() => _language = v);
                    _load();
                  }
                },
        ),
        DropdownButtonFormField<NameDisplayMode>(
          isExpanded: true,
          initialValue: _mode,
          decoration: const InputDecoration(labelText: 'Print names'),
          items: [
            for (final mode in NameDisplayMode.values)
              DropdownMenuItem(
                value: mode,
                child: Text(switch (mode) {
                  NameDisplayMode.english => 'English',
                  NameDisplayMode.bilingual => 'English + regional',
                  NameDisplayMode.regional => 'Regional only',
                }),
              ),
          ],
          onChanged: _busy
              ? null
              : (v) {
                  if (v != null) setState(() => _mode = v);
                },
        ),
        FilledButton.tonal(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    await widget.saveSettings(_language, _mode);
                    if (mounted)
                      setState(
                        () => _message = 'Branch language and print setting saved; sync pending.',
                      );
                  } catch (e) {
                    if (mounted) setState(() => _message = '$e');
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          child: const Text('Save branch language & print setting'),
        ),
        const Text(
          'Saved names work offline on every synced branch device. Missing regional names print in English.',
        ),
        const SizedBox(height: 20),
        DropdownButtonFormField<RegionalEntity>(
          isExpanded: true,
          initialValue: _entity,
          decoration: const InputDecoration(labelText: 'Name type'),
          items: [
            for (final entity in RegionalEntity.values)
              DropdownMenuItem(value: entity, child: Text(entity.code)),
          ],
          onChanged: _busy
              ? null
              : (v) {
                  if (v != null) {
                    setState(() => _entity = v);
                    _load();
                  }
                },
        ),
        TextField(
          controller: _search,
          decoration: InputDecoration(
            labelText: 'Search name',
            suffixIcon: IconButton(
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.search),
            ),
          ),
          onSubmitted: (_) => _load(),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_message!, key: const ValueKey('regional-message')),
          ),
        for (final row in _records)
          if (_uid == null || _uid == row['uid'])
            ListTile(
              title: Text(row['name'] as String),
              subtitle: _uid == row['uid'] ? const Text('Selected name') : null,
              selected: _uid == row['uid'],
              onTap: _busy ? null : () => _pick(row),
            ),
        if (_uid != null) ...[
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _uid = null;
                    _request++;
                  }),
            child: const Text('Choose another name'),
          ),
          TextField(
            controller: _regional,
            maxLength: 180,
            decoration: InputDecoration(
              labelText: 'Regional name (${_language.title})',
            ),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _suggest,
            icon: const Icon(Icons.translate),
            label: const Text('Suggest translation'),
          ),
          const Text(
            'Suggestions use MyMemory online and may have daily limits. Review names before saving.',
          ),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Save regional name'),
          ),
          TextButton(
            onPressed: _busy || _regional.text.trim().isEmpty
                ? null
                : () => _save(archive: true),
            child: const Text('Archive regional name'),
          ),
        ],
      ],
    ),
  );
}
