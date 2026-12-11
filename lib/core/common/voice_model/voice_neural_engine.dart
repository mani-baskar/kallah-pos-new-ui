import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'voice_dsp.dart';

/// Discovered local offline neural speech model files (Whisper INT8 / ONNX).
final class VoiceNeuralModelFiles {
  const VoiceNeuralModelFiles({
    required this.encoderPath,
    required this.decoderPath,
    required this.tokensPath,
    required this.label,
  });

  final String encoderPath;
  final String decoderPath;
  final String tokensPath;
  final String label;
}

/// Offline neural speech decoder (`sherpa_onnx`) + partial-phrase phonetic
/// token matcher so training "Aavin paal 100 ml" matches testing "Aavin paal".
abstract final class VoiceNeuralEngine {
  static const _prefEnc = 'kallah.voice_test.encoder_path';
  static const _prefDec = 'kallah.voice_test.decoder_path';
  static const _prefTok = 'kallah.voice_test.tokens_path';

  /// Auto-discovers a local Whisper ONNX model without forcing manual file picks.
  static Future<VoiceNeuralModelFiles?> discoverLocalModel() async {
    // 1. Check SharedPreferences (paths already picked in Voice Search Test)
    try {
      final prefs = await SharedPreferences.getInstance();
      final enc = prefs.getString(_prefEnc);
      final dec = prefs.getString(_prefDec);
      final tok = prefs.getString(_prefTok);
      if (enc != null &&
          dec != null &&
          tok != null &&
          await File(enc).exists() &&
          await File(dec).exists() &&
          await File(tok).exists()) {
        return VoiceNeuralModelFiles(
          encoderPath: enc,
          decoderPath: dec,
          tokensPath: tok,
          label: p.basename(enc).replaceAll('.onnx', ''),
        );
      }
    } catch (_) {}

    // 2. Scan standard app-managed and local Windows Whisper model directories
    final candidateDirs = <String>[];
    try {
      final support = await getApplicationSupportDirectory();
      candidateDirs.add(p.join(support.path, 'voice_model', 'neural_model'));
    } catch (_) {}

    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      candidateDirs.addAll([
        r'C:\Whisper_Model\sherpa-onnx-whisper-base',
        r'C:\Whisper_Model\sherpa-onnx-whisper-small',
        r'C:\Whisper_Model\sherpa-onnx-whisper-tiny',
        if (localAppData != null)
          p.join(localAppData, 'Programs', 'KALLAH POS', 'whisper_model'),
      ]);
    }

