/// A chat list row that slides.
///
///   * Swipe RIGHT: Send. It is the main action, so a long swipe sends
///     straight away (the chat opens on the send sheet); a short one
///     leaves the Send button showing.
///   * Swipe LEFT: Mute and Archive. A short swipe leaves both buttons
///     showing; a long swipe archives. A chat is never deleted from here.
///
/// The row itself stays see-through: only the strip the row has moved off
/// is painted, so the list's ground (and its doodles) show behind the row.
/// Every action is also a semantics action, so nobody has to swipe.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';

class InboxSwipeRow extends StatefulWidget {
  const InboxSwipeRow({
    super.key,
    required this.rowId,
    required this.child,
    required this.muted,
    required this.archived,
    required this.onMute,
    required this.onArchive,
    this.onSend,
    this.openRow,
  });

  /// Unique per row; [openRow] holds the id of the one row left open.
  final String rowId;
  final Widget child;
  final bool muted;
  final bool archived;
  final VoidCallback onMute;
  final VoidCallback onArchive;

  /// Null for a row with nobody to send to (a group): no right swipe.
  final VoidCallback? onSend;

  /// Opening one row closes whichever other row was open.
  final ValueNotifier<String?>? openRow;

  /// One button's width on the left-swipe side, and the Send button's.
  static const double buttonWidth = 78;
  static const double sendWidth = 92;

  @override
  State<InboxSwipeRow> createState() => _InboxSwipeRowState();
}

class _InboxSwipeRowState extends State<InboxSwipeRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dx = AnimationController.unbounded(
    vsync: this,
  );
  double _width = 0;
  bool _armedFull = false;

  double get _leftOpen => -InboxSwipeRow.buttonWidth * 2;

  @override
  void initState() {
    super.initState();
    widget.openRow?.addListener(_onOtherOpened);
  }

  @override
  void didUpdateWidget(covariant InboxSwipeRow old) {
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
    if (widget.openRow?.value != widget.rowId && _dx.value != 0) _settle(0);
  }

  void _settle(double target) {
    if (!mounted) return;
    if (!AzMotion.of(context).travel) {
      _dx.value = target;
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

  void _onUpdate(DragUpdateDetails d) {
    var next = _dx.value + d.primaryDelta!;
    if (widget.onSend == null && next > 0) next = 0;
    // Past the buttons the row resists, so a long swipe feels deliberate.
    final limit = _width * 0.8;
    next = next.clamp(-limit, limit);
    _dx.value = next;
    final full = next.abs() >= _fullSwipe;
    if (full != _armedFull) {
      _armedFull = full;
      if (full) HapticFeedback.mediumImpact();
    }
  }

  void _onEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final x = _dx.value;
    _armedFull = false;
    if (x > 0) {
      if (x >= _fullSwipe || v > 1400) {
        _settle(0);
        widget.onSend?.call();
      } else if (x > InboxSwipeRow.sendWidth / 2 || v > 400) {
        _settle(InboxSwipeRow.sendWidth);
      } else {
        _settle(0);
      }
      return;
    }
    if (-x >= _fullSwipe || v < -1400) {
      _settle(0);
      widget.onArchive();
    } else if (-x > -_leftOpen / 2 || v < -400) {
      _settle(_leftOpen);
    } else {
      _settle(0);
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
            if (widget.onSend != null)
              const CustomSemanticsAction(label: 'Send money'): widget.onSend!,
            CustomSemanticsAction(label: widget.muted ? 'Unmute' : 'Mute'):
                widget.onMute,
            CustomSemanticsAction(
              label: widget.archived ? 'Unarchive' : 'Archive',
            ): widget.onArchive,
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: _onUpdate,
            onHorizontalDragEnd: _onEnd,
            child: AnimatedBuilder(
              animation: _dx,
              builder: (context, child) {
                final x = _dx.value;
                return Stack(
                  children: [
                    if (x > 0)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: x,
                        child: _SendStrip(
                          armed: x >= _fullSwipe,
                          onTap: widget.onSend == null
                              ? null
                              : () => _run(widget.onSend!),
                        ),
                      ),
                    if (x < 0)
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: -x,
                        child: _LeftStrip(
                          muted: widget.muted,
                          archived: widget.archived,
                          full: -x >= _fullSwipe,
                          onMute: () => _run(widget.onMute),
                          onArchive: () => _run(widget.onArchive),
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
                          key: ValueKey('inbox_swipe_close_${widget.rowId}'),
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

class _SendStrip extends StatelessWidget {
  const _SendStrip({required this.armed, required this.onTap});

  final bool armed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('inbox_swipe_send'),
      onTap: onTap,
      child: ColoredBox(
        color: InboxAction.send.color,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: InboxSwipeRow.sendWidth,
            maxWidth: InboxSwipeRow.sendWidth,
            child: _ActionFace(
              icon: HugeIconsSolid.moneySend01,
              label: 'Send',
              grow: armed,
            ),
          ),
        ),
      ),
    );
  }
}

class _LeftStrip extends StatelessWidget {
  const _LeftStrip({
    required this.muted,
    required this.archived,
    required this.full,
    required this.onMute,
    required this.onArchive,
  });

  final bool muted;
  final bool archived;
  final bool full;
  final VoidCallback onMute;
  final VoidCallback onArchive;

  static const _muteFill = Color(0xFF52525B);
  static const _archiveFill = Color(0xFF1D4ED8);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // On a long swipe Archive takes the whole strip: letting go
        // archives.
        final archiveWidth = full ? box.maxWidth : box.maxWidth / 2;
        return ClipRect(
          child: Row(
            children: [
              if (!full)
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('inbox_swipe_mute'),
                    onTap: onMute,
                    child: ColoredBox(
                      color: _muteFill,
                      child: _ActionFace(
                        icon: muted
                            ? HugeIconsSolid.notification01
                            : HugeIconsSolid.notificationOff01,
                        label: muted ? 'Unmute' : 'Mute',
                      ),
                    ),
                  ),
                ),
              SizedBox(
                width: archiveWidth,
                child: GestureDetector(
                  key: const ValueKey('inbox_swipe_archive'),
                  onTap: onArchive,
                  child: ColoredBox(
                    color: _archiveFill,
                    child: _ActionFace(
                      icon: HugeIconsSolid.archive02,
                      label: archived ? 'Unarchive' : 'Archive',
                      grow: full,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
