// =============================================================================
// What a highlight looks like: a rounded square with its first picture and its
// name. The same tile stands on my profile, on a friend's, and on the page of
// all of them; tapping it plays what it keeps in the story viewer.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/services/story_actions.dart' show StoryActionFailure;
import 'package:azaman/services/story_highlights.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/stories/viewer/story_media_controller.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

/// Whose highlights they are, as the viewer names them.
typedef HighlightOwner = ({int id, String name, String? avatarUrl});

class HighlightCover extends StatelessWidget {
  const HighlightCover({
    super.key,
    required this.size,
    required this.fill,
    required this.ink,
    this.url,
    this.icon = HugeIconsStroke.image02,
    this.edge,
  });

  final double size;
  final String? url;

  /// Behind the picture, and all there is when there is none.
  final Color fill;
  final Color ink;
  final IconData icon;

  /// A line around it.
  final Color? edge;

  @override
  Widget build(BuildContext context) {
    final url = this.url ?? '';
    // A video has no still of its own to show here.
    final film =
        url.isNotEmpty &&
        StoryMediaKindSniffer.sniff(url) == StoryMediaKind.video;
    final blank = Center(
      child: Icon(
        film ? HugeIconsStroke.playCircle : icon,
        color: ink,
        size: size * 0.36,
      ),
    );
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: fill, shape: azSquircle(size)),
      foregroundDecoration: edge == null
          ? null
          : ShapeDecoration(
              shape: azSquircle(
                size,
                border: BorderSide(color: edge!, width: 2.5),
              ),
            ),
      child: url.isEmpty || film
          ? blank
          : AzamanNetworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: (_, _) => const SizedBox.shrink(),
              errorWidget: (_, _, _) => blank,
            ),
    );
  }
}

/// The cover with its name under it.
class HighlightTile extends StatelessWidget {
  const HighlightTile({
    super.key,
    required this.label,
    required this.cover,
    required this.ink,
    required this.onTap,
    this.width = 76,
    this.busy = false,
  });

  final String label;
  final HighlightCover cover;
  final Color ink;
  final VoidCallback onTap;
  final double width;

  /// It is being opened.
  final bool busy;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: busy ? '$label, opening' : label,
    excludeSemantics: true,
    onTap: onTap,
    child: ScaleTap(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                cover,
                if (busy) ...[
                  Container(
                    width: cover.size,
                    height: cover.size,
                    decoration: ShapeDecoration(
                      color: Colors.black45,
                      shape: azSquircle(cover.size),
                    ),
                  ),
                  const AzTurning(size: 22, color: Colors.white),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The tile of one highlight. A tap reads all it keeps, then plays it.
class OpeningHighlightTile extends ConsumerStatefulWidget {
  const OpeningHighlightTile({
    super.key,
    required this.highlight,
    required this.owner,
    required this.size,
    required this.fill,
    required this.ink,
    required this.softInk,
  });

  final StoryHighlight highlight;
  final HighlightOwner owner;
  final double size;
  final Color fill;
  final Color ink;
  final Color softInk;

  @override
  ConsumerState<OpeningHighlightTile> createState() =>
      _OpeningHighlightTileState();
}

class _OpeningHighlightTileState extends ConsumerState<OpeningHighlightTile> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    AzamanHaptics.nav();
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String text) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(azMessage(text));
    setState(() => _opening = true);
    try {
      final whole = await ref
          .read(storyHighlightsApiProvider)
          .open(widget.highlight.id);
      if (!mounted) return;
      if (whole.stories.isEmpty) {
        say('Nothing in it yet. Add a story from the story\'s own menu.');
        return;
      }
      final owner = widget.owner;
      setState(() => _opening = false);
      await StoryViewerScreen.open(
        context,
        heroTag: 'highlight-${whole.id}',
        groups: [
          StoryGroup(
            authorId: owner.id,
            authorUsername: owner.name,
            authorAvatarUrl: owner.avatarUrl,
            hasUnseen: false,
            isBoosted: false,
            stories: whole.stories,
          ),
        ],
      );
    } on StoryActionFailure catch (e) {
      if (mounted) say(e.message);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => HighlightTile(
    label: widget.highlight.title,
    ink: widget.ink,
    width: widget.size + 8,
    busy: _opening,
    onTap: _open,
    cover: HighlightCover(
      size: widget.size,
      url: widget.highlight.coverUrl,
      fill: widget.fill,
      ink: widget.softInk,
    ),
  );
}

/// A friend's highlights in a row, or nothing at all when they keep none, when
/// they are not for this reader, and until the server has said.
class FriendHighlights extends ConsumerWidget {
  const FriendHighlights({
    super.key,
    required this.owner,
    required this.fill,
    required this.ink,
    required this.softInk,
    this.padding = EdgeInsets.zero,
  });

  final HighlightOwner owner;
  final Color fill;
  final Color ink;
  final Color softInk;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(storyHighlightsProvider(owner.id)).valueOrNull;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      key: const ValueKey('friend-highlights'),
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, highlight) in list.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            OpeningHighlightTile(
              key: ValueKey('highlight-${highlight.id}'),
              highlight: highlight,
              owner: owner,
              size: 60,
              fill: fill,
              ink: ink,
              softInk: softInk,
            ),
          ],
        ],
      ),
    );
  }
}
