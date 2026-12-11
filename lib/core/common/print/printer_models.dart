import '../regional_name_service.dart';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'print_engine.dart';

enum ReceiptDesign {
  classicClean('Classic Clean'),
  cafeCurve('Café Curve'),
  minimalRibbon('Minimal Ribbon'),
  chefFrame('Chef Frame');

  const ReceiptDesign(this.title);
  final String title;
}

enum ReceiptFont {
  roboto('Roboto', 'Roboto', false),
  openSans('Open Sans', 'OpenSans', false),
  lato('Lato', 'Lato', false),
  montserrat('Montserrat', 'Montserrat', false),
  notoSansTamil('Noto Sans Tamil', 'NotoSansTamil', true),
  notoSerifTamil('Noto Serif Tamil', 'NotoSerifTamil', true),
  notoSansDevanagari('Noto Sans Hindi / Marathi', 'NotoSansDevanagari', true),
  notoSansMalayalam('Noto Sans Malayalam', 'NotoSansMalayalam', true),
  notoSansTelugu('Noto Sans Telugu', 'NotoSansTelugu', true),
  notoSansKannada('Noto Sans Kannada', 'NotoSansKannada', true),
  notoSansBengali('Noto Sans Bengali', 'NotoSansBengali', true);

  const ReceiptFont(this.title, this.assetName, this.isRegional);
  final String title;
  final String assetName;
  final bool isRegional;
  String get assetPath => 'assets/receipt_fonts/$assetName.ttf';

  static ReceiptFont forLanguage(RegionalLanguage language) => values.firstWhere((font) => font.assetName == language.fontAsset);
  int? get scriptGlyph => switch(this) {
    notoSansTamil || notoSerifTamil => 0x0ba4,
    notoSansDevanagari => 0x0924, notoSansMalayalam => 0x0d24,
    notoSansTelugu => 0x0c24, notoSansKannada => 0x0ca4, notoSansBengali => 0x09a4,
    _ => null,
  };

  static const maxBytes = 5 * 1024 * 1024;

