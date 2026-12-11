import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';

import '../speech_to_text/voice_recording.dart' show VoiceRecorder;
import 'voice_dsp.dart';

/// Live microphone amplitude event emitted every 20 ms during capture.
final class VoiceAmplitudeFrame {
  const VoiceAmplitudeFrame({
    required this.normalized,
    required this.db,
    required this.speaking,
    required this.elapsedMs,
    this.calibrating = false,
    this.noiseFloorDb = -50.0,
  });

  /// Clamped 0.0 (ambient room silence) to 1.0 (loud speech) above room noise.
  final double normalized;
  final double db;
  final bool speaking;
  final int elapsedMs;
  final bool calibrating;
  final double noiseFloorDb;
}

/// Captured single-utterance audio ready for local WAV save & feature extraction.
final class CapturedVoiceClip {
  const CapturedVoiceClip({
    required this.rawPcm,
    required this.cleanedPcm,
    required this.wavBytes,
    required this.durationMs,
    required this.noiseCancelled,
    required this.peakDb,
    required this.noiseFloorDb,
  });

  final Uint8List rawPcm;
  final Uint8List cleanedPcm;
  final Uint8List wavBytes;
  final int durationMs;
  final bool noiseCancelled;
  final double peakDb;
  final double noiseFloorDb;
}

/// Streams live audio with:
/// 1. Automatic 400 ms room-noise floor calibration so fan/AC noise stays at 0%
///    on the amplitude meter and never false-triggers recording.
/// 2. 300 ms pre-roll ring buffer so the first syllable is never clipped.
/// 3. Dynamic speech-on / speech-off hysteresis + silence auto-stop.
final class VoiceModelCapture {
  final AudioRecorder _recorder = AudioRecorder();
  final Completer<void> _done = Completer<void>();
  bool _cancelled = false;
  bool _started = false;
  bool _used = false;

  void stopNow() {
    if (!_done.isCompleted) _done.complete();
  }

  void cancel() {
    _cancelled = true;
    stopNow();
  }

  Future<CapturedVoiceClip> capture({
    required bool noiseCancel,
    int silenceMs = 1200,
    int maxDurationMs = 12000,
    int initialWaitMs = 9000,
    int calibrationMs = 400,
    InputDevice? device,
    void Function(VoiceAmplitudeFrame frame)? onAmplitude,
  }) async {
    if (_used) throw StateError('capture_already_used');
    _used = true;

    final speechBytes = BytesBuilder(copy: false);
    final calibrationBytes = BytesBuilder(copy: false);
    final preRoll = <Uint8List>[]; // keeps last 15 frames (300 ms) before speech
    const preRollFrames = 15;

    final frame = Uint8List(640); // 20 ms @ 16 kHz, 16-bit mono
    var offset = 0;

    final calibrationDbs = <double>[];
    final calibrationFrameTarget = math.max(5, calibrationMs ~/ 20);
    var calibrated = false;
    var noiseFloorDb = -48.0;
    var speechOnDb = -36.0;
    var speechOffDb = -41.0;

    var consecutiveSpeechFrames = 0;
    var heardSpeech = false;
    var quietMs = 0;
    var elapsedMs = 0;
    var peakDb = -120.0;

    StreamSubscription<Uint8List>? sub;
    Timer? maxTimer;
    Timer? initialTimer;
    Object? streamError;

    try {
      if (_done.isCompleted) throw StateError('voice_cancelled');
      if (!await _recorder.hasPermission()) {
        throw StateError('microphone_permission_denied');
      }
      if (_done.isCompleted) throw StateError('voice_cancelled');

      var resolvedDevice = device;
      if (resolvedDevice == null) {
        try {
          final inputs = await _recorder.listInputDevices();
          if (inputs.any((d) => VoiceRecorder.isVirtualLoopbackLabel(d.label))) {
            resolvedDevice = VoiceRecorder.selectPreferredInputDevice(inputs);
          }
        } catch (_) {}
      }
      if (_done.isCompleted) throw StateError('voice_cancelled');

      final stream = await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: VoiceDsp.sampleRate,
          numChannels: 1,
          device: resolvedDevice,
          noiseSuppress: noiseCancel,
          echoCancel: noiseCancel,
          autoGain: true,
        ),
      );
      _started = true;

