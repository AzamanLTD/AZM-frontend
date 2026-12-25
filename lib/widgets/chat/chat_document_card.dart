// =============================================================================
// CHAT DOCUMENT CARD — a bill, a payment request, a split or a receipt that
// something ELSE put into the conversation
//
// A message bubble is somebody talking. A document is somebody handing you a
// piece of paper, so it must never read as one more bubble. This one shell is
// used by every finance item in a thread:
//
//   * its own SHAPE: a sender-aligned ticket with a torn (perforated) edge
//     between the issuer's band and the paper below it; a receipt also has a
//     saw-tooth bottom edge. Bubbles are rounded and sit on a side;
//   * its own TWO TONES: an upper BAND in the issuer's colour carrying the
//     issuer's mark (the Azaman arch for Azaman, the business's avatar for a
//     restaurant or store, the person's avatar for a friend asking for
//     money), the document name, a status chip and the amount in large
//     tabular figures; and the PAPER below it with the itemised lines,
//     people, a note and the actions;
//   * its own ENTRANCE: it is delivered, sliding in from the side it came from
//     (Full: a springy slide with a small tilt that settles; Lite: a short
//     slide and fade; Still: no movement). It plays once
//     per document on this device run, so scrolling back never replays it.
//
// Rules held here, not left to the caller:
//   * the card never says "Paid" itself: the caller passes a status only from
//     the server's word, and [ChatDocStatus.unknown] reads "—";
//   * a seal is drawn only when [sealConfirmed] is true (the caller's server
//     confirmation), never as decoration;
//   * actions are drawn only when the caller gives them. A locked action is
//     simply not passed, so there is no disabled "Pay" and no lock glyph;
//   * the band is the upper tone, so the faint watermark lives there and
//     nowhere on the paper.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';
import 'package:azaman/widgets/home/azaman_card_face.dart'
    show kAzamanMarkAspect;
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// ── Who issued it ───────────────────────────────────────────────────────────

enum ChatDocIssuerKind { azaman, business, person }

/// The party whose mark the card carries.
@immutable
class ChatDocIssuer {
  const ChatDocIssuer.azaman()
    : kind = ChatDocIssuerKind.azaman,
      name = 'Azaman',
      avatarUrl = null,
      color = null;

  const ChatDocIssuer.business({required this.name, this.avatarUrl, this.color})
    : kind = ChatDocIssuerKind.business;

  const ChatDocIssuer.person({required this.name, this.avatarUrl, this.color})
    : kind = ChatDocIssuerKind.person;

  final ChatDocIssuerKind kind;
  final String name;
  final String? avatarUrl;

  /// The issuer's own colour, when it has set one.
  final Color? color;

  /// Deep band colours a business without a set colour is given, chosen by
  /// its name so the same business always looks the same.
  static const List<Color> _palette = [
    Color(0xFF1D4ED8),
    Color(0xFF047857),
    Color(0xFF7C3AED),
    Color(0xFFBE123C),
    Color(0xFFB45309),
    Color(0xFF0E7490),
    Color(0xFFC2410C),
  ];

  /// The band colour for this issuer. [personDefault] is used for a person
  /// who has no colour of their own.
  Color bandColor(Color personDefault) {
    if (color != null) return color!;
    if (kind == ChatDocIssuerKind.azaman) return const Color(0xFF0B1220);
    // The viewer's own documents take their accent; everyone else gets a
    // colour from their name, so the same sender always looks the same.
    if (kind == ChatDocIssuerKind.person && name == 'You') return personDefault;
    var h = 0;
    for (final u in name.toLowerCase().codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return _palette[h % _palette.length];
  }

  /// Reads a "#RRGGBB" string; null when it is not one.
  static Color? parseHex(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(raw.trim());
    if (m == null) return null;
    return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
  }
}

// ── Status, lines, actions ──────────────────────────────────────────────────

enum ChatDocStatusKind { confirmed, waiting, closed, unknown }

@immutable
class ChatDocStatus {
  const ChatDocStatus(this.kind, this.label, {this.chipKey});

