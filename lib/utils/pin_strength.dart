// AZAMAN — WHICH PINS ARE TOO EASY TO GUESS
//
// A four-digit PIN has only ten thousand possibilities, so the obvious ones are
// the first ones anybody tries. This refuses the patterns people reach for
// first, and says why in plain words. It judges the digits only: it never
// stores, logs or sends a PIN. The server refuses the same PINs.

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

  // Nine runs on to nought, as on the keys: 7890.
  if ('0123456789012'.contains(pin) || '9876543210987'.contains(pin)) {
    return 'A run of digits like 1234 or 4321 is easy to guess. '
        'Mix the digits up.';
  }

  if (d[0] == d[2] && d[1] == d[3]) {
    return 'A pair repeated, like 1212, is easy to guess. '
        'Pick four digits that do not repeat as a pair.';
  }

  if (pin.startsWith('19') || pin.startsWith('20')) {
    return 'A PIN that looks like a year is easy to guess. '
        'Pick four digits that say nothing about you.';
  }

  return null;
}
