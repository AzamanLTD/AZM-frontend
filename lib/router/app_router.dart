// =============================================================================
// AZAMAN — GOROUTER CONFIGURATION
//
// Phase M (2026-05-25) expansion: every deep-linkable surface that an FCM
// notification or external URL might target now has a named route here. The
// rest of the app still uses `Navigator.push(MaterialPageRoute(...))` for
// imperative navigation between sibling screens — that is fine. The point
// of GoRoute promotion is *deep linking*, not *all navigation*. A screen
// only needs a GoRoute if:
//
//   * an FCM `actionPayload` can target it (`OPEN_DISPUTE`,
//     `OPEN_FRIEND_REQUEST`, `OPEN_REFERRAL`, etc.)
//   * a settings deep-link is desirable (`/settings`, `/profile/edit`)
//   * a shareable URL would land users there (`/referral`)
//
// Sibling-to-sibling navigation inside a feature (e.g. settings → child
// picker, marketplace → store page) stays imperative.
//
// ONE NAVIGATION AUTHORITY (2026-10-28 defect fix): the app shell is a
// ROUTER-OWNED page at '/home' (guarded), and the splash-to-app handoff
// is `context.go('/home')` — never an imperative pushReplacement. The
// old imperative swap left GoRouter believing the location was '/' while
// the Navigator held an anonymous shell route; every context.push then
// re-instantiated a hidden SplashScreen below the new screen, whose 2s
// branding floor disposed the user's screen from underneath them
// (pushReplacement completes the TOPMOST history entry — see
// navigator.dart _pushReplacementEntry). '/' stays the boot resolver;
// every destination that means "the app itself" is '/home'.
//
// Where a notification goes is decided in notification_action_dispatcher.dart;
// `openNotification` below only goes there.
// =============================================================================

import 'package:azaman/storefront/widgets/store_entry.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart' show XFile;

import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/screens/contacts_screen.dart';
import 'package:azaman/screens/presence/nearby_preferences_screen.dart';
import 'package:azaman/screens/presence/nearby_presence_screen.dart';
import 'package:azaman/assistant/assistant_routes.dart';
import 'package:azaman/screens/presence/worker_presence_test_screen.dart';
import 'package:azaman/screens/story_camera_screen.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/deep_link.dart';
import 'package:azaman/router/route_depth.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/screens/marketplace/hotel_booking_screen.dart';
import 'package:azaman/screens/marketplace/dinein_tab_screen.dart';
import 'package:azaman/screens/marketplace/business_stories_screen.dart'; // Commented if not exists yet

import 'package:azaman/screens/splash_screen.dart';
import 'package:azaman/screens/auth/login_screen.dart';
import 'package:azaman/screens/intro/app_intro_screen.dart';
import 'package:azaman/launch/early_access/coming_soon_screen.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/screens/bills/bills_add_account_screen.dart';
import 'package:azaman/screens/bills/bills_home_screen.dart';
import 'package:azaman/screens/bills/bills_pay_screen.dart';
import 'package:azaman/screens/bills/bills_request_screen.dart';
import 'package:azaman/widgets/navigation/bubble_morph.dart';
import 'package:azaman/screens/onboarding_screen.dart';
import 'package:azaman/screens/auth/identity_setup_screen.dart';
import 'package:azaman/screens/auth/phone_verification_screen.dart';
import 'package:azaman/screens/auth/reset_password_screen.dart';
import 'package:azaman/screens/auth/reset_pin_screen.dart';
import 'package:azaman/screens/force_update_screen.dart';
import 'package:azaman/services/version_gate_service.dart';
// The canonical app shell: MainWrapper is the router-owned '/home' page —
// it must be importable here like every other route destination.
import 'package:azaman/main.dart' show MainWrapper;
import 'package:azaman/screens/notification_hub_screen.dart';
import 'package:azaman/screens/account_activity_screen.dart';
import 'package:azaman/screens/account_deactivation_screen.dart';
import 'package:azaman/screens/card_transfer_screen.dart';
import 'package:azaman/screens/deposit_screen.dart';
import 'package:azaman/screens/withdrawal_screen.dart';
import 'package:azaman/screens/wallet/convert_screen.dart';
import 'package:azaman/screens/payment_requests_screen.dart';
import 'package:azaman/screens/payment_request_landing_screen.dart';
import 'package:azaman/screens/receive_screen.dart';
import 'package:azaman/screens/azm_auction/azm_auction_screen.dart';
import 'package:azaman/screens/friends/friend_chat_gate.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/tickets/ticket_workspace_screen.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/screens/referral_screen.dart';
import 'package:azaman/screens/savings_screen.dart';
import 'package:azaman/screens/settings/notifications_screen.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/support/support_conversation_screen.dart';
import 'package:azaman/screens/support/support_messages_screen.dart';
import 'package:azaman/screens/storefront_staking_screen.dart';
import 'package:azaman/screens/storefront_screen.dart';
import 'package:azaman/screens/storefront_discovery_screen.dart';
import 'package:azaman/screens/universal_search_screen.dart';
import 'package:azaman/screens/spending_insights_screen.dart';
import 'package:azaman/screens/round_up_settings_screen.dart';
import 'package:azaman/screens/story_editor_screen.dart';
import 'package:azaman/screens/close_friends_screen.dart';
import 'package:azaman/screens/story_analytics_screen.dart';
import 'package:azaman/screens/loyalty_cards_screen.dart';
import 'package:azaman/screens/susu/susu_position_picker_screen.dart';
import 'package:azaman/screens/susu/susu_completion_screen.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/screens/susu/invite_landing_screen.dart';
import 'package:azaman/screens/susu/liability_acceptance_screen.dart';
import 'package:azaman/screens/susu/proof_of_residency_screen.dart';
import 'package:azaman/screens/susu/susu_dashboard_screen.dart';
import 'package:azaman/screens/susu/susu_hub_screen.dart';
import 'package:azaman/screens/transaction_history_screen.dart';
// V3 Marketplace Sprint (2026-06-21) — Premium Marketplace surfaces.
import 'package:azaman/marketplace/fuel/fuel_notice_landing.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_mix_screen.dart';
import 'package:azaman/router/transitions.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/business_search_screen.dart';
import 'package:azaman/screens/marketplace/saved_businesses_screen.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/screens/marketplace/business_register_screen.dart';
import 'package:azaman/screens/marketplace/business_notifications_screen.dart';
import 'package:azaman/screens/marketplace/business_products_screen.dart';
import 'package:azaman/screens/marketplace/my_orders_screen.dart';
import 'package:azaman/screens/marketplace/my_invoices_screen.dart';
import 'package:azaman/screens/marketplace/invoice_detail_screen.dart';
import 'package:azaman/business_payments/shop_payments_page.dart';
import 'package:azaman/business_people/guests_screen.dart';
import 'package:azaman/business_people/people_screen.dart';
import 'package:azaman/business_people/shifts_screen.dart';
import 'package:azaman/business_people/wages_screen.dart';
import 'package:azaman/business_invoices/invoices_screen.dart';
import 'package:azaman/business_money/money_screen.dart';
import 'package:azaman/business_fuel/fuel_board_screen.dart';
import 'package:azaman/business_news/news_screen.dart';
import 'package:azaman/business_page/page_screen.dart';
import 'package:azaman/business_page/visitors_screen.dart';
import 'package:azaman/work/shop/delivery_settings.dart';
import 'package:azaman/business_stock/stock_screen.dart';
import 'package:azaman/business_sales/sales_screen.dart';
import 'package:azaman/business_chats/customer_chats_screen.dart';
import 'package:azaman/business_ride/fleet_screen.dart';
import 'package:azaman/business_ride/parcels_screen.dart';
import 'package:azaman/business_ride/trips_screen.dart';
import 'package:azaman/business_goods/goods_screen.dart';
import 'package:azaman/business_orders/orders_page.dart';
import 'package:azaman/business_place/place_screen.dart';
import 'package:azaman/business_reviews/reviews_screen.dart';
import 'package:azaman/business_stay/request_screen.dart';
import 'package:azaman/business_stay/rooms_screen.dart';
import 'package:azaman/work/eat/service_screen.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart' show BillKind;
import 'package:azaman/pay_outside/outside_payment_flow.dart';
import 'package:azaman/screens/marketplace/business_dashboard_screen.dart';
import 'package:azaman/screens/marketplace/checkin_qr_screen.dart';
import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/screens/marketplace/business_checkin_screen.dart';
import 'package:azaman/screens/marketplace/ride_crew_screen.dart';
import 'package:azaman/screens/marketplace/ride_search_screen.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/marketplace/share/shared_departure.dart';
import 'package:azaman/marketplace/share/shared_collection.dart';
import 'package:azaman/screens/shared_link_screen.dart';
import 'package:azaman/business_ride/parcel_data.dart' show isParcelId;
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/till_phone/till_phone_page.dart';
import 'package:azaman/screens/marketplace/transit_boarding_qr_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/work/work_shell_screen.dart';
import 'package:azaman/screens/worker/worker_shifts_screen.dart';
import 'package:azaman/screens/worker/worker_payroll_screen.dart';
import 'package:azaman/screens/worker/worker_team_screen.dart';
import 'package:azaman/screens/worker/worker_time_off_screen.dart';
import 'package:azaman/screens/worker/worker_feedback_screen.dart';
import 'package:azaman/screens/worker/worker_ewa_screen.dart';
import 'package:azaman/screens/worker/worker_swaps_screen.dart';

