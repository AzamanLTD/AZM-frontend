// The page's own bar, on Marketplace and on Chat.
//
// On Marketplace the bottom bar shows three things: back in its own circle at
// the left (pointing left), the Marketplace pill in the middle, the cart in
// its own circle at the right. On Chat it is the mirror, because Chat lives at
// the left of the bar: people at the left, the pill, back at the right
// pointing right (owner, 25 Dec 2026).
//   * Choosing the tab turns the page's bar ON (shell wiring).
//   * ONE tap on back brings the whole bar and the launcher back; the page
//     stays. It is a presentation change, never a navigation.
//   * Going Home brings the launcher back too.
//   * Reduced motion lands every switch on the next frame; Reduce effects
//     makes the glass solid.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/nav_page_focus.dart';
import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

const _surface = Size(390, 844);

const _launcher = ValueKey('nav-launcher');
const _back = ValueKey('marketplace-nav-back');
const _pill = ValueKey('marketplace-nav-pill');
const _cart = ValueKey('nav-cart');
const _people = ValueKey('nav-people');
const _chatBack = ValueKey('chat-nav-back');
const _chatPill = ValueKey('chat-nav-pill');

class _NavHost extends StatefulWidget {
  const _NavHost({required this.initialIndex, this.onRetap, this.onLongPress});

  final int initialIndex;
  final VoidCallback? onRetap;
  final ValueChanged<int>? onLongPress;

  @override
  State<_NavHost> createState() => _NavHostState();
}

