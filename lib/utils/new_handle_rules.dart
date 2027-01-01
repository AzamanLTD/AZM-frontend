/// Rules for claiming a new public username. Existing names and invite codes
/// must remain searchable under the rules they were originally issued with.
/// Reserved names and final ownership are decided by the server.
abstract final class NewHandleRules {
  static const minimum = 5;
  static const maximum = 24;
  static const help =
      'Start with a letter. Use $minimum–$maximum letters, digits or underscores.';

  static final _allowed = RegExp(r'^[a-z0-9_]+$');
  static final _letter = RegExp(r'^[a-z]');
  static final _space = RegExp(r'\s');
  static final _capital = RegExp('[A-Z]');

  static String normalise(String raw) {
    final trimmed = raw.trim();
    final bare = trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
    // Fold ASCII letters only so lookalike characters do not become valid.
    return bare.replaceAllMapped(_capital, (m) => m[0]!.toLowerCase());
  }

  static String? problem(String normalised) {
    if (normalised.isEmpty) return 'Type a username.';
    if (_space.hasMatch(normalised)) return 'No spaces, but underscores work.';
    if (!_allowed.hasMatch(normalised)) {
      return 'Use letters, numbers and underscores.';
    }
    if (!_letter.hasMatch(normalised)) return 'Start with a letter.';
    if (normalised.length < minimum) return 'Use at least $minimum characters.';
    if (normalised.length > maximum) return 'Use $maximum characters or fewer.';
    return null;
  }

  static List<String> suggestions(Object? raw) {
    if (raw is! List) return const [];
    final names = <String>{};
    for (final value in raw.whereType<String>()) {
      final name = normalise(value);
      if (problem(name) == null) names.add(name);
      if (names.length == 3) break;
    }
    return names.toList(growable: false);
  }
}
