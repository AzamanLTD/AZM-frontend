// lib/till_phone/till_paper.dart
// =============================================================================
// THE ONE SHEET OF PAPER a till has with this person. It comes out of a slot
// with their code on it, grows line by line while the cashier rings things up,
// and ends as the receipt.
//
// Full: a new line feeds in and is lit once. Lite: it is lit once. Still: it is
// there. What it says never depends on that.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_stamp.dart';
import 'package:azaman/widgets/receipt/az_receipt_card.dart';

/// "482 913": six digits are read out in threes.
String spacedDigits(String digits) => digits.length == 6
    ? '${digits.substring(0, 3)} ${digits.substring(3)}'
    : digits;

String receiptMoment(DateTime at) =>
    DateFormat('d MMMM yyyy, HH:mm').format(at);

/// The slot the paper comes out of, and the paper under it.
class TillSlot extends StatelessWidget {
  const TillSlot({
    super.key,
    required this.dark,
    required this.tier,
    required this.child,
  });

  final bool dark;
  final AzTier tier;
  final Widget child;

  static const _height = 14.0;

  @override
  Widget build(BuildContext context) {
    final sheet = AzPaper(
      tone: AzPaperTone.of(dark: dark),
      bottom: AzPaperEdge.torn,
      plain: tier == AzTier.still,
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 16),
      child: SizedBox(width: double.infinity, child: child),
    );
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, _height / 2, 12, 16),
          child: tier == AzTier.full
              ? AnimatedSize(
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.none,
                  child: sheet,
                )
              : sheet,
        ),
        Container(
          height: _height,
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF05070B) : const Color(0xFF0B1020),
            borderRadius: BorderRadius.circular(_height / 2),
          ),
          alignment: Alignment.center,
          child: Container(
            height: 3,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: const Color(0x33FFFFFF),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}

/// The code to show at a till.
class CodeOnPaper extends StatelessWidget {
  const CodeOnPaper({
    super.key,
    required this.code,
    required this.left,
    required this.tone,
  });

  final ShoppingCode code;
  final Duration left;
  final AzPaperTone tone;

