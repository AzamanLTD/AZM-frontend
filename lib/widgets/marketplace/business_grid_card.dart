// =============================================================================
// AZAMAN — MARKETPLACE GRID CARDS (owner reference, Dec 2026)
//
// The Marketplace list is a varied grid of profile cards:
//
//   • [BusinessGridCard] — the compact card, two per row: a cover inset at
//     the top with its own rounded corners, the squircle logo overlapping
//     the cover's bottom-left edge, the name with the icon-only category
//     mark beside it, a bookmark button, a muted subtitle, a small stats
//     box (rating, open status) and a full-width "Open" stadium button.
//   • [BusinessBannerCard] — the full-bleed banner that spans both
//     columns: the cover fills the card under a colour gradient, the
//     bookmark is glass, the stats box a translucent outline.
//
// Banners ([marketplaceGridRows]): an Azaman admin features a business
// (`featured: true` on the search payload, AZM-backend #448) and it is drawn
// as a full-width banner; every other business is a compact card. A banner
// that comes up while a pair is half full waits until that pair is complete,
// so no card is left alone in a row. An older server sends no `featured` at
// all: the grid then keeps its steady rhythm (every 5th business — two
// pairs, then a banner). Otherwise the order of results is kept.
//
// Real data only:
//   • the cover is the business's own cover/banner image; without one the
//     cover is a gradient of the category colour — never a stock photo;
//   • the rating shows only when the server sent real reviews (a rating
//     with reviewCount > 0); otherwise it is hidden, never "0.0";
//   • open status shows only when the operating hours are known, as an
//     icon + "Open"/"Closed" — no coloured status dot;
//   • the bookmark rides the durable bookmark seam ([isBusinessSaved] /
//     [toggleBusinessSaved], AZM-backend PR #370): a rejected toggle rolls
//     back and says so.
//
// Opening: tapping the card, or its "Open" button, pushes the real
// /business/:bizId route. The card's cover and logo are Heroes tagged
// like the storefront header ('biz-cover-<id>' / 'biz-logo-<id>'), so they
// fly into the store. Hero flights only run between PageRoutes, which is
// why this is a route push and not an OpenContainer (its ModalRoute never
// starts a Hero flight). A business that shows twice on the page gets the
// Heroes only on its first card, so every tag stays unique.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/server_bookmarks_provider.dart'
    show isBusinessSaved, toggleBusinessSaved;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';
import 'package:azaman/widgets/marketplace/business_result_card.dart'
    show kBusinessAvatarCornerRatio;
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show storefrontCoverHeroTag, storefrontLogoHeroTag;

// ── Layout rhythm ────────────────────────────────────────────────────────────

/// One row of the grid: a full-width banner, or one/two compact cards.
class MarketplaceGridRow {
  const MarketplaceGridRow.banner(
    BusinessProfile business, {
    this.withoutHero = const {},
  }) : banner = business,
       cards = const [];
  const MarketplaceGridRow.pair(this.cards, {this.withoutHero = const {}})
    : banner = null;

  final BusinessProfile? banner;
  final List<BusinessProfile> cards;

  /// Business ids in this row that already have their Heroes on an earlier
  /// card of the page; these cards render without Hero so tags stay unique.
  final Set<String> withoutHero;

  bool heroFor(BusinessProfile b) => !withoutHero.contains(b.id);

  bool get isBanner => banner != null;
}

/// Without a `featured` flag on the payload (an older server), every
/// [kBannerEvery]th business is a banner.
const int kBannerEvery = 5;

