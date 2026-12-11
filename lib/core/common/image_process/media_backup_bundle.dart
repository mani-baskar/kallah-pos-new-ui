import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Pure-Dart self-contained binary bundle (`KMBA` + GZip) that packages an
/// encrypted SQLCipher backup `.db`, its `manifest.json`, and the complete
/// local `kallah_media/` directory (originals + thumbnails + local history)
/// into a single exportable `.kallahbackup` file.
///
/// Format (before GZip):
///   [4 bytes magic: 'KMBA']
///   [4 bytes big-endian uint32: header JSON byte length]
///   [N bytes UTF-8 JSON: {"schema":1,"entries":[{"path":"...","size":123},...]}]
///   [concatenated raw file payloads in exact entry order]
abstract final class MediaBackupBundle {
  static const List<int> _magic = <int>[0x4b, 0x4d, 0x42, 0x41]; // 'KMBA'
  static const int _maxBundleUncompressedBytes = 512 * 1024 * 1024; // 512 MB cap
  static const int _maxFiles = 50000;

  /// Returns true if [bytes] looks like a GZip-compressed `KMBA` bundle.
  static bool isBundleBytes(Uint8List bytes) {
    if (bytes.length < 18) return false;
    // Standard GZip magic header: 0x1f 0x8b
    if (bytes[0] != 0x1f || bytes[1] != 0x8b) return false;
    try {
      final raw = gzip.decode(bytes);
      return raw.length >= 8 &&
          raw[0] == _magic[0] &&
          raw[1] == _magic[1] &&
          raw[2] == _magic[2] &&
          raw[3] == _magic[3];
    } catch (_) {
      return false;
    }
  }

  /// Packs [dbFile], optional [manifestFile], and all files inside [mediaRoot]
  /// (if it exists) into a single GZip-compressed `.kallahbackup` byte payload.
  static Future<Uint8List> pack({
    required File dbFile,
    File? manifestFile,
    required Directory mediaRoot,
  }) async {
    if (!await dbFile.exists()) {
      throw StateError('Backup database file is missing: ${dbFile.path}');
    }
    final entries = <({String relPath, Uint8List bytes})>[];
    final dbBytes = await dbFile.readAsBytes();
    entries.add((relPath: 'db/${p.basename(dbFile.path)}', bytes: dbBytes));

    if (manifestFile != null && await manifestFile.exists()) {
      entries.add((
        relPath: 'manifest.json',
        bytes: await manifestFile.readAsBytes(),
      ));
    }

    if (await mediaRoot.exists()) {
      final rootPath = p.normalize(mediaRoot.path);
      final mediaFiles = <File>[];
      await for (final entity in mediaRoot.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) mediaFiles.add(entity);
      }
      mediaFiles.sort((a, b) => a.path.compareTo(b.path));
      for (final file in mediaFiles) {
        final rel = p.relative(file.path, from: rootPath);
        final posixRel = rel.replaceAll('\\', '/');
        if (posixRel.isEmpty ||
            posixRel.startsWith('/') ||
            posixRel.contains('..')) {
          continue;
        }
        entries.add((
          relPath: 'kallah_media/$posixRel',
          bytes: await file.readAsBytes(),
        ));
      }
    }

