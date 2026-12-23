// The three layouts a coach operator can publish on its own page.
//
//   1. Without a presentation the standard board (the crate) is unchanged.
//   2. Every layout shows the live times (Ghana time), fares, seats and
//      delays, opens the seat map for a departure that can be booked and does
//      nothing for one that cannot.
//   3. The operator's selection leads (a route, a vehicle) but never reorders
//      the timetable and never brings back a departure that is gone.
//   4. The day strip, the empty day, the retry and "Search routes" work in
//      every layout.
//   5. Optional styling moves the fare, labels the departures and can leave
//      the vehicle pictures out. Times, fares and seats stay the same.
//
// Optional captures, off by default because they have no approved baseline:
//   flutter test --dart-define=RIDE_CAPTURES=true <this file>
// writes test/goldens/transit/ride_template_<template>_<light|dark>.png.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/experiences/transit/ride_vehicle.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_service.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _captures = bool.fromEnvironment('RIDE_CAPTURES');
const _templates = ['departures', 'route', 'fleet'];

StorePresentation _design(
  String template, {
  String heading = '',
  String palette = 'ocean',
  List<String> selection = const [],
  bool showDescription = true,
  String media = 'landscape',
  Map<String, Object>? styling,
}) => StorePresentation.fromExperience({
  'styling': ?styling,
  'presentation': {
    'version': 1,
    'template': template,
    'palette': palette,
    'heading': heading,
    'selection': selection,
    'media': media,
    'density': 'airy',
    'showDescription': showDescription,
  },
}, 'LOGISTICS')!;

Map<String, Object> _style({
  String price = 'aligned',
  String heading = 'clean',
  String label = 'plain',
  String photo = 'original',
}) => {
  'version': 1,
  'price': price,
  'heading': heading,
  'label': label,
  'photo': photo,
};

RideDeparture _dep(
  String id, {
  required int hour,
  int? mins = 270,
  String origin = 'Accra Circle',
  String destination = 'Kumasi Asafo',
  String status = 'SCHEDULED',
  String? reason,
  int left = 30,
  bool nearlyFull = false,
  bool soldOut = false,
  bool? bookable,
  String? notBookable,
  String? fromGhs = '150.00',
  String? type = 'COACH',
}) {
  final leaves = DateTime.utc(2026, 12, 24, hour);
  return RideDeparture(
    id: id,
    businessProfileId: 'biz-1',
    operatorName: 'Coast Express',
    routeName: 'Line $id',
    origin: origin,
    destination: destination,
    departureAt: leaves,
    arrivalAt: mins == null ? null : leaves.add(Duration(minutes: mins)),
    durationMins: mins,
    status: status,
    delayReason: reason,
    vehicleType: type,
    vehicleMake: 'Scania',
    vehicleModel: 'Touring $id',
    seats: RideSeats(
      total: 50,
      left: left,
      soldOut: soldOut,
      nearlyFull: nearlyFull,
    ),
    fromGhs: fromGhs,
    bookable: bookable ?? !soldOut,
    notBookableReason: notBookable,
  );
}

final _day24 = [
  _dep(
    'six',
    hour: 6,
    status: 'DELAYED',
    reason: 'Tyre change',
    left: 4,
    nearlyFull: true,
  ),
  _dep('noon', hour: 12, soldOut: true, left: 0),
  _dep('night', hour: 22, fromGhs: null),
  _dep('cape', hour: 23, destination: 'Cape Coast', mins: null),
];

class _FakeRide extends RideService {
  _FakeRide(this.today) : super(ApiClient());
  final List<RideDeparture> today;
  final searched = <RideQuery>[];
  bool fail = false;

  @override
  Future<List<RideDeparture>> search(RideQuery query) async {
    searched.add(query);
    if (fail) throw const FormatException('offline');
    return switch (rideDayKey(query.day)) {
      '2026-12-24' => today,
      '2026-12-26' => [_dep('later', hour: 8)],
      _ => const [],
    };
  }

