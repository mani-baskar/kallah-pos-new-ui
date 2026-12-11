import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../speech_to_text/voice_recording.dart' show InputDevice, VoiceRecorder;
import 'voice_model_capture.dart';
import 'voice_model_store.dart';
import 'voice_neural_engine.dart';

/// Guided 1-by-1 product voice model trainer, live amplitude visualizer,
/// local-first WAV + MFCC/DTW trainer, R2 sync, and live Test Voice matcher.
class VoiceModelPage extends StatefulWidget {
  const VoiceModelPage({
    super.key,
    this.products = defaultVoiceModelProducts,
  });

  final List<VoiceModelProduct> products;

  @override
  State<VoiceModelPage> createState() => _VoiceModelPageState();
}

class _VoiceModelPageState extends State<VoiceModelPage> {
  static const _prefMicIdKey = 'kallah.voice_model.mic_id';

  final VoiceModelStore _store = VoiceModelStore();
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<void>? _playerDoneSub;

  List<InputDevice> _inputDevices = const [];
  String? _selectedDeviceId;
  VoiceNeuralModelFiles? _neuralFiles;
  String _language = 'ta';
  bool _noiseCancel = true; // Default ON as requested
  int _silenceMs = 1200;

  // Guided 1-by-1 session state
  bool _sessionActive = false;
  int _currentIndex = 0;
  bool _recording = false;
  bool _testingVoice = false;
  bool _training = false;
  bool _syncingR2 = false;
  VoiceModelCapture? _activeCapture;

  // Live amplitude visualizer state
  double _currentAmp = 0.0;
  double _currentDb = -120.0;
  double _noiseFloorDb = -48.0;
  bool _calibrating = false;
  bool _isSpeaking = false;
  final List<double> _waveBars = List<double>.filled(28, 0.0, growable: true);

  // Saved data & test results
  List<VoiceSampleRecord> _samples = const [];
  TrainedVoiceModel? _model;
  List<VoiceMatchResult> _testMatches = const [];
  String? _lastHeardText;
  String? _playingSampleId;
  bool _playing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  InputDevice? get _selectedInputDevice {
    final id = _selectedDeviceId;
    if (id == null) return null;
    for (final d in _inputDevices) {
      if (d.id == id) return d;
    }
    return null;
  }

  bool get _busy => _recording || _testingVoice || _training;

