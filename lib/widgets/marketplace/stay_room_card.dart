// =============================================================================
// STAY ROOM CARD — the room's card on the room detail sheet.
//
// Two tones: the upper tone names the room (squircle avatar, type, floor,
// sleeps) and says, from the server only, whether it is free for the chosen
// dates; the lower tone holds the price (per night and, once dates are
// chosen, the server's own total) and flips over to the bed layout.
//
// What it will not do:
//   * show a number the server did not send: an unknown rate or total is "—";
//   * add up nights itself: the stay total is the quote's total, never a sum;
//   * say a room is free or taken before the stay quote has said so;
//   * show USDC: the cedi rate is the price, a room with none shows "—";
//   * invent a layout: beds are drawn from the hotel's own bed description,
//     and when it is missing or unreadable the card says so.
//
// Effects follow the visual tier: Full turns the card over in 3D, Lite fades
// between the two faces, Still swaps them at once (reduced motion is Still).
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

// ── What the server has said about these dates ─────────────────────────────

enum StayAvailability {
  /// No dates chosen yet: nothing to ask the server.
  noDates,

  /// The stay quote is on its way.
  checking,

  /// Dates are chosen but the server has not said anything about this room.
  unknown,

  /// The server's quote says the room can be booked for the dates.
  free,

  /// The server's quote says it cannot, with its reason.
  unavailable,
}

/// The availability line for a room: [state] and the words for it. Only a
/// quote the server sent can make a room free or unavailable.
({StayAvailability state, String label}) stayAvailabilityFor({
  required int nights,
  required bool pricing,
  required RoomQuote? quote,
  bool forDay = false,
}) {
  if (nights < 1) {
    return (
      state: StayAvailability.noDates,
      label: forDay ? 'Choose a day' : 'Choose your dates',
    );
  }
  if (pricing) {
    return (
      state: StayAvailability.checking,
      label: forDay ? 'Checking that day…' : 'Checking your dates…',
    );
  }
  if (quote == null) {
    return (state: StayAvailability.unknown, label: '—');
  }
  if (quote.bookable) {
    return (
      state: StayAvailability.free,
      label: forDay ? 'Free that day' : 'Free for your dates',
    );
  }
  return (
    state: StayAvailability.unavailable,
    label:
        quote.reasonFor(forDay: forDay) ??
        (forDay ? 'Not available that day' : 'Not available for these dates'),
  );
}

// ── Beds, read from the hotel's own bed description ────────────────────────

enum BedKind { king, queen, double, single, twin, bunk, sofa }

class BedSpec {
  final BedKind kind;
  final int count;
  const BedSpec(this.kind, this.count);

  String get label {
    final name = switch (kind) {
      BedKind.king => 'King',
      BedKind.queen => 'Queen',
      BedKind.double => 'Double',
      BedKind.single => 'Single',
      BedKind.twin => 'Twin',
      BedKind.bunk => 'Bunk',
      BedKind.sofa => 'Sofa bed',
    };
    return count == 1 ? '1 $name' : '$count $name';
  }

  @override
  bool operator ==(Object other) =>
      other is BedSpec && other.kind == kind && other.count == count;

  @override
  int get hashCode => Object.hash(kind, count);
}

/// Reads "1 KING", "2 QUEEN", "1 QUEEN + 1 SINGLE" into beds. Null when the
/// text is absent or any part of it is not understood: a half-read layout
/// would draw a room the hotel did not describe.
List<BedSpec>? parseBedConfig(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  final beds = <BedSpec>[];
  for (final part in text.split(RegExp(r'\s*(?:\+|,|&|\band\b)\s*'))) {
    final m = RegExp(
      r'^(?:(\d{1,2})\s*x?\s*)?([a-z][a-z \-]*?)(?:\s+beds?)?$',
      caseSensitive: false,
    ).firstMatch(part.trim());
    if (m == null) return null;
    final count = int.tryParse(m.group(1) ?? '') ?? 1;
    final kind = switch (m.group(2)!.toLowerCase().trim()) {
      'king' || 'king size' => BedKind.king,
      'queen' || 'queen size' => BedKind.queen,
      'double' || 'full' => BedKind.double,
      'single' => BedKind.single,
      'twin' => BedKind.twin,
      'bunk' => BedKind.bunk,
      'sofa' || 'sofa bed' || 'sofabed' => BedKind.sofa,
      _ => null,
    };
    if (kind == null || count < 1 || count > 12) return null;
    beds.add(BedSpec(kind, count));
  }
  return beds.isEmpty ? null : beds;
}

// ── The card ───────────────────────────────────────────────────────────────

class StayRoomCard extends ConsumerWidget {
  final HotelRoom room;

