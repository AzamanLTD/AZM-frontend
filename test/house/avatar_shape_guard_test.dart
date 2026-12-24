// People, shops and groups are squircles everywhere. A CircleAvatar is always
// a circle, so nothing new may use one: AzSquircle (lib/widgets/az_squircle.dart),
// ChatAvatar or AzamanRoundPicture draw the house shape.

import 'package:flutter_test/flutter_test.dart';

import 'source_scan.dart';

/// Pages that were being changed elsewhere when the rest moved over. Take a
/// file off this list when it moves; do not add one.
const _toDo = <String>{
  'lib/screens/group_chat/group_chat_screen.dart',
  'lib/screens/group_chat/group_profile_screen.dart',
  'lib/screens/marketplace/market_storefront_shell.dart',
  // A round arrow button, not a picture.
  'lib/widgets/marketplace/category_merchant_card.dart',
};

void main() {
  test('nothing new draws a round avatar', () {
    final round = callsTo(
      r'\bCircleAvatar',
    ).where((c) => !_toDo.contains(c.path)).toList();
    expect(round, isEmpty, reason: 'Use AzSquircle or ChatAvatar.');
  });
}
