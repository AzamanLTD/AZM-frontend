// =============================================================================
// AZAMAN — THE LAUNCHER'S ACTIONS
//
// Holding the launcher in the middle of the bottom bar (NavBubble) opens the
// actions: the page goes out of focus and Send, Request and the rest stand
// directly on the screen above the finger, never inside a boxed modal.
//
// The launcher means THINGS I CAN DO; Recent Activity means THINGS THAT
// HAPPENED. Keep that clean.
//
// This file holds the shared open/close state and the layer the actions are
// drawn in. It owns no Home-specific logic: hosts pass [PlusLauncherAction]s.
// Reduced motion shows the actions at once.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/glass/az_glass.dart';

class PlusLauncherAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// PASS E (gold hierarchy): bright gold is reserved for the primary
  /// actions (Send / Receive). Secondary actions render a NEUTRAL chip.
  final bool prominent;
  const PlusLauncherAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.prominent = false,
  });
}

/// Shared open/close state: the launcher itself is in the bottom bar while
/// its actions are drawn in the host's stack, so the two share one controller.
class PlusLauncherController extends ChangeNotifier {
  bool _isOpen = false;
  bool get isOpen => _isOpen;

  /// The launcher in the bottom bar carries this key; the actions measure its
  /// place on every frame, so they stand above it even while the bar changes
  /// height. Measured rather than linked (LayerLink): the bar paints after
  /// this layer, and a link needs its leader painted first. The rect given to
  /// [open] is only for hosts without a bar.
  final GlobalKey triggerKey = GlobalKey(debugLabel: 'launcher-anchor');

  Rect? _storedTriggerRect;

  /// The launcher's rect on the screen now, or the last one reported, or null.
  Rect? get triggerRect {
    final ctx = triggerKey.currentContext;
    if (ctx != null) {
      final box = ctx.findRenderObject();
      if (box is RenderBox && box.attached) {
        return box.localToGlobal(Offset.zero) & box.size;
      }
    }
    return _storedTriggerRect;
  }

  void open({Rect? fromTriggerRect}) {
    _storedTriggerRect = fromTriggerRect ?? _storedTriggerRect;
    if (_isOpen) return;
    _isOpen = true;
    notifyListeners();
  }

  void close() {
    if (!_isOpen) return;
    _isOpen = false;
    notifyListeners();
  }

  void toggle() => _isOpen ? close() : open();

  /// Where the finger that opened the actions is now, while it is still
  /// down. The person may slide to an action and let go on it.
  final ValueNotifier<Offset?> finger = ValueNotifier<Offset?>(null);

  bool Function(Offset at)? _pickAt;

  /// The finger was lifted at [at]. True when that was on an action, which
  /// then ran; false leaves the actions open to be tapped.
  bool letGoAt(Offset at) {
    finger.value = null;
    return _isOpen && (_pickAt?.call(at) ?? false);
  }

  @override
  void dispose() {
    finger.dispose();
    super.dispose();
  }
}

/// The layer of the actions (dimmed page + actions). The topmost child of a
/// host that owns the full screen. The launcher is not part of it: it stays in
/// the bar, below, and shares [controller].
class PlusActionLauncher extends ConsumerStatefulWidget {
  const PlusActionLauncher({
    super.key,
    required this.controller,
    required this.actions,
  });

  final PlusLauncherController controller;
  final List<PlusLauncherAction> actions;

  @override
  ConsumerState<PlusActionLauncher> createState() => _PlusActionLauncherState();
}

