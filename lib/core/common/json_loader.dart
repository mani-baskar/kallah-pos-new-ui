import 'dart:convert';

import 'package:flutter/services.dart';

// எல்லா bundled JSON-க்கும் ஒரே reader. SQL/API business logic இங்கே இல்லை.
class JsonLoader {
  JsonLoader({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  AssetManifest? _manifest;

  Future<Map<String, dynamic>> readObject(String path) async {
    final content = await _bundle.loadString(path);
    final decoded = jsonDecode(content);
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('Expected JSON object in $path');
    }
    return decoded;
  }

  Future<List<Map<String, dynamic>>> readFolder(String directory) async {
    final manifest =
        _manifest ??= await AssetManifest.loadFromAssetBundle(_bundle);
    final paths = manifest
        .listAssets()
        .where(
          (path) =>
              path.startsWith(directory) &&
              path.endsWith('.json') &&
              !path.substring(directory.length).contains('/'),
        )
        .toList()
      ..sort();

    if (paths.isEmpty) {
      throw StateError('JSON files not found: $directory');
    }

    // Independent assets-ஐ sequential-ஆக இல்லாமல் parallel-ஆக வாசிக்கிறோம்.
    return Future.wait(paths.map(readObject));
  }
}
