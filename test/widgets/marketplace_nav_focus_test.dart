// Marketplace nav mode.
//
// In the Marketplace tab the bottom nav shows exactly two things: the
// Marketplace item in its own glass pill in the bottom middle, and to its
// left a back button in its own separate circle. There is no search in the
// band (the marketplace screen has its own at the top).
//   * Entering the Marketplace tab turns the mode ON (shell wiring).
//   * The + control exits the composition horizontally.
//   * ONE tap on back brings the full nav row AND the + launcher back —
//     Marketplace stays selected; it is a presentation change, never a
//     navigation.
//   * Leaving Marketplace for another tab also brings the + back.
//   * Reduced motion lands every switch on the next frame; Reduce effects
//     makes the band's glass solid.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/marketplace_nav_focus.dart';
import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

const _surface = Size(390, 844);

const _plus = ValueKey('plus-stand-in');
const _back = ValueKey('marketplace-nav-back');
const _pill = ValueKey('marketplace-nav-pill');

class _NavHost extends StatefulWidget {
  const _NavHost({required this.initialIndex, this.onRetap, this.onLongPress});

  final int initialIndex;
  final VoidCallback? onRetap;
  final ValueChanged<int>? onLongPress;

  @override
  State<_NavHost> createState() => _NavHostState();
}

/// The shell's wiring in miniature: selecting a tab updates the index and
/// sets the Marketplace mode flag exactly as MainWrapper does.
class _NavHostState extends State<_NavHost> {
  late int index = widget.initialIndex;
  int plusTaps = 0;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) => Scaffold(
        body: const SizedBox.shrink(),
        bottomNavigationBar: PremiumBottomNav(
          key: const ValueKey('nav-under-test'),
          selectedIndex: index,
          onItemSelected: (i) {
            ref.read(marketplaceNavFocusProvider.notifier).state = i == 2;
            setState(() => index = i);
          },
          onActiveTabRetap: widget.onRetap,
          onTabLongPress: widget.onLongPress,
          // A tappable stand-in for the + launcher trigger.
          trailing: GestureDetector(
            key: _plus,
            behavior: HitTestBehavior.opaque,
            onTap: () => plusTaps++,
            child: const SizedBox(width: 54, height: 54),
          ),
        ),
      ),
    );
  }
}

