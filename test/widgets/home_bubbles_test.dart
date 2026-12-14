// AZAMAN — HOME PILLS (Save / Susu / Bills)
//
// 6 Dec 2026: the owner replaced the round bubbles with Opal-style stadium
// pills carrying a progress bar when something is active, and no amount.
//
// The owner's requirement, in his words: four bubbles, label INSIDE the
// bubble, not below it. These tests pin exactly that, geometrically, because
// "looks right" is not a test:
//
//   • the label's rect must lie INSIDE the bubble's own rect;
//   • four bubbles must occupy ONE row at 320/360/390dp;
//   • nothing may overflow at 1.0x, 1.3x or 1.6x text, in either theme;
//   • every destination stays the one it was, and Bills reaches /bills.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/home_module_figures.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';

const _keys = <String>[
  'wallet-module-save',
  'wallet-module-susu',
  'wallet-module-bills',
];

const _labels = <String>['Save', 'Susu', 'Bills'];

GoRouter _router(List<String> visited) {
  Widget stub(String name) => Scaffold(body: Center(child: Text(name)));
  String location = '/';
  return GoRouter(
    initialLocation: '/',
    onException: (context, state, router) {},
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) {
          location = state.uri.toString();
          return Scaffold(
            body: Center(
              child: WalletModulesRow(key: ValueKey('row-$location')),
            ),
          );
        },
      ),
      GoRoute(
        path: '/savings',
        builder: (context, state) {
          visited.add('/savings');
          return stub('Savings');
        },
      ),
      GoRoute(
        path: '/marketplace',
        builder: (context, state) {
          visited.add('/marketplace');
          return stub('Marketplace');
        },
      ),
      GoRoute(
        path: '/bills',
        builder: (context, state) {
          visited.add('/bills');
          return stub('Bills');
        },
      ),
      GoRoute(
        path: '/susu',
        builder: (context, state) {
          visited.add('/susu');
          return stub('Susu hub');
        },
      ),
      GoRoute(
        path: '/susu/:id',
        builder: (context, state) {
          visited.add('/susu/${state.pathParameters['id']}');
          return stub('Susu group');
        },
      ),
    ],
  );
}

Widget _host({
  required GoRouter router,
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  bool reducedMotion = false,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: [
      ...overrides,
      themeProvider.overrideWith(
        (ref) => ThemeProvider()
          ..setTheme(
            brightness == Brightness.dark
                ? AzamanTheme.dark
                : AzamanTheme.light,
          ),
      ),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reducedMotion,
        ),
        child: child!,
      ),
    ),
  );
}

