// =============================================================================
// AZAMAN — DEMO SCREEN CATALOG
//
// The list of every screen the app has and how to open each one in demo mode.
// The Developer options "Jump to a screen" reads it, and a test (see
// test/demo/demo_catalog_test.dart) fails when a route in the router has no
// entry here, so a new screen can never ship without a way to see it in demo.
//
// An entry is either:
//   * a ROUTED screen: [pattern] is the route template exactly as the router
//     declares it and [location] is a real address that opens it with seeded
//     data; or
//   * a PUSHED screen (opened from inside another screen, no address): it has a
//     [builder] that makes it with demo arguments.
//
// [files] names the screen source files the entry shows, so a second test can
// check that no `*_screen.dart` file is left without a demo way in.
// =============================================================================

import 'package:flutter/widgets.dart';

import 'package:azaman/demo/demo_catalog_pushed.dart';
import 'package:azaman/demo/demo_extras.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/router/route_registry.dart';

/// What to expect when the entry opens.
enum DemoDepth {
  /// Reads and writes go through the demo server: lists, forms, results and
  /// failures all behave like the real thing.
  live,

  /// Opens with seeded content; actions answer with a plain success. Being
  /// replaced slice by slice with [live].
  seeded,

  /// A boot or system screen that has no data of its own.
  shell,
}

class DemoScreen {
  const DemoScreen({
    required this.id,
    required this.title,
    required this.group,
    this.pattern,
    this.location,
    this.builder,
    this.extra,
    this.files = const <String>[],
    this.depth = DemoDepth.seeded,
    this.hint,
  }) : assert(
         location != null || builder != null,
         'an entry needs a location or a builder',
       );

  final String id;
  final String title;
  final String group;

  /// The router template this entry covers, e.g. `/trade/:tradeId`.
  final String? pattern;

  /// A concrete address that opens it, e.g. `/trade/trade-1`.
  final String? location;

  /// Arguments the route needs that an address cannot carry.
  final Future<Object?> Function()? extra;

  /// For a screen with no address.
  final Widget Function(BuildContext context)? builder;

  /// Source file names (no folders) of the screens this entry shows.
  final List<String> files;
  final DemoDepth depth;

  /// One line: what to try.
  final String? hint;
}

/// Group names, in the order the menu lists them.
abstract final class DemoGroups {
  static const String start = 'Start and sign-in';
  static const String home = 'Home and wallet';
  static const String money = 'Money moves';
  static const String investor = 'Investor showcase';
  static const String launch = 'Launch edition';
  static const String chat = 'Chat and friends';
  static const String eat = 'Eat';
  static const String shop = 'Shop';
  static const String stay = 'Stay';
  static const String ride = 'Ride';
  static const String fuel = 'Fuel';
  static const String market = 'Marketplace';
  static const String orders = 'Orders and bookings';
  static const String rewards = 'Rewards and loyalty';
  static const String stories = 'Stories';
  static const String savings = 'Savings and Susu';
  static const String business = 'Business tools';
  static const String worker = 'Work mode';
  static const String account = 'Account and settings';

  static const List<String> order = [
    start,
    home,
    money,
    investor,
    launch,
    chat,
    eat,
    shop,
    stay,
    ride,
    fuel,
    market,
    orders,
    rewards,
    stories,
    savings,
    business,
    worker,
    account,
  ];
}

DemoScreen _r(
  String id,
  String title,
  String group,
  String pattern,
  String location, {
  List<String> files = const <String>[],
  DemoDepth depth = DemoDepth.seeded,
  String? hint,
  Future<Object?> Function()? extra,
}) => DemoScreen(
  id: id,
  title: title,
  group: group,
  pattern: pattern,
  location: location,
  extra: extra,
  files: files,
  depth: depth,
  hint: hint,
);

/// Every routed screen first; pushed screens are added by their own slices.
final List<DemoScreen> demoCatalog = <DemoScreen>[
  ..._routedCatalog,
  ...demoPushedCatalog,
];

