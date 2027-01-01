// =============================================================================
// AZAMAN — DEMO CATALOG: SCREENS THE APP PUSHES (NO ADDRESS)
//
// These screens are opened from inside another screen with Navigator.push, so
// the router has no address for them. Each gets a builder here with demo
// arguments, which is how the menu's "Jump to a screen" opens them. The ones
// that need a model object nobody can build outside its owning screen are named
// in [demoPushedNotListed] with the screen that opens them; the coverage test
// accepts only those two lists.
// =============================================================================

import 'package:flutter/material.dart';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_extras.dart';
import 'package:azaman/demo/demo_fixtures.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/shop/shop_aisles_screen.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/marketplace/shop/shop_shelf_wall_screen.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/photo_studio/photo_studio_screen.dart';
import 'package:azaman/photo_studio/product_photos_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/rewards/voucher_code_screen.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/screens/marketplace/catalog_storefront_screen.dart';
import 'package:azaman/screens/marketplace/dinein_restaurant_ordering_screen.dart';
import 'package:azaman/screens/marketplace/parcel_request_screen.dart';
import 'package:azaman/screens/marketplace/receipt_screen.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/screens/susu/susu_warning_screen.dart';
import 'package:azaman/screens/susu/vouch_form_screen.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';
import 'package:azaman/work/eat/booking_steps.dart';

import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/marketplace/fuel/pump_note_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/demo/demo_fuel_screen.dart';
import 'package:azaman/demo/handlers/fuel_handlers.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_models.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_station_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/rewards/rewards_screen.dart';
import 'package:azaman/screens/accounts_screen.dart';
import 'package:azaman/screens/azaman_store_screen.dart';
import 'package:azaman/screens/azm_rewards_screen.dart';
import 'package:azaman/screens/call/call_history_screen.dart';
import 'package:azaman/screens/call/call_screen.dart';
import 'package:azaman/screens/change_password_screen.dart';
import 'package:azaman/screens/chat/starred_messages_screen.dart';
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/screens/chat_transactions_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/models/chat_ticket_detail.dart';
import 'package:azaman/screens/blocked_people_screen.dart';
import 'package:azaman/screens/chat/ticket_detail_screen.dart';
import 'package:azaman/screens/friends/friend_chat_gate.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_create_screen.dart';
import 'package:azaman/screens/group_chat/group_list_screen.dart';
import 'package:azaman/screens/group_chat/group_profile_screen.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/screens/labs_screen.dart';
import 'package:azaman/screens/marketplace/table_booking_screen.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/screens/pouch_preview_screen.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/screens/saved_momo_accounts_screen.dart';
import 'package:azaman/screens/saved_wallets_screen.dart';
import 'package:azaman/screens/smart_route/smart_route_create_screen.dart';
import 'package:azaman/screens/smart_route/smart_route_list_screen.dart';
import 'package:azaman/screens/support/support_form_screen.dart';
import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/screens/susu/legacy_susu_dashboard_screen.dart';
import 'package:azaman/screens/susu/susu_config_screen.dart';
import 'package:azaman/screens/susu/susu_credit_score_screen.dart';
import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/screens/settings/chats_screen.dart';
import 'package:azaman/screens/settings/kept_chats_screen.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/screens/settings/data_copy_screen.dart';
import 'package:azaman/screens/settings/security/azaman_pin_screen.dart';
import 'package:azaman/screens/settings/security/set_password_screen.dart';
import 'package:azaman/screens/settings/security/two_step_screen.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/screens/settings/your_account_screen.dart';
import 'package:azaman/screens/tickets/ticket_dashboard_screen.dart';
import 'package:azaman/screens/tickets/ticket_workspace_screen.dart';
import 'package:azaman/screens/trade_accounts_screen.dart';
import 'package:azaman/screens/vault/shared_vault_screen.dart';
import 'package:azaman/screens/store_story_screen.dart';
import 'package:azaman/screens/vault/vault_create_screen.dart';
import 'package:azaman/screens/vault/vault_detail_screen.dart';
import 'package:azaman/screens/vault/vault_list_screen.dart';
import 'package:azaman/screens/vendor_analytics_screen.dart';
import 'package:azaman/screens/vendor_deposit_screen.dart';
import 'package:azaman/screens/vendor_settings_screen.dart';
import 'package:azaman/screens/worker/floor/waiter_floor_screen.dart';
import 'package:azaman/screens/worker/floor/waiter_table_screen.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/screens/worker/hotel/room_inspections.dart';
import 'package:azaman/providers/worker_provider.dart' show staffAccessProvider;
import 'package:azaman/services/api_client.dart' show apiClientProvider;
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/demo/handlers/work_handlers.dart' show demoStayAccess;
import 'package:azaman/screens/worker/portal_companion_screen.dart';

