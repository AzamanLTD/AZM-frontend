// Uniformity guard for the glass.
//
// Glass must get its blur from the shared glass layer (lib/widgets/glass/),
// never by building a backdrop filter itself. One place owns the tier rule
// (Reduce effects, high contrast), so a file that blurs on its own would
// silently ignore it.
//
// Two checks:
//   * the guarded files (the nav chrome, and every area already swept) build
//     no blur at all;
//   * every other file in lib/ may only keep the direct uses listed, with a
//     reason, in test/widgets/glass/glass_allow_list.txt. A new direct use
//     anywhere fails; so does an entry that no longer matches the code.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _glassDir = 'lib/widgets/glass/';
const _allowListPath = 'test/widgets/glass/glass_allow_list.txt';

const _guarded = <String>[
  // Nav chrome.
  'lib/widgets/premium_bottom_nav.dart',
  'lib/widgets/contextual_nav_band.dart',
  'lib/widgets/home/plus_action_launcher.dart',
  // Sheets and overlays sweep.
  'lib/widgets/azaman_sheet.dart',
  'lib/widgets/notification_overlay.dart',
  'lib/widgets/ad_detail_flip_card.dart',
  'lib/widgets/home/balance_card_selector.dart',
  // Final sweep: headers, money cards, marketplace, chat, legacy glass.
  'lib/widgets/premium_glass_container.dart',
  'lib/widgets/home/home_persistent_header.dart',
  'lib/widgets/parallax_header_delegate.dart',
  'lib/screens/notification_hub_screen.dart',
  'lib/widgets/vault/vault_progress_card.dart',
  'lib/widgets/smart_route/smart_route_card.dart',
  'lib/screens/azm_auction/azm_auction_screen.dart',
  'lib/widgets/dashboard_balance_card.dart',
  'lib/widgets/chat_plus_menu.dart',
  'lib/screens/group_chat/group_list_screen.dart',
];

final _directUse = RegExp(r'BackdropFilter\s*\(|ImageFilter\s*\.\s*blur\s*\(');

/// Drops `//` comments so a sentence ABOUT blur does not trip the guard.
String _code(String source) => source
    .split('\n')
    .map((line) {
      final i = line.indexOf('//');
      return i < 0 ? line : line.substring(0, i);
    })
    .join('\n');

int _countDirect(String source) => _directUse.allMatches(_code(source)).length;

String _rel(File f) => f.path.replaceAll('\\', '/');

/// path -> allowed count, from the allow-list file.
Map<String, int> _readAllowList() {
  final allowed = <String, int>{};
  for (final raw in File(_allowListPath).readAsLinesSync()) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split('|').map((p) => p.trim()).toList();
    expect(parts.length, 3, reason: 'bad allow-list line: $line');
    expect(parts[2], isNotEmpty, reason: 'allow-list entry needs a reason');
    allowed[parts[0]] = int.parse(parts[1]);
  }
  return allowed;
}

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

  test('no direct blur in lib/ outside the glass layer and allow-list', () {
    final allowed = _readAllowList();
    final found = <String, int>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = _rel(entity);
      if (path.startsWith(_glassDir)) continue;
      final n = _countDirect(entity.readAsStringSync());
      if (n > 0) found[path] = n;
    }

    final problems = <String>[];
    for (final MapEntry(key: path, value: n) in found.entries) {
      final limit = allowed[path];
      if (limit == null) {
        problems.add(
          '$path: $n direct blur use(s), not allow-listed. Use AzGlass* '
          '(lib/widgets/glass/) or add it to $_allowListPath with a reason.',
        );
      } else if (n > limit) {
        problems.add('$path: $n direct blur uses, allow-list says $limit.');
      } else if (n < limit) {
        problems.add(
          '$path: $n direct blur uses, allow-list says $limit. '
          'Lower the entry (or remove it at 0).',
        );
      }
    }
    for (final path in allowed.keys) {
      if (!found.containsKey(path)) {
        problems.add('$path: allow-listed but has no direct blur; remove it.');
      }
    }
    for (final path in _guarded) {
      if (allowed.containsKey(path)) {
        problems.add('$path is guarded; it cannot also be allow-listed.');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('the guard catches a raw blur (self-check)', () {
    const sample =
        'child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 2)), // ok';
    final code = _code(sample);
    expect(code.contains('BackdropFilter'), isTrue);
    expect(RegExp(r'ImageFilter\s*\.\s*blur').hasMatch(code), isTrue);
    expect(_code('// BackdropFilter in a comment').contains('Backdrop'), false);
    expect(_countDirect(sample), 2);
    expect(_countDirect('x = ui.ImageFilter\n    .blur(sigmaX: 1);'), 1);
    expect(_countDirect('// BackdropFilter(child: x)'), 0);
  });
}
