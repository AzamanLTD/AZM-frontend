// lib/business_payments/shop_payments_page.dart
// =============================================================================
// PAYMENTS TO CHECK
//
// One page whose paper slides on: the payments that wait, one of them with its
// proof, then what the shop says about it. Azaman never saw this money, so the
// page says only what the server answered: it reads the payment again when
// somebody else was first, and when no answer came back.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/business_payments/shop_payment_answer.dart';
import 'package:azaman/business_payments/shop_payment_face.dart';
import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart'
    show BillJson, BillKind;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/skeleton_loader.dart';

class ShopPaymentsPage extends ConsumerStatefulWidget {
  /// The payments of [shop].
  const ShopPaymentsPage({super.key, required String this.shop, this.accent})
    : open = null;

  /// One payment, from a notice.
  const ShopPaymentsPage.one({super.key, required (BillKind, String) this.open})
    : shop = null,
      accent = null;

  final String? shop;

  /// The shop's colour as `#RRGGBB`, until the server has said it.
  final String? accent;
  final (BillKind, String)? open;

  @override
  ConsumerState<ShopPaymentsPage> createState() => _ShopPaymentsPageState();
}

/// What was read of one list.
class _Rows {
  _Rows(this.payments, {required this.more});

  final List<ShopPayment> payments;
  bool more;
  int page = 0;
  bool reading = false;
}

class _ShopPaymentsPageState extends ConsumerState<ShopPaymentsPage> {
  ShopPaymentsApi get _api => ref.read(shopPaymentsApiProvider);
  late final SocketService _socket = ref.read(socketServiceProvider);

  late String? _shop = widget.shop;
  ShopPaymentList _list = ShopPaymentList.toCheck;
  final _rows = <ShopPaymentList, _Rows>{};
  ShopPaymentCounts? _counts;
  String? _listFault;

  /// The payment on top of the list, by what it is of.
  late (BillKind, String)? _open = widget.open;
  ShopPayment? _payment;

  /// True once the whole payment was read. A row of the list carries only its
  /// last proof, so nothing is answered from that.
  bool _whole = false;
  String? _openFault;
  String? _notice;
  bool _answered = false;

  ShopAnswer? _answer;
  bool _sending = false;
  String? _answerFault;

  @override
  void initState() {
    super.initState();
    _socket.onOutsidePayment(_onLive);
    unawaited(_open == null ? _readList() : _readOpen());
  }

  @override
  void dispose() {
    _socket.removeOutsidePaymentListener(_onLive);
    super.dispose();
  }

  // ── Reading ────────────────────────────────────────────────────────────────

  Future<void> _readList() async {
    final shop = _shop, list = _list;
    if (shop == null) return;
    try {
      final read = await _api.list(shop, list);
      if (!mounted) return;
      setState(() {
        _rows[list] = _Rows(read.payments, more: read.more);
        _counts = read.counts;
        if (list == _list) _listFault = null;
      });
    } catch (error) {
      if (!mounted || list != _list) return;
      setState(() => _listFault = plainError(error));
    }
  }

  Future<void> _readMore() async {
    final shop = _shop, list = _list, rows = _rows[list];
    if (shop == null || rows == null || rows.reading) return;
    setState(() => rows.reading = true);
    try {
      final read = await _api.list(shop, list, page: rows.page + 1);
      if (!mounted) return;
      setState(() {
        final known = {for (final one in rows.payments) one.key};
        rows
          ..payments.addAll(read.payments.where((p) => known.add(p.key)))
          ..more = read.more
          ..page += 1
          ..reading = false;
        _counts = read.counts;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        rows.reading = false;
        if (list == _list) _listFault = plainError(error);
      });
    }
  }

  /// Reads the open payment as it now stands. [say] is what to tell about it.
  /// False when it could not be read.
  Future<bool> _readOpen([String? Function(ShopPayment now)? say]) async {
    final open = _open;
    if (open == null) return false;
    try {
      final now = await _api.one(open.$1, open.$2);
      if (!mounted || open != _open) return false;
      setState(() {
        _payment = now;
        _shop ??= now.shopId;
        _whole = true;
        _openFault = null;
        if (say != null) _notice = say(now);
      });
      return true;
    } catch (error) {
      if (!mounted || open != _open) return false;
      setState(() {
        _whole = false;
        _openFault = error is OwnPayment
            ? 'This is a payment of your own. Somebody else at the business '
                  'has to say whether it came.'
            : plainError(error, fallback: 'This payment could not be opened.');
      });
      return false;
    }
  }

  Future<void> _refresh() async {
    if (_sending) return;
    if (_open == null) return _readList();
    await _readOpen();
  }

