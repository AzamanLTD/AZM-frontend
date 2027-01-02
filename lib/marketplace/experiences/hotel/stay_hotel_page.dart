// =============================================================================
// STAY HOTEL PAGE — a hotel, laid out the way a guest decides.
//
// Photo first (a full-bleed swipe gallery that the marketplace card's cover
// flies into), then the name and the facts, the host, what the place has, the
// building to walk floor by floor and door by door, or each place in turn when
// the manager published that instead (StayRoomExplorer), the
// room types as large photo cards, how guests rated it, where it is, and an inline
// section that carries the price and the way to pick dates. In a retreat the
// bar speaks for the stay on show and takes it to booking.
//
// A manager who published a storefront design gets that instead at the top
// (StayStorefront: by floor, independent stays or a retreat); the photos and
// the facts follow it. An absent, unknown or invalid design keeps this page.
//
// Everything is read from the business and the hotel inventory the store page
// already loads. Nothing is invented: an unknown rating, host history or
// position shows "—" or is left out, a price the hotel has not set is
// "Price unavailable", and the map is a drawn street pattern with the real
// address, never a claim of exact position. The page books nothing; every
// button opens the existing booking flow.
//
// Tiers (plan U.4): Full eases the gallery and fades sections in, Lite and
// Still show the page at rest. No frosted glass; round buttons are solid.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:azaman/theme/merchant_identity.dart' show storefrontInitials;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_explorer.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_page.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show StoreIdentityPill, StoreCrest, StoreWaterline, storefrontCoverHeroTag;
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart'
    show storefrontExperienceProvider;
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/marketplace/stay_kind_switch.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// Collapse differences in spelling without losing qualifiers such as
/// free, paid, or in the lobby. Keep the first label for display.
final _wireless = RegExp(r'\bwi[\s\u2010-\u2015-]*fi\b');
String stayAmenityKey(String label) => label
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(_wireless, 'wifi');

/// The icon for an amenity the hotel lists, by what its words say.
IconData stayAmenityIcon(String label) {
  final t = stayAmenityKey(label);
  if (t.contains('wifi') || t.contains('internet')) {
    return HugeIconsStroke.wifi01;
  }
  if (t.contains('pool') || t.contains('swim')) return HugeIconsStroke.swimming;
  if (t.contains('gym') || t.contains('fitness')) {
    return HugeIconsStroke.dumbbell01;
  }
  if (t.contains('spa') || t.contains('massage') || t.contains('sauna')) {
    return HugeIconsStroke.sparkles;
  }
  if (t.contains('restaurant') ||
      t.contains('breakfast') ||
      t.contains('dining')) {
    return HugeIconsStroke.restaurant01;
  }
  if (t.contains('bar') || t.contains('lounge') || t.contains('coffee')) {
    return HugeIconsStroke.coffee01;
  }
  if (t.contains('park')) return HugeIconsStroke.parkingAreaSquare;
  if (t.contains('concierge') || t.contains('reception') || t.contains('24')) {
    return HugeIconsStroke.userAccount;
  }
  if (t.contains('tv')) return HugeIconsStroke.tv01;
  if (t.contains('bath') || t.contains('shower')) {
    return HugeIconsStroke.bathtub01;
  }
  if (t.contains('shuttle') || t.contains('airport') || t.contains('car')) {
    return HugeIconsStroke.car01;
  }
  if (t.contains('security') || t.contains('safe')) {
    return HugeIconsStroke.shield01;
  }
  return HugeIconsStroke.checkmarkCircle02;
}

/// How many of the loaded reviews gave each star (index 0 = 1 star).
List<int> stayRatingCounts(List<BusinessReview> reviews) {
  final counts = List<int>.filled(5, 0);
  for (final r in reviews) {
    if (r.rating >= 1 && r.rating <= 5) counts[r.rating - 1]++;
  }
  return counts;
}

/// "From GH₵ 350.00" for the booking summary: the lowest confirmed cedi rate
/// across the hotel's open rooms, else null.
String? stayFromPriceLabel(List<HotelRoom> rooms) {
  if (rooms.isEmpty) return null;
  final types = hotelRoomTypes(rooms);
  for (final t in types) {
    final ghs = AzMoney.ghsExact(t.fromPriceGhs);
    if (ghs != null) return ghs;
  }
  return null;
}

/// The lowest price for the day, or null when no room is let for the day.
String? stayFromDayPriceLabel(List<HotelRoom> rooms) {
  StayPrice? least;
  for (final r in rooms) {
    final p = r.isBookable ? r.dayPrice : null;
    if (p != null && (least == null || p.magnitude < least.magnitude)) {
      least = p;
    }
  }
  return least?.label;
}

class StayHotelPage extends ConsumerStatefulWidget {
  const StayHotelPage({
    super.key,
    required this.business,
    this.logoLeft = false,
    this.landingKey,
    this.hideMark,
    required this.photos,
    required this.locations,
    required this.isBookmarked,
    required this.onBack,
    required this.onShare,
    this.isFollowing = false,
    this.onToggleFollow,
    required this.onToggleBookmark,
    required this.onBook,
    required this.onBookRoomType,
    this.onOpenSections,
    this.publishedDesign,
    this.initialRoomId,
    this.beforeRooms,
    this.venueFirst = false,
    required this.onOpenReviews,
    required this.onLaunch,
    required this.loadReviews,
    this.bills,
  });

  final BusinessProfile business;
  final bool logoLeft;
  final GlobalKey? landingKey;
  final ValueListenable<bool>? hideMark;

