import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/services/version_gate_service.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/settings_provider.dart';
import 'package:azaman/providers/platform_config_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/config.dart';
import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:flutter/foundation.dart';
import 'package:azaman/experience/launch/azaman_intro.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.introStore});

  /// Injected for tests; production reads the device flag.
  final IntroStore? introStore;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  final _storage = const FlutterSecureStorage();

  /// The entrance is the app's first impression, so the splash never cuts
  /// away from it mid-reveal: the exit waits for the lockup to settle.
  final Completer<void> _introRevealed = Completer<void>();

  /// The launch animation, so the exit can play its blur-out before the
  /// route changes.
  final GlobalKey<AzamanLaunchState> _launchKey =
      GlobalKey<AzamanLaunchState>();

  @override
  void initState() {
    super.initState();

    // The auth waterfall modifies providers (demo seeding, session state)
    // — running it from inside initState modifies providers DURING the
    // build frame, which Riverpod rejects ("tried to modify a provider
    // while the widget tree was building"). The real /health await on web
    // used to push this out of the frame by accident; a native demo build
    // takes the synchronous path and throws. Post-frame is the correct
    // lifecycle seam (MainWrapper defers its socket/startup work the same
    // way).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkAuthStatus();
    });

    // Reduced motion cross-fades straight to the finished lockup, so its
    // floor is short: long enough to read the name, no slow blank hold for
    // someone who asked for less motion.
    final floor = _reduceMotion
        ? const Duration(milliseconds: 600)
        : AzamanIntro.total;
    _brandingFloorTimer = Timer(floor, () {
      if (!_brandingFloorDone.isCompleted) _brandingFloorDone.complete();
    });
    _revealFloorTimer = Timer(floor + const Duration(milliseconds: 900), () {
      if (!_revealFloorDone.isCompleted) _revealFloorDone.complete();
    });
  }

  Future<bool> _checkOnboardingStatus() async {
    try {
      final apiClient = ApiClient();
      final response = await apiClient.get('/users/onboarding');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final completed = data['data']?['completed'] ?? true;
        return !completed;
      }
    } catch (_) {}
    return false;
  }

  /// §9 startup audit: the branding floor used to run SERIALLY before the
  /// waterfall, so a cold start paid the animation + every network round trip
  /// on top. It runs CONCURRENTLY with the auth/version/onboarding work: the
  /// splash still holds for the entrance, but the network is never idled
  /// behind it, so startup is max(animation, waterfall).
  ///
  /// THE FLOOR IS THE WHOLE SEQUENCE. Navigation waits for the full liquid
  /// mark animation, not just the moment its center becomes visible.
  /// Both floors are TIMERS, not fire-and-forget futures, so leaving the
  /// splash cancels them. An orphaned deadman timer firing after the route
  /// changed is harmless on a device but it keeps a real timer alive past the
  /// widget's life — which also trips Flutter's "a Timer is still pending"
  /// invariant in tests.
  final Completer<void> _brandingFloorDone = Completer<void>();
  final Completer<void> _revealFloorDone = Completer<void>();
  Timer? _brandingFloorTimer;
  Timer? _revealFloorTimer;

  Future<void> get _brandingFloor => _brandingFloorDone.future;
  Future<void> get _revealFloor => _revealFloorDone.future;

  /// Deadman switch for the launch sequence. The animation normally reports
  /// through [AzamanLaunch.onSettled]; the floor also releases the splash if
  /// its ticker is not running (the app sent to the background during
  /// start-up, say). The blur-out that follows has its own time limit in
  /// [_exitTo] for the same reason.

  /// Reduced motion skips the travel: the mark cross-fades to the finished
  /// lockup and boot continues.
  late final bool _reduceMotion = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  void _onIntroRevealed() {
    if (!_introRevealed.isCompleted) _introRevealed.complete();
  }

  /// Every splash exit goes through here, so the branding floor elapses
  /// while the network work runs — never before it.
  ///
  /// ONE NAVIGATION AUTHORITY: the exit is a ROUTER-MANAGED `go` to a
  /// registered destination — never an imperative pushReplacement. The
  /// old anonymous swap left GoRouter's declarative state pointing at '/'
  /// while the Navigator held an anonymous shell route; every later
  /// context.push re-instantiated this splash beneath the new screen,
  /// and its 2s floor then disposed the user's screen (pushReplacement
  /// completes the TOPMOST history entry — navigator.dart
  /// _pushReplacementEntry). go() rebuilds the whole declarative stack:
  /// router state and Navigator stay identical, back is honest, and no
  /// hidden splash instance can ever exist.
  ///
  /// The launch blurs out before the route changes, so the first screen
  /// arrives on a clear background instead of under a half-faded logo. The
  /// blur-out only advances while frames run, so it is time-limited: a
  /// backgrounded app still navigates on time and simply skips it.
  Future<void> _exitTo(String location) async {
    await Future.wait([
      _brandingFloor,
      Future.any([_introRevealed.future, _revealFloor]),
    ]);
    if (!mounted) return;
    await _launchKey.currentState?.exit().timeout(
      AzamanIntro.exit + const Duration(milliseconds: 600),
      onTimeout: () {},
    );
    if (!mounted) return;
    context.go(location);
  }

  Future<void> _checkAuthStatus() async {
    // ── Auto-demo fallback for web ──────────────────────────────────────
    if (!AppConfig.demoMode && kIsWeb) {
      try {
        await apiClient
            .get('/health', requireAuth: false)
            .timeout(const Duration(seconds: 3));
        debugPrint('[Splash] Backend reachable, staying in live mode');
      } catch (_) {
        debugPrint('[Splash] Backend unreachable, enabling demo mode');
        AppConfig.enableDemoMode();
      }
    }

    // Demo mode: skip version gate + auth, go straight to the app with seeded data
    if (AppConfig.demoMode) {
      final auth = ref.read(authProvider);
      auth.setUser(
        User(
          id: DemoSeedData.demoUserId,
          username: DemoSeedData.demoUsername,
          email: 'pyrax@demo.azaman.app',
          token: DemoSeedData.demoToken,
          role: 'USER',
          azmBalance: 12450.00,
          availableBalance: 12450.00,
          kycStatus: KycStatus.verified,
        ),
      );
      AuthGuard.isAuthenticated = true;
      ref.read(themeProvider).loadFromBackend();
      ref.read(settingsProvider).loadFromBackend();
      await _exitTo(AzRoutes.shell);
      return;
    }

    // THE PUBLIC INTRO, BEFORE ANY AUTH WORK (P7). A device that has not
    // seen the tour goes there first: the splash is the only boot resolver,
    // so this is the one place the decision can be made. The flag is LOCAL
    // and unrelated to the authenticated setup; a returning user never sees
    // it again, and a corrupt/unreadable flag shows it (see IntroStore).
    final introStore = widget.introStore ?? const IntroStore();
    final seenIntro = await introStore.hasSeenIntro();
    if (!mounted) return;
    if (!seenIntro) {
      await _exitTo(AzRoutes.intro);
      return;
    }

    // Version gate (only for non-demo mode)
    final versionResult = await versionGateService.check(AppConfig.appVersion);
    if (!mounted) return;

    if (versionResult.updateRequired) {
      final q = <String>[
        if (versionResult.message != null)
          'message=${Uri.encodeComponent(versionResult.message!)}',
        if (versionResult.updateUrl != null)
          'updateUrl=${Uri.encodeComponent(versionResult.updateUrl!)}',
        if (versionResult.minVersion != null)
          'minVersion=${Uri.encodeComponent(versionResult.minVersion!)}',
      ].join('&');
      await _exitTo('${AzRoutes.forceUpdate}${q.isEmpty ? '' : '?$q'}');
      return;
    }

    final auth = ref.read(authProvider);
    final isAuthenticated = await auth.checkAuthStatus();
    if (!mounted) return;

    if (isAuthenticated) {
      try {
        final token = await _storage.read(key: 'auth_token');
        final userId = await _storage.read(key: 'user_id');
        final userRole = await _storage.read(key: 'user_role') ?? 'user';

        if (userId != null && token != null) {
          final status = await auth.setSessionFromLogin(
            User(
              id: userId,
              username: 'Loading…',
              email: '',
              token: token,
              role: userRole,
            ),
          );
          if (!mounted) return;

          switch (status) {
            case AuthStatus.authenticated:
              // §9 startup audit: theme, settings, platform config and the
              // onboarding probe are four INDEPENDENT GETs — they used to
              // run as a serial waterfall (four round-trips added to every
              // cold start). One Future.wait, one round-trip.
              final results = await Future.wait<Object?>([
                ref.read(themeProvider).loadFromBackend(),
                ref.read(settingsProvider).loadFromBackend(),
                ref.read(platformConfigProvider.notifier).refresh(),
                _checkOnboardingStatus(),
              ]);
              if (!mounted) return;
              final needsOnboarding = results[3] == true;
              await _exitTo(
                needsOnboarding ? await _onboardingRoute() : AzRoutes.shell,
              );
              return;
            case AuthStatus.profileNotFound:
              // The snackbar must be shown BEFORE the go(): the root
              // ScaffoldMessenger survives the route change, but this
              // context does not (the login page is a different route).
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'No profile found for this account. Please sign up.',
                  ),
                ),
              );
              await _exitTo(AzRoutes.login);
              return;
            case AuthStatus.unauthenticated:
            case AuthStatus.error:
            case AuthStatus.idle:
            case AuthStatus.loading:
              await _exitTo(AzRoutes.login);
              return;
          }
        } else {
          await _exitTo(AzRoutes.login);
        }
      } catch (e) {
        await _exitTo(AzRoutes.login);
      }
    } else {
      await _exitTo(AzRoutes.login);
    }
  }

  @override
  void dispose() {
    _brandingFloorTimer?.cancel();
    _revealFloorTimer?.cancel();
    super.dispose();
  }

  /// Where an account with unfinished set-up goes. With the conversational
  /// onboarding on, a person who was part-way through it (the phone remembers
  /// the position, never a secret) picks up there; everyone else keeps the
  /// existing set-up screen.
  Future<String> _onboardingRoute() async {
    if (!ref.read(labEnabledProvider(LabIds.conversationOnboarding))) {
      return AzRoutes.onboarding;
    }
    try {
      final p = await ref.read(onboardingProgressStoreProvider).load();
      if (p != null && p.accountCreated) return AzRoutes.welcome;
    } catch (_) {
      // An unreadable record means the existing screen, never a crash.
    }
    return AzRoutes.onboarding;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LaunchChrome.of(context).background,
      body: AzamanLaunch(
        key: _launchKey,
        reduceMotion: _reduceMotion,
        onSettled: _onIntroRevealed,
      ),
    );
  }
}
