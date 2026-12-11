import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../config/app_environment.dart';
import '../sync/sync_policy.dart';
import '../print/print_engine.dart';
import '../print/printer_models.dart';
import 'image_prompt_builder.dart';

/// One curated photo returned from the server's R2 catalog (`catalog/products/`
/// or `catalog/categories/`). Always stores the original file in R2; once
/// selected by the user, the original is downloaded and processed locally so
/// the POS renders only from local disk offline.
class OnlineCatalogPhoto {
  const OnlineCatalogPhoto({
    required this.objectKey,
    required this.title,
    required this.extension,
    required this.sizeBytes,
    required this.downloadUrl,
  });

  final String objectKey;
  final String title;
  final String extension;
  final int sizeBytes;
  final String downloadUrl;

  factory OnlineCatalogPhoto.fromJson(Map<String, dynamic> json) =>
      OnlineCatalogPhoto(
        objectKey: json['object_key']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        extension: json['extension']?.toString() ?? 'jpg',
        sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
        downloadUrl: json['download_url']?.toString() ?? '',
      );
}

/// One locally retained image revision in an entity's offline history.
class LocalMediaHistoryEntry {
  const LocalMediaHistoryEntry({
    required this.sha256,
    required this.extension,
    required this.originalFile,
    required this.windowsThumbFile,
    required this.mobileThumbFile,
    required this.addedAtMs,
    required this.source,
    this.resolvedOriginalPath = '',
    this.resolvedThumbPath = '',
    this.isActive = false,
  });

  final String sha256;
  final String extension;
  final String originalFile;
  final String windowsThumbFile;
  final String mobileThumbFile;
  final int addedAtMs;
  final String source; // 'local' | 'sync' | 'catalog'
  final String resolvedOriginalPath;
  final String resolvedThumbPath;
  final bool isActive;

  Map<String, Object?> toJson() => {
    'sha256': sha256,
    'extension': extension,
    'original_file': originalFile,
    'win_file': windowsThumbFile,
    'mob_file': mobileThumbFile,
    'added_at_ms': addedAtMs,
    'source': source,
  };

  factory LocalMediaHistoryEntry.fromJson(Map<String, dynamic> json) =>
      LocalMediaHistoryEntry(
        sha256: (json['sha256']?.toString() ?? '').toLowerCase(),
        extension: (json['extension']?.toString() ?? 'jpg').toLowerCase(),
        originalFile: json['original_file']?.toString() ?? '',
        windowsThumbFile: json['win_file']?.toString() ?? '',
        mobileThumbFile: json['mob_file']?.toString() ?? '',
        addedAtMs: (json['added_at_ms'] as num?)?.toInt() ?? 0,
        source: json['source']?.toString() ?? 'local',
      );
}

/// Local per-entity media sync & history state persisted in `meta.json`.
class LocalEntityMediaMeta {
  const LocalEntityMediaMeta({
    required this.entityKind,
    required this.entityUid,
    this.entityName = '',
    required this.activeSha256,
    required this.activeExtension,
    required this.activeUpdatedAtMs,
    required this.pendingUpload,
    this.thumbVersion = 1,
    this.r2ObjectKey,
    this.history = const [],
  });

  final String entityKind;
  final String entityUid;
  final String entityName;
  final String activeSha256;
  final String activeExtension;
  final int activeUpdatedAtMs;
  final bool pendingUpload;
  final int thumbVersion;
  final String? r2ObjectKey;
  final List<LocalMediaHistoryEntry> history;

  Map<String, Object?> toJson() => {
    'schema': 1,
    'thumb_version': thumbVersion,
    'entity_kind': entityKind,
    'entity_uid': entityUid,
    if (entityName.isNotEmpty) 'entity_name': entityName,
    'active_sha256': activeSha256,
    'active_extension': activeExtension,
    'active_updated_at_ms': activeUpdatedAtMs,
    'pending_upload': pendingUpload,
    if (r2ObjectKey != null && r2ObjectKey!.isNotEmpty)
      'r2_object_key': r2ObjectKey,
    'history': history.map((e) => e.toJson()).toList(growable: false),
  };

  factory LocalEntityMediaMeta.fromJson(Map<String, dynamic> json) {
    final rawHistory = (json['history'] as List?) ?? const [];
    return LocalEntityMediaMeta(
      entityKind: json['entity_kind']?.toString() ?? '',
      entityUid: json['entity_uid']?.toString() ?? '',
      entityName: (json['entity_name']?.toString() ?? '').trim(),
      activeSha256: (json['active_sha256']?.toString() ?? '').toLowerCase(),
      activeExtension: (json['active_extension']?.toString() ?? '')
          .toLowerCase(),
      activeUpdatedAtMs: (json['active_updated_at_ms'] as num?)?.toInt() ?? 0,
      pendingUpload: json['pending_upload'] == true,
      thumbVersion: (json['thumb_version'] as num?)?.toInt() ?? 1,
      r2ObjectKey: json['r2_object_key']?.toString(),
      history: rawHistory
          .whereType<Map>()
          .map(
            (m) => LocalMediaHistoryEntry.fromJson(
              m.map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
          .where((e) => e.sha256.isNotEmpty && e.originalFile.isNotEmpty)
          .toList(growable: false),
    );
  }
}

/// Result of processing an uploaded/selected image through [ImageProcessEngine].
class ProcessedEntityImage {
  const ProcessedEntityImage({
    required this.entityKind,
    required this.entityUid,
    required this.originalPath,
    required this.windowsThumbPath,
    required this.mobileThumbPath,
    this.sha256 = '',
    this.extension = 'jpg',
  });

  final String entityKind;
  final String entityUid;
  final String originalPath;
  final String windowsThumbPath;
  final String mobileThumbPath;
  final String sha256;
  final String extension;

  /// Returns the platform-appropriate thumbnail path (Windows 256px vs Mobile 160px),
  /// falling back to the original if a thumbnail file is missing.
  String get preferredThumbPath {
    if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      if (File(windowsThumbPath).existsSync()) return windowsThumbPath;
    } else {
      if (File(mobileThumbPath).existsSync()) return mobileThumbPath;
    }
    return originalPath;
  }

  Map<String, Object?> toJson() => {
    'entity_kind': entityKind,
    'entity_uid': entityUid,
    'original_path': originalPath,
    'windows_thumb_path': windowsThumbPath,
    'mobile_thumb_path': mobileThumbPath,
  };
}

/// Centralized cross-module image processing engine (`lib/core/common/image_process/`).
///
/// Handles every entity image across KALLAH POS (categories, products, customers,
/// suppliers, staff/employees, assets, expenses, branches):
/// 1. Saves the original image under `<app_docs>/kallah_media/<entityKind>/<uid>/original.<ext>`.
/// 2. Center-crops and compresses a **Windows desktop thumbnail** (`thumb_win.png`, 256×256).
/// 3. Center-crops and compresses a **Mobile thumbnail** (`thumb_mob.png`, 160×160).
/// 4. Provides smart default [IconData] & accent color fallback when no image is set.
class ImageProcessEngine {
  ImageProcessEngine({Future<Directory> Function()? documentsDirectory})
    : _documentsDirectory =
          documentsDirectory ?? AppEnvironment.documentsDirectory;
  ImageProcessEngine._() : this();
  final Future<Directory> Function() _documentsDirectory;
  static final ImageProcessEngine instance = ImageProcessEngine._();

  static const int windowsThumbSize = 512;
  static const int mobileThumbSize = 480;
  static const int currentThumbVersion = 2;
  static const int maxHistoryEntries = 10;
  final Set<String> _upgradedThumbKeys = <String>{};

  /// Optional background sync nudge invoked when a non-draft local image is
  /// saved, switched from history, or removed. Wired by [MediaSyncService].
  void Function(String entityKind, String entityUid)? onLocalMediaChanged;

  /// Optional online catalog search & download hooks wired by [MediaSyncService].
  Future<List<OnlineCatalogPhoto>> Function({
    required String entityKind,
    required String query,
    int limit,
  })?
  onlineCatalogSearch;

  Future<ProcessedEntityImage> Function({
    required OnlineCatalogPhoto photo,
    required String entityKind,
    required String entityUid,
    String? entityName,
  })?
  onlineCatalogDownload;

  /// Validates that an entity name is meaningfully entered before allowing
  /// image upload or online catalog fetch (supports English & Tamil names).
  static bool isValidEntityName(String? raw) {
    final clean = (raw ?? '').trim();
    if (clean.length < 2) return false;
    final meaningful = clean.replaceAll(RegExp(r'[\s_\-.,/\\|!@#$%^&*()+=:;?"<>~`]+'), '');
    return meaningful.length >= 2;
  }

