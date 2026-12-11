import '../regional_name_service.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:shared_preferences/shared_preferences.dart';

import '../../database/app_database.dart';
import '../../config/app_environment.dart';
import '../feature_json_store.dart';
import '../image_process/image_process_engine.dart';
import '../sync/sync_policy.dart';
import 'print_engine.dart';
import 'printer_device_discovery.dart';
import 'printer_models.dart';
import 'printer_service.dart';

/// Device-local billing printer preferences persisted on this POS terminal.
class BillPrinterSettings {
  const BillPrinterSettings({
    this.autoPrintOnSave = false,
    this.activeLayout = PrinterLayout.thermal80,
    this.profiles = const {},
  });

  final bool autoPrintOnSave;
  final PrinterLayout activeLayout;
  final Map<PrinterLayout, PrinterProfile> profiles;

  PrinterProfile? get activeProfile => profiles[activeLayout];

  String get activePrinterSummary {
    final p = activeProfile;
    if (p == null) return 'System Print Dialog · ${activeLayout.title}';
    return '${p.name} · ${activeLayout.title}';
  }

  BillPrinterSettings copyWith({
    bool? autoPrintOnSave,
    PrinterLayout? activeLayout,
    Map<PrinterLayout, PrinterProfile>? profiles,
  }) => BillPrinterSettings(
    autoPrintOnSave: autoPrintOnSave ?? this.autoPrintOnSave,
    activeLayout: activeLayout ?? this.activeLayout,
    profiles: profiles ?? this.profiles,
  );
}

class BillBusinessHeader {
  const BillBusinessHeader({
    required this.businessName,
    this.subtitle,
    this.footerNote,
    this.currencySymbol = '₹',
    this.branding,
  });

  final String businessName;
  final String? subtitle;
  final String? footerNote;
  final String currencySymbol;
  final ReceiptBranding? branding;
}

class BillPrintRequest {
  const BillPrintRequest({
    required this.billCode,
    required this.paymentModeLabel,
    required this.timestampMs,
    required this.items,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.taxPaise,
    required this.totalPaise,
    this.customerName,
  });

  final String billCode;
  final String paymentModeLabel;
  final int timestampMs;
  final List<ReceiptLineItem> items;
  final int subtotalPaise;
  final int discountPaise;
  final int taxPaise;
  final int totalPaise;
  final String? customerName;
}

class BillPrintOutcome {
  const BillPrintOutcome({
    required this.submitted,
    required this.printerName,
    this.error,
  });

  final bool submitted;
  final String printerName;
  final String? error;
}

/// Manages device-local bill printer setup, auto-print toggle, business-branded
/// receipt/invoice rendering, and direct submission on Cash / UPI / Credit save.
abstract final class BillPrinterConfig {
  static const _prefsKey = 'kallah.pos.bill_printer.config.v1';

