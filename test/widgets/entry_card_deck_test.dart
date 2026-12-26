// THE DECK ON THE PAGES BEFORE HOME.
//
// What must hold: it is on every one of those pages; it moves by itself only
// in Full (and a little in Lite); it has no timer while somebody types, while
// something covers it, while it is scrolled away or in the background; a finger
// nudges it; and a keyboard or a small phone makes it smaller, never absent,
// with the field still in view.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/auth/login_screen.dart';
import 'package:azaman/screens/auth/phone_verification_screen.dart';
import 'package:azaman/screens/auth/reset_password_screen.dart';
import 'package:azaman/screens/auth/reset_pin_screen.dart';
import 'package:azaman/screens/auth/signup_screen.dart';
import 'package:azaman/screens/intro/app_intro_screen.dart';
import 'package:azaman/screens/onboarding_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';
import 'package:azaman/widgets/home/welcome_card_flight.dart';

import '../support/secure_storage_stub.dart';

class _FixedTier extends AzTierController {
  _FixedTier(this.value);
  final AzTierOverride value;

  @override
  AzTierState build() => AzTierState(override: value, loaded: true);
}

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  AzTier tier = AzTier.full,
  bool reducedMotion = false,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(
          ApiClient(
            client: MockClient(
              (request) async =>
                  request.url.path.endsWith('/password-reset/options')
                  ? http.Response('{"email":true,"text":true}', 200)
                  : http.Response('{}', 404),
            ),
          ),
        ),
        azTierControllerProvider.overrideWith(
          () => _FixedTier(AzTierOverride.parse(tier.name)),
        ),
      ],
      child: MaterialApp(
        home: page,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reducedMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

final _deck = find.byType(EntryCardDeck);

EntryCardDeckState _state(WidgetTester tester) =>
    tester.state<EntryCardDeckState>(_deck);

/// Waits long enough for the deck to move by itself once in any tier.
Future<bool> _movesByItself(WidgetTester tester) async {
  for (var waited = 0; waited < 100; waited++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (_state(tester).isMoving) return true;
  }
  return false;
}

const _page = Scaffold(body: Column(children: [EntryCardDeck(), TextField()]));

void main() {
  setUpAll(stubSecureStorage);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AzSensory.reduceMotionOverrideIsSet = false;
    AzSensory.reduceMotionOverride = false;
  });

  final pages = <String, Widget>{
    'welcome': const LoginScreen(),
    'sign up': const SignUpScreen(),
    'new password': const ResetPasswordScreen(),
    'new PIN': const ResetPinScreen(),
    'setup': const OnboardingScreen(),
    'phone number': const PhoneVerificationScreen(),
    'tour': const AppIntroScreen(),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('the deck is at the top of the $name page', (tester) async {
      await _pump(tester, page);
      expect(_deck, findsOneWidget);
      final box = tester.getRect(_deck);
      expect(box.top, inInclusiveRange(0, 160));
      expect(box.height, greaterThanOrEqualTo(40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the $name page fits a small phone with large text', (
      tester,
    ) async {
      await _pump(tester, page, size: const Size(320, 568), textScale: 2);
      expect(_deck, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('alive', () {
    testWidgets('Full nudges itself every few seconds and comes to rest', (
      tester,
    ) async {
      await _pump(tester, _page);
      expect(_state(tester).isWaiting, isTrue);
      for (var i = 0; i < 6; i++) {
        expect(await _movesByItself(tester), isTrue);
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
    });

    testWidgets('Lite makes one small move now and then', (tester) async {
      await _pump(tester, _page, tier: AzTier.lite);
      expect(await _movesByItself(tester), isTrue);
    });

    for (final reduced in [false, true]) {
      testWidgets(
        reduced ? 'reduced motion holds Full still' : 'Still never moves',
        (tester) async {
          await _pump(
            tester,
            _page,
            tier: reduced ? AzTier.full : AzTier.still,
            reducedMotion: reduced,
          );
          expect(_state(tester).isWaiting, isFalse);
          await tester.tap(_deck);
          await tester.pump();
          expect(_state(tester).isMoving, isFalse);
          expect(await _movesByItself(tester), isFalse);
        },
      );
    }

    testWidgets('a finger nudges it', (tester) async {
      await _pump(tester, _page);
      await tester.tap(_deck);
      await tester.pump(const Duration(milliseconds: 50));
      expect(_state(tester).isMoving, isTrue);
      await tester.pumpAndSettle();
      expect(_state(tester).isWaiting, isTrue);
    });
  });

  group('at rest, with no timer', () {
    testWidgets('while somebody types, and alive again after', (tester) async {
      await _pump(tester, _page);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(_state(tester).isWaiting, isFalse);
      expect(await _movesByItself(tester), isFalse);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      expect(_state(tester).isWaiting, isTrue);
    });

    testWidgets('while another page or a sheet covers it', (tester) async {
      await _pump(tester, _page);
      final context = tester.element(_deck);
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 80),
      );
      await tester.pumpAndSettle();
      expect(_state(tester).isWaiting, isFalse);
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(_state(tester).isWaiting, isTrue);

      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      final hidden = tester.state<EntryCardDeckState>(
        find.byType(EntryCardDeck, skipOffstage: false),
      );
      expect(hidden.isWaiting, isFalse);
    });

    testWidgets('while the app is in the background', (tester) async {
      await _pump(tester, _page);
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(_state(tester).isWaiting, isFalse);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(_state(tester).isWaiting, isTrue);
    });

    testWidgets('while it is scrolled away', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await _pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: const Column(
              children: [EntryCardDeck(), SizedBox(height: 3000)],
            ),
          ),
        ),
      );
      scroll.jumpTo(1500);
      await tester.pump();
      expect(await _movesByItself(tester), isFalse);
      expect(_state(tester).isWaiting, isFalse);
      scroll.jumpTo(0);
      await tester.pump();
      expect(_state(tester).isWaiting, isTrue);
    });

    testWidgets('and nothing is left running when the page closes', (
      tester,
    ) async {
      await _pump(tester, _page);
      await tester.pumpWidget(const SizedBox());
      // The test framework fails this test if a timer is still pending.
    });
  });

  group('the room it takes', () {
    test('smaller on small phones and with the keyboard, never gone', () {
      double at(double free, {bool keyboard = false}) =>
          EntryCardDeck.heightFor(
            EntryDeckRoom.page,
            free: free,
            keyboard: keyboard,
          );
      expect(at(520), lessThan(at(844)));
      expect(at(500, keyboard: true), lessThan(at(844)));
      expect(at(200, keyboard: true), EntryCardDeck.keyboardLeast);
    });

    for (final (name, page) in [
      ('phone number', const PhoneVerificationScreen() as Widget),
      ('new password', const ResetPasswordScreen()),
      ('referral code', const LoginScreen()),
    ]) {
      testWidgets('$name: the field stays in view above the keyboard on a '
          'small phone', (tester) async {
        await _pump(tester, page, size: const Size(320, 568));
        if (page is LoginScreen) {
          final link = find.byKey(const Key('login-referral'));
          await tester.ensureVisible(link);
          await tester.tap(link);
          await tester.pumpAndSettle();
        }
        final before = tester.getSize(_deck).height;
        final field = find.byType(TextField).first;
        await tester.showKeyboard(field);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        final box = tester.getRect(field);
        expect(box.top, greaterThanOrEqualTo(0));
        expect(box.bottom, lessThanOrEqualTo(568 - 260));
        // Smaller, and still there, whole, above the field.
        final deck = tester.getRect(_deck);
        expect(deck.height, lessThan(before));
        expect(deck.height, greaterThanOrEqualTo(EntryCardDeck.keyboardLeast));
        expect(deck.top, greaterThanOrEqualTo(0));
        expect(deck.bottom, lessThanOrEqualTo(box.top));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the picked card', () {
    testWidgets('a swipe picks the next one, kept only when asked', (
      tester,
    ) async {
      await _pump(tester, _page);
      final container = ProviderScope.containerOf(tester.element(_deck));
      await tester.drag(_deck, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(container.read(entryCardProvider), BalanceCardVariant.riso);
      expect(
        container.read(themeProvider).cardVariant,
        BalanceCardVariant.night,
      );
      final ref = tester.element(_deck) as WidgetRef;
      expect(await keepEntryCard(ref), isTrue);
      expect(
        container.read(themeProvider).cardVariant,
        BalanceCardVariant.riso,
      );
      expect(container.read(entryCardProvider), isNull);
    });

    final mark = find.byKey(const Key('login-brand-mark'));

    testWidgets('goes with the finger, and back when let go of too soon', (
      tester,
    ) async {
      await _pump(tester, _page);
      final container = ProviderScope.containerOf(tester.element(_deck));
      final rest = tester.getCenter(mark).dx;
      final finger = await tester.startGesture(tester.getCenter(_deck));
      await finger.moveBy(const Offset(-20, 0));
      final from = tester.getCenter(mark).dx;
      await finger.moveBy(const Offset(-26, 0));
      await tester.pump(const Duration(milliseconds: 600));
      // Point for point on the screen, whatever size the deck is drawn at.
      expect(tester.getCenter(mark).dx, closeTo(rest - 26, 1.5));
      expect(from, closeTo(rest, 6));
      await finger.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(mark).dx, closeTo(rest, .5));
      expect(container.read(entryCardProvider), isNull);
    });

    testWidgets('a quick flick throws it off, and the next one is in its '
        'place', (tester) async {
      await _pump(tester, _page);
      final container = ProviderScope.containerOf(tester.element(_deck));
      final rest = tester.getCenter(mark);
      final finger = await tester.startGesture(tester.getCenter(_deck));
      for (var ms = 8; ms <= 40; ms += 8) {
        await finger.moveBy(
          const Offset(-8, 0),
          timeStamp: Duration(milliseconds: ms),
        );
      }
      await finger.up(timeStamp: const Duration(milliseconds: 42));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(container.read(entryCardProvider), isNotNull);
      final prints = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is WelcomePrintPainter,
      );
      expect(prints, findsNWidgets(2));
      await tester.pumpAndSettle();
      expect(prints, findsOneWidget);
      expect((tester.getCenter(mark) - rest).distance, lessThan(.5));
    });

    testWidgets('in Still a swipe changes it and nothing travels', (
      tester,
    ) async {
      await _pump(tester, _page, tier: AzTier.still);
      final container = ProviderScope.containerOf(tester.element(_deck));
      final rest = tester.getCenter(mark);
      final finger = await tester.startGesture(tester.getCenter(_deck));
      await finger.moveBy(const Offset(-30, 0));
      await finger.moveBy(const Offset(-60, 0));
      await tester.pump();
      expect(tester.getCenter(mark), rest);
      await finger.up();
      await tester.pump();
      expect(container.read(entryCardProvider), isNotNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a page about something else does not change it', (
      tester,
    ) async {
      await _pump(
        tester,
        const Scaffold(
          body: Column(children: [EntryCardDeck(choosing: false)]),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(_deck));
      await tester.drag(_deck, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(container.read(entryCardProvider), isNull);
    });

    for (final tier in AzTier.values) {
      testWidgets('flies home only in Full: ${tier.name}', (tester) async {
        await _pump(tester, _page, tier: tier);
        _state(tester).sendHome();
        await tester.pump();
        expect(
          WelcomeCardFlight.claim(),
          tier == AzTier.full ? isNotNull : isNull,
        );
        await tester.pump(WelcomeCardFlight.patience);
        await tester.pumpAndSettle();
      });
    }
  });
}
