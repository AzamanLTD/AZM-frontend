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
//     _controlRow()        — visible category pills (All · Eat · Shop ·
//                             Ride · Stay) + Mix · Near You utility bar
//     Expanded(_listMode() / _mapMode() / _mixMode())
//
// Category selection is a 1-tap visible pill strip (replacing the hidden
// CategorySpeedDial). All list items are BusinessGridCard / BannerCard:
// tapping the card opens the store directly with Hero transitions.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/azaman_empty_state.dart';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/providers/nearby_scan_triggers.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_nav_focus.dart';
import 'package:azaman/providers/marketplace_search_binding.dart';
import 'package:azaman/services/marketplace_booking_service.dart'
    show marketplaceBookingServiceProvider;
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/stories/story_rail_collapse.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/story_viewer_screen.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';
import 'package:azaman/widgets/marketplace/business_result_card.dart';
import 'package:azaman/widgets/marketplace/follow_onboarding_sheet.dart';
import 'package:azaman/widgets/marketplace/follow_onboarding_spotlight.dart';
import 'package:azaman/marketplace/mix/mix_models.dart';
import 'package:azaman/providers/marketplace_mix_provider.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_dice.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_feed_surface.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_local_first_rails.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_taxonomy_bubble_rail.dart';
import 'package:azaman/widgets/marketplace/marketplace_status_rail.dart';
import 'package:azaman/widgets/marketplace/nearby_outcome.dart';
import 'package:azaman/widgets/marketplace/nearby_map_markers.dart';
import 'package:azaman/widgets/marketplace/nearby_business_row.dart';
import 'package:azaman/services/nearby_location_tracker.dart';
import 'package:azaman/services/nearby_location_resolver.dart';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart' hide Marker;
import 'package:shimmer/shimmer.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

enum _ViewMode { list, map }

enum _SortMode { topRated, mostPopular, nearest, newest }

class _MarketplaceCategoryOption {
  final String? wire;
  final IconData icon;
  final String label;
  final Color? accent;

  const _MarketplaceCategoryOption({
    required this.wire,
    required this.icon,
    required this.label,
    this.accent,
  });
}

class MarketplaceHomeScreen extends ConsumerStatefulWidget {
  const MarketplaceHomeScreen({
    super.key,
    this.initialCategory,
    this.locationResolver = const PlatformNearbyLocationResolver(),
  });

  /// Wire value of the vertical to open with: `'RETAIL'`, `'FOOD_BEVERAGE'`,
  /// `'LOGISTICS'`, or `'HOSPITALITY'`. Legacy `'REAL_ESTATE'` links normalize
  /// to `'HOSPITALITY'`. `null` or an unknown value opens unfiltered ("All").
  final String? initialCategory;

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
  double _scrollOffset = 0;

  /// The top search field. The provider owns the text; the controller
  /// mirrors it (so a clear from anywhere empties the field).
  late final TextEditingController _searchCtrl;
  late final FocusNode _searchFocus;

  late final AnimationController _storyPinCtrl;
  late final CurvedAnimation _storyPinCurve;
  bool _storyPinHeld = false;
  Timer? _debounce;

  // Category filter — wire value string (null = All)
  String? _selectedCategory;

  bool _nearYouActive = false;
  bool _nearYouFromMix = false;
  NearbyLocationTracker? _nearbyTracker;
  Position? _lastFiredPosition;

  _ViewMode _viewMode = _ViewMode.list;
  _SortMode _sort = _SortMode.newest;

  bool _mixActive = false;
  bool _mixEntryPressed = false;
  String? _preMixCategoryWire;

  Position? _position;
  bool _resolvingLocation = false;
  String? _locationError;