  /// Every list and count that showed the payment before it changed.
  void _changed() {
    final shop = _shop;
    if (shop == null) return;
    ref.invalidate(shopPaymentCountsProvider(shop));
    setState(() => _rows.removeWhere((list, _) => list != _list));
    unawaited(_readList());
    if (_list != ShopPaymentList.toCheck) unawaited(_readWaiting(shop));
  }

  /// For "Next to check", when another list is under this payment.
  Future<void> _readWaiting(String shop) async {
    const list = ShopPaymentList.toCheck;
    try {
      final read = await _api.list(shop, list);
      if (mounted) {
        setState(() => _rows[list] = _Rows(read.payments, more: read.more));
      }
    } catch (error) {
      debugPrint('[payments to check] no next one: $error');
    }
  }

  void _onLive(Map<String, dynamic> event) {
    if (!mounted || _shop == null || event['businessId'] != _shop) return;
    final open = _open, version = event['version'];
    if (open != null &&
        open.$1.wire == event['kind'] &&
        open.$2 == event['billId']) {
      // The answer to our own request says the same, and says it better.
      if (_sending || (version is int && version <= (_payment?.version ?? 0))) {
        return;
      }
      setState(() => _answer = null);
      unawaited(_readOpen(_since(_payment)));
    }
    // Rows somebody is still reading further down stay where they are.
    if ((_rows[_list]?.page ?? 0) == 0) unawaited(_readList());
  }

  /// What happened to the payment since this person read [before].
  String Function(ShopPayment now) _since(ShopPayment? before) => (now) {
    final was = before?.latest, last = now.latest;
    if (before != null &&
        was?.number == last?.number &&
        was?.reviewedAt == last?.reviewedAt) {
      return 'This payment changed while you were reading it. This is how it '
          'stands now.';
    }
    return now.answeredBy(
      ref.read(currentUserProvider).valueOrNull?.id.toString(),
      (time) => paymentMoment(context, time),
    );
  };

  // ── Moving ─────────────────────────────────────────────────────────────────

  void _choose(ShopPaymentList list) {
    if (list == _list) return;
    setState(() {
      _list = list;
      _listFault = null;
    });
    unawaited(_readList());
  }

  void _show(ShopPayment payment) {
    AzamanHaptics.selection();
    setState(() {
      _open = (payment.kind, payment.id);
      _payment = payment;
      _whole = false;
      _openFault = null;
      _notice = null;
      _answered = false;
      _answer = null;
    });
    unawaited(_readOpen());
  }

  void _back() => setState(() {
    if (_answer != null) {
      _answer = null;
      _answerFault = null;
    } else {
      _open = null;
    }
  });

  /// From a payment that a notice opened, to all of them.
  void _showAll() {
    setState(() => _open = null);
    if (_rows[_list] == null) unawaited(_readList());
  }

  void _say(ShopAnswer what) => setState(() {
    _answer = what;
    _answerFault = null;
    _notice = null;
  });

  // ── Answering ──────────────────────────────────────────────────────────────

  Future<void> _send(ShopAnswer what, BillJson said) async {
    final payment = _payment;
    if (payment == null || _sending) return;
    setState(() {
      _sending = true;
      _answerFault = null;
    });
    final money = what == ShopAnswer.came || what == ShopAnswer.giveBack;
    // The one place that asks for the person's own proof.
    if (money && !await unlockMoneyInPlace(context, ref)) {
      if (mounted) setState(() => _sending = false);
      return;
    }
    if (!mounted) return;
    try {
      final now = what == ShopAnswer.giveBack
          ? await _api.gaveBack(payment, said)
          : await _api.answer(payment, said);
      if (!mounted) return;
      AzamanHaptics.commit();
      if (money) unawaited(AzSound.success());
      setState(() {
        _payment = now;
        _answer = null;
        _answered = true;
        _sending = false;
      });
      _changed();
    } catch (error) {
      if (!mounted) return;
      if (isOutOfDate(error)) {
        await _readAgain(_since(payment));
      } else if (error is ApiException && error.statusCode < 500) {
        setState(() {
          _sending = false;
          _answerFault = plainError(error);
        });
      } else {
        await _readAgain(
          (now) => now.version == payment.version
              ? 'No answer came back, and nothing was saved. Try again.'
              : 'No answer came back. This is how the payment stands now.',
        );
      }
    }
  }

