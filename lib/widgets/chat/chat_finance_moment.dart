// =============================================================================
// CHAT FINANCE MOMENTS — a payment request, a split bill or a receipt, inside
// the thread
//
// One quiet card for three moments, drawn in the bubble's own tone so it reads
// as part of the conversation (Cash App and Venmo put the amount first and the
// people second; iMessage keeps the card inside the bubble column). It is a
// SUMMARY of a moment, not a way to move money.
//
// Rules held here, not left to the caller:
//   * a value the server did not send is "—", never 0;
//   * the card says "Paid" only for a status the server confirmed (PAID). A
//     request or a split that is still open says "Waiting", never "Sent";
//   * progress ("2 of 4 paid") is counted only from per-person states the
//     server sent; with none it reads "—";
//   * while Send and request is behind the glass (launch edition) there is no
//     pay control at all: the card carries an "Opening soon" pill that opens
//     the early-access sheet, so nothing here can start a payment;
//   * the amount follows the same privacy mask as every other money surface.
//
// Effects: the progress bar fills in Full and Lite, and is drawn full-size in
// Still (reduced motion resolves to Still).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/glass/early_access_sheet.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/scale_tap.dart';

enum ChatFinanceKind { request, split, receipt }

/// How one person stands, as the server said.
enum ChatFinanceShare { paid, waiting, unknown }

@immutable
class ChatFinancePerson {
  const ChatFinancePerson({required this.name, this.share});

  final String name;

  /// The server's word: PAID, or PENDING for someone still to pay. Null when
  /// the server did not say.
  final ChatFinanceShare? share;
}

/// What the card shows, reduced from the message. Pure.
@immutable
class ChatFinanceData {
  const ChatFinanceData({
    required this.kind,
    this.title,
    this.amountGhs,
    this.confirmedPaid = false,
    this.people = const [],
  });

  final ChatFinanceKind kind;
  final String? title;

  /// An exact cedi string ("240.00") or null when unknown.
  final String? amountGhs;

  /// True only when the server said PAID.
  final bool confirmedPaid;
  final List<ChatFinancePerson> people;

  /// People the server marked paid, or null when the server gave no per-person
  /// states (progress is then unknown, not zero).
  int? get paidCount {
    if (people.isEmpty) return null;
    if (people.every((p) => p.share == null)) return null;
    return people.where((p) => p.share == ChatFinanceShare.paid).length;
  }

  /// Reads a message. Null unless the message is a finance moment with a
  /// known kind.
  static ChatFinanceData? fromMessage(ChatMessage message) {
    if (message.kind != MessageKind.financeMoment) return null;
    final meta = message.metadata;
    if (meta == null) return null;
    final kind = switch (meta['financeMoment']?.toString().toLowerCase()) {
      'request' => ChatFinanceKind.request,
      'split' => ChatFinanceKind.split,
      'receipt' => ChatFinanceKind.receipt,
      _ => null,
    };
    if (kind == null) return null;
    final status = meta['status']?.toString().toUpperCase();
    final people = <ChatFinancePerson>[];
    final raw = meta['people'];
    if (raw is List) {
      for (final p in raw) {
        if (p is! Map) continue;
        final name = p['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final share = switch (p['status']?.toString().toUpperCase()) {
          'PAID' => ChatFinanceShare.paid,
          'PENDING' => ChatFinanceShare.waiting,
          _ => null,
        };
        people.add(ChatFinancePerson(name: name, share: share));
      }
    }
    final title = meta['title']?.toString().trim();
    final amount = meta['amountGhs']?.toString().trim();
    return ChatFinanceData(
      kind: kind,
      title: (title == null || title.isEmpty) ? null : title,
      amountGhs: (amount == null || amount.isEmpty) ? null : amount,
      confirmedPaid: status == 'PAID',
      people: people,
    );
  }
}

class ChatFinanceMomentCard extends ConsumerWidget {
  const ChatFinanceMomentCard({
    super.key,
    required this.data,
    required this.isMe,
    this.tone,
  });

  final ChatFinanceData data;
  final bool isMe;
  final ChatTone? tone;

  String get _label => switch (data.kind) {
    ChatFinanceKind.request => isMe ? 'You asked for' : 'Asking you for',
    ChatFinanceKind.split => 'Split',
    ChatFinanceKind.receipt => 'Receipt',
  };

