// =============================================================================
// ROOM DOSSIER CONTENT — floor-plan-first room detail (TASK-015)
//
// The blueprint's detailPresentation for hotels is `roomDossier`. This file is
// the CONTENT the shared `MarketplaceDossierSheet` (TASK-011) renders — the
// scaffold, handle, eyebrow and glass substrate all come from TASK-011; this
// file only supplies the body:
//
//   1. a mini floor plan with the tapped room's footprint highlighted and
//      springing in,
//   2. a horizontal gallery with drag-to-explore parallax (the image layer
//      drifts at 0.75× the page velocity while the caption rides at full
//      velocity),
//   3. the amenities as a grid of glyph+label cells. Never a Chip. (Type,
//      floor, sleeps and beds now live on the room card at the top.)
//
// The amenity icon mapper deliberately mirrors the booking screen's private
// `_hotelAmenityIcon` (that screen deletes its copy in this task); a shared
// export would have touched the screen's internals for no behavioural gain.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/stay_room_card.dart';

IconData _amenityIcon(String amenity) {
  final a = amenity.toLowerCase();
  if (a.contains('wifi') || a.contains('wi-fi') || a.contains('internet')) {
    return HugeIconsStroke.wifi01;
  }
  if (a == 'ac' || a.contains('air') || a.contains('a/c')) {
    return HugeIconsStroke.snow;
  }
  if (a.contains('tv')) return HugeIconsStroke.tv01;
  if (a.contains('pool') || a.contains('spa')) return HugeIconsStroke.pool;
  if (a.contains('gym') || a.contains('fitness')) {
    return HugeIconsStroke.dumbbell01;
  }
  if (a.contains('breakfast') || a.contains('coffee')) {
    return HugeIconsStroke.coffee01;
  }
  if (a.contains('kitchen')) return HugeIconsStroke.kitchenUtensils;
  if (a.contains('sofa') || a.contains('lounge')) return HugeIconsStroke.sofa01;
  return HugeIconsStroke.checkmarkCircle02;
}

class RoomDossierContent extends StatelessWidget {
  final HotelRoom room;
  final List<HotelRoom> floorMates;
  final AzamanColors colors;

  /// The server's stay quote for this room and the chosen dates, [nights]
  /// long (0: no dates chosen), and whether the quote is still loading. They
  /// feed the room card's availability and total; without them the card says
  /// "—" rather than guess.
  final RoomQuote? quote;
  final int nights;
  final bool pricing;

  const RoomDossierContent({
    super.key,
    required this.room,
    required this.floorMates,
    required this.colors,
    this.quote,
    this.nights = 0,
    this.pricing = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StayRoomCard(
          room: room,
          quote: quote,
          nights: nights,
          pricing: pricing,
        ),
        const SizedBox(height: AzSpace.md),
        StayRoomPreview(
          roomType: room.roomType == 'ROOM' ? null : room.roomType,
          bed: room.bedConfig,
          mutedColor: colors.textTertiary,
        ),
        const SizedBox(height: AzSpace.md),
        _PlanHero(room: room, floorMates: floorMates, colors: colors),
        if (room.imageUrls.isNotEmpty) ...[
          const SizedBox(height: AzSpace.md),
          _ParallaxGallery(
            images: room.imageUrls,
            roomNumber: room.roomNumber,
            colors: colors,
          ),
        ],
        if (room.amenities.isNotEmpty) ...[
          const SizedBox(height: AzSpace.md),
          Text(
            'AMENITIES',
            style: AzText.eyebrow.copyWith(color: colors.textTertiary),
          ),
          const SizedBox(height: AzSpace.sm),
          _amenityGrid(),
        ],
      ],
    );
  }

  Widget _amenityGrid() {
    return Wrap(
      spacing: AzSpace.sm,
      runSpacing: AzSpace.sm,
      children: [
        for (final amenity in room.amenities.take(8))
          _SpecCell(
            icon: _amenityIcon(amenity),
            label: amenity,
            value: '',
            colors: colors,
          ),
      ],
    );
  }
}

