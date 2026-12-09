// lib/widgets/shared_bill/bill_pay_request_card.dart
// =============================================================================
// "Pay for me" in chat. A friend sent their part of a bill (or the whole bill)
// to you: "Pay Ama's bill at Auntie Muni's Kitchen — GH₵ 120.00", with Pay
// and Decline. Paying moves cedis from your wallet; the bill stays in Ama's
// name and is recorded as paid by you for her. The person who sent it sees
// "Waiting for Kofi" and can take it back.
//
// The card reads its live state from the server (paid by someone else,
// declined, expired) and falls back to the snapshot in the message while
// that loads. Flat, on the chat's own bubble colours.
//
// When the server says it was paid, the person it was paid for sees the card
// drop into place once, like a checkout (ChatPaidMoment).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/widgets/chat/chat_paid_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';

class BillPayRequestCard extends ConsumerStatefulWidget {
  const BillPayRequestCard({
    super.key,
    required this.message,
    required this.isMe,
  });

  final ChatMessage message;

  /// The viewer sent this card (they asked for it to be paid).
  final bool isMe;

  @override
  ConsumerState<BillPayRequestCard> createState() => _BillPayRequestCardState();
}

class _BillPayRequestCardState extends ConsumerState<BillPayRequestCard> {
  bool _busy = false;

  BillPayRequest? get _snapshot =>
      BillPayRequest.fromMessageMetadata(widget.message.metadata);

