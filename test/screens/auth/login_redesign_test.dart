// =============================================================================
// P4 LOGIN — PROVIDER FIRST, EMAIL AS A DELIBERATE SECOND ROUTE
//
// The owner's redesign: the page shows branding, a heading, Continue with
// Apple, Continue with Google, and one quiet secondary route into the email
// form. The form lives on its own step with its own back affordance.
//
// These tests pin:
//   1. ORDER — Apple above Google above the email route, top to bottom.
//   2. NO FORM UP FRONT — no email/password field on the landing page.
//   3. THE SECOND ROUTE — "Continue with email" reaches the form, and the form
//      has a back affordance that returns to the provider page.
//   4. NO GRADIENT — the page paints no gradient (a flat surface), and the
//      provider buttons carry their own fixed brand surfaces rather than the
//      app accent. This is the guard against a themed tint leaking in.
//   5. NO FABRICATED SUCCESS — the provider buttons are wired to the real SSO
//      service, and a cancelled sheet leaves no error on screen.
//   6. THE ARTWORK — the real three-tier mark, the serif heading and the
//      swipeable card deck on an opaque page in light and dark.
//   7. MOTION — Full travels, Lite only fades, Still (and reduced motion)
//      shows the finished page on the first frame and swaps steps in place.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/auth/login_screen.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/visual/az_tier.dart';

Future<void> _pumpLogin(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Size size = const Size(390, 844),
  double textScale = 1,
  bool reducedMotion = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: Consumer(
        builder: (context, ref, _) {
          final colors = ref.watch(themeProvider).colors;
          return MaterialApp(
            theme: ThemeData.light().copyWith(
              visualDensity: VisualDensity.compact,
            ),
            home: const LoginScreen(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reducedMotion,
                textScaler: TextScaler.linear(textScale),
              ),
              child: ColoredBox(
                color: colors.background,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          );
        },
      ),
    ),
  );
  if (settle) await tester.pump(const Duration(milliseconds: 700));
}

/// Pins the visual tier, so the test does not depend on the benchmark.
Override _tier(AzTier tier) => azTierControllerProvider.overrideWith(
  () => _FixedTier(AzTierOverride.parse(tier.name)),
);

class _FixedTier extends AzTierController {
  _FixedTier(this.value);
  final AzTierOverride value;

  @override
  AzTierState build() => AzTierState(override: value, loaded: true);
}

Finder _inLogin(Type type) =>
    find.descendant(of: find.byType(LoginScreen), matching: find.byType(type));

