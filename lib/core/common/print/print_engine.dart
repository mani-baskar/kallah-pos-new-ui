import '../regional_name_service.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'printer_models.dart';
import '../sync/sync_policy.dart';

class _ReceiptFontContext {
  const _ReceiptFontContext(this.english, this.regional, this.englishData);
  final String english;
  final String regional;
  final ByteData englishData;
}

typedef OutputAuthorization = Future<void> Function();

/// Supported paper presets covering POS thermal rolls and standard color sheets.
enum PrintPaperPreset {
  thermal58,
  thermal80,
  a4Color,
  a5Color;

  String get title => switch (this) {
    PrintPaperPreset.thermal58 => 'Thermal 58mm',
    PrintPaperPreset.thermal80 => 'Thermal 80mm',
    PrintPaperPreset.a4Color => 'A4 Color',
    PrintPaperPreset.a5Color => 'A5 Color',
  };

  String get subtitle => switch (this) {
    PrintPaperPreset.thermal58 => '2-inch POS receipt roll',
    PrintPaperPreset.thermal80 => '3-inch POS receipt roll',
    PrintPaperPreset.a4Color => 'Canon / Inkjet / Laser full page',
    PrintPaperPreset.a5Color => 'Half-page color invoice',
  };

  bool get isThermal =>
      this == PrintPaperPreset.thermal58 || this == PrintPaperPreset.thermal80;

  PdfPageFormat get pageFormat => switch (this) {
    PrintPaperPreset.thermal58 => const PdfPageFormat(
      58 * PdfPageFormat.mm,
      double.infinity,
      marginAll: 2 * PdfPageFormat.mm,
    ),
    PrintPaperPreset.thermal80 => const PdfPageFormat(
      80 * PdfPageFormat.mm,
      double.infinity,
      marginAll: 2.5 * PdfPageFormat.mm,
    ),
    PrintPaperPreset.a4Color => PdfPageFormat.a4,
    PrintPaperPreset.a5Color => PdfPageFormat.a5,
  };
}

enum PrinterCategory {
  thermal,
  colorOrStandard,
  virtualPdf;

  String get badgeLabel => switch (this) {
    PrinterCategory.thermal => 'Thermal',
    PrinterCategory.colorOrStandard => 'Color / Standard',
    PrinterCategory.virtualPdf => 'Virtual PDF',
  };
}

class DiscoveredPrinter {
  const DiscoveredPrinter({
    required this.printer,
    required this.category,
  });

  final Printer printer;
  final PrinterCategory category;

  String get name => printer.name;
  String get url => printer.url;
  bool get isDefault => printer.isDefault;
  bool get isAvailable => printer.isAvailable;
  String? get model => printer.model;
  String? get location => printer.location;

  PrintPaperPreset get suggestedPreset => switch (category) {
    PrinterCategory.thermal => PrintPaperPreset.thermal80,
    PrinterCategory.colorOrStandard => PrintPaperPreset.a4Color,
    PrinterCategory.virtualPdf => PrintPaperPreset.a4Color,
  };
}

class ReceiptLineItem {
  const ReceiptLineItem({
    required this.name,
    required this.qty,
    required this.rate,
    required this.amount,
    this.regionalNamesSnapshot,
  });

  final String? regionalNamesSnapshot;
  String displayName(ReceiptBranding? brand) => RegionalNameService.snapshotDisplay(
      name, regionalNamesSnapshot, brand?.language ?? RegionalLanguage.tamil, brand?.nameMode ?? NameDisplayMode.english);
  final String name;
  final String qty;
  final String rate;
  final String amount;
}

/// Rendering and OS output share a permission callback owned by the module.
/// This engine never posts a transaction or marks a document delivered.
abstract final class PrintEngine {
  static final _fontContextKey = Object();
  static final _fontBytes = <ReceiptFont, Future<Uint8List>>{};
  static final _fontFamilies = <String, Future<String>>{};

  static Future<Uint8List> bundledReceiptFont(ReceiptFont font) =>
      _fontBytes.putIfAbsent(font, () async {
        final data = await rootBundle.load(font.assetPath);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        ReceiptFont.validateBytes(bytes, requiredGlyph: font.scriptGlyph);
        return bytes;
      });

  static Future<String> registerReceiptFont(
    Uint8List bytes, {
    bool requireTamil = false,
    int? requiredGlyph,
  }) async {
    ReceiptFont.validateBytes(bytes, requireTamil: requireTamil, requiredGlyph: requiredGlyph);
    final hash = KallahCrypto.sha256Hex(bytes);
    try {
      return await _fontFamilies.putIfAbsent(hash, () async {
        final family = 'KallahReceipt_$hash';
        final loader = FontLoader(family)
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
        return family;
      });
    } catch (_) {
      _fontFamilies.remove(hash);
      rethrow;
    }
  }

  static Future<String> bundledReceiptFontFamily(ReceiptFont font) async =>
      registerReceiptFont(
        await bundledReceiptFont(font),
        requiredGlyph: font.scriptGlyph,
      );

