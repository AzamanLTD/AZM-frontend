// =============================================================================
// STOREFRONT FRAME — what a shop looks like when a member opens it.
//
// The page is two-toned like Home:
//   • the UPPER panel follows the mode (white in light, near-black in dark)
//     and holds a compact identity: the store photo, its squircle logo,
//     name, category tag, rating and opening status, and a short row of
//     actions (bills, info, reviews, the vertical's own booking route);
//   • the LOWER area follows the member's card colour and holds the store's
//     own experience — the restaurant's menu book and order tray, the
//     retail shelf, the hotel's rooms — chosen by BusinessProfileScreen.
//
// Header and experience scroll together; the experience sizes itself (the
// menu book keeps its natural proportion rather than being squeezed).
//
// Everything that used to live behind the old draggable sheet (about, hours,
// address, contact, locations, loyalty, save, show less) sits in one Info
// sheet. The logo keeps the profile dial (ProfileJoystick): drag up for the
// full catalog, down for the story, right to save, left to show less; hold
// opens the Info sheet.
//
// The bottom of the screen belongs to the app's contextual nav band, so the
// lower area keeps clear of it, and the tray (this store's cart) floats just
// above it.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart'
    show StoryScoopClipper;
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/server_social_proof_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/business_result_card.dart'
    show OpenStatus, currentOpenStatus;
import 'package:azaman/widgets/marketplace/profile_joystick.dart';
import 'package:azaman/widgets/marketplace/profile_joystick_delegates.dart';
import 'package:azaman/widgets/marketplace/restaurant_tray_rail.dart';
import 'package:azaman/widgets/marketplace/eat_order_bag.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart'
    show NavScrollCompression;
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/az_fit_text.dart';

/// The two tones of the store page, from the member's mode and card colour
/// (the same sources as Home's two-tone layout).
class StorefrontTones {
  final AzamanColors upper;
  final Color upperFill;
  final AzamanColors lower;
  final Color lowerFill;
  final AzamanCardPalette palette;

  const StorefrontTones({
    required this.upper,
    required this.upperFill,
    required this.lower,
    required this.lowerFill,
    required this.palette,
  });

  factory StorefrontTones.of(ThemeProvider theme) {
    final upper = homePanelColors(theme);
    return StorefrontTones(
      upper: upper,
      upperFill: upper.background,
      lower: homeLowerColors(theme),
      lowerFill: homeLowerFill(theme.colors.isDark, theme.cardVariant),
      palette: kCardPalettes[theme.cardVariant]!,
    );
  }
}

/// A quick action in the header row.
class StorefrontAction {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;
  final bool alert;

  const StorefrontAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
    this.alert = false,
  });
}

class StorefrontFrame extends ConsumerWidget {
  final bool compactCover;
  final Color? componentBackground;

  /// A published layout supplies its own cover. Some layouts also print
  /// the business name on that cover, while others lead with a product.
  final Color? headerBackground;
  final bool namesStore;
  bool get designed => headerBackground != null;
  final BusinessProfile business;

  /// Banner priority is resolved by the caller (showcase → cover → logo →
  /// null for the card-colour fallback).
  final String? bannerUrl;
  final List<BusinessLocation> locations;
  final bool isFollowing;
  final bool isBookmarked;
  final bool hasCatalog;
  final String catalogLabel;

  /// The store's experience, built with the LOWER area's colours.
  final Widget Function(BuildContext context, AzamanColors colors) bodyBuilder;

  /// The header's quick actions (the vertical's booking route, bills,
  /// reviews …). The Info action is added by the frame.
  final List<StorefrontAction> actions;

  /// A vertical that lays its experience out as slivers (the restaurant's
  /// sections) gets the collapsing page: the cover header scrolls away into
  /// a pinned bar ([compactSubtitle] under the store's name), [pinnedBuilder]
  /// pins under that bar, and the header always settles fully open or fully
  /// collapsed. Built with the LOWER area's colours.
  final List<Widget> Function(BuildContext context, AzamanColors colors)?
  sliverBodyBuilder;
  final Widget Function(BuildContext context, AzamanColors colors)?
  pinnedBuilder;
  final String? compactSubtitle;

  /// Lets a vertical scroll its own content into view under the pinned bars.
  final ScrollController? scrollController;

  /// Shown inside the Info sheet when the store has a loyalty programme.
  final Widget? loyalty;

  /// Whether this store's cart lines float as a tray above the nav band.
  final bool showTray;
  final String trayLabel;

  /// The floating tray's glyph.
  final IconData trayIcon;
  final bool floatingBag;

