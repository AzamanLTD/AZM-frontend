// =============================================================================
// THE DECK OF CARDS ON EVERY PAGE BEFORE HOME
//
// The same three cards stand at the top of every sign-up and sign-in page. A
// card picked on one page is in front on the next one, and after signing in it
// flies to its place on Home (WelcomeCardFlight).
//
// It is alive. Every few seconds one of the cards slides, leans or is tapped
// back into line, as if somebody nudged the pile; the moves and the waits
// differ, so it never ticks like a clock. A finger on it nudges it too, and the
// front card can be taken: it goes with the finger and is thrown off the pile,
// or springs back when it is let go of too soon.
//
//   Full   all of the moves, and the printed card travels when it is changed
//   Lite   one small lean now and then, changes fade
//   Still  nothing moves, a swipe just changes the card; reduced motion is
//          always Still
//
// It rests, with no timer and no frames, while somebody types, while another
// page or sheet covers it, while it is scrolled away and while the app is in
// the background.
//
// With the keyboard up, or on a small phone, the deck is drawn smaller. It is
// never taken away, and it never takes the room a field needs.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/onboarding_conversation/conversation_animation.dart'
    show StaticAzamanMark;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_still.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/home/welcome_card_flight.dart';

/// The card picked on the pages before Home, until it is kept with
/// [keepEntryCard]. Null: nothing was picked, the wallet's own card shows.
final entryCardProvider = StateProvider<BalanceCardVariant?>((ref) => null);

/// Makes the picked card the wallet's card. False when the phone could not
/// store it; the card is still the one in use until the app closes.
Future<bool> keepEntryCard(WidgetRef ref) async {
  final card = ref.read(entryCardProvider);
  if (card == null) return true;
  final theme = ref.read(themeProvider);
  final picked = ref.read(entryCardProvider.notifier);
  try {
    await theme.setCardVariant(card);
    return true;
  } catch (_) {
    return false;
  } finally {
    picked.state = null;
  }
}