  static Future<BillPrinterSettings> load({AppDatabase? database}) async {
    bool autoPrint = false;
    PrinterLayout activeLayout = PrinterLayout.thermal80;
    final profiles = <PrinterLayout, PrinterProfile>{};

    // 1. Read any profiles saved in Administration -> Printer Setup (device-local).
    if (database != null && database.deviceId != null) {
      try {
        final db = await database.open();
        final rows = await db.query(
          'app_settings',
          columns: ['value_json'],
          where:
              "scope_type='APP' AND scope_uid=? AND setting_key='device.printer.layouts' "
              'AND deleted_at_ms IS NULL',
          whereArgs: ['device:${database.deviceId}'],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final decoded = jsonDecode('${rows.single['value_json']}');
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              if (entry.value is! Map) continue;
              try {
                final p = PrinterProfile.fromJson(
                  Map<String, dynamic>.from(entry.value as Map),
                );
                profiles[p.layout] = p;
              } catch (_) {}
            }
          }
        }
      } catch (_) {}
    }

    // 2. Overlay device-local billing preferences (auto-print toggle, layout, profiles).
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          if (decoded['auto_print'] is bool) {
            autoPrint = decoded['auto_print'] as bool;
          }
          final layoutRaw = decoded['active_layout']?.toString();
          if (layoutRaw != null) {
            for (final l in PrinterLayout.values) {
              if (l.name == layoutRaw) {
                activeLayout = l;
                break;
              }
            }
          }
          final savedProfiles = decoded['profiles'];
          if (savedProfiles is Map) {
            for (final entry in savedProfiles.entries) {
              if (entry.value is! Map) continue;
              try {
                final p = PrinterProfile.fromJson(
                  Map<String, dynamic>.from(entry.value as Map),
                );
                profiles[p.layout] = p;
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {}

    return BillPrinterSettings(
      autoPrintOnSave: autoPrint,
      activeLayout: activeLayout,
      profiles: profiles,
    );
  }

  static Future<void> save(BillPrinterSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'auto_print': settings.autoPrintOnSave,
        'active_layout': settings.activeLayout.name,
        'profiles': {
          for (final entry in settings.profiles.entries)
            entry.key.name: entry.value.toJson(),
        },
      });
      await prefs.setString(_prefsKey, payload);
    } catch (_) {}
  }

  static Future<BillPrinterSettings> saveProfile(
    PrinterLayout layout,
    PrinterProfile? profile, {
    AppDatabase? database,
  }) async {
    final current = await load(database: database);
    final nextProfiles = Map<PrinterLayout, PrinterProfile>.of(
      current.profiles,
    );
    if (profile == null) {
      nextProfiles.remove(layout);
    } else {
      profile.validate();
      nextProfiles[layout] = profile;
    }
    final updated = current.copyWith(
      activeLayout: layout,
      profiles: nextProfiles,
    );
    await save(updated);
    return updated;
  }

  static Future<BillPrinterSettings> setAutoPrint(
    bool enabled, {
    PrinterLayout? activeLayout,
    PrinterProfile? activeProfile,
    AppDatabase? database,
  }) async {
    final current = await load(database: database);
    final nextProfiles = Map<PrinterLayout, PrinterProfile>.of(
      current.profiles,
    );
    final layout = activeLayout ?? current.activeLayout;
    if (activeProfile != null) {
      activeProfile.validate();
      nextProfiles[layout] = activeProfile;
    }
    final updated = current.copyWith(
      autoPrintOnSave: enabled,
      activeLayout: layout,
      profiles: nextProfiles,
    );
    await save(updated);
    return updated;
  }

  static const receiptTemplateKey = 'admin.business.receipt_template';

  static String receiptLogoPrefix(AppDatabase database) =>
      'receipt-${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([AppEnvironment.buildEnvironment.name, database.tenantUid, database.branchUid])))}-';

  static Future<Map<String, Object?>> readReceiptTemplate(
    AppDatabase database,
  ) async {
    final db = await database.open();
    for (final key in [receiptTemplateKey, 'receipt.template']) {
      final rows = await db.query(
        'app_settings',
        columns: ['value_json'],
        where: "scope_type='BRANCH' AND scope_uid=? AND setting_key=? AND deleted_at_ms IS NULL",
        whereArgs: [database.branchUid, key],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final decoded = jsonDecode(rows.single['value_json'] as String);
        if (decoded is! Map) {
          throw const FormatException('Invalid branch receipt settings.');
        }
        return Map<String, Object?>.from(decoded);
      }
    }
    return {};
  }

  /// A logo is a versioned media reference, never a device file path or URL.
  static Future<Uint8List?> loadReceiptLogo(
    AppDatabase database,
    ReceiptBranding brand,
  ) async {
    if (brand.logoUid == null) return null;
    if (!brand.logoUid!.startsWith(receiptLogoPrefix(database))) {
      throw const FormatException('Receipt logo belongs to another branch.');
    }
    try {
      final image = await ImageProcessEngine.instance.resolveExisting(
        entityKind: 'branch',
        entityUid: brand.logoUid!,
      );
      if (image == null) return null;
      final bytes = await File(image.originalPath).readAsBytes();
      if (KallahCrypto.sha256Hex(bytes) != brand.logoSha256) return null;
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 512);
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          return png?.buffer.asUint8List();
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on Exception {
      // Missing, incomplete or undecodable media keeps the prior full design.
      return null;
    }
  }

  static String receiptFontPrefix(AppDatabase database) =>
      'font-${receiptLogoPrefix(database)}';

  static Future<Uint8List?> loadReceiptFont(
    AppDatabase database,
    ReceiptBranding brand,
  ) async {
    if (brand.customFontUid == null) return null;
    if (!brand.customFontUid!.startsWith(receiptFontPrefix(database))) {
      throw const FormatException('Receipt font belongs to another branch.');
    }
    try {
      final media = await ImageProcessEngine.instance.resolveExisting(
        entityKind: 'receipt_font',
        entityUid: brand.customFontUid!,
      );
      if (media == null) return null;
      final file = File(media.originalPath);
      if (await file.length() > ReceiptFont.maxBytes) return null;
      final bytes = await file.readAsBytes();
      if (KallahCrypto.sha256Hex(bytes) != brand.customFontSha256) return null;
      ReceiptFont.validateBytes(bytes, requiredGlyph: ReceiptFont.forLanguage(brand.language).scriptGlyph);
      return bytes;
    } on Exception {
      return null;
    }
  }

  static Future<ReceiptBranding?> resolveReceiptBranding(
    AppDatabase database,
  ) async {
    final raw = await readReceiptTemplate(database);
    if (raw['branding'] == null) return null;
    final requested = ReceiptBranding.fromTemplate(raw);
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = 'kallah.receipt.complete.${receiptLogoPrefix(database)}';
    final logo = await loadReceiptLogo(database, requested);
    final font = await loadReceiptFont(database, requested);
    if ((requested.logoUid == null || logo != null) &&
        (requested.customFontUid == null || font != null)) {
      await prefs.setString(cacheKey, jsonEncode(raw));
      return requested.withLogoBytes(logo).withFontBytes(font);
    }
    // Keep the complete previous design while its replacement media is pending.
    final cached = prefs.getString(cacheKey);
    if (cached == null) return null;
    final previous = ReceiptBranding.fromTemplate(
      Map<String, Object?>.from(jsonDecode(cached) as Map),
    );
    final oldLogo = await loadReceiptLogo(database, previous);
    final oldFont = await loadReceiptFont(database, previous);
    if (previous.logoUid != null && oldLogo == null) return null;
    if (previous.customFontUid != null && oldFont == null) return null;
    return previous.withLogoBytes(oldLogo).withFontBytes(oldFont);
  }

  /// Every print/reprint resolves the current branch template from SQLite.
  static Future<BillBusinessHeader> resolveBusinessHeader(
    AppDatabase database, {
    String? fallbackBranchName,
    String? fallbackBranchCode,
  }) async {
    final db = await database.open();
    final bizName = (await database.readSystemBusinessName())?.trim();
    final branches = await db.query(
      'org_branches',
      columns: ['name'],
      where: 'branch_uid=? AND tenant_uid=? AND is_active=1',
      whereArgs: [database.branchUid, database.tenantUid],
      limit: 1,
    );
    final branchName = branches.isEmpty
        ? fallbackBranchName
        : branches.single['name'] as String?;
    final name = (bizName?.isNotEmpty ?? false)
        ? bizName!
        : (branchName?.isNotEmpty ?? false)
        ? branchName!
        : 'My Business';
    final template = await readReceiptTemplate(database);
    var branding = await resolveReceiptBranding(database);
    if (branding == null && template['branding'] == null && template['name_display_mode'] != null) {
      branding = ReceiptBranding(design: ReceiptDesign.classicClean, businessName: name,
        subtitle: template['header_note'] as String? ?? '', footer: template['footer_note'] as String? ?? 'Thank You!',
        language: RegionalLanguage.parse(template['regional_language'] as String? ?? 'ta'),
        nameMode: NameDisplayMode.values.byName(template['name_display_mode'] as String));
    }
    var currency = '₹';
    for (final key in ['admin.business.tax_defaults', 'tax.defaults']) {
      final rows = await db.query(
        'app_settings',
        columns: ['value_json'],
        where: "scope_type='BRANCH' AND scope_uid=? AND setting_key=? AND deleted_at_ms IS NULL",
        whereArgs: [database.branchUid, key],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final decoded = jsonDecode(rows.single['value_json'] as String);
        if (decoded is Map && decoded['currency_symbol'] is String)
          currency = decoded['currency_symbol'];
        break;
      }
    }
    final waitingForAssets = template['branding'] != null && branding == null;
    final note = waitingForAssets
        ? ''
        : (template['header_note'] as String? ?? '').trim();
    return BillBusinessHeader(
      businessName: branding?.businessName ?? name,
      subtitle:
          branding?.subtitle ??
          [
            if (branchName != null && branchName != name) branchName,
            if (note.isNotEmpty) note,
          ].join(' · '),
      footerNote:
          branding?.footer ??
          (waitingForAssets
              ? 'Thank You!'
              : template['footer_note'] as String? ??
                    'Thank you! Visit again.'),
      currencySymbol: currency,
      branding: branding,
    );
  }

  static String _formatMoney(int paise, String symbol) {
    final neg = paise < 0;
    final abs = paise.abs();
    final formatted =
        '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
    return neg ? '-$symbol$formatted' : '$symbol$formatted';
  }

  static String _formatTimestamp(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(
      ms > 0 ? ms : DateTime.now().millisecondsSinceEpoch,
    );
    String pad2(int n) => n.toString().padLeft(2, '0');
    return '${pad2(dt.day)}-${pad2(dt.month)}-${dt.year} '
        '${pad2(dt.hour)}:${pad2(dt.minute)}';
  }

  static Future<Uint8List> buildBillPdf({
    required PrinterLayout layout,
    required BillBusinessHeader header,
    required BillPrintRequest request,
  }) {
    final sym = header.currencySymbol;
    final dateText = _formatTimestamp(request.timestampMs);
    final subtotalText = _formatMoney(request.subtotalPaise, sym);
    final discountText = request.discountPaise > 0
        ? '-${_formatMoney(request.discountPaise, sym)}'
        : null;
    final taxText = request.taxPaise > 0
        ? _formatMoney(request.taxPaise, sym)
        : '';
    final grandTotalText = _formatMoney(request.totalPaise, sym);

    if (layout.isThermal) {
      return PrintEngine.receiptPdf(
        shopName: header.businessName,
        branding: header.branding,
        subtitle: header.subtitle,
        invoiceNo: request.billCode,
        dateTimeText: dateText,
        customerName: request.customerName,
        paymentMode: request.paymentModeLabel,
        items: request.items,
        subtotalText: subtotalText,
        discountText: discountText,
        taxText: taxText,
        grandTotalText: grandTotalText,
        footerNote: header.footerNote,
        preset: layout.legacyPreset ?? PrintPaperPreset.thermal80,
        customFormat: layout == PrinterLayout.thermal102 ? layout.format : null,
      );
    }

    return PrintEngine.colorInvoicePdf(
      branding: header.branding,
      shopName: header.businessName,
      subtitle: header.subtitle,
      invoiceNo: request.billCode,
      dateTimeText: dateText,
      customerName: (request.customerName ?? '').trim().isNotEmpty
          ? request.customerName!.trim()
          : 'Walk-in Customer',
      paymentMode: request.paymentModeLabel,
      items: request.items,
      subtotalText: subtotalText,
      discountText: discountText,
      taxText: taxText,
      grandTotalText: grandTotalText,
      footerNote: header.footerNote,
      badgeLabel: 'INVOICE',
      includeColorCalibrationBar: false,
      preset: layout.legacyPreset ?? PrintPaperPreset.a4Color,
    );
  }

  /// Prints a saved bill using the configured device-local printer profile.
  static Future<BillPrintOutcome> printBill({
    required AppDatabase database,
    required BillPrintRequest request,
    required OutputAuthorization authorize,
    String? fallbackBranchName,
    String? fallbackBranchCode,
  }) async {
    final settings = await load(database: database);
    final layout = settings.activeLayout;
    final installed = await PrinterDeviceDiscovery.installedPrinters();
    final profile = PrinterService.resolve(
      layout: layout,
      defaults: settings.profiles,
      installed: installed,
    );
    try {
      final header = await resolveBusinessHeader(
        database,
        fallbackBranchName: fallbackBranchName,
        fallbackBranchCode: fallbackBranchCode,
      );
      final bytes = await buildBillPdf(
        layout: layout,
        header: header,
        request: request,
      );
      final safeBiz = header.businessName
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final jobPrefix = safeBiz.isEmpty ? 'Bill' : safeBiz;
      final ok = await PrinterService.submit(
        layout: layout,
        profile: profile,
        bytes: bytes,
        name: '${jobPrefix}_${request.billCode}',
        authorize: authorize,
      );
      return BillPrintOutcome(submitted: ok, printerName: profile.name);
    } catch (error) {
      return BillPrintOutcome(
        submitted: false,
        printerName: profile.name,
        error: error is StateError ? error.message.toString() : '$error',
      );
    }
  }

  /// Groups bill items marked with `autoPrint = true` by Print Category and
  /// prints + auto-cuts one separate counter slip per category.
  /// Items with `autoPrint = false` (default) are excluded.
  static Future<BillCategorySlipOutcome> printCategorySlips({
    required AppDatabase database,
    required String billCode,
    required String paymentModeLabel,
    required int timestampMs,
    required List<BillSlipItem> items,
    required OutputAuthorization authorize,
    String? customerName,
    String? fallbackBranchName,
    String? fallbackBranchCode,
  }) async {
    if (items.isEmpty) {
      return const BillCategorySlipOutcome(slipsPrinted: 0, categories: []);
    }
    final config = await PrintCategoryStore.load(database);
    final grouped = <String, List<BillSlipItem>>{};
    for (final item in items) {
      final rule = config.ruleFor(item.itemUid);
      if (!rule.autoPrint) continue;
      final catId = rule.categoryId ??
          (config.categories.isNotEmpty ? config.categories.first.id : 'default');
      grouped.putIfAbsent(catId, () => <BillSlipItem>[]).add(item);
    }
    if (grouped.isEmpty) {
      return const BillCategorySlipOutcome(slipsPrinted: 0, categories: []);
    }

    final settings = await load(database: database);
    final layout = settings.activeLayout.isThermal
        ? settings.activeLayout
        : PrinterLayout.thermal80;
    final installed = await PrinterDeviceDiscovery.installedPrinters();
    final baseProfile = PrinterService.resolve(
      layout: layout,
      defaults: settings.profiles,
      installed: installed,
    );
    // Counter slips always auto-cut between print categories.
    final profile = baseProfile.copyWith(autoCut: true);

    final header = await resolveBusinessHeader(
      database,
      fallbackBranchName: fallbackBranchName,
      fallbackBranchCode: fallbackBranchCode,
    );
    final sym = header.currencySymbol;
    final dateText = _formatTimestamp(timestampMs);
    final printedNames = <String>[];

    try {
      for (final entry in grouped.entries) {
        final catName = config.categoryById(entry.key)?.name ?? entry.key;
        var catTotalPaise = 0;
        final receiptItems = <ReceiptLineItem>[];
        for (final item in entry.value) {
          catTotalPaise += item.amountPaise;
          receiptItems.add(
            ReceiptLineItem(
              name: item.name,
              regionalNamesSnapshot: item.regionalNamesSnapshot,
              qty: item.qty,
              rate: _formatMoney(item.ratePaise, sym),
              amount: _formatMoney(item.amountPaise, sym),
            ),
          );
        }
        final bytes = await PrintEngine.receiptPdf(
          shopName: catName,
          branding: header.branding,
          subtitle: header.businessName,
          invoiceNo: billCode,
          dateTimeText: dateText,
          customerName: customerName,
          paymentMode: paymentModeLabel,
          items: receiptItems,
          subtotalText: _formatMoney(catTotalPaise, sym),
          taxText: '',
          grandTotalText: _formatMoney(catTotalPaise, sym),
          footerNote: 'Counter Slip · $catName',
          preset: layout.legacyPreset ?? PrintPaperPreset.thermal80,
          customFormat: layout == PrinterLayout.thermal102
              ? layout.format
              : null,
        );
        final ok = await PrinterService.submit(
          layout: layout,
          profile: profile,
          bytes: bytes,
          name: 'Slip_${billCode}_${entry.key}',
          authorize: authorize,
        );
        if (ok) printedNames.add(catName);
      }
      return BillCategorySlipOutcome(
        slipsPrinted: printedNames.length,
        categories: printedNames,
      );
    } catch (error) {
      return BillCategorySlipOutcome(
        slipsPrinted: printedNames.length,
        categories: printedNames,
        error: error is StateError ? error.message.toString() : '$error',
      );
    }
  }
}

class BillSlipItem {
  const BillSlipItem({
    required this.itemUid,
    required this.name,
    required this.qty,
    required this.ratePaise,
    required this.amountPaise,
    this.regionalNamesSnapshot,
  });

  final String itemUid;
  final String name;
  final String qty;
  final int ratePaise;
  final int amountPaise;
  final String? regionalNamesSnapshot;
}

class BillCategorySlipOutcome {
  const BillCategorySlipOutcome({
    required this.slipsPrinted,
    required this.categories,
    this.error,
  });

  final int slipsPrinted;
  final List<String> categories;
  final String? error;
}