  final VoidCallback? onBack;
  final VoidCallback? onToggleFollow;
  final VoidCallback? onToggleBookmark;
  final VoidCallback? onShare;
  final VoidCallback? onOpenCatalog;
  final VoidCallback? onOpenReviews;
  final VoidCallback? onOpenLocations;
  final VoidCallback? onOpenCart;
  final void Function(String url)? onLaunch;

  const StorefrontFrame({
    this.compactCover = false,
    this.componentBackground,
    this.headerBackground,
    this.namesStore = false,
    super.key,
    required this.business,
    required this.bannerUrl,
    required this.bodyBuilder,
    this.locations = const [],
    this.isFollowing = false,
    this.isBookmarked = false,
    this.hasCatalog = false,
    this.catalogLabel = 'Products',
    this.actions = const [],
    this.sliverBodyBuilder,
    this.pinnedBuilder,
    this.compactSubtitle,
    this.scrollController,
    this.loyalty,
    this.showTray = true,
    this.floatingBag = false,
    this.trayLabel = 'Cart',
    this.trayIcon = HugeIconsStroke.shoppingBag01,
    this.onBack,
    this.onToggleFollow,
    this.onToggleBookmark,
    this.onShare,
    this.onOpenCatalog,
    this.onOpenReviews,
    this.onOpenLocations,
    this.onOpenCart,
    this.onLaunch,
  });

  /// Room the app's contextual nav band takes at the bottom of the screen.
  static double bandClearance(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return (bottom > 0 ? bottom + AzSpace.sm : AzSpace.lg) +
        NavScrollCompression.expandedHeight +
        AzSpace.md;
  }

  /// Extra room kept under the experience while the tray is showing.
  static const double trayReserve = 60;

  /// The logo's cut-out against the cover — a hairline, never a frame.
  static const double logoHairline = 1.5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final base = StorefrontTones.of(theme);
    final paper = componentBackground;
    final headerFill = headerBackground;
    AzamanColors on(Color fill) => ThemeProvider.getColors(
      ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
          ? AzamanTheme.dark
          : AzamanTheme.light,
    );
    final tones = StorefrontTones(
      upper: headerFill == null ? base.upper : on(headerFill),
      upperFill: headerFill ?? base.upperFill,
      lower: paper == null ? base.lower : on(paper),
      lowerFill: paper ?? base.lowerFill,
      palette: base.palette,
    );
    if (showTray && (floatingBag || trayIcon == HugeIconsStroke.restaurant01)) {
      ref.watch(latestDishProvider);
    }
    final cart = ref.watch(cartProvider);
    final trayVisible =
        showTray &&
        !cart.isEmpty &&
        cart.businessProfileId == business.id &&
        onOpenCart != null;
    final clearance = bandClearance(context);
    final floating = floatingBag || trayIcon == HugeIconsStroke.restaurant01;
    final bottomPad =
        clearance + (trayVisible ? (floating ? 114.0 : trayReserve) : 0.0);

    final header = _Header(
      frame: this,
      tones: tones,
      onOpenInfo: () => _openInfo(context, ref, tones),
    );

