import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/config.dart';
import 'package:flutter/material.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/screens/auth/connect_account_sheet.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart' show apiClientProvider;
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/widgets/legal_links_line.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:azaman/theme/az_opening.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/entry/less_movement_link.dart';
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
    // Already on after a cold start; this is for somebody who signed out.
    WidgetsBinding.instance.addPostFrameCallback((_) => AzOpening.begin());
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
    _deckKey.currentState?.sendHome();
    context.go(AzRoutes.shell);
  }

  final _deckKey = GlobalKey<EntryCardDeckState>();

  // Previewed on this phone until the member enters Demo or completes sign-in.
  Future<void> _applyWelcomeCard() async {
    // Storage trouble must not strand a successfully authenticated member.
    if (await keepEntryCard(ref) || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not save this card for next time.')),
    );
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
    final saved = ref.watch(themeProvider).cardVariant;
    final variant = ref.watch(entryCardProvider) ?? saved;
    final inks = entryCardInks(variant);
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
      _ => _buildProviderStep(colors),
    };
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: surface),
      duration: duration,
      curve: Curves.easeOut,
      builder: (context, color, child) =>
          Scaffold(backgroundColor: color, body: child),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // One deck for both steps: it stays while they change, and
                // while what is under it scrolls on a small phone.
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: EntryCardDeck(
                    key: _deckKey,
                    room: _step == _stepProviders
                        ? EntryDeckRoom.welcome
                        : EntryDeckRoom.page,
                    arrows: _step == _stepProviders,
                    busy: _isLoading,
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                    child: tier == AzTier.still ? step : _entrance(step),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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

  Widget _buildProviderStep(AzamanColors colors) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        TextButton(
          key: const Key('login-help'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const SupportScreen(signedOut: true),
            ),
          ),
          style: _linkStyle(colors.textSecondary),
          child: const Text(
            'Need help signing in?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
        const LegalLinksLine(),
        LessMovementLink(color: colors.textSecondary),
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
        const SizedBox(height: 16),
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
        final answer = await showConnectAccountSheet(context, challenge);
        if (!mounted) return;
        switch (answer) {
          case null:
            return;
          case ForgotPasswordAnswer():
            setState(() => _isLoading = false);
            context.push(AzRoutes.resetPassword);
            return;
          case ConnectedAnswer(result: final connected):
            result = connected;
        }
      }

      if (!mounted) return;
      final setup = pendingAccountSetup(
        ref.read(apiClientProvider),
        fresh: result.isNewUser,
        owner: result.user.id,
      );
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
      if (needsSetup != null) {
        context.go(AzRoutes.onboarding, extra: needsSetup);
        return;
      }
      _deckKey.currentState?.sendHome();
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
      setState(
        () => _errorMessage = 'We could not sign you in. Please try again.',
      );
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
