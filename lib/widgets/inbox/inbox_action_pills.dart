/// The money and group actions under the chat list's search field.
///
/// One row of pills, each with a large icon on its own colour so the six
/// actions are told apart at a glance: Send, Request, Ticket, Scan, Group
/// and Susu. Send, Request and Ticket ask who it is for and then open that
/// chat with the same sheet the chat's own buttons open, so there is one
/// flow for each action, not a second copy of it here.
///
/// When the pills do not all fit, the row runs round without an end in either
/// direction. A row that fits stays still, and assistive navigation gets each
/// action once, so a screen reader can always move past the row.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/liquid/liquid_dropdown_menu.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';
import 'package:azaman/widgets/scale_tap.dart';

enum InboxAction { send, request, ticket, scan, group, susu }

extension InboxActionLook on InboxAction {
  String get label => switch (this) {
    InboxAction.send => 'Send',
    InboxAction.request => 'Request',
    InboxAction.ticket => 'Ticket',
    InboxAction.scan => 'Scan',
    InboxAction.group => 'Group',
    InboxAction.susu => 'Susu',
  };

  IconData get icon => switch (this) {
    InboxAction.send => HugeIconsSolid.moneySend01,
    InboxAction.request => HugeIconsSolid.moneyReceive01,
    InboxAction.ticket => HugeIconsSolid.ticket01,
    InboxAction.scan => HugeIconsSolid.qrCode,
    InboxAction.group => HugeIconsSolid.userGroup,
    InboxAction.susu => HugeIconsSolid.coins01,
  };

  /// Each action keeps its colour in both modes; white icons read on all
  /// of them (checked in the pills test).
  Color get color => switch (this) {
    InboxAction.send => const Color(0xFF15803D),
    InboxAction.request => const Color(0xFFB45309),
    InboxAction.ticket => const Color(0xFF6D28D9),
    InboxAction.scan => const Color(0xFF0369A1),
    InboxAction.group => const Color(0xFF1D4ED8),
    InboxAction.susu => const Color(0xFFBE123C),
  };

  String get semantics => switch (this) {
    InboxAction.send => 'Send money to a friend',
    InboxAction.request => 'Request money from a friend',
    InboxAction.ticket => 'Start a ticket with a friend',
    InboxAction.scan => 'Scan a code to pay',
    InboxAction.group => 'New group',
    InboxAction.susu => 'Susu',
  };
}

class InboxActionPills extends StatefulWidget {
  const InboxActionPills({
    super.key,
    required this.tone,
    required this.onAction,
    this.actions = InboxAction.values,
    this.inHeader = false,
  }) : _moneyMenu = false;

  /// The chat header keeps a single trigger even on a wide display.
  const InboxActionPills.money({
    super.key,
    required this.tone,
    required this.onAction,
  }) : actions = const [InboxAction.send, InboxAction.request],
       inHeader = true,
       _moneyMenu = true;

  final bool _moneyMenu;

  final InboxTone tone;
  final ValueChanged<InboxAction> onAction;

  /// The pills to show, in order. The launch edition passes a shorter list: a
  /// feature that waits has no pill at all.
  final List<InboxAction> actions;
  final bool inHeader;

  /// The row's height: a 36dp icon disc inside a 48dp pill.
  static const double height = 48;
  static const double iconDisc = 36;

  /// How wide the soft edge is where the row scrolls on, so a pill that is
  /// cut by the screen edge reads as "more this way", not as a broken layout.
  static const double fadeWidth = 28;

  @override
  State<InboxActionPills> createState() => _InboxActionPillsState();
}

class _InboxActionPillsState extends State<InboxActionPills> {
  static const double _inset = 20;
  static const double _gap = AzSpace.sm;
  static const Key _origin = ValueKey('inbox_action_pills_origin');

  /// The row with an end: everything fits, or assistive navigation is on.
  final ScrollController _scroll = ScrollController();

