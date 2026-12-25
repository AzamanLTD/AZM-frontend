// lib/business_payments/shop_payment_face.dart
// =============================================================================
// One payment, with everything a person needs to say whether the money came:
// what was sent beside what is due, the proof, where it was paid to, and what
// was said before.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/business_payments/proof_picture.dart';
import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/pay_outside/how_to_pay_page.dart' show PaperNote;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `12:31` today, `24 Dec, 12:31` before that; a dash without a time.
String paymentMoment(BuildContext context, DateTime? time) {
  if (time == null) return '—';
  final at = time.toLocal(), now = DateTime.now();
  final clock = TimeOfDay.fromDateTime(at).format(context);
  if (DateUtils.isSameDay(at, now)) return clock;
  final year = at.year == now.year ? '' : ' ${at.year}';
  return '${at.day} ${_months[at.month - 1]}$year, $clock';
}

String _day(String iso) {
  final at = DateTime.tryParse(iso);
  return at == null ? iso : '${at.day} ${_months[at.month - 1]} ${at.year}';
}

/// How far what was sent is from what was due, in words, or null when one of
/// the two is not known.
({String words, bool same})? paymentDifference(String? sent, String? due) {
  final a = pesewas(sent), b = pesewas(due);
  if (a == null || b == null) return null;
  if (a == b) return (words: 'The same amount', same: true);
  final by = cedis(fromPesewas((a - b).abs()));
  return (words: '$by ${a < b ? 'less' : 'more'}', same: false);
}

/// The state in a word or two.
class PaymentStateTag extends StatelessWidget {
  const PaymentStateTag({super.key, required this.payment, required this.look});

  final ShopPayment payment;
  final AzPaperLook look;

