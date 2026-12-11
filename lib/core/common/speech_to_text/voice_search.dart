/// UI-free, caller-authorized candidate search and ranking.
final class VoiceCandidate {
  const VoiceCandidate({
    required this.id, required this.name, this.aliases = const [],
  });
  final String id;
  final String name;
  final List<String> aliases;
}

final class VoiceCorrection {
  const VoiceCorrection(this.pattern, this.replacement);
  final RegExp pattern;
  final String replacement;
}

/// Provider must query only the active branch's permitted real records.
/// It should supply a broad candidate pool, not only exact SQL LIKE matches.
typedef VoiceSearchProvider = Future<List<VoiceCandidate>> Function(
  String entityType, String normalizedQuery,
);

abstract final class VoiceSearch {
  static String normalize(String text,
      [List<VoiceCorrection> corrections = const []]) {
    var result = text.toLowerCase().trim();
    for (final rule in corrections) {
      result = result.replaceAll(rule.pattern, rule.replacement);
    }
    return result.replaceAll(RegExp(r'[.,!?;:]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<VoiceCandidate> rank({
    required String query,
    required Iterable<VoiceCandidate> candidates,
    int limit = 10,
  }) {
    if (limit < 1 || limit > 50) throw ArgumentError('Invalid result limit');
    final q = normalize(query);
    if (q.isEmpty) return const [];
    final scores = <String, (VoiceCandidate, double)>{};
    for (final candidate in candidates) {
      if (candidate.id.isEmpty || candidate.name.trim().isEmpty) continue;
      var score = 0.0;
      for (final label in [candidate.name, ...candidate.aliases]) {
        final value = normalize(label);
        if (value.isEmpty) continue;
        final s = _score(q, value);
        if (s > score) score = s;
      }
      if (score < 0.45) continue;
      final previous = scores[candidate.id];
      if (previous == null || score > previous.$2) {
        scores[candidate.id] = (candidate, score);
      }
    }
    final sorted = scores.values.toList()
      ..sort((a, b) {
        final byScore = b.$2.compareTo(a.$2);
        return byScore != 0 ? byScore : a.$1.name.compareTo(b.$1.name);
      });
    return List.unmodifiable(sorted.take(limit).map((x) => x.$1));
  }

  static double _score(String a, String b) {
    if (a == b) return 1;
    if (b.startsWith(a)) return 0.94;
    if (b.contains(a)) return 0.85;
    final aa = a.runes.take(160).toList();
    final bb = b.runes.take(160).toList();
    var previous = List<int>.generate(bb.length + 1, (i) => i);
    for (var i = 0; i < aa.length; i++) {
      final current = <int>[i + 1];
      for (var j = 0; j < bb.length; j++) {
        final choices = [current[j] + 1, previous[j + 1] + 1,
          previous[j] + (aa[i] == bb[j] ? 0 : 1)];
        choices.sort();
        current.add(choices.first);
      }
      previous = current;
    }
    final length = aa.length > bb.length ? aa.length : bb.length;
    return 0.8 * (1 - previous.last / length);
  }
}
