// =============================================================================
// MARKET STOREFRONT SHELL — Marketplace Storefront Redesign (2026-10-02)
//
// The canonical customer-facing market surface: ONE continuous motion from a
// full-bleed hero identity (arrival) into a locked shopping sheet. The back
// layer is a two-region column: a top banner band (banner + identity hero)
// and the natural content area below it, where the market's information
// lives behind the draggable sheet (PART B layout hierarchy fix).
//
// Interaction model (three deliberate snap states, one shopping scroll owner):
//   • INFO     (extent 0.46) — sheet pulled down; "About this market" panel
//               (description / hours / location / contact / showcase) is
//               revealed behind the sheet; products stay visible below.
//   • OVERVIEW (extent 0.62) — arrival state: banner + logo + name + status
//               in the hero, grab handle + first products on the sheet.
//   • SHOPPING (extent 0.78) — sheet locked; products own vertical scrolling;
//               hero collapsed into the compact market pill (logo + name).
//
// Gesture ownership: the sheet's product ListView uses the controller the
// DraggableScrollableSheet hands the builder. At list offset 0 a downward
// drag hands control to the sheet (it recedes toward the info snap); an
// upward drag locks it back at shopping. The product ListView is the ONLY
// vertical scrollable while the sheet is up (shopping/overview states).
// The information layer in the content area below the banner may scroll
// its own content (SingleChildScrollView) while the info state is exposed; the
// sheet's grab handle remains the deterministic way to change snap states.
// No additional nested vertical scrolling exists anywhere in the shell.
//
// The collapse is ONE continuous transform: a normalized progress value is
// derived from the sheet extent and drives the hero crossfade/scale, the
// info panel reveal, and the compact pill fade/scale together — not two
// unrelated header widgets.
//
// Stillness: the screen opens at its arrival snap (overview — the full
// hero identity composition) and moves ONLY on user interaction. There is
// no automatic entrance choreography: the sheet never dips, springs, or
// repositions itself. Every state change is a real user gesture (handle
// tap, handle drag, or the product list's own drag), and reduced-motion
// users get the identical still, honest first frame.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/server_social_proof_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/liquid/liquid_launcher.dart';
import 'package:azaman/widgets/marketplace/profile_joystick.dart';
import 'package:azaman/widgets/marketplace/profile_joystick_delegates.dart';
import 'package:azaman/widgets/marketplace/business_result_card.dart'
    show OpenStatus, currentOpenStatus;
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:azaman/widgets/az_icon_tap.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Sheet extents as a fraction of the available height. Design-tunable;
/// the contract is that these are DELIBERATE locked states, not free float.
class MarketStorefrontSnaps {
  MarketStorefrontSnaps._();

  /// Info snap — sheet recedes, market information is revealed behind it.
  static const double info = 0.46;

  /// Overview snap — the arrival composition: full hero identity visible.
  static const double overview = 0.62;

  /// Shopping snap — sheet locked, products own the surface.
  static const double shopping = 0.78;
}

class MarketStorefrontShell extends ConsumerStatefulWidget {
  final BusinessProfile business;
  final AzamanColors colors;

  /// Banner priority is resolved by the caller (showcase → coverImageUrl →
  /// logo → null for the accent-gradient fallback).
  final String? bannerUrl;

  final List<BusinessLocation> locations;
  final List<Map<String, dynamic>> showcaseSlides;
  final bool isFollowing;
  final int unpaidInvoices;

  /// JOYSTICK — whether the durable bookmark contract (backend PR #370,
  /// consumed via the `isBusinessSaved`/`toggleBusinessSaved` seam) says
  /// this business is saved. Drives the Save satellite's state.
  final bool isBookmarked;

  /// JOYSTICK — durable save toggle (server bookmark contract in real
  /// sessions, the local wishlist in demo). Null hides the Save
  /// satellite — no dead shortcuts.
  final VoidCallback? onToggleBookmark;

  /// Whether the market has catalog sections/products (gates the in-sheet
  /// catalog shortcut button).
  final bool hasCatalog;

  /// Vertical-aware label for the catalog shortcut ("Menu", "Products", ...).
  final String catalogLabel;

  /// The product/content surface, as ListView children. The shell owns the
  /// ListView and its scroll controller (the sheet's gesture handoff).
  final List<Widget> Function(BuildContext context) productsBuilder;

  // ── Delegates (all wired by BusinessProfileScreen) ─────────────────────────
  final VoidCallback? onBack;
  final VoidCallback? onToggleFollow;
  final VoidCallback? onShare;
  final VoidCallback? onPrimaryCta;
  final void Function(BusinessProduct product)? onOrderProduct;
  final VoidCallback? onOpenCatalog;
  final VoidCallback? onOpenReviews;
  final VoidCallback? onOpenLocations;
  final VoidCallback? onPayInvoice;
  final void Function(String url)? onLaunch;

  const MarketStorefrontShell({
    super.key,
    required this.business,
    required this.colors,
    required this.bannerUrl,
    required this.locations,
    required this.showcaseSlides,
    required this.isFollowing,
    required this.unpaidInvoices,
    this.isBookmarked = false,
    this.onToggleBookmark,
    required this.hasCatalog,
    required this.catalogLabel,
    required this.productsBuilder,
    this.onBack,
    this.onToggleFollow,
    this.onShare,
    this.onPrimaryCta,
    this.onOrderProduct,
    this.onOpenCatalog,
    this.onOpenReviews,
    this.onOpenLocations,
    this.onPayInvoice,
    this.onLaunch,
  });

