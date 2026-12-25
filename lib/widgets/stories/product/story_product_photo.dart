// =============================================================================
// AZAMAN — A PRODUCT ON A STORY
//
// It stands there like any photo a friend would post: the picture itself, with
// nothing around it. When little is lost by it the picture fills the screen;
// otherwise it is whole, its edges softened into a dark, blurred copy of
// itself. No price and no button: tapping the picture opens them
// (story_product_sheet.dart).
//
//   StoryProductPhoto  the picture over its ground
//   StoryProductTap    where a tap means the product
//   StoryTapDot        the small dot that shows it can be tapped
//
// Where a tap means what: the middle half of the picture is the product. The
// quarter at each side, and the ground above and below a wide picture, go
// back and forward as on every other story. Holding, pulling down and swiping
// to the next person work everywhere, on the product too.
//
// Full blurs the ground. Lite and Still enlarge a very small copy instead,
// which costs next to nothing.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/stories/viewer/story_chrome_region.dart';

/// A picture fills the screen when at least this much of it stays in view.
const double kStoryFillKeeps = 0.75;

/// Where a picture of [aspect] (width over height) stands in [box]. All of it
/// while the shape is not known.
Rect storyPictureRect(Size box, double? aspect) {
  final whole = Offset.zero & box;
  if (aspect == null || aspect <= 0 || box.isEmpty) return whole;
  final frame = box.width / box.height;
  if (math.min(aspect / frame, frame / aspect) >= kStoryFillKeeps) return whole;
  final size = aspect > frame
      ? Size(box.width, box.width / aspect)
      : Size(box.height * aspect, box.height);
  return Alignment.center.inscribe(size, whole);
}

class StoryProductPhoto extends StatefulWidget {
  const StoryProductPhoto({
    super.key,
    required this.image,
    this.original,
    this.kind = StoryShopItemKind.product,
    this.tier = AzTier.still,
    this.over,
  });

  /// Null when the product has no picture.
  final ImageProvider? image;

  /// Tried when [image], a smaller copy, cannot be fetched.
  final ImageProvider? original;
  final StoryShopItemKind kind;
  final AzTier tier;

  /// Drawn over the picture, told its shape once that is known.
  final Widget Function(double? aspect)? over;

  @override
  State<StoryProductPhoto> createState() => _StoryProductPhotoState();
}

class _StoryProductPhotoState extends State<StoryProductPhoto> {
  ImageProvider? _image;
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      final aspect = info.image.width / info.image.height;
      info.dispose();
      if (mounted) setState(() => _aspect = aspect);
    },
    onError: (_, _) {
      if (!mounted) return;
      final original = widget.original;
      setState(() {
        _image = _image == original ? null : original;
        _listen();
      });
    },
  );
  double? _aspect;

  @override
  void initState() {
    super.initState();
    _image = widget.image;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(StoryProductPhoto old) {
    super.didUpdateWidget(old);
    if (old.image == widget.image) return;
    _image = widget.image;
    _aspect = null;
    _listen();
  }

  void _listen() {
    final stream = _image?.resolve(createLocalImageConfiguration(context));
    if (stream != null && stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream?..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        final rect = storyPictureRect(box, _aspect);
        final fills = rect.size == box;
        return Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF1C1C1E)),
            if (image == null)
              Center(
                child: Icon(
                  switch (widget.kind) {
                    StoryShopItemKind.product => HugeIconsStroke.shoppingBag01,
                    StoryShopItemKind.room => HugeIconsStroke.bed,
                    StoryShopItemKind.trip => HugeIconsStroke.bus01,
                  },
                  key: const ValueKey('story-product-no-picture'),
                  size: 64,
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              )
            else ...[
              if (_aspect != null && !fills)
                RepaintBoundary(child: _ground(image)),
              if (_aspect != null)
                Positioned.fromRect(
                  key: ValueKey('story-product-${fills ? 'fills' : 'whole'}'),
                  rect: rect,
                  child: fills ? _picture(image) : _soft(rect, box, image),
                ),
            ],
            ?widget.over?.call(image == null ? null : _aspect),
          ],
        );
      },
    );
  }

  Widget _picture(ImageProvider image) => Image(
    image: image,
    fit: BoxFit.cover,
    gaplessPlayback: true,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  /// The two edges that meet the ground fade into it.
  Widget _soft(Rect rect, Size box, ImageProvider image) {
    final wide = rect.height < box.height;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: wide ? Alignment.topCenter : Alignment.centerLeft,
        end: wide ? Alignment.bottomCenter : Alignment.centerRight,
        colors: const [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: const [0, 0.07, 0.93, 1],
      ).createShader(bounds),
      child: _picture(image),
    );
  }

  Widget _ground(ImageProvider image) {
    Widget ground = Image(
      image: ResizeImage(
        image is ResizeImage ? image.imageProvider : image,
        width: 24,
      ),
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (widget.tier == AzTier.full) {
      ground = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: 22,
          sigmaY: 22,
          tileMode: TileMode.clamp,
        ),
        child: ground,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(child: Transform.scale(scale: 1.15, child: ground)),
        ColoredBox(color: Colors.black.withValues(alpha: 0.38)),
      ],
    );
  }
}

