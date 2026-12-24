// The platform's own way back works on every family of pushed page: the
// iPhone edge swipe and Android predictive back. It never takes a sideways
// gesture that starts inside the page, and never leaves a page that says no.

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/router/transitions.dart';
import 'package:azaman/utils/azaman_page_transitions.dart';
import 'package:azaman/widgets/nav_transitions.dart';

final _iPhone = TargetPlatformVariant.only(TargetPlatform.iOS);
final _android = TargetPlatformVariant.only(TargetPlatform.android);

class _Pager extends StatelessWidget {
  const _Pager();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PageView(
      children: const [
        Center(child: Text('card one')),
        Center(child: Text('card two')),
      ],
    ),
  );
}

const _still = Scaffold(body: Center(child: Text('second page')));

/// Every way the app pushes a full page.
final _families =
    <String, Future<void> Function(BuildContext context, Widget page)>{
      'vertical': (c, p) => pushWithVerticalTransition(c, p),
      'horizontal': (c, p) => pushWithHorizontalTransition(c, p),
      'scaled': (c, p) => pushWithScaledTransition(c, p),
      'own transition': (c, p) => Navigator.of(c).push(
        AzPageRoute<void>(
          pageBuilder: (_, _, _) => p,
          transitionsBuilder: (_, a, _, child) =>
              FadeTransition(opacity: a, child: child),
        ),
      ),
      'router rise': (c, _) => c.push('/rise'),
      'router traverse': (c, _) => c.push('/traverse'),
    };

Future<BuildContext> _pumpApp(
  WidgetTester tester, {
  Widget routed = _still,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('first page')),
      ),
      GoRoute(
        path: '/rise',
        pageBuilder: (_, s) => risePage<void>(key: s.pageKey, child: routed),
      ),
      GoRoute(
        path: '/traverse',
        pageBuilder: (_, s) =>
            traversePage<void>(key: s.pageKey, child: routed),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      theme: ThemeData(
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: AzamanPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.text('first page'));
}

Future<void> _swipe(
  WidgetTester tester, {
  required double from,
  double by = 500,
}) async {
  final finger = await tester.startGesture(Offset(from, 300));
  for (var i = 0; i < 10; i++) {
    await finger.moveBy(Offset(by / 10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await tester.pumpAndSettle();
}

Future<void> _backGesture(
  WidgetTester tester,
  String method, [
  double? progress,
]) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(
      MethodCall(
        method,
        progress == null
            ? null
            : {
                'touchOffset': [5.0, 300.0],
                'progress': progress,
                'swipeEdge': 0,
              },
      ),
    ),
    (_) {},
  );
}

void main() {
  for (final MapEntry(key: name, value: push) in _families.entries) {
    testWidgets('iPhone: the edge swipe leaves a "$name" page', (tester) async {
      final context = await _pumpApp(tester);
      push(context, _still).ignore();
      await tester.pumpAndSettle();
      expect(find.text('second page'), findsOneWidget);

      await _swipe(tester, from: 4);
      expect(find.text('second page'), findsNothing);
      expect(find.text('first page'), findsOneWidget);
    }, variant: _iPhone);

    testWidgets('iPhone: a sideways drag inside a "$name" page stays in it', (
      tester,
    ) async {
      final context = await _pumpApp(tester, routed: const _Pager());
      push(context, const _Pager()).ignore();
      await tester.pumpAndSettle();

      await _swipe(tester, from: 700, by: -600);
      expect(find.text('card two'), findsOneWidget);
      // Back towards the first card: this is the direction that leaves.
      await _swipe(tester, from: 100, by: 600);
      expect(find.text('card one'), findsOneWidget);
      await _swipe(tester, from: 100, by: 600);
      expect(
        find.text('card one'),
        findsOneWidget,
        reason: 'only the edge goes back, even at the first card',
      );
    }, variant: _iPhone);

    testWidgets('Android: predictive back shows, cancels and commits on a '
        '"$name" page', (tester) async {
      final context = await _pumpApp(tester);
      push(context, _still).ignore();
      await tester.pumpAndSettle();

      await _backGesture(tester, 'startBackGesture', 0);
      await _backGesture(tester, 'updateBackGestureProgress', 0.6);
      await tester.pump();
      expect(
        find.text('first page'),
        findsOneWidget,
        reason: 'the page below shows while the finger is down',
      );
      await _backGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('second page'), findsOneWidget);
      expect(find.text('first page'), findsNothing);

      await _backGesture(tester, 'startBackGesture', 0);
      await _backGesture(tester, 'updateBackGestureProgress', 0.6);
      await tester.pump();
      await _backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('second page'), findsNothing);
      expect(find.text('first page'), findsOneWidget);
    }, variant: _android);
  }

  testWidgets(
    'iPhone: a swipe let go early puts the page back, with its state',
    (tester) async {
      final context = await _pumpApp(tester);
      pushWithVerticalTransition<void>(
        context,
        const Scaffold(body: Center(child: TextField())),
      ).ignore();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'kept');

      // Slow and short: released without a fling, near the edge.
      final finger = await tester.startGesture(const Offset(4, 100));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('first page'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('kept'), findsOneWidget);
      expect(find.text('first page'), findsNothing);
    },
    variant: _iPhone,
  );

  testWidgets(
    'a page that must ask first refuses the gesture',
    (tester) async {
      final context = await _pumpApp(tester);
      var asked = 0;
      pushWithVerticalTransition<void>(
        context,
        PopScope<Object?>(
          canPop: false,
          onPopInvokedWithResult: (_, _) => asked++,
          child: _still,
        ),
      ).ignore();
      await tester.pumpAndSettle();

      if (debugDefaultTargetPlatformOverrideIsAndroid(tester)) {
        await _backGesture(tester, 'startBackGesture', 0);
        await _backGesture(tester, 'commitBackGesture');
        await tester.pumpAndSettle();
        expect(
          asked,
          1,
          reason: 'the committed gesture asks, it does not leave',
        );
      } else {
        await _swipe(tester, from: 4);
      }
      expect(find.text('second page'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('Android: MaterialPageRoute pages follow predictive back too', (
    tester,
  ) async {
    final context = await _pumpApp(tester);
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => _still)).ignore();
    await tester.pumpAndSettle();
    await _backGesture(tester, 'startBackGesture', 0);
    await _backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    expect(find.text('first page'), findsOneWidget);
    await _backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('second page'), findsNothing);
  }, variant: _android);
}

bool debugDefaultTargetPlatformOverrideIsAndroid(WidgetTester tester) =>
    Theme.of(tester.element(find.text('second page'))).platform ==
    TargetPlatform.android;