    return _encodeEntries(entries);
  }

  /// Packs only the [mediaRoot] directory into a compact `media_bundle.kmba`
  /// file inside a local backup snapshot directory.
  static Future<int> packMediaOnly({
    required Directory mediaRoot,
    required File destinationFile,
  }) async {
    final entries = <({String relPath, Uint8List bytes})>[];
    if (await mediaRoot.exists()) {
      final rootPath = p.normalize(mediaRoot.path);
      final mediaFiles = <File>[];
      await for (final entity in mediaRoot.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) mediaFiles.add(entity);
      }
      mediaFiles.sort((a, b) => a.path.compareTo(b.path));
      for (final file in mediaFiles) {
        final rel = p.relative(file.path, from: rootPath).replaceAll('\\', '/');
        if (rel.isEmpty || rel.startsWith('/') || rel.contains('..')) {
          continue;
        }
        entries.add((
          relPath: 'kallah_media/$rel',
          bytes: await file.readAsBytes(),
        ));
      }
    }
    if (entries.isEmpty) return 0;
    final packed = _encodeEntries(entries);
    await destinationFile.parent.create(recursive: true);
    await destinationFile.writeAsBytes(packed, flush: true);
    return entries.length;
  }

  /// Unpacks a `.kallahbackup` or `media_bundle.kmba` payload into:
  /// - [extractDbTo] (if a `db/...` entry exists and [extractDbTo] is provided)
  /// - [extractManifestTo] (if `manifest.json` exists and provided)
  /// - [mediaRoot] (all `kallah_media/...` entries, creating folders safely)
  static Future<({int mediaFilesRestored, String? dbFileName})> unpack({
    required Uint8List bundleBytes,
    required Directory mediaRoot,
    Directory? extractDbDir,
    File? extractManifestTo,
  }) async {
    final decoded = Uint8List.fromList(gzip.decode(bundleBytes));
    if (decoded.length < 8 ||
        decoded[0] != _magic[0] ||
        decoded[1] != _magic[1] ||
        decoded[2] != _magic[2] ||
        decoded[3] != _magic[3]) {
      throw const FormatException('Not a valid KALLAH media backup bundle');
    }
    final headerLen = ByteData.sublistView(decoded, 4, 8).getUint32(0);
    if (headerLen == 0 || 8 + headerLen > decoded.length) {
      throw const FormatException('Corrupted backup bundle header');
    }
    final headerJson = jsonDecode(
      utf8.decode(Uint8List.sublistView(decoded, 8, 8 + headerLen)),
    );
    if (headerJson is! Map || headerJson['entries'] is! List) {
      throw const FormatException('Invalid backup bundle manifest');
    }
    final rawEntries = headerJson['entries'] as List;
    if (rawEntries.length > _maxFiles) {
      throw const FormatException('Backup bundle exceeds file limit');
    }

    var offset = 8 + headerLen;
    var mediaCount = 0;
    String? dbFileName;
    final normalizedMediaRoot = p.normalize(mediaRoot.path);

    for (final item in rawEntries) {
      if (item is! Map) {
        throw const FormatException('Malformed bundle entry');
      }
      final relPath = item['path']?.toString() ?? '';
      final size = (item['size'] as num?)?.toInt() ?? -1;
      if (relPath.isEmpty ||
          size < 0 ||
          offset + size > decoded.length ||
          relPath.contains('..') ||
          relPath.startsWith('/')) {
        throw const FormatException('Unsafe or truncated backup entry');
      }
      final payload = Uint8List.sublistView(decoded, offset, offset + size);
      offset += size;

      if (relPath == 'manifest.json' && extractManifestTo != null) {
        await extractManifestTo.parent.create(recursive: true);
        await extractManifestTo.writeAsBytes(payload, flush: true);
      } else if (relPath.startsWith('db/') && extractDbDir != null) {
        final name = p.basename(relPath);
        if (name.isEmpty || name == '.' || name == '..') continue;
        await extractDbDir.create(recursive: true);
        await File(p.join(extractDbDir.path, name))
            .writeAsBytes(payload, flush: true);
        dbFileName = name;
      } else if (relPath.startsWith('kallah_media/')) {
        final subRel = relPath.substring('kallah_media/'.length);
        final parts = subRel.split('/').where((s) => s.isNotEmpty).toList();
        if (parts.isEmpty || parts.any((s) => s == '.' || s == '..')) {
          continue;
        }
        final targetPath = p.normalize(p.joinAll([normalizedMediaRoot, ...parts]));
        if (!p.isWithin(normalizedMediaRoot, targetPath)) {
          throw const FormatException('Path traversal blocked during media restore');
        }
        final outFile = File(targetPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(payload, flush: true);
        mediaCount++;
      }
    }

    return (mediaFilesRestored: mediaCount, dbFileName: dbFileName);
  }

  static Uint8List _encodeEntries(
    List<({String relPath, Uint8List bytes})> entries,
  ) {
    var totalPayload = 0;
    final metaEntries = <Map<String, Object?>>[];
    for (final e in entries) {
      totalPayload += e.bytes.length;
      if (totalPayload > _maxBundleUncompressedBytes) {
        throw StateError('Backup bundle exceeds 512 MB limit');
      }
      metaEntries.add({'path': e.relPath, 'size': e.bytes.length});
    }
    final headerBytes = utf8.encode(
      jsonEncode({'schema': 1, 'entries': metaEntries}),
    );
    final lengthPrefix = ByteData(4)..setUint32(0, headerBytes.length);

    final builder = BytesBuilder(copy: false)
      ..add(_magic)
      ..add(lengthPrefix.buffer.asUint8List())
      ..add(headerBytes);
    for (final e in entries) {
      builder.add(e.bytes);
    }
    return Uint8List.fromList(gzip.encode(builder.takeBytes()));
  }
}