class _SpecCell extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final AzamanColors colors;

  const _SpecCell({
    required this.icon,
    required this.label,
    required this.value,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      padding: const EdgeInsets.all(AzSpace.sm),
      decoration: BoxDecoration(
        color: colors.softSurface.withValues(alpha: 0.6),
        borderRadius: AzRadius.brMd,
        border: Border.all(color: colors.divider.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colors.accent),
          const SizedBox(height: AzSpace.xs),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AzText.caption.copyWith(color: colors.textTertiary),
          ),
          if (value.isNotEmpty) ...[
            const SizedBox(height: AzSpace.xxs),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.bodyS.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanHero extends StatelessWidget {
  final HotelRoom room;
  final List<HotelRoom> floorMates;
  final AzamanColors colors;

  const _PlanHero({
    required this.room,
    required this.floorMates,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final ordered = [...floorMates]
      ..sort((a, b) {
        final na = int.tryParse(a.roomNumber) ?? 0;
        final nb = int.tryParse(b.roomNumber) ?? 0;
        return na.compareTo(nb);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              HugeIconsStroke.mapsLocation01,
              size: 15,
              color: colors.textTertiary,
            ),
            const SizedBox(width: AzSpace.xs),
            Text(
              'FLOOR PLAN',
              style: AzText.eyebrow.copyWith(color: colors.textTertiary),
            ),
            const Spacer(),
            Text(
              room.floor == null ? 'Ground level' : 'Floor ${room.floor}',
              style: AzText.caption.copyWith(color: colors.textTertiary),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.sm),
        Container(
          height: 148,
          width: double.infinity,
          padding: const EdgeInsets.all(AzSpace.md),
          decoration: BoxDecoration(
            color: colors.softSurface.withValues(alpha: 0.5),
            borderRadius: AzRadius.brLg,
            border: Border.all(color: colors.divider.withValues(alpha: 0.5)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final mate in ordered) ...[
                  _PlanFootprint(
                    room: mate,
                    focused: mate.id == room.id,
                    colors: colors,
                  ),
                  const SizedBox(width: AzSpace.sm),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PlanFootprint extends StatelessWidget {
  final HotelRoom room;
  final bool focused;
  final AzamanColors colors;

  const _PlanFootprint({
    required this.room,
    required this.focused,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final bookable = room.isBookable;
    final tile = Container(
      width: 56,
      height: 92,
      padding: const EdgeInsets.all(AzSpace.xs),
      decoration: BoxDecoration(
        color: focused
            ? colors.accent.withValues(alpha: 0.14)
            : bookable
            ? colors.surface
            : colors.card.withValues(alpha: 0.5),
        borderRadius: AzRadius.brSm,
        border: Border.all(
          color: focused
              ? colors.accent
              : colors.divider.withValues(alpha: 0.55),
          width: focused ? 1.5 : 0.8,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(
            bookable ? HugeIconsStroke.bedSingle01 : HugeIconsStroke.cancel01,
            size: 14,
            color: focused ? colors.accent : colors.textTertiary,
          ),
          Text(
            room.roomNumber,
            style: AzText.label.copyWith(
              color: focused ? colors.accent : colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              bookable ? (room.nightly?.short ?? '—') : '—',
              style: AzText.caption.copyWith(
                color: colors.textTertiary,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
    if (!focused) return tile;
    return Semantics(
      label: 'Room ${room.roomNumber} is highlighted on the floor plan',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.9, end: 1.0),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutBack,
        builder: (context, value, child) =>
            Transform.scale(scale: value, child: child),
        child: tile,
      ),
    );
  }
}

class _ParallaxGallery extends StatefulWidget {
  final List<String> images;
  final String roomNumber;
  final AzamanColors colors;

  const _ParallaxGallery({
    required this.images,
    required this.roomNumber,
    required this.colors,
  });

  @override
  State<_ParallaxGallery> createState() => _ParallaxGalleryState();
}

class _ParallaxGalleryState extends State<_ParallaxGallery> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 160,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final page =
                  _controller.hasClients &&
                      _controller.position.hasContentDimensions
                  ? _controller.page ?? 0.0
                  : 0.0;
              return PageView.builder(
                controller: _controller,
                onPageChanged: (i) => setState(() => _index = i),
                itemCount: widget.images.length,
                itemBuilder: (context, index) {
                  final drift = (page - index).clamp(-1.0, 1.0).toDouble();
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // Parallax layer: the image drifts slower than the page.
                      Transform.translate(
                        offset: Offset(-drift * 26, 0),
                        child: Transform.scale(
                          scale: 1.08,
                          child: ClipRRect(
                            borderRadius: AzRadius.brLg,
                            child: AzamanNetworkImage(
                              imageUrl: widget.images[index],
                              height: 160,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              semanticLabel:
                                  'Photo ${index + 1} of '
                                  '${widget.images.length} of the room',
                            ),
                          ),
                        ),
                      ),
                      // Caption rides at full page velocity.
                      Positioned(
                        left: AzSpace.md,
                        bottom: AzSpace.md,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AzSpace.sm,
                            vertical: AzSpace.xs,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: AzRadius.brPill,
                          ),
                          child: Text(
                            'Room ${widget.roomNumber} · '
                            '${index + 1}/${widget.images.length}',
                            style: AzText.caption.copyWith(color: Colors.white),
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
        const SizedBox(height: AzSpace.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.images.length; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _index
                      ? widget.colors.accent
                      : widget.colors.divider,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
