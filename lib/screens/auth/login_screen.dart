import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/config.dart';
import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart' show apiClientProvider;
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/widgets/legal_links_line.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/widgets/security/backup_codes.dart'
    show looksLikeSignInCode;
import 'package:azaman/widgets/home/welcome_card_flight.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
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
  // Pre-filled from an azaman.tech/invite/<code> link (PendingDeepLink).
  final _referralController = TextEditingController(
    text: PendingDeepLink.referralCode ?? '',
  );

  bool _isLoading = false;
  String? _errorMessage;

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  /// The tier the running entrance was started with. Null until the first one.
  AzTier? _motionTier;

  static const int _stepProviders = 0;
  static const int _stepReferral = 1;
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
    _referralController.dispose();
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

  void _openProviderStep() => _transitionTo(_stepProviders);
  void _openReferralStep() => _transitionTo(_stepReferral);
  Future<void> _enterDemoMode() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    await _applyWelcomeCard();
    if (!mounted) return;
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
    _sendCardHome();
    context.go(AzRoutes.shell);
  }

  // Preview locally until the member enters Demo or completes sign-in.
  // Returning members keep their existing wallet, including non-print cards.
  static const _prints = [
    BalanceCardVariant.night,
    BalanceCardVariant.riso,
    BalanceCardVariant.cyan,
    BalanceCardVariant.tide,
  ];
  BalanceCardVariant? _selection;
  int _direction = 1;
  double _drag = 0;

  BalanceCardVariant get _currentCard =>
      _selection ?? ref.read(themeProvider).cardVariant;

  PrintInks _inksFor(BalanceCardVariant variant) {
    final palette = kCardPalettes[variant]!;
    return printInks[variant] ??
        PrintInks(
          const Color(0xfff6f8fc),
          palette.bright,
          palette.mid,
          palette.inkAccent,
          palette.deep,
        );
  }

  void _change(int direction) {
    if (_isLoading) return;
    final saved = ref.read(themeProvider).cardVariant;
    final deck = _prints.contains(saved) ? _prints : [saved, ..._prints];
    final index = deck.indexOf(_currentCard);
    setState(() {
      _direction = direction;
      _selection = deck[(index + direction) % deck.length];
    });
  }

  final _frontCardKey = GlobalKey(debugLabel: 'welcome-front-card');

  /// Lifts the chosen card off this screen; Home's wallet takes it in.
  void _sendCardHome() {
    if (_currentTier() != AzTier.full) return;
    final box = _frontCardKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final from = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final variant = _currentCard;
    final inks = _inksFor(variant);
    WelcomeCardFlight.launch(
      overlay: Overlay.of(context, rootOverlay: true),
      from: from,
      variant: variant,
      face: FittedBox(
        fit: BoxFit.fill,
        child: Container(
          width: _cardSize.width,
          height: _cardSize.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: inks.body,
            borderRadius: BorderRadius.circular(22),
          ),
          child: CustomPaint(
            painter: WelcomePrintPainter(_dotFor(variant, inks), 0),
            child: Center(child: StaticAzamanMark(size: 57, color: inks.paper)),
          ),
        ),
      ),
    );
  }

  static const _cardSize = Size(202, 126);
  Color _dotFor(BalanceCardVariant variant, PrintInks inks) =>
      variant == BalanceCardVariant.night ? inks.ground : inks.highlight;

  Future<void> _applyWelcomeCard() async {
    final card = _selection;
    if (card == null) return;
    try {
      await ref.read(themeProvider).setCardVariant(card);
    } catch (_) {
      // Storage trouble must not strand a successfully authenticated member.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save this card for next time.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tier = azTierOf(context, ref);
    final duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 460),
      AzTier.lite => const Duration(milliseconds: 170),
      AzTier.still => Duration.zero,
    };
    final variant = _currentCard;
    final inks = _inksFor(variant);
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
      _stepReferral => _buildReferralStep(colors),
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
    final variant = _currentCard;
    final inks = _inksFor(variant);
    final night = variant == BalanceCardVariant.night;
    final dot = _dotFor(variant, inks);
    Widget card(Color color, Widget child) => AnimatedContainer(
      duration: duration,
      curve: Curves.easeOut,
      width: _cardSize.width,
      height: _cardSize.height,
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
          // Drawn on a 264 x 180 board and shown 15% larger, so the front card
          // is 232 wide and closer to the one waiting in the wallet.
          child: SizedBox(
            height: 207,
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.contain,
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
                              key: _frontCardKey,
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
                  child: SizedBox(
                    width: 136,
                    height: math.max(
                      48.0,
                      MediaQuery.textScalerOf(context).scale(12) * 2.6,
                    ),
                    child: Semantics(
                      liveRegion: true,
                      label: variant.label,
                      excludeSemantics: true,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          variant.label.toUpperCase().replaceAll(' ', '\n'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.2,
                            letterSpacing: 2,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: dir < 0 ? 'Previous card' : 'Next card',
                visualDensity: VisualDensity.standard,
                onPressed: _isLoading ? null : () => _change(dir),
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

        TextButton(
          onPressed: _isLoading ? null : _enterDemoMode,
          style: _linkStyle(colors.textSecondary),
          child: const Text(
            'Try Demo (No Account Needed)',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
        ),
        TextButton(
          key: const Key('login-referral'),
          onPressed: _openReferralStep,
          style: _linkStyle(colors.textSecondary),
          child: Text(
            _referralController.text.trim().isEmpty
                ? 'Have a referral code?'
                : 'Referral code ${_referralController.text.trim()} · change',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
        const LegalLinksLine(),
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

  Widget _buildReferralStep(AzamanColors colors) {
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
          child: Icon(HugeIconsStroke.ticket01, size: 36, color: colors.accent),
        ),
        const SizedBox(height: 24),
        _heading(colors, 'Referral code', size: 32),
        const SizedBox(height: 10),
        Text(
          'Enter your code before continuing with Apple or Google.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: colors.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 32),
        TextField(
          controller: _referralController,
          style: TextStyle(color: colors.textPrimary),
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: 'Code or username',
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
              final code = _referralController.text.trim();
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
  Future<void> _signInWithSso(SsoProvider provider) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final svc = ref.read(ssoServiceProvider);
      // The referral code typed (or carried by an /invite/ link) goes with
      // the sign-in; the backend applies it to a new account only.
      final code = _referralController.text.trim();
      final referredByCode = code.isEmpty ? null : code;
      late final SsoResult result;
      try {
        result = provider == SsoProvider.google
            ? await svc.signInWithGoogle(ref, referredByCode: referredByCode)
            : await svc.signInWithApple(ref, referredByCode: referredByCode);
      } on SsoProofRequired catch (challenge) {
        if (!mounted) return;
        final proof = await showDialog<(String, String)>(
          context: context,
          builder: (_) => _SignInProof(challenge),
        );
        if (!mounted || proof == null) return;
        if (proof == _forgotPassword) {
          setState(() => _isLoading = false);
          context.push(AzRoutes.resetPassword);
          return;
        }
        result = await challenge.resume(proof.$1, proof.$2);
      }

      if (!mounted) return;
      final setup = accountNeedsSetup(ref.read(apiClientProvider));
      await _applyWelcomeCard();
      final needsSetup = await setup;
      if (!mounted) return;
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
      // The same question the start-up page asks: a new account goes to setup
      // now, not at the second launch.
      if (needsSetup) {
        context.go(AzRoutes.onboarding);
        return;
      }
      _sendCardHome();
      context.go(AzRoutes.shell);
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
          '$reason\n\nTry the other sign-in option.',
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

/// The proof dialog's answer when the person does not know the password.
const _forgotPassword = ('', '');

class _SignInProof extends StatefulWidget {
  const _SignInProof(this.challenge);
  final SsoProofRequired challenge;
  @override
  State<_SignInProof> createState() => _SignInProofState();
}

class _SignInProofState extends State<_SignInProof> {
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final challenge = widget.challenge;
    return AlertDialog(
      scrollable: true,
      title: Text(
        challenge.password
            ? 'Link your existing account'
            : 'Verify your sign-in',
      ),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (challenge.password) ...[
              const Text(
                'This email matches an Azaman account. Confirm its password to link this sign-in.',
              ),
              TextFormField(
                controller: _password,
                autofocus: true,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Azaman password'),
                validator: (value) => value == null || value.isEmpty
                    ? 'Enter your password'
                    : null,
              ),
            ],
            if (challenge.authenticator)
              TextFormField(
                controller: _code,
                autofocus: !challenge.password,
                // Letters too: a backup code has both.
                textCapitalization: TextCapitalization.characters,
                enableSuggestions: false,
                autocorrect: false,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(
                  labelText: 'Authenticator code',
                  helperText: 'Or one of your backup codes',
                ),
                validator: (value) => looksLikeSignInCode(value ?? '')
                    ? null
                    : 'Enter the six digits, or a backup code',
              ),
            if (challenge.password)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => Navigator.pop(context, _forgotPassword),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Forgot your password?'),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, (_password.text, _code.text));
            }
          },
          child: Text(challenge.password ? 'Link and sign in' : 'Verify'),
        ),
      ],
    );
  }
}