  /// Validate a standalone Unicode SFNT before native font loading or syncing.
  /// Collections, WOFF and legacy non-Unicode Tamil encodings are not accepted.
  static void validateBytes(Uint8List bytes, {bool requireTamil = false, int? requiredGlyph}) {
    void invalid() => throw const FormatException(
      'Choose a valid Unicode TTF/OTF font, up to 5 MB, with glyphs for the selected regional language.',
    );
    if (bytes.length < 12 || bytes.length > maxBytes) {
      invalid();
    }
    final data = ByteData.sublistView(bytes);
    final signature = data.getUint32(0);
    if (signature != 0x00010000 && signature != 0x4f54544f) {
      invalid();
    }
    final count = data.getUint16(4);
    if (count == 0 || count > 128 || 12 + count * 16 > bytes.length) {
      invalid();
    }
    final tables = <String, (int, int)>{};
    for (var i = 0; i < count; i++) {
      final base = 12 + i * 16;
      final name = String.fromCharCodes(bytes.sublist(base, base + 4));
      final offset = data.getUint32(base + 8);
      final length = data.getUint32(base + 12);
      if (offset + length > bytes.length || tables.containsKey(name)) {
        invalid();
      }
      tables[name] = (offset, length);
    }
    if (!['head', 'maxp', 'name', 'cmap'].every(tables.containsKey) ||
        !['glyf', 'CFF ', 'CFF2'].any(tables.containsKey)) {
      invalid();
    }
    final (cmap, length) = tables['cmap']!;
    if (length < 4) {
      invalid();
    }
    final subtables = data.getUint16(cmap + 2);
    if (4 + subtables * 8 > length) {
      invalid();
    }
    final unicode = <int>[];
    for (var i = 0; i < subtables; i++) {
      final record = cmap + 4 + i * 8;
      final platform = data.getUint16(record);
      final encoding = data.getUint16(record + 2);
      if (platform != 0 &&
          !(platform == 3 && (encoding == 1 || encoding == 10))) {
        continue;
      }
      final offset = data.getUint32(record + 4);
      if (offset + 2 > length) {
        invalid();
      }
      unicode.add(cmap + offset);
    }
    if (unicode.isEmpty) {
      invalid();
    }
    bool hasGlyph(int code) {
      for (final base in unicode) {
        final format = data.getUint16(base);
        if (format == 4) {
          if (base + 16 > cmap + length) {
            invalid();
          }
          final end = base + data.getUint16(base + 2);
          final segments = data.getUint16(base + 6) ~/ 2;
          if (segments == 0 ||
              end > cmap + length ||
              base + 16 + segments * 8 > end) {
            invalid();
          }
          final starts = base + 16 + segments * 2;
          final deltas = starts + segments * 2;
          final ranges = deltas + segments * 2;
          for (var i = 0; i < segments; i++) {
            final first = data.getUint16(starts + i * 2);
            final last = data.getUint16(base + 14 + i * 2);
            if (code < first || code > last) {
              continue;
            }
            final delta = data.getInt16(deltas + i * 2);
            final range = data.getUint16(ranges + i * 2);
            if (range == 0) {
              if (((code + delta) & 0xffff) != 0) {
                return true;
              }
            } else {
              final address = ranges + i * 2 + range + (code - first) * 2;
              if (address + 2 > end) {
                invalid();
              }
              final glyph = data.getUint16(address);
              if (glyph != 0 && ((glyph + delta) & 0xffff) != 0) {
                return true;
              }
            }
          }
        } else if (format == 12) {
          if (base + 16 > cmap + length) {
            invalid();
          }
          final end = base + data.getUint32(base + 4);
          final groups = data.getUint32(base + 12);
          if (end > cmap + length || base + 16 + groups * 12 > end) {
            invalid();
          }
          for (var i = 0; i < groups; i++) {
            final group = base + 16 + i * 12;
            final first = data.getUint32(group);
            final last = data.getUint32(group + 4);
            if (code >= first &&
                code <= last &&
                data.getUint32(group + 8) + code - first != 0) {
              return true;
            }
          }
        }
      }
      return false;
    }

    if (![0x41, 0x0ba4, 0x0924, 0x0d24, 0x0c24, 0x0ca4, 0x09a4].any(hasGlyph)) {
      invalid();
    }
    if (requiredGlyph != null && !hasGlyph(requiredGlyph)) invalid();
    if (requireTamil && ![0x0b85, 0x0ba4, 0x0bbf, 0x0bcd].every(hasGlyph)) {
      invalid();
    }
  }
}

/// Branch-shared print decoration. Printer addresses and paper stay device local.
class ReceiptBranding {
  const ReceiptBranding({
    required this.design,
    required this.businessName,
    this.subtitle = '',
    this.footer = 'Thank You!',
    this.logoUid,
    this.logoSha256,
    this.logoBytes,
    this.englishFont,
    this.regionalFont,
    this.customFontUid,
    this.customFontSha256,
    this.customFontName,
    this.customFontBytes,
    this.language = RegionalLanguage.tamil,
    this.nameMode = NameDisplayMode.english,
  });

  final RegionalLanguage language;
  final NameDisplayMode nameMode;
  final ReceiptDesign design;
  final String businessName;
  final String subtitle;
  final String footer;
  final String? logoUid;
  final String? logoSha256;
  final Uint8List? logoBytes;
  final ReceiptFont? englishFont;
  final ReceiptFont? regionalFont;
  final String? customFontUid;
  final String? customFontSha256;
  final String? customFontName;
  final Uint8List? customFontBytes;

  bool get hasTypography =>
      englishFont != null || regionalFont != null || customFontUid != null || nameMode != NameDisplayMode.english;

