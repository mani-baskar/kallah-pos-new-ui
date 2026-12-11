import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:app_kallah_pos/activation/secure_device_store.dart';
import 'package:app_kallah_pos/core/common/voice_model/voice_dsp.dart';
import 'package:app_kallah_pos/core/common/voice_model/voice_model_store.dart';
import 'package:app_kallah_pos/core/common/voice_model/voice_neural_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Synthesizes a 16 kHz formant-modulated PCM16 tone burst with leading/trailing
/// silence so we can deterministically test DSP, MFCC+Delta, DTW, and training.
Uint8List _synthUtterance({
  required double f1,
  required double f2,
  int durationMs = 700,
  double noiseAmp = 0.01,
}) {
  const sr = VoiceDsp.sampleRate;
  const padSamples = 3200; // 200ms silence pad on each side
  final speechSamples = (sr * durationMs) ~/ 1000;
  final total = padSamples * 2 + speechSamples;
  final floats = Float32List(total);
  final rng = math.Random(42);
  for (var i = 0; i < total; i++) {
    var v = (rng.nextDouble() * 2 - 1) * noiseAmp;
    if (i >= padSamples && i < padSamples + speechSamples) {
      final t = (i - padSamples) / sr;
      final env = math.sin(math.pi * (i - padSamples) / speechSamples);
      v += env *
          (0.55 * math.sin(2 * math.pi * f1 * t) +
              0.35 * math.sin(2 * math.pi * f2 * t));
    }
    floats[i] = v.clamp(-1.0, 1.0);
  }
  return VoiceDsp.floatToPcm16(floats);
}

