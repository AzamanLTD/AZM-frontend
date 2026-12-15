// =============================================================================
// CHAT FINANCE MOMENTS — a bill, a payment request, a split or a receipt,
// inside the thread
//
// Each one is a DOCUMENT handed into the conversation, not a message: it is
// drawn by [ChatDocumentCard] (its own ticket shape, an issuer band carrying
// the mark of whoever it came from, paper below, delivered with a slide). A
// bill carries the business's mark, a request or a split the person who sent
// it, a receipt the business's mark and, once the server confirmed it, a
// seal. This file decides WHAT the document says; the card decides how it
// looks. It is a SUMMARY of a moment, not a way to move money, so it carries
// no pay control at all (nothing to lock, nothing to hide).
//
// Rules held here, not left to the caller:
//   * a value the server did not send is "—", never 0;
//   * the card says "Paid" only for a status the server confirmed (PAID). A
//     request, bill or split that is still open says "Waiting", never "Sent";
//   * progress ("2 of 4 paid") is counted only from per-person states the
//     server sent; with none it reads "—";
//   * while Send and request waits (launch edition) a request or split card
//     is not built at all, so nothing here can start a payment;
//   * the amount follows the same privacy mask as every other money surface.
//
// Effects: the progress bar fills in Full and Lite, and is drawn full-size in
// Still (reduced motion resolves to Still).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_avatar.dart';

enum ChatFinanceKind { request, split, receipt, bill }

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
    this.businessName,
    this.businessAvatar,
    this.businessColor,
    this.items = const [],
  });

  final ChatFinanceKind kind;
  final String? title;

  /// An exact cedi string ("240.00") or null when unknown.
  final String? amountGhs;

  /// True only when the server said PAID.
  final bool confirmedPaid;
  final List<ChatFinancePerson> people;

  /// The business that issued a bill or receipt, when the server named one.
  final String? businessName;
  final String? businessAvatar;

  /// "#RRGGBB" the business set for itself.
  final Color? businessColor;

  /// Itemised lines the server sent. Empty when it sent none.
  final List<ChatDocLine> items;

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
      'bill' => ChatFinanceKind.bill,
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
    final items = <ChatDocLine>[];
    final rawItems = meta['items'];
    if (rawItems is List) {
      for (final it in rawItems) {
        if (it is! Map) continue;
        final name = it['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final qty = int.tryParse(it['qty']?.toString() ?? '');
        items.add(
          ChatDocLine(
            qty != null && qty > 1 ? '$name  x$qty' : name,
            ghsOrDash(it['amountGhs']?.toString()),
          ),
        );
      }
    }
    String? clean(Object? v) {
      final t = v?.toString().trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    final title = meta['title']?.toString().trim();
    final amount = meta['amountGhs']?.toString().trim();
    return ChatFinanceData(
      kind: kind,
      title: (title == null || title.isEmpty) ? null : title,
      amountGhs: (amount == null || amount.isEmpty) ? null : amount,
      confirmedPaid: status == 'PAID',
      people: people,
      businessName: clean(meta['businessName']),
      businessAvatar: clean(meta['businessAvatar']),
      businessColor: ChatDocIssuer.parseHex(clean(meta['businessColor'])),
      items: items,
    );
  }
}

class ChatFinanceMomentCard extends ConsumerWidget {
  const ChatFinanceMomentCard({
    super.key,
    required this.data,
    required this.isMe,
    this.tone,
    this.senderName,
    this.senderAvatar,
    this.sentAt,
    this.deliveryKey,
  });

  final ChatFinanceData data;
  final bool isMe;
  final ChatTone? tone;

  /// Who sent the message (the requester of a request or split). Null when
  /// unknown: the card then carries the Azaman mark.
  final String? senderName;
  final String? senderAvatar;
  final DateTime? sentAt;

  /// One document, one key; null never plays the delivery.
  final String? deliveryKey;

