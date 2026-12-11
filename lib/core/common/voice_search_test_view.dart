import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'speech_to_text/speech_to_text_engine.dart';
import 'speech_to_text/voice_training.dart';

const List<VoiceCandidate> voiceSearchTestProducts = [
  VoiceCandidate(
    id: 'test_aavin_milk',
    name: 'Aavin Milk 500ml',
    aliases: ['ஆவின் பால்', 'aavin milk', 'ஆவின் மில்க்', 'பால் 500 ml'],
  ),
  VoiceCandidate(
    id: 'test_britannia_bread',
    name: 'Britannia Bread 400g',
    aliases: ['பிரிட்டானியா பிரெட்', 'britannia bread', 'பிரெட் 400 கிராம்'],
  ),
  VoiceCandidate(
    id: 'test_tata_salt',
    name: 'Tata Salt 1kg',
    aliases: ['டாடா உப்பு', 'tata salt', 'உப்பு ஒரு கிலோ'],
  ),
  VoiceCandidate(
    id: 'test_colgate_toothpaste',
    name: 'Colgate Toothpaste 100g',
    aliases: ['கோல்கேட் பேஸ்ட்', 'colgate toothpaste', 'பற்பசை'],
  ),
  VoiceCandidate(
    id: 'test_arun_ice_cream',
    name: 'Arun Ice Cream 1L',
    aliases: ['அருண் ஐஸ்கிரீம்', 'arun ice cream', 'ஐஸ்கிரீம் ஒரு லிட்டர்'],
  ),
];

/// Developer-only voice test. Uses an isolated local scope and a fixed
/// five-product catalogue; it never reads or writes live POS business tables.
class VoiceSearchTestView extends StatefulWidget {
  const VoiceSearchTestView({super.key});

  @override
  State<VoiceSearchTestView> createState() => _VoiceSearchTestViewState();
}

class _VoiceSearchTestViewState extends State<VoiceSearchTestView> {
  static final _scope = VoiceTrainingScope(
    tenantUid: 'voice_test',
    branchUid: 'voice_search_test',
  );

  final _player = AudioPlayer();
  final _correctedTranscript = TextEditingController();
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<void>? _playerCompleteSubscription;

  static const _prefEncoderKey = 'kallah.voice_test.encoder_path';
  static const _prefDecoderKey = 'kallah.voice_test.decoder_path';
  static const _prefTokensKey = 'kallah.voice_test.tokens_path';
  static const _prefMicIdKey = 'kallah.voice_test.mic_id';

  String _language = 'ta';
  String? _encoderPath;
  String? _decoderPath;
  String? _tokensPath;
  List<InputDevice> _inputDevices = const [];
  String? _selectedDeviceId;
  String? _expectedProductId;
  String? _confirmedProductId;
  String? _playingSessionId;
  String? _statusMessage;
  bool _busy = false;
  bool _savingTraining = true;
  bool _playing = false;
  List<VoiceTrainingSessionSummary> _history = const [];
  VoiceSearchResult? _result;

  bool get _modelReady =>
      _encoderPath != null && _decoderPath != null && _tokensPath != null;

