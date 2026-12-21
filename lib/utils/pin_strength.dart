// AZAMAN — WHICH PINS ARE TOO EASY TO GUESS
//
// A four-digit PIN has only ten thousand possibilities, so the obvious ones are
// the first ones anybody tries. This refuses the patterns people reach for
// first, and says why in plain words. It judges the digits only: it never
// stores, logs or sends a PIN.

/// Why [pin] is too easy to guess, in words for the member, or null when it is
/// fine. Anything that is not exactly four digits is not judged here (the
/// length rule has its own message).
String? weakPinReason(String pin) {
  if (!RegExp(r'^\d{4}$').hasMatch(pin)) return null;
  final d = pin.codeUnits.map((c) => c - 0x30).toList(growable: false);

  if (d.every((x) => x == d.first)) {
    return 'Four of the same digit is the first thing anyone tries. '
        'Pick digits that are not all alike.';
  }

  final step = d[1] - d[0];
  final run =
      (step == 1 || step == -1) &&
      d[2] - d[1] == step &&
      d[3] - d[2] == step;
  if (run) {
    return 'A run of digits like 1234 or 4321 is easy to guess. '
        'Mix the digits up.';
  }

  if (d[0] == d[2] && d[1] == d[3]) {
    return 'A pair repeated, like 1212, is easy to guess. '
        'Pick four digits that do not repeat as a pair.';
  }

  return null;
}