  ChatDocIssuer get _issuer {
    final business = data.businessName;
    final businessDoc =
        data.kind == ChatFinanceKind.bill ||
        data.kind == ChatFinanceKind.receipt;
    if (businessDoc) {
      if (business == null) return const ChatDocIssuer.azaman();
      return ChatDocIssuer.business(
        name: business,
        avatarUrl: data.businessAvatar,
        color: data.businessColor,
      );
    }
    if (isMe) return const ChatDocIssuer.person(name: 'You');
    final name = senderName?.trim();
    if (name == null || name.isEmpty) return const ChatDocIssuer.azaman();
    return ChatDocIssuer.person(name: name, avatarUrl: senderAvatar);
  }

  String get _docLabel => switch (data.kind) {
    ChatFinanceKind.request => 'Payment request',
    ChatFinanceKind.split => 'Split bill',
    ChatFinanceKind.receipt => 'Receipt',
    ChatFinanceKind.bill => 'Bill',
  };

  String? get _eyebrow => switch (data.kind) {
    ChatFinanceKind.request => isMe ? 'You asked for' : 'Asking you for',
    ChatFinanceKind.split => 'Total bill',
    ChatFinanceKind.receipt => data.confirmedPaid ? 'Total paid' : 'Total',
    ChatFinanceKind.bill => 'Amount due',
  };

  ChatDocStatus get _status {
    if (data.confirmedPaid) {
      return const ChatDocStatus.confirmed(
        'Paid',
        chipKey: ValueKey('chat-finance-paid'),
      );
    }
    // A receipt the server has not confirmed claims nothing.
    if (data.kind == ChatFinanceKind.receipt) {
      return const ChatDocStatus.unknown();
    }
    return const ChatDocStatus.waiting('Waiting');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t =
        tone ??
        ChatToneScope.maybeOf(context) ??
        ChatTone.of(ref.watch(themeProvider));
    final masked = !ref.watch(moneyAccessProvider).canViewMoney;
    final tier = azTierOf(context, ref);
    // Launch edition: while sending waits, a request or split card does not
    // appear at all (a receipt is a record, not an action, and stays).
    if (ref.watch(featureLockedProvider(LaunchFeature.send)) &&
        data.kind != ChatFinanceKind.receipt) {
      return const SizedBox.shrink();
    }
    final paid = data.confirmedPaid;
    final amount = masked
        ? 'GH₵ ••••'
        : data.amountGhs == null
        ? '—'
        : ghsOrDash(data.amountGhs);
    final count = data.paidCount;
    final total = data.people.length;
    final isSplit = data.kind == ChatFinanceKind.split;

    return KeyedSubtree(
      key: ValueKey('chat-finance-${data.kind.name}'),
      child: ChatDocumentCard(
        issuer: _issuer,
        docLabel: _docLabel,
        tone: t,
        fromMe: isMe,
        eyebrow: _eyebrow,
        status: _status,
        title: data.title,
        amountText: amount,
        amountMasked: masked,
        lines: masked ? const [] : data.items,
        body: isSplit && data.people.isNotEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _People(
                    people: data.people,
                    soft: t.incomingQuoteFill,
                    ink: t.incomingInk,
                  ),
                  const SizedBox(height: 10),
                  _Progress(
                    count: count,
                    total: total,
                    fill: t.incomingInk,
                    track: t.incomingQuoteFill,
                    still: tier == AzTier.still,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    count == null
                        ? '— of $total paid'
                        : '$count of $total paid',
                    key: const ValueKey('chat-finance-progress'),
                    style: TextStyle(
                      color: t.incomingMeta,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              )
            : null,
        note: data.kind == ChatFinanceKind.receipt && !paid
            ? 'Payment not confirmed'
            : null,
        sealConfirmed: data.kind == ChatFinanceKind.receipt && paid,
        sentAt: sentAt,
        deliveryKey: deliveryKey,
        zigzag: data.kind == ChatFinanceKind.receipt,
      ),
    );
  }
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
