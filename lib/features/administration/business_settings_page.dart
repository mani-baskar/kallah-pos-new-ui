import '../../core/common/regional_name_service.dart';
import 'package:flutter/material.dart';

import '../../activation/activation_service.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';
import 'printer_setup_page.dart';

/// Administration Business Settings submodule:
/// - Branch-scoped tax/GST, financial period, invoice numbering, receipt
///   template, and locale defaults (persisted to app_settings BRANCH scope)
/// - Device-local bill printer and barcode label printer settings (persisted
///   to app_settings APP scope with suppressPush: true)
/// - Validation and Restore Safe Defaults
class BusinessSettingsPage extends StatefulWidget {
  const BusinessSettingsPage({
    super.key,
    this.database,
    this.api,
    this.controller,
  });

  final AppDatabase? database;
  final ActivationService? api;
  final ControllingEngine? controller;

  @override
  State<BusinessSettingsPage> createState() => _BusinessSettingsPageState();
}

class _BusinessSettingsPageState extends State<BusinessSettingsPage> {
  Map<String, Object?>? _snapshot;
  AdminBusinessSettings _draft = const AdminBusinessSettings();
  bool _loading = false;
  bool _saving = false;
  String? _error;
  String? _message;

  final _gstCtrl = TextEditingController();
  final _currencyCodeCtrl = TextEditingController();
  final _currencySymbolCtrl = TextEditingController();
  final _fyLabelCtrl = TextEditingController();
  final _invPrefixCtrl = TextEditingController();
  final _rcptHeaderCtrl = TextEditingController();
  final _rcptFooterCtrl = TextEditingController();
  final _billPrinterNameCtrl = TextEditingController();
  final _barcodePrinterNameCtrl = TextEditingController();

  AdministrationService? get _service => widget.database == null
      ? null
      : AdministrationService(
          widget.database!,
          api: widget.api,
          controller: widget.controller,
        );

  @override
  void initState() {
    super.initState();
    if (_service?.isActivated == true) _load();
  }

  @override
  void dispose() {
    _gstCtrl.dispose();
    _currencyCodeCtrl.dispose();
    _currencySymbolCtrl.dispose();
    _fyLabelCtrl.dispose();
    _invPrefixCtrl.dispose();
    _rcptHeaderCtrl.dispose();
    _rcptFooterCtrl.dispose();
    _billPrinterNameCtrl.dispose();
    _barcodePrinterNameCtrl.dispose();
    super.dispose();
  }

  void _syncControllers(AdminBusinessSettings s) {
    _gstCtrl.text = s.defaultGstPercent.toStringAsFixed(
      s.defaultGstPercent == s.defaultGstPercent.roundToDouble() ? 0 : 2,
    );
    _currencyCodeCtrl.text = s.currencyCode;
    _currencySymbolCtrl.text = s.currencySymbol;
    _fyLabelCtrl.text = s.activeFyLabel;
    _invPrefixCtrl.text = s.invoicePrefix;
    _rcptHeaderCtrl.text = s.receiptHeaderNote;
    _rcptFooterCtrl.text = s.receiptFooterNote;
    _billPrinterNameCtrl.text = s.billPrinterName;
    _barcodePrinterNameCtrl.text = s.barcodePrinterName;
  }

  AdminBusinessSettings _collectDraft() => _draft.copyWith(
    defaultGstPercent:
        double.tryParse(_gstCtrl.text.trim()) ?? _draft.defaultGstPercent,
    currencyCode: _currencyCodeCtrl.text.trim().isEmpty
        ? _draft.currencyCode
        : _currencyCodeCtrl.text.trim().toUpperCase(),
    currencySymbol: _currencySymbolCtrl.text.trim().isEmpty
        ? _draft.currencySymbol
        : _currencySymbolCtrl.text.trim(),
    activeFyLabel: _fyLabelCtrl.text.trim(),
    invoicePrefix: _invPrefixCtrl.text.trim().toUpperCase(),
    receiptHeaderNote: _rcptHeaderCtrl.text,
    receiptFooterNote: _rcptFooterCtrl.text,
    billPrinterName: _billPrinterNameCtrl.text.trim(),
    barcodePrinterName: _barcodePrinterNameCtrl.text.trim(),
  );

