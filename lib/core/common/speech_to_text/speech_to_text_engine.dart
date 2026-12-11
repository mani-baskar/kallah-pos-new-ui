import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'voice_recording.dart';
import 'voice_search.dart';
import 'voice_training.dart';

export 'voice_recording.dart' show InputDevice, InputDeviceType, VoiceRecorder;
export 'voice_search.dart';
export 'voice_training.dart' show VoiceTrainingScope;

import 'package:speech_to_text/speech_to_text.dart';

/// Shared short-phrase speech recognition, independent of all business modules.
/// The caller owns its UI and decides what to do with recognized text.
final class SpeechToTextEngine {
  SpeechToTextEngine._();

  static final SpeechToTextEngine instance = SpeechToTextEngine._();

  final SpeechToText _speech = SpeechToText();
  Future<bool>? _initializing;
  bool _starting = false;
  bool _ending = false;
  bool _active = false;
  int _session = 0;
  void Function(String)? _onError;

  bool _voiceBusy = false;
  bool _voiceCancelled = false;
  VoiceRecorder? _voiceRecorder;

  bool get isListening => _speech.isListening;

  /// Initialize only on explicit use, not on app startup.
  Future<bool> initialize() async {
    if (!Platform.isAndroid && !Platform.isWindows) return false;
    if (_speech.isAvailable) return true;
    final pending = _initializing;
    if (pending != null) return pending;

    final future = _speech.initialize(
      options: [SpeechToText.androidNoBluetooth],
      onError: (error) {
        if (!_active) return;
        final callback = _onError;
        _clearSession();
        callback?.call(error.errorMsg);
      },
      onStatus: (status) {
        if (status == SpeechToText.doneStatus && _active) {
          _clearSession();
        }
      },
    );
    _initializing = future;
    try {
      return await future;
    } finally {
      _initializing = null;
    }
  }

  /// Returns the recognizer's language list, not a guarantee of offline packs.
  Future<List<LocaleName>> getAvailableLanguages() async {
    if (!await initialize()) return const [];
    return _speech.locales();
  }