  /// Back to the payment, as the server now has it.
  Future<void> _readAgain(String Function(ShopPayment now) say) async {
    final read = await _readOpen(say);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _answer = null;
      if (!read) {
        _notice =
            'No answer came back, so it is not known whether this was saved. '
            'Read the payment again before you answer.';
      }
    });
    if (read) _changed();
  }

  // ── Showing ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final open = _open, answer = _answer, payment = _payment;
    final accent =
        payment?.shopAccent ??
        _rows[_list]?.payments.firstOrNull?.shopAccent ??
        widget.accent;
    final look = AzPaperLook.of(
      accent,
      dark: ref.watch(themeProvider).colors.isDark,
    );
    final bar = open == null || answer != null ? const <Widget>[] : _bar(look);
    // The buttons stay under the paper, so what is read scrolls above them.
    return ColoredBox(
      color: look.ground,
      child: Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: bar.isNotEmpty,
              child: AzPaperStage(
                accent: accent,
                onRefresh: _refresh,
                onBack: _back,
                faces: [
                  if (widget.open == null || open == null)
                    KeyedSubtree(
                      key: const ValueKey('payments'),
                      child: _all(accent),
                    ),
                  if (open != null)
                    KeyedSubtree(
                      key: ValueKey('payment-${open.$1.wire}:${open.$2}'),
                      child: payment == null
                          ? _unread(accent)
                          : ShopPaymentFace(
                              payment: payment,
                              accent: accent,
                              notice: _notice ?? _openFault,
                            ),
                    ),
                  if (answer != null && payment != null)
                    KeyedSubtree(
                      key: ValueKey('saying-${answer.name}'),
                      child: ShopAnswerFace(
                        what: answer,
                        payment: payment,
                        accent: accent,
                        sending: _sending,
                        fault: _answerFault,
                        onSend: (said) => unawaited(_send(answer, said)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (bar.isNotEmpty)
            Material(
              color: look.ground,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  navBandClearance(context) + 12,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 488),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: bar,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// What can be done with the open payment.
  List<Widget> _bar(AzPaperLook look) {
    final payment = _payment;
    if (payment == null) return const [];
    Widget button(
      String key,
      String label,
      IconData icon,
      VoidCallback onTap, {
      bool solid = false,
    }) => AzPaperButton(
      key: ValueKey(key),
      label: label,
      icon: icon,
      colour: look.onGround,
      solid: solid,
      height: solid ? 54 : 48,
      onTap: onTap,
    );
    if (!_whole) {
      return [
        if (_openFault != null)
          button('payment-again', 'Read it again', HugeIconsStroke.refresh, () {
            setState(() => _notice = _openFault = null);
            unawaited(_readOpen());
          }),
      ];
    }
    final came = payment.may(ShopMay.confirm);
    final problem = payment.may(ShopMay.problem);
    final next = _answered
        ? _rows[ShopPaymentList.toCheck]?.payments
              .where((one) => one.key != payment.key)
              .firstOrNull
        : null;
    return [
      if (came)
        button(
          'say-came',
          'Yes, it came',
          HugeIconsStroke.tick02,
          () => _say(ShopAnswer.came),
          solid: true,
        ),
      if (problem)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Expanded(
                child: button(
                  'say-not-come',
                  'It did not come',
                  HugeIconsStroke.cancel01,
                  () => _say(ShopAnswer.notCome),
                ),
              ),
              Expanded(
                child: button(
                  'say-amount',
                  'Wrong amount',
                  HugeIconsStroke.coins01,
                  () => _say(ShopAnswer.amount),
                ),
              ),
            ],
          ),
        ),
      if (next != null)
        button(
          'payment-next',
          'Next to check: ${next.customer}, ${cedis(next.latest?.amount)}',
          HugeIconsStroke.arrowRight01,
          () => _show(next),
          solid: !came,
        ),
      if (payment.canReturn)
        button(
          'say-give-back',
          payment.onlyCorrects ? 'Correct what you sent' : 'Give money back',
          HugeIconsStroke.moneySendSquare,
          () => _say(ShopAnswer.giveBack),
          solid: payment.refund?.owed == true && next == null,
        ),
      if (widget.open != null && next == null && !came)
        button(
          'payments-all',
          'All payments to check',
          HugeIconsStroke.menu01,
          _showAll,
        ),
    ];
  }

  Widget _all(String? accent) => AzPaperPage(
    title: 'Payments to check',
    accent: accent,
    builder: (context, look) {
      final rows = _rows[_list], counts = _counts;
      String label(ShopPaymentList list) {
        final count = switch (list) {
          ShopPaymentList.toCheck => counts?.waiting ?? 0,
          ShopPaymentList.moneyBack => counts?.refundsOwed ?? 0,
          ShopPaymentList.answered => 0,
        };
        return count == 0 ? list.label : '${list.label} $count';
      }

      return AzPaper(
        tone: look.tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AzPaperTabs(
              labels: [for (final list in ShopPaymentList.values) label(list)],
              chosen: _list.index,
              onChoose: (i) => _choose(ShopPaymentList.values[i]),
              look: look,
            ),
            const SizedBox(height: 12),
            if (_listFault case final fault?)
              _fault(look, fault, () {
                setState(() => _listFault = null);
                unawaited(_readList());
              })
            else if (rows == null)
              const _Waiting()
            else if (rows.payments.isEmpty)
              _empty(look)
            else ...[
              for (final (i, payment) in rows.payments.indexed)
                _Row(
                  key: ValueKey('payment-row-${payment.key}'),
                  payment: payment,
                  list: _list,
                  look: look,
                  rule: i > 0,
                  onTap: () => _show(payment),
                ),
              if (rows.more) ...[
                const SizedBox(height: 10),
                AzPaperButton(
                  key: const ValueKey('payments-more'),
                  label: 'Show more',
                  icon: HugeIconsStroke.arrowDown01,
                  colour: look.print,
                  busy: rows.reading,
                  onTap: () => unawaited(_readMore()),
                ),
              ],
            ],
          ],
        ),
      );
    },
  );

  Widget _empty(AzPaperLook look) {
    final (title, text) = switch (_list) {
      ShopPaymentList.toCheck => (
        'Nothing to check',
        'When a customer pays you and sends proof, it stands here until you '
            'say whether the money came.',
      ),
      ShopPaymentList.moneyBack => (
        'No money to give back',
        'Payments you owe back to a customer stand here.',
      ),
      ShopPaymentList.answered => (
        'Nothing answered yet',
        'Payments you have answered stay here with their proof.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 8),
      child: Column(
        children: [
          Icon(HugeIconsStroke.invoice01, size: 34, color: look.print),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AzText.bodyL.copyWith(
              color: look.tone.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: look.tone.soft, height: 1.4),
          ),
        ],
      ),
    );
  }

  /// A payment from a notice, before the server has answered.
  Widget _unread(String? accent) => AzPaperPage(
    title: 'Payment',
    accent: accent,
    builder: (context, look) => AzPaper(
      tone: look.tone,
      child: _openFault == null
          ? const _Waiting()
          : _fault(look, _openFault!, () {
              setState(() => _openFault = null);
              unawaited(_readOpen());
            }),
    ),
  );

  Widget _fault(AzPaperLook look, String text, VoidCallback again) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: AzText.body.copyWith(color: look.tone.ink, height: 1.4),
        ),
      ),
      const SizedBox(height: 14),
      AzPaperButton(
        label: 'Try again',
        icon: HugeIconsStroke.refresh,
        colour: look.print,
        onTap: again,
      ),
    ],
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => const Column(
    spacing: 14,
    children: [
      SkeletonBlock(height: 52),
      SkeletonBlock(height: 52),
      SkeletonBlock(height: 52),
    ],
  );
}

