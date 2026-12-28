/// Expanded story rail (Overhaul 04 §3.1).
///
/// Extracted from the inbox body so the hub and any other surface share one
/// rail. Layout constants are derived in [StoryRailMetrics], not sprinkled.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/widgets/stories/product/story_product_tones.dart';
import 'package:azaman/experience/motion/az_identity_morph.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/widgets/liquid/az_hold_dial.dart';
import 'package:azaman/widgets/story_ring.dart';
import 'package:azaman/widgets/stories/story_audience.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:hugeicons_pro/hugeicons.dart';

abstract final class StoryRailMetrics {
  static const double ring = 64;
  static const double card = 84;
  static const double pitch = card + 8;
  static const double portrait = 30;
  static const double labelGap = AzSpace.xs + 2;
  static const double label = 16;
  static const double verticalPad = AzSpace.md;

  /// Full rail height: ring + gap + one caption line + vertical padding.
  static const double height = ring + labelGap + label + verticalPad * 2; // 108
}

/// What the hold dial can do with a story's AUTHOR. Supplied by the screen
/// that knows the social graph (the inbox); without it, Profile and Message
/// are dimmed.
class StoryPersonActions {
  const StoryPersonActions({
    required this.canReach,
    required this.openProfile,
    required this.message,
  });

  /// True when the author is someone the user has a conversation with.
  final bool Function(StoryGroup group) canReach;
  final void Function(StoryGroup group) openProfile;
  final void Function(StoryGroup group) message;
}

/// The same author's stories, filtered to just the unviewed or just the
/// viewed ones (the hold dial's up and down). Null when there are none.
StoryGroup? storyGroupFiltered(StoryGroup g, {required bool seen}) {
  final stories = g.stories.where((s) => s.seen == seen).toList();
  if (stories.isEmpty) return null;
  return g.copyWith(hasUnseen: !seen, stories: stories);
}

/// What opens when the ring at [index] is tapped. A muted ring opens alone, and
/// watching the others never runs on into one that is muted.
({List<StoryGroup> groups, int index}) storyGroupsToOpen(
  List<StoryGroup> groups,
  int index,
) {
  final tapped = groups[index];
  if (tapped.muted == true) return (groups: [tapped], index: 0);
  final open = [
    for (final g in groups)
      if (g.muted != true) g,
  ];
  return (groups: open, index: open.indexOf(tapped));
}

/// What a screen reader calls a ring.
String _spokenRing(StoryGroup g) => [
  g.authorUsername,
  if (g.muted == true) ', muted,',
  if (g.selling != null)
    ', something for sale,'
  else if (g.stories.any((s) => s.forCloseFriends))
    ', for close friends,',
].join().replaceAll(',,', ',');

class StoryRailStrip extends ConsumerWidget {
  final void Function(List<StoryGroup> groups, int index) onOpenGroup;
  final VoidCallback onCreate;

  /// Profile and Message on the hold dial; optional.
  final StoryPersonActions? personActions;

  /// The row's horizontal controller, so the story morph can start each
  /// flight from where an avatar really is.
  final ScrollController? controller;

