import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'json_loader.dart';
import '../database/app_database.dart';

// UI-க்கு JSON file path / future SQLite table தெரிய வேண்டியதில்லை.
// ஒரே read/write entry point; புதிய resource mappings இங்கே சேர்க்க வேண்டும்.
class AppDataProvider {
  AppDataProvider({
    JsonLoader? jsonLoader,
    SharedPreferencesAsync? preferences,
  })  : _json = jsonLoader ?? JsonLoader(),
        _preferencesCache = preferences;

  static final AppDataProvider shared = AppDataProvider();

  final JsonLoader _json;
  AppDatabase? _database;
  final StreamController<void> _catalogChanges =
      StreamController<void>.broadcast();

  Stream<void> get catalogChanges => _catalogChanges.stream;

  void notifyCatalogChanged() {
    if (!_catalogChanges.isClosed) _catalogChanges.add(null);
  }

  // The activated database is a read-only display source for server modules.
  // The existing bundled JSON remains the fallback before first sync.
  void bindDatabase(AppDatabase? database) => _database = database;
  // Used ONLY while creating a never-seen module row in SQLite.
  // Activated navigation must call read('modules'), not this helper.
  Future<List<Map<String, dynamic>>> readModuleSeedMetadata() =>
      _json.readFolder(_moduleFolder);