  void validate() {
    if ((englishFont?.isRegional ?? false) ||
        (regionalFont != null && !regionalFont!.isRegional) ||
        ((customFontUid == null) != (customFontSha256 == null)) ||
        (customFontUid != null &&
            (!RegExp(r'^[a-zA-Z0-9:_-]{1,256}$').hasMatch(customFontUid!) ||
                !RegExp(r'^[a-f0-9]{64}$').hasMatch(customFontSha256!) ||
                customFontName == null ||
                customFontName!.trim().isEmpty ||
                customFontName!.length > 120))) {
      throw const FormatException('Invalid branch receipt font settings.');
    }
    if (businessName.trim().isEmpty ||
        businessName.length > 140 ||
        subtitle.length > 160 ||
        footer.trim().isEmpty ||
        footer.length > 240 ||
        ((logoUid == null) != (logoSha256 == null)) ||
        (logoUid != null &&
            (logoUid!.length > 256 ||
                !RegExp(r'^[a-zA-Z0-9:_-]+$').hasMatch(logoUid!))) ||
        (logoSha256 != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(logoSha256!))) {
      throw const FormatException(
        'Enter a business name, valid logo and footer.',
      );
    }
  }

  Map<String, Object?> toTemplatePatch() => {
    'branding': {
      'version': 1,
      'design': design.name,
      'print_name': businessName.trim(),
      'logo_uid': logoUid,
      'logo_sha256': logoSha256,
      if (englishFont != null) 'english_font': englishFont!.name,
      if (regionalFont != null) 'regional_font': regionalFont!.name,
      'font_uid': customFontUid,
      'font_sha256': customFontSha256,
      'font_name': customFontName,
    },
    'regional_language': language.code,
    'name_display_mode': nameMode.name,
    'header_note': subtitle.trim(),
    'footer_note': footer.trim(),
    'show_logo': true,
  };

  factory ReceiptBranding.fromTemplate(Map<String, Object?> value) {
    final raw = value['branding'];
    if (raw is! Map || raw['version'] != 1) {
      throw const FormatException('Unsupported receipt design settings.');
    }
    final result = ReceiptBranding(
      language: RegionalLanguage.parse(value['regional_language'] as String? ?? 'ta'),
      nameMode: NameDisplayMode.values.byName(value['name_display_mode'] as String? ?? 'english'),
      design: ReceiptDesign.values.byName(raw['design'] as String),
      businessName: raw['print_name'] as String,
      subtitle: (value['header_note'] as String?) ?? '',
      footer: (value['footer_note'] as String?) ?? 'Thank You!',
      logoUid: value['show_logo'] == false ? null : raw['logo_uid'] as String?,
      logoSha256: value['show_logo'] == false
          ? null
          : raw['logo_sha256'] as String?,
      englishFont: raw['english_font'] == null
          ? null
          : ReceiptFont.values.byName(raw['english_font'] as String),
      regionalFont: raw['regional_font'] == null
          ? null
          : ReceiptFont.values.byName(raw['regional_font'] as String),
      customFontUid: raw['font_uid'] as String?,
      customFontSha256: raw['font_sha256'] as String?,
      customFontName: raw['font_name'] as String?,
    );
    result.validate();
    return result;
  }

  ReceiptBranding withLogoBytes(Uint8List? bytes) => ReceiptBranding(
    language: language, nameMode: nameMode,
    design: design,
    businessName: businessName,
    subtitle: subtitle,
    footer: footer,
    logoUid: logoUid,
    logoSha256: logoSha256,
    logoBytes: bytes,
    englishFont: englishFont,
    regionalFont: regionalFont,
    customFontUid: customFontUid,
    customFontSha256: customFontSha256,
    customFontName: customFontName,
    customFontBytes: customFontBytes,
  );

  ReceiptBranding withFontBytes(Uint8List? bytes) => ReceiptBranding(
    language: language, nameMode: nameMode,
    design: design,
    businessName: businessName,
    subtitle: subtitle,
    footer: footer,
    logoUid: logoUid,
    logoSha256: logoSha256,
    logoBytes: logoBytes,
    englishFont: englishFont,
    regionalFont: regionalFont,
    customFontUid: customFontUid,
    customFontSha256: customFontSha256,
    customFontName: customFontName,
    customFontBytes: bytes,
  );
}

enum PrinterLayout {
  thermal58, thermal80, thermal102, a4Color, a5Color;