  /// A zone binds font choices to one document even during concurrent prints.
  static Future<T> withReceiptFonts<T>(
    ReceiptBranding? brand,
    Future<T> Function() render,
  ) async {
    if (brand == null || !brand.hasTypography) {
      return runZoned(render, zoneValues: {_fontContextKey: null});
    }
    brand.validate();
    final english = await bundledReceiptFont(
      brand.englishFont ?? ReceiptFont.roboto,
    );
    final Uint8List regional;
    if (brand.customFontUid != null) {
      if (brand.customFontBytes == null ||
          KallahCrypto.sha256Hex(brand.customFontBytes!) !=
              brand.customFontSha256) {
        throw StateError(
          'Branch font is still downloading. Keep the previous complete design.',
        );
      }
      regional = brand.customFontBytes!;
    } else {
      regional = await bundledReceiptFont(
        brand.regionalFont?.scriptGlyph == ReceiptFont.forLanguage(brand.language).scriptGlyph
            ? brand.regionalFont! : ReceiptFont.forLanguage(brand.language),
      );
    }
    final families = await Future.wait([
      registerReceiptFont(english),
      registerReceiptFont(regional, requiredGlyph: ReceiptFont.forLanguage(brand.language).scriptGlyph),
    ]);
    return runZoned(
      render,
      zoneValues: {
        _fontContextKey: _ReceiptFontContext(
          families[0],
          families[1],
          ByteData.sublistView(english),
        ),
      },
    );
  }

  static pw.ThemeData? get receiptPdfTheme {
    final fonts = Zone.current[_fontContextKey] as _ReceiptFontContext?;
    if (fonts == null) return null;
    final font = pw.Font.ttf(fonts.englishData);
    return pw.ThemeData.withFont(base: font, bold: font);
  }

  static final RegExp _thermalHint = RegExp(
    r'thermal|receipt|pos[\s_-]?\d*|58\s?mm|80\s?mm|xprinter|epson\s*tm|'
    r'star\s*tsp|bixolon|rugtek|tvs[\s_-]?rp|rongta|gprinter|hoin|sewoo|'
    r'zywell|citizen\s*ct|sunmi|munbyn|everycom|shreyans|bluprints',
    caseSensitive: false,
  );

  static final RegExp _virtualHint = RegExp(
    r'microsoft\s+print\s+to\s+pdf|save\s+as\s+pdf|pdf\s*printer|'
    r'xps\s+document|onenote|fax|foxit\s+pdf|adobe\s+pdf|cutepdf|pdf24',
    caseSensitive: false,
  );

  static PrinterCategory classifyPrinter(Printer printer) {
    final haystack =
        '${printer.name} ${printer.model ?? ''} ${printer.comment ?? ''}';
    if (_virtualHint.hasMatch(haystack)) {
      return PrinterCategory.virtualPdf;
    }
    if (_thermalHint.hasMatch(haystack)) {
      return PrinterCategory.thermal;
    }
    return PrinterCategory.colorOrStandard;
  }

