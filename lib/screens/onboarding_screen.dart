// =============================================================================
// AZAMAN — AUTHENTICATED ACCOUNT SETUP
//
// This is NOT the tour. The public tour (lib/screens/intro/) introduces Azaman
// to someone who has never seen it, before login. This screen runs once the
// account exists and asks the one thing the server actually needs at this
// stage: what the person is mainly here to do.
//
// It replaced a four-page feature showcase that replayed the tour's promise
// after registration, with artwork from assets/images/1-3.webp and claims the
// product cannot support ("Ghana's Fastest P2P Platform", "Zero gas fees",
// "no fraud, no chargebacks"). A first-use journey cannot borrow credibility
// from a better tour elsewhere; the claims are gone with the pages.
//
// Contract preserved exactly as it was:
//   POST /users/onboarding/complete { primaryUseCase }
//   • success  → primary-phone verification (AzRoutes.verifyPhone);
//   • failure  → stay here, say so, offer retry. A failed completion call is
//                never treated as a completed setup.
//   • 'Later' posts the same call with a null use case, which is what the old
//     Skip button did: the field is useful, not a gate.
//
// Two-tone like the rest of the app (AzTwoToneFrame): the question sits on the
// upper tone with the marketplace doodles, the choices on the lower tone. While
// the launch edition is on, the goals offered are the ones the app opens with
// (Eat, Shop, Stay, Ride, Fuel and running a business); Remittances and
// Susu wait with the licence, so they are not offered. With the edition off the
// original four goals are back, exactly as they were.
//
// Not here, deliberately: no deposit prompt, no KYC at first login, no
// permissions. Phone verification follows on its own screen, and contacts and
// location are offered there as separate optional choices.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/username_form.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  String? _selectedUseCase;
  bool _isCompleting = false;

  /// The first question, for an account made with Google or Apple: nobody
  /// asked for a username yet. Answered, or left for later.
  bool _namePassed = false;

  static const _sell = 'Business';
  static const _friends = 'Friends';

  /// The goals offered while the launch edition is on: only what the app
  /// opens with. Nothing here needs a licence.
  static const List<_UseCase> _launchUseCases = <_UseCase>[
    _UseCase(
      icon: HugeIconsStroke.restaurant01,
      label: 'Eat',
      desc: 'Order food and book a table',
    ),
    _UseCase(
      icon: HugeIconsStroke.shoppingBag01,
      label: 'Shop',
      desc: 'Buy from shops near you',
    ),
    _UseCase(
      icon: HugeIconsStroke.bed,
      label: 'Stay',
      desc: 'Book hotels and rooms',
    ),
    _UseCase(
      icon: HugeIconsStroke.taxi,
      label: 'Ride',
      desc: 'Book a seat on a trip',
    ),
    _UseCase(
      icon: HugeIconsStroke.fuelStation,
      label: 'Fuel',
      desc: 'Find a station and its prices',
    ),
    _UseCase(
      icon: HugeIconsStroke.bubbleChat,
      label: _friends,
      desc: 'Chat with the people you know',
    ),
    _UseCase(
      icon: HugeIconsStroke.store01,
      label: _sell,
      desc: 'Take orders and payments',
    ),
  ];

  /// The full edition's goals, as they were before the launch edition (minus
  /// the retired P2P trading goal: the buy-and-sell board is gone).
  static const List<_UseCase> _fullUseCases = <_UseCase>[
    _UseCase(
      icon: HugeIconsStroke.piggyBank,
      label: 'Susu savings',
      desc: 'Save with a circle',
    ),
    _UseCase(
      icon: HugeIconsStroke.moneySend01,
      label: 'Remittances',
      desc: 'Send money home',
    ),
    _UseCase(
      icon: HugeIconsStroke.store01,
      label: _sell,
      desc: 'Take payments',
    ),
  ];

  Future<void> _completeOnboarding({String? useCase}) async {
    if (_isCompleting) return;
    setState(() => _isCompleting = true);

    try {
      // The injected client, not the global singleton: same request, but the
      // completion contract is reachable from a test without a live server.
      // Selling and chatting are not kinds of shop: the server knows the five
      // it can show first and refuses any other word.
      final shops = useCase != _sell && useCase != _friends;
      await ref.read(apiClientProvider).post('/users/onboarding/complete', {
        'primaryUseCase': shops ? useCase : null,
      });
      if (!mounted) return;
      await keepEntryCard(ref);
      if (!mounted) return;
      _goToPhoneStep(useCase);
    } catch (_) {
      // A failed completion call is NOT a completed setup. Telling the person
      // they are set up when the server never heard about it is the defect
      // this branch exists to remove.
      if (!mounted) return;
      setState(() => _isCompleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          'Could not save your setup. Check your connection.',
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () => _completeOnboarding(useCase: useCase),
          ),
        ),
      );
    }
  }

  /// After setup the next real step is the phone number, not a deposit form.
  /// From there somebody who came to sell opens their business, and somebody
  /// who came for friends sees who they know here.
  void _goToPhoneStep(String? useCase) => context.go(switch (useCase) {
    _sell => AzRoutes.verifyPhoneThenOpenBusiness,
    _friends => AzRoutes.verifyPhoneThenFriends,
    _ => AzRoutes.verifyPhone,
  });

  /// One question at a time, on one page: the username first.
  Widget _nameQuestion(AzTwoTone tone, String? name) => Column(
    key: const ValueKey('onboarding-name'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      UsernameForm(
        colors: tone.lower,
        start: usernameFromName(name),
        button: 'Continue',
        autofocus: false,
        onDone: () => setState(() => _namePassed = true),
      ),
      const SizedBox(height: 4),
      Center(
        child: TextButton(
          key: const ValueKey('username-later'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: tone.lowerSecondaryInk,
          ),
          onPressed: () => setState(() => _namePassed = true),
          child: const Text(
            'Decide later',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    ],
  );

  /// The next question comes in from the right as the last one goes.
  Widget _step(BuildContext context, Widget child) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (now, before) =>
        Stack(alignment: Alignment.topCenter, children: [...before, ?now]),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0.08, 0),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final launch = ref.watch(launchEditionProvider);
    final useCases = launch ? _launchUseCases : _fullUseCases;
    final (username, name) = ref.watch(
      authProvider.select((a) => (a.user?.username, a.user?.displayName)),
    );
    final naming = !_namePassed && mayChooseUsername(username);

    return Scaffold(
      body: AzTwoToneFrame(
        title: 'Welcome',
        showBack: false,
        doodles: DoodlePage.marketplace,
        scrollKey: const ValueKey('onboarding-scroll'),
        upper: (context, tone) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EntryCardDeck(busy: _isCompleting),
              const SizedBox(height: 14),
              // The step's own heading wraps at large text; the frame's
              // one-line title would clip it.
              Semantics(
                header: true,
                child: Text(
                  naming ? 'Choose your username' : 'Set up your account',
                  style: TextStyle(
                    color: tone.upper.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                naming
                    ? 'Friends find you by it. You can change it later.'
                    : 'What will you mostly use Azaman for? This decides what '
                          'we show you first. You can change it later.',
                style: TextStyle(
                  color: tone.upper.textSecondary,
                  fontSize: 15,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        lower: (context, tone) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: _step(
            context,
            naming
                ? _nameQuestion(tone, name)
                : Column(
                    key: const ValueKey('onboarding-use'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final useCase in useCases) ...[
                        _UseCaseTile(
                          useCase: useCase,
                          tone: tone,
                          selected: _selectedUseCase == useCase.label,
                          onTap: _isCompleting
                              ? null
                              : () => setState(
                                  () => _selectedUseCase = useCase.label,
                                ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _isCompleting || _selectedUseCase == null
                              ? null
                              : () => _completeOnboarding(
                                  useCase: _selectedUseCase,
                                ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: tone.lowerInk,
                            foregroundColor: tone.lowerFill,
                            disabledBackgroundColor: tone.lowerInk.withValues(
                              alpha: 0.22,
                            ),
                            disabledForegroundColor: tone.lowerFill.withValues(
                              alpha: 0.7,
                            ),
                            shape: ContinuousRectangleBorder(
                              borderRadius: BorderRadius.circular(40),
                            ),
                            elevation: 0,
                          ),
                          child: _isCompleting
                              ? AzTurning(color: tone.lowerFill)
                              : const Text(
                                  'Continue',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Center(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: tone.lowerSecondaryInk,
                          ),
                          onPressed: _isCompleting
                              ? null
                              : () => _completeOnboarding(),
                          child: Text(
                            'Decide later',
                            style: TextStyle(
                              color: tone.lowerSecondaryInk,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: Text(
                          'Next: confirm your phone number.',
                          style: TextStyle(
                            color: tone.lowerSecondaryInk,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _UseCaseTile extends StatelessWidget {
  const _UseCaseTile({
    required this.useCase,
    required this.tone,
    required this.selected,
    required this.onTap,
  });

  final _UseCase useCase;
  final AzTwoTone tone;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    return AzFrameCard(
      onTap: onTap,
      semanticLabel: '${useCase.label}. ${useCase.desc}',
      outline: selected ? ink : null,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Icon(
              useCase.icon,
              size: 24,
              color: selected ? ink : tone.lowerSecondaryInk,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    useCase.label,
                    style: TextStyle(
                      color: ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    useCase.desc,
                    style: TextStyle(
                      color: tone.lowerSecondaryInk,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(HugeIconsStroke.checkmarkCircle02, size: 22, color: ink),
          ],
        ),
      ),
    );
  }
}

class _UseCase {
  final IconData icon;
  final String label;
  final String desc;

  const _UseCase({required this.icon, required this.label, required this.desc});
}