import 'package:azaman/screens/chat/message_search_screen.dart';
import 'package:azaman/screens/wallet/wallet_pass_screen.dart';
import 'package:azaman/screens/orders/order_tracking_screen.dart';
import 'package:azaman/screens/vault/vault_yield_screen.dart';
import 'package:azaman/screens/story_creation_screen.dart';
import 'package:azaman/config.dart';
import 'package:azaman/disputes/dispute_page.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/services/password_reset.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/widgets/send/pay_mode.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/widgets/home/activity_actions.dart'
    show ActivityRecipient;
import 'package:azaman/widgets/home/money_route_guard.dart';

/// Global navigator key — set on the GoRouter so notification handlers
/// can access the navigation stack from outside the widget tree.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// NEW-A (Step 6): the app-scoped route-depth signal. NEW-C's depth-aware
/// nav chrome reads this — never infer depth from screen names.
final RouteDepthTracker routeDepthTracker = RouteDepthTracker(appRouter);

/// Builds the app's router. The production instance is [appRouter]; tests
/// build a FRESH router from the SAME route table + redirect (the real
/// splash-to-shell handoff, no shared singleton state between tests).
@visibleForTesting
GoRouter createAppRouter({bool? externalRecords}) =>
    _buildAppRouter(externalRecords: externalRecords);

final GoRouter appRouter = _buildAppRouter();

