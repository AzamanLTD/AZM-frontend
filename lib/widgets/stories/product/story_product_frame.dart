// =============================================================================
// AZAMAN — A PRODUCT ON A STORY
//
// A product is not a photo with a button on it. It hangs on the story as a
// shop's own swing tag: a squircle card on a cord, the shop's colour above and
// below, the picture on the paper tone between them, and the name and the cedi
// price large enough to read at arm's length. An ordinary story has none of
// this, so the two cannot be mistaken for each other.
//
//   upper tone   the paper behind the picture: white in light mode, near black
//                in dark mode
//   lower tone   the shop's own colour (its vertical's when it has none), with
//                whichever of black and white reads better on it
//
// Several pictures of one product are swiped inside the card, which keeps the
// swipe to itself (StoryProductRegion). With several products, the small
// pictures under the card choose between them. A tap anywhere on the card opens
// the choices (story_product_sheet.dart).
//
// Arriving: Full, the tag swings once and settles. Lite, it fades in. Still
// (and reduced motion), it is simply there.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/merchant_identity.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/viewer/story_chrome_region.dart';

/// The colours of one shop's products on a story.
@immutable
class StoryProductTones {
  const StoryProductTones._({
    required this.ground,
    required this.paper,
    required this.paperInk,
    required this.shop,
    required this.shopInk,
  });

  /// [accent] is the shop's own colour; without one its vertical's is used.
  factory StoryProductTones.of({
    Color? accent,
    String? vertical,
    required bool dark,
  }) {
    final paper = dark ? const Color(0xFF141414) : Colors.white;
    var shop =
        accent ??
        PortholeVertical.values
            .where((v) => v.wire != null && v.wire == vertical)
            .firstOrNull
            ?.color ??
        const Color(0xFF4A4A4F);
    // A white shop on white paper, or a black one on black, keeps two tones.
    if (_contrast(shop, paper) < 1.3) {
      shop = Color.lerp(shop, dark ? Colors.white : Colors.black, 0.16)!;
    }
    return StoryProductTones._(
      // The story's own header is white on this in both modes.
      ground: Color.lerp(shop, Colors.black, 0.62)!,
      paper: paper,
      paperInk: dark ? Colors.white : Colors.black,
      shop: shop,
      shopInk: merchantInk(shop),
    );
  }

  final Color ground;
  final Color paper;
  final Color paperInk;
  final Color shop;
  final Color shopInk;

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
    return x > y ? x / y : y / x;
  }
}

/// "One left", "3 left", or null when the server does not say.
String? storyStockWords(StoryShopItem item) => switch (item.stockLeft) {
  null => null,
  1 => 'One left',
  final left => '$left left',
};

/// The price as it is read, with what follows it for a room or a trip.
String storyPriceWords(StoryShopItem item) {
  final price = ghsOrDash(item.priceGhs);
  return switch (item.kind) {
    StoryShopItemKind.room when item.priceGhs != null => '$price a night',
    StoryShopItemKind.trip when item.priceGhs != null => 'from $price',
    _ => price,
  };
}

class StoryProductFrame extends StatefulWidget {
  const StoryProductFrame({
    super.key,
    required this.brand,
    required this.items,
    required this.chosen,
    required this.dark,
    this.notice,
    this.firstPicture,
    this.photo,
    this.tier = AzTier.still,
    this.onOpen,
    this.onChoose,
    this.onSwiping,
  });

  final StoryShopBrand brand;

  /// Everything the story sells, one to five.
  final List<StoryShopItem> items;
  final StoryShopItem chosen;
  final bool dark;

  /// Why the chosen one cannot be had now, or null when it can.
  final String? notice;

  /// The picture the shop chose for the story, when it shows [chosen]. It leads
  /// the product's own.
  final String? firstPicture;

  /// A photo still on this phone, leading the product's own (the composer).
  final Widget? photo;
  final AzTier tier;

  /// Opens the choices. Null where the frame only shows (the composer).
  final VoidCallback? onOpen;
  final ValueChanged<StoryShopItem>? onChoose;

  /// True while a finger is moving between pictures.
  final ValueChanged<bool>? onSwiping;

  @override
  State<StoryProductFrame> createState() => _StoryProductFrameState();
}