final List<DemoScreen> _routedCatalog = <DemoScreen>[
  // ── Start and sign-in ────────────────────────────────────────────────────
  _r(
    'splash',
    'Splash',
    DemoGroups.start,
    '/',
    '/',
    files: ['splash_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'intro',
    'Intro tour',
    DemoGroups.start,
    AzRoutes.intro,
    AzRoutes.intro,
    files: ['app_intro_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'login',
    'Sign in',
    DemoGroups.start,
    AzRoutes.login,
    AzRoutes.login,
    files: [
      'login_screen.dart',
      'signup_screen.dart',
      'connect_account_sheet.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'reset-password',
    'Reset password',
    DemoGroups.start,
    AzRoutes.resetPassword,
    AzRoutes.resetPassword,
    files: ['reset_password_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'reset-pin',
    'Reset PIN',
    DemoGroups.start,
    AzRoutes.resetPin,
    AzRoutes.resetPin,
    files: ['reset_pin_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'onboarding',
    'Onboarding',
    DemoGroups.start,
    AzRoutes.onboarding,
    AzRoutes.onboarding,
    files: ['onboarding_screen.dart'],
  ),
  _r(
    'verify-phone',
    'Verify phone',
    DemoGroups.start,
    AzRoutes.verifyPhone,
    AzRoutes.verifyPhone,
    files: ['phone_verification_screen.dart'],
  ),
  _r(
    'force-update',
    'Update required',
    DemoGroups.start,
    AzRoutes.forceUpdate,
    AzRoutes.forceUpdate,
    files: ['force_update_screen.dart'],
    depth: DemoDepth.shell,
  ),

  // ── Home and wallet ──────────────────────────────────────────────────────
  _r(
    'shell',
    'Home, Chat and Marketplace tabs',
    DemoGroups.home,
    AzRoutes.shell,
    AzRoutes.shell,
    files: ['home_screen.dart'],
  ),
  _r(
    'notifications',
    'Notifications',
    DemoGroups.home,
    AzRoutes.notifications,
    AzRoutes.notifications,
    files: ['notification_hub_screen.dart'],
  ),
  _r(
    'transactions',
    'Transaction history',
    DemoGroups.home,
    AzRoutes.transactions,
    AzRoutes.transactions,
    files: [
      'transaction_history_screen.dart',
      'transaction_receipt_screen.dart',
    ],
  ),
  _r(
    'account-activity',
    'Account activity',
    DemoGroups.home,
    AzRoutes.accountActivity,
    AzRoutes.accountActivity,
    files: ['account_activity_screen.dart'],
  ),
  _r(
    'spending-insights',
    'Spending insights',
    DemoGroups.home,
    AzRoutes.spendingInsights,
    AzRoutes.spendingInsights,
    files: ['spending_insights_screen.dart'],
  ),
  _r(
    'search',
    'Search everything',
    DemoGroups.home,
    AzRoutes.universalSearch,
    AzRoutes.universalSearch,
    files: ['universal_search_screen.dart'],
  ),
  _r(
    'nearby',
    'Nearby',
    DemoGroups.home,
    AzRoutes.nearby,
    AzRoutes.nearby,
    files: ['nearby_presence_screen.dart'],
  ),
  _r(
    'nearby-preferences',
    'Nearby preferences',
    DemoGroups.home,
    AzRoutes.nearbyPreferences,
    AzRoutes.nearbyPreferences,
    files: ['nearby_preferences_screen.dart'],
  ),

  // ── Investor showcase: every finance screen, always visible ─────────────
  _r(
    'inv-send',
    'Send',
    DemoGroups.investor,
    '/send',
    '/send',
    files: ['send_money_screen.dart'],
  ),
  _r(
    'inv-receive',
    'Receive',
    DemoGroups.investor,
    AzRoutes.receive,
    AzRoutes.receive,
    files: ['receive_screen.dart'],
  ),
  _r(
    'inv-request',
    'Request money',
    DemoGroups.investor,
    AzRoutes.paymentRequests,
    AzRoutes.paymentRequests,
    files: ['payment_requests_screen.dart'],
  ),
  _r(
    'inv-pay',
    'Pay a request',
    DemoGroups.investor,
    '/request/:token',
    '/request/demo-request-1',
    files: ['payment_request_landing_screen.dart'],
  ),
  _r(
    'inv-deposit',
    'Add money',
    DemoGroups.investor,
    '/deposit',
    '/deposit',
    files: ['deposit_screen.dart'],
  ),
  _r(
    'inv-withdraw',
    'Withdraw',
    DemoGroups.investor,
    '/withdraw',
    '/withdraw',
    files: ['withdrawal_screen.dart'],
  ),
  _r(
    'inv-convert',
    'Convert',
    DemoGroups.investor,
    '/convert',
    '/convert',
    files: ['convert_screen.dart'],
  ),
  _r(
    'inv-bills',
    'Bills',
    DemoGroups.investor,
    AzRoutes.bills,
    AzRoutes.bills,
    files: ['bills_home_screen.dart'],
  ),
  _r(
    'inv-susu',
    'Susu',
    DemoGroups.investor,
    AzRoutes.susuHub,
    AzRoutes.susuHub,
    files: ['susu_hub_screen.dart'],
  ),
  _r(
    'inv-wallet',
    'Wallet and transactions',
    DemoGroups.investor,
    '/transactions',
    '/transactions',
    files: ['transaction_history_screen.dart'],
  ),
  _r(
    'inv-chat-cards',
    'Finance cards in chat',
    DemoGroups.investor,
    AzRoutes.friends,
    AzRoutes.friends,
    files: ['friends_hub_screen.dart'],
    hint:
        'Open a chat with money moments to see send, request and receipt cards.',
  ),

  // ── Money moves ──────────────────────────────────────────────────────────
  _r(
    'send',
    'Send money',
    DemoGroups.money,
    '/send',
    '/send',
    files: ['send_money_screen.dart'],
  ),
  _r(
    'deposit',
    'Add money',
    DemoGroups.money,
    '/deposit',
    '/deposit',
    files: ['deposit_screen.dart'],
  ),
  _r(
    'withdraw',
    'Withdraw',
    DemoGroups.money,
    '/withdraw',
    '/withdraw',
    files: ['withdrawal_screen.dart'],
  ),
  _r(
    'convert',
    'Convert',
    DemoGroups.money,
    '/convert',
    '/convert',
    files: ['convert_screen.dart'],
  ),
  _r(
    'receive',
    'Receive',
    DemoGroups.money,
    AzRoutes.receive,
    AzRoutes.receive,
    files: ['receive_screen.dart'],
  ),
  _r(
    'card-transfer',
    'Balance and card transfer',
    DemoGroups.money,
    AzRoutes.cardTransfer,
    AzRoutes.cardTransfer,
    files: ['card_transfer_screen.dart'],
  ),
  _r(
    'payment-requests',
    'Payment requests',
    DemoGroups.money,
    AzRoutes.paymentRequests,
    AzRoutes.paymentRequests,
    files: ['payment_requests_screen.dart'],
    depth: DemoDepth.live,
    hint: 'Decline or cancel a request; the list changes after the answer.',
  ),
  _r(
    'payment-request-link',
    'Pay a request link',
    DemoGroups.money,
    '/request/:token',
    '/request/demo-request-1',
    files: ['payment_request_landing_screen.dart'],
    depth: DemoDepth.live,
  ),
  _r(
    'bills',
    'Bills',
    DemoGroups.money,
    AzRoutes.bills,
    AzRoutes.bills,
    files: ['bills_home_screen.dart', 'bills_saved_accounts_screen.dart'],
  ),
  _r(
    'bills-add',
    'Bills: add an account',
    DemoGroups.money,
    AzRoutes.billsAddPath,
    AzRoutes.billsAddPath,
    files: ['bills_add_account_screen.dart'],
  ),
  _r(
    'bills-pay',
    'Bills: pay',
    DemoGroups.money,
    '/bills/pay/:accountId',
    '/bills/pay/acct-1',
    files: ['bills_pay_screen.dart'],
  ),
  _r(
    'bills-request',
    'Bills: ask someone to pay',
    DemoGroups.money,
    AzRoutes.billsRequestPath,
    AzRoutes.billsRequestPath,
    files: ['bills_request_screen.dart'],
  ),
  _r(
    'bills-request-detail',
    'Bills: a request',
    DemoGroups.money,
    '/bills/request/:requestId',
    '/bills/request/req-1',
  ),

  // ── Launch edition ───────────────────────────────────────────────────────
  for (final f in LaunchFeature.values)
    _r(
      'coming-soon-${f.id}',
      'Early access: ${f.title}',
      DemoGroups.launch,
      '/coming-soon/:feature',
      AzRoutes.comingSoon(f.id),
      files: const ['coming_soon_screen.dart'],
      depth: DemoDepth.live,
      hint: "Tap Notify me: Saving, then You're on the list",
    ),

  // ── Chat and friends ─────────────────────────────────────────────────────
  _r(
    'friends',
    'Friends and chats',
    DemoGroups.chat,
    AzRoutes.friends,
    AzRoutes.friends,
    files: ['friends_hub_screen.dart', 'external_payments_screen.dart'],
    hint: 'Open a friend and select Send to record an external payment.',
  ),
  _r(
    'messages',
    'Messages',
    DemoGroups.chat,
    AzRoutes.messages,
    AzRoutes.messages,
  ),
  _r(
    'message-search',
    'Search a chat',
    DemoGroups.chat,
    '/chat/:conversationId/search',
    '/chat/101/search',
    files: ['message_search_screen.dart'],
  ),
  _r(
    'contacts',
    'Contacts',
    DemoGroups.chat,
    AzRoutes.contacts,
    AzRoutes.contacts,
    files: ['contacts_screen.dart'],
  ),
  _r(
    'referral',
    'Invite friends',
    DemoGroups.chat,
    AzRoutes.referral,
    AzRoutes.referral,
    files: ['referral_screen.dart'],
  ),

  // ── Marketplace ──────────────────────────────────────────────────────────
  _r(
    'market-home',
    'Marketplace home',
    DemoGroups.market,
    AzRoutes.businessMarketHome,
    AzRoutes.businessMarketHome,
    files: ['marketplace_home_screen.dart'],
  ),
  _r(
    'market-mix',
    'Marketplace mix feed',
    DemoGroups.market,
    AzRoutes.businessMarketMix,
    AzRoutes.businessMarketMix,
    files: ['marketplace_mix_screen.dart'],
  ),
  _r(
    'business-search',
    'Business search',
    DemoGroups.market,
    AzRoutes.businessSearch,
    AzRoutes.businessSearch,
    files: ['business_search_screen.dart'],
  ),
  _r(
    'saved-businesses',
    'Saved businesses',
    DemoGroups.market,
    AzRoutes.savedBusinesses,
    AzRoutes.savedBusinesses,
    files: ['saved_businesses_screen.dart'],
  ),
  _r(
    'cart',
    'Cart and checkout',
    DemoGroups.market,
    AzRoutes.cart,
    AzRoutes.cart,
    files: ['cart_screen.dart'],
  ),
  _r(
    'business-profile',
    'A business profile',
    DemoGroups.market,
    '/business/:bizId',
    '/business/BIZ-REST-001',
    files: ['business_profile_screen.dart'],
  ),
  _r(
    'business-products',
    'A business: products',
    DemoGroups.market,
    '/business/:bizId/products',
    '/business/BIZ-RETAIL-001/products',
    files: ['business_products_screen.dart', 'product_question_screen.dart'],
    hint: 'Open a product and ask the shop a question.',
  ),
  _r(
    'business-stories',
    'A business: stories',
    DemoGroups.stories,
    '/business-market/:bizId/stories',
    '/business-market/BIZ-REST-001/stories',
    files: ['business_stories_screen.dart'],
  ),
  _r(
    'storefront',
    'A storefront',
    DemoGroups.market,
    '/storefront/:businessProfileId',
    "/storefront/biz-1?name=Chef%20Abby%27s",
    files: ['storefront_screen.dart'],
  ),
  _r(
    'storefront-discovery',
    'Discover storefronts',
    DemoGroups.market,
    AzRoutes.storefrontDiscovery,
    AzRoutes.storefrontDiscovery,
    files: ['storefront_discovery_screen.dart'],
  ),
  _r(
    'storefront-staking',
    'Storefront staking',
    DemoGroups.market,
    AzRoutes.storefrontStaking,
    AzRoutes.storefrontStaking,
    files: ['storefront_staking_screen.dart'],
  ),
  _r(
    'dispute',
    'A dispute',
    DemoGroups.market,
    '/dispute/:disputeId',
    '/dispute/dispute-1',
  ),
  _r(
    'auction',
    'AZM auction',
    DemoGroups.market,
    AzRoutes.azmAuction,
    AzRoutes.azmAuction,
    files: ['azm_auction_screen.dart'],
  ),

  // ── Shared links ─────────────────────────────────────────────────────────
  _r(
    'link-person',
    'A shared Azaman ID',
    DemoGroups.chat,
    '/id/:number',
    '/id/AZM-000234567',
    files: ['shared_link_screen.dart'],
  ),
  _r(
    'link-username',
    'A scanned username code',
    DemoGroups.chat,
    '/user/:username',
    '/user/Bella',
    files: ['shared_link_screen.dart'],
  ),
  _r(
    'link-table',
    'Eat: a scanned table code',
    DemoGroups.eat,
    '/t/:token',
    '/t/demo-table-code-0001',
    files: ['shared_link_screen.dart'],
    hint: 'The demo has no table behind this code, so opening it is refused.',
  ),
  _r(
    'link-table-app',
    'Eat: a table code from the app',
    DemoGroups.eat,
    '/table/:token',
    '/table/demo-table-code-0001',
    files: ['shared_link_screen.dart'],
    hint: 'The demo has no table behind this code, so opening it is refused.',
  ),

  // ── Eat, Stay and Ride entrances ─────────────────────────────────────────
  _r(
    'dine-in-tab',
    'Eat: a table tab',
    DemoGroups.eat,
    '/business-market/dine-in/:tabId',
    '/business-market/dine-in/tab-demo-001',
    files: ['dinein_tab_screen.dart'],
    hint:
        'Split the bill, pay your part, ask a friend. Bella pays, Ibrah declines.',
  ),
  _r(
    'hotel-booking',
    'Stay: book a room',
    DemoGroups.stay,
    '/business-market/:bizId/hotel-booking',
    '/business-market/BIZ-HOTEL-001/hotel-booking',
    files: ['hotel_booking_screen.dart'],
  ),
  _r(
    'your-stay',
    'Stay: your stay',
    DemoGroups.stay,
    '/stays/:reservationId',
    '/stays/AZM-RES-001',
  ),
  _r(
    'checkin-qr',
    'Stay: check-in code',
    DemoGroups.stay,
    '/marketplace/booking/checkin-qr/:reservationId',
    '/marketplace/booking/checkin-qr/AZM-RES-001',
    files: ['checkin_qr_screen.dart'],
  ),
  _r(
    'front-desk-checkin',
    'Stay: front desk check-in',
    DemoGroups.stay,
    '/marketplace/business/checkin',
    '/marketplace/business/checkin',
    files: ['business_checkin_screen.dart'],
  ),
  _r(
    'ride-search',
    'Ride: departure board',
    DemoGroups.ride,
    '/marketplace/transit',
    '/marketplace/transit',
    files: ['ride_search_screen.dart'],
  ),
  _r(
    'ride-operator',
    "Ride: one operator's trips",
    DemoGroups.ride,
    '/business-market/:bizId/transit',
    '/business-market/BIZ-TRANS-001/transit',
  ),
  _r(
    'ride-shared',
    'Shared departure',
    DemoGroups.ride,
    '/ride/:tripId',
    '/ride/trip-001',
  ),
  _r(
    'ride-seats',
    'Ride: choose seats',
    DemoGroups.ride,
    '/marketplace/transit/:tripId/seats',
    '/marketplace/transit/trip-001/seats',
    files: ['transit_seat_selection_screen.dart'],
  ),
  _r(
    'ride-my-trips',
    'Ride: my trips',
    DemoGroups.ride,
    '/marketplace/transit/my-trips',
    '/marketplace/transit/my-trips',
    files: ['my_transit_trips_screen.dart', 'give_up_seat_screen.dart'],
  ),
  _r(
    'ride-boarding',
    'Ride: boarding pass',
    DemoGroups.ride,
    '/marketplace/transit/boarding/:bookingId',
    '/marketplace/transit/boarding/AZM-BOOK-10000001',
    files: ['transit_boarding_qr_screen.dart'],
  ),
  _r(
    'ride-crew',
    'Ride: crew and trips (operator)',
    DemoGroups.ride,
    '/marketplace/business/trips',
    '/marketplace/business/trips',
    files: ['ride_crew_screen.dart'],
  ),

  // ── Orders and bookings ──────────────────────────────────────────────────
  _r(
    'orders-bookings',
    'Orders and bookings',
    DemoGroups.orders,
    AzRoutes.ordersBookings,
    AzRoutes.ordersBookings,
    files: ['orders_bookings_hub_screen.dart'],
  ),
  _r(
    'my-orders',
    'My orders',
    DemoGroups.orders,
    AzRoutes.storefrontOrderHistory,
    AzRoutes.storefrontOrderHistory,
    files: ['storefront_order_history_screen.dart'],
  ),
  _r(
    'market-orders',
    'Marketplace orders',
    DemoGroups.orders,
    AzRoutes.businessMarketOrders,
    AzRoutes.businessMarketOrders,
    files: ['my_orders_screen.dart'],
  ),
  _r(
    'market-invoices',
    'Invoices',
    DemoGroups.orders,
    AzRoutes.businessMarketInvoices,
    AzRoutes.businessMarketInvoices,
    files: ['my_invoices_screen.dart'],
  ),
  _r(
    'invoice',
    'An invoice',
    DemoGroups.orders,
    '/business-market/invoices/:invoiceId',
    '/business-market/invoices/inv-restaurant-001',
    files: ['invoice_detail_screen.dart'],
  ),
  _r(
    'shopping-code',
    'My shopping code at a till',
    DemoGroups.orders,
    '/shopping-code',
    '/shopping-code',
    files: ['till_phone_page.dart'],
  ),
  _r(
    'till-basket',
    'A basket while it is rung up',
    DemoGroups.orders,
    '/till-basket/:basketId',
    '/till-basket/demo-basket-1',
    files: ['till_phone_page.dart'],
  ),
  _r(
    'till-receipt',
    'A receipt from a till',
    DemoGroups.orders,
    '/till-receipt/:orderId',
    '/till-receipt/demo-sale-0',
    files: ['till_phone_page.dart'],
  ),
  _r(
    'till-receipt-link',
    'A receipt behind a scanned code',
    DemoGroups.orders,
    '/r/:token',
    '/r/demo',
    files: ['till_phone_page.dart'],
  ),
  _r(
    'pay-outside',
    'Pay a shop outside Azaman',
    DemoGroups.orders,
    '/pay-outside/:kind/:id',
    '/pay-outside/invoice/inv-restaurant-001',
    files: ['outside_payment_flow.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'order-tracking',
    'Track an order',
    DemoGroups.orders,
    '/orders/:orderId/tracking',
    '/orders/ord-1001/tracking?orderRef=AZM-1001',
    files: ['order_tracking_screen.dart'],
  ),

  // ── Rewards and loyalty ──────────────────────────────────────────────────
  _r(
    'loyalty-cards',
    'Loyalty cards',
    DemoGroups.rewards,
    AzRoutes.loyaltyCards,
    AzRoutes.loyaltyCards,
    files: ['loyalty_cards_screen.dart'],
  ),
  _r(
    'wallet-pass',
    'Wallet pass',
    DemoGroups.rewards,
    '/wallet-pass/:passType/:itemId',
    '/wallet-pass/loyalty/card-1?title=Chef%20Abby%27s',
    files: ['wallet_pass_screen.dart'],
  ),

  // ── Stories ──────────────────────────────────────────────────────────────
  _r(
    'close-friends',
    'Close friends',
    DemoGroups.stories,
    AzRoutes.closeFriends,
    AzRoutes.closeFriends,
    files: ['close_friends_screen.dart'],
  ),
  _r(
    'story-camera',
    'Story camera',
    DemoGroups.stories,
    AzRoutes.storyCamera,
    AzRoutes.storyCamera,
    files: ['story_camera_screen.dart'],
  ),
  _r(
    'story-editor',
    'Story editor (sample photo)',
    DemoGroups.stories,
    '/story-editor',
    '/story-editor',
    files: ['story_editor_screen.dart'],
    extra: storyEditorExtra,
  ),
  _r(
    'story-create',
    'Create a story',
    DemoGroups.stories,
    AzRoutes.storyCreation,
    AzRoutes.storyCreation,
    files: ['story_creation_screen.dart'],
  ),
  _r(
    'story-analytics',
    'Story analytics',
    DemoGroups.stories,
    '/story-analytics/:businessId',
    '/story-analytics/BIZ-REST-001?name=Chef%20Abby%27s',
    files: ['story_analytics_screen.dart'],
  ),

  // ── Savings and Susu ─────────────────────────────────────────────────────
  _r(
    'savings',
    'Savings',
    DemoGroups.savings,
    AzRoutes.savings,
    AzRoutes.savings,
    files: ['savings_screen.dart'],
  ),
  _r(
    'round-up',
    'Round-up savings',
    DemoGroups.savings,
    AzRoutes.roundUpSavings,
    AzRoutes.roundUpSavings,
    files: ['round_up_settings_screen.dart'],
  ),
  _r(
    'vault-yield',
    'Vault yield',
    DemoGroups.savings,
    '/vault/:vaultId/yield',
    '/vault/v-1/yield',
    files: ['vault_yield_screen.dart'],
  ),
  _r(
    'susu',
    'Susu hub',
    DemoGroups.savings,
    AzRoutes.susuHub,
    AzRoutes.susuHub,
    files: ['susu_hub_screen.dart'],
    depth: DemoDepth.live,
    hint: 'Start a group; it turns active only once everyone has answered.',
  ),
  _r(
    'susu-detail',
    'A Susu group',
    DemoGroups.savings,
    '/susu/:id',
    '/susu/susu-1',
    files: ['susu_dashboard_screen.dart'],
    depth: DemoDepth.live,
  ),
  _r(
    'susu-contract',
    'A Susu contract',
    DemoGroups.savings,
    '/susu/:id/contract',
    '/susu/susu-1/contract',
    files: ['liability_acceptance_screen.dart'],
    depth: DemoDepth.live,
    hint: 'Agree to the contract; the group can then start.',
  ),
  _r(
    'susu-invite',
    'Susu invite link',
    DemoGroups.savings,
    '/susu/invite/:token',
    '/susu/invite/demo-invite-1',
    files: ['invite_landing_screen.dart'],
    depth: DemoDepth.live,
    hint: 'Join from the link; then agree to the contract.',
  ),
  _r(
    'susu-positions',
    'Susu: pick a position',
    DemoGroups.savings,
    AzRoutes.susuPositionPicker,
    AzRoutes.susuPositionPicker,
    files: ['susu_position_picker_screen.dart'],
  ),
  _r(
    'susu-completion',
    'Susu: payout complete',
    DemoGroups.savings,
    AzRoutes.susuCompletion,
    AzRoutes.susuCompletion,
    files: ['susu_completion_screen.dart'],
  ),
  _r(
    'proof-of-residency',
    'Proof of residency',
    DemoGroups.savings,
    AzRoutes.proofOfResidency,
    AzRoutes.proofOfResidency,
    files: ['proof_of_residency_screen.dart'],
  ),

  // ── Business tools ───────────────────────────────────────────────────────
  _r(
    'business-register',
    'Open a business',
    DemoGroups.business,
    AzRoutes.businessRegister,
    AzRoutes.businessRegister,
    files: ['business_register_screen.dart'],
  ),
  _r(
    'business-dashboard',
    'Business dashboard',
    DemoGroups.business,
    AzRoutes.businessMarketDashboard,
    AzRoutes.businessMarketDashboard,
    files: ['business_dashboard_screen.dart'],
  ),
  _r(
    'business-notifications',
    'Business notifications',
    DemoGroups.business,
    AzRoutes.businessNotifications,
    AzRoutes.businessNotifications,
    files: ['business_notifications_screen.dart'],
  ),
  _r(
    'payments-to-check',
    'Payments to check',
    DemoGroups.business,
    '/payments-to-check',
    '/payments-to-check?business=biz-restaurant-001',
    files: ['shop_payments_page.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-people',
    'People of a business',
    DemoGroups.business,
    '/business-people',
    '/business-people?business=biz-restaurant-001',
    files: ['people_screen.dart', 'person_screen.dart', 'rights_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-shifts',
    'Shifts of a business',
    DemoGroups.business,
    '/business-shifts',
    '/business-shifts?business=biz-restaurant-001',
    files: ['shifts_screen.dart', 'shift_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-sales',
    'Sales of a business',
    DemoGroups.business,
    '/business-sales',
    '/business-sales?business=biz-restaurant-001',
    files: ['sales_screen.dart', 'dishes_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-money',
    'Money of a business',
    DemoGroups.business,
    '/business-money',
    '/business-money?business=biz-restaurant-001',
    files: ['money_screen.dart', 'expense_steps.dart', 'expense_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-wages',
    'Wages of a business',
    DemoGroups.business,
    '/business-wages',
    '/business-wages?business=biz-restaurant-001',
    files: ['wages_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-guests',
    'Guest book of a restaurant',
    DemoGroups.business,
    '/business-guests',
    '/business-guests?business=biz-restaurant-001',
    files: ['guests_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-visitors',
    "Visitors of a business's page",
    DemoGroups.business,
    '/business-visitors',
    '/business-visitors?business=biz-restaurant-001',
    files: ['visitors_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-fuel',
    'Fuel and prices of a station',
    DemoGroups.business,
    '/business-fuel',
    '/business-fuel?business=biz-fuel-001',
    files: ['fuel_board_screen.dart', 'fuel_steps.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-delivery',
    'Shop pickup and delivery settings',
    DemoGroups.business,
    '/business-delivery',
    '/business-delivery?business=biz-shop-001',
    files: ['delivery_settings.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-stock',
    'Stock of a shop',
    DemoGroups.business,
    '/business-stock',
    '/business-stock?business=biz-shop-001',
    files: [
      'stock_screen.dart',
      'order_steps.dart',
      'order_screen.dart',
      'suppliers_screen.dart',
      'count_screen.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-invoices',
    'Invoices of a business',
    DemoGroups.business,
    '/business-invoices',
    '/business-invoices?business=biz-restaurant-001',
    files: [
      'invoices_screen.dart',
      'invoice_steps.dart',
      'invoice_screen.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-chats',
    'Customer chats of a business',
    DemoGroups.business,
    '/business-chats',
    '/business-chats?business=biz-restaurant-001',
    files: ['customer_chats_screen.dart', 'customer_chat_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-vehicles',
    'Vehicles of a business',
    DemoGroups.business,
    '/business-vehicles',
    '/business-vehicles?business=biz-transit-001',
    files: [
      'fleet_screen.dart',
      'vehicle_screen.dart',
      'seat_plan_screen.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-trips',
    'Trips of a transport business',
    DemoGroups.business,
    '/business-trips',
    '/business-trips?business=biz-transit-001',
    files: [
      'trips_screen.dart',
      'trip_screen.dart',
      'routes_screen.dart',
      'unpaid_seats_screen.dart',
      'passengers_screen.dart',
      'counter_screen.dart',
      'parcels_screen.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-rooms',
    'Rooms and prices of a hotel',
    DemoGroups.business,
    '/business-rooms',
    '/business-rooms?business=biz-hotel-001',
    files: ['rooms_screen.dart', 'room_screen.dart', 'prices_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-request',
    'A guest’s request to answer',
    DemoGroups.business,
    '/business-request',
    '/business-request?business=biz-hotel-001&request=res-demo-ask-1',
    files: ['request_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-goods',
    'Products or menu of a business',
    DemoGroups.business,
    '/business-goods',
    '/business-goods?business=biz-restaurant-001',
    files: ['goods_screen.dart', 'good_screen.dart', 'choices_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-service',
    'Tables and kitchen of a restaurant',
    DemoGroups.business,
    '/business-service',
    '/business-service?business=biz-restaurant-001',
    files: ['service_screen.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-orders',
    'Store orders of a business',
    DemoGroups.business,
    '/business-orders',
    '/business-orders?business=biz-restaurant-001',
    files: [
      'orders_page.dart',
      'order_screen.dart',
      'branch_page.dart',
      'cancel_steps.dart',
      'problem_steps.dart',
      'till_sales.dart',
      'good_choice.dart',
      'pick_good.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-news',
    'News to followers',
    DemoGroups.business,
    '/business-news',
    '/business-news?business=biz-restaurant-001',
    files: ['news_screen.dart', 'news_step.dart', 'day_step.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-page',
    'How a business page looks',
    DemoGroups.business,
    '/business-page',
    '/business-page?business=biz-restaurant-001',
    files: ['page_screen.dart', 'page_steps.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-reviews',
    'Reviews of a business',
    DemoGroups.business,
    '/business-reviews',
    '/business-reviews?business=biz-restaurant-001',
    files: ['reviews_screen.dart', 'review_steps.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'business-place',
    'The place of a business',
    DemoGroups.business,
    '/business-place',
    '/business-place?business=biz-restaurant-001',
    files: [
      'place_screen.dart',
      'branch_screen.dart',
      'hours_screen.dart',
      'tables_screen.dart',
      'papers_screen.dart',
    ],
    depth: DemoDepth.shell,
  ),
  _r(
    'payment-to-check',
    'One payment to check',
    DemoGroups.business,
    '/payments-to-check/:kind/:id',
    '/payments-to-check/invoice/inv-restaurant-001',
    files: ['shop_payments_page.dart'],
    depth: DemoDepth.shell,
  ),
  _r(
    'presence-verify',
    'Presence check (staff)',
    DemoGroups.business,
    '/presence/verify',
    '/presence/verify?locationId=LOC-DEMO-1',
    files: ['worker_presence_test_screen.dart'],
  ),

  // ── Work mode ────────────────────────────────────────────────────────────
  _r(
    'worker-hub',
    'Work mode',
    DemoGroups.worker,
    AzRoutes.workerHub,
    AzRoutes.workerHub,
    files: [
      'worker_hub_screen.dart',
      'work_shell_screen.dart',
      'work_clock_screen.dart',
    ],
  ),
  _r(
    'worker-shifts',
    'Shifts',
    DemoGroups.worker,
    AzRoutes.workerShifts,
    AzRoutes.workerShifts,
    files: ['worker_shifts_screen.dart'],
  ),
  _r(
    'worker-payroll',
    'Payroll',
    DemoGroups.worker,
    AzRoutes.workerPayroll,
    AzRoutes.workerPayroll,
    files: ['worker_payroll_screen.dart'],
  ),
  _r(
    'worker-team',
    'Team',
    DemoGroups.worker,
    AzRoutes.workerTeam,
    AzRoutes.workerTeam,
    files: ['worker_team_screen.dart'],
  ),
  _r(
    'worker-time-off',
    'Time off',
    DemoGroups.worker,
    AzRoutes.workerTimeOff,
    AzRoutes.workerTimeOff,
    files: ['worker_time_off_screen.dart'],
  ),
  _r(
    'worker-feedback',
    'Feedback',
    DemoGroups.worker,
    AzRoutes.workerFeedback,
    AzRoutes.workerFeedback,
    files: ['worker_feedback_screen.dart'],
  ),
  _r(
    'worker-ewa',
    'Earned wage access',
    DemoGroups.worker,
    AzRoutes.workerEwa,
    AzRoutes.workerEwa,
    files: ['worker_ewa_screen.dart'],
  ),
  _r(
    'worker-swaps',
    'Shift swaps',
    DemoGroups.worker,
    AzRoutes.workerSwaps,
    AzRoutes.workerSwaps,
    files: ['worker_swaps_screen.dart'],
  ),

  // ── Account and settings ─────────────────────────────────────────────────
  _r(
    'settings',
    'Settings',
    DemoGroups.account,
    AzRoutes.settings,
    AzRoutes.settings,
    files: ['settings_screen.dart'],
  ),
  _r(
    'my-profile',
    'My profile',
    DemoGroups.account,
    AzRoutes.profile,
    AzRoutes.profile,
    files: ['profile_screen.dart'],
  ),
  _r(
    'profile-edit',
    'Edit profile (same screen)',
    DemoGroups.account,
    AzRoutes.profileEdit,
    AzRoutes.profileEdit,
    files: ['profile_screen.dart'],
  ),
  _r(
    'notification-preferences',
    'Notifications in Settings',
    DemoGroups.account,
    AzRoutes.notificationPreferences,
    AzRoutes.notificationPreferences,
    files: ['notifications_screen.dart'],
  ),
  _r(
    'account-delete',
    'Close my account',
    DemoGroups.account,
    AzRoutes.accountDelete,
    AzRoutes.accountDelete,
    files: ['account_deactivation_screen.dart'],
  ),
  _r(
    'support-messages',
    'Your messages to Azaman',
    DemoGroups.account,
    AzRoutes.support,
    AzRoutes.support,
    files: ['support_messages_screen.dart'],
  ),
  _r(
    'support-conversation',
    'A conversation with Azaman',
    DemoGroups.account,
    '/support/:id',
    AzRoutes.supportConversation('demo'),
    files: ['support_conversation_screen.dart'],
  ),
];

/// Routes that only redirect elsewhere have no screen to show. Listed so the
/// coverage test can tell "no screen" from "forgotten".
const Set<String> demoRedirectOnlyRoutes = {'/leaderboard'};