  /// Request on-device recognition only. No application-level cloud fallback.
  /// Windows dictation remains disabled until its offline behavior is verified.
  Future<bool> startListening({
    required String localeId,
    required void Function(String) onFinalResult,
    required void Function(String) onError,
    void Function(String)? onPartialResult,
  }) async {
    if (_voiceBusy || _starting || _ending || _active || _speech.isListening) {
      onError('speech_session_busy');
      return false;
    }
    if (!Platform.isAndroid) {
      onError('offline_speech_not_verified_on_this_platform');
      return false;
    }

    _starting = true;
    _active = true;
    final session = ++_session;
    _onError = onError;
    bool isCurrent() => _active && _session == session;

    try {
      if (!await initialize()) {
        if (isCurrent()) {
          _clearSession();
          onError('speech_unavailable_or_microphone_permission_denied');
        }
        return false;
      }
      if (!isCurrent()) return false;

      final locales = await _speech.locales();
      if (!isCurrent()) return false;
      final normalized = localeId.replaceAll('-', '_').toLowerCase();
      final matches = locales.where(
        (locale) =>
            locale.localeId.replaceAll('-', '_').toLowerCase() == normalized,
      );
      if (matches.isEmpty) {
        _clearSession();
        onError('speech_language_not_supported');
        return false;
      }

      await _speech.listen(
        onResult: (result) {
          if (!isCurrent()) return;
          final words = result.recognizedWords.trim();
          if (result.finalResult) {
            if (words.isNotEmpty) onFinalResult(words);
          } else if (words.isNotEmpty) {
            onPartialResult?.call(words);
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: matches.first.localeId,
          onDevice: true,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
        ),
      );
      if (_session != session) {
        await _speech.cancel();
        return false;
      }
      return _active;
    } catch (_) {
      if (isCurrent()) {
        _clearSession();
        onError('speech_recognition_failed');
      }
      return false;
    } finally {
      _starting = false;
    }
  }

  /// Stop listening and allow the recognizer to deliver its final result.
  Future<void> stopListening() async {
    if (_starting || _ending || !_active) return;
    _ending = true;
    try {
      await _speech.stop();
    } catch (_) {
      final callback = _onError;
      _clearSession();
      callback?.call('speech_stop_failed');
    } finally {
      _ending = false;
    }
  }

  /// Discard this session and suppress any subsequent result callbacks.
  Future<void> cancelListening() async {
    if (_ending) return;
    final callback = _onError;
    _clearSession();
    _ending = true;
    try {
      await _speech.cancel();
    } catch (_) {
      callback?.call('speech_cancel_failed');
    } finally {
      _ending = false;
    }
  }


  /// Captures once, decodes locally, ranks caller-authorized records, and
  /// optionally persists a training sample. Call only from a visible user action.
  Future<VoiceSearchResult> searchByVoice({
    required VoiceTrainingScope scope,
    required String entityType,
    required String sourceModule,
    required String localeId,
    required VoiceOfflineModel model,
    required Future<bool> Function(VoiceTrainingScope scope) authorize,
    required VoiceSearchProvider searchProvider,
    required bool trainingConsent,
    List<VoiceCorrection> corrections = const [],
    int correctionRuleVersion = 1,
    int maxResults = 10,
    int silenceDurationMs = 1000,
    int maxDurationMs = 15000,
    double silenceThresholdDb = -42,
    InputDevice? inputDevice,
  }) async {
    if (_voiceBusy || _starting || _ending || _active || _speech.isListening) {
      throw StateError('speech_session_busy');
    }
    if (!Platform.isAndroid && !Platform.isWindows) {
      throw StateError('voice_platform_not_supported');
    }
    if (entityType.trim().isEmpty || sourceModule.trim().isEmpty ||
        maxResults < 1 || maxResults > 50 || correctionRuleVersion < 1) {
      throw ArgumentError('Invalid voice search parameters');
    }
    _voiceBusy = true;
    _voiceCancelled = false;
    final observer = _VoiceLifecycleObserver(cancelVoiceSearch);
    WidgetsBinding.instance.addObserver(observer);
    final store = VoiceTrainingStore.instance;
    final id = store.newSessionId();
    var saved = false;
    Future<void> check() async {
      if (_voiceCancelled || !await authorize(scope) || _voiceCancelled) {
        throw StateError('voice_cancelled_or_scope_not_authorized');
      }
    }
    try {
      await check();
      final language = localeId.split(RegExp('[-_]')).first.toLowerCase();
      if (!RegExp(r'^[a-z]{2}$').hasMatch(language)) {
        throw ArgumentError('Invalid speech language');
      }
      await model.validate();
      await check();
      final recorder = VoiceRecorder();
      _voiceRecorder = recorder;
      final audio = await recorder.capture(
        silenceMs: silenceDurationMs,
        maxDurationMs: maxDurationMs,
        thresholdDb: silenceThresholdDb,
        device: inputDevice,
      );
      _voiceRecorder = null;
      await check();
      String raw = '';
      String? failure;
      try {
        raw = await _decodeVoice(audio.samples, model, language);
      } catch (_) {
        failure = 'offline_recognition_failed';
      }
      await check();
      final normalized = VoiceSearch.normalize(raw, corrections);
      List<VoiceCandidate> matches = const [];
      if (normalized.isNotEmpty && failure == null) {
        try {
          final pool = await searchProvider(entityType, normalized);
          matches = VoiceSearch.rank(
            query: normalized, candidates: pool, limit: maxResults,
          );
        } catch (_) {
          failure = 'voice_search_failed';
        }
      }
      await check();
      if (trainingConsent) {
        await store.save(
          scope: scope, sessionId: id, wav: audio.toWav(),
          metadata: {
            'session_id': id,
            'entity_type': entityType,
            'source_module': sourceModule,
            'language': localeId,
            'raw_text': raw,
            'normalized_text': normalized,
            'corrected_transcript': null,
            'selection_status': 'unconfirmed',
            'selected_entity_id': null,
            'selected_entity_name': null,
            'training_consent': true,
            'duration_ms': audio.durationMs,
            'recognition_engine': 'sherpa_onnx_whisper',
            'model_version': model.version,
            'correction_rule_version': correctionRuleVersion,
            'recognition_error': failure,
            'candidates': [
              for (final item in matches) {'id': item.id, 'name': item.name},
            ],
            'created_at_utc': DateTime.now().toUtc().toIso8601String(),
            'sync_status': 'Not Synced',
          },
        );
        saved = true;
      }
      await check();
      return VoiceSearchResult(
        sessionId: id, rawText: raw, normalizedText: normalized,
        candidates: matches, trainingSaved: saved, error: failure,
      );
    } catch (_) {
      if (saved) await store.delete(scope, id);
      rethrow;
    } finally {
      WidgetsBinding.instance.removeObserver(observer);
      _voiceRecorder = null;
      _voiceBusy = false;
    }
  }

  bool get isVoiceSearchActive => _voiceBusy;

  void stopVoiceSearch() => _voiceRecorder?.stop();

  void cancelVoiceSearch() {
    if (!_voiceBusy) return;
    _voiceCancelled = true;
    _voiceRecorder?.cancel();
  }

  /// The caller rechecks authorization and the selected entity's current
  /// eligibility before invoking this method. No business record is modified.
  Future<void> confirmVoiceSelection({
    required VoiceTrainingScope scope,
    required String sessionId,
    required String entityId,
    required Future<bool> Function(VoiceTrainingScope scope, String entityId)
        authorizeSelection,
    String? correctedTranscript,
  }) async {
    if (!await authorizeSelection(scope, entityId)) {
      throw StateError('voice_selection_not_authorized');
    }
    await VoiceTrainingStore.instance.confirm(
      scope: scope, sessionId: sessionId, entityId: entityId,
      correctedTranscript: correctedTranscript,
    );
  }

  Future<void> deleteVoiceTrainingSample({
    required VoiceTrainingScope scope,
    required String sessionId,
    required Future<bool> Function(VoiceTrainingScope scope) authorize,
  }) async {
    if (!await authorize(scope)) throw StateError('voice_scope_not_authorized');
    await VoiceTrainingStore.instance.delete(scope, sessionId);
  }

  void _clearSession() {
    _active = false;
    _onError = null;
    _session++;
  }
}

final class VoiceOfflineModel {
  const VoiceOfflineModel({
    required this.encoderPath, required this.decoderPath,
    required this.tokensPath, required this.version,
  });
  final String encoderPath;
  final String decoderPath;
  final String tokensPath;
  final String version;

