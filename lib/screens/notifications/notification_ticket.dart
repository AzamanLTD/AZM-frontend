/// "Needs you": the tickets at the top of the Notification Center.
///
/// A ticket is a notched card with what someone is waiting for and the
/// buttons that settle it. A button that asks the server shows that it is
/// working, and the ticket leaves only when the server said yes; a refusal is
/// written on the ticket itself, in plain words, and the ticket stays.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_picture.dart';
import 'package:azaman/screens/notifications/notification_ticket_actions.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_reminder_ticket.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart' show AzTwoTone;

/// The paper and ink of the tickets, the chips and the header's buttons: the
/// frame's own button colour on the white tone, where the Home tickets' pale
/// paper would be lost, and the Home tickets' deep paper on the dark one.
({Color paper, HomeTicketInk ink}) notificationPaper(ThemeProvider theme) {
  final dark = theme.colors.isDark;
  return (
    paper: dark
        ? kHomeTicketFamilyTones[theme.cardVariant]![0].resolve(true)
        : AzTwoTone.of(theme).chipFill,
    ink: HomeTicketInk.of(dark),
  );
}

/// The row of tickets. It keeps a ticket that has been settled on screen for
/// the moment it takes to fly off.
class NotificationTicketDeck extends StatefulWidget {
  const NotificationTicketDeck({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onSettled,
    this.empty = const SizedBox.shrink(),
  });

  final List<NeedsYouItem> items;

  /// Shown once the last ticket has left the screen.
  final Widget empty;

  /// Goes to the page behind a ticket.
  final void Function(NeedsYouItem item, String route) onOpen;

  /// The server said yes; the sentence says what happened.
  final void Function(NeedsYouItem item, String sentence) onSettled;

  /// How long a settled ticket takes to leave.
  static const Duration leave = Duration(milliseconds: 420);

  @override
  State<NotificationTicketDeck> createState() => _NotificationTicketDeckState();
}

class _NotificationTicketDeckState extends State<NotificationTicketDeck> {
  /// What is on screen: the items, and those on their way out in the place
  /// they had.
  late List<NeedsYouItem> _shown = widget.items;
  final Set<String> _leaving = {};

  @override
  void didUpdateWidget(NotificationTicketDeck old) {
    super.didUpdateWidget(old);
    final now = {for (final i in widget.items) i.key};
    _leaving.removeWhere(now.contains);
    if (!AzMotion.of(context).travel) {
      _leaving.clear();
      _shown = widget.items;
      return;
    }
    final next = [...widget.items];
    for (var at = 0; at < _shown.length; at++) {
      final item = _shown[at];
      if (now.contains(item.key)) continue;
      _leaving.add(item.key);
      next.insert(math.min(at, next.length), item);
    }
    _shown = next;
  }

