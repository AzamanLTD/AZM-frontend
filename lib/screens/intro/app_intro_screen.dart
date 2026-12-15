// =============================================================================
// AZAMAN — THE PUBLIC FIRST-LAUNCH TOUR
//
// TWO SEPARATE ONBOARDING CONCEPTS, deliberately kept apart:
//
//   (A) THIS — the public tour. It runs BEFORE login, is about the product
//       ("what Azaman is"), and its only state is a LOCAL flag on the device
//       ([IntroStore]). Skipping it is allowed and NEVER claims the signed-in
//       setup is complete, because this screen cannot reach the server at all:
//       it has no API client and no auth dependency.
//
//   (B) The authenticated setup (/onboarding), keyed on the backend's
//       onboardingCompleted / onboardingStep. That one is not touched here.
//
// FIVE PAGES, each with a scene drawn in code (intro_art.dart) on the upper
// tone and its words on the lower tone, in the app's two tones: the upper
// tone follows the mode (white in light, black in dark) and carries the
// page's doodles, thinning out before the lower tone, which follows the
// member's card colour. Pages turn with a liquid reveal (intro_liquid_turn
// .dart) by swipe or by the button. Skip and the last page's "Get started"
// both record the local flag. Get started goes on into the conversation that
// creates the account when sign-up is the conversation (Labs flag
// `conversation_onboarding`, forced on in the demo build; its steps turn the
// same way, see lib/widgets/liquid_turn); otherwise it goes to sign-in, as
// Skip always does, for someone who already has an account.
//
// Reduced motion (the OS setting or the app's own override): every scene is
// shown at rest, nothing moves, and a page change is a short plain fade.
//
// COPY RULES (owner): everything below must be true of the shipped product.
// No "bank-level security", no "guaranteed", no "100%" — the app holds money
// rails, and an unprovable absolute in a first-launch claim is a liability.
// Money is described in Ghana cedis, the canonical currency.
// =============================================================================
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/intro/intro_art.dart';
import 'package:azaman/screens/intro/intro_liquid_turn.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// One page of the public tour: a short promise, a plain sentence of what it
/// means, and a scene that shows it.
class IntroSlide {
  const IntroSlide({
    required this.headline,
    required this.body,
    required this.art,
    required this.artLabel,
    required this.doodles,
  });

  final String headline;
  final String body;
  final IntroArt art;

  /// What the scene shows, for screen readers.
  final String artLabel;

  /// The doodle pack on the page's upper tone.
  final DoodlePage doodles;
}

const List<IntroSlide> kIntroSlides = <IntroSlide>[
  IntroSlide(
    art: IntroArt.chat,
    doodles: DoodlePage.chat,
    headline: 'Your money, your people',
    body:
        'Chat with the people you already know and send them money in the '
        'same conversation. Every transfer stays in the chat as a card you '
        'can open.',
    artLabel: 'A chat message turning into a GH₵ 50.00 transfer card',
  ),
  IntroSlide(
    art: IntroArt.pay,
    doodles: DoodlePage.bills,
    headline: 'Pay anyone in cedi',
    body:
        'Your balance is held in Ghana cedis and shown exact. A payment shows '
        'a tick only once it is confirmed, never while it is still on its '
        'way.',
    artLabel:
        'GH₵ 20.00 travelling from one phone to another, then marked '
        'confirmed',
  ),
  IntroSlide(
    art: IntroArt.verticals,
    doodles: DoodlePage.marketplace,
    headline: 'Eat, Shop, Stay, Ride, Fuel',
    body:
        'Order food, buy from shops, book a room, take a coach and fill up in '
        'one marketplace. Every listing belongs to a business profile you can '
        'open before you pay.',
    artLabel: 'The five marketplace categories: Eat, Shop, Stay, Ride, Fuel',
  ),
  IntroSlide(
    art: IntroArt.susu,
    doodles: DoodlePage.susu,
    headline: 'Save together',
    body:
        'Start a Susu circle with people you trust. Everyone pays in on '
        'schedule, and the circle shows who has paid and whose turn it is.',
    artLabel: 'A Susu circle of six members filling slice by slice',
  ),
  IntroSlide(
    art: IntroArt.shield,
    doodles: DoodlePage.save,
    headline: 'Safe by design',
    body:
        'Verify your ID when you are ready and your account is tied to you. '
        'You approve every payment yourself, and every movement is written to '
        'one ledger you can read.',
    artLabel: 'A shield holding an identity card and a padlock',
  ),
];

/// How long one page's entrance and scene take to play.
const Duration kIntroScenePlay = Duration(milliseconds: 1800);