  /// Converts a human entity name (e.g. "Masala Tea 100ml") into a clean,
  /// filesystem & R2-safe slug (`masala_tea_100ml`), falling back to [fallback].
  static String sanitizeNameSlug(String? name, {required String fallback}) {
    final tokens = RegExp(r'[a-z0-9]+')
        .allMatches((name ?? '').trim().toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (tokens.isEmpty) return fallback;
    final joined = tokens.join('_');
    final clipped = joined.length > 48 ? joined.substring(0, 48) : joined;
    final trimmed = clipped.replaceAll(RegExp(r'^_+|_+$'), '');
    return trimmed.isEmpty ? fallback : trimmed;
  }

  /// Returns the root `<app_docs>/kallah_media` directory used for backups.
  Future<Directory> mediaRootDirectory() async {
    final docs = await _documentsDirectory();
    return Directory(p.join(docs.path, 'kallah_media'));
  }

  /// Clears in-memory path caches and bumps [version] after a backup restore.
  void reloadAllCaches() {
    for (final cached in _resolvedCache.values) {
      if (cached != null && cached.isNotEmpty) {
        _evictFile(cached);
      }
    }
    _resolvedCache.clear();
    version.value = version.value + 1;
  }

  /// Incremented whenever any entity image is saved, promoted, or cleared so
  /// all visible [EntityImageAvatar] widgets refresh immediately.
  final ValueNotifier<int> version = ValueNotifier<int>(0);
  final Map<String, String?> _resolvedCache = <String, String?>{};

  String _cacheKey(String entityKind, String entityUid) =>
      '${entityKind.toLowerCase()}::$entityUid';

  void _evictFile(String path) {
    try {
      FileImage(File(path)).evict();
    } catch (_) {}
  }

  void _notifyChanged(
    String entityKind,
    String entityUid, [
    String? thumbPath,
  ]) {
    _resolvedCache[_cacheKey(entityKind, entityUid)] = thumbPath;
    version.value = version.value + 1;
  }

  /// Synchronous cache lookup for already-resolved entity thumbnails.
  String? cachedPathSync(String entityKind, String entityUid) =>
      _resolvedCache[_cacheKey(entityKind, entityUid)];

  /// Whether this entity has already been resolved into the in-memory cache.
  bool hasCached(String entityKind, String entityUid) =>
      _resolvedCache.containsKey(_cacheKey(entityKind, entityUid));

  final _writes = <String, Future<void>>{};
  Future<T> _mutate<T>(
    String kind,
    String uid,
    Future<T> Function() action,
  ) async {
    final key = _cacheKey(kind, uid);
    final previous = _writes[key];
    final complete = Completer<void>();
    _writes[key] = complete.future;
    await previous;
    try {
      return await action();
    } finally {
      complete.complete();
      if (identical(_writes[key], complete.future)) _writes.remove(key);
    }
  }

  static const maxBytes = 20 * 1024 * 1024;
  static const maxPixels = 24000000;

  void _validateIdentity(String kind, String uid) {
    if (!RegExp(r'^[a-z][a-z0-9_]{0,40}$').hasMatch(kind) ||
        uid.trim().isEmpty ||
        utf8.encode(uid).length > 512) {
      throw ArgumentError('Invalid media entity identity');
    }
  }

  Future<Directory> _mediaDir(String entityKind, String entityUid) async {
    _validateIdentity(entityKind, entityUid);
    final docs = await _documentsDirectory();
    final encoded = entityKind == 'receipt_font'
        ? KallahCrypto.sha256Hex(utf8.encode(entityUid))
        : utf8
        .encode(entityUid)
        .map((v) => v.toRadixString(16).padLeft(2, '0'))
        .join();
    // Encoding prevents sanitized UID collisions and Windows reserved names.
    return Directory(
      p.join(docs.path, 'kallah_media', entityKind, 'uid_$encoded'),
    );
  }

  Future<Directory> _legacyDir(String kind, String uid) async {
    final docs = await _documentsDirectory();
    final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return Directory(p.join(docs.path, 'kallah_media', kind, safeUid));
  }

  /// Opens the platform file picker (Windows & Android) for an image and
  /// processes it into original + Windows thumbnail + Mobile thumbnail.
  Future<ProcessedEntityImage?> pickAndProcess({
    required String entityKind,
    required String entityUid,
    String? entityName,
    Future<void> Function()? authorize,
  }) async {
    await authorize?.call();
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return null;
    if ((await file.length() ?? 0) > maxBytes) {
      throw ArgumentError('Image exceeds 20 MB');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    await authorize?.call();
    final ext = p.extension(file.name).toLowerCase().replaceAll('.', '');
    return processBytes(
      entityKind: entityKind,
      entityUid: entityUid,
      entityName: entityName,
      bytes: bytes,
      extension: ext.isEmpty ? 'jpg' : ext,
    );
  }

  /// Saves original bytes and produces center-cropped compressed thumbnails
  /// for both Windows (256×256) and Mobile (160×160). Retains up to
  /// [maxHistoryEntries] previous images locally (deduplicated by SHA-256) so
  /// users can re-select earlier local photos offline and sync only originals.
  Future<ProcessedEntityImage> processBytes({
    required String entityKind,
    required String entityUid,
    required Uint8List bytes,
    String? entityName,
    String extension = 'jpg',
    String source = 'local',
    bool markPendingUpload = true,
    int? updatedAtMs,
    String? r2ObjectKey,
  }) => _mutate(
    entityKind,
    entityUid,
    () => _processBytes(
      entityKind: entityKind,
      entityUid: entityUid,
      entityName: entityName,
      bytes: bytes,
      extension: extension,
      source: source,
      markPendingUpload: markPendingUpload,
      updatedAtMs: updatedAtMs,
      r2ObjectKey: r2ObjectKey,
    ),
  );

  bool _isSafeFileName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(name);

  Future<LocalEntityMediaMeta?> _readMetaInDir(
    Directory dir,
    String entityKind,
    String entityUid,
  ) async {
    final metaFile = File(p.join(dir.path, 'meta.json'));
    if (await metaFile.exists()) {
      try {
        final raw = await metaFile.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return LocalEntityMediaMeta.fromJson(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          );
        }
      } catch (_) {
        // Fall through to current.json migration if meta.json is corrupted.
      }
    }
    // Migrate existing pre-history current.json lazily on first read.
    final currentFile = File(p.join(dir.path, 'current.json'));
    if (!await currentFile.exists()) return null;
    try {
      final names = jsonDecode(await currentFile.readAsString());
      if (names is! List || names.length != 3) return null;
      final originalName = names[0].toString();
      final winName = names[1].toString();
      final mobName = names[2].toString();
      if (!_isSafeFileName(originalName) ||
          !_isSafeFileName(winName) ||
          !_isSafeFileName(mobName)) {
        return null;
      }
      final originalFile = File(p.join(dir.path, originalName));
      if (!await originalFile.exists()) return null;
      final bytes = await originalFile.readAsBytes();
      final sha = KallahCrypto.sha256Hex(bytes);
      final ext = p.extension(originalName).replaceAll('.', '').toLowerCase();
      final modifiedMs =
          (await originalFile.lastModified()).toUtc().millisecondsSinceEpoch;
      final entry = LocalMediaHistoryEntry(
        sha256: sha,
        extension: ext.isEmpty ? 'jpg' : ext,
        originalFile: originalName,
        windowsThumbFile: winName,
        mobileThumbFile: mobName,
        addedAtMs: modifiedMs,
        source: 'local',
      );
      final migrated = LocalEntityMediaMeta(
        entityKind: entityKind,
        entityUid: entityUid,
        activeSha256: sha,
        activeExtension: entry.extension,
        activeUpdatedAtMs: modifiedMs,
        pendingUpload: !entityUid.startsWith('draft_'),
        history: [entry],
      );
      await _writeMetaAtomic(dir, migrated);
      return migrated;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeMetaAtomic(
    Directory dir,
    LocalEntityMediaMeta meta,
  ) async {
    final token = List.generate(
      8,
      (_) => Random.secure().nextInt(256),
    ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    final tmp = File(p.join(dir.path, 'meta_tmp_$token.json'));
    final target = File(p.join(dir.path, 'meta.json'));
    await tmp.writeAsString(jsonEncode(meta.toJson()), flush: true);
    await tmp.rename(target.path);
  }

  Future<void> _writeCurrentPointer(Directory dir, List<String> names) async {
    final token = List.generate(
      8,
      (_) => Random.secure().nextInt(256),
    ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    final pending = File(p.join(dir.path, 'pending_$token.json'));
    final pointer = File(p.join(dir.path, 'current.json'));
    await pending.writeAsString(jsonEncode(names), flush: true);
    await pending.rename(pointer.path);
  }

  Future<ProcessedEntityImage> _processBytes({
    required String entityKind,
    required String entityUid,
    String? entityName,
    required Uint8List bytes,
    required String extension,
    required String source,
    required bool markPendingUpload,
    int? updatedAtMs,
    String? r2ObjectKey,
  }) async {
    _validateIdentity(entityKind, entityUid);
    final normalizedExt = extension.toLowerCase().replaceAll('.', '');
    final receiptFont = entityKind == 'receipt_font';
    if (bytes.isEmpty ||
        bytes.length > (receiptFont ? ReceiptFont.maxBytes : maxBytes) ||
        !(receiptFont ? const {'ttf', 'otf'} : const {
          'jpg',
          'jpeg',
          'png',
          'webp',
          'gif',
          'bmp',
        }).contains(normalizedExt)) {
      throw ArgumentError('Invalid media format or size');
    }
    if (receiptFont) {
      ReceiptFont.validateBytes(bytes);
      if ((normalizedExt == 'otf') != (bytes[0] == 0x4f)) {
        throw const FormatException('Font extension does not match its contents.');
      }
    }

    final sha256 = KallahCrypto.sha256Hex(bytes);
    final nowMs = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final dir = await _mediaDir(entityKind, entityUid);
    await dir.create(recursive: true);
    final existingMeta = await _readMetaInDir(dir, entityKind, entityUid);
    final resolvedName = (entityName ?? '').trim().isNotEmpty
        ? entityName!.trim()
        : (existingMeta?.entityName ?? '');

    // Deduplicate: if this exact original bytes hash already exists in local
    // history and all three files exist, switch to it without duplicating disk files.
    if (existingMeta != null) {
      for (final h in existingMeta.history) {
        if (h.sha256 == sha256 &&
            await File(p.join(dir.path, h.originalFile)).exists() &&
            await File(p.join(dir.path, h.windowsThumbFile)).exists() &&
            await File(p.join(dir.path, h.mobileThumbFile)).exists()) {
          final names = [h.originalFile, h.windowsThumbFile, h.mobileThumbFile];
          await _writeCurrentPointer(dir, names);
          final reordered = <LocalMediaHistoryEntry>[
            LocalMediaHistoryEntry(
              sha256: h.sha256,
              extension: h.extension,
              originalFile: h.originalFile,
              windowsThumbFile: h.windowsThumbFile,
              mobileThumbFile: h.mobileThumbFile,
              addedAtMs: nowMs,
              source: h.source,
            ),
            ...existingMeta.history.where((e) => e.sha256 != sha256),
          ];
          final updatedMeta = LocalEntityMediaMeta(
            entityKind: entityKind,
            entityUid: entityUid,
            entityName: resolvedName,
            activeSha256: sha256,
            activeExtension: h.extension,
            activeUpdatedAtMs: nowMs,
            pendingUpload: markPendingUpload && !entityUid.startsWith('draft_'),
            r2ObjectKey: r2ObjectKey ?? existingMeta.r2ObjectKey,
            history: reordered.take(maxHistoryEntries).toList(growable: false),
          );
          await _writeMetaAtomic(dir, updatedMeta);
          final result = ProcessedEntityImage(
            entityKind: entityKind,
            entityUid: entityUid,
            originalPath: p.join(dir.path, h.originalFile),
            windowsThumbPath: p.join(dir.path, h.windowsThumbFile),
            mobileThumbPath: p.join(dir.path, h.mobileThumbFile),
            sha256: sha256,
            extension: h.extension,
          );
          _notifyChanged(entityKind, entityUid, result.preferredThumbPath);
          if (markPendingUpload && !entityUid.startsWith('draft_')) {
            onLocalMediaChanged?.call(entityKind, entityUid);
          }
          return result;
        }
      }
    }

    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? sourceImage;
    try {
      if (receiptFont) {
        sourceImage = await _receiptFontPreview(bytes);
      } else {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        if (descriptor.width * descriptor.height > maxPixels) {
          throw ArgumentError('Image exceeds 24 megapixels');
        }
        final longest = max(descriptor.width, descriptor.height);
        final scale = longest > 1536 ? 1536 / longest : 1.0;
        codec = await descriptor.instantiateCodec(
          targetWidth: max(1, (descriptor.width * scale).round()),
          targetHeight: max(1, (descriptor.height * scale).round()),
        );
        sourceImage = (await codec.getNextFrame()).image;
      }
      // Decode and validate both thumbnails locally; only original goes to R2.
      final win = await _cropAndResize(sourceImage, windowsThumbSize);
      final mob = await _cropAndResize(sourceImage, mobileThumbSize);
      final slug = sanitizeNameSlug(resolvedName, fallback: entityKind);
      final shortHash = sha256.substring(0, receiptFont ? 16 : 8);
      final names = [
        receiptFont ? 'font_$shortHash.$normalizedExt' : '${slug}_$shortHash.$normalizedExt',
        'win_$shortHash.png',
        'mob_$shortHash.png',
      ];
      final files = names.map((name) => File(p.join(dir.path, name))).toList();
      try {
        await files[0].writeAsBytes(bytes, flush: true);
        await files[1].writeAsBytes(win, flush: true);
        await files[2].writeAsBytes(mob, flush: true);
        await _writeCurrentPointer(dir, names);
      } catch (_) {
        for (final file in files) {
          if (await file.exists()) await file.delete();
        }
        rethrow;
      }

      final newHistoryEntry = LocalMediaHistoryEntry(
        sha256: sha256,
        extension: normalizedExt,
        originalFile: names[0],
        windowsThumbFile: names[1],
        mobileThumbFile: names[2],
        addedAtMs: nowMs,
        source: source,
      );
      final mergedHistory = <LocalMediaHistoryEntry>[
        newHistoryEntry,
        ...(existingMeta?.history ?? const <LocalMediaHistoryEntry>[]).where(
          (e) => e.sha256 != sha256,
        ),
      ].take(maxHistoryEntries).toList(growable: false);

      final updatedMeta = LocalEntityMediaMeta(
        entityKind: entityKind,
        entityUid: entityUid,
        entityName: resolvedName,
        activeSha256: sha256,
        activeExtension: normalizedExt,
        activeUpdatedAtMs: nowMs,
        pendingUpload: markPendingUpload && !entityUid.startsWith('draft_'),
        thumbVersion: currentThumbVersion,
        r2ObjectKey: r2ObjectKey,
        history: mergedHistory,
      );
      await _writeMetaAtomic(dir, updatedMeta);

      final result = ProcessedEntityImage(
        entityKind: entityKind,
        entityUid: entityUid,
        originalPath: files[0].path,
        windowsThumbPath: files[1].path,
        mobileThumbPath: files[2].path,
        sha256: sha256,
        extension: normalizedExt,
      );
      _notifyChanged(entityKind, entityUid, result.preferredThumbPath);

      // Retain every file referenced by current.json OR local history; prune only
      // files evicted past maxHistoryEntries.
      final retainedNames = <String>{...names};
      for (final h in mergedHistory) {
        retainedNames.add(h.originalFile);
        retainedNames.add(h.windowsThumbFile);
        retainedNames.add(h.mobileThumbFile);
      }
      await for (final entry in dir.list(followLinks: false)) {
        final base = p.basename(entry.path);
        if (entry is File &&
            !retainedNames.contains(base) &&
            RegExp(
              r'^(original_|win_|mob_|pending_|meta_tmp_)[0-9a-f]+\.',
            ).hasMatch(base)) {
          try {
            _evictFile(entry.path);
            await entry.delete();
          } on FileSystemException {
            /* Retry on next replacement. */
          }
        }
      }
      if (markPendingUpload && !entityUid.startsWith('draft_')) {
        onLocalMediaChanged?.call(entityKind, entityUid);
      }
      return result;
    } finally {
      sourceImage?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  Future<ui.Image> _receiptFontPreview(Uint8List bytes) async {
    final family = await PrintEngine.registerReceiptFont(
      bytes,

    );
    final painter = TextPainter(
      text: TextSpan(
        text: 'தமிழ்\nAa 123',
        style: TextStyle(
          fontFamily: family,
          color: Colors.black,
          fontSize: 76,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: 480);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
    painter.paint(
      canvas,
      Offset((512 - painter.width) / 2, (512 - painter.height) / 2),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(512, 512);
    } finally {
      picture.dispose();
      painter.dispose();
    }
  }

  /// Lists all locally saved image revisions for [entityKind]/[entityUid]
  /// (newest first), with resolved local file paths for offline UI display.
  Future<List<LocalMediaHistoryEntry>> listLocalHistory({
    required String entityKind,
    required String entityUid,
  }) async {
    if (entityUid.trim().isEmpty) return const [];
    final dir = await _mediaDir(entityKind, entityUid);
    if (!await dir.exists()) return const [];
    final meta = await _readMetaInDir(dir, entityKind, entityUid);
    if (meta == null || meta.history.isEmpty) return const [];
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final result = <LocalMediaHistoryEntry>[];
    for (final h in meta.history) {
      final origPath = p.join(dir.path, h.originalFile);
      if (!await File(origPath).exists()) continue;
      final preferredThumb = p.join(
        dir.path,
        isDesktop ? h.windowsThumbFile : h.mobileThumbFile,
      );
      final resolvedThumb = await File(preferredThumb).exists()
          ? preferredThumb
          : origPath;
      result.add(
        LocalMediaHistoryEntry(
          sha256: h.sha256,
          extension: h.extension,
          originalFile: h.originalFile,
          windowsThumbFile: h.windowsThumbFile,
          mobileThumbFile: h.mobileThumbFile,
          addedAtMs: h.addedAtMs,
          source: h.source,
          resolvedOriginalPath: origPath,
          resolvedThumbPath: resolvedThumb,
          isActive: h.sha256 == meta.activeSha256,
        ),
      );
    }
    return result;
  }

  /// Switches the active image of an entity to an already-local history item
  /// (100% offline, zero re-encoding). Marks `pendingUpload` when user-triggered
  /// so other devices switch to this revision during sync.
  Future<ProcessedEntityImage?> activateFromHistory({
    required String entityKind,
    required String entityUid,
    required String sha256,
    bool markPendingUpload = true,
    int? updatedAtMs,
    String? r2ObjectKey,
  }) => _mutate(entityKind, entityUid, () async {
    _validateIdentity(entityKind, entityUid);
    final targetSha = sha256.trim().toLowerCase();
    final dir = await _mediaDir(entityKind, entityUid);
    if (!await dir.exists()) return null;
    final meta = await _readMetaInDir(dir, entityKind, entityUid);
    if (meta == null) return null;
    LocalMediaHistoryEntry? found;
    for (final h in meta.history) {
      if (h.sha256 == targetSha) {
        found = h;
        break;
      }
    }
    if (found == null) return null;
    final origPath = p.join(dir.path, found.originalFile);
    final winPath = p.join(dir.path, found.windowsThumbFile);
    final mobPath = p.join(dir.path, found.mobileThumbFile);
    if (!await File(origPath).exists()) return null;

    await _writeCurrentPointer(dir, [
      found.originalFile,
      found.windowsThumbFile,
      found.mobileThumbFile,
    ]);
    final nowMs = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final updatedMeta = LocalEntityMediaMeta(
      entityKind: entityKind,
      entityUid: entityUid,
      entityName: meta.entityName,
      activeSha256: found.sha256,
      activeExtension: found.extension,
      activeUpdatedAtMs: nowMs,
      pendingUpload: markPendingUpload && !entityUid.startsWith('draft_'),
      r2ObjectKey: r2ObjectKey ?? meta.r2ObjectKey,
      history: meta.history,
    );
    await _writeMetaAtomic(dir, updatedMeta);
    final result = ProcessedEntityImage(
      entityKind: entityKind,
      entityUid: entityUid,
      originalPath: origPath,
      windowsThumbPath: winPath,
      mobileThumbPath: mobPath,
      sha256: found.sha256,
      extension: found.extension,
    );
    _notifyChanged(entityKind, entityUid, result.preferredThumbPath);
    if (markPendingUpload && !entityUid.startsWith('draft_')) {
      onLocalMediaChanged?.call(entityKind, entityUid);
    }
    return result;
  });

  /// Reads sync metadata for one entity (returns null if no local media exists).
  Future<LocalEntityMediaMeta?> readEntityMeta({
    required String entityKind,
    required String entityUid,
  }) async {
    if (entityUid.trim().isEmpty) return null;
    final dir = await _mediaDir(entityKind, entityUid);
    if (!await dir.exists()) return null;
    return _readMetaInDir(dir, entityKind, entityUid);
  }

  /// Scans `<app_docs>/kallah_media/` for all non-draft entities that still have
  /// `pendingUpload == true` (offline-first queue persisted directly on disk).
  Future<List<({LocalEntityMediaMeta meta, String? activeOriginalPath})>>
  listPendingSyncEntities() async {
    final root = await mediaRootDirectory();
    if (!await root.exists()) return const [];
    final pending =
        <({LocalEntityMediaMeta meta, String? activeOriginalPath})>[];
    await for (final kindEntry in root.list(followLinks: false)) {
      if (kindEntry is! Directory) continue;
      final kind = p.basename(kindEntry.path);
      if (!RegExp(r'^[a-z][a-z0-9_]{0,40}$').hasMatch(kind)) continue;
      final kindEntries = await kindEntry
          .list(followLinks: false)
          .toList();
      for (final entityDir in kindEntries) {
        if (entityDir is! Directory) continue;
        final dirName = p.basename(entityDir.path);
        String? decodedUid;
        var targetDir = entityDir;
        if (kind == 'receipt_font' && dirName.startsWith('uid_')) {
          // Font UIDs include a scope hash. Hash their directory names too,
          // keeping native Windows paths below its common 260-character limit.
          try {
            final raw = jsonDecode(await File(p.join(entityDir.path, 'meta.json')).readAsString());
            if (raw is Map && raw['entity_kind'] == kind && raw['entity_uid'] is String) {
              final uid = raw['entity_uid'] as String;
              if (dirName == 'uid_${KallahCrypto.sha256Hex(utf8.encode(uid))}') decodedUid = uid;
            }
          } catch (_) { /* A partial download remains unavailable. */ }
        } else if (dirName.startsWith('uid_')) {
          final hex = dirName.substring(4);
          if (hex.length.isEven && RegExp(r'^[0-9a-f]+$').hasMatch(hex)) {
            try {
              final rawBytes = <int>[];
              for (var i = 0; i < hex.length; i += 2) {
                rawBytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
              }
              decodedUid = utf8.decode(rawBytes);
            } catch (_) {
              decodedUid = null;
            }
          }
        } else if (!dirName.startsWith('draft_') &&
            RegExp(r'^[a-zA-Z0-9_-]{3,120}$').hasMatch(dirName)) {
          // Auto-migrate legacy folder (e.g., `item-.../original.png`) into
          // `uid_<hex>` with `meta.json` so pre-existing local photos sync too!
          final migrated = await _migrateLegacyDirIfNeeded(
            entityKind: kind,
            entityUid: dirName,
            legacyDir: entityDir,
          );
          if (migrated != null) {
            decodedUid = dirName;
            targetDir = migrated;
          }
        }
        if (decodedUid == null ||
            decodedUid.isEmpty ||
            decodedUid.startsWith('draft_')) {
          continue;
        }
        final meta = await _readMetaInDir(targetDir, kind, decodedUid);
        if (meta == null || !meta.pendingUpload) continue;
        String? activeOrig;
        if (meta.activeSha256.isNotEmpty) {
          for (final h in meta.history) {
            if (h.sha256 == meta.activeSha256) {
              final path = p.join(targetDir.path, h.originalFile);
              if (await File(path).exists()) activeOrig = path;
              break;
            }
          }
        }
        pending.add((meta: meta, activeOriginalPath: activeOrig));
      }
    }
    return pending;
  }

  /// Migrates an older `kallah_media/<kind>/<rawUid>/original.<ext>` folder
  /// into the canonical `uid_<hex>` directory with `meta.json` (`pendingUpload: true`).
  Future<Directory?> _migrateLegacyDirIfNeeded({
    required String entityKind,
    required String entityUid,
    required Directory legacyDir,
  }) async {
    try {
      final canonicalDir = await _mediaDir(entityKind, entityUid);
      if (await File(p.join(canonicalDir.path, 'meta.json')).exists()) {
        return null; // Already canonicalized; do not duplicate.
      }
      File? originalFile;
      await for (final entry in legacyDir.list(followLinks: false)) {
        if (entry is File && p.basename(entry.path).startsWith('original.')) {
          originalFile = entry;
          break;
        }
      }
      if (originalFile == null) return null;
      final bytes = await originalFile.readAsBytes();
      if (bytes.isEmpty) return null;
      final ext = p
          .extension(originalFile.path)
          .replaceAll('.', '')
          .toLowerCase();
      final modifiedMs =
          (await originalFile.lastModified()).toUtc().millisecondsSinceEpoch;
      await processBytes(
        entityKind: entityKind,
        entityUid: entityUid,
        bytes: bytes,
        extension: ext.isEmpty ? 'jpg' : ext,
        source: 'local',
        markPendingUpload: true,
        updatedAtMs: modifiedMs,
      );
      try {
        await legacyDir.delete(recursive: true);
      } on FileSystemException {
        // Safe to keep legacy dir if locked; canonical meta.json prevents re-migration.
      }
      return canonicalDir;
    } catch (_) {
      return null;
    }
  }

  /// Marks an entity's current revision as synced after R2 upload + manifest push.
  Future<void> markSynced({
    required String entityKind,
    required String entityUid,
    required String expectedSha256,
    String? r2ObjectKey,
  }) => _mutate(entityKind, entityUid, () async {
    final dir = await _mediaDir(entityKind, entityUid);
    if (!await dir.exists()) return;
    final meta = await _readMetaInDir(dir, entityKind, entityUid);
    if (meta == null) return;
    // Do not clear pendingUpload if user changed the photo while upload was in flight.
    if (meta.activeSha256 != expectedSha256.toLowerCase()) return;
    final updated = LocalEntityMediaMeta(
      entityKind: meta.entityKind,
      entityUid: meta.entityUid,
      entityName: meta.entityName,
      activeSha256: meta.activeSha256,
      activeExtension: meta.activeExtension,
      activeUpdatedAtMs: meta.activeUpdatedAtMs,
      pendingUpload: false,
      r2ObjectKey: r2ObjectKey ?? meta.r2ObjectKey,
      history: meta.history,
    );
    await _writeMetaAtomic(dir, updated);
  });

  Future<ProcessedEntityImage?> promoteDraft({
    required String entityKind,
    required String fromUid,
    required String toUid,
    String? entityName,
  }) async {
    if (fromUid == toUid) {
      return resolveExisting(entityKind: entityKind, entityUid: toUid);
    }
    final draft = await resolveExisting(
      entityKind: entityKind,
      entityUid: fromUid,
    );
    if (draft == null) return null;
    final draftMeta = await readEntityMeta(
      entityKind: entityKind,
      entityUid: fromUid,
    );
    final resolvedName = (entityName ?? '').trim().isNotEmpty
        ? entityName!.trim()
        : (draftMeta?.entityName ?? '');
    final ext = p.extension(draft.originalPath).replaceAll('.', '');
    final result = await processBytes(
      entityKind: entityKind,
      entityUid: toUid,
      entityName: resolvedName,
      bytes: await File(draft.originalPath).readAsBytes(),
      extension: ext.isEmpty ? 'jpg' : ext,
      source: 'local',
      markPendingUpload: true,
    );
    await clear(
      entityKind: entityKind,
      entityUid: fromUid,
      preserveHistory: false,
      markPendingUpload: false,
    );
    return result;
  }

  Future<ProcessedEntityImage?> resolveExisting({
    required String entityKind,
    required String entityUid,
    bool forceRefresh = false,
  }) async {
    if (entityUid.trim().isEmpty) return null;
    final dir = await _mediaDir(entityKind, entityUid);
    final manifest = File(p.join(dir.path, 'current.json'));
    List<String>? paths;
    if (await manifest.exists()) {
      final bytes = await manifest.readAsBytes();
      if (bytes.length > 2048) {
        throw const FormatException('Invalid image manifest');
      }
      final names = jsonDecode(utf8.decode(bytes));
      if (names is! List ||
          names.length != 3 ||
          names.any(
            (v) =>
                v is! String ||
                !RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(v) ||
                v == '.' ||
                v == '..',
          )) {
        throw const FormatException('Invalid image manifest');
      }
      paths = names.map((v) => p.join(dir.path, v as String)).toList();
    } else {
      final legacy = await _legacyDir(entityKind, entityUid);
      if (await legacy.exists()) {
        final originals = await legacy
            .list()
            .where(
              (v) => v is File && p.basename(v.path).startsWith('original.'),
            )
            .toList();
        if (originals.isNotEmpty) {
          paths = [
            originals.first.path,
            p.join(legacy.path, 'thumb_win.png'),
            p.join(legacy.path, 'thumb_mob.png'),
          ];
        }
      }
    }
    if (paths == null || !await File(paths[0]).exists()) {
      _resolvedCache[_cacheKey(entityKind, entityUid)] = null;
      return null;
    }
    if (forceRefresh) {
      for (final path in paths) {
        _evictFile(path);
      }
    }
    final origExt = p
        .extension(paths[0])
        .replaceAll('.', '')
        .toLowerCase();
    final result = ProcessedEntityImage(
      entityKind: entityKind,
      entityUid: entityUid,
      originalPath: paths[0],
      windowsThumbPath: paths[1],
      mobileThumbPath: paths[2],
      extension: origExt.isEmpty ? 'jpg' : origExt,
    );
    _resolvedCache[_cacheKey(entityKind, entityUid)] =
        result.preferredThumbPath;

    // Lazily upgrade older 160px/256px local thumbnails once in the background
    // from the already-local original file (zero network, zero blocking).
    final upgradeKey = _cacheKey(entityKind, entityUid);
    if (entityKind != 'receipt_font' && !_upgradedThumbKeys.contains(upgradeKey) && await dir.exists()) {
      final meta = await _readMetaInDir(dir, entityKind, entityUid);
      if (meta != null && meta.thumbVersion < currentThumbVersion) {
        _upgradedThumbKeys.add(upgradeKey);
        unawaited(
          _upgradeThumbnailsFromOriginal(
            entityKind: entityKind,
            entityUid: entityUid,
            originalPath: paths[0],
            windowsThumbPath: paths[1],
            mobileThumbPath: paths[2],
          ),
        );
      } else {
        _upgradedThumbKeys.add(upgradeKey);
      }
    }
    return result;
  }

  Future<void> _upgradeThumbnailsFromOriginal({
    required String entityKind,
    required String entityUid,
    required String originalPath,
    required String windowsThumbPath,
    required String mobileThumbPath,
  }) => _mutate(entityKind, entityUid, () async {
    try {
      final origFile = File(originalPath);
      if (!await origFile.exists()) return;
      final bytes = await origFile.readAsBytes();
      if (bytes.isEmpty) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      ui.ImageDescriptor? descriptor;
      ui.Codec? codec;
      ui.Image? sourceImage;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        if (descriptor.width * descriptor.height > maxPixels) return;
        final longest = max(descriptor.width, descriptor.height);
        final scale = longest > 1536 ? 1536 / longest : 1.0;
        codec = await descriptor.instantiateCodec(
          targetWidth: max(1, (descriptor.width * scale).round()),
          targetHeight: max(1, (descriptor.height * scale).round()),
        );
        sourceImage = (await codec.getNextFrame()).image;
        final win = await _cropAndResize(sourceImage, windowsThumbSize);
        final mob = await _cropAndResize(sourceImage, mobileThumbSize);
        await File(windowsThumbPath).writeAsBytes(win, flush: true);
        await File(mobileThumbPath).writeAsBytes(mob, flush: true);
        _evictFile(windowsThumbPath);
        _evictFile(mobileThumbPath);
      } finally {
        sourceImage?.dispose();
        codec?.dispose();
        descriptor?.dispose();
        buffer.dispose();
      }
      final dir = await _mediaDir(entityKind, entityUid);
      final meta = await _readMetaInDir(dir, entityKind, entityUid);
      if (meta != null) {
        await _writeMetaAtomic(
          dir,
          LocalEntityMediaMeta(
            entityKind: meta.entityKind,
            entityUid: meta.entityUid,
            entityName: meta.entityName,
            activeSha256: meta.activeSha256,
            activeExtension: meta.activeExtension,
            activeUpdatedAtMs: meta.activeUpdatedAtMs,
            pendingUpload: meta.pendingUpload,
            thumbVersion: currentThumbVersion,
            r2ObjectKey: meta.r2ObjectKey,
            history: meta.history,
          ),
        );
      }
      final preferred =
          (!kIsWeb &&
              (Platform.isWindows || Platform.isLinux || Platform.isMacOS))
          ? windowsThumbPath
          : mobileThumbPath;
      _notifyChanged(entityKind, entityUid, preferred);
    } catch (_) {
      // Non-fatal: existing thumbnail remains usable.
    }
  });

  Future<void> clear({
    required String entityKind,
    required String entityUid,
    bool preserveHistory = true,
    bool markPendingUpload = true,
    int? updatedAtMs,
  }) => _mutate(entityKind, entityUid, () async {
    _validateIdentity(entityKind, entityUid);
    final dir = await _mediaDir(entityKind, entityUid);
    final isDraft = entityUid.startsWith('draft_');
    if (preserveHistory && !isDraft && await dir.exists()) {
      final meta = await _readMetaInDir(dir, entityKind, entityUid);
      final pointer = File(p.join(dir.path, 'current.json'));
      if (await pointer.exists()) await pointer.delete();
      final nowMs = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = LocalEntityMediaMeta(
        entityKind: entityKind,
        entityUid: entityUid,
        entityName: meta?.entityName ?? '',
        activeSha256: '',
        activeExtension: '',
        activeUpdatedAtMs: nowMs,
        pendingUpload: markPendingUpload,
        r2ObjectKey: null,
        history: meta?.history ?? const [],
      );
      await _writeMetaAtomic(dir, updated);
      _notifyChanged(entityKind, entityUid, null);
      if (markPendingUpload) {
        onLocalMediaChanged?.call(entityKind, entityUid);
      }
      return;
    }
    for (final targetDir in [dir, await _legacyDir(entityKind, entityUid)]) {
      if (!await targetDir.exists()) continue;
      // All paths derive from validated identities within app media storage.
      await targetDir.delete(recursive: true);
    }
    _notifyChanged(entityKind, entityUid, null);
  });

  /// Resolves the best display path for a stored path string (supports either
  /// direct path or `thumb_win.png`/`thumb_mob.png` sibling swap per platform).
  static String? resolvePlatformPath(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    final clean = rawPath.trim();
    final dir = p.dirname(clean);
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final preferred = p.join(
      dir,
      isDesktop ? 'thumb_win.png' : 'thumb_mob.png',
    );
    if (File(preferred).existsSync()) return preferred;
    if (File(clean).existsSync()) return clean;
    return null;
  }

  /// Pure Flutter `dart:ui` center-crop + resize (zero native plugin dependency).
  Future<Uint8List> _cropAndResize(ui.Image source, int targetSize) async {
    final side = min(source.width, source.height).toDouble();
    final src = Rect.fromLTWH(
      (source.width - side) / 2,
      (source.height - side) / 2,
      side,
      side,
    );
    final dst = Rect.fromLTWH(
      0,
      0,
      targetSize.toDouble(),
      targetSize.toDouble(),
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder, dst).drawImageRect(
      source,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    ui.Image? thumbnail;
    try {
      thumbnail = await picture.toImage(targetSize, targetSize);
      final data = await thumbnail.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Image encoding failed');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      thumbnail?.dispose();
      picture.dispose();
    }
  }

  /// Smart default icon resolver when no photo is attached.
  /// Matches entity type and keyword (bakery, tea, dairy, snacks, etc.).
  static IconData defaultIconFor({required String entityKind, String? label}) {
    final q = (label ?? '').trim().toLowerCase();
    switch (entityKind.toLowerCase()) {
      case 'customer':
        return Icons.person_outline;
      case 'supplier':
        return Icons.local_shipping_outlined;
      case 'employee':
      case 'staff':
        return Icons.badge_outlined;
      case 'branch':
        return Icons.storefront_outlined;
      case 'asset':
        if (q.contains('laptop') ||
            q.contains('computer') ||
            q.contains('pos')) {
          return Icons.computer_outlined;
        }
        if (q.contains('printer')) return Icons.print_outlined;
        if (q.contains('fridge') || q.contains('freezer') || q.contains('ac')) {
          return Icons.ac_unit_outlined;
        }
        if (q.contains('oven') || q.contains('mixer')) {
          return Icons.microwave_outlined;
        }
        if (q.contains('vehicle') || q.contains('van') || q.contains('bike')) {
          return Icons.delivery_dining_outlined;
        }
        return Icons.precision_manufacturing_outlined;
      case 'expense':
        if (q.contains('rent')) return Icons.home_work_outlined;
        if (q.contains('electric') || q.contains('power') || q.contains('eb')) {
          return Icons.bolt_outlined;
        }
        if (q.contains('salary') || q.contains('wage')) {
          return Icons.payments_outlined;
        }
        if (q.contains('transport') || q.contains('fuel')) {
          return Icons.local_gas_station_outlined;
        }
        return Icons.receipt_long_outlined;
      default:
        // Category & Product smart icons
        if (q.contains('cake') ||
            q.contains('pastry') ||
            q.contains('bakery') ||
            q.contains('bread') ||
            q.contains('bun') ||
            q.contains('puff') ||
            q.contains('rusk') ||
            q.contains('cookie') ||
            q.contains('roll')) {
          return Icons.bakery_dining_outlined;
        }
        if (q.contains('tea') ||
            q.contains('coffee') ||
            q.contains('juice') ||
            q.contains('drink') ||
            q.contains('beverage') ||
            q.contains('soda') ||
            q.contains('chai') ||
            q.contains('lassi') ||
            q.contains('badam')) {
          return Icons.local_cafe_outlined;
        }
        if (q.contains('milk') ||
            q.contains('dairy') ||
            q.contains('curd') ||
            q.contains('butter') ||
            q.contains('cheese') ||
            q.contains('ghee') ||
            q.contains('paneer')) {
          return Icons.water_drop_outlined;
        }
        if (q.contains('sweet') ||
            q.contains('laddu') ||
            q.contains('halwa') ||
            q.contains('chocolate') ||
            q.contains('ice cream') ||
            q.contains('jam') ||
            q.contains('mysore')) {
          return Icons.icecream_outlined;
        }
        if (q.contains('snack') ||
            q.contains('samosa') ||
            q.contains('chips') ||
            q.contains('biscuit') ||
            q.contains('mixture') ||
            q.contains('bonda') ||
            q.contains('vada') ||
            q.contains('bajji') ||
            q.contains('burger') ||
            q.contains('pizza') ||
            q.contains('sandwich')) {
          return Icons.fastfood_outlined;
        }
        if (q.contains('rice') ||
            q.contains('grain') ||
            q.contains('flour') ||
            q.contains('grocery') ||
            q.contains('masala') ||
            q.contains('spice') ||
            q.contains('dosa') ||
            q.contains('idli') ||
            q.contains('biryani')) {
          return Icons.rice_bowl_outlined;
        }
        if (q.contains('fruit') || q.contains('veg') || q.contains('fresh')) {
          return Icons.eco_outlined;
        }
        if (q.contains('medicine') ||
            q.contains('pharma') ||
            q.contains('tablet')) {
          return Icons.medication_outlined;
        }
        if (q.contains('electronic') ||
            q.contains('mobile') ||
            q.contains('cable')) {
          return Icons.devices_outlined;
        }
        if (entityKind.toLowerCase() == 'category') {
          return Icons.category_outlined;
        }
        return Icons.inventory_2_outlined;
    }
  }
}

/// Reusable entity avatar/thumbnail widget used in lists & cards across all modules.
/// Automatically resolves saved local thumbnails by [entityUid] and refreshes
/// whenever [ImageProcessEngine.instance.version] updates.
class EntityImageAvatar extends StatefulWidget {
  const EntityImageAvatar({
    super.key,
    required this.entityKind,
    this.entityUid,
    this.imagePath,
    this.label,
    this.size = 42,
    this.inactive = false,
  });

  final String entityKind;
  final String? entityUid;
  final String? imagePath;
  final String? label;
  final double size;
  final bool inactive;

  @override
  State<EntityImageAvatar> createState() => _EntityImageAvatarState();
}

class _EntityImageAvatarState extends State<EntityImageAvatar> {
  String? _resolvedUidPath;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _loadForUid();
  }

  @override
  void didUpdateWidget(covariant EntityImageAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entityUid != widget.entityUid ||
        oldWidget.entityKind != widget.entityKind ||
        oldWidget.imagePath != widget.imagePath) {
      _loadForUid();
    }
  }

  void _loadForUid() {
    final request = ++_request;
    final uid = (widget.entityUid ?? '').trim();
    if (uid.isEmpty || (widget.imagePath ?? '').trim().isNotEmpty) {
      _resolvedUidPath = null;
      return;
    }
    final engine = ImageProcessEngine.instance;
    if (engine.hasCached(widget.entityKind, uid)) {
      _resolvedUidPath = engine.cachedPathSync(widget.entityKind, uid);
      return;
    }
    engine
        .resolveExisting(entityKind: widget.entityKind, entityUid: uid)
        .then(
          (res) {
            if (!mounted || request != _request) return;
            final next = res?.preferredThumbPath;
            if (next != _resolvedUidPath) {
              setState(() => _resolvedUidPath = next);
            }
          },
          onError: (Object error) {
            if (mounted && request == _request) {
              setState(() => _resolvedUidPath = null);
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: ImageProcessEngine.instance.version,
      builder: (_, _, _) {
        final uid = (widget.entityUid ?? '').trim();
        String? raw = widget.imagePath;
        if ((raw == null || raw.trim().isEmpty) && uid.isNotEmpty) {
          final engine = ImageProcessEngine.instance;
          raw = engine.hasCached(widget.entityKind, uid)
              ? engine.cachedPathSync(widget.entityKind, uid)
              : _resolvedUidPath;
        }
        final resolved = ImageProcessEngine.resolvePlatformPath(raw);
        if (resolved != null) {
          final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
          final decodeWidth = (widget.size * dpr).round().clamp(
            64,
            ImageProcessEngine.windowsThumbSize,
          );
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              File(resolved),
              key: ValueKey(
                '$resolved::${ImageProcessEngine.instance.version.value}',
              ),
              width: widget.size,
              height: widget.size,
              cacheWidth: decodeWidth,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallback(theme),
            ),
          );
        }
        return _fallback(theme);
      },
    );
  }

  Widget _fallback(ThemeData theme) => Container(
    width: widget.size,
    height: widget.size,
    decoration: BoxDecoration(
      color: widget.inactive
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.primaryContainer.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      ImageProcessEngine.defaultIconFor(
        entityKind: widget.entityKind,
        label: widget.label,
      ),
      size: widget.size * 0.54,
      color: widget.inactive
          ? theme.colorScheme.outline
          : theme.colorScheme.primary,
    ),
  );
}

/// Reusable form control for picking, compressing, previewing, switching local
/// recommended history, fetching curated online catalog photos, or clearing an image.
class EntityImagePickerField extends StatefulWidget {
  const EntityImagePickerField({
    super.key,
    required this.entityKind,
    required this.entityUid,
    required this.label,
    this.labelController,
    this.requireNameBeforeImage = true,
    this.initialPath,
    this.authorize,
    this.engine,
    this.searchOnlinePhotos,
    this.downloadOnlinePhoto,
    required this.onChanged,
  });

  final String entityKind;
  final String entityUid;
  final String label;
  final TextEditingController? labelController;
  final bool requireNameBeforeImage;
  final String? initialPath;
  final Future<void> Function()? authorize;
  final ImageProcessEngine? engine;
  final Future<List<OnlineCatalogPhoto>> Function({
    required String entityKind,
    required String query,
    int limit,
  })?
  searchOnlinePhotos;
  final Future<ProcessedEntityImage> Function({
    required OnlineCatalogPhoto photo,
    required String entityKind,
    required String entityUid,
    String? entityName,
  })?
  downloadOnlinePhoto;
  final ValueChanged<ProcessedEntityImage?> onChanged;

  @override
  State<EntityImagePickerField> createState() => _EntityImagePickerFieldState();
}

class _EntityImagePickerFieldState extends State<EntityImagePickerField> {
  String? _currentPath;
  List<LocalMediaHistoryEntry> _history = const [];

  ImageProcessEngine get _engine => widget.engine ?? ImageProcessEngine.instance;

  String get _effectiveLabel =>
      (widget.labelController?.text ?? widget.label).trim();

  bool get _hasValidName =>
      !widget.requireNameBeforeImage ||
      ImageProcessEngine.isValidEntityName(_effectiveLabel);

  void _onLabelChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _currentPath = widget.initialPath;
    widget.labelController?.addListener(_onLabelChanged);
    _loadCurrentAndHistory();
  }

  @override
  void didUpdateWidget(covariant EntityImagePickerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.labelController != widget.labelController) {
      oldWidget.labelController?.removeListener(_onLabelChanged);
      widget.labelController?.addListener(_onLabelChanged);
    }
    if (oldWidget.entityUid != widget.entityUid ||
        oldWidget.entityKind != widget.entityKind) {
      _loadCurrentAndHistory();
    }
  }

  @override
  void dispose() {
    widget.labelController?.removeListener(_onLabelChanged);
    super.dispose();
  }

  bool _ensureValidNameOrWarn() {
    if (_hasValidName) return true;
    final kindLabel = widget.entityKind.toLowerCase();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Please enter a valid $kindLabel name first before adding an image.',
        ),
      ),
    );
    return false;
  }

  Future<void> _loadCurrentAndHistory() async {
    if (widget.entityUid.trim().isEmpty) return;
    try {
      final existing = await _engine.resolveExisting(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      final history = await _engine.listLocalHistory(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      if (!mounted) return;
      setState(() {
        if (_currentPath == null && existing != null) {
          _currentPath = existing.preferredThumbPath;
        }
        _history = history;
      });
    } catch (_) {
      if (mounted) setState(() => _history = const []);
    }
  }

  Future<void> _openEditImageDialog() async {
    if (!_ensureValidNameOrWarn()) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _UnifiedEditImageDialog(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
        initialSubject: _effectiveLabel,
        initialPath: _currentPath,
        initialHistory: _history,
        engine: _engine,
        authorize: widget.authorize,
        searchOnlinePhotos: widget.searchOnlinePhotos,
        downloadOnlinePhoto: widget.downloadOnlinePhoto,
        onImageUpdated: (result, history) {
          if (!mounted) return;
          setState(() {
            _currentPath = result?.preferredThumbPath;
            _history = history;
          });
          widget.onChanged(result);
        },
      ),
    );
    await _loadCurrentAndHistory();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        EntityImageAvatar(
          entityKind: widget.entityKind,
          imagePath: _currentPath,
          label: _effectiveLabel,
          size: 56,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                !_hasValidName
                    ? 'Enter name first to edit image'
                    : _currentPath == null
                    ? 'Default icon (auto-matched)'
                    : 'Saved locally (HD offline + auto-sync)',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: !_hasValidName ? colors.error : null,
                ),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                key: const ValueKey('edit-image-btn'),
                onPressed: _openEditImageDialog,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit Image'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OnlineCatalogPhotoDialog extends StatefulWidget {
  const _OnlineCatalogPhotoDialog({
    required this.entityKind,
    required this.initialQuery,
    required this.searchOnlinePhotos,
  });

  final String entityKind;
  final String initialQuery;
  final Future<List<OnlineCatalogPhoto>> Function({
    required String entityKind,
    required String query,
    int limit,
  })
  searchOnlinePhotos;

  @override
  State<_OnlineCatalogPhotoDialog> createState() =>
      _OnlineCatalogPhotoDialogState();
}

class _OnlineCatalogPhotoDialogState extends State<_OnlineCatalogPhotoDialog> {
  late final TextEditingController _queryController;
  List<OnlineCatalogPhoto> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery);
    _runSearch();
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await widget.searchOnlinePhotos(
        entityKind: widget.entityKind,
        query: _queryController.text.trim(),
        limit: 24,
      );
      if (!mounted) return;
      setState(() {
        _items = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Fetch Online Photos'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryController,
                    decoration: const InputDecoration(
                      labelText: 'Search product photo (e.g. Tea, Lemon Tea)',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _runSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : _runSearch,
                  child: const Text('Search'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Selected photo downloads once to this device and displays 100% offline.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Text(
                        'Unable to fetch online photos:\n$_error',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.error),
                      ),
                    )
                  : _items.isEmpty
                  ? const Center(
                      child: Text(
                        'No matching server photos found. Try another keyword or upload from device.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 150,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 0.84,
                          ),
                      itemCount: _items.length,
                      itemBuilder: (_, index) {
                        final photo = _items[index];
                        return InkWell(
                          key: ValueKey('online-catalog-item-$index'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Navigator.of(context).pop(photo),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: colors.outlineVariant),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(9),
                                    ),
                                    child: Image.network(
                                      photo.downloadUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Icon(
                                        Icons.image_outlined,
                                        color: colors.outline,
                                      ),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(
                                    photo.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelSmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _UnifiedEditImageDialog extends StatefulWidget {
  const _UnifiedEditImageDialog({
    required this.entityKind,
    required this.entityUid,
    required this.initialSubject,
    required this.initialPath,
    required this.initialHistory,
    required this.engine,
    required this.authorize,
    required this.searchOnlinePhotos,
    required this.downloadOnlinePhoto,
    required this.onImageUpdated,
  });

  final String entityKind;
  final String entityUid;
  final String initialSubject;
  final String? initialPath;
  final List<LocalMediaHistoryEntry> initialHistory;
  final ImageProcessEngine engine;
  final Future<void> Function()? authorize;
  final Future<List<OnlineCatalogPhoto>> Function({
    required String entityKind,
    required String query,
    int limit,
  })?
  searchOnlinePhotos;
  final Future<ProcessedEntityImage> Function({
    required OnlineCatalogPhoto photo,
    required String entityKind,
    required String entityUid,
    String? entityName,
  })?
  downloadOnlinePhoto;
  final void Function(
    ProcessedEntityImage? result,
    List<LocalMediaHistoryEntry> history,
  )
  onImageUpdated;

  @override
  State<_UnifiedEditImageDialog> createState() =>
      _UnifiedEditImageDialogState();
}

class _UnifiedEditImageDialogState extends State<_UnifiedEditImageDialog> {
  late final TextEditingController _subjectController;
  late final TextEditingController _text1Controller;
  late final TextEditingController _text2Controller;
  String? _currentPath;
  List<LocalMediaHistoryEntry> _history = const [];
  bool _busy = false;
  bool _blurredBackground = true;
  bool _relatedIngredients = true;
  String _text1Language = 'English';
  String? _bannerMessage;
  bool _bannerIsError = false;

  bool get _supportsOnlineCatalog {
    final kind = widget.entityKind.toLowerCase();
    return kind == 'product' || kind == 'category';
  }

  bool get _showIngredients =>
      EntityImagePromptBuilder.supportsRelatedIngredients(widget.entityKind);

  @override
  void initState() {
    super.initState();
    _currentPath = widget.initialPath;
    _history = widget.initialHistory;
    _subjectController = TextEditingController(text: widget.initialSubject);
    // Default Text 1 pre-filled with the product/entity name.
    _text1Controller = TextEditingController(text: widget.initialSubject);
    _text2Controller = TextEditingController();
    _refreshFromDisk();
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _text1Controller.dispose();
    _text2Controller.dispose();
    super.dispose();
  }

  Future<void> _refreshFromDisk() async {
    if (widget.entityUid.trim().isEmpty) return;
    try {
      final existing = await widget.engine.resolveExisting(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      final history = await widget.engine.listLocalHistory(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      if (!mounted) return;
      setState(() {
        _currentPath = existing?.preferredThumbPath;
        _history = history;
      });
    } catch (_) {}
  }

  Future<void> _uploadFromDevice() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _bannerMessage = null;
      _bannerIsError = false;
    });
    try {
      await widget.authorize?.call();
      final result = await widget.engine.pickAndProcess(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
        entityName: _subjectController.text.trim(),
        authorize: widget.authorize,
      );
      if (!mounted) return;
      if (result != null) {
        final history = await widget.engine.listLocalHistory(
          entityKind: widget.entityKind,
          entityUid: widget.entityUid,
        );
        if (!mounted) return;
        setState(() {
          _currentPath = result.preferredThumbPath;
          _history = history;
          _bannerMessage = 'Image saved locally (HD thumbnail ready).';
          _bannerIsError = false;
        });
        widget.onImageUpdated(result, history);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _bannerMessage = 'Image could not be saved: $error';
          _bannerIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateHistory(LocalMediaHistoryEntry entry) async {
    if (_busy || entry.isActive) return;
    setState(() {
      _busy = true;
      _bannerMessage = null;
      _bannerIsError = false;
    });
    try {
      await widget.authorize?.call();
      final result = await widget.engine.activateFromHistory(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
        sha256: entry.sha256,
        markPendingUpload: true,
      );
      if (!mounted) return;
      if (result != null) {
        final history = await widget.engine.listLocalHistory(
          entityKind: widget.entityKind,
          entityUid: widget.entityUid,
        );
        if (!mounted) return;
        setState(() {
          _currentPath = result.preferredThumbPath;
          _history = history;
          _bannerMessage = 'Switched to saved local photo.';
          _bannerIsError = false;
        });
        widget.onImageUpdated(result, history);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _bannerMessage = 'Could not switch local image: $error';
          _bannerIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fetchOnlinePhotos() async {
    if (_busy) return;
    final searchFn =
        widget.searchOnlinePhotos ?? widget.engine.onlineCatalogSearch;
    final downloadFn =
        widget.downloadOnlinePhoto ?? widget.engine.onlineCatalogDownload;
    if (searchFn == null || downloadFn == null) {
      setState(() {
        _bannerMessage =
            'Online photo catalog requires an active signed-in POS session.';
        _bannerIsError = true;
      });
      return;
    }
    final picked = await showDialog<OnlineCatalogPhoto>(
      context: context,
      builder: (ctx) => _OnlineCatalogPhotoDialog(
        entityKind: widget.entityKind,
        initialQuery: _subjectController.text.trim(),
        searchOnlinePhotos: searchFn,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _bannerMessage = null;
      _bannerIsError = false;
    });
    try {
      await widget.authorize?.call();
      final result = await downloadFn(
        photo: picked,
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
        entityName: _subjectController.text.trim(),
      );
      if (!mounted) return;
      final history = await widget.engine.listLocalHistory(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      if (!mounted) return;
      setState(() {
        _currentPath = result.preferredThumbPath;
        _history = history;
        _bannerMessage = 'Saved "${picked.title}" locally for offline use.';
        _bannerIsError = false;
      });
      widget.onImageUpdated(result, history);
    } catch (error) {
      if (mounted) {
        setState(() {
          _bannerMessage = 'Failed to download photo: $error';
          _bannerIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeImage() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _bannerMessage = null;
      _bannerIsError = false;
    });
    try {
      await widget.authorize?.call();
      await widget.engine.clear(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      if (!mounted) return;
      final history = await widget.engine.listLocalHistory(
        entityKind: widget.entityKind,
        entityUid: widget.entityUid,
      );
      if (!mounted) return;
      setState(() {
        _currentPath = null;
        _history = history;
        _bannerMessage = 'Active image removed (local history kept below).';
        _bannerIsError = false;
      });
      widget.onImageUpdated(null, history);
    } catch (error) {
      if (mounted) {
        setState(() {
          _bannerMessage = 'Image could not be removed: $error';
          _bannerIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _generatedPrompt => EntityImagePromptBuilder.build(
    entityKind: widget.entityKind,
    subjectName: _subjectController.text,
    blurredBackground: _blurredBackground,
    relatedIngredients: _relatedIngredients,
    text1: _text1Controller.text,
    text1Language: _text1Language,
    text2: _text2Controller.text,
  );

  Future<void> _copyPrompt() async {
    final subject = _subjectController.text.trim();
    if (!ImageProcessEngine.isValidEntityName(subject)) {
      setState(() {
        _bannerMessage =
            'Enter a valid ${EntityImagePromptBuilder.kindLabel(widget.entityKind).toLowerCase()} name first.';
        _bannerIsError = true;
      });
      return;
    }
    await Clipboard.setData(ClipboardData(text: _generatedPrompt));
    if (!mounted) return;
    setState(() {
      _bannerMessage =
          'Prompt copied! Paste into Gemini or ChatGPT, then tap Upload Image above.';
      _bannerIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final kindTitle = EntityImagePromptBuilder.kindLabel(widget.entityKind);
    final prompt = _generatedPrompt;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.image_outlined, color: colors.primary, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Edit Image · $kindTitle',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Top Section: Image Preview, Upload, Online Catalog & Local History ──
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  EntityImageAvatar(
                    entityKind: widget.entityKind,
                    imagePath: _currentPath,
                    label: _subjectController.text.trim(),
                    size: 84,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _currentPath == null
                              ? 'Default icon (auto-matched)'
                              : 'Saved locally (HD 480–512px + original sync)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilledButton.tonalIcon(
                              key: const ValueKey('upload-image-btn'),
                              onPressed: _busy ? null : _uploadFromDevice,
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 16,
                              ),
                              label: Text(
                                _busy ? 'Processing...' : 'Upload Image',
                              ),
                            ),
                            if (_supportsOnlineCatalog)
                              OutlinedButton.icon(
                                key: const ValueKey('fetch-online-photos-btn'),
                                onPressed: _busy ? null : _fetchOnlinePhotos,
                                icon: const Icon(
                                  Icons.cloud_download_outlined,
                                  size: 16,
                                ),
                                label: const Text('Fetch Online Photos'),
                              ),
                            if (_currentPath != null)
                              TextButton.icon(
                                onPressed: _busy ? null : _removeImage,
                                icon: const Icon(Icons.delete_outline, size: 16),
                                label: const Text('Remove'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_bannerMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _bannerIsError
                        ? colors.errorContainer
                        : colors.primaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _bannerMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _bannerIsError
                          ? colors.onErrorContainer
                          : colors.onPrimaryContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              if (_history.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Recommended (Saved Locally)',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 60,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _history.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, index) {
                      final item = _history[index];
                      final selected = item.isActive;
                      return Tooltip(
                        message: selected
                            ? 'Active local photo'
                            : 'Tap to reuse this saved local photo',
                        child: InkWell(
                          key: ValueKey(
                            'local-history-${item.sha256.substring(0, 8)}',
                          ),
                          borderRadius: BorderRadius.circular(10),
                          onTap: _busy ? null : () => _activateHistory(item),
                          child: Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected
                                    ? colors.primary
                                    : colors.outlineVariant,
                                width: selected ? 2.2 : 1,
                              ),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.file(
                                    File(item.resolvedThumbPath),
                                    cacheWidth: 160,
                                    filterQuality: FilterQuality.medium,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.broken_image_outlined,
                                      size: 20,
                                      color: colors.outline,
                                    ),
                                  ),
                                ),
                                if (selected)
                                  Positioned(
                                    right: 2,
                                    bottom: 2,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: colors.primary,
                                        shape: BoxShape.circle,
                                      ),
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.check,
                                        size: 11,
                                        color: colors.onPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],

              // ── Bottom Section (Scroll Down): Built-in AI Image Prompt Generator ──
              const Divider(height: 26),
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    color: colors.primary,
                    size: 19,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'AI Image Prompt Generator ($kindTitle)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Generate a custom photorealistic prompt for Gemini / ChatGPT and upload the result above.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('prompt-subject-field'),
                controller: _subjectController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '$kindTitle Name *',
                  hintText: 'e.g. Fresh Watermelon Juice in a tall clear glass',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Background',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const ValueKey('prompt-bg-yes'),
                    label: const Text('YES · Blurred Bokeh'),
                    selected: _blurredBackground,
                    onSelected: (_) =>
                        setState(() => _blurredBackground = true),
                  ),
                  ChoiceChip(
                    key: const ValueKey('prompt-bg-no'),
                    label: const Text('NO · Transparent PNG / White'),
                    selected: !_blurredBackground,
                    onSelected: (_) =>
                        setState(() => _blurredBackground = false),
                  ),
                ],
              ),
              if (_showIngredients) ...[
                const SizedBox(height: 6),
                SwitchListTile(
                  key: const ValueKey('prompt-ingredients-switch'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Include Related Ingredients / Fruits'),
                  subtitle: const Text(
                    'Auto-places matching fresh fruits/herbs beside juices & drinks',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: _relatedIngredients,
                  onChanged: (v) => setState(() => _relatedIngredients = v),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      key: const ValueKey('prompt-text1-field'),
                      controller: _text1Controller,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Text 1 (Bottom-Right Overlay)',
                        hintText: 'Clear for pure photo (no text)',
                        isDense: true,
                        suffixIcon: _text1Controller.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear Text 1',
                                icon: const Icon(Icons.close, size: 17),
                                onPressed: () =>
                                    setState(() => _text1Controller.clear()),
                              )
                            : IconButton(
                                tooltip: 'Use $kindTitle Name',
                                icon: const Icon(
                                  Icons.copy_all_outlined,
                                  size: 17,
                                ),
                                onPressed: () => setState(
                                  () => _text1Controller.text =
                                      _subjectController.text.trim(),
                                ),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('prompt-lang-dropdown'),
                      initialValue: _text1Language,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Language',
                        isDense: true,
                      ),
                      items: [
                        for (final lang
                            in EntityImagePromptBuilder.supportedLanguages)
                          DropdownMenuItem(value: lang, child: Text(lang)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _text1Language = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('prompt-text2-field'),
                controller: _text2Controller,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Text 2 (Top-Right Diagonal Ribbon)',
                  hintText: 'Leave empty for NONE (e.g. PARCEL)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in EntityImagePromptBuilder.quickRibbonTags)
                    ActionChip(
                      label: Text(tag, style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _text2Controller.text =
                            _text2Controller.text.trim().toUpperCase() == tag
                            ? ''
                            : tag;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Generated Prompt Preview',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('copy-ai-prompt-btn'),
                    onPressed: _copyPrompt,
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: const Text('Copy Prompt'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 150),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    prompt,
                    key: const ValueKey('prompt-preview-text'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
