// =============================================================================
// AZAMAN — A PRODUCT ON A STORY
//
// Stories hold many things, so a product must be known at first glance. It
// stands in one plain, square box on a calm ground, its name and price at the
// bottom of the box. A photo fills the screen; a product never does. Nothing
// else is on it: tapping the box opens the choices (story_product_sheet.dart).
//
//   StoryProductGround  one flat colour, taken from the picture
//   StoryProductBox     the picture or the video, and its words
//
// The whole box is the product. The ground around it goes back and forward as
// on every other story. Holding, pulling down and swiping to the next person
// work everywhere, on the box too.
// =============================================================================

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/widgets/stories/product/story_product_tones.dart';
import 'package:azaman/widgets/stories/viewer/story_chrome_region.dart';

/// The ground while the picture is not here, or has no colour of its own.
const Color kStoryPlainGround = Color(0xFF3A3D42);

/// One calm colour for the ground of a picture whose pixels are [rgba]. The
/// strong colours count for more than the greys, and it is always dark enough
/// for white words.
Color storyGroundOf(Uint8List rgba) {
  var r = 0.0, g = 0.0, b = 0.0, all = 0.0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final most = math.max(rgba[i], math.max(rgba[i + 1], rgba[i + 2]));
    final least = math.min(rgba[i], math.min(rgba[i + 1], rgba[i + 2]));
    final counts = 0.15 + (most == 0 ? 0 : (most - least) / most);
    r += rgba[i] * counts;
    g += rgba[i + 1] * counts;
    b += rgba[i + 2] * counts;
    all += counts;
  }
  if (all == 0) return kStoryPlainGround;
  final colour = HSLColor.fromColor(
    Color.fromARGB(255, r ~/ all, g ~/ all, b ~/ all),
  );
  return colour
      .withLightness(0.27)
      .withSaturation(math.min(colour.saturation, 0.36))
      .toColor();
}

/// The calm colour a product's box stands on.
class StoryProductGround extends StatefulWidget {
  const StoryProductGround({super.key, required this.image});

  final ImageProvider? image;

  @override
  State<StoryProductGround> createState() => _StoryProductGroundState();
}

class _StoryProductGroundState extends State<StoryProductGround> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) => _read(info),
    onError: (_, _) {}, // the plain ground stays
  );
  Color _colour = kStoryPlainGround;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(StoryProductGround old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _listen();
  }

  /// A few pixels are enough for a colour.
  void _listen() {
    final image = widget.image;
    final stream = image == null
        ? null
        : ResizeImage(
            image is ResizeImage ? image.imageProvider : image,
            width: 12,
            height: 12,
          ).resolve(createLocalImageConfiguration(context));
    if (stream != null && stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream?..addListener(_listener);
  }

  Future<void> _read(ImageInfo info) async {
    final of = widget.image;
    try {
      final pixels = await info.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (!mounted || pixels == null || of != widget.image) return;
      setState(() => _colour = storyGroundOf(pixels.buffer.asUint8List()));
    } catch (_) {
      // The plain ground stays.
    } finally {
      info.dispose();
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: AzMotion.duration(context, MotionTokens.standard),
    color: _colour,
  );
}

class StoryProductBox extends StatelessWidget {
  const StoryProductBox({
    super.key,
    required this.item,
    required this.image,
    this.original,
    this.media,
    this.label,
    this.onTap,
    this.onNext,
    this.onBefore,
  });

  final StoryShopItem item;

  /// Null when the product has no picture.
  final ImageProvider? image;

  /// Tried when [image], a smaller copy, cannot be fetched.
  final ImageProvider? original;

  /// Stands where the picture would, such as a video.
  final Widget? media;

  /// What a screen reader says of it.
  final String? label;

  /// Null when it cannot be opened: the box is then only looked at.
  final VoidCallback? onTap;

  /// To the other products, for somebody who cannot tap beside the box.
  final VoidCallback? onNext;
  final VoidCallback? onBefore;

  /// The part of the screen's width the box takes, and the most it takes on a
  /// wide one.
  static const double _share = 0.82;
  static const double _most = 380;

  static const Color _ink = Color(0xFF111113);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.min(constraints.maxWidth * _share, _most);
      return Center(
        child: SizedBox(
          width: width,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: Colors.white,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(width * 0.2),
              ),
              shadows: const [
                BoxShadow(
                  color: Color(0x47000000),
                  blurRadius: 36,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(width * 0.2),
                ),
              ),
              child: Stack(
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Square, and a little less on a short screen with
                      // large words.
                      Flexible(
                        child: SizedBox(
                          key: const ValueKey('story-product-picture'),
                          height: width,
                          child: media ?? _picture(image, original),
                        ),
                      ),
                      ExcludeSemantics(
                        excluding: onTap != null,
                        child: _words(),
                      ),
                    ],
                  ),
                  if (onTap != null) Positioned.fill(child: _tap(onTap!)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _words() => Padding(
    padding: const EdgeInsets.fromLTRB(
      AzSpace.xl,
      AzSpace.md,
      AzSpace.xl,
      AzSpace.lg,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AzText.title.copyWith(color: _ink),
        ),
        const SizedBox(height: 2),
        Text(
          storyPriceWords(item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AzText.bodyL.copyWith(color: _ink.withValues(alpha: 0.72)),
        ),
      ],
    ),
  );

  Widget _tap(VoidCallback onTap) => Semantics(
    container: true,
    button: true,
    label: label,
    hint: 'Opens the choices',
    onTap: onTap,
    customSemanticsActions: {
      if (onNext != null)
        const CustomSemanticsAction(label: 'Next product'): onNext!,
      if (onBefore != null)
        const CustomSemanticsAction(label: 'Product before'): onBefore!,
    },
    child: StoryProductRegion(
      key: const ValueKey('story-product'),
      onTap: onTap,
    ),
  );

  Widget _picture(ImageProvider? from, ImageProvider? otherwise) => from == null
      ? _noPicture()
      : Image(
          image: from,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => _picture(otherwise, null),
        );

  Widget _noPicture() => ColoredBox(
    key: const ValueKey('story-product-no-picture'),
    color: const Color(0xFFF1F2F4),
    child: Center(
      child: Icon(
        switch (item.kind) {
          StoryShopItemKind.product => HugeIconsStroke.shoppingBag01,
          StoryShopItemKind.room => HugeIconsStroke.bed,
          StoryShopItemKind.trip => HugeIconsStroke.bus01,
        },
        size: 64,
        color: _ink.withValues(alpha: 0.35),
      ),
    ),
  );
}
