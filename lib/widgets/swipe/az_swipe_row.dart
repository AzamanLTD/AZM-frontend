/// A list row that slides to show coloured action buttons.
///
/// This is the one swipe engine behind the chat list and the Notification
/// Center, so both feel the same: the same radius-free full-height strips,
/// the same icons and labels, the same haptics and the same motion.
///
///   * Swipe RIGHT: the [start] action. It is the row's main action, so a
///     long swipe runs it straight away; a short one leaves its button
///     showing.
///   * Swipe LEFT: one or two [end] actions. A short swipe leaves the
///     buttons showing; a long swipe runs the LAST one, so the last one
///     should be the safe, main action of that side.
///
/// The row itself stays see-through: only the strip the row has moved off is
/// painted, so the list's ground (and its doodles) show behind the row.
/// Every action is also a semantics action, so nobody has to swipe. Motion
/// follows [AzMotion]: with reduced motion the row jumps instead of gliding.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/theme/motion_tokens.dart';

/// One button behind a swiped row.
class AzSwipeAction {
  const AzSwipeAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.key,
    this.semanticsLabel,
  });

  /// Short word under the icon.
  final String label;
  final IconData icon;

  /// The button's fill. White icon and text must read on it (4.5:1).
  final Color color;
  final VoidCallback onTap;

  /// Key for the button, so tests and automation can find it.
  final Key? key;

  /// Spoken name when it differs from [label].
  final String? semanticsLabel;
}

/// The strip colours shared by every swipe row, so a red Delete is the same
/// red in the chat list and the Notification Center.
abstract final class AzSwipeColors {
  static const Color go = Color(0xFF15803D);
  static const Color info = Color(0xFF1D4ED8);
  static const Color quiet = Color(0xFF52525B);
  static const Color warn = Color(0xFFB45309);
  static const Color danger = Color(0xFFB91C1C);
}

class AzSwipeRow extends StatefulWidget {
  const AzSwipeRow({
    super.key,
    required this.rowId,
    required this.child,
    this.start,
    this.end = const [],
    this.openRow,
    this.claimOnDragStart = false,
    this.endCommitLimit,
    this.closeKeyPrefix = 'az_swipe_close_',
  }) : assert(end.length <= 2, 'at most two buttons fit behind a row');

  /// Unique per row; [openRow] holds the id of the one row left open.
  final String rowId;
  final Widget child;

  /// The right-swipe action, or null for a row with none.
  final AzSwipeAction? start;

  /// The left-swipe buttons, left to right. The last runs on a long swipe.
  final List<AzSwipeAction> end;

  /// Optional maximum drag distance for a reversible trailing action.
  /// The leading action always keeps its normal threshold.
  final double? endCommitLimit;

  /// Opening one row closes whichever other row was open.
  final ValueNotifier<String?>? openRow;

  /// Close the previous action strip as soon as a horizontal drag wins.
  /// Vertical scrolling and a tap on an exposed action never claim a row.
  final bool claimOnDragStart;

  /// The key of the tap-to-close layer is `closeKeyPrefix + rowId`.
  final String closeKeyPrefix;

  /// One button's width on the left-swipe side, and the start button's.
  static const double buttonWidth = 78;
  static const double startWidth = 92;

  @override
  State<AzSwipeRow> createState() => _AzSwipeRowState();
}

