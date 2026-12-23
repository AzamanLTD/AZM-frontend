// =============================================================================
// AZAMAN — THE PUBLIC TOUR ACCEPTANCE SUITE
//
// The tour is a PUBLIC walk-through that runs before login. These tests pin
// the things that make it safe rather than decorative:
//
//   1. THE FLAG IS LOCAL AND SEPARATE. Finishing or SKIPPING writes only
//      `azaman_intro_seen`. There is no request to the backend at all, so a
//      Skip tap can never be mistaken for the authenticated setup being
//      complete (that lives on onboardingCompleted, which this screen cannot
//      reach: it has no API client and no auth dependency).
//   2. UNREADABLE MEANS UNSEEN — a store that throws shows the tour rather
//      than silently skipping it for every new install.
//   3. THE COPY IS TRUE. No unprovable absolutes, and money is described in
//      cedis, exact.
//   4. THE TOUR BEHAVES. Five pages, by button or by swipe; the last page says
//      "Get started" goes on into the conversation that creates the account
//      when sign-up is the conversation (flag on, or the demo build), and to
//      sign-in otherwise; Skip always goes to sign-in.
//   5. REDUCED MOTION IS STILL. Scenes are shown at rest, nothing is left
//      ticking, and a page change is a plain fade with no liquid turn.
//   6. IT FITS. No layout exception at the smallest phone or at large text,
//      48dp hit areas, and every scene and the page position are labelled.
// =============================================================================
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/intro/app_intro_screen.dart';
import 'package:azaman/screens/intro/intro_art.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/widgets/az_crate.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/sticker_sheet.dart';

/// A store whose reads/writes can be made to fail, so the failure rules are
/// pinned rather than assumed.
class _FakeIntroStore implements IntroStore {
  _FakeIntroStore({this.writeThrows = false});

  bool writeThrows;
  bool seen = false;
  int writes = 0;

  @override
  Future<bool> hasSeenIntro() async => seen;

  @override
  Future<bool> markSeen() async {
    writes++;
    if (writeThrows) throw StateError('read-only store');
    seen = true;
    return true;
  }
}

// Isolate the public tour's storage from the device benchmark's own writes.
class _TourTier extends AzTierController {
  @override
  AzTierState build() =>
      AzTierState(override: AzTierOverride.parse('full'), loaded: true);
}

Widget _app({IntroStore? store, bool conversation = false}) {
  final router = GoRouter(
    initialLocation: AzRoutes.intro,
    routes: [
      GoRoute(
        path: AzRoutes.intro,
        builder: (context, state) => AppIntroScreen(store: store),
      ),
      GoRoute(
        path: AzRoutes.login,
        builder: (context, state) =>
            const Scaffold(body: Text('LOGIN DESTINATION')),
      ),
      GoRoute(
        path: AzRoutes.welcome,
        builder: (context, state) =>
            const Scaffold(body: Text('WELCOME DESTINATION')),
      ),
    ],
  );
  // AppIntroScreen watches themeProvider for the saved appearance and card
  // variant, so the harness has to provide a scope like the real app does.
  return ProviderScope(
    overrides: [
      azTierControllerProvider.overrideWith(_TourTier.new),
      conversationSignUpProvider.overrideWithValue(conversation),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

Future<void> _pumpIntro(
  WidgetTester tester, {
  IntroStore? store,
  Size surface = const Size(390, 844),
  double textScale = 1.0,
  bool reduceMotion = false,
  bool settle = true,
  bool conversation = false,
}) async {
  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // Through the platform, so MaterialApp's own MediaQuery carries them.
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduceMotion);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(_app(store: store, conversation: conversation));
  if (settle) await tester.pumpAndSettle();
}

Future<void> _tapNext(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('intro-next')));
  await tester.pumpAndSettle();
}

