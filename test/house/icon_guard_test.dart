// The app draws its icons from one set, Hugeicons: outlined at rest, solid
// when chosen or filled. A Material icon next to them has another weight and
// other corners, so nothing new may use one.

import 'package:flutter_test/flutter_test.dart';

import 'source_scan.dart';

/// Marks that belong to somebody else, or that Hugeicons does not draw.
const _allowed = <String>{'apple', 'g_mobiledata', 'backspace_outlined'};

/// Pages that were being changed elsewhere when the rest moved over. Take a
/// file off this list when it moves; do not add one.
const _toDo = <String>{
  'lib/router/app_router.dart',
  'lib/screens/marketplace/business_dashboard_screen.dart',
  'lib/screens/marketplace/invoice_detail_screen.dart',
  'lib/screens/marketplace/receipt_screen.dart',
  'lib/screens/marketplace/saved_businesses_screen.dart',
  'lib/screens/notification_preferences_screen.dart',
  'lib/screens/security_settings.dart',
  'lib/widgets/marketplace/product_options_sheet.dart',
  'lib/widgets/premium_message_bubble.dart',
  'lib/widgets/stories/viewer/story_group_page.dart',
  'lib/widgets/stories/viewer/story_interaction_bar.dart',
};

void main() {
  test('nothing new uses a Material or Cupertino icon', () {
    final icon = RegExp(r'(?<![\w.])(Icons|CupertinoIcons)\.(\w+)');
    final found = <String>[];
    for (final f in dartFiles()) {
      final path = sourcePath(f);
      if (_toDo.contains(path)) continue;
      final lines = codeOf(f.readAsStringSync()).split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in icon.allMatches(lines[i])) {
          if (m.group(1) == 'Icons' && _allowed.contains(m.group(2))) continue;
          found.add('$path:${i + 1} ${m.group(0)}');
        }
      }
    }
    expect(found, isEmpty, reason: 'Use HugeIconsStroke or HugeIconsSolid.');
  });
}