      sub = stream.listen(
        (chunk) {
          if (_done.isCompleted) return;
          for (final b in chunk) {
            frame[offset++] = b;
            if (offset == frame.length) {
              final copy = Uint8List.fromList(frame);
              offset = 0;
              elapsedMs += 20;

              final db = _frameDb(copy);
              if (db > peakDb) peakDb = db;

              // Phase 1: Auto-calibrate room/fan noise floor for first 400 ms
              if (!calibrated) {
                calibrationBytes.add(copy);
                if (db > -119.0) calibrationDbs.add(db);
                if (calibrationDbs.length >= calibrationFrameTarget ||
                    elapsedMs >= calibrationMs) {
                  calibrated = true;
                  if (calibrationDbs.isNotEmpty) {
                    final sorted = List<double>.from(calibrationDbs)..sort();
                    // 75th percentile represents steady room/fan noise peak
                    final idx = ((sorted.length - 1) * 0.75).round();
                    noiseFloorDb = sorted[idx].clamp(-65.0, -18.0);
                  }
                  speechOnDb = (noiseFloorDb + 9.5).clamp(-42.0, -8.0);
                  speechOffDb = (noiseFloorDb + 5.0).clamp(-47.0, -12.0);
                }
                onAmplitude?.call(
                  VoiceAmplitudeFrame(
                    normalized: 0.0,
                    db: db,
                    speaking: false,
                    elapsedMs: elapsedMs,
                    calibrating: true,
                    noiseFloorDb: noiseFloorDb,
                  ),
                );
                continue;
              }

              // Phase 2: Relative amplitude above room noise -> flat 0% in silence!
              final aboveNoise = db - (noiseFloorDb + 2.5);
              final norm = aboveNoise <= 0.0
                  ? 0.0
                  : (aboveNoise / 28.0).clamp(0.0, 1.0);

              final isAboveOn = db >= speechOnDb;
              final isAboveOff = db >= speechOffDb;

              if (!heardSpeech) {
                preRoll.add(copy);
                if (preRoll.length > preRollFrames) preRoll.removeAt(0);

                if (isAboveOn) {
                  consecutiveSpeechFrames++;
                  // Require 3 frames (60 ms) to ignore mouse clicks / taps
                  if (consecutiveSpeechFrames >= 3) {
                    heardSpeech = true;
                    quietMs = 0;
                    for (final pre in preRoll) {
                      speechBytes.add(pre);
                    }
                    preRoll.clear();
                  }
                } else {
                  consecutiveSpeechFrames = 0;
                  // Slowly adapt noise floor downward/upward while waiting silently
                  if (db > -110.0 && db < speechOnDb - 2.0) {
                    noiseFloorDb = noiseFloorDb * 0.96 + db * 0.04;
                    speechOnDb = (noiseFloorDb + 9.5).clamp(-42.0, -8.0);
                    speechOffDb = (noiseFloorDb + 5.0).clamp(-47.0, -12.0);
                  }
                }
              } else {
                speechBytes.add(copy);
                if (isAboveOff) {
                  quietMs = 0;
                } else {
                  quietMs += 20;
                }
              }

              onAmplitude?.call(
                VoiceAmplitudeFrame(
                  normalized: norm,
                  db: db,
                  speaking: heardSpeech && isAboveOff,
                  elapsedMs: elapsedMs,
                  calibrating: false,
                  noiseFloorDb: noiseFloorDb,
                ),
              );

              if ((heardSpeech && quietMs >= silenceMs) ||
                  elapsedMs >= maxDurationMs) {
                stopNow();
                break;
              }
            }
          }
        },
        onError: (Object error) {
          streamError = error;
          stopNow();
        },
        onDone: stopNow,
      );

      maxTimer = Timer(Duration(milliseconds: maxDurationMs), stopNow);
      initialTimer = Timer(Duration(milliseconds: initialWaitMs), () {
        if (!heardSpeech) stopNow();
      });

      await _done.future;
      await _recorder.stop();
      _started = false;

      if (_cancelled) throw StateError('voice_cancelled');
      if (streamError != null) throw StateError('voice_capture_failed');
      if (!heardSpeech) throw StateError('no_speech_detected');

      final rawPcm = speechBytes.takeBytes();
      final noisePcm = calibrationBytes.takeBytes();
      final rawFloat = VoiceDsp.pcm16ToFloat(rawPcm);
      final noiseFloat = noisePcm.length >= VoiceDsp.fftSize * 2
          ? VoiceDsp.pcm16ToFloat(noisePcm)
          : null;
      final cleanedFloat = VoiceDsp.preprocess(
        rawFloat,
        noiseCancel: noiseCancel,
        noiseProfile: noiseFloat,
      );
      final cleanedPcm = VoiceDsp.floatToPcm16(cleanedFloat);
      final wavBytes = VoiceDsp.encodeWav(cleanedPcm);
      final durationMs = cleanedPcm.length ~/ 32;

      return CapturedVoiceClip(
        rawPcm: rawPcm,
        cleanedPcm: cleanedPcm,
        wavBytes: wavBytes,
        durationMs: durationMs,
        noiseCancelled: noiseCancel,
        peakDb: peakDb,
        noiseFloorDb: noiseFloorDb,
      );
    } finally {
      maxTimer?.cancel();
      initialTimer?.cancel();
      await sub?.cancel();
      try {
        if (_started) await _recorder.cancel();
      } finally {
        await _recorder.dispose();
      }
    }
  }

  static double _frameDb(Uint8List frame) {
    final data = ByteData.sublistView(frame);
    double sumSq = 0;
    for (var i = 0; i < frame.length; i += 2) {
      final x = data.getInt16(i, Endian.little) / 32768.0;
      sumSq += x * x;
    }
    final rms = math.sqrt(sumSq / 320);
    return rms <= 1e-9 ? -120.0 : 20.0 * math.log(rms) / math.ln10;
  }
}
