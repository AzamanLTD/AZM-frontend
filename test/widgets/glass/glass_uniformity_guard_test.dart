// Uniformity guard for the glass chrome.
//
// The bottom nav, the contextual band and the + launcher must get their blur
// from the shared glass layer (lib/widgets/glass/), never by building a
// backdrop filter themselves. One place owns the tier rule (Reduce effects,
// high contrast), so a file that blurs on its own would silently ignore it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _guarded = <String>[
  'lib/widgets/premium_bottom_nav.dart',
  'lib/widgets/contextual_nav_band.dart',
  'lib/widgets/home/plus_action_launcher.dart',
];

/// Drops `//` comments so a sentence ABOUT blur does not trip the guard.
String _code(String source) => source
    .split('\n')
    .map((line) {
      final i = line.indexOf('//');
      return i < 0 ? line : line.substring(0, i);
    })
    .join('\n');

void main() {
  for (final path in _guarded) {
    test('$path blurs only through lib/widgets/glass/', () {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path moved; update guard');
      final code = _code(file.readAsStringSync());
      expect(
        code.contains('BackdropFilter'),
        isFalse,
        reason: '$path builds a BackdropFilter itself; use AzGlass* instead',
      );
      expect(
        RegExp(r'ImageFilter\s*\.\s*blur').hasMatch(code),
        isFalse,
        reason: '$path builds an ImageFilter.blur itself; use AzGlass*',
      );
    });
  }

  test('the guard catches a raw blur (self-check)', () {
    const sample =
        'child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 2)), // ok';
    final code = _code(sample);
    expect(code.contains('BackdropFilter'), isTrue);
    expect(RegExp(r'ImageFilter\s*\.\s*blur').hasMatch(code), isTrue);
    expect(_code('// BackdropFilter in a comment').contains('Backdrop'), false);
  });
}
