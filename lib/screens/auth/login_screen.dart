import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/screens/auth/signup_screen.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:azaman/config.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/visual/az_tier.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The login page's own fixed colours. The provider surfaces are
/// brand artwork, so they never follow the member's accent.
abstract final class LoginPalette {
  /// The Apple pill, on light and dark pages alike.
  static const Color ink = Color(0xFF101522);

  /// The Google pill, and the ink written on it.
  static const Color pale = Color(0xFFEAF2FC);
  static const Color onPale = Color(0xFF131619);
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  // Pre-filled from an azaman.me/invite/<code> link (PendingDeepLink).
  final _influencerController = TextEditingController(
    text: PendingDeepLink.referralCode ?? '',
  );
  bool _passwordVisible = false;

  bool _isLoading = false;
  String? _errorMessage;
  final _storage = const FlutterSecureStorage();

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  /// The tier the running entrance was started with. Null until the first one.
  AzTier? _motionTier;

  // One page, three deliberate steps: provider choice → email form →
  // influencer code. Each step owns its own back affordance.
  static const int _stepProviders = 0;
  static const int _stepEmail = 1;
  static const int _stepInfluencer = 2;
  int _step = _stepProviders;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeInOut,
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero).animate(
          CurvedAnimation(parent: _fadeController, curve: Curves.easeOutCubic),
        );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The first entrance waits for a context, which reduced motion needs.
    if (_motionTier != null) return;
    _prepareMotion(_currentTier());
    if (_motionTier == AzTier.still) {
      _fadeController.value = 1;
    } else {
      _fadeController.forward();
    }
  }

  AzTier _currentTier() =>
      azReducedMotion(context) ? AzTier.still : ref.read(azBaseTierProvider);

  /// Full fades and travels, Lite only fades (and faster), Still does neither.
  void _prepareMotion(AzTier tier) {
    _motionTier = tier;
    _fadeController.duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 420),
      AzTier.lite => const Duration(milliseconds: 180),
      AzTier.still => Duration.zero,
    };
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _influencerController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  /// Fades out, swaps the step, fades back in. Guarded so a double tap or an
  /// in-flight sign-in can never land the UI on a half-transitioned step.
  /// Still swaps the step in place.
  void _transitionTo(int step) {
    if (_step == step || _isLoading) return;
    final tier = _currentTier();
    if (tier == AzTier.still) {
      setState(() {
        _prepareMotion(tier);
        _step = step;
        _errorMessage = null;
      });
      _fadeController.value = 1;
      return;
    }
    setState(() => _prepareMotion(tier));
    _fadeController.reverse().then((_) {
      if (!mounted) return;
      setState(() {
        _step = step;
        _errorMessage = null;
      });
      _fadeController.forward();
    });
  }

  void _openEmailStep() => _transitionTo(_stepEmail);
  void _openProviderStep() => _transitionTo(_stepProviders);
  void _openInfluencerStep() => _transitionTo(_stepInfluencer);
  void _goBackStep() => _transitionTo(_stepProviders);

  void _openSignUp() {
    // Labs flag: sign-up as a conversation. Off by default, so the form below
    // stays the way in until the owner turns the flag on.
    if (ref.read(conversationSignUpProvider)) {
      context.push(AzRoutes.welcome);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const SignUpScreen()),
    );
  }

  Future<void> _login() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please fill in all fields.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Use the API client for consistent error handling
      final response = await apiClient.post(
        '/auth/login',
        {'email': email, 'password': password},
        requireAuth: false, // Don't need auth token for login
      );

      final data = jsonDecode(response.body);

      // Validate response structure matches API contract
      if (data['success'] == true) {
        // Token can be at root level, nested under "data", or under "user"
        final String rawToken =
            (data['token'] ??
                    data['data']?['token'] ??
                    data['user']?['token'] ??
                    '')
                .toString();
        // User object can be at root level or nested under "data"
        final Map<String, dynamic> u = data['user'] is Map<String, dynamic>
            ? data['user'] as Map<String, dynamic>
            : (data['data']?['user'] is Map<String, dynamic>
                  ? data['data']!['user'] as Map<String, dynamic>
                  : <String, dynamic>{});
        double d(dynamic v) => v is num
            ? v.toDouble()
            : (double.tryParse(v?.toString() ?? '') ?? 0.0);

        final loggedInUser = User(
          id: u['id'] is int ? u['id'].toString() : u['id']?.toString() ?? '0',
          username: u['username'] ?? '',
          email: u['email'] ?? '',
          token: rawToken,
          role:
              u['role'] ??
              'USER', // Backend returns uppercase 'USER' or 'ADMIN'
          azmBalance: d(u['azmBalance']),
          availableBalance: d(u['availableBalance']),
        );

        final refreshToken =
            (data['refreshToken'] ?? data['data']?['refreshToken'])?.toString();
        await _storage.write(key: 'auth_token', value: loggedInUser.token);
        if (refreshToken != null && refreshToken.isNotEmpty) {
          await _storage.write(key: 'refresh_token', value: refreshToken);
        }
        await _storage.write(key: 'user_id', value: loggedInUser.id);
        await _storage.write(
          key: 'user_role',
          value: loggedInUser.role.toLowerCase(),
        );

        final auth = ref.read(authProvider);

        // Phantom-User fix: await the canonical /auth/me/:id hydration
        // before navigating, so the dashboard sees the authoritative
        // role + balances and never the stale login payload.
        final status = await auth.setSessionFromLogin(loggedInUser);

        if (!mounted) return;

        switch (status) {
          case AuthStatus.authenticated:
            // ONE NAVIGATION AUTHORITY: the shell is the router-owned
            // '/home' page. The snackbar is shown BEFORE the go() — the
            // root ScaffoldMessenger survives the route change, this
            // screen's context does not.
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(data['message'] ?? 'Login Successful!'),
                backgroundColor: const Color(0xFF02C076),
              ),
            );
            context.go(AzRoutes.shell);
            break;

          case AuthStatus.profileNotFound:
            // JWT is valid but the backend has no DB record — force the
            // user into a registration / setup flow rather than landing
            // them in a broken dashboard.
            setState(
              () => _errorMessage =
                  'No profile linked to this account. Please sign up to continue.',
            );
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SignUpScreen()),
            );
            break;

          case AuthStatus.unauthenticated:
            setState(
              () => _errorMessage =
                  'Session was rejected by the server. Please try again.',
            );
            break;

          case AuthStatus.error:
            setState(
              () => _errorMessage =
                  auth.error ??
                  'Could not load your profile. Please try again.',
            );
            break;

          case AuthStatus.idle:
          case AuthStatus.loading:
            // Should never happen after await, but guard anyway.
            setState(() => _errorMessage = 'Unexpected state. Please retry.');
            break;
        }
      } else {
        // Handle backend error response
        setState(
          () => _errorMessage = data['message'] ?? 'Authentication failed.',
        );
      }
    } on ApiException catch (e) {
      // Handle API errors gracefully
      setState(() => _errorMessage = e.toString());
    } catch (e) {
      // Handle general errors
      setState(() => _errorMessage = 'Network error. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _enterDemoMode() {
    AppConfig.enableDemoMode();
    final user = User(
      id: DemoSeedData.demoUserId,
      username: DemoSeedData.demoUsername,
      email: 'kwesi.mensah@demo.azaman.app',
      token: DemoSeedData.demoToken,
      profilePictureUrl: DemoSeedData.demoAvatar,
      role: 'USER',
      azmBalance: 12450.00,
      availableBalance: 12450.00,
    );
    ref.read(authProvider).setUser(user);
    AuthGuard.isAuthenticated = true;
    if (!mounted) return;
    // ONE NAVIGATION AUTHORITY: go to the router-owned shell.
    context.go(AzRoutes.shell);
  }

  // A preview is local to Welcome. It never overwrites a saved card.
  static const _prints = [
    BalanceCardVariant.night,
    BalanceCardVariant.riso,
    BalanceCardVariant.cyan,
    BalanceCardVariant.tide,
  ];
  int _index = 0;
  int _direction = 1;
  double _drag = 0;
  void _change(int direction) => setState(() {
    _direction = direction;
    _index = (_index + direction) % _prints.length;
  });

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tier = azTierOf(context, ref);
    final duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 460),
      AzTier.lite => const Duration(milliseconds: 170),
      AzTier.still => Duration.zero,
    };
    final variant = _prints[_index];
    final inks = printInks[variant]!;
    final night = variant == BalanceCardVariant.night;
    final surface = colors.isDark
        ? Color.lerp(
            const Color(0xff090c14),
            night ? inks.ground : inks.body,
            .16,
          )!
        : variant == BalanceCardVariant.cyan
        ? inks.ground
        : inks.paper;
    final step = switch (_step) {
      _stepEmail => _buildEmailStep(colors),
      _stepInfluencer => _buildInfluencerStep(colors),
      _ => _buildProviderStep(colors, tier, duration),
    };
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: surface),
      duration: duration,
      curve: Curves.easeOut,
      builder: (context, color, child) =>
          Scaffold(backgroundColor: color, body: child),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: tier == AzTier.still ? step : _entrance(step),
            ),
          ),
        ),
      ),
    );
  }

  Widget _deck(AzamanColors colors, AzTier tier, Duration duration) {
    final variant = _prints[_index];
    final inks = printInks[variant]!;
    final night = variant == BalanceCardVariant.night;
    final dot = night ? inks.ground : inks.highlight;
    Widget card(Color color, Widget child) => AnimatedContainer(
      duration: duration,
      curve: Curves.easeOut,
      width: 202,
      height: 126,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
      ),
      child: child,
    );
    return Column(
      key: const Key('welcome-deck'),
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _drag = 0,
          onHorizontalDragUpdate: (d) => _drag += d.delta.dx,
          onHorizontalDragEnd: (d) {
            final dx = d.primaryVelocity ?? 0;
            if (dx.abs() > 350 || _drag.abs() > 32) {
              _change((dx.abs() > 350 ? dx : _drag) < 0 ? 1 : -1);
            }
          },
          child: SizedBox(
            height: 180,
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 264,
                height: 180,
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(variant),
                  tween: Tween(begin: tier == AzTier.still ? 1 : 0, end: 1),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  builder: (context, p, child) {
                    final travel = tier == AzTier.full ? 1 - p : 0.0;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.translate(
                          offset: const Offset(-13, -6),
                          child: Transform.rotate(
                            angle: -.20 - travel * .11,
                            child: card(
                              night ? inks.highlight : inks.signal,
                              const SizedBox.expand(),
                            ),
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(13, -6),
                          child: Transform.rotate(
                            angle: .19 + travel * .11,
                            child: card(dot, const SizedBox.expand()),
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(44 * _direction * travel, 12 * travel),
                          child: Transform.rotate(
                            angle: .13 * _direction * travel,
                            child: Opacity(
                              opacity: .55 + .45 * p,
                              child: card(
                                inks.body,
                                CustomPaint(
                                  painter: WelcomePrintPainter(dot, travel),
                                  child: Center(
                                    child: Transform.scale(
                                      scale: 1 - travel * .28,
                                      child: Hero(
                                        tag: 'azaman_logo',
                                        child: StaticAzamanMark(
                                          key: const Key('login-brand-mark'),
                                          size: 57,
                                          color: inks.paper,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final dir in [-1, 1]) ...[
              if (dir == 1)
                Flexible(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      variant.label.toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        letterSpacing: 2,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: dir < 0 ? 'Previous card' : 'Next card',
                visualDensity: VisualDensity.standard,
                onPressed: () => _change(dir),
                icon: Icon(
                  dir < 0
                      ? HugeIconsStroke.arrowLeft01
                      : HugeIconsStroke.arrowRight01,
                  size: 19,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _entrance(Widget child) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: _motionTier == AzTier.full
          ? SlideTransition(position: _slideAnimation, child: child)
          : child,
    );
  }

  Widget _buildProviderStep(
    AzamanColors colors,
    AzTier tier,
    Duration duration,
  ) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (MediaQuery.viewInsetsOf(context).bottom == 0)
          _deck(colors, tier, duration),
        const SizedBox(height: 12),
        _heading(colors, 'Welcome to Azaman.', size: 46),
        const SizedBox(height: 30),

        if (_errorMessage != null) _errorBanner(colors),

        // APPLE FIRST — the platform convention.
        _ssoButton(
          key: const Key('login-continue-apple'),
          label: 'Continue with Apple',
          leading: const Icon(Icons.apple, size: 24, color: Colors.white),
          bgColor: LoginPalette.ink,
          fgColor: Colors.white,
          // Ink on a black page needs an edge to read as a button.
          borderColor: colors.isDark
              ? Colors.white.withValues(alpha: 0.32)
              : LoginPalette.ink,
          onTap: () => _signInWithSso(SsoProvider.apple),
        ),
        const SizedBox(height: 10),
        _ssoButton(
          key: const Key('login-continue-google'),
          label: 'Continue with Google',
          leading: const GoogleLogo(size: 22),
          bgColor: LoginPalette.pale,
          fgColor: LoginPalette.onPale,
          borderColor: colors.isDark
              ? LoginPalette.pale
              : LoginPalette.ink.withValues(alpha: 0.10),
          onTap: () => _signInWithSso(SsoProvider.google),
        ),
        const SizedBox(height: 10),

        // THE SECONDARY ROUTE. Quiet, same width, clearly a different way in
        // rather than a third provider.
        TextButton(
          key: const Key('login-continue-email'),
          onPressed: _isLoading ? null : _openEmailStep,
          style: _linkStyle(colors.textPrimary),
          child: const Text(
            'Continue with email',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        _createAccountButton(colors),

        // Two quieter ways on: a look around without an account, and the code
        // that travels with an Apple or Google sign-up.
        TextButton(
          onPressed: _enterDemoMode,
          style: _linkStyle(colors.textSecondary),
          child: const Text(
            'Try Demo (No Account Needed)',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
        ),
        TextButton(
          onPressed: _openInfluencerStep,
          style: _linkStyle(colors.textSecondary),
          child: Text(
            _influencerController.text.trim().isEmpty
                ? 'Have an influencer code? Tap here'
                : 'Influencer code ${_influencerController.text.trim()} · change',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ],
    );
  }

  /// The page headings, in the bundled display serif. Large text still grows
  /// them, up to the point where a single word would no longer fit a phone.
  Widget _heading(AzamanColors colors, String text, {required double size}) {
    return Semantics(
      header: true,
      child: Text(
        text,
        textAlign: TextAlign.center,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        style: TextStyle(
          fontFamily: 'DMSerifDisplay',
          fontSize: size,
          height: 1.02,
          letterSpacing: -0.8,
          fontWeight: FontWeight.w400,
          color: colors.textPrimary,
        ),
      ),
    );
  }

  /// Text routes: no surface, but a full 48 dp target.
  ButtonStyle _linkStyle(Color color) => TextButton.styleFrom(
    visualDensity: VisualDensity.standard,
    foregroundColor: color,
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    shape: const StadiumBorder(),
  );

  Widget _createAccountButton(AzamanColors colors) => TextButton(
    key: const Key('login-create-account'),
    onPressed: _openSignUp,
    style: _linkStyle(colors.textPrimary),
    child: const Text(
      'Create an account',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    ),
  );

  // ===========================================================================
  // THE EMAIL FORM — its own step, with a back affordance. Nothing is
  // pre-selected or half-filled: the user chose this route deliberately.
  // ===========================================================================
  Widget _buildEmailStep(AzamanColors colors) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            key: const Key('login-email-back'),
            onPressed: _isLoading ? null : _goBackStep,
            tooltip: 'Back',
            icon: Icon(HugeIconsStroke.arrowLeft01, color: colors.textPrimary),
          ),
        ),
        const SizedBox(height: 8),
        _heading(colors, 'Sign in with email', size: 36),
        const SizedBox(height: 6),
        Text(
          'Use the email and password on your Azaman account.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.35,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 26),

        if (_errorMessage != null) _errorBanner(colors),

        TextField(
          key: const Key('login-email-field'),
          controller: _emailController,
          style: TextStyle(color: colors.textPrimary),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(
            labelText: 'Email',
            labelStyle: TextStyle(color: colors.textTertiary),
            prefixIcon: Icon(
              HugeIconsStroke.mail01,
              color: colors.textTertiary,
            ),
            filled: true,
            fillColor: colors.card,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: colors.accent.withValues(alpha: 0.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('login-password-field'),
          controller: _passwordController,
          style: TextStyle(color: colors.textPrimary),
          obscureText: !_passwordVisible,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _login(),
          decoration: InputDecoration(
            labelText: 'Password',
            labelStyle: TextStyle(color: colors.textTertiary),
            prefixIcon: Icon(
              HugeIconsStroke.squareLock02,
              color: colors.textTertiary,
            ),
            suffixIcon: IconButton(
              tooltip: _passwordVisible ? 'Hide password' : 'Show password',
              icon: Icon(
                _passwordVisible
                    ? HugeIconsStroke.viewOff
                    : HugeIconsStroke.view,
                color: colors.textTertiary,
                size: 20,
              ),
              onPressed: () =>
                  setState(() => _passwordVisible = !_passwordVisible),
            ),
            filled: true,
            fillColor: colors.card,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: colors.accent.withValues(alpha: 0.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: ElevatedButton(
            key: const Key('login-email-submit'),
            onPressed: _isLoading ? null : _login,
            style: ElevatedButton.styleFrom(
              visualDensity: VisualDensity.standard,
              backgroundColor: colors.accent,
              foregroundColor: colors.isDark ? Colors.black : Colors.white,
              shape: const StadiumBorder(),
              elevation: 0,
            ),
            child: _isLoading
                ? SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(
                      color: colors.isDark ? Colors.black : Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    'Sign in',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: colors.isDark ? Colors.black : Colors.white,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: TextButton(
            onPressed: _isLoading ? null : _openProviderStep,
            child: Text(
              'Use Apple or Google instead',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // Wrap, not Row: the pair stays centred and reflows instead of
        // overflowing on a narrow phone or with enlarged accessibility text.
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'New to Azaman? ',
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
            _createAccountButton(colors),
          ],
        ),
      ],
    );
  }

  /// The shared inline error surface (provider failures, validation, network).
  Widget _errorBanner(AzamanColors colors) {
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.danger.withValues(alpha: 0.4)),
      ),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _errorMessage!,
          style: TextStyle(color: colors.danger),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildInfluencerStep(AzamanColors colors) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.accentSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(HugeIconsStroke.mic01, size: 36, color: colors.accent),
        ),
        const SizedBox(height: 24),
        _heading(colors, 'Where did you hear\nabout Azaman?', size: 32),
        const SizedBox(height: 10),
        Text(
          'Enter an influencer referral code if you\nhave one — or skip to continue.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: colors.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 32),
        TextField(
          controller: _influencerController,
          style: TextStyle(color: colors.textPrimary),
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            hintText: 'Influencer Code',
            hintStyle: TextStyle(color: colors.textTertiary),
            prefixIcon: Icon(HugeIconsStroke.tag01, color: colors.textTertiary),
            filled: true,
            fillColor: colors.card,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: colors.accent.withValues(alpha: 0.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: ElevatedButton(
            onPressed: () {
              // Nothing is applied here: the code goes with the Google or
              // Apple sign-in, and the backend says whether it counted.
              final code = _influencerController.text.trim();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    code.isEmpty
                        ? 'No code. Continue with Google or Apple.'
                        : 'Code $code saved. It counts when you create your account with Google or Apple.',
                  ),
                  backgroundColor: colors.success,
                  behavior: SnackBarBehavior.floating,
                ),
              );
              _openProviderStep();
            },
            style: ElevatedButton.styleFrom(
              visualDensity: VisualDensity.standard,
              backgroundColor: colors.accent,
              foregroundColor: colors.isDark ? Colors.black : Colors.white,
              shape: const StadiumBorder(),
              elevation: 0,
            ),
            child: Text(
              'Continue',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: colors.isDark ? Colors.black : Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _openProviderStep,
          child: Text(
            'Back to sign in',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
      ],
    );
  }

  // ─── SSO HANDLER (Phase F) ─────────────────────────────────────────────
  //
  // Wired to the canonical backend endpoint POST /api/auth/sso via SsoService.
  // The service handles the full round-trip: provider idToken → backend
  // verification → JWT issuance → AuthProvider hydration. We only need to
  // decide what to render on the four outcomes:
  //
  //   * SsoCancelledException — the user closed the provider sheet: reset the
  //     spinner, no banner, no dialog.
  //
  //   * SsoNotConfiguredException — this build genuinely cannot do the
  //     provider (missing OAuth client, provider disabled, Apple not enabled).
  //     Surfaced as a *modal* carrying the service's specific reason, because
  //     a snackbar is too easy to miss for something the user may hand to
  //     support.
  //
  //   * SsoException — surface the message inline (the same red banner that
  //     email/password login uses).
  //
  //   * Other — generic network error message inline.
  //
  //   * Success — go to the router-owned shell, mirror the email/password flow.
  Future<void> _signInWithSso(SsoProvider provider) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final svc = ref.read(ssoServiceProvider);
      // The influencer code typed (or carried by an /invite/ link) goes with
      // the sign-in; the backend applies it to a new account only.
      final code = _influencerController.text.trim();
      final referredByCode = code.isEmpty ? null : code;
      final SsoResult result = provider == SsoProvider.google
          ? await svc.signInWithGoogle(ref, referredByCode: referredByCode)
          : await svc.signInWithApple(ref, referredByCode: referredByCode);

      if (!mounted) return;
      // Phase H review pass: capture the messenger BEFORE pushReplacement
      // disposes this screen's ScaffoldMessenger, then show the snackbar
      // on the shell's messenger so the user
      // actually sees it.
      final colors = ref.read(themeProvider).colors;
      // ONE NAVIGATION AUTHORITY: go to the router-owned shell. The
      // snackbar is shown BEFORE the go() — the root ScaffoldMessenger
      // survives the route change; using this screen's context after
      // the go() would look up a deactivated ancestor.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.fullMessage),
          backgroundColor: result.referralApplied == false
              ? colors.textSecondary
              : colors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      if (context.mounted) context.go(AzRoutes.shell);
    } on SsoCancelledException {
      // The user closed the provider sheet. That is a decision, not a fault:
      // drop the spinner and show nothing at all.
      if (mounted) setState(() => _isLoading = false);
    } on SsoNotConfiguredException catch (e) {
      _showSsoNotConfiguredDialog(e.provider, e.reason);
    } on SsoException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'SSO failed. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSsoNotConfiguredDialog(SsoProvider provider, String reason) {
    final colors = ref.read(themeProvider).colors;
    final providerLabel = provider == SsoProvider.google ? 'Google' : 'Apple';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(HugeIconsStroke.informationCircle, color: colors.accent),
            const SizedBox(width: 10),
            Text(
              '$providerLabel Sign-In',
              style: TextStyle(color: colors.textPrimary, fontSize: 17),
            ),
          ],
        ),
        content: Text(
          '$reason\n\nYou can sign in with email instead, or keep using '
          'Azaman with the other provider.',
          style: TextStyle(color: colors.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'OK',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ssoButton({
    required Key key,
    required String label,
    required Widget leading,
    required Color bgColor,
    required Color fgColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return KeyedSubtree(
      key: key,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.standard,
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          side: BorderSide(color: borderColor, width: 1),
          shape: const StadiumBorder(),
          elevation: 0,
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            leading,
            const SizedBox(width: 10),
            // Flexible, so enlarged text wraps inside the pill.
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A printed wave runs along the right edge, leaving the brand mark clear.
class WelcomePrintPainter extends CustomPainter {
  const WelcomePrintPainter(this.ink, this.travel);
  final Color ink;
  final double travel;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = ink;
    for (double y = 0; y < size.height + 8; y += 7) {
      final edge = 151 + 13 * math.sin(y * .05 + travel * 3);
      for (double x = 126; x < size.width + 6; x += 7) {
        final t = ((x - edge) / 54).clamp(0.0, 1.0);
        if (t > 0) canvas.drawCircle(Offset(x, y), t * 3.3, paint);
      }
    }
  }

  @override
  bool shouldRepaint(WelcomePrintPainter old) =>
      old.ink != ink || old.travel != travel;
}
