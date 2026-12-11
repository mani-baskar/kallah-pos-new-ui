import 'dart:async';

import 'package:flutter/material.dart';

import '../../activation/activation_service.dart';
import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/sync/system_sync/system_sync_engine.dart';
import '../../core/database/app_database.dart';
import '../../ui_kit/ui_kit.dart';
import 'access_security_page.dart';
import 'backup_sync_page.dart';
import 'business_settings_page.dart';
import 'data_management_page.dart';
import 'license_devices_page.dart';
import 'overview_page.dart';
import 'printer_setup_page.dart';
import 'data_import_service.dart';
import 'system_maintenance_page.dart';

/// Administration sub-modules use UI Kit Template 04 only.
/// The global app menu, other modules and their layout preferences are unchanged.
class AdministrationPage extends StatefulWidget {
  const AdministrationPage({
    super.key,
    required this.database,
    this.api,
    this.controller,
    this.notices = const <SystemNotice>[],
    this.appVersion,
    this.onRequestRecovery,
    this.onInstallUpdate,
  });

  final AppDatabase database;
  final ActivationService? api;
  final ControllingEngine? controller;
  final List<SystemNotice> notices;
  final String? appVersion;
  final VoidCallback? onRequestRecovery;
  final Future<void> Function(SystemNotice notice)? onInstallUpdate;

  @override
  State<AdministrationPage> createState() => _AdministrationPageState();
}

class _AdministrationPageState extends State<AdministrationPage> {
  static const _sections = <UiItem<void>>[
    UiItem(
      id: 'overview',
      title: 'Overview',
      subtitle: 'Administration home and quick access',
      icon: Icons.dashboard_outlined,
    ),
    UiItem(
      id: 'data_management',
      title: 'Data Management',
      subtitle: 'Excel/CSV import, export and validation',
      icon: Icons.table_chart_outlined,
    ),
    UiItem(
      id: 'access_security',
      title: 'Access & Security',
      subtitle: 'Permissions, security and audit logs',
      icon: Icons.admin_panel_settings_outlined,
    ),
    UiItem(
      id: 'license_devices',
      title: 'License & Devices',
      subtitle: 'Subscription, activation and devices',
      icon: Icons.devices_outlined,
    ),
    UiItem(
      id: 'business_settings',
      title: 'Business Settings',
      subtitle: 'Tax, invoices and printing',
      icon: Icons.tune_outlined,
    ),
    UiItem(
      id: 'printer_setup',
      title: 'Printer Setup',
      subtitle: 'Device-local layout defaults and test printing',
      icon: Icons.print_outlined,
    ),
    UiItem(
      id: 'backup_sync',
      title: 'Backup & Sync',
      subtitle: 'Encrypted backups and sync monitoring',
      icon: Icons.backup_outlined,
    ),
    UiItem(
      id: 'system_maintenance',
      title: 'System & Maintenance',
      subtitle: 'Modules, updates and diagnostics',
      icon: Icons.build_outlined,
    ),
  ];

  static const _featureAliases = <String, List<String>>{
    'overview': ['overview'],
    'data_management': ['data_management', 'datamanagement'],
    'access_security': ['access_security', 'accesssecurity'],
    'license_devices': ['license_devices', 'licensedevices'],
    'business_settings': ['business_settings', 'businesssettings'],
    'backup_sync': ['backup_sync', 'backupsync'],
    'system_maintenance': ['system_maintenance', 'systemmaintenance'],
  };

  String _selectedId = 'overview';
  Set<String> _enabledSubmodules = <String>{};
  bool _permissionsLoaded = false;
  StreamSubscription<void>? _catalogSubscription;

