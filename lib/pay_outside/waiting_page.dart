// lib/pay_outside/waiting_page.dart
// =============================================================================
// After the receipt went to the shop: who we are waiting for, and what comes
// next. The page never says paid. When the shop confirms, the caller goes back
// to the bill, which the server has then stamped.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/pay_outside/how_to_pay_page.dart' show PaperNote;
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';

class WaitingPage extends StatefulWidget {
  const WaitingPage({
    super.key,
    required this.bill,
    required this.answer,
    this.onRefresh,
    this.onMessage,
    this.onRemind,
    this.onAskAzaman,
    this.onSendAgain,
    this.onPayRest,
    this.onSeeBill,
  });

  final OutsideBill bill;
  final OutsideAnswer answer;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onMessage;
  final Future<void> Function()? onRemind;
  final VoidCallback? onAskAzaman;
  final VoidCallback? onSendAgain;

  /// Shows how to pay what is left, when the shop received less.
  final VoidCallback? onPayRest;
  final VoidCallback? onSeeBill;

  @override
  State<WaitingPage> createState() => _WaitingPageState();
}

class _WaitingPageState extends State<WaitingPage>
    with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _reminding = false;
  String? _said;

  bool get _waiting => widget.answer.state == OutsideState.waiting;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _breath.loopInMotion(context, reverse: true, when: _waiting);
  }

  @override
  void didUpdateWidget(WaitingPage old) {
    super.didUpdateWidget(old);
    _breath.loopInMotion(context, reverse: true, when: _waiting);
    if (old.answer.state != widget.answer.state) _said = null;
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  Future<void> _remind() async {
    if (_reminding) return;
    AzamanHaptics.selection();
    setState(() {
      _reminding = true;
      _said = null;
    });
    try {
      await widget.onRemind!();
      _said = '${widget.bill.shopName} was reminded.';
    } catch (e) {
      _said = plainError(e, fallback: 'The reminder was not sent. Try again.');
    } finally {
      if (mounted) setState(() => _reminding = false);
    }
  }

  @override
  Widget build(BuildContext context) => AzPaperPage(
    title: switch (widget.answer.state) {
      OutsideState.waiting => 'Waiting',
      OutsideState.confirmed => 'Confirmed',
      OutsideState.problem => 'Not confirmed',
    },
    accent: widget.bill.shopAccent,
    onRefresh: widget.onRefresh,
    builder: (context, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzPaper(tone: look.tone, child: _sheet(look)),
        if (_said case final said?)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Semantics(
              liveRegion: true,
              child: Text(
                said,
                textAlign: TextAlign.center,
                style: AzText.body.copyWith(
                  color: look.onGround,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        const SizedBox(height: 18),
        for (final button in _buttons(look))
          Padding(padding: const EdgeInsets.only(bottom: 10), child: button),
      ],
    ),
  );

  List<Widget> _buttons(AzPaperLook look) => [
    if (widget.answer.state == OutsideState.confirmed &&
        widget.onSeeBill != null)
      AzPaperButton(
        key: const ValueKey('waiting-bill'),
        label: 'See the bill',
        icon: HugeIconsStroke.invoice01,
        colour: look.onGround,
        solid: true,
        height: 54,
        onTap: widget.onSeeBill,
      ),
    if (widget.answer.state == OutsideState.problem &&
        widget.answer.rest != null &&
        widget.onPayRest != null)
      AzPaperButton(
        key: const ValueKey('waiting-rest'),
        label: 'Pay the ${AzMoney.ghsExact(widget.answer.rest!)} that is left',
        icon: HugeIconsStroke.wallet01,
        colour: look.onGround,
        solid: true,
        height: 54,
        onTap: widget.onPayRest,
      ),
    if (widget.answer.state == OutsideState.problem &&
        widget.onSendAgain != null)
      AzPaperButton(
        key: const ValueKey('waiting-again'),
        label: 'Send another receipt',
        icon: HugeIconsStroke.sent,
        colour: look.onGround,
        solid: widget.answer.rest == null || widget.onPayRest == null,
        height: 54,
        onTap: widget.onSendAgain,
      ),
    if (widget.onMessage != null)
      AzPaperButton(
        key: const ValueKey('waiting-message'),
        label: 'Message the shop',
        icon: HugeIconsStroke.message01,
        colour: look.onGround,
        onTap: widget.onMessage,
      ),
    if (_waiting && widget.answer.canRemind && widget.onRemind != null)
      AzPaperButton(
        key: const ValueKey('waiting-remind'),
        label: 'Remind the shop',
        icon: HugeIconsStroke.notification01,
        colour: look.onGround,
        busy: _reminding,
        onTap: _remind,
      ),
    if (widget.answer.canAskAzaman && widget.onAskAzaman != null)
      AzPaperButton(
        key: const ValueKey('waiting-ask'),
        label: 'Ask Azaman',
        icon: HugeIconsStroke.customerService01,
        colour: look.onGround,
        onTap: widget.onAskAzaman,
      ),
  ];

  Widget _sheet(AzPaperLook look) {
    final tone = look.tone;
    final shop = widget.bill.shopName;
    final state = widget.answer.state;
    final amount = AzMoney.ghsExact(widget.bill.amount) ?? '—';
    final sentAt = widget.answer.sentAt;
    final rest = widget.answer.rest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Center(
          child: AnimatedBuilder(
            animation: _breath,
            builder: (_, child) => Transform.scale(
              scale: 1 + 0.06 * Curves.easeInOut.transform(_breath.value),
              child: child,
            ),
            child: Container(
              padding: const EdgeInsets.all(17),
              decoration: ShapeDecoration(
                color: look.print.withValues(alpha: 0.12),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(56),
                ),
              ),
              child: AzShopMark(
                name: shop,
                url: widget.bill.shopLogoUrl,
                colour: look.print,
                ink: tone.sheet,
                size: 58,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        AzPaperTitle(
          switch (state) {
            OutsideState.waiting => '$shop is checking its account',
            OutsideState.confirmed => '$shop has your payment',
            OutsideState.problem => '$shop could not confirm it',
          },
          colour: look.print,
          centred: true,
        ),
        const SizedBox(height: 6),
        if (state == OutsideState.waiting)
          Text(
            'You can leave this page. We will tell you when they answer.',
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: tone.soft, height: 1.4),
          ),
        if (state == OutsideState.problem) ...[
          const SizedBox(height: 8),
          PaperNote(
            look: look,
            title: 'What the shop says',
            text: widget.answer.problem ?? '—',
          ),
          const SizedBox(height: 10),
          Text(
            rest != null
                ? 'Pay only what is left, then send the new receipt.'
                : 'Do not pay again until you and the shop agree.',
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: tone.soft, height: 1.4),
          ),
        ],
        const SizedBox(height: 20),
        if (sentAt != null)
          _step(
            look,
            _Step.done,
            'Receipt sent',
            TimeOfDay.fromDateTime(sentAt.toLocal()).format(context),
          ),
        _step(
          look,
          switch (state) {
            OutsideState.waiting => _Step.now,
            OutsideState.confirmed => _Step.done,
            OutsideState.problem => _Step.stopped,
          },
          'The shop checks its account',
          null,
        ),
        _step(
          look,
          state == OutsideState.confirmed ? _Step.done : _Step.later,
          'Your bill is stamped paid',
          amount,
          last: true,
        ),
      ],
    );
  }

  Widget _step(
    AzPaperLook look,
    _Step step,
    String title,
    String? note, {
    bool last = false,
  }) {
    final tone = look.tone;
    final reached = step != _Step.later;
    return Semantics(
      label: [
        title,
        ?note,
        switch (step) {
          _Step.done => 'done',
          _Step.now => 'now',
          _Step.stopped => 'not confirmed',
          _Step.later => 'still to come',
        },
      ].join(', '),
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 20,
              child: Column(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: switch (step) {
                        _Step.done => look.print,
                        _Step.stopped => tone.cancelled,
                        _ => tone.sheet,
                      },
                      border: Border.all(
                        color: switch (step) {
                          _Step.later => tone.rule,
                          _Step.stopped => tone.cancelled,
                          _ => look.print,
                        },
                        width: step == _Step.now ? 6 : 2,
                      ),
                    ),
                    child: switch (step) {
                      _Step.done => Icon(
                        HugeIconsStroke.tick02,
                        size: 13,
                        color: tone.sheet,
                      ),
                      _Step.stopped => Icon(
                        HugeIconsStroke.cancel01,
                        size: 12,
                        color: tone.sheet,
                      ),
                      _ => null,
                    },
                  ),
                  if (!last)
                    Expanded(child: Container(width: 2, color: tone.rule)),
                ],
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 4 : 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AzText.bodyL.copyWith(
                        color: reached ? tone.ink : tone.soft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note,
                        style: AzText.bodyS.copyWith(color: tone.soft),
                      ),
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

enum _Step { done, now, stopped, later }
