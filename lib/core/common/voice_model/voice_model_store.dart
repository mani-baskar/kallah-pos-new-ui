import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../activation/secure_device_store.dart';
import '../../config/app_environment.dart';
import 'voice_dsp.dart';
import 'voice_neural_engine.dart';

/// Product item shown in the guided 1-by-1 voice trainer.
final class VoiceModelProduct {
  const VoiceModelProduct({
    required this.id,
    required this.name,
    required this.subtitle,
  });

  final String id;
  final String name;
  final String subtitle;
}

/// Default isolated sample catalogue for the Test Page Voice Model trainer.
const List<VoiceModelProduct> defaultVoiceModelProducts = [
  VoiceModelProduct(
    id: 'prod_aavin_milk',
    name: 'Aavin Milk 500ml',
    subtitle: 'ஆவின் பால் · aavin milk',
  ),
  VoiceModelProduct(
    id: 'prod_britannia_bread',
    name: 'Britannia Bread 400g',
    subtitle: 'பிரிட்டானியா பிரெட் · bread',
  ),
  VoiceModelProduct(
    id: 'prod_tata_salt',
    name: 'Tata Salt 1kg',
    subtitle: 'டாடா உப்பு · tata salt',
  ),
  VoiceModelProduct(
    id: 'prod_colgate_paste',
    name: 'Colgate Toothpaste 100g',
    subtitle: 'கோல்கேட் பேஸ்ட் · colgate',
  ),
  VoiceModelProduct(
    id: 'prod_arun_icecream',
    name: 'Arun Ice Cream 1L',
    subtitle: 'அருண் ஐஸ்கிரீம் · ice cream',
  ),
];

/// Metadata for a single locally saved product voice clip (.wav).
final class VoiceSampleRecord {
  const VoiceSampleRecord({
    required this.sampleId,
    required this.productId,
    required this.productName,
    required this.wavRelativePath,
    required this.durationMs,
    required this.noiseCancelled,
    required this.createdAtUtc,
    required this.r2SyncStatus,
    this.r2ObjectKey,
  });

  final String sampleId;
  final String productId;
  final String productName;
  final String wavRelativePath;
  final int durationMs;
  final bool noiseCancelled;
  final String createdAtUtc;
  final String r2SyncStatus; // 'pending' | 'synced' | 'error'
  final String? r2ObjectKey;

  VoiceSampleRecord copyWith({
    String? r2SyncStatus,
    String? r2ObjectKey,
  }) => VoiceSampleRecord(
    sampleId: sampleId,
    productId: productId,
    productName: productName,
    wavRelativePath: wavRelativePath,
    durationMs: durationMs,
    noiseCancelled: noiseCancelled,
    createdAtUtc: createdAtUtc,
    r2SyncStatus: r2SyncStatus ?? this.r2SyncStatus,
    r2ObjectKey: r2ObjectKey ?? this.r2ObjectKey,
  );

  Map<String, Object?> toJson() => {
    'sample_id': sampleId,
    'product_id': productId,
    'product_name': productName,
    'wav_relative_path': wavRelativePath,
    'duration_ms': durationMs,
    'noise_cancelled': noiseCancelled,
    'created_at_utc': createdAtUtc,
    'r2_sync_status': r2SyncStatus,
    'r2_object_key': r2ObjectKey,
  };

  factory VoiceSampleRecord.fromJson(Map<String, dynamic> json) =>
      VoiceSampleRecord(
        sampleId: json['sample_id']?.toString() ?? '',
        productId: json['product_id']?.toString() ?? '',
        productName: json['product_name']?.toString() ?? '',
        wavRelativePath: json['wav_relative_path']?.toString() ?? '',
        durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
        noiseCancelled: json['noise_cancelled'] != false,
        createdAtUtc: json['created_at_utc']?.toString() ?? '',
        r2SyncStatus: json['r2_sync_status']?.toString() ?? 'pending',
        r2ObjectKey: json['r2_object_key']?.toString(),
      );
}