  /// Cover and showcase photos, best first (the first is the card's cover).
  final List<String> photos;
  final List<BusinessLocation> locations;
  final bool isBookmarked;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final bool isFollowing;
  final VoidCallback? onToggleFollow;
  final VoidCallback onToggleBookmark;

  /// Opens the booking flow on every room.
  final VoidCallback onBook;
  final VoidCallback? onOpenSections;
  final StorePresentation? publishedDesign;
  final String? initialRoomId;
  final Widget? beforeRooms;
  final bool venueFirst;

  /// Opens the booking flow on one room type (the hotel's exact label), or
  /// on every room when the group mixes labels.
  final void Function(HotelRoomTypeSummary type) onBookRoomType;
  final VoidCallback onOpenReviews;
  final void Function(String url) onLaunch;

  /// The hotel's most recent public reviews (the screen's own service).
  final Future<List<BusinessReview>> Function() loadReviews;

  /// Unpaid bills at this hotel, shown under the rooms when there are any.
  final Widget? bills;

  @override
  ConsumerState<StayHotelPage> createState() => _StayHotelPageState();
}

class _StayHotelPageState extends ConsumerState<StayHotelPage> {
  /// Leaves the room picked in the building (or none) for the booking flow,
  /// which opens on it with the same dates and guests.
  void _carryRoom(String? roomId) {
    final decision = ref.read(
      stayDecisionProvider(widget.business.bizId).notifier,
    );
    decision.state = roomId == null
        ? decision.state.copyWith(clearRoom: true)
        : decision.state.copyWith(roomId: roomId);
  }

