import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'print_engine.dart';
import 'printer_bluetooth_android.dart';
import 'printer_models.dart';
import 'printer_usb_android.dart';

/// Bounded monochrome raster output preserves locally rendered Tamil, English
/// and numeric glyphs cleanly on 203 DPI thermal heads (e.g. Shreyans KP-307).
/// Uses exact 1:1 pixel-to-dot rasterization (`targetDpiForDots`) with crisp
/// binary thresholding so letter edges print sharp without non-integer
/// downscaling blur or anti-aliasing halo bloat.
/// Appends feed + ESC/POS partial cut when [PrinterProfile.autoCut] is enabled
/// (safely ignored by cutterless handheld printers). No drawer pulse or retry.
abstract final class PrinterEscPosAdapter {
  /// End-of-receipt feed and optional ESC/POS cut sequence.
  /// `ESC d 5` advances paper past the cutter bar so text is never clipped;
  /// `GS V 1` triggers partial/auto cut across Epson, TVS, Rugtek, Xprinter,
  /// Shreyans, Everycom, and Posiflex thermal printers.
  static Uint8List trailerCommands({bool autoCut = true}) => autoCut
      ? Uint8List.fromList(const [0x1b, 0x64, 0x05, 0x1d, 0x56, 0x01])
      : Uint8List.fromList(const [0x0a, 0x0a, 0x0a, 0x0a]);

  /// Computes the exact raster DPI so standard POS thermal PDF widths
  /// (58mm / 80mm / 102mm) rasterize 1:1 onto the printer's native dot grid
  /// (384 / 576 / 832 dots) with zero fractional resampling.
  static double targetDpiForDots(int dots, {double? paperWidthMm}) {
    if (paperWidthMm != null) {
      if (!paperWidthMm.isFinite ||
          paperWidthMm <= 0 ||
          dots < 128 ||
          dots > 1024 ||
          dots % 8 != 0) {
        throw ArgumentError('Invalid paper width or printable dots');
      }
      return dots * 25.4 / paperWidthMm;
    }
    return switch (dots) {
      384 => 384 * 25.4 / 58.0,
      576 => 576 * 25.4 / 80.0,
      832 => 832 * 25.4 / 102.0,
      _ => 203.0,
    };
  }

  static const int _directThreshold = 155;
  static const int _scaledThreshold = 160;

  static Uint8List rasterCommands({
    required Uint8List rgba,
    required int width,
    required int height,
    required int dots,
  }) {
    if (width <= 0 || height <= 0 || width > 4096 || height > 30000 ||
        rgba.length != width * height * 4 ||
        dots < 128 || dots > 1024 || dots % 8 != 0) {
      throw ArgumentError('Invalid receipt raster');
    }
    final stride = dots ~/ 8;
    var lastInk = -1;
    final int scaledHeight;
    final Uint8List packed;

    if (width == dots) {
      // Exact 1:1 native thermal dot path — zero resampling blur.
      scaledHeight = height;
      packed = Uint8List(stride * scaledHeight);
      for (var y = 0; y < scaledHeight; y++) {
        final rowOffset = y * width;
        final dstRow = y * stride;
        for (var x = 0; x < dots; x++) {
          final i = (rowOffset + x) * 4;
          final a = rgba[i + 3];
          if (a == 0) continue;
          final l = (299 * rgba[i] + 587 * rgba[i + 1] + 114 * rgba[i + 2]) ~/ 1000;
          final gray = (l * a + 255 * (255 - a)) ~/ 255;
          if (gray < _directThreshold) {
            packed[dstRow + (x >> 3)] |= 0x80 >> (x & 7);
            lastInk = y;
          }
        }
      }
    } else {
      scaledHeight = (height * dots / width).ceil();
      if (scaledHeight > 30000) throw ArgumentError('Receipt too long');
      packed = Uint8List(stride * scaledHeight);
      // Clean area-average box filter without halo-bloating minGray bias.
      for (var y = 0; y < scaledHeight; y++) {
        final y0 = (y * height) ~/ scaledHeight;
        final y1 = math.max(y0 + 1, ((y + 1) * height) ~/ scaledHeight).clamp(1, height);
        final dstRow = y * stride;
        for (var x = 0; x < dots; x++) {
          final x0 = (x * width) ~/ dots;
          final x1 = math.max(x0 + 1, ((x + 1) * width) ~/ dots).clamp(1, width);
          var sumGray = 0;
          var count = 0;
          for (var sy = y0; sy < y1; sy++) {
            final rowOffset = sy * width;
            for (var sx = x0; sx < x1; sx++) {
              final i = (rowOffset + sx) * 4;
              final l = (299 * rgba[i] + 587 * rgba[i + 1] + 114 * rgba[i + 2]) ~/ 1000;
              final gray = (l * rgba[i + 3] + 255 * (255 - rgba[i + 3])) ~/ 255;
              sumGray += gray;
              count++;
            }
          }
          if ((sumGray ~/ count) < _scaledThreshold) {
            packed[dstRow + (x >> 3)] |= 0x80 >> (x & 7);
            lastInk = y;
          }
        }
      }
    }
    if (lastInk < 0) return Uint8List(0);
    final rows = (lastInk + 9).clamp(1, scaledHeight).toInt();
    final output = BytesBuilder(copy: false);
    for (var y = 0; y < rows; y += 128) {
      final count = (rows - y).clamp(1, 128).toInt();
      output.add([
        0x1d, 0x76, 0x30, 0,
        stride & 255, stride >> 8,
        count & 255, count >> 8,
      ]);
      output.add(Uint8List.sublistView(packed, y * stride, (y + count) * stride));
    }
    return output.takeBytes();
  }

