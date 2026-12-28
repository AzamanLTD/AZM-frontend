// lib/widgets/marketplace/marketplace_status_rail.dart
// =============================================================================
// AZAMAN — MARKETPLACE STATUS RAIL (2026-07-10, Telegram-style v2)
//
// Two display states controlled by the parent's scroll position:
//
//   COLLAPSED (default):
//     Three small stacked squircle avatars (like the top of a Telegram story
//     row) sit between the header and the category strip. Tap to expand.
//
//   EXPANDED:
//     Full-width horizontal scrollable list of followed-business story rings,
//     identical to the chat-screen status bar — same StoryRing widget, same
//     label pattern. A second pull/scroll triggers the page refresh.
//
// The parent (marketplace_home_screen.dart) passes `isExpanded` (derived from
// its scroll position) and an `onToggle` callback.
// =============================================================================

import 'dart:async';

import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/widgets/story_ring.dart';
import 'package:flutter_animate/flutter_animate.dart';
// EXPERIENCE PASS §16 — the marketplace rail speaks the SAME story
// grammar as chat: metrics come from the shared StoryRailMetrics, and
// the collapse math lives in StoryRailCollapse.
import 'package:azaman/widgets/stories/story_rail_compact.dart'
    show CompactStoryItem, CompactStoryRail;
import 'package:azaman/widgets/stories/story_rail_strip.dart'
    show StoryRailMetrics, StoryPreviewCard;
import 'package:azaman/theme/az_space.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class MarketplaceCollapsedAvatars extends ConsumerWidget {
  final VoidCallback onTap;

  const MarketplaceCollapsedAvatars({super.key, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followingState = ref.watch(followingListProvider);

    // Workstream A (2026-10-21): the collapsed marketplace stories affordance
    // is the SAME design language as chat's StoryRailCompact — overlapping
    // circular StoryRings, caption label, chevron — via the shared
    // CompactStoryRail. The old stacked-squircle treatment is gone: it read
    // as a detached stack of business logos, not the story grammar.
    //
    // Loading/error/empty keep the affordance present with the shared
    // label-only presentation — honest (no invented avatars) and no layout
    // jump when real data arrives.
    final following = followingState.valueOrNull ?? const [];
    final unseenBusinesses = following
        .where((biz) => businessHasUnseenStory(biz) && _freshStory(ref, biz))
        .toSet();
    final unseen = unseenBusinesses.length;

    return Semantics(
      button: true,
      label: unseen > 0
          ? '$unseen businesses with new stories. Tap to expand stories'
          : 'Stories. Tap to expand',
      child: CompactStoryRail(
        stripKey: const ValueKey('marketplace_story_rail_compact'),
        labelKey: const ValueKey('marketplace_story_rail_compact_label'),
        items: [
          for (final biz in following.take(3))
            CompactStoryItem(
              avatarUrl: biz['logoUrl']?.toString(),
              counts: StoryRingCounts.fromUnseenFlag(
                unseenBusinesses.contains(biz),
              ),
              // Business VERIFICATION is not a story boost. The followed
              // business feed carries no boost field, so the boost ring
              // treatment stays OFF — verified status never masquerades
              // as a boosted story (review A4, real data only §9).
            ),
        ],
        label: unseen > 0 ? '$unseen new' : 'Stories',
        onTap: onTap,
        // Review A1/A3 — chat parity with NO marketplace-only styling
        // variants: the SAME defaults as the chat collapsed strip
        // (chevron at the affordance's trailing edge, the rail's own
        // AzSpace.xl horizontal padding). The parent header row
        // contributes no extra leading padding so the EFFECTIVE ring
        // position matches the chat strip exactly; see the header
        // padding note in marketplace_home_screen.dart.
      ),
    );
  }
}

/// Use only a current, server-approved preview. Never fetch an original movie.
String? businessStoryPreview(
  Map<String, dynamic> biz, {
  required DateTime now,
  bool less = false,
}) {
  final state = biz['storyState'];
  if (state is! Map || state['hasActiveStory'] != true) return null;
  final expires = DateTime.tryParse(state['latestExpiresAt']?.toString() ?? '');
  final media = state['latestMediaUrl'];
  if (expires == null || !expires.isAfter(now) || media is! String) return null;
  final still = videoStillUrl(media, less: true);
  if (still != null) return still;
  final small = sizedPictureUrl(media, 240, less: less);
  return small == media ? null : small;
}

