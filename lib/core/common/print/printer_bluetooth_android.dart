import 'dart:io';

import 'package:flutter/services.dart';

/// Represents a paired Bluetooth Classic (SPP) printer on Android.
final class BluetoothPrinterDevice {
  const BluetoothPrinterDevice({
    required this.name,
    required this.address,
    required this.isPrinterClass,
  });

  final String name;
  final String address; // MAC address e.g. AA:BB:CC:DD:EE:FF
  final bool isPrinterClass;

  String get displayLabel =>
      name.trim().isNotEmpty ? name.trim() : 'Bluetooth Printer ($address)';

  factory BluetoothPrinterDevice.fromMap(Map<Object?, Object?> map) =>
      BluetoothPrinterDevice(
        name: (map['name'] as String?) ?? '',
        address: ((map['address'] as String?) ?? '').trim().toUpperCase(),
        isPrinterClass: map['isPrinterClass'] == true,
      );
}

/// Native Android Bluetooth Classic SPP MethodChannel bridge (`kallah/bt_printer`).
abstract final class AndroidBluetoothPrinter {
  static const _channel = MethodChannel('kallah/bt_printer');

  static bool get isSupported => Platform.isAndroid;

  static Future<bool> hasPermission() async {
    if (!isSupported) return false;
    final ok = await _channel.invokeMethod<bool>('hasPermission');
    return ok == true;
  }

  static Future<bool> requestPermission() async {
    if (!isSupported) return false;
    final ok = await _channel.invokeMethod<bool>('requestPermission');
    return ok == true;
  }

  static Future<List<BluetoothPrinterDevice>> listPairedPrinters() async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeMethod<List<Object?>>('listPairedPrinters');
    if (raw == null || raw.isEmpty) return const [];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(BluetoothPrinterDevice.fromMap)
        .where((d) => d.address.isNotEmpty)
        .toList(growable: false);
  }

  static Future<void> writeBytes({
    required String address,
    required Uint8List bytes,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Direct Bluetooth printing is only available on Android');
    }
    if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
      throw ArgumentError('Invalid Bluetooth print payload size');
    }
    await _channel.invokeMethod<void>('writeBytes', {
      'address': address.trim().toUpperCase(),
      'bytes': bytes,
    });
  }
}
