/// What a person is called where others see them.
///
/// An account made with Google or Apple starts with a handle nobody chose
/// (`member_3f9a01b2c4d5`). It still finds its owner, but it is not a name:
/// the name the person chose comes first, and such a handle is never shown.
abstract final class PersonName {
  const PersonName._();

  static final _automatic = RegExp(
    r'^@?member_[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+$');

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// The [nickname] the reader gave them, else the name they chose, else their
  /// handle. Null when the server said none of the three.
  static String? of(Object? person, {Object? nickname}) {
    final p = person is Map ? person : const {};
    return _text(nickname) ??
        publicLabel(p['displayName']) ??
        publicLabel(p['username']);
  }

  /// Older records can carry an email or a generated handle as their name.
  /// Do not expose either as a label. A private nickname is the reader's choice.
  static String? publicLabel(Object? value) {
    final text = _text(value);
    if (text == null || _automatic.hasMatch(text) || _email.hasMatch(text)) {
      return null;
    }
    return text;
  }

  /// '@ama', or '' for no handle and for one nobody chose.
  static String handle(String? username) {
    final raw = (username ?? '').trim().replaceFirst(RegExp(r'^@+'), '');
    return publicLabel(raw) == null ? '' : '@$raw';
  }
}