/// The shell's wiring in miniature: selecting a tab updates the index and
/// turns the page's bar on exactly as MainWrapper does.
class _NavHostState extends State<_NavHost> {
  late int index = widget.initialIndex;
  int homeTaps = 0;
  int carts = 0;
  int people = 0;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) => Scaffold(
        body: const SizedBox.shrink(),
        bottomNavigationBar: PremiumBottomNav(
          key: const ValueKey('nav-under-test'),
          selectedIndex: index,
          onItemSelected: (i) {
            ref.read(navPageFocusProvider.notifier).state = i != 0;
            if (i == 0) homeTaps++;
            setState(() => index = i);
          },
          onActiveTabRetap: () {
            if (index == 0) homeTaps++;
            widget.onRetap?.call();
          },
          onTabLongPress: widget.onLongPress,
          onCart: () => carts++,
          onPeople: () => people++,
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
  container.read(navPageFocusProvider.notifier).state = focused;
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

/// The launcher is really back: on screen at full opacity, and a tap reaches
/// it and is Home.
Future<void> _expectLauncherBack(WidgetTester tester) async {
  expect(find.byKey(_launcher), findsOneWidget);
  expect(_paintedOpacity(tester, find.byKey(_launcher)), 1.0);
  expect(find.byKey(_launcher).hitTestable(), findsOneWidget);
  final host = tester.state<_NavHostState>(find.byType(_NavHost));
  final before = host.homeTaps;
  await tester.tap(find.byKey(_launcher));
  await tester.pumpAndSettle();
  expect(host.homeTaps, before + 1, reason: 'the launcher takes the tap');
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
                  selectedIndex: 0,
                  onItemSelected: taps.add,
                  onWork: employee ? () => opened++ : null,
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
  testWidgets('at rest: Chat, the launcher and Marketplace in one bar', (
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
    await _expectLauncherBack(tester);
    // No Marketplace mode controls.
    for (final key in [_back, _pill, _cart, _chatBack, _chatPill, _people]) {
      expect(find.byKey(key), findsNothing);
    }
  });

  testWidgets('Marketplace: back, the pill and the cart; no search, no '
      'tabs, no launcher', (tester) async {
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

    expect(find.byKey(_cart).hitTestable(), findsOneWidget);
    expect(find.byKey(_people), findsNothing);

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
    expect(find.byKey(_launcher).hitTestable(), findsNothing);
  });

  testWidgets('Marketplace: the pill in the middle, back a circle of its own '
      'at the left and the cart one at the right', (tester) async {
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

    final cart = tester.getRect(find.byKey(_cart));
    expect(cart.size, back.size);
    expect(cart.left, greaterThan(pill.right));
    expect(cart.left - pill.right, closeTo(pill.left - back.right, .5));

    await tester.tap(find.byKey(_cart));
    expect(tester.state<_NavHostState>(find.byType(_NavHost)).carts, 1);
  });

  testWidgets('Chat is the mirror: people at the left, back at the right '
      'pointing right', (tester) async {
    final container = await _pumpNav(tester, selectedIndex: 1, focused: true);
    await tester.pumpAndSettle();

    final pill = tester.getRect(find.byKey(_chatPill));
    final back = tester.getRect(find.byKey(_chatBack));
    final people = tester.getRect(find.byKey(_people));
    expect(pill.center.dx, moreOrLessEquals(_surface.width / 2, epsilon: .5));
    expect(people.right, lessThan(pill.left));
    expect(back.left, greaterThan(pill.right));
    expect(people.size, back.size);
    expect(pill.left - people.right, closeTo(back.left - pill.right, .5));
    expect(
      find.descendant(
        of: find.byKey(_chatBack),
        matching: find.byIcon(HugeIconsStroke.arrowRight01),
      ),
      findsOneWidget,
    );
    expect(find.byKey(_cart), findsNothing);
    expect(find.byKey(_launcher).hitTestable(), findsNothing);

    await tester.tap(find.byKey(_people));
    expect(tester.state<_NavHostState>(find.byType(_NavHost)).people, 1);

    // Back brings the whole bar; Chat stays the page.
    await tester.tap(find.byKey(_chatBack));
    await tester.pumpAndSettle();
    expect(container.read(navPageFocusProvider), isFalse);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('nav-item-1')),
        matching: find.byIcon(HugeIconsSolid.message01),
      ),
      findsOneWidget,
    );
    await _expectLauncherBack(tester);
  });

  testWidgets('ONE tap on back brings the whole bar and the launcher back; '
      'Marketplace stays selected', (tester) async {
    final container = await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();

    expect(container.read(navPageFocusProvider), isFalse);
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    expect(find.bySemanticsLabel('Chat'), findsOneWidget);
    expect(find.bySemanticsLabel('Marketplace'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('nav-item-0')).hitTestable(),
      findsOneWidget,
    );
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
    // Regression: the launcher used to come back invisible and untappable.
    await _expectLauncherBack(tester);
  });

  testWidgets('leaving Marketplace for Home brings the launcher back too', (
    tester,
  ) async {
    await _pumpNav(tester, selectedIndex: 2, focused: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-item-0')));
    await tester.pumpAndSettle();
    await _expectLauncherBack(tester);

    // And a round trip through Marketplace again.
    await tester.tap(find.byKey(const ValueKey('nav-item-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(_back).hitTestable(), findsOneWidget);
    expect(find.byKey(_launcher).hitTestable(), findsNothing);
    await tester.tap(find.byKey(_back));
    await tester.pumpAndSettle();
    await _expectLauncherBack(tester);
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
    container.read(navPageFocusProvider.notifier).state = true;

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

  for (final index in [1, 2]) {
    testWidgets(
      'focus travels from the launcher toward tab $index and settles',
      (tester) async {
        final container = await _pumpNav(tester, selectedIndex: index);
        final centre = tester.getCenter(find.byKey(_launcher)).dx;
        final pill = find.byKey(index == 1 ? _chatPill : _pill);
        final target = tester
            .getCenter(find.byKey(ValueKey('nav-item-$index')))
            .dx;
        container.read(navPageFocusProvider.notifier).state = true;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        expect(
          tester.getCenter(find.byKey(_launcher)).dx,
          closeTo(tester.getCenter(pill).dx, 1),
        );
        expect(tester.getCenter(pill).dx, closeTo(target, 3));
        final offset = tester.getCenter(pill).dx - centre;
        expect(index == 1 ? -offset : offset, greaterThan(4));
        await tester.pumpAndSettle();
        expect(tester.getCenter(pill).dx, closeTo(centre, 1));
      },
    );
  }

  testWidgets(
    'fast taps reach visible tabs before the page controls take over',
    (tester) async {
      await _pumpNav(tester, selectedIndex: 0);
      final chat = find.byKey(const ValueKey('nav-item-1'));
      final market = find.byKey(const ValueKey('nav-item-2'));
      await tester.tap(market);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(_cart), findsOneWidget);
      expect(find.byKey(_cart).hitTestable(), findsNothing);
      expect(find.byKey(_launcher).hitTestable(), findsNothing);
      expect(chat.hitTestable(), findsOneWidget);
      await tester.tap(chat);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(find.byKey(_chatPill).hitTestable(), findsOneWidget);
      final host = tester.state<_NavHostState>(find.byType(_NavHost));
      expect(host.homeTaps, 0);
      expect(host.carts, 0);
      await tester.pumpAndSettle();
      expect(find.byKey(_chatBack).hitTestable(), findsOneWidget);
    },
  );

  testWidgets('a direct switch carries focus from Chat toward Marketplace', (
    tester,
  ) async {
    await _pumpNav(tester, selectedIndex: 1, focused: true);
    final centre = tester.getCenter(find.byKey(_chatPill)).dx;
    final host = tester.state<_NavHostState>(find.byType(_NavHost));
    tester
        .widget<PremiumBottomNav>(find.byType(PremiumBottomNav))
        .onItemSelected(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    expect(tester.getCenter(find.byKey(_pill)).dx, greaterThan(centre + 4));
    expect(host.homeTaps, 0);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byKey(_pill)).dx, closeTo(centre, 1));
  });

  testWidgets('returning mid-flight keeps the launcher on the current path', (
    tester,
  ) async {
    final container = await _pumpNav(tester, selectedIndex: 1);
    final centre = tester.getCenter(find.byKey(_launcher)).dx;
    final focus = container.read(navPageFocusProvider.notifier);
    focus.state = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final before = tester.getCenter(find.byKey(_chatPill)).dx;
    expect(before, lessThan(centre - 4));
    focus.state = false;
    await tester.pump();
    expect(tester.getCenter(find.byKey(_launcher)).dx, closeTo(before, 1));
    await tester.pump(const Duration(milliseconds: 110));
    final returning = tester.getCenter(find.byKey(_launcher)).dx;
    expect(returning, inInclusiveRange(before, centre));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byKey(_launcher)).dx, closeTo(centre, 1));
    expect(find.byKey(_chatPill), findsNothing);
  });

  testWidgets('reduced motion: both directions land on the next frame', (
    tester,
  ) async {
    final container = await _pumpNav(
      tester,
      selectedIndex: 2,
      reduceMotion: true,
    );
    container.read(navPageFocusProvider.notifier).state = true;
    await tester.pump();
    expect(find.byKey(_back).hitTestable(), findsOneWidget);
    expect(find.byKey(_launcher).hitTestable(), findsNothing);

    await tester.tap(find.byKey(_back));
    await tester.pump();
    await _expectLauncherBack(tester);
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
    // brand accent of the card the app is wearing — the default Night on a
    // fresh install — not the retired static gold `.accent`.
    final colors = ThemeProvider.getColors(
      AzamanTheme.light,
    ).withBrand(brandAccentFor(BalanceCardVariant.night, false));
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
