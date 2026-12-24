// There is one short message at the bottom of the page: azMessage. A SnackBar
// built by hand brings back its own colours, corners and time.

import 'package:flutter_test/flutter_test.dart';

import 'source_scan.dart';

/// Pages that were being changed elsewhere when the rest moved over. Take a
/// file off this list when it moves; do not add one.
const _toDo = <String>{
  'lib/main.dart',
  'lib/marketplace/experiences/restaurant/eat_ordering.dart',
  'lib/marketplace/shop/shop_order_screen.dart',
  'lib/marketplace/shop/shop_shelf_wall_screen.dart',
  'lib/safety/safety_sheets.dart',
  'lib/screens/account_deactivation_screen.dart',
  'lib/screens/change_password_screen.dart',
  'lib/screens/security_settings.dart',
  'lib/screens/settings_screen.dart',
  'lib/screens/storefront_order_history_screen.dart',
  'lib/screens/storefront_screen.dart',
  'lib/screens/support_screen.dart',
  'lib/screens/auth/login_screen.dart',
  'lib/screens/friends/friends_hub_screen.dart',
  'lib/screens/group_chat/group_create_screen.dart',
  'lib/screens/group_chat/group_profile_screen.dart',
  'lib/screens/marketplace/business_book_tab.dart',
  'lib/screens/marketplace/business_dashboard_screen.dart',
  'lib/screens/marketplace/business_profile_screen.dart',
  'lib/screens/marketplace/cart_screen.dart',
  'lib/screens/marketplace/dinein_tab_screen.dart',
  'lib/screens/marketplace/hotel_booking_screen.dart',
  'lib/screens/marketplace/invoice_detail_screen.dart',
  'lib/screens/marketplace/my_transit_trips_screen.dart',
  'lib/screens/marketplace/orders_bookings_hub_screen.dart',
  'lib/screens/marketplace/receipt_screen.dart',
  'lib/screens/marketplace/table_booking_screen.dart',
  'lib/screens/marketplace/transit_seat_selection_screen.dart',
  'lib/screens/settings/storage_screen.dart',
  'lib/storefront/widgets/retail_collection_box_widget.dart',
  'lib/widgets/chat_media_bubble.dart',
  'lib/widgets/premium_message_bubble.dart',
  'lib/widgets/marketplace/business_result_card.dart',
  'lib/widgets/marketplace/category_merchant_card.dart',
  'lib/widgets/marketplace/marketplace_vertical_experience_stage.dart',
  'lib/widgets/marketplace/store_cart_actions.dart',
};

void main() {
  test('a short message is built by azMessage', () {
    final found = <String>[
      for (final c in callsTo(r'(?<![\w.])SnackBar'))
        if (c.path != 'lib/widgets/az_message.dart' && !_toDo.contains(c.path))
          '$c',
    ];
    expect(
      found,
      isEmpty,
      reason:
          "Use showSnackBar(azMessage('Saved', kind: AzMessageKind.done)) "
          'from lib/widgets/az_message.dart.',
    );
  });

  test('the list names only files that still build their own', () {
    final still = {for (final c in callsTo(r'(?<![\w.])SnackBar')) c.path};
    expect(_toDo.where((p) => !still.contains(p)), isEmpty);
  });
}