  @override
  void initState() {
    super.initState();
    _playerStateSub = _player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playing = s == PlayerState.playing);
    });
    _playerDoneSub = _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingSampleId = null);
    });
    unawaited(_init());
  }

  @override
  void dispose() {
    _activeCapture?.cancel();
    unawaited(_playerStateSub?.cancel());
    unawaited(_playerDoneSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _init() async {
    String? savedMicId;
    try {
      final prefs = await SharedPreferences.getInstance();
      savedMicId = prefs.getString(_prefMicIdKey);
    } catch (_) {}
    final neural = await VoiceNeuralEngine.discoverLocalModel();
    if (mounted) setState(() => _neuralFiles = neural);
    await _refreshInputDevices(preferredId: savedMicId);
    await _reloadStore();
  }

  Future<void> _refreshInputDevices({String? preferredId}) async {
    final devices = await VoiceRecorder.listInputDevices();
    if (!mounted) return;
    final targetId = preferredId ?? _selectedDeviceId;
    final nextId = (targetId != null && devices.any((d) => d.id == targetId))
        ? targetId
        : VoiceRecorder.selectPreferredInputDevice(devices)?.id;
    setState(() {
      _inputDevices = devices;
      _selectedDeviceId = nextId;
    });
  }

  Future<void> _reloadStore() async {
    final samples = await _store.listSamples();
    final model = await _store.loadModel();
    if (!mounted) return;
    setState(() {
      _samples = samples;
      _model = model;
    });
  }

  void _resetAmplitude() {
    _currentAmp = 0.0;
    _currentDb = -120.0;
    _calibrating = false;
    _isSpeaking = false;
    _waveBars
      ..clear()
      ..addAll(List<double>.filled(28, 0.0));
  }

  void _pushAmplitude(VoiceAmplitudeFrame frame) {
    if (!mounted) return;
    setState(() {
      _currentAmp = frame.normalized;
      _currentDb = frame.db;
      _noiseFloorDb = frame.noiseFloorDb;
      _calibrating = frame.calibrating;
      _isSpeaking = frame.speaking;
      if (_waveBars.length >= 28) _waveBars.removeAt(0);
      _waveBars.add(frame.normalized);
    });
  }

  void _setStatus(String msg, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _statusIsError = error;
    });
  }

  /// Starts the 1-by-1 guided product recording wizard from Product #1.
  Future<void> _startGuidedSession({int startIndex = 0}) async {
    if (widget.products.isEmpty) return;
    _activeCapture?.cancel();
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _sessionActive = true;
      _currentIndex = startIndex.clamp(0, widget.products.length - 1);
      _testMatches = const [];
      _resetAmplitude();
    });
    await _captureCurrentProduct();
  }

  void _stopGuidedSession() {
    _activeCapture?.cancel();
    _activeCapture = null;
    if (!mounted) return;
    setState(() {
      _sessionActive = false;
      _recording = false;
      _resetAmplitude();
    });
    _setStatus('Guided recording paused. Tap Complete & Train Model anytime.');
  }

  Future<void> _captureCurrentProduct() async {
    if (!_sessionActive || !mounted) return;
    final product = widget.products[_currentIndex];
    final capture = VoiceModelCapture();
    _activeCapture = capture;

    setState(() {
      _recording = true;
      _resetAmplitude();
      _statusMessage =
          'Listening for "${product.name}"... Speak clearly, then pause.';
      _statusIsError = false;
    });

    try {
      final clip = await capture.capture(
        noiseCancel: _noiseCancel,
        silenceMs: _silenceMs,
        device: _selectedInputDevice,
        onAmplitude: _pushAmplitude,
      );
      if (!mounted) return;

      await _store.saveSample(
        product: product,
        wavBytes: clip.wavBytes,
        durationMs: clip.durationMs,
        noiseCancelled: clip.noiseCancelled,
      );
      await _reloadStore();
      if (!mounted) return;

      // Kick off background R2 upload without blocking next product transition.
      unawaited(_syncToR2(silent: true));

      final hasNext = _currentIndex + 1 < widget.products.length;
      setState(() {
        _recording = false;
        _activeCapture = null;
        _resetAmplitude();
      });

      if (hasNext && _sessionActive) {
        _setStatus(
          'Saved "${product.name}" (${(clip.durationMs / 1000).toStringAsFixed(1)}s WAV). Moving to next product...',
        );
        await Future<void>.delayed(const Duration(milliseconds: 650));
        if (!mounted || !_sessionActive) return;
        setState(() => _currentIndex++);
        await _captureCurrentProduct();
      } else {
        _setStatus(
          'Saved "${product.name}"! All products covered — tap "Complete & Train Model".',
        );
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      setState(() {
        _recording = false;
        _activeCapture = null;
        _resetAmplitude();
      });
      if (msg.contains('voice_cancelled')) return;
      if (msg.contains('no_speech_detected')) {
        _setStatus(
          'No speech heard for "${product.name}". Tap Record Again or Skip.',
          error: true,
        );
      } else if (msg.contains('microphone_permission_denied')) {
        _setStatus(
          'Microphone permission denied. Allow mic access and try again.',
          error: true,
        );
      } else {
        _setStatus('Recording error: $msg', error: true);
      }
    }
  }

  Future<void> _goToProduct(int index) async {
    _activeCapture?.cancel();
    _activeCapture = null;
    if (!mounted) return;
    setState(() {
      _currentIndex = index.clamp(0, widget.products.length - 1);
      _recording = false;
      _resetAmplitude();
    });
    if (_sessionActive) {
      await _captureCurrentProduct();
    }
  }

  /// Combines ALL existing + newly added local WAV clips and trains the model.
  Future<void> _completeAndTrain() async {
    _activeCapture?.cancel();
    _activeCapture = null;
    setState(() {
      _sessionActive = false;
      _recording = false;
      _training = true;
      _resetAmplitude();
      _statusMessage = 'Training model from all existing + new voice clips...';
      _statusIsError = false;
    });
    final sw = Stopwatch()..start();
    try {
      final trained = await _store.trainModel(
        language: _language,
        neuralFiles: _neuralFiles,
        onProgress: (cur, total, name) {
          if (mounted) {
            setState(
              () => _statusMessage =
                  'Training clip $cur / $total ("$name")${_neuralFiles != null ? " with Neural AI..." : "..."}',
            );
          }
        },
      );
      sw.stop();
      if (!mounted) return;
      setState(() {
        _model = trained;
        _training = false;
      });
      if (trained.sampleCount == 0) {
        _setStatus(
          'No voice clips found yet. Tap Start to record products first.',
          error: true,
        );
        return;
      }
      _setStatus(
        'Model v${trained.modelVersion} trained (${trained.neuralEnabled ? "Hybrid Neural + DTW" : "Acoustic DTW"}): '
        '${trained.productCount} product(s), ${trained.sampleCount} clip(s) in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s! Ready for Test Voice.',
      );
      unawaited(_syncToR2(silent: true));
    } catch (e) {
      if (!mounted) return;
      setState(() => _training = false);
      _setStatus('Training failed: $e', error: true);
    }
  }

  /// Records a test utterance and matches it against the trained hybrid model.
  Future<void> _runTestVoice() async {
    if (_model == null || _model!.templates.isEmpty) {
      _setStatus(
        'Train the model first (Start -> record products -> Complete & Train Model).',
        error: true,
      );
      return;
    }
    _activeCapture?.cancel();
    await _player.stop();
    final capture = VoiceModelCapture();
    _activeCapture = capture;

    setState(() {
      _sessionActive = false;
      _testingVoice = true;
      _testMatches = const [];
      _lastHeardText = null;
      _resetAmplitude();
      _statusMessage = 'Test Voice active — speak any trained product name...';
      _statusIsError = false;
    });

    try {
      final clip = await capture.capture(
        noiseCancel: _noiseCancel,
        silenceMs: _silenceMs,
        device: _selectedInputDevice,
        onAmplitude: _pushAmplitude,
      );
      if (mounted) {
        setState(() => _statusMessage = 'Matching voice against trained model...');
      }
      final sw = Stopwatch()..start();
      final outcome = await _store.matchAudio(
        pcm16: clip.cleanedPcm,
        noiseCancel: _noiseCancel,
        language: _language,
        modelOverride: _model,
        catalog: widget.products,
        neuralFiles: _neuralFiles,
        limit: 3,
      );
      sw.stop();
      if (!mounted) return;
      setState(() {
        _testingVoice = false;
        _activeCapture = null;
        _testMatches = outcome.matches;
        _lastHeardText = outcome.heardText;
        _resetAmplitude();
      });
      if (outcome.matches.isEmpty) {
        _setStatus('No match found. Try speaking closer to the mic.', error: true);
      } else {
        final top = outcome.matches.first;
        final pct = (top.confidence * 100).round();
        final heardNote = outcome.heardText != null
            ? ' · Heard: "${outcome.heardText}"'
            : '';
        if (top.confidence < 0.45) {
          _setStatus(
            'Low confidence ($pct% · closest: "${top.productName}"$heardNote). Speak clearly or add 1 more voice clip.',
            error: true,
          );
        } else {
          _setStatus(
            'Matched "${top.productName}" ($pct% confidence · ${sw.elapsedMilliseconds} ms$heardNote).',
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      setState(() {
        _testingVoice = false;
        _activeCapture = null;
        _resetAmplitude();
      });
      if (msg.contains('voice_cancelled')) return;
      _setStatus(
        msg.contains('no_speech_detected')
            ? 'No speech detected during Test Voice. Try speaking again.'
            : 'Test Voice failed: $msg',
        error: true,
      );
    }
  }

  Future<void> _syncToR2({bool silent = false}) async {
    if (_syncingR2) return;
    setState(() => _syncingR2 = true);
    try {
      final summary = await _store.syncPendingToR2();
      await _reloadStore();
      if (!mounted) return;
      if (!silent && summary.message != null) {
        _setStatus(summary.message!);
      }
    } finally {
      if (mounted) setState(() => _syncingR2 = false);
    }
  }

  Future<void> _togglePlay(VoiceSampleRecord sample) async {
    if (_playingSampleId == sample.sampleId && _playing) {
      await _player.stop();
      if (mounted) setState(() => _playingSampleId = null);
      return;
    }
    final wav = await _store.readSampleWav(sample);
    if (wav == null || !mounted) return;
    await _player.stop();
    setState(() => _playingSampleId = sample.sampleId);
    await _player.play(BytesSource(wav, mimeType: 'audio/wav'));
  }

  Future<void> _deleteSample(VoiceSampleRecord sample) async {
    if (_playingSampleId == sample.sampleId) {
      await _player.stop();
      _playingSampleId = null;
    }
    await _store.deleteSample(sample.sampleId);
    await _reloadStore();
    _setStatus(
      'Deleted clip for "${sample.productName}". Tap Complete & Train Model to refresh.',
    );
  }

  Future<void> _clearAllClips() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all saved voice clips?'),
        content: const Text(
          'This removes all locally recorded product clips and resets the trained voice model so you can record fresh clips cleanly.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _activeCapture?.cancel();
    await _player.stop();
    await _store.clearAllSamples();
    await _reloadStore();
    if (!mounted) return;
    setState(() {
      _sessionActive = false;
      _recording = false;
      _testMatches = const [];
      _resetAmplitude();
    });
    _setStatus('Cleared all old clips. Tap Start to record fresh clean voice clips.');
  }

  Widget _buildAmplitudeVisualizer(ColorScheme colors) {
    final active = _recording || _testingVoice;
    final barColor = _isSpeaking ? colors.primary : colors.outline;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isSpeaking
              ? colors.primary.withValues(alpha: 0.7)
              : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                _isSpeaking ? Icons.graphic_eq : Icons.mic_none_rounded,
                size: 18,
                color: barColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  !active
                      ? 'Amplitude Monitor (Idle)'
                      : _calibrating
                          ? 'Calibrating room noise — stay quiet...'
                          : _isSpeaking
                              ? 'Capturing Voice...'
                              : 'Silent (0%) — ready, speak product name...',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _isSpeaking ? colors.primary : colors.onSurface,
                  ),
                ),
              ),
              Text(
                active
                    ? 'Mic ${_currentDb.toStringAsFixed(0)} dB · Room ${_noiseFloorDb.toStringAsFixed(0)} dB'
                    : '-- dB',
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (final v in _waveBars)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 50),
                        height: active && v > 0.01
                            ? (v * 40).clamp(4.0, 40.0)
                            : 3.0,
                        decoration: BoxDecoration(
                          color: active && v > 0.01
                              ? (v > 0.30
                                    ? colors.primary
                                    : colors.primary.withValues(alpha: 0.55))
                              : colors.outlineVariant,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: active ? _currentAmp : 0.0,
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pendingR2Count = _samples
        .where((s) => s.r2SyncStatus != 'synced')
        .length;
    final currentProduct = widget.products.isNotEmpty
        ? widget.products[_currentIndex]
        : null;
    final currentProductSamples = currentProduct == null
        ? 0
        : _samples.where((s) => s.productId == currentProduct.id).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header & Settings Card
              Card(
                color: colors.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.record_voice_over_outlined,
                            color: colors.primary,
                            size: 26,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'KALLAH Voice Model · Product Trainer',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (_syncingR2)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            OutlinedButton.icon(
                              onPressed: () => _syncToR2(silent: false),
                              icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                              label: Text(
                                pendingR2Count > 0
                                    ? 'Sync R2 ($pendingR2Count)'
                                    : 'R2 Synced',
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Record each product one by one in your own voice (Tamil/English/shop slang). '
                        'Clips save locally as 16kHz WAV, sync to Cloudflare R2, and train an instant offline voice model.',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Chip(
                            avatar: Icon(
                              _neuralFiles != null
                                  ? Icons.psychology_outlined
                                  : Icons.graphic_eq,
                              size: 17,
                              color: _neuralFiles != null ? colors.primary : null,
                            ),
                            label: Text(
                              _neuralFiles != null
                                  ? 'Neural AI: ${_neuralFiles!.label}'
                                  : 'Mode: Acoustic DTW',
                            ),
                          ),
                          Chip(
                            avatar: const Icon(Icons.audio_file_outlined, size: 17),
                            label: Text('Saved Clips: ${_samples.length}'),
                          ),
                          Chip(
                            avatar: const Icon(Icons.model_training_outlined, size: 17),
                            label: Text(
                              _model == null
                                  ? 'Model: Not trained'
                                  : 'Model v${_model!.modelVersion}: ${_model!.productCount} products · ${_model!.sampleCount} clips',
                            ),
                          ),
                          Chip(
                            avatar: Icon(
                              pendingR2Count == 0
                                  ? Icons.cloud_done_outlined
                                  : Icons.cloud_queue_outlined,
                              size: 17,
                            ),
                            label: Text(
                              pendingR2Count == 0
                                  ? 'R2: Synced'
                                  : 'R2 Pending: $pendingR2Count',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_inputDevices.isNotEmpty)
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('vm-mic-${_selectedDeviceId ?? "auto"}'),
                                initialValue: _selectedDeviceId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: 'Microphone input device',
                                  isDense: true,
                                ),
                                items: [
                                  for (final mic in _inputDevices)
                                    DropdownMenuItem<String>(
                                      value: mic.id,
                                      child: Text(
                                        VoiceRecorder.isVirtualLoopbackLabel(
                                              mic.label,
                                            )
                                            ? '${mic.label} (Virtual/Silent)'
                                            : mic.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: _busy
                                    ? null
                                    : (value) async {
                                        setState(() => _selectedDeviceId = value);
                                        if (value != null) {
                                          try {
                                            final prefs =
                                                await SharedPreferences.getInstance();
                                            await prefs.setString(_prefMicIdKey, value);
                                          } catch (_) {}
                                        }
                                      },
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Refresh microphones',
                              onPressed: _busy ? null : _refreshInputDevices,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: _noiseCancel,
                                onChanged: _busy
                                    ? null
                                    : (v) => setState(() => _noiseCancel = v),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Noise Cancellation (${_noiseCancel ? "ON" : "OFF"})',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Language: '),
                              const SizedBox(width: 6),
                              SegmentedButton<String>(
                                segments: const [
                                  ButtonSegment(value: 'ta', label: Text('Tamil')),
                                  ButtonSegment(value: 'en', label: Text('English')),
                                ],
                                selected: {_language},
                                onSelectionChanged: _busy
                                    ? null
                                    : (s) => setState(() => _language = s.first),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Auto-save pause: '),
                              const SizedBox(width: 6),
                              SegmentedButton<int>(
                                segments: const [
                                  ButtonSegment(value: 1000, label: Text('1.0s')),
                                  ButtonSegment(value: 1200, label: Text('1.2s')),
                                  ButtonSegment(value: 1500, label: Text('1.5s')),
                                  ButtonSegment(value: 2000, label: Text('2.0s')),
                                ],
                                selected: {_silenceMs},
                                onSelectionChanged: _busy
                                    ? null
                                    : (s) => setState(() => _silenceMs = s.first),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey('voice-model-start'),
                            onPressed: _training
                                ? null
                                : (_sessionActive
                                      ? _stopGuidedSession
                                      : () => _startGuidedSession(startIndex: 0)),
                            icon: Icon(
                              _sessionActive
                                  ? Icons.stop_circle_outlined
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(_sessionActive ? 'Stop Session' : 'Start'),
                          ),
                          FilledButton.tonalIcon(
                            key: const ValueKey('voice-model-complete'),
                            onPressed: _training || _samples.isEmpty
                                ? null
                                : _completeAndTrain,
                            icon: _training
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.check_circle_outline),
                            label: const Text('Complete & Train Model'),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('voice-model-test'),
                            onPressed: (_busy || _model == null || _model!.templates.isEmpty)
                                ? null
                                : _runTestVoice,
                            icon: const Icon(Icons.hearing_outlined),
                            label: Text(
                              _testingVoice ? 'Listening...' : 'Test Voice',
                            ),
                          ),
                          if (_samples.isNotEmpty)
                            TextButton.icon(
                              onPressed: _busy ? null : _clearAllClips,
                              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                              label: const Text('Clear All Clips'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Card(
                  color: _statusIsError
                      ? colors.errorContainer
                      : colors.primaryContainer.withValues(alpha: 0.65),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _statusIsError
                              ? Icons.error_outline
                              : Icons.info_outline,
                          size: 18,
                          color: _statusIsError
                              ? colors.onErrorContainer
                              : colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _statusIsError
                                  ? colors.onErrorContainer
                                  : colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              // Guided 1-by-1 Product Card + Live Amplitude
              if (_sessionActive && currentProduct != null) ...[
                const SizedBox(height: 14),
                Card(
                  elevation: 3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: colors.primary.withValues(alpha: 0.5)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Chip(
                              label: Text(
                                'Product ${_currentIndex + 1} of ${widget.products.length}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '$currentProductSamples clip(s) saved',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          currentProduct.name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          currentProduct.subtitle,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 18),
                        _buildAmplitudeVisualizer(colors),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _currentIndex > 0
                                  ? () => _goToProduct(_currentIndex - 1)
                                  : null,
                              icon: const Icon(Icons.arrow_back, size: 17),
                              label: const Text('Previous'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: _recording
                                  ? () => _activeCapture?.stopNow()
                                  : _captureCurrentProduct,
                              icon: Icon(
                                _recording ? Icons.stop : Icons.mic_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _recording ? 'Save Now' : 'Record Again / Add Voice',
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: _currentIndex + 1 < widget.products.length
                                  ? () => _goToProduct(_currentIndex + 1)
                                  : null,
                              icon: const Icon(Icons.skip_next, size: 17),
                              label: const Text('Next / Skip'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ] else if (_testingVoice) ...[
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Test Voice — Speak any trained product',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildAmplitudeVisualizer(colors),
                      ],
                    ),
                  ),
                ),
              ],

              // Test Voice Match Results
              if (_testMatches.isNotEmpty) ...[
                const SizedBox(height: 14),
                Card(
                  color: colors.primaryContainer.withValues(alpha: 0.35),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Test Voice Result',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (_lastHeardText != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Heard: "$_lastHeardText"',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        for (var i = 0; i < _testMatches.length; i++)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: i == 0
                                  ? colors.primary
                                  : colors.surfaceContainerHighest,
                              foregroundColor: i == 0
                                  ? colors.onPrimary
                                  : colors.onSurface,
                              child: Text('${i + 1}'),
                            ),
                            title: Text(
                              _testMatches[i].productName,
                              style: TextStyle(
                                fontWeight: i == 0
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: LinearProgressIndicator(
                                value: _testMatches[i].confidence,
                                minHeight: 6,
                              ),
                            ),
                            trailing: Chip(
                              label: Text(
                                '${(_testMatches[i].confidence * 100).round()}%',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],

              // Products Overview + Saved Clips
              const SizedBox(height: 18),
              Text(
                'Products & Recorded Voice Clips',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < widget.products.length; i++) ...[
                Builder(
                  builder: (context) {
                    final prod = widget.products[i];
                    final prodClips = _samples
                        .where((s) => s.productId == prod.id)
                        .toList();
                    final learnedPhrases = (_model?.templates ?? const [])
                        .where(
                          (t) =>
                              t.productId == prod.id &&
                              t.transcript != null &&
                              t.transcript!.isNotEmpty,
                        )
                        .map((t) => t.transcript!)
                        .toSet()
                        .toList();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 15,
                                  child: Text('${i + 1}'),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        prod.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        prod.subtitle,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      if (learnedPhrases.isNotEmpty)
                                        Text(
                                          'Learned voice: ${learnedPhrases.map((p) => '"$p"').join(' · ')}',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: colors.primary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _training
                                      ? null
                                      : () => _startGuidedSession(startIndex: i),
                                  icon: const Icon(Icons.mic_outlined, size: 17),
                                  label: Text(
                                    prodClips.isEmpty ? 'Record' : 'Add Voice',
                                  ),
                                ),
                              ],
                            ),
                            if (prodClips.isNotEmpty) ...[
                              const Divider(height: 14),
                              for (final clip in prodClips)
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: _playingSampleId == clip.sampleId &&
                                              _playing
                                          ? 'Stop'
                                          : 'Play clip',
                                      onPressed: () => _togglePlay(clip),
                                      icon: Icon(
                                        _playingSampleId == clip.sampleId && _playing
                                            ? Icons.stop_circle_outlined
                                            : Icons.play_circle_outline,
                                        size: 20,
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        '${(clip.durationMs / 1000).toStringAsFixed(1)}s WAV · '
                                        '${clip.noiseCancelled ? "Noise Cancel ON" : "Raw"} · '
                                        'R2: ${clip.r2SyncStatus}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete clip',
                                      onPressed: () => _deleteSample(clip),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 19,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