  /// The server's quote for this room and the chosen dates, or null.
  final RoomQuote? quote;

  /// Nights between the chosen dates (0: none chosen). For a room by the day
  /// ([HotelRoom.byDay]) it is 1 once the day is chosen, and never shown.
  final int nights;

  /// The stay quote is still loading.
  final bool pricing;

  /// Pins the visual tier (tests); otherwise the app's resolved tier.
  final AzTier? tier;

  const StayRoomCard({
    super.key,
    required this.room,
    this.quote,
    this.nights = 0,
    this.pricing = false,
    this.tier,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    return _StayRoomCardBody(
      room: room,
      quote: quote,
      nights: nights,
      pricing: pricing,
      tone: tone,
      tier: tier ?? azTierOf(context, ref),
    );
  }
}

class _StayRoomCardBody extends StatefulWidget {
  final HotelRoom room;
  final RoomQuote? quote;
  final int nights;
  final bool pricing;
  final AzTwoTone tone;
  final AzTier tier;

  const _StayRoomCardBody({
    required this.room,
    required this.quote,
    required this.nights,
    required this.pricing,
    required this.tone,
    required this.tier,
  });

  @override
  State<_StayRoomCardBody> createState() => _StayRoomCardBodyState();
}

class _StayRoomCardBodyState extends State<_StayRoomCardBody> {
  bool _showBeds = false;

