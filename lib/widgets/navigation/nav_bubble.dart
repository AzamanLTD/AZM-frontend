// =============================================================================
// AZAMAN — THE BOTTOM BAR'S ONE BUBBLE
//
//   Chat  ·  the launcher  ·  Marketplace
//
// The launcher is the Home button and stands in the middle, inside the same
// bubble as the other two (owner, 25 Dec 2026; Agent's Brain 45).
//
//   Tap    the lowest tier of the mark fills, the preview comes up a little,
//          and the person is Home. Nothing is ever asked.
//   Hold   the bubble stretches up over the finger, the three tiers fill from
//          the bottom, and the actions open. While money is locked the
//          person's own check comes first, then the actions by themselves.
//
// Letting go before it is full is a tap. Sliding away is nothing. Once the
// actions are up the finger may slide to one and let go on it.
//
// The finger covers the button, so what is happening shows above it, like the
// key preview of a phone keyboard.
//
// Full stretches with a little spring. Lite travels without the spring. Still
// (and reduced motion) shows the preview at once and changes tier by tier. The
// time to hold is the same in all three.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/launcher_habits.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/home/launcher_lock_painter.dart';
import 'package:azaman/widgets/home/plus_action_launcher.dart';
import 'package:azaman/widgets/navigation/nav_bubble_outline.dart';

/// How long the finger rests before a press stops being a tap in the making
/// and the preview goes all the way up.
const Duration kNavHoldStarts = Duration(milliseconds: 170);

/// From the finger going down until the mark is full.
const Duration kNavHold = Duration(milliseconds: 600);

enum _Press { none, down, holding, full }

class NavBubble extends ConsumerStatefulWidget {
  const NavBubble({
    super.key,
    required this.width,
    required this.barHeight,
    required this.atHome,
    required this.onHome,
    required this.left,
    required this.right,
    this.launcher,
    this.holdFor,
    this.onHoldWithoutActions,
    this.spread = 1,
    this.launcherDx = 0,
    this.opacity = 1,
  });

  /// The full width of the bubble when it is open.
  final double width;
  final double barHeight;
  final bool atHome;

  /// A tap on the launcher, also when already Home.
  final VoidCallback onHome;

  final Widget left;
  final Widget right;

  /// Null where there are no actions to open.
  final PlusLauncherController? launcher;

  /// What holding is for, in words: "send". Null = no line.
  final String? holdFor;

  /// What a hold does when there are no actions (the assistant).
  final VoidCallback? onHoldWithoutActions;

  /// 1 = the whole bar, 0 = closed into the launcher. The two buttons come
  /// out of the mark as it opens.
  final double spread;
  final double launcherDx;

  /// Resting distance between the launcher and either side button.
  static double reach(double width, double bar) => width / 2 - bar / 2 - 9;

  final double opacity;

  @override
  ConsumerState<NavBubble> createState() => _NavBubbleState();
}