  @override
  Widget build(BuildContext context) {
    final tone = look.tone;
    final colour = payment.refund?.missing == true
        ? tone.cancelled
        : switch (payment.state) {
            ShopPaymentState.paid => tone.paid,
            ShopPaymentState.problem => tone.cancelled,
            ShopPaymentState.waiting || ShopPaymentState.refund => tone.ink,
            _ => tone.soft,
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: ShapeDecoration(
        color: (colour == tone.ink ? const Color(0xFFC58A12) : colour)
            .withValues(alpha: 0.18),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      child: Text(
        payment.stateWords,
        style: AzText.bodyS.copyWith(
          color: colour,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class ShopPaymentFace extends StatelessWidget {
  const ShopPaymentFace({
    super.key,
    required this.payment,
    required this.accent,
    this.notice,
  });

  final ShopPayment payment;
  final String? accent;

  /// What this person should know first, such as that somebody else answered.
  final String? notice;

  static const _closed = {
    'TAKEN': 'Someone else has bought this item since. ',
    'NOT_PAID_IN_TIME': 'It was not paid in time, so it was let go. ',
    'CANCELLED': 'It was cancelled. ',
  };

  @override
  Widget build(BuildContext context) => AzPaperPage(
    title: 'Payment',
    accent: accent,
    builder: (context, look) {
      final proof = payment.latest;
      final earlier = payment.proofs.reversed.skip(1).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(
            tone: look.tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _head(look),
                if (notice case final notice?) ...[
                  const SizedBox(height: 14),
                  Semantics(
                    liveRegion: true,
                    child: PaperNote(
                      look: look,
                      title: 'Read this first',
                      text: notice,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _sums(look, proof),
                ..._warnings(context, look, proof),
                ..._answer(context, look, proof),
                if (payment.refund case final refund?) ..._back(look, refund),
                const SizedBox(height: 16),
                ..._proof(context, look, proof),
              ],
            ),
          ),
          if (earlier.isNotEmpty) ...[
            const SizedBox(height: 14),
            _before(context, look, earlier),
          ],
        ],
      );
    },
  );

  Widget _plain(AzPaperLook look, String text) => Text(
    text,
    style: AzText.body.copyWith(color: look.tone.soft, height: 1.4),
  );

  Widget _head(AzPaperLook look) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AzShopMark(
        name: payment.customer,
        url: payment.customerPhoto,
        colour: look.print,
        ink: look.tone.sheet,
        size: 48,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                payment.customer,
                style: AzText.bodyL.copyWith(
                  color: look.tone.ink,
                  fontSize: 18,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              [payment.title, ?payment.reference].join(' · '),
              style: AzText.bodyS.copyWith(color: look.tone.soft),
            ),
            const SizedBox(height: 8),
            PaymentStateTag(payment: payment, look: look),
          ],
        ),
      ),
    ],
  );

  /// What was sent beside what was due, and what the difference is.
  Widget _sums(AzPaperLook look, PaymentProof? proof) {
    final tone = look.tone;
    final left = proof == null
        ? ('Paid', payment.received ?? payment.amount)
        : ('Customer says', proof.amount);
    final right = proof == null
        ? ('Bill', payment.amount)
        : ('Due', proof.due ?? payment.due);
    final apart = proof == null ? null : paymentDifference(left.$2, right.$2);
    final came =
        proof?.received != null &&
            proof!.problem == null &&
            paymentDifference(proof.received, proof.amount)?.same == false
        ? proof.received
        : null;
    final verdict = [
      if (came != null)
        '${cedis(came)} came, says the business.'
      else if (apart != null)
        apart.same ? apart.words : '${apart.words} than is due'
      else if (proof != null && proof.amount == null)
        proof.pictures.isEmpty
            ? 'The customer did not say how much.'
            : 'The customer did not say how much. Read it from the picture.',
    ].join();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: look.print.withValues(alpha: 0.07),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _sum(look, left.$1, left.$2),
              const SizedBox(width: 12),
              _sum(look, right.$1, right.$2),
            ],
          ),
          if (verdict.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              verdict,
              style: AzText.body.copyWith(
                color: apart == null || came != null
                    ? tone.ink
                    : apart.same
                    ? tone.paid
                    : tone.cancelled,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sum(AzPaperLook look, String label, String? amount) => Expanded(
    child: MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AzText.bodyS.copyWith(color: look.tone.soft)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              cedis(amount),
              style: AzText.bodyL.copyWith(
                color: look.tone.ink,
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w800,
                fontFeatures: AzText.tabular,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _warnings(
    BuildContext context,
    AzPaperLook look,
    PaymentProof? proof,
  ) {
    final undecided =
        payment.state == ShopPaymentState.waiting ||
        payment.state == ShopPaymentState.problem;
    final notes = [
      if (payment.isTest) ('This is a test payment', 'No real money moved.'),
      if (payment.closed != null && undecided)
        (
          'This bill was closed before you answered',
          '${_closed[payment.closed] ?? ''}If the money came, say what happens '
              'with it.',
        ),
      for (final use in proof?.usedBefore ?? const <UsedBefore>[])
        (
          use.sameId
              ? 'This transaction ID was used before'
              : 'This picture was used before',
          [
                use.elsewhere
                    ? 'At another business'
                    : 'For ${use.reference ?? 'another bill'} of yours',
                paymentMoment(context, use.sentAt),
                use.sameCustomer
                    ? 'by the same customer'
                    : 'by another customer',
              ].join(', ') +
              (use.confirmed ? '. That payment was confirmed.' : '.'),
        ),
      if (proof != null && (proof.paidToOldDetails || !proof.paidToInUse))
        (
          'Paid to your older details',
          'Look in the account below, not only in the one you use now.',
        ),
    ];
    return [
      for (final (title, text) in notes) ...[
        const SizedBox(height: 12),
        PaperNote(look: look, title: title, text: text),
      ],
    ];
  }

  /// What was already said about the latest proof, and by whom.
  List<Widget> _answer(
    BuildContext context,
    AzPaperLook look,
    PaymentProof? proof,
  ) {
    if (proof == null && payment.isDirect) {
      return [
        const SizedBox(height: 14),
        _plain(
          look,
          'The business wrote down that this was paid'
          '${payment.directMethod?.way ?? ''}.',
        ),
      ];
    }
    if (proof == null || proof.reviewedAt == null) return const [];
    return [
      const SizedBox(height: 14),
      Text(
        proof.problem?.words ?? 'The money came${proof.method?.way ?? ''}.',
        style: AzText.bodyL.copyWith(
          color: look.tone.ink,
          fontWeight: FontWeight.w700,
        ),
      ),
      _plain(
        look,
        'Answered by ${proof.reviewedByName ?? 'someone at the business'}, '
        '${paymentMoment(context, proof.reviewedAt)}',
      ),
    ];
  }

  List<Widget> _back(AzPaperLook look, MoneyBack refund) => [
    const SizedBox(height: 18),
    AzPaperTitle('Money back', colour: look.print, size: 20),
    Text(
      cedis(refund.amount),
      style: AzText.bodyL.copyWith(
        color: look.tone.ink,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        fontFeatures: AzText.tabular,
      ),
    ),
    const SizedBox(height: 4),
    _plain(look, switch (refund.state) {
      'OWED' when refund.missing =>
        'The customer says it did not arrive. ${cedis(refund.left)} still has '
            'to go back.',
      'OWED' => '${cedis(refund.left)} still has to go back.',
      'SENT' => 'You sent it. The customer has not said yet that it arrived.',
      _ => 'The customer has it.',
    }),
    for (final one in refund.sent)
      AzPaperFact(
        look: look,
        label: switch (one.state) {
          'RECEIVED' => 'Arrived',
          'MISSING' => 'Did not arrive',
          _ => 'On its way',
        },
        value: [
          cedis(one.amount),
          ?one.method?.label,
          if (one.sentOn case final day?) _day(day),
          ?one.reference,
        ].join(', '),
      ),
  ];

  List<Widget> _proof(
    BuildContext context,
    AzPaperLook look,
    PaymentProof? proof,
  ) {
    if (proof == null) {
      return [_plain(look, 'No proof was sent for this payment.')];
    }
    final to = proof.paidTo;
    final from = [?proof.senderName, ?proof.senderNumber].join(', ');
    return [
      if (proof.pictures.isEmpty)
        PaperNote(
          look: look,
          title: 'No picture was sent',
          text: proof.transactionId == null
              ? 'Look for the amount and the name in your account.'
              : 'Look for the transaction ID in your account.',
        )
      else
        ProofPictures(
          key: ValueKey('${payment.key}:${proof.number}'),
          payment: payment,
          proof: proof,
          look: look,
        ),
      const SizedBox(height: 6),
      AzPaperFact(
        look: look,
        label: 'Paid to',
        value: to == null
            ? 'Not known. This payment is older than the record.'
            : '${to.printed}\n${to.name}, ${to.provider}',
      ),
      if (proof.transactionId case final id?)
        AzPaperCopyLine(
          label: 'Transaction ID',
          value: id,
          look: look,
          rule: false,
        )
      else
        AzPaperFact(look: look, label: 'Transaction ID', value: '—'),
      AzPaperFact(look: look, label: 'From', value: from.isEmpty ? '—' : from),
      if (proof.reference case final reference?)
        AzPaperFact(
          look: look,
          label: 'Reference they wrote',
          value: reference,
        ),
      AzPaperFact(
        look: look,
        label: 'Paid',
        value: paymentMoment(context, proof.paidAt),
      ),
      AzPaperFact(
        look: look,
        label: 'Proof sent',
        value: paymentMoment(context, proof.sentAt),
      ),
      if (proof.missing.isNotEmpty)
        _plain(look, 'The customer did not have ${proof.missing.join(', ')}.'),
      if (proof.typed.isNotEmpty)
        _plain(
          look,
          'Typed by the customer, not read from the proof: '
          '${proof.typed.join(', ')}.',
        ),
    ];
  }

  Widget _before(
    BuildContext context,
    AzPaperLook look,
    List<PaymentProof> earlier,
  ) => AzPaper(
    tone: look.tone,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzPaperTitle(
          earlier.length == 1 ? 'The proof before' : 'Proofs before',
          colour: look.print,
          size: 20,
        ),
        for (final one in earlier)
          AzPaperFact(
            look: look,
            label: [
              paymentMoment(context, one.sentAt),
              if (one.reviewedByName case final by?) 'answered by $by',
            ].join(', '),
            value: ['${cedis(one.amount)}.', ?one.problem?.words].join(' '),
          ),
      ],
    ),
  );
}
