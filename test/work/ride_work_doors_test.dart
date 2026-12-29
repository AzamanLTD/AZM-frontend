// The way to the trips of the day in Work: there for staff of a transport
// business who may see the trips, and for nobody else.

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/secure_storage_stub.dart';

Future<List<String>> _work(
  WidgetTester tester, {
  required String kind,
  required Set<String> rights,
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  final opened = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: WorkToolsTab(
            workplace: const Workplace(
              id: 'b1',
              businessName: 'Volta Coaches',
              vertical: 'Transport',
              roleLabel: 'Manager',
            ),
            tone: WorkTone.of(null),
            bottomInset: 0,
          ),
        ),
      ),
      for (final path in [
        '/business-trips',
        '/business-news',
        '/business-rooms',
        '/business-vehicles',
      ])
        GoRoute(
          path: path,
          builder: (_, state) {
            opened.add('${state.uri}');
            return const SizedBox();
          },
        ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        staffAccessProvider.overrideWith(
          (ref) async => StaffAccess(
            business: BusinessProfile.fromJson({
              'id': 'b1',
              'businessName': 'Volta Coaches',
              'category': kind,
            }),
            permissions: rights,
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return opened;
}

void main() {
  const tile = ValueKey('work-trips');
  const sees = {'transit.trips.view'};

  testWidgets(
    'hotel door staff open the entry desk for the selected business',
    (tester) async {
      final opened = await _work(
        tester,
        kind: 'HOSPITALITY',
        rights: {'hotel.events.admit'},
      );
      final button = find.byKey(const ValueKey('work-event-entry'));
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(opened.first, '/business-news?business=b1&entry=1');
    },
  );

  testWidgets('who may see the trips opens them', (tester) async {
    final opened = await _work(tester, kind: 'LOGISTICS', rights: sees);
    await tester.ensureVisible(find.byKey(tile));
    await tester.pump();
    await tester.tap(find.byKey(tile));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(opened.first, '/business-trips?business=b1');
  });

  for (final (kind, right, key, path) in [
    ('LOGISTICS', 'transit.trips.manage', 'work-trips', 'trips'),
    ('LOGISTICS', 'transit.fleet.view', 'work-vehicles', 'vehicles'),
    ('HOSPITALITY', 'hotel.rooms.view', 'work-rooms', 'rooms'),
    ('HOSPITALITY', 'hotel.front_desk.manage', 'work-rooms', 'rooms'),
    ('HOSPITALITY', 'hotel.rates.manage', 'work-rooms', 'rooms'),
  ]) {
    testWidgets(
      'Work opens the permitted $path list with $right at the selected workplace',
      (tester) async {
        final opened = await _work(tester, kind: kind, rights: {right});
        final button = find.byKey(ValueKey(key));
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(opened.first, '/business-$path?business=b1');
      },
    );
  }

  for (final (kind, right, key) in [
    ('LOGISTICS', 'transit.fleet.manage', 'work-vehicles'),
    ('HOSPITALITY', 'hotel.rooms.manage', 'work-rooms'),
    ('RETAIL', 'hotel.rooms.view', 'work-rooms'),
    ('RETAIL', 'hotel.events.admit', 'work-event-entry'),
    ('HOSPITALITY', 'marketing.publish', 'work-event-entry'),
    ('HOSPITALITY', 'transit.fleet.view', 'work-vehicles'),
  ]) {
    testWidgets('$kind with $right cannot open an unavailable $key list', (
      tester,
    ) async {
      await _work(tester, kind: kind, rights: {right});
      expect(find.byKey(ValueKey(key)), findsNothing);
    });
  }

  testWidgets('without the right there is no way to them', (tester) async {
    await _work(tester, kind: 'LOGISTICS', rights: const {});
    expect(find.byKey(tile), findsNothing);
  });

  testWidgets('a shop has no trips', (tester) async {
    await _work(tester, kind: 'RETAIL', rights: sees);
    expect(find.byKey(tile), findsNothing);
  });
}