  static ShapeBorder _squircle(double r) =>
      ContinuousRectangleBorder(borderRadius: BorderRadius.circular(r));

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    return ClipPath(
      clipper: ShapeBorderClipper(shape: _squircle(40)),
      child: Column(
        key: const Key('stay-room-card'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: tone.upperFill,
            padding: const EdgeInsets.all(AzSpace.lg),
            child: _upper(),
          ),
          Container(
            color: tone.lowerFill,
            padding: const EdgeInsets.all(AzSpace.lg),
            child: _faces(),
          ),
        ],
      ),
    );
  }

  /// The two faces; the card eases to the other face's height except in Still.
  Widget _faces() {
    final flip = StayFlipSwap(
      key: const Key('stay-room-flip'),
      showBack: _showBeds,
      tier: widget.tier,
      front: _priceFace(),
      back: _bedFace(),
    );
    if (widget.tier == AzTier.still) return flip;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: flip,
    );
  }

  // ── Upper tone ───────────────────────────────────────────────────────────

  Widget _upper() {
    final room = widget.room;
    final c = widget.tone.upper;
    final avail = stayAvailabilityFor(
      nights: widget.nights,
      pricing: widget.pricing,
      quote: widget.quote,
      forDay: room.byDay,
    );
    final facts = [
      if (room.floor != null) 'Floor ${room.floor}',
      'Sleeps ${room.capacity}',
      if ((room.bedConfig ?? '').trim().isNotEmpty) room.bedConfig!.trim(),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              key: const Key('stay-room-avatar'),
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: widget.tone.chipFill,
                shape: _squircle(28),
              ),
              child: room.roomNumber.isEmpty
                  ? Icon(HugeIconsStroke.bedSingle01, color: c.textPrimary)
                  : Padding(
                      padding: const EdgeInsets.all(4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          room.roomNumber,
                          style: AzText.title.copyWith(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: AzSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.displayType,
                    key: const Key('stay-room-type'),
                    style: AzText.title.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: AzSpace.xxs),
                  Text(
                    facts,
                    style: AzText.bodyS.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.md),
        Wrap(
          spacing: AzSpace.sm,
          runSpacing: AzSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _chip(
              key: const Key('stay-room-availability'),
              icon: switch (avail.state) {
                StayAvailability.free => HugeIconsStroke.checkmarkCircle02,
                StayAvailability.unavailable => HugeIconsStroke.cancel01,
                StayAvailability.checking => HugeIconsStroke.hourglass,
                _ => HugeIconsStroke.calendar03,
              },
              label: avail.label,
              ink: c.textPrimary,
            ),
            _flipButton(c.textPrimary),
          ],
        ),
      ],
    );
  }

  Widget _chip({
    required Key key,
    required IconData icon,
    required String label,
    required Color ink,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: ShapeDecoration(
        color: widget.tone.chipFill,
        shape: _squircle(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: ink),
          const SizedBox(width: AzSpace.sm),
          Flexible(
            child: Text(
              label,
              style: AzText.label.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _flipButton(Color ink) {
    final label = _showBeds ? 'Show price' : 'Bed layout';
    return Semantics(
      button: true,
      label: _showBeds ? 'Turn the card back to the price' : 'Show bed layout',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('stay-room-flip-button'),
        customBorder: _squircle(22),
        onTap: () => setState(() => _showBeds = !_showBeds),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(HugeIconsStroke.rotate01, size: 18, color: ink),
                const SizedBox(width: AzSpace.sm),
                Flexible(
                  child: Text(
                    label,
                    style: AzText.label.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Lower tone: price ────────────────────────────────────────────────────

  Widget _priceFace() {
    final room = widget.room;
    final quote = widget.quote;
    final c = widget.tone.lower;
    final nightly = room.nightly;
    // Cedis only: a room with no cedi rate has no price to show here.
    final perNight = nightly != null && nightly.isCedi ? nightly.label : '—';
    final weekendRaw = room.weekendNightly;
    final weekend = weekendRaw != null && weekendRaw.isCedi
        ? weekendRaw.label
        : null;
    final hasDates = widget.nights > 0;
    final totalPrice = StayPrice.of(ghs: quote?.totalGhs);
    if (room.byDay) {
      final price = hasDates && !widget.pricing && totalPrice != null
          ? totalPrice.label
          : perNight;
      final hours = room.dayHours;
      return Column(
        key: const Key('stay-room-price-face'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _priceBox(
            boxKey: const Key('stay-room-for-day'),
            eyebrow: 'FOR THE DAY',
            value: price,
            note: price == '—'
                ? 'Not sold for the day'
                : hours == null
                ? null
                : 'From ${hours.from} to ${hours.until}',
            c: c,
          ),
        ],
      );
    }
    final total = hasDates && !widget.pricing && totalPrice != null
        ? totalPrice.label
        : '—';
    final totalNote = !hasDates
        ? 'Choose your dates to see the total.'
        : widget.pricing
        ? 'Working out the total…'
        : totalPrice == null
        ? 'The hotel has not sent a total for these dates.'
        : 'The hotel\'s own price for all ${widget.nights} '
              'night${widget.nights == 1 ? '' : 's'}.';
    return Column(
      key: const Key('stay-room-price-face'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _priceBox(
                boxKey: const Key('stay-room-per-night'),
                eyebrow: 'PER NIGHT',
                value: perNight,
                note: weekend != null
                    ? 'Weekend nights $weekend'
                    : perNight == '—'
                    ? 'No cedi rate set yet'
                    : null,
                c: c,
              ),
            ),
            const SizedBox(width: AzSpace.sm),
            Expanded(
              child: _priceBox(
                boxKey: const Key('stay-room-total'),
                eyebrow: hasDates
                    ? 'TOTAL · ${widget.nights} '
                          'NIGHT${widget.nights == 1 ? '' : 'S'}'
                    : 'TOTAL',
                value: total,
                note: totalNote,
                c: c,
              ),
            ),
          ],
        ),
        if (hasDates && !widget.pricing) ..._nightRows(c),
      ],
    );
  }

  /// Night-by-night rates, only when the server sent a cedi rate for every
  /// night and there is more than one: otherwise the rows would invite a sum.
  List<Widget> _nightRows(AzamanColors c) {
    final rows = widget.quote?.nightly ?? const <NightRate>[];
    if (rows.length < 2 || rows.any((n) => n.priceGhs == null)) {
      return const [];
    }
    final day = DateFormat('EEE d MMM');
    return [
      const SizedBox(height: AzSpace.md),
      Text(
        'NIGHT BY NIGHT',
        style: AzText.eyebrow.copyWith(color: widget.tone.lowerSecondaryInk),
      ),
      const SizedBox(height: AzSpace.xs),
      for (var i = 0; i < rows.length; i++)
        Padding(
          key: Key('stay-room-night-row-$i'),
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  rows[i].date == null
                      ? '—'
                      : day.format(rows[i].date!.toUtc()),
                  style: AzText.bodyS.copyWith(
                    color: widget.tone.lowerSecondaryInk,
                  ),
                ),
              ),
              Text(
                StayPrice.of(ghs: rows[i].priceGhs)?.label ?? '—',
                style: AzText.bodyS.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _priceBox({
    required Key boxKey,
    required String eyebrow,
    required String value,
    required String? note,
    required AzamanColors c,
  }) {
    return Container(
      key: boxKey,
      padding: const EdgeInsets.all(AzSpace.md),
      decoration: ShapeDecoration(
        color: widget.tone.lowerCard,
        shape: _squircle(32),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow,
            style: AzText.eyebrow.copyWith(
              color: widget.tone.lowerSecondaryInk,
            ),
          ),
          const SizedBox(height: AzSpace.xs),
          Text(
            value,
            style: AzText.title.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: AzSpace.xs),
            Text(
              note,
              style: AzText.caption.copyWith(
                color: widget.tone.lowerSecondaryInk,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Lower tone: bed layout ───────────────────────────────────────────────

  Widget _bedFace() {
    final c = widget.tone.lower;
    final beds = parseBedConfig(widget.room.bedConfig);
    return Column(
      key: const Key('stay-room-bed-face'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'BED LAYOUT',
          style: AzText.eyebrow.copyWith(color: widget.tone.lowerSecondaryInk),
        ),
        const SizedBox(height: AzSpace.sm),
        if (beds == null)
          Container(
            padding: const EdgeInsets.all(AzSpace.md),
            decoration: ShapeDecoration(
              color: widget.tone.lowerCard,
              shape: _squircle(32),
            ),
            child: Text(
              (widget.room.bedConfig ?? '').trim().isEmpty
                  ? '—  The hotel has not described the beds in this room yet.'
                  : 'Beds: ${widget.room.bedConfig!.trim()}',
              key: const Key('stay-room-beds-unknown'),
              style: AzText.bodyS.copyWith(color: c.textPrimary),
            ),
          )
        else ...[
          Semantics(
            label: 'Beds from above: ${beds.map((b) => b.label).join(', ')}',
            excludeSemantics: true,
            child: Container(
              key: const Key('stay-room-beds'),
              padding: const EdgeInsets.all(AzSpace.md),
              decoration: ShapeDecoration(
                color: widget.tone.lowerCard,
                shape: _squircle(32),
              ),
              child: Wrap(
                spacing: AzSpace.md,
                runSpacing: AzSpace.md,
                children: [
                  for (final b in beds)
                    for (var i = 0; i < b.count.clamp(1, 6); i++)
                      _BedTile(
                        kind: b.kind,
                        fill: widget.tone.chipFill,
                        ink: c.textPrimary,
                        label: BedSpec(b.kind, 1).label.substring(2),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AzSpace.sm),
          Text(
            '${beds.map((b) => b.label).join(' + ')}. Seen from above, drawn '
            'from the hotel\'s own bed description.',
            style: AzText.caption.copyWith(
              color: widget.tone.lowerSecondaryInk,
            ),
          ),
        ],
      ],
    );
  }
}

class _BedTile extends StatelessWidget {
  final BedKind kind;
  final Color fill;
  final Color ink;
  final String label;

  const _BedTile({
    required this.kind,
    required this.fill,
    required this.ink,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final double w = switch (kind) {
      BedKind.king => 112,
      BedKind.queen => 96,
      BedKind.double => 88,
      BedKind.sofa => 88,
      BedKind.single || BedKind.twin || BedKind.bunk => 64,
    };
    final pillows = switch (kind) {
      BedKind.king || BedKind.queen || BedKind.double => 2,
      _ => 1,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: w,
          height: 96,
          padding: const EdgeInsets.all(8),
          decoration: ShapeDecoration(
            color: fill,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < pillows; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 22,
                    decoration: ShapeDecoration(
                      color: ink.withValues(alpha: 0.16),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: w,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AzText.caption.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

// ── The turn-over ──────────────────────────────────────────────────────────

/// Swaps [front] and [back] by the visual tier: Full turns the card over in
/// 3D, Lite fades one face out and the other in, Still swaps at once.
class StayFlipSwap extends StatefulWidget {
  final bool showBack;
  final AzTier tier;
  final Widget front;
  final Widget back;

  const StayFlipSwap({
    super.key,
    required this.showBack,
    required this.tier,
    required this.front,
    required this.back,
  });

  @override
  State<StayFlipSwap> createState() => _StayFlipSwapState();
}

class _StayFlipSwapState extends State<StayFlipSwap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 420),
  );
  late bool _from = widget.showBack;
  late bool _to = widget.showBack;

  @override
  void didUpdateWidget(StayFlipSwap old) {
    super.didUpdateWidget(old);
    if (widget.showBack == _to) return;
    _from = _to;
    _to = widget.showBack;
    if (widget.tier == AzTier.still) {
      _c.value = 1;
      return;
    }
    _c.duration = Duration(
      milliseconds: widget.tier == AzTier.full ? 420 : 180,
    );
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final p = _c.value;
        final face = (p < 0.5 ? _from : _to) ? widget.back : widget.front;
        if (p >= 1 || widget.tier == AzTier.still) return face;
        if (widget.tier == AzTier.lite) {
          return Opacity(
            opacity: (p < 0.5 ? 1 - 2 * p : 2 * p - 1),
            child: face,
          );
        }
        final angle = p < 0.5 ? p * math.pi : (p - 1) * math.pi;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle),
          child: face,
        );
      },
    );
  }
}
