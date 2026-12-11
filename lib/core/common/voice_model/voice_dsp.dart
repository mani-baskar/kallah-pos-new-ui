import 'dart:math' as math;
import 'dart:typed_data';

/// Pure-Dart offline audio DSP:
/// - 100 Hz high-pass filter
/// - True FFT Spectral Noise Subtraction (using room-noise profile)
/// - Tight speech-only VAD trimming + peak normalization
/// - 36-dim CMVN-normalized MFCC + Delta + Delta-Delta extraction
/// - Sakoe-Chiba banded DTW matcher
abstract final class VoiceDsp {
  static const int sampleRate = 16000;
  static const int frameSize = 400; // 25 ms @ 16 kHz
  static const int hopSize = 160; // 10 ms @ 16 kHz
  static const int fftSize = 512;
  static const int numMelFilters = 26;
  static const int numMfcc = 12; // c1..c12 (c0 dropped for volume invariance)
  static const int featureDims = numMfcc * 3; // 12 MFCC + 12 Delta + 12 Delta-Delta
  static const int maxFrames = 75;

  static final List<double> _hamming = List<double>.generate(
    frameSize,
    (i) => 0.54 - 0.46 * math.cos(2 * math.pi * i / (frameSize - 1)),
    growable: false,
  );

  static final List<double> _hann512 = List<double>.generate(
    fftSize,
    (i) => 0.5 * (1.0 - math.cos(2 * math.pi * i / (fftSize - 1))),
    growable: false,
  );

  static final List<List<double>> _melBank = _buildMelFilterBank();
  static final List<List<double>> _dctMatrix = _buildDctMatrix();

