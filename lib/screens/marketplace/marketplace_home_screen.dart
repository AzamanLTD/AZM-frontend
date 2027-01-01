import 'package:azaman/marketplace/portholes/entrance_fold.dart';
import 'ride_search_screen.dart';
// lib/screens/marketplace/marketplace_home_screen.dart
// =============================================================================
// AZAMAN — MARKETPLACE HOME SCREEN (Redesign, 2026-07-04)
//
// Structure (top → bottom):
//   UPPER PANEL (the mode's tone: white in light, near-black in dark)
//     _header()            — bold "Marketplace" title + store / orders /
//                             list-map actions
//     _topSearch()         — one clean rounded search field bound to the
//                             AUTHORITATIVE marketplace search provider
//     stories rail         — scroll-collapsing (Telegram-style)
//   LOWER AREA (the chosen card colour's tone, as on Home)
//     _controlRow()        — Places | Items · Mix · Near you
//     Expanded(_listMode() / _mapMode() / _mixMode())
//
// The shell opens categories from the Marketplace pill. Standalone pages have no
// bottom category strip, dial or grid (owner, 16 Dec 2026).
// All list items are BusinessResultCard (Workstream D): the body opens
// the business profile directly; the avatar opens the action panel. There
// is no inline accordion in the feed.
// =============================================================================

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/config.dart';
import 'package:azaman/router/top_route_observer.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/marketplace/shop/shop_fit_notes.dart';
import 'package:azaman/theme/print_field.dart';
import 'package:azaman/providers/presence_session_controller.dart'
    show presenceVisibleProvider;
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/widgets/home/nearby_presence_card.dart';
import 'package:azaman/providers/money_access_provider.dart'
    show moneyAccessProvider;
import 'package:azaman/providers/cart_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'package:azaman/widgets/top_edge_fade.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show StoreCrest, StoreWaterline;
import 'package:azaman/widgets/azaman_empty_state.dart';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/notification_pull_down.dart';
import 'package:azaman/widgets/marketplace/discovery/category_rooms.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:azaman/marketplace/browse/browse_card.dart';
import 'package:azaman/marketplace/browse/browse_feed.dart';
import 'package:azaman/marketplace/browse/browse_providers.dart';
import 'package:azaman/marketplace/browse/tilted_carousel.dart';
import 'package:azaman/marketplace/portholes/category_art.dart';
import 'package:azaman/providers/nearby_scan_triggers.dart';
import 'package:azaman/providers/nearby_presence_controller.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/marketplace/shop/recent_shop_visits.dart';
import 'package:azaman/providers/nav_page_focus.dart';
import 'package:azaman/providers/marketplace_search_binding.dart';
import 'package:azaman/services/marketplace_booking_service.dart'
    show marketplaceBookingServiceProvider;
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/stories/story_rail_collapse.dart';
import 'package:azaman/widgets/stories/story_morph_overlay.dart';
import 'package:azaman/widgets/stories/story_rail_slot.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart'
    show StoryRailCompact;
import 'package:azaman/providers/marketplace_extensions_provider.dart'
    show followingListProvider;
import 'package:azaman/widgets/story_ring.dart' show StoryRingCounts;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/story_viewer_screen.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';
import 'package:azaman/widgets/marketplace/follow_onboarding_sheet.dart';
import 'package:azaman/widgets/marketplace/follow_onboarding_spotlight.dart';
import 'package:azaman/marketplace/mix/mix_models.dart';
import 'package:azaman/providers/marketplace_mix_provider.dart';
import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/marketplace_control_row.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_feed_surface.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_local_first_rails.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_taxonomy_bubble_rail.dart';
import 'package:azaman/widgets/marketplace/marketplace_status_rail.dart';
import 'package:azaman/widgets/marketplace/nearby_outcome.dart';
import 'package:azaman/widgets/marketplace/nearby_map.dart';
import 'package:azaman/widgets/marketplace/nearby_business_row.dart';
import 'package:azaman/services/nearby_location_tracker.dart';
import 'package:azaman/services/nearby_location_resolver.dart';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_fit_text.dart';

enum _ViewMode { list, map }

enum _SortMode { nearest, newest }

class MarketplaceHomeScreen extends ConsumerStatefulWidget {
  const MarketplaceHomeScreen({
    super.key,
    this.initialCategory,
    this.categoriesInNavigation = false,
    this.locationResolver = const PlatformNearbyLocationResolver(),
  });

  /// Wire value of the vertical to open with: `'RETAIL'`, `'FOOD_BEVERAGE'`,
  /// `'LOGISTICS'`, `'HOSPITALITY'` or `'REAL_ESTATE'` (the wire the in-app
  /// hotel launcher itself sends for Hotels). `null` or an unknown value opens
  /// the marketplace unfiltered ("All").
  ///
  /// Added for the TASK-010b vertical launcher and future deep links.
  final String? initialCategory;

  /// Standalone discovery routes have no shell nav and retain inline access.
  final bool categoriesInNavigation;

  /// One-shot location resolution (services check + permission dance +
  /// current position). Injectable so the resolve STATE MACHINE is
  /// widget-testable — the geolocator futures hang forever in tests.
  final NearbyLocationResolver locationResolver;

  @override
  ConsumerState<MarketplaceHomeScreen> createState() =>
      _MarketplaceHomeScreenState();
}

