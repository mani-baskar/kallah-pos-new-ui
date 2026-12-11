import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../print/print_engine.dart';

abstract final class ScanEngine {
  static String normalize(String raw) {
    final value = raw.trim();
    if (value.isEmpty ||
        utf8.encode(value).length > 1024 ||
        value.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
      throw const FormatException(
        'Scan must contain a code of at most 1024 bytes',
      );
    }
    return value;
  }

  static Future<String?> scan({
    required BuildContext context,
    required OutputAuthorization authorize,
    String title = 'Scan barcode or QR code',
  }) async {
    await authorize();
    if (!context.mounted) return null;
    final value = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => _ScanPage(title: title)));
    if (value == null) return null;
    await authorize();
    return normalize(value);
  }
}

class _ScanPage extends StatefulWidget {
  const _ScanPage({required this.title});
  final String title;
  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();
  MobileScannerController? _camera;
  Future<void> _cameraWork = Future.value();
  String? _error;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _cameraAction(bool run) {
    _cameraWork = _cameraWork.then((_) async {
      final camera = _camera;
      if (camera == null || _finished || !mounted) return;
      try {
        if (run &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          await camera.start();
        } else {
          await camera.stop();
        }
      } catch (error) {
        if (mounted) {
          setState(
            () => _error = 'Camera unavailable. Enter or scan a code below.',
          );
        }
      }
    });
  }

  void _enableCamera() {
    if (!Platform.isAndroid || _camera != null) return;
    setState(() {
      _camera = MobileScannerController(
        autoStart: false,
        detectionSpeed: DetectionSpeed.noDuplicates,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _cameraAction(true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Initial OS permission dialogs may pause the app before the camera exists.
    if (_camera?.value.hasCameraPermission != true) return;
    _cameraAction(state == AppLifecycleState.resumed);
  }

  void _accept(String raw) {
    if (_finished) return;
    try {
      final code = ScanEngine.normalize(raw);
      _finished = true;
      Navigator.of(context).pop(code);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _finished = true;
    final camera = _camera;
    unawaited(
      _cameraWork.then((_) async {
        await camera?.dispose();
      }),
    );
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (Platform.isAndroid && _camera == null)
            FilledButton.icon(
              onPressed: _enableCamera,
              icon: const Icon(Icons.camera_alt_outlined),
              label: const Text('Use camera'),
            ),
          if (_camera != null) ...[
            SizedBox(
              height: 280,
              child: MobileScanner(
                controller: _camera,
                onDetect: (capture) {
                  final raw = capture.barcodes
                      .where((code) => code.rawValue?.isNotEmpty == true)
                      .firstOrNull
                      ?.rawValue;
                  if (raw != null) _accept(raw);
                },
                errorBuilder: (_, _) => const Center(
                  child: Text(
                    'Camera access unavailable. Enable permission in device settings or enter the code below.',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _input,
            focusNode: _focus,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Code',
              helperText: 'USB/Bluetooth scanner or manual entry',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: _accept,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => _accept(_input.text),
            child: const Text('Use code'),
          ),
        ],
      ),
    ),
  );
}