    final page = _CollapsingPage(
      frame: this,
      tones: tones,
      header: header,
      bottomPad: bottomPad,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: tones.upper.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: tones.upperFill,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Below the upper panel the page is the lower tone, so an
            // over-scroll or a short header never shows a seam.
            Positioned.fill(
              top: MediaQuery.sizeOf(context).height * 0.5,
              child: ColoredBox(color: tones.lowerFill),
            ),
            page,
            if (showTray && onOpenCart != null)
              Positioned(
                left: AzSpace.md,
                right: AzSpace.md,
                bottom: clearance + AzSpace.xs,
                top: floating ? MediaQuery.paddingOf(context).top + 76 : null,
                child: trayVisible
                    ? RestaurantTrayRail(
                        key: const Key('storefront-tray'),
                        label: trayLabel,
                        floating: floating,
                        compact: true,
                        icon: trayIcon,
                        onOpen: onOpenCart!,
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }

  // ── Info sheet ─────────────────────────────────────────────────────────────

  BusinessLocation? get _primaryLocation {
    if (locations.isEmpty) return null;
    return locations.firstWhere(
      (l) => l.isPrimary,
      orElse: () => locations.first,
    );
  }

  void _openInfo(BuildContext context, WidgetRef ref, StorefrontTones tones) {
    AzamanHaptics.nav();
    AzamanSheet.showPanel<void>(
      context,
      builder: (sheetContext, scrollController) => _InfoSheet(
        frame: this,
        colors: ref.read(themeProvider).colors,
        scrollController: scrollController,
        primaryLocation: _primaryLocation,
        onShowLess: () => openJoystickShowLessConfirm(context, ref, business),
        onReport: () => reportStore(context, business),
      ),
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────────

class _Header extends ConsumerWidget {
  const _Header({
    required this.frame,
    required this.tones,
    required this.onOpenInfo,
  });

  final StorefrontFrame frame;
  final StorefrontTones tones;
  final VoidCallback onOpenInfo;

  /// The cover runs edge to edge and under the status bar, about 4:3 on a
  /// phone: the place leads the page, like the leading delivery and travel
  /// apps. (Height below the status bar.)
  double get _coverHeight => frame.compactCover ? 96 : 252;
  double get _logoSize => frame.compactCover ? 56 : 76;

  BusinessProfile get business => frame.business;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = tones.upper;
    final safeTop = MediaQuery.paddingOf(context).top;
    final actions = [
      ...frame.actions,
      StorefrontAction(
        label: 'Info',
        icon: HugeIconsStroke.informationCircle,
        onTap: onOpenInfo,
      ),
    ];

    return Padding(
      key: const Key('storefront-header'),
      padding: EdgeInsets.only(bottom: frame.designed ? 6 : AzSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (frame.designed)
            Padding(
              padding: EdgeInsets.only(top: safeTop + 4, bottom: 4),
              child: Row(
                children: [
                  _BarIcon(
                    key: const Key('storefront-back'),
                    colors: colors,
                    icon: HugeIconsStroke.arrowLeft01,
                    label: 'Back',
                    onTap: frame.onBack ?? () => Navigator.maybePop(context),
                  ),
                  _logo(context, ref, colors),
                  const SizedBox(width: 8),
                  Expanded(child: _identity(ref, colors)),
                  if (frame.onToggleFollow != null)
                    _BarIcon(
                      key: const Key('storefront-follow'),
                      colors: colors,
                      icon: frame.isFollowing
                          ? HugeIconsStroke.tick02
                          : HugeIconsStroke.userAdd01,
                      label: frame.isFollowing ? 'Following' : 'Follow',
                      onTap: frame.onToggleFollow!,
                    ),
                  if (frame.onShare != null)
                    _BarIcon(
                      key: const Key('storefront-share'),
                      colors: colors,
                      icon: HugeIconsStroke.share03,
                      label: 'Share',
                      onTap: frame.onShare!,
                    ),
                ],
              ),
            )
          else ...[
            SizedBox(
              height: _coverHeight + safeTop + 8,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    top: safeTop + 8,
                    left: AzSpace.md,
                    right: AzSpace.md,
                    height: _coverHeight,
                    child: Hero(
                      tag: storefrontCoverHeroTag(business.id),
                      child: ClipPath(
                        clipper: const StoreCoverClipper(),
                        child: _cover(colors),
                      ),
                    ),
                  ),
                  Positioned(
                    top: safeTop + 18,
                    left: AzSpace.md + 10,
                    child: _GlassButton(
                      key: const Key('storefront-back'),
                      icon: HugeIconsStroke.arrowLeft01,
                      label: 'Back',
                      onTap: frame.onBack ?? () => Navigator.maybePop(context),
                    ),
                  ),
                  Positioned(
                    top: safeTop + 18,
                    right: AzSpace.md + 10,
                    child: Row(
                      children: [
                        if (frame.onToggleFollow != null)
                          _GlassButton(
                            key: const Key('storefront-follow'),
                            icon: frame.isFollowing
                                ? HugeIconsStroke.tick02
                                : HugeIconsStroke.userAdd01,
                            label: frame.isFollowing ? 'Following' : 'Follow',
                            onTap: frame.onToggleFollow!,
                          ),
                        if (frame.onShare != null) ...[
                          const SizedBox(width: AzSpace.sm),
                          _GlassButton(
                            key: const Key('storefront-share'),
                            icon: HugeIconsStroke.share03,
                            label: 'Share',
                            onTap: frame.onShare!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Positioned(
                    left: frame.compactCover ? 88 : AzSpace.md,
                    bottom: frame.compactCover ? 32 : 0,
                    child: _logo(context, ref, colors),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                left: AzSpace.md,
                right: AzSpace.md,
                top: AzSpace.sm,
              ),
              child: _identity(ref, colors),
            ),
            const SizedBox(height: AzSpace.md),
          ],
          SizedBox(
            height: frame.compactCover ? 48 : 36,
            child: ListView.separated(
              key: const Key('storefront-actions'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
              itemCount: actions.length,
              separatorBuilder: (_, __) => const SizedBox(width: AzSpace.sm),
              itemBuilder: (_, i) =>
                  _ActionPill(action: actions[i], colors: colors),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover(AzamanColors colors) {
    final url = frame.bannerUrl ?? business.coverImageUrl;
    // No cover photo: our own scene for the vertical (an illustration; the
    // business's own photos win as soon as it has one).
    final fallback = AzVerticalArt(
      livery: business.storefrontAccent,
      operatorName: business.vehicleLettering,
      vertical: portholeVerticalForWire(business.category),
      seed: artSeedOf(business.bizId) % 6,
    );
    if (url == null || url.isEmpty || isArtUrl(url)) {
      return fallback;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        AzamanNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => fallback,
        ),
        // Keeps the glass buttons legible on bright photos.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x59000000), Color(0x00000000)],
              stops: [0, 0.55],
            ),
          ),
        ),
      ],
    );
  }

  Widget _logo(BuildContext context, WidgetRef ref, AzamanColors colors) {
    final OutlinedBorder shape = frame.compactCover
        ? ContinuousRectangleBorder(borderRadius: BorderRadius.circular(24))
        : const CircleBorder();
    final logoUrl = business.logoUrl;
    // The accent wash is translucent. Contrast depends on the card behind it.
    final surface = Color.alphaBlend(
      business.storefrontNeutral ?? colors.accentSurface,
      colors.card,
    );
    final ink =
        business.readableAccentOn(surface) ??
        (surface.computeLuminance() > .179 ? Colors.black : Colors.white);
    final face = Container(
      width: _logoSize,
      height: _logoSize,
      // No under-shadow and no thick ring: a hairline cut-out in the page
      // colour separates the logo from the cover where they overlap.
      decoration: ShapeDecoration(
        shape: shape.copyWith(
          side: BorderSide(
            color: tones.upperFill,
            width: StorefrontFrame.logoHairline,
          ),
        ),
        color: colors.card,
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: logoUrl != null && logoUrl.isNotEmpty
            ? AzamanNetworkImage(imageUrl: logoUrl, fit: BoxFit.cover)
            : ColoredBox(
                color: surface,
                child: Center(
                  child: Text(
                    _initials(business.businessName),
                    style: AzText.titleL.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
      ),
    );
    final hasActiveStory = business.storyState?.hasActiveStory == true;
    return ProfileJoystick(
      semanticLabel: 'Market shortcuts',
      semanticHint:
          'Tap to open quick actions. Drag up for '
          '${frame.catalogLabel.toLowerCase()}, down for story, '
          'right to save, left to show less. Hold for store info.',
      actions: ProfileJoystickActions(
        menu: ProfileJoystickAction(
          icon: HugeIconsStroke.menuRestaurant,
          label: frame.catalogLabel,
          onRelease: frame.hasCatalog ? frame.onOpenCatalog : null,
          unavailableLabel: 'No catalog yet',
        ),
        story: ProfileJoystickAction(
          icon: HugeIconsStroke.playCircle,
          label: 'Story',
          onRelease: hasActiveStory
              ? () => openJoystickStory(context, ref, business)
              : null,
          unavailableLabel: 'No active story',
        ),
        bookmark: ProfileJoystickAction(
          icon: frame.isBookmarked
              ? HugeIconsSolid.bookmark01
              : HugeIconsStroke.bookmark01,
          label: frame.isBookmarked ? 'Saved' : 'Save',
          onRelease: frame.onToggleBookmark,
          unavailableLabel: 'Unavailable',
        ),
        showLess: ProfileJoystickAction(
          icon: HugeIconsStroke.viewOff,
          label: 'Show less',
          onRelease: () => openJoystickShowLessConfirm(context, ref, business),
        ),
      ),
      onLongPress: onOpenInfo,
      child: Hero(tag: storefrontLogoHeroTag(business.id), child: face),
    );
  }

  Widget _identity(WidgetRef ref, AzamanColors colors) {
    final status = _openStatus();
    final proof = ref.watch(serverSocialProofProvider(business.id));
    final proofLine = proof.maybeWhen(
      data: socialProofLine,
      orElse: () => null,
    );
    return Column(
      key: const Key('storefront-identity'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!frame.namesStore)
          Row(
            children: [
              Flexible(
                child: AzFitText(
                  business.businessName,
                  largeLines: 1,
                  style: AzText.titleL.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: AzSpace.xs),
              // The category as its icon only — the same glyph the
              // marketplace card carries, no word pill.
              Tooltip(
                key: const Key('storefront-category-tag'),
                message: BusinessCategories.labelFor(business.category),
                child: Icon(
                  _verticalGlyph(business.category),
                  size: 18,
                  color:
                      business.readableAccentOn(tones.upperFill) ??
                      colors.textSecondary,
                  semanticLabel: BusinessCategories.labelFor(business.category),
                ),
              ),
              if (business.isVerified) ...[
                const SizedBox(width: AzSpace.xs),
                Icon(
                  HugeIconsSolid.checkmarkBadge01,
                  size: 16,
                  color: colors.accent,
                ),
              ],
            ],
          ),
        const SizedBox(height: AzSpace.xs),
        Wrap(
          spacing: AzSpace.sm,
          runSpacing: AzSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (business.isTesting) TestingTag(ink: colors.textPrimary),
            if (frame.namesStore && business.isVerified)
              Icon(
                HugeIconsSolid.checkmarkBadge01,
                size: 16,
                color: colors.accent,
                semanticLabel: 'Verified',
              ),
            if (business.reviewCount > 0)
              Text(
                '★ ${business.averageRating.toStringAsFixed(1)} '
                '(${business.reviewCount})',
                style: AzText.label.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (status != null)
              Text(
                status.$1,
                // Plain words, no green dot: the hours speak for themselves.
                style: AzText.label.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        if (proofLine != null) ...[
          const SizedBox(height: AzSpace.xs),
          Text(
            proofLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzText.caption.copyWith(color: colors.textSecondary),
          ),
        ],
      ],
    );
  }

  /// (label, isOpen) — null when the store publishes no hours.
  (String, bool)? _openStatus() {
    final locations = frame.locations;
    if (locations.isEmpty) return null;
    final primary = locations.firstWhere(
      (l) => l.isPrimary,
      orElse: () => locations.first,
    );
    final hours = primary.operatingHours;
    if (hours == null || hours.isEmpty) return null;
    return switch (currentOpenStatus(hours)) {
      OpenStatus.open => ('Open now', true),
      OpenStatus.closingSoon => ('Closing soon', true),
      OpenStatus.closed => ('Closed', false),
      OpenStatus.unknown => null,
    };
  }

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final second = parts.length > 1 ? parts[1].characters.first : '';
    return '$first$second'.toUpperCase();
  }
}

/// Hero tag of a store's cover photo. The marketplace card that opens the
/// store uses the same tag, so the card's cover flies into this header.
String storefrontCoverHeroTag(String businessId) => 'biz-cover-$businessId';

/// Hero tag of a store's squircle logo (see [storefrontCoverHeroTag]).
String storefrontLogoHeroTag(String businessId) => 'biz-logo-$businessId';

IconData _verticalGlyph(String? category) => switch (category) {
  'FOOD_BEVERAGE' || 'RESTAURANT' => HugeIconsStroke.restaurant01,
  'RETAIL' || 'TECHNOLOGY' => HugeIconsStroke.shoppingBag01,
  'HOSPITALITY' || 'HOTEL' || 'REAL_ESTATE' => HugeIconsStroke.hotel01,
  'LOGISTICS' || 'TRANSIT' => HugeIconsStroke.bus01,
  _ => HugeIconsStroke.store01,
};

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AzamanHaptics.nav();
          onTap();
        },
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.32),
            border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
          ),
          child: Icon(icon, size: 19, color: Colors.white),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({required this.action, required this.colors});

  final StorefrontAction action;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final primary = action.primary;
    final fg = primary
        ? (colors.isDark ? Colors.black : Colors.white)
        : (action.alert ? colors.danger : colors.textPrimary);
    final bg = primary
        ? colors.accent
        : (action.alert
              ? colors.danger.withValues(alpha: 0.10)
              : colors.softSurface);
    return Semantics(
      button: true,
      label: action.label,
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('storefront-action-${action.label}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AzamanHaptics.nav();
          action.onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
          decoration: BoxDecoration(color: bg, borderRadius: AzRadius.brPill),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(action.icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                action.label,
                style: AzText.label.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Info sheet ──────────────────────────────────────────────────────────────

class _InfoSheet extends StatelessWidget {
  const _InfoSheet({
    required this.frame,
    required this.colors,
    required this.scrollController,
    required this.primaryLocation,
    required this.onShowLess,
    required this.onReport,
  });

  final StorefrontFrame frame;
  final AzamanColors colors;
  final ScrollController scrollController;
  final BusinessLocation? primaryLocation;
  final VoidCallback onShowLess;
  final VoidCallback onReport;

  BusinessProfile get business => frame.business;

  void _closeThen(BuildContext context, VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      Text(
        business.businessName,
        style: AzText.titleL.copyWith(color: colors.textPrimary),
      ),
      const SizedBox(height: AzSpace.xxs),
      Text(
        BusinessCategories.labelFor(business.category),
        style: AzText.caption.copyWith(color: colors.textTertiary),
      ),
      const SizedBox(height: AzSpace.lg),
    ];

    final description = business.description?.trim() ?? '';
    if (description.isNotEmpty) {
      children
        ..add(_title('About'))
        ..add(
          Text(
            description,
            style: AzText.body.copyWith(
              color: colors.textSecondary,
              height: 1.45,
            ),
          ),
        )
        ..add(const SizedBox(height: AzSpace.lg));
    }

    final hours = primaryLocation?.operatingHours;
    if (hours != null && hours.isNotEmpty) {
      children
        ..add(_title('Hours'))
        ..add(
          Text(
            hours.entries
                .take(7)
                .map((e) => '${_capitalize(e.key)}  ${e.value}')
                .join('\n'),
            style: AzText.body.copyWith(
              color: colors.textSecondary,
              height: 1.5,
            ),
          ),
        )
        ..add(const SizedBox(height: AzSpace.lg));
    }

    final rows = <Widget>[];
    final address = primaryLocation?.address.isNotEmpty == true
        ? primaryLocation!.address
        : (business.address ?? '');
    if (address.isNotEmpty) {
      // No coordinates (an online-only shop) → the address shows as plain
      // text with no directions action.
      final directions = primaryLocation?.directionsUrl;
      rows.add(
        _row(
          HugeIconsStroke.location01,
          address,
          directions == null || frame.onLaunch == null
              ? null
              : () => _closeThen(context, () => frame.onLaunch!(directions)),
          trailing: directions == null ? null : 'Directions',
        ),
      );
    }
    if (frame.onOpenLocations != null && frame.locations.length > 1) {
      rows.add(
        _row(
          HugeIconsStroke.store01,
          '${frame.locations.length} locations',
          () => _closeThen(context, frame.onOpenLocations!),
        ),
      );
    }
    final phone = business.phoneNumber;
    if (phone != null && phone.isNotEmpty && frame.onLaunch != null) {
      rows.add(
        _row(
          HugeIconsStroke.call,
          phone,
          () => _closeThen(context, () => frame.onLaunch!('tel:$phone')),
        ),
      );
    }
    final email = business.contactEmail;
    if (email != null && email.isNotEmpty && frame.onLaunch != null) {
      rows.add(
        _row(
          HugeIconsStroke.mail01,
          email,
          () => _closeThen(context, () => frame.onLaunch!('mailto:$email')),
        ),
      );
    }
    final website = business.website;
    if (website != null && website.isNotEmpty && frame.onLaunch != null) {
      rows.add(
        _row(
          HugeIconsStroke.globe02,
          website,
          () => _closeThen(
            context,
            () => frame.onLaunch!(
              website.startsWith('http') ? website : 'https://$website',
            ),
          ),
        ),
      );
    }
    if (frame.onOpenReviews != null) {
      rows.add(
        _row(
          HugeIconsStroke.star,
          business.reviewCount > 0
              ? 'Reviews · ★ ${business.averageRating.toStringAsFixed(1)} '
                    '(${business.reviewCount})'
              : 'Reviews',
          () => _closeThen(context, frame.onOpenReviews!),
        ),
      );
    }
    if (frame.onToggleBookmark != null) {
      rows.add(
        _row(
          frame.isBookmarked
              ? HugeIconsSolid.bookmark01
              : HugeIconsStroke.bookmark01,
          frame.isBookmarked ? 'Saved' : 'Save this store',
          () => _closeThen(context, frame.onToggleBookmark!),
        ),
      );
    }
    rows.add(
      _row(
        HugeIconsStroke.viewOff,
        'Show less of this store',
        () => _closeThen(context, onShowLess),
      ),
    );
    rows.add(
      _row(
        HugeIconsStroke.flag01,
        'Report this store',
        () => _closeThen(context, onReport),
      ),
    );
    children.addAll(rows);

    if (frame.loyalty != null) {
      children
        ..add(const SizedBox(height: AzSpace.lg))
        ..add(frame.loyalty!);
    }

    return ListView(
      key: const Key('storefront-info-sheet'),
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(
        AzSpace.xl,
        AzSpace.sm,
        AzSpace.xl,
        AzSpace.xxxl,
      ),
      children: children,
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AzSpace.xs),
    child: Text(
      text.toUpperCase(),
      style: AzText.eyebrow.copyWith(color: colors.textTertiary),
    ),
  );

  Widget _row(
    IconData icon,
    String text,
    VoidCallback? onTap, {
    String? trailing,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AzRadius.brMd,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AzSpace.md),
        child: Row(
          children: [
            Icon(icon, size: 20, color: colors.accent),
            const SizedBox(width: AzSpace.md),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AzText.body.copyWith(color: colors.textPrimary),
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: AzText.label.copyWith(
                  color: colors.accent,
                  fontWeight: FontWeight.w800,
                ),
              )
            else if (onTap != null)
              Icon(
                HugeIconsStroke.arrowRight01,
                size: 18,
                color: colors.textTertiary,
              ),
          ],
        ),
      ),
    );
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

// ── Collapsing page ─────────────────────────────────────────────────────────

/// The page a sliver experience (the restaurant's sections) gets: the cover
/// header scrolls up into a pinned bar with the store's name, the vertical's
/// own bar pins under it, and when the finger lifts mid-way the header
/// settles fully open or fully collapsed — the page never rests half-cut.
class _CollapsingPage extends ConsumerStatefulWidget {
  const _CollapsingPage({
    required this.frame,
    required this.tones,
    required this.header,
    required this.bottomPad,
  });

  final StorefrontFrame frame;
  final StorefrontTones tones;
  final Widget header;
  final double bottomPad;

  @override
  ConsumerState<_CollapsingPage> createState() => _CollapsingPageState();
}

class _CollapsingPageState extends ConsumerState<_CollapsingPage> {
  ScrollController? _own;
  ScrollController get _controller =>
      widget.frame.scrollController ?? (_own ??= ScrollController());

  /// The banner's natural height, measured as it lays out.
  double? _maxExtent;

  void _onHeaderMeasured(double height) {
    if (_maxExtent == height) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _maxExtent != height) setState(() => _maxExtent = height);
    });
  }

  bool _settling = false;

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  double _minExtent(BuildContext context) =>
      MediaQuery.paddingOf(context).top + _CompactBar.height;

  bool _onScrollEnd(ScrollEndNotification n) {
    if (n.depth != 0 || _settling) return false;
    final max = _maxExtent;
    if (max == null || !_controller.hasClients) return false;
    final range = max - _minExtent(context);
    final offset = _controller.offset;
    if (range <= 0 || offset <= 0 || offset >= range) return false;
    final target = offset < range / 2 ? 0.0 : range;
    _settling = true;
    Future.microtask(() async {
      if (!mounted || !_controller.hasClients) return;
      await _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      _settling = false;
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame;
    final tones = widget.tones;
    final minExtent = _minExtent(context);
    final tier = azTierOf(context, ref);
    final compact = _CompactBar(
      controller: _controller,
      frame: frame,
      tones: tones,
      subtitle: frame.compactSubtitle,
    );
    return NotificationListener<ScrollEndNotification>(
      onNotification: frame.sliverBodyBuilder == null || tier == AzTier.still
          ? null
          : _onScrollEnd,
      child: CustomScrollView(
        key: const Key('storefront-scroll'),
        controller: _controller,
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _CollapsingHeader(
              tier: tier,
              header: widget.header,
              compact: compact,
              fill: tones.upperFill,
              minExtent: minExtent,
              // Until the banner has been measured, a first guess; the real
              // height replaces it on the next frame.
              maxExtent: math.max(_maxExtent ?? 280, minExtent),
              onMeasured: _onHeaderMeasured,
            ),
          ),
          DecoratedSliver(
            key: const Key('storefront-lower-area'),
            decoration: BoxDecoration(
              color: tones.lowerFill,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(frame.designed ? 0 : AzRadius.xxl),
              ),
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                if (frame.pinnedBuilder != null)
                  PinnedHeaderSliver(
                    child: HomePanelScope(
                      colors: tones.lower,
                      child: frame.pinnedBuilder!(context, tones.lower),
                    ),
                  ),
                if (frame.sliverBodyBuilder != null)
                  ...frame.sliverBodyBuilder!(context, tones.lower)
                else
                  SliverToBoxAdapter(
                    child: HomePanelScope(
                      colors: tones.lower,
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: frame.designed ? 0 : AzSpace.lg,
                        ),
                        child: frame.bodyBuilder(context, tones.lower),
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: widget.bottomPad + AzSpace.lg),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The banner, collapsing into the store's one-line bar as the page scrolls.
/// The banner is built once (no size prototype), so its keys and heroes are
/// never duplicated; its height is measured as it lays out.
class _CollapsingHeader extends SliverPersistentHeaderDelegate {
  _CollapsingHeader({
    required this.tier,
    required this.header,
    required this.compact,
    required this.fill,
    required this.minExtent,
    required this.maxExtent,
    required this.onMeasured,
  });

  final Widget header;
  final AzTier tier;
  final Widget compact;
  final Color fill;
  final ValueChanged<double> onMeasured;

  @override
  final double minExtent;

  @override
  final double maxExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final h = (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    // The bar comes in over the last stretch of the collapse.
    final fade = math.min(72.0, maxExtent - minExtent);
    final progress = fade <= 0
        ? 1.0
        : (1 - (h - minExtent) / fade).clamp(0.0, 1.0);
    final t = tier == AzTier.still ? (progress < .5 ? 0.0 : 1.0) : progress;
    return ColoredBox(
      color: fill,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: OverflowBox(
              alignment: Alignment.bottomCenter,
              minHeight: 0,
              maxHeight: double.infinity,
              child: _MeasureHeight(
                onHeight: onMeasured,
                child: IgnorePointer(
                  ignoring: t > 0.5,
                  child: Opacity(
                    opacity: (1 - t * 1.4).clamp(0.0, 1.0),
                    child: header,
                  ),
                ),
              ),
            ),
          ),
          if (t > 0)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: IgnorePointer(
                ignoring: t < 0.5,
                child: Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, tier != AzTier.full ? 0 : -6 * (1 - t)),
                    child: compact,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_CollapsingHeader old) =>
      old.tier != tier ||
      old.header != header ||
      old.compact != compact ||
      old.fill != fill ||
      old.minExtent != minExtent ||
      old.maxExtent != maxExtent;
}

/// Reports its child's laid-out height.
class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

/// The store's name in one line, pinned once the cover has scrolled away.
class _CompactBar extends StatelessWidget {
  final ScrollController controller;
  const _CompactBar({
    required this.controller,
    required this.frame,
    required this.tones,
    this.subtitle,
  });

  static const double height = 56;

  final StorefrontFrame frame;
  final StorefrontTones tones;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = tones.upper;
    final business = frame.business;

    return Container(
      key: const Key('storefront-compact-bar'),
      color: tones.upperFill,
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top,
        left: AzSpace.sm,
        right: AzSpace.sm,
      ),
      height: MediaQuery.paddingOf(context).top + height,
      child: Row(
        children: [
          _BarIcon(
            icon: HugeIconsStroke.arrowLeft01,
            label: 'Back',
            colors: colors,
            onTap: frame.onBack ?? () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Center(
              child: StoreIdentityPill(
                business: business,
                colors: colors,
                controller: controller,
                subtitle: subtitle,
              ),
            ),
          ),
          if (frame.onShare == null)
            const SizedBox(width: 48)
          else
            _BarIcon(
              icon: HugeIconsStroke.share03,
              label: 'Share',
              colors: colors,
              onTap: frame.onShare!,
            ),
        ],
      ),
    );
  }
}

class _BarIcon extends StatelessWidget {
  const _BarIcon({
    super.key,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(
        radius: 22,
        onTap: () {
          AzamanHaptics.nav();
          onTap();
        },
        child: SizedBox.square(
          dimension: 48,
          child: Icon(icon, size: 20, color: colors.textPrimary),
        ),
      ),
    );
  }
}

class StoreCoverClipper extends CustomClipper<Path> {
  const StoreCoverClipper();
  @override
  Path getClip(Size size) => const StoryScoopClipper(scale: 76 / 30)
      .getClip(size)
      .transform(
        (Matrix4.identity()
              ..translateByDouble(0, size.height, 0, 1)
              ..scaleByDouble(1, -1, 1, 1))
            .storage,
      );
  @override
  bool shouldReclip(StoreCoverClipper oldClipper) => false;
}

class StorePortrait extends StatelessWidget {
  const StorePortrait({
    super.key,
    required this.business,
    required this.colors,
    this.size = 76,
  });
  final BusinessProfile business;
  final AzamanColors colors;
  final double size;
  @override
  Widget build(BuildContext context) => ClipOval(
    child: SizedBox.square(
      dimension: size,
      child: business.logoUrl?.isNotEmpty == true
          ? AzamanNetworkImage(imageUrl: business.logoUrl, fit: BoxFit.cover)
          : ColoredBox(
              color: colors.accentSurface,
              child: Center(
                child: Text(
                  _Header._initials(business.businessName),
                  style: AzText.caption.copyWith(
                    color: colors.accent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
    ),
  );
}

class StoreIdentityPill extends ConsumerWidget {
  const StoreIdentityPill({
    super.key,
    required this.business,
    required this.colors,
    required this.controller,
    this.subtitle,
  });
  final BusinessProfile business;
  final AzamanColors colors;
  final ScrollController controller;
  final String? subtitle;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = azTierOf(context, ref);
    return Semantics(
      button: true,
      label: '${business.businessName}, back to top',
      child: Material(
        color: colors.card,
        shape: StadiumBorder(side: BorderSide(color: colors.divider)),
        child: InkWell(
          key: const Key('store-return-to-top'),
          customBorder: const StadiumBorder(),
          onTap: () {
            if (!controller.hasClients) return;
            if (tier == AzTier.still) {
              controller.jumpTo(0);
              return;
            }
            controller.animateTo(
              0,
              duration: Duration(milliseconds: tier == AzTier.full ? 380 : 190),
              curve: Curves.easeOutCubic,
            );
          },
          child: Container(
            height: 48,
            padding: const EdgeInsets.only(left: 7, right: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StorePortrait(business: business, colors: colors, size: 32),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: AzFitText(
                          business.businessName,
                          largeLines: 1,
                          style: AzText.label.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (subtitle != null &&
                          MediaQuery.textScalerOf(context).scale(14) < 18)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  HugeIconsStroke.arrowUp01,
                  color: colors.textPrimary,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
