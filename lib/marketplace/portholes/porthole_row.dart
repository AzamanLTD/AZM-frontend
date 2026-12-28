// =============================================================================
// THE PORTHOLE ROW  (plan E.3, U.3; approved mock 15 Dec 2026)
//
// Five round glass portholes, each tinted in its vertical's colour with a
// small living scene inside. Tap dives into the vertical; press and hold for
// 450 ms to reorder (the others wobble, a light tick fires at every slot,
// "Done" ends it). Screen readers get "Eat, 1 of 5" with Move earlier / Move
// later actions, so reordering never needs a drag.
//
// Tiers (plan U.4):
//   Full  - every scene loops in bursts, wobble while reordering.
//   Lite  - scenes step at 6 fps and only two animate at a time.
//   Still - static frames; reorder shows a fixed 2 degree tilt and a dashed
//           rim instead of a wobble. Reduced motion always gives Still.
//
// One clock drives all five scenes, and it only runs in short bursts, so the
// idle marketplace costs almost nothing on a low-end phone.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/portholes/porthole_glass.dart';
import 'package:azaman/marketplace/portholes/porthole_order.dart';
import 'package:azaman/marketplace/portholes/porthole_scene.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_fit_text.dart';

const double kPortholeSize = 56;
const Duration kPortholeHold = Duration(milliseconds: 450);
const double kPortholeWobbleDeg = 2.4;

/// Scene clock rates. Fewer steps is less work on a low-end phone.
const int portholeFullFps = 30;
const int portholeLiteFps = 6;

/// One glass disc: the tinted ground, the scene, the rim, a fixed highlight
/// and a contact shadow. No glow.
class PortholeDisc extends StatelessWidget {
  const PortholeDisc({
    super.key,
    required this.vertical,
    required this.isDark,
    this.clock,
    this.animated = true,
    this.size = kPortholeSize,
    this.lifted = false,
  });

  final PortholeVertical vertical;
  final bool isDark;
  final ValueListenable<double>? clock;
  final bool animated;
  final double size;
  final bool lifted;

  @override
  Widget build(BuildContext context) {
    final base = isDark ? const Color(0xFF1B1F27) : const Color(0xFFFFFFFF);
    final ground = Color.lerp(base, vertical.color, .36)!;
    final rim = isDark ? const Color(0x59FFFFFF) : const Color(0xCCFFFFFF);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: ground,
          boxShadow: [
            BoxShadow(
              color: const Color(
                0xFF000000,
              ).withValues(alpha: isDark ? .5 : .22),
              offset: Offset(0, lifted ? 12 : 5),
              blurRadius: lifted ? 18 : 9,
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: rim, width: 2),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFFFFFFFF).withValues(alpha: .28),
              const Color(0x00FFFFFF),
              const Color(0xFF000000).withValues(alpha: .14),
            ],
            stops: const [0, .46, 1],
          ),
        ),
        child: ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(size),
                  painter: PortholeScenePainter(
                    vertical: vertical,
                    clock: clock,
                    animated: animated,
                  ),
                ),
              ),
              PortholeGlassLayer(isDark: isDark),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the user tapped: enough for the dive to start from the porthole.
typedef PortholeOpen = void Function(PortholeVertical v, Rect globalRect);

class PortholeRow extends ConsumerStatefulWidget {
  const PortholeRow({
    super.key,
    required this.onOpen,
    required this.ink,
    required this.mutedInk,
    required this.accent,
    required this.isDark,
    this.tierOverride,
    this.illustrated = false,
  });

  final bool illustrated;
  final PortholeOpen onOpen;
  final Color ink;
  final Color mutedInk;
  final Color accent;
  final bool isDark;

  /// Tests pin a tier here; the app leaves it null and uses [azTierOf].
  final AzTier? tierOverride;

  @override
  ConsumerState<PortholeRow> createState() => _PortholeRowState();
}