/// One trained acoustic + neural spoken template linked to a product.
final class VoiceProductTemplate {
  const VoiceProductTemplate({
    required this.sampleId,
    required this.productId,
    required this.productName,
    required this.features,
    this.transcript,
  });

  final String sampleId;
  final String productId;
  final String productName;
  final List<List<double>> features;
  final String? transcript;

  Map<String, Object?> toJson() => {
    'sample_id': sampleId,
    'product_id': productId,
    'product_name': productName,
    'transcript': transcript,
    'features': features,
  };

  factory VoiceProductTemplate.fromJson(Map<String, dynamic> json) {
    final rawFrames = (json['features'] as List?) ?? const [];
    final frames = rawFrames
        .whereType<List>()
        .map(
          (row) => row
              .map((v) => (v as num).toDouble())
              .toList(growable: false),
        )
        .toList(growable: false);
    final rawTranscript = json['transcript']?.toString().trim();
    return VoiceProductTemplate(
      sampleId: json['sample_id']?.toString() ?? '',
      productId: json['product_id']?.toString() ?? '',
      productName: json['product_name']?.toString() ?? '',
      transcript: (rawTranscript == null || rawTranscript.isEmpty)
          ? null
          : rawTranscript,
      features: frames,
    );
  }
}

/// Trained local hybrid model merging all existing + newly added clips.
final class TrainedVoiceModel {
  const TrainedVoiceModel({
    required this.modelVersion,
    required this.trainedAtUtc,
    required this.productCount,
    required this.sampleCount,
    required this.templates,
    this.language = 'ta',
    this.neuralEnabled = false,
    this.r2SyncStatus = 'pending',
    this.r2ObjectKey,
  });

  final int modelVersion;
  final String trainedAtUtc;
  final int productCount;
  final int sampleCount;
  final List<VoiceProductTemplate> templates;
  final String language;
  final bool neuralEnabled;
  final String r2SyncStatus;
  final String? r2ObjectKey;

  TrainedVoiceModel copyWith({
    String? r2SyncStatus,
    String? r2ObjectKey,
  }) => TrainedVoiceModel(
    modelVersion: modelVersion,
    trainedAtUtc: trainedAtUtc,
    productCount: productCount,
    sampleCount: sampleCount,
    templates: templates,
    language: language,
    neuralEnabled: neuralEnabled,
    r2SyncStatus: r2SyncStatus ?? this.r2SyncStatus,
    r2ObjectKey: r2ObjectKey ?? this.r2ObjectKey,
  );

  Map<String, Object?> toJson() => {
    'model_version': modelVersion,
    'trained_at_utc': trainedAtUtc,
    'product_count': productCount,
    'sample_count': sampleCount,
    'language': language,
    'neural_enabled': neuralEnabled,
    'r2_sync_status': r2SyncStatus,
    'r2_object_key': r2ObjectKey,
    'templates': [for (final t in templates) t.toJson()],
  };

  factory TrainedVoiceModel.fromJson(Map<String, dynamic> json) {
    final rawTemplates = (json['templates'] as List?) ?? const [];
    return TrainedVoiceModel(
      modelVersion: (json['model_version'] as num?)?.toInt() ?? 1,
      trainedAtUtc: json['trained_at_utc']?.toString() ?? '',
      productCount: (json['product_count'] as num?)?.toInt() ?? 0,
      sampleCount: (json['sample_count'] as num?)?.toInt() ?? 0,
      language: json['language']?.toString() ?? 'ta',
      neuralEnabled: json['neural_enabled'] == true,
      r2SyncStatus: json['r2_sync_status']?.toString() ?? 'pending',
      r2ObjectKey: json['r2_object_key']?.toString(),
      templates: rawTemplates
          .whereType<Map>()
          .map(
            (m) => VoiceProductTemplate.fromJson(
              Map<String, dynamic>.from(m),
            ),
          )
          .toList(growable: false),
    );
  }
}

/// Ranked match candidate returned by [VoiceModelStore.matchAudio].
final class VoiceMatchResult {
  const VoiceMatchResult({
    required this.productId,
    required this.productName,
    required this.confidence,
    required this.distance,
    required this.matchedSampleId,
    this.neuralScore,
    this.matchedPhrase,
  });