Future<ProviderContainer> _pumpNav(
  WidgetTester tester, {
  required int selectedIndex,
  bool focused = false,
  bool reduceMotion = false,
  bool reduceEffects = false,
  VoidCallback? onRetap,
  ValueChanged<int>? onLongPress,
}) async {
  tester.view.physicalSize = _surface;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      reduceEffectsProvider.overrideWith(
        () => _FixedReduceEffects(reduceEffects),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(marketplaceNavFocusProvider.notifier).state = focused;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: MediaQuery(
          data: MediaQueryData(size: _surface, disableAnimations: reduceMotion),
          child: _NavHost(
            initialIndex: selectedIndex,
            onRetap: onRetap,
            onLongPress: onLongPress,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

class _FixedReduceEffects extends ReduceEffectsNotifier {
  _FixedReduceEffects(this.value);
  final bool value;
  @override
  bool build() => value;
}

/// The product of every Opacity above [finder]: what actually reaches the
/// screen. 0 = invisible.
double _paintedOpacity(WidgetTester tester, Finder finder) {
  var opacity = 1.0;
  for (final o in tester.widgetList<Opacity>(
    find.ancestor(of: finder, matching: find.byType(Opacity)),
  )) {
    opacity *= o.opacity;
  }
  return opacity;
}

/// The + is really back: on screen at full opacity, and a tap reaches it.
Future<void> _expectPlusBack(WidgetTester tester) async {
  expect(find.byKey(_plus), findsOneWidget);
  expect(_paintedOpacity(tester, find.byKey(_plus)), 1.0);
  expect(find.byKey(_plus).hitTestable(), findsOneWidget);
  final host = tester.state<_NavHostState>(find.byType(_NavHost));
  final before = host.plusTaps;
  await tester.tap(find.byKey(_plus));
  await tester.pump();
  expect(host.plusTaps, before + 1, reason: 'the + launcher takes the tap');
}

void main() {
  testWidgets('Home stays centered across roles and Work opens independently', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    var opened = 0;
    final taps = <int>[];
    for (final width in [320.0, 360.0, 390.0]) {
      tester.view.physicalSize = Size(width, 640);
      for (final employee in [false, true]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                bottomNavigationBar: PremiumBottomNav(
                  centeredHome: true,
                  selectedIndex: 0,
                  onItemSelected: taps.add,
                  onWork: employee ? () => opened++ : null,
                  trailing: const SizedBox.square(dimension: 54),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final work = find.byKey(const ValueKey('nav-work'));
        expect(work, employee ? findsOneWidget : findsNothing);
        expect(
          tester.getCenter(find.byKey(const ValueKey('nav-item-0'))).dx,
          closeTo(width / 2, .1),
        );
        if (employee) await tester.tap(work);
        await tester.tap(find.byKey(const ValueKey('nav-item-1')));
        expect(tester.takeException(), isNull);
      }
    }
    expect(opened, 3);
    expect(taps, List.filled(6, 1));
  });
  testWidgets('normal state: three tabs + the + beside the pill', (
    tester,
  ) async {
    await _pumpNav(tester, selectedIndex: 0);
    // UX-CORRECTION §4 — icon-only resting nav: no text labels.
    expect(find.text('Home'), findsNothing);
    expect(find.text('Chat'), findsNothing);
    expect(find.text('Marketplace'), findsNothing);
    // The three tab identities live on Semantics.
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    expect(find.bySemanticsLabel('Chat'), findsOneWidget);
    expect(find.bySemanticsLabel('Marketplace'), findsOneWidget);
    await _expectPlusBack(tester);
    // No Marketplace mode controls.
    expect(find.byKey(_back), findsNothing);
    expect(find.byKey(_pill), findsNothing);
  });

  testWidgets('Marketplace mode: just a back circle and the Marketplace pill, '
      'no search, no tabs, no +', (tester) async {
    await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();

    expect(find.byKey(_back).hitTestable(), findsOneWidget);
    expect(find.byKey(_pill).hitTestable(), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(_pill),
        matching: find.text('Marketplace'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(_pill),
        matching: find.byIcon(HugeIconsSolid.store01),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(_back),
        matching: find.byIcon(HugeIconsStroke.arrowLeft01),
      ),
      findsOneWidget,
    );

    // The search left the band.
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('marketplace-nav-search')), findsNothing);

    // The full row is neither painted, tappable nor announced.
    expect(find.bySemanticsLabel('Home'), findsNothing);
    expect(find.bySemanticsLabel('Chat'), findsNothing);
    expect(
      find.byKey(const ValueKey('nav-item-0')).hitTestable(),
      findsNothing,
    );
    expect(find.byKey(_plus).hitTestable(), findsNothing);
  });

  testWidgets('Marketplace mode geometry: pill in the bottom middle, the back '
      'circle a separate circle to its left', (tester) async {
    await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();

    final pill = tester.getRect(find.byKey(_pill));
    final back = tester.getRect(find.byKey(_back));

    expect(
      pill.center.dx,
      moreOrLessEquals(_surface.width / 2, epsilon: 0.5),
      reason: 'the Marketplace pill sits in the bottom middle',
    );
    expect(back.width, back.height, reason: 'the back button is a circle');
    expect(back.height, pill.height, reason: 'one band height');
    expect(back.center.dy, moreOrLessEquals(pill.center.dy, epsilon: 0.5));
    expect(back.right, lessThan(pill.left), reason: 'detached from the pill');
    expect(pill.left - back.right, lessThanOrEqualTo(16), reason: 'but close');
    expect(pill.width, greaterThan(back.width * 2));
  });

  testWidgets('ONE tap on back brings the full row AND the + launcher back; '
      'Marketplace stays selected', (tester) async {
    final container = await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();

    expect(container.read(marketplaceNavFocusProvider), isFalse);
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    expect(find.bySemanticsLabel('Chat'), findsOneWidget);
    expect(find.bySemanticsLabel('Marketplace'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('nav-item-0')).hitTestable(),
      findsOneWidget,
    );
    // Regression: the + used to come back invisible and untappable.
    await _expectPlusBack(tester);
    // Marketplace is still the selected tab (its solid icon is the one in
    // the row).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('nav-item-2')),
        matching: find.byIcon(HugeIconsSolid.store01),
      ),
      findsOneWidget,
    );
    expect(find.byKey(_back).hitTestable(), findsNothing);
    expect(find.byKey(_pill).hitTestable(), findsNothing);
  });

  testWidgets('leaving Marketplace for Home brings the + back too', (
    tester,
  ) async {
    await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-item-0')));
    await tester.pumpAndSettle();
    await _expectPlusBack(tester);

    // And a round trip through Marketplace again.
    await tester.tap(find.byKey(const ValueKey('nav-item-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(_back).hitTestable(), findsOneWidget);
    expect(find.byKey(_plus).hitTestable(), findsNothing);
    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();
    await _expectPlusBack(tester);
  });

  testWidgets('the Marketplace pill is the active tab: tap = retap, '
      'long-press = vertical launcher', (tester) async {
    var retaps = 0;
    final longPresses = <int>[];
    await _pumpNav(
      tester,
      selectedIndex: 2,
      focused: true,
      onRetap: () => retaps++,
      onLongPress: longPresses.add,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_pill));
    await tester.pump();
    expect(retaps, 1);

    await tester.longPress(find.byKey(_pill));
    await tester.pumpAndSettle();
    expect(longPresses, [2]);
  });

  testWidgets('the switch is a short cross-fade inside the band slot', (
    tester,
  ) async {
    final container = await _pumpNav(tester, selectedIndex: 2);
    final bandBefore = tester.getRect(
      find.byKey(const ValueKey('nav-under-test')),
    );
    container.read(marketplaceNavFocusProvider.notifier).state = true;

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Mid-switch both presentations are in the band.
    expect(find.byKey(const ValueKey('nav-band-normal')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-band-focused')), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byKey(_back).hitTestable(), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('nav-under-test'))),
      bandBefore,
      reason: 'the band keeps its slot: nothing above it jumps',
    );
  });

  testWidgets('reduced motion: both directions land on the next frame', (
    tester,
  ) async {
    final container = await _pumpNav(
      tester,
      selectedIndex: 2,
      reduceMotion: true,
    );
    container.read(marketplaceNavFocusProvider.notifier).state = true;
    await tester.pump();
    expect(find.byKey(_back).hitTestable(), findsOneWidget);
    expect(find.byKey(_plus).hitTestable(), findsNothing);

    await tester.tap(find.byKey(_back));
    await tester.pump();
    await _expectPlusBack(tester);
    expect(find.byKey(_back), findsNothing);
  });

  testWidgets('Reduce effects: the back circle and the pill are solid glass '
      '(no blur)', (tester) async {
    await _pumpNav(
      tester,
      selectedIndex: 2,
      focused: true,
      reduceEffects: true,
    );
    await tester.pumpAndSettle();
    for (final key in [_back, _pill]) {
      expect(
        find.descendant(
          of: find.byKey(key),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
    }
  });

  testWidgets('without Reduce effects the back circle and the pill are glass', (
    tester,
  ) async {
    await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();
    for (final key in [_back, _pill]) {
      expect(
        find.descendant(
          of: find.byKey(key),
          matching: find.byType(BackdropFilter),
        ),
        findsWidgets,
      );
    }
  });

  testWidgets('selected state is color-only — no glow backdrop widget', (
    tester,
  ) async {
    await _pumpNav(tester, selectedIndex: 1);
    // CORRECTION G: the selected tab communicates by accent COLOR, not by
    // a glow/translucent backdrop blob behind it.
    //
    // THE ACCENT IS THE APPLIED CARD IDENTITY (P2), so the reference is the
    // brand accent of the card the app is wearing — the default Compass on a
    // fresh install — not the retired static gold `.accent`.
    final colors = ThemeProvider.getColors(
      AzamanTheme.light,
    ).withBrand(brandAccentFor(BalanceCardVariant.compass, false));
    final selectedIcon = tester.widget<Icon>(
      find.byIcon(HugeIconsSolid.message01).first,
    );
    expect(
      selectedIcon.color,
      colors.accent,
      reason: 'selection identity is the accent color',
    );

    // The LiquidTabBackdrop glow is GONE from the nav band (by signature
    // widget name — the class itself no longer exists in the tree).
    final nav = find.byKey(const ValueKey('nav-under-test'));
    final types = tester
        .widgetList(
          find.descendant(
            of: nav,
            matching: find.byWidgetPredicate((w) => true),
          ),
        )
        .map((w) => w.runtimeType.toString())
        .toSet();
    expect(types.contains('LiquidTabBackdrop'), isFalse);
  });
}