/// The part of the picture that is the product, and what a screen reader says
/// of it. The viewer's gesture arbiter gives it the tap and keeps the rest.
class StoryProductTap extends StatelessWidget {
  const StoryProductTap({
    super.key,
    required this.aspect,
    required this.label,
    required this.onTap,
    this.top = 0,
    this.bottom = 0,
    this.onNext,
    this.onBefore,
    this.mark,
  });

  final double? aspect;
  final String label;
  final VoidCallback onTap;

  /// Kept free for the header above and the words below.
  final double top;
  final double bottom;

  /// To the other products, for somebody who cannot tap beside the picture.
  final VoidCallback? onNext;
  final VoidCallback? onBefore;

  /// Drawn on the product, such as [StoryTapDot].
  final Widget? mark;

  /// No smaller than a thumb can find, however flat the picture is.
  static const double _least = 120;

  static Rect area(
    Size box,
    double? aspect, {
    double top = 0,
    double bottom = 0,
  }) {
    final picture = storyPictureRect(box, aspect);
    var from = math.max(picture.top, top);
    var to = math.min(picture.bottom, box.height - bottom);
    if (to - from < _least) {
      final middle = (from + to) / 2;
      from = middle - _least / 2;
      to = middle + _least / 2;
    }
    return Rect.fromLTRB(box.width * 0.25, from, box.width * 0.75, to);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final where = area(constraints.biggest, aspect, top: top, bottom: bottom);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: where,
            child: Semantics(
              container: true,
              button: true,
              label: label,
              hint: 'Opens the price and choices',
              onTap: onTap,
              customSemanticsActions: {
                if (onNext != null)
                  const CustomSemanticsAction(label: 'Next product'): onNext!,
                if (onBefore != null)
                  const CustomSemanticsAction(label: 'Product before'):
                      onBefore!,
              },
              child: StoryProductRegion(
                key: const ValueKey('story-product'),
                onTap: onTap,
              ),
            ),
          ),
          if (mark != null)
            Positioned(
              left: 0,
              right: 0,
              top: where.top + where.height * 0.72,
              child: IgnorePointer(child: Center(child: mark)),
            ),
        ],
      );
    },
  );
}

/// A small dot on the product: it can be tapped. It comes once each time the
/// stories are opened. Full, its ring opens once; Lite, it fades in and out;
/// Still, it is there and nothing moves.
class StoryTapDot extends StatefulWidget {
  const StoryTapDot({super.key, required this.tier});

  final AzTier tier;

  @override
  State<StoryTapDot> createState() => _StoryTapDotState();
}

class _StoryTapDotState extends State<StoryTapDot>
    with SingleTickerProviderStateMixin {
  AnimationController? _once;

  @override
  void initState() {
    super.initState();
    if (widget.tier == AzTier.still) return;
    _once = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..forward();
  }

  @override
  void dispose() {
    _once?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      key: const ValueKey('story-tap-dot'),
      child: SizedBox.square(
        dimension: 64,
        child: CustomPaint(
          painter: _DotPainter(_once, opens: widget.tier == AzTier.full),
        ),
      ),
    ),
  );
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.time, {required this.opens}) : super(repaint: time);

  final Animation<double>? time;
  final bool opens;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time?.value ?? 0.5;
    // In over the first eighth, out over the last quarter.
    final seen = (t / 0.12).clamp(0.0, 1.0) * ((1 - t) / 0.25).clamp(0.0, 1.0);
    if (seen == 0) return;
    final centre = size.center(Offset.zero);
    final ring = opens
        ? Curves.easeOut.transform(((t - 0.15) / 0.4).clamp(0.0, 1.0))
        : 0.0;
    canvas
      ..drawCircle(
        centre,
        11 + 17 * ring,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.38 * seen * (1 - ring)),
      )
      ..drawCircle(
        centre.translate(0, 1),
        6,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.35 * seen)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      )
      ..drawCircle(
        centre,
        5,
        Paint()..color = Colors.white.withValues(alpha: seen),
      );
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.time != time;
}
