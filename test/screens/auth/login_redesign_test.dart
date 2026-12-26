// =============================================================================
// Welcome offers Apple and Google, with demo access and an optional referral.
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
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/welcome_card_flight.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/auth/login_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/legal_links.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';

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

/// The server says how far setup got. Sign-in asks before it leaves the page.
Override _setup({required bool completed}) {
  FlutterSecureStorage.setMockInitialValues({});
  return apiClientProvider.overrideWithValue(
    ApiClient(
      client: MockClient(
        (request) async => request.url.path == '/api/users/onboarding'
            ? http.Response('{"data":{"completed":$completed}}', 200)
            : http.Response('{}', 404),
      ),
    ),
  );
}

Override _setupDone() => _setup(completed: true);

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

/// The print of the card in front. A card on its way out is drawn after it.
WelcomePrintPainter _print(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byKey(const Key('welcome-deck')),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((paint) => paint.painter)
    .whereType<WelcomePrintPainter>()
    .first;

/// Top-to-bottom centre of a keyed widget, in global coordinates.
double _centerY(WidgetTester tester, Key key) =>
    tester.getCenter(find.byKey(key)).dy;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AzSensory.reduceMotionOverrideIsSet = false;
    AzSensory.reduceMotionOverride = false;
  });

  testWidgets(
    'lands on the provider choice: Apple, Google, then demo and referral',
    (tester) async {
      await _pumpLogin(tester);

      expect(find.text('Welcome to Azaman.'), findsOneWidget);
      expect(find.byKey(const Key('login-continue-apple')), findsOneWidget);
      expect(find.byKey(const Key('login-continue-google')), findsOneWidget);
      expect(find.text('Try Demo (No Account Needed)'), findsOneWidget);
      expect(
        _centerY(tester, const Key('login-continue-apple')),
        lessThan(_centerY(tester, const Key('login-continue-google'))),
      );
      expect(
        _centerY(tester, const Key('login-continue-google')),
        lessThan(_centerY(tester, const Key('login-referral'))),
      );

      // Labels are the owner's exact copy.
      expect(find.text('Continue with Apple'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with email'), findsNothing);
      expect(find.text('Create an account'), findsNothing);
    },
  );

  testWidgets('the landing page carries no email or password form', (
    tester,
  ) async {
    await _pumpLogin(tester);
    expect(find.byKey(const Key('login-email-field')), findsNothing);
    expect(find.byKey(const Key('login-password-field')), findsNothing);
    expect(find.byKey(const Key('login-email-submit')), findsNothing);
  });

  testWidgets('The referral step returns to the same provider page', (
    tester,
  ) async {
    await _pumpLogin(tester);
    await tester.tap(find.byKey(const Key('login-referral')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Back to sign in'), findsOneWidget);
    expect(find.byKey(const Key('login-continue-apple')), findsNothing);
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-continue-apple')), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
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

    final referral = tester.widget<TextButton>(
      find.byKey(const Key('login-referral')),
    );
    final fg = referral.style?.foregroundColor?.resolve({});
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
    'a referral code is saved, not claimed, and goes with the sign-in',
    (tester) async {
      final svc = _RecordingSsoService();
      await _pumpLogin(
        tester,
        overrides: [ssoServiceProvider.overrideWithValue(svc)],
      );

      await tester.tap(find.text('Have a referral code?'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await tester.enterText(find.byType(TextField).first, 'KOFI10');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pump();

      // Nothing claims the code counted: it is saved for the sign-in.
      expect(find.textContaining('applied'), findsNothing);
      expect(find.textContaining('Code KOFI10 saved'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.text('Referral code KOFI10 · change'), findsOneWidget);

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
      'Try Demo (No Account Needed)',
      'Have a referral code?',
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
        await tester.tap(find.byKey(const Key('login-referral')));
        await tester.pump();
        expect(find.byType(TextField), findsOneWidget);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Back to sign in'));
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
    await tester.ensureVisible(find.text('Try Demo (No Account Needed)'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('login-referral')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-referral')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final reducedMotion in [false, true]) {
    testWidgets('signing in sends the card to Home only with full motion '
        '(reduced: $reducedMotion)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const LoginScreen()),
          GoRoute(path: AzRoutes.shell, builder: (_, __) => const Text('Home')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ssoServiceProvider.overrideWithValue(_SuccessService()),
            _setupDone(),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login-continue-google')));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final flight = WelcomeCardFlight.claim();
      expect(flight, reducedMotion ? isNull : isNotNull);
      await tester.pump(WelcomeCardFlight.patience);
      await tester.pumpAndSettle();
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('tone labels keep arrows and sign-in fixed at $scale scale', (
      tester,
    ) async {
      await _pumpLogin(tester, size: const Size(320, 720), textScale: scale);
      await tester.pumpAndSettle();
      final prev = find.byTooltip('Previous card');
      final next = find.byTooltip('Next card');
      final apple = find.byKey(const Key('login-continue-apple'));
      final controls = [prev, next, apple];
      final initial = controls.map(tester.getRect).toList();
      for (final name in ['RISO', 'HALFTONE\nSEA', 'HALFTONE\nTIDE', 'NIGHT']) {
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
        expect(controls.map(tester.getRect).toList(), initial);
        expect(find.byKey(const Key('login-create-account')), findsNothing);
        expect(find.byKey(const Key('login-continue-email')), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await tester.tap(prev);
      await tester.pumpAndSettle();
      expect(find.text('HALFTONE\nTIDE'), findsOneWidget);
      expect(controls.map(tester.getRect).toList(), initial);
    });
  }

  for (final provider in ['google', 'apple', 'cancel']) {
    testWidgets(
      'Welcome restores and commits only an accepted card ($provider)',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          kBalanceCardVariantPrefKey: BalanceCardVariant.riso.storageValue,
        });
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, __) => const LoginScreen()),
            GoRoute(
              path: AzRoutes.shell,
              builder: (_, __) => Consumer(
                builder: (_, ref, __) =>
                    Text(ref.watch(themeProvider).cardVariant.name),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ssoServiceProvider.overrideWithValue(
                provider == 'cancel'
                    ? _RecordingSsoService()
                    : _SuccessService(),
              ),
              _setupDone(),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('RISO'), findsOneWidget);
        await tester.tap(find.byTooltip('Next card'));
        await tester.pumpAndSettle();
        expect(find.text('HALFTONE\nSEA'), findsOneWidget);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(kBalanceCardVariantPrefKey),
          BalanceCardVariant.riso.storageValue,
        );
        await tester.tap(
          find.byKey(
            Key(
              provider == 'apple'
                  ? 'login-continue-apple'
                  : 'login-continue-google',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          prefs.getString(kBalanceCardVariantPrefKey),
          (provider == 'cancel'
                  ? BalanceCardVariant.riso
                  : BalanceCardVariant.cyan)
              .storageValue,
        );
        expect(
          find.text(provider == 'cancel' ? 'HALFTONE\nSEA' : 'cyan'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'an existing account can confirm ownership without adding an email entry point',
    (tester) async {
      final service = _ProofService();
      await _pumpLogin(
        tester,
        overrides: [ssoServiceProvider.overrideWithValue(service)],
      );
      await tester.tap(find.byKey(const Key('login-continue-google')));
      await tester.pumpAndSettle();
      expect(find.text('You already have an Azaman account'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('connect-submit')));
      await tester.pumpAndSettle();
      expect(service.received, isNull);
      expect(find.text('Enter your Azaman password.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('connect-password')),
        'local test',
      );
      await tester.enterText(
        find.byKey(const ValueKey('connect-code')),
        '123456',
      );
      await tester.tap(find.byKey(const ValueKey('connect-submit')));
      await tester.pumpAndSettle();
      expect(service.received, ('local test', '123456'));
      expect(find.byKey(const ValueKey('connect-account-sheet')), findsNothing);
    },
  );

  testWidgets('a backup code answers the authenticator question', (
    tester,
  ) async {
    final service = _ProofService();
    await _pumpLogin(
      tester,
      overrides: [ssoServiceProvider.overrideWithValue(service)],
    );
    await tester.tap(find.byKey(const Key('login-continue-google')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('connect-password')),
      'local test',
    );
    await tester.ensureVisible(find.text('Use one of your backup codes'));
    await tester.tap(find.text('Use one of your backup codes'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('connect-backup-code')),
      'K7M2Q-9XR',
    );
    await tester.tap(find.byKey(const ValueKey('connect-submit')));
    await tester.pumpAndSettle();
    expect(service.received, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('connect-backup-code')),
      'K7M2Q-9XR4T',
    );
    await tester.tap(find.byKey(const ValueKey('connect-submit')));
    await tester.pumpAndSettle();
    expect(service.received, ('local test', 'K7M2Q-9XR4T'));
  });

  testWidgets('a wrong password is answered in place, and can be corrected', (
    tester,
  ) async {
    final service = _WrongOnceService();
    await _pumpLogin(
      tester,
      overrides: [ssoServiceProvider.overrideWithValue(service)],
    );
    await tester.tap(find.byKey(const Key('login-continue-google')));
    await tester.pumpAndSettle();
    expect(find.textContaining('person@example.com'), findsOneWidget);
    final password = find.byKey(const ValueKey('connect-password'));
    await tester.enterText(password, 'not it');
    await tester.tap(find.byKey(const ValueKey('connect-submit')));
    await tester.pumpAndSettle();
    expect(find.text('That password is not right.'), findsOneWidget);
    expect(password, findsOneWidget, reason: 'the sheet stays open');

    await tester.enterText(password, 'local test');
    await tester.tap(find.byKey(const ValueKey('connect-submit')));
    await tester.pumpAndSettle();
    expect(service.tried, ['not it', 'local test']);
    expect(password, findsNothing);
  });

  testWidgets('a forgotten password opens the reset page, not a sign-in', (
    tester,
  ) async {
    final service = _ProofService();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const LoginScreen()),
        GoRoute(
          path: AzRoutes.resetPassword,
          builder: (_, __) => const Text('Reset'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ssoServiceProvider.overrideWithValue(service)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-continue-google')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot your password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset'), findsOneWidget);
    expect(service.received, isNull);
  });

  for (final (completed, label) in [(false, 'Setup'), (true, 'Home')]) {
    testWidgets('sign-in with setup completed=$completed opens $label', (
      tester,
    ) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const LoginScreen()),
          GoRoute(path: AzRoutes.shell, builder: (_, __) => const Text('Home')),
          GoRoute(
            path: AzRoutes.onboarding,
            builder: (_, __) => const Text('Setup'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ssoServiceProvider.overrideWithValue(_SuccessService()),
            _setup(completed: completed),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login-continue-google')));
      await tester.pump();
      await tester.pump(WelcomeCardFlight.patience);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      WelcomeCardFlight.claim();
    });
  }

  testWidgets('the terms and the privacy policy open from the page', (
    tester,
  ) async {
    final opened = <String>[];
    LegalLinks.openOverride = (uri) async {
      opened.add('$uri');
      return opened.length == 1;
    };
    addTearDown(() => LegalLinks.openOverride = null);
    await _pumpLogin(tester);
    for (final key in ['legal-privacy', 'legal-terms']) {
      final link = find.byKey(Key(key));
      await tester.ensureVisible(link);
      expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
      await tester.tap(link);
      await tester.pump();
    }
    expect(opened, [
      'https://azaman.tech/privacy',
      'https://azaman.tech/terms',
    ]);
    // The second one could not open: the person gets the address.
    expect(find.textContaining('azaman.tech/terms'), findsOneWidget);
  });

  testWidgets('the deck gets smaller while the keyboard is up, never away', (
    tester,
  ) async {
    await _pumpLogin(tester);
    await tester.tap(find.byKey(const Key('login-referral')));
    await tester.pumpAndSettle();
    final deck = find.byKey(const Key('welcome-deck'));
    final before = tester.getSize(deck).height;
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getSize(deck).height, lessThan(before));
    expect(
      tester.getSize(deck).height,
      greaterThanOrEqualTo(EntryCardDeck.keyboardLeast),
    );
    expect(tester.getRect(deck).top, greaterThanOrEqualTo(0));
    expect(
      tester.getRect(find.byType(TextField)).bottom,
      lessThanOrEqualTo(844 - 300),
    );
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

class _SuccessService extends SsoService {
  Future<SsoResult> _success() async => SsoResult(
    user: User(
      id: '1',
      username: 'a',
      email: 'a@example.com',
      token: 'test',
      role: 'USER',
    ),
    isNewUser: true,
    message: 'Signed in',
  );
  @override
  Future<SsoResult> signInWithGoogle(WidgetRef ref, {String? referredByCode}) =>
      _success();
  @override
  Future<SsoResult> signInWithApple(WidgetRef ref, {String? referredByCode}) =>
      _success();
}

class _WrongOnceService extends SsoService {
  final List<String> tried = [];
  @override
  Future<SsoResult> signInWithGoogle(
    WidgetRef ref, {
    String? referredByCode,
  }) async {
    throw SsoProofRequired(
      email: 'person@example.com',
      password: true,
      authenticator: false,
      resume: (password, code) async {
        tried.add(password);
        if (tried.length == 1) {
          throw const SsoException('That password is not right.');
        }
        throw const SsoCancelledException(SsoProvider.google);
      },
    );
  }
}

class _ProofService extends SsoService {
  (String, String)? received;
  @override
  Future<SsoResult> signInWithGoogle(
    WidgetRef ref, {
    String? referredByCode,
  }) async {
    throw SsoProofRequired(
      password: true,
      authenticator: true,
      resume: (password, code) async {
        received = (password, code);
        throw const SsoCancelledException(SsoProvider.google);
      },
    );
  }
}