  final String productId;
  final String productName;
  final double confidence; // 0.0 .. 1.0
  final double distance;
  final String matchedSampleId;
  final double? neuralScore;
  final String? matchedPhrase;
}

/// Full result of testing a spoken utterance against the hybrid model.
final class VoiceMatchOutcome {
  const VoiceMatchOutcome({
    required this.matches,
    required this.usedNeural,
    this.heardText,
  });

  final List<VoiceMatchResult> matches;
  final bool usedNeural;
  final String? heardText;
}

/// Result of syncing pending local WAV samples + trained model to Cloudflare R2.
final class VoiceR2SyncSummary {
  const VoiceR2SyncSummary({
    required this.uploadedSamples,
    required this.uploadedModel,
    required this.pendingSamples,
    this.message,
  });

  final int uploadedSamples;
  final bool uploadedModel;
  final int pendingSamples;
  final String? message;
}

/// Local-first WAV sample storage, incremental MFCC+DTW model trainer,
/// and Cloudflare R2 sync client (via api.kallah.in presigned PUT URLs).
final class VoiceModelStore {
  VoiceModelStore({
    this.scopeKey = 'voice_model_test',
    Future<Directory> Function()? rootDirectoryProvider,
    this.httpClient,
    this.sessionLoader,
  }) : _rootDirProvider = rootDirectoryProvider ?? getApplicationSupportDirectory;

  final String scopeKey;
  final Future<Directory> Function() _rootDirProvider;
  final http.Client? httpClient;
  final Future<ActivationSession?> Function()? sessionLoader;

  static const _uploadUrlPath = '/api/v1/voice-models/upload-url';
  static const _latestModelPath = '/api/v1/voice-models/latest';