/// One payment in the list: who, for what, when, and how much.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.payment,
    required this.list,
    required this.look,
    required this.rule,
    required this.onTap,
  });

  final ShopPayment payment;
  final ShopPaymentList list;
  final AzPaperLook look;
  final bool rule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = look.tone, proof = payment.latest, back = payment.refund;
    final apart = list == ShopPaymentList.toCheck
        ? paymentDifference(proof?.amount, proof?.due ?? payment.due)
        : null;
    final amount = cedis(switch (list) {
      ShopPaymentList.moneyBack when back != null =>
        back.owed ? back.left : back.amount,
      _ when proof != null => proof.amount,
      _ => payment.received ?? payment.amount,
    });
    final what = [payment.title, ?payment.reference].join(' · ');
    final when = [
      paymentMoment(context, proof?.sentAt),
      if (list == ShopPaymentList.toCheck)
        proof == null || proof.pictures.isEmpty ? 'no picture' : 'with picture',
    ].join(', ');
    final tag = list == ShopPaymentList.toCheck
        ? (apart == null || apart.same ? null : apart.words)
        : payment.stateWords;
    final soft = AzText.bodyS.copyWith(color: tone.soft);
    return Semantics(
      button: true,
      label: [payment.customer, amount, ?tag, what, when].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(vertical: 11),
          // There on the first row too, so that a tap between the words counts.
          decoration: BoxDecoration(
            border: rule ? Border(top: BorderSide(color: tone.rule)) : null,
          ),
          child: Row(
            children: [
              AzShopMark(
                name: payment.customer,
                url: payment.customerPhoto,
                colour: look.print,
                ink: tone.sheet,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payment.customer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyL.copyWith(
                        color: tone.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      what,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: soft,
                    ),
                    Text(when, style: soft),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.36,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        amount,
                        style: AzText.bodyL.copyWith(
                          color: tone.ink,
                          fontWeight: FontWeight.w800,
                          fontFeatures: AzText.tabular,
                        ),
                      ),
                    ),
                    if (tag != null) ...[
                      const SizedBox(height: 4),
                      if (list == ShopPaymentList.toCheck)
                        Text(
                          tag,
                          textAlign: TextAlign.end,
                          style: AzText.bodyS.copyWith(
                            color: tone.cancelled,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      else
                        PaymentStateTag(payment: payment, look: look),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