  bool get isThermal => this == thermal58 || this == thermal80 || this == thermal102;
  String get title => switch (this) {
    thermal58 => 'Thermal 58mm',
    thermal80 => 'Thermal 80mm',
    thermal102 => 'Thermal 102mm (4-inch)',
    a4Color => 'A4 Color',
    a5Color => 'A5 Color',
  };
  PrintPaperPreset? get legacyPreset => switch (this) {
    thermal58 => PrintPaperPreset.thermal58,
    thermal80 => PrintPaperPreset.thermal80,
    thermal102 => null,
    a4Color => PrintPaperPreset.a4Color,
    a5Color => PrintPaperPreset.a5Color,
  };
  PdfPageFormat get format => legacyPreset?.pageFormat ??
      const PdfPageFormat(102 * PdfPageFormat.mm, double.infinity,
          marginAll: 4 * PdfPageFormat.mm);

  // Typical 203 dpi printable widths; confirm with actual printer specifications.
  int get defaultDots => switch (this) {
    thermal58 => 384, thermal80 => 576, thermal102 => 832,
    _ => throw StateError('Sheet paper has no ESC/POS dot width'),
  };
  bool matches(DiscoveredPrinter device) => isThermal
      ? device.category == PrinterCategory.thermal
      : device.category == PrinterCategory.colorOrStandard;
}

enum PrinterTransport {
  systemDialog,
  systemQueue,
  escposNetwork,
  escposUsb,
  escposBluetooth,
}

class PrinterProfile {
  const PrinterProfile({
    required this.layout, required this.transport, required this.name,
    this.endpoint = '', this.port = 9100, this.printableDots,
    this.autoCut = true,
  });
  final PrinterLayout layout;
  final PrinterTransport transport;
  final String name;
  final String endpoint;
  final int port;
  final int? printableDots;
  final bool autoCut;
  int get dots => printableDots ?? layout.defaultDots;

  PrinterProfile copyWith({bool? autoCut, int? printableDots}) => PrinterProfile(
    layout: layout,
    transport: transport,
    name: name,
    endpoint: endpoint,
    port: port,
    printableDots: printableDots ?? this.printableDots,
    autoCut: autoCut ?? this.autoCut,
  );

  factory PrinterProfile.dialog(PrinterLayout layout) => PrinterProfile(
      layout: layout, transport: PrinterTransport.systemDialog,
      name: 'System Print Dialog');

  factory PrinterProfile.queue(PrinterLayout layout, DiscoveredPrinter device) {
    if (!layout.matches(device)) throw ArgumentError('Printer layout mismatch');
    return PrinterProfile(layout: layout, transport: PrinterTransport.systemQueue,
        name: device.name, endpoint: device.url);
  }

  factory PrinterProfile.usb({
    required PrinterLayout layout,
    required String name,
    required String endpoint,
    int? printableDots,
    bool autoCut = true,
  }) => PrinterProfile(
    layout: layout,
    transport: PrinterTransport.escposUsb,
    name: name,
    endpoint: endpoint.trim().toLowerCase(),
    printableDots: printableDots ?? (layout.isThermal ? layout.defaultDots : null),
    autoCut: autoCut,
  );

  factory PrinterProfile.bluetooth({
    required PrinterLayout layout,
    required String name,
    required String address,
    int? printableDots,
    bool autoCut = true,
  }) => PrinterProfile(
    layout: layout,
    transport: PrinterTransport.escposBluetooth,
    name: name,
    endpoint: address.trim().toUpperCase(),
    printableDots: printableDots ?? (layout.isThermal ? layout.defaultDots : null),
    autoCut: autoCut,
  );

  static bool isUsbEndpoint(String value) =>
      RegExp(r'^[0-9a-fA-F]{4}:[0-9a-fA-F]{4}$').hasMatch(value.trim());

  static bool isBluetoothMac(String value) =>
      RegExp(r'^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$').hasMatch(value.trim());

  static bool isPrivateIpv4(String address) {
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final n = parts.map(int.tryParse).toList();
    if (n.any((v) => v == null || v < 0 || v > 255)) return false;
    final a = n[0]!, b = n[1]!;
    return a == 10 || (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) || (a == 169 && b == 254);
  }

