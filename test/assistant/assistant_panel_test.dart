import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:azaman/assistant/assistant_actions.dart';
import 'package:azaman/assistant/assistant_host.dart';
import 'package:azaman/assistant/assistant_routes.dart';
import 'package:azaman/assistant/assistant_sheet.dart';
import 'package:azaman/visual/az_tier.dart';

void main() {
  test(
    'Work guidance follows the station and never echoes an unknown label',
    () {
      for (final label in [
        'Floor',
        'Kitchen',
        'Till',
        'Stock',
        'Pickups',
        'Rooms',
        'Front desk',
        'Trips',
        'Station',
      ]) {
        expect(workAssistantPage(label).title, contains(label));
      }
      expect(workAssistantPage('Private employer').title, 'Work');
      expect(workAssistantPage('Rooms').guidance, contains('photo'));
    },
  );
  test('the shell owns its trigger except when Market hides it', () {
    expect(showRaisedAssistant('/home', focusedMarket: false), isFalse);
    expect(showRaisedAssistant('/home', focusedMarket: true), isTrue);
    for (final path in [
      '/',
      '/login',
      '/request/private',
      '/story-camera',
      '/account/delete',
      '/send',
      '/presence/verify',
    ]) {
      expect(
        showRaisedAssistant(path, focusedMarket: true),
        isFalse,
        reason: path,
      );
    }
  });
  testWidgets('dialogs cover the assistant and back restores the page', (
    tester,
  ) async {
    final observer = AssistantRoutes();
    await tester.pumpWidget(
      MaterialApp(navigatorObservers: [observer], home: const Scaffold()),
    );
    expect(observer.onPage, isTrue);
    showDialog<void>(
      context: tester.element(find.byType(Scaffold)),
      builder: (_) => const AlertDialog(),
    );
    await tester.pumpAndSettle();
    expect(observer.onPage, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(observer.onPage, isTrue);
  });
  for (final tier in AzTier.values) {
    testWidgets('raised button can be moved and only opens assistance $tier', (
      tester,
    ) async {
      var opens = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistantDock(
              inBand: false,
              tier: tier,
              onOpen: () => opens++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byType(AssistantButton);
      expect(tester.getSize(button), const Size.square(48));
      final before = tester.getCenter(button);
      await tester.drag(button, const Offset(-300, -100));
      await tester.pumpAndSettle();
      expect(tester.getCenter(button).dx, lessThan(before.dx));
      expect(opens, 0);
      await tester.tap(button);
      await tester.longPress(button);
      expect(opens, 2);
    });
  }
  testWidgets('a request needs a separate choice, even at large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AssistantAction? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await showModalBottomSheet<AssistantAction>(
                  context: context,
                  isScrollControlled: true,
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: const TextScaler.linear(2)),
                    child: AssistantPanel(
                      page: assistantPageFor('/home'),
                      tier: AzTier.still,
                    ),
                  ),
                );
              },
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    for (final query in ['send 50 cedis to Ama', 'bus to Tamale']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(picked, isNull);
      expect(tester.takeException(), isNull);
      if (query.startsWith('send')) {
        expect(find.textContaining('No clear match'), findsOneWidget);
      }
    }
    await tester.ensureVisible(find.text('Ride'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ride'));
    await tester.pumpAndSettle();
    expect(picked?.path, '/marketplace/transit');
  });
  test('Ride carries only two distinct listed towns', () {
    const query = 'next bus from Tamale to Accra';
    expect(
      wantsRidePair(
        query,
        matchAssistantAction(query, assistantPageFor('/home')),
      ),
      isTrue,
    );
    expect(
      rideFromPlaces(query, ['Tamale', 'Accra'])?.path,
      '/marketplace/transit?from=Tamale&to=Accra',
    );
    expect(rideFromPlaces(query, ['Tamale', 'Accra Mall']), isNull);
    expect(rideFromPlaces('bus from Accra to Accra', ['Accra']), isNull);
  });
  testWidgets('a late town lookup cannot replace a new request', (
    tester,
  ) async {
    final places = Completer<List<String>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            page: assistantPageFor('/home'),
            tier: AzTier.full,
            loadPlaces: () => places.future,
          ),
        ),
      ),
    );
    for (final query in ['next bus from Tamale to Accra', 'open settings']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }
    places.complete(['Tamale', 'Accra']);
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Ride'), findsNothing);
  });
  test('Ride uses whole published names including a single destination', () {
    const names = ['Accra', 'Kumasi', 'Tamale', 'Hohoe'];
    for (final query in [
      'bus ticket from Accra to Kumasi',
      'find a ride from Accra to Kumasi',
      'show buses from Accra to Kumasi',
      'bus from Accra to Kumasi tomorrow',
      'Accra to Kumasi',
    ]) {
      expect(
        wantsRidePair(
          query,
          matchAssistantAction(query, assistantPageFor('/home')),
        ),
        isTrue,
        reason: query,
      );
      expect(
        rideFromPlaces(query, names)?.path,
        '/marketplace/transit?from=Accra&to=Kumasi',
        reason: query,
      );
    }
    expect(
      rideFromPlaces('bus to Tamale', names)?.path,
      '/marketplace/transit?to=Tamale',
    );
    expect(rideFromPlaces('bus from Ho to Accra', names), isNull);
  });
  testWidgets('a protected unnamed route suppresses assistance until pop', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [assistantRoutes],
        home: const Scaffold(),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const _Protected()));
    await tester.pumpAndSettle();
    expect(assistantRoutes.onPage, isFalse);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(assistantRoutes.onPage, isTrue);
  });
}

class _Protected extends StatefulWidget {
  const _Protected();
  @override
  State<_Protected> createState() => _ProtectedState();
}

class _ProtectedState extends State<_Protected> with HideAssistant<_Protected> {
  @override
  Widget build(BuildContext context) => const Scaffold();
}
