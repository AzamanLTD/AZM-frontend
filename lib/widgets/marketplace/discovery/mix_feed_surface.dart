// =============================================================================
// AZAMAN — MIX FEED SURFACE (the state-honest discovery feed body)
//
// The ONE implementation of the Mix feed's rendered states, extracted from
// the Mix screen so the IN-PLACE mode (Marketplace Home) and the
// compatibility route wrapper share it verbatim:
//
//   loading skeletons · failed + retry (network/5xx) · empty feed (a
//   LEGITIMATE zero-item success) · disabled (the discovery surface is
//   off — distinct from empty) · invalid request (a filter the server
//   rejected) · ready feed with cursor pagination.
//
// The bottom clearance is the HOST's contract: the in-place mode lives in
// the shell tab (navBandClearance + kNavBandGap), the pushed wrapper sits
// above the band (safe area + AzSpace.xxl). Neither is guessed here.
//
// MONEY/DATA GUARANTEES (PR #153, unchanged): server order, server-verified
// exact 2dp GHS strings, no client ranking, payableIn rails only.
//
// FORMAT: the ready feed renders PRODUCT-GALLERY TILES — two near-square
// MixOfferCards per row (responsive at every phone width: 320dp → ~148dp
// tiles, 390dp → ~179dp tiles). Server ORDER is untouched: reading order is
// left-to-right, top-to-bottom, exactly the payload order.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/widgets/marketplace/product_banner.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/mix/mix_models.dart';
import 'package:azaman/providers/marketplace_mix_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/az_error_surface.dart';
import 'package:azaman/widgets/az_skeleton.dart';
import 'package:azaman/widgets/azaman_empty_state.dart';
import 'package:azaman/widgets/marketplace/discovery/mix_offer_card.dart';

/// One gallery-format loading tile: a square image block over the panel
/// blocks, mirroring the ready tile's composition at every width.
class _TileSkeleton extends StatelessWidget {
  const _TileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(AzSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: AzSkeleton(
              width: double.infinity,
              height: 16,
              borderRadius: AzRadius.lg,
            ),
          ),
          SizedBox(height: AzSpace.xs),
          AzSkeleton(height: 36, borderRadius: AzRadius.md),
          SizedBox(height: AzSpace.xs),
          AzSkeleton(height: 12, width: 70),
        ],
      ),
    );
  }
}

/// The Mix feed body: phase-switched states + the cursor-paginated offer
/// feed. Both Mix surfaces (in-place mode + compatibility wrapper) render
/// THIS — there is no second feed implementation.
class MixFeedSurface extends ConsumerWidget {
  final bool productFirst;
  const MixFeedSurface({
    this.productFirst = false,
    super.key,
    required this.onOpenStore,
    required this.bottomPadding,
  });

  /// Opens the OFFERING store (each host owns navigation).
  final ValueChanged<MixOffer> onOpenStore;

  /// Bottom feed clearance (the host's chrome contract — see header).
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only the provider drives this surface's phase switch — every state
    // body reads its own colours where it paints.
    final state = ref.watch(marketplaceMixProvider);