  @override
  ConsumerState<MarketStorefrontShell> createState() =>
      _MarketStorefrontShellState();
}

class _MarketStorefrontShellState extends ConsumerState<MarketStorefrontShell> {
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  /// JOYSTICK — locates the hero avatar so the radial burst can anchor
  /// on its live on-screen rect (it straddles the banner edge, so no
  /// static offset is honest).
  final GlobalKey _heroAvatarKey = GlobalKey();

  static const double _infoSnap = MarketStorefrontSnaps.info;
  static const double _overviewSnap = MarketStorefrontSnaps.overview;
  static const double _shoppingSnap = MarketStorefrontSnaps.shopping;

  /// The info panel has fully faded in by this extent (between info and
  /// overview) so the identity block and the info panel never fight.
  static const double _infoVisibleBelow = 0.56;

  double _lastExtent = MarketStorefrontSnaps.overview;

  /// PR D (hero + sheet collapse): the extent now flows through a
  /// ValueNotifier so ONLY the back layer (hero / pill / info) rebuilds
  /// during a drag. The old per-tick setState rebuilt the WHOLE shell —
  /// including the product sheet's ListView — on every frame of the
  /// collapse, a real jank source on the low-end Androids this app
  /// targets.
  final ValueNotifier<double> _extentNotifier = ValueNotifier<double>(
    MarketStorefrontSnaps.overview,
  );

  @override
  void initState() {
    super.initState();
    _sheetController.addListener(_onExtentChanged);
  }

  @override
  void dispose() {
    _extentNotifier.dispose();
    _sheetController.dispose();
    super.dispose();
  }

  double get _extent =>
      _sheetController.isAttached ? _sheetController.size : _overviewSnap;

  // ── Sheet extent → normalized transition progress ───────────────────────────
  // ONE continuous mapping drives every animated piece.

  /// 0 at/below overview → 1 at shopping. Drives the hero collapse and the
  /// compact pill appearance.
  /// [e] is the CURRENT extent value (from [_extentNotifier] during a
  /// back-layer build) — the getters no longer read the controller, so
  /// the back layer can be driven by the notifier alone.
  double _pillProgressOf(double e) {
    final t = (e - _overviewSnap) / (_shoppingSnap - _overviewSnap);
    return t.clamp(0.0, 1.0);
  }

  /// 1 at/below the info-visible line → 0 at overview. Drives the info
  /// panel reveal.
  double _infoProgressOf(double e) {
    final t = (e - _infoSnap) / (_infoVisibleBelow - _infoSnap);
    return (1.0 - t).clamp(0.0, 1.0);
  }

  /// The large hero identity: full at overview (the ARRIVAL composition),
  /// faded out toward the pill (shopping) AND toward the info panel (info
  /// snap).
  ///
  /// AUDIT FIX (2026-10-25): this previously multiplied the info PANEL's
  /// own fade (`_infoProgress`, which is 0 at overview), so the identity
  /// was fully invisible — and pointer-ignored — at the very snap the
  /// design calls the arrival state. The intended window (per
  /// [_infoVisibleBelow]'s contract: the panel is fully faded out by
  /// 0.56, so the two surfaces never fight) is that the identity fades
  /// IN from 0.56 → overview, reaching FULL exactly at the overview snap.
  double _identityOpacityOf(double e) {
    final fromInfo =
        ((e - _infoVisibleBelow) / (_overviewSnap - _infoVisibleBelow)).clamp(
          0.0,
          1.0,
        );
    return (1.0 - _pillProgressOf(e)) * fromInfo;
  }

  void _onExtentChanged() {
    if (!mounted) return;
    final e = _extent;
    // Subtle crossing tick when a drag sweeps past the overview snap.
    if ((_lastExtent - _overviewSnap) * (e - _overviewSnap) < 0) {
      AzamanHaptics.selection();
    }
    _lastExtent = e;
    // Notifies ONLY the back layer (hero / pill / info crossfades) —
    // the product sheet is NOT rebuilt by the collapse.
    _extentNotifier.value = e;
  }

  // ── Grab handle: the deterministic way to change snap states ─────────
  //
  // PR D (hero + sheet collapse). The handle is the ONLY control that
  // guarantees every snap is reachable:
  //   • TAP cycles all three states in a fixed order —
  //     shopping → overview (the arrival hero RETURNS) → info → shopping.
  //     Before, the overview composition was reachable only by a
  //     precise drag, and a tap merely toggled the outer two states.
  //   • DRAG rides the extent directly: down reveals the information
  //     layer, up re-locks shopping, and the release snaps to the
  //     nearest (or flung) state with the shell's spring. Before, a
  //     vertical drag on the handle did NOTHING (the sheet's drag only
  //     lived on the product list).
  // The sheet only ever moves through these real user gestures.

  static const List<double> _cycle = [_shoppingSnap, _overviewSnap, _infoSnap];

  /// The snap nearest to [e].
  double _nearestSnapOf(double e) {
    var best = _cycle.first;
    for (final snap in _cycle) {
      if ((e - snap).abs() < (e - best).abs()) best = snap;
    }
    return best;
  }