  @override
  Widget build(BuildContext context) {
    final time =
        '${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}';
    return Column(
      children: [
        Semantics(
          label: 'Your shopping code as a picture',
          image: true,
          child: ExcludeSemantics(
            child: Stack(
              alignment: Alignment.center,
              children: [
                QrImageView(
                  key: ValueKey('shopping-code-${code.picture}'),
                  data: code.picture,
                  size: 208,
                  padding: EdgeInsets.zero,
                  backgroundColor: tone.sheet,
                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: tone.ink,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: tone.ink,
                  ),
                ),
                Container(
                  width: 42,
                  height: 42,
                  color: tone.sheet,
                  alignment: Alignment.center,
                  child: AzLogoMark(
                    outlineColor: tone.ink,
                    fillColor: tone.ink,
                    fill1: 1,
                    fill2: 1,
                    fill3: 1,
                    size: const Size(29, 28),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Semantics(
          label: 'Or say these numbers: ${code.digits.split('').join(' ')}',
          excludeSemantics: true,
          child: FittedBox(
            child: Text(
              spacedDigits(code.digits),
              key: const ValueKey('shopping-code-digits'),
              style: TextStyle(
                color: tone.ink,
                fontSize: 36,
                height: 1.2,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.5,
                fontFeatures: AzText.tabular,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'New numbers in $time',
          key: const ValueKey('shopping-code-left'),
          semanticsLabel: 'They change every five minutes',
          textAlign: TextAlign.center,
          style: AzText.bodyS.copyWith(
            color: tone.soft,
            fontFeatures: AzText.tabular,
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// What has been rung up so far.
class BasketOnPaper extends StatefulWidget {
  const BasketOnPaper({
    super.key,
    required this.basket,
    required this.tone,
    required this.tier,
    required this.room,
  });

  final TillBasket basket;
  final AzPaperTone tone;
  final AzTier tier;

  /// The most the lines may take before they move under each other, so what it
  /// comes to stays in sight.
  final double room;

  @override
  State<BasketOnPaper> createState() => _BasketOnPaperState();
}

class _BasketOnPaperState extends State<BasketOnPaper> {
  final _scroll = ScrollController();
  Map<String, int> _had = const {};

  /// The lines the last change touched, and how many changes there were: a
  /// line is lit again when it is touched again.
  Set<String> _new = const {};
  int _turn = 0;

  static Map<String, int> _counts(TillBasket b) => {
    for (final line in b.lines) line.key: line.count,
    for (final line in b.takenOff) 'off:${line.key}': line.count,
  };

  @override
  void initState() {
    super.initState();
    _had = _counts(widget.basket);
    _down();
  }

  @override
  void didUpdateWidget(BasketOnPaper old) {
    super.didUpdateWidget(old);
    final now = _counts(widget.basket);
    final touched = {
      for (final MapEntry(:key, :value) in now.entries)
        if (_had[key] != value) key,
    };
    _had = now;
    if (touched.isEmpty) return;
    _new = touched;
    _turn++;
    _down();
  }

  /// The newest line is the last one.
  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    if (end <= 0) return;
    if (widget.tier == AzTier.full) {
      _scroll.animateTo(
        end,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(end);
    }
  });

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _line(TillLine line, {bool off = false}) {
    final key = off ? 'off:${line.key}' : line.key;
    final fresh = _new.contains(key);
    return _Fed(
      key: ValueKey(fresh ? '$key#$_turn' : key),
      fresh: fresh,
      tier: widget.tier,
      light: AzReceiptCard.azamanBlue,
      child: PaperLine(line: line, tone: widget.tone, off: off),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.basket, tone = widget.tone;
    final empty = b.lines.isEmpty && b.takenOff.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Your basket', style: AzText.bodyS.copyWith(color: tone.soft)),
        const SizedBox(height: 4),
        if (empty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'The first item comes here as soon as it is rung up.',
              key: const ValueKey('till-basket-empty'),
              style: AzText.body.copyWith(color: tone.soft),
            ),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.room),
            child: SingleChildScrollView(
              controller: _scroll,
              child: Column(
                children: [
                  for (final line in b.lines) _line(line),
                  for (final line in b.takenOff) _line(line, off: true),
                ],
              ),
            ),
          ),
        for (final tax in b.taxes)
          PaperSum(words: tax.name, amount: tax.amount, tone: tone),
        PaperTotal(
          words: 'So far',
          amount: empty ? '0.00' : b.total,
          tone: tone,
          live: true,
          said: '${b.count} ${b.count == 1 ? 'item' : 'items'}',
        ),
      ],
    );
  }
}

/// The whole receipt. Also what is shared as a picture.
class ReceiptOnPaper extends StatelessWidget {
  const ReceiptOnPaper({
    super.key,
    required this.receipt,
    required this.tone,
    this.lands = false,
  });

  final TillReceipt receipt;
  final AzPaperTone tone;

  /// It was paid just now, in front of them: the stamp comes down.
  final bool lands;

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final soft = AzText.bodyS.copyWith(color: tone.soft);
    final (word, ink) = r.shop.testing
        ? ('TEST', tone.cancelled)
        : r.takenBack
        ? ('TAKEN BACK', tone.cancelled)
        : ('PAID', tone.paid);
    final stamped = r.takenBack ? r.takenBackAt : r.at;
    Widget stamp = AzPaperStamp(
      key: ValueKey('till-stamp-$word'),
      word: word,
      note: stamped == null ? null : DateFormat('d MMM yyyy').format(stamped),
      ink: ink,
    );
    if (!lands) {
      stamp = MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: stamp,
      );
    }
    final place = [?r.branch, ?r.address].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 14,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.number ?? '—',
                  key: const ValueKey('till-receipt-number'),
                  style: soft.copyWith(
                    color: tone.ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AzText.tabular,
                  ),
                ),
                const SizedBox(height: 2),
                Text(r.at == null ? '—' : receiptMoment(r.at!), style: soft),
                if (place.isNotEmpty) Text(place, style: soft),
                if (r.phone case final phone?) Text(phone, style: soft),
              ],
            ),
            Semantics(
              label: _stampWords(r),
              excludeSemantics: true,
              child: stamp,
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final line in r.lines) PaperLine(line: line, tone: tone),
        for (final tax in r.taxes)
          PaperSum(words: tax.name, amount: tax.amount, tone: tone),
        PaperTotal(
          words: r.shop.testing
              ? 'Total'
              : r.takenBack
              ? 'Was paid'
              : 'Paid',
          amount: r.total,
          tone: tone,
          gone: r.takenBack,
        ),
        if (r.given != null)
          PaperSum(words: 'Cash given', amount: r.given, tone: tone),
        if (r.gaveChange)
          PaperSum(words: 'Change', amount: r.change, tone: tone),
        if (r.takenBack)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              r.takenBackAt == null
                  ? 'The shop took this sale back.'
                  : 'The shop took this sale back on '
                        '${receiptMoment(r.takenBackAt!)}.',
              key: const ValueKey('till-receipt-back'),
              style: soft.copyWith(color: tone.ink),
            ),
          ),
        if (r.shop.testing)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'A test by Azaman. Nothing was sold and nothing was paid.',
              key: const ValueKey('till-receipt-test'),
              style: soft.copyWith(color: tone.ink),
            ),
          ),
      ],
    );
  }

  static String _stampWords(TillReceipt r) => r.shop.testing
      ? 'Stamped test'
      : r.takenBack
      ? 'Stamped taken back'
      : 'Stamped paid';
}