  Future<Directory> _baseDir() async {
    final root = await _rootDirProvider();
    final dir = Directory(p.join(root.path, 'voice_model', scopeKey));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _indexFile() async =>
      File(p.join((await _baseDir()).path, 'samples_index.json'));

  Future<File> _modelFile() async =>
      File(p.join((await _baseDir()).path, 'voice_model.json'));

  Future<List<VoiceSampleRecord>> listSamples() async {
    final file = await _indexFile();
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (m) => VoiceSampleRecord.fromJson(Map<String, dynamic>.from(m)),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeSamplesIndex(List<VoiceSampleRecord> samples) async {
    final file = await _indexFile();
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert([
        for (final s in samples) s.toJson(),
      ]),
      flush: true,
    );
  }

  Future<TrainedVoiceModel?> loadModel() async {
    final file = await _modelFile();
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return TrainedVoiceModel.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// Saves a cleaned 16 kHz mono WAV clip locally and marks it `pending` for R2.
  Future<VoiceSampleRecord> saveSample({
    required VoiceModelProduct product,
    required Uint8List wavBytes,
    required int durationMs,
    required bool noiseCancelled,
  }) async {
    final base = await _baseDir();
    final productDir = Directory(p.join(base.path, 'samples', product.id));
    if (!await productDir.exists()) {
      await productDir.create(recursive: true);
    }
    final now = DateTime.now().toUtc();
    final rand = math.Random().nextInt(9999).toString().padLeft(4, '0');
    final sampleId = 'smp_${now.millisecondsSinceEpoch}_$rand';
    final relPath = p.join('samples', product.id, '$sampleId.wav');
    final wavFile = File(p.join(base.path, relPath));
    await wavFile.writeAsBytes(wavBytes, flush: true);

    final record = VoiceSampleRecord(
      sampleId: sampleId,
      productId: product.id,
      productName: product.name,
      wavRelativePath: relPath,
      durationMs: durationMs,
      noiseCancelled: noiseCancelled,
      createdAtUtc: now.toIso8601String(),
      r2SyncStatus: 'pending',
    );
    final existing = List<VoiceSampleRecord>.from(await listSamples())
      ..add(record);
    await _writeSamplesIndex(existing);
    return record;
  }

  Future<Uint8List?> readSampleWav(VoiceSampleRecord record) async {
    final base = await _baseDir();
    final file = File(p.join(base.path, record.wavRelativePath));
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  Future<void> deleteSample(String sampleId) async {
    final base = await _baseDir();
    final existing = await listSamples();
    final kept = <VoiceSampleRecord>[];
    for (final s in existing) {
      if (s.sampleId == sampleId) {
        final file = File(p.join(base.path, s.wavRelativePath));
        if (await file.exists()) {
          await file.delete();
        }
      } else {
        kept.add(s);
      }
    }
    await _writeSamplesIndex(kept);
  }

  /// Deletes all saved local voice clips and the trained model for a fresh start.
  Future<void> clearAllSamples() async {
    final base = await _baseDir();
    final samplesDir = Directory(p.join(base.path, 'samples'));
    if (await samplesDir.exists()) {
      await samplesDir.delete(recursive: true);
    }
    final idx = await _indexFile();
    if (await idx.exists()) await idx.delete();
    final mdl = await _modelFile();
    if (await mdl.exists()) await mdl.delete();
  }

  /// Trains (or re-trains) the hybrid model by combining ALL existing + newly
  /// recorded local WAV clips across every product, extracting both:
  /// - Neural spoken transcripts (`learned_phrases`) via local `sherpa_onnx`
  /// - 36-dim acoustic MFCC+Delta+Delta2 templates for Subsequence DTW
  Future<TrainedVoiceModel> trainModel({
    String language = 'ta',
    VoiceNeuralModelFiles? neuralFiles,
    Future<String> Function(Uint8List pcm16, String language)? transcriber,
    void Function(int current, int total, String productName)? onProgress,
  }) async {
    final base = await _baseDir();
    final samples = await listSamples();
    final prevModel = await loadModel();
    final resolvedNeural =
        neuralFiles ?? (transcriber == null ? await VoiceNeuralEngine.discoverLocalModel() : null);
    final useNeural = transcriber != null || resolvedNeural != null;

    // Reuse previously transcribed phrases for unchanged samples in same language
    final cachedTranscripts = <String, String>{};
    if (prevModel != null && prevModel.language == language) {
      for (final t in prevModel.templates) {
        if (t.transcript != null && t.transcript!.isNotEmpty) {
          cachedTranscripts[t.sampleId] = t.transcript!;
        }
      }
    }

    final templates = <VoiceProductTemplate>[];
    final productIds = <String>{};

    for (var i = 0; i < samples.length; i++) {
      final sample = samples[i];
      onProgress?.call(i + 1, samples.length, sample.productName);
      final file = File(p.join(base.path, sample.wavRelativePath));
      if (!await file.exists()) continue;
      final wavBytes = await file.readAsBytes();
      final pcm = VoiceDsp.decodeWavPcm(wavBytes);
      if (pcm.isEmpty) continue;
      final floats = VoiceDsp.pcm16ToFloat(pcm);
      final features = VoiceDsp.extractFeatures(
        floats,
        noiseCancel: sample.noiseCancelled,
      );
      if (features.isEmpty) continue;

      String? transcript = cachedTranscripts[sample.sampleId];
      if (transcript == null && useNeural) {
        try {
          final decoded = transcriber != null
              ? await transcriber(pcm, language)
              : await VoiceNeuralEngine.transcribePcm16(
                  pcm,
                  resolvedNeural!,
                  language: language,
                );
          final clean = VoiceNeuralEngine.normalizePhrase(decoded);
          if (clean.isNotEmpty) transcript = clean;
        } catch (_) {
          // Keep acoustic template even if neural decode fails on one clip.
        }
      }

      templates.add(
        VoiceProductTemplate(
          sampleId: sample.sampleId,
          productId: sample.productId,
          productName: sample.productName,
          transcript: transcript,
          features: features,
        ),
      );
      productIds.add(sample.productId);
    }

    final model = TrainedVoiceModel(
      modelVersion: (prevModel?.modelVersion ?? 0) + 1,
      trainedAtUtc: DateTime.now().toUtc().toIso8601String(),
      productCount: productIds.length,
      sampleCount: templates.length,
      language: language,
      neuralEnabled: useNeural,
      templates: templates,
      r2SyncStatus: 'pending',
    );
    final file = await _modelFile();
    await file.writeAsString(jsonEncode(model.toJson()), flush: true);
    return model;
  }

  /// Matches a freshly spoken clip against the hybrid model using:
  /// 1. Neural partial-phrase token/fuzzy match (handles "aavin paal" inside "aavin paal 100 ml")
  /// 2. Subsequence DTW acoustic match (backup & tie-breaker)
  Future<VoiceMatchOutcome> matchAudio({
    required Uint8List pcm16,
    required bool noiseCancel,
    String language = 'ta',
    TrainedVoiceModel? modelOverride,
    List<VoiceModelProduct> catalog = defaultVoiceModelProducts,
    VoiceNeuralModelFiles? neuralFiles,
    Future<String> Function(Uint8List pcm16, String language)? transcriber,
    int limit = 3,
  }) async {
    final model = modelOverride ?? await loadModel();
    if (model == null || model.templates.isEmpty) {
      return const VoiceMatchOutcome(matches: [], usedNeural: false);
    }

    final queryFeatures = VoiceDsp.extractFeatures(
      VoiceDsp.pcm16ToFloat(pcm16),
      noiseCancel: noiseCancel,
    );

    final resolvedNeural =
        neuralFiles ?? (transcriber == null ? await VoiceNeuralEngine.discoverLocalModel() : null);
    String heard = '';
    var usedNeural = false;
    if (transcriber != null || resolvedNeural != null) {
      try {
        final raw = transcriber != null
            ? await transcriber(pcm16, language)
            : await VoiceNeuralEngine.transcribePcm16(
                pcm16,
                resolvedNeural!,
                language: language,
              );
        heard = VoiceNeuralEngine.normalizePhrase(raw);
        usedNeural = heard.isNotEmpty;
      } catch (_) {}
    }

    // Group templates & learned phrases by product
    final templatesByProduct = <String, List<VoiceProductTemplate>>{};
    for (final tpl in model.templates) {
      templatesByProduct.putIfAbsent(tpl.productId, () => []).add(tpl);
    }
    final catalogMap = <String, VoiceModelProduct>{
      for (final p in catalog) p.id: p,
    };

    final scored = <VoiceMatchResult>[];
    for (final entry in templatesByProduct.entries) {
      final productId = entry.key;
      final tpls = entry.value;
      final productName = tpls.first.productName;

      // 1. Acoustic Subsequence DTW score (best across all samples of this product)
      var bestDist = 2.0;
      var bestSampleId = tpls.first.sampleId;
      if (queryFeatures.isNotEmpty) {
        for (final tpl in tpls) {
          final dist = VoiceDsp.subsequenceDtwDistance(
            queryFeatures,
            tpl.features,
          );
          if (dist < bestDist) {
            bestDist = dist;
            bestSampleId = tpl.sampleId;
          }
        }
      }
      final acousticConf = VoiceDsp.distanceToConfidence(bestDist);

      // 2. Neural partial-phrase score across customer's learned phrases + catalog aliases
      double? neuralScore;
      String? matchedPhrase;
      if (usedNeural) {
        final phrases = <String>[
          for (final tpl in tpls)
            if (tpl.transcript != null && tpl.transcript!.isNotEmpty)
              tpl.transcript!,
          productName,
          if (catalogMap[productId] != null)
            ...catalogMap[productId]!.subtitle.split('·'),
        ];
        var bestPhraseScore = 0.0;
        for (final ph in phrases) {
          final s = VoiceNeuralEngine.scorePartialPhrase(heard, [ph]);
          if (s > bestPhraseScore) {
            bestPhraseScore = s;
            matchedPhrase = ph.trim();
          }
        }
        neuralScore = bestPhraseScore;
      }

      final finalConf = usedNeural
          ? (0.85 * (neuralScore ?? 0.0) + 0.15 * acousticConf).clamp(0.0, 1.0)
          : acousticConf;

      scored.add(
        VoiceMatchResult(
          productId: productId,
          productName: productName,
          confidence: finalConf,
          distance: bestDist,
          matchedSampleId: bestSampleId,
          neuralScore: neuralScore,
          matchedPhrase: matchedPhrase,
        ),
      );
    }

    scored.sort((a, b) => b.confidence.compareTo(a.confidence));
    return VoiceMatchOutcome(
      matches: scored.take(limit).toList(growable: false),
      usedNeural: usedNeural,
      heardText: heard.isEmpty ? null : heard,
    );
  }

  /// Uploads pending local WAV clips and latest `voice_model.json` to Cloudflare
  /// R2 via `POST /api/v1/voice-models/upload-url` presigned PUT URLs.
  Future<VoiceR2SyncSummary> syncPendingToR2() async {
    final samples = await listSamples();
    final pendingBefore = samples
        .where((s) => s.r2SyncStatus != 'synced')
        .length;
    final model = await loadModel();
    final modelNeedsSync = model != null && model.r2SyncStatus != 'synced';

    if (pendingBefore == 0 && !modelNeedsSync) {
      return const VoiceR2SyncSummary(
        uploadedSamples: 0,
        uploadedModel: false,
        pendingSamples: 0,
        message: 'All voice clips and model are synced to R2.',
      );
    }

    final session = sessionLoader != null
        ? await sessionLoader!()
        : await SecureDeviceStore().readActivation();
    if (session == null || session.accessToken?.isNotEmpty != true) {
      return VoiceR2SyncSummary(
        uploadedSamples: 0,
        uploadedModel: false,
        pendingSamples: pendingBefore,
        message: 'Saved locally. Activate device to sync clips to R2.',
      );
    }

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    var uploadedSamples = 0;
    var uploadedModel = false;
    String? lastError;

    try {
      final base = await _baseDir();
      final updated = <VoiceSampleRecord>[];

      for (final sample in samples) {
        if (sample.r2SyncStatus == 'synced') {
          updated.add(sample);
          continue;
        }
        final wavFile = File(p.join(base.path, sample.wavRelativePath));
        if (!await wavFile.exists()) {
          updated.add(sample);
          continue;
        }
        try {
          final wavBytes = await wavFile.readAsBytes();
          final objectKey = await _uploadViaPresignedUrl(
            client: client,
            session: session,
            kind: 'sample',
            productId: sample.productId,
            filename: '${sample.sampleId}.wav',
            contentType: 'audio/wav',
            bytes: wavBytes,
          );
          uploadedSamples++;
          updated.add(
            sample.copyWith(r2SyncStatus: 'synced', r2ObjectKey: objectKey),
          );
        } catch (e) {
          lastError = e.toString();
          updated.add(sample.copyWith(r2SyncStatus: 'pending'));
        }
      }
      await _writeSamplesIndex(updated);

      if (modelNeedsSync) {
        try {
          final modelBytes = Uint8List.fromList(
            utf8.encode(jsonEncode(model.toJson())),
          );
          final objectKey = await _uploadViaPresignedUrl(
            client: client,
            session: session,
            kind: 'model',
            productId: null,
            filename: 'latest.json',
            contentType: 'application/json',
            bytes: modelBytes,
          );
          uploadedModel = true;
          final syncedModel = model.copyWith(
            r2SyncStatus: 'synced',
            r2ObjectKey: objectKey,
          );
          await (await _modelFile()).writeAsString(
            jsonEncode(syncedModel.toJson()),
            flush: true,
          );
        } catch (e) {
          lastError = e.toString();
        }
      }

      final pendingAfter = updated
          .where((s) => s.r2SyncStatus != 'synced')
          .length;
      return VoiceR2SyncSummary(
        uploadedSamples: uploadedSamples,
        uploadedModel: uploadedModel,
        pendingSamples: pendingAfter,
        message: lastError == null
            ? 'Synced $uploadedSamples clip(s)${uploadedModel ? ' + trained model' : ''} to R2.'
            : 'Saved locally ($pendingAfter pending R2 sync: $lastError)',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<String> _uploadViaPresignedUrl({
    required http.Client client,
    required ActivationSession session,
    required String kind,
    required String? productId,
    required String filename,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final signUri = AppEnvironment.endpoint(
      AppEnvironment.sessionBase(session), _uploadUrlPath,
    );
    final signReply = await AppEnvironment.send(
          client,
          'POST',
          signUri,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${session.accessToken}',
            ...AppEnvironment.sessionHeaders(session),
          },
          body: jsonEncode({
            'kind': kind,
            'product_id': ?productId,
            'filename': filename,
            'content_type': contentType,
            'size_bytes': bytes.length,
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (signReply.statusCode < 200 || signReply.statusCode >= 300) {
      throw StateError('R2 sign HTTP ${signReply.statusCode}');
    }
    final decoded = jsonDecode(signReply.body);
    if (decoded is! Map || decoded['success'] != true || decoded['data'] is! Map) {
      throw const FormatException('Invalid R2 upload-url response');
    }
    final data = Map<String, dynamic>.from(decoded['data'] as Map);
    final uploadUrl = data['upload_url']?.toString() ?? '';
    final objectKey = data['object_key']?.toString() ?? '';
    if (!uploadUrl.startsWith('https://') || objectKey.isEmpty) {
      throw const FormatException('Missing R2 presigned upload_url');
    }

    final putReply = await client
        .put(
          Uri.parse(uploadUrl),
          headers: {'Content-Type': contentType},
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
    if (putReply.statusCode < 200 || putReply.statusCode >= 300) {
      throw StateError('R2 upload HTTP ${putReply.statusCode}');
    }
    return objectKey;
  }

  /// Pulls the branch's latest trained `voice_model.json` from Cloudflare R2
  /// via `GET /api/v1/voice-models/latest` and updates the local model if newer.
  Future<bool> pullLatestFromR2() async {
    final session = sessionLoader != null
        ? await sessionLoader!()
        : await SecureDeviceStore().readActivation();
    if (session == null || session.accessToken?.isNotEmpty != true) {
      return false;
    }
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final uri = AppEnvironment.endpoint(
        AppEnvironment.sessionBase(session),
        _latestModelPath,
      );
      final reply = await AppEnvironment.send(
        client,
        'GET',
        uri,
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer ${session.accessToken}',
          ...AppEnvironment.sessionHeaders(session),
        },
      ).timeout(const Duration(seconds: 12));
      if (reply.statusCode < 200 || reply.statusCode >= 300) return false;
      final decoded = jsonDecode(reply.body);
      if (decoded is! Map ||
          decoded['success'] != true ||
          decoded['data'] is! Map) {
        return false;
      }
      final data = Map<String, dynamic>.from(decoded['data'] as Map);
      if (data['available'] != true) return false;
      final downloadUrl = data['download_url']?.toString() ?? '';
      if (!downloadUrl.startsWith('https://')) return false;

      final dlReply = await client
          .get(Uri.parse(downloadUrl))
          .timeout(const Duration(seconds: 30));
      if (dlReply.statusCode < 200 || dlReply.statusCode >= 300) return false;
      final remoteJson = jsonDecode(dlReply.body);
      if (remoteJson is! Map<String, dynamic>) return false;
      final remoteModel = TrainedVoiceModel.fromJson(remoteJson);
      final localModel = await loadModel();
      if (localModel != null &&
          localModel.trainedAtUtc.compareTo(remoteModel.trainedAtUtc) >= 0) {
        return false;
      }
      final modelFile = await _modelFile();
      final synced = remoteModel.copyWith(
        r2SyncStatus: 'synced',
        r2ObjectKey: data['object_key']?.toString(),
      );
      await modelFile.writeAsString(jsonEncode(synced.toJson()));
      return true;
    } catch (_) {
      return false;
    } finally {
      if (ownsClient) client.close();
    }
  }
}