/// The `t` the visible scene is painted at.
double _sceneT(WidgetTester tester, IntroArt art) {
  final view = tester.widget<IntroArtView>(
    find.byWidgetPredicate((w) => w is IntroArtView && w.art == art),
  );
  return view.t;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('the flag is local, and only local', () {
    test('1. a fresh install has not seen the intro', () async {
      expect(await const IntroStore().hasSeenIntro(), isFalse);
    });

    test('2. marking seen persists under the one documented key', () async {
      const store = IntroStore();
      expect(await store.markSeen(), isTrue);
      expect(await store.hasSeenIntro(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kIntroSeenPrefKey), isTrue);
      // Nothing else was written: the local flag is not a cache of server state.
      expect(prefs.getKeys().where((k) => k != kIntroSeenPrefKey), isEmpty);
    });

    test(
      '3. a corrupt stored value reports UNSEEN, never a silent skip',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          kIntroSeenPrefKey: 'yes-please',
        });
        expect(await const IntroStore().hasSeenIntro(), isFalse);

        SharedPreferences.setMockInitialValues(<String, Object>{
          kIntroSeenPrefKey: 1,
        });
        expect(await const IntroStore().hasSeenIntro(), isFalse);
      },
    );
  });

  group('the page flow', () {
    testWidgets('Next changes the social scene and its words together', (
      tester,
    ) async {
      await _pumpIntro(tester, store: _FakeIntroStore());
      expect(find.text('Ama'), findsOneWidget);
      expect(
        tester.widget<PersonalSticker>(find.byType(PersonalSticker)).path,
        'assets/stickers/packs/BoysClub-05.tgs',
      );
      expect(find.text('Kojo'), findsOneWidget);
      final next = find.byKey(const ValueKey('intro-next'));
      final origin = tester.getCenter(next);
      await _tapNext(tester);
      expect(find.text('Ama'), findsNothing);
      expect(find.byKey(const ValueKey('intro-art-pay')), findsOneWidget);
      expect(find.text('Keep the receipt in the chat.'), findsOneWidget);
      expect(tester.getCenter(next), origin);
    });

    testWidgets(
      '4. five pages, each with its own scene, walked by the button',
      (tester) async {
        await _pumpIntro(tester, store: _FakeIntroStore());

        expect(kIntroSlides, hasLength(5));
        expect(
          kIntroSlides.map((s) => s.art).toList(),
          IntroArt.values,
          reason: 'one scene per page, in the order of the brief',
        );

        for (var i = 0; i < kIntroSlides.length; i++) {
          expect(find.text(kIntroSlides[i].headline), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) => w is IntroArtView && w.art == kIntroSlides[i].art,
            ),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Page ${i + 1} of 5'), findsOneWidget);
          if (i < kIntroSlides.length - 1) {
            expect(find.text('Next'), findsOneWidget);
            await _tapNext(tester);
          }
        }
        // The last page's action is an explicit start, not another "Next".
        expect(find.text('Get started'), findsOneWidget);
        expect(find.text('Next'), findsNothing);
      },
    );

    testWidgets('5. the scene plays when its page arrives and comes to rest', (
      tester,
    ) async {
      await _pumpIntro(tester, store: _FakeIntroStore(), settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final early = _sceneT(tester, IntroArt.chat);
      expect(early, greaterThan(0));
      expect(early, lessThan(1));
      await tester.pumpAndSettle();
      expect(_sceneT(tester, IntroArt.chat), 1);
    });

    testWidgets(
      '6. a page turn is a liquid reveal with a band in our colours',
      (tester) async {
        await _pumpIntro(tester, store: _FakeIntroStore());
        await tester.tap(find.byKey(const ValueKey('intro-next')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const ValueKey('intro-liquid-band')), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('intro-liquid-band')), findsNothing);
        expect(find.text(kIntroSlides[1].headline), findsOneWidget);
      },
    );

    testWidgets('7. swipe left turns forward, right turns back, a nudge snaps '
        'back', (tester) async {
      await _pumpIntro(tester, store: _FakeIntroStore());
      final centre = tester.getCenter(find.byType(AppIntroScreen));
      // Swipe on the words, clear of the illustration.
      final start = Offset(centre.dx + 120, centre.dy + 200);

      await tester.dragFrom(start, const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.text(kIntroSlides[1].headline), findsOneWidget);

      await tester.dragFrom(start - const Offset(240, 0), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text(kIntroSlides[0].headline), findsOneWidget);

      // A short, slow drag does not turn the page.
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(-8, 0));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text(kIntroSlides[0].headline), findsOneWidget);

      // Swiping back from the first page goes nowhere.
      await tester.dragFrom(start - const Offset(240, 0), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text(kIntroSlides[0].headline), findsOneWidget);
    });

    testWidgets('8. the five verticals sit in the crate and flip past', (
      tester,
    ) async {
      await _pumpIntro(tester, store: _FakeIntroStore());
      await _tapNext(tester);
      await _tapNext(tester);
      expect(find.text('Eat, Shop, Stay, Ride, Fuel'), findsOneWidget);
      expect(find.byType(AzCrate<IntroVertical>), findsOneWidget);
      final crate = tester.widget<AzCrate<IntroVertical>>(
        find.byType(AzCrate<IntroVertical>),
      );
      expect(crate.items.map((v) => v.label).toList(), [
        'Eat',
        'Shop',
        'Stay',
        'Ride',
        'Fuel',
      ]);
      // The scene flipped through to the last one.
      expect(crate.controller!.focusedIndex, IntroVertical.values.length - 1);
    });
  });

  group('the hand-off to sign-up', () {
    testWidgets('9. Get started records the flag and goes on into the '
        'conversation when sign-up is the conversation', (tester) async {
      final store = _FakeIntroStore();
      await _pumpIntro(tester, store: store, conversation: true);

      for (var i = 0; i < kIntroSlides.length - 1; i++) {
        await _tapNext(tester);
      }
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      expect(store.seen, isTrue);
      expect(store.writes, 1);
      expect(find.text('WELCOME DESTINATION'), findsOneWidget);
    });

    testWidgets('9b. with the flag off Get started hands off to sign-in, as '
        'before', (tester) async {
      final store = _FakeIntroStore();
      await _pumpIntro(tester, store: store);

      for (var i = 0; i < kIntroSlides.length - 1; i++) {
        await _tapNext(tester);
      }
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      expect(store.writes, 1);
      expect(find.text('LOGIN DESTINATION'), findsOneWidget);
      expect(find.text('WELCOME DESTINATION'), findsNothing);
    });

    testWidgets('10. Skip records the flag, goes to sign-in, and is not a '
        'setup-complete claim', (tester) async {
      // The REAL store: the point is what actually lands in prefs.
      await _pumpIntro(tester, store: const IntroStore());
      await _tapNext(tester);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('LOGIN DESTINATION'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().toSet(), {kIntroSeenPrefKey});
      expect(
        prefs.getKeys().any((k) => k.toLowerCase().contains('onboarding')),
        isFalse,
        reason: 'skip must leave the authenticated setup untouched',
      );
    });

    testWidgets('11. a failed flag write still hands off to sign-in', (
      tester,
    ) async {
      final store = _FakeIntroStore(writeThrows: true);
      await _pumpIntro(tester, store: store);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      // An unwritable flag only means the tour shows again next launch; it
      // must not trap the person here.
      expect(tester.takeException(), isNull);
      expect(store.writes, 1);
      expect(find.text('LOGIN DESTINATION'), findsOneWidget);
    });
  });

  group('reduced motion', () {
    testWidgets('12. scenes rest, nothing ticks, and a turn is a plain fade', (
      tester,
    ) async {
      await _pumpIntro(
        tester,
        store: _FakeIntroStore(),
        reduceMotion: true,
        settle: false,
      );
      await tester.pump();
      // At rest from the first frame.
      expect(_sceneT(tester, IntroArt.chat), 1);
      // The saved theme loads asynchronously and Material's own buttons ease
      // to its colours (a framework transition of under 300ms). Past that,
      // nothing of the tour's is running: a playing scene would still be
      // ticking here, well inside its 1800ms.
      await tester.pump(const Duration(milliseconds: 300));
      expect(_sceneT(tester, IntroArt.chat), 1);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // Mid-change: no liquid band, the incoming page is not clipped, only
      // faded, and its scene is already at rest.
      expect(find.byKey(const ValueKey('intro-liquid-band')), findsNothing);
      expect(_sceneT(tester, IntroArt.pay), 1);
      await tester.pumpAndSettle();
      expect(find.text(kIntroSlides[1].headline), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);

      // The crate does not flip by itself either.
      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pumpAndSettle();
      final crate = tester.widget<AzCrate<IntroVertical>>(
        find.byType(AzCrate<IntroVertical>),
      );
      expect(crate.controller!.focusedIndex, 0);
      expect(tester.binding.transientCallbackCount, 0);

      // Swipe still turns the page.
      final centre = tester.getCenter(find.byType(AppIntroScreen));
      await tester.dragFrom(
        Offset(centre.dx + 120, centre.dy + 200),
        const Offset(-260, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text(kIntroSlides[3].headline), findsOneWidget);
      expect(_sceneT(tester, IntroArt.group), 1);
    });
  });

  group('the copy is honest', () {
    test('13. no unprovable absolutes and money is in cedis, exact', () {
      final corpus = kIntroSlides
          .expand((s) => [s.headline, s.body, s.artLabel])
          .join(' ')
          .toLowerCase();

      for (final banned in <String>[
        'bank-level',
        'bank grade',
        'guaranteed',
        '100% secure',
        'unhackable',
        'risk-free',
        'instant settlement',
      ]) {
        expect(
          corpus.contains(banned),
          isFalse,
          reason: 'unsupported claim in the intro: "$banned"',
        );
      }

      // Cedi first: the balance is in cedis and exact. USDC is not part of
      // the tour; if it ever is, it must be an approximate conversion.
      expect(corpus.contains('cedis'), isTrue);
      expect(corpus.contains('exact'), isTrue);
      if (corpus.contains('usdc')) {
        expect(corpus.contains('≈'), isTrue);
        expect(corpus.contains('conversion'), isTrue);
      }
      expect(corpus.contains('gh₵ 0'), isFalse);
    });

    testWidgets(
      '14. the example ticket only seals after the recipient checks',
      (tester) async {
        expect(ReceiptScene.confirmedAt, greaterThan(0.7));
        expect(ReceiptScene.confirmedAt, lessThan(1));
        for (final t in [.6, .83, .84, 1.0]) {
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                home: Scaffold(body: ReceiptScene(t: t)),
              ),
            ),
          );
          final ticket = tester.widget<ChatDocumentCard>(
            find.byType(ChatDocumentCard),
          );
          expect(ticket.fromMe, isTrue);
          expect(ticket.onOpen, isNull);
          expect(ticket.sealConfirmed, t >= ReceiptScene.confirmedAt);
          expect(
            ticket.status!.label,
            t >= ReceiptScene.confirmedAt ? 'Confirmed' : 'Waiting',
          );
        }
      },
    );
  });

  group('it fits real phones and assistive tech', () {
    testWidgets('15. no layout exception at 320dp or 1.6x text, every page', (
      tester,
    ) async {
      for (final surface in <Size>[
        const Size(320, 640),
        const Size(360, 780),
        const Size(430, 932),
      ]) {
        for (final scale in <double>[1.0, 1.3, 1.6]) {
          await _pumpIntro(
            tester,
            store: _FakeIntroStore(),
            surface: surface,
            textScale: scale,
          );
          for (var i = 0; i < kIntroSlides.length; i++) {
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'page ${i + 1} overflowed at ${surface.width}dp / ${scale}x',
            );
            if (i < kIntroSlides.length - 1) await _tapNext(tester);
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('16. 48dp hit areas and labelled scenes', (tester) async {
      await _pumpIntro(tester, store: _FakeIntroStore());
      for (final key in const ['intro-skip', 'intro-next']) {
        final size = tester.getSize(find.byKey(ValueKey(key)));
        expect(size.height, greaterThanOrEqualTo(48), reason: key);
        expect(size.width, greaterThanOrEqualTo(48), reason: key);
      }
      for (var i = 0; i < kIntroSlides.length; i++) {
        expect(find.bySemanticsLabel(kIntroSlides[i].artLabel), findsOneWidget);
        if (i < kIntroSlides.length - 1) await _tapNext(tester);
      }
    });
  });
}
