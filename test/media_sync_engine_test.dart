import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:app_kallah_pos/core/common/image_process/image_process_engine.dart';
import 'package:app_kallah_pos/core/common/image_process/image_prompt_builder.dart';
import 'package:app_kallah_pos/core/common/image_process/media_backup_bundle.dart';
import 'package:app_kallah_pos/core/common/image_process/media_sync_service.dart';
import 'package:app_kallah_pos/core/common/print/print_engine.dart';
import 'package:app_kallah_pos/core/common/print/printer_models.dart';
import 'package:app_kallah_pos/core/common/sync/sync_policy.dart';
import 'package:app_kallah_pos/core/config/app_environment.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

/// Valid minimal 1x1 PNG (red pixel).
final Uint8List _redPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  ),
);

/// Valid minimal 1x1 PNG (blue pixel).
final Uint8List _bluePng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPj/HwADBwIAMCbHYQAAAABJRU5ErkJggg==',
  ),
);

/// Valid minimal 1x1 PNG (green pixel).
final Uint8List _greenPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  ),
);

ActivationSession _fakeSession(String deviceUid) => ActivationSession(
  username: 'owner',
  licenseKey: 'LIC-TEST',
  deviceKey: 'DEV-KEY',
  databaseKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
  expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
  accessToken: 'fake-jwt-token',
  tenantUid: '1',
  branchUid: '1',
  deviceUid: deviceUid,
);

/// In-memory simulation of `api.kallah.in/api/v1/media/*` + Cloudflare R2 bucket.
class _FakeR2MediaServer {
  final requests = <Uri>[];
  final contentTypes = <String, String>{};
  final Map<String, Uint8List> r2Objects = <String, Uint8List>{};
  final Map<String, Map<String, Object?>> manifestEntries =
      <String, Map<String, Object?>>{};
  final Map<String, ({String title, String ext, Uint8List bytes})> catalog =
      <String, ({String title, String ext, Uint8List bytes})>{};