class _NavBubbleState extends ConsumerState<NavBubble>
    with TickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(
    vsync: this,
    lowerBound: 0,
    upperBound: 1.2,
    value: 0,
  );
  late final AnimationController _fill = AnimationController(
    vsync: this,
    value: _restingFill,
  );

  _Press _press = _Press.none;
  int? _pointer;
  Offset _origin = Offset.zero;
  bool _closing = false;
  Timer? _startsHolding;
  Timer? _becomesFull;
  Timer? _opens;
  int _ticks = 0;

  /// On Home the lowest tier stays filled: that is how the bar says where the
  /// person is.
  double get _restingFill => widget.atHome ? 1 / 3 : 0;

  bool get _canHold =>
      widget.launcher != null || widget.onHoldWithoutActions != null;

  bool _travel = true;
  AzTier _tier = AzTier.lite;
  bool get _still => !_travel || _tier == AzTier.still;

  bool get _open => widget.launcher?.isOpen ?? false;

  @override
  void initState() {
    super.initState();
    widget.launcher?.addListener(_onLauncher);
    _fill.addListener(_onFill);
  }

  @override
  void didUpdateWidget(NavBubble old) {
    super.didUpdateWidget(old);
    if (old.launcher != widget.launcher) {
      old.launcher?.removeListener(_onLauncher);
      widget.launcher?.addListener(_onLauncher);
    }
    if (old.atHome != widget.atHome && _press == _Press.none && !_open) {
      _toFill(_restingFill, MotionTokens.control);
    }
  }

  @override
  void dispose() {
    widget.launcher?.removeListener(_onLauncher);
    _stopTimers();
    _rise.dispose();
    _fill.dispose();
    super.dispose();
  }

  void _onLauncher() {
    if (!mounted) return;
    setState(() {});
    if (!_open && _press != _Press.full) {
      _toFill(_restingFill, MotionTokens.standard);
    }
  }

  /// A small tick in the hand as each tier fills.
  void _onFill() {
    if (_press != _Press.holding) return;
    final tiers = (_fill.value * 3 + 0.001).floor();
    if (tiers <= _ticks) return;
    _ticks = tiers;
    if (tiers < 3) AzamanHaptics.selection();
  }

  void _stopTimers() {
    _startsHolding?.cancel();
    _becomesFull?.cancel();
    _opens?.cancel();
  }

  void _toRise(double to, Duration time, [Curve curve = Curves.easeOutCubic]) {
    if (_still) {
      _rise.value = to;
    } else {
      _rise.animateTo(to, duration: time, curve: curve);
    }
  }

  void _toFill(double to, Duration time, [Curve curve = Curves.easeOut]) {
    if (_still && _press != _Press.holding) {
      _fill.value = to;
    } else {
      _fill.animateTo(to, duration: time, curve: curve);
    }
  }

  // ── The finger ─────────────────────────────────────────────────────────────

  void _down(PointerDownEvent e) {
    if (_pointer != null || widget.spread < 0.9) return;
    _pointer = e.pointer;
    _origin = e.position;
    if (_open) {
      _closing = true;
      return;
    }
    _stopTimers();
    _press = _Press.down;
    _ticks = 1;
    _fill.value = 0;
    _toRise(0.5, const Duration(milliseconds: 130));
    _toFill(1 / 3, const Duration(milliseconds: 150));
    if (!_canHold) return;
    _startsHolding = Timer(kNavHoldStarts, _startHolding);
    _becomesFull = Timer(kNavHold, _full);
  }

  void _startHolding() {
    if (!mounted || _press != _Press.down) return;
    setState(() => _press = _Press.holding);
    _toRise(
      1,
      const Duration(milliseconds: 190),
      _tier == AzTier.full ? Curves.easeOutBack : Curves.easeOutCubic,
    );
    _toFill(1, kNavHold - kNavHoldStarts, Curves.linear);
  }

  void _full() {
    if (!mounted || _press != _Press.holding) return;
    setState(() => _press = _Press.full);
    _fill.value = 1;
    AzamanHaptics.nav();
    _opens = Timer(MotionTokens.instantFeedback, () {
      ref.read(launcherHabitsProvider.notifier).openedByHolding();
      _openActions();
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if (_open) {
      if (!_closing) widget.launcher!.finger.value = e.position;
      return;
    }
    if ((_press == _Press.down || _press == _Press.holding) &&
        ((e.position - _origin).distance > 72 ||
            (e.position.dx - _origin.dx).abs() > 18)) {
      _letGo();
    }
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_closing) {
      _closing = false;
      widget.launcher?.close();
      return;
    }
    switch (_press) {
      case _Press.none:
        break;
      case _Press.down || _Press.holding:
        _tapped();
      case _Press.full:
        if (_open) {
          widget.launcher!.letGoAt(e.position);
        } else {
          // Full, and let go in the breath before the actions stand there.
          _press = _Press.none;
        }
    }
  }

  void _cancelled(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _closing = false;
    widget.launcher?.finger.value = null;
    if (_press == _Press.down || _press == _Press.holding) _letGo();
  }

  /// Nothing happens; the preview goes back down.
  void _letGo() {
    _stopTimers();
    if (mounted) setState(() => _press = _Press.none);
    _toRise(0, MotionTokens.control);
    _toFill(_restingFill, MotionTokens.standard);
  }

  Future<void> _tapped() async {
    _stopTimers();
    setState(() => _press = _Press.none);
    if (widget.atHome &&
        widget.launcher != null &&
        ref.read(launcherHabitsProvider).oneTap) {
      unawaited(_openActions());
      return;
    }
    // The bar's own answer to a tap plays out in full, however short the tap
    // was; going Home does not wait for it.
    widget.onHome();
    if (!_still && _rise.value < 0.42) {
      _fill.animateTo(1 / 3, duration: MotionTokens.instantFeedback);
      await _rise
          .animateTo(
            0.5,
            duration: MotionTokens.instantFeedback,
            curve: Curves.easeOut,
          )
          .orCancel
          .catchError((_) {});
      if (!mounted || _press != _Press.none) return;
    }
    _toRise(0, const Duration(milliseconds: 200), Curves.easeInOut);
    _toFill(_restingFill, MotionTokens.standard);
  }

  // ── The actions ────────────────────────────────────────────────────────────

  bool _asking = false;

  Future<void> _openActions() async {
    final launcher = widget.launcher;
    if (launcher == null) {
      _letGo();
      widget.onHoldWithoutActions?.call();
      return;
    }
    if (_asking || launcher.isOpen) return;
    if (!ref.read(moneyAccessProvider).canViewMoney) {
      _asking = true;
      _letGo();
      try {
        // The person's own check, on its own page. When they have shown it is
        // them the page leaves and what they held for opens by itself.
        if (!await askForMoney(context)) return;
      } finally {
        _asking = false;
      }
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    }
    launcher.open();
    _fill.value = 1;
    _toRise(0, MotionTokens.control);
    if (_pointer == null) _press = _Press.none;
  }

  // ── Drawing ────────────────────────────────────────────────────────────────

  static double _tierFill(int fromBottom, double t) =>
      ((t - fromBottom / 3) * 3).clamp(0.0, 1.0);

  Widget _mark(double size, Color ink, double fill) {
    // Still changes a whole tier at a time.
    final t = _still ? (fill * 3 + 0.001).floor() / 3 : fill;
    return AzLogoMark(
      size: Size.square(size),
      outlineColor: ink,
      fillColor: ink,
      fill3: _tierFill(0, t),
      fill2: _tierFill(1, t),
      fill1: _tierFill(2, t),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    _travel = AzMotion.of(context).travel;
    _tier = azTierOf(context, ref);
    final locked = ref.watch(moneyAccessProvider).isLocked;
    final habits = ref.watch(launcherHabitsProvider);
    final spread = widget.spread.clamp(0.0, 1.0);
    final bar = widget.barHeight;
    final mark = bar + 4;
    // The two buttons travel out of the mark to their places.
    final out = NavBubble.reach(widget.width, bar) * spread;
    final slot = math.min(56.0, 2 * (out.abs() + 1));
    final sides = ((spread - 0.3) / 0.7).clamp(0.0, 1.0);
    // On short phones the reminder ticket sits immediately above the launcher.
    // The long-press instruction remains available to screen readers.
    final teach =
        MediaQuery.sizeOf(context).height >= 620 &&
        widget.atHome &&
        widget.launcher != null &&
        widget.holdFor != null &&
        spread > 0.95 &&
        !_open &&
        habits.teach;

    Widget side(double direction, Widget child) => Positioned(
      left: widget.width / 2 + direction * out - slot / 2,
      width: slot,
      bottom: 0,
      height: bar,
      child: IgnorePointer(
        ignoring: spread < 0.9,
        child: Opacity(
          opacity: sides,
          child: Transform.scale(scale: 0.5 + 0.5 * spread, child: child),
        ),
      ),
    );

    return SizedBox(
      width: widget.width,
      height: bar,
      child: AnimatedBuilder(
        animation: Listenable.merge([_rise, _fill]),
        builder: (context, _) {
          final rise = _rise.value;
          final fill = _open ? 1.0 : _fill.value;
          final shown = ((rise - 0.2) * 5).clamp(0.0, 1.0);
          final named = ((rise - 0.62) * 4).clamp(0.0, 1.0);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: bar + NavBubbleOutline.headroomFor(rise),
                child: IgnorePointer(
                  child: AzGlassSurface(
                    key: const ValueKey('nav-bubble-glass'),
                    opacity: widget.opacity,
                    outline: NavBubbleOutline(
                      barWidth: mark + 6 + (widget.width - mark - 6) * spread,
                      barHeight: bar,
                      rise: rise,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              side(-1, widget.left),
              side(1, widget.right),
              Positioned(
                left: (widget.width - mark) / 2,
                bottom: 2,
                width: mark,
                height: mark,
                child: Transform.translate(
                  offset: Offset(widget.launcherDx, 0),
                  // During the handoff the mark crosses a tab. Keep the
                  // tab underneath tappable without opening Home by mistake.
                  child: IgnorePointer(
                    ignoring: widget.launcherDx.abs() > mark / 3,
                    child: _launcher(colors, mark, fill, locked),
                  ),
                ),
              ),
              if (shown > 0)
                Positioned(
                  left: widget.width / 2 - 60,
                  width: 120,
                  bottom: bar - 44 + 77 * rise,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Opacity(
                        key: const ValueKey('nav-preview'),
                        opacity: shown,
                        child: Transform.scale(
                          scale: (0.6 + 0.4 * rise).clamp(0.6, 1.04),
                          child: _preview(colors, fill, locked, named),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: bar + 20,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: teach && rise < 0.05 ? 1 : 0,
                    duration: _still ? Duration.zero : MotionTokens.control,
                    child: teach ? _hint(colors) : const SizedBox.shrink(),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _launcher(AzamanColors colors, double size, double fill, bool locked) {
    final openLabel = locked ? 'Unlock and open actions' : 'Open actions';
    return Semantics(
      key: const ValueKey('nav-item-0'),
      container: true,
      button: true,
      selected: widget.atHome,
      label: _open ? 'Close actions' : 'Home',
      hint: _open || widget.launcher == null || widget.holdFor == null
          ? null
          : 'Hold to ${widget.holdFor}',
      onTap: _open ? widget.launcher!.close : widget.onHome,
      onLongPress: _open || !_canHold ? null : _openActions,
      customSemanticsActions: _open || !_canHold
          ? null
          : {CustomSemanticsAction(label: openLabel): _openActions},
      excludeSemantics: true,
      child: Listener(
        key: const ValueKey('nav-launcher'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _cancelled,
        child: AzGlassSurface(
          key: widget.launcher?.triggerKey,
          accent: colors.accent,
          vivid: true,
          backdrop: false,
          castShadow: false,
          child: Center(child: _mark(size * 0.54, colors.onAccent, fill)),
        ),
      ),
    );
  }

  Widget _preview(AzamanColors colors, double fill, bool locked, double named) {
    final word = switch (_press) {
      _Press.holding => 'Keep holding',
      _Press.full => 'Open',
      _ => 'Home',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            _mark(42, colors.accent, fill),
            if (locked && _press != _Press.none && _press != _Press.down)
              Positioned(
                right: -18,
                bottom: -2,
                child: SizedBox.square(
                  key: const ValueKey('nav-preview-lock'),
                  dimension: 18,
                  child: CustomPaint(
                    painter: LauncherLockPainter(
                      open: 0,
                      color: colors.textPrimary,
                      strokeUnits: 2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Opacity(
          opacity: named,
          child: Text(
            word,
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.2),
            style: AzText.caption.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
        ),
      ],
    );
  }

  Widget _hint(AzamanColors colors) {
    return Center(
      heightFactor: 1,
      child: AzGlassSurface(
        key: const ValueKey('nav-hold-hint'),
        backdrop: false,
        castShadow: false,
        tier: AzGlassTier.solid,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        child: Text(
          'Hold to ${widget.holdFor}',
          maxLines: 1,
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.3),
          style: AzText.caption.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}