  @override
  Future<List<RideDay>> days(
    RideQuery query, {
    required DateTime start,
    int days = 14,
  }) async => [
    for (var i = 0; i < 3; i++)
      RideDay(
        date: DateTime(2026, 12, 24 + i),
        departures: [today.length, 0, 1][i],
        withSeats: [today.length, 0, 1][i],
        fromGhs: i == 1 ? null : '150.00',
      ),
  ];
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

typedef _Page = ({_FakeRide ride, List<String> opened, List<int> seeAll});

Future<_Page> _pump(
  WidgetTester tester,
  StorePresentation? design, {
  List<RideDeparture>? today,
  bool dark = false,
  bool fail = false,
  double textScale = 1,
  Color? brand,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  // Tall enough that every departure can be tapped without scrolling.
  tester.view
    ..physicalSize = const Size(360, 2600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final ride = _FakeRide(today ?? _day24)..fail = fail;
  final opened = <String>[];
  final seeAll = <int>[];
  final theme = dark ? AzamanTheme.dark : AzamanTheme.light;
  final tp = ThemeProvider();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        rideServiceProvider.overrideWithValue(ride),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(theme),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: const Key('page'),
                  child: RideStoreBoard(
                    businessProfileId: 'biz-1',
                    colors: ThemeProvider.getColors(theme),
                    presentation: design,
                    brand: brand,
                    initialDay: DateTime(2026, 12, 24),
                    onOpen: (d) => opened.add(d.id),
                    onSeeAll: () => seeAll.add(1),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return (ride: ride, opened: opened, seeAll: seeAll);
}

Finder _row(String id) => find.byKey(Key('ride-departure-$id'));

String _label(WidgetTester tester, String id) =>
    tester.getSemantics(_row(id)).label;

double _top(WidgetTester tester, String id) => tester.getTopLeft(_row(id)).dy;

void main() {
  for (final scale in [1.3, 2.0]) {
    testWidgets(
      'standard departures keep full times and actions at $scale text',
      (tester) async {
        final page = await _pump(tester, null, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(find.text('06:00'), findsOneWidget);
        expect(find.text('10:30'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);
        expect(find.text('Delayed · Tyre change'), findsOneWidget);
        await tester.tap(_row('noon'));
        expect(page.opened, isEmpty);
        await tester.tap(_row('six'));
        expect(page.opened, ['six']);
        await tester.tap(find.byKey(const Key('ride-day-2026-12-25')));
        await _settle(tester);
        expect(_row('six'), findsNothing);
      },
    );
  }

  testWidgets('no presentation keeps the standard board', (tester) async {
    final page = await _pump(tester, null);
    expect(find.byKey(const Key('ride-departure-crate')), findsOneWidget);
    expect(find.text('Departures'), findsOneWidget);
    expect(page.ride.searched.single.businessProfileId, 'biz-1');
  });

  for (final template in _templates) {
    group(template, () {
      testWidgets('shows live facts and opens only what can be booked', (
        tester,
      ) async {
        final page = await _pump(tester, _design(template));
        expect(find.byKey(const Key('ride-departure-crate')), findsNothing);
        expect(
          _label(tester, 'six'),
          allOf([
            contains('Leaves 06:00 Ghana time'),
            contains('Arrives 10:30'),
            contains('4h 30m'),
            contains('Accra Circle to Kumasi Asafo'),
            contains('Delayed · Tyre change'),
            contains('4 seats left'),
            contains('150.00'),
          ]),
        );
        expect(_label(tester, 'noon'), contains('Sold out'));
        expect(_label(tester, 'noon'), isNot(contains('choose seats')));
        // Midnight passes on the road, and a fare without cedis is not named.
        expect(_label(tester, 'night'), contains('Arrives 02:30 next day'));
        expect(_label(tester, 'night'), contains('Fare at booking'));
        expect(find.textContaining('USDC'), findsNothing);

        await tester.tap(_row('noon'));
        expect(page.opened, isEmpty);
        await tester.tap(_row('six'));
        await tester.tap(_row('night'));
        expect(page.opened, ['six', 'night']);
        await tester.tap(find.byKey(const Key('ride-store-see-all')));
        expect(page.seeAll, hasLength(1));
      });

      testWidgets('changes day and offers the next one with departures', (
        tester,
      ) async {
        final page = await _pump(tester, _design(template));
        expect(find.text('Thu 24 Dec · Ghana time'), findsOneWidget);
        await tester.tap(find.byKey(const Key('ride-day-2026-12-25')));
        await _settle(tester);
        expect(find.text('No departures left on Fri 25 Dec'), findsOneWidget);
        await tester.tap(find.byKey(const Key('ride-next-day')));
        await _settle(tester);
        expect(rideDayKey(page.ride.searched.last.day), '2026-12-26');
        expect(_row('later'), findsOneWidget);
        expect(_row('six'), findsNothing);
      });

      testWidgets('a failed load can be tried again', (tester) async {
        final page = await _pump(tester, _design(template), fail: true);
        expect(find.text('We could not load the departures.'), findsOneWidget);
        page.ride.fail = false;
        await tester.tap(find.byKey(const Key('ride-retry')));
        await _settle(tester);
        expect(_row('six'), findsOneWidget);
      });

      testWidgets('prints the heading and fits large text in the dark', (
        tester,
      ) async {
        await _pump(
          tester,
          _design(template, heading: 'Go further', palette: 'brand'),
          brand: const Color(0xFFFFE94A),
          dark: true,
          textScale: 2,
        );
        expect(find.text('Go further'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('a selection never reorders the timetable', (tester) async {
    await _pump(
      tester,
      _design('departures', selection: ['cape', 'gone', 'night']),
    );
    final tops = [
      for (final id in ['six', 'noon', 'night', 'cape']) _top(tester, id),
    ];
    expect(tops, [...tops]..sort());
    expect(_row('gone'), findsNothing);
    // An unknown arrival is a dash, never a guess.
    expect(
      find.descendant(of: _row('cape'), matching: find.text('Arrives —')),
      findsOneWidget,
    );
  });

  testWidgets('supporting lines can be turned off, facts cannot', (
    tester,
  ) async {
    await _pump(tester, _design('departures', showDescription: false));
    expect(find.text('Line six'), findsNothing);
    expect(find.text('Scania Touring six'), findsNothing);
    expect(_label(tester, 'six'), contains('Delayed · Tyre change'));
    expect(
      find.textContaining('Tyre change', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a coach without a seat map says so instead of seats', (
    tester,
  ) async {
    final page = await _pump(
      tester,
      _design('departures'),
      today: [
        _dep(
          'plain',
          hour: 9,
          left: 0,
          bookable: false,
          notBookable: 'NO_SEAT_MAP',
        ),
      ],
    );
    expect(_label(tester, 'plain'), contains('Not bookable yet'));
    expect(_label(tester, 'plain'), isNot(contains('seats left')));
    await tester.tap(_row('plain'));
    expect(page.opened, isEmpty);
  });

  testWidgets('route: choosing a route shows its ends and departures', (
    tester,
  ) async {
    await _pump(tester, _design('route'));
    expect(_row('six'), findsOneWidget);
    expect(_row('cape'), findsNothing);
    expect(find.text('Stops on the way are not shown here'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ride-route-1')));
    await _settle(tester);
    expect(_row('cape'), findsOneWidget);
    expect(_row('six'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('ride-route-trail')),
        matching: find.text('Cape Coast'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('route: the selection chooses the route that opens first', (
    tester,
  ) async {
    await _pump(tester, _design('route', selection: ['gone', 'cape']));
    expect(_row('cape'), findsOneWidget);
    expect(_row('six'), findsNothing);
  });

  testWidgets('fleet: the selected vehicle leads while it can be booked', (
    tester,
  ) async {
    Finder leads(String id) => find.descendant(
      of: _row(id),
      matching: find.byKey(const Key('ride-fleet-lead')),
    );
    await _pump(tester, _design('fleet', selection: ['noon', 'night']));
    expect(leads('night'), findsOneWidget);
    expect(leads('noon'), findsNothing);
    // The others follow in the order they leave, each once.
    expect(_top(tester, 'six'), lessThan(_top(tester, 'noon')));
    expect(_top(tester, 'noon'), lessThan(_top(tester, 'cape')));
    // No photo: a drawing of the type, and it says so.
    expect(
      find.descendant(
        of: leads('night'),
        matching: find.byType(AzVehicleImage),
      ),
      findsOneWidget,
    );
    expect(
      find.text('Illustration, not a photo of this vehicle'),
      findsOneWidget,
    );
  });

  testWidgets('fleet: a sold-out day still shows its coach, closed', (
    tester,
  ) async {
    final page = await _pump(
      tester,
      _design('fleet'),
      today: [_dep('full', hour: 7, soldOut: true, left: 0)],
    );
    expect(find.textContaining('Cannot be booked'), findsOneWidget);
    await tester.tap(_row('full'));
    expect(page.opened, isEmpty);
  });

  Finder inRow(String id, String text) =>
      find.descendant(of: _row(id), matching: find.textContaining(text));

  for (final template in _templates) {
    testWidgets('$template styled: the fare moves, the facts stay', (
      tester,
    ) async {
      await _pump(tester, _design(template));
      final spoken = _label(tester, 'six');
      for (final price in ['aligned', 'below']) {
        await tester.pumpWidget(const SizedBox());
        final page = await _pump(
          tester,
          _design(template, styling: _style(price: price)),
        );
        final fare = tester.getTopLeft(inRow('six', '150.00')).dy;
        final arrival = tester.getTopLeft(inRow('six', 'Arrives 10:30')).dy;
        expect(fare < arrival, price == 'aligned', reason: price);
        expect(inRow('night', 'Fare at booking'), findsOneWidget);
        expect(_label(tester, 'six'), spoken);
        await tester.tap(_row('six'));
        await tester.tap(_row('noon'));
        expect(page.opened, ['six']);
      }
    });

    testWidgets('$template styled fits large text', (tester) async {
      for (final (price, label) in [
        ('aligned', 'category'),
        ('below', 'numbered'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await _pump(
          tester,
          _design(
            template,
            styling: _style(price: price, label: label, heading: 'bold'),
          ),
          textScale: 2,
        );
        expect(tester.takeException(), isNull, reason: '$price $label');
      }
    });
  }

  testWidgets('labels name the vehicle type or count the departures', (
    tester,
  ) async {
    Finder label(String id, String text) =>
        find.descendant(of: _row(id), matching: find.text(text));
    await _pump(
      tester,
      _design('departures', styling: _style(label: 'category')),
      today: [
        _dep('coach', hour: 6),
        _dep('mini', hour: 7, type: 'MINI_BUS'),
        _dep('plain', hour: 8, type: null),
      ],
    );
    expect(label('coach', 'Coach'), findsOneWidget);
    expect(label('mini', 'Mini bus'), findsOneWidget);
    // A type the operator did not record is not guessed.
    expect(label('plain', 'Coach'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      _design(
        'departures',
        selection: ['cape'],
        styling: _style(label: 'numbered'),
      ),
    );
    // Numbers follow the timetable, not the operator's selection.
    expect(label('six', '01'), findsOneWidget);
    expect(label('cape', '04'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, _design('fleet', styling: _style(label: 'numbered')));
    expect(label('six', '01'), findsOneWidget);
    expect(label('noon', '02'), findsOneWidget);
  });

  testWidgets('an editorial heading changes its face only', (tester) async {
    await _pump(
      tester,
      _design('departures', styling: _style(heading: 'editorial')),
    );
    final heading = tester.widget<Text>(find.text('Departures'));
    expect(heading.style!.fontFamily, 'Georgia');
    expect(heading.style!.color, Colors.white);
  });

  testWidgets('fleet: hidden pictures leave the vehicle named and bookable', (
    tester,
  ) async {
    await _pump(tester, _design('fleet', styling: _style()));
    final lead = find.byKey(const Key('ride-fleet-lead'));
    final tall = tester.getSize(lead).height;
    expect(find.byType(RideVehicle), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    final page = await _pump(
      tester,
      _design('fleet', styling: _style(photo: 'hidden')),
    );
    expect(find.byType(RideVehicle), findsNothing);
    expect(find.byType(AzVehicleImage), findsNothing);
    expect(find.textContaining('Illustration'), findsNothing);
    expect(tester.getSize(lead).height, lessThan(tall));
    expect(inRow('six', 'Scania Touring six'), findsOneWidget);
    expect(
      tester.getTopLeft(find.textContaining('12:00 ')).dx,
      tester.getTopLeft(_row('noon')).dx,
    );
    await tester.tap(_row('six'));
    expect(page.opened, ['six']);
  });

  testWidgets('fleet: soft edges never fade the note on a drawing', (
    tester,
  ) async {
    await _pump(tester, _design('fleet'));
    Offset note() =>
        tester.getTopLeft(
          find.text('Illustration, not a photo of this vehicle'),
        ) -
        tester.getTopLeft(find.byKey(const Key('ride-fleet-lead')));
    final before = note();
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, _design('fleet', styling: _style(photo: 'soft')));
    expect(note(), before);
  });

  testWidgets('fleet: the button names the fare only without styling', (
    tester,
  ) async {
    await _pump(tester, _design('fleet'));
    expect(find.textContaining('Choose seats · From'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, _design('fleet', styling: _style(price: 'below')));
    expect(inRow('six', 'Choose seats'), findsOneWidget);
    expect(inRow('six', '150.00'), findsOneWidget);
    expect(find.textContaining('Choose seats · From'), findsNothing);
  });

  for (final (template, styled) in [
    for (final t in _templates) ...[(t, false), (t, true)],
  ]) {
    for (final dark in [false, true]) {
      final name =
          'ride_template_$template${styled ? '_styled' : ''}'
          '_${dark ? 'dark' : 'light'}';
      testWidgets('$name capture', skip: !_captures, (tester) async {
        await tester.runAsync(() async {
          for (final (family, path) in [
            ('Inter', 'assets/fonts/Inter-Variable.ttf'),
            (
              'Georgia',
              File('C:/Windows/Fonts/georgia.ttf').existsSync()
                  ? 'C:/Windows/Fonts/georgia.ttf'
                  : 'assets/fonts/Inter-Variable.ttf',
            ),
            (
              'packages/hugeicons_pro/HugeIconsStroke',
              'test/goldens/fonts/hugeicons-stroke.ttf',
            ),
          ]) {
            final bytes = await File(path).readAsBytes();
            await (FontLoader(
              family,
            )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
          }
        });
        await _pump(
          tester,
          _design(
            template,
            styling: styled
                ? _style(
                    price: template == 'route' ? 'below' : 'aligned',
                    heading: template == 'fleet' ? 'editorial' : 'clean',
                    label: template == 'fleet' ? 'category' : 'numbered',
                  )
                : null,
          ),
          dark: dark,
        );
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate().toList()) {
            await precacheImage((e.widget as Image).image, e);
          }
        });
        await _settle(tester);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('page')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('.screenshots/templates/$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      });
    }
  }
}
