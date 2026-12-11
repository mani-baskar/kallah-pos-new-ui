import 'dart:typed_data';
import 'print_engine.dart';
import 'printer_device_discovery.dart';
import 'printer_escpos_adapter.dart';
import 'printer_layout_renderer.dart';
import 'printer_models.dart';

abstract final class PrinterService {
  /// Saved preference first; otherwise a matching OS queue.
  /// An unavailable saved queue fails instead of silently rerouting.
  static PrinterProfile resolve({
    required PrinterLayout layout,
    required Map<PrinterLayout, PrinterProfile> defaults,
    required List<DiscoveredPrinter> installed,
  }) {
    final saved = defaults[layout];
    if (saved != null) {
      saved.validate();
      if (saved.layout != layout) throw StateError('Saved layout mismatch');
      return saved;
    }
    for (final device in installed) {
      if (device.isAvailable && layout.matches(device)) {
        return PrinterProfile.queue(layout, device);
      }
    }
    return PrinterProfile.dialog(layout);
  }

  static Future<bool> submit({
    required PrinterLayout layout, required PrinterProfile profile,
    required Uint8List bytes, required String name,
    required OutputAuthorization authorize,
  }) async {
    profile.validate();
    if (profile.layout != layout) throw ArgumentError('Printer layout mismatch');
    PrintEngine.validatePdf(bytes);
    await authorize();
    switch (profile.transport) {
      case PrinterTransport.escposNetwork:
        await PrinterEscPosAdapter.sendNetwork(
            profile: profile, pdf: bytes, authorize: authorize);
        return true;
      case PrinterTransport.escposUsb:
        await PrinterEscPosAdapter.sendUsb(
            profile: profile, pdf: bytes, authorize: authorize);
        return true;
      case PrinterTransport.escposBluetooth:
        await PrinterEscPosAdapter.sendBluetooth(
            profile: profile, pdf: bytes, authorize: authorize);
        return true;
      case PrinterTransport.systemDialog:
        return PrintEngine.printPdf(bytes: bytes, name: name,
            authorize: authorize, format: layout.format);
      case PrinterTransport.systemQueue:
        final devices = await PrinterDeviceDiscovery.installedPrinters();
        final matches = devices.where((d) =>
            d.url == profile.endpoint && d.isAvailable && layout.matches(d));
        if (matches.isEmpty || !(await PrintEngine.capabilities()).directPrint) {
          throw StateError('Saved printer unavailable; select another printer');
        }
        return PrintEngine.printToPrinter(bytes: bytes, name: name,
            authorize: authorize, printer: matches.first.printer,
            format: layout.format);
    }
  }

  static Future<bool> printDocument({
    required PrinterLayout layout, required PrintTemplate template,
    required PrintDocumentData data,
    required Map<PrinterLayout, PrinterProfile> defaults,
    required String name, required OutputAuthorization authorize,
    ReceiptBranding? branding,
  }) async {
    await authorize();
    final profile = resolve(layout: layout, defaults: defaults,
        installed: await PrinterDeviceDiscovery.installedPrinters());
    final bytes = await PrinterLayoutRenderer.render(
        layout: layout, template: template, data: data, branding: branding);
    return submit(layout: layout, profile: profile, bytes: bytes,
        name: name, authorize: authorize);
  }
}
