// =============================================================================
// What a shop is about to post, as people will see it: the very widgets the
// story viewer shows a product with, in a small screen. Several products follow
// each other within the story; the arrows go through them.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/product/story_product_now.dart';
import 'package:azaman/widgets/stories/product/story_product_box.dart';
import 'package:azaman/widgets/stories/viewer/story_progress_bar.dart';

class StoryProductPreview extends ConsumerStatefulWidget {
  const StoryProductPreview({
    super.key,
    required this.story,
    required this.words,
    this.photo,
  });

  /// The story as it would be read back, with what it sells.
  final StoryItem story;

  /// The shop's own words, as they are typed.
  final ValueNotifier<TextEditingValue> words;

  /// A photo still on this phone, leading in place of a product's picture.
  final ImageProvider? photo;

  @override
  ConsumerState<StoryProductPreview> createState() =>
      _StoryProductPreviewState();
}

class _StoryProductPreviewState extends ConsumerState<StoryProductPreview> {
  int _part = 0;

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final parts = story.parts;
    final part = _part.clamp(0, parts - 1);
    final now = StoryProductNow.at(story, part, null);
    final url = story.partPicture(part);
    final width = 236 * MediaQuery.devicePixelRatioOf(context);
    final picture = part == 0 && widget.photo != null
        ? widget.photo
        : url.isEmpty
        ? null
        : ref.watch(storyPictureProvider)(url, width);
    final colors = ref.watch(themeProvider).colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The arrows stand beside the picture of the screen, not on it.
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (parts > 1)
              _arrow(
                HugeIconsStroke.arrowLeft01,
                'Product before',
                part > 0 ? part - 1 : null,
              ),
            Flexible(
              child: SizedBox(
                width: 236,
                child: AspectRatio(
                  aspectRatio: 9 / 17,
                  child: ClipPath(
                    clipper: ShapeBorderClipper(
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(56),
                      ),
                    ),
                    // A picture of a screen: its words grow, but stay inside it.
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          StoryProductGround(image: picture),
                          Padding(
                            padding: const EdgeInsets.only(top: 48, bottom: 52),
                            child: Semantics(
                              image: true,
                              label: 'Your story: ${now.spoken}',
                              excludeSemantics: true,
                              child: StoryProductBox(
                                key: ValueKey('store-story-shown-$part'),
                                item: now.item,
                                image: picture,
                              ),
                            ),
                          ),
                          _header(now, part, parts),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                bottom: AzSpace.md,
                              ),
                              child: ValueListenableBuilder<TextEditingValue>(
                                valueListenable: widget.words,
                                builder: (context, value, _) {
                                  final words = value.text.trim();
                                  return words.isEmpty
                                      ? const SizedBox.shrink()
                                      : _caption(words);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (parts > 1)
              _arrow(
                HugeIconsStroke.arrowRight01,
                'Next product',
                part < parts - 1 ? part + 1 : null,
              ),
          ],
        ),
        const SizedBox(height: AzSpace.sm),
        Text(
          'Tapping the box opens the choices and Buy.',
          textAlign: TextAlign.center,
          style: AzText.bodyS.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }

  Widget _header(StoryProductNow now, int part, int parts) => Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StoryProgressBar(
            count: 1,
            index: 0,
            progress: const AlwaysStoppedAnimation(1),
            boosted: false,
            parts: (_) => parts,
            part: part,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                ChatAvatar(
                  imageUrl: now.brand.logoUrl,
                  name: now.brand.name,
                  size: 28,
                ),
                const SizedBox(width: AzSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        now.brand.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyS.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (now.lineUnder(now.brand.name) != null)
                        Text(
                          now.lineUnder(now.brand.name)!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.caption.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _caption(String words) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AzSpace.xl,
      AzSpace.sm,
      AzSpace.xl,
      AzSpace.md,
    ),
    child: Text(
      words,
      key: const ValueKey('store-story-shown-words'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AzText.body.copyWith(
        color: Colors.white,
        shadows: const [Shadow(blurRadius: 8, color: Colors.black54)],
      ),
    ),
  );

  /// Null [to]: there is nothing that way, and its place is kept.
  Widget _arrow(IconData icon, String says, int? to) => to == null
      ? const SizedBox(width: 48)
      : IconButton(
          tooltip: says,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(
            icon,
            size: 24,
            color: ref.watch(themeProvider).colors.textPrimary,
          ),
          onPressed: () => setState(() => _part = to),
        );
}