/// Lays [businesses] out in order, two cards per row. Banners are the
/// businesses with `featured == true` when the payload carries the flag
/// (any business with `featured` non-null); otherwise every
/// [kBannerEvery]th business. A banner reached mid-pair is placed right
/// after that pair. A trailing odd card sits alone in its row (half width).
/// A business listed twice (e.g. a banner and a grid card) gets its Heroes
/// only on the first card.
List<MarketplaceGridRow> marketplaceGridRows(List<BusinessProfile> businesses) {
  final flagged = businesses.any((b) => b.featured != null);
  final rows = <MarketplaceGridRow>[];
  final heroed = <String>{};
  var pending = <BusinessProfile>[];
  var pendingNoHero = <String>{};
  // Banners reached while a pair is half full; placed after that pair.
  final waiting = <MarketplaceGridRow>[];
  void flush() {
    if (pending.isNotEmpty) {
      rows.add(MarketplaceGridRow.pair(pending, withoutHero: pendingNoHero));
      pending = <BusinessProfile>[];
      pendingNoHero = <String>{};
    }
    rows.addAll(waiting);
    waiting.clear();
  }

  for (var i = 0; i < businesses.length; i++) {
    final b = businesses[i];
    final hero = heroed.add(b.id);
    final banner = flagged ? b.featured == true : (i + 1) % kBannerEvery == 0;
    if (banner) {
      final row = MarketplaceGridRow.banner(
        b,
        withoutHero: hero ? const {} : {b.id},
      );
      if (pending.isEmpty) {
        rows.add(row);
      } else {
        waiting.add(row);
      }
      continue;
    }
    pending.add(b);
    if (!hero) pendingNoHero.add(b.id);
    if (pending.length == 2) flush();
  }
  flush();
  return rows;
}

/// Hero tag of a business's cover: the storefront header's own tag, so the
/// card's cover flies into the store.
String gridCoverHeroTag(String businessId) =>
    storefrontCoverHeroTag(businessId);

/// Hero tag of a business's logo: the storefront header's own tag.
String gridLogoHeroTag(String businessId) => storefrontLogoHeroTag(businessId);

Widget _maybeHero({
  required bool enabled,
  required String tag,
  required Widget child,
}) => enabled ? Hero(tag: tag, child: child) : child;

// ── Shared facts ─────────────────────────────────────────────────────────────

/// The shortest true one-line subtitle: "Following" for a followed
/// business, otherwise a real inventory count or what the shop offers.
/// Short enough to fit a compact card at 360 wide without truncating.
String businessGridSubtitle(BusinessProfile business, {required bool follows}) {
  if (follows) return 'Following';
  final products = business.products;
  switch (business.category) {
    case 'FOOD_BEVERAGE':
      return products.isNotEmpty
          ? '${products.length} on the menu'
          : 'See the menu';
    case 'REAL_ESTATE':
    case 'HOSPITALITY':
      return 'Rooms & prices';
    case 'LOGISTICS':
      return 'Trips & seats';
    default:
      return products.isNotEmpty
          ? '${products.length} product${products.length == 1 ? '' : 's'}'
          : 'No products yet';
  }
}

/// The rating, only when the server sent real reviews; null otherwise.
String? businessGridRating(BusinessProfile business) {
  if (business.reviewCount <= 0 || business.averageRating <= 0) return null;
  return business.averageRating.toStringAsFixed(1);
}

/// The open-status stat: a value ("Open" / "Closed") over a caption.
class BusinessGridOpenStat {
  const BusinessGridOpenStat(this.value, this.caption);

  final String value;
  final String caption;
}

const _kDayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// Parses one "HH:mm" / "h:mm AM" time; null when it cannot be read.
({int hour, int minute})? _parseClock(String raw) {
  var t = raw.toUpperCase().trim();
  final pm = t.contains('PM');
  final am = t.contains('AM');
  t = t.replaceAll(RegExp(r'[AP]M'), '').trim();
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t);
  if (m == null) return null;
  var hour = int.parse(m.group(1)!);
  final minute = int.parse(m.group(2)!);
  if (pm && hour < 12) hour += 12;
  if (am && hour == 12) hour = 0;
  if (hour > 23 || minute > 59) return null;
  return (hour: hour, minute: minute);
}