  static Future<PrintingInfo> capabilities({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    try {
      return await Printing.info().timeout(
        timeout,
        onTimeout: () => PrintingInfo.unavailable,
      );
    } catch (_) {
      return PrintingInfo.unavailable;
    }
  }

  /// Lists OS-installed printers when supported (Windows/macOS/Linux).
  /// On Android/iOS, returns an empty list because the native print sheet
  /// handles Wi-Fi / Canon / Thermal print service discovery.
  static Future<List<DiscoveredPrinter>> listPrinters({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final info = await capabilities(timeout: timeout);
    if (!info.canListPrinters) {
      return const [];
    }
    final raw = await Printing.listPrinters().timeout(
      timeout,
      onTimeout: () => const [],
    );
    final discovered = raw
        .map(
          (printer) => DiscoveredPrinter(
            printer: printer,
            category: classifyPrinter(printer),
          ),
        )
        .toList();
    discovered.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      final aVirtual = a.category == PrinterCategory.virtualPdf;
      final bVirtual = b.category == PrinterCategory.virtualPdf;
      if (aVirtual != bVirtual) return aVirtual ? 1 : -1;
      if (a.isAvailable != b.isAvailable) return a.isAvailable ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return discovered;
  }

  static PdfPageFormat _finiteMultiPageFormat(PdfPageFormat format) {
    if (format.height.isFinite) return format;
    // MultiPage requires a finite page height; fall back to a tall thermal slice.
    return PdfPageFormat(
      format.width,
      297 * PdfPageFormat.mm,
      marginLeft: format.marginLeft,
      marginRight: format.marginRight,
      marginTop: format.marginTop,
      marginBottom: format.marginBottom,
    );
  }

  static Future<pw.Widget> receiptBrandHeader(
    ReceiptBranding brand,
    double width,
  ) async {
    brand.validate();
    final dark =
        brand.design == ReceiptDesign.cafeCurve ||
        brand.design == ReceiptDesign.minimalRibbon;
    final color = dark ? PdfColors.white : PdfColors.black;
    final size = width < 170
        ? 13.0
        : width < 300
        ? 16.0
        : 23.0;
    final logoSize = width < 170 ? 30.0 : 40.0;
    final name = await localText(
      brand.businessName,
      bold: true,
      size: size,
      color: color,
      maxWidth: width - logoSize - 42,
    );
    final subtitle = brand.subtitle.isEmpty
        ? null
        : await localText(
            brand.subtitle,
            size: size * .58,
            color: color,
            maxWidth: width - logoSize - 42,
          );
    final logoBytes = brand.logoBytes == null
        ? null
        : await prepareReceiptLogo(brand.logoBytes!, darkBackground: dark);
    final logo = logoBytes != null
        ? pw.Padding(
            padding: const pw.EdgeInsets.all(2),
            child: pw.Image(
              pw.MemoryImage(logoBytes),
              width: logoSize,
              height: logoSize,
              fit: pw.BoxFit.contain,
            ),
          )
        : pw.SvgImage(
            svg: _brandLogoSvg(dark),
            width: logoSize,
            height: logoSize,
          );
    final row = pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        logo,
        pw.SizedBox(width: 8),
        if (brand.design == ReceiptDesign.classicClean) ...[
          pw.Container(width: .6, height: logoSize, color: PdfColors.black),
          pw.SizedBox(width: 8),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              name,
              if (subtitle != null) ...[pw.SizedBox(height: 3), subtitle],
            ],
          ),
        ),
      ],
    );
    if (brand.design == ReceiptDesign.minimalRibbon) {
      return pw.SizedBox(
        width: width,
        child: pw.Stack(
          children: [
            pw.Positioned.fill(
              child: pw.SvgImage(
                svg: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" preserveAspectRatio="none"><path d="M5 0 H95 L100 100 H0 Z" fill="#000000"/></svg>',
                fit: pw.BoxFit.fill,
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              child: row,
            ),
          ],
        ),
      );
    }
    return pw.Container(
      width: width,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: pw.BoxDecoration(
        color: dark ? PdfColors.black : PdfColors.white,
        border: brand.design == ReceiptDesign.chefFrame
            ? pw.Border.all(width: 1)
            : null,
        borderRadius: brand.design == ReceiptDesign.cafeCurve
            ? const pw.BorderRadius.only(
                bottomLeft: pw.Radius.circular(24),
                bottomRight: pw.Radius.circular(24),
              )
            : brand.design == ReceiptDesign.chefFrame
            ? const pw.BorderRadius.all(pw.Radius.circular(8))
            : null,
      ),
      child: row,
    );
  }

  /// Keep alpha intact; dark headers need an outline around the logo itself.
  static Future<Uint8List> prepareReceiptLogo(
    Uint8List source, {
    required bool darkBackground,
  }) async {
    if (!darkBackground) return source;
    const side = 192;
    const outline = 4.0; // About 2-3 dots on a 203 DPI thermal receipt.
    const contentSize = side - outline * 2;
    final buffer = await ui.ImmutableBuffer.fromUint8List(source);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) => width >= height
          ? ui.TargetImageSize(width: math.min(width, contentSize.toInt()))
          : ui.TargetImageSize(height: math.min(height, contentSize.toInt())),
    );
    final ui.FrameInfo frame;
    try {
      frame = await codec.getNextFrame();
    } finally {
      codec.dispose();
    }
    try {
      final image = frame.image;
      final scale = contentSize / math.max(image.width, image.height);
      final destination = Rect.fromLTWH(
        (side - image.width * scale) / 2,
        (side - image.height * scale) / 2,
        image.width * scale,
        image.height * scale,
      );
      final bounds = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final stroke = Paint()
        ..filterQuality = FilterQuality.high
        ..colorFilter = const ColorFilter.mode(Colors.white, BlendMode.srcIn);
      // Offset the alpha silhouette, never the rectangular image bounds.
      for (var i = 0; i < 24; i++) {
        final angle = i * math.pi / 12;
        canvas.drawImageRect(
          image,
          bounds,
          destination.shift(Offset(math.cos(angle), math.sin(angle)) * outline),
          stroke,
        );
      }
      canvas.drawImageRect(
        image,
        bounds,
        destination,
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      try {
        final outlined = await picture.toImage(side, side);
        try {
          final png = await outlined.toByteData(format: ui.ImageByteFormat.png);
          if (png == null) throw StateError('Unable to render receipt logo.');
          return png.buffer.asUint8List();
        } finally {
          outlined.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      frame.image.dispose();
    }
  }

  static String _brandLogoSvg(bool white) =>
      '''<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<g fill="none" stroke="${white ? '#ffffff' : '#000000'}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round">
<path d="M17 29 C4 27 5 10 18 11 C22 0 40 0 44 11 C58 8 63 26 48 29 L47 53 L18 53 Z"/>
<path d="M18 44 L47 44 M25 31 L25 40 M33 31 L33 40 M41 31 L41 40 M19 58 L47 58"/>
</g></svg>''';

  static Future<pw.Widget> receiptBrandFooter(
    ReceiptBranding brand,
    double width,
  ) async {
    final text = await localText(
      brand.footer,
      bold: true,
      size: width < 170 ? 9 : 11,
      maxWidth: width - 50,
      textAlign: TextAlign.center,
    );
    pw.Widget ornament() => switch (brand.design) {
      ReceiptDesign.classicClean => pw.Container(
        width: 22,
        height: .6,
        color: PdfColors.black,
      ),
      ReceiptDesign.chefFrame => pw.Container(
        width: 4,
        height: 4,
        decoration: const pw.BoxDecoration(
          color: PdfColors.black,
          shape: pw.BoxShape.circle,
        ),
      ),
      ReceiptDesign.cafeCurve => pw.SvgImage(
        width: 22,
        height: 12,
        svg: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 44 24"><g fill="none" stroke="#000000" stroke-width="1.5"><path d="M2 20 Q22 8 42 4 M15 14 Q5 15 7 5 Q15 6 15 14 M25 9 Q20 0 32 1 Q33 7 25 9 M30 8 Q42 9 39 18 Q31 18 30 8"/></g></svg>',
      ),
      ReceiptDesign.minimalRibbon => pw.SvgImage(
        width: 16,
        height: 12,
        svg: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 24"><path d="M16 22 L3 10 C-4 -2 13 -3 16 5 C19 -3 36 -2 29 10 Z" fill="none" stroke="#000000" stroke-width="1.5"/></svg>',
      ),
    };
    return pw.Container(
      width: width,
      margin: const pw.EdgeInsets.only(top: 7),
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 7),
      decoration: brand.design == ReceiptDesign.chefFrame
          ? pw.BoxDecoration(
              border: pw.Border.all(width: .7),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
            )
          : null,
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          ornament(),
          pw.SizedBox(width: 5),
          pw.Expanded(child: pw.Center(child: text)),
          pw.SizedBox(width: 5),
          ornament(),
        ],
      ),
    );
  }

  static Future<Uint8List> tablePdf({
    required String title,
    required List<String> headers,
    required List<List<String>> rows,
    List<String> details = const [],
    PdfPageFormat format = PdfPageFormat.a4,
    ReceiptBranding? branding,
  }) => withReceiptFonts(branding, () async {
    if (headers.isEmpty ||
        headers.length > 12 ||
        title.length > 160 ||
        details.length > 20 ||
        rows.length > 2000 ||
        rows.any((row) => row.length != headers.length)) {
      throw ArgumentError('Invalid or oversized document table');
    }
    final safeFormat = _finiteMultiPageFormat(format);
    final width = math.max(60.0, safeFormat.availableWidth);
    final cellMaxWidth = math.max(24.0, width / headers.length - 8);
    final heading = await localText(title, size: 16, maxWidth: width, bold: true);
    final description = [
      for (final line in details) await localText(line, maxWidth: width),
    ];
    final table = <pw.TableRow>[];
    for (final row in [headers, ...rows]) {
      final isHeader = table.isEmpty;
      table.add(
        pw.TableRow(
          repeat: isHeader,
          children: [
            for (final cell in row)
              pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: await localText(
                  cell,
                  maxWidth: cellMaxWidth,
                  bold: isHeader,
                ),
              ),
          ],
        ),
      );
    }
    final brandHeader = branding == null ? null : await receiptBrandHeader(branding, width);
    final brandFooter = branding == null ? null : await receiptBrandFooter(branding, width);
    final document = pw.Document(theme: receiptPdfTheme, title: title, author: branding?.businessName ?? title);
    document.addPage(
      pw.MultiPage(
        pageFormat: safeFormat,
        maxPages: 200,
        header: (_) => pw.Column(children: [
          if (brandHeader != null) ...[brandHeader, pw.SizedBox(height: 8)],
          heading,
        ]),
        footer: (context) => pw.Column(children: [
          ?brandFooter,
          pw.Text('${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8)),
        ]),
        build: (_) => [
          ...description,
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(),
            defaultColumnWidth: const pw.FlexColumnWidth(),
            children: table,
          ),
        ],
      ),
    );
    return document.save();
  });

  /// Generates a monochrome continuous-roll thermal receipt (58mm, 80mm, or 102mm).
  static Future<Uint8List> receiptPdf({
    required String shopName,
    String? subtitle,
    required String invoiceNo,
    required String dateTimeText,
    String? customerName,
    required String paymentMode,
    required List<ReceiptLineItem> items,
    required String subtotalText,
    String? discountText,
    required String taxText,
    required String grandTotalText,
    String? footerNote,
    PrintPaperPreset preset = PrintPaperPreset.thermal80,
    PdfPageFormat? customFormat,
    ReceiptBranding? branding,
  }) => withReceiptFonts(branding, () async {
    final format = customFormat ??
        (preset.isThermal
            ? preset.pageFormat
            : PrintPaperPreset.thermal80.pageFormat);
    final width = math.max(100.0, format.availableWidth);
    final isNarrow = customFormat == null && preset == PrintPaperPreset.thermal58;
    final titleSize = isNarrow ? 13.5 : 15.0;
    final bodySize = isNarrow ? 9.5 : 10.5;
    final totalSize = isNarrow ? 12.5 : 14.0;

    final shopWidget = await localText(
      shopName,
      size: titleSize,
      maxWidth: width,
      bold: true,
      textAlign: TextAlign.center,
    );
    final subtitleWidget = subtitle != null && subtitle.trim().isNotEmpty
        ? await localText(
            subtitle,
            size: bodySize,
            maxWidth: width,
            textAlign: TextAlign.center,
          )
        : null;
    final metaInvoice = await localText(
      'Bill: $invoiceNo',
      size: bodySize,
      maxWidth: width,
    );
    final metaDate = await localText(
      'Date: $dateTimeText',
      size: bodySize,
      maxWidth: width,
    );
    final metaCustomer =
        customerName != null && customerName.trim().isNotEmpty
        ? await localText(
            'Customer: ${customerName.trim()}',
            size: bodySize,
            maxWidth: width,
          )
        : null;
    final metaMode = await localText(
      'Mode: $paymentMode',
      size: bodySize,
      maxWidth: width,
    );

    // Detect currency symbol once so the column header shows AMOUNT (₹)
    // and every line/total row prints clean, uniform, aligned numbers.
    final currencySymbol = detectCurrencySymbol([
      grandTotalText,
      subtotalText,
      ...items.map((i) => i.amount),
      ...items.map((i) => i.rate),
    ]);
    String stripCurrency(String value) =>
        stripCurrencySymbol(value, currencySymbol);

    final amountHeaderLabel = currencySymbol.isEmpty
        ? 'AMOUNT'
        : 'AMOUNT ($currencySymbol)';
    final itemHeaderWidget = await localText(
      'ITEM',
      size: bodySize,
      maxWidth: width * 0.5,
      bold: true,
    );
    final amountHeaderWidget = await localText(
      amountHeaderLabel,
      size: bodySize,
      maxWidth: width * 0.45,
      bold: true,
      textAlign: TextAlign.right,
    );

    final itemWidgets = <pw.Widget>[];
    final nameColWidth = width * 0.56;
    final amountColWidth = width * 0.40;
    for (final item in items) {
      final nameWidget = await localText(
        item.displayName(branding),
        size: bodySize,
        maxWidth: nameColWidth,
        bold: true,
      );
      final qtyRateWidget = await localText(
        '${item.qty} x ${stripCurrency(item.rate)}',
        size: bodySize - 0.5,
        maxWidth: nameColWidth,
      );
      final amtWidget = await localText(
        stripCurrency(item.amount),
        size: bodySize,
        maxWidth: amountColWidth,
        bold: true,
        textAlign: TextAlign.right,
      );
      itemWidgets.add(
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [nameWidget, qtyRateWidget],
                ),
              ),
              pw.SizedBox(width: 4),
              pw.Align(alignment: pw.Alignment.topRight, child: amtWidget),
            ],
          ),
        ),
      );
    }

    final subLabel = await localText('Subtotal', size: bodySize, maxWidth: width * 0.5);
    final subVal = await localText(
      stripCurrency(subtotalText),
      size: bodySize,
      maxWidth: width * 0.45,
      textAlign: TextAlign.right,
    );
    final hasDiscount = discountText != null && discountText.trim().isNotEmpty;
    final discLabel = hasDiscount
        ? await localText('Discount', size: bodySize, maxWidth: width * 0.5)
        : null;
    final discVal = hasDiscount
        ? await localText(
            stripCurrency(discountText.trim()),
            size: bodySize,
            maxWidth: width * 0.45,
            textAlign: TextAlign.right,
          )
        : null;
    final hasTax = taxText.trim().isNotEmpty;
    final taxLabel = hasTax
        ? await localText('GST / Tax', size: bodySize, maxWidth: width * 0.5)
        : null;
    final taxVal = hasTax
        ? await localText(
            stripCurrency(taxText),
            size: bodySize,
            maxWidth: width * 0.45,
            textAlign: TextAlign.right,
          )
        : null;
    final grandLabel = await localText(
      'TOTAL',
      size: totalSize,
      maxWidth: width * 0.45,
      bold: true,
    );
    final grandVal = await localText(
      stripCurrency(grandTotalText),
      size: totalSize,
      maxWidth: width * 0.5,
      bold: true,
      textAlign: TextAlign.right,
    );
    final footerWidget = footerNote != null && footerNote.trim().isNotEmpty
        ? await localText(
            footerNote,
            size: bodySize,
            maxWidth: width,
            textAlign: TextAlign.center,
          )
        : null;

    pw.Widget dashedDivider() => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Divider(
        height: 1,
        thickness: 0.7,
        borderStyle: pw.BorderStyle.dashed,
        color: PdfColors.black,
      ),
    );

    final brandHeader = branding == null ? null : await receiptBrandHeader(branding, width);
    final brandFooter = branding == null ? null : await receiptBrandFooter(branding, width);
    final document = pw.Document(theme: receiptPdfTheme, title: invoiceNo, author: branding?.businessName ?? shopName);
    document.addPage(
      pw.Page(
        pageFormat: format,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            if (brandHeader != null) brandHeader else pw.Center(child: shopWidget),
            if (brandHeader == null && subtitleWidget != null) ...[
              pw.SizedBox(height: 2),
              pw.Center(child: subtitleWidget),
            ],
            dashedDivider(),
            metaInvoice,
            metaDate,
            ?metaCustomer,
            metaMode,
            dashedDivider(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [itemHeaderWidget, amountHeaderWidget],
            ),
            dashedDivider(),
            ...itemWidgets,
            dashedDivider(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [subLabel, subVal],
            ),
            if (discLabel != null && discVal != null) ...[
              pw.SizedBox(height: 2),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [discLabel, discVal],
              ),
            ],
            if (taxLabel != null && taxVal != null) ...[
              pw.SizedBox(height: 2),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [taxLabel, taxVal],
              ),
            ],
            dashedDivider(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [grandLabel, grandVal],
            ),
            dashedDivider(),
            if (brandFooter != null) brandFooter else if (footerWidget != null) ...[
              pw.SizedBox(height: 2),
              pw.Center(child: footerWidget),
            ],
            pw.SizedBox(height: 8),
          ],
        ),
      ),
    );
    return document.save();
  });

  /// Generates a full-color A4 or A5 invoice ideal for Canon / Inkjet / Laser printers.
  static Future<Uint8List> colorInvoicePdf({
    required String shopName,
    String? subtitle,
    required String invoiceNo,
    required String dateTimeText,
    required String customerName,
    required String paymentMode,
    required List<ReceiptLineItem> items,
    required String subtotalText,
    String? discountText,
    required String taxText,
    String taxLabel = 'Tax / GST',
    required String grandTotalText,
    String? footerNote,
    String badgeLabel = 'INVOICE',
    bool includeColorCalibrationBar = true,
    PrintPaperPreset preset = PrintPaperPreset.a4Color,
    ReceiptBranding? branding,
  }) => withReceiptFonts(branding, () async {
    final format = preset == PrintPaperPreset.a5Color
        ? PdfPageFormat.a5
        : PdfPageFormat.a4;
    final width = format.availableWidth;
    final isCompact = preset == PrintPaperPreset.a5Color;
    final bodySize = isCompact ? 8.5 : 10.0;
    final brandPrimary = PdfColor.fromInt(0xFF0F766E);
    final brandAccent = PdfColor.fromInt(0xFFD83731);
    final softBg = PdfColor.fromInt(0xFFF0FDFA);
    final borderCol = PdfColor.fromInt(0xFFCBD5E1);

    final shopHeader = await localText(
      shopName,
      size: isCompact ? 15 : 18,
      maxWidth: width * 0.62,
      bold: true,
      color: PdfColors.white,
    );
    final subtitleHeader = subtitle != null && subtitle.trim().isNotEmpty
        ? await localText(
            subtitle,
            size: isCompact ? 8.5 : 9.5,
            maxWidth: width * 0.62,
            color: PdfColors.white,
          )
        : null;
    final badgeTitle = await localText(
      badgeLabel,
      size: isCompact ? 9 : 11,
      maxWidth: width * 0.32,
      bold: true,
      color: PdfColors.white,
      textAlign: TextAlign.right,
    );
    final customerWidget = await localText(
      'Customer: $customerName',
      size: bodySize,
      maxWidth: width * 0.5,
      bold: true,
    );
    final billMeta = await localText(
      'Bill No: $invoiceNo  |  Date: $dateTimeText  |  Mode: $paymentMode',
      size: bodySize - 0.5,
      maxWidth: width,
    );

    final tableRows = <pw.TableRow>[
      pw.TableRow(
        decoration: pw.BoxDecoration(color: brandPrimary),
        repeat: true,
        children: [
          for (final h in ['Item Description', 'Qty', 'Rate', 'Amount'])
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: pw.Text(
                h,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: bodySize,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    ];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      tableRows.add(
        pw.TableRow(
          decoration: pw.BoxDecoration(
            color: i.isOdd ? softBg : PdfColors.white,
          ),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: await localText(
                item.displayName(branding),
                size: bodySize,
                maxWidth: width * 0.44,
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: await localText(
                item.qty,
                size: bodySize,
                maxWidth: width * 0.14,
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: await localText(
                item.rate,
                size: bodySize,
                maxWidth: width * 0.18,
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: await localText(
                item.amount,
                size: bodySize,
                maxWidth: width * 0.20,
                bold: true,
              ),
            ),
          ],
        ),
      );
    }

    final subtotalVal = await localText(subtotalText, size: bodySize, maxWidth: 110);
    final hasDiscount = discountText != null && discountText.trim().isNotEmpty;
    final discountVal = hasDiscount
        ? await localText(discountText.trim(), size: bodySize, maxWidth: 110)
        : null;
    final hasTax = taxText.trim().isNotEmpty;
    final taxVal = hasTax
        ? await localText(taxText, size: bodySize, maxWidth: 110)
        : null;
    final grandVal = await localText(
      grandTotalText,
      size: bodySize + 2,
      maxWidth: 120,
      bold: true,
      color: PdfColors.white,
    );
    final footerWidget = footerNote != null && footerNote.trim().isNotEmpty
        ? await localText(footerNote, size: bodySize - 0.5, maxWidth: width)
        : null;

    final brandHeader = branding == null ? null : await receiptBrandHeader(branding, width);
    final brandFooter = branding == null ? null : await receiptBrandFooter(branding, width);
    final document = pw.Document(theme: receiptPdfTheme, title: invoiceNo, author: branding?.businessName ?? shopName);
    document.addPage(
      pw.MultiPage(
        pageFormat: format,
        maxPages: 50,
        build: (_) => [
          if (brandHeader != null) brandHeader else pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: brandPrimary,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      shopHeader,
                      if (subtitleHeader != null) ...[
                        pw.SizedBox(height: 3),
                        subtitleHeader,
                      ],
                    ],
                  ),
                ),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: pw.BoxDecoration(
                    color: brandAccent,
                    borderRadius: const pw.BorderRadius.all(
                      pw.Radius.circular(6),
                    ),
                  ),
                  child: badgeTitle,
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: softBg,
              border: pw.Border.all(color: borderCol),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                customerWidget,
                pw.SizedBox(height: 4),
                billMeta,
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: borderCol, width: 0.6),
            columnWidths: const {
              0: pw.FlexColumnWidth(4),
              1: pw.FlexColumnWidth(1.3),
              2: pw.FlexColumnWidth(1.8),
              3: pw.FlexColumnWidth(2),
            },
            children: tableRows,
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Container(
              width: isCompact ? 190 : 230,
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: borderCol),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Column(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Subtotal', style: pw.TextStyle(fontSize: bodySize)),
                        subtotalVal,
                      ],
                    ),
                  ),
                  if (discountVal != null)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('Discount', style: pw.TextStyle(fontSize: bodySize)),
                          discountVal,
                        ],
                      ),
                    ),
                  if (taxVal != null)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(taxLabel, style: pw.TextStyle(fontSize: bodySize)),
                          taxVal,
                        ],
                      ),
                    ),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: pw.BoxDecoration(
                      color: brandPrimary,
                      borderRadius: const pw.BorderRadius.vertical(
                        bottom: pw.Radius.circular(5),
                      ),
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'GRAND TOTAL',
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: bodySize + 1,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        grandVal,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (includeColorCalibrationBar) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              'Color Printer Calibration Strip (CMYK + Brand)',
              style: pw.TextStyle(
                fontSize: 8,
                color: PdfColors.grey700,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Row(
              children: [
                for (final swatch in [
                  ('Cyan', PdfColor.fromInt(0xFF00BCD4)),
                  ('Magenta', PdfColor.fromInt(0xFFE91E63)),
                  ('Yellow', PdfColor.fromInt(0xFFFFC107)),
                  ('Black', PdfColors.black),
                  ('Teal', brandPrimary),
                  ('Coral', brandAccent),
                ])
                  pw.Expanded(
                    child: pw.Container(
                      height: 18,
                      alignment: pw.Alignment.center,
                      color: swatch.$2,
                      child: pw.Text(
                        swatch.$1,
                        style: pw.TextStyle(
                          fontSize: 7,
                          color: swatch.$1 == 'Yellow'
                              ? PdfColors.black
                              : PdfColors.white,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (brandFooter != null) brandFooter else if (footerWidget != null) ...[
            pw.SizedBox(height: 14),
            pw.Divider(color: borderCol),
            footerWidget,
          ],
        ],
      ),
    );
    return document.save();
  });

  /// Builds a ready-to-print sample document for testing Thermal or Color printers.
  static Future<Uint8List> buildTestDocument({
    required PrintPaperPreset preset,
    bool includeTamil = true,
    bool includeColorStrip = true,
    String? targetPrinterName,
    String? businessName,
    ReceiptBranding? branding,
  }) {
    final now = DateTime.now();
    String pad2(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${pad2(now.day)}-${pad2(now.month)}-${now.year} ${pad2(now.hour)}:${pad2(now.minute)}';
    final currency = includeTamil ? '₹' : 'Rs.';
    final cleanBiz = (businessName ?? '').trim();
    final shopName = cleanBiz.isNotEmpty
        ? cleanBiz
        : (includeTamil ? 'My Business · வணிகம்' : 'My Business');
    final subtitle = targetPrinterName != null && targetPrinterName.isNotEmpty
        ? 'Print Test · $targetPrinterName'
        : 'Print Engine Diagnostic · ${preset.title}';
    final items = [
      ReceiptLineItem(
        name: includeTamil ? 'Filter Coffee · பில்டர் காபி' : 'Filter Coffee',
        qty: '2',
        rate: '${currency}25.00',
        amount: '${currency}50.00',
      ),
      ReceiptLineItem(
        name: includeTamil ? 'Masala Dosa · மசாலா தோசை' : 'Masala Dosa',
        qty: '1',
        rate: '${currency}80.00',
        amount: '${currency}80.00',
      ),
      ReceiptLineItem(
        name: includeTamil ? 'Tea · தேநீர்' : 'Tea',
        qty: '3',
        rate: '${currency}15.00',
        amount: '${currency}45.00',
      ),
    ];
    final footer = includeTamil
        ? 'நன்றி! மீண்டும் வருக · Thank you for visiting $shopName'
        : 'Thank you for visiting $shopName';

    if (preset.isThermal) {
      return receiptPdf(
        branding: branding,
        shopName: shopName,
        subtitle: subtitle,
        invoiceNo: 'TEST-THM-001',
        dateTimeText: stamp,
        paymentMode: 'CASH / UPI TEST',
        items: items,
        subtotalText: '${currency}175.00',
        taxText: '${currency}8.75',
        grandTotalText: '${currency}183.75',
        footerNote: footer,
        preset: preset,
      );
    }

    return colorInvoicePdf(
      branding: branding,
      shopName: shopName,
      subtitle: subtitle,
      invoiceNo: 'TEST-CLR-001',
      dateTimeText: stamp,
      customerName: includeTamil ? 'Walk-in Customer · வாடிக்கையாளர்' : 'Walk-in Customer',
      paymentMode: 'UPI · PAID',
      items: items,
      subtotalText: '${currency}175.00',
      taxText: '${currency}8.75',
      taxLabel: 'GST (5%)',
      grandTotalText: '${currency}183.75',
      footerNote: footer,
      badgeLabel: 'TAX INVOICE · TEST',
      includeColorCalibrationBar: includeColorStrip,
      preset: preset,
    );
  }

  /// Native Flutter shaping supplies local Tamil and other script glyphs.
  static String detectCurrencySymbol(Iterable<String> candidates) {
    for (final candidate in candidates) {
      final match = RegExp(r'(₹|\$|€|£|Rs\.?)').firstMatch(candidate);
      if (match != null) return match.group(1)!;
    }
    return '';
  }

  static String stripCurrencySymbol(String value, String currencySymbol) {
    if (currencySymbol.isEmpty) return value.trim();
    final escaped = RegExp.escape(currencySymbol);
    return value
        .replaceFirstMapped(
          RegExp('^([-+]?)\\s*$escaped\\s*'),
          (m) => m.group(1) ?? '',
        )
        .trim();
  }

  /// Complex text is embedded as a transparent bounded image, so offline output
  /// works cleanly on both white thermal paper and colored invoice headers.
  static Future<pw.Widget> localText(
    String value, {
    double size = 10,
    double maxWidth = 140,
    PdfColor color = PdfColors.black,
    bool bold = false,
    TextAlign textAlign = TextAlign.left,
  }) async {
    if (value.isEmpty) {
      return pw.SizedBox.shrink();
    }
    if (value.length > 2000 || !maxWidth.isFinite || maxWidth < 10) {
      throw ArgumentError('Text exceeds print limits');
    }
    final fonts = Zone.current[_fontContextKey] as _ReceiptFontContext?;
    if (fonts == null &&
        value.runes.every((r) => (r >= 32 && r <= 126) || r == 10)) {
      final pwAlign = switch (textAlign) {
        TextAlign.center => pw.TextAlign.center,
        TextAlign.right || TextAlign.end => pw.TextAlign.right,
        _ => pw.TextAlign.left,
      };
      return pw.Text(
        value,
        textAlign: pwAlign,
        style: pw.TextStyle(
          fontSize: size,
          color: color,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      );
    }
    const scale = 4.0;
    final uiColor = Color.fromARGB(
      (color.alpha * 255).round().clamp(0, 255),
      (color.red * 255).round().clamp(0, 255),
      (color.green * 255).round().clamp(0, 255),
      (color.blue * 255).round().clamp(0, 255),
    );
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: fonts?.english,
          fontFamilyFallback: fonts == null ? null : [fonts.regional],
          color: uiColor,
          fontSize: size * scale,
          fontWeight: bold
              ? FontWeight.w700
              : fonts == null
              ? FontWeight.w600
              : FontWeight.w500,
          letterSpacing: 0.15,
        ),
      ),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth * scale);
    if (painter.height > 6000) {
      painter.dispose();
      throw ArgumentError('Print text is too tall');
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    painter.paint(canvas, Offset.zero);
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(
        painter.width.ceil().clamp(1, 4096),
        painter.height.ceil().clamp(1, 6000),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('Unable to render print text');
      return pw.Image(
        pw.MemoryImage(bytes.buffer.asUint8List()),
        width: painter.width / scale,
        height: painter.height / scale,
      );
    } finally {
      image?.dispose();
      picture.dispose();
      painter.dispose();
    }
  }

  static void validatePdf(Uint8List bytes) {
    if (bytes.length < 5 ||
        bytes.length > 20 * 1024 * 1024 ||
        String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw const FormatException('Invalid or oversized PDF');
    }
  }

  static String filename(String value, String extension) {
    final base = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final bounded = base.length > 64 ? base.substring(0, 64) : base;
    return '${bounded.isEmpty ? 'KALLAH' : bounded}.$extension';
  }

  /// Prints to a specific discovered [printer] using direct printing when
  /// supported (Windows/Desktop), or falls back to the OS Print Dialog
  /// (Android/iOS or when [forceSystemDialog] is true).
  static Future<bool> printToPrinter({
    required Uint8List bytes,
    required String name,
    required OutputAuthorization authorize,
    Printer? printer,
    PdfPageFormat format = PdfPageFormat.a4,
    bool usePrinterSettings = false,
    bool forceSystemDialog = false,
  }) async {
    validatePdf(bytes);
    await authorize();
    final info = await capabilities();
    if (!forceSystemDialog && printer != null && info.directPrint) {
      return Printing.directPrintPdf(
        printer: printer,
        name: filename(name, 'pdf'),
        format: format,
        dynamicLayout: false,
        usePrinterSettings: usePrinterSettings,
        onLayout: (_) async {
          await authorize();
          return bytes;
        },
      );
    }
    return Printing.layoutPdf(
      name: filename(name, 'pdf'),
      format: format,
      dynamicLayout: false,
      usePrinterSettings: usePrinterSettings,
      onLayout: (_) async {
        await authorize();
        return bytes;
      },
    );
  }

  static Future<bool> printPdf({
    required Uint8List bytes,
    required String name,
    required OutputAuthorization authorize,
    PdfPageFormat format = PdfPageFormat.a4,
  }) async {
    return printToPrinter(
      bytes: bytes,
      name: name,
      authorize: authorize,
      format: format,
      forceSystemDialog: true,
    );
  }

  static Future<bool> savePdf({
    required Uint8List bytes,
    required String name,
    required OutputAuthorization authorize,
  }) async {
    validatePdf(bytes);
    await authorize();
    return await FilePicker.saveFile(
          dialogTitle: 'Save PDF',
          fileName: filename(name, 'pdf'),
          bytes: bytes,
        ) !=
        null;
  }

  static Future<void> preview({
    required BuildContext context,
    required Uint8List bytes,
    required String name,
    required OutputAuthorization authorize,
    PdfPageFormat format = PdfPageFormat.a4,
    Printer? targetPrinter,
  }) async {
    validatePdf(bytes);
    await authorize();
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(name)),
          body: PdfPreview(
            initialPageFormat: _finiteMultiPageFormat(format),
            canChangePageFormat: false,
            canChangeOrientation: false,
            allowSharing: false,
            allowPrinting: false,
            build: (_) async {
              await authorize();
              return bytes;
            },
            actions: [
              IconButton(
                tooltip: 'Save PDF',
                icon: const Icon(Icons.download_outlined),
                onPressed: () async {
                  try {
                    await savePdf(
                      bytes: bytes,
                      name: name,
                      authorize: authorize,
                    );
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Save failed: $error')),
                      );
                    }
                  }
                },
              ),
              IconButton(
                tooltip: targetPrinter != null
                    ? 'Print to ${targetPrinter.name}'
                    : 'Print',
                icon: const Icon(Icons.print_outlined),
                onPressed: () async {
                  try {
                    await printToPrinter(
                      bytes: bytes,
                      name: name,
                      authorize: authorize,
                      printer: targetPrinter,
                      format: format,
                    );
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Printing failed: $error')),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