GoRouter _buildAppRouter({bool? externalRecords}) => GoRouter(
  initialLocation: '/',
  navigatorKey: rootNavigatorKey,
  // NEW-A (restoration): gives the Navigator a stable restoration scope so
  // the page stack participates in Flutter's restoration system. Combined
  // with every page's restorationId (its stable route name, set by the
  // transition families) routes are deemed restorable and each route
  // subtree gets its own RestorationScope from ModalRoute.
  restorationScopeId: 'azm-router',
  // NEW-C: the top-route kind signal for the contextual nav band — is the
  // current topmost route a router-owned page, or an imperative overlay?
  observers: [topRouteObserver, assistantRoutes, ToneTideObserver()],
  redirect: (context, state) {
    // NEW-A (Step 5): normalize azaman:// deep links into app paths BEFORE
    // any other check, so a cold-start or runtime deep link resolves
    // through the same route table as a warm push. The normalized
    // location re-enters the redirect with the http(s)/path scheme the
    // rest of this function (and every auth check) already understands.
    if (state.uri.scheme == kAzamanDeepLinkScheme) {
      return azamanDeepLinkToLocation(state.uri);
    }
    final path = state.uri.path;
    // Normalize old Marketplace links before matching a product route.
    if (path == '/marketplace') {
      return AzRoutes.businessMarket(
        category: state.uri.queryParameters['category'],
      );
    }
    // Old funding links must never mount a wallet composer in Phase 1.
    if ((externalRecords ?? LaunchEdition.externalRecords) &&
        const {
          '/deposit',
          '/withdraw',
          '/convert',
          '/card-transfer',
        }.contains(path)) {
      return AzRoutes.paymentRequests;
    }
    // Launch edition (plan C.3): a link to a feature that waits lands on the
    // early-access screen, before any other check (the Susu invite link is a
    // public route and is covered too). The screen behind it is never built.
    final recordRoute =
        (externalRecords ?? LaunchEdition.externalRecords) &&
        (path == '/send' || path == AzRoutes.paymentRequests);
    if (LaunchEdition.active && !recordRoute) {
      final waiting = launchFeatureForPath(path);
      if (waiting != null && LaunchEdition.isLocked(waiting)) {
        return AzRoutes.comingSoon(waiting.id);
      }
    }
    // A referral link has no page: hold its code for sign-up, then go to
    // the start (splash / sign-in).
    if (path.startsWith('/invite/')) {
      PendingDeepLink.hold(state.uri);
      return '/';
    }
    // A reset link: its secret goes to the screen in memory and out of the
    // address, which is kept for restoring the app. No secret in it: the
    // screen offers to send a new link.
    if (path == AzRoutes.resetPassword && state.uri.hasFragment) {
      passwordResetSecret.value = passwordResetSecretIn(state.uri);
      return AzRoutes.resetPassword;
    }
    // A PIN link, the same way.
    if (path == AzRoutes.resetPin && state.uri.hasFragment) {
      pinResetSecret.value = passwordResetSecretIn(state.uri);
      return AzRoutes.resetPin;
    }
    // Public routes always pass
    if (path == '/' ||
        path == '/login' ||
        path == AzRoutes.resetPassword ||
        path == AzRoutes.resetPin ||
        path == AzRoutes.welcome ||
        path == AzRoutes.intro ||
        path == '/force-update' ||
        path.startsWith('/susu/invite/') ||
        path.startsWith('/request/')) {
      return null;
    }
    // Demo mode: bypass auth gating entirely — demo build has no real session to protect.
    if (AppConfig.demoMode) return null;
    // Crash-safe auth check: if AuthGuard throws, treat as NOT authenticated
    // and go to splash rather than letting a red error screen bounce home.
    try {
      if (!AuthGuard.isAuthenticated) {
        // FINAL PASS §7 — lightweight diagnostic for unexpected auth
        // redirects: an unexpected bounce to '/' (while a session exists)
        // is almost always an over-eager AuthGuard flip, and the path plus
        // the flag are the only two facts needed to spot it. No tokens,
        // no credentials, no personal data in the log.
        debugPrint(
          '[Router] auth redirect: "$path" → / '
          '(AuthGuard.isAuthenticated=false)',
        );
        // A shared link opened while signed out: open it after sign-in
        // (the shell takes it), instead of losing it.
        PendingDeepLink.hold(state.uri);
        return '/';
      }
      if (AuthGuard.requiredSetup != null &&
          path != AzRoutes.onboarding &&
          path != AzRoutes.accountDelete &&
          path != AzRoutes.support &&
          !path.startsWith('${AzRoutes.support}/')) {
        PendingDeepLink.hold(state.uri);
        return AzRoutes.onboarding;
      }
    } catch (e) {
      debugPrint('[Router] auth guard threw for "$path" ($e) → /');
      return '/';
    }
    return null;
  },
  errorBuilder: (context, state) => _AzamanRouteErrorScreen(error: state.error),
  routes: [
    // ── Boot & shell ────────────────────────────────────────────────────────
    GoRoute(
      path: '/',
      name: AzRouteNames.home,
      builder: (context, state) => const SplashScreen(),
    ),

    // ── The canonical app shell (guarded) ──────────────────────────────────
    // MainWrapper is a ROUTER-OWNED page: the declarative page stack and
    // the Navigator can never diverge, back from a pushed destination
    // returns DIRECTLY to the shell (same instance, preserved tab state),
    // and no hidden splash can ever run beneath it again.
    GoRoute(
      path: AzRoutes.shell,
      name: AzRouteNames.shell,
      builder: (context, state) => const MainWrapper(),
    ),

    // ── Launch edition: a feature that waits has only the early-access screen ──
    GoRoute(
      path: '/coming-soon/:feature',
      name: AzRouteNames.comingSoon,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: ComingSoonScreen(
          feature:
              LaunchFeature.byId(state.pathParameters['feature']) ??
              LaunchFeature.walletTools,
        ),
      ),
    ),

    // ── Boot-flow destinations (the splash exits via go()) ─────────────────
    // The PUBLIC intro: shown before login, gated only by a local flag.
    GoRoute(
      path: AzRoutes.intro,
      name: AzRouteNames.intro,
      builder: (context, state) => const AppIntroScreen(),
    ),
    GoRoute(
      path: AzRoutes.login,
      name: AzRouteNames.login,
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: AzRoutes.resetPassword,
      name: AzRouteNames.resetPassword,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const ResetPasswordScreen(),
      ),
    ),
    GoRoute(
      path: AzRoutes.resetPin,
      name: AzRouteNames.resetPin,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const ResetPinScreen(),
      ),
    ),
    GoRoute(
      path: AzRoutes.welcome,
      name: 'welcome',
      redirect: (_, _) => AzRoutes.login,
    ),
    GoRoute(
      path: AzRoutes.onboarding,
      name: AzRouteNames.onboarding,
      builder: (context, state) {
        final setup = AppConfig.demoMode
            ? state.extra
            : AuthGuard.requiredSetup ?? state.extra;
        if (setup is Map && setup['identityRequired'] == true) {
          return IdentitySetupScreen(
            handleChosen: setup['handleChosen'] == true,
            phoneVerified: setup['phoneVerified'] == true,
          );
        }
        return const OnboardingScreen();
      },
    ),
    // ── Nearby presence (Part 6.6) ────────────────────────────────────────
    GoRoute(
      path: AzRoutes.nearby,
      name: 'nearby',
      builder: (context, state) => const NearbyPresenceScreen(),
    ),
    GoRoute(
      path: AzRoutes.nearbyPreferences,
      name: 'nearby-preferences',
      builder: (context, state) => const NearbyPreferencesScreen(),
    ),
    GoRoute(
      path: '/presence/verify',
      name: 'presence-verify',
      // A deep link is NOT authorisation. A blank or oversized locationId is
      // refused here; the screen additionally refuses users with no valid
      // employee context (see WorkerPresenceTestScreen).
      builder: (context, state) {
        final raw = (state.uri.queryParameters['locationId'] ?? '').trim();
        final valid = raw.isNotEmpty && raw.length <= 64;
        return WorkerPresenceTestScreen(locationId: valid ? raw : '');
      },
    ),

    GoRoute(
      path: AzRoutes.verifyPhone,
      name: 'verify-phone',
      builder: (context, state) => PhoneVerificationScreen(
        opensBusiness: state.uri.queryParameters['then'] == 'business',
        opensFriends: state.uri.queryParameters['then'] == 'friends',
      ),
    ),
    GoRoute(
      path: AzRoutes.forceUpdate,
      name: AzRouteNames.forceUpdate,
      // Only when our server demanded it. A link here opens the start page.
      redirect: (_, _) =>
          VersionGateResult.demanded == null && !AppConfig.demoMode
          ? '/'
          : null,
      builder: (_, _) => ForceUpdateScreen(
        update: VersionGateResult.demanded ?? VersionGateResult.noUpdate(),
      ),
    ),

    // ── Notifications ───────────────────────────────────────────────────────
    GoRoute(
      path: '/notifications',
      name: AzRouteNames.notifications,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const NotificationHubScreen(),
      ),
    ),

    // ── Disputes (key: OPEN_DISPUTE) ───────────────────
    GoRoute(
      path: '/dispute/:disputeId',
      name: AzRouteNames.dispute,
      builder: (context, state) {
        // It says what is held and for what: the member's money.
        return MoneyRouteGuard(
          child: DisputePage(disputeId: state.pathParameters['disputeId']!),
        );
      },
    ),

    // ── Settings & account (Phase M expansion) ──────────────────────────────
    GoRoute(
      path: '/settings',
      name: AzRouteNames.settings,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const SettingsScreen(),
      ),
    ),
    // One profile: the Home avatar, the drawer, Settings and old links all
    // open the same screen. `/profile/edit` is kept so existing links work.
    GoRoute(
      path: '/profile',
      name: AzRouteNames.profile,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const ProfileScreen(),
      ),
    ),
    GoRoute(
      path: '/profile/edit',
      name: AzRouteNames.profileEdit,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const ProfileScreen(),
      ),
    ),
    GoRoute(
      path: '/account/activity',
      name: AzRouteNames.accountActivity,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const MoneyRouteGuard(child: AccountActivityScreen()),
      ),
    ),
    GoRoute(
      path: '/account/delete',
      name: AzRouteNames.accountDelete,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const AccountDeactivationScreen(),
      ),
    ),
    GoRoute(
      path: '/support',
      name: AzRouteNames.support,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const SupportMessagesScreen(),
      ),
    ),
    GoRoute(
      path: '/support/:id',
      name: AzRouteNames.supportConversation,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: SupportConversationScreen(id: state.pathParameters['id']!),
      ),
    ),
    GoRoute(
      path: '/transactions',
      name: AzRouteNames.transactions,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const TransactionHistoryScreen(),
      ),
    ),

    // ── Social: friends, messages, referral ───────────────────────────
    GoRoute(
      path: '/friends',
      name: AzRouteNames.friends,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        // ?show=requests (a friend-request notice) opens the requests at once.
        child: FriendsHubScreen(
          showRequests: state.uri.queryParameters['show'] == 'requests',
        ),
      ),
    ),
    GoRoute(
      path: '/messages',
      name: AzRouteNames.messages,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        // Overhaul 04 §4.6: FriendsHubScreen is the one inbox; the old
        // MessagesHubScreen has been removed.
        child: const FriendsHubScreen(),
      ),
    ),
    GoRoute(
      path: AzRoutes.contacts,
      name: AzRouteNames.contacts,
      builder: (context, state) => const ContactsScreen(),
    ),
    GoRoute(
      path: '/referral',
      name: AzRouteNames.referral,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const ReferralScreen(),
      ),
    ),
    // Retired: an old `/leaderboard` link or push opens Home.
    GoRoute(path: '/leaderboard', redirect: (context, state) => '/home'),
    GoRoute(
      path: '/azm-auction',
      name: AzRouteNames.azmAuction,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const AzmAuctionScreen(),
      ),
    ),

    // ── Bills (Home bubble destination) ────────────────────────────────
    GoRoute(
      path: AzRoutes.bills,
      name: AzRouteNames.bills,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const BubbleMorphDestination(
          tag: BubbleMorphTag.bills,
          // Bills is a money surface: saved accounts, holder names, receipts
          // and the pay composer all live behind it. A deep link or a
          // notification tap must not open it while the member is locked.
          // The hub itself is a catalogue: category names and descriptions are
          // public information. The member's own bills, the pay composer and
          // the Add form each carry their own lock, on this page and on their
          // own routes, so discovery works while locked and nothing personal
          // renders.
          child: BillsHomeScreen(),
        ),
      ),
      routes: [
        // The Bills facility's own screens. They read the SAME gateway provider
        // as the Hub, so wiring the real routes in later changes one file, not
        // this table.
        GoRoute(
          path: 'add',
          name: AzRouteNames.billsAdd,
          pageBuilder: (context, state) => traversePage(
            key: state.pageKey,
            restorationId: state.name,
            child: MoneyRouteGuard(
              child: BillsAddAccountScreen(
                categoryId: state.uri.queryParameters['category'],
              ),
            ),
          ),
        ),
        GoRoute(
          path: 'pay/:accountId',
          name: AzRouteNames.billsPay,
          pageBuilder: (context, state) => traversePage(
            key: state.pageKey,
            restorationId: state.name,
            child: MoneyRouteGuard(
              child: BillsPayScreen(
                accountId: state.pathParameters['accountId']!,
              ),
            ),
          ),
        ),
        GoRoute(
          path: 'request',
          name: AzRouteNames.billsRequest,
          pageBuilder: (context, state) => traversePage(
            key: state.pageKey,
            restorationId: state.name,
            child: const MoneyRouteGuard(child: BillsRequestScreen()),
          ),
        ),
        GoRoute(
          path: 'request/:requestId',
          name: AzRouteNames.billsRequestDetail,
          pageBuilder: (context, state) => traversePage(
            key: state.pageKey,
            restorationId: state.name,
            child: MoneyRouteGuard(
              child: BillsRequestScreen(
                requestId: state.pathParameters['requestId'],
              ),
            ),
          ),
        ),
      ],
    ),
    GoRoute(
      path: '/savings',
      name: AzRouteNames.savings,
      pageBuilder: (context, state) => traversePage(
        key: state.pageKey,
        restorationId: state.name,
        // The Hero pair stays intact: the bubble still flies into this
        // destination. What changes is what the destination renders — while the
        // member is locked it is the privacy surface, not their money.
        child: const BubbleMorphDestination(
          tag: BubbleMorphTag.save,
          child: MoneyRouteGuard(child: SavingsScreen()),
        ),
      ),
    ),

    // ── Standalone payment requests (not chat messages) ────────────────
    GoRoute(
      path: '/payment-requests',
      name: AzRouteNames.paymentRequests,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MoneyRouteGuard(
          child: !(externalRecords ?? LaunchEdition.externalRecords)
              ? const PaymentRequestsScreen()
              : ExternalPaymentsScreen(
                  initialKind: state.uri.queryParameters['setup'] == 'receiving'
                      ? 'RECEIVING'
                      : null,
                ),
        ),
      ),
    ),
    GoRoute(
      path: '/request/:token',
      name: AzRouteNames.paymentRequestLink,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MoneyRouteGuard(
          child: PaymentRequestLandingScreen(
            token: state.pathParameters['token']!,
          ),
        ),
      ),
    ),

    // ── Shared links with no other page (azaman.tech and phone cameras) ────
    GoRoute(
      path: '/id/:number',
      builder: (_, state) =>
          SharedPersonScreen(number: state.pathParameters['number']!),
    ),
    GoRoute(
      path: '/user/:username',
      builder: (_, state) =>
          SharedPersonScreen(username: state.pathParameters['username']!),
    ),
    for (final path in const ['/t/:token', '/table/:token'])
      GoRoute(
        path: path,
        builder: (_, state) =>
            SharedTableScreen(token: state.pathParameters['token']!),
      ),
    // A receipt's own link, printed or sent. Anybody who holds it may read it.
    GoRoute(
      path: '/r/:token',
      builder: (_, state) => TillPhonePage.link(state.pathParameters['token']!),
    ),

    // ── At a till, on the customer's own phone ────────────────────────────
    GoRoute(
      path: '/shopping-code',
      name: AzRouteNames.shoppingCode,
      builder: (_, _) => const TillPhonePage(),
    ),
    // Open without the lock: they stand at the till, and it shows only what
    // the cashier is ringing up in front of them.
    GoRoute(
      path: '/till-basket/:basketId',
      name: AzRouteNames.tillBasket,
      builder: (_, state) =>
          TillPhonePage.basket(state.pathParameters['basketId']!),
    ),
    GoRoute(
      path: '/till-receipt/:orderId',
      name: AzRouteNames.tillReceipt,
      builder: (_, state) => MoneyRouteGuard(
        child: TillPhonePage.receipt(state.pathParameters['orderId']!),
      ),
    ),

    // ── Receive (full-page fiat / crypto receiver) ───────────────────────
    GoRoute(
      path: '/receive',
      name: AzRouteNames.receive,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        // Money initiation: a deep link must not compose a receipt while
        // the gate is shut.
        child: const MoneyRouteGuard(child: ReceiveScreen()),
      ),
    ),

    // ── Deposit (Phase 4 / Susu Sprint, 2026-05-31) ─────────────────────
    // Susu T-24h shortfall reminders deep-link into this route with
    //   /deposit?amount=12.34&memo=susu:<susuId>
    // and the screen pre-fills the Mobile Money tab on receive (Req 12.4).
    GoRoute(
      path: '/deposit',
      name: AzRouteNames.deposit,
      // Rise family: deposit is a layered push (the destination rises
      // from a lower layer) — the same vertical semantics the + launcher's
      // old imperative helper provided, now at the ROUTE level so every
      // entry point (launcher, activity, deep link) transitions alike.
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MoneyRouteGuard(
          child: DepositScreen(
            // §C continuation — the notification centre's Resume pushes the
            // canonical route with the draft's editable inputs as extra.
            restoredDraft: state.extra is Map<String, dynamic>
                ? state.extra as Map<String, dynamic>
                : null,
            prefillAmount: state.uri.queryParameters['amount'],
            memo: state.uri.queryParameters['memo'],
          ),
        ),
      ),
    ),

    // ── Send (Workstream B) — the composer joins the rise family. The
    // route-level rise transition gives every entry point (launcher,
    // activity "Send Again", deep link) the same rising, X-closable,
    // pull-dismissible surface grammar as Add Cash and Receive. The
    // optional `to`/`name` seeds carry an explicit AZM ID which the
    // screen validates against the live identity contract; the wire
    // request itself is untouched.
    GoRoute(
      path: '/send',
      name: AzRouteNames.send,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MoneyRouteGuard(
          child: (externalRecords ?? LaunchEdition.externalRecords)
              ? ExternalPaymentsScreen(
                  initialKind: switch (state.uri.queryParameters['mode']) {
                    'request' => 'REQUEST',
                    null || 'send' => 'SEND',
                    _ => null,
                  },
                )
              : SendMoneyScreen(
                  initialMode: switch (state.uri.queryParameters['mode']) {
                    'request' => PayMode.request,
                    'split' => PayMode.split,
                    'payforme' => PayMode.payForMe,
                    _ => PayMode.send,
                  },
                  initialRecipient: state.uri.queryParameters['to'] == null
                      ? null
                      : ActivityRecipient(
                          azamanId: state.uri.queryParameters['to']!,
                          displayName: state.uri.queryParameters['name'] ?? '',
                        ),
                  // §C continuation — the notification centre's Resume pushes the
                  // canonical route with the draft's editable inputs as extra.
                  restoredDraft: state.extra is Map<String, dynamic>
                      ? state.extra as Map<String, dynamic>
                      : null,
                ),
        ),
      ),
    ),

    // ── Withdraw (Workstream C) ────────────────────────────────────────
    // Canonical rise route for the Withdraw surface — the same vertical
    // semantics as /deposit, so launcher, activity and P2P payout entries
    // all transition alike and deep links resolve to the canonical page.
    GoRoute(
      path: '/withdraw',
      name: AzRouteNames.withdraw,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MoneyRouteGuard(
          child: WithdrawalScreen(
            // §C continuation — editable draft inputs from the
            // notification centre's Resume.
            restoredDraft: state.extra is Map<String, dynamic>
                ? state.extra as Map<String, dynamic>
                : null,
          ),
        ),
      ),
    ),

    // `/convert` — the honest conversion shell (Workstream G). Capability
    // is gated inside the screen: with no backend conversion contract the
    // route shows the truthful unavailable state; the route itself is
    // registered so launcher navigation never 404s once enabled.
    GoRoute(
      path: '/convert',
      name: AzRouteNames.convert,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MoneyRouteGuard(
          child: ConvertScreen(
            // §C continuation — the notification centre's Resume pushes
            // the canonical route with the draft's editable inputs as extra.
            restoredDraft: state.extra is Map<String, dynamic>
                ? state.extra as Map<String, dynamic>
                : null,
          ),
        ),
      ),
    ),

    // ── Card Transfer (Balance ↔ Visa), opened from the Home deck seam.
    // Submission remains disabled until the real card programme and backend
    // settlement contract exist; this route exposes only the gated UI.
    GoRoute(
      path: '/card-transfer',
      name: AzRouteNames.cardTransfer,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const MoneyRouteGuard(child: CardTransferScreen()),
      ),
    ),

    // ── Private Susu Ecosystem (Phase 4) ────────────────────────────────
    // /susu/invite/:token is the **public** route — calls the BE preview
    // endpoint without a JWT. Other susu routes are auth-gated by the
    // standard auth middleware on each underlying API call.
    GoRoute(
      path: '/susu',
      name: AzRouteNames.susuHub,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        // A Susu hub is a list of groups with money in them. The morph keeps
        // its source/destination tags inside the guard so the bubble still
        // opens into the page once the gate is open.
        child: const MoneyRouteGuard(
          child: BubbleMorphDestination(
            tag: BubbleMorphTag.susu,
            child: SusuHubScreen(),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/proof-of-residency',
      name: AzRouteNames.proofOfResidency,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const ProofOfResidencyScreen(),
      ),
    ),
    GoRoute(
      path: '/susu/invite/:token',
      name: AzRouteNames.susuInvite,
      builder: (context, state) =>
          InviteLandingScreen(token: state.pathParameters['token']!),
    ),
    GoRoute(
      path: '/susu/:id',
      name: AzRouteNames.susuDetail,
      builder: (context, state) => MoneyRouteGuard(
        child: BubbleMorphDestination(
          tag: BubbleMorphTag.susu,
          child: SusuDashboardScreen(susuId: state.pathParameters['id']!),
        ),
      ),
    ),
    GoRoute(
      path: '/susu/:id/contract',
      name: AzRouteNames.susuContract,
      builder: (context, state) => MoneyRouteGuard(
        child: LiabilityAcceptanceScreen(susuId: state.pathParameters['id']!),
      ),
    ),

    // ── V3 Premium Marketplace (2026-06-21) ─────────────────────────────────
    // The /business/:bizId
    // catch-style route MUST stay last among the `/business/...` group so the
    // literal sub-routes (search / register / notifications / :bizId/products)
    // win over it.
    // The guest's own page for one hotel stay: room, dates, check-in QR,
    // what it cost and where the money is.
    GoRoute(
      path: '/stays/:reservationId',
      name: AzRouteNames.yourStay,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: YourStayScreen(
          reservationId: state.pathParameters['reservationId']!,
        ),
      ),
    ),
    GoRoute(
      path: '/marketplace/booking/checkin-qr/:reservationId',
      name: AzRouteNames.checkinQr,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: CheckInQrScreen(
          reservationId: state.pathParameters['reservationId']!,
        ),
      ),
    ),
    GoRoute(
      path: '/marketplace/business/checkin',
      name: AzRouteNames.businessCheckin,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: BusinessCheckInRoute(
          businessId: state.uri.queryParameters['business'],
        ),
      ),
    ),
    // The conductor's phone: today's trips, status taps and boarding by
    // scan, all working without a signal.
    GoRoute(
      path: '/marketplace/business/trips',
      name: AzRouteNames.crewTrips,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const RideCrewScreen(),
      ),
    ),
    GoRoute(
      path: '/marketplace/transit',
      name: AzRouteNames.transitTrips,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        // Ride: the departure board (from, to, a day; every operator).
        child: RideSearchScreen(
          initialParcel: state.uri.queryParameters['mode'] == 'parcel',
          initialFrom: state.uri.queryParameters['from'],
          initialTo: state.uri.queryParameters['to'],
        ),
      ),
    ),
    GoRoute(
      // Marketplace Mix — the category-first, cross-store browse mode. MUST
      // stay ABOVE the '/business-market/:bizId/...' routes so the literal
      // path wins (GoRouter matches top-down).
      path: '/business-market/mix',
      name: AzRouteNames.businessMarketMix,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: MarketplaceMixScreen(
          category: state.uri.queryParameters['category'],
        ),
      ),
    ),
    GoRoute(
      path: '/business-market/:bizId/transit',
      name: AzRouteNames.businessTransitTrips,
      // One operator's departure board.
      builder: (context, state) =>
          RideSearchScreen(businessProfileId: state.pathParameters['bizId']),
    ),
    // The passenger's own bookings, and each one's boarding QR.
    GoRoute(
      path: '/marketplace/transit/my-trips',
      name: AzRouteNames.myTransitTrips,
      builder: (_, __) =>
          const OrdersBookingsHubScreen.travel(initialTab: HubTab.trips),
    ),
    GoRoute(
      path: '/marketplace/transit/boarding/:bookingId',
      name: AzRouteNames.transitBoardingQr,
      builder: (context, state) => TransitBoardingQrScreen(
        bookingId: state.pathParameters['bookingId']!,
      ),
    ),
    GoRoute(
      path: '/ride/:tripId',
      builder: (_, state) =>
          SharedDeparture(tripId: state.pathParameters['tripId']!),
    ),
    GoRoute(
      path: '/marketplace/transit/:tripId/seats',
      name: AzRouteNames.transitSeatSelection,
      builder: (context, state) {
        // Replacing a departure in the same browser tab must discard the
        // previous seat controller and any passenger details.
        final tripId = state.pathParameters['tripId']!;
        return TransitSeatSelectionScreen(
          key: ValueKey(tripId),
          tripId: tripId,
        );
      },
    ),
    GoRoute(
      path: '/business-market',
      name: AzRouteNames.businessMarketHome,
      // ?category=<wire> opens the marketplace on that category (home
      // cards, notifications).
      builder: (_, state) {
        final category = state.uri.queryParameters['category'];
        if (category == 'FUEL') return const FuelNoticeLanding();
        return MarketplaceHomeScreen(
          categoriesInNavigation: true,
          initialCategory: category,
        );
      },
    ),
    GoRoute(
      path: '/business-market/:bizId/hotel-booking',
      name: AzRouteNames.hotelBooking,
      builder: (context, state) => HotelBookingScreen(
        bizId: state.pathParameters['bizId']!,
        roomType: state.uri.queryParameters['roomType'],
        roomId: state.uri.queryParameters['roomId'],
      ),
    ),
    GoRoute(
      path: '/business-market/dine-in/:tabId',
      name: AzRouteNames.dineInTab,
      // A dine-in tab is an amount owed at a table.
      builder: (context, state) => MoneyRouteGuard(
        child: DineInTabScreen(tabId: state.pathParameters['tabId']!),
      ),
    ),
    GoRoute(
      path: '/business-market/:bizId/stories',
      name: AzRouteNames.businessStories,
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return BusinessStoriesScreen(
          bizId: state.pathParameters['bizId']!,
          businessName: extra['businessName'] as String? ?? 'Business Story',
          logoUrl: extra['logoUrl'] as String?,
          storyUrls: extra['storyUrls'] is List
              ? (extra['storyUrls'] as List).map((e) => e.toString()).toList()
              : ['https://images.unsplash.com/photo-1555396273-367ea4eb4db5?w=800'],
        );
      },
    ),

    GoRoute(
      path: '/business-market/orders',
      name: AzRouteNames.businessMarketOrders,
      // Owner decision 2026-10-31: order totals and payment state are the
      // member's money, even when the paperwork is business-shaped.
      builder: (_, __) => const MoneyRouteGuard(child: MyOrdersScreen()),
    ),
    GoRoute(
      path: '/business-market/invoices',
      name: AzRouteNames.businessMarketInvoices,
      // Owner decision 2026-10-31: an invoice list is amounts owed and paid.
      builder: (_, __) => const MoneyRouteGuard(child: MyInvoicesScreen()),
    ),
    GoRoute(
      path: '/business-market/invoices/:invoiceId',
      name: AzRouteNames.invoiceDetail,
      // Owner decision 2026-10-31: the detail carries the amount, the payment
      // state and any private paperwork attached to it.
      builder: (_, state) => MoneyRouteGuard(
        child: InvoiceDetailScreen(
          invoiceId: state.pathParameters['invoiceId']!,
        ),
      ),
    ),
    GoRoute(
      path: '/pay-outside/:kind/:id',
      name: AzRouteNames.payOutside,
      // The amount owed and the shop's account are on it.
      redirect: (_, state) => BillKind.of(state.pathParameters['kind']) == null
          ? AzRoutes.businessMarketInvoices
          : null,
      builder: (_, state) => MoneyRouteGuard(
        child: OutsidePaymentFlow(
          kind: BillKind.of(state.pathParameters['kind'])!,
          id: state.pathParameters['id']!,
        ),
      ),
    ),
    // Open like the dashboard it belongs to: reading is work. Saying that money
    // came, or that it went back, asks for the person's own proof on the page.
    GoRoute(
      path: '/payments-to-check',
      name: AzRouteNames.paymentsToCheck,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          ShopPaymentsPage(shop: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/payments-to-check/:kind/:id',
      name: AzRouteNames.paymentToCheck,
      redirect: (_, state) => BillKind.of(state.pathParameters['kind']) == null
          ? AzRoutes.businessNotifications
          : null,
      builder: (_, state) => ShopPaymentsPage.one(
        open: (
          BillKind.of(state.pathParameters['kind'])!,
          state.pathParameters['id']!,
        ),
      ),
    ),
    // Looking is work. Removing somebody, and giving a right over money or
    // people, asks for the person's own proof on the page.
    GoRoute(
      path: '/business-people',
      name: AzRouteNames.businessPeople,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          PeopleScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-shifts',
      name: AzRouteNames.businessShifts,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          ShiftsScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-sales',
      name: AzRouteNames.businessSales,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          SalesScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-money',
      name: AzRouteNames.businessMoney,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          MoneyScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-wages',
      name: AzRouteNames.businessWages,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          WagesScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-guests',
      name: AzRouteNames.businessGuests,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          GuestsScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-visitors',
      name: AzRouteNames.businessVisitors,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          VisitorsScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-delivery',
      name: AzRouteNames.businessDelivery,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          DeliverySettings(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-stock',
      name: AzRouteNames.businessStock,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          StockScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-fuel',
      name: AzRouteNames.businessFuel,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          FuelBoardScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-invoices',
      name: AzRouteNames.businessInvoices,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => InvoicesScreen(
        businessId: state.uri.queryParameters['business']!,
        invoiceId: state.uri.queryParameters['invoice'],
      ),
    ),
    GoRoute(
      path: '/business-chats',
      name: AzRouteNames.businessChats,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => CustomerChatsScreen(
        businessId: state.uri.queryParameters['business']!,
        customerId: state.uri.queryParameters['customer'],
      ),
    ),
    GoRoute(
      path: '/business-vehicles',
      name: AzRouteNames.businessVehicles,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          FleetScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-trips',
      name: AzRouteNames.businessTrips,
      redirect: (_, state) {
        final params = state.uri.queryParameters;
        if ((params['business'] ?? '').isEmpty) {
          return AzRoutes.businessMarketDashboard;
        }
        if (params.containsKey('parcelQueue')) {
          final valid = RegExp(r'^[A-Za-z0-9_-]{1,200}$');
          if (params['parcelQueue'] != '1' ||
              !valid.hasMatch(params['business']!) ||
              !valid.hasMatch(params['trip'] ?? '')) {
            return AzRoutes.workerHub;
          }
        }
        return null;
      },
      builder: (_, state) {
        final params = state.uri.queryParameters;
        final business = params['business']!;
        final trip = params['trip'];
        if (params['parcelQueue'] == '1' && trip != null) {
          return ParcelsScreen(
            key: ValueKey((business, trip)),
            businessId: business,
            requestTripId: trip,
          );
        }
        return TripsScreen(businessId: business, openTrip: trip);
      },
    ),
    GoRoute(
      path: '/business-rooms',
      name: AzRouteNames.businessRooms,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          RoomsScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-request',
      name: AzRouteNames.businessRequest,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty ||
              (state.uri.queryParameters['request'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => RequestScreen(
        businessId: state.uri.queryParameters['business']!,
        requestId: state.uri.queryParameters['request']!,
      ),
    ),
    GoRoute(
      path: '/business-goods',
      name: AzRouteNames.businessGoods,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          GoodsScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-service',
      name: AzRouteNames.businessService,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          ServiceScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-place',
      name: AzRouteNames.businessPlace,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) =>
          PlaceScreen(businessId: state.uri.queryParameters['business']!),
    ),
    GoRoute(
      path: '/business-orders',
      name: AzRouteNames.businessOrders,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => BusinessOrdersPage(
        businessId: state.uri.queryParameters['business']!,
        orderId: state.uri.queryParameters['order'],
      ),
    ),
    GoRoute(
      path: '/business-news',
      name: AzRouteNames.businessNews,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => NewsScreen(
        businessId: state.uri.queryParameters['business']!,
        eventEntry: state.uri.queryParameters['entry'] == '1',
      ),
    ),
    GoRoute(
      path: '/business-page',
      name: AzRouteNames.businessPage,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => BusinessPageScreen(
        businessId: state.uri.queryParameters['business']!,
      ),
    ),
    GoRoute(
      path: '/business-reviews',
      name: AzRouteNames.businessReviews,
      redirect: (_, state) =>
          (state.uri.queryParameters['business'] ?? '').isEmpty
          ? AzRoutes.businessMarketDashboard
          : null,
      builder: (_, state) => ReviewsScreen(
        businessId: state.uri.queryParameters['business']!,
        reviewId: state.uri.queryParameters['review'],
      ),
    ),
    GoRoute(
      path: '/business-market/dashboard',
      name: AzRouteNames.businessMarketDashboard,
      builder: (_, __) => const BusinessDashboardScreen(),
    ),
    GoRoute(
      path: '/business/search',
      name: AzRouteNames.businessSearch,
      builder: (_, state) =>
          BusinessSearchScreen(words: state.uri.queryParameters['q']),
    ),
    // Saved businesses wishlist (Marketplace Premium Upgrade, 2026-06-21).
    // Mounted under /biz/ (not /business/) so it never collides with the
    // `/business/:bizId` catch route below.
    GoRoute(
      path: '/biz/saved',
      name: AzRouteNames.savedBusinesses,
      builder: (_, __) => const SavedBusinessesScreen(),
    ),
    // Cart as a routable destination (Overhaul 02 — resume card). The
    // storefront still pushes CartScreen directly; both land on the same screen.
    GoRoute(
      path: AzRoutes.cart,
      name: AzRouteNames.cart,
      builder: (_, __) => const CartScreen.external(),
    ),
    GoRoute(
      path: '/business/register',
      name: AzRouteNames.businessRegister,
      builder: (_, __) => const BusinessRegisterScreen(),
    ),
    GoRoute(
      path: '/business/notifications',
      name: AzRouteNames.businessNotifications,
      builder: (_, __) => const BusinessNotificationsScreen(),
    ),
    GoRoute(
      path: '/business/:bizId/products',
      name: AzRouteNames.businessProducts,
      builder: (_, state) => BusinessProductsScreen(
        bizId: state.pathParameters['bizId']!,
        businessName: state.uri.queryParameters['name'],
      ),
    ),
    GoRoute(
      path: '/business/:bizId',
      name: AzRouteNames.businessProfile,
      pageBuilder: (_, state) {
        final bizId = state.pathParameters['bizId']!;
        if (state.uri.queryParametersAll.containsKey('collection')) {
          return risePage(
            key: state.pageKey,
            restorationId: state.pageKey.value,
            child: SharedCollection(
              bizId: bizId,
              collectionId: collectionTarget(state.uri),
            ),
          );
        }
        return StoreEntryPage(
          key: state.pageKey,
          restorationId: state.pageKey.value,
          name: state.name,
          child: BusinessProfileScreen(
            bizId: bizId,
            nearbyTill: switch (state.extra) {
              {
                'nearbyBusiness': String business,
                'nearbyLocation': String location,
              } =>
                (businessId: business, locationId: location),
              _ => null,
            },
            initialProductId: state.uri.queryParameters['product'],
            initialRoomId: state.uri.queryParameters['room'],
          ),
        );
      },
    ),

    // ── Worker Sub-Portal (Business OS, 2026-07-06) ────────────────────────
    GoRoute(
      path: '/worker',
      name: AzRouteNames.workerHub,
      builder: (_, __) => const WorkShellScreen(),
    ),
    GoRoute(
      path: '/worker/shifts',
      name: AzRouteNames.workerShifts,
      builder: (_, __) => const WorkerShiftsScreen(),
    ),
    GoRoute(
      path: '/worker/payroll',
      name: AzRouteNames.workerPayroll,
      builder: (_, __) => const MoneyRouteGuard(child: WorkerPayrollScreen()),
    ),
    GoRoute(
      path: '/worker/team',
      name: AzRouteNames.workerTeam,
      builder: (_, __) => const WorkerTeamScreen(),
    ),
    GoRoute(
      path: '/worker/time-off',
      name: AzRouteNames.workerTimeOff,
      builder: (_, __) => const WorkerTimeOffScreen(),
    ),
    GoRoute(
      path: '/worker/feedback',
      name: AzRouteNames.workerFeedback,
      builder: (_, __) => const WorkerFeedbackScreen(),
    ),
    GoRoute(
      path: '/worker/ewa',
      name: AzRouteNames.workerEwa,
      builder: (_, __) => const MoneyRouteGuard(child: WorkerEwaScreen()),
    ),
    GoRoute(
      path: '/worker/swaps',
      name: AzRouteNames.workerSwaps,
      builder: (_, __) => const WorkerSwapsScreen(),
    ),
    GoRoute(
      path: '/storefront/staking',
      name: AzRouteNames.storefrontStaking,
      builder: (_, __) =>
          const MoneyRouteGuard(child: StorefrontStakingScreen()),
    ),
    GoRoute(
      path: '/storefront/:businessProfileId',
      name: AzRouteNames.storefront,
      pageBuilder: (_, state) => StoreEntryPage(
        key: state.pageKey,
        restorationId: state.pageKey.value,
        name: state.name,
        child: StorefrontScreen(
          external: true,
          businessProfileId: state.pathParameters['businessProfileId']!,
          businessName: state.uri.queryParameters['name'],
        ),
      ),
    ),
    GoRoute(
      path: '/discover/storefronts',
      name: AzRouteNames.storefrontDiscovery,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const StorefrontDiscoveryScreen(),
      ),
    ),
    // Orders & bookings: one place for store orders, trips, reservations
    // and bills, and what each is waiting for. /my-orders (older links and
    // notifications) opens it on Orders.
    GoRoute(
      path: '/bookings',
      name: AzRouteNames.ordersBookings,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: switch (state.uri.queryParameters['tab']?.toLowerCase()) {
          'tables' => const MoneyRouteGuard(
            child: OrdersBookingsHubScreen.tables(),
          ),
          'parcels' => MoneyRouteGuard(
            child: MyParcelsScreen(
              requestId: state.uri.queryParameters['request'],
            ),
          ),
          'trips' when isParcelId(state.uri.queryParameters['parcel']) =>
            MoneyRouteGuard(
              child: MyParcelScreen(
                parcelId: state.uri.queryParameters['parcel']!,
              ),
            ),
          'trips' => const OrdersBookingsHubScreen.travel(
            key: ValueKey('travel-trips'),
            initialTab: HubTab.trips,
          ),
          'stays' || 'reservations' => const OrdersBookingsHubScreen.travel(
            key: ValueKey('travel-stays'),
            initialTab: HubTab.reservations,
          ),
          final tab => MoneyRouteGuard(
            child: OrdersBookingsHubScreen(initialTab: hubTabFromQuery(tab)),
          ),
        },
      ),
    ),
    GoRoute(
      path: '/my-orders',
      name: AzRouteNames.storefrontOrderHistory,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const MoneyRouteGuard(
          child: OrdersBookingsHubScreen(initialTab: HubTab.orders),
        ),
      ),
    ),
    GoRoute(
      path: '/search',
      name: AzRouteNames.universalSearch,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const UniversalSearchScreen(),
      ),
    ),
    GoRoute(
      path: '/spending-insights',
      name: AzRouteNames.spendingInsights,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const MoneyRouteGuard(child: SpendingInsightsScreen()),
      ),
    ),
    GoRoute(
      path: '/round-up',
      name: AzRouteNames.roundUpSavings,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const MoneyRouteGuard(child: RoundUpSettingsScreen()),
      ),
    ),
    GoRoute(
      path: '/close-friends',
      name: AzRouteNames.closeFriends,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const CloseFriendsScreen(),
      ),
    ),
    GoRoute(
      path: '/story-camera',
      name: AzRouteNames.storyCamera,
      builder: (context, state) => StoryCameraScreen(
        onCaptured: (mediaFile, isVideo, filter) async {
          return await context.pushNamed<bool>(
                'story-editor',
                extra: {
                  'mediaFile': mediaFile,
                  'isVideo': isVideo,
                  'filter': filter,
                },
              ) ??
              false;
        },
      ),
    ),
    GoRoute(
      path: '/story-editor',
      name: AzRouteNames.storyEditor,
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        final media = extra['mediaFile'];
        if (media is! XFile && media is! File) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Choose a photo or video first.')),
          );
        }
        return StoryEditorScreen(
          mediaFile: media is XFile ? media : XFile((media as File).path),
          isVideo: extra['isVideo'] as bool? ?? false,
          initialFilter: extra['filter'] as StoryFilter? ?? StoryFilter.none,
          onPublish: () => context.pop(true),
          onSending: () => context.pop(true),
        );
      },
    ),
    GoRoute(
      path: '/story-analytics/:businessId',
      name: AzRouteNames.storyAnalytics,
      builder: (context, state) => StoryAnalyticsScreen(
        businessId: state.pathParameters['businessId']!,
        businessName: state.uri.queryParameters['name'] ?? 'Business',
      ),
    ),
    GoRoute(
      path: '/loyalty-cards',
      name: AzRouteNames.loyaltyCards,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const LoyaltyCardsScreen(),
      ),
    ),
    GoRoute(
      path: '/notification-preferences',
      name: AzRouteNames.notificationPreferences,
      pageBuilder: (context, state) => risePage(
        key: state.pageKey,
        restorationId: state.name,
        child: const NotificationsScreen(),
      ),
    ),
    GoRoute(
      path: '/susu/position-picker',
      name: AzRouteNames.susuPositionPicker,
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return SusuPositionPicker(
          totalPositions: extra['totalPositions'] as int? ?? 10,
          selectedPosition: extra['selectedPosition'] as int?,
          members: (extra['members'] as List? ?? [])
              .cast<Map<String, dynamic>>(),
          onPositionSelected:
              extra['onPositionSelected'] as ValueChanged<int>? ?? (_) {},
        );
      },
    ),
    GoRoute(
      path: '/susu/completion',
      name: AzRouteNames.susuCompletion,
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return MoneyRouteGuard(
          child: SusuCompletionScreen(
            groupName: extra['groupName'] as String? ?? 'Susu Group',
            totalContributed: extra['totalContributed'] as double? ?? 0,
            totalPayout: extra['totalPayout'] as double? ?? 0,
            members: (extra['members'] as List? ?? [])
                .cast<Map<String, dynamic>>(),
            currency: extra['currency'] as String? ?? 'GHS',
          ),
        );
      },
    ),
    GoRoute(
      path: '/chat/:conversationId/search',
      name: AzRouteNames.messageSearch,
      builder: (context, state) => MessageSearchScreen(
        conversationId: state.pathParameters['conversationId']!,
        // Warm pushes carry the scoping context ('direct' | 'group') via
        // extra; deep links land with the screen's 'all' default.
        conversationContext:
            (state.extra as Map<String, dynamic>?)?['conversationContext']
                as String?,
      ),
    ),
    GoRoute(
      path: '/wallet-pass/:passType/:itemId',
      name: AzRouteNames.walletPass,
      // Owner decision 2026-10-31: points are not money, but a wallet pass is
      // a stored-value representation and can carry payment credentials.
      builder: (context, state) => MoneyRouteGuard(
        child: WalletPassScreen(
          passType: state.pathParameters['passType']!,
          itemId: state.pathParameters['itemId']!,
          title: state.uri.queryParameters['title'] ?? '',
          subtitle: state.uri.queryParameters['subtitle'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/orders/:orderId/tracking',
      name: AzRouteNames.orderTracking,
      builder: (context, state) => OrderTrackingScreen(
        orderId: state.pathParameters['orderId']!,
        // The notification warm path always had the human order ref; keep
        // the same default (ref == id) when a deep link omits it.
        orderRef:
            state.uri.queryParameters['orderRef'] ??
            state.pathParameters['orderId']!,
      ),
    ),
    GoRoute(
      path: '/vault/:vaultId/yield',
      name: AzRouteNames.vaultYield,
      builder: (context, state) => MoneyRouteGuard(
        child: VaultYieldScreen(vaultId: state.pathParameters['vaultId']!),
      ),
    ),
    GoRoute(
      path: '/story-create',
      name: AzRouteNames.storyCreation,
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        final media = extra['mediaFile'];
        if (media is! File && media is! XFile) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Choose a photo or video first.')),
          );
        }
        return StoryCreationScreen(
          mediaFile: media is File ? media : File((media as XFile).path),
          isVideo: extra['isVideo'] as bool? ?? false,
        );
      },
    ),
  ],
);

