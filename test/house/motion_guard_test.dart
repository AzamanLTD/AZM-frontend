// Every endless movement in the app stops when less motion is asked for. The
// loops in the list decide that themselves; every other loop starts through
// `loopInMotion` (lib/theme/az_motion.dart), which decides it for them.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files that call `.repeat(` on their own, and why that is right.
const _ownLoops = <String, String>{
  'lib/theme/az_motion.dart': 'the shared helper itself',
  // Clocks: they redraw a countdown once a second. Nothing travels.
  'lib/widgets/escrow_vault_rail.dart': 'countdown clock',
  'lib/widgets/marketplace/transit_boarding_pass.dart': 'departure clock',
  'lib/widgets/seat_selector/transit_hold_ring.dart': 'seat hold clock',
  // The online dot still breathes; it moves with the avatar change.
  'lib/widgets/chat_avatar.dart': 'to do',
  // Loops that already read the setting or the Full, Lite, Still look.
  'lib/marketplace/experiences/hotel/stay_room_render.dart': 'reads the look',
  'lib/marketplace/experiences/restaurant/eat_renders.dart': 'reads the look',
  'lib/marketplace/portholes/porthole_row.dart': 'reads the look',
  'lib/marketplace/shop/shop_storefront_render.dart': 'reads the look',
  'lib/onboarding_conversation/conversation_animation.dart': 'reads the look',
  'lib/visual/az_render_kit.dart': 'reads the look',
  'lib/widgets/az_drift_mark.dart': 'reads the setting',
  'lib/widgets/card_transfer/compact_card_pair.dart': 'reads the setting',
  'lib/widgets/fx_typing_dots.dart': 'reads the setting',
  'lib/widgets/home/presence_header_button.dart': 'reads the setting',
  'lib/widgets/home/recent_circles.dart': 'reads the look',
  'lib/widgets/home/wallet_modules.dart': 'reads the setting',
  'lib/widgets/money_stage/az_ambient_backdrop.dart': 'reads the setting',
  'lib/widgets/skeleton_loader.dart': 'reads the setting',
  'lib/widgets/susu/susu_wheel.dart': 'reads the setting',
  'lib/widgets/typing_indicator_bubble.dart': 'reads the look',
  'lib/work/work_ui.dart': 'reads the look',
};

String _path(File f) => f.path.replaceAll(r'\', '/');

/// [source] without line comments, so prose about a loop is not a loop.
String _code(String source) => source
    .split('\n')
    .where((line) => !line.trimLeft().startsWith('//'))
    .join('\n');

Iterable<File> _dartFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

void main() {
  test('every endless loop answers to the motion setting', () {
    final loose = <String>[
      for (final f in _dartFiles())
        if (!_ownLoops.containsKey(_path(f)) &&
            _code(f.readAsStringSync()).contains('.repeat('))
          _path(f),
    ];
    expect(
      loose,
      isEmpty,
      reason:
          'Start the loop with controller.loopInMotion(context) from '
          'didChangeDependencies, so it holds still when asked to.',
    );
  });

  test('the list names only files that still loop', () {
    final stale = [
      for (final path in _ownLoops.keys)
        if (!File(path).existsSync() ||
            !_code(File(path).readAsStringSync()).contains('repeat('))
          path,
    ];
    expect(stale, isEmpty);
  });

  test('every shimmer can be switched off', () {
    final loose = <String>[
      for (final f in _dartFiles())
        if (_code(f.readAsStringSync()).contains('Shimmer.fromColors(') &&
            !f.readAsStringSync().contains('AzMotion.of(context).travel'))
          _path(f),
    ];
    expect(loose, isEmpty);
  });
}
