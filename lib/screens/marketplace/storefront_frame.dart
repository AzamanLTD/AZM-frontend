// =============================================================================
// STOREFRONT FRAME â€” what a shop looks like when a member opens it.
//
// The page is two-toned like Home:
//   â€¢ the UPPER panel follows the mode (white in light, near-black in dark)
//     and holds a compact identity: the store photo, its squircle logo,
//     name, category tag, rating and opening status, and a short row of
//     actions (bills, info, reviews, the vertical's own booking route);
//   â€¢ the LOWER area follows the member's card colour and holds the store's
//     own experience â€” the restaurant's menu book and order tray, the
//     retail shelf, the hotel's rooms â€” chosen by BusinessProfileScreen.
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
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:azaman/theme/merchant_identity.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:azaman/widgets/az_squircle.dart' show azSquircle;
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
import 'package:azaman/theme/az_motion.dart';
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
  final bool logoLeft;

  /// The entrance can measure the real mark before handing it back to the
  /// header. The face stays laid out while the entrance paints it in flight.
  final GlobalKey? landingKey;
  final ValueListenable<bool>? hideMark;
  final Color? componentBackground;

  /// A published layout supplies its own cover. Some layouts also print
  /// the business name on that cover, while others lead with a product.
  final Color? headerBackground;
  final bool namesStore;
  bool get designed => headerBackground != null;
  final BusinessProfile business;

  /// Banner priority is resolved by the caller (showcase â†’ cover â†’ logo â†’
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
  /// reviews â€¦). The Info action is added by the frame.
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
    this.logoLeft = false,
    this.landingKey,
    this.hideMark,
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final base = StorefrontTones.of(theme);
    final paper = componentBackground;
    // A custom template may use a single paper for the whole store. Give
    // its header a distinct tone so the two moving crests stay visible.
    final headerFill = paper != null && paper == headerBackground
        ? Color.lerp(
            paper,
            paper.computeLuminance() > .45 ? Colors.black : Colors.white,
            .14,
          )
        : headerBackground;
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

  // â”€â”€ Info sheet â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  BusinessLocation? get _primaryLocation {
    if (locations.isEmpty) return null;
    return locations.firstWhere(
      (l) => l.isPrimary,
      orElse: () => locations.first,
    );
  }

  /// Keep the profile joystick and its measured landing point when the
  /// restaurant supplies its own compact menu header.
  Widget menuMark(BuildContext context, WidgetRef ref) {
    final tones = StorefrontTones.of(ref.watch(themeProvider));
    return SizedBox.square(
      dimension: 48,
      child: _Header(
        frame: this,
        tones: tones,
        onOpenInfo: () => _openInfo(context, ref, tones),
      )._logo(context, ref, 42),
    );
  }

  void showStoreInfo(BuildContext context, WidgetRef ref) =>
      _openInfo(context, ref, StorefrontTones.of(ref.read(themeProvider)));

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

