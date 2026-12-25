// lib/pay_outside/how_to_pay_page.dart
// =============================================================================
// How to pay the shop: its own account, every line copied in one tap.
//
// Nothing on this page pays anybody. "I have paid" leads on to showing the
// shop the payment.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/payment_message.dart' show shortReference;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// The short codes that open each network's own menu.
const _menus = [
  ('MTN MoMo', '*170#'),
  ('Telecel Cash', '*110#'),
  ('AT Money', '*110#'),
];

class HowToPayPage extends StatefulWidget {
  const HowToPayPage({
    super.key,
    required this.bill,
    required this.onPaid,
    this.onRefresh,
    this.openDialler = launchUrl,
    this.now = DateTime.now,
  });

  final OutsideBill bill;

  /// The customer says they paid and wants to show it.
  final VoidCallback onPaid;
  final Future<void> Function()? onRefresh;
  final Future<bool> Function(Uri uri) openDialler;
  final DateTime Function() now;

  @override
  State<HowToPayPage> createState() => _HowToPayPageState();
}

class _HowToPayPageState extends State<HowToPayPage> {
  int _account = 0;
  bool _menuOpen = false;
  String? _menuFault;

  OutsideBill get _bill => widget.bill;

  @override
  void didUpdateWidget(HowToPayPage old) {
    super.didUpdateWidget(old);
    if (_account >= _bill.accounts.length) _account = 0;
  }

  Future<void> _dial(String code) async {
    AzamanHaptics.selection();
    var opened = false;
    try {
      opened = await widget.openDialler(Uri(scheme: 'tel', path: code));
    } catch (_) {
      // Said below, with the code to key in by hand.
    }
    if (mounted) {
      setState(
        () => _menuFault = opened ? null : 'Open your phone and dial $code.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => AzPaperPage(
    title: 'How to pay',
    accent: _bill.shopAccent,
    onRefresh: widget.onRefresh,
    above: _bill.heldUntil == null
        ? null
        : (look) => HeldLine(
            until: _bill.heldUntil!,
            colour: look.onShop,
            now: widget.now,
          ),
    builder: (context, look) {
      final account = _bill.accounts.isEmpty ? null : _bill.accounts[_account];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(tone: look.tone, child: _sheet(look, account)),
          const SizedBox(height: 18),
          if (account != null) ...[
            AzPaperButton(
              key: const ValueKey('pay-i-have-paid'),
              label: 'I have paid',
              icon: HugeIconsStroke.tick02,
              colour: look.onGround,
              solid: true,
              height: 54,
              onTap: widget.onPaid,
            ),
            // iPhone does not let an app dial a code with a # in it.
            if (!account.isBank &&
                !_bill.isTest &&
                defaultTargetPlatform == TargetPlatform.android) ...[
              const SizedBox(height: 10),
              _menu(look),
            ],
          ],
        ],
      );
    },
  );

