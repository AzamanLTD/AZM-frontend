// =============================================================================
// AZAMAN — DEPTH-AWARE CONTEXTUAL NAV BAND  (NEW-C, closes F-025)
//
// Spec §2.3 ("make the nav aware of depth"):
//
//   Give the nav a `depth` value (0 on root tabs, 1+ on pushed routes). At
//   depth ≥ 1 the band shows the current route's title + a back chevron
//   (PR-B: the "…" pill-reopen affordance was removed on review — the bar
//   is exactly back + title, with no dead hit targets).
//
// Depth comes from the router and ONLY from the router — NEW-A's
// [RouteDepthTracker] owns the answer (never infer depth from screen
// names or scaffolding; see router/route_depth.dart for the contract).
//
// WHERE THIS MOUNTS AND WHY
// -------------------------
// The 3-tab shell ([MainWrapper]) is an imperative route pushed above the
// router's base page, and router pushes land ABOVE that shell (the
// sanctioned stacking semantics recorded in notification_hub_screen.dart).
// A pushed route therefore COVERS the shell — including its bottom nav —
// and the shell's [PremiumBottomNav] can never be visible at depth ≥ 1.
// This band mounts in the MaterialApp builder, ABOVE the navigator, so it
// is the one piece of chrome that can still own the bottom edge while a
// pushed route owns the screen. It shows exactly when ALL of these hold:
//
//   * the shell is engaged ([AppShellBus.engaged] — MainWrapper mounted;
//     a cold deep link with no shell keeps the app's current honest
//     behaviour: full-screen page, no chrome),
//   * the router reports depth ≥ 1 ([RouteDepthTracker.depth]),
//   * the topmost route is a router-owned page — nothing imperative
//     (sanctioned sibling screen, sheet, dialog) covers it
//     ([TopRouteKindObserver.topRouteIsRouterPage]).
//
// The second half of NEW-C — tap-active-tab scroll-to-top with
// `kHouseSpring` + the already-here lift — lives at depth 0 in the shell
// ([NavRetapController], wired in MainWrapper), not here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/back_navigation.dart';
import 'package:azaman/router/route_depth.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