// Rebuild a visible card at expiry even if the feed stays open.
final _coverFresh = Provider.autoDispose.family<bool, DateTime>((ref, expiry) {
  final left = expiry.difference(DateTime.now());
  if (left <= Duration.zero) return false;
  final timer = Timer(left, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return true;
});

bool _freshStory(WidgetRef ref, Map<String, dynamic> biz) {
  final state = biz['storyState'];
  if (state is! Map || state['latestExpiresAt'] == null) return true;
  final expiry = DateTime.tryParse(state['latestExpiresAt'].toString());
  return expiry != null && ref.watch(_coverFresh(expiry));
}

/// Real-data unseen test for a followed-business map: a story exists and
/// has not been viewed. Shared by the expanded rail and the collapsed
/// affordance so the two presentations can never disagree.
bool businessHasUnseenStory(Map<String, dynamic> biz) {
  final state = biz['storyState'];
  if (state is Map) {
    return state['hasActiveStory'] == true && state['hasUnseenStory'] == true;
  }
  final lastStoryAt = biz['lastStoryAt'];
  final lastViewedAt = biz['lastViewedAt'];
  if (lastStoryAt == null) return false;
  try {
    final story = DateTime.parse(lastStoryAt.toString());
    final viewed = lastViewedAt == null
        ? null
        : DateTime.parse(lastViewedAt.toString());
    return viewed == null || story.isAfter(viewed);
  } on FormatException {
    return false;
  }
}

class MarketplaceExpandedStories extends ConsumerWidget {
  final void Function(String businessProfileId) onOpenBusiness;
  final VoidCallback? onBrowsePressed;

  /// The row's horizontal controller, so the story morph can start each
  /// flight from where an avatar really is.
  final ScrollController? controller;

  const MarketplaceExpandedStories({
    super.key,
    required this.onOpenBusiness,
    this.onBrowsePressed,
    this.controller,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final followingState = ref.watch(followingListProvider);

    return followingState.when(
      loading: () => const SizedBox(height: 40),
      error: (err, st) => _buildEmptyState(context, colors),
      data: (following) {
        if (following.isEmpty) {
          return _buildEmptyState(context, colors);
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              // §16 — one scale language: the rail content height is the
              // shared rail metrics (ring + label gap + label), the same
              // constants the chat rail renders at.
              height:
                  StoryRailMetrics.ring +
                  StoryRailMetrics.labelGap +
                  StoryRailMetrics.label,
              child: ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: following.length,
                separatorBuilder: (_, __) => const SizedBox(
                  width: StoryRailMetrics.pitch - StoryRailMetrics.card,
                ),
                itemBuilder: (context, index) => Consumer(
                  builder: (context, ref, _) {
                    final biz = following[index];
                    final id = biz['id']?.toString() ?? '';
                    final name = biz['businessName']?.toString() ?? '';
                    final logoUrl = biz['logoUrl']?.toString();
                    // Review A4 — verification is not a story boost; the
                    // feed carries no boost field, so the expanded ring
                    // keeps the boost treatment OFF too (honest §9 data).
                    final fresh = _freshStory(ref, biz);
                    final hasUnseen = fresh && businessHasUnseenStory(biz);
                    final preview = fresh
                        ? businessStoryPreview(
                            biz,
                            now: DateTime.now(),
                            less: ref.watch(fetchLessProvider),
                          )
                        : null;

                    return GestureDetector(
                      onTap: () => onOpenBusiness(id),
                      child: SizedBox(
                        width: StoryRailMetrics.card,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Hero(
                            tag: 'marketplace-story-ring-$id',
                            child: StoryPreviewCard(
                              group: null,
                              merchant: name,
                              myAvatar: logoUrl,
                              cover:
                                  preview ?? biz['coverPhotoUrl']?.toString(),
                              merchantCounts: StoryRingCounts.fromUnseenFlag(
                                hasUnseen,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context, AzamanColors colors) {
    // §16 fix — the empty state renders at the SAME 94px rail geometry as
    // the populated rail: rail box (86) + breathing (4) fits the extent
    // with room to spare. The old 'Suggested businesses' heading cost 18px
    // more than the rail extent allows (RenderFlex overflow, clipped at
    // the bottom) and claimed suggestion data that does not exist (§9) —
    // the heading's explanatory value now lives in the Semantics label
    // below, exposed to screen readers without stealing rail geometry.
    return Semantics(
      container: true,
      label:
          'No followed businesses yet. Tap Browse to discover '
          'businesses, or follow one to see its stories here.',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height:
                StoryRailMetrics.ring +
                StoryRailMetrics.labelGap +
                StoryRailMetrics.label,
            child: ListView.separated(
              controller: controller,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: 5,
              separatorBuilder: (_, __) =>
                  const SizedBox(width: AzSpace.lg - 2),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return GestureDetector(
                    onTap: onBrowsePressed,
                    child: SizedBox(
                      width: 68,
                      child: Column(
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: colors.accentSurface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: colors.accent.withValues(alpha: 0.3),
                                width: 1.5,
                              ),
                            ),
                            child: Icon(
                              HugeIconsStroke.discoverCircle,
                              color: colors.accent,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Browse',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                } else {
                  // Suggested business skeletons (shimmer placeholders)
                  return SizedBox(
                    width: 68,
                    child: Column(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: colors.softSurface,
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ).animate().shimmer(
                          delay: (index * 200).ms,
                          duration: 1200.ms,
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: 40,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors.softSurface,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ).animate().shimmer(
                          delay: (index * 200 + 100).ms,
                          duration: 1200.ms,
                        ),
                      ],
                    ),
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}
