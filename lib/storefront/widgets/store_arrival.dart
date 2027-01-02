import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart'
    show BusinessStory;
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/screens/marketplace/parcel_request_screen.dart'
    show canRequestParcel;
import 'package:azaman/storefront/models/store_welcome.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'business_welcome.dart';
import 'welcome_palette.dart';

export 'package:azaman/marketplace/shop/confirmed_fulfilment.dart'
    show arrivalOptionsProvider;

enum ArrivalAction {
  browse,
  dineIn,
  pickup,
  delivery,
  rooms,
  venue,
  events,
  seats,
  parcel,
  request,
  station,
}

List<StationDetails> arrivalStations(
  BusinessProfile b,
  List<StationDetails> all,
) => [
  for (final s in all)
    if (s.place.isActive &&
        s.place.id.trim().isNotEmpty &&
        s.place.id != 'null' &&
        (s.place.bizId == null || s.place.bizId == b.bizId) &&
        (s.place.businessProfileId.isEmpty ||
            s.place.businessProfileId == b.id))
      s,
];

final arrivalClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class StoreArrival extends ConsumerStatefulWidget {
  const StoreArrival({
    super.key,
    required this.config,
    this.source,
    this.browseOnly = false,
    this.preparing = false,
    required this.business,
    required this.stations,
    required this.onSelect,
  });
  final StoreWelcome config;
  final bool browseOnly;
  final bool preparing;
  final GlobalKey? source;
  final BusinessProfile business;
  final List<StationDetails> stations;
  final ValueChanged<ArrivalAction> onSelect;
  @override
  ConsumerState<StoreArrival> createState() => _StoreArrivalState();
}

class _StoreArrivalState extends ConsumerState<StoreArrival> {
  bool _ordering = false;
  Timer? _wake;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _wake?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(arrivalClockProvider)();
    DateTime? next;
    void refreshAt(DateTime deadline) {
      if (deadline.isAfter(now) && (next == null || deadline.isBefore(next!))) {
        next = deadline;
      }
    }