/// Human titles for the contextual bar, keyed by GoRouter route name.
///
/// The bar shows the CURRENT page's title; the breadcrumb's last name is
/// the current page. Unknown names fall back to the prettified route name
/// (segments split on '-', capitalised) — never an invented label.
abstract final class AzRouteTitles {
  static const Map<String, String> _titles = {
    AzRouteNames.home: 'Home',
    AzRouteNames.notifications: 'Notifications',
    AzRouteNames.dispute: 'Dispute',
    AzRouteNames.settings: 'Settings',
    AzRouteNames.profileEdit: 'Edit Profile',
    AzRouteNames.accountActivity: 'Account Activity',
    AzRouteNames.accountDelete: 'Delete Account',
    AzRouteNames.support: 'Your messages',
    AzRouteNames.supportConversation: 'Azaman support',
    AzRouteNames.transactions: 'Transactions',
    AzRouteNames.friends: 'Friends',
    AzRouteNames.messages: 'Messages',
    AzRouteNames.referral: 'Referral',
    AzRouteNames.contacts: 'Contacts',
    AzRouteNames.azmAuction: 'Auction',
    AzRouteNames.savings: 'Savings',
    AzRouteNames.deposit: 'Add Cash',
    AzRouteNames.susuHub: 'Susu',
    AzRouteNames.proofOfResidency: 'Proof of Residency',
    AzRouteNames.susuInvite: 'Susu Invite',
    AzRouteNames.susuDetail: 'Susu Group',
    AzRouteNames.susuContract: 'Susu Contract',
    AzRouteNames.susuPositionPicker: 'Choose Your Position',
    AzRouteNames.susuCompletion: 'Susu Completion',
    AzRouteNames.businessMarketHome: 'Business Portal',
    AzRouteNames.checkinQr: 'Check-in QR',
    AzRouteNames.businessCheckin: 'Check-ins',
    AzRouteNames.transitTrips: 'Transit Trips',
    AzRouteNames.businessTransitTrips: 'Transit Trips',
    AzRouteNames.transitSeatSelection: 'Select Seats',
    AzRouteNames.hotelBooking: 'Book a Room',
    AzRouteNames.dineInTab: 'Dine In',
    AzRouteNames.businessStories: 'Stories',
    AzRouteNames.businessMarketOrders: 'Orders',
    AzRouteNames.businessMarketInvoices: 'Invoices',
    AzRouteNames.invoiceDetail: 'Invoice',
    AzRouteNames.payOutside: 'Payment',
    AzRouteNames.shoppingCode: 'My shopping code',
    AzRouteNames.tillBasket: 'Your basket',
    AzRouteNames.tillReceipt: 'Receipt',
    AzRouteNames.paymentsToCheck: 'Payments to check',
    AzRouteNames.paymentToCheck: 'Payment',
    AzRouteNames.businessPeople: 'People',
    AzRouteNames.businessShifts: 'Shifts',
    AzRouteNames.businessSales: 'Sales',
    AzRouteNames.businessMoney: 'Money',
    AzRouteNames.businessWages: 'Wages',
    AzRouteNames.businessGuests: 'Guest book',
    AzRouteNames.businessVisitors: 'Visitors',
    AzRouteNames.businessInvoices: 'Invoices',
    AzRouteNames.businessStock: 'Stock',
    AzRouteNames.businessFuel: 'Fuel and prices',
    AzRouteNames.businessChats: 'Customer chats',
    AzRouteNames.businessVehicles: 'Vehicles',
    AzRouteNames.businessTrips: 'Trips',
    AzRouteNames.businessRooms: 'Rooms',
    AzRouteNames.businessRequest: 'Request',
    AzRouteNames.businessGoods: 'What we sell',
    AzRouteNames.businessPlace: 'Your place',
    AzRouteNames.businessService: 'Tables and kitchen',
    AzRouteNames.businessOrders: 'Store orders',
    AzRouteNames.businessReviews: 'Reviews',
    AzRouteNames.businessNews: 'News',
    AzRouteNames.businessPage: 'Your page',
    AzRouteNames.businessMarketDashboard: 'Dashboard',
    AzRouteNames.businessSearch: 'Search',
    AzRouteNames.savedBusinesses: 'Saved Places',
    AzRouteNames.businessRegister: 'Open a business',
    AzRouteNames.businessNotifications: 'Notifications',
    AzRouteNames.businessProducts: 'Products',
    AzRouteNames.businessProfile: 'Business Profile',
    AzRouteNames.workerHub: 'Work',
    AzRouteNames.workerShifts: 'My Shifts',
    AzRouteNames.workerPayroll: 'Payroll',
    AzRouteNames.workerTeam: 'My Team',
    AzRouteNames.workerTimeOff: 'Time Off',
    AzRouteNames.workerFeedback: 'Feedback',
    AzRouteNames.workerEwa: 'Earned Wage Access',
    AzRouteNames.workerSwaps: 'Shift Swaps',
    AzRouteNames.storefrontStaking: 'Storefront Staking',
    AzRouteNames.storefront: 'Storefront',
    AzRouteNames.storefrontDiscovery: 'Discover',
    AzRouteNames.storefrontOrderHistory: 'Order History',
    AzRouteNames.universalSearch: 'Search',
    AzRouteNames.spendingInsights: 'Spending Insights',
    AzRouteNames.roundUpSavings: 'Round-Up Savings',
    AzRouteNames.closeFriends: 'Close Friends',
    AzRouteNames.storyCamera: 'New Story',
    AzRouteNames.storyEditor: 'Story Editor',
    AzRouteNames.storyAnalytics: 'Story Analytics',
    AzRouteNames.storyCreation: 'New Story',
    AzRouteNames.loyaltyCards: 'Loyalty Cards',
    AzRouteNames.notificationPreferences: 'Notifications',
    AzRouteNames.messageSearch: 'Search Messages',
    AzRouteNames.walletPass: 'Wallet',
    AzRouteNames.orderTracking: 'Track Order',
    AzRouteNames.vaultYield: 'Vault Yield',
  };