  http.Client createClient() => MockClient((request) async {
    final uri = request.url;
    requests.add(uri);
    // Direct presigned R2 object PUT / GET simulation
    if (uri.host == 'r2.test') {
      final key = uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;
      if (request.method == 'PUT') {
        contentTypes[key] = request.headers['content-type'] ?? '';
        r2Objects[key] = Uint8List.fromList(request.bodyBytes);
        return http.Response('', 200);
      }
      if (request.method == 'GET') {
        final bytes = r2Objects[key] ?? catalog[key]?.bytes;
        if (bytes == null) return http.Response('Not Found', 404);
        return http.Response.bytes(bytes, 200);
      }
    }

    if (uri.path == '/api/v1/media/upload-url' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final kind = body['entity_kind'] as String;
      final sha = body['sha256'] as String;
      final ext = body['extension'] as String;
      final entityName = (body['entity_name'] as String?) ?? '';
      final slug = ImageProcessEngine.sanitizeNameSlug(
        entityName,
        fallback: kind,
      );
      final key =
          'tenants/KALLAH01-BR01/media/$kind/DEV-1/${slug}_${sha.substring(0, 8)}.$ext';
      final exists = r2Objects.containsKey(key);
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': {
            'already_exists': exists,
            'object_key': key,
            'upload_url': exists ? null : 'https://r2.test/$key',
            'content_type': kind == 'receipt_font' ? 'font/$ext' : 'image/png',
          },
        }),
        200,
      );
    }

    if (uri.path == '/api/v1/media/manifest' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final list = (body['entries'] as List).cast<Map<String, dynamic>>();
      for (final item in list) {
        final k = '${item['entity_kind']}::${item['entity_uid']}';
        final incomingTs = (item['updated_at_ms'] as num).toInt();
        final prevTs =
            (manifestEntries[k]?['updated_at_ms'] as num?)?.toInt() ?? 0;
        if (incomingTs >= prevTs) {
          manifestEntries[k] = Map<String, Object?>.from(item);
        }
      }
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': {'accepted': list.length, 'total_entries': manifestEntries.length},
        }),
        200,
      );
    }

    if (uri.path == '/api/v1/media/manifest' && request.method == 'GET') {
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': {'entries': manifestEntries.values.toList()},
        }),
        200,
      );
    }

    if (uri.path == '/api/v1/media/download-url' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final key = body['object_key'] as String;
      final exists = r2Objects.containsKey(key) || catalog.containsKey(key);
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': {
            'available': exists,
            'object_key': key,
            'download_url': exists ? 'https://r2.test/$key' : null,
            'size_bytes': exists ? (r2Objects[key] ?? catalog[key]!.bytes).length : 0,
          },
        }),
        200,
      );
    }

    if (uri.path == '/api/v1/media/catalog/search' && request.method == 'GET') {
      final q = (uri.queryParameters['q'] ?? '').toLowerCase();
      final matches = catalog.entries
          .where((e) => q.isEmpty || e.value.title.toLowerCase().contains(q))
          .map(
            (e) => {
              'object_key': e.key,
              'title': e.value.title,
              'extension': e.value.ext,
              'size_bytes': e.value.bytes.length,
              'download_url': 'https://r2.test/${e.key}',
            },
          )
          .toList();
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': {'items': matches},
        }),
        200,
      );
    }

    return http.Response('Unhandled ${request.method} $uri', 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Custom Tamil fonts survive offline restart and transfer both ways as original files', () async {
    final prefix =
        'font-receipt-${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([AppEnvironment.buildEnvironment.name, '1', '1'])))}-';
    final uidA = '${prefix}version-a', uidB = '${prefix}version-b';
    final dirA = await Directory.systemTemp.createTemp('kallah_font_device_a_');
    final dirB = await Directory.systemTemp.createTemp('kallah_font_device_b_');
    addTearDown(() async {
      await dirA.delete(recursive: true);
      await dirB.delete(recursive: true);
    });
    final server = _FakeR2MediaServer();
    final engineA = ImageProcessEngine(documentsDirectory: () async => dirA);
    final bytesA = await PrintEngine.bundledReceiptFont(
      ReceiptFont.notoSansTamil,
    );
    await engineA.processBytes(
      entityKind: 'receipt_font',
      entityUid: uidA,
      entityName: 'Tamil Sans',
      bytes: bytesA,
      extension: 'ttf',
      updatedAtMs: 1000,
    );
    expect(
      (await engineA.listPendingSyncEntities()).single.meta.pendingUpload,
      isTrue,
    );
    var online = false;
    Future<ActivationSession> providerA() async => _fakeSession('device-a');
    final restarted = ImageProcessEngine(documentsDirectory: () async => dirA);
    final syncA = MediaSyncService(
      engine: restarted,
      httpClientFactory: () => online
          ? server.createClient()
          : MockClient((_) async => http.Response('{}', 503)),
      baseUri: Uri.parse('https://api.kallah.in'),
    )..attachSessionProvider(providerA);
    addTearDown(() => syncA.detachSessionProvider(providerA));
    expect((await syncA.syncNow()).error, isNotNull);
    expect(
      (await restarted.listPendingSyncEntities()).single.meta.pendingUpload,
      isTrue,
    );
    online = true;
    final pushed = await syncA.syncNow();
    expect(pushed.error, isNull);
    expect(pushed.uploadedCount, 1);
    expect(server.r2Objects.values.single, bytesA);
    expect(server.contentTypes.values.single, 'font/ttf');
    expect(await restarted.listPendingSyncEntities(), isEmpty);
    final engineB = ImageProcessEngine(documentsDirectory: () async => dirB);
    Future<ActivationSession> providerB() async => _fakeSession('device-b');
    final syncB = MediaSyncService(
      engine: engineB,
      httpClientFactory: server.createClient,
      baseUri: Uri.parse('https://api.kallah.in'),
    )..attachSessionProvider(providerB);
    addTearDown(() => syncB.detachSessionProvider(providerB));
    final pulled = await syncB.syncNow();
    expect(pulled.error, isNull);
    expect(pulled.pulledCount, 1);
    final fontB = await engineB.resolveExisting(
      entityKind: 'receipt_font',
      entityUid: uidA,
    );
    expect(await File(fontB!.originalPath).readAsBytes(), bytesA);
    expect((await File(fontB.mobileThumbPath).readAsBytes()).take(4), [
      137,
      80,
      78,
      71,
    ]);
    final bytesB = await PrintEngine.bundledReceiptFont(
      ReceiptFont.notoSerifTamil,
    );
    await engineB.processBytes(
      entityKind: 'receipt_font',
      entityUid: uidB,
      entityName: 'Tamil Serif',
      bytes: bytesB,
      extension: 'ttf',
      updatedAtMs: 2000,
    );
    expect((await syncB.syncNow()).uploadedCount, 1);
    expect((await syncA.syncNow()).pulledCount, 1);
    final replacementA = await restarted.resolveExisting(
      entityKind: 'receipt_font',
      entityUid: uidB,
    );
    expect(await File(replacementA!.originalPath).readAsBytes(), bytesB);
    final originalA = await restarted.resolveExisting(
      entityKind: 'receipt_font',
      entityUid: uidA,
    );
    expect(
      await File(originalA!.originalPath).readAsBytes(),
      bytesA,
      reason: 'New versions never overwrite old references',
    );
    expect(
      server.r2Objects.length,
      2,
      reason: 'Thumbnails are local; only originals transfer',
    );
    final foreignUid = 'font-receipt-${'f' * 64}-other-branch';
    await engineB.processBytes(
      entityKind: 'receipt_font',
      entityUid: foreignUid,
      bytes: bytesB,
      extension: 'ttf',
    );
    expect(
      (await syncB.syncNow()).uploadedCount,
      0,
      reason: 'Other branch pending files never upload in this session',
    );
    server.manifestEntries['receipt_font::$foreignUid'] = {
      ...server.manifestEntries['receipt_font::$uidB']!,
      'entity_uid': foreignUid,
    };
    await syncA.syncNow();
    expect(
      await restarted.readEntityMeta(
        entityKind: 'receipt_font',
        entityUid: foreignUid,
      ),
      isNull,
      reason:
          'Out-of-scope incoming font references never enter the local cache',
    );
    expect(
      server.requests.where(
        (uri) =>
            uri.path.endsWith('/media/manifest') &&
            uri.queryParameters['include_receipt_fonts'] == '1',
      ),
      isNotEmpty,
    );
    await expectLater(
      engineB.processBytes(
        entityKind: 'receipt_font',
        entityUid: 'bad-font',
        bytes: _redPng,
        extension: 'ttf',
      ),
      throwsFormatException,
    );
    expect(
      await engineB.readEntityMeta(
        entityKind: 'receipt_font',
        entityUid: 'bad-font',
      ),
      isNull,
    );
    await expectLater(
      engineB.processBytes(
        entityKind: 'product',
        entityUid: 'bad-product',
        bytes: bytesA,
        extension: 'ttf',
      ),
      throwsArgumentError,
    );
  });

  test('Corrupt pending font never blocks unrelated photo uploads', () async {
    final dir = await Directory.systemTemp.createTemp('kallah_font_corrupt_');
    addTearDown(() => dir.delete(recursive: true));
    final engine = ImageProcessEngine(documentsDirectory: () async => dir);
    final server = _FakeR2MediaServer();
    Future<ActivationSession> provider() async => _fakeSession('font-device');
    final sync = MediaSyncService(
      engine: engine,
      httpClientFactory: server.createClient,
      baseUri: Uri.parse('https://api.kallah.in'),
    )..attachSessionProvider(provider);
    addTearDown(() => sync.detachSessionProvider(provider));
    final prefix =
        'font-receipt-${KallahCrypto.sha256Hex(utf8.encode(jsonEncode([AppEnvironment.buildEnvironment.name, '1', '1'])))}-';
    final original = Uint8List.fromList(
      await PrintEngine.bundledReceiptFont(ReceiptFont.notoSansTamil),
    );
    final font = await engine.processBytes(
      entityKind: 'receipt_font',
      entityUid: '${prefix}corrupt',
      bytes: original,
      extension: 'ttf',
    );
    original[original.length - 1] ^= 1;
    await File(font.originalPath).writeAsBytes(original);
    await engine.processBytes(
      entityKind: 'product',
      entityUid: 'unrelated-photo',
      bytes: _redPng,
      extension: 'png',
    );
    final result = await sync.syncNow();
    expect(result.error, contains('hash mismatch'));
    expect(result.uploadedCount, 1);
    expect(server.r2Objects.values.single, _redPng);
    final pending = await engine.listPendingSyncEntities();
    expect(pending.single.meta.entityKind, 'receipt_font');
  });

  test(
    'Multi-device original-only sync, Device B replacement, local history, and R2 delete safety',
    () async {
      final dirA = await Directory.systemTemp.createTemp('kallah_dev_a_');
      final dirB = await Directory.systemTemp.createTemp('kallah_dev_b_');
      final dirC = await Directory.systemTemp.createTemp('kallah_dev_c_');
      addTearDown(() async {
        for (final d in [dirA, dirB, dirC]) {
          if (await d.exists()) await d.delete(recursive: true);
        }
      });

      final server = _FakeR2MediaServer();
      final engineA = ImageProcessEngine(documentsDirectory: () async => dirA);
      final engineB = ImageProcessEngine(documentsDirectory: () async => dirB);
      final engineC = ImageProcessEngine(documentsDirectory: () async => dirC);

      final syncA = MediaSyncService(
        engine: engineA,
        httpClientFactory: server.createClient,
        baseUri: Uri.parse('https://api.kallah.in'),
      )..attachSessionProvider(() async => _fakeSession('dev-a'));

      final syncB = MediaSyncService(
        engine: engineB,
        httpClientFactory: server.createClient,
        baseUri: Uri.parse('https://api.kallah.in'),
      )..attachSessionProvider(() async => _fakeSession('dev-b'));

      final syncC = MediaSyncService(
        engine: engineC,
        httpClientFactory: server.createClient,
        baseUri: Uri.parse('https://api.kallah.in'),
      )..attachSessionProvider(() async => _fakeSession('dev-c'));

      // 1. Device A adds Photo A (red) offline for Product A with readable name.
      final savedA = await engineA.processBytes(
        entityKind: 'product',
        entityUid: 'prod_tea',
        entityName: 'Masala Tea',
        bytes: _redPng,
        extension: 'png',
        updatedAtMs: 1000,
      );
      expect(p.basename(savedA.originalPath), startsWith('masala_tea_'));
      expect(await File(savedA.originalPath).readAsBytes(), _redPng);
      expect(await File(savedA.windowsThumbPath).exists(), isTrue);
      expect(await File(savedA.mobileThumbPath).exists(), isTrue);

      // 2. Device A syncs -> ONLY exact original bytes are uploaded to R2 under readable key.
      final pushA = await syncA.syncNow();
      expect(pushA.uploadedCount, 1);
      expect(server.r2Objects.length, 1);
      expect(
        server.r2Objects.keys.single,
        contains('tenants/KALLAH01-BR01/media/product/DEV-1/masala_tea_'),
      );
      expect(server.r2Objects.values.single, _redPng);

      // 3. Device B syncs -> downloads original from R2 and generates local thumbs.
      final pullB = await syncB.syncNow();
      expect(pullB.pulledCount, 1);
      final resolvedB1 = await engineB.resolveExisting(
        entityKind: 'product',
        entityUid: 'prod_tea',
      );
      expect(resolvedB1, isNotNull);
      expect(await File(resolvedB1!.originalPath).readAsBytes(), _redPng);
      expect(await File(resolvedB1.windowsThumbPath).exists(), isTrue);
      expect(await File(resolvedB1.mobileThumbPath).exists(), isTrue);

      // 4. Device B replaces Product A with Photo B (blue) -> syncs back to Device A!
      await engineB.processBytes(
        entityKind: 'product',
        entityUid: 'prod_tea',
        bytes: _bluePng,
        extension: 'png',
        updatedAtMs: 2000,
      );
      final pushB = await syncB.syncNow();
      expect(pushB.uploadedCount, 1);

      final pullA = await syncA.syncNow();
      expect(pullA.pulledCount, 1);

      // Device A now shows Photo B active AND retains Photo A in local Recommended history!
      final resolvedA2 = await engineA.resolveExisting(
        entityKind: 'product',
        entityUid: 'prod_tea',
      );
      expect(await File(resolvedA2!.originalPath).readAsBytes(), _bluePng);
      final historyA = await engineA.listLocalHistory(
        entityKind: 'product',
        entityUid: 'prod_tea',
      );
      expect(historyA.length, 2);
      expect(historyA.first.isActive, isTrue);
      expect(historyA.last.isActive, isFalse);

      // 5. Admin deletes ALL objects from R2 -> existing devices MUST keep local files!
      server.r2Objects.clear();
      final resyncA = await syncA.syncNow();
      final resyncB = await syncB.syncNow();
      expect(resyncA.error, isNull);
      expect(resyncB.error, isNull);
      expect(
        await File(
          (await engineA.resolveExisting(
            entityKind: 'product',
            entityUid: 'prod_tea',
          ))!
              .originalPath,
        ).readAsBytes(),
        _bluePng,
      );

      // A brand new Device C sees missing R2 file -> skips gracefully without crash.
      final pullC = await syncC.syncNow();
      expect(pullC.skippedUnavailableCount, 1);
      expect(pullC.error, isNull);

      // 6. Device A switches back to Photo A from local Recommended history 100% offline.
      final switched = await engineA.activateFromHistory(
        entityKind: 'product',
        entityUid: 'prod_tea',
        sha256: historyA.last.sha256,
      );
      expect(switched, isNotNull);
      expect(await File(switched!.originalPath).readAsBytes(), _redPng);
    },
  );

  test(
    'Legacy kallah_media/<kind>/<uid>/original.<ext> folder auto-migrates and syncs to other devices',
    () async {
      final dirPhone = await Directory.systemTemp.createTemp('kallah_leg_ph_');
      final dirEmu = await Directory.systemTemp.createTemp('kallah_leg_em_');
      addTearDown(() async {
        for (final d in [dirPhone, dirEmu]) {
          if (await d.exists()) await d.delete(recursive: true);
        }
      });

      // Seed legacy folder on Phone exactly like pre-update installs (`item-0ce7.../original.png`).
      final legacyDir = Directory(
        p.join(
          dirPhone.path,
          'kallah_media',
          'product',
          'item-0ce703d17028681075121eeabc84704f',
        ),
      );
      await legacyDir.create(recursive: true);
      await File(p.join(legacyDir.path, 'original.png')).writeAsBytes(_greenPng);

      final server = _FakeR2MediaServer();
      final enginePhone = ImageProcessEngine(
        documentsDirectory: () async => dirPhone,
      );
      final engineEmu = ImageProcessEngine(
        documentsDirectory: () async => dirEmu,
      );

      final syncPhone = MediaSyncService(
        engine: enginePhone,
        httpClientFactory: server.createClient,
        baseUri: Uri.parse('https://api.kallah.in'),
      )..attachSessionProvider(() async => _fakeSession('phone-1'));

      final syncEmu = MediaSyncService(
        engine: engineEmu,
        httpClientFactory: server.createClient,
        baseUri: Uri.parse('https://api.kallah.in'),
      )..attachSessionProvider(() async => _fakeSession('emu-1'));

      final push = await syncPhone.syncNow();
      expect(push.uploadedCount, 1);
      expect(server.r2Objects.values.single, _greenPng);

      final pull = await syncEmu.syncNow();
      expect(pull.pulledCount, 1);
      final emuResolved = await engineEmu.resolveExisting(
        entityKind: 'product',
        entityUid: 'item-0ce703d17028681075121eeabc84704f',
      );
      expect(emuResolved, isNotNull);
      expect(await File(emuResolved!.originalPath).readAsBytes(), _greenPng);
    },
  );

  test(
    'Fetch Online Photos searches server catalog and saves original locally for offline use',
    () async {
      final dir = await Directory.systemTemp.createTemp('kallah_cat_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final server = _FakeR2MediaServer();
      server.catalog['catalog/products/lemon_tea.png'] = (
        title: 'Lemon Tea',
        ext: 'png',
        bytes: _greenPng,
      );
      server.catalog['catalog/products/filter_coffee.png'] = (
        title: 'Filter Coffee',
        ext: 'png',
        bytes: _redPng,
      );

      final engine = ImageProcessEngine(documentsDirectory: () async => dir);
      final sync = MediaSyncService(
        engine: engine,
        httpClientFactory: server.createClient,
        baseUri: Uri.parse('https://api.kallah.in'),
      )..attachSessionProvider(() async => _fakeSession('dev-cat'));

      final results = await sync.searchCatalog(
        entityKind: 'product',
        query: 'lemon tea',
      );
      expect(results.length, 1);
      expect(results.single.title, 'Lemon Tea');

      final saved = await sync.downloadCatalogPhotoToLocal(
        photo: results.single,
        entityKind: 'product',
        entityUid: 'prod_lemon_tea',
      );
      expect(await File(saved.originalPath).readAsBytes(), _greenPng);
      expect(await File(saved.mobileThumbPath).exists(), isTrue);

      // Deleting catalog object on server does not affect local offline image!
      server.catalog.clear();
      final local = await engine.resolveExisting(
        entityKind: 'product',
        entityUid: 'prod_lemon_tea',
      );
      expect(local, isNotNull);
      expect(await File(local!.originalPath).readAsBytes(), _greenPng);
    },
  );

  test(
    'MediaBackupBundle exports and restores encrypted DB together with all local photos',
    () async {
      final srcDir = await Directory.systemTemp.createTemp('kallah_bk_src_');
      final dstDir = await Directory.systemTemp.createTemp('kallah_bk_dst_');
      addTearDown(() async {
        for (final d in [srcDir, dstDir]) {
          if (await d.exists()) await d.delete(recursive: true);
        }
      });

      final engineSrc = ImageProcessEngine(
        documentsDirectory: () async => srcDir,
      );
      await engineSrc.processBytes(
        entityKind: 'product',
        entityUid: 'prod_tea',
        bytes: _redPng,
        extension: 'png',
      );
      await engineSrc.processBytes(
        entityKind: 'product',
        entityUid: 'prod_tea',
        bytes: _bluePng,
        extension: 'png',
      );

      final dbFile = File(p.join(srcDir.path, 'kallah_pos.db'));
      await dbFile.writeAsBytes(utf8.encode('ENCRYPTED_SQLCIPHER_PAYLOAD'));
      final manifestFile = File(p.join(srcDir.path, 'manifest.json'));
      await manifestFile.writeAsString(jsonEncode({'schema_version': 8}));

      final bundle = await MediaBackupBundle.pack(
        dbFile: dbFile,
        manifestFile: manifestFile,
        mediaRoot: await engineSrc.mediaRootDirectory(),
      );
      expect(MediaBackupBundle.isBundleBytes(bundle), isTrue);

      final restoredDbDir = Directory(p.join(dstDir.path, 'db_out'));
      final restoredManifest = File(p.join(dstDir.path, 'manifest_out.json'));
      final restoredMediaRoot = Directory(p.join(dstDir.path, 'kallah_media'));
      final unpacked = await MediaBackupBundle.unpack(
        bundleBytes: bundle,
        mediaRoot: restoredMediaRoot,
        extractDbDir: restoredDbDir,
        extractManifestTo: restoredManifest,
      );

      expect(unpacked.dbFileName, 'kallah_pos.db');
      expect(unpacked.mediaFilesRestored, greaterThanOrEqualTo(6));
      expect(
        await File(p.join(restoredDbDir.path, 'kallah_pos.db')).readAsString(),
        'ENCRYPTED_SQLCIPHER_PAYLOAD',
      );

      // Restored device reads BOTH active image and local history 100% offline!
      final engineDst = ImageProcessEngine(
        documentsDirectory: () async => dstDir,
      );
      final restoredActive = await engineDst.resolveExisting(
        entityKind: 'product',
        entityUid: 'prod_tea',
      );
      expect(await File(restoredActive!.originalPath).readAsBytes(), _bluePng);
      final restoredHistory = await engineDst.listLocalHistory(
        entityKind: 'product',
        entityUid: 'prod_tea',
      );
      expect(restoredHistory.length, 2);
    },
  );

  testWidgets(
    'EntityImagePickerField displays Fetch Online Photos and switches local Recommended history',
    (tester) async {
      late Directory dir;
      late ImageProcessEngine engine;
      late ProcessedEntityImage first;

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('kallah_ui_');
        engine = ImageProcessEngine(documentsDirectory: () async => dir);
        first = await engine.processBytes(
          entityKind: 'product',
          entityUid: 'prod_chai',
          bytes: _redPng,
          extension: 'png',
        );
        await engine.processBytes(
          entityKind: 'product',
          entityUid: 'prod_chai',
          bytes: _bluePng,
          extension: 'png',
        );
      });
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        if (await dir.exists()) {
          try {
            await dir.delete(recursive: true);
          } on FileSystemException {
            // Windows image decoder may hold temp file briefly during teardown.
          }
        }
      });

      ProcessedEntityImage? changedTo;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: EntityImagePickerField(
                entityKind: 'product',
                entityUid: 'prod_chai',
                label: 'Lemon Tea',
                engine: engine,
                onChanged: (img) => changedTo = img,
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('edit-image-btn')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('edit-image-btn')));
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        if (find.text('Recommended (Saved Locally)').evaluate().isNotEmpty) {
          break;
        }
      }

      expect(find.text('Edit Image · Product'), findsOneWidget);
      expect(find.text('Fetch Online Photos'), findsOneWidget);
      expect(find.text('Recommended (Saved Locally)'), findsOneWidget);

      // Tap the previously saved local photo in the Recommended strip inside the unified dialog.
      await tester.tap(
        find.byKey(ValueKey('local-history-${first.sha256.substring(0, 8)}')),
      );
      for (var i = 0; i < 30 && changedTo == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }

      expect(changedTo, isNotNull);
      expect(changedTo!.sha256, first.sha256);
    },
  );

  testWidgets(
    'EntityImagePickerField requires valid entity name before opening unified Edit Image dialog',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var searchCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: EntityImagePickerField(
                entityKind: 'product',
                entityUid: 'draft_test_name_guard',
                label: '',
                labelController: controller,
                searchOnlinePhotos: ({
                  required String entityKind,
                  required String query,
                  int limit = 24,
                }) async {
                  searchCalled = true;
                  return const [];
                },
                downloadOnlinePhoto: ({
                  required OnlineCatalogPhoto photo,
                  required String entityKind,
                  required String entityUid,
                  String? entityName,
                }) async => throw UnimplementedError(),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Enter name first to edit image'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('edit-image-btn')));
      await tester.pump();
      expect(find.text('Edit Image · Product'), findsNothing);
      expect(
        find.text(
          'Please enter a valid product name first before adding an image.',
        ),
        findsOneWidget,
      );

      // Typing a valid product name unlocks the unified Edit Image dialog live.
      controller.text = 'Lemon Tea';
      await tester.pump();
      expect(find.text('Default icon (auto-matched)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('edit-image-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Edit Image · Product'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('fetch-online-photos-btn')));
      await tester.pump();
      expect(searchCalled, isTrue);
    },
  );

  test(
    'EntityImagePromptBuilder uses bottom-right Text 1 alignment and adapts per entityKind',
    () {
      expect(ImageProcessEngine.mobileThumbSize, 480);
      expect(ImageProcessEngine.windowsThumbSize, 512);

      final pureProduct = EntityImagePromptBuilder.build(
        entityKind: 'product',
        subjectName: 'Watermelon Juice',
        blurredBackground: false,
        relatedIngredients: true,
      );
      expect(pureProduct, contains('Product: Watermelon Juice'));
      expect(pureProduct, contains('Background: NO'));
      expect(pureProduct, contains('Related Ingredients: AUTO'));
      expect(pureProduct, contains('Text 1 (Bottom-Right Overlay): NONE'));
      expect(pureProduct, contains('Text 2 (Top-Right Ribbon): NONE'));
      expect(pureProduct, contains('#FFFFFF solid white'));
      expect(pureProduct, contains('Do NOT add ANY text'));

      final overlaidProduct = EntityImagePromptBuilder.build(
        entityKind: 'product',
        subjectName: 'Watermelon Juice',
        blurredBackground: true,
        relatedIngredients: true,
        text1: 'தர்பூசணி ஜூஸ்',
        text1Language: 'Tamil',
        text2: 'PARCEL',
      );
      expect(overlaidProduct, contains('Background: YES'));
      expect(overlaidProduct, contains('Text 1 Language: Tamil'));
      expect(overlaidProduct, contains('RIGHT-ALIGNED'));
      expect(overlaidProduct, contains('bottom-left 38% completely clear'));
      expect(overlaidProduct, contains('"தர்பூசணி ஜூஸ்" in Tamil script'));
      expect(overlaidProduct, contains('45-degree diagonal corner ribbon'));
      expect(overlaidProduct, contains('"PARCEL"'));

      final supplierPrompt = EntityImagePromptBuilder.build(
        entityKind: 'supplier',
        subjectName: 'Aavin Dairy',
        blurredBackground: true,
      );
      expect(supplierPrompt, contains('Supplier: Aavin Dairy'));
      expect(supplierPrompt, isNot(contains('Related Ingredients:')));
      expect(supplierPrompt, contains('wholesale supply'));
    },
  );

  testWidgets(
    'Unified Edit Image dialog defaults Text 1 to product name and copies prompt to clipboard',
    (tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text']?.toString();
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final controller = TextEditingController(text: 'Lemon Tea');
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: EntityImagePickerField(
                entityKind: 'product',
                entityUid: 'draft_prompt_ui',
                label: 'Lemon Tea',
                labelController: controller,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('edit-image-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Edit Image · Product'), findsOneWidget);
      // Verify Text 1 defaults to the product name right away!
      final text1Field = tester.widget<TextField>(
        find.byKey(const ValueKey('prompt-text1-field')),
      );
      expect(text1Field.controller?.text, 'Lemon Tea');

      await tester.ensureVisible(find.byKey(const ValueKey('prompt-bg-no')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('prompt-bg-no')));

      await tester.ensureVisible(find.text('PARCEL'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PARCEL'));
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const ValueKey('copy-ai-prompt-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('copy-ai-prompt-btn')));
      await tester.pumpAndSettle();

      expect(copiedText, isNotNull);
      expect(copiedText, contains('Product: Lemon Tea'));
      expect(copiedText, contains('Background: NO'));
      expect(copiedText, contains('Text 1 (Bottom-Right Overlay): Lemon Tea'));
      expect(copiedText, contains('RIGHT-ALIGNED'));
      expect(copiedText, contains('PARCEL'));
    },
  );
}