class _MarketplaceHomeScreenState extends ConsumerState<MarketplaceHomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _scrollCtrl = ScrollController();

  /// How far the page has scrolled, held at [_scrollReach]: past it the story
  /// row and the entrance hero are folded away and nothing follows the
  /// finger, so the notifier goes quiet and only the listings move. Listened
  /// to by the small parts that fold, never by the page: the page is large,
  /// and rebuilding it on every scroll step is what made it stutter.
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);
  double get _scrollReach =>
      _entranceVertical == null ? StoryRailCollapse.travelPx : _heroHeight;

  /// The banner's height. One for the whole of Shop and Eat, whatever is in
  /// it: changing sides, or pictures arriving, never moves the page.
  double get _heroHeight =>
      _browseCategory == null ? kEntranceHeroHeight : kTiltedCarouselHeight;

  /// The things side turns real pictures at the top; the places side, and a
  /// page without enough of them, has the drawn banner.
  bool get _picturesOnTop => _browsing && _banner.isNotEmpty;

  /// What turns there: what people buy most lately, then the best of the rest.
  List<BrowseCard> _banner = const [];

  // ── THE PICTURE FEED (Shop and Eat) ──────────────────────────────────────
  // Loading a product feed must never switch away from the first tab.
  bool _placesChosen = true;
  bool _stayEvents = false;

  String? get _browseCategory =>
      browseCategories.contains(_entranceVertical?.wire)
      ? _entranceVertical!.wire
      : null;

  BrowsePhase _browsePhase = BrowsePhase.none;

  /// The picture feed is what the lower area shows now.
  bool get _browsing =>
      _browsePhase == BrowsePhase.ready &&
      !_placesChosen &&
      !_mixActive &&
      !_nearYouActive &&
      _viewMode == _ViewMode.list;

  BrowseNotifier get _browse =>
      ref.read(browseFeedProvider(_browseCategory!).notifier);

  /// Everything that moves the story row: the scroll and the explicit pin.
  late final Listenable _storyMotion = Listenable.merge([
    _scrollOffset,
    _storyPinCtrl,
  ]);

  /// The top search field. The provider owns the text; the controller
  /// mirrors it (so a clear from anywhere empties the field).
  late final TextEditingController _searchCtrl;
  late final FocusNode _searchFocus;

  // ── WORKSTREAM F1 — the EXPLICIT story-rail expansion state ──────────────
  //
  // The collapsed affordance used to `_scrollCtrl.animateTo(0)`: tapping the
  // stories strip while scrolled down DRAGGED THE FEED BACK TO THE TOP,
  // destroying the scroll anchor. The pin is the fix: tapping expands the
  // rail IN PLACE (explicit expansion state) while the list scrolls DOWN by
  // exactly the rail's growth, so the first visible results stay visually
  // stationary while the rail slides in over them. The scroll-driven
  // collapse keeps all its authority whenever the pin is not held; the pin
  // hands back seamlessly when the user scrolls the feed to its top (the
  // scroll ratio there is already 1 — no height jump, no opacity pop).
  late final AnimationController _storyPinCtrl;
  late final CurvedAnimation _storyPinCurve;
  bool _storyPinHeld = false;

  /// The collapsed stories' place in the header (title row) and the row
  /// right under it, where they open: the shared story morph flies between
  /// the two, as it does in Chat.
  final GlobalKey _storyStackKey = GlobalKey(debugLabel: 'market_story_stack');
  final GlobalKey _storySlotKey = GlobalKey(debugLabel: 'market_story_slot');
  final ScrollController _storyRowScroll = ScrollController();
  // Live results while typing: debounce the already-updated provider text
  // into the existing search plumbing.
  Timer? _debounce;

  // Category filter — wire value string (null = All)
  String? _selectedCategory;

  /// The category picked on the map, where the page itself has none.
  String? _mapCategory;
  String? get _nearbyCategory =>
      _selectedCategory ?? (_viewMode == _ViewMode.map ? _mapCategory : null);

  // Story height is driven by scroll offset — no manual toggle needed.
  // At offset 0: fully expanded (96px). At offset 96: fully collapsed (0px).

  // ── NEAR YOU / MAP SPLIT (Programme G2/G3) ────────────────────────────────
  // Near You and Map are SEPARATE controls with SEPARATE state:
  //   • `_nearYouActive` governs the proximity FEED — the list renders the
  //     distance-ordered nearby results while it is on, and returns to the
  //     untouched normal search list when it goes off (the plain list keeps
  //     its provider state: nothing re-fires, nothing is lost).
  //   • `_viewMode` (list/map, the view segmented control) governs the
  //     GEOGRAPHIC surface. The pill no longer switches the view.
  bool _nearYouActive = false;

  /// True when the proximity feed was co-activated BY MIX (Workstream H):
  /// exiting Mix then restores the pre-Mix near-you state exactly — a
  /// user who explicitly enabled Near You first keeps it on exit.
  bool _nearYouFromMix = false;

  /// Foreground-only position stream (started only while a proximity
  /// consumer is active and the app is foregrounded; stopped on exit,
  /// toggle-off and app pause — late events are dropped by the tracker's
  /// generation guard).
  NearbyLocationTracker? _nearbyTracker;

  /// The position the last nearby request was fired from — the
  /// significant-move re-fire baseline.
  Position? _lastFiredPosition;

  // View / sort / filter state
  _ViewMode _viewMode = _ViewMode.list;
  // Preserve chronological ordering for lists and distance ordering on maps.
  _SortMode _sort = _SortMode.newest;

  // MARKETPLACE MIX — the in-place cross-store mode. Toggled by the Mix
  // button INSIDE this screen; NO route is pushed. While active the feed
  // below the category selector is the cross-store discovery feed.
  bool _tripsOpen = false;
  bool _mixActive = false;

  /// The category selection before Mix was entered — restored on exit so
  /// the normal marketplace view returns exactly as it was (the list
  /// beneath never changed, so no re-fire is needed).
  String? _preMixDialWire;

  /// True while the in-place items feed is limited to this entrance's
  /// vertical (the Items side of Places | Items); false for the Mix shuffle
  /// across every vertical.
  bool _mixScoped = false;

  // Location
  Position? _position;
  bool _resolvingLocation = false;
  String? _locationError;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  // The shell Scaffold consumes the keyboard inset before building its tabs.
  // Track only open/closed changes so the page does not rebuild on every
  // animation frame of the keyboard.
  bool _keyboardOpen = false;

  // Shell tabs remain mounted offstage. Only the foreground root owns
  // discovery, and a covered route must not retain a pending result.
  bool _presenceActive = false;
  bool _visible = false;
  bool _foreground = true;
  void _syncDiscovery() {
    if (!mounted || !_hubRoot) return;
    final active = _visible && _foreground;
    if (_presenceActive == active) return;
    _presenceActive = active;
    if (active) {
      NearbyScanTriggers(ref: ref).onMarketplaceEntered();
    } else {
      ref.read(nearbyPresenceControllerProvider.notifier).cancel();
      _nearbyTracker?.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncDiscovery());
    _keyboardOpen = View.of(context).viewInsets.bottom > 0;
  }

  @override
  void didChangeMetrics() {
    final open = View.of(context).viewInsets.bottom > 0;
    if (open != _keyboardOpen) setState(() => _keyboardOpen = open);
  }

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    // Seed the category BEFORE the first post-frame search, so a launcher or a
    // deep link lands on an already-filtered marketplace rather than flashing
    // "All" and then filtering a frame later.
    _selectedCategory = _validatedInitialCategory();
    _searchCtrl = TextEditingController(
      text: ref.read(marketplaceSearchProvider).text,
    );
    _searchFocus = FocusNode()
      ..addListener(() {
        if (mounted) _binding.onFocus(_searchFocus.hasFocus);
      });
    _scrollCtrl.addListener(_onScroll);
    _scrollCtrl.addListener(() {
      if (_scrollCtrl.hasClients) {
        // WORKSTREAM F1 — the pin hands back to the scroll-driven grammar
        // exactly when the feed returns to its top; there the scroll ratio
        // is already 1, so this is a seamless handoff, never a jump.
        if (_storyPinHeld &&
            _scrollCtrl.offset <= 0.5 &&
            _storyPinCtrl.value >= 1) {
          _storyPinHeld = false;
          _storyPinCtrl.value = 0;
        }
        _scrollOffset.value = math.min(_scrollCtrl.offset, _scrollReach);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_showHub) _fireSearch();
      // The last banner shows at once while a fresh one is asked for.
      if (_browseCategory case final category? when _banner.isNotEmpty) {
        ref.invalidate(browseCarouselProvider(category));
      }
      // Prefetch the signed-in user's own business profile so the
      // Register/Your-Business FAB shows the correct state immediately
      // instead of waiting on whatever triggered it before (opening the
      // settings drawer, which the user may never do on this screen).
      final biz = ref.read(myBusinessProvider);
      if (!biz.hasLoaded && !biz.isLoading) {
        ref.read(myBusinessProvider.notifier).load();
      }
    });
    // FOREGROUND-ONLY LOCATION (G3): no location permission is requested at
    // Marketplace open. The permission ask happens in context — when the
    // user engages Near You (or the map resolves its camera) — and the
    // position stream that follows runs only while the consuming surface is
    // active and the app is foregrounded.
    WidgetsBinding.instance.addObserver(this);
    _storyPinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    // The rail's growth and the list's compensation scroll run on the SAME
    // curve and duration, so the visible content stays anchored.
    _storyPinCurve = CurvedAnimation(
      parent: _storyPinCtrl,
      curve: Curves.easeOut,
    );
  }

  // ── App lifecycle: the location stream is FOREGROUND-ONLY ────────────────
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncDiscovery();
    final streamConsumerActive =
        _visible && (_nearYouActive || _viewMode == _ViewMode.map);
    if (state == AppLifecycleState.resumed) {
      if (streamConsumerActive) _startNearbyUpdates();
    } else if (state != AppLifecycleState.inactive) {
      // paused / hidden / detached — never keep a location stream alive
      // outside the foreground.
      _nearbyTracker?.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nearbyTracker?.dispose();
    _debounce?.cancel();
    _searchFocus.dispose();
    _searchCtrl.dispose();
    _storyPinCurve.dispose();
    _storyPinCtrl.dispose();
    _scrollCtrl.dispose();
    _scrollOffset.dispose();
    _storyRowScroll.dispose();
    super.dispose();
  }

  // ── Unified search state (Overhaul 02 §4) ─────────────────────────────────

  MarketplaceSearchBinding get _binding => MarketplaceSearchBinding(ref);

  /// The committed query text — read from the provider, never from the
  /// controller, so the in-pill search (when it lands) and this screen agree.
  bool get _hubRoot =>
      widget.categoriesInNavigation && _entranceVertical == null;
  bool get _showHub =>
      _hubRoot &&
      _query.isEmpty &&
      _viewMode == _ViewMode.list &&
      !_nearYouActive;

  String get _query => ref.read(marketplaceSearchProvider).text.trim();

  bool get _searchActive => ref.read(marketplaceSearchProvider).isActive;

  /// Wire values a launcher or deep link may use to open the marketplace with a
  /// vertical already selected. Includes `REAL_ESTATE` because that is the wire
  /// the hotel launcher itself sends for Hotels.
  static const Set<String> _launchableCategoryWires = <String>{
    'FOOD_BEVERAGE',
    'RETAIL',
    'LOGISTICS',
    'HOSPITALITY',
    'REAL_ESTATE',
  };

  /// Normalises [MarketplaceHomeScreen.initialCategory] into a wire the marketplace
  /// already understands, or `null` for "open unfiltered".
  ///
  /// Why an allowlist rather than `BusinessCategories.fromWire`: `fromWire`
  /// does not model `REAL_ESTATE` and falls back to `OTHER` (see F-029), so
  /// round-tripping a hotel launch through it would mislabel the result. The
  /// allowlist accepts exactly what the app itself can send today, and nothing
  /// else — an unrecognised value is a caller bug, not a licence to guess.
  String? _validatedInitialCategory() {
    final wire = widget.initialCategory;
    if (wire == null || wire.trim().isEmpty) return null;
    final normalised = wire.trim().toUpperCase();
    return _launchableCategoryWires.contains(normalised) ? normalised : null;
  }

  // ── Query plumbing ─────────────────────────────────────────────────────────

  void _onScroll() {
    if (_showHub) return;
    if (!_browsing &&
        _viewMode == _ViewMode.list &&
        _scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 320) {
      if (_nearYouActive) {
        ref.read(nearbySearchProvider.notifier).loadMore();
      } else {
        ref.read(businessSearchProvider.notifier).loadMore();
      }
    }

    // Story expand/collapse is now handled via NotificationListener
    // (UserScrollNotification) in the build method — see _handleScrollNotification.
  }

  // Story expand/collapse is driven directly by [_storyMotion].
  // No manual toggle or direction detection needed — the height
  // interpolates smoothly with scroll position, just like Telegram.

  /// The search field sits at the top of this screen and writes to the
  /// AUTHORITATIVE provider through the SAME [MarketplaceSearchBinding]
  /// seam — no second search provider exists. The screen reacts to text
  /// changes with its existing debounced plumbing (live results while
  /// typing). Called from build via `ref.listen`.
  void _onProviderTextChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _fireSearch);
  }

  void _fireSearch() {
    if (!mounted || _showHub) return;
    if (_mixActive) {
      if (_stayEvents && _mixScoped) return;
      ref.read(marketplaceMixProvider.notifier).searchItems(_query);
      if (_nearYouActive) _fireNearby();
      return;
    }
    // The proximity feed follows the SAME committed query + category —
    // a typed search inside Near You re-fires the nearby search, it does
    // not silently drop the user back to the plain list.
    if (_nearYouActive || _viewMode == _ViewMode.map) {
      _fireNearby();
      return;
    }
    if (_browsePhase == BrowsePhase.ready) _browse.search(_query);
    ref
        .read(businessSearchProvider.notifier)
        .search(_query, category: _selectedCategory);
  }

  Future<void> _fireNearby() async {
    final pos = _position;
    if (pos == null) {
      await _resolveLocation();
      return;
    }
    _lastFiredPosition = pos;
    ref
        .read(nearbySearchProvider.notifier)
        .searchNearby(
          lat: pos.latitude,
          lng: pos.longitude,
          q: _query.isEmpty ? null : _query,
          category: _nearbyCategory,
        );
  }

  Future<void> _resolveLocation() async {
    setState(() {
      _resolvingLocation = true;
      _locationError = null;
    });
    try {
      final pos = await widget.locationResolver.resolve();
      if (!mounted) return;
      setState(() {
        _position = pos;
        _resolvingLocation = false;
      });
      _lastFiredPosition = pos;
      ref
          .read(nearbySearchProvider.notifier)
          .searchNearby(
            lat: pos.latitude,
            lng: pos.longitude,
            q: _query.isEmpty ? null : _query,
            category: _nearbyCategory,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resolvingLocation = false;
        _locationError = plainError(e);
      });
    }
  }

  // ── Near You control (G2): a SEPARATE toggle from the map ──────────────────

  /// Toggles the proximity feed. ON: resolves location (asking permission
  /// in context if needed), starts the foreground-only significant-move
  /// stream and fires the nearby search with the CURRENT query + category.
  /// OFF: stops the stream and returns to the normal search list, which
  /// kept its own provider state the whole time — no re-fetch, no lost
  /// scroll, no lost filters.
  void _toggleNearYou() {
    AzamanHaptics.toggle();
    final enabling = !_nearYouActive;
    setState(() => _nearYouActive = enabling);
    if (enabling) {
      _startNearbyUpdates();
      _fireNearby();
    } else {
      _stopNearbyUpdates();
    }
  }

  /// Starts the foreground-only position stream. Idempotent.
  void _startNearbyUpdates() {
    _nearbyTracker ??= NearbyLocationTracker(
      onPosition: _onNearbyPositionUpdate,
    );
    // The map draws where the user is, so it follows more closely.
    _nearbyTracker!.start(precise: _viewMode == _ViewMode.map);
  }

  /// Stops the stream unless the map (a still-active position consumer)
  /// is on screen.
  void _stopNearbyUpdates() {
    if (_viewMode == _ViewMode.map) return;
    _nearbyTracker?.stop();
  }

  /// Significant-move handler: each event the tracker delivers already
  /// passed its 100 m distanceFilter — re-fire the nearby search from the
  /// NEW position. The provider's generation guard makes the in-flight
  /// response of the previous position irrelevant.
  void _onNearbyPositionUpdate(Position position) {
    if (!mounted) return;
    if (!_nearYouActive && _viewMode != _ViewMode.map) return;
    if (_lastFiredPosition != null) {
      final moved = Geolocator.distanceBetween(
        _lastFiredPosition!.latitude,
        _lastFiredPosition!.longitude,
        position.latitude,
        position.longitude,
      );
      if (moved < 100) {
        // Not a significant move: the results stand, the map's own marker
        // follows.
        if (_viewMode == _ViewMode.map) setState(() => _position = position);
        return;
      }
    }
    setState(() => _position = position);
    _fireNearby();
  }

  void _setViewMode(_ViewMode mode) {
    if (_viewMode == mode) return;
    AzamanHaptics.toggle();
    setState(() {
      _viewMode = mode;
      _sort = mode == _ViewMode.map ? _SortMode.nearest : _SortMode.newest;
    });
    if (mode == _ViewMode.map) {
      // The map is the geographic surface — it keeps the nearby
      // machinery (position + radius-bounded markers) and now also holds
      // the position stream while it is on screen.
      _startNearbyUpdates();
      _fireNearby();
    } else if (_nearYouActive) {
      _startNearbyUpdates(); // back to the list's calmer updates
      if (_mapCategory != null) _fireNearby(); // the list has no map filter
    } else {
      _stopNearbyUpdates();
    }
  }

  // ── Sort + filter (client-side) ─────────────────────────────────────────────

  /// Client-side category match that tolerates the historical hotel launcher
  /// wire value REAL_ESTATE: the backend/demo search already normalizes it to
  /// HOSPITALITY, but a literal equality here would empty the result list.
  bool _categoryMatchesBusiness(
    String businessCategory,
    String selectedCategory,
  ) {
    final actual = businessCategory.trim().toUpperCase();
    final wanted = selectedCategory.trim().toUpperCase();
    if (wanted == 'REAL_ESTATE') {
      return actual == 'HOSPITALITY' || actual == 'REAL_ESTATE';
    }
    return actual == wanted;
  }

  List<BusinessProfile> _applySortFilter(List<BusinessProfile> input) {
    var list = input.where((b) {
      if (_selectedCategory != null &&
          !_categoryMatchesBusiness(b.category, _selectedCategory!)) {
        return false;
      }
      return true;
    }).toList();

    switch (_sort) {
      case _SortMode.newest:
        list.sort((a, b) => b.createdOrEpoch.compareTo(a.createdOrEpoch));
        break;
      case _SortMode.nearest:
        break;
    }
    return list;
  }

  Future<void> _refresh() async {
    if (_showHub) {
      ref.invalidate(stayEventStories);
      ref.invalidate(upcomingEventHotels);
      await Future.wait([
        ref.read(followingListProvider.notifier).load(),
        if (_presenceActive) NearbyScanTriggers(ref: ref).onPullToRefresh(),
      ]);
      return;
    }
    if (_browsing) {
      ref.invalidate(browseCarouselProvider(_browseCategory!));
      return _browse.refresh();
    }
    return ref
        .read(businessSearchProvider.notifier)
        .search(_query, category: _selectedCategory);
  }

  // ── Back + search clear (correction H/I) ────────────────────────────────────
  //
  // Back semantics: a committed search clears first; otherwise the bare
  // marketplace root lets the system back do its thing.

  void _handleBack() {
    if (_tripsOpen) {
      setState(() => _tripsOpen = false);
      return;
    }
    // In-place modes unwind from the inside out: Mix first, then the
    // committed search, then the map, then the system default.
    if (_mixActive) {
      _toggleMixMode();
      return;
    }
    if (_searchActive) {
      _clearSearch();
      return;
    }
    // Nothing is open over the map: back returns to the list.
    _setViewMode(_ViewMode.list);
  }

  /// Items side of Places | Items: the items feed limited to this entrance's
  /// vertical. From the Mix shuffle it narrows to the vertical in place.
  void _showItems({bool rooms = false}) {
    if (_entranceVertical == PortholeVertical.stay) {
      if (_stayEvents == rooms) setState(() => _stayEvents = !rooms);
    }
    if (_browsePhase == BrowsePhase.ready) {
      if (_mixActive) _toggleMixMode();
      _choosePlaces(false);
      return;
    }
    if (_mixActive && _mixScoped) return;
    if (_entranceVertical == PortholeVertical.stay &&
        ref.read(businessSearchProvider).query.isNotEmpty) {
      ref
          .read(businessSearchProvider.notifier)
          .search('', category: 'HOSPITALITY');
    }
    if (!_mixActive) {
      _toggleMixMode(scoped: true);
      return;
    }
    AzamanHaptics.toggle();
    setState(() {
      _mixScoped = true;
      _selectedCategory = _preMixDialWire;
    });
    ref
        .read(marketplaceMixProvider.notifier)
        .selectCategory(
          MixDialCategoryBoundary.dialToMix(_selectedCategory),
          query: _query,
        );
    // While Near you rides along, it narrows with the feed.
    if (_nearYouActive) _fireNearby();
  }

  /// Places or things, where the things are the picture feed.
  void _choosePlaces(bool places) {
    if (_placesChosen == places) return;
    AzamanHaptics.toggle();
    setState(() => _placesChosen = places);
    if (!places) _browse.search(_query);
    // The two sides are two lists: the other one starts at its top.
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
  }

  void _openBrowseItem(BrowseCard card) => context.push(
    Uri(
      pathSegments: ['', 'business', card.bizId],
      queryParameters: {'product': card.id},
    ).toString(),
  );

  /// The Mix pill: the items feed across every vertical. Pressing it while
  /// it is on leaves Mix; from the vertical's Items it widens to every
  /// vertical in place.
  void _showMix() {
    if (!_mixActive) {
      _toggleMixMode();
      return;
    }
    if (!_mixScoped) {
      _toggleMixMode();
      return;
    }
    AzamanHaptics.toggle();
    setState(() {
      _mixScoped = false;
      _selectedCategory = null;
    });
    ref
        .read(marketplaceMixProvider.notifier)
        .selectCategory(null, query: _query);
    if (_nearYouActive) _fireNearby();
  }

  /// Toggles the in-place Mix mode. Entering: the feed is ALL verticals (Mix) or this vertical (Items) and the
  /// unfiltered discovery feed loads (the provider's null category). No
  /// navigation happens — the mode lives inside this screen.
  void _toggleMixMode({bool scoped = false}) {
    AzamanHaptics.toggle();
    if (!_mixActive) {
      _preMixDialWire = _selectedCategory;
      setState(() {
        _mixActive = true;
        _mixScoped = scoped && _selectedCategory != null;
        // Mix shuffles across every vertical; Items stays in this one.
        if (!_mixScoped) _selectedCategory = null;
      });
      if (_stayEvents && _mixScoped) return;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || !_mixActive || (_stayEvents && _mixScoped)) return;
        // Entering Mix defaults to ALL: the UNFILTERED discovery feed (the
        // gateway omits the category parameter entirely).
        await ref
            .read(marketplaceMixProvider.notifier)
            .selectCategory(
              _mixScoped
                  ? MixDialCategoryBoundary.dialToMix(_selectedCategory)
                  : null,
              query: _query,
            );
        // WORKSTREAM H — pressing Mix co-activates Near You when a valid
        // foreground location is ALREADY available. The resolve is SILENT:
        // it never asks for permission, so pressing Mix can't surprise
        // the user with a system prompt. No position → the honest off
        // state; the Near You control remains the explicit ask/retry
        // route. No coordinates are invented and no fake feed loads.
        try {
          final pos = await widget.locationResolver.resolveSilently();
          if (!mounted || !_mixActive) return;
          setState(() {
            _position = pos;
            if (!_nearYouActive) {
              _nearYouActive = true;
              _nearYouFromMix = true;
            }
          });
          _startNearbyUpdates();
          _lastFiredPosition = pos;
          ref
              .read(nearbySearchProvider.notifier)
              .searchNearby(
                lat: pos.latitude,
                lng: pos.longitude,
                q: _query.isEmpty ? null : _query,
                category: _selectedCategory,
              );
        } catch (_) {
          // Silent by design: Mix stays a pure discovery surface. No
          // prompt, no retry loop, no error banner on this path.
        }
      });
    } else {
      final mixOwnedNearYou = _nearYouFromMix;
      setState(() {
        _mixActive = false;
        _stayEvents = false;
        _mixScoped = false;
        // Restore the pre-Mix category selection — the marketplace list
        // underneath never changed, so the view returns exactly as left.
        _selectedCategory = _preMixDialWire;
        // WORKSTREAM H exit restoration: if MIX was what turned the
        // proximity feed on, it turns it back off — the user returns to
        // the exact marketplace they left. An explicitly-enabled Near You
        // survives the Mix round trip.
        if (mixOwnedNearYou) {
          _nearYouActive = false;
          _nearYouFromMix = false;
        }
      });
      if (mixOwnedNearYou) _stopNearbyUpdates();
      if (ref.read(businessSearchProvider).query != _query) _fireSearch();
    }
  }

  /// Opens the OFFERING store from the Mix feed — the only navigation Mix
  /// triggers, and it is the same storefront route the old Mix screen
  /// used (offer identity travels through the real events contract).
  void _openMixStore(MixOffer offer) {
    ref.read(marketplaceMixProvider.notifier).trackOfferTap(offer);
    context.push(
      Uri(
        pathSegments: ['', 'business', offer.bizId],
        queryParameters: _mixScoped && offer.productId.isNotEmpty
            ? {'product': offer.productId}
            : null,
      ).toString(),
    );
  }

  /// Clears the AUTHORITATIVE provider — the top search field mirrors the
  /// committed text out of it, and the results re-fire unfiltered.
  void _clearSearch() {
    AzamanHaptics.toggle();
    _debounce?.cancel();
    _searchFocus.unfocus();
    _binding.clear();
    _fireSearch();
  }

  /// Search-key commit from the top field: records the query in the
  /// provider's recent searches and runs it straight away through this
  /// screen's own plumbing (which keeps the selected category and the
  /// Near You / map mode), instead of waiting for the typing debounce.
  void _submitSearch(String _) {
    _debounce?.cancel();
    ref.read(marketplaceSearchProvider.notifier).submit(fetch: false);
    _fireSearch();
  }

  // ── Root build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // TWO-TONE, as on Home: the upper panel (title, search, stories)
    // follows the MODE — white in light, near-black in dark — and the
    // rest of the screen sits on the lower tone of the user's chosen card
    // colour. The lower widgets read [lowerColors] (also published through
    // [HomePanelScope] for the result cards), so ink stays readable on the
    // coloured ground.
    final theme = ref.watch(themeProvider);
    final typing = _keyboardOpen || MediaQuery.viewInsetsOf(context).bottom > 0;
    final panelColors = homePanelColors(theme);
    final vertical = _entranceVertical;
    if (_browseCategory case final category?) {
      _browsePhase = ref.watch(
        browseFeedProvider(category).select((s) => s.phase),
      );
      ref.listen(browseFeedProvider(category).select((s) => s.phase), (
        _,
        phase,
      ) {
        if (phase != BrowsePhase.ready) return;
        ref.read(browseKnownProvider).add(category);
        // Somebody already reading the places is left where they are.
        if (_scrollCtrl.hasClients && _scrollCtrl.offset > 0) {
          setState(() => _placesChosen = true);
        }
      });
      _banner =
          ref.watch(browseCarouselProvider(category)).valueOrNull ?? const [];
    }
    topRouteObserver.labelMarketRoute(ModalRoute.of(context), vertical?.label);
    final panelFill = _panelFill(panelColors);
    final lowerFill = homeLowerFill(panelColors.isDark, theme.cardVariant);
    final colors = homeLowerColors(theme);

    // The top search field writes to the AUTHORITATIVE provider through
    // [MarketplaceSearchBinding]; the screen reacts to text changes with
    // its existing debounced plumbing, and the field mirrors a clear.
    ref.listen(marketplaceSearchProvider.select((s) => (s.scope, s.text)), (
      _,
      next,
    ) {
      final (scope, text) = next;
      // The underlying page stays mounted while a store filters its own menu.
      // Never send its local terms to the wider Marketplace search.
      if (scope == MarketplaceSearchScope.store) {
        _debounce?.cancel();
        return;
      }
      if (_searchCtrl.text != text) _searchCtrl.text = text;
      _onProviderTextChanged(text);
    });

    final searchActive = ref.watch(
      marketplaceSearchProvider.select((s) => s.isActive),
    );
    // Back semantics (correction H): the marketplace root is ONE result
    // screen. A committed search clears first; otherwise the system back
    // does its normal thing.
    final backCloses =
        searchActive || _mixActive || _tripsOpen || _viewMode == _ViewMode.map;
    final showHub =
        _hubRoot &&
        ref.watch(
          marketplaceSearchProvider.select((s) => s.text.trim().isEmpty),
        ) &&
        _viewMode == _ViewMode.list &&
        !_nearYouActive;

    return AzBackLayer(
      active: backCloses,
      onBack: _handleBack,
      child: Scaffold(
        key: const ValueKey('marketplace-two-tone'),
        backgroundColor: lowerFill,
        // FAB removed — store management moved to the storefront button (item 9)
        body: _DiscoveryColumn(
          content: Stack(
            children: [
              AzPullToRefresh(
                onRefresh: () async {
                  // WORKSTREAM H: with Mix and the co-activated proximity
                  // feed both live, one deliberate pull refreshes BOTH —
                  // never a silent stale half.
                  if (_stayEvents && _mixScoped) {
                    // Event text filters captions locally, so never send it
                    // as a hotel-name query or refresh the products feed.
                    ref.invalidate(stayEventStories);
                    await ref
                        .read(businessSearchProvider.notifier)
                        .search('', category: 'HOSPITALITY');
                  } else if (_mixActive && _nearYouActive) {
                    await Future.wait([
                      ref.read(marketplaceMixProvider.notifier).retry(),
                      _fireNearby(),
                    ]);
                  } else if (_mixActive) {
                    await ref.read(marketplaceMixProvider.notifier).retry();
                  } else if (_viewMode == _ViewMode.list) {
                    if (_entranceVertical == PortholeVertical.stay) {
                      ref.invalidate(staySpotlightProvider);
                    }
                    if (_showUpcomingEvents) {
                      ref.invalidate(stayEventStories);
                    }
                    await (_nearYouActive ? _fireNearby() : _refresh());
                  } else {
                    await _fireNearby();
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── UPPER PANEL: the mode's tone, under the status bar too.
                    // Sliding down anywhere on it draws the notification
                    // centre, as on Home.
                    NotificationPullDown(
                      child: ColoredBox(
                        key: const ValueKey('marketplace-upper-panel'),
                        color: panelFill,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: ToneTide(
                                upper: panelFill,
                                lower: lowerFill,
                                fromBottom: vertical == null ? -5 : -10,
                                anchor: true,
                              ),
                            ),
                            // Owner (8 Dec 2026): the marketplace doodle pack
                            // (the five verticals) on this upper tone, never on
                            // the coloured tone where the listings are.
                            Positioned.fill(
                              child: AzDoodleWallpaper(
                                page: DoodlePage.marketplace,
                                ink: panelColors.textPrimary,
                                // Thinned out to nothing by the search bar's
                                // lower edge: the stories and listings below
                                // start clean.
                                fadeBottom: 64,
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.only(
                                top: MediaQuery.paddingOf(context).top,
                              ),
                              child: HomePanelScope(
                                colors: panelColors,
                                child: TideArrival(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Each row keeps its own layer: while the
                                      // panel folds they slide as finished
                                      // pictures instead of drawing again.
                                      RepaintBoundary(
                                        child: _header(panelColors),
                                      ),
                                      // The open story row: the row directly under
                                      // the collapsed stories (the title's place).
                                      // It opens here and pushes the search field
                                      // and everything under it down. A fixed slot,
                                      // so the search field keeps its element (and
                                      // focus). Stories stay above the selectors
                                      // and feed while Mix is active: Mix is an
                                      // in-place mode of THIS page.
                                      typing
                                          ? const SizedBox.shrink()
                                          : _storyRail(),
                                      // An entrance reached through a porthole
                                      // opens with that vertical's own hero in
                                      // place of the blank upper tone.
                                      // Fixed slots, so the search field keeps
                                      // its element (and focus) when the hero
                                      // folds away during a search.
                                      !typing && _showEntranceHero()
                                          ? ValueListenableBuilder<double>(
                                              valueListenable: _scrollOffset,
                                              builder: (_, _, hero) => ClipRect(
                                                child: Align(
                                                  alignment:
                                                      Alignment.bottomCenter,
                                                  heightFactor: 1 - _fold,
                                                  child: Opacity(
                                                    opacity: 1 - _fold,
                                                    child: hero,
                                                  ),
                                                ),
                                              ),
                                              child: RepaintBoundary(
                                                child: _entranceHero(
                                                  panelColors,
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                      if (vertical != null && !typing)
                                        RepaintBoundary(
                                          child: _categoryActions(
                                            vertical,
                                            panelColors,
                                          ),
                                        ),
                                      if (vertical == null)
                                        RepaintBoundary(
                                          child: _topSearch(panelColors),
                                        ),
                                      if (!typing &&
                                          !widget.categoriesInNavigation &&
                                          widget.initialCategory == null &&
                                          !searchActive &&
                                          !_mixActive &&
                                          _viewMode == _ViewMode.list)
                                        RepaintBoundary(
                                          child: _portholes(panelColors),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // CORRECTION I: tapping anywhere on Marketplace content (while
                    // the user is on this root screen) restores the focused
                    // Marketplace nav — the "…" exit is a presentation change of
                    // the SAME tab, and content interaction brings it back. The
                    // Listener is observational: it never consumes or blocks the
                    // child's own taps and gestures.
                    Expanded(
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (_) {
                          if (!ref.read(navPageFocusProvider)) {
                            ref.read(navPageFocusProvider.notifier).state =
                                true;
                          }
                        },
                        child: _lowerSurface(
                          vertical,
                          panelFill,
                          lowerFill,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (vertical != null && !_tripsOpen)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: vertical == PortholeVertical.ride
                                            ? RepaintBoundary(
                                                child: _rideRoute(colors),
                                              )
                                            : RepaintBoundary(
                                                child: _topSearch(colors),
                                              ),
                                      ),
                                      if (!widget.categoriesInNavigation &&
                                          !typing)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 12,
                                          ),
                                          child: TextButton(
                                            key: const ValueKey(
                                              'marketplace-mix-entry',
                                            ),
                                            style: TextButton.styleFrom(
                                              minimumSize: const Size(56, 48),
                                              foregroundColor:
                                                  colors.textPrimary,
                                            ),
                                            onPressed: _showMix,
                                            child: const Text('Mix'),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              if (vertical == null) const SizedBox(height: 10),
                              // ── LOWER AREA: the card colour's tone.
                              Expanded(
                                child: HomePanelScope(
                                  key: const ValueKey('marketplace-lower-area'),
                                  colors: colors,
                                  child: showHub
                                      ? _personalHub(colors)
                                      : Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            // The portholes above are the category
                                            // selector; this row holds Places | Items,
                                            // Mix and Near you. No star/featured
                                            // surface.
                                            // ── I1: the follow-onboarding spotlight card.
                                            //    Renders itself ONLY in the proven-
                                            //    eligible state; every other state is an
                                            //    honest SizedBox that takes no space.
                                            //    Non-modal by construction.
                                            FollowOnboardingSpotlight(
                                              userId: ref
                                                  .watch(authProvider)
                                                  .user
                                                  ?.id,
                                              onStart: () =>
                                                  FollowOnboardingSheet.open(
                                                    context,
                                                  ),
                                            ),
                                            if (!typing &&
                                                !_hubRoot &&
                                                vertical == null)
                                              RepaintBoundary(
                                                child: _controlRow(colors),
                                              ),
                                            Expanded(
                                              // Listings dissolve under the control row
                                              // instead of being cut by a hard edge.
                                              // The map has its own controls at the top.
                                              child:
                                                  _viewMode == _ViewMode.map &&
                                                      !_mixActive &&
                                                      !_tripsOpen
                                                  ? _mapMode(colors)
                                                  : TopEdgeFade(
                                                      child:
                                                          _mixActive ||
                                                              _tripsOpen
                                                          ? NotificationListener<
                                                              ScrollUpdateNotification
                                                            >(
                                                              onNotification:
                                                                  _followBoardScroll,
                                                              child: _tripsOpen
                                                                  ? const RideSearchScreen(
                                                                      embedded:
                                                                          true,
                                                                    )
                                                                  : _mixMode(
                                                                      colors,
                                                                    ),
                                                            )
                                                          : _listMode(colors),
                                                    ),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // The collapsed stories and the open row are one set of avatars:
              // between the two they fly (the same morph Chat uses).
              if (!typing && _entranceVertical == null)
                Positioned.fill(child: _storyMorph()),
            ],
          ),
        ),
      ),
    );
  }

  // ── The in-place MIX MODE surface ──────────────────────────────────────

  /// Mix active: the server-canonical subcategory BUBBLES for the selected
  /// category sit immediately below the control row, and
  /// the shared state-honest discovery feed fills the rest. The bottom
  /// clearance is the shell tab's live nav-band inset — never a guess.
  Widget _mixMode(AzamanColors colors) {
    if (_stayEvents && _mixScoped) {
      return StayEvents(
        query: ref.watch(marketplaceSearchProvider.select((s) => s.text)),
        bottomPadding: navBandClearance(context) + kNavBandGap,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // WORKSTREAM H — the proximity strip: the one-glance answer to
        // "why am I seeing these results?" Rendered ONLY while the
        // proximity feed is live, showing REAL states only (resolving,
        // nearby results, nearby failure) and NEVER coordinates.
        if (_nearYouActive)
          const MixProximityStrip(key: ValueKey('mix_proximity_strip')),
        const MixTaxonomyBubbleRail(),
        // WORKSTREAM H — local-first rails: "Nearby for you" (real
        // distance-ordered results) ABOVE "From your network" (offers
        // from businesses the user actually follows on the server).
        // Real-data-only: a rail with nothing honest to show renders
        // nothing at all — no fabricated popularity, no guessed rows.
        if (_nearYouActive && !_mixScoped)
          MixLocalFirstRails(
            key: const ValueKey('mix_local_first_rails'),
            onOpenStore: _openMixStore,
          ),
        Expanded(
          key: const ValueKey('mix_inplace_feed'),
          child: _mixScoped && _entranceVertical == PortholeVertical.stay
              ? CategoryRooms(
                  query: ref.watch(
                    marketplaceSearchProvider.select((s) => s.text),
                  ),
                  bottomPadding: navBandClearance(context) + kNavBandGap,
                )
              : MixFeedSurface(
                  productFirst: _mixScoped && _entranceVertical != null,
                  onOpenStore: _openMixStore,
                  bottomPadding: navBandClearance(context) + kNavBandGap,
                ),
        ),
      ],
    );
  }

  // ── WORKSTREAM F1 — explicit story expansion (pin) ──────────────────────────

  /// The rail's EFFECTIVE open ratio: the scroll-driven shared collapse
  /// grammar, layered with the explicit pinned-open animation. The pin
  /// only ever OPENS the rail (max) — the scroll keeps its authority for
  /// every collapse that is not an explicit expansion.
  double _storyRailRatio(BuildContext context) {
    final scrollRatio = StoryRailCollapse.ratio(
      scrollOffset: _scrollOffset.value,
      reducedMotion: !AzMotion.of(context).travel,
    );
    return _storyPinCurve.value > scrollRatio
        ? _storyPinCurve.value
        : scrollRatio;
  }

  /// Expands the stories rail IN PLACE from the collapsed affordance.
  ///
  /// F1 contract: the page is NEVER scrolled to the top. The rail opens
  /// (explicit expansion state) and the results list scrolls DOWN by
  /// exactly the rail's growth on the same curve/duration, so the first
  /// visible results stay visually stationary while the rail slides in.
  /// Reduced motion lands directly, per the shared rail grammar.
  void _pinStoriesOpen(BuildContext context) {
    if (_storyPinHeld || _storyPinCtrl.value >= 1) return;
    _storyPinHeld = true;
    final reduced = !AzMotion.of(context).travel;
    if (!reduced) {
      _storyPinCtrl.forward(from: 0);
    }
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    // Compensate only the rail's REMAINING growth: tapping mid-collapse
    // (partial ratio) grows the rail by the unfilled part, and the list
    // scrolls by exactly that — the anchor is preserved at every tap
    // point, not just from fully collapsed.
    final growth = StoryRailCollapse.extentPx * (1 - _storyRailRatio(context));
    final target = (pos.pixels + growth).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if (reduced) {
      _storyPinCtrl.value = 1.0;
      pos.jumpTo(target);
    } else {
      _scrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    }
  }

  // ── The story row and its morph (shared with Chat) ─────────────────────────

  /// The open row, in the slot directly under the header row.
  Widget _storyRail() {
    if (_entranceVertical != null) return const SizedBox.shrink();
    return StoryRailSlot(
      key: _storySlotKey,
      listenable: _storyMotion,
      // Testable seam: the slot's height IS the rail's current extent.
      progress: () => _storyRailRatio(context),
      extent: StoryRailCollapse.extentPx,
      heightKey: const ValueKey('marketplace_story_rail_extent'),
      child: MarketplaceExpandedStories(
        controller: _storyRowScroll,
        onOpenBusiness: (bizId) {
          _openBusinessStories(context, bizId);
        },
        onBrowsePressed: () {
          if (_hubRoot) {
            showMarketplaceCategories(context, ref);
            return;
          }
          setState(() => _selectedCategory = null);
        },
      ),
    );
  }

  /// The avatars that fly between the collapsed stack and the open row: the
  /// followed businesses, as both presentations show them.
  Widget _storyMorph() {
    final following = ref.watch(followingListProvider).valueOrNull ?? const [];
    final unseen = following.where(businessHasUnseenStory).length;
    return StoryMorphOverlay(
      progress: () => _storyRailRatio(context),
      progressListenable: _storyMotion,
      railScroll: _storyRowScroll,
      rowAnchor: _storySlotKey,
      stackAnchor: _storyStackKey,
      layout: StoryMorphLayout.marketplace,
      collapsedLabel: unseen > 0 ? '$unseen new' : 'Stories',
      items: [
        for (var i = 0; i < following.length; i++)
          StoryMorphItem(
            cover: following[i]['coverPhotoUrl']?.toString(),
            avatarUrl: following[i]['logoUrl']?.toString(),
            counts: StoryRingCounts.fromUnseenFlag(
              businessHasUnseenStory(following[i]),
            ),
            label: following[i]['businessName']?.toString() ?? '',
            slot: i < 2 ? i : 2,
            fades: i >= 3,
            cullable: i >= 3,
          ),
      ],
    );
  }

  // ── Header (title + actions) ────────────────────────────────────────────────

  Widget _lowerSurface(
    PortholeVertical? vertical,
    Color panel,
    Color lower,
    Widget child,
  ) {
    final waterTier =
        !AzMotion.of(context).travel || MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : azTierOf(context, ref);
    // Paint the join behind the tide. A fixed clip here cuts the moving
    // sheet off at the corners when entering or changing a vertical.
    final surface = Stack(
      fit: StackFit.expand,
      children: [
        if (vertical == null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              key: const ValueKey('marketplace-tone-blend'),
              height: 10,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [panel, lower],
                ),
              ),
            ),
          ),
        if (vertical != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 20,
            child: ColoredBox(
              color: panel,
              child: ValueListenableBuilder<double>(
                valueListenable: _scrollOffset,
                builder: (context, offset, _) => StoreCrest(
                  paintKey: const ValueKey('marketplace-sheet-crest'),
                  painter: StoreWaterline.entrance(
                    upper: panel,
                    lower: lower,
                    progress: offset / _heroHeight,
                    tier: waterTier,
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: ToneTide(
            upper: panel,
            lower: lower,
            fromTop: vertical == null ? 5 : 10,
          ),
        ),
        TideArrival(lower: true, child: child),
      ],
    );
    if (vertical == null) return surface;
    return Material(
      key: const ValueKey('marketplace-water-sheet'),
      type: MaterialType.transparency,
      child: EntranceFold(
        controller: _scrollCtrl,
        tier: waterTier,
        extent:
            _showEntranceHero() &&
                !_keyboardOpen &&
                !_mixActive &&
                !_tripsOpen &&
                MediaQuery.viewInsetsOf(context).bottom == 0
            ? _heroHeight
            : 0,
        child: PrintField(child: RepaintBoundary(child: surface)),
      ),
    );
  }

  double get _fold => (_scrollOffset.value / _heroHeight).clamp(0.0, 1.0);

  /// The drawn banner says the name itself; over pictures the title does.
  double _verticalOpacity(double normal) =>
      !_picturesOnTop && _showEntranceHero() && !_keyboardOpen ? _fold : normal;

  Widget _categoryActions(PortholeVertical v, AzamanColors colors) {
    final words = placesItemsWords(v);
    Widget pill(bool items) {
      final selected = items
          ? _browsing ||
                _tripsOpen ||
                (_mixActive &&
                    _mixScoped &&
                    (v != PortholeVertical.stay || _stayEvents))
          : !_browsing && !_mixActive && !_tripsOpen;
      final label = items ? words.items : words.places;
      // The chosen side is the one that stands out: dark on the light tone,
      // light on the dark one.
      final dark = colors.isDark;
      final ink = selected != dark ? Colors.white : const Color(0xff24262d);
      final fill = switch ((selected, dark)) {
        (true, false) => const Color(0xff24262d),
        (true, true) => Color.lerp(categoryTone(v), Colors.white, .28),
        (false, false) => Color.lerp(categoryTone(v), Colors.white, .28),
        (false, true) => const Color(0x1fffffff),
      };
      void activate() {
        if (items) {
          if (v == PortholeVertical.ride) {
            _openTrips();
          } else {
            _showItems();
          }
        } else if (_tripsOpen) {
          setState(() => _tripsOpen = false);
        } else if (_mixActive) {
          _toggleMixMode();
        } else if (_browsing) {
          _choosePlaces(true);
        }
      }

      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: items ? 'Items: $label' : 'Places: $label',
          excludeSemantics: true,
          onTap: activate,
          child: GestureDetector(
            key: ValueKey(items ? 'marketplace-items' : 'marketplace-places'),
            onTap: activate,
            child: Container(
              height: 54,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(30),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Icon(
                      !items
                          ? HugeIconsStroke.store01
                          : switch (v) {
                              PortholeVertical.stay =>
                                HugeIconsStroke.calendar03,
                              PortholeVertical.ride => HugeIconsStroke.bus01,
                              _ => HugeIconsStroke.shoppingCart01,
                            },
                      color: ink,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      label,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Row(
        key: const ValueKey('marketplace-places-items'),
        children: [pill(false), const SizedBox(width: 10), pill(true)],
      ),
    );
  }

  Widget _header(AzamanColors colors) {
    // The bold screen title, like the chat home. When the stories rail has
    // collapsed on scroll, the collapsed story avatars take the title's
    // place (tap to expand them in place — the feed is never dragged back
    // to the top).
    // An entrance has no story row, so its title never gives way.
    double ratio() =>
        _entranceVertical == null ? _storyRailRatio(context) : 1.0;
    // Like Chat's title place: the title shows when the row is open, the
    // collapsed stack when it is closed; between the two the morph flies the
    // avatars, so neither shows.
    double titleOpacity() => ((ratio() - 0.5) / 0.5).clamp(0.0, 1.0);
    bool stackHidden() => StoryMorphOverlay.inFlight(ratio()) || ratio() > 0.5;

    // Review A1 — the collapsed story affordance renders with the
    // CompactStoryRail's OWN AzSpace.xl (20) horizontal padding, exactly
    // like the chat strip, so the row contributes NO leading padding in
    // that state; the title carries the same 20 itself.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        0,
        10,
        MediaQuery.sizeOf(context).width < 350 ? 6 : 16,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // An entrance reached through a porthole leaves the way it came.
          if (widget.initialCategory != null && Navigator.canPop(context))
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: _iconAction(
                icon: HugeIconsStroke.arrowLeft01,
                semanticLabel: 'Back to the marketplace',
                onTap: () => Navigator.of(context).maybePop(),
                colors: colors,
              ),
            ),
          Expanded(
            child: SizedBox(
              height: StoryRailCompact.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedBuilder(
                    animation: _storyMotion,
                    builder: (_, title) => Opacity(
                      opacity: _verticalOpacity(titleOpacity()),
                      child: title,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 20),
                      // Never truncated: on a narrow phone the title scales
                      // down a touch instead of losing letters.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          _entranceVertical?.label ?? 'Marketplace',
                          key: const ValueKey('marketplace-title'),
                          maxLines: 1,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 27,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_entranceVertical == null)
                    // The stack's place: the morph's anchor, shown only
                    // when the row is closed.
                    KeyedSubtree(
                      key: _storyStackKey,
                      child: AnimatedBuilder(
                        animation: _storyMotion,
                        builder: (_, stack) => Opacity(
                          opacity: stackHidden() ? 0 : 1,
                          child: IgnorePointer(
                            ignoring: stackHidden(),
                            child: stack,
                          ),
                        ),
                        child: MarketplaceCollapsedAvatars(
                          // WORKSTREAM F1 — expand IN PLACE.
                          onTap: () => _pinStoriesOpen(context),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          _iconAction(
            icon: HugeIconsStroke.invoice01,
            semanticLabel: 'Orders and bookings',
            // Orders & bookings: orders, trips, reservations, bills.
            onTap: () => context.push(AzRoutes.ordersBookings),
            colors: colors,
          ),
          // View mode toggle (list / map)
          Container(
            decoration: BoxDecoration(
              color: _mutedFill(colors),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                _viewSeg(HugeIconsStroke.viewAgenda, _ViewMode.list, colors),
                _viewSeg(HugeIconsStroke.location01, _ViewMode.map, colors),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Height of the top search pill; its radius is half of it (a stadium).
  static const double kTopSearchHeight = 52;

  /// The top search field: a full stadium pill on the glass layer
  /// ([AzGlassSurface], frosted tier, no cast shadow), washed with the
  /// theme accent — which is the chosen card's colour — so it belongs to
  /// the two-tone upper panel instead of reading as a stock Material field.
  /// A refined stroke magnifier, a placeholder, no outline border. It
  /// drives the AUTHORITATIVE marketplace search provider (live results
  /// while typing; the search key commits at once). A clear control shows
  /// only while there is text.
  /// The vertical this screen is the entrance of, or null on the bare
  /// marketplace. The hotel launcher's historical REAL_ESTATE wire is Stay.
  PortholeVertical? get _entranceVertical {
    final wire = widget.initialCategory?.trim().toUpperCase();
    if (wire == null) return null;
    if (wire == 'REAL_ESTATE') return PortholeVertical.stay;
    for (final v in PortholeVertical.values) {
      if (v.wire == wire) return v;
    }
    return null;
  }

  bool _showEntranceHero() =>
      _entranceVertical != null && _viewMode == _ViewMode.list;

  Widget _entranceHero(AzamanColors colors) {
    if (_browseCategory == null) return _drawnHero(colors);
    return SizedBox(
      height: _heroHeight,
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: AzMotion.of(context).travel ? 260 : 1),
        child: !_picturesOnTop
            ? _drawnHero(colors)
            : TiltedCarousel(
                cards: _banner,
                tier: azTierOf(context, ref),
                buyWord: _entranceVertical == PortholeVertical.eat
                    ? 'Order'
                    : 'Buy',
                onOpen: _openBrowseItem,
              ),
      ),
    );
  }

  /// The upper tone: the category's own colour, deepened in the dark.
  Color _panelFill(AzamanColors panel) => switch (_entranceVertical) {
    null => panel.background,
    final v => Color.lerp(
      categoryTone(v),
      Colors.black,
      panel.isDark ? 0.64 : 0,
    )!,
  };

  Widget _drawnHero(AzamanColors colors) => VerticalEntranceHero(
    categoryHome: true,
    height: _heroHeight,
    vertical: _entranceVertical!,
    onExplore: switch (_entranceVertical) {
      PortholeVertical.ride => _openTrips,
      PortholeVertical.stay => () => _showItems(rooms: true),
      PortholeVertical.shop => () => showShopFitNotes(context),
      _ => null,
    },
    isDark: colors.isDark,
    tier: azTierOf(context, ref),
    ink: colors.textPrimary,
    mutedInk: colors.textSecondary,
  );

  Widget _portholes(AzamanColors colors) {
    // A constant height on purpose: the story rail's expansion pin
    // compensates the scroll by exactly the rail's growth, so nothing else
    // above the feed may change height with scrolling.
    return PortholeRow(
      key: const ValueKey('marketplace-portholes'),
      ink: colors.textPrimary,
      mutedInk: colors.textSecondary,
      accent: colors.accent,
      isDark: colors.isDark,
      onOpen: (vertical, origin) => openPortholeVertical(
        context,
        vertical: vertical,
        origin: origin,
        tier: azTierOf(context, ref),
        isDark: colors.isDark,
      ),
    );
  }

  bool _followBoardScroll(ScrollUpdateNotification event) {
    if (_entranceVertical != null &&
        event.depth == 0 &&
        event.metrics.axis == Axis.vertical &&
        event.scrollDelta != null) {
      _scrollOffset.value =
          (_scrollOffset.value.clamp(0.0, _heroHeight) + event.scrollDelta!)
              .clamp(0.0, _heroHeight);
    }
    return false;
  }

  void _openTrips() {
    if (_mixActive) _toggleMixMode();
    setState(() => _tripsOpen = true);
  }

  Widget _rideRoute(AzamanColors colors) {
    Widget place(String field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          field,
          style: TextStyle(fontSize: 12, color: colors.textSecondary),
        ),
        AzFitText(
          field == 'From' ? 'Departure' : 'Destination',
          largeLines: 1,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
        ),
      ],
    );
    // Side by side the two places have no room at large text, so they stand
    // one under the other.
    final large = MediaQuery.textScalerOf(context).scale(15) > 21;
    return Padding(
      key: const ValueKey('marketplace-top-search-box'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(23),
        child: InkWell(
          borderRadius: BorderRadius.circular(23),
          onTap: _openTrips,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                if (large)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        place('From'),
                        const SizedBox(height: 6),
                        place('To'),
                      ],
                    ),
                  )
                else ...[
                  Expanded(child: place('From')),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Icon(
                      HugeIconsStroke.arrowRight01,
                      color: colors.accent,
                    ),
                  ),
                  Expanded(child: place('To')),
                ],
                Icon(HugeIconsStroke.search01, color: colors.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // The story endpoint uses the internal profile id. Storefront routes use
  // the public BIZ code. Older preview cards carry the code in both fields.
  String? _storeCode(Map<String, dynamic> store) {
    final code = (store['bizId'] ?? store['id'])?.toString() ?? '';
    return RegExp(r'^BIZ-[a-zA-Z0-9_-]+$').hasMatch(code) ? code : null;
  }

  Widget _personalHub(AzamanColors colors) {
    final discovery = _visible && _showUpcomingEvents
        ? ref.watch(upcomingEventHotels)
        : null;
    final venues = discovery != null && !discovery.isLoading
        ? discovery.asData?.value
        : null;
    final unlocked = !ref.watch(moneyAccessProvider).isLocked;
    final available =
        unlocked &&
        ref.watch(presenceVisibleProvider) &&
        ref.watch(presenceScannerProvider) is! PlatformPresenceScanner;
    final nearby = available ? nearbyPresenceCard(ref, context) : null;
    final itemCount = ref.watch(cartProvider.select((cart) => cart.itemCount));
    final following = ref.watch(followingListProvider);
    return PrintField(
      child: ListView(
        key: const ValueKey('personal-marketplace'),
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          top: 8,
          // Leave room for the final store's full touch target as text grows.
          bottom:
              navBandClearance(context) +
              kNavBandGap +
              MediaQuery.textScalerOf(context).scale(16),
        ),
        children: [
          // Locked users see only the feature description. Never expose a branch or start a scan.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Material(
              color: colors.card,
              borderRadius: BorderRadius.circular(24),
              child: ListTile(
                key: const Key('market-presence'),
                leading: Icon(
                  nearby?.icon ?? HugeIconsStroke.radar03,
                  color: colors.accent,
                ),
                title: Text(
                  nearby?.title ?? 'Azaman Presence',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  nearby?.subtitle ??
                      (available
                          ? 'No store device detected nearby.'
                          : 'Find participating stores by Bluetooth. Device detection is not available yet.'),
                  style: TextStyle(color: colors.textSecondary),
                ),
                onTap:
                    nearby?.onTap ??
                    (available
                        ? () => ref
                              .read(nearbyPresenceControllerProvider.notifier)
                              .requestScan(explicit: true)
                        : null),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                for (final target in [
                  (
                    itemCount > 0 ? 'Cart ($itemCount)' : 'Cart',
                    AzRoutes.cart,
                    HugeIconsStroke.shoppingCart01,
                  ),
                  (
                    'Orders',
                    AzRoutes.ordersBookings,
                    HugeIconsStroke.invoice01,
                  ),
                  (
                    'Saved',
                    AzRoutes.savedBusinesses,
                    HugeIconsStroke.bookmark01,
                  ),
                ])
                  Expanded(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                      ),
                      onPressed: () => context.push(target.$2),
                      icon: Icon(target.$3, size: 19, color: colors.accent),
                      label: Text(
                        target.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const ResumeMarketplaceVertical(),
          if (venues != null && venues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: StayEvents.rail(hotels: venues),
            ),
          const RecentShopVisits(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 52),
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
              ),
              onPressed: () => showMarketplaceCategories(context, ref),
              child: const Text('Explore categories'),
            ),
          ),
          FollowOnboardingSpotlight(
            userId: ref.watch(authProvider).user?.id,
            onStart: () => FollowOnboardingSheet.open(context),
          ),
          following.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => TextButton(
              onPressed: () => ref.read(followingListProvider.notifier).load(),
              child: const Text('Retry followed stores'),
            ),
            data: (stores) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                  child: Text(
                    'Following',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (stores.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      'Follow a business to see its stories and updates here.',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ),
                for (final store in stores)
                  if (_storeCode(store) case final code?)
                    ListTile(
                      title: Text(
                        store['businessName']?.toString() ?? '\u2014',
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox.square(
                          dimension: 42,
                          child:
                              (store['logoUrl']?.toString().trim() ?? '')
                                  .isEmpty
                              ? Icon(
                                  HugeIconsStroke.store01,
                                  color: colors.textPrimary,
                                )
                              : AzamanNetworkImage(
                                  imageUrl: store['logoUrl'].toString(),
                                  fit: BoxFit.cover,
                                ),
                        ),
                      ),
                      trailing: Icon(
                        HugeIconsStroke.arrowRight01,
                        color: colors.textSecondary,
                      ),
                      onTap: () => context.push(AzRoutes.businessProfile(code)),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topSearch(AzamanColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: AzGlassSurface(
        key: const ValueKey('marketplace-top-search-box'),
        tier: AzGlassTier.frosted,
        // Only the plain panel is behind it; the nav has the page's one blur.
        backdrop: false,
        accent: colors.accent,
        castShadow: false,
        borderRadius: const BorderRadius.all(
          Radius.circular(kTopSearchHeight / 2),
        ),
        height: _entranceVertical == null ? kTopSearchHeight : 48,
        padding: const EdgeInsets.only(left: 18, right: 8),
        child: Row(
          children: [
            Icon(
              HugeIconsStroke.search01,
              key: const ValueKey('marketplace-top-search-icon'),
              color: colors.textSecondary,
              size: 19,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const ValueKey('marketplace-top-search'),
                controller: _searchCtrl,
                focusNode: _searchFocus,
                textInputAction: TextInputAction.search,
                onChanged: _binding.onChanged,
                onSubmitted: _submitSearch,
                onTapOutside: (_) => _searchFocus.unfocus(),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.1,
                ),
                cursorColor: colors.accent,
                cursorWidth: 1.6,
                decoration: InputDecoration(
                  hintText: switch (_entranceVertical) {
                    PortholeVertical.eat => 'Search restaurants and dishes',
                    PortholeVertical.shop => 'Search stores and products',
                    PortholeVertical.stay =>
                      _stayEvents
                          ? 'Search hotel events'
                          : 'Search hotels and stays',
                    PortholeVertical.ride => 'Search operators',
                    PortholeVertical.fuel => 'Search fuel stations',
                    null => 'Search shops, food and stays',
                  },
                  hintStyle: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w400,
                    letterSpacing: -0.1,
                  ),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchCtrl,
              builder: (context, value, _) {
                if (value.text.isEmpty) return const SizedBox(width: 10);
                return Semantics(
                  button: true,
                  label: 'Clear search',
                  child: GestureDetector(
                    key: const ValueKey('marketplace-top-search-clear'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _clearSearch,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.textPrimary.withValues(alpha: 0.10),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          HugeIconsStroke.cancel01,
                          size: 14,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// The muted fill of the header controls on the
  /// upper panel: the light theme's soft grey on white; on the near-black
  /// panel a lifted grey (the dark soft surface is darker than the panel,
  /// so it would read as a hole).
  Color _mutedFill(AzamanColors colors) =>
      colors.isDark ? const Color(0xFF242424) : colors.softSurface;

  Widget _viewSeg(IconData icon, _ViewMode mode, AzamanColors colors) {
    final active = _viewMode == mode;
    return Semantics(
      button: true,
      selected: active,
      label: mode == _ViewMode.list ? "List view" : "Map view",
      child: ScaleTap(
        onTap: () => _setViewMode(mode),
        child: ColoredBox(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? colors.textPrimary : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 16,
                color: active ? colors.background : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _iconAction({
    required IconData icon,
    required String semanticLabel,
    required VoidCallback onTap,
    required AzamanColors colors,
  }) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: ScaleTap(
        onTap: onTap,
        child: ColoredBox(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _mutedFill(colors),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: colors.textPrimary),
            ),
          ),
        ),
      ),
    );
  }

  // The row under the portholes: Places | Items (on an entrance), Mix and
  // Near you. The portholes are the category selector, so there is no
  // category dial any more.
  Widget _controlRow(AzamanColors colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: MarketplaceControlRow(
        key: const ValueKey('marketplace-control-row'),
        colors: colors,
        tier: azTierOf(context, ref),
        vertical: null,
        itemsOn: _mixActive && _mixScoped,
        mixOn: _mixActive && !_mixScoped,
        nearYouOn: _nearYouActive,
        onPlaces: () {
          if (_mixActive) _toggleMixMode();
        },
        onItems: _entranceVertical == PortholeVertical.ride
            ? _openTrips
            : _showItems,
        onMix: widget.categoriesInNavigation ? null : _showMix,
        onNearYou: _toggleNearYou,
      ),
    );
  }

  /// Opens the story viewer for a business's stories (not their profile).
  ///
  /// Real rail: GET /api/marketplace/business/:id/stories (the only backend
  /// route that serves business stories). The former stories fetch used a
  /// dead path — that route never existed on the backend, so every
  /// production tap silently fell back to the profile. Demo mode serves the
  /// same production shape from the seeded marketplace stories.
  Future<void> _openBusinessStories(BuildContext context, String bizId) async {
    final card = ref
        .read(followingListProvider)
        .valueOrNull
        ?.where((item) => item['id'] == bizId)
        .firstOrNull;
    final code = _storeCode(card ?? {'id': bizId});
    void fallback() {
      if (!context.mounted) return;
      if (code != null) {
        context.push(AzRoutes.businessProfile(code));
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(azMessage('This store is unavailable.'));
      }
    }

    try {
      final stories = await ref
          .read(marketplaceBookingServiceProvider)
          .getBusinessStories(bizId);
      final groups = stories.isEmpty
          ? <StoryGroup>[]
          : [storyGroupFromBusinessStories(stories)];
      if (groups.isNotEmpty && context.mounted) {
        await StoryViewerScreen.open(
          context,
          groups: groups,
          initialGroupIndex: 0,
          heroTag: 'marketplace-story-ring-$bizId',
        );
      } else if (context.mounted) {
        fallback();
      }
    } catch (_) {
      if (context.mounted) {
        fallback();
      }
    }
  }

  String _categoryLabel(String? cat) {
    switch (cat) {
      case 'FOOD_BEVERAGE':
        return 'restaurants';
      case 'REAL_ESTATE':
        return 'hotels & stays';
      case 'LOGISTICS':
        return 'transit services';
      case 'RETAIL':
        return 'retail shops';
      case 'FREELANCE_SERVICES':
        return 'service providers';
      case 'HEALTH_WELLNESS':
        return 'beauty & wellness';
      default:
        return 'businesses';
    }
  }

  // ── Results bar (slim control row) ─────────────────────────────────────────

  // ── Map mode ───────────────────────────────────────────────────────────────

  static const _darkMapStyleJson = r'''
  [
    {"elementType":"geometry","stylers":[{"color":"#1a1a2e"}]},
    {"elementType":"labels.text.fill","stylers":[{"color":"#757575"}]},
    {"elementType":"labels.text.stroke","stylers":[{"color":"#000000"}]},
    {"featureType":"road","elementType":"geometry","stylers":[{"color":"#2a2a3e"}]},
    {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#9a9a9a"}]},
    {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0d1b2a"}]},
    {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#1e1e30"}]},
    {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#2a2a3e"}]}
  ]
  ''';

  // ── Near You proximity feed (G2) ───────────────────────────────────────────

  /// The distance-ordered proximity list. Server-ordered by distance
  /// (haversine, 0.1 km rounding) — the client NEVER re-sorts it, so the
  /// list and the map markers can never disagree. Failure and emptiness
  /// are distinct truthful states, exactly like the search list.
  // Only the first viewport staggers. An item at index 100 must never
  // wait five seconds to become visible after scrolling or pagination.
  Widget _arrive(Widget tile, int index, AzTier tier) {
    if (tier == AzTier.still ||
        MediaQuery.disableAnimationsOf(context) ||
        index >= 4) {
      return tile;
    }
    if (tier == AzTier.lite) return tile.animate().fadeIn(duration: 120.ms);
    return tile
        .animate(delay: (index * 32).ms)
        .fadeIn(duration: 210.ms)
        .move(
          begin: const Offset(0, 9),
          end: Offset.zero,
          duration: 260.ms,
          curve: Curves.easeOutCubic,
        );
  }

  Widget _nearYouList(AzamanColors colors) {
    final state = ref.watch(nearbySearchProvider);

    if (state.isLoading && state.locations.isEmpty) {
      return _listShimmer(colors);
    }

    if (state.error != null && state.locations.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 60),
          AzamanEmptyState(
            key: const Key('marketplace-nearby-failure'),
            icon: HugeIconsStroke.wifiDisconnected01,
            title: 'Couldn\'t load nearby businesses',
            subtitle: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction: _fireNearby,
          ),
        ],
      );
    }

    if (state.locations.isEmpty) {
      // A failed location resolve is its OWN truthful state — not "no
      // businesses" and not a search failure. The neighborhood was never
      // queried because there is no origin to measure from.
      if (_locationError != null && !_resolvingLocation) {
        return ListView(
          children: [
            const SizedBox(height: 60),
            AzamanEmptyState(
              key: const Key('marketplace-nearby-location-error'),
              icon: HugeIconsStroke.locationOffline01,
              title: 'Location unavailable',
              subtitle:
                  'Turn on location services or grant permission to see '
                  'what\'s around you.',
              actionLabel: 'Retry',
              onAction: _resolveLocation,
            ),
          ],
        );
      }
      if (_resolvingLocation) return _listShimmer(colors);
      return ListView(
        children: [
          const SizedBox(height: 60),
          AzamanEmptyState(
            key: const Key('marketplace-nearby-empty'),
            icon: HugeIconsStroke.navigation03,
            title: 'No businesses nearby yet',
            subtitle: _selectedCategory != null
                ? 'No ${_categoryLabel(_selectedCategory)} within range — '
                      'try another category or clear filters.'
                : 'Nothing within your range right now. Try again later.',
          ),
        ],
      );
    }

    final tier = azTierOf(context, ref);
    return ListView.builder(
      key: const ValueKey('marketplace_nearby_results_list'),
      controller: _scrollCtrl,
      padding: EdgeInsets.fromLTRB(
        8,
        6,
        8,
        navBandClearance(context) + kNavBandGap,
      ),
      itemCount: state.locations.length + (state.hasMore ? 1 : 0),
      itemBuilder: (ctx, i) {
        if (i >= state.locations.length) {
          // The Rive loader; the plain spinner stays as its fallback.
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: AzRiveLoader(size: 44, fallback: AzTurning()),
            ),
          );
        }
        final loc = state.locations[i];
        final tile = NearbyBusinessRow(
          location: loc,
          onTap: () {
            // Store pages take the public bizId; the profile uuid opened
            // "Business not found", so without a bizId nothing opens.
            final bizId = loc.bizId?.trim() ?? '';
            if (bizId.isEmpty) return; // nothing to open — never guess
            context.push(AzRoutes.businessProfile(bizId));
          },
        );
        return _arrive(tile, i, tier);
      },
    );
  }

  // ── List mode ──────────────────────────────────────────────────────────────

  bool get _showUpcomingEvents =>
      _entranceVertical == null &&
      _selectedCategory == null &&
      !_nearYouActive &&
      !_searchActive &&
      _query.isEmpty;

  Widget _listMode(AzamanColors colors) {
    // G2 — Near You owns the LIST while active: the distance-ordered
    // proximity feed, an entirely separate provider from the search list.
    if (_nearYouActive) return _nearYouList(colors);

    if (_browsing) return _pictureFeed(colors);
    // Where a feed is expected the page waits for it, so it does not show one
    // list and swap it for another. Anywhere else the places never wait.
    if (_browsePhase == BrowsePhase.asking &&
        !_placesChosen &&
        ref.read(browseKnownProvider).contains(_browseCategory)) {
      return _listShimmer(colors);
    }

    final state = ref.watch(businessSearchProvider);

    if (state.isLoading) return _listShimmer(colors);

    // TRUTHFUL FAILURE (Workstream F): a DEAD search request is never
    // "No businesses found" — an empty result and a failed request are
    // different facts; the failure gets its own state and a real retry.
    if (state.error != null && state.results.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 60),
          AzamanEmptyState(
            key: const Key('marketplace-search-failure'),
            icon: HugeIconsStroke.wifiDisconnected01,
            title: 'Couldn\'t load businesses',
            subtitle: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction: _fireSearch,
          ),
        ],
      );
    }

    final results = _applySortFilter(state.results);
    // The varied grid: two cards per row; admin-featured businesses
    // (`featured`, AZM-backend #448) are full-width banners. An older
    // server without the flag keeps the steady rhythm (every 5th).
    final rows = marketplaceGridRows(results);

    if (results.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 60),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  HugeIconsStroke.search01,
                  size: 48,
                  color: colors.textSecondary,
                ),
                const SizedBox(height: 12),
                Text(
                  'No businesses found',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _query.isNotEmpty
                      ? 'Try a different search term or category'
                      : _selectedCategory != null
                      ? 'No ${_categoryLabel(_selectedCategory)} yet — be the first!'
                      : 'Be the first to register here',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.textTertiary),
                ),
                if (_query.isEmpty)
                  TextButton(
                    key: const ValueKey('marketplace-open-business'),
                    onPressed: () => context.push(AzRoutes.businessRegister),
                    child: Text(
                      'Open your business',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    final spotlight =
        _entranceVertical == PortholeVertical.stay &&
        !_searchActive &&
        _query.isEmpty;
    final showEvents =
        spotlight || (_showUpcomingEvents && results.any(isEventHotel));
    final tier = azTierOf(context, ref);
    return ListView.builder(
      key: const ValueKey('marketplace_results_list'),
      controller: _scrollCtrl,
      // Persistent-nav occlusion fix: the bottom inset is the LIVE band
      // height the shell publishes (navBandClearance) — not a magic 120
      // that could under/over-pad per device — plus breathing room.
      padding: EdgeInsets.fromLTRB(
        12,
        4,
        12,
        navBandClearance(context) + kNavBandGap,
      ),
      // REVIEW §5 — the tail sentinel renders while more pages exist OR a
      // later-page fetch failed (the inline retry replaces the spinner).
      itemCount:
          (showEvents ? 1 : 0) +
          rows.length +
          ((state.hasMore || state.loadMoreError != null) ? 1 : 0),
      itemBuilder: (ctx, index) {
        if (showEvents && index == 0) {
          if (spotlight) return const StaySpotlight();
          return StayEvents.rail(hotels: results);
        }
        final i = index - (showEvents ? 1 : 0);
        // Tail sentinel: inline accessible retry when a later-page fetch
        // failed; the infinite-scroll spinner while a page is in flight.
        if (i >= rows.length) {
          if (state.loadMoreError != null) {
            return Semantics(
              label: 'Couldn\'t load more businesses. Retry.',
              button: true,
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: TextButton.icon(
                    key: const Key('marketplace-load-more-retry'),
                    onPressed: () =>
                        ref.read(businessSearchProvider.notifier).loadMore(),
                    icon: const Icon(HugeIconsStroke.refresh, size: 16),
                    label: const Text('Couldn\'t load more — retry'),
                  ),
                ),
              ),
            );
          }
          // The Rive loader; the plain spinner stays as its fallback.
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: AzRiveLoader(size: 44, fallback: AzTurning()),
            ),
          );
        }
        final row = rows[i];
        final tile = Padding(
          key: ValueKey(
            row.isBanner
                ? 'grid-row-${row.banner!.bizId}'
                : 'grid-row-${row.cards.first.bizId}',
          ),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: MarketplaceGridRowView(
            vertical: _entranceVertical,
            alternate: i.isOdd,
            row: row,
            onStory: (bizId) => _openBusinessStories(context, bizId),
          ),
        );
        return _arrive(tile, i, tier);
      },
    );
  }

  /// The things of every shop in this category. A search also shows the
  /// shops it fits, so a person who types a shop's name still finds it.
  Widget _pictureFeed(AzamanColors colors) {
    final searching = ref.watch(
      marketplaceSearchProvider.select((s) => s.text.trim().isNotEmpty),
    );
    final panel = homePanelColors(ref.watch(themeProvider));
    final eat = _entranceVertical == PortholeVertical.eat;
    return BrowseFeed(
      category: _browseCategory!,
      colors: colors,
      controller: _scrollCtrl,
      bottomPadding: navBandClearance(context) + kNavBandGap,
      onOpen: _openBrowseItem,
      onOpenShop: (bizId) =>
          context.push('/business/${Uri.encodeComponent(bizId)}'),
      shops: [
        if (searching)
          for (final b in ref.watch(businessSearchProvider).results.take(8))
            (bizId: b.bizId, name: b.businessName, logoUrl: b.logoUrl),
      ],
      look: (
        fill: _panelFill(panel),
        ink: panel.textPrimary,
        quietInk: panel.textSecondary,
        shops: eat ? 'restaurants' : 'shops',
        buyWord: eat ? 'Order' : 'Buy',
      ),
      // The drawn banner carries this button; the pictures leave it here.
      leading: _banner.isNotEmpty && _entranceVertical == PortholeVertical.shop
          ? BrowseChip(
              label: 'My sizes',
              colors: colors,
              icon: HugeIconsStroke.ruler,
              onTap: () => showShopFitNotes(context),
            )
          : null,
    );
  }

  // ── LIST shimmer ────────────────────────────────────────────────────────────

  Widget _listShimmer(AzamanColors colors) {
    return Shimmer.fromColors(
      enabled: AzMotion.of(context).travel,
      baseColor: colors.card,
      highlightColor: colors.softSurface,
      child: ListView.builder(
        key: const ValueKey('marketplace_shimmer_list'),
        // Occlusion fix: the loading list is a scrollable under the
        // persistent band too — the old hardcoded 60 left the last
        // skeleton rows painting behind the pill on devices where the
        // band's published inset is larger. Same live clearance as the
        // results list, plus the same breathing room.
        padding: EdgeInsets.fromLTRB(
          12,
          4,
          12,
          navBandClearance(context) + kNavBandGap,
        ),
        itemCount: 4,
        // The skeleton has the grid's shape: two card blocks per row.
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 236,
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(kGridCardRadius),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ── MAP mode ───────────────────────────────────────────────────────────────

  Widget _mapMode(AzamanColors colors) {
    final state = ref.watch(nearbySearchProvider);

    if (_position == null) return _locationPrompt(colors);

    if (AppConfig.mapsConfigured) {
      return NearbyMap(
        places: state.locations,
        here: LatLng(_position!.latitude, _position!.longitude),
        avatarUrl: ref.watch(
          authProvider.select((a) => a.user?.profilePictureUrl),
        ),
        loading: state.isLoading,
        failed: state.error != null,
        hasMore: state.hasMore,
        onMore: ref.read(nearbySearchProvider.notifier).loadMore,
        onRetry: _fireNearby,
        onOpen: (place) {
          // Store pages take the public bizId; without one nothing opens.
          final bizId = place.bizId?.trim() ?? '';
          if (bizId.isNotEmpty) context.push(AzRoutes.businessProfile(bizId));
        },
        category: _mapCategory,
        onCategory: _selectedCategory != null
            ? null
            : (wire) {
                setState(() => _mapCategory = wire);
                _fireNearby();
              },
        bottomInset: navBandClearance(context) + kNavBandGap,
        style: colors.isDark ? _darkMapStyleJson : null,
      );
    }

    // A build without a Maps key shows the same places as a list.
    if (state.isLoading) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SkeletonBlock(
              width: double.infinity,
              height: 120,
              borderRadius: BorderRadius.circular(16),
            ),
            const SizedBox(height: 12),
            SkeletonBlock(
              width: double.infinity,
              height: 80,
              borderRadius: BorderRadius.circular(12),
            ),
            const SizedBox(height: 12),
            ...List.generate(
              3,
              (_) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 56,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final locations = state.locations;
    // TRUTHFUL FAILURE (Workstream E): a failed nearby search is a FAILURE,
    // never "No businesses nearby" — an empty result and a dead request are
    // different facts; NearbyOutcome decides the two in ONE place.
    if (locations.isEmpty) {
      return NearbyOutcome(error: state.error, onRetry: _fireNearby);
    }

    return _nearYouList(colors);
  }

  Widget _locationPrompt(AzamanColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accentSurface,
                shape: BoxShape.circle,
              ),
              child: Icon(
                HugeIconsStroke.location01,
                size: 36,
                color: colors.accent,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Find businesses near you',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _locationError ??
                  'Share your location to see nearby businesses with distances.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _resolveLocation,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.isDark ? Colors.black : Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 13,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _resolvingLocation
                  ? AzTurning(
                      size: 16,
                      color: colors.isDark ? Colors.black : Colors.white,
                    )
                  : const Icon(HugeIconsStroke.location01, size: 18),
              label: Text(
                _resolvingLocation ? 'Locating...' : 'Use my location',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// ── Portal world card (2026-09-30) ───────────────────────────────────────────

/// Immutable view-model for one portal world: the category identity plus a
/// truthful count and preview derived from the loaded search state.

/// Keep the search, story overlay and results in the same coordinate space.
class _DiscoveryColumn extends StatelessWidget {
  const _DiscoveryColumn({required this.content});
  final Widget content;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: content,
    ),
  );
}