class _StoryProductFrameState extends State<StoryProductFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrive = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.tier == AzTier.full ? 1100 : 220),
    value: widget.tier == AzTier.still ? 1 : 0,
  );
  PageController _pages = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    if (widget.tier != AzTier.still) _arrive.forward();
  }

  @override
  void didUpdateWidget(StoryProductFrame old) {
    super.didUpdateWidget(old);
    if (widget.tier == AzTier.still) _arrive.value = 1;
    if (old.chosen.id != widget.chosen.id) {
      _pages.dispose();
      _pages = PageController();
      _page = 0;
    }
  }

  @override
  void dispose() {
    _arrive.dispose();
    _pages.dispose();
    super.dispose();
  }

  static const _photo = '';

  List<String> get _pictures {
    final first = widget.firstPicture ?? '';
    return [
      if (widget.photo != null) _photo,
      if (first.isNotEmpty) first,
      for (final url in widget.chosen.pictures)
        if (url != first) url,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tones = StoryProductTones.of(
      accent: widget.brand.accent,
      vertical: widget.brand.vertical,
      dark: widget.dark,
    );
    return Column(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420, maxHeight: 640),
              child: AnimatedBuilder(
                animation: _arrive,
                child: _tag(tones),
                builder: (context, child) {
                  final t = _arrive.value;
                  if (widget.tier == AzTier.full && t < 1) {
                    // One damped swing about the cord.
                    final angle =
                        0.055 * math.exp(-4 * t) * math.cos(t * math.pi * 3.5);
                    return Transform.rotate(
                      alignment: Alignment.topCenter,
                      angle: angle * (1 - t),
                      child: child,
                    );
                  }
                  return t < 1 ? Opacity(opacity: t, child: child) : child!;
                },
              ),
            ),
          ),
        ),
        if (widget.items.length > 1) _others(),
      ],
    );
  }

  static const double _cord = 26;
  static const double _head = 34;

  Widget _tag(StoryProductTones tones) {
    final item = widget.chosen;
    final swipes = _pictures.length > 1;
    return StoryProductRegion(
      swipes: swipes,
      child: Semantics(
        container: true,
        onTap: widget.onOpen,
        button: widget.onOpen != null,
        label: [
          item.name,
          storyPriceWords(item),
          if (item.wasGhs != null) 'was ${ghsOrDash(item.wasGhs)}',
          ?widget.notice ?? storyStockWords(item),
          'from ${widget.brand.name}',
        ].join(', '),
        hint: widget.onOpen == null ? null : 'Opens the choices',
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('story-product'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          child: CustomPaint(
            painter: _TagPainter(cord: _cord, color: tones.shop),
            child: Padding(
              padding: const EdgeInsets.only(top: _cord),
              child: ClipPath(
                clipper: const _TagClipper(),
                child: ColoredBox(
                  color: tones.shop,
                  child: Column(
                    children: [
                      const SizedBox(height: _head),
                      Expanded(child: _well(tones)),
                      _panel(tones),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _well(StoryProductTones tones) {
    final item = widget.chosen;
    final pictures = _pictures;
    final gone = widget.notice != null;
    final words = widget.notice ?? storyStockWords(item);
    return ColoredBox(
      color: tones.paper,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: ClipPath(
          clipper: ShapeBorderClipper(
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(40),
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: gone ? 0.45 : 1,
                child: pictures.isEmpty
                    ? _noPicture(tones)
                    : NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (n is ScrollStartNotification) {
                            widget.onSwiping?.call(true);
                          } else if (n is ScrollEndNotification) {
                            widget.onSwiping?.call(false);
                          }
                          return true;
                        },
                        child: PageView.builder(
                          key: ValueKey('story-product-pictures-${item.id}'),
                          controller: _pages,
                          physics: pictures.length > 1
                              ? null
                              : const NeverScrollableScrollPhysics(),
                          itemCount: pictures.length,
                          onPageChanged: (i) => setState(() => _page = i),
                          itemBuilder: (_, i) => pictures[i] == _photo
                              ? widget.photo!
                              : AzamanNetworkImage(
                                  imageUrl: pictures[i],
                                  errorWidget: (_, __, ___) =>
                                      _noPicture(tones),
                                ),
                        ),
                      ),
              ),
              if (words != null)
                Positioned(
                  left: 12,
                  top: 12,
                  right: 12,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: _Pill(
                      text: words,
                      fill: tones.paperInk,
                      ink: tones.paper,
                    ),
                  ),
                ),
              if (pictures.length > 1)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: Center(child: _dots(pictures.length)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noPicture(StoryProductTones tones) => ColoredBox(
    color: Color.alphaBlend(tones.shop.withValues(alpha: 0.14), tones.paper),
    child: Center(
      child: Icon(
        switch (widget.chosen.kind) {
          StoryShopItemKind.product => HugeIconsStroke.shoppingBag01,
          StoryShopItemKind.room => HugeIconsStroke.bed,
          StoryShopItemKind.trip => HugeIconsStroke.bus01,
        },
        size: 56,
        color: tones.paperInk.withValues(alpha: 0.55),
      ),
    ),
  );

  Widget _dots(int count) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Container(
              width: i == _page ? 16 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: i == _page ? 1 : 0.5),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _panel(StoryProductTones tones) {
    final item = widget.chosen;
    final ink = tones.shopInk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.titleL.copyWith(color: ink),
                ),
                const SizedBox(height: 2),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  children: [
                    // One line at any text size: a price is never broken.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        storyPriceWords(item),
                        maxLines: 1,
                        style: AzText.titleXl.copyWith(
                          color: ink,
                          fontSize: item.kind == StoryShopItemKind.product
                              ? 28
                              : 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (item.wasGhs != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          ghsOrDash(item.wasGhs),
                          style: AzText.bodyL.copyWith(
                            color: ink,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: ink,
                            decorationThickness: 2,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChatAvatar(
                      imageUrl: widget.brand.logoUrl,
                      name: widget.brand.name,
                      size: 22,
                      fallbackFill: ink,
                      fallbackInk: tones.shop,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.brand.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.body.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.onOpen != null) ...[
            const SizedBox(width: AzSpace.md),
            // Part of the card's one tap, not a second button.
            DecoratedBox(
              decoration: ShapeDecoration(
                color: ink,
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
              child: SizedBox.square(
                dimension: 52,
                child: Icon(
                  HugeIconsStroke.shoppingBag01,
                  color: tones.shop,
                  size: 24,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The other things this story sells.
  Widget _others() => StoryChromeRegion(
    child: SizedBox(
      height: 68,
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in widget.items)
                Semantics(
                  button: true,
                  selected: item.id == widget.chosen.id,
                  label: '${item.name}, ${storyPriceWords(item)}',
                  onTap: () => widget.onChoose?.call(item),
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: ValueKey('story-product-${item.id}'),
                    onTap: () => widget.onChoose?.call(item),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.all(3),
                      decoration: ShapeDecoration(
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                          side: BorderSide(
                            width: 2,
                            color: item.id == widget.chosen.id
                                ? Colors.white
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Opacity(
                        opacity: item.id == widget.chosen.id ? 1 : 0.7,
                        child: ChatAvatar(
                          imageUrl: item.imageUrl,
                          name: item.name,
                          size: 46,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Says in the story row that a story has something for sale: the bag, on the
/// shop's own colour.
class StorySellingMark extends StatelessWidget {
  const StorySellingMark({super.key, required this.tones, this.size = 22});

  final StoryProductTones tones;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      key: const ValueKey('story-selling-mark'),
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: tones.shop,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.6),
          side: BorderSide(color: tones.paper, width: 1.5),
        ),
      ),
      child: Icon(
        HugeIconsStroke.shoppingBag01,
        size: size * 0.58,
        color: tones.shopInk,
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.fill, required this.ink});

  final String text;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AzText.body.copyWith(color: ink, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// The tag: a squircle with the hole its cord goes through.
Path _tagPath(Size size) => Path.combine(
  PathOperation.difference,
  ContinuousRectangleBorder(
    borderRadius: BorderRadius.circular(64),
  ).getOuterPath(Offset.zero & size),
  Path()
    ..addOval(Rect.fromCircle(center: Offset(size.width / 2, 17), radius: 7)),
);

class _TagClipper extends CustomClipper<Path> {
  const _TagClipper();
  @override
  Path getClip(Size size) => _tagPath(size);
  @override
  bool shouldReclip(_TagClipper old) => false;
}

/// The contact shadow under the tag, and the cord it hangs from.
class _TagPainter extends CustomPainter {
  const _TagPainter({required this.cord, required this.color});

  final double cord;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawShadow(
      _tagPath(Size(size.width, size.height - cord)).shift(Offset(0, cord)),
      Colors.black,
      10,
      false,
    );
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final x = size.width / 2;
    // Both strands go through the hole and up to one knot.
    canvas
      ..drawLine(Offset(x, 3), Offset(x - 4, cord + 16), line)
      ..drawLine(Offset(x, 3), Offset(x + 4, cord + 16), line)
      ..drawCircle(Offset(x, 3), 3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_TagPainter old) => old.color != color;
}
