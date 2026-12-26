// =============================================================================
// THE BANNER OF SHOP AND EAT
//
// One real thing for sale in the middle, one leaning away on each side. The
// picture, the name and the price belong to that thing, and tapping it opens
// it, ready to buy. It turns round and round.
//
// Full turns by itself every few seconds until a finger touches it. Lite and
// Still turn only by hand, and Still does not lean while it moves.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'package:azaman/marketplace/browse/browse_card.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// The room the banner takes, and what folds away when the page is scrolled.
/// The drawn banner of the places side is as tall, so changing sides changes
/// what is in it and never the page around it.
const double kTiltedCarouselHeight = 188;

class TiltedCarousel extends StatefulWidget {
  const TiltedCarousel({
    super.key,
    required this.cards,
    required this.tier,
    required this.buyWord,
    required this.onOpen,
    this.turns = true,
    this.saysShop = false,
  }) : assert(cards.length >= 3);

  /// The first one starts in the middle.
  final List<BrowseCard> cards;
  final AzTier tier;

  /// "Order" for food, "Buy" for things.
  final String buyWord;
  final ValueChanged<BrowseCard> onOpen;

  /// Turns by itself in Full. Between the pictures of the feed it stands
  /// still: there the person is reading something else.
  final bool turns;

  /// Whose it is, under the name, where several shops share one banner.
  final bool saysShop;

  @override
  State<TiltedCarousel> createState() => _TiltedCarouselState();
}

