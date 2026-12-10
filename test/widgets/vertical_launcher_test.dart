import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/main.dart'
    show kMarketTabIndex, kVerticalLauncherEntries, openVerticalLauncherForTab;
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';

const kGuardedLaunchWires = {
  'RETAIL',
  'FOOD_BEVERAGE',
  'LOGISTICS',
  'HOSPITALITY',
};

class _RecordingSearchNotifier extends BusinessSearchNotifier {
  _RecordingSearchNotifier() : super(BusinessService());

  final List<String?> searchedCategories = [];

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    searchedCategories.add(category);
  }
}

class _RouteRecorder extends NavigatorObserver {
  final List<String> events = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('push:${route.runtimeType}');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('pop:${route.runtimeType}');
  }

  int get pushes => events.where((e) => e.startsWith('push:')).length;
  int get pops => events.where((e) => e.startsWith('pop:')).length;
}

Future<_RouteRecorder> _pumpHarness(
  WidgetTester tester, {
  required _RecordingSearchNotifier notifier,
  List<int>? tabSelections,
  bool reduceMotion = false,
  Size size = const Size(800, 1000),
  EdgeInsets mediaPadding = EdgeInsets.zero,
  bool openIt = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(const SizedBox.shrink());

  final recorder = _RouteRecorder();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [businessSearchProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        navigatorObservers: [recorder],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion, padding: mediaPadding),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const ValueKey('open_launcher'),
                onPressed: () => openVerticalLauncherForTab(
                  kMarketTabIndex,
                  context,
                  selectTab: tabSelections == null ? (_) {} : tabSelections.add,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  recorder.events.clear();
  if (openIt) {
    await tester.tap(find.byKey(const ValueKey('open_launcher')));
    await tester.pump();
  }
  return recorder;
}

final _sheetFinder = find.text('Explore the market');
final _sheetRouteFinder = find.byType(DraggableScrollableSheet);

Future<void> _settleEntrance(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('gating — only the Market tab owns a launcher', () {
    testWidgets('a non-Market index returns false and opens nothing', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final opened = <bool>[];
      for (var index = 0; index < kMarketTabIndex; index++) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () => opened.add(
                        openVerticalLauncherForTab(
                          index,
                          context,
                          selectTab: (_) {},
                        ),
                      ),
                      child: const Text('go'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('go'));
        await tester.pump();
        expect(opened.single, isFalse);
        expect(_sheetFinder, findsNothing);
        expect(_sheetRouteFinder, findsNothing);
        opened.clear();
      }
    });

    testWidgets('the Market index opens the launcher as a sheet route', (
      tester,
    ) async {
      final recorder = await _pumpHarness(
        tester,
        notifier: _RecordingSearchNotifier(),
      );
      expect(_sheetFinder, findsOneWidget);
      expect(_sheetRouteFinder, findsOneWidget);
      expect(recorder.pushes, 1);
      expect(find.byType(MarketplaceHomeScreen), findsNothing);
    });
  });

  group('targets — the four canonical launch wires', () {
    testWidgets('renders all four wires without duplicate Hotels', (
      tester,
    ) async {
      await _pumpHarness(tester, notifier: _RecordingSearchNotifier());
      await _settleEntrance(tester);

      for (final entry in kVerticalLauncherEntries) {
        expect(find.text(entry.label), findsOneWidget);
      }
      expect(find.text('Hospitality'), findsNothing);
    });

    test('the wire list matches the guarded allowlist', () {
      final wires = kVerticalLauncherEntries.map((e) => e.wire).toList();
      expect(wires.toSet(), kGuardedLaunchWires);
      for (final wire in wires) {
        expect(wire.trim(), wire);
        expect(wire.isEmpty, isFalse);
      }
    });

    testWidgets('each wire reaches the marketplace with that initialCategory', (
      tester,
    ) async {
      for (final entry in kVerticalLauncherEntries) {
        final notifier = _RecordingSearchNotifier();
        final tabSelections = <int>[];
        final recorder = await _pumpHarness(
          tester,
          notifier: notifier,
          tabSelections: tabSelections,
        );
        await _settleEntrance(tester);
        await tester.tap(find.text(entry.label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        final marketplace = tester.widget<MarketplaceHomeScreen>(
          find.byType(MarketplaceHomeScreen),
        );
        expect(marketplace.initialCategory, entry.wire);
        expect(tabSelections, [kMarketTabIndex]);
        expect(recorder.pushes, 2);
        expect(recorder.pops, 1);
        expect(notifier.searchedCategories, [entry.wire]);
      }
    });
  });

  group('lifecycle — one authoritative implementation', () {
    testWidgets('dismissing by the barrier navigates nothing', (tester) async {
      final tabSelections = <int>[];
      final recorder = await _pumpHarness(
        tester,
        notifier: _RecordingSearchNotifier(),
        tabSelections: tabSelections,
      );
      await _settleEntrance(tester);
      await tester.tapAt(const Offset(400, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(_sheetFinder, findsNothing);
      expect(tabSelections, isEmpty);
      expect(find.byType(MarketplaceHomeScreen), findsNothing);
      expect(recorder.pushes, 1);
      expect(recorder.pops, 1);
    });
  });

  group('motion and placement', () {
    testWidgets('reduced motion renders all launcher targets immediately', (
      tester,
    ) async {
      await _pumpHarness(
        tester,
        notifier: _RecordingSearchNotifier(),
        reduceMotion: true,
      );
      await tester.pump();
      await tester.pump();
      for (final entry in kVerticalLauncherEntries) {
        expect(find.text(entry.label), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
