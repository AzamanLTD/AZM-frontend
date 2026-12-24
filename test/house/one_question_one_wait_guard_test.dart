// One question box (AzamanConfirmSheet) and one way to wait (AzTurning and
// AzLoadingRows). A box or a spinner made by hand brings back its own colours,
// corners and words.

import 'package:flutter_test/flutter_test.dart';

import 'source_scan.dart';

/// Pages that were being changed elsewhere when the rest moved over. Take a
/// file off this list when it moves; do not add one.
const _spinnersToDo = <String>{
  'lib/marketplace/experiences/hotel/hotel_experience.dart',
  'lib/marketplace/shop/shop_aisles_screen.dart',
  'lib/marketplace/shop/shop_order_screen.dart',
  'lib/marketplace/shop/shop_shelf_wall_screen.dart',
  'lib/photo_studio/product_photos_screen.dart',
  'lib/safety/safety_sheets.dart',
  'lib/screens/account_deactivation_screen.dart',
  'lib/screens/change_password_screen.dart',
  'lib/screens/loyalty_cards_screen.dart',
  'lib/screens/security_settings.dart',
  'lib/screens/storefront_order_history_screen.dart',
  'lib/screens/storefront_screen.dart',
  'lib/screens/story_analytics_screen.dart',
  'lib/screens/trade_accounts_screen.dart',
  'lib/screens/vendor_apply.dart',
  'lib/screens/chat/media_viewer_screen.dart',
  'lib/screens/friends/friends_hub_screen.dart',
  'lib/screens/group_chat/group_chat_screen.dart',
  'lib/screens/group_chat/group_list_screen.dart',
  'lib/screens/group_chat/group_profile_screen.dart',
  'lib/screens/marketplace/business_checkin_screen.dart',
  'lib/screens/marketplace/business_dashboard_screen.dart',
  'lib/screens/marketplace/business_register_screen.dart',
  'lib/screens/marketplace/business_stories_screen.dart',
  'lib/screens/marketplace/cart_screen.dart',
  'lib/screens/marketplace/table_booking_screen.dart',
  'lib/screens/marketplace/transit_seat_selection_screen.dart',
  'lib/screens/presence/nearby_presence_screen.dart',
  'lib/screens/presence/presence_sheet.dart',
  'lib/screens/vault/shared_vault_screen.dart',
  'lib/widgets/chat_interface.dart',
  'lib/widgets/chat_media_bubble.dart',
  'lib/widgets/image_lightbox.dart',
  'lib/widgets/marketplace/business_result_card.dart',
  'lib/widgets/marketplace/follow_onboarding_sheet.dart',
  'lib/widgets/marketplace/nearby_map.dart',
  'lib/widgets/stories/viewer/story_group_page.dart',
  'lib/work/team_chat.dart',
};

/// How many AlertDialogs each file still has. Those left hold a form, a notice
/// or a choice with more than two answers, or are on a page that was being
/// changed elsewhere. The app theme gives them the look of the sheets. A new
/// yes or no question goes through AzamanConfirmSheet, so a count only goes
/// down.
const _boxes = <String, int>{
  'lib/photo_studio/photo_studio_screen.dart': 2,
  'lib/photo_studio/product_photos_screen.dart': 2,
  'lib/screens/account_deactivation_screen.dart': 1,
  'lib/screens/azaman_store_screen.dart': 1,
  'lib/screens/chat_profile_screen.dart': 1,
  'lib/screens/saved_wallets_screen.dart': 1,
  'lib/screens/security_settings.dart': 5,
  'lib/screens/send_money_screen.dart': 1,
  'lib/screens/storefront_order_history_screen.dart': 1,
  'lib/screens/storefront_screen.dart': 1,
  'lib/screens/story_highlights_screen.dart': 1,
  'lib/screens/trade_accounts_screen.dart': 1,
  'lib/screens/upload_proof.dart': 1,
  'lib/screens/vendor_apply.dart': 1,
  'lib/screens/vendor_settings_screen.dart': 1,
  'lib/screens/withdrawal_screen.dart': 1,
  'lib/screens/auth/login_screen.dart': 2,
  'lib/screens/auth/signup_screen.dart': 1,
  'lib/screens/bills/bills_home_screen.dart': 1,
  'lib/screens/bills/bills_saved_accounts_screen.dart': 1,
  'lib/screens/call/call_history_screen.dart': 1,
  'lib/screens/friends/friend_chat_screen.dart': 1,
  'lib/screens/group_chat/group_chat_screen.dart': 1,
  'lib/screens/group_chat/group_profile_screen.dart': 1,
  'lib/screens/marketplace/business_book_tab.dart': 1,
  'lib/screens/marketplace/business_checkin_screen.dart': 1,
  'lib/screens/marketplace/cart_screen.dart': 1,
  'lib/screens/marketplace/dinein_tab_screen.dart': 1,
  'lib/screens/marketplace/orders_bookings_hub_screen.dart': 2,
  'lib/widgets/chat/chat_link_text.dart': 1,
  'lib/widgets/home/balance_card_fx.dart': 1,
  'lib/widgets/marketplace/retail_tray_commit.dart': 1,
  'lib/widgets/marketplace/show_less_confirm_sheet.dart': 1,
  'lib/widgets/marketplace/store_cart_actions.dart': 1,
  'lib/work/fuel/work_fuel_tab.dart': 1,
  'lib/work/ride/repair_journal.dart': 2,
  'lib/work/ride/ride_live_section.dart': 1,
};

void main() {
  test('a spinner without a known progress is the shared one', () {
    final byHand = callsTo(r'\bCircularProgressIndicator(?:\.adaptive)?')
        .where((c) => c.path != 'lib/widgets/az_loading.dart')
        .where((c) => !RegExp(r'\bvalue:').hasMatch(c.arguments))
        .where((c) => !_spinnersToDo.contains(c.path))
        .toList();
    expect(
      byHand,
      isEmpty,
      reason:
          'Use AzLoadingRows for a page or section, AzTurning for a button '
          '(lib/widgets/az_loading.dart).',
    );
  });

  test('no new question boxes', () {
    final found = <String, int>{};
    for (final c in callsTo(r'\bAlertDialog(?:\.adaptive)?')) {
      found.update(c.path, (n) => n + 1, ifAbsent: () => 1);
    }
    final over = {
      for (final e in found.entries)
        if (e.value > (_boxes[e.key] ?? 0)) e.key: e.value,
    };
    expect(over, isEmpty, reason: 'Ask through AzamanConfirmSheet.show.');
  });
}