    return switch (state.phase) {
      MixPhase.idle || MixPhase.loading => _loading(state),
      MixPhase.failed => _failed(ref, state),
      MixPhase.disabled => _disabled(),
      MixPhase.invalidRequest => _invalidRequest(state),
      MixPhase.ready => _feed(ref, state),
    };
  }

  Widget _loading(MarketplaceMixState state) {
    // Gallery-grid skeletons: 6 tiles = 3 pair rows, mirroring the ready
    // feed's two-column product format. When the first-page walk is
    // auto-following empty cursor pages (multi-request worst case) the
    // skeleton stays but gains a truthful line about doing more work —
    // placed ABOVE the grid so it is always visible, never left waiting
    // below the fold or hidden behind a silent skeleton.
    final searchingWide = state.searchingWide;
    return ListView(
      key: const ValueKey('mix_loading'),
      padding: _insets(),
      children: [
        if (searchingWide)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AzSpace.lg),
            child: Center(
              child: Text(
                'Still searching — looking further for you…',
                key: ValueKey('mix_searching_wide'),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        for (var row = 0; row < 3; row++)
          const Padding(
            padding: EdgeInsets.only(bottom: AzSpace.sm),
            child: Row(
              children: [
                Expanded(child: _TileSkeleton()),
                SizedBox(width: AzSpace.sm),
                Expanded(child: _TileSkeleton()),
              ],
            ),
          ),
      ],
    );
  }

  /// Stalled continuation panel (acceptance close-out 2026-10-19): the
  /// cursor cannot advance, so instead of an apparently productive Show
  /// more that would resubmit the same cursor forever, the user gets an
  /// explicit state with two bounded affordances: Try again (one more
  /// validated attempt) and Refresh feed (a fresh first-page walk with a
  /// clean cursor history).
  Widget _stalledPanel(WidgetRef ref, {required bool compact}) {
    Widget notice = const AzamanEmptyState(
      key: ValueKey('mix_stalled_notice'),
      icon: Icons.hourglass_disabled_outlined,
      title: 'Couldn\'t load more right now',
      subtitle:
          'This list stopped moving. Try again, or refresh the whole feed.',
    );
    Widget actions = Row(
      key: const ValueKey('mix_stalled_actions'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TextButton(
          key: const ValueKey('mix_stalled_retry'),
          onPressed: () => ref
              .read(marketplaceMixProvider.notifier)
              .retryStalledContinuation(),
          child: const Text('Try again'),
        ),
        TextButton(
          key: const ValueKey('mix_stalled_refresh'),
          onPressed: () =>
              ref.read(marketplaceMixProvider.notifier).refreshFeed(),
          child: const Text('Refresh feed'),
        ),
      ],
    );
    if (compact) {
      notice = const Text(
        'Couldn\'t load more right now.',
        key: ValueKey('mix_stalled_tail_notice'),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [notice, actions]);
  }

  Widget _failed(WidgetRef ref, MarketplaceMixState state) {
    return Center(
      child: SingleChildScrollView(
        child: AzErrorSurface(
          key: const ValueKey('mix_error'),
          message: state.error ?? 'We couldn\'t load this feed right now.',
          hint: 'Check your connection and try again.',
          onRetry: () => ref.read(marketplaceMixProvider.notifier).retry(),
        ),
      ),
    );
  }

  /// 404 — the discovery surface is not enabled/available. Deliberately
  /// distinct from an empty feed: "no items yet" would be a false claim
  /// about the backend state, and "error, retry" would misreport a
  /// deliberate flag as a transient failure.
  Widget _disabled() {
    return const Center(
      child: SingleChildScrollView(
        child: AzamanEmptyState(
          key: ValueKey('mix_disabled'),
          icon: Icons.travel_explore_outlined,
          title: 'Marketplace Mix isn\'t available yet',
          subtitle:
              'Cross-store browsing is still being switched on. Please check back soon.',
        ),
      ),
    );
  }

  /// 422 — the server rejected a request parameter. Surfaced honestly with
  /// the server's own message and a filter-clear affordance; never retried
  /// in a loop.
  Widget _invalidRequest(MarketplaceMixState state) {
    return Consumer(
      builder: (context, ref, _) => Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AzamanEmptyState(
                key: const ValueKey('mix_invalid_request'),
                icon: Icons.filter_alt_off_outlined,
                title: 'That filter isn\'t supported',
                subtitle:
                    state.error ?? 'Please change the filters and try again.',
              ),
              const SizedBox(height: AzSpace.sm),
              TextButton(
                key: const ValueKey('mix_clear_filters'),
                onPressed: () =>
                    ref.read(marketplaceMixProvider.notifier).clearTaxonomies(),
                child: const Text('Clear filters'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _feed(WidgetRef ref, MarketplaceMixState state) {
    if (state.offers.isEmpty) {
      final category = MixCategory.byWire(state.categoryWire);
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AzamanEmptyState(
                key: const ValueKey('mix_empty'),
                icon: category?.icon ?? Icons.inventory_2_outlined,
                title: category == null
                    ? 'Nothing here yet'
                    : 'Nothing in ${category.label} yet',
                subtitle: state.taxonomies.isEmpty
                    ? 'New items appear here as stores list them.'
                    : 'No items match these filters. Try clearing a bubble or two.',
              ),
              // Scan-budget boundary (final acceptance pass, 2026-10-19):
              // the notifier auto-follows empty cursor pages on the first
              // load; if its continuation budget itself is exhausted while
              // a cursor remains, the honest empty state carries an
              // explicit continuation affordance instead of a dead end.
              // A STALLED cursor (acceptance close-out 2026-10-19) shows
              // the explicit stalled panel instead — never a Show more
              // that resubmits the same cursor.
              if (state.continuationStalled) ...[
                const SizedBox(height: AzSpace.sm),
                _stalledPanel(ref, compact: false),
              ] else if (state.hasMore) ...[
                const SizedBox(height: AzSpace.sm),
                TextButton(
                  key: const ValueKey('mix_empty_continue'),
                  onPressed: () =>
                      ref.read(marketplaceMixProvider.notifier).loadMore(),
                  child: const Text('Show more'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        // Near-end trigger for the next cursor page (deterministic, no
        // infinite-loop risk: loadMore is a no-op without a cursor).
        if (n.depth == 0 &&
            n.metrics.axis == Axis.vertical &&
            n.metrics.extentAfter < 400) {
          ref.read(marketplaceMixProvider.notifier).loadMore();
        }
        return false;
      },
      child: productFirst
          ? _products(ref, state)
          : state.offers.any((o) => o.discoveryPhoto != null)
          ? ListView.builder(
              key: const ValueKey('mix_feed'),
              padding: _insets(),
              itemCount: (state.offers.length + 7) ~/ 8 + 1,
              itemBuilder: (context, i) {
                if (i * 8 >= state.offers.length) return _feedTail(ref, state);
                return _OfferGroup(
                  children: [
                    for (final offer in state.offers.skip(i * 8).take(8))
                      MixOfferCard(
                        productFirst: productFirst,
                        offer: offer,
                        onOpenStore: onOpenStore,
                      ),
                  ],
                );
              },
            )
          : ListView.builder(
              key: const ValueKey('mix_feed'),
              padding: _insets(),
              // Pair rows keep server ORDER: offers 2i and 2i+1 render left and
              // right of one row, then the next pair — exactly payload order.
              itemCount: (state.offers.length + 1) ~/ 2 + 1,
              itemBuilder: (context, i) {
                final left = 2 * i;
                if (left < state.offers.length) {
                  final right = left + 1;
                  final hasRight = right < state.offers.length;
                  // The ROW owns the grid's vertical gutter (the tile rect is
                  // pure tile — the geometry contract measures it directly).
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AzSpace.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: MixOfferCard(
                            productFirst: productFirst,
                            offer: state.offers[left],
                            onOpenStore: onOpenStore,
                          ),
                        ),
                        const SizedBox(width: AzSpace.sm),
                        Expanded(
                          child: hasRight
                              ? MixOfferCard(
                                  productFirst: productFirst,
                                  offer: state.offers[right],
                                  onOpenStore: onOpenStore,
                                )
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  );
                }
                return _feedTail(ref, state);
              },
            ),
    );
  }

  // Keep stores in first-seen order and each store's products in feed order.
  // Do not use a score or combine merchants in the same swipe interaction.
  Widget _products(WidgetRef ref, MarketplaceMixState state) {
    final stores = <(String, String), List<MixOffer>>{};
    for (final offer in state.offers) {
      (stores[(offer.businessId, offer.bizId)] ??= []).add(offer);
    }
    final rows = <List<MixOffer>>[];
    for (final items in stores.values) {
      for (var i = 0; i < items.length; i += 6) {
        rows.add(items.skip(i).take(6).toList());
      }
    }
    final theme = ref.watch(themeProvider);
    final colors = homeLowerColors(theme);
    return ListView.builder(
      key: const ValueKey('mix_feed'),
      padding: _insets(),
      itemCount: rows.length + 1,
      itemBuilder: (context, i) {
        if (i == rows.length) return _feedTail(ref, state);
        final group = rows[i];
        final first = group.first;
        if (group.length == 1) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: .65,
                child: MixOfferCard(
                  productFirst: true,
                  offer: first,
                  onOpenStore: onOpenStore,
                ),
              ),
            ),
          );
        }
        final fill = Color.alphaBlend(
          colors.accent.withValues(alpha: i.isOdd ? .16 : .06),
          colors.card,
        );
        final ink = fill.computeLuminance() > .18 ? Colors.black : Colors.white;
        return Padding(
          key: ValueKey('products-${first.offerKey}'),
          padding: const EdgeInsets.only(bottom: 14),
          child: ProductBanner(
            store: first.businessName,
            mosaic: group.length >= 3 && i.isEven,
            fill: fill,
            ink: ink,
            items: [
              for (final o in group)
                BannerProduct(
                  o.offerKey,
                  o.name,
                  o.price.isKnown
                      ? AzMoney.ghsExact(o.price.amountExact) ??
                            'Price unavailable'
                      : 'Price unavailable',
                  AzamanNetworkImage(
                    imageUrl: o.primaryImage,
                    fit: BoxFit.cover,
                    placeholder: (_, __) =>
                        ColoredBox(color: colors.background),
                    errorWidget: (_, __, ___) => ColoredBox(
                      color: colors.background,
                      child: Icon(
                        HugeIconsStroke.image01,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  () => onOpenStore(o),
                  status: o.isAvailable == false || o.sectionWindowOpen == false
                      ? [
                          if (o.isAvailable == false) 'Unavailable',
                          if (o.sectionWindowOpen == false) 'Opens later',
                        ].join(' / ')
                      : null,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _feedTail(WidgetRef ref, MarketplaceMixState state) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AzSpace.lg),
        child: Center(child: AzSkeleton(width: 120, height: 12)),
      );
    }
    // A stalled continuation on a NON-empty feed: the explicit compact
    // panel replaces the tail — the scroll trigger no-ops while stalled.
    if (state.continuationStalled) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AzSpace.lg),
        child: _stalledPanel(ref, compact: true),
      );
    }
    return const SizedBox(height: AzSpace.xxs);
  }

  EdgeInsets _insets() =>
      EdgeInsets.fromLTRB(AzSpace.lg, AzSpace.md, AzSpace.lg, bottomPadding);
}

/// Lay out bounded batches lazily. Measured heights include wrapped labels
/// and accessibility text scaling. Children retain their server traversal order.
class _OfferGroup extends MultiChildRenderObjectWidget {
  const _OfferGroup({required super.children});
  @override
  RenderObject createRenderObject(BuildContext context) => _OfferColumns();
}

class _OfferData extends ContainerBoxParentData<RenderBox> {}

class _OfferColumns extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _OfferData();
    }
  }

  @override
  void performLayout() {
    const gap = AzSpace.sm;
    final width = (constraints.maxWidth - gap) / 2;
    final heights = [0.0, 0.0];
    var child = firstChild;
    while (child != null) {
      final column = heights[0] <= heights[1] ? 0 : 1;
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      final data = child.parentData! as ContainerBoxParentData<RenderBox>;
      data.offset = Offset(column * (width + gap), heights[column]);
      heights[column] += child.size.height + gap;
      child = data.nextSibling;
    }
    size = constraints.constrain(
      Size(
        constraints.maxWidth,
        heights[0] > heights[1] ? heights[0] : heights[1],
      ),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