WelcomePrintPainter _print(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byKey(const Key('welcome-deck')),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((paint) => paint.painter)
    .whereType<WelcomePrintPainter>()
    .single;

/// Top-to-bottom centre of a keyed widget, in global coordinates.
double _centerY(WidgetTester tester, Key key) =>
    tester.getCenter(find.byKey(key)).dy;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AzSensory.reduceMotionOverrideIsSet = false;
    AzSensory.reduceMotionOverride = false;
  });

  testWidgets('lands on the provider choice: Apple, Google, then email', (
    tester,
  ) async {
    await _pumpLogin(tester);

    expect(find.text('Welcome to Azaman.'), findsOneWidget);
    expect(find.byKey(const Key('login-continue-apple')), findsOneWidget);
    expect(find.byKey(const Key('login-continue-google')), findsOneWidget);
    expect(find.byKey(const Key('login-continue-email')), findsOneWidget);

    // Apple is the primary (top) action, Google next, email clearly last.
    expect(
      _centerY(tester, const Key('login-continue-apple')),
      lessThan(_centerY(tester, const Key('login-continue-google'))),
    );
    expect(
      _centerY(tester, const Key('login-continue-google')),
      lessThan(_centerY(tester, const Key('login-continue-email'))),
    );

    // Labels are the owner's exact copy.
    expect(find.text('Continue with Apple'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with email'), findsOneWidget);
  });

  testWidgets('the landing page carries no email or password form', (
    tester,
  ) async {
    await _pumpLogin(tester);
    expect(find.byKey(const Key('login-email-field')), findsNothing);
    expect(find.byKey(const Key('login-password-field')), findsNothing);
    expect(find.byKey(const Key('login-email-submit')), findsNothing);
  });

  testWidgets('"Continue with email" opens the form, which can go back', (
    tester,
  ) async {
    await _pumpLogin(tester);

    await tester.tap(find.byKey(const Key('login-continue-email')));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(find.text('Sign in with email'), findsOneWidget);
    expect(find.byKey(const Key('login-email-field')), findsOneWidget);
    expect(find.byKey(const Key('login-password-field')), findsOneWidget);
    expect(find.byKey(const Key('login-email-submit')), findsOneWidget);
    // The provider buttons are not competing with the form on this step.
    expect(find.byKey(const Key('login-continue-apple')), findsNothing);

    // Back returns to the provider choice — the form is never a dead end.
    await tester.tap(find.byKey(const Key('login-email-back')));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('login-continue-apple')), findsOneWidget);
    expect(find.byKey(const Key('login-email-field')), findsNothing);
  });

  testWidgets('the page paints no gradient and the provider buttons ignore '
      'the app accent', (tester) async {
    await _pumpLogin(tester);

    // No gradient anywhere on the page — the login surface is flat.
    expect(
      find.byWidgetPredicate((w) {
        if (w is! DecoratedBox) return false;
        final d = w.decoration;
        return d is BoxDecoration && d.gradient != null;
      }),
      findsNothing,
      reason: 'the login gradient was removed in P4',
    );
    expect(
      find.byWidgetPredicate((w) {
        if (w is! Container) return false;
        final d = w.decoration;
        return d is BoxDecoration && d.gradient != null;
      }),
      findsNothing,
    );

    final colors = ThemeProvider.getColors(AzamanTheme.light);
    // Apple is ink, Google is pale: fixed brand surfaces, so a themed
    // accent can never tint a provider's mark.
    final apple = tester.widget<OutlinedButton>(
      find.descendant(
        of: find.byKey(const Key('login-continue-apple')),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(apple.style?.backgroundColor?.resolve({}), LoginPalette.ink);
    final google = tester.widget<OutlinedButton>(
      find.descendant(
        of: find.byKey(const Key('login-continue-google')),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(google.style?.backgroundColor?.resolve({}), LoginPalette.pale);

    // And the email route is deliberately NOT accent-coloured. The key sits on
    // the TextButton.icon itself (no wrapper), so it is read directly.
    final email = tester.widget<TextButton>(
      find.byKey(const Key('login-continue-email')),
    );
    final fg = email.style?.foregroundColor?.resolve({});
    expect(
      fg,
      isNot(colors.accent),
      reason: 'the secondary route must not read as a third provider',
    );
  });

  testWidgets('the provider buttons are wired to the real SSO service', (
    tester,
  ) async {
    // A gateway that cancels: proves the button reached the service and that a
    // dismissal leaves the page clean (no error, no stuck spinner).
    final svc = SsoService(
      gateway: _CancellingGateway(),
      hydrateSession: (ref, user) async => throw StateError('never reached'),
    );
    await _pumpLogin(
      tester,
      overrides: [ssoServiceProvider.overrideWithValue(svc)],
    );

    await tester.tap(find.byKey(const Key('login-continue-google')));
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(find.textContaining('failed'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Welcome to Azaman.'), findsOneWidget);
  });

  testWidgets(
    'an influencer code is saved, not claimed, and goes with the sign-in',
    (tester) async {
      final svc = _RecordingSsoService();
      await _pumpLogin(
        tester,
        overrides: [ssoServiceProvider.overrideWithValue(svc)],
      );

      await tester.tap(find.text('Have an influencer code? Tap here'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.enterText(find.byType(TextField).first, 'KOFI10');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pump();

      // Nothing claims the code counted: it is saved for the sign-in.
      expect(find.textContaining('applied'), findsNothing);
      expect(find.textContaining('Code KOFI10 saved'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.text('Influencer code KOFI10 · change'), findsOneWidget);

      await tester.tap(find.byKey(const Key('login-continue-google')));
      await tester.pump();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(svc.lastCode, 'KOFI10');
    },
  );

  for (final theme in [AzamanTheme.light, AzamanTheme.dark]) {
    testWidgets('${theme.name}: real mark, serif heading, fixed pills and a '
        'printed deck on an opaque page', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'azaman_theme': theme.index,
      });
      await _pumpLogin(tester);
      await tester.pumpAndSettle();
      final colors = ProviderScope.containerOf(
        tester.element(find.byType(LoginScreen)),
      ).read(themeProvider).colors;
      expect(colors.isDark, theme == AzamanTheme.dark);

      final mark = tester.widget<StaticAzamanMark>(
        find.byKey(const Key('login-brand-mark')),
      );
      expect(mark.color, const Color(0xffd9fbff));

      final heading = tester.widget<Text>(find.text('Welcome to Azaman.'));
      expect(heading.style?.fontFamily, 'DMSerifDisplay');
      expect(heading.textAlign, TextAlign.center);

      for (final (key, fill) in [
        ('login-continue-apple', LoginPalette.ink),
        ('login-continue-google', LoginPalette.pale),
      ]) {
        final pill = tester.widget<OutlinedButton>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(OutlinedButton),
          ),
        );
        expect(pill.style?.backgroundColor?.resolve({}), fill);
        expect(pill.style?.shape?.resolve({}), isA<StadiumBorder>());
      }

      // Opaque, so the app backdrop's gradients never show through.
      final page = tester.widget<Scaffold>(_inLogin(Scaffold));
      expect(
        page.backgroundColor,
        colors.isDark
            ? Color.lerp(const Color(0xff090c14), const Color(0xff47c6ff), .16)
            : const Color(0xffd9fbff),
      );
      expect(page.backgroundColor?.a, 1);
      expect(_print(tester).ink, const Color(0xff47c6ff));
      expect(find.text('NIGHT'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byKey(const Key('welcome-deck'))).dy,
        lessThan(tester.getTopLeft(find.text('Welcome to Azaman.')).dy),
      );
    });
  }

  testWidgets('every route is a labelled button with a 48 dp target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pumpLogin(tester);
    for (final label in [
      'Continue with Apple',
      'Continue with Google',
      'Continue with email',
      'Create an account',
    ]) {
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets(
    'Swipe changes the artwork and ground together without moving sign-in',
    (tester) async {
      await _pumpLogin(tester, overrides: [_tier(AzTier.full)]);
      await tester.pumpAndSettle();
      final apple = find.byKey(const Key('login-continue-apple'));
      final anchor = tester.getCenter(apple);
      await tester.drag(
        find.byKey(const Key('login-brand-mark')),
        const Offset(-135, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_print(tester).travel, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('RISO'), findsOneWidget);
      expect(
        tester.widget<Scaffold>(_inLogin(Scaffold)).backgroundColor,
        const Color(0xfff6f1e7),
      );
      expect(tester.getCenter(apple), anchor);
      await tester.tap(find.byTooltip('Previous card'));
      await tester.pumpAndSettle();
      expect(find.text('NIGHT'), findsOneWidget);
    },
  );
  testWidgets('Full rises into place', (tester) async {
    await _pumpLogin(tester, overrides: [_tier(AzTier.full)], settle: false);
    expect(_inLogin(SlideTransition), findsOneWidget);
    expect(_print(tester).travel, 1);
    await tester.pumpAndSettle();
    expect(_print(tester).travel, 0);
  });

  testWidgets('Lite fades without travel', (tester) async {
    await _pumpLogin(tester, overrides: [_tier(AzTier.lite)], settle: false);
    expect(_inLogin(FadeTransition), findsOneWidget);
    expect(_inLogin(SlideTransition), findsNothing);
    expect(_print(tester).travel, 0);
  });

  for (final reducedMotion in [false, true]) {
    testWidgets(
      reducedMotion
          ? 'reduced motion is Still, even over an explicit Full'
          : 'Still shows the finished page at once',
      (tester) async {
        await _pumpLogin(
          tester,
          overrides: [_tier(reducedMotion ? AzTier.full : AzTier.still)],
          reducedMotion: reducedMotion,
          settle: false,
        );
        expect(_inLogin(FadeTransition), findsNothing);
        expect(_inLogin(SlideTransition), findsNothing);
        expect(_print(tester).travel, 0);

        // The step swaps on the very next frame.
        await tester.tap(find.byKey(const Key('login-continue-email')));
        await tester.pump();
        expect(find.byKey(const Key('login-email-field')), findsOneWidget);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('login-email-back')));
        await tester.pump();
        expect(find.byKey(const Key('login-continue-apple')), findsOneWidget);
      },
    );
  }

  testWidgets('a small phone with double-size text scrolls, never overflows', (
    tester,
  ) async {
    await _pumpLogin(tester, size: const Size(320, 568), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('login-create-account')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('login-continue-email')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-continue-email')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-email-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the deck gives its room back while the keyboard is up', (
    tester,
  ) async {
    await _pumpLogin(tester);
    expect(find.byKey(const Key('welcome-deck')), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(find.byKey(const Key('welcome-deck')), findsNothing);
  });
}

/// Records the referral code a sign-in carried, then cancels.
class _RecordingSsoService extends SsoService {
  _RecordingSsoService() : super(gateway: _CancellingGateway());
  String? lastCode;

  @override
  Future<SsoResult> signInWithGoogle(WidgetRef ref, {String? referredByCode}) {
    lastCode = referredByCode;
    throw const SsoCancelledException(SsoProvider.google);
  }
}

class _CancellingGateway implements SsoGateway {
  @override
  Future<String> acquireGoogleIdToken() async =>
      throw const SsoCancelledException(SsoProvider.google);

  @override
  Future<String> acquireAppleIdToken() async =>
      throw const SsoCancelledException(SsoProvider.apple);
}