  static Float32List pcm16ToFloat(Uint8List pcm) {
    final count = pcm.length ~/ 2;
    final data = ByteData.sublistView(pcm);
    final out = Float32List(count);
    for (var i = 0; i < count; i++) {
      out[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  static Uint8List floatToPcm16(Float32List samples) {
    final out = Uint8List(samples.length * 2);
    final data = ByteData.sublistView(out);
    for (var i = 0; i < samples.length; i++) {
      final clamped = samples[i].clamp(-1.0, 1.0);
      final v = (clamped * 32767.0).round().clamp(-32768, 32767);
      data.setInt16(i * 2, v, Endian.little);
    }
    return out;
  }

  static Uint8List encodeWav(Uint8List pcm) {
    final out = Uint8List(44 + pcm.length);
    final h = ByteData.sublistView(out);
    out.setRange(0, 4, 'RIFF'.codeUnits);
    h.setUint32(4, 36 + pcm.length, Endian.little);
    out.setRange(8, 16, 'WAVEfmt '.codeUnits);
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, sampleRate, Endian.little);
    h.setUint32(28, sampleRate * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    out.setRange(36, 40, 'data'.codeUnits);
    h.setUint32(40, pcm.length, Endian.little);
    out.setRange(44, out.length, pcm);
    return out;
  }

  static Uint8List decodeWavPcm(Uint8List wav) {
    if (wav.length <= 44) return Uint8List(0);
    final data = ByteData.sublistView(wav);
    var offset = 12;
    while (offset + 8 <= wav.length) {
      final chunkId = String.fromCharCodes(wav.sublist(offset, offset + 4));
      final chunkSize = data.getUint32(offset + 4, Endian.little);
      offset += 8;
      if (chunkId == 'data') {
        final end = math.min(wav.length, offset + chunkSize);
        return Uint8List.sublistView(wav, offset, end);
      }
      offset += chunkSize;
    }
    return Uint8List.sublistView(wav, 44);
  }

  /// Cleans captured audio:
  /// 1. 100 Hz high-pass filter (removes DC offset & fan/AC rumble)
  /// 2. True FFT Spectral Noise Subtraction (when [noiseCancel] is true)
  /// 3. Tight speech-only VAD trim (60 ms natural margin)
  /// 4. Peak normalization to -1 dB (0.89)
  static Float32List preprocess(
    Float32List input, {
    required bool noiseCancel,
    Float32List? noiseProfile,
  }) {
    if (input.isEmpty) return Float32List(0);

    // 1. High-pass filter (~100 Hz @ 16 kHz)
    final hp = _highPass(input);
    final hpNoise = noiseProfile != null && noiseProfile.length >= fftSize
        ? _highPass(noiseProfile)
        : null;

    // 2. FFT Spectral Subtraction (removes steady laptop fan / AC / room hum)
    final denoised = noiseCancel
        ? _spectralSubtract(hp, noiseProfile: hpNoise)
        : hp;

    // 3. Compute 20 ms frame RMS energies on denoised signal
    const win = 320;
    final numWins = math.max(1, denoised.length ~/ win);
    final rmsList = List<double>.filled(numWins, 0);
    for (var w = 0; w < numWins; w++) {
      double sumSq = 0;
      final start = w * win;
      for (var i = 0; i < win; i++) {
        final s = denoised[start + i];
        sumSq += s * s;
      }
      rmsList[w] = math.sqrt(sumSq / win);
    }

    final sortedRms = List<double>.from(rmsList)..sort();
    final noiseFloor = sortedRms[(sortedRms.length * 0.20).floor()];
    final peakRms = sortedRms.last;
    if (peakRms <= 1e-6) return Float32List(0);

    // 4. Tight VAD trim around actual speech (60 ms = 3 frames padding)
    final speechThreshold = math.max(noiseFloor * 2.5, peakRms * 0.16);
    var firstSpeech = 0;
    var lastSpeech = numWins - 1;
    while (firstSpeech < numWins && rmsList[firstSpeech] < speechThreshold) {
      firstSpeech++;
    }
    while (lastSpeech > firstSpeech && rmsList[lastSpeech] < speechThreshold) {
      lastSpeech--;
    }
    if (firstSpeech >= numWins) {
      firstSpeech = 0;
      lastSpeech = numWins - 1;
    }
    final trimStart = math.max(0, (firstSpeech - 3) * win);
    final trimEnd = math.min(denoised.length, (lastSpeech + 4) * win);
    final trimmed = Float32List.sublistView(denoised, trimStart, trimEnd);

    // 5. Peak normalize to 0.89 (-1 dB)
    double maxAbs = 0;
    for (var i = 0; i < trimmed.length; i++) {
      final a = trimmed[i].abs();
      if (a > maxAbs) maxAbs = a;
    }
    final out = Float32List(trimmed.length);
    final scale = maxAbs > 1e-5 ? (0.89 / maxAbs) : 1.0;
    for (var i = 0; i < trimmed.length; i++) {
      out[i] = (trimmed[i] * scale).clamp(-1.0, 1.0);
    }
    return out;
  }

  static Float32List _highPass(Float32List input) {
    final hp = Float32List(input.length);
    const alpha = 0.96;
    hp[0] = input[0];
    for (var i = 1; i < input.length; i++) {
      hp[i] = alpha * (hp[i - 1] + input[i] - input[i - 1]);
    }
    return hp;
  }

  /// Overlap-add 512-point FFT spectral subtraction with gentle spectral floor.
  static Float32List _spectralSubtract(
    Float32List signal, {
    Float32List? noiseProfile,
  }) {
    if (signal.length < fftSize) return Float32List.fromList(signal);
    const hop = fftSize ~/ 2; // 256 samples (50% overlap)
    const halfBins = fftSize ~/ 2 + 1;

    final re = Float64List(fftSize);
    final im = Float64List(fftSize);
    final noiseMag = Float64List(halfBins);
    var noiseFrames = 0;

    if (noiseProfile != null && noiseProfile.length >= fftSize) {
      for (var start = 0; start + fftSize <= noiseProfile.length; start += hop) {
        for (var i = 0; i < fftSize; i++) {
          re[i] = noiseProfile[start + i] * _hann512[i];
          im[i] = 0;
        }
        _fft(re, im);
        for (var k = 0; k < halfBins; k++) {
          noiseMag[k] += math.sqrt(re[k] * re[k] + im[k] * im[k]);
        }
        noiseFrames++;
      }
    } else {
      // Estimate noise spectrum from the quietest 20% of frames in signal
      final frameStarts = <int>[];
      final frameEnergies = <double>[];
      for (var start = 0; start + fftSize <= signal.length; start += hop) {
        double e = 0;
        for (var i = 0; i < fftSize; i++) {
          final v = signal[start + i];
          e += v * v;
        }
        frameStarts.add(start);
        frameEnergies.add(e);
      }
      final order = List<int>.generate(frameStarts.length, (i) => i)
        ..sort((a, b) => frameEnergies[a].compareTo(frameEnergies[b]));
      final takeCount = math.max(1, (order.length * 0.2).floor());
      for (var idx = 0; idx < takeCount; idx++) {
        final start = frameStarts[order[idx]];
        for (var i = 0; i < fftSize; i++) {
          re[i] = signal[start + i] * _hann512[i];
          im[i] = 0;
        }
        _fft(re, im);
        for (var k = 0; k < halfBins; k++) {
          noiseMag[k] += math.sqrt(re[k] * re[k] + im[k] * im[k]);
        }
        noiseFrames++;
      }
    }

    if (noiseFrames > 0) {
      for (var k = 0; k < halfBins; k++) {
        noiseMag[k] /= noiseFrames;
      }
    }

    final out = Float64List(signal.length);
    final norm = Float64List(signal.length);
    const overSub = 1.65;
    const spectralFloor = 0.08;

    for (var start = 0; start + fftSize <= signal.length; start += hop) {
      for (var i = 0; i < fftSize; i++) {
        re[i] = signal[start + i] * _hann512[i];
        im[i] = 0;
      }
      _fft(re, im);

      for (var k = 0; k < halfBins; k++) {
        final mag = math.sqrt(re[k] * re[k] + im[k] * im[k]);
        if (mag <= 1e-12) continue;
        final cleanMag = math.max(
          mag - overSub * noiseMag[k],
          spectralFloor * mag,
        );
        final gain = cleanMag / mag;
        re[k] *= gain;
        im[k] *= gain;
        if (k > 0 && k < fftSize ~/ 2) {
          re[fftSize - k] = re[k];
          im[fftSize - k] = -im[k];
        }
      }

      _ifft(re, im);
      for (var i = 0; i < fftSize; i++) {
        final w = _hann512[i];
        out[start + i] += re[i] * w;
        norm[start + i] += w * w;
      }
    }

    final result = Float32List(signal.length);
    for (var i = 0; i < signal.length; i++) {
      result[i] = norm[i] > 1e-6 ? (out[i] / norm[i]) : signal[i];
    }
    return result;
  }

  /// Extracts CMVN-normalized 36-dim (12 MFCC + 12 Delta + 12 Delta-Delta) frames.
  static List<List<double>> extractFeatures(
    Float32List samples, {
    bool noiseCancel = true,
  }) {
    final cleaned = preprocess(samples, noiseCancel: noiseCancel);
    if (cleaned.length < frameSize) return const [];

    // Pre-emphasis boosts Tamil/English consonant discrimination
    final emph = Float32List(cleaned.length);
    emph[0] = cleaned[0];
    for (var i = 1; i < cleaned.length; i++) {
      emph[i] = cleaned[i] - 0.97 * cleaned[i - 1];
    }

    final rawMfccs = <List<double>>[];
    final re = Float64List(fftSize);
    final im = Float64List(fftSize);
    final powerSpec = Float64List(fftSize ~/ 2 + 1);
    final logMel = Float64List(numMelFilters);

    for (var start = 0; start + frameSize <= emph.length; start += hopSize) {
      re.fillRange(0, fftSize, 0);
      im.fillRange(0, fftSize, 0);
      for (var i = 0; i < frameSize; i++) {
        re[i] = emph[start + i] * _hamming[i];
      }
      _fft(re, im);
      for (var k = 0; k <= fftSize ~/ 2; k++) {
        powerSpec[k] = (re[k] * re[k] + im[k] * im[k]) / fftSize;
      }
      for (var m = 0; m < numMelFilters; m++) {
        double e = 0;
        final filt = _melBank[m];
        for (var k = 0; k < filt.length; k++) {
          e += powerSpec[k] * filt[k];
        }
        logMel[m] = math.log(math.max(e, 1e-10));
      }
      final mfcc = List<double>.filled(numMfcc, 0);
      for (var c = 0; c < numMfcc; c++) {
        double sum = 0;
        final row = _dctMatrix[c];
        for (var m = 0; m < numMelFilters; m++) {
          sum += logMel[m] * row[m];
        }
        mfcc[c] = sum;
      }
      rawMfccs.add(mfcc);
    }

    if (rawMfccs.isEmpty) return const [];

    final n = rawMfccs.length;
    final deltas = _computeDeltas(rawMfccs);
    final deltaDeltas = _computeDeltas(deltas);

    final combined = List<List<double>>.generate(n, (t) {
      final vec = List<double>.filled(featureDims, 0);
      for (var c = 0; c < numMfcc; c++) {
        vec[c] = rawMfccs[t][c];
        vec[numMfcc + c] = deltas[t][c];
        vec[numMfcc * 2 + c] = deltaDeltas[t][c];
      }
      return vec;
    });

    // CMVN across utterance
    final mean = List<double>.filled(featureDims, 0);
    for (final frame in combined) {
      for (var d = 0; d < featureDims; d++) {
        mean[d] += frame[d];
      }
    }
    for (var d = 0; d < featureDims; d++) {
      mean[d] /= n;
    }
    final std = List<double>.filled(featureDims, 0);
    for (final frame in combined) {
      for (var d = 0; d < featureDims; d++) {
        final diff = frame[d] - mean[d];
        std[d] += diff * diff;
      }
    }
    for (var d = 0; d < featureDims; d++) {
      std[d] = math.sqrt(std[d] / n);
      if (std[d] < 1e-5) std[d] = 1.0;
    }
    for (final frame in combined) {
      for (var d = 0; d < featureDims; d++) {
        frame[d] = ((frame[d] - mean[d]) / std[d] * 1000).round() / 1000.0;
      }
    }

    if (combined.length <= maxFrames) return combined;
    final step = combined.length / maxFrames;
    return List<List<double>>.generate(
      maxFrames,
      (i) => combined[(i * step).floor().clamp(0, combined.length - 1)],
    );
  }

  static List<List<double>> _computeDeltas(List<List<double>> seq) {
    final n = seq.length;
    final dims = seq.first.length;
    return List<List<double>>.generate(n, (t) {
      final out = List<double>.filled(dims, 0);
      for (var c = 0; c < dims; c++) {
        double num = 0;
        double den = 0;
        for (var d = 1; d <= 2; d++) {
          final prev = seq[math.max(0, t - d)][c];
          final next = seq[math.min(n - 1, t + d)][c];
          num += d * (next - prev);
          den += 2 * d * d;
        }
        out[c] = num / den;
      }
      return out;
    });
  }

  /// Sakoe-Chiba banded DTW using cosine distance + mild length-ratio penalty.
  static double dtwDistance(
    List<List<double>> a,
    List<List<double>> b,
  ) {
    final n = a.length;
    final m = b.length;
    if (n == 0 || m == 0) return 2.0;

    final ratio = n > m ? n / m : m / n;
    if (ratio > 2.8) return 2.0;

    final band = math.max((n - m).abs() + 4, (math.max(n, m) * 0.30).ceil());
    const inf = 1e12;
    var prev = List<double>.filled(m + 1, inf);
    var curr = List<double>.filled(m + 1, inf);
    prev[0] = 0;

    for (var i = 1; i <= n; i++) {
      curr.fillRange(0, m + 1, inf);
      final jStart = math.max(1, i - band);
      final jEnd = math.min(m, i + band);
      final fa = a[i - 1];
      for (var j = jStart; j <= jEnd; j++) {
        final cost = _cosineDistance(fa, b[j - 1]);
        final bestPrev = math.min(prev[j], math.min(curr[j - 1], prev[j - 1]));
        curr[j] = cost + bestPrev;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }

    final baseDist = prev[m] / (n + m);
    final lengthPenalty = (ratio - 1.0) * 0.04;
    return baseDist + lengthPenalty;
  }

  /// Subsequence DTW: allows a shorter query ("Aavin paal") to align against
  /// any contiguous slice of a longer template ("Aavin paal 100 ml") without
  /// penalizing unmatched leading/trailing words.
  static double subsequenceDtwDistance(
    List<List<double>> query,
    List<List<double>> template,
  ) {
    final n = query.length;
    final m = template.length;
    if (n == 0 || m == 0) return 2.0;
    // If query is longer than template, fall back to full DTW
    if (n > m * 1.15) return dtwDistance(query, template);

    const inf = 1e12;
    // Free start anywhere along the template (0..m)
    var prev = List<double>.filled(m + 1, 0.0);
    var curr = List<double>.filled(m + 1, inf);

    for (var i = 1; i <= n; i++) {
      curr[0] = inf;
      final fq = query[i - 1];
      for (var j = 1; j <= m; j++) {
        final cost = _cosineDistance(fq, template[j - 1]);
        final bestPrev = math.min(prev[j], math.min(curr[j - 1], prev[j - 1]));
        curr[j] = cost + bestPrev;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }

    // Free end anywhere along the template (1..m)
    var bestEnd = inf;
    for (var j = 1; j <= m; j++) {
      if (prev[j] < bestEnd) bestEnd = prev[j];
    }
    return bestEnd / (n * 1.65);
  }

  static double distanceToConfidence(double distance) {
    final score = 1.0 - (distance / 0.56);
    return score.clamp(0.0, 1.0);
  }

  static double _cosineDistance(List<double> a, List<double> b) {
    double dot = 0;
    double na = 0;
    double nb = 0;
    final len = math.min(a.length, b.length);
    for (var i = 0; i < len; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    final denom = math.sqrt(na * nb);
    if (denom <= 1e-9) return 1.0;
    return (1.0 - (dot / denom)).clamp(0.0, 2.0);
  }

  static void _fft(Float64List re, Float64List im) {
    final n = re.length;
    var j = 0;
    for (var i = 1; i < n; i++) {
      var bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var len = 2; len <= n; len <<= 1) {
      final ang = -2.0 * math.pi / len;
      final wlenR = math.cos(ang);
      final wlenI = math.sin(ang);
      for (var i = 0; i < n; i += len) {
        var wR = 1.0;
        var wI = 0.0;
        final half = len >> 1;
        for (var k = 0; k < half; k++) {
          final uR = re[i + k];
          final uI = im[i + k];
          final vR = re[i + k + half] * wR - im[i + k + half] * wI;
          final vI = re[i + k + half] * wI + im[i + k + half] * wR;
          re[i + k] = uR + vR;
          im[i + k] = uI + vI;
          re[i + k + half] = uR - vR;
          im[i + k + half] = uI - vI;
          final nextWR = wR * wlenR - wI * wlenI;
          wI = wR * wlenI + wI * wlenR;
          wR = nextWR;
        }
      }
    }
  }

  static void _ifft(Float64List re, Float64List im) {
    final n = re.length;
    for (var i = 0; i < n; i++) {
      im[i] = -im[i];
    }
    _fft(re, im);
    for (var i = 0; i < n; i++) {
      re[i] /= n;
      im[i] = -im[i] / n;
    }
  }

  static double _hzToMel(double hz) => 2595.0 * math.log(1.0 + hz / 700.0) / math.ln10;
  static double _melToHz(double mel) => 700.0 * (math.pow(10.0, mel / 2595.0) - 1.0);

  static List<List<double>> _buildMelFilterBank() {
    final bins = fftSize ~/ 2 + 1;
    final lowMel = _hzToMel(80.0);
    final highMel = _hzToMel(sampleRate / 2.0);
    final melPoints = List<double>.generate(
      numMelFilters + 2,
      (i) => lowMel + (highMel - lowMel) * i / (numMelFilters + 1),
    );
    final binIndices = melPoints
        .map((m) => ((fftSize + 1) * _melToHz(m) / sampleRate).floor().clamp(0, bins - 1))
        .toList();

    return List<List<double>>.generate(numMelFilters, (m) {
      final filter = List<double>.filled(bins, 0);
      final left = binIndices[m];
      final center = binIndices[m + 1];
      final right = binIndices[m + 2];
      for (var k = left; k < center; k++) {
        if (center > left) filter[k] = (k - left) / (center - left);
      }
      for (var k = center; k <= right; k++) {
        if (right > center) filter[k] = (right - k) / (right - center);
      }
      return filter;
    });
  }

  static List<List<double>> _buildDctMatrix() {
    return List<List<double>>.generate(numMfcc, (idx) {
      final c = idx + 1;
      return List<double>.generate(
        numMelFilters,
        (m) => math.cos(math.pi * c * (m + 0.5) / numMelFilters),
      );
    });
  }
}