  List<UiItem<void>> get _visibleSections => _sections
      .where((section) => _enabledSubmodules.contains(section.id))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _catalogSubscription = AppDataProvider.shared.catalogChanges.listen(
      (_) => _loadPermissions(),
    );
    _loadPermissions();
  }

  @override
  void dispose() {
    _catalogSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadPermissions() async {
    try {
      final enabled = Set<String>.from(
        await AppDataProvider.shared.readEnabledSubmodules(
          'administration',
          _featureAliases,
        ),
      );
      // Also match canonical 3-part `admin.<submodule>.open` keys from Hosting.
      final rawFeatures = await AppDataProvider.shared.read('features');
      var hasExplicitSubmoduleRows = false;
      var hasAnyEnabledAdminFeature = false;
      var hasAnyAdminFeature = false;
      var adminViewDenied = false;
      final subHasAnyEnabled = <String>{};
      if (rawFeatures is List) {
        String norm(String v) =>
            v.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
        for (final row in rawFeatures.whereType<Map>()) {
          final owner = norm(row['module_key']?.toString() ?? '');
          if (owner != 'administration' && owner != 'admin') continue;
          hasAnyAdminFeature = true;
          final flag = row['enabled'] == 1 || row['enabled'] == true;
          if (flag) hasAnyEnabledAdminFeature = true;
          final key = row['feature_key']?.toString() ?? '';
          final parts = key.split('.');
          final prefix = parts.isNotEmpty ? norm(parts[0]) : '';
          if (prefix != 'admin' && prefix != 'administration') continue;
          if (parts.length == 2 && norm(parts[1]) == 'view' && !flag) {
            adminViewDenied = true;
          }
          final isTwoPartSub = parts.length == 2 &&
              _featureAliases.values.any(
                (aliases) => aliases.any((a) => norm(a) == norm(parts[1])),
              );
          final isThreePartOpen =
              parts.length == 3 && norm(parts[2]) == 'open';
          if (isTwoPartSub || isThreePartOpen) {
            hasExplicitSubmoduleRows = true;
            if (flag) {
              final subTok = norm(parts[1]);
              for (final entry in _featureAliases.entries) {
                if (entry.value.any((a) => norm(a) == subTok)) {
                  enabled.add(entry.key);
                }
              }
            }
          } else if (parts.length >= 2 && flag) {
            final subTok = norm(parts[1]);
            for (final entry in _featureAliases.entries) {
              if (entry.value.any((a) => norm(a) == subTok)) {
                subHasAnyEnabled.add(entry.key);
              }
            }
          }
        }
      }
      if (enabled.isEmpty && !hasExplicitSubmoduleRows && !adminViewDenied) {
        final rawModules = await AppDataProvider.shared.read('modules');
        final adminModuleEnabled = rawModules is List &&
            rawModules.whereType<Map>().any(
              (m) =>
                  m['id'] == 'administration' && m['status'] == 'enable',
            );
        if (adminModuleEnabled &&
            (!hasAnyAdminFeature || hasAnyEnabledAdminFeature)) {
          if (subHasAnyEnabled.isNotEmpty) {
            enabled.addAll(subHasAnyEnabled);
            enabled.add('overview');
          } else {
            enabled.addAll(_featureAliases.keys);
          }
        }
      }
      // Reuse the existing business-settings printer function entitlement.
      if (enabled.contains('business_settings') && !adminViewDenied) {
        try {
          final policy = await AdministrationService(widget.database).loadPolicy();
          if (policy.isActivated &&
              policy.canUse(AdminFunctionKeys.businessSettingsPrinterSetup)) {
            enabled.add('printer_setup');
          }
        } catch (_) {
          // Deny Printer Setup without hiding unrelated Admin sections.
        }
      }
      if (!mounted) return;
      setState(() {
        _enabledSubmodules = Set<String>.unmodifiable(enabled);
        _permissionsLoaded = true;
        if (!_enabledSubmodules.contains(_selectedId)) {
          final visible = _visibleSections;
          _selectedId = visible.isEmpty ? '' : visible.first.id;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enabledSubmodules = <String>{};
        _permissionsLoaded = true;
        _selectedId = '';
      });
    }
  }

  void _selectSection(String id) {
    if (_visibleSections.any((section) => section.id == id) &&
        id != _selectedId) {
      setState(() => _selectedId = id);
    }
  }

  Widget _sectionPage(BuildContext context, UiItem<void> section) =>
      switch (section.id) {
        'overview' => OverviewPage(
          sections: _visibleSections
              .where((section) => section.id != 'overview')
              .toList(growable: false),
          onOpenSection: _selectSection,
          database: widget.database,
          controller: widget.controller,
          notices: widget.notices,
          appVersion: widget.appVersion,
        ),
        'data_management' => DataManagementPage(
          database: widget.database,
          controller: widget.controller,
        ),
        'access_security' => AccessSecurityPage(
          database: widget.database,
          api: widget.api,
          controller: widget.controller,
          onRequestRecovery: widget.onRequestRecovery,
        ),
        'license_devices' => LicenseDevicesPage(
          database: widget.database,
          api: widget.api,
          controller: widget.controller,
          notices: widget.notices,
          onRequestRecovery: widget.onRequestRecovery,
        ),
        'business_settings' => BusinessSettingsPage(
          database: widget.database,
          api: widget.api,
          controller: widget.controller,
        ),
        'printer_setup' => PrinterSetupPage(
          database: widget.database,
          api: widget.api,
          controller: widget.controller,
        ),
        'backup_sync' => BackupSyncPage(
          database: widget.database,
          api: widget.api,
          controller: widget.controller,
        ),
        'system_maintenance' => SystemMaintenancePage(
          database: widget.database,
          api: widget.api,
          controller: widget.controller,
          notices: widget.notices,
          appVersion: widget.appVersion,
          onInstallUpdate: widget.onInstallUpdate,
        ),
        _ => const SizedBox.shrink(),
      };

  @override
  Widget build(BuildContext context) {
    if (!_permissionsLoaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final visibleSections = _visibleSections;
    if (visibleSections.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        // Bounded module pages fill the space below the compact strip;
        // contentHeight is only a fallback for unbounded previews.
        final available = constraints.maxHeight.isFinite
            ? constraints.maxHeight - 56.0
            : 500.0;
        return UiSubModuleNavigation<void>(
          key: const ValueKey('admin-submodule-navigation'),
          items: visibleSections,
          style: UiSubModuleStyle.compactPills,
          reorderable: false, // Overview must always be first.
          selectedId: _selectedId,
          contentHeight: available > 0 ? available : 1.0,
          onChanged: (section) => _selectSection(section.id),
          pageBuilder: _sectionPage,
        );
      },
    );
  }
}
