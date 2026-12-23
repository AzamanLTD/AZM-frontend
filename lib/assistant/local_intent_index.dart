import 'dart:math' as math;

/// A small nearest-neighbour classifier for short requests. Training examples
/// are bundled with the app. Member input is never retained or used to train.
class LocalIntentIndex<T extends Object> {
  final _examples = <(T, Map<String, double>)>[];
  final _weights = <String, double>{};
  static const _stop = {
    'a',
    'an',
    'the',
    'please',
    'could',
    'can',
    'i',
    'me',
    'my',
    'need',
    'want',
    'to',
    'for',
    'on',
    'is',
    'of',
    'where',
    'how',
    'you',
    'do',
    'some',
    'find',
    'show',
    'get',
    'would',
    'like',
    'near',
    'around',
    'now',
    'it',
    'in',
    'any',
    'are',
    'there',
    'this',
    'at',
    'and',
    'with',
    'when',
    'am',
  };

  static Set<String> _terms(String text) =>
      text.split(' ').where((w) => w.length > 1 && !_stop.contains(w)).toSet();

  LocalIntentIndex(Map<T, List<String>> labels) {
    final documents = <(T, Set<String>)>[];
    for (final entry in labels.entries) {
      for (final phrase in entry.value) {
        final terms = _terms(phrase);
        documents.add((entry.key, terms));
        for (final term in terms) {
          _weights.update(term, (v) => v + 1, ifAbsent: () => 1);
        }
      }
    }
    _weights.updateAll(
      (_, n) => 1 + math.log((1 + documents.length) / (1 + n)),
    );
    for (final (key, terms) in documents) {
      _examples.add((key, _vector(terms)));
    }
  }

  Map<String, double> _vector(Set<String> terms) {
    final vector = {for (final term in terms) term: _weights[term] ?? 4.0};
    final norm = math.sqrt(
      vector.values.fold<double>(0, (sum, w) => sum + w * w),
    );
    if (norm > 0) vector.updateAll((_, v) => v / norm);
    return vector;
  }

  T? suggest(String request) {
    final terms = _terms(request);
    if (terms.isEmpty ||
        terms.length > 8 ||
        terms.any((t) => !_weights.containsKey(t))) {
      return null;
    }
    if (terms.length == 1 &&
        !_examples.any(
          (entry) => entry.$2.length == 1 && entry.$2.containsKey(terms.single),
        )) {
      return null;
    }
    final query = _vector(terms);
    final scores = <T, double>{};
    for (final (key, example) in _examples) {
      var score = 0.0;
      for (final entry in query.entries) {
        score += entry.value * (example[entry.key] ?? 0);
      }
      scores[key] = math.max(scores[key] ?? 0, score);
    }
    final best = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (best.isEmpty ||
        best.first.value < 0.74 ||
        (best.length > 1 && best.first.value - best[1].value < 0.18)) {
      return null;
    }
    return best.first.key;
  }
}