  Widget _menu(AzPaperLook look) => !_menuOpen
      ? AzPaperButton(
          key: const ValueKey('pay-open-menu'),
          label: 'Open the MoMo menu',
          icon: HugeIconsStroke.call02,
          colour: look.onGround,
          onTap: () => setState(() => _menuOpen = true),
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Which one do you pay with?',
              textAlign: TextAlign.center,
              style: AzText.body.copyWith(color: look.onGround),
            ),
            const SizedBox(height: 8),
            for (final (name, code) in _menus)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AzPaperButton(
                  label: '$name  $code',
                  icon: HugeIconsStroke.call02,
                  colour: look.onGround,
                  onTap: () => _dial(code),
                ),
              ),
            if (_menuFault case final fault?)
              Semantics(
                liveRegion: true,
                child: Text(
                  fault,
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(color: look.onGround),
                ),
              ),
          ],
        );

  Widget _sheet(AzPaperLook look, ShopAccount? account) {
    final tone = look.tone;
    final small = AzText.body.copyWith(color: tone.soft, height: 1.45);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AzShopMark(
              name: _bill.shopName,
              url: _bill.shopLogoUrl,
              colour: look.print,
              ink: tone.sheet,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _bill.shopName,
                    style: AzText.bodyL.copyWith(
                      color: tone.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (account?.checked ?? false)
                    Text(
                      'Account checked by Azaman',
                      style: AzText.bodyS.copyWith(color: tone.soft),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_bill.isTest) ...[
          const SizedBox(height: 14),
          PaperNote(
            look: look,
            title: 'This is a test shop. Do not send money.',
            text: 'The account below is an example.',
          ),
        ],
        if (account == null) ...[
          const SizedBox(height: 18),
          AzPaperTitle('Pay at the business', colour: look.print),
          const SizedBox(height: 6),
          Text(
            '${_bill.shopName} has not said yet how it is paid by MoMo or '
            'bank. Pay at the counter, or ask them.',
            style: small,
          ),
          const SizedBox(height: 10),
        ] else ...[
          if (_bill.accounts.length > 1) ...[
            const SizedBox(height: 18),
            _choice(look),
          ],
          const SizedBox(height: 6),
          AzPaperCopyLine(
            label: account.isBank
                ? '${account.provider} account number'
                : '${account.provider} number',
            value: account.printed,
            copies: account.number.replaceAll(' ', ''),
            large: true,
            look: look,
          ),
          AzPaperCopyLine(
            label: 'Name on the account',
            value: account.name,
            look: look,
          ),
        ],
        AzPaperCopyLine(
          label: 'Amount',
          value: AzMoney.ghsExact(_bill.amount) ?? '—',
          copies: _bill.amount ?? '',
          look: look,
        ),
        AzPaperCopyLine(
          label: 'Write this as the reference',
          value: _bill.reference,
          look: look,
          rule: false,
        ),
        if (shortReference(_bill.reference) case final short?)
          Text(
            'Typing it on number keys? $short is enough.',
            style: AzText.bodyS.copyWith(color: tone.soft),
          ),
        if (account != null) ...[
          const SizedBox(height: 8),
          Text(
            account.isBank
                ? 'Check that your bank shows the same name before you send.'
                : 'Check that MoMo shows the same name before you send.',
            textAlign: TextAlign.center,
            style: small,
          ),
        ],
      ],
    );
  }

  /// MoMo or bank.
  Widget _choice(AzPaperLook look) => Container(
    padding: const EdgeInsets.all(4),
    decoration: ShapeDecoration(
      color: look.print.withValues(alpha: 0.09),
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    child: Row(
      children: [
        for (final (i, account) in _bill.accounts.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == _account,
              inMutuallyExclusiveGroup: true,
              label: account.provider,
              onTap: () => setState(() => _account = i),
              excludeSemantics: true,
              child: ScaleTap(
                onTap: () {
                  AzamanHaptics.selection();
                  setState(() => _account = i);
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: i != _account
                      ? null
                      : ShapeDecoration(
                          color: look.print,
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                  child: Text(
                    account.provider,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.button.copyWith(
                      color: i == _account ? look.tone.sheet : look.tone.soft,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// How long the item is kept for this customer. A clock: nothing travels.
class HeldLine extends StatefulWidget {
  const HeldLine({
    super.key,
    required this.until,
    required this.colour,
    this.now = DateTime.now,
  });

  final DateTime until;
  final Color colour;
  final DateTime Function() now;

  @override
  State<HeldLine> createState() => _HeldLineState();
}

class _HeldLineState extends State<HeldLine> {
  Timer? _tick;
  bool _told = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(HeldLine old) {
    super.didUpdateWidget(old);
    if (old.until != widget.until) {
      _told = false;
      _start();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Duration get _left => widget.until.difference(widget.now());

  void _start() {
    _tick?.cancel();
    if (_left <= Duration.zero) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_left <= Duration.zero) {
        timer.cancel();
        if (!_told) {
          _told = true;
          SemanticsService.sendAnnouncement(
            View.of(context),
            'Your time is up. The item is still yours until somebody else '
            'buys it.',
            Directionality.of(context),
          );
        }
      }
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    final style = AzText.body.copyWith(
      color: widget.colour,
      fontFeatures: AzText.tabular,
    );
    // Rounded up, so the last second reads 0:01 and not 0:00.
    final seconds = (left.inMilliseconds / 1000).ceil();
    return Row(
      children: [
        Icon(HugeIconsStroke.clock01, size: 17, color: widget.colour),
        const SizedBox(width: 7),
        Expanded(
          child: seconds > 0
              ? Text.rich(
                  TextSpan(
                    text: 'Kept for you for ',
                    children: [
                      TextSpan(
                        text:
                            '${seconds ~/ 60}:'
                            '${(seconds % 60).toString().padLeft(2, '0')}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  style: style,
                )
              : Text('Still yours, until somebody else buys it', style: style),
        ),
      ],
    );
  }
}

/// A remark on the paper that must not be missed.
class PaperNote extends StatelessWidget {
  const PaperNote({
    super.key,
    required this.look,
    required this.title,
    required this.text,
  });

  final AzPaperLook look;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: ShapeDecoration(
        color: const Color(0xFFC58A12).withValues(alpha: 0.18),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(26),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AzText.body.copyWith(
              color: look.tone.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            text,
            style: AzText.body.copyWith(color: look.tone.ink, height: 1.4),
          ),
        ],
      ),
    ),
  );
}