  void _gone(String key) {
    if (!mounted) return;
    setState(() {
      _leaving.remove(key);
      _shown = [
        for (final i in _shown)
          if (i.key != key) i,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_shown.isEmpty) return widget.empty;
    final alone = _shown.length == 1;
    return LayoutBuilder(
      builder: (context, box) {
        final full = box.maxWidth - 40;
        final width = alone ? full : math.min(272.0, full);
        return SingleChildScrollView(
          key: const ValueKey('notification-ticket-deck'),
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          physics: _DeckPhysics(step: width + 12),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in _shown)
                  _Leaving(
                    key: ValueKey('ticket-slot-${item.key}'),
                    leaving: _leaving.contains(item.key),
                    onGone: () => _gone(item.key),
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: item.key == _shown.last.key ? 0 : 12,
                      ),
                      child: SizedBox(
                        width: width,
                        child: NotificationTicket(
                          item: item,
                          onOpen: (route) => widget.onOpen(item, route),
                          onSettled: (text) => widget.onSettled(item, text),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Flies a settled ticket up and closes the gap it leaves.
class _Leaving extends StatelessWidget {
  const _Leaving({
    super.key,
    required this.leaving,
    required this.onGone,
    required this.child,
  });

  final bool leaving;
  final VoidCallback onGone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: leaving ? 1 : 0),
      duration: NotificationTicketDeck.leave,
      onEnd: () {
        if (leaving) onGone();
      },
      builder: (context, t, child) {
        final fly = Curves.easeInCubic.transform((t / 0.7).clamp(0.0, 1.0));
        final close = Curves.easeOutCubic.transform(
          ((t - 0.45) / 0.55).clamp(0.0, 1.0),
        );
        return IgnorePointer(
          ignoring: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1 - close,
              child: Opacity(
                opacity: 1 - fly,
                child: Transform.translate(
                  offset: Offset(0, -120 * fly),
                  child: Transform.rotate(angle: -0.14 * fly, child: child),
                ),
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Comes to rest on the start of a ticket.
class _DeckPhysics extends ScrollPhysics {
  const _DeckPhysics({required this.step, super.parent});

  final double step;

  @override
  _DeckPhysics applyTo(ScrollPhysics? ancestor) =>
      _DeckPhysics(step: step, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange || position.maxScrollExtent <= 0) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    var page = position.pixels / step;
    if (velocity < -tolerance.velocity) {
      page -= 0.5;
    } else if (velocity > tolerance.velocity) {
      page += 0.5;
    }
    final target = (page.roundToDouble() * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// One ticket.
class NotificationTicket extends ConsumerStatefulWidget {
  const NotificationTicket({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onSettled,
  });

  final NeedsYouItem item;
  final void Function(String route) onOpen;
  final void Function(String sentence) onSettled;

  @override
  ConsumerState<NotificationTicket> createState() => _NotificationTicketState();
}

class _NotificationTicketState extends ConsumerState<NotificationTicket> {
  NeedsYouVerb? _working;
  NeedsYouButton? _asking;
  bool _settled = false;
  String? _problem;

  Future<void> _press(NeedsYouButton button) async {
    if (_working != null || _settled) return;
    if (button.verb == NeedsYouVerb.open) {
      final route = button.route;
      if (route != null) widget.onOpen(route);
      return;
    }
    if (button.askAgain != null && _asking == null) {
      AzamanHaptics.toggle();
      setState(() {
        _asking = button;
        _problem = null;
      });
      return;
    }
    if (button.verb.aboutMoney && !await askForMoney(context)) return;
    if (!mounted || _working != null || _settled) return;
    AzamanHaptics.confirm();
    setState(() {
      _working = button.verb;
      _problem = null;
    });
    // Read before the wait: the ticket may leave the screen meanwhile.
    final settled = widget.onSettled;
    try {
      final sentence = await ref.read(ticketAnswerProvider)(
        widget.item,
        button.verb,
      );
      if (mounted) {
        setState(() {
          _working = null;
          _settled = true;
        });
      }
      settled(sentence);
    } catch (error) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _working = null;
        _asking = null;
        _problem = ticketFailure(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final item = widget.item;
    final (:paper, :ink) = notificationPaper(theme);
    final asking = _asking;
    final idle = _working == null && !_settled;

    final detail = _problem ?? asking?.askAgain ?? item.detail;
    final buttons = asking != null
        ? [
            _TicketButton(
              key: ValueKey('ticket-confirm-${item.key}'),
              label: 'Report it',
              solid: true,
              dark: dark,
              ink: ink,
              working: _working != null,
              onTap: idle ? () => _press(asking) : null,
            ),
            _TicketButton(
              key: ValueKey('ticket-back-${item.key}'),
              label: 'Go back',
              dark: dark,
              ink: ink,
              onTap: idle ? () => setState(() => _asking = null) : null,
            ),
          ]
        : [
            for (final (i, b) in [item.primary, ?item.secondary].indexed)
              _TicketButton(
                key: ValueKey(
                  'ticket-${i == 0 ? 'primary' : 'secondary'}-${item.key}',
                ),
                label: b.label,
                solid: i == 0,
                dark: dark,
                ink: ink,
                working: _working == b.verb,
                onTap: idle ? () => _press(b) : null,
              ),
          ];

    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stub = 20.0 + math.max(48.0, 26 * scale + 16);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: CustomPaint(
        painter: _TicketPaper(
          paper: paper,
          line: ink.primary.withValues(alpha: 0.24),
          stub: stub,
        ),
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 16, 14),
                child: Row(
                  children: [
                    NotificationPicture(
                      icon: item.icon,
                      color: Color(item.color),
                      ground: paper,
                      dark: dark,
                      photoUrl: item.photoUrl,
                      name: item.name,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MergeSemantics(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink.primary,
                                fontSize: 15.5,
                                height: 1.2,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Semantics(
                              liveRegion: _problem != null || asking != null,
                              child: Text(
                                detail,
                                maxLines: _problem != null || asking != null
                                    ? 4
                                    : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ink.secondary,
                                  fontSize: 13,
                                  height: 1.3,
                                  fontWeight: _problem != null
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: stub,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: [
                    for (final (i, b) in buttons.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: b),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TicketButton extends StatelessWidget {
  const _TicketButton({
    super.key,
    required this.label,
    required this.dark,
    required this.ink,
    required this.onTap,
    this.solid = false,
    this.working = false,
  });

  final String label;
  final bool dark;
  final HomeTicketInk ink;
  final VoidCallback? onTap;
  final bool solid;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final fill = solid
        ? (dark ? Colors.white : const Color(0xFF0B1220))
        : ink.primary.withValues(alpha: 0.10);
    final text = solid
        ? (dark ? const Color(0xFF0B1220) : Colors.white)
        : ink.primary;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: working ? '$label, working' : label,
      liveRegion: working,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null && !working ? 0.5 : 1,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: ShapeDecoration(
              color: fill,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (working && AzMotion.of(context).travel) ...[
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: text,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      working ? 'Working\u2026' : label,
                      maxLines: 1,
                      style: TextStyle(
                        color: text,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.none,
                      ),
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

/// The paper: a rounded card with a bite out of each side where the stub
/// tears off, and the dashed line between them.
class _TicketPaper extends CustomPainter {
  const _TicketPaper({
    required this.paper,
    required this.line,
    required this.stub,
  });

  final Color paper;
  final Color line;

  /// Height of the part under the line.
  final double stub;

  static const double _notch = 9;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - stub;
    final card = Path()
      ..addPath(
        ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(46),
        ).getOuterPath(Offset.zero & size),
        Offset.zero,
      );
    final bites = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, y), radius: _notch))
      ..addOval(Rect.fromCircle(center: Offset(size.width, y), radius: _notch));
    canvas.drawPath(
      Path.combine(PathOperation.difference, card, bites),
      Paint()..color = paper,
    );
    final dash = Paint()
      ..color = line
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var x = _notch + 7; x < size.width - _notch - 6; x += 9) {
      canvas.drawLine(Offset(x, y), Offset(x + 4, y), dash);
    }
  }

  @override
  bool shouldRepaint(_TicketPaper old) =>
      old.paper != paper || old.line != line || old.stub != stub;
}
