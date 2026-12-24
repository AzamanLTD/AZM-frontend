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
  'lib/marketplace/experiences/restaurant/eat_ordering.dart',
  'lib/models/business_models.dart',
  'lib/router/app_router.dart',
  'lib/screens/change_password_screen.dart',
  'lib/screens/friends/friends_hub_screen.dart',
  'lib/screens/group_chat/group_chat_screen.dart',
  'lib/screens/group_chat/group_create_screen.dart',
  'lib/screens/group_chat/group_list_screen.dart',
  'lib/screens/group_chat/group_profile_screen.dart',
  'lib/screens/marketplace/business_dashboard_screen.dart',
  'lib/screens/marketplace/business_profile_screen.dart',
  'lib/screens/marketplace/cart_screen.dart',
  'lib/screens/marketplace/dinein_tab_screen.dart',
  'lib/screens/marketplace/hotel_booking_screen.dart',
  'lib/screens/marketplace/invoice_detail_screen.dart',
  'lib/screens/marketplace/market_storefront_shell.dart',
  'lib/screens/marketplace/my_orders_screen.dart',
  'lib/screens/marketplace/my_transit_trips_screen.dart',
  'lib/screens/marketplace/orders_bookings_hub_screen.dart',
  'lib/screens/marketplace/receipt_screen.dart',
  'lib/screens/marketplace/storefront_frame.dart',
  'lib/screens/marketplace/transit_seat_selection_screen.dart',
  'lib/screens/notification_preferences_screen.dart',
  'lib/screens/security_settings.dart',
  'lib/screens/storefront_order_history_screen.dart',
  'lib/screens/storefront_screen.dart',
  'lib/widgets/business_card.dart',
  'lib/widgets/escrow_vault_rail.dart',
  'lib/widgets/marketplace/business_grid_card.dart',
  'lib/widgets/marketplace/business_result_card.dart',
  'lib/widgets/marketplace/follow_onboarding_sheet.dart',
  'lib/widgets/marketplace/marketplace_vertical_experience_stage.dart',
  'lib/widgets/marketplace/nearby_business_row.dart',
  'lib/widgets/marketplace/product_options_sheet.dart',
  'lib/widgets/marketplace/transit_boarding_pass.dart',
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

  test('a page that has moved over leaves the list', () {
    final icon = RegExp(r'(?<![\w.])Icons\.(\w+)');
    for (final f in dartFiles()) {
      final path = sourcePath(f);
      if (!_toDo.contains(path)) continue;
      final left = icon
          .allMatches(codeOf(f.readAsStringSync()))
          .where((m) => !_allowed.contains(m.group(1)));
      expect(left, isNotEmpty, reason: '$path is done: take it off the list.');
    }
  });
}
