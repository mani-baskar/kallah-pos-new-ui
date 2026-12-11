import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../activation/secure_device_store.dart';
import '../../config/app_environment.dart';
import '../sync/sync_policy.dart';
import '../print/printer_models.dart';
import 'image_process_engine.dart';

/// Result of one offline-first media sync pass.
class MediaSyncSummary {
  const MediaSyncSummary({
    required this.uploadedCount,
    required this.pulledCount,
    required this.skippedUnavailableCount,
    this.error,
  });

  final int uploadedCount;
  final int pulledCount;
  final int skippedUnavailableCount;
  final String? error;
}

/// Offline-first multi-device media sync & curated catalog service.
///
/// Key invariants:
/// 1. Only **original** image files are uploaded to / downloaded from Cloudflare R2.
///    Every POS device locally crops & maintains its own Windows (256px) and
///    Mobile (160px) thumbnails via [ImageProcessEngine].
/// 2. The app NEVER renders POS entities from online URLs — every displayed image
///    comes strictly from local disk (`<app_docs>/kallah_media/`).
/// 3. Server deletions (404 / `available: false`) NEVER delete or clear an
///    existing local image on any device.
class MediaSyncService {
  MediaSyncService({
    ImageProcessEngine? engine,
    http.Client Function()? httpClientFactory,
    Uri? baseUri,
  }) : _engine = engine ?? ImageProcessEngine.instance,
       _httpClientFactory = httpClientFactory ?? http.Client.new,
       _baseUriOverride = baseUri {
    _registerEngineHooks();
  }

  static final MediaSyncService instance = MediaSyncService();

  final ImageProcessEngine _engine;
  final http.Client Function() _httpClientFactory;
  final Uri? _baseUriOverride;

  Future<ActivationSession> Function()? _sessionProvider;
  Future<MediaSyncSummary>? _inFlight;
  Timer? _debounce;

  void _registerEngineHooks() {
    _engine.onLocalMediaChanged = (_, _) => scheduleSync();
    _engine.onlineCatalogSearch = searchCatalog;
    _engine.onlineCatalogDownload = downloadCatalogPhotoToLocal;
  }

  /// Attaches the live authenticated session provider (called by ControllingEngine).
  void attachSessionProvider(Future<ActivationSession> Function() provider) {
    _sessionProvider = provider;
    _registerEngineHooks();
  }

  /// Clears session provider on sign-out / dispose.
  void detachSessionProvider(Future<ActivationSession> Function() provider) {
    if (identical(_sessionProvider, provider)) {
      _sessionProvider = null;
      _debounce?.cancel();
      _debounce = null;
    }
  }