// =============================================================================
// Opening a notification
//
// NotificationActionDispatcher reads the payload and names the place; this
// goes there. A push, a banner and the bell all end here, so the same
// notification always opens the same place. Pushing (not going) keeps back
// returning to wherever the member was, and the router's own redirect stays
// in charge of sign-in and of features that wait.
//
// Chats are pushed on the navigator like every other chat in the app: as a
// router page one would get the bottom navigation band over its composer.
// =============================================================================

/// Opens what [data] (a push's data, or a notification's action payload) is
/// about. Something this app does not know, or that names no place, opens the
/// notifications screen, where its text is; a tap never does nothing.
void openNotification(Map<String, dynamic> data) {
  final action = NotificationActionDispatcher.resolve(data);
  switch (action.resolution) {
    case NotificationActionResolution.delegated:
      _openConversation(action.actionName!, action.payload ?? const {});
    case NotificationActionResolution.navigable when action.route != '/':
      _pushOnce(action.route!);
    case NotificationActionResolution.navigable:
    case NotificationActionResolution.unsupportedAction:
    case NotificationActionResolution.informational:
      _pushOnce(AzRoutes.notifications);
  }
}

/// The bell's twin of [openNotification], for callers that hold the action
/// name apart from the rest of the payload.
void handleNotificationTap({
  required String action,
  Map<String, dynamic>? actionPayload,
}) => openNotification({...?actionPayload, 'action': action});

