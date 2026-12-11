import 'dart:io';

import 'package:flutter/services.dart';

/// Represents a physical USB printer attached to an Android device via OTG.
final class UsbPrinterDevice {
  const UsbPrinterDevice({
    required this.endpoint,
    required this.deviceName,
    required this.vendorId,
    required this.productId,
    required this.name,
    required this.manufacturer,
    required this.hasPermission,
    required this.isPrinterClass,
  });

  /// Stable `vvvv:pppp` hex identifier (persists across OTG unplug/replug).
  final String endpoint;
  final String deviceName;
  final int vendorId;
  final int productId;
  final String name;
  final String manufacturer;
  final bool hasPermission;
  final bool isPrinterClass;

  String get displayLabel {
    final cleanName = name.trim();
    final cleanMfg = manufacturer.trim();
    if (cleanName.isNotEmpty &&
        cleanMfg.isNotEmpty &&
        !cleanName.toLowerCase().contains(cleanMfg.toLowerCase())) {
      return '$cleanMfg $cleanName';
    }
    if (cleanName.isNotEmpty) return cleanName;
    if (cleanMfg.isNotEmpty) return '$cleanMfg USB Printer';
    return 'USB Printer ($endpoint)';
  }

  factory UsbPrinterDevice.fromMap(Map<Object?, Object?> map) {
    final vid = (map['vendorId'] as num?)?.toInt() ?? 0;
    final pid = (map['productId'] as num?)?.toInt() ?? 0;
    final ep =
        (map['endpoint'] as String?)?.trim().toLowerCase() ??
        '${vid.toRadixString(16).padLeft(4, '0')}:${pid.toRadixString(16).padLeft(4, '0')}';
    return UsbPrinterDevice(
      endpoint: ep,
      deviceName: (map['deviceName'] as String?) ?? '',
      vendorId: vid,
      productId: pid,
      name: (map['productName'] as String?) ?? '',
      manufacturer: (map['manufacturerName'] as String?) ?? '',
      hasPermission: map['hasPermission'] == true,
      isPrinterClass: map['isPrinterClass'] == true,
    );
  }
}

/// Native Android `UsbManager` MethodChannel bridge (`kallah/usb_printer`).
abstract final class AndroidUsbPrinter {
  static const _channel = MethodChannel('kallah/usb_printer');

  static bool get isSupported => Platform.isAndroid;

  static Future<List<UsbPrinterDevice>> listPrinters() async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeMethod<List<Object?>>('listUsbPrinters');
    if (raw == null || raw.isEmpty) return const [];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(UsbPrinterDevice.fromMap)
        .toList(growable: false);
  }

  static Future<bool> requestPermission(String endpoint) async {
    if (!isSupported) return false;
    final granted = await _channel.invokeMethod<bool>('requestPermission', {
      'endpoint': endpoint.trim().toLowerCase(),
    });
    return granted == true;
  }

  static Future<void> writeBytes({
    required String endpoint,
    required Uint8List bytes,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Direct USB printing is only available on Android');
    }
    if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
      throw ArgumentError('Invalid USB print payload size');
    }
    await _channel.invokeMethod<void>('writeBytes', {
      'endpoint': endpoint.trim().toLowerCase(),
      'bytes': bytes,
    });
  }
}
