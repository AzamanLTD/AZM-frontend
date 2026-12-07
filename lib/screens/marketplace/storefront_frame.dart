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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/server_social_proof_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/business_result_card.dart'
    show OpenStatus, currentOpenStatus;
import 'package:azaman/widgets/marketplace/profile_joystick.dart';
import 'package:azaman/widgets/marketplace/profile_joystick_delegates.dart';
import 'package:azaman/widgets/marketplace/restaurant_tray_rail.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart'
    show NavScrollCompression;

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

  /// A vertical's own upper panel, built with the UPPER area's colours.
  ///
  /// When set, the store opens on what its customer came to do: the frame
  /// keeps only a compact identity line (back, logo, name, rating, follow,
  /// share — tap the name for store info) and puts this panel under it, in
  /// place of the shared cover photo and action pills. Verticals without
  /// one keep the cover header.
  final Widget Function(BuildContext context, AzamanColors colors)? upperPanel;

  /// Shown inside the Info sheet when the store has a loyalty programme.
  final Widget? loyalty;

  /// Whether this store's cart lines float as a tray above the nav band.
  final bool showTray;
  final String trayLabel;

  /// The floating tray's glyph.
  final IconData trayIcon;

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
    this.upperPanel,
    this.loyalty,
    this.showTray = true,
    this.trayLabel = 'Cart',
    this.trayIcon = Icons.shopping_bag_rounded,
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
    final tones = StorefrontTones.of(theme);
    final cart = ref.watch(cartProvider);
    final trayVisible =
        showTray &&
        !cart.isEmpty &&
        cart.businessProfileId == business.id &&
        onOpenCart != null;
    final clearance = bandClearance(context);
    final bottomPad = clearance + (trayVisible ? trayReserve : 0);

    final header = _Header(
      frame: this,
      tones: tones,
      onOpenInfo: () => _openInfo(context, ref, tones),
    );

    Widget lowerArea(Widget child) => DecoratedBox(
      key: const Key('storefront-lower-area'),
      decoration: BoxDecoration(
        color: tones.lowerFill,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AzRadius.xxl),
        ),
      ),
      child: HomePanelScope(colors: tones.lower, child: child),
    );

    final page = CustomScrollView(
      key: const Key('storefront-scroll'),
      slivers: [
        SliverToBoxAdapter(child: header),
        SliverFillRemaining(
          hasScrollBody: false,
          child: lowerArea(
            Padding(
              padding: EdgeInsets.only(
                top: AzSpace.lg,
                bottom: bottomPad + AzSpace.lg,
              ),
              child: bodyBuilder(context, tones.lower),
            ),
          ),
        ),
      ],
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
                child: trayVisible
                    ? RestaurantTrayRail(
                        key: const Key('storefront-tray'),
                        label: trayLabel,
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

  static const double _coverHeight = 132;
  static const double _logoSize = 68;

  BusinessProfile get business => frame.business;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = tones.upper;
    final safeTop = MediaQuery.paddingOf(context).top;
    if (frame.upperPanel != null) {
      return _compact(context, ref, colors, safeTop);
    }
    final actions = [
      ...frame.actions,
      StorefrontAction(
        label: 'Info',
        icon: Icons.info_outline_rounded,
        onTap: onOpenInfo,
      ),
    ];

    return Padding(
      key: const Key('storefront-header'),
      padding: EdgeInsets.fromLTRB(
        AzSpace.md,
        safeTop + AzSpace.xs,
        AzSpace.md,
        AzSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: _coverHeight,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                Hero(
                  tag: storefrontCoverHeroTag(business.id),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AzRadius.xxl),
                    child: _cover(colors),
                  ),
                ),
                Positioned(
                  top: AzSpace.sm,
                  left: AzSpace.sm,
                  child: _GlassButton(
                    key: const Key('storefront-back'),
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    onTap: frame.onBack ?? () => Navigator.maybePop(context),
                  ),
                ),
                Positioned(
                  top: AzSpace.sm,
                  right: AzSpace.sm,
                  child: Row(
                    children: [
                      if (frame.onToggleFollow != null)
                        _GlassButton(
                          key: const Key('storefront-follow'),
                          icon: frame.isFollowing
                              ? Icons.check_rounded
                              : Icons.person_add_alt_1_rounded,
                          label: frame.isFollowing ? 'Following' : 'Follow',
                          onTap: frame.onToggleFollow!,
                        ),
                      if (frame.onShare != null) ...[
                        const SizedBox(width: AzSpace.sm),
                        _GlassButton(
                          key: const Key('storefront-share'),
                          icon: Icons.ios_share_rounded,
                          label: 'Share',
                          onTap: frame.onShare!,
                        ),
                      ],
                    ],
                  ),
                ),
                Positioned(
                  left: AzSpace.md,
                  bottom: -_logoSize * 0.42,
                  child: _logo(context, ref, colors),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(
              left: AzSpace.md + _logoSize + AzSpace.md,
              top: AzSpace.sm,
            ),
            child: _identity(ref, colors),
          ),
          const SizedBox(height: AzSpace.md),
          SizedBox(
            height: 36,
            child: ListView.separated(
              key: const Key('storefront-actions'),
              scrollDirection: Axis.horizontal,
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

  static const double _compactLogoSize = 48;

  /// The identity as one line over a vertical's own panel.
  Widget _compact(
    BuildContext context,
    WidgetRef ref,
    AzamanColors colors,
    double safeTop,
  ) {
    return Padding(
      key: const Key('storefront-header'),
      padding: EdgeInsets.fromLTRB(
        AzSpace.md,
        safeTop + AzSpace.xs,
        AzSpace.md,
        AzSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _GlassButton(
                key: const Key('storefront-back'),
                icon: Icons.arrow_back_rounded,
                label: 'Back',
                colors: colors,
                onTap: frame.onBack ?? () => Navigator.maybePop(context),
              ),
              const SizedBox(width: AzSpace.md),
              _logo(context, ref, colors, size: _compactLogoSize),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Store info',
                  child: GestureDetector(
                    key: const Key('storefront-identity-tap'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpenInfo,
                    child: _identity(ref, colors, compact: true),
                  ),
                ),
              ),
              if (frame.onToggleFollow != null) ...[
                const SizedBox(width: AzSpace.sm),
                _GlassButton(
                  key: const Key('storefront-follow'),
                  icon: frame.isFollowing
                      ? Icons.check_rounded
                      : Icons.person_add_alt_1_rounded,
                  label: frame.isFollowing ? 'Following' : 'Follow',
                  colors: colors,
                  onTap: frame.onToggleFollow!,
                ),
              ],
              if (frame.onShare != null) ...[
                const SizedBox(width: AzSpace.sm),
                _GlassButton(
                  key: const Key('storefront-share'),
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  colors: colors,
                  onTap: frame.onShare!,
                ),
              ],
            ],
          ),
          const SizedBox(height: AzSpace.lg),
          frame.upperPanel!(context, colors),
        ],
      ),
    );
  }

  Widget _cover(AzamanColors colors) {
    final url = frame.bannerUrl;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [tones.palette.bright, tones.palette.mid, tones.palette.deep],
        ),
      ),
      child: Align(
        alignment: const Alignment(0.75, 0.1),
        child: Icon(
          _verticalGlyph(business.category),
          size: 64,
          color: Colors.white.withValues(alpha: 0.18),
        ),
      ),
    );
    if (url == null || url.isEmpty) return fallback;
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

  Widget _logo(
    BuildContext context,
    WidgetRef ref,
    AzamanColors colors, {
    double size = _logoSize,
  }) {
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(size * 0.55),
    );
    final logoUrl = business.logoUrl;
    final face = Container(
      width: size,
      height: size,
      // No under-shadow and no thick ring: a hairline cut-out in the page
      // colour separates the logo from the cover where they overlap.
      decoration: ShapeDecoration(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.55),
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
                color: colors.accentSurface,
                child: Center(
                  child: Text(
                    _initials(business.businessName),
                    style: AzText.titleL.copyWith(
                      color: colors.accent,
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
          icon: Icons.menu_book_rounded,
          label: frame.catalogLabel,
          onRelease: frame.hasCatalog ? frame.onOpenCatalog : null,
          unavailableLabel: 'No catalog yet',
        ),
        story: ProfileJoystickAction(
          icon: Icons.play_circle_outline_rounded,
          label: 'Story',
          onRelease: hasActiveStory
              ? () => openJoystickStory(context, ref, business)
              : null,
          unavailableLabel: 'No active story',
        ),
        bookmark: ProfileJoystickAction(
          icon: frame.isBookmarked
              ? Icons.bookmark_rounded
              : Icons.bookmark_border_rounded,
          label: frame.isBookmarked ? 'Saved' : 'Save',
          onRelease: frame.onToggleBookmark,
          unavailableLabel: 'Unavailable',
        ),
        showLess: ProfileJoystickAction(
          icon: Icons.visibility_off_outlined,
          label: 'Show less',
          onRelease: () => openJoystickShowLessConfirm(context, ref, business),
        ),
      ),
      onLongPress: onOpenInfo,
      child: Hero(tag: storefrontLogoHeroTag(business.id), child: face),
    );
  }

  Widget _identity(WidgetRef ref, AzamanColors colors, {bool compact = false}) {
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
        Row(
          children: [
            Flexible(
              child: Text(
                business.businessName,
                // The compact header has room for a second line, and a
                // restaurant's name is worth more than a cut-off.
                maxLines: compact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: (compact ? AzText.title : AzText.titleL).copyWith(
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
                color: colors.textSecondary,
                semanticLabel: BusinessCategories.labelFor(business.category),
              ),
            ),
            if (business.isVerified) ...[
              const SizedBox(width: AzSpace.xs),
              Icon(Icons.verified_rounded, size: 16, color: colors.accent),
            ],
          ],
        ),
        const SizedBox(height: AzSpace.xs),
        Wrap(
          spacing: AzSpace.sm,
          runSpacing: AzSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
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
        if (proofLine != null && !compact) ...[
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
  'FOOD_BEVERAGE' || 'RESTAURANT' => Icons.restaurant_rounded,
  'RETAIL' || 'TECHNOLOGY' => Icons.shopping_bag_rounded,
  'HOSPITALITY' || 'HOTEL' || 'REAL_ESTATE' => Icons.hotel_rounded,
  'LOGISTICS' || 'TRANSIT' => Icons.directions_bus_rounded,
  _ => Icons.storefront_rounded,
};

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.colors,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The panel's tone, when the button sits on a plain panel rather than a
  /// photo: a quiet card-coloured circle instead of dark glass.
  final AzamanColors? colors;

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
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors?.card ?? Colors.black.withValues(alpha: 0.32),
            border: Border.all(
              color: colors?.divider ?? Colors.white.withValues(alpha: 0.22),
            ),
          ),
          child: Icon(
            icon,
            size: 19,
            color: colors?.textPrimary ?? Colors.white,
          ),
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
  });

  final StorefrontFrame frame;
  final AzamanColors colors;
  final ScrollController scrollController;
  final BusinessLocation? primaryLocation;
  final VoidCallback onShowLess;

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
      final loc = primaryLocation;
      rows.add(
        _row(
          Icons.place_outlined,
          address,
          loc == null || frame.onLaunch == null
              ? null
              : () => _closeThen(
                  context,
                  () => frame.onLaunch!(
                    'https://www.google.com/maps/dir/?api=1&destination='
                    '${loc.latitude},${loc.longitude}',
                  ),
                ),
          trailing: loc == null ? null : 'Directions',
        ),
      );
    }
    if (frame.onOpenLocations != null && frame.locations.length > 1) {
      rows.add(
        _row(
          Icons.storefront_outlined,
          '${frame.locations.length} locations',
          () => _closeThen(context, frame.onOpenLocations!),
        ),
      );
    }
    final phone = business.phoneNumber;
    if (phone != null && phone.isNotEmpty && frame.onLaunch != null) {
      rows.add(
        _row(
          Icons.call_outlined,
          phone,
          () => _closeThen(context, () => frame.onLaunch!('tel:$phone')),
        ),
      );
    }
    final email = business.contactEmail;
    if (email != null && email.isNotEmpty && frame.onLaunch != null) {
      rows.add(
        _row(
          Icons.mail_outline_rounded,
          email,
          () => _closeThen(context, () => frame.onLaunch!('mailto:$email')),
        ),
      );
    }
    final website = business.website;
    if (website != null && website.isNotEmpty && frame.onLaunch != null) {
      rows.add(
        _row(
          Icons.language_rounded,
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
          Icons.star_outline_rounded,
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
              ? Icons.bookmark_rounded
              : Icons.bookmark_border_rounded,
          frame.isBookmarked ? 'Saved' : 'Save this store',
          () => _closeThen(context, frame.onToggleBookmark!),
        ),
      );
    }
    rows.add(
      _row(
        Icons.visibility_off_outlined,
        'Show less of this store',
        () => _closeThen(context, onShowLess),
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
                Icons.chevron_right_rounded,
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
