import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'print_engine.dart';
import 'printer_models.dart';

abstract final class PrinterLayoutRenderer {
  static PdfPageFormat finiteFormat(PrinterLayout layout) => layout.isThermal
      ? PdfPageFormat(layout.format.width, 180 * PdfPageFormat.mm,
          marginAll: 3 * PdfPageFormat.mm)
      : layout.format;

  static Future<Uint8List> render({
    required PrinterLayout layout,
    required PrintTemplate template,
    required PrintDocumentData data,
    ReceiptBranding? branding,
  }) => PrintEngine.withReceiptFonts(branding, () async {
    final columns = template.columns;
    if (columns.isEmpty || columns.length > 12 || data.rows.length > 1000 ||
        columns.any((c) => !c.weight.isFinite || c.weight <= 0) ||
        columns.map((c) => c.key).toSet().length != columns.length ||
        template.headerFields.length > 20 || template.footerFields.length > 20) {
      throw ArgumentError('Invalid print template');
    }
    final format = finiteFormat(layout);
    final width = format.availableWidth;
    final sum = columns.fold<double>(0, (a, c) => a + c.weight);
    final size = layout.isThermal
        ? (layout == PrinterLayout.thermal58 ? 9.5 : 10.5)
        : 10.0;
    if (columns.any((c) => width * c.weight / sum < 20)) {
      throw ArgumentError('Too many columns for this paper');
    }
    final title = await PrintEngine.localText(template.title, bold: true,
        size: size + 4, maxWidth: width);
    Future<List<pw.Widget>> fields(Map<String, String> labels) async => [
      for (final f in labels.entries)
        if (data.fields.containsKey(f.key) && !(f.key == 'business' && branding != null))
          await PrintEngine.localText(
            f.value.isEmpty ? data.fields[f.key]! : '${f.value}: ${data.fields[f.key]!}',
            maxWidth: width, size: size),
    ];
    final header = await fields(template.headerFields);
    final footer = await fields(template.footerFields);
    final rows = <pw.TableRow>[];
    for (var i = -1; i < data.rows.length; i++) {
      final cells = <pw.Widget>[];
      for (final col in columns) {
        final value = i < 0 ? col.label : (data.rows[i][col.key] ?? '');
        cells.add(pw.Padding(padding: const pw.EdgeInsets.all(3),
          child: pw.Align(
            alignment: col.right ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            child: await PrintEngine.localText(value, size: size, bold: i < 0,
                maxWidth: width * col.weight / sum - 6),
          )));
      }
      rows.add(pw.TableRow(repeat: i < 0, children: cells));
    }
    final brandHeader = branding == null ? null : await PrintEngine.receiptBrandHeader(branding, width);
    final brandFooter = branding == null ? null : await PrintEngine.receiptBrandFooter(branding, width);
    final doc = pw.Document(
      theme: PrintEngine.receiptPdfTheme,
      title: template.title,
      author: branding?.businessName ?? ((data.fields['business'] ?? '').trim().isNotEmpty
          ? data.fields['business']!.trim()
          : template.title),
    );
    doc.addPage(pw.MultiPage(pageFormat: format, maxPages: 100,
      header: brandHeader == null ? null : (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8), child: brandHeader),
      footer: brandFooter == null ? null : (_) => brandFooter,
      build: (_) => [
      title, ...header, pw.SizedBox(height: 5),
      pw.Table(
        border: pw.TableBorder.all(width: 0.4),
        columnWidths: {
          for (var i = 0; i < columns.length; i++)
            i: pw.FlexColumnWidth(columns[i].weight),
        },
        children: rows,
      ),
      pw.SizedBox(height: 5), ...footer,
    ]));
    return doc.save();
  });

  static Future<Uint8List> imagePdf(Uint8List image, PrinterLayout layout) async {
    if (image.isEmpty || image.length > 10 * 1024 * 1024) {
      throw ArgumentError('Select an image under 10 MB');
    }
    final doc = pw.Document();
    final content = pw.MemoryImage(image);
    doc.addPage(pw.Page(pageFormat: finiteFormat(layout),
      build: (_) => pw.Center(child: pw.Image(content, fit: pw.BoxFit.contain))));
    return doc.save();
  }

  static Future<Uint8List> sample({
    required PrinterLayout layout, required String documentType,
    required bool includeTamil, required bool includeColorStrip,
    String? targetPrinterName,
    String? businessName,
    ReceiptBranding? branding,
  }) {
    final cleanBiz = (businessName ?? '').trim();
    final bizLabel = cleanBiz.isNotEmpty
        ? cleanBiz
        : (includeTamil ? 'My Business · வணிகம்' : 'My Business');
    if (documentType == 'sales' && layout.legacyPreset != null) {
      return PrintEngine.buildTestDocument(preset: layout.legacyPreset!,
          includeTamil: includeTamil, includeColorStrip: includeColorStrip,
          targetPrinterName: targetPrinterName, businessName: cleanBiz,
          branding: branding);
    }
    return render(
      branding: branding,
      layout: layout,
      template: PrintTemplate(
        title: switch (documentType) {
          'purchase' => 'Purchase Invoice - TEST',
          'supplier' => 'Supplier Statement - TEST',
          _ => 'Sales Receipt - TEST',
        },
        headerFields: const {'business': '', 'reference': 'Reference'},
        columns: const [
          PrintColumn('item', 'Description', weight: 3),
          PrintColumn('qty', 'Qty', right: true),
          PrintColumn('amount', 'Amount', weight: 2, right: true),
        ],
        footerFields: const {'total': 'Total', 'note': ''},
      ),
      data: PrintDocumentData(
        fields: {
          'business': bizLabel,
          'reference': 'TEST-001',
          'total': includeTamil ? '₹150.00' : 'Rs. 150.00',
          'note': 'Diagnostic only - not a transaction',
        },
        rows: [
          {'item': includeTamil ? 'தேநீர்' : 'Tea', 'qty': '2', 'amount': '50.00'},
          {'item': 'Coffee', 'qty': '4', 'amount': '100.00'},
        ],
      ),
    );
  }
}