  IconData get _icon => switch (data.kind) {
    ChatFinanceKind.split => HugeIconsSolid.userGroup,
    _ => HugeIconsSolid.invoice01,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t =
        tone ??
        ChatToneScope.maybeOf(context) ??
        ChatTone.of(ref.watch(themeProvider));
    final fill = isMe ? t.outgoingFill : t.incomingFill;
    final ink = isMe ? t.outgoingInk : t.incomingInk;
    final meta = isMe ? t.outgoingMeta : t.incomingMeta;
    final soft = isMe ? t.outgoingQuoteFill : t.incomingQuoteFill;
    final masked = !ref.watch(moneyAccessProvider).canViewMoney;
    final tier = azTierOf(context, ref);
    final behindGlass =
        ref.watch(featureLockedProvider(LaunchFeature.send)) &&
        data.kind != ChatFinanceKind.receipt;
    final paid = data.confirmedPaid;
    final amount = masked
        ? '••••'
        : data.amountGhs == null
        ? '—'
        : ghsOrDash(data.amountGhs);
    final count = data.paidCount;
    final total = data.people.length;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 290),
      child: Container(
        key: ValueKey('chat-finance-${data.kind.name}'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: ShapeDecoration(
          color: fill,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(34),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: ShapeDecoration(
                    color: soft,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: Icon(_icon, size: 16, color: ink),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _label,
                    style: TextStyle(
                      color: meta,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (paid)
                  _Pill(
                    key: const ValueKey('chat-finance-paid'),
                    label: 'Paid',
                    fill: soft,
                    ink: ink,
                  ),
              ],
            ),
            if (data.title != null) ...[
              const SizedBox(height: 10),
              Text(
                data.title!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: 14.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Semantics(
              excludeSemantics: masked,
              child: Text(
                amount,
                key: const ValueKey('chat-finance-amount'),
                style: TextStyle(
                  color: ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            if (data.kind == ChatFinanceKind.split &&
                data.people.isNotEmpty) ...[
              const SizedBox(height: 10),
              _People(people: data.people, soft: soft, ink: ink),
              const SizedBox(height: 8),
              _Progress(
                count: count,
                total: total,
                fill: ink,
                track: soft,
                still: tier == AzTier.still,
              ),
              const SizedBox(height: 4),
              Text(
                count == null ? '— of $total paid' : '$count of $total paid',
                key: const ValueKey('chat-finance-progress'),
                style: TextStyle(
                  color: meta,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ] else if (!paid) ...[
              const SizedBox(height: 6),
              Text(
                data.kind == ChatFinanceKind.receipt
                    ? 'Payment not confirmed'
                    : 'Waiting',
                style: TextStyle(
                  color: meta,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (behindGlass) ...[
              const SizedBox(height: 10),
              _OpeningSoon(soft: soft, ink: ink),
            ],
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.fill,
    required this.ink,
  });
  final String label;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label,
      style: TextStyle(color: ink, fontSize: 10.5, fontWeight: FontWeight.w800),
    ),
  );
}

class _People extends StatelessWidget {
  const _People({required this.people, required this.soft, required this.ink});
  final List<ChatFinancePerson> people;
  final Color soft;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    const shown = 5;
    final extra = people.length - shown;
    return Row(
      children: [
        for (final p in people.take(shown))
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              label: switch (p.share) {
                ChatFinanceShare.paid => '${p.name}, paid',
                ChatFinanceShare.waiting => '${p.name}, waiting',
                _ => p.name,
              },
              excludeSemantics: true,
              child: Opacity(
                opacity: p.share == ChatFinanceShare.waiting ? 0.55 : 1,
                child: ChatAvatar(
                  name: p.name,
                  size: 28,
                  fallbackFill: soft,
                  fallbackInk: ink,
                ),
              ),
            ),
          ),
        if (extra > 0)
          Text(
            '+$extra',
            style: TextStyle(
              color: ink,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.count,
    required this.total,
    required this.fill,
    required this.track,
    required this.still,
  });
  final int? count;
  final int total;
  final Color fill;
  final Color track;
  final bool still;

  @override
  Widget build(BuildContext context) {
    // Unknown progress draws an empty track: never a bar that implies money.
    final target = count == null || total == 0 ? 0.0 : count! / total;
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        width: double.infinity,
        height: 5,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? target : 0, end: target),
          duration: still ? Duration.zero : const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: track)),
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: v.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: ColoredBox(color: fill),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The only action a locked card carries: it opens the early-access sheet.
class _OpeningSoon extends StatelessWidget {
  const _OpeningSoon({required this.soft, required this.ink});
  final Color soft;
  final Color ink;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Opening soon',
    hint: 'Opens early access',
    excludeSemantics: true,
    child: ScaleTap(
      onTap: () => showEarlyAccessSheet(context, LaunchFeature.send),
      child: Container(
        key: const ValueKey('chat-finance-opening-soon'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: ShapeDecoration(
          color: soft,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsSolid.arrowUpRight01, size: 14, color: ink),
            const SizedBox(width: 6),
            Text(
              'Opening soon',
              style: TextStyle(
                color: ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
