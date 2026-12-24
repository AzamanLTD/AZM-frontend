// A picture that can be tapped says what it does. An IconButton without a
// tooltip is read aloud as "button" and nothing else.

import 'package:flutter_test/flutter_test.dart';

import 'source_scan.dart';

/// Files whose nameless buttons are allowed, and why.
const _allowed = <String, String>{
  // Named by the Semantics or the Tooltip around the button.
  'lib/demo/demo_fuel_screen.dart': 'named around it',
  'lib/marketplace/experiences/fuel/fuel_station_screen.dart':
      'named around it',
  'lib/marketplace/portholes/fuel_entrance_screen.dart': 'named around it',
  'lib/widgets/home/balance_card_breakdown.dart': 'named around it',
  'lib/widgets/home/balance_card_fx.dart': 'named around it',
  // Still to name: these pages are being changed elsewhere.
  'lib/screens/change_password_screen.dart': 'to do',
  'lib/screens/notification_preferences_screen.dart': 'to do',
  'lib/screens/security_settings.dart': 'to do',
  'lib/screens/support_screen.dart': 'to do',
  'lib/screens/chat/media_viewer_screen.dart': 'to do',
  'lib/screens/group_chat/group_create_screen.dart': 'to do',
  'lib/screens/group_chat/group_list_screen.dart': 'to do',
  'lib/screens/group_chat/group_profile_screen.dart': 'to do',
  'lib/widgets/image_lightbox.dart': 'to do',
  'lib/widgets/settings_drawer.dart': 'to do',
  'lib/widgets/stories/viewer/story_group_page.dart': 'to do',
};

List<SourceCall> _nameless() => [
  for (final c in callsTo(r'\bIconButton(\.filled|\.outlined|\.filledTonal)?'))
    if (!c.arguments.contains('tooltip:') &&
        !c.arguments.contains('semanticLabel:'))
      c,
];

void main() {
  test('every icon button has a name', () {
    expect(
      [
        for (final c in _nameless())
          if (!_allowed.containsKey(c.path)) '$c',
      ],
      isEmpty,
      reason:
          'Give the IconButton a tooltip that says what it does: "Close", '
          '"Save Corner Kitchen". It is spoken aloud and shown on a long press.',
    );
  });

  test('the list names only files that still need it', () {
    final still = {for (final c in _nameless()) c.path};
    expect(_allowed.keys.where((p) => !still.contains(p)), isEmpty);
  });
}