class _PlusActionLauncherState extends ConsumerState<PlusActionLauncher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: MotionTokens.standard,
    reverseDuration: MotionTokens.control,
    value: 0,
  );

  bool _syncedOnce = false;

  @override
  void initState() {
    super.initState();
    // When a closing animation reaches dismissed, the open stack must be
    // UNMOUNTED (not merely faded to opacity 0) — build's closed-at-rest
    // branch only re-evaluates on a state change, so the controller has to
    // hand one over at completion.
    _open.addStatusListener(_onStatus);
    _attach(widget.controller);
    // NOTE: the initial sync deliberately does NOT happen here —
    // _syncFromController reads AzMotion.of(context), and inherited lookups
    // are illegal before initState completes. didChangeDependencies fires
    // immediately after and before the first build, so a controller that
    // is already open on mount still opens on the launcher's first frame.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_syncedOnce) {
      _syncedOnce = true;
      _syncFromController();
    }
  }

  @override
  void didUpdateWidget(PlusActionLauncher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller);
      _attach(widget.controller);
      _syncFromController();
    }
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _open.dispose();
    super.dispose();
  }

  void _attach(PlusLauncherController c) {
    c.addListener(_onController);
    c.finger.addListener(_onFinger);
    c._pickAt = _pickAt;
  }

  void _detach(PlusLauncherController c) {
    c.removeListener(_onController);
    c.finger.removeListener(_onFinger);
    if (c._pickAt == _pickAt) c._pickAt = null;
  }

  // ── The finger that is still down ─────────────────────────────────────────

  final Map<String, GlobalKey> _rowKeys = {};

  /// The action under the finger, by label.
  String? _under;

  PlusLauncherAction? _actionAt(Offset at) {
    for (final action in widget.actions) {
      final box = _rowKeys[action.label]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.inflate(4).contains(at)) return action;
    }
    return null;
  }

  void _onFinger() {
    final at = widget.controller.finger.value;
    final under = at == null || !widget.controller.isOpen
        ? null
        : _actionAt(at)?.label;
    if (under == _under || !mounted) return;
    if (under != null) AzamanHaptics.selection();
    setState(() => _under = under);
  }

  bool _pickAt(Offset at) {
    final action = _actionAt(at);
    if (action == null) return false;
    _pick(action);
    return true;
  }

  void _onController() => _syncFromController();

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {});
    }
  }

  bool get _reduceMotion => !AzMotion.of(context).travel;

  void _syncFromController() {
    final open = widget.controller.isOpen;
    if (_reduceMotion) {
      // Reduced motion: direct state transition — the actions are simply
      // there, no traversal.
      if (_open.value != (open ? 1.0 : 0.0)) {
        _open.value = open ? 1.0 : 0.0;
        if (mounted) setState(() {});
      }
    } else {
      open ? _open.forward() : _open.reverse();
      // The closed-at-rest build branch renders the bare shrink — the
      // AnimatedBuilder that listens to [_open] is not mounted there, so
      // starting the controller alone schedules NO rebuild. Re-evaluate
      // build here so the animated stack mounts and the traversal plays.
      if (mounted) setState(() {});
    }
  }

  void _dismiss() {
    // Dismissal is silent (the liquid-launcher haptic convention).
    widget.controller.close();
  }

  /// The actions stand on the launcher's own centre line, measured from its
  /// render box, and never wander off the screen.
  double _shift(BuildContext context) {
    final local = _localTriggerRect(context);
    if (local == null) return 0;
    final box = context.findRenderObject();
    final width = box is RenderBox && box.attached
        ? box.size.width
        : MediaQuery.sizeOf(context).width;
    return local.center.dx - width / 2;
  }

  double _anchorBottom(BuildContext context) {
    final local = _localTriggerRect(context);
    if (local == null) return AzSpace.navClearanceHeight + AzSpace.lg;
    final box = context.findRenderObject();
    final height = box is RenderBox && box.attached
        ? box.size.height
        : MediaQuery.sizeOf(context).height;
    return math.max(AzSpace.sm, height - local.top + 18);
  }

  Rect? _localTriggerRect(BuildContext context) {
    final trigger = widget.controller.triggerRect;
    if (trigger == null) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    final origin = box.localToGlobal(Offset.zero);
    return trigger.translate(-origin.dx, -origin.dy);
  }

  void _pick(PlusLauncherAction action) {
    // EXACTLY one confirm per pick — the double-haptic class this codebase
    // already removed elsewhere.
    AzamanHaptics.confirm();
    widget.controller.close();
    action.onTap();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.isOpen && _open.isDismissed) {
      // Closed at rest: the layer is not alive at all.
      return const SizedBox.shrink(key: ValueKey('plus-launcher-overlay'));
    }

    return AnimatedBuilder(
      animation: _open,
      builder: (context, _) {
        final t = _open.value;
        return Stack(
          children: [
            // De-emphasis: dim + blur the content behind the launcher. The
            // scrim fades in with the launcher, so the background reads as
            // going out of focus, not as a modal box.
            //
            // PASS G — a MODEST blur: sigma 8 was too aggressive (the whole
            // app read as fogged frosted glass). Sigma 5 + a slightly
            // lighter scrim de-emphasize the background while it stays
            // RECOGNIZABLE: subtle depth separation, not erasure. The scrim
            // stays; the background never goes sharp.
            //
            // Phase 3 glass: the scrim is the shared AzGlassScrim, so the
            // Reduce effects / high contrast rule applies here too (solid:
            // no blur, a slightly stronger dim).
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.controller.isOpen ? _dismiss : null,
                child: AzGlassScrim(
                  progress: MotionTokens.enter.transform(t.clamp(0.0, 1.0)),
                ),
              ),
            ),
            // The actions rise from the launcher and stand above it, the
            // first of them nearest the thumb.
            Positioned(
              left: 0,
              right: 0,
              bottom: _anchorBottom(context),
              child: IgnorePointer(
                ignoring: t < 0.5,
                child: Transform.translate(
                  offset: Offset(_shift(context), 0),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: 206,
                        maxWidth: math.min(
                          MediaQuery.sizeOf(context).width - 2 * AzSpace.lg,
                          300.0,
                        ),
                      ),
                      child: IntrinsicWidth(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = widget.actions.length - 1; i >= 0; i--)
                              _LauncherRow(
                                key: _rowKeys[widget.actions[i].label] ??=
                                    GlobalKey(
                                      debugLabel:
                                          'launcher-${widget.actions[i].label}',
                                    ),
                                action: widget.actions[i],
                                index: i,
                                progress: _open,
                                reduceMotion: _reduceMotion,
                                under: _under == widget.actions[i].label,
                                onPick: _pick,
                              ),
                          ],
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
    );
  }
}

