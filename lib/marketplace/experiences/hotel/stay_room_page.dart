// =============================================================================
// STAY ROOM PAGE — one room type, the way a guest decides on a room.
//
// The hotel's own photos first (swipe), or the 3D room turntable (the
// illustration, said to be one) when the hotel has no photos or the guest asks
// for it; then the name, who it sleeps, the bed, how many are open, what the
// room has, and how the price works; a fixed bar carries the nightly rate and
// "Reserve", which opens the existing booking flow on this room type.
//
// Everything is read from the hotel's rooms. Nothing is invented: an unknown
// bed shows "—", an amenity list the hotel never sent is said to be empty
// rather than padded, a price the hotel has not set is "Price unavailable",
// and the total is the booking quote's job, so the page says it is quoted for
// the dates rather than working one out.
//
// Tiers (plan U.4): the turntable carries Full/Lite/Still itself; the page
// adds no motion of its own. No frosted glass; round buttons are solid.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart'
    show stayAmenityIcon, stayAmenityKey, stayFromDayPriceLabel;
import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/stay_kind_switch.dart' show daysSold;
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// The amenities of a room type: the union over its rooms, in first-seen
/// order, de-duplicated without regard to case. Empty when none was sent.
List<String> stayRoomAmenities(HotelRoomTypeSummary type) {
  final seen = <String>{};
  final out = <String>[];
  for (final room in type.rooms) {
    for (final a in room.amenities) {
      final t = a.trim();
      if (t.isEmpty || !seen.add(stayAmenityKey(t))) continue;
      out.add(t);
    }
  }
  return out;
}

/// The photos of a room type: every room's own images, de-duplicated.
List<String> stayRoomPhotos(HotelRoomTypeSummary type) {
  final seen = <String>{};
  final out = <String>[];
  for (final room in type.rooms) {
    for (final u in room.imageUrls) {
      final t = u.trim();
      if (t.isEmpty || !seen.add(t)) continue;
      out.add(t);
    }
  }
  return out;
}

/// "Sleeps 2", or "—" when the capacity is not a positive number.
String staySleepsLabel(HotelRoomTypeSummary type) =>
    type.maxCapacity > 0 ? 'Sleeps ${type.maxCapacity}' : 'Sleeps —';

class StayRoomPage extends ConsumerStatefulWidget {
  const StayRoomPage({
    super.key,
    required this.hotelName,
    required this.type,
    required this.onReserve,
    this.isTesting = false,
  });

  final String hotelName;

  /// The hotel is one of Azaman's own testing businesses.
  final bool isTesting;
  final HotelRoomTypeSummary type;

  /// Opens the booking flow on this room type.
  final VoidCallback onReserve;

  @override
  ConsumerState<StayRoomPage> createState() => _StayRoomPageState();
}

class _StayRoomPageState extends ConsumerState<StayRoomPage> {
  late final List<String> _photos = stayRoomPhotos(widget.type);
  late bool _show3d = _photos.isEmpty;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final type = widget.type;
    final amenities = stayRoomAmenities(type);
    final open = type.openCount;
    final total = type.rooms.length;
    final price = type.priceLabel;
    final hours = daysSold(type.rooms);
    final dayPrice = hours == null ? null : stayFromDayPriceLabel(type.rooms);
    final hasPrice = price != 'Price unavailable';
    final clearance = MediaQuery.paddingOf(context).bottom;
    final top = MediaQuery.paddingOf(context).top;
    final side = MediaQuery.sizeOf(context).width.clamp(280.0, 520.0);