  /// Debounced non-blocking sync nudge when local photos change offline/online.
  void scheduleSync({Duration delay = const Duration(milliseconds: 1200)}) {
    if (_sessionProvider == null) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      _debounce = null;
      unawaited(syncNow());
    });
  }

  Future<http.Response> _api(
    http.Client client,
    ActivationSession session,
    String method,
    String path, {
    Map<String, String>? query,
    String? body,
  }) => AppEnvironment.send(
    client,
    method,
    AppEnvironment.endpoint(
      _baseUriOverride ?? AppEnvironment.sessionBase(session),
      path,
      query: query,
    ),
    headers: {
      'Authorization': 'Bearer ${session.accessToken}',
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      ...AppEnvironment.sessionHeaders(session),
    },
    body: body,
  ).timeout(const Duration(seconds: 20));

  void _log(String message) {
    developer.log(message, name: 'Kallah.MediaSync');
    if (kDebugMode) {
      debugPrint('[Kallah.MediaSync] $message');
    }
  }

  bool _fontBelongsToSession(ActivationSession session, String uid) {
    final scope = KallahCrypto.sha256Hex(utf8.encode(jsonEncode([
      AppEnvironment.buildEnvironment.name, session.tenantUid, session.branchUid,
    ])));
    return uid.startsWith('font-receipt-$scope-');
  }

  Map<String, dynamic> _decodeApiData(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final snippet = response.body.length > 240
          ? response.body.substring(0, 240)
          : response.body;
      throw HttpException(
        'Media API returned HTTP ${response.statusCode}: $snippet',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      final data = decoded['data'];
      if (data is Map<String, dynamic>) return data;
      return decoded;
    }
    throw const FormatException('Unexpected media API JSON response');
  }

  /// Runs a serialized push (pending local originals -> R2 + manifest) followed
  /// by pull (remote manifest -> download missing originals -> local thumbnails).
  Future<MediaSyncSummary> syncNow() {
    final active = _inFlight;
    if (active != null) return active;
    final future = _runSync().whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<MediaSyncSummary> _runSync() async {
    final provider = _sessionProvider;
    if (provider == null) {
      return const MediaSyncSummary(
        uploadedCount: 0,
        pulledCount: 0,
        skippedUnavailableCount: 0,
      );
    }

    ActivationSession session;
    try {
      session = await provider();
    } catch (e) {
      return MediaSyncSummary(
        uploadedCount: 0,
        pulledCount: 0,
        skippedUnavailableCount: 0,
        error: e.toString(),
      );
    }
    final token = (session.accessToken ?? '').trim();
    if (token.isEmpty) {
      return const MediaSyncSummary(
        uploadedCount: 0,
        pulledCount: 0,
        skippedUnavailableCount: 0,
      );
    }

    final client = _httpClientFactory();
    var uploadedCount = 0;
    var pulledCount = 0;
    var skippedUnavailable = 0;
    String? lastError;

    try {
      // 1. PUSH: upload pending local original files to R2 and update manifest.
      final pending = await _engine.listPendingSyncEntities();
      final manifestBatch = <Map<String, Object?>>[];
      final uploadedItems =
          <({String kind, String uid, String sha256, String? objectKey})>[];

      for (final item in pending) {
        final meta = item.meta;
        if (meta.entityKind == 'receipt_font' && !_fontBelongsToSession(session, meta.entityUid)) {
          continue; // Another branch's pending file waits for its own session.
        }
        try {
          if (meta.activeSha256.isEmpty) {
            manifestBatch.add({
              'entity_kind': meta.entityKind,
              'entity_uid': meta.entityUid,
              'entity_name': meta.entityName,
              'active_sha256': '',
              'extension': '',
              'object_key': '',
              'updated_at_ms': meta.activeUpdatedAtMs,
              'device_uid': session.deviceUid ?? '',
            });
            uploadedItems.add((
              kind: meta.entityKind,
              uid: meta.entityUid,
              sha256: '',
              objectKey: null,
            ));
            continue;
          }

          final origPath = item.activeOriginalPath;
          if (origPath == null || !await File(origPath).exists()) continue;
          final originalBytes = await File(origPath).readAsBytes();
          if (meta.entityKind == 'receipt_font') {
            ReceiptFont.validateBytes(originalBytes, requireTamil: true);
            if (KallahCrypto.sha256Hex(originalBytes) != meta.activeSha256) {
              throw const FormatException('Local receipt font hash mismatch.');
            }
          }
          final ext = meta.activeExtension.isEmpty ? 'jpg' : meta.activeExtension;

          final uploadResp = await _api(
                client, session, 'POST', '/api/v1/media/upload-url',
                body: jsonEncode({
                  'entity_kind': meta.entityKind,
                  'entity_uid': meta.entityUid,
                  'entity_name': meta.entityName,
                  'sha256': meta.activeSha256,
                  'extension': ext,
                  'size_bytes': originalBytes.length,
                }),
              );
          final uploadData = _decodeApiData(uploadResp);
          final objectKey = uploadData['object_key']?.toString() ?? '';
          final alreadyExists = uploadData['already_exists'] == true;
          final uploadUrl = uploadData['upload_url']?.toString() ?? '';
          final contentType =
              uploadData['content_type']?.toString() ?? 'image/jpeg';

          if (!alreadyExists) {
            if (uploadUrl.isEmpty) {
              throw const FormatException('Missing presigned upload_url');
            }
            final putResp = await client
                .put(
                  Uri.parse(uploadUrl),
                  headers: {'Content-Type': contentType},
                  body: originalBytes,
                )
                .timeout(const Duration(seconds: 45));
            if (putResp.statusCode < 200 || putResp.statusCode >= 300) {
              throw HttpException(
                'R2 original upload failed (${putResp.statusCode})',
              );
            }
          }

          manifestBatch.add({
            'entity_kind': meta.entityKind,
            'entity_uid': meta.entityUid,
            'entity_name': meta.entityName,
            'active_sha256': meta.activeSha256,
            'extension': ext,
            'object_key': objectKey,
            'updated_at_ms': meta.activeUpdatedAtMs,
            'device_uid': session.deviceUid ?? '',
          });
          uploadedItems.add((
            kind: meta.entityKind,
            uid: meta.entityUid,
            sha256: meta.activeSha256,
            objectKey: objectKey,
          ));
          uploadedCount++;
        } catch (e) {
          lastError = e.toString();
          _log(
            'Media push deferred for ${meta.entityKind}/${meta.entityUid}: $e',
          );
        }
      }

      if (manifestBatch.isNotEmpty) {
        final upsertResp = await _api(
                client, session, 'POST', '/api/v1/media/manifest',
              body: jsonEncode({'entries': manifestBatch}),
            );
        _decodeApiData(upsertResp);
        for (final synced in uploadedItems) {
          await _engine.markSynced(
            entityKind: synced.kind,
            entityUid: synced.uid,
            expectedSha256: synced.sha256,
            r2ObjectKey: synced.objectKey,
          );
        }
      }

      // 2. PULL: inspect branch manifest and download missing newer originals.
      final pullResp = await _api(
                client, session, 'GET', '/api/v1/media/manifest',
                query: const {'include_receipt_fonts': '1'},
          );
      final pullData = _decodeApiData(pullResp);
      final rawEntries = (pullData['entries'] as List?) ?? const [];

      for (final raw in rawEntries) {
        if (raw is! Map) continue;
        final entityKind = raw['entity_kind']?.toString() ?? '';
        final entityUid = raw['entity_uid']?.toString() ?? '';
        final remoteName = (raw['entity_name']?.toString() ?? '').trim();
        final remoteSha = (raw['active_sha256']?.toString() ?? '').toLowerCase();
        final remoteExt = (raw['extension']?.toString() ?? 'jpg').toLowerCase();
        final remoteKey = raw['object_key']?.toString() ?? '';
        final remoteUpdatedAtMs = (raw['updated_at_ms'] as num?)?.toInt() ?? 0;
        if (entityKind.isEmpty || entityUid.isEmpty) continue;
        if (entityKind == 'receipt_font' && !_fontBelongsToSession(session, entityUid)) continue;

        final localMeta = await _engine.readEntityMeta(
          entityKind: entityKind,
          entityUid: entityUid,
        );
        final localTs = localMeta?.activeUpdatedAtMs ?? 0;
        if (localMeta != null &&
            localMeta.activeSha256 == remoteSha &&
            localTs >= remoteUpdatedAtMs) {
          continue;
        }
        // Respect newer local change (Last-Write-Wins).
        if (localMeta != null && localTs > remoteUpdatedAtMs) {
          continue;
        }

        // Intentional clear propagated from another device (preserves local history).
        if (remoteSha.isEmpty) {
          if (localMeta != null && localMeta.activeSha256.isNotEmpty) {
            await _engine.clear(
              entityKind: entityKind,
              entityUid: entityUid,
              preserveHistory: true,
              markPendingUpload: false,
              updatedAtMs: remoteUpdatedAtMs,
            );
          }
          continue;
        }

        // Zero-download fast path: if this hash is already in local history, just activate it!
        final activatedLocal = await _engine.activateFromHistory(
          entityKind: entityKind,
          entityUid: entityUid,
          sha256: remoteSha,
          markPendingUpload: false,
          updatedAtMs: remoteUpdatedAtMs,
          r2ObjectKey: remoteKey,
        );
        if (activatedLocal != null) {
          pulledCount++;
          continue;
        }

        if (remoteKey.isEmpty) continue;
        try {
          final dlInfoResp = await _api(
                client, session, 'POST', '/api/v1/media/download-url',
                body: jsonEncode({'object_key': remoteKey}),
              )
              .timeout(const Duration(seconds: 20));
          final dlInfo = _decodeApiData(dlInfoResp);
          final available = dlInfo['available'] == true;
          final downloadUrl = dlInfo['download_url']?.toString() ?? '';
          if (!available || downloadUrl.isEmpty) {
            // File was deleted from R2: NEVER delete or alter existing local files.
            skippedUnavailable++;
            continue;
          }

          final fileResp = await client
              .get(Uri.parse(downloadUrl))
              .timeout(const Duration(seconds: 45));
          if (fileResp.statusCode == 404) {
            skippedUnavailable++;
            continue;
          }
          if (fileResp.statusCode < 200 || fileResp.statusCode >= 300) {
            throw HttpException(
              'R2 original download failed (${fileResp.statusCode})',
            );
          }
          final bytes = Uint8List.fromList(fileResp.bodyBytes);
          final actualSha = KallahCrypto.sha256Hex(bytes);
          if (actualSha != remoteSha) {
            developer.log(
              'Media pull SHA-256 mismatch for $entityKind/$entityUid; skipping.',
              name: 'Kallah.MediaSync',
            );
            continue;
          }

          // Save original locally & generate Windows/Mobile thumbnails locally!
          await _engine.processBytes(
            entityKind: entityKind,
            entityUid: entityUid,
            entityName: remoteName,
            bytes: bytes,
            extension: remoteExt.isEmpty ? 'jpg' : remoteExt,
            source: 'sync',
            markPendingUpload: false,
            updatedAtMs: remoteUpdatedAtMs,
            r2ObjectKey: remoteKey,
          );
          pulledCount++;
        } catch (e) {
          lastError = e.toString();
          _log('Media pull skipped for $entityKind/$entityUid: $e');
        }
      }
    } catch (e) {
      lastError = e.toString();
      _log('Media sync cycle error: $e');
    } finally {
      client.close();
    }

    return MediaSyncSummary(
      uploadedCount: uploadedCount,
      pulledCount: pulledCount,
      skippedUnavailableCount: skippedUnavailable,
      error: lastError,
    );
  }

  /// Searches the curated server R2 catalog (`catalog/products/` or
  /// `catalog/categories/`) for original photos matching [query].
  Future<List<OnlineCatalogPhoto>> searchCatalog({
    required String entityKind,
    required String query,
    int limit = 24,
  }) async {
    final provider = _sessionProvider;
    if (provider == null) {
      throw StateError('Sign in to search online product photos.');
    }
    final session = await provider();
    final token = (session.accessToken ?? '').trim();
    if (token.isEmpty) {
      throw StateError('Active session token required to search online photos.');
    }
    final client = _httpClientFactory();
    try {
      final resp = await _api(
                client, session, 'GET', '/api/v1/media/catalog/search',
                query: {
              'kind': entityKind.toLowerCase(),
              'q': query.trim(),
              'limit': '$limit',
            },
          );
      final data = _decodeApiData(resp);
      final rawItems = (data['items'] as List?) ?? const [];
      return rawItems
          .whereType<Map>()
          .map(
            (m) => OnlineCatalogPhoto.fromJson(
              m.map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
          .where((p) => p.downloadUrl.isNotEmpty)
          .toList(growable: false);
    } finally {
      client.close();
    }
  }

  /// Downloads a selected curated catalog original photo into local
  /// [ImageProcessEngine] storage so the app displays it 100% offline from local
  /// disk and syncs the original to all other devices in the branch.
  Future<ProcessedEntityImage> downloadCatalogPhotoToLocal({
    required OnlineCatalogPhoto photo,
    required String entityKind,
    required String entityUid,
    String? entityName,
  }) async {
    final client = _httpClientFactory();
    try {
      final resp = await client
          .get(Uri.parse(photo.downloadUrl))
          .timeout(const Duration(seconds: 45));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException(
          'Catalog photo download failed (${resp.statusCode})',
        );
      }
      final bytes = Uint8List.fromList(resp.bodyBytes);
      return await _engine.processBytes(
        entityKind: entityKind,
        entityUid: entityUid,
        entityName: (entityName ?? '').trim().isNotEmpty
            ? entityName!.trim()
            : photo.title,
        bytes: bytes,
        extension: photo.extension.isEmpty ? 'jpg' : photo.extension,
        source: 'catalog',
        markPendingUpload: true,
      );
    } finally {
      client.close();
    }
  }
}
