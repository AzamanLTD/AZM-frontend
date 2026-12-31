// =============================================================================
// BUSINESS PROFILE SCREEN — the store a member opens from the marketplace.
//
// This screen is the DATA + DELEGATION layer: it loads the business (by
// bizId, "BIZ-XXXX"), its locations, menu/catalog (with the server's cedi
// prices carried onto it), showcase, follow state, unpaid invoices and
// loyalty, and hands them to StorefrontFrame (the compact two-tone page).
//
// What fills the page is the store's OWN experience, chosen by
// [storefrontExperienceFor] from the vertical the server names
// (`GET /business/:bizId/experience`, AZM-backend #448: the merchant's
// choice among its own categories, else its category), or from the
// business's category when that read has no answer (404, an older server,
// a network error, a null vertical). The read runs alongside the business
// read and never holds the page:
//   • restaurants → the menu book (BusinessBookTab → the vertical stage →
//     RestaurantNativeMenuJourney): pages you turn, the dish dossier, the
//     paper-rip commit, and the order tray floating above the nav band;
//   • retail stores → the shelf (BusinessBookTab → the vertical stage →
//     RetailCollectionBox): a parallax shelf of the store's products, a
//     product dossier with size/colour swatches and "Add to bag", the bag
//     floating above the nav band, then the rest of the catalogue;
//   • hotels → the stay (StorefrontHotelStay): the hotel's real room
//     inventory by type with nightly prices, opening the booking flow;
//   • everything else → popular picks and the catalogue as product tiles.
//
// Everything the store can DO (cart/tray, hotel/transit booking routes, the
// full-screen catalog, invoices, reviews, locations, share, follow, save) is
// wired here as delegates.
// =============================================================================

import 'package:azaman/widgets/marketplace/store_bag_route.dart';
import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/assistant/assistant_routes.dart';
import 'package:azaman/assistant/menu_lookup.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';
import 'package:animations/animations.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/marketplace/following_sheet.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/shop_share_button.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/widgets/marketplace/store_cart_actions.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show storeFulfilmentOptionsProvider;
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart'
    show eatOptionsFor;
import 'package:azaman/marketplace/browse/store_interests.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/widgets/marketplace/discovery/store_suggestions.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serve_yourself.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_book.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_controller.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_table_join.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart'
    show RestaurantDish;
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/story_provider.dart' show storyFeedProvider;
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/models/store_welcome.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/storefront/widgets/store_arrival.dart';
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:azaman/screens/marketplace/ride_search_screen.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart'
    show StayEvents;
import 'package:azaman/storefront/widgets/component_store.dart';
import 'package:azaman/marketplace/experiences/transit/ride_presentation.dart';
import 'package:azaman/storefront/widgets/shop_presentation.dart';
import 'package:azaman/storefront/widgets/eat_presentation.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/store_offer.dart';
import 'package:azaman/marketplace/shop/cart_deals.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/my_invoices_screen.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/screens/presence/presence_sheet.dart';
import 'package:azaman/services/presence/presence_session.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/screens/marketplace/invoice_detail_screen.dart';
import 'package:azaman/screens/marketplace/business_book_tab.dart';
import 'package:azaman/screens/marketplace/table_booking_screen.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/marketplace/fuel/pump_note_page.dart';
import 'package:azaman/marketplace/fuel/station_page.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/featured_products_section.dart';
import 'package:azaman/widgets/restaurant_menu_flip_book.dart';
import 'package:azaman/widgets/loyalty_stamp_card.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/screens/marketplace/catalog_storefront_screen.dart';
import 'package:azaman/screens/marketplace/business_reviews_section.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/providers/server_bookmarks_provider.dart'
    show isBusinessSaved, toggleBusinessSaved;
import 'package:azaman/widgets/az_fit_text.dart';

class BusinessProfileScreen extends ConsumerStatefulWidget {
  final String bizId;
  final StorePresentation? publishedDesign;
  final StoreWelcome? publishedWelcome;
  final VoidCallback? onOpenSections;
  final String? initialProductId;
  final String? initialRoomId;
  final NearbyTill? nearbyTill;

  /// The branch of a fuel business to show first.
  final String? initialStationId;

  /// Injectable business-data seam. Production leaves this null (a real
  /// BusinessService is created); widget tests pass a counting fake so
  /// load-once invariants (e.g. invoices) can be proven.
  final BusinessService? service;

  /// Shown small to the business itself while it changes the look. Then it is
  /// a picture of the page, not a visit: it takes no search, names no place in
  /// the nav band and asks for nobody's bills.
  final bool asPreview;

  const BusinessProfileScreen({
    super.key,
    required this.bizId,
    this.publishedDesign,
    this.publishedWelcome,
    this.onOpenSections,
    this.initialProductId,
    this.initialRoomId,
    this.nearbyTill,
    this.initialStationId,
    this.service,
    this.asPreview = false,
  });

  @override
  ConsumerState<BusinessProfileScreen> createState() =>
      _BusinessProfileScreenState();
}

class _BusinessProfileScreenState extends ConsumerState<BusinessProfileScreen> {
  /// The Eat header's section rail asks the menu book to open at a section.
  /// The restaurant page's scroll and section rail.
  final _eatMenu = EatMenuController();

  /// How the customer is ordering here; null until they choose (an open
  /// table bill here makes it "at a table", else pickup).
  RestaurantOrderMode? _eatMode;
  bool _countedVisit = false;
  String? _browseAccount;
  bool _loading = true;
  String? _error;
  BusinessProfile? _business;
  StoreWelcome? _arrival;
  bool _arrived = false;
  bool _showTransition = false;
  bool _logoLeft = false;
  final _welcomeSource = GlobalKey();
  final _landing = GlobalKey();
  final _businessTide = GlobalKey<BusinessTideState>();
  final _hideMark = ValueNotifier(false);
  bool _eventsFirst = false;
  String? _firstBasketMode;

  // Resolve alongside locations. Once the page is visible, a late reply
  // must never interrupt the customer's first tap.
  Future<StoreWelcome?> _readWelcome(
    BusinessProfile b,
    Future<StoreExperience?> experience,
  ) async {
    if (_arrived ||
        widget.asPreview ||
        b.isSuspended ||
        widget.initialProductId != null ||
        widget.initialRoomId != null ||
        (widget.initialStationId != null &&
            b.category.toUpperCase() != 'FUEL') ||
        b.id.isEmpty ||
        ref.read(cartProvider).businessProfileId == b.id &&
            !ref.read(cartProvider).isEmpty) {
      return null;
    }
    final member = ref.read(authProvider).user?.id;
    // Resolve style independently of service eligibility. Older Studio
    // documents omitted the style entirely, including when switched off.
    Future<StoreWelcome> style() async {
      if (widget.publishedWelcome case final config?) return config;
      if (widget.publishedDesign != null) return StoreWelcome.standard;
      try {
        final source = storefrontExperienceProvider(b.id);
        ref.listenManual(source, (_, __) {});
        final data = await ref.read(source.future);
        return StoreWelcome.fromExperience(data) ?? StoreWelcome.standard;
      } catch (_) {
        return StoreWelcome.standard;
      }
    }

    final appearance = style().timeout(
      const Duration(milliseconds: 850),
      onTimeout: () => StoreWelcome.standard,
    );
    final live = await experience;
    if (!mounted || live?.pausedByOwner == true) return null;
    final category = (live?.vertical ?? b.category).toUpperCase();
    // Station inventory and requests belong only to primary Fuel businesses.
    if ((category == 'FUEL') != (b.category.toUpperCase() == 'FUEL')) {
      return null;
    }
    if (!const {
      'FOOD_BEVERAGE',
      'RESTAURANT',
      'RETAIL',
      'HOSPITALITY',
      'LOGISTICS',
      'TRANSIT',
      'FUEL',
    }.contains(category)) {
      return null;
    }
    _storeExperience = live;
    if ((category == 'FOOD_BEVERAGE' || category == 'RESTAURANT') &&
        member != null) {
      try {
        ref.listenManual(myDineInTabsProvider, (_, __) {});
        final tabs = await ref.read(myDineInTabsProvider.future);
        if (!mounted || eatTabAt(b, tabs) != null) return null;
      } catch (_) {
        // A failed tab read cannot grant service or suppress the entrance.
        _arrivalBrowseOnly = true;
      }
    }
    final welcome = await appearance;
    if (!mounted || _arrived || ref.read(authProvider).user?.id != member) {
      return null;
    }
    return welcome;
  }

  bool _arrivalBrowseOnly = false;