void main() {
  test('VoiceDsp trims silence, applies noise cancel, and extracts MFCC+Delta', () {
    final pcm = _synthUtterance(f1: 420, f2: 1450, noiseAmp: 0.02);
    final raw = VoiceDsp.pcm16ToFloat(pcm);
    final cleaned = VoiceDsp.preprocess(raw, noiseCancel: true);
    expect(cleaned.length, lessThan(raw.length));
    expect(cleaned.length, greaterThan(4000));

    final features = VoiceDsp.extractFeatures(raw, noiseCancel: true);
    expect(features, isNotEmpty);
    expect(features.first.length, VoiceDsp.featureDims);
  });

  test('VoiceModelStore trains incrementally (existing + new) and matches via DTW', () async {
    final tempDir = await Directory.systemTemp.createTemp('kallah_vm_test_');
    try {
      final store = VoiceModelStore(
        scopeKey: 'unit_test',
        rootDirectoryProvider: () async => tempDir,
      );
      final milk = defaultVoiceModelProducts[0];
      final bread = defaultVoiceModelProducts[1];

      // 1. Save initial clip for Milk and train v1
      final milkPcm = _synthUtterance(f1: 350, f2: 1100, durationMs: 650);
      await store.saveSample(
        product: milk,
        wavBytes: VoiceDsp.encodeWav(milkPcm),
        durationMs: 650,
        noiseCancelled: true,
      );
      final modelV1 = await store.trainModel();
      expect(modelV1.modelVersion, 1);
      expect(modelV1.productCount, 1);
      expect(modelV1.sampleCount, 1);

      // 2. Add new clip for Bread and re-train v2 (must merge existing Milk + new Bread!)
      final breadPcm = _synthUtterance(f1: 880, f2: 2650, durationMs: 750);
      await store.saveSample(
        product: bread,
        wavBytes: VoiceDsp.encodeWav(breadPcm),
        durationMs: 750,
        noiseCancelled: true,
      );
      final modelV2 = await store.trainModel();
      expect(modelV2.modelVersion, 2);
      expect(modelV2.productCount, 2);
      expect(modelV2.sampleCount, 2);

      // 3. Test Voice matching: slightly varied utterance for Milk must rank Milk #1
      final queryMilk = _synthUtterance(f1: 360, f2: 1120, durationMs: 680);
      final outcomeMilk = await store.matchAudio(
        pcm16: queryMilk,
        noiseCancel: true,
      );
      expect(outcomeMilk.matches, isNotEmpty);
      expect(outcomeMilk.matches.first.productId, milk.id);
      expect(outcomeMilk.matches.first.confidence, greaterThan(0.5));

      // 4. Slightly varied utterance for Bread must rank Bread #1
      final queryBread = _synthUtterance(f1: 865, f2: 2620, durationMs: 720);
      final outcomeBread = await store.matchAudio(
        pcm16: queryBread,
        noiseCancel: true,
      );
      expect(outcomeBread.matches, isNotEmpty);
      expect(outcomeBread.matches.first.productId, bread.id);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('Hybrid neural partial-phrase matches "aavin paal" against trained "aavin paal 100 ml"', () async {
    expect(
      VoiceNeuralEngine.scorePartialPhrase('aavin paal', ['aavin paal 100 ml']),
      greaterThan(0.90),
    );
    expect(
      VoiceNeuralEngine.scorePartialPhrase('ஆவின் பால்', ['ஆவின் பால் 100 ml']),
      greaterThan(0.90),
    );
    expect(
      VoiceNeuralEngine.scorePartialPhrase('ஆவின் பால்', ['டாடா உப்பு 1kg']),
      lessThan(0.45),
    );

    final tempDir = await Directory.systemTemp.createTemp('kallah_vm_hybrid_');
    try {
      final store = VoiceModelStore(
        scopeKey: 'hybrid_test',
        rootDirectoryProvider: () async => tempDir,
      );
      final milk = defaultVoiceModelProducts[0];
      final salt = defaultVoiceModelProducts[2];

      final milkPcm = _synthUtterance(f1: 350, f2: 1100, durationMs: 900);
      final saltPcm = _synthUtterance(f1: 820, f2: 2400, durationMs: 700);
      await store.saveSample(
        product: milk,
        wavBytes: VoiceDsp.encodeWav(milkPcm),
        durationMs: 900,
        noiseCancelled: true,
      );
      await store.saveSample(
        product: salt,
        wavBytes: VoiceDsp.encodeWav(saltPcm),
        durationMs: 700,
        noiseCancelled: true,
      );

      var call = 0;
      final trained = await store.trainModel(
        language: 'ta',
        transcriber: (_, _) async => (call++ == 0)
            ? 'ஆவின் பால் 100 ml'
            : 'டாடா உப்பு 1 கிலோ',
      );
      expect(trained.neuralEnabled, isTrue);

      // User tests with shortened phrase "ஆவின் பால்" (dropped "100 ml")
      final shortQuery = _synthUtterance(f1: 355, f2: 1110, durationMs: 550);
      final outcome = await store.matchAudio(
        pcm16: shortQuery,
        noiseCancel: true,
        language: 'ta',
        transcriber: (_, _) async => 'ஆவின் பால்',
      );
      expect(outcome.usedNeural, isTrue);
      expect(outcome.heardText, 'ஆவின் பால்');
      expect(outcome.matches.first.productId, milk.id);
      expect(outcome.matches.first.confidence, greaterThan(0.85));
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('VoiceModelStore syncPendingToR2 uploads pending WAV clips and trained model', () async {
    final tempDir = await Directory.systemTemp.createTemp('kallah_vm_r2_');
    final uploadedKeys = <String>[];
    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/v1/voice-models/upload-url') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final kind = body['kind'];
        final filename = body['filename'];
        final key = kind == 'sample'
            ? 'voice-models/tenants/1/branches/2/samples/${body['product_id']}/$filename'
            : 'voice-models/tenants/1/branches/2/models/$filename';
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'object_key': key,
              'upload_url': 'https://r2.example.invalid/$key',
              'content_type': body['content_type'],
              'expires_in_seconds': 300,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.method == 'PUT' && request.url.host == 'r2.example.invalid') {
        uploadedKeys.add(request.url.path.substring(1));
        return http.Response('', 200);
      }
      return http.Response('Not Found', 404);
    });

    final fakeSession = ActivationSession(
      username: 'owner',
      licenseKey: 'LC-TEST',
      deviceKey: 'DA-TEST',
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      expiresAt: DateTime.utc(2027, 11, 20),
      tenantUid: '1',
      branchUid: '2',
      deviceUid: '10',
      userId: 10,
      roleCode: 'owner',
      accessToken: 'fake-bearer-token',
    );

    try {
      final store = VoiceModelStore(
        scopeKey: 'r2_test',
        rootDirectoryProvider: () async => tempDir,
        httpClient: mockClient,
        sessionLoader: () async => fakeSession,
      );
      final pcm = _synthUtterance(f1: 500, f2: 1800, durationMs: 600);
      await store.saveSample(
        product: defaultVoiceModelProducts[0],
        wavBytes: VoiceDsp.encodeWav(pcm),
        durationMs: 600,
        noiseCancelled: true,
      );
      await store.trainModel();

      final summary = await store.syncPendingToR2();
      expect(summary.uploadedSamples, 1);
      expect(summary.uploadedModel, isTrue);
      expect(summary.pendingSamples, 0);
      expect(uploadedKeys, hasLength(2));
      expect(uploadedKeys.any((k) => k.endsWith('.wav')), isTrue);
      expect(uploadedKeys.any((k) => k.endsWith('/models/latest.json')), isTrue);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}
