import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'secret_db_service.dart';

/// Streaming UTF-8 CSV and ZIP32 writer. The exports are intentionally
/// unencrypted and must be saved only after the owner confirms the warning.
class SecretDbExportService {
  const SecretDbExportService(this.service);
  final SecretDbService service;

  Future<File> selectedCsv(String name, Directory directory) async {
    await directory.create(recursive: true);
    final output = File('${directory.path}/${_safe(name)}.csv');
    final sink = output.openWrite();
    try {
      await _writeCsv(name, (bytes) async => sink.add(bytes));
      await sink.flush();
    } finally {
      await sink.close();
    }
    return output;
  }

  Future<File> allTablesZip(Directory directory) async {
    await directory.create(recursive: true);
    final names = await service.tableNames();
    if (names.isEmpty) throw StateError('No SQLite tables found');
    final time = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
    final output = File('${directory.path}/kallah_all_tables_$time.zip');
    final writer = await output.open(mode: FileMode.write);
    final files = <_Entry>[];
    try {
      for (var i = 0; i < names.length; i++) {
        final table = names[i];
        final filename = '${i.toString().padLeft(3, '0')}_${_safe(table)}.csv';
        final filenameBytes = utf8.encode(filename);
        final offset = await writer.position();
        await writer.writeFrom(_localHeader(filenameBytes.length));
        await writer.writeFrom(filenameBytes);
        var crc = 0xFFFFFFFF;
        var length = 0;
        await _writeCsv(table, (bytes) async {
          crc = _crc32(crc, bytes);
          length += bytes.length;
          if (length > 0xFFFFFFFF) throw StateError('ZIP32 CSV limit exceeded');
          await writer.writeFrom(bytes);
        });
        crc = (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
        await writer.writeFrom(_descriptor(crc, length));
        files.add(_Entry(filenameBytes, offset, length, crc));
      }
      final directoryOffset = await writer.position();
      for (final file in files) {
        await writer.writeFrom(_centralRecord(file));
        await writer.writeFrom(file.filename);
      }
      final directoryLength = await writer.position() - directoryOffset;
      if (files.length > 65535 || directoryOffset > 0xFFFFFFFF ||
          directoryLength > 0xFFFFFFFF) {
        throw StateError('ZIP32 archive limit exceeded');
      }
      await writer.writeFrom(_endRecord(files.length, directoryLength, directoryOffset));
      await writer.flush();
    } catch (_) {
      await writer.close();
      if (await output.exists()) await output.delete();
      rethrow;
    }
    await writer.close();
    return output;
  }

  Future<void> _writeCsv(String name,
      Future<void> Function(List<int> bytes) writer) async {
    final info = await service.table(name);
    await writer(utf8.encode('${info.columns.map((c) => _csv(c.name)).join(',')}\r\n'));
    var page = 0;
    while (true) {
      final rows = await service.browse(name, page: page, limit: 200);
      for (final row in rows.rows) {
        final cells = info.columns.map((column) {
          final data = row[column.name];
          return _csv(data is List<int> ? base64Encode(data) : (data?.toString() ?? ''));
        }).join(',');
        await writer(utf8.encode('$cells\r\n'));
      }
      if (!rows.hasNext) break;
      page++;
    }
  }

  static String _csv(String value) {
    var safe = value;
    if (safe.isNotEmpty && '=+@'.contains(safe[0])) safe = "'$safe";
    if (safe.contains(RegExp(r'[,\r\n"]'))) {
      return '"${safe.replaceAll('"', '""')}"';
    }
    return safe;
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_\-.]'), '_');

  static int _crc32(int value, List<int> bytes) {
    var crc = value;
    for (final byte in bytes) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
      }
    }
    return crc;
  }

  static List<int> _localHeader(int nameLength) {
    final b = ByteData(30);
    b.setUint32(0, 0x04034B50, Endian.little);
    b.setUint16(4, 20, Endian.little);
    b.setUint16(6, 0x0808, Endian.little);
    b.setUint16(8, 0, Endian.little);
    b.setUint16(26, nameLength, Endian.little);
    return b.buffer.asUint8List();
  }
  static List<int> _descriptor(int crc, int size) {
    final b = ByteData(16);
    b.setUint32(0, 0x08074B50, Endian.little);
    b.setUint32(4, crc, Endian.little);
    b.setUint32(8, size, Endian.little);
    b.setUint32(12, size, Endian.little);
    return b.buffer.asUint8List();
  }
  static List<int> _centralRecord(_Entry file) {
    final b = ByteData(46);
    b.setUint32(0, 0x02014B50, Endian.little);
    b.setUint16(4, 20, Endian.little);
    b.setUint16(6, 20, Endian.little);
    b.setUint16(8, 0x0808, Endian.little);
    b.setUint16(10, 0, Endian.little);
    b.setUint32(16, file.crc, Endian.little);
    b.setUint32(20, file.size, Endian.little);
    b.setUint32(24, file.size, Endian.little);
    b.setUint16(28, file.filename.length, Endian.little);
    b.setUint32(42, file.offset, Endian.little);
    return b.buffer.asUint8List();
  }
  static List<int> _endRecord(int count, int size, int offset) {
    final b = ByteData(22);
    b.setUint32(0, 0x06054B50, Endian.little);
    b.setUint16(8, count, Endian.little);
    b.setUint16(10, count, Endian.little);
    b.setUint32(12, size, Endian.little);
    b.setUint32(16, offset, Endian.little);
    return b.buffer.asUint8List();
  }
}
class _Entry {
  const _Entry(this.filename, this.offset, this.size, this.crc);
  final List<int> filename;
  final int offset;
  final int size;
  final int crc;
}