    for (final dirPath in candidateDirs) {
      final found = await _scanDirForWhisper(dirPath);
      if (found != null) return found;
    }
    return null;
  }

  static Future<VoiceNeuralModelFiles?> _scanDirForWhisper(
    String dirPath,
  ) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return null;
    try {
      final files = await dir
          .list(followLinks: false)
          .where((e) => e is File)
          .map((e) => e.path)
          .toList();

      String? pick(bool Function(String name) test) {
        for (final f in files) {
          if (test(p.basename(f).toLowerCase())) return f;
        }
        return null;
      }

      // Prefer fast INT8 quantized models first
      final enc =
          pick((n) => n.contains('encoder') && n.endsWith('.int8.onnx')) ??
          pick((n) => n.contains('encoder') && n.endsWith('.onnx'));
      final dec =
          pick((n) => n.contains('decoder') && n.endsWith('.int8.onnx')) ??
          pick((n) => n.contains('decoder') && n.endsWith('.onnx'));
      final tok = pick((n) => n.contains('tokens') && n.endsWith('.txt'));

      if (enc != null && dec != null && tok != null) {
        return VoiceNeuralModelFiles(
          encoderPath: enc,
          decoderPath: dec,
          tokensPath: tok,
          label: p.basename(enc).replaceAll('.onnx', ''),
        );
      }
    } catch (_) {}
    return null;
  }

  /// Decodes 16 kHz mono PCM16 bytes in a background Isolate via `sherpa_onnx`.
  static Future<String> transcribePcm16(
    Uint8List pcm16,
    VoiceNeuralModelFiles files, {
    String language = 'ta',
  }) async {
    if (pcm16.length < 320) return '';
    final samples = VoiceDsp.pcm16ToFloat(pcm16);
    final enc = files.encoderPath;
    final dec = files.decoderPath;
    final tok = files.tokensPath;
    final lang = language.trim().toLowerCase();

    final raw = await Isolate.run(() {
      sherpa.initBindings();
      final recognizer = sherpa.OfflineRecognizer(
        sherpa.OfflineRecognizerConfig(
          model: sherpa.OfflineModelConfig(
            whisper: sherpa.OfflineWhisperModelConfig(
              encoder: enc,
              decoder: dec,
              language: lang,
              task: 'transcribe',
            ),
            tokens: tok,
            modelType: 'whisper',
            numThreads: 2,
            debug: false,
          ),
        ),
      );
      try {
        final stream = recognizer.createStream();
        try {
          stream.acceptWaveform(
            samples: samples,
            sampleRate: VoiceDsp.sampleRate,
          );
          recognizer.decode(stream);
          return recognizer.getResult(stream).text;
        } finally {
          stream.free();
        }
      } finally {
        recognizer.free();
      }
    });
    return normalizePhrase(raw);
  }

  /// Normalizes Tamil + English spoken transcripts for reliable partial matching.
  static String normalizePhrase(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'[\[\(][^\]\)]*[\]\)]'), ' ') // strip [BLANK_AUDIO]
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Partial-phrase + token-subset fuzzy scorer in [0.0, 1.0].
  /// Handles shortened queries like "aavin paal" matching "aavin paal 100 ml",
  /// and tolerates minor Tamil/Tanglish phonetic spelling drift.
  static double scorePartialPhrase(
    String query,
    Iterable<String> targetPhrases,
  ) {
    final q = normalizePhrase(query);
    if (q.isEmpty) return 0.0;
    final qTokens = q.split(' ').where((t) => t.isNotEmpty).toList();
    if (qTokens.isEmpty) return 0.0;

    var best = 0.0;
    for (final rawTarget in targetPhrases) {
      final target = normalizePhrase(rawTarget);
      if (target.isEmpty) continue;

      if (q == target) return 1.0;

      // Strong partial/prefix match ("aavin paal" inside "aavin paal 100 ml")
      if (target.startsWith('$q ') || target.startsWith(q)) {
        final s = (0.94 + 0.05 * (q.length / target.length)).clamp(0.0, 0.99);
        if (s > best) best = s;
        continue;
      }
      if (target.contains(q)) {
        final s = (0.89 + 0.06 * (q.length / target.length)).clamp(0.0, 0.95);
        if (s > best) best = s;
        continue;
      }
      if (q.contains(target) && target.length >= 3) {
        final s = (0.86 + 0.06 * (target.length / q.length)).clamp(0.0, 0.92);
        if (s > best) best = s;
        continue;
      }

      // Token-subset fuzzy match: every word spoken by the user finds its best
      // matching word in the trained phrase (even if user dropped "100 ml").
      final tTokens = target.split(' ').where((t) => t.isNotEmpty).toList();
      if (tTokens.isEmpty) continue;

      double tokenSum = 0;
      for (final qt in qTokens) {
        double bestTok = 0;
        for (final tt in tTokens) {
          final sim = _tokenSimilarity(qt, tt);
          if (sim > bestTok) bestTok = sim;
        }
        tokenSum += bestTok;
      }
      final avgTokenSim = tokenSum / qTokens.length;
      final coverage = math.min(1.0, qTokens.length / tTokens.length);
      final subsetScore = avgTokenSim * (0.92 + 0.08 * coverage);

      // Also check full-string edit similarity (handles joined words like "aavinpaal")
      final wholeSim = _tokenSimilarity(
        q.replaceAll(' ', ''),
        target.replaceAll(' ', ''),
      );

      final combined = math.max(subsetScore, wholeSim * 0.92);
      if (combined > best) best = combined;
    }
    return best.clamp(0.0, 1.0);
  }

  static double _tokenSimilarity(String a, String b) {
    if (a == b) return 1.0;
    if (a.length >= 3 && b.startsWith(a)) return 0.94;
    if (b.length >= 3 && a.startsWith(b)) return 0.92;
    final aa = a.runes.take(64).toList();
    final bb = b.runes.take(64).toList();
    if (aa.isEmpty || bb.isEmpty) return 0.0;
    var prev = List<int>.generate(bb.length + 1, (i) => i);
    for (var i = 0; i < aa.length; i++) {
      final curr = List<int>.filled(bb.length + 1, 0);
      curr[0] = i + 1;
      for (var j = 0; j < bb.length; j++) {
        final cost = aa[i] == bb[j] ? 0 : 1;
        curr[j + 1] = math.min(
          math.min(curr[j] + 1, prev[j + 1] + 1),
          prev[j] + cost,
        );
      }
      prev = curr;
    }
    final maxLen = math.max(aa.length, bb.length);
    return (1.0 - prev.last / maxLen).clamp(0.0, 1.0);
  }
}
