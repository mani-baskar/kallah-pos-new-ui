import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../print/print_engine.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Encodes identifiers only. Creating a label never changes a product barcode
/// or infers a product identity from an arbitrary scanned URL.
enum CodeFormat { code128, ean13, qr }

abstract final class BarcodeEngine {
  static pw.Barcode encoder(CodeFormat format) => switch (format) {
    CodeFormat.code128 => pw.Barcode.code128(),
    CodeFormat.ean13 => pw.Barcode.ean13(),
    CodeFormat.qr => pw.Barcode.qrCode(),
  };

  static void validate(String value, CodeFormat format) {
    if (value.isEmpty ||
        value != value.trim() ||
        value.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        utf8.encode(value).length > (format == CodeFormat.qr ? 1024 : 128)) {
      throw const FormatException(
        'Code is empty, too long, or contains control characters',
      );
    }
    if (format == CodeFormat.ean13) {
      if (!RegExp(r'^\d{13}$').hasMatch(value)) {
        throw const FormatException(
          'EAN-13 requires 13 digits including its check digit',
        );
      }
      final digits = value.codeUnits.map((v) => v - 48).toList();
      var sum = 0;
      for (var i = 0; i < 12; i++) {
        sum += digits[i] * (i.isEven ? 1 : 3);
      }
      if ((10 - sum % 10) % 10 != digits.last) {
        throw const FormatException('EAN-13 check digit is invalid');
      }
    }
    encoder(format).verify(value);
  }

  static Future<void> previewLabel({
    required BuildContext context,
    required String value,
    required String title,
    required OutputAuthorization authorize,
    String? businessName,
    String? price,
    CodeFormat initialFormat = CodeFormat.code128,
  }) async {
    var format = initialFormat;
    var copies = 1;
    final choice = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) => AlertDialog(
          title: Text('Label · $title'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value),
              DropdownButtonFormField<CodeFormat>(
                isExpanded: true,
                initialValue: format,
                decoration: const InputDecoration(labelText: 'Code format'),
                items: [
                  for (final item in CodeFormat.values)
                    DropdownMenuItem(value: item, child: Text(item.name)),
                ],
                onChanged: (value) => setDialogState(() => format = value!),
              ),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: copies,
                decoration: const InputDecoration(labelText: 'Copies'),
                items: [
                  for (final count in [1, 2, 5, 10, 20, 50, 100])
                    DropdownMenuItem(value: count, child: Text('$count')),
                ],
                onChanged: (value) => setDialogState(() => copies = value!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Preview'),
            ),
          ],
        ),
      ),
    );
    if (choice != true) return;
    await authorize();
    final bytes = await labelPdf(
      value: value,
      title: title,
      format: format,
      copies: copies,
      businessName: businessName,
      price: price,
    );
    if (!context.mounted) return;
    await PrintEngine.preview(
      context: context,
      bytes: bytes,
      name: 'Label $title',
      authorize: authorize,
      format: PdfPageFormat(50 * PdfPageFormat.mm, 25 * PdfPageFormat.mm),
    );
  }

  static Future<Uint8List> labelPdf({
    required String value,
    required String title,
    CodeFormat format = CodeFormat.code128,
    int copies = 1,
    double widthMm = 50,
    double heightMm = 25,
    String? price,
    String? businessName,
  }) async {
    validate(value, format);
    if (copies < 1 ||
        copies > 100 ||
        !widthMm.isFinite ||
        !heightMm.isFinite ||
        widthMm < 30 ||
        widthMm > 110 ||
        heightMm < 25 ||
        heightMm > 150) {
      throw ArgumentError('Invalid label size or copy count');
    }
    if (format != CodeFormat.qr) {
      final bars = encoder(format)
          .make(
            value,
            width: (widthMm - 4) * PdfPageFormat.mm - 14,
            height: 20,
            drawText: false,
          )
          .whereType<pw.BarcodeBar>()
          .where((bar) => bar.black);
      if (bars.any((bar) => bar.width < 0.19 * PdfPageFormat.mm)) {
        throw const FormatException(
          'Code is too long for this label. Select QR or use a wider label.',
        );
      }
    }
    final titleWidget = await PrintEngine.localText(
      title,
      size: 8,
      maxWidth: (widthMm - 4) * PdfPageFormat.mm,
    );
    final businessWidget = businessName == null
        ? null
        : await PrintEngine.localText(
            businessName,
            size: 7,
            maxWidth: (widthMm - 4) * PdfPageFormat.mm,
          );
    final document = pw.Document(title: 'KALLAH label');
    final pageFormat = PdfPageFormat(
      widthMm * PdfPageFormat.mm,
      heightMm * PdfPageFormat.mm,
      marginAll: 2 * PdfPageFormat.mm,
    );
    for (var i = 0; i < copies; i++) {
      document.addPage(
        pw.Page(
          pageFormat: pageFormat,
          build: (_) => pw.Column(
            children: [
              ?businessWidget,
              titleWidget,
              pw.SizedBox(height: 2),
              pw.Expanded(
                child: pw.BarcodeWidget(
                  data: value,
                  barcode: encoder(format),
                  drawText: false,
                  padding: const pw.EdgeInsets.symmetric(horizontal: 7),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                format == CodeFormat.qr ? 'QR code' : value,
                maxLines: 1,
                style: const pw.TextStyle(fontSize: 6),
              ),
              if (price != null)
                pw.Text(price, style: const pw.TextStyle(fontSize: 8)),
            ],
          ),
        ),
      );
    }
    return document.save();
  }
}