/// Pushes [location] unless that very page is already in front.
void _pushOnce(String location) {
  final stack = appRouter.routerDelegate.currentConfiguration;
  if (stack.matches.isNotEmpty && topRouteObserver.topRouteIsRouterPage) {
    // A pushed page keeps its own address; the stack's is the page below it.
    final top = stack.matches.last;
    final uri = top is ImperativeRouteMatch ? top.matches.uri : stack.uri;
    if (uri.toString() == location) return;
  }
  appRouter.push(location);
}

void _openConversation(String actionName, Map<String, dynamic> payload) {
  final context = rootNavigatorKey.currentContext;
  String? id(String field) {
    final value = payload[field]?.toString() ?? '';
    return value.isEmpty ? null : value;
  }

  void open(String key, Widget screen) {
    if (OpenConversations.isInFront(key)) return;
    pushWithVerticalTransition(context!, screen);
  }

  final friendshipId = switch (actionName) {
    'OPEN_FRIEND_CHAT' => id('friendshipId'),
    'OPEN_CHAT' => id('conversationId') ?? id('roomId'),
    _ => null,
  };
  final groupId = actionName == 'OPEN_GROUP' ? id('groupId') : null;
  final ticketId = actionName == 'OPEN_TICKET' ? id('ticketId') : null;

  if (context != null && friendshipId != null) {
    open(
      OpenConversations.friend(friendshipId),
      FriendChatGate(friendshipId: friendshipId),
    );
  } else if (context != null && groupId != null) {
    open(OpenConversations.group(groupId), GroupChatScreen(groupId: groupId));
  } else if (context != null && ticketId != null) {
    open(
      OpenConversations.ticket(ticketId),
      TicketWorkspaceScreen(
        ticketId: ticketId,
        friendUsername: id('friendName') ?? 'your friend',
      ),
    );
  } else {
    _pushOnce(AzRoutes.messages);
  }
}

Map<String, dynamic>? parseFcmPayload(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map<String, dynamic>) return raw;
  if (raw is String) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
  }
  return null;
}

// ── Phase 1.2: Crash-safe route error screen ──────────────────────────────
class _AzamanRouteErrorScreen extends ConsumerWidget {
  final Object? error;
  const _AzamanRouteErrorScreen({this.error});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Page not found'),
        backgroundColor: colors.surface,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.explore_off, size: 56, color: colors.textTertiary),
              const SizedBox(height: 16),
              Text(
                'This page could not be loaded.',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              if (error != null)
                Text(
                  '$error',
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.go(AzRoutes.shell),
                child: const Text('Back to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