  /// A status the server confirmed ("Paid").
  const ChatDocStatus.confirmed(String label, {Key? chipKey})
    : this(ChatDocStatusKind.confirmed, label, chipKey: chipKey);

  /// Still open ("Waiting").
  const ChatDocStatus.waiting(String label, {Key? chipKey})
    : this(ChatDocStatusKind.waiting, label, chipKey: chipKey);

  /// Over without being paid ("Declined", "Withdrawn", "Closed").
  const ChatDocStatus.closed(String label, {Key? chipKey})
    : this(ChatDocStatusKind.closed, label, chipKey: chipKey);

  /// The server did not say.
  const ChatDocStatus.unknown({Key? chipKey})
    : this(ChatDocStatusKind.unknown, '—', chipKey: chipKey);

  final ChatDocStatusKind kind;
  final String label;
  final Key? chipKey;
}

/// One itemised line: "Jollof rice x2 ........ GH₵ 80.00".
@immutable
class ChatDocLine {
  const ChatDocLine(this.label, this.value);
  final String label;
  final String value;
}

@immutable
class ChatDocAction {
  const ChatDocAction({
    required this.label,
    required this.onTap,
    this.primary = false,
    this.actionKey,
  });

  final String label;

  /// Null draws the action disabled (busy, or the server has not said yet).
  final VoidCallback? onTap;
  final bool primary;
  final Key? actionKey;
}

// ── Delivery: once per document ─────────────────────────────────────────────

/// Remembers which documents have already been delivered during this run, so
/// a scroll back or a rebuild never replays the entrance.
class ChatDocumentDelivery {
  ChatDocumentDelivery._();
  static final ChatDocumentDelivery instance = ChatDocumentDelivery._();

  final Set<String> _seen = <String>{};

  /// True exactly once per [key].
  bool claim(String key) => _seen.add(key);

  @visibleForTesting
  void resetForTest() => _seen.clear();
}

// ── The card ────────────────────────────────────────────────────────────────

class ChatDocumentCard extends ConsumerStatefulWidget {
  const ChatDocumentCard({
    super.key,
    required this.issuer,
    required this.docLabel,
    required this.tone,
    required this.amountText,
    required this.fromMe,
    this.eyebrow,
    this.status,
    this.title,
    this.amountStruck = false,
    this.amountMasked = false,
    this.lines = const [],
    this.body,
    this.note,
    this.actions = const [],
    this.sealConfirmed = false,
    this.sealAmountText,
    this.sentAt,
    this.deliveryKey,
    this.zigzag = false,
    this.onOpen,
  });

  /// Tapping the ticket (outside its own buttons) opens its detail page.
  /// Null: the ticket is not tappable.
  final VoidCallback? onOpen;

  final ChatDocIssuer issuer;

  /// "Bill", "Split", "Payment request", "Receipt".
  final String docLabel;
  final ChatTone tone;

  /// The amount exactly as it is shown: already money-gated ("••••") and
  /// already a dash when unknown.
  final String amountText;

  /// True when the viewer sent it; the card slides in from that side.
  final bool fromMe;

  /// The small line above the amount ("Amount due", "Your share").
  final String? eyebrow;
  final ChatDocStatus? status;
  final String? title;
  final bool amountStruck;

  /// While the money lock hides figures the amount is hidden from assistive
  /// tech too.
  final bool amountMasked;
  final List<ChatDocLine> lines;

  /// Extra paper content (people and progress for a split).
  final Widget? body;
  final String? note;
  final List<ChatDocAction> actions;

  /// The server confirmed the payment: draw the seal on the band.
  final bool sealConfirmed;

  /// What the seal may show; null shows none.
  final String? sealAmountText;
  final DateTime? sentAt;

  /// One document, one key (a message id or a request id); null never plays
  /// the entrance.
  final String? deliveryKey;

  /// A receipt's torn, saw-tooth bottom edge.
  final bool zigzag;