  void _enter(BusinessProfile b, ArrivalAction action) {
    if (_arrived || !mounted || _arrival == null) return;
    final dining = _experienceBusiness.category.toUpperCase();
    setState(() {
      _arrival = null;
      _arrived = true;
      _eventsFirst = action == ArrivalAction.events;
    });
    final enteredAs = ref.read(authProvider).user?.id;
    void continueService() {
      if (!mounted ||
          _business?.id != b.id ||
          ref.read(authProvider).user?.id != enteredAs ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      switch (action) {
        case ArrivalAction.dineIn:
          if (b.selfServiceDineIn) unawaited(_scanTable());
        case ArrivalAction.seats:
        case ArrivalAction.parcel:
          pushWithHorizontalTransition<void>(
            context,
            RideSearchScreen(
              businessProfileId: b.id,
              initialParcel: action == ArrivalAction.parcel,
            ),
          );
        case ArrivalAction.request:
          final choices = _welcomeStations(b);
          if (choices.length == 1 &&
              choices.single.statusAt(DateTime.now()).open != false) {
            _openPump(b, choices.single);
          }
        default:
          break;
      }
    }

    final tide = _businessTide.currentState;
    if (tide != null) {
      tide.depart(continueService);
    } else {
      continueService();
    }
    switch (action) {
      case ArrivalAction.pickup:
      case ArrivalAction.delivery:
        final mode = action == ArrivalAction.pickup
            ? RestaurantOrderMode.takeaway
            : RestaurantOrderMode.delivery;
        if (dining == 'RETAIL') {
          _firstBasketMode = mode.basketChoice;
        } else {
          // Eat already puts the latest mode on the dish. A customer can
          // switch to takeaway or join a table before adding a first item.
          _chooseMenuMode(b.id, mode);
        }
      case ArrivalAction.seats:
      case ArrivalAction.parcel:
      case ArrivalAction.request:
      case ArrivalAction.dineIn:
      case ArrivalAction.rooms:
      case ArrivalAction.station:
      case ArrivalAction.events:
      case ArrivalAction.browse:
        break;
    }
  }

  // Opening a station from the directory is still a storefront visit. Keep
  // its service choice scoped to the selected outlet even if a refresh
  // removes that outlet or a different station becomes the primary one.
  List<StationDetails> _welcomeStations(BusinessProfile business) {
    final id = widget.initialStationId;
    final available = arrivalStations(business, _stations);
    if (id == null) return available;
    final selected = available.where((s) => s.place.id == id).toList();
    return selected.length == 1 ? selected : const [];
  }

  void _openPump(BusinessProfile business, StationDetails station) {
    pushWithHorizontalTransition<void>(
      context,
      PumpNotePage(
        businessId: business.id,
        bizId: business.bizId,
        station: station.place,
        title: business.businessName,
        isTesting: business.isTesting,
        brand:
            business.storefrontAccent ?? ref.read(themeProvider).colors.accent,
        design: widget.publishedDesign,
      ),
    );
  }

  List<StationDetails> _stations = const [];
  bool _stationsFailed = false;
  List<BusinessLocation> _locations = const [];

  /// The server's answer on which experience this store opens into, or
  /// null (not answered yet, or no answer: the category decides).
  StoreExperience? _storeExperience;

  /// True once that read has ended, with or without an answer.
  bool _experienceSettled = false;

  // Marketplace v2: Follow state
  bool _isFollowing = false;
  bool _followLoading = false;
  int _followRevision = 0;

  /// Whether this shop's news comes to the person. Null when the server does
  /// not say, or they do not follow it.
  bool? _news;

  // Marketplace showcase slides (banner priority #1).
  List<Map<String, dynamic>> _showcaseSlides = const [];

  /// The store's own loyalty program and the user's stamps on it; null when
  /// the store has none (then no card is shown).
  UserLoyaltyCard? _loyaltyCard;

  // Catalog data for the in-sheet product surface + the full catalog routes.
  List<CatalogSection> _menuSections = const [];
  List<BusinessProduct> _uncategorisedProducts = const [];
  bool _menuLoading = false;
  bool _menuFailed = false;
  late final AppLifecycleListener _menuLifecycle;

  // Signed-in user's unpaid invoices from this business (Pay invoice action).
  // The DETAILS are cached in stable parent state by _loadUnpaidInvoices()
  // exactly once per load: the storefront shell rebuilds its product subtree
  // on every draggable-sheet extent tick, so no widget below the screen may
  // ever create a Future / start network work during a rebuild. The section
  // renders purely from this state.
  int _invoiceGeneration = 0;
  int get _unpaidInvoices => _unpaidInvoiceDetails.length;
  List<BusinessInvoice> _unpaidInvoiceDetails = const [];
  BusinessService get _service => widget.service ?? BusinessService();

  @override
  void initState() {
    super.initState();
    _menuLifecycle = AppLifecycleListener(
      onResume: () {
        final business = _business;
        if (business != null && !widget.asPreview) {
          ref.invalidate(storeFulfilmentOptionsProvider(business.id));
          ref.invalidate(arrivalOptionsProvider(business.id));
        }
        if (business == null ||
            _menuLoading ||
            !const {
              'FOOD_BEVERAGE',
              'RESTAURANT',
              'RETAIL',
            }.contains(business.category)) {
          return;
        }
        unawaited(_loadMenu(business.bizId));
      },
    );
    if (!widget.asPreview) {
      ref.listenManual(
        moneyAccessProvider.select((access) => access.canViewMoney),
        (_, open) => _resetBills(reload: open),
      );
      ref.listenManual(authProvider.select((auth) => auth.user?.id), (
        _,
        member,
      ) {
        _arrival = null;
        _arrived = true;
        _firstBasketMode = null;
        _resetBills(reload: false);
        _followRevision++;
        setState(() {
          _isFollowing = false;
          _news = null;
        });
        final id = _business?.id;
        if (member != null && id != null) unawaited(_loadFollowState(id));
      });
    }
    _load();
  }

  void _resetBills({required bool reload}) {
    _invoiceGeneration++;
    setState(() => _unpaidInvoiceDetails = const []);
    final business = _business;
    if (reload && business != null) unawaited(_loadUnpaidInvoices(business));
  }

  @override
  void dispose() {
    _hideMark.dispose();
    _menuLifecycle.dispose();
    _eatMenu.dispose();
    // Leaving the store hands search scope back to its world (or the whole
    // marketplace when the category is unknown). The notifier was captured
    // when the scope was claimed; when the whole ProviderScope is being torn
    // down (app exit, tests) it is already unmounted and there is no scope
    // left to hand back.
    //
    // dispose runs while the navigator finalises the tree, and Riverpod
    // refuses a provider change at that moment, so the hand-back waits one
    // microtask. The notifier is checked again then: the scope may have been
    // unmounted in between.
    final business = _business;
    final search = _claimedSearch;
    if (search != null && search.mounted) {
      final category = business?.category ?? '';
      scheduleMicrotask(() {
        if (!search.mounted) return;
        if (category.isNotEmpty) {
          search.setScope(MarketplaceSearchScope.world, worldWire: category);
        } else {
          search.setScope(MarketplaceSearchScope.marketplace);
        }
      });
    }
    super.dispose();
  }

  /// The search notifier this screen scoped to its store (null until loaded).
  MarketplaceSearchNotifier? _claimedSearch;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final service = _service;
    // Alongside the business read, never awaited by it: the page opens on
    // the category's experience if this has not answered yet.
    final experience = service
        .getStoreExperience(widget.bizId)
        .catchError((Object _) => null);
    try {
      final business = await service.getBusinessByBizId(widget.bizId);
      if (business == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'Business not found.';
        });
        return;
      }
      if (!mounted) return;
      _arrivalBrowseOnly = false;
      final welcome = _readWelcome(business, experience);
      // Locations are non-critical — failure shouldn't blank the page.
      List<BusinessLocation> locations = const [];
      _stationsFailed = false;
      try {
        if (business.category.toUpperCase() == 'FUEL' &&
            widget.service == null) {
          _stations = await StationReader(
            ref.read(apiClientProvider),
          ).read((businessId: business.id, bizId: widget.bizId, manage: false));
          locations = [for (final s in _stations) s.place];
        } else {
          locations = await service.getPublicLocations(widget.bizId);
          _stations = [for (final l in locations) StationDetails(l, null)];
        }
      } catch (_) {
        _stations = const [];
        _stationsFailed = true;
      }
      // Time spent fetching the locations should not consume the grace
      // period for the welcome. Never interrupt an already visible page.
      final arrival = await welcome.timeout(
        const Duration(seconds: 2),
        onTimeout: () {
          // A slow style or availability read must not skip the opening or
          // authorize an action. Never replace a visible page when it arrives.
          _arrivalBrowseOnly = true;
          return widget.publishedWelcome ?? StoreWelcome.standard;
        },
      );
      if (!mounted) return;
      setState(() {
        _arrival = _arrived ? null : arrival;
        _logoLeft =
            widget.publishedWelcome?.logoLeft ?? arrival?.logoLeft ?? _logoLeft;
        _arrived = _arrival == null;
        _showTransition = _arrival != null;
        _business = business;
        _locations = locations;
        _loading = false;
      });
      unawaited(
        experience.then((answer) {
          if (!mounted) return;
          setState(() {
            _experienceSettled = true;
            if (answer != null) _storeExperience = answer;
          });
          // The menu may have loaded first, before the store was known to be
          // a shop or a restaurant.
          _showSharedItem();
        }),
      );
      if (widget.asPreview) {
        _loadMenu(business.bizId);
        _loadShowcase(business.id);
        return;
      }
      // Overhaul 02 §4.2 — while this store is open, marketplace search is
      // scoped to it (placeholders: `Search for food in "<store>"`).
      final search = ref.read(marketplaceSearchProvider.notifier);
      _claimedSearch = search;
      search.setScope(
        MarketplaceSearchScope.store,
        worldWire: business.category,
        storeBizId: business.bizId,
      );
      _loadUnpaidInvoices(business);
      _loadMenu(business.bizId);
      _loadFollowState(business.id);
      _loadShowcase(business.id);
      _loadLoyalty(business);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = plainError(e);
      });
    }
  }

  Future<void> _loadFollowState(String businessId) async {
    final revision = ++_followRevision;
    try {
      final res = await ref
          .read(apiClientProvider)
          .get('/follows/check/$businessId');
      final data = jsonDecode(res.body);
      if (mounted &&
          revision == _followRevision &&
          _business?.id == businessId &&
          data['success'] == true &&
          data['isFollowing'] is bool) {
        setState(() {
          _isFollowing = data['isFollowing'] as bool;
          _news = data['news'] is bool ? data['news'] as bool : null;
        });
      }
    } catch (_) {}
  }

  /// The store's active loyalty program, with the user's stamps if they
  /// already have a card. Read-only: it never enrols the user (the card
  /// endpoint creates one on view, so it is not used here).
  Future<void> _loadLoyalty(BusinessProfile business) async {
    try {
      final client = ref.read(apiClientProvider);
      final programsRes = await client.get(
        '/loyalty/business/${business.id}/programs',
      );
      final programs =
          (jsonDecode(programsRes.body)['data'] as List?)
              ?.whereType<Map>()
              .map(
                (e) => BusinessLoyaltyProgram.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .where((p) => p.isActive && p.stampsRequired > 0)
              .toList() ??
          const [];
      if (programs.isEmpty) return;
      final program = programs.first;
      var stamps = 0;
      try {
        final cardsRes = await client.get('/loyalty/me/cards');
        final cards =
            (jsonDecode(cardsRes.body)['data'] as List?)?.whereType<Map>() ??
            const [];
        for (final c in cards) {
          final programId =
              (c['loyaltyProgramId'] ??
                      (c['loyaltyProgram'] is Map
                          ? c['loyaltyProgram']['id']
                          : null))
                  ?.toString();
          if (programId == program.id) {
            stamps = (c['stampsCollected'] as num?)?.toInt() ?? 0;
            break;
          }
        }
      } catch (_) {
        /* no cards yet: 0 stamps */
      }
      if (!mounted) return;
      setState(() {
        _loyaltyCard = UserLoyaltyCard(
          programId: program.id,
          businessName: business.businessName,
          type: program.type,
          stampsCollected: stamps,
          stampsRequired: program.stampsRequired,
          rewardDescription: program.rewardDescription,
        );
      });
    } catch (_) {
      // No program, or it could not load: show no card rather than a guess.
    }
  }

  Future<void> _loadShowcase(String businessId) async {
    try {
      final res = await ref
          .read(apiClientProvider)
          .get('/showcases/$businessId');
      final data = jsonDecode(res.body);
      if (mounted) {
        // Handle multiple response shapes: {'data': [...]}, {'items': [...]},
        // {'slides': [...]}, or a bare List. Also handle URL-string lists
        // (demo seed returns ['url1', 'url2', ...]) by wrapping them as maps.
        final List rawList;
        if (data is List) {
          rawList = data;
        } else if (data['data'] is List) {
          rawList = data['data'] as List;
        } else if (data['items'] is List) {
          rawList = data['items'] as List;
        } else if (data['slides'] is List) {
          rawList = data['slides'] as List;
        } else {
          rawList = [];
        }
        final slides = <Map<String, dynamic>>[];
        for (final item in rawList) {
          if (item is Map<String, dynamic>) {
            slides.add(item);
          } else if (item is String) {
            slides.add({'mediaUrl': item});
          }
        }
        setState(() => _showcaseSlides = slides);
      }
    } catch (_) {}
  }

  /// Best-effort load of the signed-in user's unpaid invoices from this
  /// business — drives the "Outstanding Bills" section and the conditional
  /// "Pay Invoice" action. Runs once per unlocked visit and caches the details
  /// in parent state: sheet-extent rebuilds must never initiate network work.
  /// Silent on error (e.g. signed-out browsing) so the page still renders.
  Future<void> _loadUnpaidInvoices(BusinessProfile business) async {
    if (widget.asPreview || !ref.read(moneyAccessProvider).canViewMoney) return;
    final generation = ++_invoiceGeneration;
    try {
      final page = await _service.getMyInvoices(status: 'SENT');
      if (!mounted ||
          generation != _invoiceGeneration ||
          !ref.read(moneyAccessProvider).canViewMoney) {
        return;
      }
      final invoices = page.invoices
          .where((i) => i.businessProfileId == business.id)
          .toList(growable: false);
      setState(() {
        _unpaidInvoiceDetails = invoices;
      });
    } catch (_) {}
  }

  bool _openedSharedItem = false;

  void _reviewDish(MenuHit hit) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final page = _eatPage;
    final section = page?.data.sections
        .where(
          (s) => s.items.any(
            (i) =>
                i.product.id == hit.item.id &&
                i.product.businessProfileId == hit.item.businessProfileId &&
                i.product.priceGhs == hit.item.priceGhs &&
                i.product.name == hit.item.name &&
                i.product.locationId == hit.item.locationId &&
                i.availableNow,
          ),
        )
        .firstOrNull;
    if (page == null || section == null || !hit.canReview) {
      _loadMenu(_business!.bizId);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The menu changed. Check the refreshed menu before ordering.',
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EatServeYourself(
          config: page,
          sectionId: section.id,
          initialProductId: hit.item.id,
        ),
      ),
    );
  }

  void _showSharedItem() {
    final id = widget.initialProductId;
    if (id == null || id.isEmpty || _openedSharedItem) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _openedSharedItem ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final store = _business;
      if (store == null || store.isSuspended) return;
      // Nothing can be said about the item until the catalogue is here.
      if (_menuLoading || _menuFailed) return;
      if (_experience == StorefrontExperience.restaurant) {
        final page = _eatPage;
        final section = page?.data.sections
            .where(
              (s) => s.items.any(
                (i) =>
                    i.product.id == id &&
                    i.product.isActive &&
                    i.product.businessProfileId == store.id,
              ),
            )
            .firstOrNull;
        _openedSharedItem = true;
        if (page == null || section == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('This dish is no longer listed.')),
          );
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EatServeYourself(
              config: page,
              sectionId: section.id,
              initialProductId: id,
            ),
          ),
        );
        return;
      }
      if (_experience != StorefrontExperience.retail) {
        // A plain store page (or one with an empty catalogue) still owes the
        // person the item they tapped, once its experience is known.
        if (_experience != StorefrontExperience.generic ||
            !_experienceSettled ||
            store.category.toUpperCase() == 'FUEL') {
          return;
        }
      }
      _openedSharedItem = true;
      final product =
          [
                for (final section in _menuSections)
                  if (section.isActive) ...section.products,
                ..._uncategorisedProducts,
              ]
              .where(
                (p) =>
                    p.id == id && p.businessProfileId == store.id && p.isActive,
              )
              .firstOrNull;
      if (product == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This product is no longer listed.')),
        );
        return;
      }
      _openOrderSheet(product: product, asPage: true);
    });
  }

  Future<void> _loadMenu(String bizId) async {
    if (_menuLoading) return;
    setState(() => _menuLoading = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/business/$bizId/menu');
      if (response.statusCode != 200) {
        throw ApiException(
          message: 'Menu unavailable',
          statusCode: response.statusCode,
        );
      }
      final body = jsonDecode(response.body);
      if (body is! Map ||
          body['success'] == false ||
          body['sections'] is! List) {
        throw const FormatException('Menu unavailable');
      }
      final sections = body['sections'] as List<dynamic>;
      // The backend sends `uncategorised` (getPublicMenu); the older key is
      // read too. Reading only the old one hid every product not in a section.
      final uncategorised =
          (body['uncategorised'] ?? body['uncategorisedProducts'])
              as List<dynamic>? ??
          [];
      // The menu carries each item's cedi price (priceGhs, backend #447).
      // An older server's menu has none; then the storefront product read
      // fills them in, best effort (without it the menu keeps its prices).
      final ghsById = menuCarriesGhsPrices(body)
          ? const <String, String>{}
          : await _serverGhsPrices();
      if (!mounted) return;
      setState(() {
        _menuSections = sectionsWithServerGhsPrices(
          sections
              .map((e) => CatalogSection.fromJson(e as Map<String, dynamic>))
              .toList(),
          ghsById,
        );
        _uncategorisedProducts = withServerGhsPrices(
          uncategorised
              .map((e) => BusinessProduct.fromJson(e as Map<String, dynamic>))
              .toList(),
          ghsById,
        );
        _menuLoading = false;
        _menuFailed = false;
      });
      _showSharedItem();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (error is ApiException &&
            const {401, 403, 404, 410}.contains(error.statusCode)) {
          _menuSections = const [];
          _uncategorisedProducts = const [];
          _eatPage = null;
        }
        _menuLoading = false;
        _menuFailed = true;
      });
    }
  }

  /// id → the server's cedi price for this store's products (empty when the
  /// read fails or the store has none).
  Future<Map<String, String>> _serverGhsPrices() async {
    final business = _business;
    if (business == null) return const {};
    try {
      final data = await ref.read(
        storefrontProductsProvider(business.id).future,
      );
      return ghsPricesFromStorefrontProducts(data);
    } catch (_) {
      return const {};
    }
  }

  Future<void> _toggleFollow() async {
    if (_followLoading) return;
    final account = ref.read(authProvider).user?.id;
    final bizId = _business?.id;
    if (bizId == null) return;
    bool current() =>
        mounted &&
        _business?.id == bizId &&
        ref.read(authProvider).user?.id == account;
    if (_isFollowing && _news != null) {
      final stop = await showFollowing(
        context,
        businessId: bizId,
        name: _business?.businessName ?? 'this shop',
        news: _news!,
        onNews: (wanted) {
          if (current()) _news = wanted;
        },
      );
      if (stop != true || !current() || _followLoading) return;
    }
    setState(() => _followLoading = true);
    final wasFollowing = _isFollowing;

    try {
      final client = ref.read(apiClientProvider);
      _followRevision++;
      final response = wasFollowing
          ? await client.delete('/follows/$bizId')
          : await client.post('/follows', {'businessProfileId': bizId});
      if (!current()) return;
      if (jsonDecode(response.body)['success'] != true) {
        throw const FormatException('Could not confirm the follow change.');
      }
      setState(() {
        _isFollowing = !wasFollowing;
        _news = null;
      });
      // Existing rails stay mounted under a pushed venue. Refresh them
      // only once the server confirms this account's change.
      if (ref.exists(followingListProvider)) {
        unawaited(ref.read(followingListProvider.notifier).load());
      }
      if (ref.exists(storyFeedProvider)) {
        unawaited(ref.read(storyFeedProvider.notifier).load());
      }
      if (!wasFollowing) unawaited(_loadFollowState(bizId));
    } catch (e) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(plainError(e)), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _followLoading = false);
    }
  }

  /// A product's order button: into the cart (paid from there). With no
  /// product (the store's main button), the catalog to choose from. These
  /// used to open the friend-chat deal form, which fails on a store page.
  Future<void> _openOrderSheet({
    BusinessProduct? product,
    String? detailStyle,
    bool asPage = false,
  }) async {
    final business = _business;
    if (business == null) return;
    if (product == null) {
      _openCatalogView();
      return;
    }
    // A shop's product opens as its own page (photo or 3D turn, options,
    // delivery, a fixed buy bar); the page adds through the same action.
    // [asPage]: a shared link shows the item and never adds it to the cart.
    if (asPage || _experience == StorefrontExperience.retail) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ShopProductPage(
            returnsToBag: _experience == StorefrontExperience.retail,
            detailStyle: detailStyle,
            business: business,
            product: product,
            moreFromShop: [
              for (final section in _menuSections) ...section.products,
              ..._uncategorisedProducts,
            ],
          ),
        ),
      );
      return;
    }
    await addStoreProductToCart(
      context,
      ref,
      business: business,
      product: product,
    );
  }

  void _shareBusiness(BusinessProfile business) {
    final share = MarketplaceShare.store(business);
    if (share == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This store cannot be shared.')),
      );
      return;
    }
    showMarketplaceShareSheet(context, share);
  }

  Future<void> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// Label for the catalog shortcut, adapted to the business vertical.
  static String _catalogTabLabel(String? category) =>
      BusinessCategories.catalogLabel(category);

  /// Empty-state icon + copy for the catalog, per vertical.
  static ({IconData icon, String text}) _catalogEmptyState(String? category) {
    switch (category) {
      case 'FOOD_BEVERAGE':
        return (
          icon: HugeIconsStroke.restaurant01,
          text: 'Menu not yet available',
        );
      case 'RETAIL':
      case 'TECHNOLOGY':
        return (
          icon: HugeIconsStroke.shoppingBag01,
          text: 'No products listed yet',
        );
      case 'HEALTH_WELLNESS':
      case 'FREELANCE_SERVICES':
      case 'FINANCIAL_SERVICES':
        return (icon: HugeIconsStroke.ruler, text: 'No services listed yet');
      case 'EDUCATION':
        return (
          icon: HugeIconsStroke.mortarboard01,
          text: 'No courses listed yet',
        );
      case 'ENTERTAINMENT':
        return (
          icon: HugeIconsStroke.ticket01,
          text: 'No experiences listed yet',
        );
      case 'HOSPITALITY':
      case 'REAL_ESTATE':
        return (icon: HugeIconsStroke.house03, text: 'No amenities listed yet');
      case 'LOGISTICS':
        return (icon: HugeIconsStroke.bus01, text: 'No add-ons listed yet');
      default:
        return (icon: HugeIconsStroke.store01, text: 'Nothing listed yet');
    }
  }

  // ── Banner priority: showcase → coverImageUrl → fallback ────────────
  String? get _bannerUrl {
    final business = _business;
    if (business == null) return null;
    String? clean(String? url) => (url != null && url.isNotEmpty) ? url : null;
    final showcase = _showcaseSlides.isNotEmpty
        ? clean(_showcaseSlides.first['mediaUrl'] as String?)
        : null;
    return showcase ?? clean(business.coverImageUrl);
  }

  bool get _hasCatalog =>
      _menuSections.isNotEmpty || _uncategorisedProducts.isNotEmpty;

  // ── The store's experience (the lower area of the store page) ─────────────

  /// Which experience this store opens into.
  StorefrontExperience get _experience => storefrontExperienceFor(
    _business!,
    hasMenu: _hasCatalog,
    vertical: _storeExperience?.vertical,
  );

  /// The business as its experience reads it: when the server names a
  /// vertical other than the primary category (a declared offering the
  /// merchant chose), the stage takes its preset from that vertical.
  BusinessProfile get _experienceBusiness {
    final business = _business!;
    final vertical = _storeExperience?.vertical;
    return vertical == null || vertical == business.category.toUpperCase()
        ? business
        : business.withExperienceCategory(vertical);
  }

  /// Restaurants open into the menu book: pages you turn, a dish dossier
  /// with its options, the paper-rip commit and the order tray (the frame
  /// floats the tray above the nav band; the cart is the tray).
  Widget _cartDeals(AzamanColors colors) {
    if (widget.asPreview) {
      return const SizedBox.shrink();
    }
    return CartDeals(bizId: widget.bizId, color: colors.textSecondary);
  }

  Widget _restaurantBody(BuildContext context, AzamanColors colors) {
    final business = _experienceBusiness;
    // The book is a fixed object at its natural proportion (FlipBookFrame:
    // 0.68, at most 460 wide); the page scrolls to it rather than squeezing
    // it under the header. Room for the order-mode switch and page controls.
    final width = MediaQuery.sizeOf(context).width;
    final bookWidth = (width - 32).clamp(240.0, 460.0);
    final height = 64 + bookWidth / 0.68 + 16 + 56;
    return SizedBox(
      height: height,
      child: _restaurantBook(context, colors, business),
    );
  }

  Widget _restaurantBook(
    BuildContext context,
    AzamanColors colors,
    BusinessProfile business,
  ) {
    return BusinessBookTab(
      key: const Key('storefront-restaurant'),
      business: business,
      colors: colors,
      onNavigate: (route) => context.push(route),
      onOpenOrderSheet: _openCatalogView,
      onOpenCatalogView: _openCatalogView,
      menuSections: _menuSections,
      uncategorisedProducts: _uncategorisedProducts,
      onOrderProduct: (p) => _openOrderSheet(product: p),
      hostsTrayRail: false,
    );
  }

  EatServingState _eatServing(MenuDocument menu, DateTime now) {
    final location = _locations.isEmpty
        ? null
        : _locations.firstWhere(
            (l) => l.isPrimary,
            orElse: () => _locations.first,
          );
    return EatServingState.of(menu: menu, location: location, now: now);
  }

  /// Only the basket for this restaurant can influence the menu.
  RestaurantOrderMode _menuMode(String id, bool hasTab) {
    final fallback =
        _eatMode ??
        (hasTab ? RestaurantOrderMode.dineIn : RestaurantOrderMode.takeaway);
    if (widget.asPreview) return fallback;
    final choice = ref.watch(
      cartProvider.select(
        (cart) => cart.businessProfileId == id && !cart.isEmpty
            ? cart.fulfilment
            : null,
      ),
    );
    return fallback.withBasketChoice(choice);
  }

  void _chooseMenuMode(String id, RestaurantOrderMode mode) {
    final choice = mode.basketChoice;
    if (!widget.asPreview && choice != null) {
      ref.read(cartProvider.notifier).chooseFulfilment(id, choice);
    }
    setState(() => _eatMode = mode);
  }

  EatPageConfig _eatConfig(AzamanColors colors) {
    final business = _experienceBusiness;
    final now = eatStoreClock();
    final products = ref.watch(storefrontProductsProvider(business.id));
    final dishes =
        products.whenOrNull(data: eatDishesFrom) ??
        const <String, RestaurantDish>{};
    final menu = MenuDocument.build(
      sections: _menuSections,
      uncategorised: _uncategorisedProducts,
      dishesById: dishes,
      now: now,
    );
    final tab = eatTabAt(
      business,
      ref.watch(myDineInTabsProvider).valueOrNull ?? const [],
    );
    final selected = _menuMode(business.id, tab != null);
    final status = widget.asPreview ? null : ref.watch(eatOptionsFor(business));
    final service = status?.isLoading == true ? null : status?.asData?.value;
    final pickup = service?.pickup ?? widget.asPreview;
    final delivery = service?.delivery ?? widget.asPreview;
    final mode = switch (selected) {
      _ when !pickup && !delivery => RestaurantOrderMode.dineIn,
      RestaurantOrderMode.takeaway when !pickup && delivery =>
        RestaurantOrderMode.delivery,
      RestaurantOrderMode.delivery when !delivery && pickup =>
        RestaurantOrderMode.takeaway,
      _ => selected,
    };
    return _eatPage = EatPageConfig(
      business: business,
      data: EatMenuData.of(menu),
      serving: _eatServing(menu, now),
      ordering: EatOrdering(
        ref: ref,
        business: business,
        dishes: dishes,
        mode: mode,
        colors: colors,
        tab: tab,
        checkServices: !widget.asPreview,
      ),
      mode: mode,
      pickup: pickup,
      delivery: delivery,
      onMode: (m) => _chooseMenuMode(business.id, m),
      tab: tab,
      canScanTable: business.selfServiceDineIn,
      onScanTable: _scanTable,
      onOpenTab: (t) => context.push('/business-market/dine-in/${t.id}'),
      onOpenMenuBook: _openMenuBook,
      canBookTable: business.acceptsReservations,
      onBookTable: _bookTable,
    );
  }

  /// "Book a table": free times for the party, the guest's own bookings
  /// here, and the waitlist.
  void _bookTable() {
    final business = _experienceBusiness;
    AzamanHaptics.nav();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TableBookingScreen(
          bizId: business.bizId.isNotEmpty ? business.bizId : business.id,
          businessName: business.businessName,
          businessProfileId: business.id,
          isTesting: business.isTesting,
        ),
      ),
    );
  }

  /// One line under the store's name once the cover has scrolled away.
  String? _eatSubtitle() {
    final menu = MenuDocument.build(
      sections: _menuSections,
      uncategorised: _uncategorisedProducts,
      dishesById: const {},
      now: eatStoreClock(),
    );
    final s = _eatServing(menu, eatStoreClock());
    final until = s.detail?.split(' · ').first;
    return until == null || until.isEmpty
        ? s.headline
        : '${s.headline} · $until';
  }

  /// The menu book, full screen: the restaurant's printed menu, page by page.
  /// The Eat page as last built; the menu book prints from it.
  EatPageConfig? _eatPage;

  void _openMenuBook() {
    final page = _eatPage;
    if (page != null) {
      AzamanHaptics.nav();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => EatMenuBook(config: page),
        ),
      );
      return;
    }
    final theme = ref.read(themeProvider);
    final tones = StorefrontTones.of(theme);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (pageContext) => Scaffold(
          backgroundColor: tones.lowerFill,
          appBar: AppBar(
            backgroundColor: tones.lowerFill,
            foregroundColor: tones.lower.textPrimary,
            elevation: 0,
            title: Text(_business?.businessName ?? 'Menu'),
          ),
          body: ListView(children: [_restaurantBody(pageContext, tones.lower)]),
        ),
      ),
    );
  }

  /// Scans the code on a table and opens (or rejoins) the customer's bill
  /// there.
  Future<void> _scanTable() async {
    final token = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen.pickTable()),
    );
    if (token == null || !mounted) return;
    try {
      final tab = await joinTableByToken(ref.read(apiClientProvider), token);
      if (!mounted) return;
      ref.invalidate(myDineInTabsProvider);
      setState(() => _eatMode = RestaurantOrderMode.dineIn);
      AzamanHaptics.confirm();
      final where = tab.tableLabel == null || tab.tableLabel!.isEmpty
          ? 'your table'
          : 'table ${tab.tableLabel}';
      final business = _business;
      if (business != null && eatTabAt(business, [tab]) == null) {
        // A code from another restaurant: the bill is there, not here.
        context.push('/business-market/dine-in/${tab.id}');
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You are at $where. Order straight to it.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(eatTableJoinRefusal(e.code, e.message))),
      );
    } catch (_) {
      if (!mounted) return;
      AzamanHaptics.warn();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open your table. Please ask a waiter.'),
        ),
      );
    }
  }

  /// Retail stores open onto the shelf: the store's products on a parallax
  /// shelf, each opening a dossier with its swatches and "Add to bag" (the
  /// bag floats above the nav band), then the whole catalogue and bills.
  Widget _retailBody(
    BuildContext context,
    AzamanColors colors, {
    bool suggest = false,
  }) {
    final business = _experienceBusiness;
    // The stage reads `business.products`; hand it the catalogue this page
    // loaded (with the server's cedi prices carried on).
    final shelf = business.withProducts([
      for (final section in _menuSections) ...section.products,
      ..._uncategorisedProducts,
    ]);
    return Column(
      key: const Key('storefront-retail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cartDeals(colors),
        BusinessBookTab(
          business: shelf,
          menuSections: _menuSections,
          uncategorisedProducts: _uncategorisedProducts,
          colors: colors,
          onNavigate: (route) => context.push(route),
          onOpenOrderSheet: _openCatalogView,
          onOpenCatalogView: _openCatalogView,
          onOrderProduct: (p) => _openOrderSheet(product: p),
          onOpenProduct: (p) => _openOrderSheet(product: p),
          hostsTrayRail: false,
        ),
        const SizedBox(height: 20),
        _catalogContent(business, colors, firstHeader: 'Everything here'),
        if (suggest) StoreSuggestions(store: business),
      ],
    );
  }

  /// Hotels open onto the stay: the rooms the booking flow books, by type,
  /// and the way into that flow; then bills.
  /// Coach operators open into their departure board: the days ahead, each
  /// day's departures with seats left and the cedi fare; a departure opens
  /// its seat map. A coach company sells seats on departures, not items.
  Widget _rideBody(
    BuildContext context,
    AzamanColors colors,
    StorePresentation? design,
  ) {
    final business = _business!;
    final route = storePrimaryRoute(business);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: RideStoreBoard(
        brand: business.storefrontAccent ?? colors.accent,
        presentation: design,
        businessProfileId: business.id,
        colors: colors,
        onOpen: (d) => context.push('/marketplace/transit/${d.id}/seats'),
        onSeeAll: () {
          if (route != null) context.push(route);
        },
      ),
    );
  }

  Widget _hotelBody(BuildContext context, AzamanColors colors) {
    final business = _business!;
    final route = storePrimaryRoute(business);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StorefrontHotelStay(
          bizId: business.bizId,
          colors: colors,
          onBook: () {
            if (route != null) context.push(route);
          },
          // A room-type card books that type: the stay quote is asked for
          // it, and the guest books the room they pick.
          onBookRoomType: (type) {
            if (route == null) return;
            context.push(
              Uri.parse(
                route,
              ).replace(queryParameters: {'roomType': type}).toString(),
            );
          },
          // A room picked from the building: the booking flow opens on it.
          onBookRoom: route == null
              ? null
              : (room) => context.push(
                  Uri.parse(
                    route,
                  ).replace(queryParameters: {'roomId': room.id}).toString(),
                ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _unpaidInvoicesSection(business, colors),
        ),
      ],
    );
  }

  /// Every store without an experience of its own: popular picks, the
  /// catalogue as product tiles, bills.
  Widget _genericBody(BuildContext context, AzamanColors colors) {
    final business = _business!;
    return Column(
      key: const Key('storefront-generic'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeaturedProductsSection(
          bizId: widget.bizId,
          onOrder: (p) => _openOrderSheet(product: p),
          productLoader: (bizId) =>
              _service.getBusinessProducts(bizId, limit: 6),
        ),
        _catalogContent(business, colors),
      ],
    );
  }

  /// The catalogue as tiles (sections, then the rest), the full-catalogue
  /// card and bills. [firstHeader] names an unsectioned catalogue.
  Widget _catalogContent(
    BusinessProfile business,
    AzamanColors colors, {
    String? firstHeader,
  }) {
    final content = <Widget>[];
    if (_menuLoading && !_hasCatalog) {
      content.addAll(
        List.generate(
          3,
          (i) => const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: SkeletonBlock(height: 76),
          ),
        ),
      );
    }

    if (_hasCatalog) {
      for (final section in _menuSections) {
        content.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _menuSection(section, colors),
          ),
        );
      }
      if (_uncategorisedProducts.isNotEmpty) {
        content.add(
          _sectionHeader(
            _menuSections.isEmpty
                ? firstHeader ?? _catalogTabLabel(business.category)
                : 'More',
            colors,
          ),
        );
        content.add(const SizedBox(height: 8));
        content.addAll(
          _uncategorisedProducts.map(
            (p) => _menuProductRow(p, business, colors),
          ),
        );
      }
      content.add(const SizedBox(height: 8));
      content.add(_fullCatalogCard(business, colors));
    } else if (!_menuLoading) {
      content.add(_catalogEmptyCard(business, colors));
    }

    final bills = _unpaidInvoicesSection(business, colors);
    content.add(const SizedBox(height: 16));
    content.add(bills);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: content,
      ),
    );
  }

  /// The header's quick actions: the vertical's own booking route, bills
  /// to pay, reviews.
  List<StorefrontAction> _headerActions(BusinessProfile business) {
    final route = storePrimaryRoute(business);
    final till = widget.nearbyTill;
    return [
      if (!widget.asPreview &&
          till != null &&
          till.businessId == business.id &&
          till.locationId.isNotEmpty &&
          ref.watch(presenceVisibleProvider) &&
          ref.watch(tillMemberProvider) != null)
        StorefrontAction(
          label: 'Check this till',
          icon: HugeIconsStroke.radar03,
          onTap: () => checkNearbyTill(context, ref, till),
        ),
      if (widget.onOpenSections case final open?)
        StorefrontAction(
          label: 'Store sections',
          icon: HugeIconsStroke.store01,
          onTap: open,
        ),
      if (route != null)
        StorefrontAction(
          label: business.category == 'HOSPITALITY'
              ? 'Book a room'
              : 'See trips',
          icon: business.category == 'HOSPITALITY'
              ? HugeIconsStroke.hotel01
              : HugeIconsStroke.bus01,
          primary: true,
          onTap: () => context.push(route),
        ),
      if (!widget.asPreview && !ref.read(moneyAccessProvider).canViewMoney)
        StorefrontAction(
          label: 'Invoices',
          icon: HugeIconsStroke.invoice01,
          onTap: _openBills,
        )
      else if (_unpaidInvoices > 0)
        StorefrontAction(
          label: _unpaidInvoices == 1
              ? '1 bill to pay'
              : '$_unpaidInvoices bills to pay',
          icon: HugeIconsStroke.invoice01,
          alert: true,
          onTap: _openBills,
        ),
      StorefrontAction(
        label: 'Reviews',
        icon: HugeIconsSolid.star,
        onTap: _openReviews,
      ),
    ];
  }

  void _openBills() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const MoneyRouteGuard(child: MyInvoicesScreen()),
      ),
    );
  }

  Widget _sectionHeader(String title, AzamanColors colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _menuSection(CatalogSection section, AzamanColors colors) {
    final business = _business;
    if (business == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(section.name, colors),
        if (section.description != null && section.description!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              section.description!,
              style: TextStyle(color: colors.textTertiary, fontSize: 12.5),
            ),
          ),
        const SizedBox(height: 10),
        ...section.products.map((p) => _menuProductRow(p, business, colors)),
      ],
    );
  }

  Widget _menuProductRow(
    BusinessProduct product,
    BusinessProfile business,
    AzamanColors colors,
  ) {
    final price = StorePrice.of(product);
    final image = product.primaryImage;
    // What the shop tells customers about stock ("Only 2 left", "Back
    // 20 Dec"); a sold-out product offers no add button.
    final stockNote = product.stock.shelfNote;
    final soldOut = product.stock.soldOut;
    const thumb = 58.0;
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(thumb * 0.5),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openOrderSheet(product: product),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              ClipPath(
                clipper: ShapeBorderClipper(shape: shape),
                child: SizedBox(
                  width: thumb,
                  height: thumb,
                  child: image != null
                      ? AzamanNetworkImage(imageUrl: image, fit: BoxFit.cover)
                      : ColoredBox(
                          color: colors.softSurface,
                          child: Icon(
                            HugeIconsStroke.shoppingBag01,
                            size: 22,
                            color: colors.textSecondary,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AzFitText(
                      product.name,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (product.description != null &&
                        product.description!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          product.description!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    AzFitText(
                      cataloguePriceLabel(product),
                      maxLines: 2,
                      style: TextStyle(
                        color: price.isKnown && !soldOut
                            ? colors.textPrimary
                            : colors.textSecondary,
                        fontSize: price.isKnown ? 14 : 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (product.offerNow case final offer?)
                      OfferNote(offer, color: colors.textSecondary),
                    if (stockNote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: StockNote(
                          key: ValueKey('menu-stock-note-${product.id}'),
                          stock: product.stock,
                          quietColor: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (_experience == StorefrontExperience.retail)
                ShopShareButton(business: business, product: product),
              if (!soldOut)
                Semantics(
                  button: true,
                  label: _experience == StorefrontExperience.retail
                      ? 'Open ${product.name}'
                      : 'Add ${product.name}',
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: price.isKnown ? colors.accent : colors.softSurface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _experience == StorefrontExperience.retail
                          ? HugeIconsStroke.arrowRight01
                          : HugeIconsStroke.add01,
                      size: 20,
                      color: price.isKnown
                          ? (colors.isDark ? Colors.black : Colors.white)
                          : colors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Wide shortcut card into the vertical's full-screen catalog experience
  /// (restaurant flip-book for FOOD_BEVERAGE, CatalogStorefrontScreen
  /// otherwise).
  Widget _fullCatalogCard(BusinessProfile business, AzamanColors colors) {
    return ScaleTap(
      onTap: () {
        AzamanHaptics.nav();
        _openCatalogView();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(
              HugeIconsStroke.menuRestaurant,
              size: 18,
              color: colors.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                business.category == 'RETAIL'
                    ? 'See all products'
                    : 'Open the full ${_catalogTabLabel(business.category).toLowerCase()}',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(HugeIconsStroke.arrowRight01, size: 18, color: colors.accent),
          ],
        ),
      ),
    );
  }

  Widget _catalogEmptyCard(BusinessProfile business, AzamanColors colors) {
    final empty = _catalogEmptyState(business.category);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(empty.icon, size: 40, color: colors.textTertiary),
          const SizedBox(height: 10),
          Text(
            empty.text,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
        ],
      ),
    );
  }

  // ── Unpaid invoices / receipt cards ──────────────────────────────────────
  Widget _unpaidInvoicesSection(BusinessProfile business, AzamanColors colors) {
    // Pure render projection of state cached by _loadUnpaidInvoices() — a
    // NEW Future is NEVER created here, so sheet-drag rebuilds of this
    // subtree cannot re-fire the invoice request.
    final invoices = _unpaidInvoiceDetails;
    if (invoices.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(HugeIconsStroke.invoice01, size: 18, color: colors.accent),
            const SizedBox(width: 6),
            Text(
              'Outstanding Bills',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${invoices.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: colors.danger,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...invoices.map((inv) => _receiptCard(inv, colors)),
      ],
    );
  }

  Widget _receiptCard(BusinessInvoice invoice, AzamanColors colors) {
    final isPaid = invoice.status == InvoiceStatus.paid;
    final statusColor = isPaid ? Colors.green : colors.danger;
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MoneyRouteGuard(
              child: InvoiceDetailScreen(invoiceId: invoice.id),
            ),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isPaid ? colors.divider : statusColor.withValues(alpha: 0.3),
            width: isPaid ? 0.5 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (invoice.businessLogoUrl != null &&
                    invoice.businessLogoUrl!.isNotEmpty)
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      HugeIconsStroke.invoice01,
                      size: 16,
                      color: colors.accent,
                    ),
                  )
                else
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      HugeIconsStroke.invoice01,
                      size: 16,
                      color: colors.accent,
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invoice.invoiceRef,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (invoice.locationLabel != null &&
                          invoice.locationLabel!.isNotEmpty)
                        Text(
                          invoice.locationLabel!,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ),
                // Status badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    isPaid ? 'Paid' : 'Unpaid',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Full-screen catalog experiences (preserved vertical behavior) ─────────
  /// FOOD_BEVERAGE keeps the dedicated page-turning flip-book experience
  /// (a fixed full-bleed metaphor — you flip pages, you don't scroll a
  /// list). Every other vertical gets the "UberEats-style" storefront with
  /// the parallax hero + pinned category bar.
  Widget _catalogRouteScaffold(BusinessProfile business, AzamanColors colors) {
    final hasSections = _menuSections.isNotEmpty;
    final hasUncat = _uncategorisedProducts.isNotEmpty;

    if (business.category == 'FOOD_BEVERAGE' || (!hasSections && !hasUncat)) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          elevation: 0,
          iconTheme: IconThemeData(color: colors.textPrimary),
          title: Text(
            _catalogTabLabel(business.category),
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        body: _menuTabBody(business, colors),
      );
    }

    return CatalogStorefrontScreen(
      business: business,
      sections: _menuSections,
      uncategorisedProducts: _uncategorisedProducts,
      colors: colors,
      catalogLabel: _catalogTabLabel(business.category),
      productRowBuilder: (product) =>
          _menuProductRow(product, business, colors),
    );
  }

  Widget _menuTabBody(BusinessProfile business, AzamanColors colors) {
    final hasSections = _menuSections.isNotEmpty;
    final hasUncat = _uncategorisedProducts.isNotEmpty;
    if (!hasSections && !hasUncat) {
      final empty = _catalogEmptyState(business.category);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(empty.icon, size: 40, color: colors.textTertiary),
              const SizedBox(height: 10),
              Text(
                empty.text,
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    // Restaurants get the real page-turning flip-book menu experience.
    if (business.category == 'FOOD_BEVERAGE') {
      return RestaurantMenuFlipBook(
        businessName: business.businessName,
        logoUrl: business.logoUrl,
        sections: _menuSections,
        uncategorisedProducts: _uncategorisedProducts,
        colors: colors,
        onOrder: (p) => _openOrderSheet(product: p),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      children: [
        if (hasSections)
          ..._menuSections.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: _menuSection(s, colors),
            ),
          ),
        if (hasUncat) ...[
          _sectionHeader('Other Items', colors),
          const SizedBox(height: 10),
          ..._uncategorisedProducts.map(
            (p) => _menuProductRow(p, business, colors),
          ),
        ],
      ],
    );
  }

  void _openCatalogView() {
    final business = _business;
    if (business == null) return;
    final colors = ref.read(themeProvider).colors;
    AzamanHaptics.nav();
    Navigator.of(context).push(
      AzPageRoute<void>(
        transitionDuration: const Duration(milliseconds: 420),
        pageBuilder: (_, animation, secondaryAnimation) =>
            _catalogRouteScaffold(business, colors),
        transitionsBuilder: (_, animation, secondaryAnimation, child) =>
            SharedAxisTransition(
              animation: animation,
              secondaryAnimation: secondaryAnimation,
              transitionType: SharedAxisTransitionType.scaled,
              child: child,
            ),
      ),
    );
  }

  void _openReviews() {
    final business = _business;
    if (business == null) return;
    final colors = ref.read(themeProvider).colors;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            backgroundColor: colors.surface,
            elevation: 0,
            iconTheme: IconThemeData(color: colors.textPrimary),
            title: Text(
              'Reviews',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            children: [
              BusinessReviewsSection(business: business, colors: colors),
            ],
          ),
        ),
      ),
    );
  }

  void _openLocations() {
    final colors = ref.read(themeProvider).colors;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            backgroundColor: colors.surface,
            elevation: 0,
            iconTheme: IconThemeData(color: colors.textPrimary),
            title: Text(
              'Locations',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            children: [
              ..._locations.map(
                (loc) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _locationCard(loc, colors),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _locationCard(BusinessLocation loc, AzamanColors colors) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(HugeIconsStroke.location01, size: 18, color: colors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.label.isNotEmpty ? loc.label : 'Branch',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (loc.distanceKmOrNull != null)
                Text(
                  '${loc.distanceKmOrNull!.toStringAsFixed(1)} km',
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          if (loc.address.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              loc.address,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ],
          if (loc.operatingHours != null && loc.operatingHours!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _formatHours(loc.operatingHours!),
              style: TextStyle(color: colors.textTertiary, fontSize: 11.5),
            ),
          ],
          if (loc.directionsUrl != null) ...[
            const SizedBox(height: 10),
            ScaleTap(
              key: const ValueKey('location-card-directions'),
              onTap: () {
                AzamanHaptics.nav();
                _launch(loc.directionsUrl!);
              },
              child: Row(
                children: [
                  Icon(
                    HugeIconsStroke.dashboardSquare01,
                    size: 15,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Get directions',
                    style: TextStyle(
                      color: colors.accent,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatHours(Map<String, dynamic> hours) {
    // Render a compact "Mon 8:00-22:00 · Tue …" string from whatever
    // day→range map the backend stores.
    return hours.entries
        .take(7)
        .map((e) => '${_capitalize(e.key)} ${e.value}')
        .join('  ·  ');
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  /// The photos a hotel page swipes through: the showcase slides, then the
  /// cover with no repeats. The logo is displayed separately. Never empty-string entries.
  List<String> _stayPhotos(BusinessProfile business) {
    final out = <String>[];
    void add(String? u) {
      final v = u?.trim();
      if (v != null && v.isNotEmpty && !out.contains(v)) out.add(v);
    }

    for (final s in _showcaseSlides) {
      add(s['mediaUrl'] as String?);
    }
    add(business.coverImageUrl);
    business.showcaseUrls.forEach(add);
    if (out.isEmpty) add(business.logoUrl);
    return out;
  }

  /// A hotel opens as its own page: photo gallery, facts, host, amenities,
  /// rooms, reviews and place, with the price and dates bar fixed below.
  Widget _stayPage(BusinessProfile business, AzamanColors colors) {
    final route = storePrimaryRoute(business);
    void book([Map<String, String>? query]) {
      if (route == null) return;
      context.push(
        query == null
            ? route
            : Uri.parse(route).replace(queryParameters: query).toString(),
      );
    }

    return StayHotelPage(
      logoLeft: _logoLeft,
      landingKey: _landing,
      hideMark: _hideMark,
      beforeRooms: _eventsFirst ? StayEvents.rail(hotels: [business]) : null,
      publishedDesign: widget.publishedDesign,
      onOpenSections: widget.onOpenSections,
      initialRoomId: widget.initialRoomId,
      business: business,
      photos: _stayPhotos(business),
      locations: _locations,
      isBookmarked: isBusinessSaved(ref, business),
      onBack: () => Navigator.maybePop(context),
      onShare: () => _shareBusiness(business),
      isFollowing: _isFollowing,
      onToggleFollow: widget.asPreview ? null : _toggleFollow,
      onToggleBookmark: () => toggleBusinessSaved(context, ref, business),
      onBook: book,
      onBookRoomType: (t) {
        final type = t.roomType;
        book(type == null ? null : {'roomType': type});
      },
      onOpenReviews: _openReviews,
      onLaunch: _launch,
      loadReviews: () async =>
          (await _service.getReviews(business.bizId, limit: 20)).reviews,
      bills: _unpaidInvoiceDetails.isEmpty
          ? null
          : _unpaidInvoicesSection(business, colors),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final page = _page(context);
    if (!_showTransition) return page;
    final tier =
        AzMotion.of(context).travel && !MediaQuery.disableAnimationsOf(context)
        ? azTierOf(context, ref)
        : AzTier.still;
    return BusinessTide(
      key: _businessTide,
      source: _welcomeSource,
      destination: _landing,
      hideMark: _hideMark,
      tier: tier,
      child: page,
    );
  }

  Widget _page(BuildContext context) {
    final route = widget.asPreview ? null : ModalRoute.of(context);
    if (route != null) assistantRoutes.menus[route] = null;
    final wire = _business?.category.toUpperCase();
    if (route?.isCurrent == true) {
      final label = topRouteObserver.marketLabel;
      if (label == null || label == 'Marketplace') {
        topRouteObserver.labelMarketRoute(
          route,
          wire == null ? 'Marketplace' : portholeVerticalForWire(wire).label,
        );
      }
    }
    final colors = ref.watch(themeProvider).colors;

    if (_loading) {
      final tones = StorefrontTones.of(ref.watch(themeProvider));
      final safeTop = MediaQuery.paddingOf(context).top;
      return Scaffold(
        backgroundColor: tones.upperFill,
        body: Column(
          key: const Key('storefront-loading'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(12, safeTop + 4, 12, 16),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBlock(
                    height: 132,
                    borderRadius: BorderRadius.all(Radius.circular(28)),
                  ),
                  SizedBox(height: 14),
                  Padding(
                    padding: EdgeInsets.only(left: 92),
                    child: SkeletonBlock(height: 22, width: 180),
                  ),
                  SizedBox(height: 18),
                  SkeletonBlock(
                    height: 36,
                    width: 220,
                    borderRadius: BorderRadius.all(Radius.circular(18)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: tones.lowerFill,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                // A list, so that a short page cuts it off instead of failing.
                child: ListView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: const [
                    SkeletonBlock(height: 120),
                    SizedBox(height: 16),
                    SkeletonBlock(height: 76),
                    SizedBox(height: 10),
                    SkeletonBlock(height: 76),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final business = _business;
    if (business == null) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.surface,
          elevation: 0,
          iconTheme: IconThemeData(color: colors.textPrimary),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  HugeIconsStroke.store01,
                  size: 48,
                  color: colors.textTertiary,
                ),
                const SizedBox(height: 12),
                Text(
                  _error ?? 'Business not found.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _load,
                  child: Text('Retry', style: TextStyle(color: colors.accent)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_arrival case final config?) {
      return StoreArrival(
        source: _welcomeSource,
        browseOnly:
            _arrivalBrowseOnly || _storeExperience?.pausedByOwner != false,
        config: config,
        business: _experienceBusiness,
        stations: _welcomeStations(business),
        onSelect: (choice) => _enter(business, choice),
      );
    }
    if (_firstBasketMode != null) {
      ref.listen(cartProvider, (before, after) {
        final mode = _firstBasketMode;
        if (mode == null ||
            after.isEmpty ||
            after.businessProfileId != business.id) {
          return;
        }
        _firstBasketMode = null;
        if (after.selectedFulfilment == null) {
          ref.read(cartProvider.notifier).chooseFulfilment(business.id, mode);
        }
      });
    }
    if (business.category.toUpperCase() == 'FUEL' && !business.isSuspended) {
      return StationPage(
        logoLeft: _logoLeft,
        landingKey: _landing,
        hideMark: _hideMark,
        business: business,
        // They were asked for by this business, so every one is its own.
        stations: _stations,
        failed: _stationsFailed,
        stationId: widget.initialStationId,
        onOpen: _launch,
        onReviews: _openReviews,
        onPump: (station) => _openPump(business, station),
        onShare: () => _shareBusiness(business),
        onReport: () => reportStore(context, business),
        onRetry: _load,
      );
    }
    final experience = _experience;
    final loyalty = _loyaltyCard;
    final isEat = experience == StorefrontExperience.restaurant;
    if (isEat && route != null && !_business!.isSuspended) {
      final restaurant = _experienceBusiness;
      final tab = eatTabAt(
        restaurant,
        ref.watch(myDineInTabsProvider).valueOrNull ?? const [],
      );
      final atTable =
          _menuMode(restaurant.id, tab != null) == RestaurantOrderMode.dineIn
          ? tab
          : null;
      final location = atTable?.locationId == null
          ? _locations.where((l) => l.isPrimary).firstOrNull ??
                _locations.firstOrNull
          : _locations.where((l) => l.id == atTable!.locationId).firstOrNull;
      final branch = atTable?.locationId ?? location?.id;
      assistantRoutes.menus[route] = MenuTarget(
        businessId: restaurant.id,
        bizId: restaurant.bizId,
        tableId: atTable?.id,
        label: [
          restaurant.businessName,
          if (location != null) location.label,
        ].join(' - '),
        locationId: branch,
        open: _reviewDish,
      );
    }
    final eatTones = StorefrontTones.of(ref.watch(themeProvider));
    _eatMenu.pinnedExtent =
        MediaQuery.paddingOf(context).top + 56 + EatSectionRail.height;
    EatPageConfig? eat;
    EatPageConfig eatConfig(AzamanColors colors) => eat ??= _eatConfig(colors);
    if (experience == StorefrontExperience.hotel) {
      return _stayPage(business, colors);
    }
    final category = _experienceBusiness.category.toUpperCase();
    final published = widget.publishedDesign;
    final design =
        published != null &&
            (StorePresentation.templates[category]?.contains(
                  published.template,
                ) ??
                false)
        ? published
        : StorePresentation.templates.containsKey(category)
        ? StorePresentation.fromExperience(
            ref.watch(storefrontExperienceProvider(business.id)).valueOrNull,
            category,
          )
        : null;
    final brand = business.storefrontAccent ?? colors.accent;
    final items = [
      for (final section in _menuSections)
        if (section.isActive) ...section.products,
      ..._uncategorisedProducts,
    ].where((p) => p.isActive && p.businessProfileId == business.id).toList();
    final custom = design?.components != null && items.isNotEmpty;
    final browsing =
        !widget.asPreview &&
        (experience == StorefrontExperience.retail ||
            (isEat &&
                eatConfig(colors).mode == RestaurantOrderMode.takeaway)) &&
        items.isNotEmpty &&
        !_menuFailed &&
        !_menuLoading;
    final account = browsing ? ref.watch(storeInterestAccountProvider) : null;
    if (account != null && route != null && route.isCurrent) {
      _browseAccount ??= account;
      if (!_countedVisit && _browseAccount == account) {
        final interests = ref.watch(storeInterestsProvider);
        if (!interests.loading) {
          _countedVisit = true;
          if (interests.enabled) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted ||
                  !route.isCurrent ||
                  ref.read(storeInterestAccountProvider) != _browseAccount ||
                  ref.read(blockedPeopleProvider).known[business.userId] ==
                      true) {
                return;
              }
              ref.read(storeInterestsProvider.notifier).visit(business);
            });
          }
        }
      }
    }
    final suggest =
        account != null &&
        account == _browseAccount &&
        ref.watch(storeInterestsProvider.select((s) => s.enabled)) &&
        ref.watch(cartProvider.select((cart) => cart.isEmpty));
    // A published header must respect the same business boundary as the
    // floating bag. A different store's basket stays available on Marketplace.
    final showStoreCart =
        design != null &&
        ref.watch(
          cartProvider.select(
            (c) => c.isEmpty || c.businessProfileId == business.id,
          ),
        );
    Widget? restaurantDesign(
      EatPageConfig page,
      AzamanColors palette, [
      Widget? ordering,
    ]) {
      if (design == null) return null;
      final menu = {
        for (final section in page.data.sections)
          for (final item in section.items)
            if (item.product.isActive &&
                item.product.businessProfileId == business.id)
              item.product.id: (section, item),
      };
      return EatPresentation(
        ordering: ordering,
        componentBrand: business.storefrontAccent,
        branch: _locations.length == 1 ? _locations.single.label : null,
        onCart:
            showStoreCart &&
                !page.ordering.atTable &&
                page.ordering.serviceIssue == null
            ? () => openStoreBag(context)
            : null,
        actionFor: (dish) => Consumer(
          builder: (context, ref, _) {
            final order = page.ordering;
            final count = ref.watch(
              cartProvider.select((cart) => order.countInBasket(cart, dish.id)),
            );
            final price = double.tryParse(dish.priceGhs ?? '');
            if (order.serviceIssue != null) return const SizedBox.shrink();
            if (order.atTable ||
                order.hasOptions(dish) ||
                dish.hasOptions ||
                price == null ||
                !price.isFinite ||
                price <= 0) {
              return count == 0
                  ? const SizedBox.shrink()
                  : Text('$count in basket');
            }
            return TextButton(
              onPressed: () => eatTap(order, context, dish),
              child: Text(
                'Add ${dish.name}${count == 0 ? '' : ' ($count in basket)'}',
              ),
            );
          },
        ),
        sections: {
          for (final entry in menu.entries) entry.key: entry.value.$1.title,
        },
        unavailable: {
          for (final entry in menu.entries)
            if ((entry.value.$1.unavailableReason(entry.value.$2) ??
                    page.ordering.serviceIssue)
                case final reason?)
              entry.key: reason,
        },
        key: ValueKey((business.id, design.template)),
        presentation: design,
        brand: brand,
        storeName: business.businessName,
        products: [for (final entry in menu.values) entry.$2.product],
        onOpen: (p) {
          final entry = menu[p.id];
          if (entry != null) {
            showEatDish(
              context,
              entry.$2,
              entry.$1,
              page,
              palette,
              detailStyle: design.components?.sections?.forms['detail'],
              showCalories: design.components?.sections?.calories == true,
            );
          }
        },
      );
    }

    final serviceFailed =
        isEat &&
        !widget.asPreview &&
        ref.watch(eatOptionsFor(_experienceBusiness)).hasError;
    Widget retryMenu() => Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _menuLoading
                    ? 'Checking availability...'
                    : serviceFailed && !_menuFailed
                    ? 'Could not confirm pickup and delivery.'
                    : _hasCatalog
                    ? 'Prices and availability may be out of date.'
                    : isEat || category == 'FOOD_BEVERAGE'
                    ? 'Could not load the menu.'
                    : 'Could not load the catalogue.',
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _menuLoading
                  ? null
                  : () {
                      if (serviceFailed) {
                        ref.invalidate(eatOptionsFor(_experienceBusiness));
                      }
                      if (_menuFailed) unawaited(_loadMenu(business.bizId));
                    },
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );

    // Keep the normal cover until the matching template can actually
    // render. The studio and the published route use this same decision.
    final rendered =
        experience == StorefrontExperience.ride ||
        ((isEat || experience == StorefrontExperience.retail) &&
            items.isNotEmpty);
    final paper = custom && rendered
        ? ComponentStore.background(design!.components!)
        : null;
    final headerFill = !rendered || design == null
        ? null
        : paper ??
              switch (experience) {
                StorefrontExperience.restaurant => EatPresentation.headerFill(
                  context,
                  design,
                  brand,
                ),
                StorefrontExperience.retail => ShopPresentation.headerFill(
                  context,
                  design,
                  brand,
                ),
                StorefrontExperience.ride => RideLook.of(
                  context,
                  design,
                  brand: brand,
                  base: colors,
                ).band,
                _ => null,
              };
    final frame = StorefrontFrame(
      logoLeft: _logoLeft,
      landingKey: _landing,
      hideMark: _hideMark,
      compactCover: design != null,
      headerBackground: headerFill,
      namesStore:
          rendered &&
          (custom ||
              const {
                'dishbook',
                'tasting',
                'lookbook',
                'drop',
                'boutique',
              }.contains(design?.template)),
      componentBackground: paper,
      sliverBodyBuilder: isEat
          ? (context, colors) => [
              SliverToBoxAdapter(
                child: _menuFailed || serviceFailed
                    ? retryMenu()
                    : const SizedBox.shrink(),
              ),
              if (!_menuFailed || _hasCatalog)
                ...eatMenuSlivers(
                  presentation: custom
                      ? null
                      : restaurantDesign(eatConfig(colors), colors),
                  componentBuilder: custom
                      ? (ordering) => restaurantDesign(
                          eatConfig(colors),
                          colors,
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ordering,
                          ),
                        )!
                      : null,
                  config: eatConfig(colors),
                  controller: _eatMenu,
                  colors: colors,
                ),
              if (suggest)
                SliverToBoxAdapter(child: StoreSuggestions(store: business)),
            ]
          : null,
      pinnedBuilder: isEat && design == null
          ? (context, colors) => EatSectionRail(
              sections: eatConfig(colors).data.sections,
              controller: _eatMenu,
              colors: colors,
              fill: eatTones.lowerFill,
              // The frame paints an opaque backing that follows the waterline.
              backdrop: Colors.transparent,
              onOpenMenuBook: _openMenuBook,
            )
          : null,
      compactSubtitle: isEat ? _eatSubtitle() : null,
      scrollController: isEat ? _eatMenu.scrollController : null,
      business: business,
      bannerUrl: _bannerUrl,
      locations: _locations,
      isFollowing: _isFollowing,
      // JOYSTICK — the durable bookmark contract (PR #370) through the
      // single canonical seam. Real sessions read/write the server set
      // (canonical BusinessProfile.id keys); demo rides the local
      // wishlist. Watching here means the Save state is always the honest
      // end state, including after exact rollback.
      isBookmarked: isBusinessSaved(ref, business),
      onToggleBookmark: () => toggleBusinessSaved(context, ref, business),
      hasCatalog: _hasCatalog,
      catalogLabel: _catalogTabLabel(business.category),
      bodyBuilder: (context, lowerColors) => switch (experience) {
        StorefrontExperience.restaurant => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _cartDeals(lowerColors),
            _restaurantBody(context, lowerColors),
          ],
        ),
        StorefrontExperience.retail when design != null && items.isNotEmpty =>
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_menuFailed) retryMenu(),
              _cartDeals(lowerColors),
              ShopPresentation(
                componentBrand: business.storefrontAccent,
                branch: _locations.length == 1 ? _locations.single.label : null,
                onCart: showStoreCart ? () => openStoreBag(context) : null,
                key: ValueKey((business.id, design.template)),
                presentation: design,
                brand: brand,
                storeName: business.businessName,
                products: items,
                sectionNames: {for (final s in _menuSections) s.id: s.name},
                onOpen: (p) => _openOrderSheet(
                  product: p,
                  detailStyle: design.components?.sections?.forms['detail'],
                ),
              ),
              _fullCatalogCard(business, lowerColors),
              _unpaidInvoicesSection(business, lowerColors),
              if (suggest) StoreSuggestions(store: business),
            ],
          ),
        StorefrontExperience.retail =>
          _menuFailed
              ? Column(
                  children: [
                    retryMenu(),
                    if (_hasCatalog) _retailBody(context, lowerColors),
                  ],
                )
              : _retailBody(context, lowerColors, suggest: suggest),
        StorefrontExperience.hotel => _hotelBody(context, lowerColors),
        StorefrontExperience.ride => _rideBody(context, lowerColors, design),
        StorefrontExperience.generic
            when _menuFailed &&
                const {
                  'RETAIL',
                  'FOOD_BEVERAGE',
                  'RESTAURANT',
                }.contains(category) =>
          Column(
            children: [
              retryMenu(),
              _unpaidInvoicesSection(business, lowerColors),
            ],
          ),
        StorefrontExperience.generic => _genericBody(context, lowerColors),
      },
      actions: [
        if (isEat && design != null) ...[
          StorefrontAction(
            label: 'Full menu book',
            icon: HugeIconsStroke.menuRestaurant,
            onTap: _openMenuBook,
          ),
          if (!eatConfig(colors).data.isEmpty)
            StorefrontAction(
              label: 'Serve yourself',
              icon: HugeIconsStroke.restaurant01,
              onTap: () => openEatServeYourself(context, eatConfig(colors)),
            ),
        ],
        ..._headerActions(business),
      ],
      loyalty: loyalty == null
          ? null
          : LoyaltyStampCard(
              card: loyalty,
              onTap: () => context.push('/loyalty-cards'),
            ),
      trayLabel: switch (experience) {
        StorefrontExperience.restaurant => 'Order tray',
        StorefrontExperience.retail => 'Bag',
        StorefrontExperience.hotel => 'Cart',
        StorefrontExperience.ride => 'Cart',
        StorefrontExperience.generic => 'Cart',
      },
      floatingBag: experience == StorefrontExperience.retail,
      trayIcon: experience == StorefrontExperience.restaurant
          ? HugeIconsStroke.restaurant01
          : HugeIconsStroke.shoppingBag01,
      onOpenCart:
          experience == StorefrontExperience.retail ||
              experience == StorefrontExperience.restaurant
          ? () => openStoreBag(context)
          : () => context.push(AzRoutes.cart),
      onBack: () => Navigator.maybePop(context),
      onToggleFollow: _toggleFollow,
      onShare: () => _shareBusiness(business),
      onOpenCatalog: _openCatalogView,
      onOpenReviews: _openReviews,
      onOpenLocations: _locations.length > 1 ? _openLocations : null,
      onLaunch: _launch,
    );
    return frame;
  }
}

/// The dedicated booking screen a store's primary button opens, or null when
/// the vertical has none (the button then opens the order sheet).
///
/// The two routes take different keys because their backends do: the hotel
/// endpoints look the business up by its public code (`bizId`, "BIZ-…"),
/// the transit trip list filters by `businessProfileId` (the UUID).
/// REAL_ESTATE is not sent to the hotel flow: the reservation endpoint
/// refuses any business that is not HOSPITALITY.
String? storePrimaryRoute(BusinessProfile business) =>
    switch (business.category) {
      'HOSPITALITY' => '/business-market/${business.bizId}/hotel-booking',
      'LOGISTICS' => '/business-market/${business.id}/transit',
      _ => null,
    };

/// The experience a store opens into.
enum StorefrontExperience {
  /// The menu book, the dish dossier and the order tray.
  restaurant,

  /// The shelf, the product dossier with its swatches, and the bag.
  retail,

  /// The stay: room types from the hotel's inventory, into booking.
  hotel,

  /// A coach operator: its departure board, into the seat map.
  ride,

  /// Popular picks and the catalogue as product tiles.
  generic,
}

/// Picks a store's experience from [vertical] (the store experience
/// endpoint's answer, a BusinessCategory value) or, when that is null, the
/// business's category; and from whether it has a menu or catalogue to
/// show. A restaurant with no menu yet gets the generic page (with its
/// honest "Menu not yet available"), not an empty book.
StorefrontExperience storefrontExperienceFor(
  BusinessProfile business, {
  required bool hasMenu,
  String? vertical,
}) {
  final named = vertical?.trim();
  final key = named == null || named.isEmpty ? business.category : named;
  switch (key.trim().toUpperCase()) {
    case 'FOOD_BEVERAGE':
    case 'RESTAURANT':
      return hasMenu
          ? StorefrontExperience.restaurant
          : StorefrontExperience.generic;
    case 'HOSPITALITY':
      // The rooms come from the hotel inventory, not the catalogue.
      return StorefrontExperience.hotel;
    case 'LOGISTICS':
    case 'TRANSIT':
      // Departures come from the trips, not the catalogue.
      return StorefrontExperience.ride;
    case 'RETAIL':
      return hasMenu
          ? StorefrontExperience.retail
          : StorefrontExperience.generic;
    default:
      return StorefrontExperience.generic;
  }
}
