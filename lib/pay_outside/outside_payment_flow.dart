// lib/pay_outside/outside_payment_flow.dart
// =============================================================================
// Paying a shop outside Azaman, from the bill to the shop's answer, on one
// page. The paper slides on to the next step and back again:
//
//   the bill -> how to pay -> I have paid -> check it -> waiting for the shop
//
// Which step is open past the bill follows the server. It is read again when
// the shop answers, when the customer comes back to the app from their MoMo
// menu, and when a reminder opens up.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/external_payments/external_payments_screen.dart'
    show openShopPrice;
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/pay_outside/check_receipt_page.dart';
import 'package:azaman/pay_outside/how_to_pay_page.dart';
import 'package:azaman/pay_outside/money_back_page.dart';
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/show_proof_page.dart';
import 'package:azaman/pay_outside/waiting_page.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_message.dart';

/// What the bill in front shows of its payment.
@immutable
class OutsidePaymentDoor {
  const OutsidePaymentDoor({this.payment, required this.open});

  /// Null until the server answered, and when it could not.
  final OutsidePayment? payment;

  /// Slides on to the payment.
  final VoidCallback open;
}

enum _Over { how, proof, check }

class OutsidePaymentFlow extends ConsumerStatefulWidget {
  const OutsidePaymentFlow({
    super.key,
    required this.kind,
    required this.id,
    this.accent,
    this.bill,
    this.active = true,
    this.onRefresh,
    this.onPaid,
    this.backKey,
    this.proof,
  });

  final BillKind kind;
  final String id;

  /// The shop's colour, where the caller knows it.
  final String? accent;

  /// The bill itself, an [AzPaperPage], which the payment slides on from.
  /// Without it the page opens on the payment.
  final Widget Function(OutsidePaymentDoor door)? bill;

  /// False while the bill is not one that is paid to the shop.
  final bool active;

  /// Reads the bill again.
  final Future<void> Function()? onRefresh;

  /// The shop confirmed the payment while this was open.
  final VoidCallback? onPaid;
  final Key? backKey;

  /// Test seam for the picture picker and reader.
  @visibleForTesting
  final ShowProofPage Function(ShowProofPage page)? proof;

  @override
  ConsumerState<OutsidePaymentFlow> createState() => _OutsidePaymentFlowState();
}