  /// The display title for a route name, prettified when unknown.
  static String titleOf(String? routeName) {
    if (routeName == null || routeName.isEmpty) return '';
    final known = _titles[routeName];
    if (known != null) return known;
    return routeName
        .split('-')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}

/// The app-scoped shell signal bus between the imperative shell
/// ([MainWrapper], below pushed routes) and this band (above them).
///
/// The shell ENGAGES on mount and DISENGAGES on dispose and publishes its
/// active tab on every switch; the band reads engagement for visibility.
/// (PR-B: the band no longer reopens a tab pill, so no tab requests flow
/// here any more. The API is kept for the shell's engagement seam.)
class AppShellBus extends ChangeNotifier {
  /// The Marketplace tab's index in the shell.
  static const int marketplaceTab = 2;

  bool _engaged = false;
  int _activeTab = 0;
  void Function(int)? _onTabRequest;

  /// Whether the shell is mounted (visible or covered by pushed routes).
  bool get engaged => _engaged;

  /// The shell's currently active tab (Home 0 · Chat 1 · Marketplace 2).
  int get activeTab => _activeTab;

  // Mounting and disposing the shell can happen mid-build. The other
  // chrome lives beside the navigator and cannot rebuild in that phase.
  void _publish() {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }

  void engage({required void Function(int) onTabRequest, int initialTab = 0}) {
    _onTabRequest = onTabRequest;
    _activeTab = initialTab;
    _engaged = true;
    _publish();
  }

  void disengage() {
    _onTabRequest = null;
    _engaged = false;
    _publish();
  }

  /// The shell publishes its tab on every switch.
  void setActiveTab(int tab) {
    if (tab == _activeTab || !_engaged) return;
    _activeTab = tab;
    _publish();
  }

  /// The band asks the shell to switch tabs (same-index is a no-op in the
  /// shell's handler).
  void requestTab(int tab) => _onTabRequest?.call(tab);

  /// Test-only: the singleton survives across tests.
  @visibleForTesting
  void debugReset() {
    _engaged = false;
    _activeTab = 0;
    _onTabRequest = null;
    notifyListeners();
  }
}

/// The app-scoped shell bus instance.
final AppShellBus appShellBus = AppShellBus();

/// The contextual nav band. Mount once, above the navigator:
///
///   Stack(children: [navigatorChild, Positioned(left: 0, right: 0,
///     bottom: 0, child: ContextualNavBand())])
class ContextualNavBand extends ConsumerStatefulWidget {
  const ContextualNavBand({super.key});

  /// Whether the band is on screen for [tracker]'s current route. The one
  /// answer shared by the band and by [NavBandInsetHost], so the page's inset
  /// can never disagree with what is drawn.
  ///
  /// The band is hidden while the soft keyboard is open ([keyboardOpen]). The
  /// keyboard covers the bottom of the screen anyway, and a band that rode up
  /// with it (some phones resize the window) would sit on the very buttons the
  /// keyboard leaves visible, so it steps aside until the keyboard closes.
  static bool isVisible(
    RouteDepthTracker tracker, {
    bool keyboardOpen = false,
  }) =>
      !keyboardOpen &&
      appShellBus.engaged &&
      (topRouteObserver.marketLabel != null ||
          (tracker.depth >= 1 &&
              // Work has its own tab bar and back control, even on a router push.
              tracker.routeNames.lastOrNull != AzRouteNames.workerHub &&
              topRouteObserver.topRouteIsRouterPage));