  /// The endless row. It starts with the first pill clear of the left fade
  /// and the edge of the last one showing before it.
  final ScrollController _loop = ScrollController(
    initialScrollOffset: -InboxActionPills.fadeWidth,
  );
  bool _moreLeft = false;
  bool _moreRight = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_measure);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _loop.dispose();
    super.dispose();
  }

  void _measure() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (!p.hasContentDimensions || !p.hasPixels) return;
    final left = p.pixels > 1;
    final right = p.pixels < p.maxScrollExtent - 1;
    if (left != _moreLeft || right != _moreRight) {
      setState(() {
        _moreLeft = left;
        _moreRight = right;
      });
    }
  }

  TextStyle get _labelStyle => TextStyle(
    color: widget.tone.upper.textPrimary,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.1,
  );

  /// The width all the pills need side by side, at the text size in force.
  double _contentWidth(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(_labelStyle);
    var width = _inset * 2 + _gap * (widget.actions.length - 1);
    for (final a in widget.actions) {
      final label = TextPainter(
        text: TextSpan(text: a.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      width += 6 + InboxActionPills.iconDisc + 10 + label.width + 16;
      label.dispose();
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    if (widget._moneyMenu) {
      return LiquidDropdownMenu(
        key: const ValueKey('inbox_money_button'),
        colors: widget.tone.upper,
        semanticLabel: 'Money',
        size: 48,
        trigger: DecoratedBox(
          decoration: BoxDecoration(
            color: widget.tone.chipFill,
            shape: BoxShape.circle,
          ),
          child: SizedBox.square(
            dimension: 40,
            child: Icon(
              HugeIconsSolid.wallet01,
              size: 21,
              color: widget.tone.upper.textPrimary,
            ),
          ),
        ),
        items: [
          for (final action in widget.actions)
            LiquidDropdownItem(
              icon: action.icon,
              label: action.label,
              onTap: () => widget.onAction(action),
            ),
        ],
      );
    }
    if (widget.actions.isEmpty) {
      return const SizedBox(height: InboxActionPills.height);
    }
    final contentWidth = _contentWidth(context);
    final assisted = MediaQuery.accessibleNavigationOf(context);
    return SizedBox(
      key: const ValueKey('inbox_action_pills'),
      height: InboxActionPills.height,
      child: LayoutBuilder(
        builder: (context, box) {
          // Both money actions stay within reach beside Search, even at 320dp.
          if (widget.inHeader && box.maxWidth < 290) {
            return ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              itemCount: widget.actions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (_, i) {
                final action = widget.actions[i];
                return IconButton(
                  key: ValueKey('inbox_action_${action.name}'),
                  tooltip: action.semantics,
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(48),
                    backgroundColor: action.color,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => widget.onAction(action),
                  icon: Icon(action.icon, size: 22),
                );
              },
            );
          }
          final endless = !assisted && contentWidth > box.maxWidth;
          return InboxPillsFade(
            left: endless || _moreLeft,
            right: endless || _moreRight,
            child: endless ? _endlessRow() : _finiteRow(),
          );
        },
      ),
    );
  }

  Widget _finiteRow() => NotificationListener<ScrollMetricsNotification>(
    onNotification: (_) {
      _measure();
      return false;
    },
    child: ListView.separated(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: _inset),
      itemCount: widget.actions.length,
      separatorBuilder: (_, _) => const SizedBox(width: _gap),
      itemBuilder: (_, i) => _pill(i),
    ),
  );

  /// Two lists growing away from one origin, so there is no end to reach and
  /// no jump back to the start.
  Widget _endlessRow() {
    Widget spaced(int i) => Padding(
      padding: const EdgeInsets.only(right: _gap),
      child: _pill(i),
    );
    return CustomScrollView(
      controller: _loop,
      scrollDirection: Axis.horizontal,
      center: _origin,
      slivers: [
        SliverList(
          delegate: SliverChildBuilderDelegate((_, i) => spaced(-1 - i)),
        ),
        SliverList(
          key: _origin,
          delegate: SliverChildBuilderDelegate((_, i) => spaced(i)),
        ),
      ],
    );
  }

  /// The pill at [position]; positions past either end wrap round.
  Widget _pill(int position) {
    final tone = widget.tone;
    final index = position % widget.actions.length;
    final round = (position - index) ~/ widget.actions.length;
    final a = widget.actions[index];
    const height = InboxActionPills.height;
    const iconDisc = InboxActionPills.iconDisc;
    return Semantics(
      button: true,
      label: a.semantics,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onAction(a);
        },
        child: Container(
          key: ValueKey(
            round == 0
                ? 'inbox_action_${a.name}'
                : 'inbox_action_${a.name}@$round',
          ),
          height: height,
          padding: const EdgeInsets.only(left: 6, right: 16),
          decoration: BoxDecoration(
            color: tone.chipFill,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: iconDisc,
                height: iconDisc,
                decoration: BoxDecoration(
                  color: a.color,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(a.icon, size: 20, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Text(a.label, style: _labelStyle),
            ],
          ),
        ),
      ),
    );
  }
}

/// Softens the edges the row carries on past. Which edges fade is a value, not
/// a key: a change repaints the mask and never rebuilds the row under it.
class InboxPillsFade extends StatelessWidget {
  const InboxPillsFade({
    super.key,
    required this.left,
    required this.right,
    required this.child,
  });

  final bool left;
  final bool right;
  final Widget child;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) {
      final fadeStop = (InboxActionPills.fadeWidth / bounds.width).clamp(
        0.0,
        0.4,
      );
      return LinearGradient(
        colors: [
          left ? Colors.transparent : Colors.black,
          Colors.black,
          Colors.black,
          right ? Colors.transparent : Colors.black,
        ],
        stops: [0, fadeStop, 1 - fadeStop, 1],
      ).createShader(bounds);
    },
    child: child,
  );
}