class _AzSwipeRowState extends State<AzSwipeRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dx = AnimationController.unbounded(
    vsync: this,
  );
  double _width = 0;
  bool _armedFull = false;
  bool _tracking = false;

  double get _endOpen => -AzSwipeRow.buttonWidth * widget.end.length;
  bool get _canStart => widget.start != null;
  bool get _canEnd => widget.end.isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.openRow?.addListener(_onOtherOpened);
  }

  @override
  void didUpdateWidget(covariant AzSwipeRow old) {
    super.didUpdateWidget(old);
    if (old.openRow != widget.openRow) {
      old.openRow?.removeListener(_onOtherOpened);
      widget.openRow?.addListener(_onOtherOpened);
    }
  }

  @override
  void dispose() {
    widget.openRow?.removeListener(_onOtherOpened);
    _dx.dispose();
    super.dispose();
  }

  void _onOtherOpened() {
    final owner = widget.openRow?.value;
    if (owner == widget.rowId) return;
    if (widget.claimOnDragStart && owner != null) {
      // An interrupted release must not reopen a hidden action strip.
      _tracking = false;
      _armedFull = false;
      if (_dx.value != 0 || _dx.isAnimating) _dx.value = 0;
    } else if (_dx.value != 0) {
      _settle(0);
    }
  }

  void _claim(DragStartDetails _) {
    _tracking = true;
    widget.openRow?.value = widget.rowId;
  }

  void _cancelClaim() {
    if (!_tracking) return;
    _tracking = false;
    _armedFull = false;
    _settle(0);
  }

  /// [speed], in points per second, is what a finger left behind.
  void _settle(double target, [double? speed]) {
    if (!mounted) return;
    if (!AzMotion.of(context).travel) {
      _dx.value = target;
    } else if (speed != null) {
      _dx.release(target, velocity: speed, response: .36, damping: .94);
    } else {
      _dx.animateTo(
        target,
        duration: MotionTokens.standard,
        curve: MotionTokens.enter,
      );
    }
    if (target != 0) {
      widget.openRow?.value = widget.rowId;
    } else if (widget.openRow?.value == widget.rowId) {
      widget.openRow?.value = null;
    }
  }

  /// Past this, letting go runs the side's main action.
  double get _fullSwipe => _width * 0.45;
  double get _endCommit {
    final limit = widget.endCommitLimit;
    return limit != null && limit < _fullSwipe ? limit : _fullSwipe;
  }

  void _onUpdate(DragUpdateDetails d) {
    if (widget.claimOnDragStart && !_tracking) return;
    var next = _dx.value + d.primaryDelta!;
    if (!_canStart && next > 0) next = 0;
    if (!_canEnd && next < 0) next = 0;
    // Past the buttons the row resists, so a long swipe feels deliberate.
    final limit = _width * 0.8;
    next = next.clamp(-limit, limit);
    _dx.value = next;
    final full = next < 0 ? -next >= _endCommit : next >= _fullSwipe;
    if (full != _armedFull) {
      _armedFull = full;
      if (full) HapticFeedback.mediumImpact();
    }
  }

  void _onEnd(DragEndDetails d) {
    if (widget.claimOnDragStart && !_tracking) return;
    _tracking = false;
    final v = d.primaryVelocity ?? 0;
    final x = _dx.value;
    _armedFull = false;
    if (x > 0) {
      if (x >= _fullSwipe || v > 1400) {
        _settle(0, v);
        widget.start?.onTap();
      } else if (v >= -400 && (x > AzSwipeRow.startWidth / 2 || v > 400)) {
        _settle(AzSwipeRow.startWidth, v);
      } else {
        _settle(0, v);
      }
      return;
    }
    if (!_canEnd) {
      _settle(0, v);
      return;
    }
    if (-x >= _endCommit || v < -1400) {
      _settle(0, v);
      widget.end.last.onTap();
    } else if (v <= 400 && (-x > -_endOpen / 2 || v < -400)) {
      // A flick back shuts an open row, however far it still is.
      _settle(_endOpen, v);
    } else {
      _settle(0, v);
    }
  }

  void _run(VoidCallback action) {
    HapticFeedback.selectionClick();
    _settle(0);
    action();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth;
        return Semantics(
          customSemanticsActions: {
            if (widget.start != null)
              CustomSemanticsAction(
                label: widget.start!.semanticsLabel ?? widget.start!.label,
              ): widget.start!.onTap,
            for (final a in widget.end)
              CustomSemanticsAction(label: a.semanticsLabel ?? a.label):
                  a.onTap,
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: widget.claimOnDragStart ? _claim : null,
            onHorizontalDragCancel: widget.claimOnDragStart
                ? _cancelClaim
                : null,
            onHorizontalDragUpdate: _onUpdate,
            onHorizontalDragEnd: _onEnd,
            child: AnimatedBuilder(
              animation: _dx,
              builder: (context, child) {
                final x = _dx.value;
                return Stack(
                  children: [
                    if (x > 0 && widget.start != null)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: x,
                        child: _StartStrip(
                          action: widget.start!,
                          armed: x >= _fullSwipe,
                          onTap: () => _run(widget.start!.onTap),
                        ),
                      ),
                    if (x < 0 && _canEnd)
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: -x,
                        child: _EndStrip(
                          actions: widget.end,
                          full: -x >= _endCommit,
                          run: _run,
                        ),
                      ),
                    Transform.translate(
                      offset: Offset(x, 0),
                      child: AbsorbPointer(
                        // An open row's first tap closes it.
                        absorbing: x != 0,
                        child: child,
                      ),
                    ),
                    if (x != 0)
                      Positioned(
                        left: x > 0 ? x : 0,
                        right: x < 0 ? -x : 0,
                        top: 0,
                        bottom: 0,
                        child: GestureDetector(
                          key: ValueKey(
                            '${widget.closeKeyPrefix}${widget.rowId}',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _settle(0),
                        ),
                      ),
                  ],
                );
              },
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

class _StartStrip extends StatelessWidget {
  const _StartStrip({
    required this.action,
    required this.armed,
    required this.onTap,
  });

  final AzSwipeAction action;
  final bool armed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: action.key,
      onTap: onTap,
      child: ColoredBox(
        color: action.color,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: AzSwipeRow.startWidth,
            maxWidth: AzSwipeRow.startWidth,
            child: _ActionFace(
              icon: action.icon,
              label: action.label,
              grow: armed,
            ),
          ),
        ),
      ),
    );
  }
}

class _EndStrip extends StatelessWidget {
  const _EndStrip({
    required this.actions,
    required this.full,
    required this.run,
  });

  final List<AzSwipeAction> actions;
  final bool full;
  final void Function(VoidCallback action) run;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // On a long swipe the last action takes the whole strip: letting go
        // runs it.
        final last = actions.last;
        final lastWidth = full ? box.maxWidth : box.maxWidth / actions.length;
        return ClipRect(
          child: Row(
            children: [
              if (!full)
                for (final a in actions.take(actions.length - 1))
                  Expanded(
                    child: _EndButton(action: a, run: run),
                  ),
              SizedBox(
                width: lastWidth,
                child: _EndButton(action: last, run: run, grow: full),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EndButton extends StatelessWidget {
  const _EndButton({
    required this.action,
    required this.run,
    this.grow = false,
  });

  final AzSwipeAction action;
  final void Function(VoidCallback action) run;
  final bool grow;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: action.key,
      onTap: () => run(action.onTap),
      child: ColoredBox(
        color: action.color,
        child: _ActionFace(icon: action.icon, label: action.label, grow: grow),
      ),
    );
  }
}

class _ActionFace extends StatelessWidget {
  const _ActionFace({
    required this.icon,
    required this.label,
    this.grow = false,
  });

  final IconData icon;
  final String label;
  final bool grow;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedScale(
          scale: grow ? 1.12 : 1,
          duration: const Duration(milliseconds: 140),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: Colors.white),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