  Future<void> validate() async {
    if (version.trim().isEmpty) throw ArgumentError('Model version required');
    for (final path in [encoderPath, decoderPath, tokensPath]) {
      final file = File(path);
      if (!await file.exists() || await file.length() == 0) {
        throw StateError('offline_voice_model_missing');
      }
    }
  }
}

final class VoiceSearchResult {
  const VoiceSearchResult({
    required this.sessionId, required this.rawText,
    required this.normalizedText, required this.candidates,
    required this.trainingSaved, this.error,
  });
  final String sessionId;
  final String rawText;
  final String normalizedText;
  final List<VoiceCandidate> candidates;
  final bool trainingSaved;
  final String? error;
}

final class _VoiceLifecycleObserver with WidgetsBindingObserver {
  _VoiceLifecycleObserver(this.cancel);
  final void Function() cancel;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) cancel();
  }
}

Future<String> _decodeVoice(Float32List samples, VoiceOfflineModel model,
    String language) => Isolate.run(() {
  sherpa.initBindings();
  final recognizer = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
    model: sherpa.OfflineModelConfig(
      whisper: sherpa.OfflineWhisperModelConfig(
        encoder: model.encoderPath, decoder: model.decoderPath,
        language: language, task: 'transcribe',
      ),
      tokens: model.tokensPath, modelType: 'whisper',
      numThreads: 2, debug: false,
    ),
  ));
  try {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
      recognizer.decode(stream);
      return recognizer.getResult(stream).text;
    } finally {
      stream.free();
    }
  } finally {
    recognizer.free();
  }
});