/// The inks a card is printed with.
PrintInks entryCardInks(BalanceCardVariant variant) {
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

Color _dotOf(BalanceCardVariant variant, PrintInks inks) =>
    variant == BalanceCardVariant.night ? inks.ground : inks.highlight;

/// How much of the page the deck may take.
enum EntryDeckRoom {
  /// The welcome page, where the deck is the picture.
  welcome,

  /// A page with something to read or fill in under it.
  page,

  /// Beside the name on the tour, whose pages have their own pictures.
  brand,
}

class EntryCardDeck extends ConsumerStatefulWidget {
  const EntryCardDeck({
    super.key,
    this.room = EntryDeckRoom.page,
    this.choosing = true,
    this.arrows = false,
    this.busy = false,
  });

  final EntryDeckRoom room;

  /// Whether a swipe puts the next card in front. Off where the page is about
  /// something else, such as a new password; a touch still nudges the deck.
  final bool choosing;

  /// The previous and next buttons, with the card's name between them.
  final bool arrows;

  /// While true the card cannot be changed, for example during a sign-in.
  final bool busy;

  static const double keyboardLeast = 44;

  /// The deck's height with [free] height left above the keyboard.
  static double heightFor(
    EntryDeckRoom room, {
    required double free,
    required bool keyboard,
  }) {
    if (room == EntryDeckRoom.brand) return 40;
    if (keyboard) return (free * .2).clamp(keyboardLeast, 96.0);
    return room == EntryDeckRoom.welcome
        ? (free * .27).clamp(96.0, 207.0)
        : (free * .18).clamp(84.0, 140.0);
  }

  @override
  ConsumerState<EntryCardDeck> createState() => EntryCardDeckState();
}

class EntryCardDeckState extends ConsumerState<EntryCardDeck>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _cardSize = Size(202, 126);
  static const _board = Size(264, 180);
  static const _prints = [
    BalanceCardVariant.night,
    BalanceCardVariant.riso,
    BalanceCardVariant.cyan,
    BalanceCardVariant.tide,
  ];

  /// The waits between two nudges. Uneven on purpose.
  static const _waits = [4200, 6100, 4900, 7300, 5400];
  static const _liteWait = 9000;

  final _frontCardKey = GlobalKey(debugLabel: 'entry-front-card');
  late final AnimationController _nudge = AnimationController(
    vsync: this,
    value: 1,
  );

  /// How far the front card is from the pile, on the board.
  late final _held = AnimationController.unbounded(vsync: this);

  /// The card that was thrown off, on its way out over the new one.
  late final _thrown = AnimationController.unbounded(vsync: this);
  BalanceCardVariant? _thrownCard;
  final _boardKey = GlobalKey(debugLabel: 'entry-board');
  Timer? _wait;
  ScrollPosition? _watched;
  int _turn = 0;
  _Move _move = _Move.slideLeft;
  double _side = 1;

  int _direction = 1;
  double _drag = 0;

  AzTier _tier = AzTier.still;
  bool _typing = false;
  bool _keyboard = false;
  bool _away = false;

  /// Whether a nudge is planned, for tests.
  @visibleForTesting
  bool get isWaiting => _wait?.isActive ?? false;

  /// Whether the cards are being nudged right now, for tests.
  @visibleForTesting
  bool get isMoving => _nudge.isAnimating;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final app = binding.lifecycleState;
    _away = app != null && app != AppLifecycleState.resumed;
    FocusManager.instance.addListener(_onFocus);
    _typing = _isTyping();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = View.of(context).viewInsets.bottom > 0;
    _plan();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _unwatch();
    FocusManager.instance.removeListener(_onFocus);
    WidgetsBinding.instance.removeObserver(this);
    _nudge.dispose();
    _held.dispose();
    _thrown.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    // Read from the view: inside a Scaffold the page's own MediaQuery no
    // longer says how much the keyboard takes.
    setState(() => _keyboard = View.of(context).viewInsets.bottom > 0);
    _plan();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (away == _away) return;
    _away = away;
    _plan();
  }

  static bool _isTyping() =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>() !=
      null;

  void _onFocus() {
    final typing = _isTyping();
    if (typing == _typing) return;
    _typing = typing;
    if (mounted) _plan();
  }

  // ── Alive ────────────────────────────────────────────────────────────────

  bool get _mayMove =>
      _tier != AzTier.still &&
      !_typing &&
      !_keyboard &&
      !_away &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.isCurrentOf(context) ?? true);

  void _plan() {
    _wait?.cancel();
    _wait = null;
    _unwatch();
    _tier = azTierOf(context, ref);
    if (!_mayMove) {
      // A nudge under way settles at once instead of stopping halfway.
      if (_nudge.isAnimating) {
        _tier == AzTier.still
            ? _nudge.value = 1
            : _nudge.animateTo(1, duration: const Duration(milliseconds: 120));
      }
      return;
    }
    final wait = _tier == AzTier.full
        ? _waits[_turn % _waits.length]
        : _liteWait;
    _wait = Timer(Duration(milliseconds: wait), _nudgeByItself);
  }

  void _nudgeByItself() {
    _wait = null;
    if (!mounted) return;
    if (!_onScreen()) {
      // Scrolled away: nothing runs until the page is scrolled again.
      final position = Scrollable.maybeOf(context)?.position;
      if (position != null) {
        _watched = position..addListener(_onScrolled);
        return;
      }
    } else {
      const moves = _Move.byItself;
      _play(_tier == AzTier.full ? moves[_turn % moves.length] : _Move.lean);
      _turn++;
    }
    _plan();
  }

  void _onScrolled() {
    if (_onScreen()) _plan();
  }

  void _unwatch() {
    _watched?.removeListener(_onScrolled);
    _watched = null;
  }

  bool _onScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final position = Scrollable.maybeOf(context)?.position;
    final area = position?.context.notificationContext?.findRenderObject();
    final window = area is RenderBox && area.hasSize
        ? area.localToGlobal(Offset.zero) & area.size
        : Offset.zero & MediaQuery.sizeOf(context);
    return window.overlaps(box.localToGlobal(Offset.zero) & box.size);
  }

  void _play(_Move move, {double side = 1}) {
    if (_tier == AzTier.still) return;
    _move = move;
    _side = side;
    _nudge
      ..duration = Duration(
        milliseconds: _tier == AzTier.full ? move.millis : 420,
      )
      ..forward(from: 0);
  }

  void _onTouch(TapDownDetails d) {
    if (_tier == AzTier.still || _typing || _keyboard) return;
    final width = (context.findRenderObject()! as RenderBox).size.width;
    _play(_Move.touched, side: d.localPosition.dx < width / 2 ? -1 : 1);
    _plan();
  }

  // ── The chosen card ──────────────────────────────────────────────────────

  BalanceCardVariant get _card =>
      ref.read(entryCardProvider) ?? ref.read(themeProvider).cardVariant;

  void _change(int direction) {
    if (widget.busy || !widget.choosing) return;
    final saved = ref.read(themeProvider).cardVariant;
    // Somebody coming back keeps their own card in the deck.
    final deck = _prints.contains(saved) ? _prints : [saved, ..._prints];
    final index = deck.indexOf(_card);
    _direction = direction;
    ref.read(entryCardProvider.notifier).state =
        deck[(index + direction) % deck.length];
    _plan();
  }

  /// What one point of the board is on the screen.
  double get _scale {
    final board = _boardKey.currentContext?.findRenderObject();
    if (board is! RenderBox || !board.hasSize) return 1;
    final shown = MatrixUtils.transformRect(
      board.getTransformTo(null),
      Offset.zero & board.size,
    );
    final scale = shown.width / board.size.width;
    return scale > 0 ? scale : 1;
  }

  void _take(DragStartDetails d) {
    _drag = 0;
    _held.stop();
    _wait?.cancel();
  }

  void _carry(DragUpdateDetails d) {
    _drag += d.delta.dx;
    if (_tier == AzTier.still) return;
    // During a sign-in the card stays; it only gives a little.
    _held.value += d.delta.dx / _scale * (widget.busy ? .15 : 1);
  }

  void _letGo(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    final landing = azLanding(_drag, speed);
    final changes = !widget.busy && landing.abs() > 34;
    if (changes) {
      final direction = landing < 0 ? 1 : -1;
      AzamanHaptics.selection();
      if (_tier != AzTier.still) _throw(-direction.toDouble(), speed / _scale);
      _change(direction);
    } else {
      _backOnThePile(speed / _scale);
    }
  }

  void _backOnThePile([double speed = 0]) {
    if (_held.value != 0) {
      _held.release(0, velocity: speed, response: .40, damping: .68);
    }
    _plan();
  }

  void _throw(double side, double speed) {
    _thrownCard = _card;
    _thrown.value = _held.value;
    _held.value = 0;
    _thrown
        .release(side * 330, velocity: speed, response: .5, damping: 1)
        .whenCompleteOrCancel(() {
          if (mounted && !_thrown.isAnimating) {
            setState(() => _thrownCard = null);
          }
        });
  }

  /// Lifts the card off this page; Home's wallet takes it in. Call it right
  /// before going to Home. Only Full flies.
  void sendHome() {
    if (azTierOf(context, ref) != AzTier.full) return;
    final box = _frontCardKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final variant = _card;
    WelcomeCardFlight.launch(
      overlay: Overlay.of(context, rootOverlay: true),
      from: MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      ),
      variant: variant,
      face: FittedBox(fit: BoxFit.fill, child: _face(variant)),
    );
  }

  // ── Drawing ──────────────────────────────────────────────────────────────

  /// The print under [child]. A picture while it rests, sharp enough for the
  /// wallet's size, which is larger than the size it is laid out at.
  Widget _printed(Color dot, double travel, Widget child) => Stack(
    fit: StackFit.expand,
    children: [
      AzStill(
        sharpness: 1.7,
        child: CustomPaint(painter: WelcomePrintPainter(dot, travel)),
      ),
      child,
    ],
  );

  /// [child] moved by the nudge, as the card at [place] in the pile.
  Widget _nudged(_Place place, Widget child) => AnimatedBuilder(
    animation: _nudge,
    child: child,
    builder: (context, child) {
      final pose = _move.pose(
        place,
        _nudge.value,
        _side,
        _tier == AzTier.full ? 1 : .5,
      );
      return Transform.translate(
        offset: pose.offset,
        child: Transform.rotate(angle: pose.angle, child: child),
      );
    },
  );

  Widget _cards(BalanceCardVariant variant, AzTier tier, Duration duration) {
    final inks = entryCardInks(variant);
    final dot = _dotOf(variant, inks);
    // The card that comes to the front lies under the one going away, so it is
    // solid from the start: a colour halfway between two cards looks like dirt.
    final solid = tier == AzTier.full;
    Widget card(Color color, Widget child, {bool front = false}) =>
        AnimatedContainer(
          duration: front && solid ? Duration.zero : duration,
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
    return TweenAnimationBuilder<double>(
      key: ValueKey(variant),
      tween: Tween(begin: tier == AzTier.still ? 1 : 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, p, child) {
        final travel = tier == AzTier.full ? 1 - p : 0.0;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.translate(
              offset: const Offset(-13, -6),
              child: _nudged(
                _Place.left,
                Transform.rotate(
                  angle: -.20 - travel * .11,
                  child: card(
                    variant == BalanceCardVariant.night
                        ? inks.highlight
                        : inks.signal,
                    const SizedBox.expand(),
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(13, -6),
              child: _nudged(
                _Place.right,
                Transform.rotate(
                  angle: .19 + travel * .11,
                  child: card(dot, const SizedBox.expand()),
                ),
              ),
            ),
            Transform.translate(
              offset: Offset(16 * _direction * travel, 9 * travel),
              child: _nudged(
                _Place.front,
                _carried(
                  _held,
                  Transform.rotate(
                    angle: .07 * _direction * travel,
                    child: Opacity(
                      key: _frontCardKey,
                      opacity: solid ? 1 : .55 + .45 * p,
                      child: card(
                        front: true,
                        inks.body,
                        _printed(
                          dot,
                          travel,
                          Center(
                            child: Transform.scale(
                              scale: 1 - travel * .28,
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
            ),
            if (_thrownCard case final gone?)
              IgnorePointer(child: _carried(_thrown, _face(gone))),
          ],
        );
      },
    );
  }

  /// [child] where the finger, or the spring after it, has taken it.
  Widget _carried(AnimationController at, Widget child) => AnimatedBuilder(
    animation: at,
    child: child,
    builder: (context, child) {
      final x = at.value;
      return Transform.translate(
        offset: Offset(x, x.abs() * .07),
        child: Transform.rotate(
          angle: (x * .0016).clamp(-.36, .36),
          child: Opacity(
            opacity: (1.9 - x.abs() / 150).clamp(0.0, 1.0),
            child: child,
          ),
        ),
      );
    },
  );

  /// A whole card at rest.
  Widget _face(BalanceCardVariant variant) {
    final inks = entryCardInks(variant);
    return Container(
      width: _cardSize.width,
      height: _cardSize.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: inks.body,
        borderRadius: BorderRadius.circular(22),
      ),
      child: _printed(
        _dotOf(variant, inks),
        0,
        Center(child: StaticAzamanMark(size: 57, color: inks.paper)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tier = azTierOf(context, ref);
    if (tier != _tier) {
      // The speed of the phone is known a moment after the first page shows.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _plan();
      });
    }
    final duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 460),
      AzTier.lite => const Duration(milliseconds: 170),
      AzTier.still => Duration.zero,
    };
    final saved = ref.watch(themeProvider).cardVariant;
    final variant = ref.watch(entryCardProvider) ?? saved;
    final view = View.of(context);
    final height = EntryCardDeck.heightFor(
      widget.room,
      free:
          MediaQuery.sizeOf(context).height -
          (view.viewInsets.bottom + view.viewPadding.top) /
              view.devicePixelRatio,
      keyboard: _keyboard,
    );
    final brand = widget.room == EntryDeckRoom.brand;

    // Drawn on one board and scaled to the room there is.
    Widget deck = AnimatedContainer(
      duration: tier == AzTier.still
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      height: height,
      width: brand ? height * _board.aspectRatio : double.infinity,
      child: RepaintBoundary(
        child: FittedBox(
          child: SizedBox.fromSize(
            key: _boardKey,
            size: _board,
            child: _cards(variant, tier, duration),
          ),
        ),
      ),
    );
    if (brand) {
      // The tour's own swipes go through it.
      deck = IgnorePointer(child: deck);
    } else {
      final choosing = widget.choosing;
      deck = GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: _onTouch,
        onHorizontalDragStart: choosing ? _take : null,
        onHorizontalDragUpdate: choosing ? _carry : null,
        onHorizontalDragEnd: choosing ? _letGo : null,
        onHorizontalDragCancel: choosing ? _backOnThePile : null,
        child: deck,
      );
    }
    return Column(
      key: const Key('welcome-deck'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: deck),
        if (widget.arrows && !_keyboard) _controls(variant),
      ],
    );
  }

  Widget _controls(BalanceCardVariant variant) {
    final ink = ref.watch(themeProvider).colors.textPrimary;
    Widget arrow(int dir) => IconButton(
      tooltip: dir < 0 ? 'Previous card' : 'Next card',
      visualDensity: VisualDensity.standard,
      onPressed: widget.busy
          ? null
          : () {
              if (_tier == AzTier.full) _throw(-dir.toDouble(), 0);
              _change(dir);
            },
      icon: Icon(
        dir < 0 ? HugeIconsStroke.arrowLeft01 : HugeIconsStroke.arrowRight01,
        size: 19,
        color: ink,
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        arrow(-1),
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
                    color: ink,
                  ),
                ),
              ),
            ),
          ),
        ),
        arrow(1),
      ],
    );
  }
}

