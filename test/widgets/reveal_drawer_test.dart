// The reveal drawer: the page slides aside, on top, to show a drawer that
// lives underneath it. Opening, closing, the edge swipe, the layered look,
// system back, and closing from inside.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/widgets/settings/az_reveal_drawer.dart';
import 'package:azaman/widgets/settings/drawer_portrait.dart';

const _size = Size(390, 844);

class _FixedReduceEffects extends ReduceEffectsNotifier {
  _FixedReduceEffects(this.value);
  final bool value;
  @override
  bool build() => value;
}

/// A page with state, so a remount would show.
class _Page extends StatefulWidget {
  const _Page();
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('the page')));
}

Widget _host(
  AzRevealDrawerController c, {
  Widget? drawer,
  bool reduceEffects = false,
  MediaQueryData? media,
}) => ProviderScope(
  overrides: [
    reduceEffectsProvider.overrideWith(
      () => _FixedReduceEffects(reduceEffects),
    ),
  ],
  child: MaterialApp(
    home: MediaQuery(
      data: media ?? const MediaQueryData(size: _size),
      child: AzRevealDrawer(
        controller: c,
        drawer:
            drawer ?? const Material(child: Center(child: Text('the drawer'))),
        child: const _Page(),
      ),
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  AzRevealDrawerController c, {
  Widget? drawer,
  bool reduceEffects = false,
  MediaQueryData? media,
}) async {
  tester.view.physicalSize = _size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _host(c, drawer: drawer, reduceEffects: reduceEffects, media: media),
  );
  await tester.pump();
}

/// A drag the way a finger makes it on a device: small moves with a frame
/// between each one (the old edge strip was removed by the first frame of
/// travel, which a single synthetic drag never showed).
Future<void> _fingerDrag(
  WidgetTester tester,
  Offset from,
  double dx, {
  int steps = 20,
  Duration frame = const Duration(milliseconds: 16),
}) async {
  final g = await tester.startGesture(from, kind: PointerDeviceKind.touch);
  for (var i = 0; i < steps; i++) {
    await g.moveBy(Offset(dx / steps, 0), timeStamp: frame * (i + 1));
    await tester.pump(frame);
  }
  await g.up(timeStamp: frame * (steps + 10));
}

double _drawerWidth() => _size.width * 0.84; // < 360 at 390 wide

/// The page's right edge: it travels with the drawer boundary (the page
/// settles back around it, so its left edge moves further).
double _pageRight(WidgetTester tester) =>
    tester.getRect(find.byType(_Page)).right;

BorderRadius _pageRadius(WidgetTester tester) =>
    tester
            .widget<ClipRRect>(
              find.byKey(const ValueKey('reveal-drawer-page-clip')),
            )
            .borderRadius
        as BorderRadius;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'one portrait crosses the shell, lands in Settings and reverses',
    (tester) async {
      final controller = AzRevealDrawerController();
      tester.view.physicalSize = _size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: AzRevealDrawer(
              controller: controller,
              transferPortrait: true,
              drawer: const Padding(
                padding: EdgeInsets.only(top: 80, left: 18),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: DrawerPortrait(
                    destination: true,
                    child: SizedBox.square(dimension: 52),
                  ),
                ),
              ),
              child: const Align(
                alignment: Alignment.topRight,
                child: DrawerPortrait(child: SizedBox.square(dimension: 44)),
              ),
            ),
          ),
        ),
      );
      final flight = find.byKey(const ValueKey('settings-profile-flight'));
      final scope = tester.widget<DrawerPortraitScope>(
        find.byType(DrawerPortraitScope),
      );
      double opacity(GlobalKey key) => (key.currentWidget as Opacity).opacity;
      expect(opacity(scope.anchors.home), 1);
      controller.open();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(flight, findsOneWidget);
      expect(opacity(scope.anchors.home), 0);
      expect(opacity(scope.anchors.drawer), 0);
      final moving = find.descendant(
        of: flight,
        matching: find.byType(SizedBox),
      );
      final center = tester.getCenter(moving);
      expect(center.dx, inExclusiveRange(100, 368));
      expect(center.dy, inExclusiveRange(22, 120));
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
      expect(opacity(scope.anchors.drawer), 1);
      expect(opacity(scope.anchors.home), 0);
      controller.close();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(flight, findsOneWidget);
      await tester.pumpAndSettle();
      expect(opacity(scope.anchors.home), 1);
      expect(flight, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('closed: the drawer is not built into the hit/semantics tree', (
    tester,
  ) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    expect(c.isOpen, isFalse);
    expect(find.text('the drawer'), findsNothing); // offstage
    expect(find.text('the page'), findsOneWidget);
    expect(_pageRadius(tester), BorderRadius.zero);
  });

  testWidgets('the controller opens it and the page slides left by the '
      'drawer width', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    final before = tester.getCenter(find.text('the page'));
    c.open();
    await tester.pumpAndSettle();
    expect(c.isOpen, isTrue);
    expect(find.text('the drawer'), findsOneWidget);
    final after = tester.getCenter(find.text('the page'));
    expect(
      before.dx - after.dx,
      greaterThan(250),
      reason: 'the page travelled left',
    );
  });

  // ── The edge swipe ─────────────────────────────────────────────────────

  testWidgets('a finger drag from the far right edge, past the threshold, '
      'opens FULLY (frames between moves, as on a device)', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    await _fingerDrag(
      tester,
      Offset(_size.width - 4, _size.height / 2),
      -_drawerWidth() * 0.5,
      steps: 24,
    );
    await tester.pumpAndSettle();
    expect(c.isOpen, isTrue);
    expect(
      _pageRight(tester),
      moreOrLessEquals(_size.width - _drawerWidth(), epsilon: 1),
      reason: 'fully open, not stuck part way',
    );
  });

  testWidgets('the page follows the finger during an edge drag', (
    tester,
  ) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    final g = await tester.startGesture(
      Offset(_size.width - 4, _size.height / 2),
    );
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // 120px of finger travel, less the touch slop the recognizer consumed.
    expect(_pageRight(tester), lessThan(_size.width - 80));
    expect(
      find.byKey(const ValueKey('reveal-drawer-edge')),
      findsOneWidget,
      reason: 'the strip that owns the drag stays mounted until it ends',
    );
    await g.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reveal-drawer-edge')), findsNothing);
  });

  testWidgets('a short edge drag snaps back closed', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    await _fingerDrag(
      tester,
      Offset(_size.width - 4, _size.height / 2),
      -_drawerWidth() * 0.2,
      steps: 30,
      frame: const Duration(milliseconds: 40), // slow: no fling
    );
    await tester.pumpAndSettle();
    expect(c.isOpen, isFalse);
    expect(_pageRight(tester), _size.width);
    expect(find.text('the drawer'), findsNothing);
    expect(find.byKey(const ValueKey('reveal-drawer-edge')), findsOneWidget);
  });

  testWidgets('a short, fast edge fling opens fully', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    await tester.flingFrom(
      Offset(_size.width - 4, _size.height / 2),
      const Offset(-70, 0),
      1200,
    );
    await tester.pumpAndSettle();
    expect(c.isOpen, isTrue);
    expect(
      _pageRight(tester),
      moreOrLessEquals(_size.width - _drawerWidth(), epsilon: 1),
    );
  });

  testWidgets('the edge strip starts past the system gesture inset (Android '
      'back-gesture zone)', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(
      tester,
      c,
      media: const MediaQueryData(
        size: _size,
        systemGestureInsets: EdgeInsets.only(left: 24, right: 24),
      ),
    );
    final strip = tester.getRect(
      find.byKey(const ValueKey('reveal-drawer-edge')),
    );
    expect(strip.width, 44);
    // A swipe that starts just inside the OS zone still reaches the strip.
    await _fingerDrag(
      tester,
      Offset(_size.width - 34, _size.height / 2),
      -_drawerWidth() * 0.6,
    );
    await tester.pumpAndSettle();
    expect(c.isOpen, isTrue);
  });

  testWidgets('dragging the page back: short snaps open again, past the '
      'threshold closes', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    c.open();
    await tester.pumpAndSettle();

    await _fingerDrag(
      tester,
      const Offset(30, 400),
      _drawerWidth() * 0.2,
      steps: 30,
      frame: const Duration(milliseconds: 40),
    );
    await tester.pumpAndSettle();
    expect(c.isOpen, isTrue);

    await _fingerDrag(tester, const Offset(30, 400), _drawerWidth() * 0.6);
    await tester.pumpAndSettle();
    expect(c.isOpen, isFalse);
    expect(_pageRight(tester), _size.width);
  });

  testWidgets('opening never re-mounts the page underneath it', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    final state = tester.state(find.byType(_Page));
    c.open();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    c.close();
    await tester.pumpAndSettle();
    expect(identical(tester.state(find.byType(_Page)), state), isTrue);
  });

  // ── The layered look ───────────────────────────────────────────────────

  testWidgets('the page sits ON TOP of the drawer: rounded corners, settled '
      'back, casting a shadow onto it', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    c.open();
    await tester.pumpAndSettle();

    expect(_pageRadius(tester), BorderRadius.circular(kRevealPageRadius));
    expect(kRevealPageRadius, inInclusiveRange(28, 32));

    final pageRect = tester.getRect(find.byType(_Page));
    expect(
      pageRect.height,
      moreOrLessEquals(_size.height * (1 - kRevealPageSettle), epsilon: 1),
      reason: 'settled back',
    );
    expect(
      pageRect.right,
      moreOrLessEquals(_size.width - _drawerWidth(), epsilon: 1),
      reason: 'its right edge stays on the drawer boundary',
    );

    final shadowBox = tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.byKey(const ValueKey('reveal-drawer-page-clip')),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((b) => b.decoration as BoxDecoration)
        .firstWhere((d) => (d.boxShadow ?? const []).isNotEmpty);
    expect(
      shadowBox.boxShadow!.every((s) => s.offset.dx > 0),
      isTrue,
      reason: 'the shadow falls onto the drawer, to the right',
    );

    // Paint order: the page is above the drawer.
    final stackChildren = tester
        .widget<Stack>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('reveal-drawer-page')),
                matching: find.byType(Stack),
              )
              .first,
        )
        .children;
    final drawerSlot = stackChildren.indexWhere((w) => w is Positioned);
    final pageSlot = stackChildren.indexWhere((w) => w is Transform);
    expect(pageSlot, greaterThan(drawerSlot));
  });

  testWidgets('half open: the corners are half rounded (they follow the '
      'drag)', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    final g = await tester.startGesture(
      Offset(_size.width - 4, _size.height / 2),
    );
    await g.moveBy(const Offset(-18, 0)); // the slop
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await g.moveBy(Offset(-_drawerWidth() / 20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final r = _pageRadius(tester).topLeft.x;
    expect(r, greaterThan(kRevealPageRadius * 0.3));
    expect(r, lessThan(kRevealPageRadius * 0.7));
    await g.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Reduce effects: rounded and dimmed, but no blurred shadow and '
      'no scale', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c, reduceEffects: true);
    c.open();
    await tester.pumpAndSettle();
    expect(_pageRadius(tester), BorderRadius.circular(kRevealPageRadius));
    expect(tester.getSize(find.byType(_Page)).height, _size.height);
    final shadows = tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.byKey(const ValueKey('reveal-drawer-page-clip')),
            matching: find.byType(DecoratedBox),
          ),
        )
        .expand((b) => (b.decoration as BoxDecoration).boxShadow ?? const []);
    expect(shadows, isEmpty);
  });

  // ── Closing and the rest of the contract ───────────────────────────────

  testWidgets('system back closes the drawer instead of leaving the app', (
    tester,
  ) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    c.open();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.isOpen, isFalse);
    expect(find.text('the page'), findsOneWidget);
  });

  testWidgets('a row inside the drawer closes it through the scope, never by '
      'popping a route', (tester) async {
    final c = AzRevealDrawerController();
    var navigated = false;
    await _pump(
      tester,
      c,
      drawer: _RowThatNavigates(onNavigate: () => navigated = true),
    );
    c.open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(navigated, isTrue);
    expect(c.isOpen, isFalse);
    expect(
      find.text('the page'),
      findsOneWidget,
      reason: 'the shell route is still there',
    );
  });

  testWidgets('tapping the slid-away page closes the drawer', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(tester, c);
    c.open();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 400));
    await tester.pumpAndSettle();
    expect(c.isOpen, isFalse);
  });

  testWidgets('reduced motion snaps open and closed', (tester) async {
    final c = AzRevealDrawerController();
    await _pump(
      tester,
      c,
      media: const MediaQueryData(size: _size, disableAnimations: true),
    );
    c.open();
    await tester.pump();
    expect(c.isOpen, isTrue);
    expect(_pageRadius(tester), BorderRadius.circular(kRevealPageRadius));
    c.close();
    await tester.pump();
    expect(c.isOpen, isFalse);
  });
}

/// A drawer row that closes through the scope, then reports it navigated.
class _RowThatNavigates extends StatelessWidget {
  const _RowThatNavigates({required this.onNavigate});
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) => Material(
    child: Center(
      child: TextButton(
        onPressed: () {
          AzRevealDrawerScope.maybeOf(context)!.close();
          onNavigate();
        },
        child: const Text('go'),
      ),
    ),
  );
}