  /// A room type opens its own page; Reserve there opens the booking flow.
  void _openRoom(HotelRoomTypeSummary type) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StayRoomPage(
          hotelName: widget.business.businessName,
          isTesting: widget.business.isTesting,
          type: type,
          onReserve: () {
            Navigator.of(context).maybePop();
            _carryRoom(null);
            widget.onBookRoomType(type);
          },
        ),
      ),
    );
  }

  /// The stay a retreat was moved to, by id; the live list decides whether it
  /// is still there.
  String? _leadId;

  final _scroll = ScrollController();
  late final Future<List<BusinessReview>> _reviews = widget
      .loadReviews()
      .catchError((_) => const <BusinessReview>[]);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final b = widget.business;
    final rooms = ref.watch(storefrontHotelRoomsProvider(b.bizId));
    // Nothing published, still loading or failed all keep the building.
    final experience = ref
        .watch(storefrontExperienceProvider(b.id))
        .valueOrNull;
    final layout = stayLayoutFor(experience);
    final design =
        widget.publishedDesign ??
        StorePresentation.fromExperience(experience, 'HOSPITALITY');
    final listed = rooms.valueOrNull ?? const <HotelRoom>[];
    final forDay = ref.watch(
      stayDecisionProvider(b.bizId).select((d) => d.forDay),
    );
    final offer = watchStayLeadOffer(
      ref,
      design: design,
      bizId: b.bizId,
      rooms: listed,
      leadId: _leadId,
    );
    final size = MediaQuery.sizeOf(context);
    final safeTop = MediaQuery.paddingOf(context).top;
    final galleryHeight = math.min(size.height * 0.5, 252.0);
    // The shell already includes its navigation band in the bottom inset.
    final clearance = navBandClearance(context);
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : azTierOf(context, ref);
    final venue = b.stayVenue;
    final leadWithVenue = widget.venueFirst && venue != null;
    final beforeRooms = leadWithVenue
        ? Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: _VenueFacts(venue: venue, colors: colors),
          )
        : widget.beforeRooms;
    final galleryFirst = design == null && beforeRooms == null;
    final barAt = galleryFirst ? math.max(100.0, galleryHeight - 40) : 104.0;
    double progress() {
      final offset = _scroll.hasClients ? _scroll.offset : 0.0;
      final fraction = (offset / barAt).clamp(0.0, 1.0);
      return switch (tier) {
        AzTier.full => Curves.easeInOut.transform(fraction),
        AzTier.lite => fraction,
        AzTier.still => fraction < .5 ? 0 : 1,
      };
    }

    Widget gallery() => _Gallery(
      photos: widget.photos,
      heroTag: storefrontCoverHeroTag(b.id),
      height: galleryHeight,
      accent: colors.accent,
    );

    // A designed Stay opens with rooms, even if there are no gallery images.
    // Put the seam on the actual header, never on an inset photo further down.
    Widget waterline() => IgnorePointer(
      key: BusinessTide.sheetKeyOf(context),
      child: ListenableBuilder(
        listenable: _scroll,
        builder: (context, _) => StoreCrest(
          paintKey: const Key('stay-waterline'),
          painter: StoreWaterline(
            settle: tier == AzTier.full,
            front: colors.background,
            rear: Color.lerp(colors.background, colors.accent, .24)!,
            strength: design == null ? 1 : .28,
            swell: tier == AzTier.full ? math.sin(progress() * math.pi) : 0,
            travel: tier == AzTier.still
                ? 0
                : progress() * (tier == AzTier.full ? 1 : .35),
          ),
        ),
      ),
    );
    final roomTypes = _Rooms(
      rooms: rooms,
      colors: colors,
      onType: _openRoom,
      onRetry: () => ref.invalidate(storefrontHotelRoomsProvider(b.bizId)),
    );
    void continueWith(HotelRoom room) {
      _carryRoom(room.id);
      widget.onBook();
    }

    final booking = Padding(
      padding: EdgeInsets.fromLTRB(
        design == null ? 0 : 16,
        12,
        design == null ? 0 : 16,
        6,
      ),
      child: _BookingSummary(
        colors: colors,
        price: rooms.valueOrNull == null
            ? null
            : forDay
            ? stayFromDayPriceLabel(rooms.valueOrNull!)
            : stayFromPriceLabel(rooms.valueOrNull!),
        forDay: forDay,
        offer: offer,
        loading: rooms.isLoading,
        hasRooms: (rooms.valueOrNull ?? const []).isNotEmpty,
        onTap: () {
          _carryRoom(offer?.room.id);
          widget.onBook();
        },
      ),
    );
    return Scaffold(
      key: const Key('stay-hotel-page'),
      backgroundColor: colors.background,
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scroll,
            slivers: [
              if (beforeRooms case final events?)
                SliverToBoxAdapter(
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 166),
                      child: events,
                    ),
                  ),
                ),
              if (design == null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: galleryFirst ? safeTop + 8 : 0,
                    ),
                    child: Stack(
                      children: [
                        gallery(),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 44,
                          child: waterline(),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: ColoredBox(
                    color: Color.lerp(colors.background, colors.accent, .10)!,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            beforeRooms == null ? safeTop + 166 : 12,
                            20,
                            0,
                          ),
                          child: _DesignHead(
                            business: b,
                            colors: colors,
                            namedInHero:
                                design.template == 'retreat' &&
                                listed.isNotEmpty,
                          ),
                        ),
                        SizedBox(height: 14, child: waterline()),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: ColoredBox(
                    key: const Key('stay-designed-sheet'),
                    color: colors.background,
                    // Loading, failed and empty are said by the room list.
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        booking,
                        listed.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  20,
                                  0,
                                ),
                                child: roomTypes,
                              )
                            : StayStorefront(
                                presentation: design,
                                business: b,
                                rooms: listed,
                                colors: colors,
                                initialRoomId: widget.initialRoomId,
                                initialLeadId: _leadId,
                                onLead: (r) => setState(() => _leadId = r.id),
                                onContinue: continueWith,
                                onAboutType: _openRoom,
                              ),
                      ],
                    ),
                  ),
                ),
                if (widget.onOpenSections case final open?)
                  SliverToBoxAdapter(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: open,
                      child: const Text('Store sections'),
                    ),
                  ),
                if (widget.photos.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                      child: ClipRRect(
                        borderRadius: AzRadius.brXl,
                        child: gallery(),
                      ),
                    ),
                  ),
              ],
              SliverToBoxAdapter(
                child: Container(
                  key: const Key('stay-facts-sheet'),
                  color: colors.background,
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Facts(business: b, colors: colors, rooms: rooms),
                      if (!leadWithVenue && venue != null)
                        _VenueFacts(venue: venue, colors: colors),
                      if (design == null) booking,
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Transform.translate(
                  offset: Offset.zero,
                  child: Container(
                    color: colors.background,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Divider(colors),
                        _HostCard(business: b, colors: colors),
                        _Divider(colors),
                        _Amenities(
                          amenities: b.amenities,
                          roomAmenities: rooms.valueOrNull,
                          colors: colors,
                        ),
                        _Divider(colors),
                        // With a design, every room is already above.
                        // Loading, failed and empty are said once, by the
                        // room types below.
                        if (design == null) ...[
                          if (listed.isNotEmpty) ...[
                            StayRoomExplorer(
                              bizId: b.bizId,
                              business: b,
                              layout: layout,
                              initialRoomId: widget.initialRoomId,
                              rooms: listed,
                              colors: colors,
                              onContinue: continueWith,
                              onAboutType: _openRoom,
                            ),
                            _Divider(colors),
                          ],
                          roomTypes,
                        ],
                        if (widget.bills != null) ...[
                          const SizedBox(height: AzSpace.lg),
                          widget.bills!,
                        ],
                        _Divider(colors),
                        FutureBuilder<List<BusinessReview>>(
                          future: _reviews,
                          builder: (context, snap) => _Reviews(
                            business: b,
                            reviews: snap.data ?? b.reviews,
                            colors: colors,
                            onOpen: widget.onOpenReviews,
                          ),
                        ),
                        _Divider(colors),
                        _Neighbourhood(
                          business: b,
                          locations: widget.locations,
                          colors: colors,
                          onLaunch: widget.onLaunch,
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: const Key('stay-report'),
                            onPressed: () => reportStore(context, b),
                            style: TextButton.styleFrom(
                              foregroundColor: colors.textSecondary,
                              minimumSize: const Size(0, 44),
                              padding: EdgeInsets.zero,
                            ),
                            icon: const Icon(HugeIconsStroke.flag01, size: 18),
                            label: const Text('Report this place'),
                          ),
                        ),
                        SizedBox(height: clearance + 24),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final follow = widget.onToggleFollow != null;
                // The follow button and gap occupy an extra 56 on the right.
                final pillWidth = (width - (follow ? 192 : 136)).clamp(
                  0.0,
                  212.0,
                );
                final pillLeft = (width - pillWidth) / 2 - (follow ? 28 : 0);
                final start = widget.logoLeft ? 24.0 : (width - 78) / 2;
                final hidden = widget.hideMark;
                final face = _HotelMark(business: b, colors: colors, size: 78);
                return ListenableBuilder(
                  listenable: _scroll,
                  child: hidden == null
                      ? face
                      : ValueListenableBuilder<bool>(
                          valueListenable: hidden,
                          child: face,
                          builder: (_, hide, child) =>
                              Opacity(opacity: hide ? 0 : 1, child: child),
                        ),
                  builder: (context, child) {
                    final pin = progress();
                    final fade = ((pin - .56) / .39).clamp(0.0, 1.0);
                    final solidBar = fade > 0;
                    final side = 78.0 - 42.0 * pin;
                    final slide = widget.logoLeft ? pin * (2 - pin) : pin;
                    return Stack(
                      key: design == null
                          ? null
                          : const Key('stay-design-head'),
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: EdgeInsets.fromLTRB(12, safeTop + 6, 12, 8),
                          color: colors.background.withValues(alpha: fade),
                          child: Row(
                            children: [
                              _RoundButton(
                                key: const Key('stay-back'),
                                icon: HugeIconsStroke.arrowLeft01,
                                label: 'Back',
                                onTap: widget.onBack,
                                colors: colors,
                              ),
                              Expanded(
                                child: solidBar
                                    ? IgnorePointer(
                                        ignoring: fade < .5,
                                        child: Opacity(
                                          opacity: fade,
                                          child: Center(
                                            child: SizedBox(
                                              width: pillWidth,
                                              child: StoreIdentityPill(
                                                business: b,
                                                colors: colors,
                                                controller: _scroll,
                                                reservePortrait: true,
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              if (follow) ...[
                                _RoundButton(
                                  key: const Key('storefront-follow'),
                                  icon: widget.isFollowing
                                      ? HugeIconsStroke.tick02
                                      : HugeIconsStroke.userAdd01,
                                  label: widget.isFollowing
                                      ? 'Following'
                                      : 'Follow',
                                  onTap: widget.onToggleFollow!,
                                  colors: colors,
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (!solidBar) ...[
                                _RoundButton(
                                  key: const Key('stay-share'),
                                  icon: HugeIconsStroke.share01,
                                  label: 'Share',
                                  onTap: widget.onShare,
                                  colors: colors,
                                ),
                                const SizedBox(width: 8),
                              ],
                              _RoundButton(
                                key: const Key('stay-save'),
                                icon: widget.isBookmarked
                                    ? HugeIconsSolid.favourite
                                    : HugeIconsStroke.favourite,
                                label: widget.isBookmarked
                                    ? 'Remove from saved'
                                    : 'Save',
                                onTap: widget.onToggleBookmark,
                                colors: colors,
                                tint: widget.isBookmarked
                                    ? colors.danger
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        // The same measured face travels from the cover into
                        // the 36-point slot seven points inside the name pill.
                        Positioned(
                          left: start + (pillLeft + 7 - start) * slide,
                          top: safeTop + 76 - 64 * pin,
                          width: side,
                          height: side,
                          child: IgnorePointer(
                            child: ExcludeSemantics(
                              child: RepaintBoundary(
                                key: widget.landingKey,
                                child: FittedBox(
                                  key: const Key('business-header-mark'),
                                  child: child,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ── Gallery ────────────────────────────────────────────────────────────────

class _Gallery extends StatefulWidget {
  const _Gallery({
    required this.photos,
    required this.heroTag,
    required this.height,
    required this.accent,
  });

  final List<String> photos;
  final String heroTag;
  final double height;
  final Color accent;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  final _page = PageController();
  int _i = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return SizedBox(
      key: const Key('stay-gallery'),
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (photos.isEmpty)
            const StayFacadeHero(height: 0)
          else
            PageView.builder(
              controller: _page,
              itemCount: photos.length,
              onPageChanged: (i) => setState(() => _i = i),
              itemBuilder: (context, i) {
                final img = AzamanNetworkImage(
                  imageUrl: photos[i],
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const StayFacadeHero(height: 0),
                );
                return i == 0 ? Hero(tag: widget.heroTag, child: img) : img;
              },
            ),
          // A scrim under the top controls and the page curve, not a blur.
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 110,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x80000000), Color(0x00000000)],
                  ),
                ),
              ),
            ),
          ),
          if (photos.length > 1)
            Positioned(
              right: 16,
              bottom: 44,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xB3000000),
                  borderRadius: AzRadius.brPill,
                ),
                child: Text(
                  '${_i + 1} / ${photos.length}',
                  key: const Key('stay-gallery-count'),
                  style: AzText.bodyS.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          if (photos.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 40,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < math.min(photos.length, 7); i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _i ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _i ? Colors.white : Colors.white54,
                        borderRadius: AzRadius.brPill,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.colors,
    this.tint,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final AzamanColors colors;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: colors.background,
      elevation: 2,
      shadowColor: const Color(0x33000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          AzamanHaptics.selection();
          onTap();
        },
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, size: 22, color: tint ?? colors.textPrimary),
        ),
      ),
    ),
  );
}

// ── Facts ──────────────────────────────────────────────────────────────────

class _VenueFacts extends StatelessWidget {
  const _VenueFacts({required this.venue, required this.colors});

  final StayVenue venue;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('stay-venue-facts'),
    color: colors.background,
    padding: const EdgeInsets.symmetric(vertical: AzSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Host an event',
          style: AzText.title.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          venue.description,
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
      ],
    ),
  );
}

class _Facts extends StatelessWidget {
  const _Facts({
    required this.business,
    required this.colors,
    required this.rooms,
  });

  final BusinessProfile business;
  final AzamanColors colors;
  final AsyncValue<List<HotelRoom>> rooms;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final place = [
      if ((b.subcategory ?? '').trim().isNotEmpty) b.subcategory!.trim(),
      if ((b.address ?? '').trim().isNotEmpty) b.address!.trim(),
    ].join(' · ');
    final list = rooms.valueOrNull;
    final topRated = b.averageRating >= 4.7 && b.reviewCount >= 20;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                b.businessName,
                key: const Key('stay-title'),
                style: AzText.display.copyWith(color: colors.textPrimary),
              ),
            ),
            if (b.isTesting)
              Padding(
                padding: const EdgeInsets.only(top: 10, left: 8),
                child: TestingTag(ink: colors.textPrimary),
              )
            else if (b.isVerified)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 8),
                child: Icon(
                  HugeIconsSolid.checkmarkBadge01,
                  color: colors.accent,
                  size: 22,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          place.isEmpty ? '—' : place,
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AzSpace.md),
        Row(
          children: [
            Icon(HugeIconsSolid.star, size: 16, color: colors.textPrimary),
            const SizedBox(width: 4),
            Text(
              b.averageRating > 0 ? b.averageRating.toStringAsFixed(2) : '—',
              style: AzText.bodyL.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            Flexible(
              child: Text(
                b.reviewCount > 0
                    ? '  ·  ${b.reviewCount} review${b.reviewCount == 1 ? '' : 's'}'
                    : '  ·  No reviews yet',
                style: AzText.bodyL.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.md),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (topRated)
              _Pill(
                'Top rated',
                HugeIconsSolid.checkmarkBadge01,
                colors.accent,
                colors,
              ),
            if (list != null && list.isNotEmpty)
              _Pill(
                '${list.where((r) => r.isBookable).length} rooms open',
                HugeIconsStroke.bed,
                colors.textSecondary,
                colors,
              ),
            if (daysSold(list ?? const []) case final hours?)
              _Pill(
                'By the day, ${hours.from} to ${hours.until}',
                HugeIconsStroke.sun03,
                colors.textSecondary,
                colors,
              ),
            _Pill(
              'Pay in cedis',
              HugeIconsStroke.shield01,
              colors.textSecondary,
              colors,
            ),
          ],
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.icon, this.tint, this.colors);
  final String label;
  final IconData icon;
  final Color tint;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: colors.softSurface,
      borderRadius: AzRadius.brPill,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: tint),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: AzText.bodyS.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Divider extends StatelessWidget {
  const _Divider(this.colors);
  final AzamanColors colors;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Container(height: 1, color: colors.divider),
  );
}

// ── Host ───────────────────────────────────────────────────────────────────

/// The property's logo, or its initial, as a squircle.
class _HotelMark extends StatelessWidget {
  const _HotelMark({
    required this.business,
    required this.colors,
    required this.size,
  });
  final BusinessProfile business;
  final AzamanColors colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final logo = b.logoUrl?.trim();
    final initial = ColoredBox(
      color: colors.accent,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            storefrontInitials(b.businessName),
            style: AzText.titleL.copyWith(color: _inkOn(colors.accent)),
          ),
        ),
      ),
    );
    return ClipPath(
      clipper: ShapeBorderClipper(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.32 * 2),
        ),
      ),
      child: SizedBox.square(
        dimension: size,
        child: logo == null || logo.isEmpty
            ? initial
            : ColoredBox(
                color: colors.background,
                child: AzamanNetworkImage(
                  imageUrl: logo,
                  fit: BoxFit.contain,
                  placeholder: (_, _) => initial,
                  errorWidget: (_, _, _) => initial,
                ),
              ),
      ),
    );
  }
}

/// Whose storefront this is, above a published design.
class _DesignHead extends StatelessWidget {
  const _DesignHead({
    required this.business,
    required this.colors,
    required this.namedInHero,
  });
  final bool namedInHero;
  final BusinessProfile business;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (namedInHero)
        const Spacer()
      else
        Expanded(
          child: Text(
            business.businessName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AzText.titleL.copyWith(color: colors.textPrimary),
          ),
        ),
      const SizedBox(width: 12),
      Text('STAY', style: AzText.eyebrow.copyWith(color: colors.textSecondary)),
    ],
  );
}