// â”€â”€ Header â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _Header extends ConsumerWidget {
  const _Header({
    required this.frame,
    required this.tones,
    required this.onOpenInfo,
    this.scroll = 0,
    this.progress = 0,
    this.travel = 0,
    this.full = false,
  });

  final StorefrontFrame frame;
  final StorefrontTones tones;
  final VoidCallback onOpenInfo;

  final double scroll;
  final double progress;
  final double travel;

  static const actionHeight = 48.0;
  static const sheetHeight = 34.0;
  final bool full;

  double bannerHeight(double width) => (width * .62).clamp(226.0, 274.0);
  double logoSize(double width) =>
      frame.designed ? 56 : (width * .2).clamp(64.0, 78.0);

  _Header at(double dy, double t, double tide, bool animate) => _Header(
    frame: frame,
    tones: tones,
    onOpenInfo: onOpenInfo,
    scroll: dy,
    progress: t,
    travel: tide,
    full: animate,
  );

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
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (frame.designed) ...[
            // A published page already has its own art and, in some
            // templates, its own name. Keep that first section in view.
            Padding(
              padding: EdgeInsets.only(top: safeTop + 4, bottom: 4),
              child: Row(
                children: [
                  const SizedBox(width: 112, height: 56),
                  Expanded(child: _identity(ref, colors)),
                  if (frame.onToggleFollow != null) const SizedBox(width: 48),
                  if (frame.onShare != null) const SizedBox(width: 48),
                ],
              ),
            ),
            SizedBox(height: 12, child: _waves(tones.upperFill, 0.45)),
          ] else ...[
            LayoutBuilder(
              builder: (context, bounds) {
                final width = bounds.maxWidth;
                final height = safeTop + bannerHeight(width);
                final place = frame._primaryLocation?.label.trim();
                final location = place != null && place.isNotEmpty
                    ? place
                    : business.address?.trim() ?? '';
                final align = frame.logoLeft
                    ? Alignment.centerLeft
                    : Alignment.center;
                final textAlign = frame.logoLeft
                    ? TextAlign.left
                    : TextAlign.center;
                return SizedBox(
                  height: height + 24,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        top: full ? scroll * .74 : 0,
                        // The cover lags the scroll. Keep its extra paint
                        // above the wave and out of the actions below it.
                        child: ClipRect(
                          key: const Key('storefront-cover-viewport'),
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minHeight: height + 24,
                            maxHeight: height + 24,
                            child: Hero(
                              tag: storefrontCoverHeroTag(business.id),
                              child: _cover(),
                            ),
                          ),
                        ),
                      ),
                      // Keep white text readable over either a photograph or
                      // the local illustration, including very bright images.
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x52000000), Color(0x9e000000)],
                            stops: [0.2, 0.62],
                          ),
                        ),
                      ),
                      if (progress < .62 && !frame.namesStore)
                        Positioned(
                          left: 25,
                          right: 25,
                          top:
                              safeTop +
                              70 +
                              logoSize(width) +
                              (full ? scroll * .4 : 0),
                          child: Opacity(
                            opacity:
                                1 -
                                Curves.easeInOut.transform(
                                  (progress / .62).clamp(0.0, 1.0),
                                ),
                            child: Column(
                              crossAxisAlignment: frame.logoLeft
                                  ? CrossAxisAlignment.start
                                  : CrossAxisAlignment.center,
                              children: [
                                Semantics(
                                  header: true,
                                  child: SizedBox(
                                    height: 42,
                                    width: double.infinity,
                                    child: FittedBox(
                                      alignment: align,
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        business.businessName,
                                        maxLines: 1,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontFamily: 'DMSerifDisplay',
                                          fontSize: 36,
                                          height: 1.05,
                                          letterSpacing: -1.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (location.isNotEmpty &&
                                    location != business.businessName)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 7),
                                    child: AzFitText(
                                      location.toUpperCase(),
                                      largeLines: 1,
                                      textAlign: textAlign,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        letterSpacing: 1.35,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        height: 44,
                        child: _waves(tones.upperFill, 1),
                      ),
                    ],
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
              child: _identity(ref, colors),
            ),
            const SizedBox(height: AzSpace.sm),
          ],
          SizedBox(
            height: actionHeight,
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
          // The moving edge and the menu are one continuous lower surface.
          // Keep both crests inside the header as it collapses into the pill.
          SizedBox(
            key: BusinessTide.sheetKeyOf(context),
            height: frame.designed ? 10 : sheetHeight,
            child: StoreCrest(
              paintKey: const Key('storefront-sheet-water'),
              painter: StoreWaterline(
                front: tones.lowerFill,
                rear: StoreWaterline.rearTone(tones.upperFill, tones.lowerFill),
                settle: full,
                swell: full ? math.sin(travel * math.pi) : 0,
                travel: travel,
                strength: frame.designed ? .21 : .68,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover() {
    final url = frame.bannerUrl ?? business.coverImageUrl;
    // No cover photo: our own scene for the vertical (an illustration; the
    // business's own photos win as soon as it has one).
    final fallback = AzVerticalArt(
      livery: business.storefrontAccent,
      operatorName: business.vehicleLettering,
      vertical: portholeVerticalForWire(business.category),
      seed: artSeedOf(business.bizId) % 6,
    );
    if (url == null ||
        url.isEmpty ||
        url == business.logoUrl ||
        isArtUrl(url)) {
      return fallback;
    }
    return AzamanNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, __) => fallback,
      errorWidget: (_, __, ___) => fallback,
    );
  }

  Widget _waves(Color surface, double strength) => StoreCrest(
    paintKey: const Key('storefront-water'),
    painter: StoreWaterline(
      front: surface,
      rear: Color.lerp(
        surface,
        business.storefrontAccent ?? tones.upper.textSecondary,
        .24,
      )!,
      settle: full,
      swell: full ? math.sin(progress * math.pi) : 0,
      travel: travel,
      strength: strength,
    ),
  );

  Widget _logo(BuildContext context, WidgetRef ref, double size) {
    final colors = tones.upper;
    final url = business.logoUrl?.trim() ?? '';
    final surface = url.isEmpty
        ? (business.storefrontAccent ?? const Color(0xff193b36))
        : Color.alphaBlend(
            business.storefrontNeutral ?? colors.accentSurface,
            colors.card,
          );
    final ink =
        business.readableAccentOn(surface) ??
        (surface.computeLuminance() > .179 ? Colors.black : Colors.white);
    final initials = ColoredBox(
      color: surface,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            storefrontInitials(business.businessName),
            style: TextStyle(
              fontFamily: 'DMSerifDisplay',
              color: url.isEmpty ? merchantInk(surface) : ink,
              fontSize: size * .45,
            ),
          ),
        ),
      ),
    );
    final face = Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        shape: azSquircle(size),
        color: url.isEmpty ? null : surface,
      ),
      child: url.isEmpty
          ? initials
          : AzamanNetworkImage(
              imageUrl: url,
              requestWidth: storefrontLogoRequestWidth,
              fit: BoxFit.contain,
              width: size,
              height: size,
              placeholder: (_, _) => initials,
              errorWidget: (_, _, _) => initials,
            ),
    );
    final hidden = frame.hideMark;
    final mark = RepaintBoundary(
      key: frame.landingKey,
      child: KeyedSubtree(
        key: const ValueKey('business-header-mark'),
        child: Hero(
          tag: storefrontLogoHeroTag(business.id),
          child: hidden == null
              ? face
              : ValueListenableBuilder<bool>(
                  valueListenable: hidden,
                  builder: (_, hide, child) =>
                      Opacity(opacity: hide ? 0 : 1, child: child),
                  child: face,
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
      child: Center(child: mark),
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
        if (frame.designed && !frame.namesStore)
          Row(
            children: [
              Flexible(
                child: AzFitText(
                  progress < .62 ? business.businessName : '',
                  largeLines: 1,
                  style: AzText.titleL.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: AzSpace.xs),
              // The category as its icon only â€” the same glyph the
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
            if (!frame.designed)
              Tooltip(
                key: const Key('storefront-category-tag'),
                message: BusinessCategories.labelFor(business.category),
                child: Icon(
                  _verticalGlyph(business.category),
                  size: 18,
                  color: colors.textSecondary,
                  semanticLabel: BusinessCategories.labelFor(business.category),
                ),
              ),
            if ((!frame.designed || frame.namesStore) && business.isVerified)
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

  /// (label, isOpen) â€” null when the store publishes no hours.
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

/// The page controls the level. Only the painted edge keeps moving briefly
/// after a drag. Never translate the filters, hit targets or scroll position.
class StoreCrest extends StatefulWidget {
  const StoreCrest({super.key, required this.paintKey, required this.painter});
  final Key paintKey;
  final StoreWaterline painter;
  @override
  State<StoreCrest> createState() => _StoreCrestState();
}

class _StoreCrestState extends State<StoreCrest>
    with SingleTickerProviderStateMixin {
  late final _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 440),
    value: 1,
  );
  double _impulse = 0;

  double get _drift {
    final t = _settle.value;
    return _impulse * math.cos(t * math.pi * 1.55) * (1 - t) * (1 - t);
  }

  @override
  void didUpdateWidget(StoreCrest oldWidget) {
    super.didUpdateWidget(oldWidget);
    final edge = widget.painter;
    final delta = edge.travel - oldWidget.painter.travel;
    if (!edge.settle || MediaQuery.disableAnimationsOf(context)) {
      if (_settle.isAnimating) _settle.stop();
      _impulse = 0;
    } else if (delta != 0) {
      // Accumulate a little lag over successive drag frames. A direction
      // change takes over from the currently visible contour.
      _impulse = (_drift - delta * .65).clamp(-.16, .16);
      _settle.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _settle,
      builder: (context, _) {
        final edge = widget.painter;
        return CustomPaint(
          key: widget.paintKey,
          painter: _settle.isAnimating
              ? StoreWaterline(
                  front: edge.front,
                  rear: edge.rear,
                  strength: edge.strength,
                  swell: edge.swell,
                  travel: edge.travel + _drift,
                )
              : edge,
        );
      },
    ),
  );
}

/// Two offset waterlines meet the banner. Only the full tier adds a
/// small swell while the customer is scrolling.
class StoreWaterline extends CustomPainter {
  /// Keep the two crests inside the narrow join above the filters. The
  /// phase follows the finger in both directions without an idle ticker.
  factory StoreWaterline.entrance({
    required Color upper,
    required Color lower,
    required double progress,
    required AzTier tier,
  }) {
    final t = progress.clamp(0.0, 1.0);
    final amount = switch (tier) {
      AzTier.full => 1.0,
      AzTier.lite => .35,
      AzTier.still => 0.0,
    };
    return StoreWaterline(
      front: lower,
      rear: rearTone(upper, lower),
      strength: .68,
      swell: .25 * amount * math.sin(math.pi * t),
      travel: t * amount,
      settle: tier == AzTier.full,
    );
  }

  /// Two nearly black surfaces make a simple midpoint disappear. Keep the
  /// front exactly matched to the sheet and give just the rear edge depth.
  static Color rearTone(Color upper, Color lower) {
    final middle = Color.lerp(upper, lower, .55)!;
    final separation = math.max(
      (upper.r - lower.r).abs(),
      math.max((upper.g - lower.g).abs(), (upper.b - lower.b).abs()),
    );
    final contrast = (.14 - separation).clamp(0.0, .14);
    if (contrast == 0) return middle;
    return Color.lerp(
      middle,
      middle.computeLuminance() < .18 ? Colors.white : Colors.black,
      contrast * .7,
    )!;
  }

  const StoreWaterline({
    required this.front,
    required this.rear,
    required this.swell,
    this.strength = 1,
    this.settle = true,
    this.travel = 0,
  });
  final Color front, rear;
  final double swell, strength, travel;
  final bool settle;

  @override
  void paint(Canvas canvas, Size size) {
    void band(Color color, double phase, double lift) {
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i <= 56; i++) {
        final x = i / 56;
        final a = x * 6.8 + phase;
        final y =
            size.height * .52 +
            strength *
                ((6 + 9 * swell) * math.sin(a) +
                    2 * swell * math.sin(2 * a + .7) -
                    lift);
        path.lineTo(x * size.width, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    // Move at different speeds. Reversing the drag retraces the same
    // contour without a looping ticker or a jump on release.
    band(rear, 1.6 + travel * 3.8, 7);
    band(front, -.3 - travel * 2.6, 0);
  }

  @override
  bool shouldRepaint(StoreWaterline old) =>
      old.front != front ||
      old.rear != rear ||
      old.swell != swell ||
      old.travel != travel ||
      old.strength != strength;
}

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

// â”€â”€ Info sheet â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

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
      // No coordinates (an online-only shop) â†’ the address shows as plain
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

// â”€â”€ Collapsing page â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

/// The page a sliver experience (the restaurant's sections) gets: the cover
/// header scrolls up into a pinned bar with the store's name, the vertical's
/// own bar pins under it, and when the finger lifts mid-way the header
/// settles fully open or fully collapsed â€” the page never rests half-cut.
class _CollapsingPage extends ConsumerStatefulWidget {
  const _CollapsingPage({
    required this.frame,
    required this.tones,
    required this.header,
    required this.bottomPad,
  });

  final StorefrontFrame frame;
  final StorefrontTones tones;
  final _Header header;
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

  double? _dragOrigin;
  int _gesture = 0;

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  double _minExtent(BuildContext context) =>
      MediaQuery.paddingOf(context).top + _CompactBar.height;

  bool _onScroll(ScrollNotification n, AzTier tier) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification) {
      _gesture++;
      _dragOrigin = null;
    }
    if (tier == AzTier.still) return false;
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      _dragOrigin ??= n.metrics.pixels - (n.scrollDelta ?? 0);
    }
    if (n is! ScrollEndNotification) return false;
    final origin = _dragOrigin;
    _dragOrigin = null;
    final height = _maxExtent;
    if (origin == null || height == null || !_controller.hasClients) {
      return false;
    }
    final range = height - _minExtent(context);
    final offset = n.metrics.pixels;
    if (offset <= 0 ||
        offset >= range ||
        offset >= n.metrics.maxScrollExtent ||
        !offset.isFinite) {
      return false;
    }

    // A full cover can stop with the action row just under the pinned
    // pill. Short published mastheads have no room for a middle stage.
    final middle = range - _Header.sheetHeight - _Header.actionHeight;
    final staged = !widget.frame.designed && middle >= 72;
    final low = staged && offset > middle ? middle : 0.0;
    final high = staged && offset <= middle ? middle : range;
    final threshold = math.min((high - low) / 2, 48.0);
    final target = origin <= low + 1
        ? (offset - low >= threshold ? high : low)
        : origin >= high - 1
        ? (high - offset >= threshold ? low : high)
        : (offset < (low + high) / 2 ? low : high);
    final end = target.clamp(0.0, n.metrics.maxScrollExtent);
    if ((end - offset).abs() < 1) return false;

    final turn = _gesture;
    final position = _controller.position;
    final tokens = AzMotion.tokens(context);
    final duration = tier == AzTier.full ? tokens.base : tokens.fast;
    if (duration == Duration.zero) return false;
    Future.microtask(() {
      if (!mounted ||
          turn != _gesture ||
          !_controller.hasClients ||
          !identical(position, _controller.position) ||
          position.isScrollingNotifier.value ||
          position.pixels != offset ||
          end > position.maxScrollExtent) {
        return;
      }
      position.animateTo(end, duration: duration, curve: tokens.decelerate);
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame;
    final tones = widget.tones;
    final minExtent = _minExtent(context);
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : azTierOf(context, ref);
    Widget compact(double rise) => _CompactBar(
      rise: rise,
      controller: _controller,
      frame: frame,
      tones: tones,
      subtitle: frame.compactSubtitle,
    );
    return NotificationListener<ScrollNotification>(
      onNotification: (notice) => _onScroll(notice, tier),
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
              borderRadius: BorderRadius.zero,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                if (frame.pinnedBuilder != null)
                  PinnedHeaderSliver(
                    child: HomePanelScope(
                      colors: tones.lower,
                      child: ColoredBox(
                        color: tones.lowerFill,
                        child: frame.pinnedBuilder!(context, tones.lower),
                      ),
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

  final _Header header;
  final AzTier tier;
  final Widget Function(double) compact;
  final Color fill;
  final ValueChanged<double> onMeasured;

  @override
  final double minExtent;

  @override
  final double maxExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final h = (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    final dy = maxExtent - h;
    final frame = header.frame;
    final top = MediaQuery.paddingOf(context).top;
    final full = tier == AzTier.full;
    return ColoredBox(
      color: fill,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final width = bounds.maxWidth;
          final range = maxExtent - minExtent;
          final middle = range - _Header.sheetHeight - _Header.actionHeight;
          final distance = math.min(
            !frame.designed && middle >= 72 ? middle : range,
            header.bannerHeight(width) - 26,
          );
          final travel = range <= 0 || tier == AzTier.still
              ? 0.0
              : dy / range * (full ? 1.0 : .35);
          final c = distance <= 0 ? 1.0 : (dy / distance).clamp(0.0, 1.0);
          final pin = tier == AzTier.still
              ? (c < .62 ? 0.0 : 1.0)
              : Curves.easeInOut.transform(c);
          final t = tier == AzTier.still
              ? pin
              : Curves.easeInOut.transform(((c - .62) / .33).clamp(0.0, 1.0));
          final side = header.logoSize(width);
          final size = side + (36 - side) * pin;
          final hit = math.max(48.0, size);
          final start = frame.designed
              ? 84.0
              : frame.logoLeft
              ? 25 + side / 2
              : width / 2;
          final end = (width - _CompactBar.pillWidth(width)) / 2 + 25;
          final y = frame.designed ? 32.0 : 56 + side / 2;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: ToneTide(
                  upper: header.tones.upperFill,
                  lower: header.tones.lowerFill,
                  fromBottom: frame.designed ? 5 : 17,
                  anchor: true,
                ),
              ),
              ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: _MeasureHeight(
                    onHeight: onMeasured,
                    child: Transform.translate(
                      offset: Offset(0, -dy),
                      child: header.at(
                        dy,
                        tier == AzTier.still ? pin : c,
                        travel,
                        full,
                      ),
                    ),
                  ),
                ),
              ),
              if (t < 1)
                Positioned(
                  top: top + 4,
                  left: 8,
                  right: 8,
                  child: IgnorePointer(
                    ignoring: t >= .5,
                    child: ExcludeSemantics(
                      excluding: t >= .5,
                      child: Opacity(
                        opacity: 1 - t,
                        child: _BannerButtons(
                          frame: frame,
                          colors: header.tones.upper,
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
                    ignoring: t < .5,
                    child: ExcludeSemantics(
                      excluding: t < .5,
                      child: Opacity(
                        opacity: t,
                        child: compact(
                          tier == AzTier.still
                              ? (h == minExtent ? 1 : 0)
                              : 1 -
                                    ((h - minExtent) / AzRadius.xxl).clamp(
                                      0.0,
                                      1.0,
                                    ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                key: const Key('storefront-mark-position'),
                left: start + (end - start) * pin - hit / 2,
                top: top + y + (28 - y) * pin - hit / 2,
                width: hit,
                height: hit,
                child: Consumer(
                  builder: (context, ref, _) =>
                      header._logo(context, ref, size),
                ),
              ),
            ],
          );
        },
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
class _BannerButtons extends StatelessWidget {
  const _BannerButtons({required this.frame, required this.colors});
  final StorefrontFrame frame;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    Widget button(String key, IconData icon, String label, VoidCallback tap) =>
        frame.designed
        ? _BarIcon(
            key: Key(key),
            icon: icon,
            label: label,
            colors: colors,
            onTap: tap,
          )
        : _GlassButton(key: Key(key), icon: icon, label: label, onTap: tap);
    return Row(
      children: [
        button(
          'storefront-back',
          HugeIconsStroke.arrowLeft01,
          'Back',
          frame.onBack ?? () => Navigator.maybePop(context),
        ),
        const Spacer(),
        if (frame.onToggleFollow != null)
          button(
            'storefront-follow',
            frame.isFollowing
                ? HugeIconsStroke.tick02
                : HugeIconsStroke.userAdd01,
            frame.isFollowing ? 'Following' : 'Follow',
            frame.onToggleFollow!,
          ),
        if (frame.onShare != null) ...[
          const SizedBox(width: 6),
          button(
            'storefront-share',
            HugeIconsStroke.share03,
            'Share',
            frame.onShare!,
          ),
        ],
      ],
    );
  }
}

class _CompactBar extends StatelessWidget {
  final ScrollController controller;
  final double rise;
  const _CompactBar({
    required this.rise,
    required this.controller,
    required this.frame,
    required this.tones,
    this.subtitle,
  });

  static const double height = 56;
  static double pillWidth(double width) =>
      (width - 2 * (AzSpace.sm + 48)).clamp(0.0, 212.0);

  final StorefrontFrame frame;
  final StorefrontTones tones;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    // Once pinned, the menu has risen behind the pill. Use its ink for
    // the arrows and system icons even if the banner has the opposite tone.
    final surface = Color.lerp(tones.upperFill, tones.lowerFill, rise)!;
    final colors =
        tones.upper.isDark == tones.lower.isDark ||
            ThemeData.estimateBrightnessForColor(surface) ==
                (tones.lower.isDark ? Brightness.dark : Brightness.light)
        ? tones.lower
        : tones.upper;
    final business = frame.business;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: colors.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Container(
        key: const Key('storefront-compact-bar'),
        color: surface,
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
                child: SizedBox(
                  width: 212,
                  child: StoreIdentityPill(
                    reservePortrait: true,
                    business: business,
                    colors: colors,
                    controller: controller,
                    subtitle: subtitle,
                  ),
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
                  storefrontInitials(business.businessName),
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
    this.reservePortrait = false,
  });
  final bool reservePortrait;
  final BusinessProfile business;
  final AzamanColors colors;
  final ScrollController controller;
  final String? subtitle;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : azTierOf(context, ref);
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
                if (reservePortrait)
                  const SizedBox.square(dimension: 36)
                else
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