  GoogleMapController? _mapController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      NearbyScanTriggers(ref: ref).onMarketplaceEntered();
    });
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
        if (_storyPinHeld &&
            _scrollCtrl.offset <= 0.5 &&
            _storyPinCtrl.value >= 1) {
          _storyPinHeld = false;
          _storyPinCtrl.value = 0;
        }
        setState(() => _scrollOffset = _scrollCtrl.offset);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(businessSearchProvider.notifier)
          .search('', category: _selectedCategory);
      final biz = ref.read(myBusinessProvider);
      if (!biz.hasLoaded && !biz.isLoading) {
        ref.read(myBusinessProvider.notifier).load();
      }
    });
    WidgetsBinding.instance.addObserver(this);
    _storyPinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _storyPinCurve = CurvedAnimation(
      parent: _storyPinCtrl,
      curve: Curves.easeOut,
    );
    _storyPinCtrl.addListener(() => setState(() {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final streamConsumerActive = _nearYouActive || _viewMode == _ViewMode.map;
    if (state == AppLifecycleState.resumed) {
      if (streamConsumerActive) _startNearbyUpdates();
    } else if (state != AppLifecycleState.inactive) {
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
    super.dispose();
  }

  MarketplaceSearchBinding get _binding => MarketplaceSearchBinding(ref);

  String get _query => ref.read(marketplaceSearchProvider).text.trim();

  bool get _searchActive => ref.read(marketplaceSearchProvider).isActive;

  static const Set<String> _launchableCategoryWires = <String>{
    'FOOD_BEVERAGE',
    'RETAIL',
    'LOGISTICS',
    'HOSPITALITY',
  };

  /// Normalises [MarketplaceHomeScreen.initialCategory] into a canonical wire
  /// (`FOOD_BEVERAGE`, `RETAIL`, `LOGISTICS`, `HOSPITALITY`), or `null` for
  /// "open unfiltered". Legacy `REAL_ESTATE` links fold into `HOSPITALITY`
  /// ("Stay").
  String? _validatedInitialCategory() {
    final wire = widget.initialCategory;
    if (wire == null || wire.trim().isEmpty) return null;
    final normalised = wire.trim().toUpperCase();
    if (normalised == 'REAL_ESTATE') return 'HOSPITALITY';
    return _launchableCategoryWires.contains(normalised) ? normalised : null;
  }

  void _onScroll() {
    if (_viewMode == _ViewMode.list &&
        _scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 320) {
      if (_nearYouActive) {
        ref.read(nearbySearchProvider.notifier).loadMore();
      } else {
        ref.read(businessSearchProvider.notifier).loadMore();
      }
    }
  }

  void _onProviderTextChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _fireSearch);
  }

  void _fireSearch() {
    if (_nearYouActive || _viewMode == _ViewMode.map) {
      _fireNearby();
      return;
    }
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
          category: _selectedCategory,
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
            category: _selectedCategory,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resolvingLocation = false;
        _locationError = e.toString();
      });
    }
  }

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

  void _startNearbyUpdates() {
    _nearbyTracker ??= NearbyLocationTracker(
      onPosition: _onNearbyPositionUpdate,
    );
    _nearbyTracker!.start();
  }

  void _stopNearbyUpdates() {
    if (_viewMode == _ViewMode.map) return;
    _nearbyTracker?.stop();
  }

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
      if (moved < 100) return;
    }
    setState(() => _position = position);
    _fireNearby();
  }

  void _setViewMode(_ViewMode mode) {
    if (_viewMode == mode) return;
    AzamanHaptics.toggle();
    setState(() {
      _viewMode = mode;
      if (mode == _ViewMode.map) _sort = _SortMode.nearest;
    });
    if (mode == _ViewMode.map) {
      _startNearbyUpdates();
      _fireNearby();
    } else {
      _stopNearbyUpdates();
    }
  }

  bool _categoryMatchesBusiness(
    String businessCategory,
    String selectedCategory,
  ) {
    final actual = businessCategory.trim().toUpperCase();
    final wanted = selectedCategory.trim().toUpperCase();
    if (wanted == 'HOSPITALITY' || wanted == 'REAL_ESTATE') {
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
      case _SortMode.topRated:
        list.sort((a, b) => b.averageRating.compareTo(a.averageRating));
        break;
      case _SortMode.mostPopular:
        list.sort((a, b) => b.completedEscrows.compareTo(a.completedEscrows));
        break;
      case _SortMode.newest:
        list.sort((a, b) => b.createdOrEpoch.compareTo(a.createdOrEpoch));
        break;
      case _SortMode.nearest:
        break;
    }
    return list;
  }

  Future<void> _refresh() {
    return ref
        .read(businessSearchProvider.notifier)
        .search(_query, category: _selectedCategory);
  }

  void _handleBack() {
    if (_mixActive) {
      _toggleMixMode();
      return;
    }
    if (_searchActive) _clearSearch();
  }

  void _toggleMixMode() {
    AzamanHaptics.toggle();
    if (!_mixActive) {
      _preMixCategoryWire = _selectedCategory;
      setState(() {
        _mixActive = true;
        _selectedCategory = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await ref.read(marketplaceMixProvider.notifier).selectCategory(null);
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
        } catch (_) {}
      });
    } else {
      final mixOwnedNearYou = _nearYouFromMix;
      setState(() {
        _mixActive = false;
        _selectedCategory = _preMixCategoryWire;
        if (mixOwnedNearYou) {
          _nearYouActive = false;
          _nearYouFromMix = false;
        }
      });
      if (mixOwnedNearYou) _stopNearbyUpdates();
    }
  }

  void _openMixStore(MixOffer offer) {
    ref.read(marketplaceMixProvider.notifier).trackOfferTap(offer);
    context.push('/business/${offer.bizId}');
  }

  void _clearSearch() {
    AzamanHaptics.toggle();
    _debounce?.cancel();
    _searchFocus.unfocus();
    _binding.clear();
    _fireSearch();
  }

  void _submitSearch(String _) {
    _debounce?.cancel();
    ref.read(marketplaceSearchProvider.notifier).submit(fetch: false);
    _fireSearch();
  }

  Future<void> _selectCategory(String? wire) async {
    AzamanHaptics.toggle();
    setState(() => _selectedCategory = wire);
    if (_mixActive) {
      await ref
          .read(marketplaceMixProvider.notifier)
          .selectCategory(MixDialCategoryBoundary.dialToMix(wire));
      if (_nearYouActive) _fireNearby();
    } else {
      _fireSearch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final panelColors = homePanelColors(theme);
    final panelFill = panelColors.background;
    final lowerFill = homeLowerFill(panelColors.isDark, theme.cardVariant);
    final colors = homeLowerColors(theme);

    ref.listen(marketplaceSearchProvider.select((s) => s.text), (_, text) {
      if (_searchCtrl.text != text) _searchCtrl.text = text;
      _onProviderTextChanged(text);
    });

    final storyExpandRatio = _storyRailRatio(context);

    final searchActive = ref.watch(
      marketplaceSearchProvider.select((s) => s.isActive),
    );
    final canPop = !searchActive;

    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        key: const ValueKey('marketplace-two-tone'),
        backgroundColor: lowerFill,
        body: Stack(
          children: [
            AzPullToRefresh(
              onRefresh: () async {
                if (_mixActive && _nearYouActive) {
                  await Future.wait([
                    ref.read(marketplaceMixProvider.notifier).retry(),
                    _fireNearby(),
                  ]);
                } else if (_mixActive) {
                  await ref.read(marketplaceMixProvider.notifier).retry();
                } else if (_viewMode == _ViewMode.list) {
                  await (_nearYouActive ? _fireNearby() : _refresh());
                } else {
                  await _fireNearby();
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ColoredBox(
                    key: const ValueKey('marketplace-upper-panel'),
                    color: panelFill,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: AzDoodleWallpaper(
                            page: DoodlePage.marketplace,
                            ink: panelColors.textPrimary,
                            fadeBottom: 64,
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.only(
                            top: MediaQuery.paddingOf(context).top,
                          ),
                          child: HomePanelScope(
                            colors: panelColors,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _header(panelColors),
                                _topSearch(panelColors),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) {
                        if (!ref.read(marketplaceNavFocusProvider)) {
                          ref.read(marketplaceNavFocusProvider.notifier).state =
                              true;
                        }
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ColoredBox(
                            color: panelFill,
                            child: SizedBox(
                              key: const ValueKey(
                                'marketplace_story_rail_extent',
                              ),
                              height:
                                  StoryRailCollapse.extentPx * storyExpandRatio,
                              width: double.infinity,
                              child: ClipRect(
                                child: OverflowBox(
                                  alignment: Alignment.topCenter,
                                  minHeight: StoryRailCollapse.extentPx,
                                  maxHeight: StoryRailCollapse.extentPx,
                                  child: Opacity(
                                    opacity: storyExpandRatio.clamp(0.0, 1.0),
                                    child: MarketplaceExpandedStories(
                                      onOpenBusiness: (bizId) {
                                        _openBusinessStories(context, bizId);
                                      },
                                      onBrowsePressed: () {
                                        setState(
                                          () => _selectedCategory = null,
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            key: const ValueKey('marketplace-tone-blend'),
                            height: 18,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [panelFill, lowerFill],
                              ),
                            ),
                          ),
                          Expanded(
                            child: HomePanelScope(
                              key: const ValueKey('marketplace-lower-area'),
                              colors: colors,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FollowOnboardingSpotlight(
                                    userId: ref.watch(authProvider).user?.id,
                                    onStart: () =>
                                        FollowOnboardingSheet.open(context),
                                  ),
                                  _controlRow(colors),
                                  Expanded(
                                    child: _mixActive
                                        ? _mixMode(colors)
                                        : (_viewMode == _ViewMode.list
                                              ? _listMode(colors)
                                              : _mapMode(colors)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mixMode(AzamanColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_nearYouActive)
          const MixProximityStrip(key: ValueKey('mix_proximity_strip')),
        const MixTaxonomyBubbleRail(),
        if (_nearYouActive)
          MixLocalFirstRails(
            key: const ValueKey('mix_local_first_rails'),
            onOpenStore: _openMixStore,
          ),
        Expanded(
          key: const ValueKey('mix_inplace_feed'),
          child: MixFeedSurface(
            onOpenStore: _openMixStore,
            bottomPadding: navBandClearance(context) + kNavBandGap,
          ),
        ),
      ],
    );
  }

  void _showStoreManagementSheet(AzamanColors colors) {
    final bizState = ref.read(myBusinessProvider);
    final isRegistered = bizState.profile != null;

    showModalBottomSheet(
      context: context,
      backgroundColor: colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: colors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                'Your Stores',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              if (isRegistered) ...[
                GestureDetector(
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    AzamanHaptics.nav();
                    context.push(AzRoutes.businessMarketDashboard);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.softSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.divider, width: 0.5),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: colors.accentSurface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: bizState.profile?.logoUrl != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: AzamanNetworkImage(
                                    imageUrl: bizState.profile!.logoUrl!,
                                    fit: BoxFit.cover,
                                  ),
                                )
                              : Icon(
                                  Icons.store_rounded,
                                  color: colors.accent,
                                  size: 22,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bizState.profile?.businessName ?? 'My Store',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Tap to manage',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: colors.textTertiary,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              GestureDetector(
                onTap: () {
                  Navigator.pop(sheetCtx);
                  AzamanHaptics.nav();
                  context.push(AzRoutes.businessRegister);
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.accentSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colors.accent.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          color: colors.isDark ? Colors.black : Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        isRegistered
                            ? 'Add another store'
                            : 'Register your business',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.accent,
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
    );
  }

  double _storyRailRatio(BuildContext context) {
    final scrollRatio = StoryRailCollapse.ratio(
      scrollOffset: _scrollOffset,
      reducedMotion: !AzMotion.of(context).travel,
    );
    return _storyPinCurve.value > scrollRatio
        ? _storyPinCurve.value
        : scrollRatio;
  }

  void _pinStoriesOpen(BuildContext context) {
    if (_storyPinHeld || _storyPinCtrl.value >= 1) return;
    _storyPinHeld = true;
    final reduced = !AzMotion.of(context).travel;
    if (!reduced) {
      _storyPinCtrl.forward(from: 0);
    }
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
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

  Widget _header(AzamanColors colors) {
    final storyExpandRatio = _storyRailRatio(context);
    final storyCollapsedOpacity = (1.0 - storyExpandRatio).clamp(0.0, 1.0);
    final showCollapsedStories = storyCollapsedOpacity > 0.5;

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: showCollapsedStories
                ? MarketplaceCollapsedAvatars(
                    onTap: () => _pinStoriesOpen(context),
                  )
                : Padding(
                    padding: const EdgeInsets.only(left: 20),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'Marketplace',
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
          const SizedBox(width: 6),
          _iconAction(
            icon: Icons.storefront_rounded,
            semanticLabel: 'Your stores',
            onTap: () =>
                _showStoreManagementSheet(ref.read(themeProvider).colors),
            colors: colors,
          ),
          const SizedBox(width: 6),
          _iconAction(
            icon: Icons.receipt_long_rounded,
            semanticLabel: 'Orders and bookings',
            onTap: () => context.push(AzRoutes.ordersBookings),
            colors: colors,
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: _mutedFill(colors),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                _viewSeg(Icons.view_agenda_outlined, _ViewMode.list, colors),
                _viewSeg(Icons.location_on_outlined, _ViewMode.map, colors),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const double kTopSearchHeight = 52;

  Widget _topSearch(AzamanColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
      child: AzGlassSurface(
        key: const ValueKey('marketplace-top-search-box'),
        tier: AzGlassTier.frosted,
        accent: colors.accent,
        castShadow: false,
        borderRadius: const BorderRadius.all(
          Radius.circular(kTopSearchHeight / 2),
        ),
        height: kTopSearchHeight,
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
                  hintText: 'Search shops, food and stays',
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
                          Icons.close_rounded,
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

  Color _mutedFill(AzamanColors colors) =>
      colors.isDark ? const Color(0xFF242424) : colors.softSurface;

  Widget _viewSeg(IconData icon, _ViewMode mode, AzamanColors colors) {
    final active = _viewMode == mode;
    return ScaleTap(
      onTap: () => _setViewMode(mode),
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
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _mutedFill(colors),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 18, color: colors.textPrimary),
        ),
      ),
    );
  }

  List<_MarketplaceCategoryOption> _categoryOptions(bool isDark) {
    Color accentFor(MarketplaceVertical v) =>
        verticalAccentFor(v, isDark).accent;
    return [
      const _MarketplaceCategoryOption(
        wire: null,
        icon: Icons.apps_rounded,
        label: 'All',
      ),
      _MarketplaceCategoryOption(
        wire: 'FOOD_BEVERAGE',
        icon: Icons.restaurant_rounded,
        label: 'Eat',
        accent: accentFor(MarketplaceVertical.eat),
      ),
      _MarketplaceCategoryOption(
        wire: 'RETAIL',
        icon: Icons.shopping_bag_rounded,
        label: 'Shop',
        accent: accentFor(MarketplaceVertical.shop),
      ),
      _MarketplaceCategoryOption(
        wire: 'LOGISTICS',
        icon: Icons.directions_bus_rounded,
        label: 'Ride',
        accent: accentFor(MarketplaceVertical.ride),
      ),
      _MarketplaceCategoryOption(
        wire: 'HOSPITALITY',
        icon: Icons.hotel_rounded,
        label: 'Stay',
        accent: accentFor(MarketplaceVertical.stay),
      ),
    ];
  }

  Widget _controlRow(AzamanColors colors) {
    final nearYou = _nearYouActive;
    final categories = _categoryOptions(colors.isDark);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            key: const ValueKey('marketplace-category-pills'),
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => _categoryPill(categories[i], colors),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                key: const ValueKey('marketplace-mix-entry'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleMixMode,
                onTapDown: (_) => setState(() => _mixEntryPressed = true),
                onTapUp: (_) => setState(() => _mixEntryPressed = false),
                onTapCancel: () => setState(() => _mixEntryPressed = false),
                child: AnimatedScale(
                  scale: _mixEntryPressed ? 0.96 : 1.0,
                  duration: const Duration(milliseconds: 110),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _mixActive
                          ? colors.accent.withValues(alpha: 0.12)
                          : colors.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _mixActive ? colors.accent : colors.divider,
                        width: _mixActive ? 1.2 : 0.5,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(2),
                          child: MixDie(active: _mixActive),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'Mix',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _mixActive
                                ? colors.accent
                                : colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              GestureDetector(
                key: const ValueKey('marketplace-near-you'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleNearYou,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: nearYou
                        ? colors.accent.withValues(alpha: 0.12)
                        : colors.card,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: nearYou ? colors.accent : colors.divider,
                      width: nearYou ? 1.2 : 0.5,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.near_me_rounded,
                        size: 14,
                        color: nearYou ? colors.accent : colors.textTertiary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Near You',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: nearYou
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: nearYou
                              ? colors.accent
                              : colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _categoryPill(
    _MarketplaceCategoryOption option,
    AzamanColors colors,
  ) {
    final selected = _selectedCategory == option.wire;
    final fill = selected
        ? (option.accent ?? colors.textPrimary)
        : colors.card;
    final ink = !selected
        ? colors.textPrimary
        : (option.accent == null
              ? colors.background
              : (option.accent!.computeLuminance() > 0.4
                    ? const Color(0xFF1A1F2B)
                    : Colors.white));
    return Semantics(
      button: true,
      selected: selected,
      label: 'Category: ${option.label}',
      child: GestureDetector(
        key: ValueKey('marketplace-category-${option.label}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectCategory(option.wire),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(999),
            border: selected ? null : Border.all(color: colors.divider),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(option.icon, size: 16, color: ink),
              const SizedBox(width: 6),
              Text(
                option.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openBusinessStories(BuildContext context, String bizId) async {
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
        context.push('/business/$bizId');
      }
    } catch (_) {
      if (context.mounted) {
        context.push('/business/$bizId');
      }
    }
  }

  String _categoryLabel(String? cat) {
    switch (cat) {
      case 'FOOD_BEVERAGE':
        return 'restaurants';
      case 'HOSPITALITY':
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

  void _showBusinessPreviewSheet(BusinessLocation loc) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => FutureBuilder(
        future: BusinessService().getBusinessByBizId(
          loc.bizId ?? loc.businessProfileId,
        ),
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final business = snap.data;
          if (business == null) {
            return Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text('Business not found'),
            );
          }
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Consumer(
              builder: (ctx2, ref, _) {
                final colors = ref.watch(themeProvider).colors;
                return Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: BusinessResultCard(
                    key: ValueKey('map-preview-${loc.id}'),
                    business: business,
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _recenterButton(AzamanColors colors) {
    return GestureDetector(
      onTap: () {
        if (_position != null && _mapController != null) {
          _mapController!.animateCamera(
            CameraUpdate.newLatLng(
              LatLng(_position!.latitude, _position!.longitude),
            ),
          );
        }
      },
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(Icons.my_location_rounded, color: colors.accent, size: 22),
      ),
    );
  }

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
            icon: Icons.wifi_off_outlined,
            title: 'Couldn\'t load nearby businesses',
            subtitle: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction: _fireNearby,
          ),
        ],
      );
    }

    if (state.locations.isEmpty) {
      if (_locationError != null && !_resolvingLocation) {
        return ListView(
          children: [
            const SizedBox(height: 60),
            AzamanEmptyState(
              key: const Key('marketplace-nearby-location-error'),
              icon: Icons.location_disabled_outlined,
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
            icon: Icons.near_me_outlined,
            title: 'No businesses nearby yet',
            subtitle: _selectedCategory != null
                ? 'No ${_categoryLabel(_selectedCategory)} within range — '
                      'try another category or clear filters.'
                : 'Nothing within your range right now. Try again later.',
          ),
        ],
      );
    }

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
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final loc = state.locations[i];
        return NearbyBusinessRow(
              location: loc,
              onTap: () {
                final bizId = loc.bizId ?? loc.businessProfileId;
                if (bizId.isEmpty) return;
                context.push(AzRoutes.businessProfile(bizId));
              },
            )
            .animate()
            .fadeIn(delay: (i * 50).ms, duration: 250.ms)
            .move(
              begin: const Offset(0, 8),
              end: const Offset(0, 0),
              duration: 220.ms,
            );
      },
    );
  }

  Widget _listMode(AzamanColors colors) {
    if (_nearYouActive) return _nearYouList(colors);

    final state = ref.watch(businessSearchProvider);

    if (state.isLoading) return _listShimmer(colors);

    if (state.error != null && state.results.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 60),
          AzamanEmptyState(
            key: const Key('marketplace-search-failure'),
            icon: Icons.wifi_off_outlined,
            title: 'Couldn\'t load businesses',
            subtitle: 'Check your connection and try again.',
            actionLabel: 'Retry',
            onAction: _fireSearch,
          ),
        ],
      );
    }

    final results = _applySortFilter(state.results);
    final rows = marketplaceGridRows(results);

    if (results.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 60),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  child: LottieBuilder.asset(
                    'assets/animations/success.json',
                    width: 120,
                    height: 120,
                    repeat: false,
                  ),
                ).animate().scale(
                  begin: const Offset(0.8, 0.8),
                  end: const Offset(1, 1),
                  duration: 400.ms,
                  curve: Curves.easeOutBack,
                ),
                const SizedBox(height: 12),
                Text(
                  'No businesses found',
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
                  style: TextStyle(fontSize: 13, color: colors.textTertiary),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      key: const ValueKey('marketplace_results_list'),
      controller: _scrollCtrl,
      padding: EdgeInsets.fromLTRB(
        12,
        4,
        12,
        navBandClearance(context) + kNavBandGap,
      ),
      itemCount:
          rows.length +
          ((state.hasMore || state.loadMoreError != null) ? 1 : 0),
      itemBuilder: (ctx, i) {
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
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Couldn\'t load more — retry'),
                  ),
                ),
              ),
            );
          }
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final row = rows[i];
        return Padding(
              key: ValueKey(
                row.isBanner
                    ? 'grid-row-${row.banner!.bizId}'
                    : 'grid-row-${row.cards.first.bizId}',
              ),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: MarketplaceGridRowView(row: row),
            )
            .animate()
            .fadeIn(
              delay: (i * 50).ms,
              duration: 300.ms,
              curve: Curves.easeOutCubic,
            )
            .slideY(
              begin: 0.08,
              end: 0,
              delay: (i * 50).ms,
              duration: 300.ms,
              curve: Curves.easeOutCubic,
            );
      },
    );
  }

  Widget _listShimmer(AzamanColors colors) {
    return Shimmer.fromColors(
      baseColor: colors.card,
      highlightColor: colors.softSurface,
      child: ListView.builder(
        key: const ValueKey('marketplace_shimmer_list'),
        padding: EdgeInsets.fromLTRB(
          12,
          4,
          12,
          navBandClearance(context) + kNavBandGap,
        ),
        itemCount: 4,
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 196,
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

  Widget _mapMode(AzamanColors colors) {
    final state = ref.watch(nearbySearchProvider);

    if (_position == null) return _locationPrompt(colors);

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
    if (locations.isEmpty) {
      return NearbyOutcome(error: state.error, onRetry: _fireNearby);
    }

    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: LatLng(_position!.latitude, _position!.longitude),
            zoom: 14,
          ),
          markers: markersFromSpecs(
            buildNearbyMarkerSpecs(locations),
            onTap: (spec) {
              final loc = nearbyLocationForSpec(locations, spec);
              if (loc != null) _showBusinessPreviewSheet(loc);
            },
          ),
          myLocationEnabled: true,
          myLocationButtonEnabled: false,
          onMapCreated: (controller) => _mapController = controller,
          style: colors.isDark ? _darkMapStyleJson : null,
        ),
        Positioned(
          right: 16,
          bottom: navBandClearance(context) + kNavBandGap,
          child: _recenterButton(colors),
        ),
      ],
    );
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
                Icons.location_on_outlined,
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
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.isDark ? Colors.black : Colors.white,
                      ),
                    )
                  : const Icon(Icons.location_on_outlined, size: 18),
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