  static Future<Uint8List> encodePdf(
    Uint8List pdf,
    int dots, {
    bool autoCut = true,
    double? paperWidthMm,
  }) async {
    PrintEngine.validatePdf(pdf);
    final output = BytesBuilder(copy: false)..add([0x1b, 0x40]);
    var pages = 0;
    final dpi = targetDpiForDots(dots, paperWidthMm: paperWidthMm);
    await for (final page in Printing.raster(pdf, dpi: dpi)
        .timeout(const Duration(seconds: 25))) {
      if (++pages > 30) throw ArgumentError('Too many receipt pages');
      output.add(rasterCommands(
        rgba: page.pixels,
        width: page.width,
        height: page.height,
        dots: dots,
      ));
      if (output.length > 4 * 1024 * 1024) throw ArgumentError('Receipt exceeds 4 MB');
    }
    if (pages == 0 || output.length == 2) throw StateError('No printable content');
    output.add(trailerCommands(autoCut: autoCut));
    return output.takeBytes();
  }

  static Future<void> sendNetwork({
    required PrinterProfile profile,
    required Uint8List pdf,
    required OutputAuthorization authorize,
  }) async {
    profile.validate();
    if (profile.transport != PrinterTransport.escposNetwork) {
      throw ArgumentError('Not an ESC/POS network profile');
    }
    await authorize();
    final bytes = await encodePdf(pdf, profile.dots, autoCut: profile.autoCut,
        paperWidthMm: profile.layout.format.width / PdfPageFormat.mm);
    await authorize();
    final socket = await Socket.connect(
      profile.endpoint,
      profile.port,
      timeout: const Duration(seconds: 5),
    );
    try {
      socket.add(bytes);
      await socket.flush().timeout(const Duration(seconds: 20));
      await socket.close().timeout(const Duration(seconds: 5));
    } finally {
      socket.destroy();
    }
  }

  static Future<void> sendUsb({
    required PrinterProfile profile,
    required Uint8List pdf,
    required OutputAuthorization authorize,
  }) async {
    profile.validate();
    if (profile.transport != PrinterTransport.escposUsb) {
      throw ArgumentError('Not an ESC/POS USB profile');
    }
    await authorize();
    final granted = await AndroidUsbPrinter.requestPermission(profile.endpoint);
    if (!granted) {
      throw StateError(
        'USB printer permission denied or printer disconnected. Reconnect OTG cable and allow USB access.',
      );
    }
    final bytes = await encodePdf(pdf, profile.dots, autoCut: profile.autoCut,
        paperWidthMm: profile.layout.format.width / PdfPageFormat.mm);
    await authorize();
    await AndroidUsbPrinter.writeBytes(
      endpoint: profile.endpoint,
      bytes: bytes,
    );
  }

  static Future<void> sendBluetooth({
    required PrinterProfile profile,
    required Uint8List pdf,
    required OutputAuthorization authorize,
  }) async {
    profile.validate();
    if (profile.transport != PrinterTransport.escposBluetooth) {
      throw ArgumentError('Not an ESC/POS Bluetooth profile');
    }
    await authorize();
    final granted = await AndroidBluetoothPrinter.requestPermission();
    if (!granted) {
      throw StateError(
        'Bluetooth permission denied. Allow Nearby Devices / Bluetooth access and try again.',
      );
    }
    final bytes = await encodePdf(pdf, profile.dots, autoCut: profile.autoCut,
        paperWidthMm: profile.layout.format.width / PdfPageFormat.mm);
    await authorize();
    await AndroidBluetoothPrinter.writeBytes(
      address: profile.endpoint,
      bytes: bytes,
    );
  }
}