  static String _featureToken(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();

  /// Returns enabled tab IDs from branch-scoped Hosting Module.submodule rows.
  /// Unactivated previews retain the bundled UI; an activated DB with no row
  /// fails closed and exposes no sub-module.
  Future<Set<String>> readEnabledSubmodules(
    String moduleKey,
    Map<String, List<String>> aliases,
  ) async {
    final database = _database;
    if (database == null) return aliases.keys.toSet();

    final moduleTokens = <String>{_featureToken(moduleKey)};
    if (moduleKey == 'administration') {
      moduleTokens.add('admin');
    } else if (moduleKey == 'inventory') {
      moduleTokens.add('inventorystock');
    } else if (moduleKey == 'orders') {
      moduleTokens.add('order');
    }

    final enabledTwoPart = <String>{};
    final disabledTwoPart = <String>{};
    final enabledThreePart = <String>{};
    final rows = await database.readSystemFeatures();
    for (final row in rows) {
      final flag = row['enabled'];
      final isEnabled = flag == 1 || flag == true;
      final owner = row['module_key'];
      final featureKey = row['feature_key'];
      if (owner is! String || featureKey is! String) continue;
      if (!moduleTokens.contains(_featureToken(owner))) continue;

      final parts = featureKey.split('.');
      if (parts.length != 2 && parts.length != 3) continue;
      if (!moduleTokens.contains(_featureToken(parts.first))) continue;

      final submoduleToken = _featureToken(parts[1]);
      for (final entry in aliases.entries) {
        if (!entry.value.any(
          (alias) => _featureToken(alias) == submoduleToken,
        )) {
          continue;
        }
        if (parts.length == 2) {
          if (isEnabled) {
            enabledTwoPart.add(entry.key);
          } else {
            disabledTwoPart.add(entry.key);
          }
        } else if (isEnabled) {
          enabledThreePart.add(entry.key);
        }
      }
    }
    final enabled = <String>{
      ...enabledTwoPart,
      for (final key in enabledThreePart)
        if (!disabledTwoPart.contains(key)) key,
    };
    return Set<String>.unmodifiable(enabled);
  }

  SharedPreferencesAsync? _preferencesCache;

  SharedPreferencesAsync get _prefs =>
      _preferencesCache ??= SharedPreferencesAsync();

  static const _moduleFolder =
      'lib/core/database/Data Inject/Modules/';
  static const _dashboardAsset =
      'lib/core/database/Data Inject/Modules/Dashboard.json';
  static const _businessAsset =
      'lib/core/database/Data Inject/business.json';

  // Existing keys அப்படியே; saved theme/icon layout reset ஆகக்கூடாது.
  static const _themeKey = 'kallah.ui.theme.v1';
  static const _shortcutsKey = 'kallah.ui.shortcuts.v1';
  static const _menuStyleKey = 'kallah.ui.menu_style.v1';
  static const _inventoryOrderKey = 'kallah.ui.inventory.tabs.v1';
  static const _salesOrderKey = 'kallah.ui.sales.tabs.v1';
  static const _dashboardQuickAccessKey = 'kallah.ui.dashboard.quick_access.v1';
  static const _dashboardQuickAccessStyleKey = 'kallah.ui.dashboard.quick_access_style.v1';

  String _dashboardScopedKey(String base, Map<String, Object?> params) {
    final branch = (params['branch_uid']?.toString() ?? '').trim();
    final user = (params['user_uid']?.toString() ?? '').trim();
    if (branch.isEmpty || user.isEmpty) {
      throw StateError(
        'Dashboard preferences require an active branch and user identity.',
      );
    }
    final safeBranch = branch.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeUser = user.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return base + '.' + safeBranch + '.' + safeUser;
  }

  // Read contract: future SQLite data source-உம் இதே result shape தர வேண்டும்.
  Future<Object?> read(
    String resource, {
    Map<String, Object?> params = const {},
  }) async {
    switch (resource) {
      case 'modules':
        final db = _database;
        // Unactivated preview/widget tests keep the bundled JSON catalogue.
        if (db == null) return _json.readFolder(_moduleFolder);
        // Once activated, SQLite is the sole source of names/order/icons/
        // visibility. An empty table is NOT replaced with JSON menu items.
        final rows = await db.readSystemModules();
        return <Map<String, dynamic>>[
          for (final row in rows)
            <String, dynamic>{
              'id': row['module_key'],
              'title': row['title'],
              'group': row['group_key'],
              'icon': row['icon_key'],
              'order': row['display_order'],
              'status': row['enabled'] == 1 ? 'enable' : 'disable',
            },
        ];
      case 'plan.current':
      case 'plan.import_limits':
        final db = _database;
        return db == null ? null : db.readSystemPlan(resource);
      case 'features':
        final db = _database;
        return db == null
            ? <Map<String, Object?>>[]
            : db.readSystemFeatures();
      case 'branch.roster':
      case 'branch.devices':
      case 'branch.users':
        final db = _database;
        final roster = db == null ? null : await db.readSystemRoster();
        final rawDevices = roster?['devices'];
        final devices = <Map<String, Object?>>[
          if (rawDevices is List)
            for (final row in rawDevices)
              if (row is Map)
                <String, Object?>{
                  // Device ID stays internal. UI uses the Admin device label.
                  'label': row['label'],
                  'platform': row['platform'],
                  'status': row['status'],
                  'assigned_user': row['assigned_user_name'],
                  'assigned_role': row['assigned_role_code'],
                },
        ];
        final rawUsers = roster?['users'];
        final users = rawUsers is List
            ? rawUsers
            : <Map<String, Object?>>[];
        if (resource == 'branch.devices') return devices;
        if (resource == 'branch.users') return users;
        return <String, Object?>{
          'devices': devices,
          'users': users,
        };
      case 'business':
        final db = _database;
        if (db != null) {
          final name = await db.readSystemBusinessName();
          if (name != null && name.trim().isNotEmpty) {
            return <String, dynamic>{'name': name};
          }
        }
        return _json.readObject(_businessAsset);
      case 'dashboard':
        return _json.readObject(_dashboardAsset);
      case 'ui.theme':
        return _prefs.getString(_themeKey);
      case 'ui.menu_style':
        return _prefs.getString(_menuStyleKey);
      case 'ui.inventory.tabs':
        final stored = await _prefs.getString(_inventoryOrderKey);
        if (stored == null) return null;
        final parsed = jsonDecode(stored);
        if (parsed is! List || !parsed.every((id) => id is String)) {
          throw const FormatException('Invalid Inventory tab order');
        }
        return List<String>.from(parsed);
      case 'ui.sales.tabs':
        final stored = await _prefs.getString(_salesOrderKey);
        if (stored == null) return null;
        final parsed = jsonDecode(stored);
        if (parsed is! List || !parsed.every((id) => id is String)) {
          throw const FormatException('Invalid Sales tab order');
        }
        return List<String>.from(parsed);
      case 'ui.shortcuts':
        final saved = await _prefs.getString(_shortcutsKey);
        if (saved == null) return null;
        final decoded = jsonDecode(saved);
        if (decoded is! List || !decoded.every((item) => item is String)) {
          throw const FormatException('Invalid saved shortcut list');
        }
        return List<String>.from(decoded);
      case 'ui.dashboard.quick_access':
        final saved = await _prefs.getString(
          _dashboardScopedKey(_dashboardQuickAccessKey, params),
        );
        if (saved == null) return null;
        final decoded = jsonDecode(saved);
        if (decoded is! List || !decoded.every((item) => item is String)) {
          throw const FormatException('Invalid Dashboard shortcut list');
        }
        return List<String>.from(decoded);
      case 'ui.dashboard.quick_access_style':
        return _prefs.getString(
          _dashboardScopedKey(_dashboardQuickAccessStyleKey, params),
        );
      default:
        throw UnsupportedError('Unknown resource: $resource');
    }
  }

  // Bundled JSON read-only. UI preferences மட்டும் இப்போது எழுத முடியும்.
  // Sales/Purchase update-ஐ fake-success செய்ய மாட்டோம்.
  Future<void> write(
    String resource, {
    required Object? data,
    String action = 'save',
    Map<String, Object?> params = const {},
  }) async {
    switch (resource) {
      case 'ui.theme':
        if (data is! String) {
          throw ArgumentError.value(data, 'data', 'Theme string expected');
        }
        await _prefs.setString(_themeKey, data);
        return;
      case 'ui.menu_style':
        if (data is! String || data.trim().isEmpty) {
          throw ArgumentError.value(data, 'data', 'Menu style ID expected');
        }
        await _prefs.setString(_menuStyleKey, data);
        return;
      case 'ui.inventory.tabs':
        const expected = {
          'overview', 'products', 'categories', 'balance',
          'count', 'ledger', 'alerts',
        };
        if (data is! List<String> || data.toSet().length != 7 ||
            !data.toSet().containsAll(expected)) {
          throw ArgumentError.value(data, 'data',
              'Expected all seven unique Inventory tab IDs');
        }
        await _prefs.setString(_inventoryOrderKey, jsonEncode(data));
        return;
      case 'ui.sales.tabs':
        const expected = {
          'overview', 'billing', 'quotation', 'hold',
          'history', 'payments', 'import',
        };
        if (data is! List<String> || data.toSet().length != 7 ||
            !data.toSet().containsAll(expected)) {
          throw ArgumentError.value(data, 'data',
              'Expected seven unique Sales tab IDs');
        }
        await _prefs.setString(_salesOrderKey, jsonEncode(data));
        return;
      case 'ui.shortcuts':
        if (data is! List<String>) {
          throw ArgumentError.value(data, 'data', 'Shortcut list expected');
        }
        await _prefs.setString(_shortcutsKey, jsonEncode(data));
        return;
      case 'ui.dashboard.quick_access':
        if (data is! List<String> ||
            data.length > 12 ||
            data.toSet().length != data.length ||
            data.any((id) => id.trim().isEmpty)) {
          throw ArgumentError.value(
            data,
            'data',
            'Expected up to twelve unique Dashboard shortcut IDs',
          );
        }
        await _prefs.setString(
          _dashboardScopedKey(_dashboardQuickAccessKey, params),
          jsonEncode(data),
        );
        return;
      case 'ui.dashboard.quick_access_style':
        if (data is! String ||
            !const {'grid', 'large_cards', 'compact'}.contains(data)) {
          throw ArgumentError.value(data, 'data', 'Unknown Dashboard layout style');
        }
        await _prefs.setString(
          _dashboardScopedKey(_dashboardQuickAccessStyleKey, params),
          data,
        );
        return;
      default:
        throw UnsupportedError(
          'Write not configured for $resource ($action). '
          'Bundled JSON cannot be edited at runtime.',
        );
    }
  }
}