    return Scaffold(
      key: const Key('stay-room-page'),
      backgroundColor: colors.background,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.zero,
            children: [
              if (_show3d)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AzSpace.lg,
                    top + 64,
                    AzSpace.lg,
                    0,
                  ),
                  child: StayRoomPreview(
                    key: const Key('stay-room-3d'),
                    roomType: type.roomType ?? type.type,
                    bed: type.bed,
                    textColor: colors.textPrimary,
                    mutedColor: colors.textSecondary,
                  ),
                )
              else
                SizedBox(
                  key: const Key('stay-room-photos'),
                  height: side * 0.8,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PageView.builder(
                        itemCount: _photos.length,
                        onPageChanged: (i) => setState(() => _page = i),
                        itemBuilder: (_, i) => SizedBox.expand(
                          child: AzamanNetworkImage(
                            imageUrl: _photos[i],
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      if (_photos.length > 1)
                        Positioned(
                          right: AzSpace.lg,
                          bottom: AzSpace.lg,
                          child: _Pill(
                            label: '${_page + 1} / ${_photos.length}',
                            colors: colors,
                          ),
                        ),
                    ],
                  ),
                ),
              if (_photos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AzSpace.xl,
                    AzSpace.md,
                    AzSpace.xl,
                    0,
                  ),
                  child: Row(
                    children: [
                      _Toggle(
                        key: const Key('stay-room-show-photos'),
                        label: 'Photos',
                        selected: !_show3d,
                        colors: colors,
                        onTap: () => setState(() => _show3d = false),
                      ),
                      const SizedBox(width: AzSpace.sm),
                      _Toggle(
                        key: const Key('stay-room-show-3d'),
                        label: '3D room',
                        selected: _show3d,
                        colors: colors,
                        onTap: () => setState(() => _show3d = true),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AzSpace.xl,
                  AzSpace.xl,
                  AzSpace.xl,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      type.type,
                      key: const Key('stay-room-name'),
                      style: AzText.titleXl.copyWith(color: colors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.hotelName,
                      style: AzText.body.copyWith(color: colors.textSecondary),
                    ),
                    if (widget.isTesting) ...[
                      const SizedBox(height: 6),
                      TestingTag(ink: colors.textPrimary),
                    ],
                    const SizedBox(height: AzSpace.md),
                    Wrap(
                      spacing: AzSpace.sm,
                      runSpacing: AzSpace.sm,
                      children: [
                        _Fact(
                          icon: HugeIconsStroke.userMultiple,
                          label: staySleepsLabel(type),
                          colors: colors,
                        ),
                        _Fact(
                          icon: HugeIconsStroke.bed,
                          label: type.bed ?? 'Bed —',
                          colors: colors,
                        ),
                        _Fact(
                          icon: HugeIconsStroke.door01,
                          label: '$open of $total open',
                          colors: colors,
                        ),
                      ],
                    ),
                    const SizedBox(height: AzSpace.xxl),
                    Text(
                      'What this room has',
                      style: AzText.titleL.copyWith(color: colors.textPrimary),
                    ),
                    const SizedBox(height: AzSpace.md),
                    if (amenities.isEmpty)
                      Text(
                        'The hotel has not listed what is in this room.',
                        key: const Key('stay-room-no-amenities'),
                        style: AzText.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      )
                    else
                      Wrap(
                        key: const Key('stay-room-amenities'),
                        spacing: AzSpace.md,
                        runSpacing: AzSpace.md,
                        children: [
                          for (final a in amenities)
                            _Amenity(label: a, colors: colors),
                        ],
                      ),
                    const SizedBox(height: AzSpace.xxl),
                    Container(
                      key: const Key('stay-room-price-note'),
                      padding: const EdgeInsets.all(AzSpace.lg),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: AzRadius.brLg,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            HugeIconsStroke.calendar03,
                            size: 24,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: AzSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'How the price works',
                                  style: AzText.title.copyWith(
                                    color: colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'The rate is per night. '
                                  '${dayPrice == null ? '' : 'For the day, ${hours!.from} to ${hours.until}, it is $dayPrice. '}'
                                  'You choose your '
                                  'dates next, and the total is quoted for '
                                  'those dates before you pay.',
                                  style: AzText.bodyS.copyWith(
                                    color: colors.textSecondary,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 120 + clearance),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            top: top + AzSpace.sm,
            left: AzSpace.md,
            child: _RoundButton(
              key: const Key('stay-room-back'),
              colors: colors,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              key: const Key('stay-room-bar'),
              padding: EdgeInsets.fromLTRB(
                AzSpace.xl,
                AzSpace.md,
                AzSpace.lg,
                AzSpace.md + clearance,
              ),
              decoration: BoxDecoration(
                color: colors.background,
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      price,
                      key: const Key('stay-room-price'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.title.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      key: const Key('stay-room-reserve'),
                      onPressed: open > 0 && hasPrice
                          ? () {
                              AzamanHaptics.selection();
                              widget.onReserve();
                            }
                          : null,
                      child: Text(
                        open > 0 ? 'Reserve' : 'Fully booked',
                        style: AzText.button,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.colors});

  final String label;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: colors.background,
      borderRadius: AzRadius.brPill,
    ),
    child: Text(
      label,
      style: AzText.label.copyWith(
        color: colors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    super.key,
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
        decoration: BoxDecoration(
          color: selected ? colors.textPrimary : colors.card,
          borderRadius: AzRadius.brPill,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AzText.body.copyWith(
                color: selected ? colors.background : colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, required this.colors});

  final IconData icon;
  final String label;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: colors.card,
      borderRadius: AzRadius.brPill,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: colors.textPrimary),
        const SizedBox(width: 6),
        Text(
          label,
          style: AzText.bodyS.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _Amenity extends StatelessWidget {
  const _Amenity({required this.label, required this.colors});

  final String label;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(color: colors.card, borderRadius: AzRadius.brMd),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(stayAmenityIcon(label), size: 20, color: colors.textPrimary),
        const SizedBox(width: AzSpace.sm),
        Text(label, style: AzText.body.copyWith(color: colors.textPrimary)),
      ],
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.colors, required this.onTap});

  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Back',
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
          child: Icon(
            HugeIconsStroke.arrowLeft01,
            size: 22,
            color: colors.textPrimary,
          ),
        ),
      ),
    ),
  );
}