  Future<void> _load() async {
    final service = _service;
    if (service == null || !service.isActivated) {
      if (mounted) setState(() => _snapshot = null);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final snap = await service.loadBusinessSettingsSnapshot();
      final settings =
          (snap['settings'] as AdminBusinessSettings?) ??
          const AdminBusinessSettings();
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _draft = settings;
        _syncControllers(settings);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _saveSection(String functionKey, String label) async {
    final service = _service;
    if (service == null) return;
    final next = _collectDraft();
    setState(() {
      _draft = next;
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      await service.saveBusinessSettings(next, functionKey: functionKey);
      if (!mounted) return;
      setState(() => _message = '$label saved and audited.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _restoreDefaults() async {
    final service = _service;
    if (service == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore Safe Branch Defaults'),
        content: const Text(
          'This resets GST/tax, financial year, invoice numbering, receipt '
          'template, and locale settings back to safe defaults. Device-local '
          'printer preferences are preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Restore Defaults'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      await service.restoreBusinessSettingsDefaults();
      await _load();
      if (mounted) {
        setState(() => _message = 'Safe branch defaults restored and audited.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snap = _snapshot;
    final activated = snap?['activated'] == true;
    final policy = snap?['policy'] as AdminPolicySnapshot?;

    if (!activated || snap == null || policy == null) {
      return ListView(
        key: const ValueKey('admin-business-settings-page'),
        padding: const EdgeInsets.all(18),
        children: [
          Text('Business Settings', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Activate this POS device to configure branch GST/tax defaults, '
            'financial year, invoice numbering, receipt layout, and local printers.',
          ),
          const SizedBox(height: 14),
          const Card(
            child: ListTile(
              leading: Icon(Icons.receipt_long_outlined),
              title: Text('Tax & invoice settings'),
              subtitle: Text('Branch GST defaults and invoice numbering'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.print_outlined),
              title: Text('Receipts & device-local printers'),
              subtitle: Text(
                'Receipt templates, bill printers and barcode printers',
              ),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.calendar_month_outlined),
              title: Text('Business period & defaults'),
              subtitle: Text('Financial year, currency and locale defaults'),
            ),
          ),
        ],
      );
    }

    final actor = policy.actor;
    final canEditBranch = actor.isManagerOrOwner;
    final validationIssues = _service!.validateBusinessSettings(
      _collectDraft(),
    );

    final accent = theme.colorScheme.primary;
    return Theme(
      data: theme.copyWith(
        cardTheme: CardThemeData(
          elevation: 2,
          margin: const EdgeInsets.symmetric(vertical: 6),
          color: Color.lerp(theme.colorScheme.surface, accent, 0.075),
          shadowColor: accent.withValues(alpha: 0.15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: accent.withValues(alpha: 0.26)),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: accent.withValues(alpha: 0.09),
          shape: StadiumBorder(side: BorderSide(color: accent.withValues(alpha: 0.34))),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: theme.colorScheme.surface.withValues(alpha: 0.8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent.withValues(alpha: 0.26)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent.withValues(alpha: 0.22)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent, width: 1.5),
          ),
        ),
      ),
      child: ListView(
        key: const ValueKey('admin-business-settings-page'),
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 104),
      children: [
        Row(
          children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(Icons.tune_rounded, color: accent, size: 25),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                'Business Settings',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (widget.database != null) Card(child: ListTile(
          leading: const Icon(Icons.translate), title: const Text('Names & regional language'),
          subtitle: const Text('Product, customer, category and supplier names; branch print language'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final settings = await RegionalNameService.settings(widget.database!);
            if (!context.mounted) return;
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RegionalNamesPage(
              service: RegionalNameService(widget.database!, controller: widget.controller),
              language: settings.language, mode: settings.mode, saveSettings: _service!.saveRegionalSettings)));
          },
        )),
        if (_loading) const LinearProgressIndicator(),
        if (_message != null) ...[
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: Text(_message!),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(
                Icons.error_outline,
                color: theme.colorScheme.onErrorContainer,
              ),
              title: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),

        // Read-only Branch Identity
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            leading: Container(
              width: 45, height: 48,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.storefront_outlined, color: accent, size: 26),
            ),
            title: Text(
              '${snap['tenant_name']} — ${snap['branch_name']} (${snap['branch_code']})',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: Text(
              'Business Type: ${snap['business_type'] ?? 'General'} · '
              'Identity is synced from Hosting (read-only on POS).',
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 1. Tax, GST & Currency Defaults
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.account_balance_outlined, color: accent, size: 24),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Tax, GST & Currency Defaults',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _draft.gstMode,
                  decoration: const InputDecoration(
                    labelText: 'GST Mode',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'GST_INCLUSIVE',
                      child: Text('GST Inclusive'),
                    ),
                    DropdownMenuItem(
                      value: 'GST_EXCLUSIVE',
                      child: Text('GST Exclusive'),
                    ),
                    DropdownMenuItem(
                      value: 'NO_TAX',
                      child: Text('No Tax / Exempt'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(
                        () => _draft = _draft.copyWith(gstMode: v),
                      );
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _gstCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Default GST %',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _currencyCodeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Currency',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _currencySymbolCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Symbol',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue: _draft.priceDecimals,
                        decoration: const InputDecoration(
                          labelText: 'Decimals',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('0')),
                          DropdownMenuItem(value: 1, child: Text('1')),
                          DropdownMenuItem(value: 2, child: Text('2')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(priceDecimals: v),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _draft.roundingMode,
                  decoration: const InputDecoration(
                    labelText: 'Rounding',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'NEAREST_RUPEE',
                      child: Text('Nearest Rupee'),
                    ),
                    DropdownMenuItem(
                      value: 'EXACT',
                      child: Text('Exact Decimal'),
                    ),
                    DropdownMenuItem(
                      value: 'UP',
                      child: Text('Round Up'),
                    ),
                    DropdownMenuItem(
                      value: 'DOWN',
                      child: Text('Round Down'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(
                        () => _draft = _draft.copyWith(roundingMode: v),
                      );
                    }
                  },
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (_saving || !canEditBranch)
                        ? null
                        : () => _saveSection(
                            AdminFunctionKeys.businessSettingsTaxDefaults,
                            'Tax & currency defaults',
                          ),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save Tax Defaults'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 2. Financial Period
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.calendar_month_outlined, color: accent, size: 24),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Financial Period',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue: _draft.fyStartMonth,
                        decoration: const InputDecoration(
                          labelText: 'FY Start Month',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('January')),
                          DropdownMenuItem(
                            value: 4,
                            child: Text('April (India)'),
                          ),
                          DropdownMenuItem(value: 7, child: Text('July')),
                          DropdownMenuItem(value: 10, child: Text('October')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(fyStartMonth: v),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _fyLabelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Active FY Label',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.lockClosedPeriods,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(lockClosedPeriods: v),
                  ),
                  title: const Text('Lock closed financial periods'),
                  subtitle: const Text(
                    'Prevent backdated edits into closed financial periods.',
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (_saving || !canEditBranch)
                        ? null
                        : () => _saveSection(
                            AdminFunctionKeys.businessSettingsFinancialPeriod,
                            'Financial period',
                          ),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save Financial Period'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 3. Invoice Numbering
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.receipt_long_outlined, color: accent, size: 24),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Invoice Numbering',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _invPrefixCtrl,
                        onChanged: (v) => setState(
                          () =>
                              _draft = _draft.copyWith(invoicePrefix: v.trim()),
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Prefix',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.invoiceSeparator,
                        decoration: const InputDecoration(
                          labelText: 'Separator',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '-',
                            child: Text('Hyphen (-)'),
                          ),
                          DropdownMenuItem(
                            value: '/',
                            child: Text('Slash (/)'),
                          ),
                          DropdownMenuItem(value: '', child: Text('None')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () =>
                                  _draft = _draft.copyWith(invoiceSeparator: v),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue: _draft.invoicePadWidth,
                        decoration: const InputDecoration(
                          labelText: 'Digit Width',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 4, child: Text('4 digits')),
                          DropdownMenuItem(value: 5, child: Text('5 digits')),
                          DropdownMenuItem(value: 6, child: Text('6 digits')),
                          DropdownMenuItem(value: 8, child: Text('8 digits')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () =>
                                  _draft = _draft.copyWith(invoicePadWidth: v),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.invoiceResetYearly,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(invoiceResetYearly: v),
                  ),
                  title: const Text(
                    'Reset invoice sequence every financial year',
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.preview_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'Sample Invoice No: ${_draft.invoicePreview}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: (_saving || !canEditBranch)
                      ? null
                      : () => _saveSection(
                          AdminFunctionKeys.businessSettingsInvoiceNumbering,
                          'Invoice numbering',
                        ),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save Invoice Numbering'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 4. Receipt Template
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.print_outlined, color: accent, size: 24),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Receipt Template',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: widget.database == null ? null : () async {
                    await Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Printer Setup')),
                        body: PrinterSetupPage(database: widget.database!,
                          api: widget.api, controller: widget.controller),
                      ),
                    ));
                    if (mounted) _load();
                  },
                  icon: const Icon(Icons.style_outlined),
                  label: const Text('Receipt designs & branch branding'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _draft.receiptLayout,
                  decoration: const InputDecoration(
                    labelText: 'Paper / Layout',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'THERMAL_80MM',
                      child: Text('Thermal 80mm'),
                    ),
                    DropdownMenuItem(
                      value: 'THERMAL_58MM',
                      child: Text('Thermal 58mm'),
                    ),
                    DropdownMenuItem(value: 'A4', child: Text('A4 Invoice')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(
                        () => _draft = _draft.copyWith(receiptLayout: v),
                      );
                    }
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.receiptShowLogo,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(receiptShowLogo: v),
                  ),
                  title: const Text('Show business logo on receipt'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.receiptShowGstin,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(receiptShowGstin: v),
                  ),
                  title: const Text('Show GSTIN / Tax number'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.receiptShowTaxBreakup,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(receiptShowTaxBreakup: v),
                  ),
                  title: const Text('Print CGST / SGST tax breakup'),
                ),
                TextField(
                  controller: _rcptHeaderCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Header Note (optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _rcptFooterCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Footer Message',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '${snap['tenant_name']}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (_rcptHeaderCtrl.text.trim().isNotEmpty)
                        Text(
                          _rcptHeaderCtrl.text.trim(),
                          style: const TextStyle(fontSize: 11),
                        ),
                      Text(
                        '${_draft.invoicePreview} · ${_draft.receiptLayout}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const Divider(),
                      Text(
                        _draft.receiptShowTaxBreakup
                            ? 'Tax Breakup: CGST + SGST (${_draft.defaultGstPercent.toStringAsFixed(0)}%)'
                            : 'Tax Breakup: Summary only',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _rcptFooterCtrl.text.trim().isEmpty
                            ? 'Thank you!'
                            : _rcptFooterCtrl.text.trim(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: (_saving || !canEditBranch)
                      ? null
                      : () => _saveSection(
                          AdminFunctionKeys.businessSettingsReceiptTemplate,
                          'Receipt template',
                        ),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save Receipt Template'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 5. Device-Local Bill Printer Setup
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Bill Printer Setup',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const Chip(
                      label: Text(
                        'Device-Local Only',
                        style: TextStyle(fontSize: 10),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.billPrinterType,
                        decoration: const InputDecoration(
                          labelText: 'Connection',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'NONE', child: Text('None')),
                          DropdownMenuItem(value: 'USB', child: Text('USB')),
                          DropdownMenuItem(
                            value: 'BLUETOOTH',
                            child: Text('Bluetooth'),
                          ),
                          DropdownMenuItem(
                            value: 'NETWORK',
                            child: Text('LAN / Wi-Fi'),
                          ),
                          DropdownMenuItem(
                            value: 'WINDOWS_SPOOLER',
                            child: Text('Windows Printer'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () =>
                                  _draft = _draft.copyWith(billPrinterType: v),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _billPrinterNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Printer Name / IP',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.billPaperWidth,
                        decoration: const InputDecoration(
                          labelText: 'Paper',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: '80mm', child: Text('80mm')),
                          DropdownMenuItem(value: '58mm', child: Text('58mm')),
                          DropdownMenuItem(value: 'A4', child: Text('A4')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(billPaperWidth: v),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue: _draft.billPrintCopies,
                        decoration: const InputDecoration(
                          labelText: 'Copies',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('1 copy')),
                          DropdownMenuItem(value: 2, child: Text('2 copies')),
                          DropdownMenuItem(value: 3, child: Text('3 copies')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () =>
                                  _draft = _draft.copyWith(billPrintCopies: v),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.billAutoPrint,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(billAutoPrint: v),
                  ),
                  title: const Text('Auto-print receipt after bill completion'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.billOpenCashDrawer,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(billOpenCashDrawer: v),
                  ),
                  title: const Text('Kick cash drawer on cash settlement'),
                ),
                FilledButton.icon(
                  onPressed: _saving
                      ? null
                      : () => _saveSection(
                          AdminFunctionKeys.businessSettingsPrinterSetup,
                          'Device-local bill printer',
                        ),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Save Bill Printer'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 6. Device-Local Barcode Label Printer Setup
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Barcode Label Printer Setup',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const Chip(
                      label: Text(
                        'Device-Local Only',
                        style: TextStyle(fontSize: 10),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.barcodePrinterType,
                        decoration: const InputDecoration(
                          labelText: 'Connection',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'NONE', child: Text('None')),
                          DropdownMenuItem(value: 'USB', child: Text('USB')),
                          DropdownMenuItem(
                            value: 'BLUETOOTH',
                            child: Text('Bluetooth'),
                          ),
                          DropdownMenuItem(
                            value: 'NETWORK',
                            child: Text('LAN / Wi-Fi'),
                          ),
                          DropdownMenuItem(
                            value: 'WINDOWS_SPOOLER',
                            child: Text('Windows Printer'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(
                                barcodePrinterType: v,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _barcodePrinterNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Label Printer Name / IP',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.barcodeLabelSize,
                        decoration: const InputDecoration(
                          labelText: 'Label Size',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '50x25mm',
                            child: Text('50 x 25 mm'),
                          ),
                          DropdownMenuItem(
                            value: '38x25mm',
                            child: Text('38 x 25 mm'),
                          ),
                          DropdownMenuItem(
                            value: '100x50mm',
                            child: Text('100 x 50 mm'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () =>
                                  _draft = _draft.copyWith(barcodeLabelSize: v),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.barcodeShowPrice,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(barcodeShowPrice: v),
                  ),
                  title: const Text('Show MRP / Selling price on label'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _draft.barcodeShowShopName,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(barcodeShowShopName: v),
                  ),
                  title: const Text('Show shop name on label'),
                ),
                FilledButton.icon(
                  onPressed: _saving
                      ? null
                      : () => _saveSection(
                          AdminFunctionKeys.businessSettingsBarcodePrinterSetup,
                          'Device-local barcode printer',
                        ),
                  icon: const Icon(Icons.qr_code_2_outlined),
                  label: const Text('Save Barcode Printer'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 7. Locale, Validation & Restore Defaults
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Locale, Validation & Safe Defaults',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 200,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.timezoneName,
                        decoration: const InputDecoration(
                          labelText: 'Timezone',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'Asia/Kolkata',
                            child: Text('Asia/Kolkata (IST)'),
                          ),
                          DropdownMenuItem(
                            value: 'Asia/Dubai',
                            child: Text('Asia/Dubai'),
                          ),
                          DropdownMenuItem(
                            value: 'Asia/Singapore',
                            child: Text('Asia/Singapore'),
                          ),
                          DropdownMenuItem(value: 'UTC', child: Text('UTC')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(timezoneName: v),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.dateFormat,
                        decoration: const InputDecoration(
                          labelText: 'Date Format',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'DD/MM/YYYY',
                            child: Text('DD/MM/YYYY'),
                          ),
                          DropdownMenuItem(
                            value: 'YYYY-MM-DD',
                            child: Text('YYYY-MM-DD'),
                          ),
                          DropdownMenuItem(
                            value: 'MM/DD/YYYY',
                            child: Text('MM/DD/YYYY'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(dateFormat: v),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _draft.numberFormat,
                        decoration: const InputDecoration(
                          labelText: 'Number Format',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'INDIAN',
                            child: Text('Indian (1,00,000)'),
                          ),
                          DropdownMenuItem(
                            value: 'INTERNATIONAL',
                            child: Text('International (100,000)'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _draft = _draft.copyWith(numberFormat: v),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (validationIssues.isNotEmpty)
                  Text(
                    'Validation issues: ${validationIssues.join(' ')}',
                    style: TextStyle(color: theme.colorScheme.error),
                  )
                else
                  Text(
                    'All business settings pass validation.',
                    style: TextStyle(color: Colors.green[700], fontSize: 12),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: (_saving || !canEditBranch)
                          ? null
                          : () => _saveSection(
                              AdminFunctionKeys.businessSettingsValidation,
                              'Locale settings',
                            ),
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Save Locale Settings'),
                    ),
                    OutlinedButton.icon(
                      onPressed: (_saving || !canEditBranch)
                          ? null
                          : _restoreDefaults,
                      icon: const Icon(Icons.restore_outlined),
                      label: const Text('Restore Safe Defaults'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }
}
