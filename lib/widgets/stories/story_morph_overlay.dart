// lib/widgets/stories/story_morph_overlay.dart
// =============================================================================
// THE STORY MORPH — one set of avatars, travelling.
//
// Telegram's stories feel physical because nothing cross-fades: the SAME
// avatars fly between the open row and the collapsed stack, tied frame by
// frame to the scroll, and the list moves with them. This layer is that
// flight.
//
//   open (p = 1)                         collapsed (p = 0)
//   ( me ) ( a ) ( b ) ( c ) ( d )  →    (a)(b)(c)  3 new          ⌄
//    names fade in late                   label + chevron fade in early
//
// At rest the REAL widgets are shown and interactive (the row with its tap
// and hold dial; the compact strip with its tap). Only while the rail is
// between its detents (0 < p < 1) do they hide and this layer draw the same
// avatars at interpolated positions and sizes. The layer ignores pointers,
// so the drag keeps driving the scroll. It reads the row's horizontal
// offset, so a flight always starts where the avatar really is.
//
// Geometry is pure ([StoryMorphGeometry]) and pinned by tests against the
// real row and strip at both ends.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/story_ring.dart';
import 'package:azaman/widgets/stories/inbox_story_rail_sliver.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Where the open row's avatars sit inside its frame (the story rail slot's
/// top-left): the first avatar's inset, the distance between avatars and the
/// space above the ring. The chat row and the marketplace row differ only
/// in these three numbers, so one morph serves both.
@immutable
class StoryMorphLayout {
  const StoryMorphLayout({
    required this.rowInset,
    required this.rowPitch,
    required this.ringTop,
  });

  /// Chat: the row pads 20 either side, rings 64 wide, 14 apart.
  static const StoryMorphLayout chat = StoryMorphLayout(
    rowInset:
        AzSpace.xl + StoryRailMetrics.portrait / 2 - StoryRailMetrics.ring / 2,
    rowPitch: StoryRailMetrics.pitch,
    ringTop:
        (StoryRailMetrics.height -
            StoryRailMetrics.card +
            StoryRailMetrics.portrait -
            StoryRailMetrics.ring) /
        2,
  );

  /// The merchant portrait sits in the same cutout as the Chat portrait.
  static const StoryMorphLayout marketplace = StoryMorphLayout(
    rowInset: 16 + (StoryRailMetrics.portrait - StoryRailMetrics.ring) / 2,
    rowPitch: StoryRailMetrics.pitch,
    ringTop: (StoryRailMetrics.portrait - StoryRailMetrics.ring) / 2,
  );

  final double rowInset;
  final double rowPitch;
  final double ringTop;

  Offset rowCentre(int k, {double scrollX = 0}) => Offset(
    rowInset + k * rowPitch + StoryRailMetrics.ring / 2 - scrollX,
    ringTop + StoryRailMetrics.ring / 2,
  );

  double get rowLabelTop =>
      ringTop + StoryRailMetrics.ring + StoryRailMetrics.labelGap;
}

/// One avatar of the morph, in row order.
@immutable
class StoryMorphItem {
  const StoryMorphItem({
    required this.avatarUrl,
    required this.counts,
    required this.label,
    required this.slot,
    this.fades = false,
    this.cullable = false,
    this.isMe = false,
    this.cover,
  });

  final String? avatarUrl;
  final String? cover;
  final StoryRingCounts counts;
  final String label;

  /// Which of the three collapsed stack places it folds into (0..2).
  final int slot;

  /// Fades in as it unfolds instead of travelling from a stack place (the
  /// avatars past the third, and "My story").
  final bool fades;

  /// Skipped while it is far outside the screen.
  final bool cullable;
  final bool isMe;
}

/// Where things sit at either end of the morph, in the open row's frame, for
/// the chat row (the marketplace passes its own [StoryMorphLayout]).
abstract final class StoryMorphGeometry {
  /// The open row: item k (k = 0 is "My story"; k = i + 1 is story group i).
  static const double rowInset = AzSpace.xl;
  static const double rowPitch = StoryRailMetrics.pitch;

  static Offset rowCentre(int k, {double scrollX = 0}) =>
      StoryMorphLayout.chat.rowCentre(k, scrollX: scrollX);

  static double get rowLabelTop => StoryMorphLayout.chat.rowLabelTop;

  /// The collapsed stack: slot j (0..2) of the compact strip.
  static Offset stackCentre(int j) => Offset(
    AzSpace.xl +
        j * CompactStoryRail.ringOverlap +
        CompactStoryRail.ringSize / 2,
    StoryRailCompact.height / 2,
  );

  /// Progress of item [k] given rail progress [p] (0 collapsed, 1 open).
  /// Items further along the row trail slightly, so the row unfurls from
  /// the left the way Telegram's does, and folds back right-first.
  static double itemProgress(double p, int k, {bool stagger = true}) {
    final lag = stagger ? math.min(k, 6) * 0.035 : 0.0;
    return ((p - lag) / (1 - lag)).clamp(0.0, 1.0);
  }

  /// Names under the row arrive late, once the avatars have nearly landed.
  static double rowLabelOpacity(double p) =>
      ((p - 0.78) / 0.22).clamp(0.0, 1.0);

  /// The stack's "N new" label and chevron leave early.
  static double stackLabelOpacity(double p) =>
      ((0.3 - p) / 0.3).clamp(0.0, 1.0);
}

class StoryMorphOverlay extends ConsumerWidget {
  const StoryMorphOverlay({
    super.key,
    this.scroll,
    this.progress,
    this.progressListenable,
    this.railScroll,
    this.rowAnchor,
    this.stackAnchor,
    this.items,
    this.collapsedLabel,
    this.layout = StoryMorphLayout.chat,
  }) : assert(
         scroll != null || progress != null,
         'The morph needs the rail progress: a scroll controller or a reader.',
       );

  /// Where the open row's frame starts (the rail slot), when the overlay
  /// covers more than that. Null: the overlay's own top-left.
  final GlobalKey? rowAnchor;

  /// Where the collapsed stack's frame starts. Both hosts keep the stack in
  /// the title's place, above the rows, so the avatars fly up into the
  /// header. Null: the overlay's own top-left.
  final GlobalKey? stackAnchor;

  /// The inbox's vertical controller (the rail's open/closed progress).
  final ScrollController? scroll;

  /// The rail's open/closed progress when its host owns it (the marketplace:
  /// scroll plus the explicit expansion). Used instead of [scroll], and read
  /// again whenever [progressListenable] says it moved, so the host never has
  /// to rebuild to fly the avatars.
  final double Function()? progress;
  final Listenable? progressListenable;

  /// The open row's horizontal controller, when the row scrolls sideways.
  final ScrollController? railScroll;

  /// The avatars, in row order. Null: chat's own, "My story" then the feed.
  final List<StoryMorphItem>? items;

  /// The collapsed stack's caption; set with [items].
  final String? collapsedLabel;

  /// Where the open row puts its avatars inside the slot.
  final StoryMorphLayout layout;

  /// Rail progress from the inbox position: 0 collapsed, 1 open.
  static double progressOf(ScrollController c) {
    if (!c.hasClients) return 1;
    final pos = c.position;
    if (!pos.hasContentDimensions || !pos.hasPixels) return 1;
    return InboxStoryRailSliver.revealExtent(
      minScrollExtent: pos.minScrollExtent,
      pixels: pos.pixels,
    );
  }

  /// True when the real widgets should hide for the morph.
  static bool inFlight(double p) => p > 0.001 && p < 0.999;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    // Still (and reduced motion, which resolves to Still): nothing flies,
    // the real row shows as it is. Lite flies the avatars together; Full
    // lets the row unfurl from the left.
    final tier = azTierOf(context, ref);
    if (tier == AzTier.still) return const SizedBox.shrink();
    final stagger = tier == AzTier.full;
    final groups = ref.watch(storyGroupsProvider);
    final myAvatar = ref.watch(
      authProvider.select((a) => a.user?.profilePictureUrl),
    );
    final morphItems =
        items ??
        <StoryMorphItem>[
          StoryMorphItem(
            avatarUrl: myAvatar,
            counts: const StoryRingCounts.empty(),
            label: 'My story',
            slot: 0,
            fades: true,
            isMe: true,
          ),
          for (var i = 0; i < groups.length; i++)
            StoryMorphItem(
              avatarUrl: groups[i].authorAvatarUrl,
              counts: StoryRingCounts.fromGroup(groups[i]),
              label: groups[i].authorUsername,
              slot: math.min(i, 2),
              // Those not in the closed row: past the third, or muted.
              fades: i >= 3 || groups[i].muted == true,
              cullable: i >= 3,
            ),
        ];
    final stackCount = math.min(
      3,
      items == null
          ? groups.where((g) => g.muted != true).length
          : morphItems.where((e) => !e.isMe).length,
    );
    final stackCaption = collapsedLabel ?? storyStackCaption(groups);
    final listenables = <Listenable>[
      if (scroll != null) scroll!,
      if (progressListenable != null) progressListenable!,
      if (railScroll != null) railScroll!,
    ];
    final overlayContext = context;

    // The offset of an anchor from the overlay, read from the last layout
    // (the header and the rows do not move while the rail does).
    Offset shiftOf(GlobalKey? anchor) {
      if (anchor == null) return Offset.zero;
      final me = overlayContext.findRenderObject();
      final it = anchor.currentContext?.findRenderObject();
      if (me is! RenderBox || it is! RenderBox) return Offset.zero;
      if (!me.hasSize || !it.hasSize || !it.attached) return Offset.zero;
      return it.localToGlobal(Offset.zero) - me.localToGlobal(Offset.zero);
    }

    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: Listenable.merge(listenables),
          builder: (context, _) {
            final p = progress?.call() ?? progressOf(scroll!);
            if (!inFlight(p)) return const SizedBox.shrink();
            final scrollX = (railScroll?.hasClients ?? false)
                ? railScroll!.offset
                : 0.0;
            final width = MediaQuery.sizeOf(context).width;
            final rowShift = shiftOf(rowAnchor);
            final stackShift = shiftOf(stackAnchor);
            final inTitle = stackAnchor != null;
            final children = <Widget>[];

            // Collapsed label + chevron, leaving early.
            final stackLabel = StoryMorphGeometry.stackLabelOpacity(p);
            if (stackLabel > 0 && stackCount > 0) {
              children.add(
                Positioned(
                  left:
                      stackShift.dx +
                      AzSpace.xl +
                      CompactStoryRail.ringSize +
                      CompactStoryRail.ringOverlap * (stackCount - 1) +
                      AzSpace.sm,
                  right: AzSpace.xl,
                  top: stackShift.dy,
                  height: StoryRailCompact.height,
                  child: Opacity(
                    opacity: stackLabel,
                    child: Row(
                      // In the title's place the chevron sits beside the
                      // label, as it does on the real strip there.
                      mainAxisSize: inTitle
                          ? MainAxisSize.min
                          : MainAxisSize.max,
                      children: [
                        Flexible(
                          fit: inTitle ? FlexFit.loose : FlexFit.tight,
                          child: Text(
                            stackCaption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        Icon(
                          HugeIconsStroke.arrowDown01,
                          size: 18,
                          color: colors.textTertiary,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            // Avatars, back to front: later items first so the stack's
            // left-most avatar ends on top, as in the strip.
            Widget flier(int k, StoryMorphItem item) {
              final t = StoryMorphGeometry.itemProgress(p, k, stagger: stagger);
              final from =
                  stackShift + StoryMorphGeometry.stackCentre(item.slot);
              final to = rowShift + layout.rowCentre(k, scrollX: scrollX);
              // Position and size move together, 1:1 with the finger: the
              // pitch (14 → 78) and the size (24 → 64) open in step, so the
              // avatars overlap like the stack early and separate cleanly as
              // they land, never clumping mid-flight.
              final centre = Offset.lerp(from, to, t)!;
              final size = lerpDouble(
                CompactStoryRail.ringSize,
                StoryRailMetrics.ring,
                t,
              )!;
              final opacity = item.fades ? t * t : 1.0;
              if (items == null || layout == StoryMorphLayout.marketplace) {
                return Positioned(
                  left: centre.dx - 15,
                  top: centre.dy - 15,
                  child: Opacity(
                    opacity: opacity,
                    child: StoryPreviewCard(
                      group: items != null || k == 0 ? null : groups[k - 1],
                      myAvatar: items == null ? myAvatar : item.avatarUrl,
                      merchant: items == null ? null : item.label,
                      merchantCounts: items == null ? null : item.counts,
                      cover: item.cover,
                      progress: t,
                    ),
                  ),
                );
              }
              final labelOpacity = StoryMorphGeometry.rowLabelOpacity(p);
              return Positioned(
                left: centre.dx - StoryRailMetrics.ring / 2,
                top: centre.dy - size / 2,
                width: StoryRailMetrics.ring,
                child: Opacity(
                  opacity: opacity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: size,
                        height: size,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.bottomRight,
                          children: [
                            StoryRing(
                              avatarUrl: item.avatarUrl,
                              counts: item.counts,
                              size: size,
                            ),
                            if (item.isMe)
                              Container(
                                width: size * 0.31,
                                height: size * 0.31,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colors.accent,
                                  border: Border.all(
                                    color: colors.surface,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  HugeIconsStroke.add01,
                                  size: size * 0.2,
                                  color: colors.isDark
                                      ? Colors.black
                                      : Colors.white,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (labelOpacity > 0)
                        Padding(
                          padding: EdgeInsets.only(
                            top: math.max(
                              0,
                              rowShift.dy +
                                  layout.rowLabelTop -
                                  (centre.dy + size / 2),
                            ),
                          ),
                          child: Opacity(
                            opacity: labelOpacity,
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: AzText.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }

            for (var k = morphItems.length - 1; k >= 0; k--) {
              final item = morphItems[k];
              // Only what is or will be on screen.
              if (item.cullable) {
                final rowX = layout.rowCentre(k, scrollX: scrollX).dx;
                if (rowX < -StoryRailMetrics.ring ||
                    rowX > width + StoryRailMetrics.ring) {
                  continue;
                }
              }
              children.add(flier(k, item));
            }

            return Stack(clipBehavior: Clip.hardEdge, children: children);
          },
        ),
      ),
    );
  }
}
