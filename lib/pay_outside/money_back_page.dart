// lib/pay_outside/money_back_page.dart
// =============================================================================
// Money the shop gives back, for the person who paid. The shop says it sent it;
// only the customer can say that it arrived.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/pay_outside/money_back.dart';
import 'package:azaman/pay_outside/outside_payment.dart' show OutsideBill;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';

class MoneyBackPage extends StatefulWidget {
  const MoneyBackPage({
    super.key,
    required this.bill,
    required this.back,
    this.onArrived,
    this.onMissing,
    this.onMessage,
    this.onAskAzaman,
  });

  final OutsideBill bill;
  final MoneyBack back;

  /// Null when the server does not let this be said now.
  final Future<void> Function()? onArrived;
  final Future<void> Function()? onMissing;
  final VoidCallback? onMessage;
  final VoidCallback? onAskAzaman;

  @override
  State<MoneyBackPage> createState() => _MoneyBackPageState();
}

class _MoneyBackPageState extends State<MoneyBackPage> {
  bool _sending = false;
  String? _fault;

  /// The amount the page is about, and the one the customer answers for.
  String get _amount => cedis(
    widget.back.state == 'RECEIVED' ? widget.back.amount : widget.back.asked,
  );

  bool get _sent => widget.back.travelling.isNotEmpty;

  Future<void> _say(Future<void> Function() send) async {
    if (_sending) return;
    AzamanHaptics.selection();
    setState(() {
      _sending = true;
      _fault = null;
    });
    try {
      await send();
      AzamanHaptics.commit();
    } catch (error) {
      _fault = plainError(
        error,
        fallback: 'That was not saved. Look at the page and try again.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _arrived() async {
    // The shop is free of it after this, so a slip of the thumb must not say it.
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Is $_amount back with you?',
      message:
          'Look in your own account first. After this '
          '${widget.bill.shopName} no longer owes you this amount.',
      confirmLabel: 'Yes, I have it',
      cancelLabel: 'Not yet',
    );
    if (sure == true && mounted) await _say(widget.onArrived!);
  }

  @override
  Widget build(BuildContext context) => AzPaperPage(
    title: 'Money back',
    accent: widget.bill.shopAccent,
    builder: (context, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzPaper(tone: look.tone, child: _sheet(look)),
        if (_fault case final fault?)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Semantics(
              liveRegion: true,
              child: Text(
                fault,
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

  List<Widget> _buttons(AzPaperLook look) {
    return [
      if (widget.onArrived != null)
        AzPaperButton(
          key: const ValueKey('back-arrived'),
          label: _sent ? 'Yes, I have it' : 'I have it already',
          icon: HugeIconsStroke.tick02,
          colour: look.onGround,
          solid: _sent,
          height: _sent ? 54 : 48,
          busy: _sending,
          onTap: _arrived,
        ),
      if (widget.onMissing != null)
        AzPaperButton(
          key: const ValueKey('back-missing'),
          label: 'It did not arrive',
          icon: HugeIconsStroke.cancel01,
          colour: look.onGround,
          onTap: _sending ? null : () => _say(widget.onMissing!),
        ),
      if (widget.onMessage != null && widget.back.state != 'RECEIVED')
        AzPaperButton(
          key: const ValueKey('back-message'),
          label: 'Message the shop',
          icon: HugeIconsStroke.message01,
          colour: look.onGround,
          onTap: widget.onMessage,
        ),
      if (widget.onAskAzaman != null)
        AzPaperButton(
          key: const ValueKey('back-ask'),
          label: 'Ask Azaman',
          icon: HugeIconsStroke.customerService01,
          colour: look.onGround,
          onTap: widget.onAskAzaman,
        ),
    ];
  }

  Widget _sheet(AzPaperLook look) {
    final shop = widget.bill.shopName, back = widget.back;
    final (title, text) = switch (back.state) {
      'RECEIVED' => ('You have your money back', 'You said that it arrived.'),
      _ when _sent => (
        '$shop says it sent this',
        'Look in your own account. Did it arrive?',
      ),
      _ when back.missing => (
        '$shop has to send it again',
        'You said it did not arrive. They were told, and you are told when it '
            'is sent again.',
      ),
      _ => (
        '$shop has to give this back',
        'They send it to you directly. You are told when it is on its way.',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Center(
          child: AzShopMark(
            name: shop,
            url: widget.bill.shopLogoUrl,
            colour: look.print,
            ink: look.tone.sheet,
            size: 58,
          ),
        ),
        const SizedBox(height: 16),
        AzPaperTitle(title, colour: look.print, centred: true),
        const SizedBox(height: 8),
        Text(
          _amount,
          textAlign: TextAlign.center,
          style: AzText.display.copyWith(
            color: look.tone.ink,
            fontSize: 34,
            fontFeatures: AzText.tabular,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          text,
          textAlign: TextAlign.center,
          style: AzText.body.copyWith(color: look.tone.soft, height: 1.4),
        ),
        const SizedBox(height: 10),
        AzPaperFact(look: look, label: 'For', value: widget.bill.reference),
        AzPaperFact(
          look: look,
          label: 'You paid',
          value: cedis(widget.bill.amount),
        ),
        // The amount above is only a part of it.
        if (back.owed && back.left != back.asked)
          AzPaperFact(
            look: look,
            label: 'Still to be sent',
            value: cedis(back.left),
          ),
        for (final one in back.sent)
          AzPaperFact(
            look: look,
            label: switch (one.state) {
              'RECEIVED' => 'Arrived',
              'MISSING' => 'Did not arrive',
              _ => 'Sent, says the shop',
            },
            value: [
              cedis(one.amount),
              ?one.method?.label,
              if (one.sentOn case final day?) dayWords(day),
              ?one.reference,
            ].join(', '),
          ),
      ],
    );
  }
}
