import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Explicit device-local scope. Caller must independently authorize this scope.
final class VoiceTrainingScope {
  VoiceTrainingScope({required this.tenantUid, required this.branchUid}) {
    final safe = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
    if (!safe.hasMatch(tenantUid) || !safe.hasMatch(branchUid)) {
      throw ArgumentError('Invalid training scope');
    }
  }
  final String tenantUid;
  final String branchUid;
}


final class VoiceTrainingSessionSummary {
  const VoiceTrainingSessionSummary({
    required this.sessionId,
    required this.metadata,
  });

  final String sessionId;
  final Map<String, dynamic> metadata;
}

final class VoiceTrainingSample {
  const VoiceTrainingSample({
    required this.sessionId,
    required this.metadata,
    required this.wavBytes,
  });

  final String sessionId;
  final Map<String, dynamic> metadata;
  final Uint8List wavBytes;
}

/// Encrypted single-file session envelope. No plaintext audio or JSON on disk.
/// AAD binds the envelope to its tenant, branch and session.
final class VoiceTrainingStore {
  VoiceTrainingStore._();
  static final instance = VoiceTrainingStore._();
  final _cipher = AesGcm.with256bits();
  final _secure = const FlutterSecureStorage();
  final _random = Random.secure();
  Future<void> _tail = Future.value();

  Future<T> _serialize<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  String newSessionId() {
    final random = List<int>.generate(16, (_) => _random.nextInt(256));
    return random.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  String _keyName(VoiceTrainingScope scope) =>
      'voice_training_v1:${scope.tenantUid}:${scope.branchUid}';

  Future<SecretKey> _key(VoiceTrainingScope scope, {bool create = false}) async {
    final name = _keyName(scope);
    final saved = await _secure.read(key: name);
    if (saved != null) {
      final key = base64Decode(saved);
      if (key.length != 32) throw StateError('invalid_voice_training_key');
      return SecretKey(key);
    }
    if (!create) throw StateError('voice_training_key_missing');
    final root = await _scopeDir(scope);
    if (await root.exists() && !(await root.list().isEmpty)) {
      throw StateError('voice_training_key_missing_for_existing_data');
    }
    final key = await _cipher.newSecretKey();
    await _secure.write(key: name, value: base64Encode(await key.extractBytes()));
    return key;
  }

  Future<Directory> _scopeDir(VoiceTrainingScope scope) async {
    final root = await getApplicationSupportDirectory();
    return Directory(p.join(root.path, 'voice_training',
        scope.tenantUid, scope.branchUid));
  }

  Future<File> _file(VoiceTrainingScope scope, String id) async {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw ArgumentError('Invalid voice session ID');
    }
    final root = await _scopeDir(scope);
    return File(p.join(root.path, '$id.voice.enc'));
  }

  List<int> _aad(VoiceTrainingScope scope, String id) =>
      utf8.encode('${_keyName(scope)}:$id');