  const StoryRailStrip({
    super.key,
    required this.onOpenGroup,
    required this.onCreate,
    this.personActions,
    this.controller,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myAvatar = ref.watch(
      authProvider.select((a) => a.user?.profilePictureUrl),
    );
    // A failed feed shows only "My story" — same as the old body — and the
    // member's own stories that are still on their way.
    final groups = ref.watch(storyGroupsProvider);

    return SizedBox(
      height: StoryRailMetrics.height,
      child: ListView.separated(
        key: const ValueKey('inbox_story_rail_list'),
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AzSpace.xl,
          vertical: (StoryRailMetrics.height - StoryRailMetrics.card) / 2,
        ),
        itemCount: groups.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          if (i == 0) {
            return _RailItem(
              label: 'My story',

              onTap: onCreate,
              child: StoryPreviewCard(group: null, myAvatar: myAvatar),
            );
          }
          final g = groups[i - 1];
          final unseen = storyGroupFiltered(g, seen: false);
          final seen = storyGroupFiltered(g, seen: true);
          final reach = personActions != null && personActions!.canReach(g);
          return _RailItem(
            label: _spokenRing(g),
            status: g.unposted?.status,
            onTap: () {
              final open = storyGroupsToOpen(groups, i - 1);
              onOpenGroup(open.groups, open.index);
            },
            // Hold → lean → release: new up, seen down, profile left,
            // message right. Unavailable directions are dimmed.
            dial: {
              AzDialDirection.up: AzHoldDialAction(
                icon: HugeIconsStroke.sparkles,
                label: 'New stories',
                onSelect: unseen == null
                    ? null
                    : () => onOpenGroup([unseen], 0),
              ),
              AzDialDirection.down: AzHoldDialAction(
                icon: HugeIconsStroke.clock04,
                label: 'Seen stories',
                onSelect: seen == null ? null : () => onOpenGroup([seen], 0),
              ),
              AzDialDirection.left: AzHoldDialAction(
                icon: HugeIconsStroke.user,
                label: 'Profile',
                onSelect: reach ? () => personActions!.openProfile(g) : null,
              ),
              AzDialDirection.right: AzHoldDialAction(
                icon: HugeIconsStroke.message01,
                label: 'Message',
                onSelect: reach ? () => personActions!.message(g) : null,
              ),
            },
            child: AzIdentityMorph(
              tag: AzIdentityTag.story(g.authorId),
              travel: AzMotion.of(context).travel,
              child: StoryPreviewCard(group: g),
            ),
          );
        },
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final String label;

  /// How far the member's own newest story got, when it is not posted.
  final String? status;

  final VoidCallback onTap;
  final Widget child;

  /// When set, holding the avatar opens the four-way dial.
  final Map<AzDialDirection, AzHoldDialAction>? dial;

  const _RailItem({
    required this.label,
    this.status,

    required this.onTap,
    required this.child,
    this.dial,
  });

  @override
  Widget build(BuildContext context) {
    final body = child;
    return Semantics(
      button: true,
      label: status == null ? '$label story' : 'Your story. $status',
      child: dial == null
          ? GestureDetector(onTap: onTap, child: body)
          : AzHoldDial(onTap: onTap, actions: dial!, child: body),
    );
  }
}

class StoryScoopClipper extends CustomClipper<Path> {
  const StoryScoopClipper({this.scale = 1});
  final double scale;
  @override
  Path getClip(Size size) {
    final w = size.width / scale;
    final h = size.height / scale;
    // The two shoulders meet the circular recess tangentially.
    final path = Path()
      ..moveTo(36, 0)
      ..lineTo(w - 17, 0)
      ..quadraticBezierTo(w, 0, w, 17)
      ..lineTo(w, h - 17)
      ..quadraticBezierTo(w, h, w - 17, h)
      ..lineTo(17, h)
      ..quadraticBezierTo(0, h, 0, h - 17)
      ..lineTo(0, 36)
      ..cubicTo(0, 30, 4, 28, 9, 30.5)
      ..arcToPoint(
        const Offset(30.5, 9),
        radius: const Radius.circular(17),
        clockwise: false,
      )
      ..cubicTo(28, 4, 30, 0, 36, 0)
      ..close();
    return scale == 1
        ? path
        : path.transform(Matrix4.diagonal3Values(scale, scale, 1).storage);
  }

  @override
  bool shouldReclip(StoryScoopClipper oldClipper) => scale != oldClipper.scale;
}

/// Use only stories already supplied to this viewer. Seen state decides where
/// playback starts, not which picture represents the author on the rail.
String? storyPreviewUrl(StoryGroup group, {bool less = false}) {
  StoryItem? latest;
  for (final story in group.stories) {
    if (story.pending != null) continue;
    if (latest == null || story.createdAt.isAfter(latest.createdAt)) {
      latest = story;
    }
  }
  if (latest == null) return null;
  final thumbnail = latest.thumbnailUrl?.trim();
  if (thumbnail != null && thumbnail.isNotEmpty) return thumbnail;

  final media = latest.mediaUrl.trim();
  // Ask for a still, never the video itself, even on older feeds without
  // a media type. Skip originals that cannot be resized for the rail.
  final still = videoStillUrl(media, less: true);
  if (still != null) return still;
  if (latest.mediaType == 'IMAGE') {
    final preview = sizedPictureUrl(media, 240, less: less);
    if (preview != media) return preview;
  }
  return latest.shownOffers.firstOrNull?.imageUrl;
}

/// Both the moving overlay and the resting rail use the same silhouette.
class StoryPreviewCard extends ConsumerWidget {
  const StoryPreviewCard({
    super.key,
    required this.group,
    this.myAvatar,
    this.merchant,
    this.merchantCounts,
    this.cover,
    this.progress = 1,
  });
  final StoryGroup? group;
  final String? myAvatar;
  final String? merchant;
  final String? cover;
  final StoryRingCounts? merchantCounts;
  final double progress;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final g = group;
    final selling = g?.selling;
    final preview = g == null
        ? null
        : storyPreviewUrl(g, less: ref.watch(fetchLessProvider));
    final poster = (cover ?? preview)?.trim();
    final url = poster != null && poster.isNotEmpty
        ? poster
        : g?.authorAvatarUrl ?? (merchant == null ? null : myAvatar);
    final image = url != null && url.isNotEmpty;
    final unposted = g?.unposted;
    final local = unposted?.picture;
    final reveal = Curves.easeOutCubic.transform(
      ((progress - .28) / .72).clamp(0.0, 1.0),
    );
    final card = SizedBox.square(
      dimension: StoryRailMetrics.card,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Transform.scale(
              alignment: const Alignment(-.64, -.64),
              scale: .32 + .68 * reveal,
              child: Opacity(
                opacity: reveal,
                child: ClipPath(
                  clipper: const StoryScoopClipper(),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: Color.alphaBlend(
                          colors.accent.withValues(alpha: .15),
                          colors.surface,
                        ),
                      ),
                      if (local != null)
                        Image(
                          image: ResizeImage(
                            local,
                            width: (84 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                          ),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        )
                      else if (image)
                        AzamanNetworkImage(
                          imageUrl: url,
                          fit: BoxFit.cover,
                          width: 84,
                          height: 84,
                        ),
                      if (local == null && !image)
                        Center(
                          child: Icon(
                            g == null && merchant == null
                                ? HugeIconsStroke.add01
                                : HugeIconsStroke.image01,
                            color: colors.textPrimary,
                            size: 22,
                          ),
                        ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.center,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0xCC000000)],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 5,
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: Text(
                            merchant ??
                                unposted?.status ??
                                g?.authorUsername ??
                                'My story',
                            // Bigger letters get a second line.
                            maxLines:
                                MediaQuery.textScalerOf(context).scale(10) > 11
                                ? 2
                                : 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: AzText.caption.copyWith(
                              color: Colors.white,
                              fontWeight:
                                  unposted != null ||
                                      merchantCounts?.hasUnviewed == true ||
                                      g?.isNew == true
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (selling != null)
            Positioned(
              right: 5,
              top: 5,
              child: Opacity(opacity: reveal, child: const StorySellingMark()),
            )
          else if (g?.stories.any((s) => s.forCloseFriends) == true)
            Positioned(
              right: 5,
              top: 5,
              child: Opacity(opacity: reveal, child: const StoryCloseMark()),
            ),
          Positioned(
            left: 3 * (1 - progress),
            top: 3 * (1 - progress),
            child: StoryRing(
              avatarUrl: g == null ? myAvatar : g.authorAvatarUrl,
              counts:
                  merchantCounts ??
                  (g == null
                      ? const StoryRingCounts.empty()
                      : StoryRingCounts.fromGroup(g)),
              isBoosted: g?.isBoosted ?? false,
              size: 24 + 6 * progress,
            ),
          ),
        ],
      ),
    );
    return g?.muted == true ? Opacity(opacity: .5, child: card) : card;
  }
}