class _LauncherRow extends ConsumerWidget {
  final PlusLauncherAction action;
  final int index;
  final Animation<double> progress;
  final bool reduceMotion;

  /// The finger that opened the actions is over this one.
  final bool under;
  final ValueChanged<PlusLauncherAction> onPick;

  const _LauncherRow({
    super.key,
    required this.action,
    required this.index,
    required this.progress,
    required this.reduceMotion,
    required this.under,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final t = progress.value;
    final delayMs = MotionTokens.staggerDelay(index + 2).inMilliseconds;
    final spanMs = MotionTokens.spatial.inMilliseconds;
    final appear = reduceMotion
        ? 1.0
        : Interval(
            (delayMs / spanMs).clamp(0.0, 0.8),
            1.0,
            curve: MotionTokens.enter,
          ).transform(t);

    return Opacity(
      opacity: appear,
      child: Transform.translate(
        offset: Offset(0, (1 - appear) * 18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AzSpace.xs),
          // Frosted (a lighter blur) because several stand on screen at once
          // over the already blurred page. Send and Request are washed with
          // the accent; the rest stay neutral, so the accent keeps its meaning.
          child: AzGlassButton(
            semanticLabel: action.label,
            onTap: () => onPick(action),
            tier: AzGlassTier.frosted,
            accent: under || action.prominent ? colors.accent : null,
            height: 52,
            padding: const EdgeInsets.only(left: AzSpace.lg, right: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  action.label,
                  style: AzText.titleL.copyWith(
                    color: under ? colors.accent : colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: AzSpace.md),
                Container(
                  key: ValueKey('plus-launcher-chip-${action.label}'),
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    // PASS E — the gold hierarchy: an accent disc for the
                    // primary actions only; secondary actions get a quiet
                    // neutral disc so gold keeps its meaning.
                    color: action.prominent
                        ? colors.accent.withValues(alpha: 0.18)
                        : colors.textPrimary.withValues(alpha: 0.06),
                  ),
                  child: Icon(
                    action.icon,
                    size: 20,
                    color: action.prominent
                        ? colors.accent
                        : colors.textSecondary,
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

// ── RECEIVE (things I can DO) ─────────────────────────────────────────────

/// Opens Receive as a full-page route. The historical function name stays
/// stable for existing launcher call sites, but this no longer presents a
/// modal bottom sheet.
Future<void> showReceiveSheet(BuildContext context) async {
  await context.push<void>(AzRoutes.receive);
}