  Future<void> _write(File target, VoiceTrainingScope scope, String id,
      Map<String, dynamic> payload, SecretKey key) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(payload)), secretKey: key, aad: _aad(scope, id),
    );
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.tmp');
    try {
      await temp.writeAsBytes(box.concatenation(), flush: true);
      await temp.rename(target.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<Map<String, dynamic>> _read(File target, VoiceTrainingScope scope,
      String id, SecretKey key) async {
    final box = SecretBox.fromConcatenation(await target.readAsBytes(),
        nonceLength: 12, macLength: 16);
    final bytes = await _cipher.decrypt(box, secretKey: key, aad: _aad(scope, id));
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
  }

  Future<void> save({
    required VoiceTrainingScope scope,
    required String sessionId,
    required Uint8List wav,
    required Map<String, dynamic> metadata,
  }) => _serialize(() async {
    if (metadata['training_consent'] != true) {
      throw StateError('voice_training_consent_required');
    }
    final target = await _file(scope, sessionId);
    if (await target.exists()) throw StateError('voice_session_exists');
    final key = await _key(scope, create: true);
    await _write(target, scope, sessionId, {
      'schema_version': 1,
      'audio_format': 'wav_pcm16_mono_16000',
      'audio_base64': base64Encode(wav),
      'metadata': metadata,
    }, key);
  });

  Future<void> confirm({
    required VoiceTrainingScope scope,
    required String sessionId,
    required String entityId,
    String? correctedTranscript,
  }) => _serialize(() async {
    final file = await _file(scope, sessionId);
    final key = await _key(scope);
    final payload = await _read(file, scope, sessionId, key);
    final metadata = Map<String, dynamic>.from(payload['metadata'] as Map);
    if (metadata['selection_status'] != 'unconfirmed') {
      throw StateError('voice_selection_already_confirmed');
    }
    final candidates = (metadata['candidates'] as List).cast<Map>();
    final matches = candidates.where((c) => c['id'] == entityId);
    if (matches.length != 1) throw StateError('voice_selection_not_in_results');
    metadata['selected_entity_id'] = entityId;
    metadata['selected_entity_name'] = matches.single['name'];
    metadata['corrected_transcript'] = correctedTranscript;
    metadata['selection_status'] = 'confirmed';
    metadata['confirmed_at_utc'] = DateTime.now().toUtc().toIso8601String();
    metadata['sync_status'] = 'Not Synced';
    payload['metadata'] = metadata;
    await _write(file, scope, sessionId, payload, key);
  });


  /// Lists sessions only inside the supplied tenant/branch scope.
  /// Audio remains encrypted on disk and is not returned by this method.
  Future<List<VoiceTrainingSessionSummary>> listSessions(
    VoiceTrainingScope scope,
  ) =>
      _serialize(() async {
        final root = await _scopeDir(scope);
        if (!await root.exists()) {
          return const <VoiceTrainingSessionSummary>[];
        }
        final files = await root
            .list(followLinks: false)
            .where((item) => item is File && item.path.endsWith('.voice.enc'))
            .cast<File>()
            .toList();
        if (files.isEmpty) {
          return const <VoiceTrainingSessionSummary>[];
        }
        final key = await _key(scope);
        final sessions = <VoiceTrainingSessionSummary>[];
        for (final file in files) {
          final filename = p.basename(file.path);
          final id = filename.substring(
            0,
            filename.length - '.voice.enc'.length,
          );
          if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) continue;
          final payload = await _read(file, scope, id, key);
          final rawMetadata = payload['metadata'];
          if (rawMetadata is! Map) {
            throw StateError('voice_training_metadata_invalid');
          }
          sessions.add(VoiceTrainingSessionSummary(
            sessionId: id,
            metadata: Map<String, dynamic>.from(rawMetadata),
          ));
        }
        sessions.sort((a, b) {
          final aDate = DateTime.tryParse(
                a.metadata['created_at_utc']?.toString() ?? '',
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          final bDate = DateTime.tryParse(
                b.metadata['created_at_utc']?.toString() ?? '',
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          return bDate.compareTo(aDate);
        });
        return List.unmodifiable(sessions);
      });

  /// Decrypts a recording only into memory for playback; no plaintext file is
  /// written to the application directory or shared storage.
  Future<VoiceTrainingSample> readSession({
    required VoiceTrainingScope scope,
    required String sessionId,
  }) =>
      _serialize(() async {
        final file = await _file(scope, sessionId);
        if (!await file.exists()) throw StateError('voice_session_not_found');
        final key = await _key(scope);
        final payload = await _read(file, scope, sessionId, key);
        if (payload['audio_format'] != 'wav_pcm16_mono_16000') {
          throw StateError('voice_audio_format_unsupported');
        }
        final encoded = payload['audio_base64'];
        final rawMetadata = payload['metadata'];
        if (encoded is! String || rawMetadata is! Map) {
          throw StateError('voice_training_payload_invalid');
        }
        return VoiceTrainingSample(
          sessionId: sessionId,
          metadata: Map<String, dynamic>.from(rawMetadata),
          wavBytes: Uint8List.fromList(base64Decode(encoded)),
        );
      });

  /// Test-only ground-truth label, restricted to the fixed product test flow.
  /// It cannot annotate customer, supplier or live business sessions.
  Future<void> confirmTestSelection({
    required VoiceTrainingScope scope,
    required String sessionId,
    required String entityId,
    required String entityName,
    String? correctedTranscript,
  }) =>
      _serialize(() async {
        if (entityId.trim().isEmpty || entityName.trim().isEmpty) {
          throw ArgumentError('Test product selection is required');
        }
        final file = await _file(scope, sessionId);
        final key = await _key(scope);
        final payload = await _read(file, scope, sessionId, key);
        final metadata = Map<String, dynamic>.from(payload['metadata'] as Map);
        if (metadata['source_module'] != 'test_page' ||
            metadata['entity_type'] != 'product' ||
            metadata['training_consent'] != true) {
          throw StateError('voice_test_selection_not_allowed');
        }
        if (metadata['selection_status'] != 'unconfirmed') {
          throw StateError('voice_selection_already_confirmed');
        }
        metadata['selected_entity_id'] = entityId;
        metadata['selected_entity_name'] = entityName;
        metadata['corrected_transcript'] = correctedTranscript;
        metadata['selection_status'] = 'confirmed';
        metadata['selection_source'] = 'test_expected_product';
        metadata['confirmed_at_utc'] = DateTime.now().toUtc().toIso8601String();
        metadata['sync_status'] = 'Not Synced';
        payload['metadata'] = metadata;
        await _write(file, scope, sessionId, payload, key);
      });

  Future<void> delete(VoiceTrainingScope scope, String id) =>
      _serialize(() async {
        final file = await _file(scope, id);
        if (await file.exists()) await file.delete();
        final temp = File('${file.path}.tmp');
        if (await temp.exists()) await temp.delete();
      });
}