/// A day's "open-close" range from the hours map; null when unknown.
({DateTime open, DateTime close})? _dayRange(
  Map<String, dynamic> hours,
  DateTime day,
) {
  final range = hours[_kDayKeys[day.weekday - 1]]?.toString();
  if (range == null || range.isEmpty) return null;
  final parts = range.split('-');
  if (parts.length != 2) return null;
  final o = _parseClock(parts[0]);
  final c = _parseClock(parts[1]);
  if (o == null || c == null) return null;
  return (
    open: DateTime(day.year, day.month, day.day, o.hour, o.minute),
    close: DateTime(day.year, day.month, day.day, c.hour, c.minute),
  );
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The open-status stat from the business's own operating hours; null when
/// today's hours are unknown. Times come only from those hours, never
/// invented:
///   • open: "Open" / "Until 22:00", or "Closes soon" within the hour;
///   • closed before opening: "Closed" / "Opens 08:00";
///   • closed after closing: "Closed" / "Opens 08:00 tomorrow" when
///     tomorrow's hours are known, otherwise "Today".
BusinessGridOpenStat? businessGridOpenStat(
  BusinessProfile business, {
  DateTime? now,
}) {
  if (business.locations.isEmpty) return null;
  final hours = business.locations.first.operatingHours;
  if (hours == null || hours.isEmpty) return null;
  final at = now ?? DateTime.now();
  final today = _dayRange(hours, at);
  if (today == null) return null;
  if (at.isBefore(today.open)) {
    return BusinessGridOpenStat('Closed', 'Opens ${_clock(today.open)}');
  }
  if (at.isAfter(today.close)) {
    final tomorrow = _dayRange(hours, at.add(const Duration(days: 1)));
    return BusinessGridOpenStat(
      'Closed',
      tomorrow == null ? 'Today' : 'Opens ${_clock(tomorrow.open)} tomorrow',
    );
  }
  if (today.close.difference(at).inMinutes <= 60) {
    return const BusinessGridOpenStat('Open', 'Closes soon');
  }
  return BusinessGridOpenStat('Open', 'Until ${_clock(today.close)}');
}

/// True when the card has at least one real stat to show.
bool businessGridHasStats(BusinessProfile business) =>
    businessGridRating(business) != null ||
    businessGridOpenStat(business) != null;

String? _coverUrl(BusinessProfile b) {
  final cover = b.coverImageUrl;
  if (cover != null && cover.isNotEmpty) return cover;
  if (b.showcaseUrls.isNotEmpty) return b.showcaseUrls.first;
  return null;
}

String? _logoUrl(BusinessProfile b) {
  final logo = b.logoUrl;
  if (logo != null && logo.isNotEmpty) return logo;
  return null;
}

/// The card fill on the Marketplace's lower area: white with dark ink in
/// light mode; near-black touched by the chosen card colour in dark mode.
Color businessGridCardFill(bool isDark, BalanceCardVariant variant) {
  if (!isDark) return const Color(0xFFFFFFFF);
  return Color.alphaBlend(
    kCardPalettes[variant]!.bright.withValues(alpha: 0.07),
    const Color(0xFF141414),
  );
}

/// Builds the shop page for [business]. Injectable so tests can observe
/// it; when null, the card pushes the real /business/:bizId route.
typedef ShopPageBuilder = Widget Function(BusinessProfile business);

// ── The opener ───────────────────────────────────────────────────────────────

/// Opens [business]'s shop on a PageRoute so the cover and logo Heroes fly
/// into the storefront header: the real /business/:bizId route when a
/// GoRouter is present (the URL updates too), otherwise a fade route of the
/// same BusinessProfileScreen. [shopBuilder] overrides the page (tests).
void openBusinessShop(
  BuildContext context,
  BusinessProfile business, {
  ShopPageBuilder? shopBuilder,
}) {
  AzamanHaptics.nav();
  if (shopBuilder == null && GoRouter.maybeOf(context) != null) {
    context.push('/business/${business.bizId}');
    return;
  }
  final build =
      shopBuilder ??
      (BusinessProfile b) => BusinessProfileScreen(bizId: b.bizId);
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) => build(business),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

class _ShopOpener extends StatelessWidget {
  const _ShopOpener({
    required this.business,
    required this.radius,
    required this.fill,
    required this.shopBuilder,
    required this.builder,
  });

  final BusinessProfile business;
  final double radius;
  final Color fill;
  final ShopPageBuilder? shopBuilder;
  final Widget Function(BuildContext context, VoidCallback open) builder;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: ValueKey('business-grid-surface-${business.bizId}'),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Builder(
          builder: (context) => builder(
            context,
            () => openBusinessShop(context, business, shopBuilder: shopBuilder),
          ),
        ),
      ),
    );
  }
}

// ── Small parts ──────────────────────────────────────────────────────────────

class _Cover extends StatelessWidget {
  const _Cover({required this.business, required this.cat});

  final BusinessProfile business;
  final BusinessCategory cat;

