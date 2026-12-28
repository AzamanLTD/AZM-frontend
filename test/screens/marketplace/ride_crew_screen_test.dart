// The conductor's phone, on screen: today's trips, the trip page with the
// next step, the delay sheet, scanning a family's pass without a signal, and
// the captures (light and dark).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/providers/worker_provider.dart'
    show workBusinessIdProvider, staffAccessProvider;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/ride_crew_service.dart'
    show rideWorkplaceProvider;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/ride_crew_screen.dart';

import '../../support/ride_crew_fakes.dart';

final _revoked = StateProvider<bool>((ref) => false);
bool _fontsLoaded = false;
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  for (final (family, path) in [
    ('Inter', 'assets/fonts/Inter-Variable.ttf'),
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
  _fontsLoaded = true;
}

Future<(FakeCrewService, RideCrewController)> _pump(
  WidgetTester tester, {
  required Widget home,
  bool dark = false,
  bool online = true,
  bool staff = false,
  Set<String> rights = const {"*"},
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(360, 780) * 3.0
    ..devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.runAsync(_loadFonts);
  final svc = FakeCrewService([crewTrip()]);
  final controller = RideCrewController(
    svc,
    store: MemoryStore(),
    now: () => crewNow,
  );
  await controller.load();
  svc.online = online;
  final tp = ThemeProvider();
  final container = ProviderContainer(
    overrides: [
      rideWorkplaceProvider.overrideWithValue('operator'),
      workBusinessIdProvider.overrideWithValue(staff ? 'operator' : 'other'),
      staffAccessProvider.overrideWith(
        (ref) async => StaffAccess(
          business: BusinessProfile.fromJson({
            'id': 'operator',
            'category': 'LOGISTICS',
          }),
          permissions: ref.watch(_revoked)
              ? {'transit.manifests.view'}
              : rights,
        ),
      ),
      handsProvider('operator').overrideWith(
        (ref) async => Hands(
          businessName: 'Operator',
          kind: 'LOGISTICS',
          isOwner: false,
          rights: rights,
        ),
      ),
      themeProvider.overrideWith((ref) => tp),
      rideCrewProvider.overrideWith((ref) => controller),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(
          dark ? AzamanTheme.dark : AzamanTheme.light,
        ),
        home: RepaintBoundary(child: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (svc, controller);
}

void main() {
  testWidgets('losing boarding rights while scanning discards the pass', (
    tester,
  ) async {
    final result = Completer<String>();
    final (service, controller) = await _pump(
      tester,
      staff: true,
      online: false,
      home: RideCrewTripScreen(
        tripId: 'trip-1',
        openScanner: (_) => result.future,
      ),
    );
    final scan = find.byKey(const Key('crew-scan'));
    final container = ProviderScope.containerOf(
      tester.element(scan),
      listen: false,
    );
    await tester.tap(scan);
    container.read(_revoked.notifier).state = true;
    await tester.pumpAndSettle();
    expect(scan, findsNothing);
    result.complete(crewPass('b-mother'));
    await tester.pumpAndSettle();
    expect(controller.state.queue, isEmpty);
    expect(service.sent, isEmpty);
  });

  for (final role in ['viewer', 'planner', 'conductor']) {
    testWidgets('crew trip gates actions for a $role', (tester) async {
      await _pump(
        tester,
        home: const RideCrewTripScreen(tripId: 'trip-1'),
        rights: {
          'transit.manifests.view',
          if (role == 'planner') 'transit.trips.manage',
          if (role == 'conductor') 'transit.manifests.manage',
        },
      );
      expect(
        find.byKey(const Key('crew-scan')),
        role == 'conductor' ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const Key('crew-step-DELAYED')),
        role == 'viewer' ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('today\'s trips: time, route, status and seats boarded', (
    tester,
  ) async {
    await _pump(tester, home: RideCrewScreen(today: crewNow));
    expect(find.text('Today\'s trips'), findsOneWidget);
    expect(find.text('06:00'), findsOneWidget);
    expect(find.text('Accra → Kumasi'), findsOneWidget);
    expect(find.text('0 of 4 boarded'), findsOneWidget);
    expect(find.text('All sent'), findsOneWidget);
  });

  testWidgets('without a signal, a scanned family boards on the phone and '
      'waits to be sent', (tester) async {
    final (svc, _) = await _pump(
      tester,
      online: false,
      home: RideCrewTripScreen(
        tripId: 'trip-1',
        openScanner: (_) async => crewPass('b-mother'),
      ),
    );
    await tester.tap(find.byKey(const Key('crew-scan')));
    await tester.pumpAndSettle();
    expect(
      find.text('Awaiting confirmation for 3A \u00b7 3B \u00b7 3C'),
      findsOneWidget,
    );
    expect(find.textContaining('Boarded:'), findsNothing);
    expect(find.text('3 of 4 boarded'), findsOneWidget);
    expect(find.text('No signal · 1 to send'), findsOneWidget);
    expect(find.textContaining('waiting to send'), findsWidgets);
    expect(svc.sent, isEmpty);

    svc.online = true;
    await tester.tap(find.byKey(const Key('crew-send-now')));
    await tester.pumpAndSettle();
    expect(svc.sent.single, startsWith('board:b-mother@'));
    expect(find.text('Boarded: 3A \u00b7 3B \u00b7 3C'), findsOneWidget);
    expect(find.textContaining('Awaiting confirmation'), findsNothing);
    expect(find.text('All sent'), findsOneWidget);
  });

  testWidgets('a counter ticket boards once the server confirms it', (
    tester,
  ) async {
    final (svc, _) = await _pump(
      tester,
      home: RideCrewTripScreen(
        tripId: 'trip-1',
        openScanner: (_) async => 'AZT1.TRN-1A2B3C4D.K7PQ2M',
      ),
    );
    svc.trips = [crewTripWithCounterSale()];
    svc.tickets['TRN-1A2B3C4D'] = 'K7PQ2M';
    await tester.tap(find.byKey(const Key('crew-scan')));
    await tester.pumpAndSettle();
    expect(svc.sent, ['ticket:TRN-1A2B3C4D']);
    expect(find.text('Boarded: 9A'), findsOneWidget);
    expect(find.text('Scan a pass'), findsOneWidget);
    expect(find.textContaining('K7PQ2M'), findsNothing);
  });

  testWidgets('a delay needs how long and why, then every passenger is told', (
    tester,
  ) async {
    final (svc, _) = await _pump(
      tester,
      home: const RideCrewTripScreen(tripId: 'trip-1'),
    );
    await tester.tap(find.byKey(const Key('crew-step-DELAYED')));
    await tester.pumpAndSettle();
    final send = find.byKey(const Key('crew-delay-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.byKey(const Key('crew-delay-20')));
    await tester.tap(find.byKey(const Key('crew-reason-Traffic')));
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(svc.sent, ['DELAYED:20:Traffic']);
    expect(find.text('Delay sent · 3 passengers told'), findsOneWidget);
  });

  testWidgets('departed asks first; "Not yet" sends nothing', (tester) async {
    final (svc, c) = await _pump(
      tester,
      home: const RideCrewTripScreen(tripId: 'trip-1'),
    );
    expect(find.byKey(const Key('crew-step-BOARDING')), findsOneWidget);
    expect(find.byKey(const Key('crew-step-ARRIVED')), findsNothing);
    await tester.tap(find.byKey(const Key('crew-step-DEPARTED')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crew-step-no')));
    await tester.pumpAndSettle();
    expect(svc.sent, isEmpty);

    await tester.tap(find.byKey(const Key('crew-step-DEPARTED')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crew-step-yes')));
    await tester.pumpAndSettle();
    expect(svc.sent, ['DEPARTED']);
    expect(c.state.trip('trip-1')!.status, 'DEPARTED');
    expect(find.byKey(const Key('crew-step-ARRIVED')), findsOneWidget);
    expect(find.byKey(const Key('crew-scan')), findsNothing);
  });

  for (final dark in [false, true]) {
    final tone = dark ? 'dark' : 'light';
    testWidgets('crew trips capture $tone', (tester) async {
      await _pump(
        tester,
        dark: dark,
        home: RideCrewScreen(today: crewNow),
      );
      await expectLater(
        find.byType(RepaintBoundary).first,
        matchesGoldenFile('../../goldens/transit/crew_trips_$tone.png'),
      );
    });

    testWidgets('crew trip boarding capture $tone', (tester) async {
      await _pump(
        tester,
        dark: dark,
        online: false,
        home: RideCrewTripScreen(
          tripId: 'trip-1',
          openScanner: (_) async => crewPass('b-mother'),
        ),
      );
      await tester.tap(find.byKey(const Key('crew-scan')));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(RepaintBoundary).first,
        matchesGoldenFile('../../goldens/transit/crew_trip_$tone.png'),
      );
    });
  }
}