  /// The band's full height from the bottom edge of the screen, including the
  /// gap under it: the bar itself plus the safe area (or the resting margin on
  /// a device with no safe area).
  static double heightFor(double systemBottom) =>
      NavScrollCompression.expandedHeight +
      (systemBottom > 0 ? systemBottom + AzSpace.sm : AzSpace.lg);

  @override
  ConsumerState<ContextualNavBand> createState() => _ContextualNavBandState();
}

class _ContextualNavBandState extends ConsumerState<ContextualNavBand> {
  AzamanColors get _colors => ref.watch(themeProvider.select((t) => t.colors));

  bool _visible(RouteDepthTracker tracker, {required bool keyboardOpen}) =>
      ContextualNavBand.isVisible(tracker, keyboardOpen: keyboardOpen);

  /// The back chevron runs the app's ONE back contract (PR-B): transient
  /// surfaces first, then the owning navigator's topmost route, then the
  /// honest root fallback. While the band is interactive the topmost route
  /// is a router page, so this pops exactly one router page per press; the
  /// shared contract keeps the visible control and the platform back
  /// gesture on the same route-stack behavior. See
  /// router/back_navigation.dart for the precedence.
  void _onBack() {
    AzamanHaptics.navigation();
    AzBackNavigation.handleBack(context);
  }