  @override
  Widget build(BuildContext context) {
    final url = _coverUrl(business);
    final gradient = DecoratedBox(
      key: ValueKey('business-grid-cover-gradient-${business.bizId}'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(cat.color, const Color(0xFFFFFFFF), 0.12)!,
            Color.lerp(cat.color, const Color(0xFF000000), 0.45)!,
          ],
        ),
      ),
      child: Align(
        alignment: const Alignment(0.85, -0.4),
        child: Icon(
          cat.icon,
          size: 54,
          color: const Color(0xFFFFFFFF).withValues(alpha: 0.16),
        ),
      ),
    );
    if (url == null) return gradient;
    return AzamanNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, __) => gradient,
      errorWidget: (_, __, ___) => gradient,
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({
    required this.business,
    required this.cat,
    required this.size,
    required this.edge,
    required this.ringColor,
  });

  final BusinessProfile business;
  final BusinessCategory cat;
  final double size;

  /// The thin edge that separates the logo from the cover (card fill).
  final Color edge;

  /// The active-story hairline colour.
  final Color ringColor;

  @override
  Widget build(BuildContext context) {
    final url = _logoUrl(business);
    final radius = size * kBusinessAvatarCornerRatio;
    final placeholder = ColoredBox(
      color: Color.alphaBlend(
        cat.color.withValues(alpha: 0.18),
        const Color(0xFFFFFFFF),
      ),
      child: Center(
        child: Icon(cat.icon, size: size * 0.45, color: cat.color),
      ),
    );
    final story = business.storyState;
    final hasStory = story != null && story.hasActiveStory;
    // No band: the logo sits on the cover edge with a 1.5dp hairline in
    // the card colour, which turns into the accent while a story is active.
    return Container(
      key: ValueKey('business-grid-logo-${business.bizId}'),
      decoration: BoxDecoration(
        color: edge,
        borderRadius: BorderRadius.circular(radius + kGridLogoHairline),
        border: Border.all(
          color: hasStory ? ringColor : edge,
          width: kGridLogoHairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: url == null
              ? placeholder
              : AzamanNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => placeholder,
                  errorWidget: (_, __, ___) => placeholder,
                ),
        ),
      ),
    );
  }
}

/// The logo's only edge: a hairline, never a band.
const double kGridLogoHairline = 1.5;

/// The name with the icon-only category mark right after it.
class _NameLine extends StatelessWidget {
  const _NameLine({
    required this.business,
    required this.cat,
    required this.color,
    required this.fontSize,
    required this.markOnDark,
  });

  final BusinessProfile business;
  final BusinessCategory cat;
  final Color color;
  final double fontSize;
  final bool markOnDark;

  @override
  Widget build(BuildContext context) {
    final ink = markOnDark
        ? Color.lerp(cat.color, const Color(0xFFFFFFFF), 0.15)!
        : Color.lerp(cat.color, const Color(0xFF15181C), 0.3)!;
    return Row(
      children: [
        Flexible(
          child: Text(
            business.businessName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: color,
              height: 1.15,
              letterSpacing: -0.2,
            ),
          ),
        ),
        if (cat.wire != 'OTHER') ...[
          const SizedBox(width: 4),
          Semantics(
            key: ValueKey('business-category-tag-${business.bizId}'),
            label: 'Category: ${cat.label}',
            child: Icon(cat.icon, size: fontSize * 0.85, color: ink),
          ),
        ],
      ],
    );
  }
}

class _BookmarkButton extends ConsumerWidget {
  const _BookmarkButton({
    required this.business,
    required this.size,
    required this.glass,
    required this.fill,
    required this.ink,
  });

  final BusinessProfile business;
  final double size;
  final bool glass;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = isBusinessSaved(ref, business);
    final icon = Icon(
      saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
      size: size * 0.5,
      color: ink,
    );
    return Semantics(
      button: true,
      toggled: saved,
      label: saved ? 'Remove bookmark' : 'Bookmark',
      child: GestureDetector(
        key: ValueKey('business-grid-bookmark-${business.bizId}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AzamanHaptics.toggle();
          toggleBusinessSaved(context, ref, business);
        },
        child: glass
            ? AzGlassSurface(
                tier: AzGlassTier.frosted,
                castShadow: false,
                width: size,
                height: size,
                borderRadius: BorderRadius.circular(size / 2),
                child: Center(child: icon),
              )
            : Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
                child: icon,
              ),
      ),
    );
  }
}

/// The stats box: up to two items, each an icon + value over a caption.
/// Rating and open status are each shown only when known.
class _Stats extends StatelessWidget {
  const _Stats({
    required this.business,
    required this.ink,
    required this.muted,
    required this.outline,
    this.fill,
  });