enum _Place { left, right, front }

typedef _Pose = ({Offset offset, double angle});

/// The ways the pile is nudged. Each starts and ends where the cards rest.
enum _Move {
  /// The card at the back left slides out a little and is pushed in again.
  slideLeft(900),

  /// Two fingers tap the front card into line.
  tap(620),

  /// The whole pile is shaken once.
  shake(760),

  slideRight(900),

  /// The cards open like a hand and close.
  fan(1100),

  /// The one small move of Lite.
  lean(420),

  /// The pile gives way under a finger.
  touched(460);

  const _Move(this.millis);
  final int millis;

  static const byItself = [slideLeft, tap, shake, slideRight, fan];

  _Pose pose(_Place place, double t, double side, double strength) {
    if (t <= 0 || t >= 1) return (offset: Offset.zero, angle: 0);
    final out = math.sin(math.pi * Curves.easeOut.transform(t)) * strength;
    final front = place == _Place.front;
    final hand = place == _Place.left ? -1.0 : 1.0;
    _Pose at(double dx, double dy, double angle) =>
        (offset: Offset(dx * out, dy * out), angle: angle * out);
    switch (this) {
      case slideLeft:
        if (place == _Place.left) return at(-15, 3, -.06);
        return front ? at(3, 0, .014) : at(0, 0, 0);
      case slideRight:
        if (place == _Place.right) return at(15, 3, .06);
        return front ? at(-3, 0, -.014) : at(0, 0, 0);
      case tap:
        return front ? at(0, -8, -.032) : at(0, 2, hand * .012);
      case fan:
        return front ? at(0, 4, 0) : at(hand * 9, -2, hand * .085);
      case lean:
        return front ? at(0, -3, .024) : at(0, 0, 0);
      case touched:
        return front
            ? at(side * 5, 4, side * .045)
            : at(hand * 5, -2, hand * .05);
      case shake:
        // Dies out, and starts from rest.
        final wave =
            math.sin(t * math.pi * 6 + (front ? 0 : hand * .7)) *
            (1 - t) *
            math.min(1, t * 6) *
            strength;
        return (offset: Offset(wave * 4, 0), angle: wave * .04);
    }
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