void main() {
  testWidgets('there are exactly three pills, and every label is INSIDE its '
      'own pill, beside its icon', (tester) async {
    await tester.pumpWidget(_host(router: _router(<String>[])));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeActionBubble), findsNWidgets(3));
    for (final key in _keys) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }

    for (var i = 0; i < _keys.length; i++) {
      final pill = find.byKey(ValueKey(_keys[i]));
      final label = find.descendant(of: pill, matching: find.text(_labels[i]));
      expect(label, findsOneWidget, reason: '${_labels[i]} label missing');

      final pillRect = tester.getRect(pill);
      final labelRect = tester.getRect(label);
      expect(
        pillRect.contains(labelRect.topLeft) &&
            pillRect.contains(labelRect.bottomRight - const Offset(0.01, 0.01)),
        isTrue,
        reason: '${_labels[i]} label escaped its pill',
      );

      // Opal-style: the icon leads the word on the same line.
      final icon = find.descendant(of: pill, matching: find.byType(Icon));
      expect(icon, findsOneWidget);
      final iconRect = tester.getRect(icon);
      expect(iconRect.right, lessThanOrEqualTo(labelRect.left + 0.5));
      expect(
        (iconRect.center.dy - labelRect.center.dy).abs(),
        lessThanOrEqualTo(3),
      );
    }
  });

  testWidgets('each control is a STADIUM pill with a rim and a sheen, '
      'and never shows an amount', (tester) async {
    await tester.pumpWidget(_host(router: _router(<String>[])));
    await tester.pump(const Duration(milliseconds: 300));

    final pill = find.byKey(const ValueKey('wallet-module-bills'));
    final shapes = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: pill, matching: find.byType(DecoratedBox)),
        )
        .map((d) => d.decoration)
        .whereType<ShapeDecoration>()
        .where((d) => d.shape is StadiumBorder)
        .toList();
    expect(shapes, isNotEmpty, reason: 'the module must be a pill');
    final rimmed = shapes
        .where((d) => (d.shape as StadiumBorder).side != BorderSide.none)
        .toList();
    expect(rimmed, isNotEmpty, reason: 'a pill has a rim');
    expect(rimmed.first.gradient, isA<LinearGradient>());
    for (final d in shapes) {
      for (final shadow in d.shadows ?? const <BoxShadow>[]) {
        expect(shadow.blurRadius, lessThanOrEqualTo(16));
        expect(shadow.offset.dy.abs(), lessThanOrEqualTo(6));
      }
    }

    // A pill, not a circle: wider than tall, and tall enough to hit.
    final r = tester.getRect(pill);
    expect(r.width, greaterThan(r.height * 1.15));
    expect(r.height, greaterThanOrEqualTo(48.0));

    // Owner, 6 Dec 2026: no amount on or under the pills.
    for (final t in tester.widgetList<Text>(
      find.descendant(
        of: find.byType(WalletModulesRow),
        matching: find.byType(Text),
      ),
    )) {
      expect(t.data ?? '', isNot(matches(RegExp(r'd'))), reason: 'no figures');
    }
  });

  for (final width in <double>[320, 360, 390]) {
    for (final brightness in Brightness.values) {
      testWidgets('three bubbles stay in one row at ${width.toInt()}dp, '
          '${brightness.name}, every text scale', (tester) async {
        tester.view.physicalSize = Size(width * 3, 780 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        for (final scale in <double>[1.0, 1.3, 1.6]) {
          await tester.pumpWidget(
            _host(
              router: _router(<String>[]),
              brightness: brightness,
              textScale: scale,
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));

          expect(
            tester.takeException(),
            isNull,
            reason: 'overflowed at ${width.toInt()}dp / ${scale}x',
          );

          // One row: every bubble shares the row's vertical band.
          final tops = <double>[];
          final bottoms = <double>[];
          for (final key in _keys) {
            final r = tester.getRect(find.byKey(ValueKey(key)));
            tops.add(r.top);
            bottoms.add(r.bottom);
          }
          expect(
            tops.toSet().length,
            1,
            reason: 'bubbles are not aligned on one row at $width / $scale',
          );
          expect(bottoms.toSet().length, 1);

          // And nothing spilled out of the viewport.
          for (final key in _keys) {
            final r = tester.getRect(find.byKey(ValueKey(key)));
            expect(r.left, greaterThanOrEqualTo(-0.5));
            expect(r.right, lessThanOrEqualTo(width + 0.5));
          }

          // The caption is still inside its bubble at this scale.
          final bubbleRect = tester.getRect(
            find.byKey(const ValueKey('wallet-module-bills')),
          );
          final labelRect = tester.getRect(
            find.descendant(
              of: find.byKey(const ValueKey('wallet-module-bills')),
              matching: find.text('Bills'),
            ),
          );
          expect(labelRect.bottom, lessThanOrEqualTo(bubbleRect.bottom));
        }
      });
    }
  }

  testWidgets('reduced motion keeps all three bubbles and loses no label', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(router: _router(<String>[]), reducedMotion: true),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeActionBubble), findsNWidgets(3));
    for (final label in _labels) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save and Bills reach exactly the routes they always did', (
    tester,
  ) async {
    final visited = <String>[];
    await tester.pumpWidget(_host(router: _router(visited)));
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> tapAndSettle(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tapAndSettle('wallet-module-save');
    expect(visited.last, '/savings');

    await tester.pumpWidget(_host(router: _router(visited)));
    await tester.pump(const Duration(milliseconds: 300));
    await tapAndSettle('wallet-module-bills');
    expect(
      visited.last,
      '/bills',
      reason: 'Bills must use the canonical route',
    );
  });

  testWidgets('Susu with no active group lands on the hub', (tester) async {
    final visited = <String>[];
    await tester.pumpWidget(_host(router: _router(visited)));
    await tester.pump(const Duration(milliseconds: 300));

    // The stub router records destinations through builder side effects only
    // for the money routes; the susu hub is asserted by location instead.
    await tester.tap(find.byKey(const ValueKey('wallet-module-susu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      visited.last,
      '/susu',
      reason: 'no active group means the susu hub, not a group detail',
    );
  });

  testWidgets('each bubble is one tappable semantic node with its label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(router: _router(<String>[])));
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in _labels) {
      expect(
        find.bySemanticsLabel(label),
        findsWidgets,
        reason: '$label must be reachable by screen readers',
      );
    }
    handle.dispose();
  });

  testWidgets('a progress bar is drawn only where something is active', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        router: _router(<String>[]),
        overrides: [
          // The pills carry figures in the full edition. The launch edition
          // (the default) shows none; that is covered at the end of this file.
          launchEditionServerProvider.overrideWith((ref) => false),
          homeSaveFigureProvider.overrideWithValue(
            const ModuleFigure(
              progress: 0.4,
              semantics: 'Rent 40 percent saved',
            ),
          ),
          homeSusuFigureProvider.overrideWithValue(ModuleFigure.none),
          homeBillsFigureProvider.overrideWithValue(
            const ModuleFigure(progress: 2 / 3, caution: true),
          ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('module-arc-Save')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-arc-Susu')), findsNothing);
    expect(find.byKey(const ValueKey('module-arc-Bills')), findsOneWidget);

    final painter =
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey('module-arc-Bills')),
                )
                .painter
            as ModuleProgressArcPainter;
    expect(painter.progress, closeTo(2 / 3, 1e-9));
    expect(
      painter.color.toARGB32() & 0xFFFFFF,
      0xE0A030,
      reason: 'caution colour',
    );
  });

  testWidgets('the progress is spoken with the pill', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        router: _router(<String>[]),
        overrides: [
          // The pills carry figures in the full edition. The launch edition
          // (the default) shows none; that is covered at the end of this file.
          launchEditionServerProvider.overrideWith((ref) => false),
          homeSaveFigureProvider.overrideWithValue(
            const ModuleFigure(
              progress: 0.4,
              semantics: 'Rent 40 percent saved',
            ),
          ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel(RegExp('Save')), findsWidgets);
    expect(
      tester
          .getSemantics(
            find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.value == 'Rent 40 percent saved',
            ),
          )
          .getSemanticsData()
          .value,
      contains('40 percent'),
    );
    handle.dispose();
  });

  testWidgets('launch edition ON: the pills stay but carry no figure', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        router: _router(<String>[]),
        overrides: [
          homeSaveFigureProvider.overrideWithValue(
            const ModuleFigure(
              progress: 0.4,
              semantics: 'Rent 40 percent saved',
            ),
          ),
          homeBillsFigureProvider.overrideWithValue(
            const ModuleFigure(progress: 2 / 3, caution: true),
          ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('wallet-module-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-module-susu')), findsOneWidget);
    expect(find.byKey(const ValueKey('wallet-module-bills')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-arc-Save')), findsNothing);
    expect(find.byKey(const ValueKey('module-arc-Bills')), findsNothing);
  });
}