  final BusinessProfile business;
  final Color ink;
  final Color muted;
  final Color outline;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final rating = businessGridRating(business);
    final open = businessGridOpenStat(business);
    final items = <Widget>[
      if (rating != null)
        _StatItem(
          key: ValueKey('business-grid-rating-${business.bizId}'),
          icon: Icons.star_rounded,
          iconColor: const Color(0xFFF5B301),
          value: rating,
          caption: business.reviewCount == 1
              ? '1 review'
              : '${business.reviewCount} reviews',
          ink: ink,
          muted: muted,
        ),
      if (open != null)
        _StatItem(
          key: ValueKey('business-grid-open-${business.bizId}'),
          icon: Icons.schedule_rounded,
          iconColor: muted,
          value: open.value,
          caption: open.caption,
          ink: ink,
          muted: muted,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      key: ValueKey('business-grid-stats-${business.bizId}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: outline, width: 1),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 22,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                color: outline,
              ),
            Expanded(child: items[i]),
          ],
        ],
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.caption,
    required this.ink,
    required this.muted,
  });

  final IconData icon;
  final Color iconColor;
  final String value;
  final String caption;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: iconColor),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 9.5, color: muted),
        ),
      ],
    );
  }
}

class _OpenButton extends StatelessWidget {
  const _OpenButton({
    required this.business,
    required this.label,
    required this.fill,
    required this.ink,
    required this.onTap,
    required this.height,
  });

  final BusinessProfile business;
  final String label;
  final Color fill;
  final Color ink;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label ${business.businessName}',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('business-grid-open-button-${business.bizId}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
        ),
      ),
    );
  }
}

bool _follows(WidgetRef ref, BusinessProfile business) {
  final following = ref.watch(followingListProvider).valueOrNull ?? const [];
  return following.any(
    (f) => f['businessProfileId']?.toString() == business.id,
  );
}

// ── The compact card (two per row) ───────────────────────────────────────────

/// Card radius of the compact card.
const double kGridCardRadius = 22;

class BusinessGridCard extends ConsumerWidget {
  const BusinessGridCard({
    super.key,
    required this.business,
    this.shopBuilder,
    this.hero = true,
  });

  final BusinessProfile business;
  final ShopPageBuilder? shopBuilder;

  /// Whether this card carries the cover/logo Heroes (false for a repeat).
  final bool hero;

  static const double coverHeight = 78;
  static const double logoSize = 40;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final fill = businessGridCardFill(dark, theme.cardVariant);
    final ink = dark ? const Color(0xFFFFFFFF) : const Color(0xFF15181C);
    final muted = dark ? const Color(0x99FFFFFF) : const Color(0xFF6B7280);
    final outline = dark ? const Color(0x1FFFFFFF) : const Color(0xFFE6E8EC);
    final cat = BusinessCategories.fromWire(business.category);
    final hasStats = businessGridHasStats(business);