/// How many, what, and what they come to.
class PaperLine extends StatelessWidget {
  const PaperLine({
    super.key,
    required this.line,
    required this.tone,
    this.off = false,
  });

  final TillLine line;
  final AzPaperTone tone;

  /// Rung up and taken off again.
  final bool off;

  @override
  Widget build(BuildContext context) {
    final ink = off ? tone.soft : tone.ink;
    final words = AzText.body.copyWith(
      color: ink,
      height: 1.3,
      fontFeatures: AzText.tabular,
    );
    return Semantics(
      label: off
          ? '${line.count} ${line.name}, taken off'
          : '${line.count} ${line.name}, ${line.note ?? ''} ${cedis(line.total)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tone.rule)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '${line.count}',
                  style: words.copyWith(color: tone.soft),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.name,
                    style: off
                        ? words.copyWith(decoration: TextDecoration.lineThrough)
                        : words,
                  ),
                  if (off || line.note != null)
                    Text(
                      off ? 'Taken off' : line.note!,
                      style: AzText.bodyS.copyWith(color: tone.soft),
                    ),
                ],
              ),
            ),
            if (!off) ...[
              const SizedBox(width: 10),
              _Amount(_bare(line.total), style: words),
            ],
          ],
        ),
      ),
    );
  }

  /// The column is all cedis; the total says so.
  static String _bare(String? amount) =>
      cedis(amount).replaceFirst(RegExp('^GH₵\\s*'), '');
}

/// An amount at the end of a line. It stays on one line and never takes more
/// than half of a small screen, however large the letters are.
class _Amount extends StatelessWidget {
  const _Amount(this.amount, {required this.style});
  final String amount;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * 0.4,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(amount, style: style),
    ),
  );
}

/// A smaller sum: a tax, the cash given, the change.
class PaperSum extends StatelessWidget {
  const PaperSum({
    super.key,
    required this.words,
    required this.amount,
    required this.tone,
  });

  final String words;
  final String? amount;
  final AzPaperTone tone;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(words, style: AzText.body.copyWith(color: tone.soft)),
          ),
          const SizedBox(width: 10),
          _Amount(
            cedis(amount),
            style: AzText.body.copyWith(
              color: tone.ink,
              fontFeatures: AzText.tabular,
            ),
          ),
        ],
      ),
    ),
  );
}

class PaperTotal extends StatelessWidget {
  const PaperTotal({
    super.key,
    required this.words,
    required this.amount,
    required this.tone,
    this.live = false,
    this.gone = false,
    this.said,
  });

  final String words;
  final String? amount;
  final AzPaperTone tone;

  /// Read out again when it changes.
  final bool live;

  /// No longer what was paid.
  final bool gone;
  final String? said;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: live,
    label: '$words ${cedis(amount)}${said == null ? '' : ', $said'}',
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 12),
                child: Text(
                  words,
                  style: AzText.body.copyWith(color: tone.ink),
                ),
              ),
              FittedBox(
                child: Text(
                  cedis(amount),
                  key: const ValueKey('till-total'),
                  style: AzText.money(tone.ink, size: 30, height: 1.15)
                      .copyWith(
                        decoration: gone ? TextDecoration.lineThrough : null,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(height: 3, color: tone.ink),
        ],
      ),
    ),
  );
}

/// A line as it comes out of the till.
class _Fed extends StatefulWidget {
  const _Fed({
    super.key,
    required this.fresh,
    required this.tier,
    required this.light,
    required this.child,
  });

  final bool fresh;
  final AzTier tier;
  final Color light;
  final Widget child;

  @override
  State<_Fed> createState() => _FedState();
}

class _FedState extends State<_Fed> with SingleTickerProviderStateMixin {
  AnimationController? _in;

  @override
  void initState() {
    super.initState();
    if (widget.fresh && widget.tier != AzTier.still) {
      _in = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1000),
      )..forward();
    }
  }

  @override
  void dispose() {
    _in?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = _in;
    if (run == null) return widget.child;
    final feeds = widget.tier == AzTier.full;
    return AnimatedBuilder(
      animation: run,
      child: widget.child,
      builder: (_, child) {
        final t = run.value;
        final down = feeds
            ? Curves.easeOutCubic.transform((t / 0.4).clamp(0, 1))
            : 1.0;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: widget.light.withValues(alpha: 0.16 * (1 - t)),
          ),
          child: Opacity(
            opacity: down,
            child: Transform.translate(
              offset: Offset(0, -16 * (1 - down)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