class _HostCard extends StatelessWidget {
  const _HostCard({required this.business, required this.colors});
  final BusinessProfile business;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final since = (b.createdAt == null || b.createdAt!.year < 2015)
        ? null
        : '${b.createdAt!.year}';
    return Row(
      key: const Key('stay-host'),
      children: [
        _HotelMark(business: b, colors: colors, size: 56),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hosted by ${b.businessName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (b.isTesting)
                    'Testing business'
                  else if (b.isVerified)
                    'Verified business',
                  if (since != null) 'On Azaman since $since',
                ].join(' · '),
                style: AzText.bodyS.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Amenities ──────────────────────────────────────────────────────────────

class _Amenities extends StatelessWidget {
  const _Amenities({
    required this.amenities,
    required this.roomAmenities,
    required this.colors,
  });

  final List<String> amenities;
  final List<HotelRoom>? roomAmenities;
  final AzamanColors colors;

  List<String> get _all {
    final seen = <String>{};
    final out = <String>[];
    for (final a in [
      ...amenities,
      for (final r in roomAmenities ?? const <HotelRoom>[]) ...r.amenities,
    ]) {
      final t = a.trim();
      if (t.isEmpty || !seen.add(stayAmenityKey(t))) continue;
      out.add(t);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    if (all.isEmpty) return const SizedBox.shrink();
    final shown = all.take(8).toList();
    final property = amenities.map(stayAmenityKey).toSet();
    final alsoListsRoomFeatures = all.any(
      (label) => !property.contains(stayAmenityKey(label)),
    );
    final singleColumn = MediaQuery.textScalerOf(context).scale(16) > 20;
    return Column(
      key: const Key('stay-amenities'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'What this place offers',
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
        if (alsoListsRoomFeatures) ...[
          const SizedBox(height: 6),
          Text(
            'Some features depend on your room. Check the room details before booking.',
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: AzSpace.lg),
        Wrap(
          runSpacing: 18,
          children: [
            for (final a in shown)
              FractionallySizedBox(
                widthFactor: singleColumn ? 1 : 0.5,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Row(
                    children: [
                      Icon(
                        stayAmenityIcon(a),
                        size: 24,
                        color: colors.textPrimary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          a,
                          style: AzText.body.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (all.length > shown.length) ...[
          const SizedBox(height: AzSpace.lg),
          SizedBox(
            height: 48,
            width: double.infinity,
            child: OutlinedButton(
              key: const Key('stay-amenities-all'),
              onPressed: () => _showAll(context, all),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.textPrimary),
                shape: const RoundedRectangleBorder(
                  borderRadius: AzRadius.brMd,
                ),
              ),
              child: Text('Show all ${all.length} amenities'),
            ),
          ),
        ],
      ],
    );
  }

  void _showAll(BuildContext context, List<String> all) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.background,
      shape: const RoundedRectangleBorder(borderRadius: AzRadius.sheetTop),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Text(
              'What this place offers',
              style: AzText.titleL.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 12),
            for (final a in all)
              Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: colors.divider)),
                ),
                child: Row(
                  children: [
                    Icon(
                      stayAmenityIcon(a),
                      size: 24,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        a,
                        style: AzText.bodyL.copyWith(color: colors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Rooms ──────────────────────────────────────────────────────────────────

class _Rooms extends StatelessWidget {
  const _Rooms({
    required this.rooms,
    required this.colors,
    required this.onType,
    required this.onRetry,
  });

  final AsyncValue<List<HotelRoom>> rooms;
  final AzamanColors colors;
  final void Function(HotelRoomTypeSummary) onType;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('stay-rooms'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Rooms & suites',
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AzSpace.lg),
        rooms.when(
          loading: () => Column(
            children: [
              for (var i = 0; i < 2; i++) ...[
                SkeletonBlock(
                  height: 220,
                  borderRadius: BorderRadius.circular(AzRadius.xl),
                ),
                const SizedBox(height: 10),
                const SkeletonBlock(height: 18, width: 180),
                const SizedBox(height: 8),
                const SkeletonBlock(height: 14, width: 120),
                const SizedBox(height: 24),
              ],
            ],
          ),
          error: (_, __) => Column(
            children: [
              Text(
                'Couldn\'t load the rooms. Check your connection.',
                style: AzText.body.copyWith(color: colors.textSecondary),
              ),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
          data: (list) {
            if (list.isEmpty) {
              return Text(
                'This stay hasn\'t put its rooms on Azaman yet.',
                style: AzText.body.copyWith(color: colors.textSecondary),
              );
            }
            final types = hotelRoomTypes(list);
            return Column(
              children: [
                for (final t in types) ...[
                  _RoomCard(type: t, colors: colors, onTap: () => onType(t)),
                  const SizedBox(height: 28),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
    required this.type,
    required this.colors,
    required this.onTap,
  });

  final HotelRoomTypeSummary type;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = type;
    final images = <String>{
      for (final r in t.rooms)
        for (final i in r.imageUrls)
          if (i.trim().isNotEmpty) i,
    }.take(4).toList();
    final ghs = AzMoney.ghsExact(t.fromPriceGhs);
    final facts = [
      'Sleeps ${t.maxCapacity}',
      if (t.bed != null) t.bed!,
    ].join(' · ');
    return Semantics(
      button: true,
      label: '${t.type}, ${t.priceLabel}',
      child: GestureDetector(
        key: Key('stay-room-${t.type}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AzamanHaptics.selection();
          onTap();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: ClipPath(
                clipper: ShapeBorderClipper(
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(AzRadius.xxl * 1.6),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (images.isEmpty)
                      StayRoomThumb(
                        roomType: t.roomType ?? t.type,
                        accent: colors.accent,
                      )
                    else
                      PageView(
                        children: [
                          for (final i in images)
                            AzamanNetworkImage(imageUrl: i, fit: BoxFit.cover),
                        ],
                      ),
                    Positioned(
                      left: 14,
                      top: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: AzRadius.brPill,
                        ),
                        child: Text(
                          t.openCount == 0
                              ? 'None open'
                              : '${t.openCount} of ${t.rooms.length} open',
                          style: AzText.bodyS.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (images.length > 1)
                      Positioned(
                        right: 14,
                        bottom: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: const BoxDecoration(
                            color: Color(0xB3000000),
                            borderRadius: AzRadius.brPill,
                          ),
                          child: Text(
                            '${images.length} photos · swipe',
                            style: AzText.bodyS.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              t.type,
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              facts,
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: ghs ?? 'Price unavailable',
                    style: AzText.bodyL.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (ghs != null || t.fromPriceUsdc != null)
                    TextSpan(
                      text: ' night',
                      style: AzText.bodyL.copyWith(color: colors.textSecondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Reviews ────────────────────────────────────────────────────────────────

class _Reviews extends StatelessWidget {
  const _Reviews({
    required this.business,
    required this.reviews,
    required this.colors,
    required this.onOpen,
  });

  final BusinessProfile business;
  final List<BusinessReview> reviews;
  final AzamanColors colors;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final counts = stayRatingCounts(reviews);
    final loaded = counts.fold<int>(0, (a, c) => a + c);
    return Column(
      key: const Key('stay-reviews'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Guest reviews',
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AzSpace.lg),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.averageRating > 0
                      ? b.averageRating.toStringAsFixed(1)
                      : '—',
                  style: AzText.hero.copyWith(color: colors.textPrimary),
                ),
                Text(
                  b.reviewCount > 0
                      ? '${b.reviewCount} reviews'
                      : 'No reviews yet',
                  style: AzText.bodyS.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                children: [
                  if (loaded == 0)
                    Text(
                      b.reviewCount > 0
                          ? 'The breakdown appears once reviews load.'
                          : 'Be the first to review after your stay.',
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    )
                  else
                    for (var s = 5; s >= 1; s--)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 14,
                              child: Text(
                                '$s',
                                style: AzText.bodyS.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: AzRadius.brPill,
                                child: LinearProgressIndicator(
                                  value: loaded == 0
                                      ? 0
                                      : counts[s - 1] / loaded,
                                  minHeight: 6,
                                  backgroundColor: colors.softSurface,
                                  valueColor: AlwaysStoppedAnimation(
                                    colors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
        if (loaded > 0 && loaded < b.reviewCount)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Bars show the $loaded most recent reviews.',
              style: AzText.bodyS.copyWith(color: colors.textTertiary),
            ),
          ),
        if (reviews.isNotEmpty) ...[
          const SizedBox(height: AzSpace.lg),
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: math.min(reviews.length, 6),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) =>
                  _ReviewCard(review: reviews[i], colors: colors),
            ),
          ),
        ],
        const SizedBox(height: AzSpace.lg),
        SizedBox(
          height: 48,
          width: double.infinity,
          child: OutlinedButton(
            key: const Key('stay-reviews-all'),
            onPressed: onOpen,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.textPrimary,
              side: BorderSide(color: colors.textPrimary),
              shape: const RoundedRectangleBorder(borderRadius: AzRadius.brMd),
            ),
            child: Text(
              b.reviewCount > 0
                  ? 'Show all ${b.reviewCount} reviews'
                  : 'See reviews',
            ),
          ),
        ),
      ],
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.review, required this.colors});
  final BusinessReview review;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final r = review;
    final name = r.reviewerUsername.isEmpty ? 'Guest' : r.reviewerUsername;
    return Container(
      width: 270,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: BorderRadius.circular(AzRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipPath(
                clipper: ShapeBorderClipper(
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(36 * 0.32 * 2),
                  ),
                ),
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: r.reviewerProfilePictureUrl == null
                      ? ColoredBox(
                          color: colors.accent,
                          child: Center(
                            child: Text(
                              name.characters.first.toUpperCase(),
                              style: AzText.body.copyWith(color: Colors.white),
                            ),
                          ),
                        )
                      : AzamanNetworkImage(
                          imageUrl: r.reviewerProfilePictureUrl,
                          fit: BoxFit.cover,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.body.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(HugeIconsSolid.star, size: 14, color: colors.textPrimary),
              const SizedBox(width: 3),
              Text(
                '${r.rating}',
                style: AzText.bodyS.copyWith(color: colors.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Text(
              (r.comment ?? '').trim().isEmpty
                  ? 'Rated this stay.'
                  : r.comment!,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Neighbourhood ──────────────────────────────────────────────────────────

class _Neighbourhood extends StatelessWidget {
  const _Neighbourhood({
    required this.business,
    required this.locations,
    required this.colors,
    required this.onLaunch,
  });

  final BusinessProfile business;
  final List<BusinessLocation> locations;
  final AzamanColors colors;
  final void Function(String url) onLaunch;

  @override
  Widget build(BuildContext context) {
    final loc = locations.isEmpty
        ? null
        : locations.firstWhere(
            (l) => l.isPrimary,
            orElse: () => locations.first,
          );
    final parts = <String>[];
    for (final p in [
      loc?.address ?? business.address,
      loc?.city,
      loc?.region,
    ]) {
      final t = p?.trim() ?? '';
      if (t.isEmpty) continue;
      final low = t.toLowerCase();
      if (parts.any((e) => e.toLowerCase().contains(low))) continue;
      parts.add(t);
    }
    final address = parts.join(', ');
    final lat = loc?.latitude, lng = loc?.longitude;
    final url = lat != null && lng != null
        ? 'https://www.google.com/maps/search/?api=1&query=$lat,$lng'
        : address.isEmpty
        ? null
        : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}';
    return Column(
      key: const Key('stay-where'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Where you\'ll be',
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          address.isEmpty ? '—' : address,
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AzSpace.lg),
        ClipRRect(
          borderRadius: BorderRadius.circular(AzRadius.xl),
          child: SizedBox(
            height: 180,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _StreetsPainter(
                    seed: business.id.hashCode,
                    ground: Color.lerp(
                      colors.softSurface,
                      colors.textPrimary,
                      0.05,
                    )!,
                    road: Color.lerp(
                      colors.softSurface,
                      colors.textPrimary,
                      0.16,
                    )!,
                    park: colors.accent.withValues(alpha: 0.22),
                  ),
                ),
                Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x40000000),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      HugeIconsSolid.bed,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (url != null) ...[
          const SizedBox(height: AzSpace.md),
          SizedBox(
            height: 48,
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('stay-directions'),
              onPressed: () => onLaunch(url),
              icon: const Icon(HugeIconsStroke.mapsLocation01, size: 20),
              label: const Text('Get directions'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.textPrimary),
                shape: const RoundedRectangleBorder(
                  borderRadius: AzRadius.brMd,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A drawn street pattern, the same for a given hotel: a picture of "the
/// neighbourhood", not a survey. The pin sits in the middle.
class _StreetsPainter extends CustomPainter {
  _StreetsPainter({
    required this.seed,
    required this.ground,
    required this.road,
    required this.park,
  });

  final int seed;
  final Color ground, road, park;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final rnd = math.Random(seed);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * (0.08 + rnd.nextDouble() * 0.5),
          size.height * (0.1 + rnd.nextDouble() * 0.5),
          size.width * 0.28,
          size.height * 0.3,
        ),
        const Radius.circular(18),
      ),
      Paint()..color = park,
    );
    final major = Paint()
      ..color = road
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final minor = Paint()
      ..color = road
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 5; i++) {
      final y = size.height * (0.1 + 0.2 * i) + rnd.nextDouble() * 12;
      final p = Path()
        ..moveTo(-10, y)
        ..quadraticBezierTo(
          size.width * 0.5,
          y + (rnd.nextDouble() - 0.5) * 50,
          size.width + 10,
          y + (rnd.nextDouble() - 0.5) * 30,
        );
      canvas.drawPath(p, i == 2 ? major : minor);
    }
    for (var i = 0; i < 6; i++) {
      final x = size.width * (0.05 + 0.18 * i) + rnd.nextDouble() * 14;
      final p = Path()
        ..moveTo(x, -10)
        ..quadraticBezierTo(
          x + (rnd.nextDouble() - 0.5) * 40,
          size.height * 0.5,
          x + (rnd.nextDouble() - 0.5) * 30,
          size.height + 10,
        );
      canvas.drawPath(p, i == 3 ? major : minor);
    }
  }

  @override
  bool shouldRepaint(_StreetsPainter old) =>
      old.seed != seed || old.ground != ground || old.road != road;
}

// ── Booking summary ─────────────────────────────────────────────────────────────

/// Black or white, whichever reads on [ground].
Color _inkOn(Color ground) =>
    ground.computeLuminance() > .179 ? Colors.black : Colors.white;

class _BookingSummary extends StatelessWidget {
  const _BookingSummary({
    required this.colors,
    required this.price,
    required this.forDay,
    required this.offer,
    required this.loading,
    required this.hasRooms,
    required this.onTap,
  });

  final AzamanColors colors;

  /// The property's lowest cedi rate, used while there is no [offer].
  final String? price;

  /// The guest is looking for a room for the day.
  final bool forDay;

  /// The one stay the button books, when the page shows one at a time.
  final StayLeadOffer? offer;
  final bool loading;
  final bool hasRooms;
  final VoidCallback onTap;

  // Break only before the rate basis. On compact phones the last digit
  // of the amount must never fall onto the next line with "per night".
  Widget _rate(BuildContext context, String amount, String per) {
    final money = AzText.titleL.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w800,
    );
    final basis = AzText.body.copyWith(color: colors.textSecondary);
    final scaler = MediaQuery.textScalerOf(context);
    final inherited = DefaultTextStyle.of(context).style;
    final direction = Directionality.of(context);
    TextSpan rate(bool split) => TextSpan(
      style: inherited,
      children: [
        TextSpan(text: amount, style: money),
        if (per.isNotEmpty)
          TextSpan(
            text: split ? '\n$per' : ' $per',
            semanticsLabel: ' $per',
            style: basis,
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final together = rate(false);
        final split =
            per.isNotEmpty &&
            TextPainter.computeWidth(
                  text: together,
                  textDirection: direction,
                  textScaler: scaler,
                ) >
                bounds.maxWidth;
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(
            split ? rate(true) : together,
            key: const Key('stay-bar-price'),
            softWrap: false,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = _inkOn(colors.accent);
    final offer = this.offer;
    final label = offer?.name ?? (price == null ? 'Price unavailable' : 'From');
    final amount = offer?.amount ?? price;
    final per = offer != null
        ? offer.per
        : forDay
        ? 'for the day'
        : '/ night';
    final choose = forDay ? 'Choose a day' : 'Choose dates';
    final words = loading
        ? const SkeletonBlock(height: 34, width: 120)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                key: const Key('stay-bar-label'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AzText.bodyS.copyWith(color: colors.textSecondary),
              ),
              if (amount != null) _rate(context, amount, per),
            ],
          );
    final button = FilledButton(
      key: const Key('stay-choose-dates'),
      onPressed: hasRooms
          ? () {
              AzamanHaptics.selection();
              onTap();
            }
          : null,
      style: FilledButton.styleFrom(
        backgroundColor: colors.accent,
        foregroundColor: ink,
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(AzRadius.xxl * 1.2),
        ),
      ),
      child: Text(
        choose,
        semanticsLabel: offer == null ? null : '$choose for ${offer.name}',
        textAlign: TextAlign.center,
        style: AzText.bodyL.copyWith(color: ink, fontWeight: FontWeight.w800),
      ),
    );
    final largeText = MediaQuery.textScalerOf(context).scale(10) / 10 > 1.35;
    return Material(
      key: const Key('stay-sticky-bar'),
      color: colors.surface,
      elevation: 8,
      shadowColor: const Color(0x40000000),
      shape: ContinuousRectangleBorder(
        borderRadius: BorderRadius.circular(AzRadius.xxl * 1.6),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
        child: LayoutBuilder(
          builder: (context, box) =>
              (largeText && box.maxWidth < 420) ||
                  (amount != null && amount.length > 12 && box.maxWidth < 360)
              // Side by side, large words would break in the middle.
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    words,
                    const SizedBox(height: AzSpace.sm),
                    button,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: words),
                    const SizedBox(width: AzSpace.md),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .55),
                      child: button,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