/// How far the incoming page's entrance and scene have played by the time a
/// turn completes: the words arrive while the page is revealed, and the scene
/// carries on from there.
const double kIntroSceneDuringTurn = 0.35;

class AppIntroScreen extends ConsumerStatefulWidget {
  const AppIntroScreen({super.key, this.store});

  /// Injected for tests; production uses the device flag.
  final IntroStore? store;

  @override
  ConsumerState<AppIntroScreen> createState() => _AppIntroScreenState();
}

class _AppIntroScreenState extends ConsumerState<AppIntroScreen>
    with TickerProviderStateMixin {
  int _index = 0;
  bool _leaving = false;

  /// The page being turned to, while a turn is under way.
  int? _target;
  bool _forward = true;
  double _anchorY = 0;
  double _dragDx = 0;
  bool _dragging = false;

  /// 0..1 across a page turn.
  late final AnimationController _turn = AnimationController(vsync: this);

  /// 0..1 across the current page's entrance and scene.
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: kIntroScenePlay,
  );

  bool _travel = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _travel = AzMotion.of(context).travel;
    if (!_started) {
      _started = true;
      _playScene();
    } else if (!_travel && _play.isAnimating) {
      _play.stop();
      _play.value = 1;
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    _play.dispose();
    super.dispose();
  }

  void _playScene({double from = 0}) {
    if (_travel) {
      _play.forward(from: from);
    } else {
      _play.value = 1;
    }
  }

  /// Leaves the tour and records that it has been seen.
  ///
  /// The flag is LOCAL and only local: this is the public tour, so it must
  /// never stand in for the authenticated setup's completion state.
  Future<void> _leave({required bool skipped}) async {
    // "Get started" goes into the conversation only where sign-up is the
    // conversation (the Labs flag, or the demo build); otherwise it goes to
    // sign-in like Skip.
    final to = !skipped && ref.read(conversationSignUpProvider)
        ? AzRoutes.welcome
        : AzRoutes.login;
    if (_leaving) return;
    setState(() => _leaving = true);
    try {
      await (widget.store ?? const IntroStore()).markSeen();
    } catch (_) {
      // A flag that could not be written only means the tour shows again
      // next launch; it must never trap the person here.
    }
    if (!mounted) return;
    // Where sign-up is the conversation, "Get started" goes on into it,
    // turning the page the same way. Otherwise, and for Skip, it goes to
    // sign-in, where someone who already has an account (or a session) carries
    // on and a new person signs up.
    context.go(to);
  }

  bool _inRange(int i) => i >= 0 && i < kIntroSlides.length;

  void _next(double anchorY) {
    if (_index >= kIntroSlides.length - 1) {
      _leave(skipped: false);
      return;
    }
    _turnTo(_index + 1, anchorY: anchorY);
  }

  void _turnTo(int target, {required double anchorY}) {
    if (_target != null || !_inRange(target)) return;
    setState(() {
      _target = target;
      _forward = target > _index;
      _anchorY = anchorY;
    });
    _turn.value = 0;
    _runTurn(1);
  }

  void _runTurn(double to) {
    final tokens = AzMotion.tokens(context);
    final distance = (to - _turn.value).abs();
    final duration = _travel
        ? tokens.page * math.max(distance, 0.25)
        : MotionTokens.control;
    _turn
        .animateTo(
          to,
          duration: duration,
          curve: _travel ? tokens.standard : Curves.linear,
        )
        .then((_) {
          if (!mounted) return;
          if (to >= 1) {
            _commit();
          } else {
            setState(() => _target = null);
          }
        });
  }

  void _commit() {
    final target = _target;
    if (target == null) return;
    setState(() {
      _index = target;
      _target = null;
    });
    _turn.value = 0;
    _playScene(from: kIntroSceneDuringTurn);
  }

  // ── Swipe ────────────────────────────────────────────────────────────────

  void _onDragStart(DragStartDetails d) {
    _dragging = _target == null && !_leaving;
    _dragDx = 0;
    _anchorY = d.localPosition.dy;
  }

  void _onDragUpdate(DragUpdateDetails d, double width) {
    if (!_dragging) return;
    _dragDx += d.delta.dx;
    if (_target == null && _dragDx.abs() > 2) {
      final target = _index + (_dragDx < 0 ? 1 : -1);
      if (!_inRange(target)) return;
      setState(() {
        _target = target;
        _forward = target > _index;
      });
    }
    if (_target == null) return;
    final along = _forward ? -_dragDx : _dragDx;
    if (_travel) {
      _anchorY = d.localPosition.dy;
      _turn.value = (along / width).clamp(0.0, 1.0);
    }
  }

  void _onDragEnd(DragEndDetails d, double width) {
    if (!_dragging) return;
    _dragging = false;
    if (_target == null) return;
    final v = d.velocity.pixelsPerSecond.dx;
    final flung = _forward ? v < -600 : v > 600;
    final along = (_forward ? -_dragDx : _dragDx) / width;
    if (along > 0.3 || (flung && along > 0)) {
      _runTurn(1);
    } else if (_travel) {
      _runTurn(0);
    } else {
      setState(() => _target = null);
    }
  }

  void _onDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    if (_target == null) return;
    if (_travel) {
      _runTurn(0);
    } else {
      setState(() => _target = null);
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // The tour is the first surface a person sees, so it must look like the
    // app they are about to use: the SAVED appearance and the APPLIED card
    // variant, read from the local provider (no network, no auth).
    final theme = ref.watch(themeProvider);
    final tone = AzTwoTone.of(theme);
    final dark = theme.colors.isDark;
    final cardPalette = kCardPalettes[theme.cardVariant]!;
    final palette = IntroArtPalette(
      dark: dark,
      ground: tone.upperFill,
      ink: tone.upper.textPrimary,
      inkSoft: tone.upper.textSecondary,
      surface: tone.chipFill,
      card: cardPalette,
      success: theme.colors.success,
    );
    final mq = MediaQuery.of(context);
    final largeText = mq.textScaler.scale(10) > 12.5;
    final buttonH = math.max(56.0, mq.textScaler.scale(15) * 1.35 + 22);
    final bottomReserve = 16 + 8 + 20 + buttonH + 16 + mq.padding.bottom;
    final topReserve = mq.padding.top + 56;
    final last = _index >= kIntroSlides.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: tone.lowerFill,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final upperH = (constraints.maxHeight * (largeText ? 0.4 : 0.46))
                .clamp(topReserve + 120, math.max(topReserve + 120, 470.0))
                .toDouble();

            Widget page(int i, {required double t}) => _IntroPage(
              slide: kIntroSlides[i],
              t: t,
              travel: _travel,
              tone: tone,
              palette: palette,
              upperH: upperH,
              topReserve: topReserve,
              bottomReserve: bottomReserve,
            );

            final pages = AnimatedBuilder(
              animation: Listenable.merge([_turn, _play]),
              builder: (context, _) {
                final target = _target;
                final p = _turn.value;
                final layers = <Widget>[
                  _layer(
                    key: ValueKey('intro-page-$_index'),
                    current: target == null,
                    progress: 1,
                    opacity: 1,
                    child: page(_index, t: _play.value),
                  ),
                ];
                if (target != null) {
                  if (_travel) {
                    layers.add(
                      IntroLiquidBand(
                        key: const ValueKey('intro-liquid-band'),
                        progress: p,
                        forward: _forward,
                        anchorY: _anchorY,
                        color: dark ? cardPalette.bright : cardPalette.mid,
                      ),
                    );
                  }
                  layers.add(
                    _layer(
                      key: ValueKey('intro-page-$target'),
                      current: false,
                      progress: _travel ? p : 1,
                      opacity: _travel ? 1 : p,
                      child: page(
                        target,
                        t: _travel ? kIntroSceneDuringTurn * p : 1,
                      ),
                    ),
                  );
                }
                return Stack(fit: StackFit.expand, children: layers);
              },
            );

            return Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: (d) => _onDragUpdate(d, width),
                  onHorizontalDragEnd: (d) => _onDragEnd(d, width),
                  onHorizontalDragCancel: _onDragCancel,
                  child: pages,
                ),
                // The brand: the real three-tier arch mark and the name, on the
                // upper tone, still while the pages turn.
                Positioned(
                  top: mq.padding.top + 12,
                  left: 24,
                  child: ExcludeSemantics(
                    child: Row(
                      key: const ValueKey('intro-brand'),
                      children: [
                        StaticAzamanMark(
                          size: 28,
                          color: tone.upper.textPrimary,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Azaman',
                          style: AzText.titleXl.copyWith(
                            color: tone.upper.textPrimary,
                            fontSize: 20,
                            height: 26 / 20,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: mq.padding.top + 4,
                  right: 8,
                  child: TextButton(
                    key: const ValueKey('intro-skip'),
                    onPressed: _leaving ? null : () => _leave(skipped: true),
                    style: TextButton.styleFrom(
                      foregroundColor: tone.upper.textSecondary,
                      minimumSize: const Size(64, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      textStyle: AzText.button.copyWith(
                        fontFamily: AzText.uiFamily,
                      ),
                    ),
                    child: const Text('Skip'),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      16,
                      24,
                      16 + mq.padding.bottom,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Dots(
                          count: kIntroSlides.length,
                          index: _target ?? _index,
                          active: tone.lower.textPrimary,
                          idle: tone.lowerSecondaryInk.withValues(alpha: 0.4),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: buttonH,
                          child: FilledButton(
                            key: const ValueKey('intro-next'),
                            onPressed: _leaving || _target != null
                                ? null
                                : () => _next(constraints.maxHeight - 60),
                            style: FilledButton.styleFrom(
                              backgroundColor: tone.lower.textPrimary,
                              foregroundColor: tone.lowerFill,
                              disabledBackgroundColor: tone.lower.textPrimary,
                              disabledForegroundColor: tone.lowerFill,
                              elevation: 0,
                              minimumSize: const Size(48, 48),
                              shape: ContinuousRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              textStyle: AzText.button.copyWith(
                                fontFamily: AzText.uiFamily,
                                fontSize: 15,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    last ? 'Get started' : 'Next',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  HugeIconsStroke.arrowRight01,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// One page in the turning stack. The wrappers are the same for every
  /// layer, so a page keeps its state when it goes from incoming to current.
  Widget _layer({
    required Key key,
    required bool current,
    required double progress,
    required double opacity,
    required Widget child,
  }) {
    return KeyedSubtree(
      key: key,
      child: ExcludeSemantics(
        excluding: !current,
        child: IgnorePointer(
          ignoring: !current,
          child: ClipPath(
            clipper: IntroLiquidClipper(
              progress: progress,
              forward: _forward,
              anchorY: _anchorY,
            ),
            child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
          ),
        ),
      ),
    );
  }
}

class _IntroPage extends StatelessWidget {
  const _IntroPage({
    required this.slide,
    required this.t,
    required this.travel,
    required this.tone,
    required this.palette,
    required this.upperH,
    required this.topReserve,
    required this.bottomReserve,
  });

  final IntroSlide slide;
  final double t;
  final bool travel;
  final AzTwoTone tone;
  final IntroArtPalette palette;
  final double upperH;
  final double topReserve;
  final double bottomReserve;

  /// Fraction of the scene clock at [ms] milliseconds.
  static double _at(Duration d) =>
      d.inMicroseconds / kIntroScenePlay.inMicroseconds;

  Widget _enter(int order, AzMotionTokens tokens, Widget child) {
    final start = _at(tokens.staggerAt(order * 2));
    final a = introInterval(
      t,
      start,
      start + _at(tokens.slow),
      tokens.decelerate,
    );
    return Opacity(
      opacity: a,
      child: Transform.translate(
        offset: Offset(0, travel ? 14 * (1 - a) : 0),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AzMotion.tokens(context);
    return ColoredBox(
      color: tone.lowerFill,
      child: Column(
        children: [
          SizedBox(
            height: upperH,
            child: ColoredBox(
              color: tone.upperFill,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AzDoodleWallpaper(
                    page: slide.doodles,
                    ink: tone.upper.textPrimary,
                    fadeBottom: AzTwoToneFrame.doodleFade,
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, topReserve, 16, 8),
                    child: IntroArtView(
                      art: slide.art,
                      t: t,
                      palette: palette,
                      semanticLabel: slide.artLabel,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: AzTwoToneFrame.blendHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [tone.upperFill, tone.lowerFill],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, 6, 24, bottomReserve),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _enter(
                      0,
                      tokens,
                      Semantics(
                        header: true,
                        child: Text(
                          slide.headline,
                          style: AzText.titleXl.copyWith(
                            color: tone.lower.textPrimary,
                            // Design direction 16 Dec: display 32/38, 700
                            // (no weight 800), -1 percent.
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            height: 38 / 32,
                            letterSpacing: -0.32,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _enter(
                      1,
                      tokens,
                      Text(
                        slide.body,
                        style: AzText.bodyL.copyWith(
                          color: tone.lowerSecondaryInk,
                          fontSize: 15,
                          height: 22 / 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.index,
    required this.active,
    required this.idle,
  });

  final int count;
  final int index;
  final Color active;
  final Color idle;

  @override
  Widget build(BuildContext context) {
    final tokens = AzMotion.tokens(context);
    return Semantics(
      label: 'Page ${index + 1} of $count',
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: AzMotion.duration(context, tokens.base),
                curve: tokens.decelerate,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == index ? 22 : 8,
                height: 8,
                decoration: ShapeDecoration(
                  color: i == index ? active : idle,
                  shape: const StadiumBorder(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
