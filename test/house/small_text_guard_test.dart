// Words a reader needs are never set below 11, the smallest size both Apple
// and Google use for text. Anything smaller is a drawing, and is listed here.

import 'package:flutter_test/flutter_test.dart';

import 'source_scan.dart';

const _smallest = 11.0;

/// Files that may set smaller text, and why.
const _allowed = <String, String>{
  'lib/screens/activity/transaction_receipt_screen.dart': 'printed on paper',
  'lib/services/pdf_receipt_service.dart': 'printed on paper',
  'lib/widgets/card_transfer/compact_card_pair.dart':
      'a small picture of the card; its words shrink with it',
  'lib/widgets/notification_bell.dart':
      'the count on the badge, which the bell also says aloud',
  'lib/widgets/seat_selector/seat_canvas_painter.dart':
      'a plan the reader can zoom',
  'lib/widgets/susu/susu_wheel.dart':
      'the seats around the wheel, which say their names aloud',
  // Still to raise: these pages are being changed elsewhere.
  'lib/screens/friends/friends_hub_screen.dart': 'to do',
  'lib/screens/group_chat/group_chat_screen.dart': 'to do',
  'lib/screens/group_chat/group_create_screen.dart': 'to do',
  'lib/screens/group_chat/group_list_screen.dart': 'to do',
  'lib/screens/group_chat/group_profile_screen.dart': 'to do',
  'lib/screens/marketplace/business_dashboard_screen.dart': 'to do',
  'lib/screens/marketplace/my_orders_screen.dart': 'to do',
  'lib/screens/security_settings.dart': 'to do',
  'lib/screens/storefront_screen.dart': 'to do',
  'lib/screens/story_editor_screen.dart': 'to do',
  'lib/widgets/business_card.dart': 'to do',
  'lib/widgets/marketplace/business_grid_card.dart': 'to do',
  'lib/widgets/marketplace/business_result_card.dart': 'to do',
  'lib/widgets/marketplace/nearby_business_row.dart': 'to do',
  'lib/widgets/premium_bottom_nav.dart': 'to do',
  'lib/widgets/premium_message_bubble.dart': 'to do',
  'lib/widgets/stories/viewer/story_group_page.dart': 'to do',
};

final _size = RegExp(r'fontSize:\s*(\d+(?:\.\d+)?)\s*[,)\n]');

Map<String, List<String>> _small() {
  final found = <String, List<String>>{};
  for (final f in dartFiles()) {
    final lines = codeOf(f.readAsStringSync()).split('\n');
    for (var i = 0; i < lines.length; i++) {
      for (final m in _size.allMatches('${lines[i]}\n')) {
        // Sizes of 5 and less are parts of a drawing, not text.
        final size = double.parse(m[1]!);
        if (size > 5 && size < _smallest) {
          (found[sourcePath(f)] ??= []).add('${sourcePath(f)}:${i + 1}');
        }
      }
    }
  }
  return found;
}

void main() {
  test('no words are set below $_smallest', () {
    expect(
      [
        for (final e in _small().entries)
          if (!_allowed.containsKey(e.key)) ...e.value,
      ],
      isEmpty,
      reason: 'Set the text at $_smallest or more.',
    );
  });

  test('the list names only files that still need it', () {
    final still = _small().keys.toSet();
    expect(_allowed.keys.where((p) => !still.contains(p)), isEmpty);
  });
}