  void validate() {
    if (name.trim().isEmpty || name.length > 160 || endpoint.length > 1024) {
      throw ArgumentError('Invalid printer identity');
    }
    if (transport == PrinterTransport.systemQueue && endpoint.isEmpty) {
      throw ArgumentError('Select an installed printer');
    }
    if (transport == PrinterTransport.escposNetwork &&
        (!layout.isThermal || !isPrivateIpv4(endpoint) ||
        port < 1 || port > 65535 || dots < 128 || dots > 1024 || dots % 8 != 0)) {
      throw ArgumentError('Enter a local IPv4 ESC/POS printer and valid dot width');
    }
    if (transport == PrinterTransport.escposUsb &&
        (!layout.isThermal || !isUsbEndpoint(endpoint) ||
        dots < 128 || dots > 1024 || dots % 8 != 0)) {
      throw ArgumentError('Select a connected USB thermal printer and valid dot width');
    }
    if (transport == PrinterTransport.escposBluetooth &&
        (!layout.isThermal || !isBluetoothMac(endpoint) ||
        dots < 128 || dots > 1024 || dots % 8 != 0)) {
      throw ArgumentError('Select a paired Bluetooth thermal printer and valid dot width');
    }
  }

  Map<String, Object?> toJson() => {
    'layout': layout.name, 'transport': transport.name, 'name': name,
    'endpoint': endpoint, 'port': port,
    if (printableDots != null) 'printable_dots': printableDots,
    'auto_cut': autoCut,
  };
  factory PrinterProfile.fromJson(Map<String, dynamic> json) {
    final profile = PrinterProfile(
      layout: PrinterLayout.values.byName(json['layout'] as String),
      transport: PrinterTransport.values.byName(json['transport'] as String),
      name: json['name'] as String,
      endpoint: (json['endpoint'] as String?) ?? '',
      port: (json['port'] as int?) ?? 9100,
      printableDots: json['printable_dots'] as int?,
      autoCut: (json['auto_cut'] as bool?) ?? true,
    );
    profile.validate();
    return profile;
  }
}

class PrintColumn {
  const PrintColumn(this.key, this.label, {this.weight = 1, this.right = false});
  final String key;
  final String label;
  final double weight;
  final bool right;
}

class PrintTemplate {
  const PrintTemplate({required this.title, required this.columns,
      this.headerFields = const {}, this.footerFields = const {}});
  final String title;
  final List<PrintColumn> columns;
  // Field key -> printed label, in presentation order.
  final Map<String, String> headerFields;
  final Map<String, String> footerFields;
}

class PrintDocumentData {
  const PrintDocumentData({required this.fields, required this.rows});
  final Map<String, String> fields;
  final List<Map<String, String>> rows;
}

class LanNetworkDevice {
  const LanNetworkDevice({
    required this.ip,
    this.hostname,
    this.openPrinterPort,
    this.openWebPort = false,
    this.latencyMs,
  });

  final String ip;
  final String? hostname;
  final int? openPrinterPort;
  final bool openWebPort;
  final int? latencyMs;

  bool get isEscPosReady =>
      openPrinterPort != null &&
      openPrinterPort != 631 &&
      openPrinterPort != 515;

  bool get isPrinterCandidate => openPrinterPort != null;

  String get displayTitle {
    final cleanHost = hostname?.trim();
    if (cleanHost != null && cleanHost.isNotEmpty && cleanHost != ip) {
      return '$cleanHost ($ip)';
    }
    if (isEscPosReady) return 'Wi-Fi Thermal Printer ($ip)';
    if (openPrinterPort == 631 || openPrinterPort == 515) {
      return 'Network Printer ($ip)';
    }
    if (ip.endsWith('.1')) return 'Wi-Fi Router / Gateway ($ip)';
    return 'Wi-Fi Device ($ip)';
  }

  String get statusSubtitle {
    final parts = <String>[];
    if (isEscPosReady) {
      parts.add('ESC/POS Port $openPrinterPort Ready');
    } else if (openPrinterPort != null) {
      parts.add('Printer Port $openPrinterPort Open');
    } else if (openWebPort) {
      parts.add('Active on Wi-Fi (HTTP)');
    } else {
      parts.add('Connected on Wi-Fi');
    }
    if (latencyMs != null) parts.add('${latencyMs}ms');
    return parts.join(' · ');
  }
}
