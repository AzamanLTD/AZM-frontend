// =============================================================================
// TICKET DETAIL — one in-chat money ticket, opened like a receipt.
//
// Upper tone: who, how much, the state in plain words and the actions that
// really exist for this state (so the main choice is on screen without a
// scroll). Lower tone: a paper card with from and to (squircle pictures), the
// note, the date and time in the viewer's local time, the method and a
// reference that copies. The actions are:
//
//   received open request   Pay, Decline
//   my own open request     none (the backend has no cancel and no reminder,
//                           so none is offered; the page says who it waits on)
//   paid                    View receipt (the existing receipt screen), Share
//   declined or expired     Request again (only for a request I made)
//
// Pay, Decline and Request again close this page and hand the choice back to
// the thread ([TicketDetailAction]); the thread runs the same audited rails it
// always used (biometric gate, idempotent calls), so nothing here claims money
// moved. The Seal confirms only a payment the server confirmed.
//
// Borrowed, and from where:
//   * Cash App: the amount is the hero, with the state under it in words;
//   * Revolut: a status chip plus a plain list of facts, and Share as a
//     first-class action on a completed payment;
//   * Monzo: the other person's picture leads, and the closed-unpaid state
//     offers a one-tap repeat (Request again);
//   * WhatsApp Pay: from and to as a pair of faces, the reference with a copy
//     control, and a single confirmation line.
//
// Effects: the hero rises in Full and Lite, and is still in Still (reduced
// motion resolves to Still). The Seal animates in Full only.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/models/chat_ticket_detail.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/activity/transaction_receipt_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class TicketDetailScreen extends ConsumerStatefulWidget {
  const TicketDetailScreen({super.key, required this.detail});

  final TicketDetail detail;

  /// Opens the page; resolves to what the viewer chose, or null on back.
  static Future<TicketDetailAction?> open(
    BuildContext context,
    TicketDetail detail,
  ) => pushWithVerticalTransition<TicketDetailAction>(
    context,
    TicketDetailScreen(detail: detail),
  );

  @override
  ConsumerState<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends ConsumerState<TicketDetailScreen> {
  bool _copied = false;
  String? _note;

  TicketDetail get d => widget.detail;

  @override
  Widget build(BuildContext context) {
    final locked = !ref.watch(moneyAccessProvider).canViewMoney;
    final theme = ref.watch(themeProvider);
    final tier = azTierOf(context, ref);
    final accent = azSealAccent(store: null, variant: theme.cardVariant);
    return AzTwoToneFrame(
      title: d.kindLabel,
      doodles: DoodlePage.bills,
      upper: (context, tone) => _Hero(
        detail: d,
        tone: tone,
        locked: locked,
        rise: tier != AzTier.still,
        actions: _actions(tone, locked),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          children: [
            _Paper(
              detail: d,
              tone: tone,
              locked: locked,
              accent: accent,
              animateSeal: tier == AzTier.full,
              copied: _copied,
              onCopy: _copyRef,
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _note!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tone.lowerSecondaryInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Money moves only through the thread's own rails; a locked wallet answers
  /// with the lock feedback, not silence.
  VoidCallback _gated(bool locked, VoidCallback go) =>
      locked ? () => blockedMoneyAccessFeedback(ref) : go;

  /// The actions sit on the upper tone under the state, so the main choice
  /// is on screen without a scroll on a small phone.
  Widget? _actions(AzTwoTone tone, bool locked) {
    final items = <_ActionSpec>[
      if (d.canDecline)
        _ActionSpec(
          key: 'ticket-decline',
          icon: HugeIconsStroke.cancel01,
          label: 'Decline',
          primary: false,
          onTap: _gated(
            locked,
            () => Navigator.of(context).pop(TicketDetailAction.decline),
          ),
        ),
      if (d.canPay)
        _ActionSpec(
          key: 'ticket-pay',
          icon: HugeIconsStroke.moneySend01,
          label: 'Pay',
          primary: true,
          onTap: _gated(
            locked,
            () => Navigator.of(context).pop(TicketDetailAction.pay),
          ),
        ),
      if (d.canReceipt)
        _ActionSpec(
          key: 'ticket-receipt',
          icon: HugeIconsStroke.invoice01,
          label: 'View receipt',
          primary: true,
          onTap: _gated(locked, _openReceipt),
        ),
      if (d.canShare)
        _ActionSpec(
          key: 'ticket-share',
          icon: HugeIconsStroke.share01,
          label: 'Share',
          primary: false,
          onTap: _gated(locked, _share),
        ),
      if (d.canRequestAgain)
        _ActionSpec(
          key: 'ticket-request-again',
          icon: HugeIconsStroke.moneyReceive01,
          label: 'Request again',
          primary: true,
          onTap: () =>
              Navigator.of(context).pop(TicketDetailAction.requestAgain),
        ),
    ];
    if (items.isEmpty) return null;
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: _Action(
              key: ValueKey(items[i].key),
              spec: items[i],
              tone: tone,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _copyRef() async {
    final ref = d.reference;
    if (ref == null) return;
    await Clipboard.setData(ClipboardData(text: ref));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  void _openReceipt() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransactionReceiptScreen(entry: d.receiptEntry()),
      ),
    );
  }

  Future<void> _share() async {
    try {
      await SharePlus.instance.share(ShareParams(text: d.shareText()));
    } catch (_) {
      if (mounted) setState(() => _note = 'We could not share this.');
    }
  }
}

@immutable
class _ActionSpec {
  const _ActionSpec({
    required this.key,
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final String key;
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.detail,
    required this.tone,
    required this.locked,
    required this.rise,
    this.actions,
  });

  final Widget? actions;
  final TicketDetail detail;
  final AzTwoTone tone;
  final bool locked;
  final bool rise;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final d = detail;
    final amount = locked ? 'GH\u{20B5} ••••' : d.amountText();
    final struck = d.closedUnpaid || d.state == TicketState.failed;
    final (chipFill, chipInk) = switch (d.state) {
      TicketState.paid => (c.success.withValues(alpha: 0.14), c.success),
      TicketState.declined ||
      TicketState.failed => (c.danger.withValues(alpha: 0.14), c.danger),
      _ => (tone.chipFill, c.textPrimary),
    };
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        children: [
          ChatAvatar(
            key: const ValueKey('ticket-peer-avatar'),
            imageUrl: d.peer.avatarUrl,
            name: d.peer.name,
            size: 76,
            fallbackFill: tone.chipFill,
            fallbackInk: c.textPrimary,
          ),
          const SizedBox(height: 14),
          Text(
            d.eyebrow,
            key: const ValueKey('ticket-eyebrow'),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              amount,
              key: const ValueKey('ticket-amount'),
              style:
                  AzText.money(
                    struck ? c.textSecondary : c.textPrimary,
                    size: 46,
                    weight: FontWeight.w600,
                    tracking: -1,
                    height: 1.1,
                  ).copyWith(
                    decoration: struck && !locked
                        ? TextDecoration.lineThrough
                        : null,
                  ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            key: const ValueKey('ticket-state-chip'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: ShapeDecoration(
              color: chipFill,
              shape: activitySquircle(32),
            ),
            child: Text(
              d.stateLabel,
              style: TextStyle(
                color: chipInk,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (actions != null) ...[const SizedBox(height: 18), actions!],
        ],
      ),
    );
    if (!rise) return body;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 10),
          child: child,
        ),
      ),
      child: body,
    );
  }
}

class _Paper extends StatelessWidget {
  const _Paper({
    required this.detail,
    required this.tone,
    required this.locked,
    required this.accent,
    required this.animateSeal,
    required this.copied,
    required this.onCopy,
  });

  final TicketDetail detail;
  final AzTwoTone tone;
  final bool locked;
  final Color accent;
  final bool animateSeal;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final lower = tone.lower;
    final ref = d.reference;
    final line = d.stateLine;
    return Container(
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(52),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
            child: Column(
              children: [
                _PartyLine(label: 'From', party: d.from, tone: tone),
                _PartyLine(label: 'To', party: d.to, tone: tone),
                if (d.note != null)
                  _Line(label: 'Note', value: d.note!, tone: tone),
                _Line(label: 'Date', value: d.dateText(), tone: tone),
                _Line(label: 'Time', value: d.timeText(), tone: tone),
                _Line(
                  label: 'Method',
                  value: d.method ?? kActivityUnknown,
                  tone: tone,
                ),
                _Line(
                  key: const ValueKey('ticket-reference'),
                  label: 'Reference',
                  value: ref == null
                      ? kActivityUnknown
                      : (locked ? '•••• ••••' : ref),
                  tone: tone,
                  trailing: ref == null || locked
                      ? null
                      : Semantics(
                          button: true,
                          label: copied ? 'Copied' : 'Copy reference',
                          excludeSemantics: true,
                          child: ScaleTap(
                            key: const ValueKey('ticket-copy'),
                            onTap: onCopy,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Icon(
                                copied
                                    ? HugeIconsStroke.checkmarkCircle02
                                    : HugeIconsStroke.copy01,
                                size: 18,
                                color: copied
                                    ? lower.success
                                    : lower.textSecondary,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          ReceiptTearLine(tone: tone),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: Column(
              children: [
                if (d.paid)
                  AzSeal(
                    key: const ValueKey('ticket-seal'),
                    state: AzSealState.confirmed,
                    accent: accent,
                    size: 84,
                    animate: animateSeal,
                  ),
                if (line != null) ...[
                  SizedBox(height: d.paid ? 10 : 2),
                  Text(
                    line,
                    key: const ValueKey('ticket-state-line'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: lower.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PartyLine extends StatelessWidget {
  const _PartyLine({
    required this.label,
    required this.party,
    required this.tone,
  });

  final String label;
  final TicketParty party;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final name = party.isYou ? '${party.name} (you)' : party.name;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: tone.lowerSecondaryInk,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              name,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tone.lower.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          ChatAvatar(
            key: ValueKey('ticket-${label.toLowerCase()}-avatar'),
            imageUrl: party.avatarUrl,
            name: party.name,
            size: 32,
            fallbackFill: tone.chipFill,
            fallbackInk: tone.lower.textPrimary,
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.label,
    required this.value,
    required this.tone,
    this.trailing,
  });

  final String label;
  final String value;
  final AzTwoTone tone;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: tone.lowerSecondaryInk,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.money(
                tone.lower.textPrimary,
                size: 15,
                weight: FontWeight.w600,
                tracking: 0,
                height: 1.3,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({super.key, required this.spec, required this.tone});

  final _ActionSpec spec;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final upper = tone.upper;
    final fill = spec.primary ? upper.textPrimary : tone.chipFill;
    final ink = spec.primary ? tone.upperFill : upper.textPrimary;
    return Semantics(
      button: true,
      label: spec.label,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: () {
          HapticFeedback.selectionClick();
          spec.onTap();
        },
        child: Container(
          height: 52,
          decoration: ShapeDecoration(color: fill, shape: activitySquircle(52)),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(spec.icon, size: 19, color: ink),
                const SizedBox(width: 8),
                Text(
                  spec.label,
                  style: TextStyle(
                    color: ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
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