    return _ShopOpener(
      business: business,
      radius: kGridCardRadius,
      fill: fill,
      shopBuilder: shopBuilder,
      builder: (context, open) => Semantics(
        container: true,
        child: GestureDetector(
          key: ValueKey('business-grid-card-${business.bizId}'),
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cover with its own rounded corners; the logo overlaps
                // its bottom-left edge.
                SizedBox(
                  height: coverHeight + logoSize / 2,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: coverHeight,
                        child: _maybeHero(
                          enabled: hero,
                          tag: gridCoverHeroTag(business.id),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              kGridCardRadius - 5,
                            ),
                            child: _Cover(business: business, cat: cat),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 7,
                        bottom: 0,
                        child: _maybeHero(
                          enabled: hero,
                          tag: gridLogoHeroTag(business.id),
                          child: _Logo(
                            business: business,
                            cat: cat,
                            size: logoSize,
                            edge: fill,
                            ringColor: theme.colors.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // With no rating and no hours, centre the name block in
                // the space the row gives this card instead of a blank gap.
                if (!hasStats) const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(7, 6, 5, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _NameLine(
                              business: business,
                              cat: cat,
                              color: ink,
                              fontSize: 13.5,
                              markOnDark: dark,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              businessGridSubtitle(
                                business,
                                follows: _follows(ref, business),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, color: muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      _BookmarkButton(
                        business: business,
                        size: 28,
                        glass: false,
                        fill: dark
                            ? const Color(0x1AFFFFFF)
                            : const Color(0xFFF1F2F4),
                        ink: ink,
                      ),
                    ],
                  ),
                ),
                if (hasStats) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _Stats(
                      business: business,
                      ink: ink,
                      muted: muted,
                      outline: outline,
                    ),
                  ),
                ],
                // Rows of cards share one height; the button stays at
                // the bottom whatever the stats box shows.
                const Spacer(),
                const SizedBox(height: 8),
                _OpenButton(
                  business: business,
                  label: 'Open',
                  fill: dark
                      ? const Color(0xFFFFFFFF)
                      : const Color(0xFF15181C),
                  ink: dark ? const Color(0xFF15181C) : const Color(0xFFFFFFFF),
                  onTap: open,
                  height: 34,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── The full-bleed banner (spans both columns) ───────────────────────────────

const double kGridBannerRadius = 26;
const double kGridBannerHeight = 216;

class BusinessBannerCard extends ConsumerWidget {
  const BusinessBannerCard({
    super.key,
    required this.business,
    this.shopBuilder,
    this.hero = true,
  });

  final BusinessProfile business;
  final ShopPageBuilder? shopBuilder;

  /// Whether this card carries the cover/logo Heroes (false for a repeat).
  final bool hero;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final cat = BusinessCategories.fromWire(business.category);
    const ink = Color(0xFFFFFFFF);
    const muted = Color(0xCCFFFFFF);
    final tint = Color.lerp(cat.color, const Color(0xFF000000), 0.55)!;

    return _ShopOpener(
      business: business,
      radius: kGridBannerRadius,
      fill: tint,
      shopBuilder: shopBuilder,
      builder: (context, open) => Semantics(
        container: true,
        child: GestureDetector(
          key: ValueKey('business-grid-banner-${business.bizId}'),
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: SizedBox(
            height: kGridBannerHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _maybeHero(
                  enabled: hero,
                  tag: gridCoverHeroTag(business.id),
                  child: _Cover(business: business, cat: cat),
                ),
                // The colour gradient over the photo: clear at the top,
                // the category's deep tone at the bottom, so white text
                // always reads.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        tint.withValues(alpha: 0.0),
                        tint.withValues(alpha: 0.55),
                        tint.withValues(alpha: 0.94),
                      ],
                      stops: const [0.15, 0.5, 1.0],
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: _BookmarkButton(
                    business: business,
                    size: 34,
                    glass: true,
                    fill: const Color(0x33FFFFFF),
                    ink: ink,
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 14,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _maybeHero(
                            enabled: hero,
                            tag: gridLogoHeroTag(business.id),
                            child: _Logo(
                              business: business,
                              cat: cat,
                              size: 46,
                              edge: const Color(0x33FFFFFF),
                              ringColor: theme.colors.accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _NameLine(
                                  business: business,
                                  cat: cat,
                                  color: ink,
                                  fontSize: 17,
                                  markOnDark: true,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  businessGridSubtitle(
                                    business,
                                    follows: _follows(ref, business),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: _Stats(
                              business: business,
                              ink: ink,
                              muted: muted,
                              outline: const Color(0x40FFFFFF),
                              fill: const Color(0x14FFFFFF),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 120,
                            child: _OpenButton(
                              business: business,
                              label: 'Open market',
                              fill: const Color(0xFFFFFFFF),
                              ink: const Color(0xFF15181C),
                              onTap: open,
                              height: 38,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One grid row, laid out: a banner, or two equal-height columns.
class MarketplaceGridRowView extends StatelessWidget {
  const MarketplaceGridRowView({
    super.key,
    required this.row,
    this.shopBuilder,
    this.gap = 10,
  });

  final MarketplaceGridRow row;
  final ShopPageBuilder? shopBuilder;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (row.isBanner) {
      return BusinessBannerCard(
        key: ValueKey(row.banner!.bizId),
        business: row.banner!,
        shopBuilder: shopBuilder,
        hero: row.heroFor(row.banner!),
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(
              child: i < row.cards.length
                  ? BusinessGridCard(
                      key: ValueKey(row.cards[i].bizId),
                      business: row.cards[i],
                      shopBuilder: shopBuilder,
                      hero: row.heroFor(row.cards[i]),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }
}
