import 'dart:async';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart'
    show rideDeparturesProvider;
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart'
    show BusinessStory;
import 'package:azaman/storefront/models/store_welcome.dart';
import 'package:azaman/storefront/widgets/business_welcome.dart';
import 'package:azaman/storefront/widgets/store_arrival.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart'
    show stayEventStories;
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixed_tier_support.dart';

const _profile = 'profile-17';
const _public = 'BIZ-PALM';

class _Visit {
  final actions = <ArrivalAction>[];
  final optionsFor = <String>[];
  final eventsFor = <String>[];
  final ridesFor = <RideQuery>[];
}

Future<_Visit> _open(
  WidgetTester tester,
  String category, {
  DateTime Function()? clock,
  bool dineIn = false,
  bool venue = false,
  FutureOr<ShopFulfilmentOptions>? options,
  List<BusinessStory> events = const [],
  List<RideDeparture> trips = const [],
  List<StationDetails> stations = const [],
}) async {
  final visit = _Visit();
  await tester.binding.setSurfaceSize(const Size(390, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fixedTier(AzTier.still),
        if (clock != null) arrivalClockProvider.overrideWithValue(clock),
        arrivalOptionsProvider.overrideWith((ref, id) async {
          visit.optionsFor.add(id);
          if (options == null) throw StateError('No confirmed options');
          return options;
        }),
        stayEventStories.overrideWith((ref, id) async {
          visit.eventsFor.add(id);
          return events;
        }),
        rideDeparturesProvider.overrideWith((ref, query) async {
          visit.ridesFor.add(query);
          return trips;
        }),
      ],
      child: MaterialApp(
        home: StoreArrival(
          config: StoreWelcome.fromExperience(const {
            'welcome': {
              'version': 1,
              'template': 'signature',
              'palette': 'brand',
              'motion': 'settle',
            },
          })!,
          business: BusinessProfile.fromJson({
            'id': _profile,
            'bizId': _public,
            'businessName': 'Palm',
            'category': category,
            'selfServiceDineIn': dineIn,
            if (venue)
              'businessMeta': {
                'stayVenue': {
                  'enabled': true,
                  'types': ['WEDDING'],
                },
              },
          }),
          stations: stations,
          onSelect: visit.actions.add,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return visit;
}

Future<void> _tap(
  WidgetTester tester,
  String label, {
  bool enabled = true,
}) async {
  final welcome = tester.widget<BusinessWelcome>(find.byType(BusinessWelcome));
  final choice = welcome.choices.singleWhere((item) => item.label == label);
  expect(choice.onTap != null, enabled, reason: label);
  final text = find.text(label);
  await tester.ensureVisible(text);
  await tester.tap(text);
  await tester.pumpAndSettle();
}

BusinessStory _event(
  String id, {
  String venue = _profile,
  bool expired = false,
  String caption = '#event Jazz',
}) {
  final now = DateTime.now();
  return BusinessStory(
    id: id,
    userId: 'host',
    businessProfileId: venue,
    mediaUrl: 'art:stay:event:jazz',
    caption: caption,
    createdAt: now.subtract(const Duration(days: 2)),
    expiresAt: now.add(Duration(days: expired ? -1 : 1)),
  );
}

RideDeparture _trip(
  String id, {
  String operatorId = _profile,
  bool open = true,
  bool departed = false,
  DateTime? at,
}) => RideDeparture.fromJson({
  'id': id,
  'businessProfileId': operatorId,
  'origin': 'Accra',
  'destination': 'Kumasi',
  'status': 'SCHEDULED',
  'departureAt': (at ?? DateTime.now().add(Duration(hours: departed ? -1 : 1)))
      .toUtc()
      .toIso8601String(),
  'parcelRequestsOpen': open,
  'bookable': false,
});

StationDetails _station(
  String id, {
  String profile = _profile,
  String bizId = _public,
  bool active = true,
  bool closed = false,
  String hours = '00:00-24:00',
}) => StationDetails(
  BusinessLocation.fromJson({
    'id': id,
    'businessProfileId': profile,
    'bizId': bizId,
    'isActive': active,
    'label': 'Station $id',
    'operatingHours': {
      for (final day in kStationDays) day: closed ? 'closed' : hours,
    },
  }),
  const [],
);

void main() {
  testWidgets(
    'a Ghana outlet closes on the minute while its welcome stays open',
    (tester) async {
      var now = DateTime.utc(2030, 6, 5, 17, 59, 58);
      final visit = await _open(
        tester,
        'FUEL',
        clock: () => now,
        stations: [_station('east', hours: '09:00-18:00')],
      );
      await _tap(tester, 'Request fuel');
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Closed now'), findsOneWidget);
      await _tap(tester, 'Request fuel', enabled: false);
      await _tap(tester, 'Station details');
      expect(visit.actions, [ArrivalAction.request, ArrivalAction.station]);
    },
  );

  testWidgets(
    'an open hotel welcome retires the final event without another read',
    (tester) async {
      final event = _event('tonight');
      const step = Duration(seconds: 3);
      var now = event.expiresAt.subtract(step);
      final visit = await _open(
        tester,
        'HOSPITALITY',
        clock: () => now,
        venue: true,
        events: [event],
      );
      await _tap(tester, 'Events');
      now = event.expiresAt;
      await tester.pump(step);
      expect(find.text('Events'), findsNothing);
      expect(find.text('Host an event'), findsOneWidget);
      await _tap(tester, 'Find a room');
      expect(visit.actions, [ArrivalAction.events, ArrivalAction.rooms]);
      expect(visit.eventsFor, [_profile]);
    },
  );

  testWidgets(
    'parcel entry expires at departure and the timetable changes at Ghana midnight',
    (tester) async {
      final end = DateTime.utc(2030, 6, 5, 22);
      final trip = _trip('last', at: end);
      var now = end.subtract(const Duration(seconds: 2));
      final visit = await _open(
        tester,
        'LOGISTICS',
        clock: () => now,
        trips: [trip],
      );
      await _tap(tester, 'Send a parcel');
      now = end;
      await tester.pump(const Duration(seconds: 2));
      await _tap(tester, 'Send a parcel', enabled: false);
      now = end.add(const Duration(hours: 2));
      await tester.pump(const Duration(hours: 2));
      await tester.pumpAndSettle();
      expect(visit.ridesFor.map((q) => q.day), [
        rideToday(end),
        rideToday(now),
      ]);
      expect(visit.actions, [ArrivalAction.parcel]);
    },
  );

  testWidgets(
    'Eat waits for confirmed modes and returns from the order choice',
    (tester) async {
      final options = Completer<ShopFulfilmentOptions>();
      final visit = await _open(
        tester,
        'FOOD_BEVERAGE',
        options: options.future,
      );
      expect(visit.optionsFor, [_profile]);
      expect(find.text('Checking availability…'), findsOneWidget);
      await _tap(tester, 'Dine in', enabled: false);
      await _tap(tester, 'Order ahead', enabled: false);
      expect(visit.actions, isEmpty);

      options.complete(const ShopFulfilmentOptions());
      await tester.pumpAndSettle();
      await _tap(tester, 'Order ahead');
      expect(visit.actions, isEmpty);
      expect(find.text('Takeaway'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Order ahead'), findsOneWidget);
      expect(visit.actions, isEmpty);
      await _tap(tester, 'Order ahead');
      await _tap(tester, 'Delivery');
      expect(visit.actions, [ArrivalAction.delivery]);
    },
  );

  testWidgets(
    'Eat offers the table scanner independently of pickup and delivery',
    (tester) async {
      final visit = await _open(
        tester,
        'RESTAURANT',
        dineIn: true,
        options: const ShopFulfilmentOptions(pickup: false, delivery: false),
      );
      await _tap(tester, 'Order ahead', enabled: false);
      await _tap(tester, 'Dine in');
      expect(visit.actions, [ArrivalAction.dineIn]);
    },
  );

  testWidgets('Eat takes a pickup-only order straight to takeaway', (
    tester,
  ) async {
    final visit = await _open(
      tester,
      'FOOD_BEVERAGE',
      options: const ShopFulfilmentOptions(delivery: false),
    );
    expect(find.text('Pickup only'), findsOneWidget);
    await _tap(tester, 'Order ahead');
    expect(visit.actions, [ArrivalAction.pickup]);
  });

  testWidgets('Shop never grants fulfilment when the read fails', (
    tester,
  ) async {
    final visit = await _open(tester, 'RETAIL');
    expect(visit.optionsFor, [_profile]);
    expect(find.text('Availability could not be confirmed'), findsNWidgets(2));
    await _tap(tester, 'Collect in store', enabled: false);
    await _tap(tester, 'Delivery', enabled: false);
    await tester.tap(find.text('Browse the collection'));
    expect(visit.actions, [ArrivalAction.browse]);
  });

  testWidgets('Shop honours a delivery-only store', (tester) async {
    final visit = await _open(
      tester,
      'RETAIL',
      options: const ShopFulfilmentOptions(pickup: false),
    );
    await _tap(tester, 'Collect in store', enabled: false);
    await _tap(tester, 'Delivery');
    expect(visit.actions, [ArrivalAction.delivery]);
  });

  testWidgets('public posts alone never create a venue or a disabled choice', (
    tester,
  ) async {
    final visit = await _open(tester, 'HOSPITALITY', events: [_event('today')]);
    expect(visit.eventsFor, isEmpty);
    expect(find.text('Events'), findsNothing);
    expect(find.text('Host an event'), findsNothing);
    await _tap(tester, 'Find a room');
    expect(visit.actions, [ArrivalAction.rooms]);
  });

  for (final live in [false, true]) {
    testWidgets(
      'Stay checks a live event belongs to this venue (match $live)',
      (tester) async {
        final visit = await _open(
          tester,
          'HOSPITALITY',
          venue: true,
          events: [
            _event('other', venue: 'other-profile'),
            _event('past', expired: true),
            _event('story', caption: 'Breakfast'),
            if (live) _event('ours'),
          ],
        );
        expect(visit.eventsFor, [_profile]);
        if (live) {
          await _tap(tester, 'Events');
        } else {
          expect(find.text('Events'), findsNothing);
        }
        await _tap(tester, 'Host an event');
        await _tap(tester, 'Find a room');
        expect(visit.actions, [
          if (live) ArrivalAction.events,
          ArrivalAction.venue,
          ArrivalAction.rooms,
        ]);
      },
    );

    testWidgets(
      'Ride checks parcel eligibility for this operator (match $live)',
      (tester) async {
        final visit = await _open(
          tester,
          'LOGISTICS',
          trips: [
            _trip('other', operatorId: 'other-profile'),
            _trip('restricted', open: false),
            _trip('past', departed: true),
            if (live) _trip('ours'),
          ],
        );
        expect(visit.ridesFor.single.businessProfileId, _profile);
        expect(visit.ridesFor.single.day, rideToday(DateTime.now()));
        await _tap(tester, 'Send a parcel', enabled: live);
        await _tap(tester, 'Find a bus');
        expect(visit.actions, [
          if (live) ArrivalAction.parcel,
          ArrivalAction.seats,
        ]);
      },
    );
  }

  for (final active in [false, true]) {
    testWidgets(
      'Fuel counts only active branches of this store (match $active)',
      (tester) async {
        final visit = await _open(
          tester,
          'FUEL',
          stations: [
            _station('other', profile: 'other-profile'),
            _station('wrong-code', bizId: 'BIZ-OTHER'),
            _station('inactive', active: false),
            _station(''),
            if (active) _station('ours'),
          ],
        );
        expect(find.text('Choose a station'), findsNothing);
        await _tap(tester, 'Request fuel', enabled: active);
        await _tap(tester, 'Station details');
        expect(visit.actions, [
          if (active) ArrivalAction.request,
          ArrivalAction.station,
        ]);
      },
    );
  }

  testWidgets(
    'Fuel keeps a closed station visible without allowing a request',
    (tester) async {
      final visit = await _open(
        tester,
        'FUEL',
        stations: [_station('ours', closed: true)],
      );
      expect(find.text('Closed now'), findsOneWidget);
      await _tap(tester, 'Request fuel', enabled: false);
      expect(visit.actions, isEmpty);
    },
  );

  testWidgets('an unknown category only offers browsing', (tester) async {
    final visit = await _open(tester, 'UNKNOWN');
    expect(
      tester.widget<BusinessWelcome>(find.byType(BusinessWelcome)).choices,
      isEmpty,
    );
    expect(visit.optionsFor, isEmpty);
    expect(visit.eventsFor, isEmpty);
    expect(visit.ridesFor, isEmpty);
    await tester.tap(find.text('Explore this business'));
    expect(visit.actions, [ArrivalAction.browse]);
  });
}