  Future<void> _pay(BillPayRequest r) async {
    final messenger = ScaffoldMessenger.of(context);
    final theme = ref.read(themeProvider);
    final service = ref.read(sharedBillServiceProvider);
    setState(() => _busy = true);
    try {
      final receipt = await withSecondFactor<BillReceipt>(
        context,
        initial: secondFactorKindFor(ref.read(authProvider).user),
        title: 'Pay ${r.requesterName ?? 'this'} bill',
        actionLabel: 'Pay ${ghs(r.amountGhs)}',
        detail: r.businessName,
        attempt: (factor) => service.payRequest(r.id, secondFactor: factor),
      );
      ref.invalidate(billPayRequestProvider(r.id));
      if (receipt == null || !mounted) return;
      await showBillReceiptSheet(
        context,
        theme: theme,
        receipt: receipt,
        viewerId: ref.read(authProvider).user?.id,
      );
    } catch (e) {
      ref.invalidate(billPayRequestProvider(r.id));
      messenger.showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : 'Payment failed. Nothing was charged.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respond(BillPayRequest r, {required bool decline}) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(sharedBillServiceProvider);
    setState(() => _busy = true);
    try {
      if (decline) {
        await service.decline(r.id);
      } else {
        await service.cancel(r.id);
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : 'Could not update this request.')),
      );
    } finally {
      ref.invalidate(billPayRequestProvider(r.id));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receipt(String paymentId) async {
    final theme = ref.read(themeProvider);
    try {
      final receipt = await ref.read(sharedBillServiceProvider).receipt(paymentId);
      if (!mounted) return;
      await showBillReceiptSheet(
        context,
        theme: theme,
        receipt: receipt,
        viewerId: ref.read(authProvider).user?.id,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    if (snapshot == null) return const SizedBox.shrink();
    final live = ref.watch(billPayRequestProvider(snapshot.id));
    final r = live.valueOrNull ?? snapshot;
    final tone = ChatToneScope.maybeOf(context) ?? ChatTone.of(ref.watch(themeProvider));
    return ChatPaidMoment(
      momentKey: 'bill-pay:${snapshot.id}',
      at: widget.message.timestamp,
      // Only the server's word counts (never the message snapshot), and only
      // for the person the bill was paid for: the payer already had their
      // moment in the receipt sheet.
      landed: widget.isMe && live.valueOrNull?.status == 'PAID',
      child: BillPayRequestCardBody(
        request: r,
        isMe: widget.isMe,
        tone: tone,
        busy: _busy,
        // Until the live state arrives, never offer to pay a card the server
        // may already have closed.
        canPay: live.hasValue && r.canPay,
        onPay: () => _pay(r),
        onDecline: () => _respond(r, decline: true),
        onCancel: () => _respond(r, decline: false),
        onReceipt: r.paymentId == null ? null : () => _receipt(r.paymentId!),
      ),
    );
  }
}

/// The card's look, without any loading — the capture tests render this.
class BillPayRequestCardBody extends StatelessWidget {
  const BillPayRequestCardBody({
    super.key,
    required this.request,
    required this.isMe,
    required this.tone,
    this.busy = false,
    this.canPay = false,
    this.onPay,
    this.onDecline,
    this.onCancel,
    this.onReceipt,
  });

  final BillPayRequest request;
  final bool isMe;
  final ChatTone tone;
  final bool busy;
  final bool canPay;
  final VoidCallback? onPay;
  final VoidCallback? onDecline;
  final VoidCallback? onCancel;
  final VoidCallback? onReceipt;

  String get _statusLine {
    final who = request.requesterName ?? 'them';
    switch (request.status) {
      case 'PAID':
        final payer = request.paidBy;
        if (payer != null && payer.id != request.payerId && request.payerId != null) {
          return 'Paid by ${payer.name}';
        }
        return isMe ? 'Paid for you' : 'You paid this for $who';
      case 'DECLINED':
        return isMe ? 'Declined' : 'You declined';
      case 'CANCELLED':
        return isMe ? 'You took it back' : 'Taken back by $who';
      case 'EXPIRED':
        return 'Already paid another way';
      default:
        return isMe ? 'Waiting for them to pay' : 'From your wallet, in $who\'s name';
    }
  }

  @override
  Widget build(BuildContext context) {
    final fill = isMe ? tone.outgoingFill : tone.incomingFill;
    final ink = isMe ? tone.outgoingInk : tone.incomingInk;
    final meta = isMe ? tone.outgoingMeta : tone.incomingMeta;
    final soft = isMe ? tone.outgoingQuoteFill : tone.incomingQuoteFill;
    final paid = request.status == 'PAID';
    final done = !request.isPending;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 290),
      child: Container(
        key: Key('bill-pay-card-${request.id}'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(22),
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
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(HugeIconsStroke.restaurant01, size: 16, color: ink),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isMe ? 'You asked a friend to pay' : 'Pay for me',
                    style: TextStyle(color: meta, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                if (done)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      switch (request.status) {
                        'PAID' => 'Paid',
                        'DECLINED' => 'Declined',
                        'CANCELLED' => 'Withdrawn',
                        _ => 'Closed',
                      },
                      style: TextStyle(color: ink, fontSize: 10.5, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              request.headline(forPayer: !isMe).split(' — ').first,
              style: TextStyle(
                color: ink,
                fontSize: 14.5,
                height: 1.25,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              ghs(request.amountGhs),
              style: TextStyle(
                color: ink,
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                decoration: done && !paid ? TextDecoration.lineThrough : null,
                decorationColor: meta,
              ),
            ),
            if (request.tableLabel != null)
              Text(
                request.tableLabel!,
                style: TextStyle(color: meta, fontSize: 11.5),
              ),
            const SizedBox(height: 6),
            Text(
              _statusLine,
              style: TextStyle(color: meta, fontSize: 12, fontWeight: FontWeight.w600),
            ),
            if (!isMe && request.isPending) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _CardButton(
                      key: const Key('bill-pay-decline'),
                      label: 'Decline',
                      fill: soft,
                      ink: ink,
                      onTap: busy ? null : onDecline,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CardButton(
                      key: const Key('bill-pay-pay'),
                      label: 'Pay',
                      fill: tone.accent,
                      ink: tone.outgoingInk,
                      onTap: busy || !canPay ? null : onPay,
                    ),
                  ),
                ],
              ),
            ],
            if (isMe && request.isPending) ...[
              const SizedBox(height: 10),
              _CardButton(
                key: const Key('bill-pay-cancel'),
                label: 'Take it back',
                fill: soft,
                ink: ink,
                onTap: busy ? null : onCancel,
              ),
            ],
            if (paid && onReceipt != null) ...[
              const SizedBox(height: 10),
              _CardButton(
                key: const Key('bill-pay-receipt'),
                label: 'Receipt',
                fill: soft,
                ink: ink,
                onTap: onReceipt,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardButton extends StatelessWidget {
  const _CardButton({
    super.key,
    required this.label,
    required this.fill,
    required this.ink,
    this.onTap,
  });
  final String label;
  final Color fill;
  final Color ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.55 : 1,
    child: Material(
      color: fill,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Center(
            child: Text(
              label,
              style: TextStyle(color: ink, fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    ),
  );
}
