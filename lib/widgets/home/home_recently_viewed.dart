// lib/widgets/home/home_recently_viewed.dart
// =============================================================================
// AZAMAN — HOME: RECENTLY VIEWED
//
// The restaurants, stores, stays and operators you opened last, newest
// first. Each card carries the place's own logo (or its first letter), its
// name and which world it belongs to, in that world's colour. Tap to open it
// again.
//
// The list is kept on this phone only (see recent_views_provider.dart). With
// nothing opened yet the section says so; it never shows made-up places.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/experience/demo/demo_guard.dart';
import 'package:azaman/providers/recent_views_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/home/home_vertical_entrances.dart';
import 'package:azaman/widgets/scale_tap.dart';

class HomeRecentlyViewed extends ConsumerWidget {
  const HomeRecentlyViewed({super.key});

  static const double cardWidth = 156;
  static const double cardHeight = 132;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    final real = ref.watch(recentViewsProvider);
    // Demo builds only (DemoGuard is false in every real build): seed from
    // the same demo businesses the Marketplace serves, so the demo reads
    // lived-in. A real member never sees a seeded place.
    final views = real.isEmpty && DemoGuard.enabled ? _demoViews() : real;

    return Column(
      key: const ValueKey('home-recently-viewed'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Row(
            children: [
              Text(
                'Recently viewed',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const Spacer(),
              if (real.isNotEmpty)
                Semantics(
                  button: true,
                  label: 'Clear recently viewed',
                  excludeSemantics: true,
                  child: ScaleTap(
                    onTap: () {
                      AzamanHaptics.nav();
                      ref.read(recentViewsProvider.notifier).clear();
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: 40,
                        minWidth: 48,
                      ),
                      child: Align(
                        alignment: Alignment.centerRight,
                        widthFactor: 1,
                        child: Text(
                          'Clear',
                          key: const ValueKey('home-recent-views-clear'),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (views.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AzSpace.lg,
              AzSpace.sm,
              AzSpace.lg,
              0,
            ),
            child: _EmptyViews(colors: colors),
          )
        else
          SizedBox(
            height: cardHeight + 8,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(AzSpace.lg, 4, AzSpace.lg, 4),
              physics: const BouncingScrollPhysics(),
              itemCount: views.length,
              separatorBuilder: (_, __) => const SizedBox(width: AzSpace.md),
              itemBuilder: (context, i) =>
                  _ViewCard(view: views[i], colors: colors),
            ),
          ),
      ],
    );
  }
}

class _ViewCard extends StatelessWidget {
  const _ViewCard({required this.view, required this.colors});

  final RecentView view;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final world = homeVerticalForCategory(view.category);
    final tint = world?.color ?? colors.accent;
    final deep = Color.lerp(tint, Colors.black, 0.3)!;
    final worldLabel = world?.label ?? 'Marketplace';
    final initial = view.name.trim().isEmpty
        ? '?'
        : view.name.trim().substring(0, 1).toUpperCase();
    const logo = 44.0;
    const band = 62.0;

    return Semantics(
      button: true,
      label: '${view.name}, $worldLabel',
      excludeSemantics: true,
      child: ScaleTap(
        key: ValueKey('home-view-${view.bizId}'),
        onTap: () {
          AzamanHaptics.nav();
          context.push(AzRoutes.businessProfile(view.bizId));
        },
        child: SizedBox(
          width: HomeRecentlyViewed.cardWidth,
          height: HomeRecentlyViewed.cardHeight,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: colors.card,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(40),
                side: BorderSide(color: colors.border.withValues(alpha: 0.7)),
              ),
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(40),
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: band,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [tint, deep],
                        ),
                      ),
                      child: Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Icon(
                            world == null
                                ? HugeIconsSolid.store01
                                : homeVerticalIcon(world),
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    top: band - logo / 2,
                    child: Container(
                      width: logo,
                      height: logo,
                      decoration: ShapeDecoration(
                        color: colors.card,
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(logo * 0.5),
                          side: BorderSide(color: colors.card, width: 3),
                        ),
                      ),
                      child: ClipPath(
                        clipper: ShapeBorderClipper(
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(logo * 0.5),
                          ),
                        ),
                        child: view.logoUrl == null
                            ? Center(
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    color: tint,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              )
                            : AzamanNetworkImage(
                                imageUrl: view.logoUrl!,
                                fit: BoxFit.cover,
                                width: logo,
                                height: logo,
                                errorWidget: (_, __, ___) => Center(
                                  child: Text(
                                    initial,
                                    style: TextStyle(
                                      color: tint,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          view.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          worldLabel,
                          maxLines: 1,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyViews extends StatelessWidget {
  const _EmptyViews({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('home-recent-views-empty'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AzSpace.lg,
        vertical: AzSpace.md,
      ),
      decoration: ShapeDecoration(
        color: colors.card.withValues(alpha: 0.5),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(40),
          side: BorderSide(color: colors.border.withValues(alpha: 0.8)),
        ),
      ),
      child: Row(
        children: [
          Icon(HugeIconsStroke.clock01, size: 20, color: colors.textPrimary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Places you open will show up here.',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

List<RecentView> _demoViews() {
  final now = DateTime.now();
  return [
    RecentView(
      bizId: 'BIZ-REST-001',
      name: "Chef Abby's",
      category: 'FOOD_BEVERAGE',
      viewedAt: now,
    ),
    RecentView(
      bizId: 'BIZ-HOTEL-001',
      name: 'Coastline Suites',
      category: 'HOSPITALITY',
      viewedAt: now,
    ),
    RecentView(
      bizId: 'BIZ-RETAIL-001',
      name: 'Mr. Price',
      category: 'RETAIL',
      viewedAt: now,
    ),
  ];
}