class _PortholeRowState extends ConsumerState<PortholeRow>
    with TickerProviderStateMixin {
  // One clock for every scene, run in bursts.
  late final AnimationController _burst;
  late final AnimationController _wobble;
  final ValueNotifier<double> _clock = ValueNotifier<double>(0);
  Timer? _gap;
  Duration _lastVisibleCheck = Duration.zero;
  static const Duration _visibleEvery = Duration(milliseconds: 500);
  AzTier _tier = AzTier.lite;
  int _round = 0;

  bool _reordering = false;
  List<PortholeVertical>? _working; // order while editing
  PortholeVertical? _held;
  double _heldLeft = 0;
  double _dragStartLeft = 0;
  Offset _dragOrigin = Offset.zero;

  @override
  void initState() {
    super.initState();
    _burst = AnimationController(vsync: this)..addListener(_onBurst);
    _burst.addStatusListener((s) {
      if (s == AnimationStatus.completed) _scheduleNextBurst();
    });
    _wobble = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
  }

  @override
  void dispose() {
    _gap?.cancel();
    _burst.dispose();
    _wobble.dispose();
    _clock.dispose();
    super.dispose();
  }

  Duration get _burstLength => _tier == AzTier.full
      ? const Duration(seconds: 5)
      : const Duration(seconds: 3);
  Duration get _gapLength => _tier == AzTier.full
      ? const Duration(seconds: 3)
      : const Duration(seconds: 7);

  void _onBurst() {
    final secs = _burst.value * _burstLength.inMilliseconds / 1000.0;
    // The scenes are tiny, so they never need the screen's full refresh rate:
    // Full steps at 30 frames a second and Lite at 6. The clock only notifies
    // when the stepped value changes, so the other frames repaint nothing.
    final fps = _tier == AzTier.lite ? portholeLiteFps : portholeFullFps;
    _clock.value = (secs * fps).floorToDouble() / fps;
    // Look again every half second: a row scrolled out of view stops its
    // clock and waits, instead of painting what nobody can see.
    final now = _burst.lastElapsedDuration ?? Duration.zero;
    if (now - _lastVisibleCheck >= _visibleEvery) {
      _lastVisibleCheck = now;
      if (!_onScreen()) {
        _burst.stop();
        _gap?.cancel();
        _gap = Timer(_visibleEvery, _startBurst);
      }
    }
  }

  /// True when the row is at least partly inside the screen.
  bool _onScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return true;
    final screen = MediaQuery.sizeOf(context);
    final r = box.localToGlobal(Offset.zero) & box.size;
    return r.bottom > 0 &&
        r.top < screen.height &&
        r.right > 0 &&
        r.left < screen.width;
  }

  void _startBurst() {
    _gap?.cancel();
    if (!mounted ||
        widget.illustrated ||
        _tier == AzTier.still ||
        !TickerMode.valuesOf(context).enabled ||
        !_onScreen()) {
      _gap = Timer(_gapLength, _startBurst);
      return;
    }
    _round++;
    _lastVisibleCheck = Duration.zero;
    _burst.duration = _burstLength;
    _burst.forward(from: 0);
  }

  void _scheduleNextBurst() {
    _gap?.cancel();
    _gap = Timer(_gapLength, _startBurst);
  }

  void _applyTier(AzTier next) {
    if (next == _tier && (_burst.isAnimating || _gap != null)) return;
    final was = _tier;
    _tier = next;
    if (next == AzTier.still) {
      _gap?.cancel();
      _gap = null;
      _burst.stop();
      _clock.value = 0;
      _wobble.stop();
    } else if (was == AzTier.still || _gap == null) {
      _startBurst();
    }
    if (_reordering && next != AzTier.still && !_wobble.isAnimating) {
      _wobble.repeat(reverse: true);
    }
  }

  // ── reorder ────────────────────────────────────────────────────────────────

  void _enterReorder() {
    if (_reordering) return;
    setState(() {
      _reordering = true;
      _working = List<PortholeVertical>.of(ref.read(portholeOrderProvider));
    });
    if (_tier != AzTier.still) _wobble.repeat(reverse: true);
  }

  void _finishReorder() {
    final order = _working;
    _wobble.stop();
    setState(() {
      _reordering = false;
      _held = null;
      _working = null;
    });
    if (order != null) ref.read(portholeOrderProvider.notifier).set(order);
  }

  void _moveBy(PortholeVertical v, int delta) {
    final List<PortholeVertical> stored = ref.read(portholeOrderProvider);
    final List<PortholeVertical> list = _working ?? stored;
    final from = list.indexOf(v);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= list.length) return;
    final next = PortholeOrder.move(list, from, to);
    if (_reordering) {
      setState(() => _working = next);
    } else {
      ref.read(portholeOrderProvider.notifier).set(next);
    }
    AzamanHaptics.toggle();
    SemanticsService.sendAnnouncement(
      View.of(context),
      '${v.label}, ${to + 1} of ${list.length}',
      Directionality.of(context),
    );
  }

  void _dragStart(PortholeVertical v, double pitch, Offset globalPos) {
    final list = _working!;
    setState(() {
      _held = v;
      _dragStartLeft = list.indexOf(v) * pitch;
      _heldLeft = _dragStartLeft;
      _dragOrigin = globalPos;
    });
    AzamanHaptics.confirm();
  }

  void _dragUpdate(double pitch, Offset globalPos) {
    final v = _held;
    final list = _working;
    if (v == null || list == null) return;
    final max = (list.length - 1) * pitch;
    final left = (_dragStartLeft + (globalPos.dx - _dragOrigin.dx)).clamp(
      0.0,
      max,
    );
    final slot = (left / pitch).round().clamp(0, list.length - 1);
    final from = list.indexOf(v);
    setState(() {
      _heldLeft = left;
      if (slot != from) {
        _working = PortholeOrder.move(list, from, slot);
        AzamanHaptics.toggle();
      }
    });
  }

  void _dragEnd() {
    if (_held == null) return;
    setState(() => _held = null);
  }

  // ── build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tier = widget.tierOverride ?? azTierOf(context, ref);
    // Apply after build: starting a controller during build is not allowed.
    if (tier != _tier || (_gap == null && tier != AzTier.still)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyTier(tier);
      });
    }
    final stored = ref.watch(portholeOrderProvider);
    final order = _working ?? stored;
    final scale = MediaQuery.textScalerOf(context);
    final labelHeight =
        scale.scale(11.5 * 1.25) * (scale.scale(10) > 13 ? 2 : 1);
    final animatedScenes = tier != AzTier.still;

    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : 360.0;
        final margin = w < 344 ? 8.0 : 16.0;
        final free = w - margin * 2 - kPortholeSize * order.length;
        final gap = math.max(w < 344 ? 4.0 : 8.0, free / (order.length - 1));
        final pitch = kPortholeSize + gap;
        final usedWidth =
            kPortholeSize * order.length + gap * (order.length - 1);
        final left0 = math.max(margin, (w - usedWidth) / 2);
        final itemHeight = kPortholeSize + 7 + labelHeight;
        // Hit area: the disc plus its label, at least 48 dp wide.
        final hitWidth = math.max(kPortholeSize, 48.0);

        return PortholeGlassScope(
          // Pictures have no glass over them, so no light to move: the sensor
          // stays off.
          tier: widget.illustrated && tier == AzTier.full ? AzTier.lite : tier,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The title line is only needed while reordering: the instruction
              // and "Done". Outside it, the row is just the portholes, which
              // keeps the marketplace's upper tone short on small phones.
              AnimatedSize(
                duration: const Duration(milliseconds: 160),
                alignment: Alignment.topCenter,
                child: _reordering
                    ? _reorderBar(margin)
                    : const SizedBox(width: double.infinity),
              ),
              SizedBox(
                key: const ValueKey('porthole-row'),
                height: itemHeight + 6,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var i = 0; i < order.length; i++)
                      _item(
                        order[i],
                        i,
                        order.length,
                        pitch,
                        left0,
                        hitWidth,
                        itemHeight,
                        labelHeight,
                        tier,
                        animatedScenes,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _reorderBar(double margin) {
    return SizedBox(
      height: 48,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: margin + 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Drag to reorder',
                key: const ValueKey('porthole-row-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.mutedInk,
                  fontSize: 12,
                  letterSpacing: .6,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Semantics(
              button: true,
              label: 'Done reordering',
              child: GestureDetector(
                key: const ValueKey('porthole-reorder-done'),
                behavior: HitTestBehavior.opaque,
                onTap: _finishReorder,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: widget.accent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                      'Done',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    PortholeVertical v,
    int index,
    int count,
    double pitch,
    double left0,
    double hitWidth,
    double itemHeight,
    double labelHeight,
    AzTier tier,
    bool animatedScenes,
  ) {
    final held = _held == v;
    final lefts = left0 + (held ? _heldLeft : index * pitch);
    // Lite: only two scenes animate at a time, rotating each burst.
    final live =
        animatedScenes &&
        (tier == AzTier.full ||
            (index ~/ 2) == (_round % 3) ||
            (index == 4 && _round % 3 == 2));
    final tilt = !_reordering
        ? 0.0
        : tier == AzTier.still
        ? -2 * math.pi / 180
        : null; // wobble

    Widget disc = widget.illustrated
        ? SizedBox.square(
            dimension: kPortholeSize,
            child: ClipOval(
              child: Transform.scale(
                scale: switch (v) {
                  PortholeVertical.ride || PortholeVertical.fuel => 1.38,
                  _ => 1.12,
                },
                child: AzVerticalArt(vertical: v),
              ),
            ),
          )
        : PortholeDisc(
            vertical: v,
            isDark: widget.isDark,
            clock: live ? _clock : null,
            animated: live,
            lifted: held,
          );
    if (_reordering && tier == AzTier.still && !held) {
      disc = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: _DashedCircle(widget.ink.withValues(alpha: .4)),
        child: disc,
      );
    }
    if (_reordering) {
      if (tilt != null) {
        disc = Transform.rotate(angle: held ? 0 : tilt, child: disc);
      } else if (!held) {
        final phase = index.isEven ? 0.0 : .5;
        disc = AnimatedBuilder(
          animation: _wobble,
          builder: (context, child) {
            final x = (_wobble.value + phase) % 1.0;
            final a =
                (math.sin(x * math.pi * 2)) *
                kPortholeWobbleDeg *
                math.pi /
                180;
            return Transform.rotate(angle: a, child: child);
          },
          child: disc,
        );
      }
    }
    disc = AnimatedScale(
      scale: held ? 1.14 : 1,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutBack,
      child: disc,
    );

    final label = AzFitText(
      v.label,
      maxLines: 2,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: widget.ink,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
    );

    final content = SizedBox(
      width: math.max(kPortholeSize, hitWidth),
      height: itemHeight,
      child: Column(
        children: [
          SizedBox(width: kPortholeSize, height: kPortholeSize, child: disc),
          const SizedBox(height: 7),
          SizedBox(height: labelHeight, child: label),
        ],
      ),
    );

    // Tap and long press stay in the map in every mode, so entering reorder
    // mid-press never tears down the recognizer that is tracking the finger.
    final gestures = <Type, GestureRecognizerFactory>{
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (r) => r.onTap = _reordering ? null : () => _open(v),
          ),
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: kPortholeHold),
            (r) {
              r.onLongPressStart = (d) {
                if (!_reordering) _enterReorder();
                if (_held == null) _dragStart(v, pitch, d.globalPosition);
              };
              r.onLongPressMoveUpdate = (d) =>
                  _dragUpdate(pitch, d.globalPosition);
              r.onLongPressEnd = (_) => _dragEnd();
              r.onLongPressCancel = _dragEnd;
            },
          ),
      if (_reordering)
        HorizontalDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<
              HorizontalDragGestureRecognizer
            >(HorizontalDragGestureRecognizer.new, (r) {
              r.onStart = (d) {
                if (_held == null) _dragStart(v, pitch, d.globalPosition);
              };
              r.onUpdate = (d) => _dragUpdate(pitch, d.globalPosition);
              r.onEnd = (_) => _dragEnd();
              r.onCancel = _dragEnd;
            }),
    };

    return AnimatedPositioned(
      key: ValueKey('porthole-${v.name}'),
      duration: held ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      left: lefts - (math.max(kPortholeSize, hitWidth) - kPortholeSize) / 2,
      top: 0,
      child: Semantics(
        container: true,
        button: true,
        label: '${v.label}, ${index + 1} of $count',
        hint: _reordering
            ? 'Reordering. Use the actions to move.'
            : v.description,
        onTap: _reordering ? null : () => _open(v),
        customSemanticsActions: {
          if (index > 0)
            const CustomSemanticsAction(label: 'Move earlier'): () =>
                _moveBy(v, -1),
          if (index < count - 1)
            const CustomSemanticsAction(label: 'Move later'): () =>
                _moveBy(v, 1),
        },
        child: ExcludeSemantics(
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: gestures,
            child: KeyedSubtree(
              key: ValueKey('porthole-hit-${v.name}'),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  void _open(PortholeVertical v) {
    final box = _hitBox(v);
    AzamanHaptics.toggle();
    widget.onOpen(v, box);
  }

  Rect _hitBox(PortholeVertical v) {
    final ctx = (context.findRenderObject());
    if (ctx is RenderBox && ctx.hasSize) {
      final list = ref.read(portholeOrderProvider);
      final slot = list.indexOf(v).clamp(0, list.length - 1);
      // The disc centre: computed from the same layout as build.
      final w = ctx.size.width;
      final margin = w < 344 ? 8.0 : 16.0;
      final free = w - margin * 2 - kPortholeSize * list.length;
      final gap = math.max(w < 344 ? 4.0 : 8.0, free / (list.length - 1));
      final pitch = kPortholeSize + gap;
      final used = kPortholeSize * list.length + gap * (list.length - 1);
      final left0 = math.max(margin, (w - used) / 2);
      final origin = ctx.localToGlobal(
        Offset(left0 + slot * pitch, _reordering ? 48 : 0),
      );
      return Rect.fromLTWH(origin.dx, origin.dy, kPortholeSize, kPortholeSize);
    }
    return Rect.zero;
  }
}

class _DashedCircle extends Decoration {
  const _DashedCircle(this.color);
  final Color color;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _DashedCirclePainter(color);
}

class _DashedCirclePainter extends BoxPainter {
  _DashedCirclePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final size = cfg.size;
    if (size == null) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final r = size.width / 2 + 3;
    final c = offset + Offset(size.width / 2, size.height / 2);
    const dashes = 28;
    for (var i = 0; i < dashes; i++) {
      final a0 = i / dashes * math.pi * 2;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        a0,
        math.pi * 2 / dashes * .55,
        false,
        paint,
      );
    }
  }
}