  /// Inside a category the title opens the same picker as the Marketplace
  /// tab. The band sits above the navigator, so the sheet uses the observed
  /// navigator's own context.
  void _onTitle() {
    final navigator = topRouteObserver.navigator;
    if (navigator == null) return;
    AzamanHaptics.navigation();
    showMarketplaceCategories(navigator.context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final tracker = RouteDepthTrackerHost.of(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final reduce = !AzMotion.of(context).travel;
    final presence = reduce ? Duration.zero : MotionTokens.control;

    // The band mounts ABOVE the navigator (MaterialApp.builder), where no
    // route Scaffold can supply a Material ancestor for its InkWells. It
    // carries its own transparent sheet so it works at any mount depth.
    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: Listenable.merge([tracker, appShellBus, topRouteObserver]),
        builder: (context, _) {
          final visible = _visible(tracker, keyboardOpen: keyboardOpen);
          return IgnorePointer(
            ignoring: !visible,
            child: AnimatedSlide(
              offset: visible ? Offset.zero : const Offset(0, 1.4),
              duration: presence,
              curve: MotionTokens.enter,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: presence,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom:
                        ContextualNavBand.heightFor(bottom) -
                        NavScrollCompression.expandedHeight,
                  ),
                  child: _buildBar(context, tracker),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// A centred title with an independent back target.
  Widget _buildBar(BuildContext context, RouteDepthTracker tracker) {
    final colors = _colors;
    final category = topRouteObserver.marketLabel;
    final title =
        category ??
        AzRouteTitles.titleOf(
          tracker.routeNames.isEmpty ? null : tracker.routeNames.last,
        );
    return Padding(
      key: const Key('contextual-nav-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SizedBox(
        height: NavScrollCompression.expandedHeight,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Material(
                shape: const CircleBorder(),
                color: colors.card,
                clipBehavior: Clip.antiAlias,
                child: _BandIconAction(
                  key: const Key('contextual-nav-back'),
                  icon: HugeIconsStroke.arrowLeft01,
                  semanticLabel: 'Go back',
                  onTap: _onBack,
                  iconColor: colors.textPrimary,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 64),
              child: Material(
                color: colors.card,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: Semantics(
                  button: category != null,
                  hint: category == null ? null : 'Choose another category',
                  child: InkWell(
                    onTap: category == null ? null : _onTitle,
                    child: Container(
                      key: const Key('contextual-nav-title'),
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      alignment: Alignment.center,
                      width: 184,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              textAlign: TextAlign.center,
                              style: AzText.title.copyWith(
                                color: colors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (category != null) ...[
                            const SizedBox(width: 6),
                            Icon(
                              HugeIconsStroke.arrowUp01,
                              size: 16,
                              color: colors.textSecondary,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A square icon action inside the contextual bar (56×62 — the pill's full
/// height, comfortably above the 48px minimum target).
class _BandIconAction extends StatelessWidget {
  const _BandIconAction({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    required this.iconColor,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: AzRadius.brPill,
        child: SizedBox(
          width: 56,
          height: NavScrollCompression.expandedHeight,
          child: Center(child: Icon(icon, size: 22, color: iconColor)),
        ),
      ),
    );
  }
}

/// Wraps the navigator so every router page sees the band's footprint in its
/// MediaQuery bottom padding while the band is showing.
///
/// The band is mounted above the navigator ([NavBandChrome]) and floats over
/// whatever page is on top. Without this, a page lays itself out to the full
/// screen and its last buttons end up under the band. See
/// theme/nav_band_clearance.dart for the contract.
class NavBandInsetHost extends StatefulWidget {
  const NavBandInsetHost({super.key, required this.child});

  /// Breathing room between a page's last control and the band's top edge.
  static const double gap = AzSpace.sm;

  /// Test-only: switches the inset off, which reproduces the app as it was
  /// before the inset existed (the audit's "before" measurement, and a web
  /// build made with `--dart-define=AZ_NAV_INSET_OFF=true` for comparisons).
  @visibleForTesting
  static bool debugInsetEnabled = !const bool.fromEnvironment(
    'AZ_NAV_INSET_OFF',
  );

  final Widget child;

  @override
  State<NavBandInsetHost> createState() => _NavBandInsetHostState();
}

class _NavBandInsetHostState extends State<NavBandInsetHost> {
  RouteDepthTracker? _tracker;

  Listenable get _signals =>
      Listenable.merge([_tracker!, appShellBus, topRouteObserver]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tracker = RouteDepthTrackerHost.of(context);
    if (identical(tracker, _tracker)) return;
    if (_tracker != null) _signals.removeListener(_onSignal);
    _tracker = tracker;
    _signals.addListener(_onSignal);
  }

  @override
  void dispose() {
    if (_tracker != null) _signals.removeListener(_onSignal);
    super.dispose();
  }

  /// The router and the shell announce themselves while the frame is still
  /// being built (the shell engages in its initState); this host sits ABOVE
  /// them, so it may not be marked dirty then. It rebuilds right after.
  void _onSignal() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final visible =
        NavBandInsetHost.debugInsetEnabled &&
        ContextualNavBand.isVisible(
          _tracker!,
          keyboardOpen: mq.viewInsets.bottom > 0,
        );
    // While the keyboard is open the band is hidden (see
    // [ContextualNavBand.isVisible]), so the page needs no room for it.
    final band = visible
        ? ContextualNavBand.heightFor(mq.padding.bottom) + NavBandInsetHost.gap
        : 0.0;
    final padding = mq.padding.copyWith(
      bottom: band > mq.padding.bottom ? band : mq.padding.bottom,
    );
    final viewPadding = mq.viewPadding.copyWith(
      bottom: band > mq.viewPadding.bottom ? band : mq.viewPadding.bottom,
    );
    return NavBandInsetScope(
      height: band,
      outerPadding: mq.padding,
      outerViewPadding: mq.viewPadding,
      child: MediaQuery(
        data: mq.copyWith(padding: padding, viewPadding: viewPadding),
        child: widget.child,
      ),
    );
  }
}

/// The app's bottom chrome mount: the navigator (with its band inset) and the
/// contextual band floating over it. main.dart mounts this in the
/// MaterialApp builder; the clearance audit mounts the very same widget, so a
/// test can never look at a different arrangement from the one that ships.
class NavBandChrome extends StatelessWidget {
  const NavBandChrome({
    super.key,
    required this.child,
    this.overlays = const <Widget>[],
  });

  final Widget child;

  /// Extra paint-nothing or full-bleed layers that ride in the same stack.
  final List<Widget> overlays;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NavBandInsetHost(child: child),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ContextualNavBand(),
        ),
        ...overlays,
      ],
    );
  }
}