  /// The accessibility label for the sheet's current snap.
  String _snapLabelOf(double e) {
    final nearest = _nearestSnapOf(e);
    if (nearest == _shoppingSnap) return 'Products';
    if (nearest == _infoSnap) return 'Market information';
    return 'Overview';
  }

  void _onHandleTap() {
    if (!_sheetController.isAttached) return;
    AzamanHaptics.nav();
    final nearest = _nearestSnapOf(_extent);
    final next = nearest == _shoppingSnap
        ? _overviewSnap
        : (nearest == _overviewSnap ? _infoSnap : _shoppingSnap);
    _sheetController.animateTo(
      next,
      duration: MotionTokens.emphasized,
      curve: MotionTokens.spring,
    );
  }

  void _onHandleDragStart(DragStartDetails details) {}

  void _onHandleDragUpdate(DragUpdateDetails details) {
    if (!_sheetController.isAttached) return;
    // The extent is a fraction of the sheet's available height. Read the
    // REAL render height — the shell's own RenderBox — never
    // MediaQuery.sizeOf: some embedding surfaces (and every widget test
    // harness that overrides the ambient MediaQuery) report a zero size,
    // and a zero height would silently kill the drag.
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox) return;
    final height = renderObject.size.height;
    if (height <= 0) return;
    // Finger down → sheet recedes; finger up → sheet lifts.
    final target = (_extent - details.delta.dy / height).clamp(
      _infoSnap,
      _shoppingSnap,
    );
    try {
      _sheetController.jumpTo(target);
    } catch (_) {
      // Detached mid-drag: nothing to drive.
    }
  }

  void _onHandleDragEnd(DragEndDetails details) {
    if (!_sheetController.isAttached) return;
    AzamanHaptics.nav();
    final e = _extent;
    final v = details.velocity.pixelsPerSecond.dy;
    double target = _nearestSnapOf(e);
    if (v.abs() > 700) {
      // A fling commits ONE step in its direction, never past it; at a
      // boundary the nearest snap keeps the sheet honest.
      final candidates = v > 0
          ? _cycle.where((snap) => snap < e - 0.01).toList()
          : _cycle.where((snap) => snap > e + 0.01).toList();
      if (candidates.isNotEmpty) {
        candidates.sort();
        target = v > 0 ? candidates.last : candidates.first;
      }
    }
    _sheetController.animateTo(
      target,
      duration: MotionTokens.emphasized,
      curve: MotionTokens.spring,
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Back layer: banner + identity + information (behind sheet) ──
          // Rebuilt on every extent tick — and ONLY this layer is: the
          // hero crossfade needs the live extent, the product sheet does
          // not. (PR D jank fix: per-tick setState used to rebuild the
          // whole sheet, products included, on every frame of a drag.)
          ValueListenableBuilder<double>(
            valueListenable: _extentNotifier,
            builder: (context, e, _) {
              final pillT = _pillProgressOf(e);
              final infoT = _infoProgressOf(e);
              final identityT = _identityOpacityOf(e);
              return _backLayer(colors, pillT, infoT, identityT);
            },
          ),
          // ── The sheet ────────────────────────────────────────────────────
          Positioned.fill(
            child: DraggableScrollableSheet(
              expand: false,
              controller: _sheetController,
              minChildSize: _infoSnap,
              maxChildSize: _shoppingSnap,
              snapSizes: const [_overviewSnap],
              snap: true,
              initialChildSize: _overviewSnap,
              builder: (context, scrollController) =>
                  _sheet(colors, scrollController),
            ),
          ),
        ],
      ),
    );
  }

  // ── Back layer ────────────────────────────────────────────────────────────
  // LAYOUT HIERARCHY FIX (PART B, 2026-10-28): the back layer is a REAL
  // two-region COLUMN, not a fullscreen wash with floating overlays.
  //
  //   ┌──────────────────────────────┐
  //   │  TOP REGION — banner band:   │   the store banner image + the
  //   │  banner, action row, hero    │   profile/identity hero. The logo
  //   │  identity, compact pill      │   may straddle the band's edge.
  //   ├──────────────────────────────┤
  //   │  CONTENT AREA — the market   │   NATURAL content flow directly
  //   │  information, behind the     │   BELOW the banner, behind the
  //   │  draggable sheet             │   draggable sheet. NOT a card: no
  //   └──────────────────────────────┘   card background/border/shadow.
  //
  // The old layout painted the banner fullscreen and floated the info
  // panel as a boxed card at `top: safeTop + 64` — overlapping the hero.
  // This restructure is the actual fix: the information OCCUPIES the
  // content area below the banner band, so it can never overlap, sit
  // beside, or appear above the profile or logo, and it reads as page
  // content (no card chrome) on the page background.
  Widget _backLayer(
    AzamanColors colors,
    double pillT,
    double infoT,
    double identityT,
  ) {
    final media = MediaQuery.of(context);
    final safeTop = media.padding.top;
    final business = widget.business;

    // The banner band is sized to hold the identity hero comfortably:
    // logo + ring (78px), md gap, up-to-2-line name, meta line and the
    // social proof line — all under the live text scale, so large-text
    // users never get their hero clipped by the band edge.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final identityReserve =
        78.0 + (12 + 57 + 6 + 18 + 4 + 18) * textScale + AzSpace.xs;
    final bandHeight = safeTop + 72 + identityReserve;

    return Positioned.fill(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Top region: the banner band + identity hero ──────────────
          SizedBox(
            key: const Key('market-banner-band'),
            height: bandHeight,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                // Banner, with a subtle parallax lift as it collapses.
                // Clip.none keeps the parallax translate/scale bleed
                // from clipping the banner inside the band; the content
                // area below paints over any bleed at its top edge.
                Transform.translate(
                  offset: Offset(0, -18 * pillT),
                  child: Transform.scale(
                    scale: 1.0 + (0.05 * pillT),
                    child: _banner(colors),
                  ),
                ),
                // Top action row — always available over the banner strip.
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AzSpace.md,
                      vertical: AzSpace.xs,
                    ),
                    child: Row(
                      children: [
                        _circleButton(
                          colors,
                          HugeIconsStroke.arrowLeft01,
                          'Back',
                          widget.onBack ?? () => Navigator.maybePop(context),
                        ),
                        const Spacer(),
                        _circleButton(
                          colors,
                          widget.isFollowing
                              ? HugeIconsStroke.checkmarkCircle02
                              : HugeIconsStroke.userAdd01,
                          widget.isFollowing ? 'Stop following' : 'Follow',
                          widget.onToggleFollow,
                          tint: widget.isFollowing ? colors.success : null,
                        ),
                        const SizedBox(width: AzSpace.sm),
                        _circleButton(
                          colors,
                          HugeIconsStroke.share03,
                          'Share this store',
                          widget.onShare,
                        ),
                      ],
                    ),
                  ),
                ),
                // Large hero identity block (arrival composition).
                Positioned(
                  top: safeTop + 72,
                  left: AzSpace.lg,
                  right: AzSpace.lg,
                  child: IgnorePointer(
                    ignoring: identityT < 0.05,
                    child: Opacity(
                      opacity: identityT,
                      child: Transform.scale(
                        scale: 1.0 - (0.18 * pillT),
                        child: _identityBlock(business, colors),
                      ),
                    ),
                  ),
                ),
                // Compact market pill — crossfades in as the hero collapses.
                Positioned(
                  top: safeTop + AzSpace.xs,
                  left: AzSpace.md,
                  right: AzSpace.md,
                  child: IgnorePointer(
                    ignoring: pillT < 0.95,
                    child: Opacity(
                      opacity: Curves.easeOutCubic.transform(pillT),
                      child: Transform.scale(
                        scale: 0.96 + (0.04 * pillT),
                        child: Center(child: _compactPill(business, colors)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // ── Content area: market information, BELOW the banner ────────
          // The natural content region of the page. It sits behind the
          // draggable sheet on arrival (the sheet covers it) and is
          // revealed only when the user pulls the sheet to the info
          // snap. Page background, never a card.
          Expanded(
            child: ColoredBox(
              key: const Key('market-content-area'),
              color: colors.background,
              child: IgnorePointer(
                ignoring: infoT < 0.95,
                child: Opacity(
                  opacity: Curves.easeOutCubic.transform(infoT),
                  child: _infoPanel(business, colors),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner(AzamanColors colors) {
    final bannerUrl = widget.bannerUrl;
    if (bannerUrl == null || bannerUrl.isEmpty) {
      // No real banner: the accent gradient + storefront mark. A coherent
      // hero that never looks broken (and never invents fake imagery).
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.accent, colors.accent.withValues(alpha: 0.55)],
          ),
        ),
        child: Center(
          child: Icon(
            HugeIconsStroke.store01,
            size: 72,
            color: Colors.white.withValues(alpha: 0.35),
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        AzamanNetworkImage(
          imageUrl: bannerUrl,
          fit: BoxFit.cover,
          placeholder: (_, __) => _bannerGradientFallback(colors),
          errorWidget: (_, __, ___) => _bannerGradientFallback(colors),
        ),
        // Legibility scrim for the identity/pill overlays.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black54, Colors.transparent, Colors.black38],
              stops: [0.0, 0.5, 1.0],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bannerGradientFallback(AzamanColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.accent, colors.accent.withValues(alpha: 0.55)],
        ),
      ),
    );
  }

  Widget _identityBlock(BusinessProfile business, AzamanColors colors) {
    return Column(
      key: const Key('market-identity-hero'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Logo / profile image, straddling the banner. PROFILE LIQUID
        // DIAL (2026-10-27): tap opens the persistent icon-only goo dial
        // — up opens the real catalog destination, down opens the story
        // viewer only when the authoritative story contract says a story
        // is active, right rides the durable bookmark seam, left opens
        // the MANDATORY show-less confirmation. HOLD opens the full
        // action menu as a bottom sheet so the extra shortcuts (Share,
        // Reviews, Follow) stay reachable — the joystick does not
        // replace them.
        ProfileJoystick(
          key: _heroAvatarKey,
          semanticLabel: 'Market shortcuts',
          semanticHint:
              'Tap to open quick actions. Drag up for '
              '${widget.catalogLabel.toLowerCase()}, down for story, '
              'right to save, left to show less. Hold for the full menu.',
          actions: _joystickActions(),
          // HOLD presents the FULL action menu from the bottom, reusing
          // the shell's real wired shortcuts (bookmark / share / follow /
          // reviews) with their real availability conditions.
          onLongPress: _openShortcutsSheet,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: _logoAvatar(business, colors, radius: 36),
          ),
        ),
        const SizedBox(height: AzSpace.md),
        // Market name — the strongest element on the page.
        Text(
          business.businessName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
            height: 1.1,
            shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
          ),
        ),
        if (business.isTesting) ...[
          const SizedBox(height: AzSpace.xs + 2),
          const TestingTag(ink: Colors.white, fill: Color(0xCC15181C)),
        ],
        const SizedBox(height: AzSpace.xs + 2),
        // One minimal meta line — the current screen's metadata dump is
        // deliberately NOT carried into the hero.
        _identityMeta(business, colors),
        const SizedBox(height: AzSpace.xs),
        _identitySocialProof(business, colors),
      ],
    );
  }

  /// SOCIAL PROOF (AZM-backend PR #372) — the friends/friends-of-friends
  /// follow counts. Shown ONLY on a successful response with a non-zero
  /// direct-friends anchor: loading, failure, demo mode, and honest
  /// zeros all render NOTHING. A follow is NOT a visit — the label only
  /// ever claims "Followed by", never "visited by".
  Widget _identitySocialProof(BusinessProfile business, AzamanColors colors) {
    final proof = ref.watch(serverSocialProofProvider(business.id));
    final line = proof.maybeWhen(data: socialProofLine, orElse: () => null);
    if (line == null) return const SizedBox.shrink();
    return Text(
      line,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
      ),
    );
  }

  Widget _identityMeta(BusinessProfile business, AzamanColors colors) {
    final parts = <String>[BusinessCategories.labelFor(business.category)];
    final status = _openStatusLabel();
    if (status != null) parts.add(status);
    if (business.reviewCount > 0) {
      parts.add('★ ${business.averageRating.toStringAsFixed(1)}');
    }
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AzSpace.md,
        vertical: AzSpace.xs + 1,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.30),
        borderRadius: AzRadius.brXl,
      ),
      child: Text(
        parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.92),
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String? _openStatusLabel() {
    final primary = _primaryLocation;
    final hours = primary?.operatingHours;
    if (hours == null || hours.isEmpty) return null;
    switch (currentOpenStatus(hours)) {
      case OpenStatus.open:
        return 'Open now';
      case OpenStatus.closingSoon:
        return 'Closing soon';
      case OpenStatus.closed:
        return 'Closed';
      case OpenStatus.unknown:
        return null;
    }
  }

  BusinessLocation? get _primaryLocation {
    if (widget.locations.isEmpty) return null;
    return widget.locations.firstWhere(
      (l) => l.isPrimary,
      orElse: () => widget.locations.first,
    );
  }

  // ── JOYSTICK — the radial shortcut fan (directional shortcuts) ────────────
  //
  // §9.4 vocabulary: long-press the hero avatar and the wired shortcuts
  // (Save / Share / Follow / Reviews) burst out around it with the ONE
  // shared gesture language (LiquidLauncher — kPopSpring launch, goo-rim
  // merge, one confirm() haptic per pick, reduced-motion honored inside).
  // Satellites are built ONLY from live delegates: a shortcut that has no
  // wired action does not appear. Opening and dismissal are silent (the
  // launcher's contract); every pick plays exactly one confirm() haptic
  // inside the launcher, then closes the route and runs the delegate.

  /// WORKSTREAM A — the hero joystick's four directions, ALL wired to
  /// the shell's real delegates. Unavailable directions carry a null
  /// delegate: the satellite renders honestly dimmed and a release on it
  /// fires nothing.
  ProfileJoystickActions _joystickActions() {
    final business = widget.business;
    final hasActiveStory = business.storyState?.hasActiveStory == true;
    return ProfileJoystickActions(
      menu: ProfileJoystickAction(
        icon: HugeIconsStroke.menuRestaurant,
        label: widget.catalogLabel,
        onRelease: widget.hasCatalog && widget.onOpenCatalog != null
            ? widget.onOpenCatalog
            : null,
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
        icon: widget.isBookmarked
            ? HugeIconsSolid.bookmark01
            : HugeIconsStroke.bookmark01,
        label: widget.isBookmarked ? 'Saved' : 'Save',
        onRelease: widget.onToggleBookmark,
        unavailableLabel: 'Unavailable',
      ),
      showLess: ProfileJoystickAction(
        icon: HugeIconsStroke.viewOff,
        label: 'Show less',
        // The release only OPENS the mandatory confirmation; the real
        // service call happens after an explicit confirm.
        onRelease: () => openJoystickShowLessConfirm(context, ref, business),
      ),
    );
  }

  List<LiquidLauncherItem> _joystickItems() {
    final items = <LiquidLauncherItem>[];
    void add(IconData icon, String label, VoidCallback action) {
      items.add(
        LiquidLauncherItem(
          icon: icon,
          label: label,
          onTap: () {
            Navigator.of(context).pop(); // close the open surface
            action();
          },
        ),
      );
    }

    if (widget.onToggleBookmark != null) {
      add(
        widget.isBookmarked
            ? HugeIconsSolid.bookmark01
            : HugeIconsStroke.bookmark01,
        widget.isBookmarked ? 'Saved' : 'Save',
        widget.onToggleBookmark!,
      );
    }
    if (widget.onShare != null) {
      add(HugeIconsStroke.share03, 'Share', widget.onShare!);
    }
    if (widget.onToggleFollow != null) {
      add(
        widget.isFollowing ? HugeIconsStroke.tick02 : HugeIconsStroke.userAdd01,
        widget.isFollowing ? 'Following' : 'Follow',
        widget.onToggleFollow!,
      );
    }
    if (widget.onOpenReviews != null) {
      add(HugeIconsSolid.star, 'Reviews', widget.onOpenReviews!);
    }
    return items;
  }

  /// HOLD outcome (2026-10-27): the full action menu from the BOTTOM.
  /// Reuses the shell's real wired shortcuts and their real
  /// availability conditions — no invented actions, no second radial.
  /// Nothing wired → nothing opens (honest silence).
  void _openShortcutsSheet() {
    final items = _joystickItems();
    if (items.isEmpty) return;
    final colors = ref.read(themeProvider).colors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          key: const Key('market-shortcuts-sheet'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Text(
                'Market shortcuts',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: colors.textSecondary,
                ),
              ),
            ),
            for (final item in items)
              ListTile(
                key: Key('market-shortcut-${item.label}'),
                leading: Icon(item.icon, color: colors.accent),
                title: Text(
                  item.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                onTap: item.onTap,
              ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _logoAvatar(
    BusinessProfile business,
    AzamanColors colors, {
    required double radius,
  }) {
    final logoUrl = business.logoUrl;
    if (logoUrl != null && logoUrl.isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: colors.card,
        foregroundColor: colors.textPrimary,
        child: ClipOval(
          child: SizedBox(
            width: radius * 2,
            height: radius * 2,
            child: AzamanNetworkImage(imageUrl: logoUrl, fit: BoxFit.cover),
          ),
        ),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.card,
      child: Icon(HugeIconsStroke.store01, size: radius, color: colors.accent),
    );
  }

  Widget _compactPill(BusinessProfile business, AzamanColors colors) {
    return Container(
      key: const Key('market-compact-pill'),
      padding: const EdgeInsets.symmetric(
        horizontal: AzSpace.xs + 6,
        vertical: AzSpace.xs + 1,
      ),
      decoration: BoxDecoration(
        color: colors.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(AzRadius.pill),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 5),
            color: Colors.black.withValues(alpha: 0.10),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _logoAvatar(business, colors, radius: 15),
          const SizedBox(width: AzSpace.sm),
          Flexible(
            child: Text(
              business.businessName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Information panel (behind the sheet) ───────────────────────────────────
  // Reuses BusinessProfile fields only — no second data model. Sections
  // render only when their data exists; a market with no public information
  // renders no panel at all (never an empty shell).
  Widget _infoPanel(BusinessProfile business, AzamanColors colors) {
    final children = <Widget>[];

    final description = business.description?.trim() ?? '';
    if (description.isNotEmpty) {
      children.add(_infoTitle(colors, 'About this market'));
      children.add(const SizedBox(height: AzSpace.sm));
      children.add(
        Text(
          description,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13,
            height: 1.45,
          ),
        ),
      );
      children.add(const SizedBox(height: AzSpace.lg));
    }

    final primary = _primaryLocation;
    final hours = primary?.operatingHours;
    if (hours != null && hours.isNotEmpty) {
      children.add(_infoTitle(colors, 'Hours'));
      children.add(const SizedBox(height: AzSpace.sm));
      children.add(
        Text(
          _formatHours(hours),
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12.5,
            height: 1.5,
          ),
        ),
      );
      children.add(const SizedBox(height: AzSpace.lg));
    }

    if (primary != null && primary.address.isNotEmpty) {
      children.add(_infoTitle(colors, 'Location'));
      children.add(const SizedBox(height: AzSpace.sm));
      children.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              HugeIconsStroke.location01,
              size: 16,
              color: colors.textTertiary,
            ),
            const SizedBox(width: AzSpace.sm),
            Expanded(
              child: Text(
                primary.address,
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ),
          ],
        ),
      );
      if (widget.locations.length > 1) {
        children.add(const SizedBox(height: AzSpace.xs));
        children.add(
          _infoActionRow(
            colors,
            HugeIconsStroke.location01,
            'All locations (${widget.locations.length})',
            widget.onOpenLocations,
          ),
        );
      }
      children.add(const SizedBox(height: AzSpace.lg));
    }

    final contacts = <Widget>[];
    if ((business.phoneNumber ?? '').isNotEmpty) {
      contacts.add(
        _infoActionRow(
          colors,
          HugeIconsStroke.call,
          business.phoneNumber!,
          () => widget.onLaunch?.call('tel:${business.phoneNumber}'),
        ),
      );
    }
    if ((business.contactEmail ?? '').isNotEmpty) {
      contacts.add(
        _infoActionRow(
          colors,
          HugeIconsStroke.mail01,
          business.contactEmail!,
          () => widget.onLaunch?.call('mailto:${business.contactEmail}'),
        ),
      );
    }
    if ((business.website ?? '').isNotEmpty) {
      contacts.add(
        _infoActionRow(
          colors,
          HugeIconsStroke.link01,
          business.website!,
          () => widget.onLaunch?.call(business.website!),
        ),
      );
    }
    if (contacts.isNotEmpty) {
      children.add(_infoTitle(colors, 'Contact'));
      children.add(const SizedBox(height: AzSpace.xs));
      children.addAll(contacts);
      children.add(const SizedBox(height: AzSpace.lg));
    }

    if (business.reviewCount > 0) {
      children.add(
        _infoActionRow(
          colors,
          HugeIconsSolid.star,
          '★ ${business.averageRating.toStringAsFixed(1)} · '
          '${business.reviewCount} reviews',
          widget.onOpenReviews,
        ),
      );
      children.add(const SizedBox(height: AzSpace.lg));
    }

    if (widget.showcaseSlides.isNotEmpty) {
      children.add(_infoTitle(colors, 'Showcase'));
      children.add(const SizedBox(height: AzSpace.sm));
      children.add(_showcaseGallery(colors));
      children.add(const SizedBox(height: AzSpace.lg));
    }

    if (children.isEmpty) return const SizedBox.shrink();

    // PART B FIX: the information is PAGE CONTENT in the content area
    // below the banner — NOT a card. No card background, no rounded
    // border, no shadow, no enclosing card padding: only natural page
    // padding so the section reads as the market's own page body.
    return SingleChildScrollView(
      key: const Key('market-info-panel'),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _infoTitle(AzamanColors colors, String title) {
    return Text(
      title,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 14.5,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  Widget _infoActionRow(
    AzamanColors colors,
    IconData icon,
    String label,
    VoidCallback? onTap,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null
          ? null
          : () {
              AzamanHaptics.nav();
              onTap();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AzSpace.xs + 1),
        child: Row(
          children: [
            Icon(icon, size: 16, color: colors.textTertiary),
            const SizedBox(width: AzSpace.xs + 4),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: onTap != null ? colors.accent : colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _showcaseGallery(AzamanColors colors) {
    return SizedBox(
      height: 120,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        itemCount: widget.showcaseSlides.length,
        separatorBuilder: (_, __) => const SizedBox(width: AzSpace.sm),
        itemBuilder: (context, index) {
          final slide = widget.showcaseSlides[index];
          return Container(
            width: 180,
            decoration: BoxDecoration(
              borderRadius: AzRadius.brLg,
              color: colors.softSurface,
            ),
            clipBehavior: Clip.antiAlias,
            child: AzamanNetworkImage(
              imageUrl: slide['mediaUrl'] ?? '',
              fit: BoxFit.cover,
              placeholder: (_, __) => ColoredBox(color: colors.divider),
              errorWidget: (_, __, ___) => ColoredBox(color: colors.divider),
            ),
          );
        },
      ),
    );
  }

  String _formatHours(Map<String, dynamic> hours) {
    return hours.entries
        .take(7)
        .map((e) => '${_capitalize(e.key)} ${e.value}')
        .join('  ·  ');
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  // ── The sheet ──────────────────────────────────────────────────────────────
  Widget _sheet(AzamanColors colors, ScrollController scrollController) {
    final business = widget.business;
    return Container(
      key: const Key('market-storefront-sheet'),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        children: [
          // Grab handle — physical but extremely subtle. TAP cycles
          // the three locked states deterministically; DRAG rides the
          // extent and snaps on release. Screen readers get the sheet
          // as a real button with its current snap announced.
          //
          // The GestureDetector is the ValueListenableBuilder's CHILD,
          // deliberately: a per-tick builder rebuild would hand
          // RawGestureDetector a fresh set of tear-off callbacks and
          // RESET the drag recognizers mid-drag — exactly the gesture
          // this handle owns. The stable child keeps the recognizers
          // alive while only the Semantics value follows the extent.
          ValueListenableBuilder<double>(
            valueListenable: _extentNotifier,
            child: GestureDetector(
              key: const Key('market-storefront-handle'),
              behavior: HitTestBehavior.opaque,
              onTap: _onHandleTap,
              onVerticalDragStart: _onHandleDragStart,
              onVerticalDragUpdate: _onHandleDragUpdate,
              onVerticalDragEnd: _onHandleDragEnd,
              child: Container(
                width: double.infinity,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  vertical: AzSpace.sm,
                  horizontal: AzSpace.lg,
                ),
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textTertiary.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(AzRadius.pill),
                  ),
                ),
              ),
            ),
            builder: (context, e, child) => Semantics(
              button: true,
              label: 'Market sheet',
              value: _snapLabelOf(e),
              hint:
                  'Tap to move between products, overview and '
                  'market information. Drag to change directly.',
              child: child,
            ),
          ),
          // Action row: primary market CTA + the vertical content
          // shortcuts + rare utilities.
          _sheetActions(business, colors),
          // Product/content surface — the sheet's one and only scrollable.
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: EdgeInsets.only(
                top: AzSpace.md,
                bottom: MediaQuery.of(context).padding.bottom + AzSpace.xxl,
              ),
              children: widget.productsBuilder(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetActions(BusinessProfile business, AzamanColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.xs,
        AzSpace.lg,
        AzSpace.sm,
      ),
      child: Row(
        children: [
          Expanded(child: _primaryCta(business, colors)),
          if (widget.hasCatalog) ...[
            const SizedBox(width: AzSpace.sm),
            _iconAction(
              colors,
              HugeIconsStroke.menuRestaurant,
              widget.catalogLabel,
              widget.onOpenCatalog,
            ),
          ],
          const SizedBox(width: AzSpace.sm),
          _iconAction(
            colors,
            HugeIconsStroke.moreHorizontal,
            'More',
            _openMoreSheet,
          ),
        ],
      ),
    );
  }

  Widget _primaryCta(BusinessProfile business, AzamanColors colors) {
    return GestureDetector(
      key: const Key('market-primary-cta'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AzamanHaptics.confirm();
        widget.onPrimaryCta?.call();
      },
      child: Container(
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
        decoration: BoxDecoration(
          color: colors.accent,
          borderRadius: BorderRadius.circular(AzRadius.pill),
          boxShadow: [
            BoxShadow(
              color: colors.accent.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _ctaIcon(business),
              size: 17,
              color: colors.isDark ? Colors.white : Colors.white,
            ),
            const SizedBox(width: AzSpace.xs + 2),
            Flexible(
              child: Text(
                _ctaLabel(business),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _iconAction(
    AzamanColors colors,
    IconData icon,
    String tooltip,
    VoidCallback? onTap,
  ) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AzamanHaptics.nav();
          onTap?.call();
        },
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.softSurface,
            borderRadius: BorderRadius.circular(AzRadius.pill),
            border: Border.all(color: colors.divider),
          ),
          child: Icon(icon, size: 19, color: colors.textSecondary),
        ),
      ),
    );
  }

  // Rare utilities live in the "More" sheet, not on the storefront.
  Future<void> _openMoreSheet() async {
    final colors = widget.colors;
    final business = widget.business;
    final rows = <Widget>[];

    if ((business.phoneNumber ?? '').isNotEmpty) {
      rows.add(
        _moreRow(colors, HugeIconsStroke.call, 'Call', () {
          Navigator.pop(context);
          widget.onLaunch?.call('tel:${business.phoneNumber}');
        }),
      );
    }
    if ((business.address ?? '').isNotEmpty) {
      rows.add(
        _moreRow(colors, HugeIconsStroke.route01, 'Directions', () {
          Navigator.pop(context);
          widget.onLaunch?.call(
            'https://maps.google.com/?q=${Uri.encodeComponent(business.address!)}',
          );
        }),
      );
    }
    rows.add(
      _moreRow(colors, HugeIconsStroke.share01, 'Share', () {
        Navigator.pop(context);
        widget.onShare?.call();
      }),
    );
    if (widget.onOpenReviews != null) {
      rows.add(
        _moreRow(colors, HugeIconsSolid.star, 'Reviews', () {
          Navigator.pop(context);
          widget.onOpenReviews!();
        }),
      );
    }
    if (widget.locations.length > 1 && widget.onOpenLocations != null) {
      rows.add(
        _moreRow(
          colors,
          HugeIconsStroke.location01,
          'All locations (${widget.locations.length})',
          () {
            Navigator.pop(context);
            widget.onOpenLocations!();
          },
        ),
      );
    }
    if (widget.unpaidInvoices > 0 && widget.onPayInvoice != null) {
      rows.add(
        _moreRow(
          colors,
          HugeIconsStroke.invoice01,
          'Pay invoice (${widget.unpaidInvoices})',
          () {
            Navigator.pop(context);
            widget.onPayInvoice!();
          },
        ),
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: AzSpace.md),
            ...rows,
            const SizedBox(height: AzSpace.md),
          ],
        ),
      ),
    );
  }

  Widget _moreRow(
    AzamanColors colors,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return ListTile(
      leading: Icon(icon, color: colors.accent, size: 20),
      title: Text(
        label,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      onTap: () {
        AzamanHaptics.nav();
        onTap();
      },
    );
  }

  Widget _circleButton(
    AzamanColors colors,
    IconData icon,
    String label,
    VoidCallback? onTap, {
    Color? tint,
  }) {
    return AzIconTap(
      label: label,
      onTap: () {
        AzamanHaptics.nav();
        onTap?.call();
      },
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: tint ?? Colors.white, size: 19),
      ),
    );
  }

  // ── Vertical-aware CTA labels (moved from BusinessProfileScreen) ───────────
  static String _ctaLabel(BusinessProfile business) {
    switch (business.category) {
      case 'FOOD_BEVERAGE':
        return 'Order Now';
      // Real estate shows its listings (the catalog); only a hotel books a
      // room here (storePrimaryRoute), so only a hotel says so.
      case 'REAL_ESTATE':
        return 'See listings';
      case 'HOSPITALITY':
        return 'Book a Room';
      case 'LOGISTICS':
        return 'Book a Seat';
      case 'RETAIL':
      case 'TECHNOLOGY':
        return 'Shop Now';
      case 'HEALTH_WELLNESS':
      case 'FREELANCE_SERVICES':
        return 'Book Service';
      case 'EDUCATION':
        return 'Enroll Now';
      case 'ENTERTAINMENT':
        return 'Get Tickets';
      case 'FINANCIAL_SERVICES':
        return 'View Plans';
      default:
        return 'Order Now';
    }
  }

  static IconData _ctaIcon(BusinessProfile business) {
    switch (business.category) {
      case 'FOOD_BEVERAGE':
        return HugeIconsStroke.restaurant01;
      case 'REAL_ESTATE':
        return HugeIconsStroke.building03;
      case 'HOSPITALITY':
        return HugeIconsStroke.hotel01;
      case 'LOGISTICS':
        return HugeIconsStroke.bus01;
      case 'RETAIL':
      case 'TECHNOLOGY':
        return HugeIconsStroke.shoppingBag01;
      case 'HEALTH_WELLNESS':
      case 'FREELANCE_SERVICES':
        return HugeIconsStroke.ruler;
      case 'EDUCATION':
        return HugeIconsStroke.mortarboard01;
      case 'ENTERTAINMENT':
        return HugeIconsStroke.ticket01;
      case 'FINANCIAL_SERVICES':
        return HugeIconsStroke.bank;
      default:
        return HugeIconsStroke.shoppingBag01;
    }
  }
}