class _TiltedCarouselState extends State<TiltedCarousel>
    with SingleTickerProviderStateMixin {
  /// Which card is in the middle. It keeps counting past the last one, so the
  /// row has no end in either direction.
  late final AnimationController _at = AnimationController.unbounded(
    vsync: this,
  );
  Timer? _turn;
  bool _touched = false;

  static const double _cardWidth = 140;
  static const double _cardHeight = 170;
  static const double _step = 114;
  static const double _lean = 9 * math.pi / 180;

  int get _count => widget.cards.length;
  bool get _still => widget.tier == AzTier.still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _plan();
  }

  @override
  void didUpdateWidget(TiltedCarousel old) {
    super.didUpdateWidget(old);
    if (old.cards.first.id != widget.cards.first.id) _at.value = 0;
    if (old.tier != widget.tier) _plan();
  }

  void _plan() {
    _turn?.cancel();
    if (_touched ||
        !widget.turns ||
        widget.tier != AzTier.full ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    _turn = Timer.periodic(const Duration(seconds: 5), (_) => _go(1));
  }

  void _go(int by) => _settle((_at.value.round() + by).toDouble());

  /// [speed], in cards per second, is what a finger left behind; without it the
  /// row turns by itself.
  void _settle(double to, [double? speed]) {
    if (_still) {
      _at.value = to;
    } else if (speed != null) {
      _at.release(to, velocity: speed, response: .44, point: 1 / _step);
    } else {
      _at.animateTo(
        to,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _byHand() {
    _touched = true;
    _turn?.cancel();
    _at.stop();
  }

  void _end(DragEndDetails d) {
    final v = -(d.primaryVelocity ?? 0) / _step;
    // A flick carries one card on, never past it.
    final to = v.abs() > 2
        ? (v > 0 ? _at.value.floor() + 1 : _at.value.ceil() - 1)
        : _at.value.round();
    if (to != _at.value.round() || v.abs() > 2) AzamanHaptics.selection();
    _settle(to.toDouble(), v);
  }

  @override
  void dispose() {
    _turn?.cancel();
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('tilted-carousel'),
    height: kTiltedCarouselHeight,
    width: double.infinity,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragDown: (_) => _byHand(),
      onHorizontalDragUpdate: (d) =>
          _at.value = _at.value - (d.primaryDelta ?? 0) / _step,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: () => _settle(_at.value.roundToDouble(), 0),
      child: AnimatedBuilder(
        animation: _at,
        builder: (context, _) {
          final middle = _at.value.round();
          // With three cards the one furthest away is both left and right of
          // the middle; two either side are drawn so neither edge is empty.
          final places = [for (var i = middle - 2; i <= middle + 2; i++) i]
            ..sort(
              (a, b) => (b - _at.value).abs().compareTo((a - _at.value).abs()),
            );
          return Stack(
            alignment: Alignment.center,
            children: [for (final i in places) _place(i, middle)],
          );
        },
      ),
    ),
  );

  Widget _place(int i, int middle) {
    final away = i - _at.value;
    final far = away.abs();
    final card = widget.cards[i % _count];
    final centred = i == middle;
    // Past one step a card slips behind its neighbour and is gone by two.
    final opacity = (2 - far).clamp(0.0, 1.0);
    if (opacity == 0) return SizedBox.shrink(key: ValueKey('place-$i'));
    final near = math.min(far, 1.0);
    return Transform(
      key: ValueKey('place-$i'),
      alignment: Alignment.bottomCenter,
      transform: Matrix4.identity()
        ..translateByDouble(away.clamp(-1.35, 1.35) * _step, -4 * near, 0, 1)
        ..rotateZ(away.clamp(-1.0, 1.0) * _lean)
        ..scaleByDouble(1 - .15 * near, 1 - .15 * near, 1, 1),
      child: Opacity(
        opacity: opacity,
        child: _Photo(
          card: card,
          width: _cardWidth,
          height: _cardHeight,
          words: (1 - far * 2).clamp(0.0, 1.0),
          buyWord: widget.buyWord,
          saysShop: widget.saysShop,
          centred: centred,
          onTap: () {
            if (centred) {
              widget.onOpen(card);
            } else {
              _byHand();
              _settle(i.toDouble());
            }
          },
          onNext: () => _go(1),
          onBack: () => _go(-1),
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({
    required this.card,
    required this.width,
    required this.height,
    required this.words,
    required this.buyWord,
    required this.saysShop,
    required this.centred,
    required this.onTap,
    required this.onNext,
    required this.onBack,
  });

  final BrowseCard card;
  final double width;
  final double height;

  /// How much of the name, price and button shows: only the middle one has
  /// them.
  final double words;
  final String buyWord;
  final bool saysShop;
  final bool centred;
  final VoidCallback onTap;
  final VoidCallback onNext;
  final VoidCallback onBack;

  bool get _bought => card.reason == 'BOUGHT_MOST';

  String? get _mark => card.isTesting
      ? 'Testing'
      : (_bought && !saysShop ? 'Bought most' : null);

  @override
  Widget build(BuildContext context) {
    final price = AzMoney.ghsExact(card.amount);
    final ground = card.picture?.color ?? const Color(0xff8a8f98);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      hidden: !centred,
      label: [
        card.name,
        ?price,
        'from ${card.businessName}',
        if (_bought) 'bought most',
        if (card.isTesting) kTestingBusinessLabel,
      ].join(', '),
      onTapHint: buyWord,
      onTap: onTap,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Next'): onNext,
        const CustomSemanticsAction(label: 'Previous'): onBack,
      },
      child: GestureDetector(
        key: centred ? ValueKey('carousel-${card.id}') : null,
        onTap: onTap,
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [
              BoxShadow(
                color: Color(0x38000000),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: ground),
                AzamanNetworkImage(
                  imageUrl: card.picture?.url,
                  width: width,
                  height: height,
                  placeholder: (_, _) => ColoredBox(color: ground),
                  errorWidget: (_, _, _) => ColoredBox(color: ground),
                ),
                if (words > 0) Opacity(opacity: words, child: _words(price)),
                if (words > 0 && _mark != null)
                  Positioned(
                    left: 7,
                    top: 7,
                    child: Opacity(opacity: words, child: _Mark(_mark!)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(String? price) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [.22, .55, 1],
        colors: [Color(0x00000000), Color(0x99000000), Color(0xd9000000)],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 8, 8),
      // The card is a picture of fixed size: its words may grow a little and
      // are read out in full.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              card.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.title.copyWith(
                color: Colors.white,
                fontSize: 15.5,
                height: 1.12,
              ),
            ),
            if (saysShop)
              Text(
                card.businessName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.bodyS.copyWith(
                  color: const Color(0xe6ffffff),
                  fontSize: 11.5,
                  height: 1.3,
                ),
              ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      price ?? '',
                      style: AzText.money(
                        Colors.white,
                        size: 14,
                      ).copyWith(letterSpacing: -.2),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    buyWord,
                    style: AzText.label.copyWith(
                      color: const Color(0xff17181c),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Why this one is at the top of the page, or that it is only for trying.
class _Mark extends StatelessWidget {
  const _Mark(this.words);
  final String words;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Text(
        words,
        style: AzText.label.copyWith(
          color: const Color(0xff17181c),
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