  InputDevice? get _selectedInputDevice {
    final id = _selectedDeviceId;
    if (id == null) return null;
    for (final d in _inputDevices) {
      if (d.id == id) return d;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _playerStateSubscription = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playing = state == PlayerState.playing);
    });
    _playerCompleteSubscription = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() => _playingSessionId = null);
    });
    unawaited(_restoreSavedConfigAndDevices());
    unawaited(_loadHistory());
  }

  Future<void> _restoreSavedConfigAndDevices() async {
    String? savedMicId;
    try {
      final prefs = await SharedPreferences.getInstance();
      final enc = prefs.getString(_prefEncoderKey);
      final dec = prefs.getString(_prefDecoderKey);
      final tok = prefs.getString(_prefTokensKey);
      savedMicId = prefs.getString(_prefMicIdKey);
      final validEnc =
          enc != null && await File(enc).exists() ? enc : null;
      final validDec =
          dec != null && await File(dec).exists() ? dec : null;
      final validTok =
          tok != null && await File(tok).exists() ? tok : null;
      if (mounted &&
          (validEnc != null || validDec != null || validTok != null)) {
        setState(() {
          _encoderPath = validEnc;
          _decoderPath = validDec;
          _tokensPath = validTok;
        });
      }
    } catch (_) {}
    await _refreshInputDevices(preferredId: savedMicId);
  }

  Future<void> _refreshInputDevices({String? preferredId}) async {
    final devices = await VoiceRecorder.listInputDevices();
    if (!mounted) return;
    final targetId = preferredId ?? _selectedDeviceId;
    String? nextId;
    if (targetId != null && devices.any((d) => d.id == targetId)) {
      nextId = targetId;
    } else {
      nextId = VoiceRecorder.selectPreferredInputDevice(devices)?.id;
    }
    setState(() {
      _inputDevices = devices;
      _selectedDeviceId = nextId;
    });
  }

  @override
  void dispose() {
    unawaited(_playerStateSubscription?.cancel());
    unawaited(_playerCompleteSubscription?.cancel());
    unawaited(_player.dispose());
    _correctedTranscript.dispose();
    super.dispose();
  }

  Future<void> _pickModelFile({
    required String label,
    required List<String> extensions,
  }) async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: extensions,
      );
      if (picked.isEmpty) return;
      final path = picked.first.path;
      if (path == null || path.trim().isEmpty) {
        throw StateError('The selected file path is not accessible.');
      }
      if (!mounted) return;
      setState(() {
        if (label == 'Encoder') {
          _encoderPath = path;
        } else if (label == 'Decoder') {
          _decoderPath = path;
        } else if (label == 'Tokens') {
          _tokensPath = path;
        }
        _statusMessage = '$label model file selected.';
      });
      try {
        final prefs = await SharedPreferences.getInstance();
        final key = switch (label) {
          'Encoder' => _prefEncoderKey,
          'Decoder' => _prefDecoderKey,
          _ => _prefTokensKey,
        };
        await prefs.setString(key, path);
      } catch (_) {}
    } catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Could not select ' + label + ': ' + error.toString());
    }
  }

  Future<void> _loadHistory() async {
    try {
      final sessions = await VoiceTrainingStore.instance.listSessions(_scope);
      if (!mounted) return;
      setState(() => _history = sessions);
    } catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Recording history could not be loaded: ' + error.toString());
    }
  }

  Future<void> _runVoiceTest() async {
    if (_busy || !_modelReady) return;
    setState(() {
      _busy = true;
      _result = null;
      _expectedProductId = null;
      _confirmedProductId = null;
      _statusMessage = 'Recording started. Speak one product name, then pause.';
      _correctedTranscript.clear();
    });
    try {
      final result = await SpeechToTextEngine.instance.searchByVoice(
        scope: _scope,
        entityType: 'product',
        sourceModule: 'test_page',
        localeId: _language,
        model: VoiceOfflineModel(
          encoderPath: _encoderPath!,
          decoderPath: _decoderPath!,
          tokensPath: _tokensPath!,
          version: 'local-whisper-test',
        ),
        authorize: (scope) async =>
            scope.tenantUid == _scope.tenantUid &&
            scope.branchUid == _scope.branchUid,
        searchProvider: (entityType, query) async =>
            entityType == 'product' ? voiceSearchTestProducts : const [],
        trainingConsent: _savingTraining,
        maxResults: 5,
        silenceDurationMs: 1000,
        maxDurationMs: 15000,
        inputDevice: _selectedInputDevice,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _correctedTranscript.text = result.normalizedText;
        _statusMessage = result.error == null
            ? 'Voice captured and matched against the five test products.'
            : 'Recording saved; recognition reported: ' + result.error!;
      });
      await _loadHistory();
    } catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = _friendlyError(error.toString()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(String error) {
    if (error.contains('offline_voice_model_missing')) {
      return 'Whisper model file is missing. Select the encoder, decoder and tokens files first.';
    }
    if (error.contains('microphone_permission_denied')) {
      return 'Microphone permission was denied. Allow microphone access and try again.';
    }
    if (error.contains('no_speech_detected')) {
      return 'No speech was detected. Check the microphone and speak a little louder.';
    }
    if (error.contains('voice_cancelled_or_scope_not_authorized')) {
      return 'Voice test was cancelled or its local test scope was not authorized.';
    }
    return 'Voice test failed: ' + error;
  }

  Future<void> _confirmExpectedProduct() async {
    final result = _result;
    final id = _expectedProductId;
    if (result == null || id == null || !result.trainingSaved) return;
    final product = voiceSearchTestProducts.firstWhere((item) => item.id == id);
    try {
      await VoiceTrainingStore.instance.confirmTestSelection(
        scope: _scope,
        sessionId: result.sessionId,
        entityId: product.id,
        entityName: product.name,
        correctedTranscript: _correctedTranscript.text.trim().isEmpty
            ? null
            : _correctedTranscript.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _confirmedProductId = id;
        _statusMessage = 'Expected product saved with the encrypted recording.';
      });
      await _loadHistory();
    } catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Could not save product feedback: ' + error.toString());
    }
  }

  Future<void> _togglePlayback(VoiceTrainingSessionSummary session) async {
    if (_playingSessionId == session.sessionId && _playing) {
      await _player.stop();
      if (mounted) setState(() => _playingSessionId = null);
      return;
    }
    try {
      await _player.stop();
      final sample = await VoiceTrainingStore.instance.readSession(
        scope: _scope,
        sessionId: session.sessionId,
      );
      if (!mounted) return;
      setState(() => _playingSessionId = session.sessionId);
      await _player.play(
        BytesSource(sample.wavBytes, mimeType: 'audio/wav'),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _playingSessionId = null;
        _statusMessage = 'Recording playback failed: ' + error.toString();
      });
    }
  }

  Future<void> _deleteSession(VoiceTrainingSessionSummary session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete voice recording?'),
        content: const Text(
          'This permanently deletes the encrypted audio and its training details from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      if (_playingSessionId == session.sessionId) {
        await _player.stop();
        _playingSessionId = null;
      }
      await SpeechToTextEngine.instance.deleteVoiceTrainingSample(
        scope: _scope,
        sessionId: session.sessionId,
        authorize: (scope) async =>
            scope.tenantUid == _scope.tenantUid &&
            scope.branchUid == _scope.branchUid,
      );
      await _loadHistory();
      if (mounted) {
        setState(() => _statusMessage = 'Encrypted voice recording deleted.');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Could not delete recording: ' + error.toString());
    }
  }

  String _fileLabel(String? path) {
    if (path == null) return 'Not selected';
    final name = path.split(RegExp(r'[/\\]')).last;
    return name.isEmpty ? path : name;
  }

  String _durationLabel(Object? value) {
    final milliseconds = value is num ? value.toInt() : 0;
    final seconds = (milliseconds / 1000).round();
    return seconds.toString() + ' sec';
  }

  String _dateLabel(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return 'Date unavailable';
    return date.toLocal().toString().substring(0, 16);
  }

  Widget _modelPicker({
    required String title,
    required String? path,
    required List<String> extensions,
  }) {
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.folder_open_outlined),
        title: Text(title),
        subtitle: Text(
          _fileLabel(path),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          tooltip: 'Choose ' + title,
          onPressed: _busy
              ? null
              : () => _pickModelFile(label: title, extensions: extensions),
          icon: const Icon(Icons.attach_file),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 3),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _buildResult() {
    final result = _result;
    if (result == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final top = result.candidates.isEmpty ? null : result.candidates.first;
    final expected = _expectedProductId == null
        ? null
        : voiceSearchTestProducts.firstWhere((item) => item.id == _expectedProductId);
    final isCorrect = expected != null && top?.id == expected.id;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Recognition result', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            const Text('Recognized text'),
            SelectableText(
              result.rawText.isEmpty ? '(No text recognized)' : result.rawText,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            const Text('Normalized text'),
            SelectableText(
              result.normalizedText.isEmpty ? '(Empty)' : result.normalizedText,
            ),
            const SizedBox(height: 12),
            Text('Top product matches', style: Theme.of(context).textTheme.titleSmall),
            if (result.candidates.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text('No product match found. You can still mark the product you actually said below.'),
              )
            else
              ...result.candidates.indexed.map((entry) {
                final index = entry.$1;
                final candidate = entry.$2;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 14,
                    child: Text((index + 1).toString()),
                  ),
                  title: Text(candidate.name),
                  subtitle: Text(candidate.aliases.join(' · ')),
                  trailing: index == 0
                      ? const Chip(label: Text('Top match'))
                      : null,
                );
              }),
            const Divider(height: 24),
            Text(
              'Which product did you actually say?',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _expectedProductId,
              isExpanded: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Correct product',
              ),
              items: [
                for (final product in voiceSearchTestProducts)
                  DropdownMenuItem(
                    value: product.id,
                    child: Text(product.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _confirmedProductId == null
                  ? (value) => setState(() => _expectedProductId = value)
                  : null,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _correctedTranscript,
              enabled: _confirmedProductId == null,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Corrected transcript (optional)',
                hintText: 'Fix any wrongly recognized words',
              ),
            ),
            const SizedBox(height: 10),
            if (expected != null)
              Row(
                children: [
                  Icon(
                    isCorrect ? Icons.check_circle : Icons.cancel,
                    color: isCorrect ? colors.primary : colors.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isCorrect
                          ? 'Correct: top match is ' + expected.name
                          : 'Mismatch: expected ' + expected.name + ', top match is ' + (top?.name ?? 'none'),
                      style: TextStyle(
                        color: isCorrect ? colors.primary : colors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            if (result.trainingSaved && _confirmedProductId == null)
              FilledButton.icon(
                onPressed: expected == null ? null : _confirmExpectedProduct,
                icon: const Icon(Icons.check),
                label: const Text('Save expected product & transcript'),
              )
            else if (_confirmedProductId != null)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.verified_outlined),
                title: Text('Expected product saved'),
              )
            else
              const Text('Recording was not saved. Enable encrypted sample saving before the next test to retain feedback.'),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryItem(VoiceTrainingSessionSummary session) {
    final metadata = session.metadata;
    final selectedName = metadata['selected_entity_name']?.toString();
    final corrected = metadata['corrected_transcript']?.toString() ?? '';
    final transcript = corrected.trim().isNotEmpty
        ? corrected
        : metadata['normalized_text']?.toString() ??
            metadata['raw_text']?.toString() ??
            '';
    final confirmed = metadata['selection_status'] == 'confirmed';
    final isThisPlaying = _playingSessionId == session.sessionId && _playing;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            IconButton(
              tooltip: isThisPlaying ? 'Stop playback' : 'Play recording',
              onPressed: () => _togglePlayback(session),
              icon: Icon(
                isThisPlaying
                    ? Icons.stop_circle_outlined
                    : Icons.play_circle_outline,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    selectedName ?? 'Product not confirmed',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    transcript.isEmpty ? 'No transcript' : transcript,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    _dateLabel(metadata['created_at_utc']) +
                        ' · ' +
                        _durationLabel(metadata['duration_ms']),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    confirmed
                        ? 'Product confirmed'
                        : 'Waiting for product confirmation',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: confirmed
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete recording',
              onPressed: () => _deleteSession(session),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final topMatch = _result == null || _result!.candidates.isEmpty
        ? 'No match yet'
        : _result!.candidates.first.name;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                color: colors.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.graphic_eq, color: colors.primary, size: 26),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'KALLAH Voice Search Test',
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Speak one of the five sample product names. The offline Whisper engine records until silence, converts the voice to text and ranks the matching products.',
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _language,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          labelText: 'Recognition language',
                        ),
                        items: const [
                          DropdownMenuItem(value: 'ta', child: Text('Tamil')),
                          DropdownMenuItem(value: 'en', child: Text('English')),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _language = value ?? 'ta'),
                      ),
                      if (_inputDevices.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('voice-mic-${_selectedDeviceId ?? "auto"}'),
                                initialValue: _selectedDeviceId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: 'Microphone input device',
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
                                        setState(
                                          () => _selectedDeviceId = value,
                                        );
                                        if (value != null) {
                                          try {
                                            final prefs =
                                                await SharedPreferences
                                                    .getInstance();
                                            await prefs.setString(
                                              _prefMicIdKey,
                                              value,
                                            );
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
                      ],
                    ],
                  ),
                ),
              ),
              _sectionTitle(
                'Offline Whisper model',
                'Select the model files once for this test page. The model stays on this device.',
              ),
              _modelPicker(
                title: 'Encoder',
                path: _encoderPath,
                extensions: const ['onnx'],
              ),
              const SizedBox(height: 8),
              _modelPicker(
                title: 'Decoder',
                path: _decoderPath,
                extensions: const ['onnx'],
              ),
              const SizedBox(height: 8),
              _modelPicker(
                title: 'Tokens',
                path: _tokensPath,
                extensions: const ['txt'],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _savingTraining,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Save encrypted recording for training'),
                subtitle: const Text(
                  'Stores audio, recognized text and your selected product locally. No cloud upload.',
                ),
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _savingTraining = value ?? false),
              ),
              FilledButton.icon(
                onPressed: _busy || !_modelReady ? null : _runVoiceTest,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.mic),
                label: Text(
                  _busy ? 'Recording / recognizing...' : 'Start Voice Test',
                ),
              ),
              if (!_modelReady)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Select the Whisper encoder, decoder and tokens files to enable recording and speech recognition.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _statusMessage!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              _sectionTitle(
                'Test catalogue',
                'These five dummy products are isolated from your real inventory.',
              ),
              for (var i = 0; i < voiceSearchTestProducts.length; i++)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    leading: CircleAvatar(child: Text((i + 1).toString())),
                    title: Text(voiceSearchTestProducts[i].name),
                    subtitle: Text(voiceSearchTestProducts[i].aliases.join(' · ')),
                  ),
                ),
              if (_result != null) ...[
                _sectionTitle('Voice result', 'Predicted top match: ' + topMatch),
                _buildResult(),
              ],
              _sectionTitle(
                'Recording history',
                'Encrypted recordings saved on this device only. Playback decrypts audio in memory.',
              ),
              if (_history.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(
                      'No saved voice recordings yet. Run a test with encrypted sample saving enabled.',
                    ),
                  ),
                )
              else
                for (final session in _history) _buildHistoryItem(session),
            ],
          ),
        ),
      ),
    );
  }
}
