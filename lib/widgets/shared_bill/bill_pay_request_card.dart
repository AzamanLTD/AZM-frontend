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
// that loads. Drawn as a document (ChatDocumentCard): the requester's mark
// on the band, the restaurant itemised on the paper.
//
// When the server says it was paid, the person it was paid for sees the card
// drop into place once, like a checkout (ChatPaidMoment).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/chat/chat_paid_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';
import 'package:azaman/widgets/az_message.dart';

/// Pays one pay-for-me request by id: loads it from the server, asks for the
/// second factor, pays, and shows the receipt. Used by a split card's "Pay"
/// on the viewer's own row. Nothing is marked paid here; the card reads the
/// server again after.
Future<void> payBillRequestById(
  BuildContext context,
  WidgetRef ref,
  String requestId,
) async {
  if (ref.read(payDirectOnlyProvider)) return;
  final messenger = ScaffoldMessenger.of(context);
  final theme = ref.read(themeProvider);
  final service = ref.read(sharedBillServiceProvider);
  try {
    final r = await service.request(requestId);
    if (!context.mounted) return;
    // The sheet after this shows the amount before anything is paid.
    if (!await askForMoney(context) || !context.mounted) return;
    if (r.amountGhs.isEmpty) {
      messenger.showSnackBar(
        azMessage('The bill amount is unavailable. Try again later.'),
      );
      return;
    }
    if (!r.canPay) {
      messenger.showSnackBar(azMessage('This request is no longer open.'));
      return;
    }
    final receipt = await withSecondFactor<BillReceipt>(
      context,
      initial: secondFactorKindFor(ref.read(authProvider).user),
      title: 'Pay ${r.requesterName ?? 'this'} bill',
      actionLabel: 'Pay ${ghs(r.amountGhs)}',
      detail: r.businessName,
      attempt: (factor) async {
        if (!context.mounted || ref.read(payDirectOnlyProvider)) {
          throw StateError('Payment from a balance is unavailable.');
        }
        return service.payRequest(r.id, secondFactor: factor);
      },
    );
    if (!context.mounted) return;
    ref.invalidate(billPayRequestProvider(r.id));
    if (receipt == null) return;
    await showBillReceiptSheet(
      context,
      theme: theme,
      receipt: receipt,
      viewerId: ref.read(authProvider).user?.id,
    );
  } catch (e) {
    if (!context.mounted) return;
    messenger.showSnackBar(
      azMessage(
        e is ApiException
            ? e.message
            : 'Payment could not be confirmed. Check the bill before trying again.',
      ),
    );
  }
}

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
    if (ref.read(payDirectOnlyProvider)) return;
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
        attempt: (factor) async {
          if (!mounted || ref.read(payDirectOnlyProvider)) {
            throw StateError('Payment from a balance is unavailable.');
          }
          return service.payRequest(r.id, secondFactor: factor);
        },
      );
      if (!mounted) return;
      ref.invalidate(billPayRequestProvider(r.id));
      if (receipt == null) return;
      await showBillReceiptSheet(
        context,
        theme: theme,
        receipt: receipt,
        viewerId: ref.read(authProvider).user?.id,
      );
    } catch (e) {
      if (!mounted) return;
      ref.invalidate(billPayRequestProvider(r.id));
      messenger.showSnackBar(
        azMessage(
          e is ApiException
              ? e.message
              : 'Payment could not be confirmed. Check the bill before trying again.',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respond(BillPayRequest r, {required bool decline}) async {
    if (!await askForMoney(context) || !mounted) return;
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
        azMessage(
          e is ApiException ? e.message : 'Could not update this request.',
        ),
      );
    } finally {
      ref.invalidate(billPayRequestProvider(r.id));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receipt(String paymentId) async {
    final theme = ref.read(themeProvider);
    try {
      final receipt = await ref
          .read(sharedBillServiceProvider)
          .receipt(paymentId);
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
    final locked = !ref.watch(moneyAccessProvider).canViewMoney;
    final tone =
        ChatToneScope.maybeOf(context) ?? ChatTone.of(ref.watch(themeProvider));
    return ChatPaidMoment(
      momentKey: 'bill-pay:${snapshot.id}',
      at: widget.message.timestamp,
      // Only the server's word counts (never the message snapshot), and only
      // for the person the bill was paid for: the payer already had their
      // moment in the receipt sheet.
      landed: widget.isMe && live.valueOrNull?.status == 'PAID',
      child: BillPayRequestCardBody(
        request: r,
        locked: locked,
        isMe: widget.isMe,
        tone: tone,
        busy: _busy,
        // Until the live state arrives, never offer to pay a card the server
        // may already have closed.
        directOnly: ref.watch(payDirectOnlyProvider),
        canPay: live.hasValue && r.canPay,
        onPay: () => _pay(r),
        onDecline: () => _respond(r, decline: true),
        onCancel: () => _respond(r, decline: false),
        onReceipt: r.paymentId == null ? null : () => _receipt(r.paymentId!),
        sentAt: widget.message.timestamp,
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
    this.locked = false,
    this.canPay = false,
    this.directOnly = false,
    this.onPay,
    this.onDecline,
    this.onCancel,
    this.onReceipt,
    this.sentAt,
  });

  final BillPayRequest request;
  final bool isMe;
  final ChatTone tone;
  final bool busy;
  final bool locked;
  final bool canPay;
  final bool directOnly;
  final VoidCallback? onPay;
  final VoidCallback? onDecline;
  final VoidCallback? onCancel;
  final VoidCallback? onReceipt;
  final DateTime? sentAt;

  String get _statusLine {
    final who = request.requesterName ?? 'them';
    switch (request.status) {
      case 'PAID':
        final payer = request.paidBy;
        if (payer != null &&
            payer.id != request.payerId &&
            request.payerId != null) {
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
        if (directOnly) return 'Payment through chat is unavailable.';
        return isMe
            ? 'Waiting for them to pay'
            : 'From your wallet, in $who\'s name';
    }
  }

  ChatDocStatus get _status => switch (request.status) {
    'PAID' => const ChatDocStatus.confirmed('Paid'),
    'DECLINED' => const ChatDocStatus.closed('Declined'),
    'CANCELLED' => const ChatDocStatus.closed('Withdrawn'),
    'PENDING' => const ChatDocStatus.waiting('Waiting'),
    _ => const ChatDocStatus.closed('Closed'),
  };

  @override
  Widget build(BuildContext context) {
    final paid = request.status == 'PAID';
    final done = !request.isPending;
    // The friend who asked is the issuer: their mark is on the band. The
    // restaurant and table are itemised on the paper.
    final requester = request.requesterName?.trim();
    final issuer = isMe
        ? const ChatDocIssuer.person(name: 'You')
        : (requester == null || requester.isEmpty)
        ? const ChatDocIssuer.azaman()
        : ChatDocIssuer.person(name: requester);
    final actions = <ChatDocAction>[
      if (!isMe && request.isPending) ...[
        ChatDocAction(
          actionKey: const Key('bill-pay-decline'),
          label: 'Decline',
          onTap: busy ? null : onDecline,
        ),
        if (!directOnly)
          ChatDocAction(
            actionKey: const Key('bill-pay-pay'),
            label: 'Pay',
            primary: true,
            // Locked: the tap shows the amount, and the next one pays it.
            onTap: busy || request.amountGhs.isEmpty || !canPay
                ? null
                : locked
                ? () => askForMoney(context)
                : onPay,
          ),
      ],
      if (isMe && request.isPending)
        ChatDocAction(
          actionKey: const Key('bill-pay-cancel'),
          label: 'Cancel request',
          onTap: busy ? null : onCancel,
        ),
      if (paid && !locked && onReceipt != null)
        ChatDocAction(
          actionKey: const Key('bill-pay-receipt'),
          label: 'Receipt',
          onTap: onReceipt,
        ),
    ];
    return ChatDocumentCard(
      key: Key('bill-pay-card-${request.id}'),
      issuer: issuer,
      docLabel: isMe ? 'Pay for me · sent' : 'Pay for me',
      tone: tone,
      fromMe: isMe,
      eyebrow: request.wholeBill ? 'Whole bill' : 'Amount to pay',
      status: _status,
      title: request.headline(forPayer: !isMe).split(' — ').first,
      amountMasked: locked,
      amountText: locked
          ? '\u2022\u2022\u2022\u2022'
          : ghsOrDash(request.amountGhs),
      amountStruck: done && !paid,
      lines: [
        if (request.businessName != null)
          ChatDocLine('Restaurant', request.businessName!),
        if (request.tableLabel != null)
          ChatDocLine('Table', request.tableLabel!),
      ],
      note: _statusLine,
      actions: actions,
      sealConfirmed: paid,
      sentAt: sentAt,
      deliveryKey: 'bill-pay:${request.id}',
    );
  }
}