DemoScreen _p(
  String id,
  String title,
  String group,
  String file,
  Widget Function(BuildContext) builder, {
  String? hint,
  DemoDepth depth = DemoDepth.seeded,
}) => DemoScreen(
  id: id,
  title: title,
  group: group,
  builder: builder,
  files: [file],
  hint: hint,
  depth: depth,
);

final List<DemoScreen> demoPushedCatalog = <DemoScreen>[
  _p(
    'azaman-id',
    'Azaman ID',
    DemoGroups.account,
    'azaman_id_screen.dart',
    (_) => const AzamanIdScreen(),
    hint: 'Switch discoverable off and on; scan or type an ID.',
    depth: DemoDepth.live,
  ),
  _p(
    'kyc',
    'Identity check',
    DemoGroups.account,
    'kyc_verification_screen.dart',
    (_) => const KycVerificationScreen(),
    hint:
        'Submit the form: pending, then verified. Pick the state in the DEMO menu.',
    depth: DemoDepth.live,
  ),
  _p(
    'rewards',
    'Rewards',
    DemoGroups.rewards,
    'rewards_screen.dart',
    (_) => const RewardsScreen(),
    depth: DemoDepth.live,
  ),
  _p(
    'azm-rewards',
    'Azaman rewards',
    DemoGroups.rewards,
    'azm_rewards_screen.dart',
    (_) => const AzmRewardsScreen(),
  ),
  _p(
    'accounts',
    'Accounts',
    DemoGroups.account,
    'accounts_screen.dart',
    (_) => const AccountsScreen(),
  ),
  _p(
    'azaman-store',
    'Azaman store',
    DemoGroups.market,
    'azaman_store_screen.dart',
    (_) => const AzamanStoreScreen(),
  ),
  _p(
    'call-history',
    'Call history',
    DemoGroups.chat,
    'call_history_screen.dart',
    (_) => const CallHistoryScreen(),
  ),
  _p(
    'call',
    'Call',
    DemoGroups.chat,
    'call_screen.dart',
    (_) => const CallScreen(peerId: 2, peerName: 'Bella'),
    hint: 'An outgoing call screen; no live audio in demo.',
  ),
  _p(
    'change-password',
    'Change password',
    DemoGroups.account,
    'change_password_screen.dart',
    (_) => const ChangePasswordScreen(),
  ),
  _p(
    'starred',
    'Starred messages',
    DemoGroups.chat,
    'starred_messages_screen.dart',
    (_) => const StarredMessagesScreen(),
  ),
  _p(
    'chat-profile',
    'Chat profile',
    DemoGroups.chat,
    'chat_profile_screen.dart',
    (_) =>
        const ChatProfileScreen(friendshipId: '101', fallbackUsername: 'Bella'),
  ),
  _p(
    'chat-transactions',
    'Transactions with Bella',
    DemoGroups.chat,
    'chat_transactions_screen.dart',
    (_) => Consumer(
      builder: (context, ref, _) => MoneyRouteGuard(
        child: ChatTransactionsScreen(
          chatId: '101',
          group: false,
          userId: ref.watch(authProvider).user?.id ?? '',
          peerName: 'Bella',
        ),
      ),
    ),
  ),
  _p(
    'friend-chat',
    'Chat with Bella',
    DemoGroups.chat,
    'friend_chat_screen.dart',
    (_) => const FriendChatScreen(
      friendshipId: '101',
      friendUsername: 'Bella',
      friendId: 2,
    ),
  ),
  _p(
    'ticket-detail',
    'Money ticket detail',
    DemoGroups.chat,
    'ticket_detail_screen.dart',
    (_) => TicketDetailScreen(
      detail: TicketDetail(
        isRequest: true,
        fromMe: false,
        state: TicketState.pending,
        me: const TicketParty(
          name: DemoSeedData.demoUsername,
          avatarUrl: DemoSeedData.demoAvatar,
          isYou: true,
        ),
        peer: TicketParty(
          name: 'Bella',
          avatarUrl: DemoSeedData.avatarFor('Bella'),
        ),
        currency: 'GHS',
        amount: 80,
        note: 'Gym day pass',
        reference: 'AZM-REQ-005',
        method: 'Azaman transfer',
        at: DateTime.now().subtract(const Duration(minutes: 40)),
        transferId: 'demo-transfer-3',
      ),
    ),
  ),
  _p(
    'blocked-people',
    'Blocked people',
    DemoGroups.account,
    'blocked_people_screen.dart',
    (_) => const BlockedPeopleScreen(),
  ),
  _p(
    'person-profile',
    'Person profile',
    DemoGroups.chat,
    'person_profile_screen.dart',
    (_) => const PersonProfileScreen(userId: 2, username: 'Bella'),
  ),
  _p(
    'group-list',
    'Groups',
    DemoGroups.chat,
    'group_list_screen.dart',
    (_) => const GroupListScreen(),
  ),
  _p(
    'group-create',
    'New group',
    DemoGroups.chat,
    'group_create_screen.dart',
    (_) => const GroupCreateScreen(),
  ),
  _p(
    'friend-chat-gate',
    'Open a conversation by friendship',
    DemoGroups.chat,
    'friend_chat_gate.dart',
    (_) => const FriendChatGate(friendshipId: '101'),
  ),
  _p(
    'group-chat',
    'Group chat',
    DemoGroups.chat,
    'group_chat_screen.dart',
    (_) => const GroupChatScreen(groupId: 'group-1'),
  ),
  _p(
    'group-profile',
    'Group profile',
    DemoGroups.chat,
    'group_profile_screen.dart',
    (_) => const GroupProfileScreen(groupId: 'group-1'),
  ),
  _p(
    'ticket-dashboard',
    'Tickets',
    DemoGroups.chat,
    'ticket_dashboard_screen.dart',
    (_) => const TicketDashboardScreen(
      friendshipId: '101',
      friendUsername: 'Bella',
    ),
  ),
  _p(
    'ticket-workspace',
    'Ticket',
    DemoGroups.chat,
    'ticket_workspace_screen.dart',
    (_) => const TicketWorkspaceScreen(
      ticketId: 'ticket-1',
      friendUsername: 'Bella',
    ),
  ),
  _p(
    'labs',
    'Labs',
    DemoGroups.account,
    'labs_screen.dart',
    (_) => const LabsScreen(),
  ),
  _p(
    'settings-account',
    'Your account',
    DemoGroups.account,
    'your_account_screen.dart',
    (_) => const YourAccountScreen(),
  ),
  _p(
    'settings-privacy',
    'Privacy',
    DemoGroups.account,
    'privacy_screen.dart',
    (_) => const PrivacyScreen(),
  ),
  _p(
    'settings-chats',
    'Chats in Settings',
    DemoGroups.account,
    'chats_screen.dart',
    (_) => const ChatsScreen(),
  ),
  _p(
    'settings-muted-chats',
    'Muted chats',
    DemoGroups.account,
    'kept_chats_screen.dart',
    (_) => const KeptChatsScreen.muted(),
  ),
  _p(
    'settings-appearance',
    'Appearance and motion',
    DemoGroups.account,
    'appearance_screen.dart',
    (_) => const AppearanceScreen(),
  ),
  _p(
    'settings-two-step',
    'Two-step sign-in',
    DemoGroups.account,
    'two_step_screen.dart',
    (_) => const TwoStepScreen(),
  ),
  _p(
    'settings-pin',
    'Azaman PIN',
    DemoGroups.account,
    'azaman_pin_screen.dart',
    (_) => const AzamanPinScreen(),
  ),
  _p(
    'settings-set-password',
    'Set a first password',
    DemoGroups.account,
    'set_password_screen.dart',
    (_) => const SetPasswordScreen(
      methods: SignInMethods(
        hasPassword: false,
        google: true,
        canSetPassword: true,
      ),
    ),
  ),
  _p(
    'settings-data-copy',
    'Copy of my data',
    DemoGroups.account,
    'data_copy_screen.dart',
    (_) => const DataCopyScreen(),
  ),
  _p(
    'settings-storage',
    'Storage and data',
    DemoGroups.account,
    'storage_screen.dart',
    (_) => const StorageScreen(),
  ),
  _p(
    'profile',
    'Profile',
    DemoGroups.account,
    'profile_screen.dart',
    (_) => const ProfileScreen(),
  ),
  _p(
    'support',
    'Support',
    DemoGroups.account,
    'support_screen.dart',
    (_) => const SupportScreen(),
  ),
  _p(
    'support-form',
    'Write to Azaman',
    DemoGroups.account,
    'support_form_screen.dart',
    (_) => const SupportFormScreen(),
  ),
  _p(
    'pouch-preview',
    'Pouch',
    DemoGroups.home,
    'pouch_preview_screen.dart',
    (_) => const PouchPreviewScreen(),
  ),
  _p(
    'saved-momo',
    'Saved mobile money',
    DemoGroups.money,
    'saved_momo_accounts_screen.dart',
    (_) => const SavedMomoAccountsScreen(),
  ),
  _p(
    'saved-wallets',
    'Saved wallets',
    DemoGroups.money,
    'saved_wallets_screen.dart',
    (_) => const SavedWalletsScreen(),
  ),
  _p(
    'trade-accounts',
    'Trade accounts',
    DemoGroups.money,
    'trade_accounts_screen.dart',
    (_) => const TradeAccountsScreen(),
  ),
  _p(
    'smart-route-list',
    'Smart routes',
    DemoGroups.money,
    'smart_route_list_screen.dart',
    (_) => const SmartRouteListScreen(),
  ),
  _p(
    'smart-route-create',
    'New smart route',
    DemoGroups.money,
    'smart_route_create_screen.dart',
    (_) => const SmartRouteCreateScreen(),
  ),
  _p(
    'vault-list',
    'Vaults',
    DemoGroups.savings,
    'vault_list_screen.dart',
    (_) => const VaultListScreen(),
  ),
  _p(
    'vault-create',
    'New vault',
    DemoGroups.savings,
    'vault_create_screen.dart',
    (_) => const VaultCreateScreen(),
  ),
  _p(
    'vault-detail',
    'Vault',
    DemoGroups.savings,
    'vault_detail_screen.dart',
    (_) => const VaultDetailScreen(vaultId: 'v-1'),
  ),
  _p(
    'shared-vault',
    'Shared vault',
    DemoGroups.savings,
    'shared_vault_screen.dart',
    (_) => const SharedVaultScreen(),
  ),
  _p(
    'susu-config',
    'Set up a Susu',
    DemoGroups.savings,
    'susu_config_screen.dart',
    (_) => const SusuConfigScreen(groupChatId: 'group-1'),
  ),
  _p(
    'susu-credit',
    'Susu credit score',
    DemoGroups.savings,
    'susu_credit_score_screen.dart',
    (_) => const SusuCreditScoreScreen(),
  ),
  _p(
    'susu-legacy',
    'Susu dashboard',
    DemoGroups.savings,
    'legacy_susu_dashboard_screen.dart',
    (_) => const LegacySusuDashboardScreen(susuGroupId: 'susu-1'),
  ),
  _p(
    'table-booking',
    'Book a table',
    DemoGroups.eat,
    'table_booking_screen.dart',
    (_) => const TableBookingScreen(
      bizId: 'BIZ-REST-001',
      businessName: "Chef Abby's",
    ),
    hint: 'Pick a time and book; try a party of six on an evening.',
    depth: DemoDepth.live,
  ),
  _p(
    'fuel-entrance',
    'Fuel entrance',
    DemoGroups.fuel,
    'fuel_entrance_screen.dart',
    (c) =>
        FuelEntranceScreen(isDark: Theme.of(c).brightness == Brightness.dark),
    hint:
        'In demo this shows the demo stations; the real app says not open yet.',
    depth: DemoDepth.live,
  ),
  _p(
    'ride-parcel-request',
    'Request a parcel inspection',
    DemoGroups.ride,
    'parcel_request_screen.dart',
    (_) => ParcelRequestScreen(
      trip: RideDeparture(
        id: 'demo-parcel-departure',
        businessProfileId: 'biz-transit-001',
        operatorName: 'Azaman Transit',
        routeName: 'Accra to Kumasi',
        origin: 'Accra Circle',
        destination: 'Kumasi Asafo',
        departureAt: DateTime.now().toUtc().add(const Duration(days: 1)),
        status: 'SCHEDULED',
        seats: const RideSeats(left: 0, soldOut: true, nearlyFull: false),
        bookable: false,
        parcelRequestsOpen: true,
      ),
    ),
    hint: 'Review the parcel form. The station must inspect it before intake.',
  ),
  _p(
    'fuel-pump-note',
    'Request fuel from the attendant',
    DemoGroups.fuel,
    'pump_note_page.dart',
    (_) => PumpNotePage(
      businessId: 'biz-fuel-001',
      title: 'Star Fuel',
      station: BusinessLocation.fromJson(const {
        'id': 'station-1',
        'label': 'Harbour Road',
        'city': 'Tema',
      }),
    ),
    depth: DemoDepth.shell,
  ),
  _p(
    'fuel-stations',
    'Fuel stations (demo)',
    DemoGroups.fuel,
    'demo_fuel_screen.dart',
    (c) => DemoFuelScreen(
      isDark: Theme.of(c).brightness == Brightness.dark,
      tier: AzTier.lite,
    ),
    hint: 'Pick a station, a pump and a fuel, then pay from the wallet.',
    depth: DemoDepth.live,
  ),
  _p(
    'fuel-station',
    'Fuel station flow (demo)',
    DemoGroups.fuel,
    'fuel_station_screen.dart',
    (c) => FuelStationScreen(
      station: FuelStation.fromJson(kDemoFuelStations.first),
      walletGhs: 5000,
      isDark: Theme.of(c).brightness == Brightness.dark,
      tier: AzTier.lite,
    ),
    hint: 'Tap a lit pump, set the amount on the dial, pay, watch it pour.',
    depth: DemoDepth.live,
  ),
  _p(
    'waiter-floor',
    'Waiter floor',
    DemoGroups.worker,
    'waiter_floor_screen.dart',
    (_) => const WaiterFloorScreen(),
  ),
  _p(
    'waiter-table',
    'Waiter table',
    DemoGroups.worker,
    'waiter_table_screen.dart',
    (_) => const WaiterTableScreen(tabId: 'tab-demo-001'),
  ),
  _p(
    'front-desk',
    'Front desk',
    DemoGroups.worker,
    'front_desk_screen.dart',
    (_) => const FrontDeskScreen(),
  ),
  _p(
    'my-rooms',
    'My rooms',
    DemoGroups.worker,
    'my_rooms_screen.dart',
    (_) => const MyRoomsScreen(),
  ),
  _p(
    'room-inspections',
    'Room inspections',
    DemoGroups.worker,
    'room_inspections.dart',
    (_) => ProviderScope(
      overrides: [
        staffAccessProvider.overrideWith((ref) async => demoStayAccess()),
        hotelStaffServiceProvider.overrideWith(
          (ref) => HotelStaffService(
            ref.watch(apiClientProvider),
            workplaceId: 'stay',
          ),
        ),
      ],
      child: const RoomInspections(businessId: 'biz-stay'),
    ),
  ),
  _p(
    'portal-companion',
    'Portal companion',
    DemoGroups.worker,
    'portal_companion_screen.dart',
    (_) => const PortalCompanionScreen(),
  ),
  _p(
    'vendor-analytics',
    'Vendor analytics',
    DemoGroups.business,
    'vendor_analytics_screen.dart',
    (_) => const VendorAnalyticsScreen(),
  ),
  _p(
    'vendor-deposit',
    'Vendor deposit',
    DemoGroups.business,
    'vendor_deposit_screen.dart',
    (_) => const VendorDepositScreen(),
  ),
  _p(
    'vendor-settings',
    'Vendor settings',
    DemoGroups.business,
    'vendor_settings_screen.dart',
    (_) => const VendorSettingsScreen(),
  ),
  _p(
    'media-viewer',
    'Photo viewer',
    DemoGroups.chat,
    'media_viewer_screen.dart',
    (_) => const MediaViewerScreen(
      items: [
        MediaViewerItem(
          url: DemoMedia.photoRestaurantA,
          type: 'IMAGE',
          caption: 'Jollof at Chef Abby\'s',
        ),
        MediaViewerItem(url: DemoMedia.photoRestaurantB, type: 'IMAGE'),
      ],
      heroTag: 'demo-media',
    ),
  ),
  _p(
    'qr-scanner',
    'Scan a code',
    DemoGroups.money,
    'qr_scanner_screen.dart',
    (_) => const QrScannerScreen(),
    hint: 'Needs the camera.',
  ),
  _p(
    'inv-receipt',
    'Receipt',
    DemoGroups.investor,
    'receipt_screen.dart',
    (_) => ReceiptScreen(
      invoice: DemoFixtures.invoice(),
      businessName: "Chef Abby's",
    ),
  ),
  _p(
    'receipt',
    'Receipt',
    DemoGroups.orders,
    'receipt_screen.dart',
    (_) => ReceiptScreen(
      invoice: DemoFixtures.invoice(),
      businessName: "Chef Abby's",
    ),
  ),
  _p(
    'dinein-ordering',
    'Order at your table',
    DemoGroups.eat,
    'dinein_restaurant_ordering_screen.dart',
    (_) => DineInRestaurantOrderingScreen(tab: DemoFixtures.dineInTab()),
  ),
  _p(
    'shop-aisles',
    'Walk the aisles',
    DemoGroups.shop,
    'shop_aisles_screen.dart',
    (_) => const ShopAislesScreen(
      businessProfileId: 'retail-001',
      businessName: 'Mr. Price',
      retailOf: DemoFixtures.retailOf,
    ),
  ),
  _p(
    'shop-shelf',
    'A shelf',
    DemoGroups.shop,
    'shop_shelf_wall_screen.dart',
    (_) => const ShopShelfWallScreen(
      businessProfileId: 'retail-001',
      businessName: 'Mr. Price',
      shelfKey: 'more',
      title: 'More from Mr. Price',
      retailOf: DemoFixtures.retailOf,
    ),
  ),
  _p(
    'shop-order',
    'A shop order',
    DemoGroups.orders,
    'shop_order_screen.dart',
    (_) => const ShopOrderScreen(orderId: 'ord-demo-h2'),
    depth: DemoDepth.live,
    hint:
        'A finished order. For steps and a code: buy from Mr. Price with pickup, then open it from Orders.',
  ),
  _p(
    'shop-staff-orders',
    'Shop work: orders',
    DemoGroups.worker,
    'shop_staff_orders_screen.dart',
    (_) => const ShopStaffOrdersScreen(canWork: true, storeName: 'Mr. Price'),
    depth: DemoDepth.live,
    hint:
        'Orders you paid for show here: move them on, then hand over with the code.',
  ),
  _p(
    'catalog-storefront',
    'Catalogue store page',
    DemoGroups.market,
    'catalog_storefront_screen.dart',
    (_) => Consumer(
      builder: (context, ref, _) => CatalogStorefrontScreen(
        business: DemoFixtures.business(DemoMarketplaceSeed.retail2BizId),
        sections: const [],
        uncategorisedProducts: DemoFixtures.products('retail-002'),
        colors: ref.watch(themeProvider).colors,
        catalogLabel: 'Products',
        productRowBuilder: (p) =>
            ListTile(title: Text(p.name), subtitle: Text(p.description ?? '')),
      ),
    ),
  ),
  _p(
    'story-viewer',
    'Story viewer',
    DemoGroups.stories,
    'story_viewer_screen.dart',
    (_) => StoryViewerScreen(
      groups: [
        for (final g in (DemoSeedData.storiesFeed()['groups'] as List))
          StoryGroup.fromJson(Map<String, dynamic>.from(g as Map)),
      ],
    ),
  ),
  _p(
    'store-story',
    'A shop\'s product on a story',
    DemoGroups.stories,
    'store_story_screen.dart',
    (_) => StoreStoryScreen(
      business: DemoFixtures.business(DemoMarketplaceSeed.retail2BizId),
      items: [
        for (final product in DemoFixtures.products('retail-002').take(1))
          storySaleProduct(product),
      ],
    ),
  ),
  _p(
    'susu-warning',
    'Susu warning',
    DemoGroups.savings,
    'susu_warning_screen.dart',
    (_) => const SusuWarningScreen(
      susuGroupId: 'susu-1',
      contributionUsdc: 20,
      frequency: 'WEEKLY',
      totalCycles: 10,
    ),
  ),
  _p(
    'vouch-form',
    'Vouch for a friend',
    DemoGroups.savings,
    'vouch_form_screen.dart',
    (_) => VouchFormScreen(vouch: DemoFixtures.vouch()),
  ),
  _p(
    'voucher-code',
    'Voucher code',
    DemoGroups.rewards,
    'voucher_code_screen.dart',
    (_) => VoucherCodeScreen(voucher: DemoFixtures.voucher()),
    depth: DemoDepth.live,
  ),
  _p(
    'photo-studio',
    'Photo Studio',
    DemoGroups.business,
    'photo_studio_screen.dart',
    (_) => const _DemoPhotoStudio(),
  ),
  _p(
    'product-photos',
    'Product photos',
    DemoGroups.business,
    'product_photos_screen.dart',
    (_) => const ProductPhotosScreen(),
  ),
  _p(
    'take-a-booking',
    'Take a booking',
    DemoGroups.business,
    'booking_steps.dart',
    (_) {
      final now = DateTime.now().toUtc();
      final today = DateTime.utc(now.year, now.month, now.day);
      return PartySteps(businessId: 'demo', today: today, day: today);
    },
  ),
];

/// Screens with no builder above, each with how a member reaches it. They need
/// a model object that only the screen that opens them can build; they are
/// shown through that screen in demo. A retired screen says so instead.
const Map<String, String> demoPushedNotListed = <String, String>{
  'identity_setup_screen.dart':
      'Opens on /onboarding only for pending provider registrations. Demo accounts must never start a phone challenge.',
  // The conversational sign-up was retired from the launch flow: /welcome now
  // goes to sign-in, so neither members nor the demo can open this screen.
  'conversation_screen.dart': 'Retired sign-up; /welcome opens sign-in.',
  'my_parcels_screen.dart':
      'Opens above Your trips while a parcel is on its way; the demo has none.',
};

/// The studio needs a photo on disk; the story editor's demo photo serves.
class _DemoPhotoStudio extends StatelessWidget {
  const _DemoPhotoStudio();

  @override
  Widget build(BuildContext context) => FutureBuilder<Object?>(
    future: storyEditorExtra(),
    builder: (context, snap) {
      final data = snap.data;
      if (data is! Map) return const Scaffold(body: SizedBox.shrink());
      return PhotoStudioScreen(photoPath: (data['mediaFile'] as File).path);
    },
  );
}
