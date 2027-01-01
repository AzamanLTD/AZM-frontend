import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/services/preferences_load.dart';
import 'package:azaman/services/version_gate_service.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/settings_provider.dart';
import 'package:azaman/providers/platform_config_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/config.dart';
import 'package:go_router/go_router.dart' show GoRouter, GoRouterHelper;
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/experience/launch/azaman_intro.dart';
import 'package:azaman/widgets/az_message.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.introStore, this.versionGate});

  /// Injected for tests; production reads the device flag.
  final IntroStore? introStore;

  /// Injected for tests; production asks the server.
  final VersionGateService? versionGate;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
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
  late final bool _reduceMotion = WidgetsBinding.instance.disableAnimations;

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
    await _launchDone();
    if (!mounted) return;
    await _blurOut();
    if (!mounted) return;
    context.go(location);
  }

  Future<void> _launchDone() => Future.wait([
    _brandingFloor,
    Future.any([_introRevealed.future, _revealFloor]),
  ]);

  Future<void> _blurOut() async => _launchKey.currentState?.exit().timeout(
    AzamanIntro.exit + const Duration(milliseconds: 600),
    onTimeout: () {},
  );

  Future<void> _checkAuthStatus() async {
    // An offline backend must never turn a real session into a demo.
    // Demo mode: skip version gate + auth, go straight to the app with seeded data
    if (AppConfig.demoMode) {
      final auth = ref.read(authProvider);
      auth.setUser(
        User(
          id: DemoSeedData.demoUserId,
          username: DemoSeedData.demoUsername,
          email: 'pyrax@demo.azaman.app',
          token: DemoSeedData.demoToken,
          profilePictureUrl: DemoSeedData.demoAvatar,
          role: 'USER',
          azmBalance: 12450.00,
          availableBalance: 12450.00,
          kycStatus: KycStatus.verified,
        ),
      );
      AuthGuard.isAuthenticated = true;
      unawaited(
        loadPreferences(
          ref.read(apiClientProvider),
          ref.read(themeProvider),
          ref.read(settingsProvider),
        ),
      );
      await _exitTo(AzRoutes.shell);
      return;
    }

    // The version check starts at once and nothing waits for it until the
    // decision is due.
    final version = _forcedUpdate();

    // The public tour comes before any sign-in. The flag is LOCAL and
    // unrelated to the account's own setup: a person who has seen it never
    // meets it again, and an unreadable flag shows it (see IntroStore).
    final introStore = widget.introStore ?? const IntroStore();
    final seenIntro = await introStore.hasSeenIntro();
    if (!mounted) return;
    if (!seenIntro) {
      await _exitTo(await version ?? AzRoutes.intro);
      return;
    }

    final auth = ref.read(authProvider);
    final stored = await auth.openStoredSession();
    if (!mounted) return;
    if (stored == StoredSession.none) {
      await _exitTo(await version ?? AzRoutes.login);
      return;
    }
    await _openSignedIn(auth, version, greeted: stored == StoredSession.known);
  }

  /// Opens the app for the person this phone knows. The server is asked while
  /// the launch plays. Whatever it has not answered by the end of it is
  /// carried on behind Home, and still takes over the screen when it must.
  Future<void> _openSignedIn(
    AuthProvider auth,
    Future<String?> version, {
    required bool greeted,
  }) async {
    final person = auth.user?.id;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String? elsewhere;
    AccountSetup? progress;
    var opened = false;

    void goTo(String place, {required bool late}) {
      // They signed out, or somebody else signed in, while the answer was on
      // its way: it is not about the person who is here now.
      if (late && place == AzRoutes.login && auth.user != null) return;
      if (late && place == AzRoutes.onboarding && auth.user?.id != person) {
        return;
      }
      final noProfile = auth.status == AuthStatus.profileNotFound;
      if (place == AzRoutes.login && (late || noProfile)) {
        messenger.showSnackBar(
          azMessage(
            noProfile
                ? 'No profile found for this account. Please sign up.'
                : auth.error ?? 'Please sign in again.',
          ),
        );
      }
      router.go(place, extra: place == AzRoutes.onboarding ? progress : null);
    }

    final answer =
        _ask(auth, version, (setup) {
          progress = setup;
        }).then((place) {
          elsewhere = place;
          if (opened && place != null) goTo(place, late: true);
        });
    // Only nameless or unfinished accounts wait for a network decision.
    // If the connection stalls, a pending member stays in setup.
    final requiredSetup = await PendingIdentity.read(person);
    if (!mounted) return;
    if (!greeted || requiredSetup != null) {
      await answer.timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          if (requiredSetup != null && auth.user?.id == person) {
            progress = requiredSetup;
            elsewhere = AzRoutes.onboarding;
          }
        },
      );
      if (!mounted) return;
    }
    await _launchDone();
    if (!mounted) return;
    await _blurOut();
    if (!mounted) return;
    opened = true;
    goTo(elsewhere ?? AzRoutes.shell, late: false);
  }

  /// Everything the server has to say about this start, asked at once.
  /// Returns the page that must be shown instead of Home, if there is one.
  Future<String?> _ask(
    AuthProvider auth,
    Future<String?> version,
    void Function(AccountSetup) onSetup,
  ) async {
    final setup = pendingAccountSetup(
      ref.read(apiClientProvider),
      owner: auth.user?.id,
    );
    unawaited(
      loadPreferences(
        ref.read(apiClientProvider),
        ref.read(themeProvider),
        ref.read(settingsProvider),
      ),
    );
    unawaited(ref.read(platformConfigProvider.notifier).refresh());
    final allowed = auth.checkAuthStatus();

    final update = await version;
    if (update != null) return update;
    if (!await allowed) return AzRoutes.login;
    final progress = await setup;
    if (progress == null) return null;
    onSetup(progress);
    return AzRoutes.onboarding;
  }

  /// The forced-update page, or null. It shows what the server said.
  Future<String?> _forcedUpdate() async {
    final result = await (widget.versionGate ?? versionGateService)
        .check()
        .timeout(
          const Duration(seconds: 4),
          onTimeout: () => VersionGateResult.noUpdate(),
        );
    if (!result.updateRequired) return null;
    VersionGateResult.demanded = result;
    return AzRoutes.forceUpdate;
  }

  @override
  void dispose() {
    _brandingFloorTimer?.cancel();
    _revealFloorTimer?.cancel();
    super.dispose();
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
