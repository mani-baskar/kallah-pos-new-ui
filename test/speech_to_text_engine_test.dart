import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_kallah_pos/core/common/speech_to_text/voice_recording.dart';
import 'package:app_kallah_pos/core/common/speech_to_text/voice_search.dart';
import 'package:app_kallah_pos/core/common/speech_to_text/voice_training.dart';
import 'package:app_kallah_pos/core/common/voice_search_test_view.dart';

void main() {
  test('normalization preserves Tamil and applies explicit corrections', () {
    expect(VoiceSearch.normalize('  ஆவின் பாள்! ', [
      VoiceCorrection(RegExp('பாள்'), 'பால்'),
    ]), 'ஆவின் பால்');
  });
  test('ranking prefers exact, then prefix and alias; keeps distinct IDs', () {
    final results = VoiceSearch.rank(query: 'milk', candidates: const [
      VoiceCandidate(id: '2', name: 'Milk 1L'),
      VoiceCandidate(id: '1', name: 'Milk'),
      VoiceCandidate(id: '3', name: 'பால்', aliases: ['milk']),
      VoiceCandidate(id: '4', name: 'Soap'),
      VoiceCandidate(id: '5', name: 'Milk'),
    ]);
    expect(results.map((e) => e.id).toSet(), {'1', '2', '3', '5'});
    expect(results.last.id, '2');
  });
  test('fuzzy Tamil spelling and empty query', () {
    const candidates = [VoiceCandidate(id: '1', name: 'சரவணன்')];
    expect(VoiceSearch.rank(query: 'சரவனன்', candidates: candidates).single.id, '1');
    expect(VoiceSearch.rank(query: '', candidates: candidates), isEmpty);
  });
  test('silence stops after speech and 1 second of silence', () {
    final detector = VoiceSilenceDetector();
    final loud = Uint8List(640);
    final data = ByteData.sublistView(loud);
    for (var i = 0; i < 640; i += 2) {
      data.setInt16(i, 4000, Endian.little);
    }
    final quiet = Uint8List(640);
    expect(detector.addFrame(quiet), isFalse);
    expect(detector.addFrame(loud), isFalse);
    for (var i = 0; i < 49; i++) {
      expect(detector.addFrame(quiet), isFalse);
    }
    expect(detector.addFrame(quiet), isTrue);
  });
  test('WAV header and samples correspond to captured PCM', () {
    final pcm = Uint8List.fromList([0, 0, 0, 128]);
    final recording = VoiceRecording(pcm);
    final wav = recording.toWav();
    expect(String.fromCharCodes(wav.take(4)), 'RIFF');
    expect(ByteData.sublistView(wav).getUint32(24, Endian.little), 16000);
    expect(wav.sublist(44), pcm);
    expect(recording.samples, [0.0, -1.0]);
  });
  test('training scope rejects path traversal', () {
    expect(() => VoiceTrainingScope(tenantUid: '../x', branchUid: 'b'),
        throwsArgumentError);
  });
  test('five voice test products resolve from their Tamil names', () {
    for (final product in voiceSearchTestProducts) {
      final result = VoiceSearch.rank(
        query: product.aliases.first,
        candidates: voiceSearchTestProducts,
        limit: 5,
      );
      expect(result.first.id, product.id, reason: product.name);
    }
  });
  test('preferred microphone selector skips VB-Audio and Stereo Mix virtual loopbacks', () {
    const vbCable = InputDevice(
      id: '{0.0.1.00000000}.{5735521d}',
      label: 'CABLE Output (VB-Audio Virtual Cable)',
    );
    const stereoMix = InputDevice(
      id: '{0.0.1.00000000}.{92f0b12e}',
      label: 'Stereo Mix (Realtek(R) Audio)',
    );
    const laptopMic = InputDevice(
      id: '{0.0.1.00000000}.{42a92d51}',
      label: 'Microphone Array (Intel® Smart Sound Technology)',
      type: InputDeviceType.builtIn,
    );
    expect(VoiceRecorder.isVirtualLoopbackLabel(vbCable.label), isTrue);
    expect(VoiceRecorder.isVirtualLoopbackLabel(stereoMix.label), isTrue);
    expect(VoiceRecorder.isVirtualLoopbackLabel(laptopMic.label), isFalse);

    final chosen = VoiceRecorder.selectPreferredInputDevice(const [
      vbCable,
      stereoMix,
      laptopMic,
    ]);
    expect(chosen?.id, laptopMic.id);
  });
}