class _OutsidePaymentFlowState extends ConsumerState<OutsidePaymentFlow>
    with WidgetsBindingObserver {
  late final _api = ref.read(outsidePaymentApiProvider);
  late final SocketService _live = ref.read(socketServiceProvider);
  OutsidePayment? _payment;
  String? _fault;
  bool _loading = false;
  late bool _open = widget.bill == null;

  /// The steps on top of what the server's state shows.
  final _over = <_Over>[];
  ReceiptToCheck? _receipt;

  /// The account on the page when the customer said they had paid.
  String? _shownRevision;
  Timer? _later;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _live.onOutsidePayment(_onLive);
    if (widget.active) unawaited(_load());
  }

  @override
  void didUpdateWidget(OutsidePaymentFlow old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && _payment == null) unawaited(_load());
  }

  @override
  void dispose() {
    _later?.cancel();
    _live.removeOutsidePaymentListener(_onLive);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onLive(Map<String, dynamic> event) {
    if (event['kind'] == widget.kind.wire && event['billId'] == widget.id) {
      unawaited(_load());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.active) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final payment = await _api.read(widget.kind, widget.id);
      if (mounted) _show(payment);
    } catch (e) {
      if (mounted) {
        setState(
          () => _fault = plainError(
            e,
            fallback: 'The payment could not be opened. Try again.',
          ),
        );
      }
    } finally {
      _loading = false;
    }
  }

  void _show(OutsidePayment payment) {
    final before = _payment?.state;
    final paid = payment.state == BillState.paid;
    setState(() {
      _payment = payment;
      _fault = null;
      if (!payment.canSend) _over.clear();
    });
    if (paid && before != null && before != BillState.paid) {
      AzamanHaptics.commit();
      unawaited(AzSound.success());
      widget.onPaid?.call();
    }
    _later?.cancel();
    if (payment.changesAt case final at?) {
      final wait = at.difference(DateTime.now()) + const Duration(seconds: 1);
      // A phone whose clock is wrong must not ask again and again.
      const least = Duration(seconds: 20);
      _later = Timer(wait < least ? least : wait, _load);
    }
  }

  Future<void> _refresh() async {
    await Future.wait([
      if (widget.active) _load(),
      if (widget.onRefresh case final refresh? when !_open) refresh(),
    ]);
  }

  // ── Steps ─────────────────────────────────────────────────────────────────

  Future<void> _enter() async {
    if (!await askForMoney(context) || !mounted) return;
    setState(() => _open = true);
    if (_payment == null) unawaited(_load());
  }

  void _go(_Over step) => setState(() => _over.add(step));

  void _paid() {
    _shownRevision = _payment?.revision;
    _go(_Over.proof);
  }

  void _check(ReceiptToCheck receipt) {
    _receipt = receipt;
    _go(_Over.check);
  }

  void _back() => setState(() {
    if (_over.isEmpty) {
      _open = false;
    } else {
      _over.removeLast();
    }
  });

  // ── Sending ───────────────────────────────────────────────────────────────

  Future<void> _send(OutsideProof proof) async {
    // Not proved sends nothing and leaves what they filled in as it is.
    if (!await askBeforePaying(
      context,
      reason: 'Tell the shop you have paid',
    )) {
      return;
    }
    if (!mounted) return;
    final payment = _payment!;
    final revision = _shownRevision ?? payment.revision!;
    try {
      _sent(await _api.send(payment, proof, revision: revision));
    } on ApiException catch (e) {
      switch (e.code) {
        // The shop changed its account after this one was shown. The customer
        // paid the one they saw, and the shop is told that.
        case 'DETAILS_CHANGED':
          _sent(
            await _api.send(
              payment,
              proof,
              revision: revision,
              oldAccount: true,
            ),
          );
        case 'STALE_RECORD':
          final now = await _api.read(widget.kind, widget.id);
          if (!mounted) return;
          _show(now);
          if (!now.canSend) return;
          if (now.bill.amount != payment.bill.amount) {
            throw ApiException(
              message:
                  'The bill changed. It is now '
                  '${AzMoney.ghsExact(now.bill.amount) ?? '—'}. Check it, then '
                  'send again.',
              statusCode: 409,
            );
          }
          _sent(await _api.send(now, proof, revision: revision));
        case 'ALREADY_PAID' ||
            'BILL_CLOSED' ||
            'BILL_CHANGED' ||
            'NOTHING_OWED' ||
            'TOO_MANY_PROOFS':
          await _load();
          rethrow;
        default:
          rethrow;
      }
    }
  }

  void _sent(OutsidePayment payment) {
    if (!mounted) return;
    _over.clear();
    _receipt = null;
    _shownRevision = null;
    _show(payment);
  }

  /// The customer has the money the shop gave back. It ends what the shop
  /// owes, so the person proves who they are.
  Future<void> _gotBack(OutsidePayment payment) async {
    if (!await askBeforePaying(context) || !mounted) return;
    await _aboutBack(payment, _api.gotBack);
  }

  /// Says whether the money came back. When that fails the page shows what the
  /// server has now: the shop changed something first, or no answer came.
  Future<void> _aboutBack(
    OutsidePayment payment,
    Future<OutsidePayment> Function(OutsidePayment payment) say,
  ) async {
    try {
      final now = await say(payment);
      if (mounted) _show(now);
    } catch (e) {
      await _load();
      // Without an answer it may have been saved all the same.
      final refused = e is ApiException && e.statusCode < 500;
      if (!refused && _payment?.version != payment.version) return;
      if (e is ApiException && e.code == 'STALE_RECORD') {
        throw ApiException(
          message:
              '${payment.bill.shopName} changed this meanwhile. Look at it, '
              'then answer again.',
          statusCode: 409,
        );
      }
      rethrow;
    }
  }

  // ── Help ──────────────────────────────────────────────────────────────────

  void _message(OutsidePayment payment) => unawaited(
    pushWithHorizontalTransition<void>(
      context,
      ProductQuestionScreen.support(
        businessId: payment.shopId,
        name: payment.bill.shopName,
        canReply: true,
      ),
    ),
  );

  Future<void> _askAzaman(OutsidePayment payment) async {
    final messenger = ScaffoldMessenger.of(context);
    final written = await writeToSupport(
      subject: 'Payment for ${payment.bill.reference}',
      body:
          'I paid ${payment.bill.shopName} for ${payment.bill.reference} '
          'and need help.\n\n',
    );
    if (written) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(azMessage('Write to $kSupportEmail'));
  }

  // ── The page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => AzPaperStage(
    accent: widget.accent ?? _payment?.bill.shopAccent,
    backKey: widget.backKey,
    onRefresh: _refresh,
    onBack: _back,
    faces: [
      if (widget.bill case final bill?)
        KeyedSubtree(
          key: const ValueKey('pay-bill'),
          child: bill(OutsidePaymentDoor(payment: _payment, open: _enter)),
        ),
      if (_open) ...[
        _first(),
        for (final step in _over)
          if (_payment case final payment?) _step(step, payment),
      ],
    ],
  );

  /// The step the server's state opens on.
  Widget _first() {
    final payment = _payment;
    if (payment == null) {
      return AzPaperPage(
        key: const ValueKey('pay-how'),
        title: 'How to pay',
        accent: widget.accent,
        builder: _fault == null ? _loadingSheet : _faultSheet,
      );
    }
    if (payment.back case final back? when !payment.canSend) {
      return MoneyBackPage(
        key: const ValueKey('pay-back'),
        bill: payment.bill,
        back: back,
        onArrived: payment.next.contains('REFUND_RECEIVED')
            ? () => _gotBack(payment)
            : null,
        onMissing: payment.next.contains('REFUND_MISSING')
            ? () => _aboutBack(payment, _api.notBack)
            : null,
        onMessage: () => _message(payment),
        onAskAzaman: payment.next.contains('ASK_AZAMAN')
            ? () => _askAzaman(payment)
            : null,
      );
    }
    if (payment.answer case final answer?) {
      return WaitingPage(
        // One key for each receipt: the answer to it changes in place.
        key: ValueKey(('pay-answer', answer.sentAt)),
        bill: payment.bill,
        answer: answer,
        onMessage: () => _message(payment),
        onRemind: () async => _show(await _api.remind(payment)),
        onAskAzaman: () => _askAzaman(payment),
        onSendAgain: payment.canSend ? () => _go(_Over.proof) : null,
        onPayRest: payment.canSend ? () => _go(_Over.how) : null,
        onSeeBill: widget.bill == null ? null : _back,
      );
    }
    if (payment.canSend || payment.payAtShop) {
      return _how(payment, const ValueKey('pay-how'));
    }
    return AzPaperPage(
      key: const ValueKey('pay-refused'),
      title: 'How to pay',
      accent: payment.bill.shopAccent,
      builder: (context, look) => _said(
        look,
        title: payment.state == BillState.closed
            ? 'This bill is closed'
            : 'Not to be paid here',
        text: payment.refusal ?? 'There is nothing to pay on this bill.',
        button: payment.newPrice
            ? AzPaperButton(
                key: const ValueKey('pay-new-price'),
                label: 'See the new price',
                icon: HugeIconsStroke.invoice01,
                colour: look.onGround,
                solid: true,
                height: 54,
                onTap: () async {
                  await openShopPrice(context, payment.id);
                  if (mounted) await _load();
                },
              )
            : payment.instead == null
            ? null
            : AzPaperButton(
                key: const ValueKey('pay-instead'),
                label: 'Open the bill to pay',
                icon: HugeIconsStroke.invoice01,
                colour: look.onGround,
                solid: true,
                height: 54,
                onTap: () => context.push(
                  AzRoutes.payOutside(
                    payment.instead!.$1.wire,
                    payment.instead!.$2,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _how(OutsidePayment payment, Key key) =>
      HowToPayPage(key: key, bill: payment.bill, onPaid: _paid);

  Widget _step(_Over step, OutsidePayment payment) => switch (step) {
    _Over.how => _how(payment, const ValueKey('pay-how-rest')),
    _Over.proof => KeyedSubtree(
      key: const ValueKey('pay-proof'),
      child: (widget.proof ?? (page) => page)(
        ShowProofPage(bill: payment.bill, onSend: _send, onCheck: _check),
      ),
    ),
    _Over.check => CheckReceiptPage(
      key: const ValueKey('pay-check'),
      bill: payment.bill,
      read: _receipt?.read,
      readFrom: _receipt?.from ?? ReadFrom.typed,
      onMore: _receipt?.more,
      onSend: _send,
    ),
  };

  Widget _loadingSheet(BuildContext context, AzPaperLook look) => AzPaper(
    tone: look.tone,
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SkeletonBlock(height: 42, width: 190),
        SizedBox(height: 24),
        SkeletonBlock(height: 44, width: double.infinity),
        SizedBox(height: 14),
        SkeletonBlock(height: 44, width: double.infinity),
        SizedBox(height: 14),
        SkeletonBlock(height: 44, width: double.infinity),
      ],
    ),
  );

  Widget _faultSheet(BuildContext context, AzPaperLook look) => _said(
    look,
    title: 'Not opened',
    text: _fault!,
    button: AzPaperButton(
      key: const ValueKey('pay-try-again'),
      label: 'Try again',
      icon: HugeIconsStroke.refresh,
      colour: look.onGround,
      solid: true,
      height: 54,
      onTap: () {
        setState(() => _fault = null);
        unawaited(_load());
      },
    ),
  );

  Widget _said(
    AzPaperLook look, {
    required String title,
    required String text,
    Widget? button,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AzPaper(
        tone: look.tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            AzPaperTitle(title, colour: look.print, centred: true),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AzText.bodyL.copyWith(color: look.tone.soft, height: 1.45),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
      if (button != null) ...[const SizedBox(height: 18), button],
    ],
  );
}
