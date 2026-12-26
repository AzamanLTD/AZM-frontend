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
// The public story uses local illustrations and never needs a session.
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

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/intro/intro_art.dart';
import 'package:azaman/screens/intro/intro_liquid_turn.dart';
import 'package:azaman/services/intro_store.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/balance_card_brand.dart';

import 'package:azaman/widgets/entry/entry_card_deck.dart';
import 'package:azaman/widgets/entry/less_movement_link.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// One page of the public tour: a short promise, a plain sentence of what it
/// means, and a scene that shows it.
class IntroSlide {
  const IntroSlide({
    required this.headline,
    required this.body,
    required this.art,
    required this.artLabel,
    required this.cue,
  });

  final String headline;
  final String body;
  final IntroArt art;

  /// What the scene shows, for screen readers.
  final String artLabel;

  final String cue;
}

const List<IntroSlide> kIntroSlides = <IntroSlide>[
  IntroSlide(
    art: IntroArt.chat,
    cue: 'Friday plans?',
    headline: 'Bring your people together.',
    body: 'Start a chat, send a sticker and make a plan with friends.',
    artLabel: 'Ama and Kojo share a sticker across a trail of messages',
  ),
  IntroSlide(
    art: IntroArt.pay,
    cue: 'Splitting dinner?',
    headline: 'Keep the receipt in the chat.',
    body:
        'Share proof of the exact amount in Ghana cedis. The recipient checks it before confirming.',
    artLabel: 'Example chat. A friend checks a receipt for 20 Ghana cedis.',
  ),
  IntroSlide(
    art: IntroArt.verticals,
    cue: 'Where to next?',
    headline: 'Eat, Shop, Stay, Ride, Fuel',
    body: 'Explore the marketplace. Open a business to see what it offers.',
    artLabel: 'The five marketplace categories: Eat, Shop, Stay, Ride, Fuel',
  ),
  IntroSlide(
    art: IntroArt.group,
    cue: 'Plans for the weekend?',
    headline: 'Get the group talking.',
    body: 'Keep friends, work and marketplace chats together in one inbox.',
    artLabel: 'Six friends gather around a group chat',
  ),
  IntroSlide(
    art: IntroArt.network,
    cue: 'Ready to join?',
    headline: 'Keep your account yours.',
    body: 'Keep your sign-in code private. Never share it in a chat.',
    artLabel: 'Connected dots form the two halves of a brain',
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
  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    try {
      await (widget.store ?? const IntroStore()).markSeen();
    } catch (_) {
      // A flag that could not be written only means the tour shows again
      // next launch; it must never trap the person here.
    }
    if (!mounted) return;
    context.go(AzRoutes.login);
  }

  bool _inRange(int i) => i >= 0 && i < kIntroSlides.length;

  void _next(double anchorY) {
    if (_index >= kIntroSlides.length - 1) {
      _leave();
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

  /// [speed], in pages per second, is what a finger left behind; without it the
  /// page turns by the button.
  void _runTurn(double to, {double? speed, double width = 1}) {
    final tokens = AzMotion.tokens(context);
    final distance = (to - _turn.value).abs();
    final duration = _travel
        ? tokens.page * math.max(distance, 0.25)
        : MotionTokens.control;
    final turning = speed != null && _travel
        ? _turn.release(
            to,
            velocity: speed,
            response: .56,
            damping: 1,
            point: 1 / width,
          )
        : _turn.animateTo(
            to,
            duration: duration,
            curve: _travel ? tokens.standard : Curves.linear,
          );
    turning.then((_) {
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
    final speed = (_forward ? -v : v) / width;
    if (along > 0.3 || (flung && along > 0)) {
      _runTurn(1, speed: speed, width: width);
    } else if (_travel) {
      _runTurn(0, speed: speed, width: width);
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
    final full = azTierOf(context, ref) == AzTier.full;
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
    // "Less movement" stands under Skip, only where the phone asks for it.
    final topReserve = mq.padding.top + (LessMovementLink.isNeeded ? 96 : 56);
    final last = _index >= kIntroSlides.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: tone.upperFill,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final upperH = (constraints.maxHeight * (largeText ? 0.35 : 0.51))
                .clamp(topReserve + 120, math.max(topReserve + 120, 470.0))
                .toDouble();

            Widget page(int i, {required double t}) => _IntroPage(
              slide: kIntroSlides[i],
              t: full ? t : 1,
              travel: _travel && full,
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
                  if (_travel && full) {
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
                      progress: _travel && full ? p : 1,
                      opacity: _travel && full ? 1 : p,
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
                // The brand: the deck of cards with the three-tier arch mark, and
                // the name, on the upper tone, in place while the pages turn.
                Positioned(
                  top: mq.padding.top + 8,
                  left: 20,
                  child: ExcludeSemantics(
                    child: Row(
                      key: const ValueKey('intro-brand'),
                      children: [
                        const EntryCardDeck(
                          room: EntryDeckRoom.brand,
                          choosing: false,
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
                    onPressed: _leaving ? null : _leave,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.standard,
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
                  top: mq.padding.top + 48,
                  right: 8,
                  child: LessMovementLink(color: tone.upper.textSecondary),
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
                          active: tone.upper.textPrimary,
                          idle: tone.upper.textSecondary.withValues(alpha: 0.4),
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
                              backgroundColor: tone.upper.textPrimary,
                              foregroundColor: tone.upperFill,
                              disabledBackgroundColor: tone.upper.textPrimary,
                              disabledForegroundColor: tone.upperFill,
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

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final rise = introInterval(t, .12, .53, Curves.easeOutCubic);
    final head = AzText.titleXl.copyWith(
      color: ink,
      fontSize: 38,
      height: 1.06,
      letterSpacing: -1.4,
      fontWeight: FontWeight.w700,
    );
    final words = slide.headline.split(' ');
    return ColoredBox(
      color: tone.upperFill,
      child: Column(
        children: [
          SizedBox(
            height: upperH,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, topReserve, 12, 0),
              child: IntroArtView(
                art: slide.art,
                t: t,
                palette: palette,
                semanticLabel: slide.artLabel,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomReserve),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(26, 8, 26, 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Transform.translate(
                          offset: Offset(0, travel ? 14 * (1 - rise) : 0),
                          child: Text(
                            slide.cue,
                            style: AzText.bodyL.copyWith(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              color: Color.lerp(
                                ink,
                                tone.upper.textSecondary,
                                rise,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Semantics(
                          header: true,
                          label: slide.headline,
                          excludeSemantics: true,
                          child: t >= .8
                              ? Text(slide.headline, style: head)
                              : Text.rich(
                                  TextSpan(
                                    style: head,
                                    children: [
                                      for (var i = 0; i < words.length; i++)
                                        TextSpan(
                                          text:
                                              words[i] +
                                              (i == words.length - 1
                                                  ? ''
                                                  : ' '),
                                          style: TextStyle(
                                            color: ink.withValues(
                                              alpha: introInterval(
                                                t,
                                                .23 + .39 * i / words.length,
                                                .41 + .39 * i / words.length,
                                                Curves.easeOut,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                        ),
                        const SizedBox(height: 14),
                        Opacity(
                          opacity: introInterval(t, .65, .9),
                          child: Text(
                            slide.body,
                            style: AzText.bodyL.copyWith(
                              color: tone.upper.textSecondary,
                              fontSize: 16,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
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