    final b = widget.business;
    final config = widget.config;
    final logo = b.logoUrl?.trim();
    final sampled = config.palette == 'logo' && logo != null && logo.isNotEmpty
        ? ref.watch(welcomeLogoColorProvider(logo)).asData?.value
        : null;
    final ink = welcomeInk(
      sampled ?? b.storefrontAccent ?? const Color(0xff193b36),
    );
    late final String title, browse;
    String? location = b.address;
    late final List<WelcomeChoice> choices;
    WelcomeChoice choice(
      String name,
      String detail,
      IconData icon,
      ArrivalAction? action, {
      VoidCallback? onTap,
    }) => WelcomeChoice(
      label: name,
      detail: detail,
      icon: Icon(icon),
      onTap: onTap ?? (action == null ? null : () => widget.onSelect(action)),
    );
    switch (widget.browseOnly || widget.preparing
        ? null
        : b.category.toUpperCase()) {
      case 'FOOD_BEVERAGE':
      case 'RESTAURANT':
      case 'RETAIL':
        final shop = b.category.toUpperCase() == 'RETAIL';
        final state = ref.watch(arrivalOptionsProvider(b.id));
        final options = state.isLoading ? null : state.asData?.value;
        final pickup = options?.pickup == true;
        final delivery = options?.delivery == true;
        final unavailable = state.isLoading
            ? 'Checking availability…'
            : options == null
            ? 'Availability could not be confirmed'
            : 'Unavailable here';
        final both = pickup && delivery;
        final ordering = !shop && _ordering;
        title = shop || ordering
            ? 'How should it reach you?'
            : 'How are you eating?';
        browse = shop ? 'Browse the collection' : 'Browse the menu';
        if (shop || ordering) {
          choices = [
            choice(
              shop ? 'Collect in store' : 'Takeaway',
              pickup ? 'Collect your order here' : unavailable,
              HugeIconsStroke.store01,
              pickup ? ArrivalAction.pickup : null,
            ),
            choice(
              'Delivery',
              delivery ? 'Check your area at checkout' : unavailable,
              HugeIconsStroke.scooter01,
              delivery ? ArrivalAction.delivery : null,
            ),
          ];
        } else {
          choices = [
            choice(
              'Dine in',
              b.selfServiceDineIn
                  ? 'Scan your table code'
                  : 'Ask staff to start a table',
              HugeIconsStroke.restaurantTable,
              b.selfServiceDineIn ? ArrivalAction.dineIn : null,
            ),
            choice(
              'Order ahead',
              both
                  ? 'Pickup or delivery'
                  : pickup
                  ? 'Pickup only'
                  : delivery
                  ? 'Delivery only'
                  : options != null && b.selfServiceDineIn
                  ? 'Only dine-in is available here'
                  : unavailable,
              HugeIconsStroke.shoppingBag01,
              pickup
                  ? ArrivalAction.pickup
                  : delivery
                  ? ArrivalAction.delivery
                  : null,
              onTap: both ? () => setState(() => _ordering = true) : null,
            ),
          ];
        }
      case 'HOSPITALITY':
        title = 'What brings you here?';
        browse = 'Explore the hotel';
        final venue = b.stayVenue;
        final events = venue == null ? null : ref.watch(stayEventStories(b.id));
        var live = false;
        for (final event in events?.asData?.value ?? const <BusinessStory>[]) {
          if (stayEventTitle(event, b.id, now) == null) continue;
          live = true;
          refreshAt(event.expiresAt);
        }
        choices = [
          choice(
            'Find a room',
            'View rooms and dates',
            HugeIconsStroke.hotel01,
            ArrivalAction.rooms,
          ),
          if (venue != null)
            choice(
              'Host an event',
              'See what this hotel can host',
              HugeIconsStroke.userGroup,
              ArrivalAction.venue,
            ),
          if (live)
            choice(
              'Events',
              'See what’s on at the hotel',
              HugeIconsStroke.calendar01,
              ArrivalAction.events,
            ),
        ];
      case 'LOGISTICS':
      case 'TRANSIT':
        title = 'Plan your journey';
        browse = 'View the operator';
        refreshAt(rideToday(now).add(const Duration(days: 1)));
        final trips = ref.watch(
          rideDeparturesProvider(
            RideQuery(day: rideToday(now), businessProfileId: b.id),
          ),
        );
        var parcel = false;
        for (final trip in trips.asData?.value ?? const <RideDeparture>[]) {
          if (trip.businessProfileId != b.id || !canRequestParcel(trip, now)) {
            continue;
          }
          parcel = true;
          refreshAt(trip.departureAt);
        }
        choices = [
          choice(
            'Find a bus',
            'Choose a route and departure',
            HugeIconsStroke.bus01,
            ArrivalAction.seats,
          ),
          choice(
            'Send a parcel',
            parcel
                ? 'See supported routes'
                : trips.isLoading
                ? 'Checking routes…'
                : trips.hasError
                ? 'Routes unavailable'
                : 'No eligible trips today',
            HugeIconsStroke.deliveryBox01,
            parcel ? ArrivalAction.parcel : null,
          ),
        ];
      case 'FUEL':
        title = 'At the station?';
        browse = 'Browse stations';
        final stations = arrivalStations(b, widget.stations);
        if (stations.length == 1) {
          final place = stations.single.place;
          location = place.label.trim().isNotEmpty
              ? place.label
              : place.address;
        } else {
          // Do not show the head office as the driver's destination.
          location = null;
        }
        if (stations.isNotEmpty) {
          const minute = Duration.microsecondsPerMinute;
          refreshAt(
            now.add(
              Duration(
                microseconds: minute - now.microsecondsSinceEpoch % minute,
              ),
            ),
          );
        }
        final closed =
            stations.isNotEmpty &&
            stations.every((s) => s.statusAt(now).open == false);
        choices = [
          choice(
            stations.length > 1 ? 'Choose a station' : 'Request fuel',
            stations.isEmpty
                ? 'No station available'
                : closed
                ? 'Closed now'
                : stations.length > 1
                ? 'Choose where to request fuel'
                : 'Pay at the station',
            HugeIconsStroke.fuelStation,
            stations.isNotEmpty && !closed ? ArrivalAction.request : null,
          ),
          choice(
            'Station details',
            'Services, hours and directions',
            HugeIconsStroke.location01,
            ArrivalAction.station,
          ),
        ];
      default:
        title = 'Welcome';
        browse = 'Explore this business';
        choices = [];
    }
    // Re-evaluate only at a service boundary, without reloading the store.
    _wake?.cancel();
    if (next != null) {
      // Round up so a sub-millisecond remainder cannot schedule a busy loop.
      // A long-running event may also exceed the browser timer range.
      final ms = (next!.difference(now).inMicroseconds / 1000).ceil();
      _wake = Timer(
        Duration(milliseconds: ms.clamp(1, 0x7fffffff).toInt()),
        _refresh,
      );
    }
    return PopScope(
      canPop: !_ordering,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _ordering) setState(() => _ordering = false);
      },
      child: BusinessWelcome(
        source: widget.source,
        preparing: widget.preparing,
        name: b.businessName,
        location: location,
        logoUrl: welcomeLogoDisplayUrl(logo),
        brand: ink,
        template: config.template,
        motion: config.motion,
        question: title,
        choices: choices,
        browseLabel: browse,
        onBrowse: () => widget.onSelect(ArrivalAction.browse),
        onBack: () {
          if (_ordering) {
            setState(() => _ordering = false);
          } else {
            Navigator.maybePop(context);
          }
        },
      ),
    );
  }
}