  static const double maxWidth = 248;

  /// A ticket is about a bubble wide: never more than this share of the
  /// thread, so it reads as a message from one side, not a full-width banner.
  static const double widthFactor = 0.78;

  @override
  ConsumerState<ChatDocumentCard> createState() => _ChatDocumentCardState();
}

class _ChatDocumentCardState extends ConsumerState<ChatDocumentCard> {
  /// The band's height: where the card tears.
  final ValueNotifier<double> _tear = ValueNotifier<double>(0);
  bool _expanded = false;

  @override
  void dispose() {
    _tear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final tone = w.tone;
    final issuer = w.issuer;
    final tier = azTierOf(context, ref);
    final dark = tone.isDark;
    final band = w.fromMe ? tone.outgoingFill : tone.incomingFill;
    final bandInk = w.fromMe ? tone.outgoingInk : tone.incomingInk;
    final paper = tone.incomingFill;
    final ink = tone.incomingInk;
    final meta = tone.incomingMeta;
    final soft = tone.incomingQuoteFill;
    final hasItems = w.zigzag && w.lines.isNotEmpty && !w.amountMasked;
    final compactTransfer = w.sealConfirmed && w.onOpen != null && !w.zigzag;
    final showItems = hasItems && _expanded;
    final open =
        w.onOpen ??
        (hasItems ? () => setState(() => _expanded = !_expanded) : null);
    final caption = hasItems
        ? (showItems ? 'Hide items' : 'View receipt')
        : compactTransfer
        ? 'View transfer'
        : null;
    final card = _Ticket(
      tear: _tear,
      paper: paper,
      lineColor: dark ? const Color(0x40FFFFFF) : const Color(0x33000000),
      shadow: dark ? const Color(0x40000000) : const Color(0x16101828),
      zigzag: w.zigzag,
      tight: w.fromMe ? _TightCorner.right : _TightCorner.left,
      band: _SizeReporter(
        onHeight: (h) => _tear.value = h,
        child: _Band(
          issuer: issuer,
          docLabel: w.docLabel,
          color: band,
          ink: bandInk,
          eyebrow: compactTransfer ? null : w.eyebrow,
          status: w.status,
          title: w.zigzag && !showItems && w.sealConfirmed ? null : w.title,
          amountText: w.amountText,
          amountStruck: w.amountStruck,
          amountMasked: w.amountMasked,
          sealConfirmed: w.sealConfirmed,
          sealAmountText: w.sealAmountText,
          animateSeal: false,
          onReveal: w.amountMasked
              ? () => blockedMoneyAccessFeedback(ref)
              : null,
        ),
      ),
      paperChild: _Paper(
        ink: ink,
        meta: meta,
        soft: soft,
        lines: compactTransfer || (hasItems && !showItems) ? const [] : w.lines,
        body: w.body,
        note: compactTransfer ? null : w.note,
        caption: caption,
        actions: w.actions,
        bandColor: band,
        bandInk: bandInk,
        sentAt: w.sentAt,
        issuedByAzaman: issuer.kind == ChatDocIssuerKind.azaman,
        zigzag: w.zigzag,
      ),
    );

    final side = w.fromMe ? Alignment.centerRight : Alignment.centerLeft;
    return LayoutBuilder(
      builder: (context, box) {
        final cap = box.maxWidth.isFinite
            ? math.min(
                ChatDocumentCard.maxWidth,
                box.maxWidth * ChatDocumentCard.widthFactor,
              )
            : ChatDocumentCard.maxWidth;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Align(
            key: const ValueKey('chat-doc-side'),
            alignment: side,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: cap),
              child: _Delivered(
                deliveryKey: w.deliveryKey,
                tier: tier,
                fromRight: w.fromMe,
                child: open == null
                    ? card
                    : Semantics(
                        button: true,
                        label: caption ?? 'Open details',
                        child: GestureDetector(
                          key: const ValueKey('chat-doc-open'),
                          behavior: HitTestBehavior.translucent,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            open();
                          },
                          child: card,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Band ────────────────────────────────────────────────────────────────────

class _Band extends StatelessWidget {
  const _Band({
    required this.issuer,
    required this.docLabel,
    required this.color,
    required this.ink,
    required this.amountText,
    required this.amountStruck,
    required this.amountMasked,
    required this.sealConfirmed,
    required this.animateSeal,
    this.onReveal,
    this.eyebrow,
    this.status,
    this.title,
    this.sealAmountText,
  });

  final ChatDocIssuer issuer;
  final String docLabel;
  final Color color;
  final Color ink;
  final String? eyebrow;
  final ChatDocStatus? status;
  final String? title;
  final String amountText;
  final bool amountStruck;
  final bool amountMasked;
  final bool sealConfirmed;
  final bool animateSeal;
  final String? sealAmountText;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final top = Color.alphaBlend(ink.withValues(alpha: 0.025), color);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, color],
        ),
      ),
      child: Stack(
        children: [
          // Watermark: the issuer's mark, huge and faint, on the upper tone.
          Positioned(
            right: -26,
            bottom: -34,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: _Watermark(issuer: issuer, ink: ink),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _IssuerMark(issuer: issuer, ink: ink, size: 26),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            issuer.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 14.5,
                              height: 1.15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            docLabel.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink.withValues(alpha: 0.7),
                              fontSize: 10.5,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (status != null) ...[
                      const SizedBox(width: 6),
                      // Sized to its words, so it sits flush right and the
                      // issuer's name gets the rest of the line.
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _StatusChip(status: status!, ink: ink),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                if (eyebrow != null)
                  Text(
                    eyebrow!,
                    style: TextStyle(
                      color: ink.withValues(alpha: 0.72),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const SizedBox(height: 2),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: amountMasked ? onReveal : null,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Semantics(
                          excludeSemantics: amountMasked,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: _Amount(
                              text: amountText,
                              ink: ink,
                              struck: amountStruck,
                            ),
                          ),
                        ),
                      ),
                      if (amountMasked && onReveal != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          key: const ValueKey('chat-doc-reveal'),
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: ink.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Tooltip(
                            message: 'Hidden, tap to reveal',
                            child: Icon(
                              HugeIconsStroke.viewOff,
                              size: 20,
                              color: ink,
                            ),
                          ),
                        ),
                      ],
                      if (sealConfirmed) ...[
                        const SizedBox(width: 8),
                        KeyedSubtree(
                          key: const ValueKey('chat-doc-seal'),
                          child: AzSeal(
                            state: AzSealState.confirmed,
                            // The seal paints white arches. A white disc
                            // makes the confirmation mark disappear.
                            accent: ink.computeLuminance() > 0.45
                                ? Color.alphaBlend(
                                    const Color(0x99000000),
                                    color,
                                  )
                                : ink,
                            amountText: sealAmountText,
                            size: 32,
                            animate: animateSeal,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (title != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    title!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink.withValues(alpha: 0.92),
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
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

class _Watermark extends StatelessWidget {
  const _Watermark({required this.issuer, required this.ink});
  final ChatDocIssuer issuer;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final faint = ink.withValues(alpha: 0.07);
    if (issuer.kind == ChatDocIssuerKind.azaman) {
      return SvgPicture.asset(
        'assets/brand/azaman_mark.svg',
        width: 150 * kAzamanMarkAspect,
        height: 150,
        colorFilter: ColorFilter.mode(faint, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
    }
    final initial = issuer.name.trim().isEmpty
        ? ''
        : issuer.name.trim().characters.first.toUpperCase();
    return Text(
      initial,
      style: TextStyle(
        color: faint,
        fontSize: 170,
        height: 1,
        fontWeight: FontWeight.w900,
      ),
    );
  }
}

class _IssuerMark extends StatelessWidget {
  const _IssuerMark({
    required this.issuer,
    required this.ink,
    required this.size,
  });
  final ChatDocIssuer issuer;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (issuer.kind == ChatDocIssuerKind.azaman) {
      return Container(
        key: const ValueKey('chat-doc-mark-azaman'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: ink.withValues(alpha: 0.14),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(size * 0.62),
          ),
        ),
        child: SvgPicture.asset(
          'assets/brand/azaman_mark.svg',
          width: size * 0.56 * kAzamanMarkAspect,
          height: size * 0.56,
          colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
          excludeFromSemantics: true,
        ),
      );
    }
    return KeyedSubtree(
      key: ValueKey(
        issuer.kind == ChatDocIssuerKind.business
            ? 'chat-doc-mark-business'
            : 'chat-doc-mark-person',
      ),
      child: ChatAvatar(
        name: issuer.name,
        imageUrl: issuer.avatarUrl,
        size: size,
        cornerRadius: size * 0.34,
        fallbackFill: ink.withValues(alpha: 0.18),
        fallbackInk: ink,
      ),
    );
  }
}

/// The status in words on a rounded label. The words carry the state on their
/// own; there is no coloured dot beside them.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status, required this.ink});
  final ChatDocStatus status;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: status.chipKey,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: ink,
          fontSize: 11.5,
          height: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ── Paper ───────────────────────────────────────────────────────────────────

class _Paper extends StatelessWidget {
  const _Paper({
    required this.ink,
    required this.meta,
    required this.soft,
    required this.lines,
    required this.body,
    required this.note,
    required this.actions,
    required this.bandColor,
    required this.bandInk,
    required this.sentAt,
    required this.issuedByAzaman,
    required this.caption,
    required this.zigzag,
  });

  final Color ink;
  final Color meta;
  final Color soft;
  final List<ChatDocLine> lines;
  final Widget? body;
  final String? note;
  final List<ChatDocAction> actions;
  final Color bandColor;
  final Color bandInk;
  final DateTime? sentAt;
  final bool issuedByAzaman;
  final String? caption;
  final bool zigzag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(13, 9, 13, zigzag ? 12 : 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: soft),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      lines[i].label,
                      style: TextStyle(
                        color: meta,
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      lines[i].value,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: ink,
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (body != null) ...[
            if (lines.isNotEmpty) const SizedBox(height: 6),
            body!,
          ],
          if (note != null) ...[
            if (lines.isNotEmpty || body != null) const SizedBox(height: 8),
            Text(
              note!,
              style: TextStyle(
                color: meta,
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    flex: actions[i].primary ? 3 : 2,
                    child: _ActionButton(
                      action: actions[i],
                      fill: actions[i].primary ? bandColor : soft,
                      ink: actions[i].primary ? bandInk : ink,
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (lines.isNotEmpty ||
              body != null ||
              note != null ||
              actions.isNotEmpty)
            const SizedBox(height: 6),
          Row(
            children: [
              SvgPicture.asset(
                'assets/brand/azaman_mark.svg',
                width: 11 * kAzamanMarkAspect,
                height: 11,
                colorFilter: ColorFilter.mode(
                  meta.withValues(alpha: 0.9),
                  BlendMode.srcIn,
                ),
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  caption ??
                      (issuedByAzaman
                          ? 'Issued by Azaman'
                          : 'Sent through Azaman'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: meta,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (sentAt != null)
                Text(
                  DateFormat('HH:mm').format(sentAt!.toLocal()),
                  style: TextStyle(
                    color: meta,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.fill,
    required this.ink,
  });
  final ChatDocAction action;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final enabled = action.onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: action.label,
        excludeSemantics: true,
        child: Material(
          key: action.actionKey,
          color: fill,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                child: Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Ticket shape ────────────────────────────────────────────────────────────

/// Reports its child's height after layout, so the tear can sit exactly on
/// the band's lower edge.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeight, required Widget child})
    : super(child: child);

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSizeReporter renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeight);
  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

const double _kCorner = 28;
const double _kNotch = 5;
const double _kTooth = 10;
const double _kToothDepth = 6;

/// The ticket outline: rounded corners, a half-circle bitten out of each side
/// at [tear], and (for a receipt) a saw-tooth bottom edge.
Path _ticketPath(
  Size size,
  double tear, {
  required bool zigzag,
  _TightCorner tight = _TightCorner.none,
}) {
  final w = size.width;
  final h = size.height;
  const r = _kCorner;
  final y = tear.clamp(r + _kNotch, math.max(r + _kNotch, h - r - _kNotch));
  final p = Path()..moveTo(r, 0);
  p.lineTo(w - r, 0);
  p.arcToPoint(Offset(w, r), radius: const Radius.circular(r));
  p.lineTo(w, y - _kNotch);
  p.arcToPoint(
    Offset(w, y + _kNotch),
    radius: const Radius.circular(_kNotch),
    clockwise: false,
  );
  if (zigzag) {
    p.lineTo(w, h - _kToothDepth);
    final teeth = math.max(4, (w / _kTooth).round());
    final step = w / teeth;
    for (var i = 1; i <= teeth; i++) {
      final x = w - i * step;
      p.lineTo(x + step / 2, h);
      p.lineTo(x, h - _kToothDepth);
    }
    p.lineTo(0, y + _kNotch);
  } else {
    // Like a bubble's tail corner: the sender-side bottom corner is tighter.
    final rr = tight == _TightCorner.right ? _kTightCorner : r;
    final rl = tight == _TightCorner.left ? _kTightCorner : r;
    p.lineTo(w, h - rr);
    p.arcToPoint(Offset(w - rr, h), radius: Radius.circular(rr));
    p.lineTo(rl, h);
    p.arcToPoint(Offset(0, h - rl), radius: Radius.circular(rl));
    p.lineTo(0, y + _kNotch);
  }
  p.arcToPoint(
    Offset(0, y - _kNotch),
    radius: const Radius.circular(_kNotch),
    clockwise: false,
  );
  p.lineTo(0, r);
  p.arcToPoint(const Offset(r, 0), radius: const Radius.circular(r));
  p.close();
  return p;
}

/// Which bottom corner is drawn tight (the sender's side), if any.
enum _TightCorner { none, left, right }

const double _kTightCorner = 5;

class _TicketClipper extends CustomClipper<Path> {
  _TicketClipper(this.tear, this.zigzag, this.tight) : super(reclip: tear);
  final ValueNotifier<double> tear;
  final bool zigzag;
  final _TightCorner tight;

  @override
  Path getClip(Size size) =>
      _ticketPath(size, tear.value, zigzag: zigzag, tight: tight);

  @override
  bool shouldReclip(_TicketClipper old) =>
      old.tear != tear || old.zigzag != zigzag || old.tight != tight;
}

class _TicketPainter extends CustomPainter {
  _TicketPainter(this.tear, this.paper, this.shadow, this.zigzag, this.tight)
    : super(repaint: tear);
  final _TightCorner tight;
  final ValueNotifier<double> tear;
  final Color paper;
  final Color shadow;
  final bool zigzag;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _ticketPath(size, tear.value, zigzag: zigzag, tight: tight);
    canvas.drawShadow(path.shift(const Offset(0, 2)), shadow, 10, false);
    canvas.drawPath(path, Paint()..color = paper);
  }

  @override
  bool shouldRepaint(_TicketPainter old) =>
      old.paper != paper ||
      old.shadow != shadow ||
      old.zigzag != zigzag ||
      old.tight != tight;
}

class _TearLinePainter extends CustomPainter {
  _TearLinePainter(this.tear, this.color) : super(repaint: tear);
  final ValueNotifier<double> tear;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = tear.value;
    if (y <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const dash = 5.0;
    const gap = 5.0;
    var x = _kNotch + 8;
    final end = size.width - _kNotch - 8;
    while (x < end) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + dash, end), y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_TearLinePainter old) => old.color != color;
}

class _Ticket extends StatelessWidget {
  const _Ticket({
    required this.tear,
    required this.paper,
    required this.lineColor,
    required this.shadow,
    required this.zigzag,
    required this.band,
    required this.paperChild,
    this.tight = _TightCorner.none,
  });

  final _TightCorner tight;

  final ValueNotifier<double> tear;
  final Color paper;
  final Color lineColor;
  final Color shadow;
  final bool zigzag;
  final Widget band;
  final Widget paperChild;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: const ValueKey('chat-doc-card'),
      painter: _TicketPainter(tear, paper, shadow, zigzag, tight),
      foregroundPainter: _TearLinePainter(tear, lineColor),
      child: ClipPath(
        clipper: _TicketClipper(tear, zigzag, tight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [band, paperChild],
        ),
      ),
    );
  }
}

// ── Entrance ────────────────────────────────────────────────────────────────

/// Slides the card in from the side it came from, once per document.
class _Delivered extends StatefulWidget {
  const _Delivered({
    required this.deliveryKey,
    required this.tier,
    required this.fromRight,
    required this.child,
  });

  final String? deliveryKey;
  final AzTier tier;
  final bool fromRight;
  final Widget child;

  @override
  State<_Delivered> createState() => _DeliveredState();
}

class _DeliveredState extends State<_Delivered>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _decided = false;
  bool _play = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_decided) return;
    _decided = true;
    final key = widget.deliveryKey;
    if (key == null || widget.tier == AzTier.still) return;
    if (!AzMotion.of(context).travel) return;
    if (!ChatDocumentDelivery.instance.claim(key)) return;
    _play = true;
    if (widget.tier == AzTier.lite) {
      _ctrl.duration = const Duration(milliseconds: 140);
    }
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_play) return widget.child;
    final full = widget.tier == AzTier.full;
    final dir = widget.fromRight ? 1.0 : -1.0;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        if (_ctrl.isCompleted) return child!;
        final t = _ctrl.value;
        // Slide in over the first part, settle with a small overshoot.
        final slideT = Curves.easeOutCubic.transform(
          (t / 0.75).clamp(0.0, 1.0),
        );
        final fadeT = Curves.easeOut.transform((t / 0.45).clamp(0.0, 1.0));
        final travel = full ? 14.0 : 0.0;
        final dx = dir * travel * (1 - slideT);

        return Opacity(
          opacity: fadeT,
          child: Transform.translate(offset: Offset(dx, 0), child: child),
        );
      },
    );
  }
}

/// The amount as the design direction sets it: display size, tabular figures,
/// the currency sign and the decimals at 60 percent. Text that is not a plain
/// "GH₵ 1,234.50" (a dash, a mask) is drawn as it is.
class _Amount extends StatelessWidget {
  const _Amount({required this.text, required this.ink, required this.struck});
  final String text;
  final Color ink;
  final bool struck;

  static final RegExp _shape = RegExp(r'^(\S+)\s([\d,•]+)(\.\d+)?$');

  @override
  Widget build(BuildContext context) {
    TextStyle base(double size) => TextStyle(
      color: ink,
      fontSize: size,
      height: 1.1,
      fontWeight: FontWeight.w800,
      letterSpacing: -1,
      fontFeatures: const [FontFeature.tabularFigures()],
      decoration: struck ? TextDecoration.lineThrough : null,
      decorationColor: ink.withValues(alpha: 0.7),
    );
    final m = _shape.firstMatch(text);
    if (m == null) {
      return Text(
        text,
        key: const ValueKey('chat-doc-amount'),
        maxLines: 1,
        style: base(27),
      );
    }
    return Text.rich(
      key: const ValueKey('chat-doc-amount'),
      TextSpan(
        children: [
          TextSpan(text: '${m.group(1)} ', style: base(17)),
          TextSpan(text: m.group(2), style: base(27)),
          if (m.group(3) != null) TextSpan(text: m.group(3), style: base(17)),
        ],
      ),
      maxLines: 1,
      // One plain string for tests and for screen readers.
      semanticsLabel: text,
    );
  }
}
